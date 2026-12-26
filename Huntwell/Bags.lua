-- Huntwell - Bags.lua
-- Bag walking, and the report that decides what the sigil should count.
--
-- Huntwell counts ammo. Cataclysm removed ammo and Forever borrows from
-- Cataclysm, so this waited until /hunt bags had shown that Forever keeps
-- it -- ammo slot, ammo pouches and all.

local ADDON_NAME, HW = ...

-- Bag family bits. A bag's family is a bit field; these are the ones that
-- matter to a Hunter. Anything else reads as "special".
local FAMILY_BITS = {
	{ 1, "quiver" },
	{ 2, "ammo pouch" },
}

-- Inventory slots worth reporting. 0 was the ammo slot through Wrath and
-- 18 the ranged slot; Cataclysm-era clients have neither. Which of these
-- answer on Forever is the point of asking.
local GEAR_SLOTS = {
	{ 0, "ammo" },
	{ 16, "main hand" },
	{ 17, "off hand" },
	{ 18, "ranged" },
}

local PROJECTILE_CLASS = 6   -- Enum.ItemClass.Projectile on clients that have it

-- How many bags the player can equip is a client fact, not a constant to
-- guess at: Forever has a fifth equipped bag slot that a hardcoded 0..4
-- walk silently misses.
local function bagIndices()
	local seen, out = {}, {}
	local function add(i)
		if type(i) == "number" and i >= 0 and not seen[i] then
			seen[i] = true
			table.insert(out, i)
		end
	end

	add(0)                                        -- the backpack
	local last = tonumber(_G.NUM_TOTAL_EQUIPPED_BAG_SLOTS)
		or tonumber(_G.NUM_BAG_SLOTS) or 4
	for i = 1, last do add(i) end

	if Enum and Enum.BagIndex then
		add(Enum.BagIndex.ReagentBag)
		add(Enum.BagIndex.Backpack)
	end

	table.sort(out)
	return out
end

HW.BagIndices = bagIndices

-------------------------------------------------
-- Bag scanning (tolerant across API generations)
-------------------------------------------------

local function containerSlots(bag)
	if C_Container and C_Container.GetContainerNumSlots then
		local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
		n = ok and HW:Readable(n) or nil
		return type(n) == "number" and n or 0
	elseif type(_G.GetContainerNumSlots) == "function" then
		local ok, n = pcall(_G.GetContainerNumSlots, bag)
		n = ok and HW:Readable(n) or nil
		return type(n) == "number" and n or 0
	end
	return 0
end

local function containerItem(bag, slot)
	if C_Container and C_Container.GetContainerItemInfo then
		local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
		if ok and info then
			local id = HW:Readable(info.itemID)
			if type(id) ~= "number" then return nil end
			-- A stack count can arrive secret, and adding a secret to a
			-- running total throws. One we can prove beats an error that
			-- loses the whole scan.
			local count = HW:Readable(info.stackCount)
			return id, type(count) == "number" and count or 1
		end
		return nil
	elseif type(_G.GetContainerItemInfo) == "function" then
		local ok, _, itemCount, _, _, _, _, _, _, _, itemID = pcall(_G.GetContainerItemInfo, bag, slot)
		if ok and itemID then return itemID, itemCount or 1 end
	end
	return nil
end

-- Shared with Healing.lua, which walks the same bags for a potion.
HW.ContainerSlots = containerSlots
HW.ContainerItem = containerItem

-- Generic bag lookup. Matches on item ID first, then falls back to a name
-- substring so that items added by Forever's own content still register.
function HW:CountBagItems(idSet, nameMatch)
	local total = 0
	for _, bag in ipairs(bagIndices()) do
		for slot = 1, containerSlots(bag) do
			local itemID, count = containerItem(bag, slot)
			if itemID then
				local hit = idSet and idSet[itemID]
				if not hit and nameMatch then
					local name = HW:ItemName(itemID)
					if name and name:find(nameMatch, 1, true) then hit = true end
				end
				if hit then total = total + (count or 1) end
			end
		end
	end
	return total
end

-------------------------------------------------
-- Item facts
-------------------------------------------------

function HW:ItemName(itemID)
	for _, fn in ipairs({ C_Item and C_Item.GetItemInfo or false, _G.GetItemInfo or false }) do
		if type(fn) == "function" then
			local ok, name = pcall(fn, itemID)
			name = ok and HW:Readable(name) or nil
			if type(name) == "string" then return name end
		end
	end
	return nil
