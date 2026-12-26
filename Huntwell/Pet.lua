-- Huntwell - Pet.lua
-- How happy the pet is, and what in your bags it should eat next.
--
-- The old globals (GetPetHappiness and friends) are gone on this client;
-- the same facts live in C_PetInfo. Everything here answers nil when the
-- client won't say, and callers treat nil as "don't know", never "fine".

local ADDON_NAME, HW = ...

local HAPPY = 3                            -- 1 unhappy, 2 content, 3 happy
local MOODS = { "Unhappy", "Content", "Happy" }
local FEEDING_TIME = 20                    -- seconds one feeding keeps working
local QUEST_CLASS = 12
local COMMON = 1                           -- item quality; above this is never fed

local fedAt                                -- when Feed Pet last went off

local function call(fn, ...)
	if type(fn) ~= "function" then return nil end
	local r = { pcall(fn, ...) }
	if not r[1] then return nil end
	return HW:Readable(r[2]), HW:Readable(r[3])
end

-- happiness 1-3 and damage percentage, or nil when there is no pet or the
-- client won't say.
function HW:PetHappiness()
	local fn = C_PetInfo and C_PetInfo.GetPetHappiness or _G.GetPetHappiness
	if type(fn) ~= "function" then return nil end
	local ok, mood, damage = pcall(fn)
	if not ok then return nil end
	mood, damage = (HW:Readable(mood)), (HW:Readable(damage))
	if type(mood) ~= "number" or not MOODS[mood] then return nil end
	return mood, type(damage) == "number" and damage or nil
end

function HW:PetMood()
	local mood, damage = HW:PetHappiness()
	return mood and MOODS[mood], damage
end

function HW:PetJustFed()
	return fedAt ~= nil and GetTime() - fedAt < FEEDING_TIME
end

function HW:NotePetFed()
	fedAt = GetTime()
	-- Look again once this meal has worn off.
	HW:After(FEEDING_TIME + 1, function() HW:RefreshReminders() end)
end

-- How well a food suits the pet, 3 best, 0 useless: food far below the
-- pet's level does less, then nothing. Unknown levels rank low, not out.
local function suitability(itemLevel, petLevel)
	if type(itemLevel) ~= "number" or type(petLevel) ~= "number" then return 1 end
	local gap = petLevel - itemLevel
	if gap <= 5 then return 3 end
	if gap <= 10 then return 2 end
	if gap <= 14 then return 1 end
	return 0
end

-- The food to use next: { bag, slot, itemID, name }, or nil; and how many
-- meals the bags hold in all. Best for the
-- pet first; among equals the lowest-level food, then the smallest stack,
-- so your good food lasts and odd stacks get used up. Quest items and
-- anything better than common quality are left alone.
function HW:FindPetFood()
	local canEat = C_PetInfo and C_PetInfo.CanPetEatItem
	local itemInfo = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
	if type(canEat) ~= "function" or not (C_Container and C_Container.GetContainerItemInfo) then return nil end
	local petLevel = call(_G.UnitLevel, "pet")
	local best
	local meals = 0
	for _, bag in ipairs(HW.BagIndices()) do
		for slot = 1, HW.ContainerSlots(bag) do
			local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
			local id = ok and info and not info.isLocked and HW:Readable(info.itemID) or nil
			if type(id) == "number" and call(canEat, id) == true then
				local okI, name, _, quality, itemLevel = pcall(itemInfo, id)
				if not okI then name, quality, itemLevel = nil, nil, nil end
				name, quality, itemLevel = (HW:Readable(name)), (HW:Readable(quality)), (HW:Readable(itemLevel))
				local _, _, classID = HW:ItemKind(id)
				local score = suitability(itemLevel, petLevel)
				if score > 0 and (quality or COMMON) <= COMMON and classID ~= QUEST_CLASS then
					local food = { bag = bag, slot = slot, itemID = id, name = name or ("item " .. id),
						score = score, level = itemLevel or 0, count = HW:Readable(info.stackCount) or 1 }
					meals = meals + food.count
					local better = not best or food.score > best.score
					if best and food.score == best.score then
						better = food.level < best.level
							or (food.level == best.level and food.count < best.count)
					end
					if better then best = food end
				end
			end
		end
	end
	return best, meals
end

-- One warning as the food runs low and one when it's gone, re-armed by
-- restocking. Quiet for the first moments after login, while the client is
-- still loading what is in the bags.
local foodWarned
local settledAt = math.huge
function HW:StartPetFoodWatch()
	settledAt = GetTime() + 15
	HW:After(16, function() HW:RefreshReminders() end)
end

