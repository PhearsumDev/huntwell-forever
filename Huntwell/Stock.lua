-- Huntwell - Stock.lua
-- Keeps your quiver or ammo pouch stocked from the ammo sitting loose in
-- your other bags, so you are always shooting from the pouch and the
-- backup follows it in.
--
-- One move per pass. Each move fires BAG_UPDATE_DELAYED, which queues the
-- next pass, so a pile of loose stacks walks into the pouch one at a time
-- and every move starts from fresh bag state. A move either fills an empty
-- slot in the pouch, or tops up a part-used stack of the same ammo by
-- exactly the space it has left -- so nothing is ever left on the cursor.
--
-- Never in combat, never while something is already on the cursor (that
-- is the player mid-drag), never at a vendor, bank, mailbox, trade or
-- auction house (the player may be selling, storing or sending ammo on purpose), and off for good on this client
-- build if the client refuses the move.
--
-- Which ammo fits which bag is the game's call: the item's bag family
-- against the bag's. Only when the game won't say does it fall back on
-- arrows for quivers and bullets for ammo pouches.

local ADDON_NAME, HW = ...

local AMMO_BAGS = { 1, 2 }    -- family bits: quiver, ammo pouch

local function hasBit(n, b)
	return type(n) == "number" and math.floor(n / b) % 2 == 1
end

-------------------------------------------------
-- Item facts
-------------------------------------------------

local function itemFamily(itemID)
	local fn = (C_Item and C_Item.GetItemFamily) or _G.GetItemFamily
	if type(fn) ~= "function" then return nil end
	local ok, fam = pcall(fn, itemID)
	fam = ok and HW:Readable(fam) or nil
	return type(fam) == "number" and fam or nil
end

local function maxStack(itemID)
	if C_Item and C_Item.GetItemMaxStackSize then
		local ok, n = pcall(C_Item.GetItemMaxStackSize, itemID)
		n = ok and HW:Readable(n) or nil
		if type(n) == "number" and n > 0 then return n end
	end
	local fn = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
	if type(fn) == "function" then
		local ok, _, _, _, _, _, _, _, n = pcall(fn, itemID)
		n = ok and HW:Readable(n) or nil
		if type(n) == "number" and n > 0 then return n end
	end
	return nil
end

-- Does this ammo go in a bag of this family?
local function fits(itemID, bagFamily)
	local fam = itemFamily(itemID)
	if fam ~= nil then
		for _, b in ipairs(AMMO_BAGS) do
			if hasBit(fam, b) and hasBit(bagFamily, b) then return true end
		end
		return false
	end
	local kind = HW.AmmoKind and HW.AmmoKind(itemID)
	return (kind == "arrow" and hasBit(bagFamily, 1)) or (kind == "bullet" and hasBit(bagFamily, 2))
end

local function isAmmoBag(family)
	return hasBit(family, 1) or hasBit(family, 2)
end

-------------------------------------------------
-- The bags as they stand
-------------------------------------------------

-- Everything the mover needs, or nil and a reason if any of it can't be
-- read: a move planned on a half-read bag is a move into the wrong place.
local function readSlot(bag, slot)
	local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
	if not ok then return false end
	if not info then return true, nil end
	local id, idOK = HW:Readable(info.itemID)
	local count, countOK = HW:Readable(info.stackCount)
	if not (idOK and countOK) or type(id) ~= "number" or type(count) ~= "number" then return false end
	return true, { bag = bag, slot = slot, itemID = id, count = count, locked = info.isLocked and true or false }
end