end

-- itemType, itemSubType, classID, subclassID. GetItemInfoInstant needs no
-- item cache, so it answers for things the player has never moused over.
function HW:ItemKind(itemID)
	local fn = (C_Item and C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
	if type(fn) ~= "function" or not itemID then return nil end
	local ok, _, itemType, itemSubType, _, _, classID, subclassID = pcall(fn, itemID)
	if not ok then return nil end
	return HW:Readable(itemType), HW:Readable(itemSubType),
		HW:Readable(classID), HW:Readable(subclassID)
end

function HW:IsProjectile(itemID)
	local itemType, _, classID = HW:ItemKind(itemID)
	if classID == PROJECTILE_CLASS then return true end
	return type(itemType) == "string" and itemType:lower() == "projectile"
end

-------------------------------------------------
-- Bags
-------------------------------------------------

function HW:BagFamily(bag)
	if bag == 0 then return 0 end
	if not (C_Container and C_Container.GetContainerNumFreeSlots) then return nil end
	local ok, _, family = pcall(C_Container.GetContainerNumFreeSlots, bag)
	family = ok and HW:Readable(family) or nil
	return type(family) == "number" and family or nil
end

-- "quiver", "ammo pouch", "ordinary", "special (family n)" or "unknown".
function HW:DescribeFamily(family)
	if family == nil then return "unknown" end
	if family == 0 then return "ordinary" end
	local bits = {}
	for _, fb in ipairs(FAMILY_BITS) do
		if math.floor(family / fb[1]) % 2 == 1 then table.insert(bits, fb[2]) end
	end
	if #bits == 0 then return ("special (family %d)"):format(family) end
	return table.concat(bits, ", ")
end

local function bagName(bag)
	if bag == 0 then return "Backpack" end
	if type(_G.GetBagName) ~= "function" then return nil end
	local ok, name = pcall(_G.GetBagName, bag)
	name = ok and HW:Readable(name) or nil
	return type(name) == "string" and name or nil
end

-------------------------------------------------
-- What the sigil counts: ammo for the weapon you carry
-------------------------------------------------
-- Every arrow in your bags if you carry a bow or crossbow, every bullet if
-- you carry a gun -- whatever their names, so ammo Forever adds later is
-- counted without a change here. Decided by item class and subclass IDs,
-- which don't depend on the client's language; the English subtype names
-- are only a fallback for a client that doesn't return the IDs.
--
-- Confirmed on the live client (0.1.0): ammo lives in the bags, Light Shot
-- reports as a Projectile / Bullet, and the ammo slot (0) exists.
--
-- Three answers, kept apart on purpose:
--   a number  -- the arrows or bullets your weapon can fire
--   0         -- your weapon takes ammo and you have none: say so loudly
--   nil       -- no bow, gun or crossbow, or this client won't say: draw
--                nothing rather than guess
-- When a count that was readable turns unreadable (it may in combat), the
-- last one stays up, marked stale, rather than blanking mid-fight.

local AMMO_SLOT = 0
local WEAPON_SLOTS = { 18, 16, 17 }   -- ranged first; Cataclysm-era clients have no 18
local WEAPON_CLASS = 2

-- Weapon subclass -> the ammo it fires. Enum.ItemWeaponSubclass values.
local AMMO_FOR_WEAPON = { [2] = "arrow", [18] = "arrow", [3] = "bullet" }
local AMMO_FOR_WEAPON_NAME = { bows = "arrow", crossbows = "arrow", guns = "bullet",
	bow = "arrow", crossbow = "arrow", gun = "bullet" }
-- Projectile subclass -> kind. Enum.ItemProjectileSubclass values.
local AMMO_KIND = { [2] = "arrow", [3] = "bullet" }
local AMMO_KIND_NAME = { arrow = "arrow", arrows = "arrow", bullet = "bullet", bullets = "bullet" }

local KIND_LABEL = { arrow = "Arrows", bullet = "Bullets" }

local lastAmmo           -- { count, kind, stacks }

local function lower(v) return type(v) == "string" and v:lower() or nil end

function HW:ItemLevel(itemID)
	local fn = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
	if type(fn) ~= "function" then return nil end
	local ok, _, _, _, itemLevel = pcall(fn, itemID)
	itemLevel = ok and HW:Readable(itemLevel) or nil
	return type(itemLevel) == "number" and itemLevel or nil
end

-- "arrow", "bullet", or nil for anything that isn't ammo of a known kind.
local function ammoKind(itemID)
	local itemType, itemSubType, classID, subclassID = HW:ItemKind(itemID)
	local isAmmo = (classID == PROJECTILE_CLASS) or (classID == nil and lower(itemType) == "projectile")
	if not isAmmo then return nil end
	return AMMO_KIND[subclassID] or AMMO_KIND_NAME[lower(itemSubType) or ""]
end
HW.AmmoKind = ammoKind

-- What the equipped ranged weapon fires: kind, or nil plus a reason:
-- "none" (nothing that fires ammo -- wand, thrown, melee only) or
-- "unknown" (a slot we couldn't read).
local function weaponAmmoKind()
	if type(_G.GetInventoryItemID) ~= "function" then return nil, "unknown" end
	local unreadable = false
	for _, slot in ipairs(WEAPON_SLOTS) do
		local ok, raw = pcall(_G.GetInventoryItemID, "player", slot)
		if not ok then
			unreadable = true
		elseif raw ~= nil then
			local id = HW:Readable(raw)
			if type(id) ~= "number" then
				unreadable = true
			else
				local itemType, itemSubType, classID, subclassID = HW:ItemKind(id)
				local kind
				if classID == WEAPON_CLASS then
					kind = AMMO_FOR_WEAPON[subclassID]
				elseif classID == nil and lower(itemType) == "weapon" then
					kind = AMMO_FOR_WEAPON_NAME[lower(itemSubType) or ""]
				end
				if kind then return kind, slot end
			end
		end
	end
	return nil, unreadable and "unknown" or "none"
end
HW.WeaponAmmoKind = weaponAmmoKind

-- If the weapon can't be read, the ammo you have equipped says what you
-- shoot just as well. Second answer: is the slot known to be empty?
local function equippedAmmoKind()
	if type(_G.GetInventoryItemID) ~= "function" then return nil, false end
	local ok, raw = pcall(_G.GetInventoryItemID, "player", AMMO_SLOT)
	if not ok then return nil, false end
	if type(raw) == "nil" then return nil, true end
	local id = HW:Readable(raw)
	return type(id) == "number" and ammoKind(id) or nil, false
end

-- The ammo to equip when the slot is empty or holds the wrong kind: the best
-- in the bags that fits the weapon and your level. nil when all is well, or
-- when anything about it can't be read.
function HW:FindAmmoToEquip()
	local kind = weaponAmmoKind()
	if not kind then return nil end
	local equipped, slotEmpty = equippedAmmoKind()
	if not slotEmpty and (equipped == nil or equipped == kind) then return nil end
	local best
	for _, bag in ipairs(bagIndices()) do
		for slot = 1, containerSlots(bag) do
			local id = containerItem(bag, slot)
			if id and ammoKind(id) == kind and HW:HighEnough(id) then
				local level = HW:ItemLevel(id) or 0
				if not best or level > best.level then
					best = { itemID = id, level = level, name = HW:ItemName(id) or "ammo" }
				end
			end
		end
	end
	return best, slotEmpty
end

-- Every stack of `kind` across the bags: total, per-item breakdown. nil if
-- any stack that might be ammo can't be read -- a total missing a stack
-- is a wrong number, not a low one.
local function bagTotal(kind)
	if not (C_Container and C_Container.GetContainerItemInfo) then return nil end
	local total, stacks, order = 0, {}, {}
	for _, bag in ipairs(bagIndices()) do
		for slot = 1, containerSlots(bag) do
			local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
			if not ok then return nil end
			if info then
				local id = HW:Readable(info.itemID)
				if type(id) ~= "number" then return nil end
				if ammoKind(id) == kind then
					local n = HW:Readable(info.stackCount)
					if type(n) ~= "number" then return nil end
					total = total + n
					if not stacks[id] then stacks[id] = 0; table.insert(order, id) end
					stacks[id] = stacks[id] + n
				end
			end
		end
	end
	local list = {}
	for _, id in ipairs(order) do table.insert(list, { itemID = id, count = stacks[id] }) end
	table.sort(list, function(x, y) return x.count > y.count end)
	return total, list
end

-- count, stale, kind, stacks
function HW:AmmoCount()
	local kind, why = weaponAmmoKind()
	if not kind and why == "unknown" then kind = (equippedAmmoKind()) end

	if not kind then
		if why == "none" then
			lastAmmo = nil
			return nil, false, nil, nil
		end
	else
		local total, stacks = bagTotal(kind)
		if total then
			lastAmmo = { count = total, kind = kind, stacks = stacks }
			return total, false, kind, stacks
		end
	end

	if lastAmmo then return lastAmmo.count, true, lastAmmo.kind, lastAmmo.stacks end
	return nil, false, nil, nil
end

function HW:CountedResource()
	return (HW:AmmoCount())
end

-- Tooltip lines for the sigil: what is counted, broken down by item, and
-- a warning when the ammo slot is empty or holds the wrong kind.
function HW:CountTooltipLines()
	local count, stale, kind, stacks = HW:AmmoCount()
	if count == nil then return {} end
	local lines = {}
	if count == 0 then
		table.insert(lines, ("|cffff6060No %s in your bags|r"):format(KIND_LABEL[kind]:lower()))
	else
		table.insert(lines, ("%s: |cffffffff%d|r%s"):format(KIND_LABEL[kind], count,
			stale and "  (last known)" or ""))
		for _, st in ipairs(stacks or {}) do
			table.insert(lines, ("   %s  %d"):format(HW:ItemName(st.itemID) or ("item " .. st.itemID), st.count))
		end
	end
	local equippedKind, slotEmpty = equippedAmmoKind()
	if count > 0 and slotEmpty then
		table.insert(lines, "|cffffd200Nothing in your ammo slot -- you can't shoot until you equip some.|r")
	elseif equippedKind and equippedKind ~= kind then
		table.insert(lines, ("|cffffd200Your ammo slot holds %s, which your weapon can't fire.|r")
			:format(KIND_LABEL[equippedKind]:lower()))
	end
	return lines
end

function HW:CountTooltipLine()
	local lines = HW:CountTooltipLines()
	return lines[1] and table.concat(lines, "\n") or nil
end

-------------------------------------------------
-- Low-ammo warnings
-------------------------------------------------
-- Each says its piece once and re-arms only after the state clears:
-- "low" once you restock above the threshold, "out" once you have any.
-- Only a fresh count can trip one -- a last-known count from mid-fight is
-- not news.

local warned = { low = false, out = false }

local function shout(msg, loud)
	if loud and SOUNDKIT and SOUNDKIT.RAID_WARNING and type(_G.PlaySound) == "function" then
		pcall(_G.PlaySound, SOUNDKIT.RAID_WARNING, "Master")
	end
	HW:Print(msg)
	-- The red text at the top of the screen, where a mid-fight glance lands.
	if UIErrorsFrame and UIErrorsFrame.AddMessage then
		pcall(UIErrorsFrame.AddMessage, UIErrorsFrame, msg, 1.0, 0.35, 0.25)
	end
end

HW.Shout = shout

function HW:CheckAmmoWarnings(count, stale, kind)
	if type(count) ~= "number" or stale or not kind then return end
	local label = (kind == "arrow") and "arrows" or "bullets"
	local warnAt = tonumber(HW.db and HW.db.ammoWarnAt) or 0

	if count == 0 then
		if not warned.out then
			warned.out = true
			shout(("Out of %s!"):format(label))
		end
		return
	end
	warned.out = false

	if warnAt > 0 and count < warnAt then
		if not warned.low then
			warned.low = true
			shout(("Running low on %s: %d left."):format(label, count))
		end
	else
		warned.low = false
	end
end

function HW:RefreshCount()
	local count, stale, kind = HW:AmmoCount()
	HW:CheckAmmoWarnings(count, stale, kind)
	if HW.UpdateCountDisplay then HW:UpdateCountDisplay(count, stale) end
	if HW.UpdateSpellUsability then HW:UpdateSpellUsability() end
	return count
end

-------------------------------------------------
-- Report
-------------------------------------------------
-- Answers the questions that decide 0.2: is there an ammo slot, are there
-- quivers, is ammo an item in the bags, and where does the ranged weapon
-- live. Saved to SavedVariables either way; printed when asked.

local function gearSlot(slot)
	local out = { slot = slot }
	if type(_G.GetInventoryItemID) == "function" then
		local ok, id = pcall(_G.GetInventoryItemID, "player", slot)
		out.itemID = ok and HW:Readable(id) or nil
		if not ok then out.error = tostring(id) end
	end
	if type(_G.GetInventoryItemCount) == "function" then
		local ok, n = pcall(_G.GetInventoryItemCount, "player", slot)
		n = ok and HW:Readable(n) or nil
		out.count = type(n) == "number" and n or nil
	end
	if out.itemID then
		out.name = HW:ItemName(out.itemID)
		out.itemType, out.itemSubType, out.classID, out.subclassID = HW:ItemKind(out.itemID)
	end
	return out
end

function HW:BagReport()
	local report = { bags = {}, gear = {}, projectiles = {} }
	local projectiles = {}

	for _, bag in ipairs(bagIndices()) do
		local family = HW:BagFamily(bag)
		local entry = {
			bag = bag, slots = containerSlots(bag), name = bagName(bag),
			family = family, kind = HW:DescribeFamily(family),
			items = 0, projectiles = 0,
		}
		for slot = 1, entry.slots do
			local itemID, count = containerItem(bag, slot)
			if itemID then
				entry.items = entry.items + 1
				if HW:IsProjectile(itemID) then
					entry.projectiles = entry.projectiles + (count or 1)
					local p = projectiles[itemID]
					if not p then
						p = { itemID = itemID, name = HW:ItemName(itemID), count = 0 }
						p.itemType, p.itemSubType = HW:ItemKind(itemID)
						projectiles[itemID] = p
						table.insert(report.projectiles, p)
					end
					p.count = p.count + (count or 1)
				end
			end
		end
		table.insert(report.bags, entry)
	end

	for _, gs in ipairs(GEAR_SLOTS) do
		local g = gearSlot(gs[1])
		g.label = gs[2]
		table.insert(report.gear, g)
	end

	report.projectileClassKnown = (Enum and Enum.ItemClass and Enum.ItemClass.Projectile) or false
	return report
end

function HW:ReportBags(quiet)
	local report = HW:BagReport()
	local say = quiet and function() end or function(_, msg) HW:Print(msg) end

	say(HW, ("bags scanned: |cffffd200%d|r"):format(#report.bags))
	for _, b in ipairs(report.bags) do
		say(HW, ("  bag %d: %d slot%s, %s%s%s"):format(b.bag, b.slots, b.slots == 1 and "" or "s",
			b.kind ~= "ordinary" and ("|cff9fd45a" .. b.kind .. "|r") or b.kind,
			b.name and ("  " .. b.name) or "",
			b.projectiles > 0 and ("  |cffffd200" .. b.projectiles .. " ammo|r") or ""))
	end

	say(HW, "equipped:")
	for _, g in ipairs(report.gear) do
		local what
		if g.itemID then
			what = ("%s (item %d%s)%s"):format(g.name or "?", g.itemID,
				g.itemSubType and (", " .. tostring(g.itemSubType)) or "",
				g.count and g.count > 1 and ("  x" .. g.count) or "")
		elseif g.error then
			what = "|cffff6060error|r " .. g.error
		else
			what = "empty, or no such slot"
		end
		say(HW, ("  slot %d %s: %s"):format(g.slot, g.label, what))
	end

	if #report.projectiles > 0 then
		say(HW, "ammo in your bags:")
		for _, p in ipairs(report.projectiles) do
			say(HW, ("  %s (item %d, %s): %d"):format(p.name or "?", p.itemID,
				tostring(p.itemSubType or "?"), p.count))
		end
	else
		say(HW, "no ammo found in your bags.")
	end

	if HW.AmmoStockStatus then
		report.stocking = HW:AmmoStockStatus()
		say(HW, "keeping your quiver/pouch stocked: " .. report.stocking)
	end

	HW.db.diagnostic = HW.db.diagnostic or {}
	HW.db.diagnostic.bags = report
	HW:SaveDiagnostic()
	say(HW, "saved -- it's written to disk when you log out.")
	return report
end

-------------------------------------------------
-- Init
-------------------------------------------------

function HW:InitBags()
	HW:RefreshCount()
end

HW:On("BAG_UPDATE_DELAYED", function(self)
	if not HW.db then return end
	HW:RefreshCount()
end)

-- Swapping a bow for a gun changes what is counted without moving a bag.
local COUNT_SLOTS = { [AMMO_SLOT] = true, [16] = true, [17] = true, [18] = true }
HW:On("PLAYER_EQUIPMENT_CHANGED", function(self, slot)
	if not HW.db then return end
	if slot == nil or COUNT_SLOTS[slot] then HW:RefreshCount() end
end)
