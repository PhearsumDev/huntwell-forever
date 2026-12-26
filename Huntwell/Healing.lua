-- Huntwell - Healing.lua
-- One press to drink the best healing potion in your bags -- or, with no
-- potion at all, eat the best Healthstone: a key binding, and a
-- middle-click on the sigil. Any potion beats any stone.
--
-- Combat is the whole point, and combat is when an addon may not touch a
-- secure button. So the button is pointed at a potion OUT of combat, every
-- time the bags change, and in combat it simply fires what it was given.
-- Drink the last of a stack mid-fight and the button points at nothing
-- until the fight ends and the bags can be read again -- which is fine,
-- because potions share a cooldown anyway.

local ADDON_NAME, HW = ...

local BUTTON_NAME = "HuntwellPotionButton"
local BINDING = "CLICK " .. BUTTON_NAME .. ":LeftButton"

-- Labels for the Key Bindings screen. Bindings.xml declares the binding.
_G.BINDING_HEADER_HUNTWELL = "|cff8fd62eHunt|r|cfff2f59awell|r"
_G["BINDING_NAME_" .. BINDING] = "Use best healing potion (or Healthstone)"

-- A potion the ID table has never heard of is still a healing potion if
-- it says so, and its name says how good it is. "superior" is checked
-- before "super", which it contains.
local NAME_MATCHES = { "healing potion", "healing draught" }
local STONE_TIERS = { { "major", 5 }, { "greater", 4 }, { "lesser", 2 }, { "minor", 1 } }
local NAME_TIERS = {
	{ "runic", 8 }, { "superior", 5 }, { "super", 7 }, { "major", 6 },
	{ "greater", 4 }, { "lesser", 2 }, { "minor", 1 },
}

local button

-------------------------------------------------
-- Finding the potion
-------------------------------------------------

local function itemName(itemID)
	if C_Item and C_Item.GetItemInfo then
		local ok, name = pcall(C_Item.GetItemInfo, itemID)
		if ok and type(name) == "string" then return (HW:Readable(name)) end
	end
	if type(_G.GetItemInfo) == "function" then
		local ok, name = pcall(_G.GetItemInfo, itemID)
		if ok and type(name) == "string" then return (HW:Readable(name)) end
	end
	return nil
end

local function potionTier(itemID)
	local known = HW.HEALING_POTION_TIERS[itemID]
	if known then return known end
	local name = itemName(itemID)
	if not name then return nil end
	local lower = name:lower()
	local isPotion = false
	for _, m in ipairs(NAME_MATCHES) do
		if lower:find(m, 1, true) then isPotion = true break end
	end
	if not isPotion then return nil end
	for _, nt in ipairs(NAME_TIERS) do
		if lower:find(nt[1], 1, true) then return nt[2] end
	end
	return 3
end

local function stoneTier(itemID)
	local known = HW.HEALTHSTONE_TIERS[itemID]
	if known then return known end
	local name = itemName(itemID)
	if not name then return nil end
	local lower = name:lower()
	if not lower:find("healthstone", 1, true) then return nil end
	for _, nt in ipairs(STONE_TIERS) do
		if lower:find(nt[1], 1, true) then return nt[2] end
	end
	return 3
end

-- False only when the client says you are too low a level for it. The
-- strongest potion in the bags is no help if it can't be drunk.
function HW:HighEnough(itemID)
	local fn = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
	if type(fn) ~= "function" or type(_G.UnitLevel) ~= "function" then return true end
	local ok, _, _, _, _, minLevel = pcall(fn, itemID)
	local okL, level = pcall(_G.UnitLevel, "player")
	minLevel = ok and HW:Readable(minLevel) or nil
	level = okL and HW:Readable(level) or nil
	if type(minLevel) ~= "number" or type(level) ~= "number" then return true end
	return level >= minLevel
end

local function bestBy(tierOf)
	local bestID, bestTier
	for _, bag in ipairs(HW.BagIndices()) do
		for slot = 1, HW.ContainerSlots(bag) do
			local itemID = HW.ContainerItem(bag, slot)
			if itemID then
				local tier = tierOf(itemID)
				if tier and (not bestTier or tier > bestTier) and HW:HighEnough(itemID) then
					bestID, bestTier = itemID, tier
				end
			end
		end
	end
	return bestID
end

-- Returns itemID, name of the best healing potion in the bags, or of the
-- best Healthstone when there is no potion; nil when there is neither.
function HW:FindBestPotion()
	local id = bestBy(potionTier)
	if id then return id, itemName(id) or "Healing Potion" end
	id = bestBy(stoneTier)
	if id then return id, itemName(id) or "Healthstone" end
	return nil
end

-------------------------------------------------
-- Pointing the buttons at it
-------------------------------------------------

local pending = false

function HW:UpdatePotionButton()
	if not button then return end
	-- Setting an attribute on a secure button is refused in combat.
	if InCombatLockdown() then
		pending = true
		return
	end
	pending = false

	local id, name = HW:FindBestPotion()
	HW.potionItemID, HW.potionName = id, name
	local value = id and ("item:" .. id) or nil

	-- The type goes on every time rather than once at build: if the player
	-- logs in mid-fight, the build-time call would have been refused.
	button:SetAttribute("type", "item")
	button:SetAttribute("item", value)
	-- The sigil carries the same item on its middle button. "*" means any
	-- modifier, so shift-middle-click works too.
	if HW.sigil and HW.sigil.SetAttribute then
		HW.sigil:SetAttribute("*type3", "item")
		HW.sigil:SetAttribute("*item3", value)
	end
end

-- Pressing the key with no potion in the bags otherwise does nothing at all,
-- which reads as a broken key binding. Say so, but not twice in a breath:
-- the button fires on both key-down and key-up.
local lastSaid = -math.huge
function HW:PotionClicked()
	if HW.potionItemID then return end
	local now = GetTime()
	if now - lastSaid < 2 then return end
	lastSaid = now
	HW:Print("no healing potion or Healthstone you can use in your bags.")
end

function HW:PotionBindingKey()
	if type(_G.GetBindingKey) ~= "function" then return nil end
	local ok, key = pcall(_G.GetBindingKey, BINDING)
	return ok and key or nil
end

-------------------------------------------------
-- Init
-------------------------------------------------

function HW:InitHealing()
	button = CreateFrame("Button", BUTTON_NAME, UIParent, "SecureActionButtonTemplate")
	-- Both phases, like every other secure button here: the client only
	-- acts on the one matching its cast-on-key-down setting.
	button:RegisterForClicks("AnyDown", "AnyUp")
	button:HookScript("OnClick", function() HW:PotionClicked() end)
	button:Hide()   -- a key binding clicks it; it never needs to be seen
	HW.potionButton = button

	HW:UpdatePotionButton()
end

local queued = false
local function queueUpdate()
	if not button or queued then return end
	queued = true
	local run = function()
		queued = false
		HW:UpdatePotionButton()
	end
	if HW.After then HW:After(0.2, run) else run() end
end

HW:On("BAG_UPDATE_DELAYED", queueUpdate)
HW:On("PLAYER_ENTERING_WORLD", queueUpdate)
-- An uncached potion has no name yet; it is matched once the client has one.
HW:On("GET_ITEM_INFO_RECEIVED", queueUpdate)
-- A new level can unlock a better one.
HW:On("PLAYER_LEVEL_UP", queueUpdate)
HW:On("PLAYER_REGEN_ENABLED", function()
	if pending then HW:UpdatePotionButton() end
end)