function HW:CheckPetFood()
	local warnAt = tonumber(HW.db.petFoodWarnAt) or 0
	if warnAt <= 0 or GetTime() < settledAt or HW:PetState() ~= "out" then return end
	if not (C_PetInfo and C_PetInfo.CanPetEatItem) then return end
	if not HW:ResolveSpellName({ name = "Feed Pet", id = 6991 }) then return end
	local _, meals = HW:FindPetFood()
	if not meals then return end
	if meals >= warnAt then foodWarned = nil return end
	local state = meals == 0 and "out" or "low"
	if foodWarned == state or (foodWarned == "out" and state == "low") then return end
	foodWarned = state
	HW.Shout(meals == 0 and "Out of food for your pet." or
		("Running low on pet food: enough for %d more feed%s."):format(meals, meals == 1 and "" or "s"))
end

-- Worth prompting for: a living pet below Happy, not already eating, and
-- food for it in the bags.
function HW:PetNeedsFeeding()
	if HW:PetState() ~= "out" or HW:PetJustFed() then return false end
	local mood = HW:PetHappiness()
	return mood ~= nil and mood < HAPPY and HW:FindPetFood() ~= nil
end

-- Lines for the sigil's tooltip.
function HW:PetTooltipLines()
	if HW:PetState() ~= "out" then return {} end
	local mood, damage = HW:PetMood()
	if not mood then return {} end
	local line = "Pet: |cffffffff" .. mood .. "|r"
	if damage then line = line .. ("  (%d%% damage)"):format(damage) end
	local lines = { line }
	if mood ~= MOODS[HAPPY] and not InCombatLockdown() and not HW:FindPetFood() then
		table.insert(lines, "|cffffd200No suitable pet food in your bags.|r")
	end
	return lines
end

-------------------------------------------------
-- Mood badge
-------------------------------------------------
-- A paw on the medallion's ring: green when the pet is happy, yellow when
-- content, red and pulsing when unhappy, grey when it is dead. No badge
-- when there is no pet, or when the client has never said how it feels.
-- It ignores the mouse, so the medallion under it still gets every click
-- and shows the mood in words. A plain frame: free to change in combat.

local BADGE_SIZE = 27
local BADGE_X, BADGE_Y = 38, 14            -- on the ring, right of the claws
local MOOD_COLORS = {
	{ 1.00, 0.27, 0.20 },
	{ 1.00, 0.80, 0.20 },
	{ 0.45, 0.88, 0.25 },
}
local DEAD_COLOR = { 0.42, 0.40, 0.38 }

local badge
local knownMood                            -- last answer for the pet that is out

function HW:UpdatePetBadge()
	if not badge then return end
	local state = HW:PetState()
	-- A nil answer (a fight can hide it) keeps the last one; no pet clears it.
	if state == "out" then
		knownMood = HW:PetHappiness() or knownMood
	elseif state == "none" or state == "dead" then
		knownMood = nil
	end
	local color
	if state == "dead" then
		color = DEAD_COLOR
	elseif state ~= "none" and knownMood then
		color = MOOD_COLORS[knownMood]
	end
	badge.pulsing = color ~= nil and knownMood == 1
	if not badge.pulsing then badge.paw:SetAlpha(1) end
	if color then badge.paw:SetVertexColor(color[1], color[2], color[3]) end
	badge:SetShown(color ~= nil and HW.db.petBadge and true or false)
end

function HW:InitPetBadge()
	if not HW.sigil then return end
	badge = CreateFrame("Frame", nil, HW.sigil)
	HW.petBadge = badge
	badge:SetSize(BADGE_SIZE, BADGE_SIZE)
	badge:SetPoint("CENTER", HW.sigil, "CENTER", BADGE_X, BADGE_Y)
	badge:SetFrameLevel((HW.sigil:GetFrameLevel() or 1) + 5)
	badge:EnableMouse(false)

	local rim = badge:CreateTexture(nil, "ARTWORK")
	rim:SetTexture(HW.MEDIA.badge)
	rim:SetAllPoints()
	local paw = badge:CreateTexture(nil, "OVERLAY")
	paw:SetTexture(HW.MEDIA.badgepaw)
	paw:SetAllPoints()
	badge.paw = paw

	badge:SetScript("OnUpdate", function(self, elapsed)
		if not self.pulsing then return end
		self.t = (self.t or 0) + elapsed
		paw:SetAlpha(0.65 + 0.35 * math.sin(self.t * 4))
	end)
	HW:UpdatePetBadge()
end

local function badgeSoon()
	HW:UpdatePetBadge()
	-- The pet's details can trail the event that announces it.
	HW:After(1, function() HW:UpdatePetBadge() end)
end
HW:On("UNIT_HAPPINESS", function() HW:UpdatePetBadge() end)
HW:On("UNIT_PET", function(self, unit) if unit == "player" then badgeSoon() end end)
HW:On("PLAYER_ENTERING_WORLD", badgeSoon)
HW:On("PLAYER_REGEN_ENABLED", badgeSoon)
