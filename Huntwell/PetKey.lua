-- Huntwell - PetKey.lua
-- One key for the pet: call it, revive it, feed it or mend it, whichever
-- it needs.
--
-- A key binding clicks a hidden secure button. In combat an addon can't
-- choose what such a button casts, so a secure snippet does, from the two
-- things it may ask: is there a pet, and is it dead. Out of combat the
-- addon can see more -- hunger, health -- and refines the choice.

local ADDON_NAME, HW = ...

local BUTTON_NAME = "HuntwellPetButton"
local BINDING = "CLICK " .. BUTTON_NAME .. ":LeftButton"
_G["BINDING_NAME_" .. BINDING] = "Pet: call, revive, feed or mend"

local SNIPPET_CHOOSE = [[
	local want
	if UnitExists("pet") then
		if UnitIsDead("pet") then
			want = "revive"
			owner:SetAttribute("petdead", true)
		else
			want = "mend"
			owner:SetAttribute("petdead", nil)
		end
	elseif owner:GetAttribute("petdead") then
		want = "revive"
	else
		want = "call"
	end
	self:SetAttribute("target-bag", nil)
	self:SetAttribute("target-slot", nil)
	self:SetAttribute("spell", owner:GetAttribute(want))
]]

local button, header
local dirty = false

local function resolve(id, english)
	return (HW:ResolveSpellName({ name = english, id = id }))
end

-- Keeps what the snippet picks from up to date. Out of combat only.
function HW:RefreshPetKey()
	if not header then return end
	if InCombatLockdown() then dirty = true return end
	dirty = false
	-- Call Pet by ID: Forever renames it after the pet.
	header:SetAttribute("call", resolve(883, "Call Pet") and 883 or nil)
	header:SetAttribute("revive", resolve(982, "Revive Pet"))
	header:SetAttribute("mend", resolve(136, "Mend Pet"))
	header:SetAttribute("petdead", HW:PetMarkedDead() or nil)
end

local function health(fn)
	if type(fn) ~= "function" then return nil end
	local ok, v = pcall(fn, "pet")
	v = ok and HW:Readable(v) or nil
	return type(v) == "number" and v or nil
end

-- "call", "revive", "feed", "mend", "fine" or nil when it can't be told.
function HW:PetKeyChoice()
	local state = HW:PetState()
	if state == "none" then return "call" end
	if state == "dead" then return "revive" end
	if state ~= "out" then return nil end
	local now, max = health(_G.UnitHealth), health(_G.UnitHealthMax)
	-- A scratch can wait for a hungry pet to eat; a real wound can't.
	if now and max and now < max * 0.8 then return "mend" end
	if resolve(6991, "Feed Pet") and HW:PetNeedsFeeding() then return "feed" end
	if now and max then return now < max and "mend" or "fine" end
	return nil
end

local lastSaid = -math.huge
local function say(msg)
	if GetTime() - lastSaid < 2 then return end
	lastSaid = GetTime()
	HW:Print(msg)
end

-- Runs just after the snippet has made its own choice.
local function refine(b)
	if InCombatLockdown() then return end
	HW:RefreshPetKey()
	local want = HW:PetKeyChoice()
	if not want then return end
	local food = want == "feed" and HW:FindPetFood() or nil
	b:SetAttribute("target-bag", food and food.bag or nil)
	b:SetAttribute("target-slot", food and food.slot or nil)
	if want == "fine" then
		b:SetAttribute("spell", nil)
		say("your pet is fine.")
		return
	end
	local spell = food and resolve(6991, "Feed Pet") or header:GetAttribute(want)
	b:SetAttribute("spell", spell)
	if not spell then say("you haven't learned the spell your pet needs yet.") end
	HW:Mark("petkey:" .. want .. " -> " .. tostring(spell))
end

function HW:InitPetKey()
	button = CreateFrame("Button", BUTTON_NAME, UIParent, "SecureActionButtonTemplate")
	button:RegisterForClicks("AnyDown", "AnyUp")
	button:SetAttribute("type", "spell")
	button:HookScript("PreClick", refine)
	button:Hide()
	HW.petKeyButton = button

	header = CreateFrame("Frame", "HuntwellPetKeyHeader", UIParent, "SecureHandlerBaseTemplate")
	HW.petKeyHeader = header
	if type(_G.SecureHandlerWrapScript) == "function" then
		local ok, err = pcall(_G.SecureHandlerWrapScript, button, "PreClick", header, SNIPPET_CHOOSE)
		if not ok then HW:LogError("pet key", err) end
	end
	HW:RefreshPetKey()
end

HW:On("SPELLS_CHANGED", function() HW:RefreshPetKey() end)
HW:On("PLAYER_REGEN_ENABLED", function() if dirty then HW:RefreshPetKey() end end)
