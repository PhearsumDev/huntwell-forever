-- Huntwell - Vendor.lua
-- Tops up ammo when you open a vendor who sells it. Off until switched on,
-- because it spends your money.
--
-- It buys one bundle at a time and waits to see it arrive in the bags
-- before buying the next, so full bags or a refused purchase cost at most
-- one bundle. Two limits apply to each visit: the amount to own, and the
-- most to spend.

local ADDON_NAME, HW = ...

local TICK = 0.2
local PATIENCE = 15            -- ticks to wait for a purchase to arrive

local isOpen = false
local visit                    -- { spent, bought, name, waiting, last, ticks }

function HW:MoneyText(copper)
	copper = math.floor(copper or 0)
	local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
	local out = {}
	if g > 0 then table.insert(out, g .. "g") end
	if s > 0 then table.insert(out, s .. "s") end
	if c > 0 or #out == 0 then table.insert(out, c .. "c") end
	return table.concat(out, " ")
end

local function equippedAmmoID()
	if type(_G.GetInventoryItemID) ~= "function" then return nil end
	local ok, id = pcall(_G.GetInventoryItemID, "player", 0)
	return ok and HW:Readable(id) or nil
end

-- What to buy here: the best your weapon and level can use, or, with
-- buyAmmoBest off, the ammo already equipped when they sell it. Plain money
-- only. Second answer: true while an item's level is still loading, when
-- "best" would be a guess.
function HW:AmmoOffer(kind)
	local getInfo = C_MerchantFrame and C_MerchantFrame.GetItemInfo
	if type(getInfo) ~= "function" or type(_G.GetMerchantNumItems) ~= "function"
		or type(_G.GetMerchantItemID) ~= "function" then return nil end
	local mine = not HW.db.buyAmmoBest and equippedAmmoID() or nil
	local best, loading
	for i = 1, _G.GetMerchantNumItems() or 0 do
		local id = _G.GetMerchantItemID(i)
		local info = id and HW.AmmoKind(id) == kind and getInfo(i)
		if info and info.isPurchasable and info.isUsable and not info.hasExtendedCost
			and (info.price or 0) > 0 and info.numAvailable ~= 0 and HW:HighEnough(id) then
			local level = HW:ItemLevel(id)
			loading = loading or level == nil
			local offer = { index = i, itemID = id, price = info.price,
				name = info.name or HW:ItemName(id) or "ammo",
				rank = (id == mine) and math.huge or level or 0 }
			if not best or offer.rank > best.rank then best = offer end
		end
	end
	return best, loading
end

local function finish(why)
	local v = visit
	visit = nil
	if not v then return end
	if v.bought > 0 then
		HW:Print(("bought %d %s for %s%s."):format(v.bought, v.name, HW:MoneyText(v.spent),
			why and (" (" .. why .. ")") or ""))
	elseif why then
		HW:Print("no ammo bought: " .. why .. ".")
	end
end

local step
local function again() HW:After(TICK, function() step() end) end

step = function()
	if not visit then return end
	if not isOpen or not HW.db.buyAmmo then return finish() end
	if HW:FeatureBlocked("buyammo") then return finish("this client won't allow it") end

	local count, stale, kind = HW:AmmoCount()
	if not count or stale or not kind then return finish() end

	if visit.waiting then
		if count > visit.last then
			visit.bought = visit.bought + (count - visit.last)
			visit.spent = visit.spent + visit.waiting
			visit.waiting = nil
		else
			visit.ticks = visit.ticks + 1
			if visit.ticks > PATIENCE then return finish("the last purchase didn't arrive; are your bags full?") end
			return again()
		end
	end

	if count >= (tonumber(HW.db.buyAmmoTo) or 0) then return finish() end
	local offer, loading = HW:AmmoOffer(kind)
	if loading and visit.loads < PATIENCE then
		visit.loads = visit.loads + 1
		return again()
	end
	if not offer then return finish() end        -- not an ammo vendor: say nothing
	visit.name = offer.name
	if visit.spent + offer.price > (tonumber(HW.db.buyAmmoMax) or 0) * 100 then
		return finish("reached your spending limit")
	end
	local okM, money = pcall(_G.GetMoney)
	if not okM or type(money) ~= "number" or money < offer.price then return finish("not enough money") end

	visit.last, visit.waiting, visit.ticks = count, offer.price, 0
	HW:Mark("buyammo:" .. offer.itemID)
	pcall(_G.BuyMerchantItem, offer.index)       -- no quantity: one bundle, as a click buys
	again()
end

HW:On("MERCHANT_SHOW", function()
	isOpen = true
	if not HW.db.buyAmmo or visit then return end
	visit = { spent = 0, bought = 0, name = "ammo", ticks = 0, loads = 0 }
	again()                                       -- let the vendor's stock arrive
end)
HW:On("MERCHANT_CLOSED", function() isOpen = false end)
HW:On("PLAYER_ENTERING_WORLD", function() isOpen = false end)