function HW:AmmoLayout()
	if not (C_Container and C_Container.GetContainerItemInfo) then return nil, "no API" end
	local layout = { pouches = {}, loose = {} }
	for _, bag in ipairs(HW.BagIndices()) do
		local slots = HW.ContainerSlots(bag)
		local family = HW:BagFamily(bag)
		-- An empty bag slot has no family at all -- the live client answers
		-- nil for one, and a bag that can't hold anything needs no family.
		-- A real bag whose family can't be read is skipped, neither source
		-- nor target: guessing it is ordinary could empty a pouch into
		-- another one, guessing it is a pouch could fill it with the wrong
		-- ammo. The other bags are still worth stocking from.
		local skip = slots == 0 or (family == nil and bag ~= 0)
		local pouch = not skip and isAmmoBag(family)
		local entry = pouch and { bag = bag, family = family, free = {}, stacks = {} } or nil
		for slot = 1, skip and 0 or slots do
			local ok, it = readSlot(bag, slot)
			if not ok then return nil, "bag unreadable" end
			if pouch then
				if it then table.insert(entry.stacks, it) else table.insert(entry.free, slot) end
			elseif it and HW.AmmoKind and HW.AmmoKind(it.itemID) then
				table.insert(layout.loose, it)
			end
		end
		if entry then table.insert(layout.pouches, entry) end
	end
	return layout
end

-- What to bring in first: the ammo you have equipped, then anything else
-- your weapon fires, then the rest. Bigger stacks first within each, so
-- the bags empty in as few moves as possible.
local function priority(it, equippedID, weaponKind)
	if equippedID and it.itemID == equippedID then return 3 end
	if weaponKind and HW.AmmoKind(it.itemID) == weaponKind then return 2 end
	return 1
end

-- The single next move, or nil and why there isn't one.
-- { from = loose stack, to = { bag, slot }, amount = n, topUp = bool }
function HW:PlanAmmoMove()
	local layout, why = HW:AmmoLayout()
	if not layout then return nil, why end
	if #layout.pouches == 0 then return nil, "no quiver or ammo pouch" end
	if #layout.loose == 0 then return nil, "nothing loose" end

	local equippedID, weaponKind
	if type(_G.GetInventoryItemID) == "function" then
		local ok, raw = pcall(_G.GetInventoryItemID, "player", 0)
		equippedID = ok and HW:Readable(raw) or nil
	end
	weaponKind = HW.WeaponAmmoKind and HW.WeaponAmmoKind() or nil

	local loose = {}
	for _, it in ipairs(layout.loose) do
		if not it.locked then table.insert(loose, it) end
	end
	table.sort(loose, function(a, b)
		local pa, pb = priority(a, equippedID, weaponKind), priority(b, equippedID, weaponKind)
		if pa ~= pb then return pa > pb end
		return a.count > b.count
	end)

	for _, it in ipairs(loose) do
		for _, pouch in ipairs(layout.pouches) do
			if fits(it.itemID, pouch.family) then
				-- A part-used stack of the same ammo first: topping it up
				-- keeps one stack draining instead of two.
				local cap = maxStack(it.itemID)
				if cap then
					for _, st in ipairs(pouch.stacks) do
						if st.itemID == it.itemID and not st.locked and st.count < cap then
							return { from = it, to = { bag = pouch.bag, slot = st.slot },
								amount = math.min(cap - st.count, it.count), topUp = true }
						end
					end
				end
				if pouch.free[1] then
					return { from = it, to = { bag = pouch.bag, slot = pouch.free[1] },
						amount = it.count, topUp = false }
				end
			end
		end
	end
	return nil, "quiver or pouch full"
end

-------------------------------------------------
-- Moving
-------------------------------------------------

local function cursorEmpty()
	if type(_G.GetCursorInfo) ~= "function" then return false end
	local ok, what = pcall(_G.GetCursorInfo)
	return ok and what == nil
end

local busyFrames = {}         -- vendor, bank and so on: player may be moving ammo on purpose

-- The last pass's outcome, kept so a snapshot taken at logout -- when the
-- bags already read as empty -- still says what happened during play.
local function attempt()
	local ok, why = HW:StockAmmoPass()
	HW.ammoLastPass = ok and "moved a stack" or tostring(why)
	return ok, why
end

function HW:StockAmmoPass()
	if not HW.db or not HW.db.stockAmmo then return false, "off" end
	if HW:FeatureBlocked("ammosort") then return false, "refused by client" end
	if InCombatLockdown() then return false, "in combat" end
	if next(busyFrames) then return false, "at a vendor, bank, mailbox, trade or auction house" end
	local pickup = C_Container and C_Container.PickupContainerItem
	if type(pickup) ~= "function" then return false, "no API" end
	if not cursorEmpty() then return false, "cursor busy" end

	local move, why = HW:PlanAmmoMove()
	if not move then return false, why end
	local from, to = move.from, move.to

	-- Part of a stack goes by splitting off exactly what fits; a whole
	-- stack is simply picked up.
	local split = C_Container.SplitContainerItem
	if move.amount < from.count and type(split) ~= "function" then return false, "no API" end

	HW:Mark(("ammosort:%d/%d->%d/%d x%d"):format(from.bag, from.slot, to.bag, to.slot, move.amount))
	if move.amount < from.count then
		pcall(split, from.bag, from.slot, move.amount)
	else
		pcall(pickup, from.bag, from.slot)
	end
	if cursorEmpty() then return false, "pickup refused" end
	pcall(pickup, to.bag, to.slot)
	-- If the drop did not take, or left anything behind, put it back where
	-- it came from rather than leave it on the cursor.
	if not cursorEmpty() then
		if type(_G.ClearCursor) == "function" then pcall(_G.ClearCursor) end
		return false, "drop refused"
	end
	HW.ammoMoved = (HW.ammoMoved or 0) + 1
	return true
end

function HW:StockAmmo() return attempt() end

local queued = false
function HW:QueueAmmoStock()
	if queued or not HW.db or not HW.db.stockAmmo then return end
	queued = true
	local run = function()
		queued = false
		HW:StockAmmo()
	end
	if HW.After then HW:After(0.3, run) else run() end
end

-- One line for /hunt bags and /hunt diag: what the mover would do now.
function HW:AmmoStockStatus()
	if not HW.db or not HW.db.stockAmmo then return "off" end
	if HW:FeatureBlocked("ammosort") then return "REFUSED by this client build" end
	local move, why = HW:PlanAmmoMove()
	local moved = HW.ammoMoved or 0
	local last = HW.ammoLastPass and ("; last pass: " .. HW.ammoLastPass) or ""
	if move then
		return ("on -- next: %d x item %d into bag %d (%d moved this session%s)"):format(
			move.amount, move.from.itemID, move.to.bag, moved, last)
	end
	return ("on -- %s (%d moved this session%s)"):format(why or "nothing to do", moved, last)
end

-------------------------------------------------
-- Events
-------------------------------------------------

HW:On("BAG_UPDATE_DELAYED", function() HW:QueueAmmoStock() end)
HW:On("PLAYER_REGEN_ENABLED", function() HW:QueueAmmoStock() end)
HW:On("PLAYER_EQUIPMENT_CHANGED", function() HW:QueueAmmoStock() end)

for _, pair in ipairs({ { "MERCHANT_SHOW", "MERCHANT_CLOSED", "vendor" },
		{ "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "bank" },
		{ "MAIL_SHOW", "MAIL_CLOSED", "mail" },
		{ "TRADE_SHOW", "TRADE_CLOSED", "trade" },
		{ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "auction" } }) do
	local open, close, key = pair[1], pair[2], pair[3]
	HW:On(open, function() busyFrames[key] = true end)
	HW:On(close, function()
		busyFrames[key] = nil
		HW:QueueAmmoStock()
	end)
end

-- Nothing stays open through a loading screen, whatever events went missing.
HW:On("PLAYER_ENTERING_WORLD", function()
	for key in pairs(busyFrames) do busyFrames[key] = nil end
	HW:QueueAmmoStock()
end)

function HW:InitStock()
	HW:QueueAmmoStock()
end
