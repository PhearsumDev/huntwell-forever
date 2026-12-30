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
	if gap < 30 then return 1 end              -- worth little, but it is eaten
	return 0
end

-- Around a loading screen, or as the pet appears, the client can say for a
-- moment that it eats nothing at all. A food it has taken before is still
-- food: remembered per kind of pet, for as long as you're logged in.
local eats = {}                            -- family -> { [itemID] = true }
local function petEats(canEat, id, family)
	if call(canEat, id) == true then
		if family then
			eats[family] = eats[family] or {}
			eats[family][id] = true
		end
		return true
	end
	return family ~= nil and eats[family] ~= nil and eats[family][id] == true
end

-- The food to use next: { bag, slot, itemID, name }, or nil; and how many
-- meals the bags hold in all, then how many it would eat if they weren't
-- so far below its level. Best for the pet first; among equals the lowest-level food, then the smallest stack,
-- so your good food lasts and odd stacks get used up. Quest items and
-- anything better than common quality are left alone.
function HW:FindPetFood()
	local canEat = C_PetInfo and C_PetInfo.CanPetEatItem
	local itemInfo = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
	if type(canEat) ~= "function" or not (C_Container and C_Container.GetContainerItemInfo) then return nil end
	local petLevel = call(_G.UnitLevel, "pet")
	local family = call(_G.UnitCreatureFamily, "pet")
	local best
	local meals, tooLow = 0, 0
	for _, bag in ipairs(HW.BagIndices()) do
		for slot = 1, HW.ContainerSlots(bag) do
			local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
			local id = ok and info and not info.isLocked and HW:Readable(info.itemID) or nil
			if type(id) == "number" and petEats(canEat, id, family) then
				local okI, name, _, quality, itemLevel = pcall(itemInfo, id)
				if not okI then name, quality, itemLevel = nil, nil, nil end
				name, quality, itemLevel = (HW:Readable(name)), (HW:Readable(quality)), (HW:Readable(itemLevel))
				local _, _, classID = HW:ItemKind(id)
				local score = suitability(itemLevel, petLevel)
				if score == 0 then tooLow = tooLow + (HW:Readable(info.stackCount) or 1) end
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
	return best, meals, tooLow
end

-- One warning as the food runs low and one when it's gone, re-armed by
-- restocking. Quiet for the first moments after login, a loading screen or
-- the pet appearing, while the client is still working out what is in the
-- bags and what the pet eats; and never on the strength of a single look.
local SURE_AFTER = 5
local foodWarned
local settledAt = math.huge
local doubt, doubtSince                    -- what the last looks said, and since when
local function settle(seconds)
	settledAt = GetTime() + seconds
	doubt = nil
	HW:After(seconds + 1, function() HW:RefreshReminders() end)
end
function HW:StartPetFoodWatch() settle(15) end

function HW:CheckPetFood()
	local warnAt = tonumber(HW.db.petFoodWarnAt) or 0
	if warnAt <= 0 or GetTime() < settledAt or HW:PetState() ~= "out" then doubt = nil return end
	if not (C_PetInfo and C_PetInfo.CanPetEatItem) then return end
	if not HW:ResolveSpellName({ name = "Feed Pet", id = 6991 }) then return end
	local _, meals, tooLow = HW:FindPetFood()
	if not meals then return end
	if meals >= warnAt then foodWarned, doubt = nil, nil return end
	local state = meals == 0 and "out" or "low"
	if foodWarned == state or (foodWarned == "out" and state == "low") then return end
	if doubt ~= state then
		doubt, doubtSince = state, GetTime()
		HW:After(SURE_AFTER + 1, function() HW:RefreshReminders() end)
	end
	if GetTime() - doubtSince < SURE_AFTER then return end
	foodWarned, doubt = state, nil
	-- Kept for the log, so a wrong warning can be explained afterwards.
	HW.lastFoodWarning = ("%s at %.0f; pet level %s; %s"):format(state, GetTime(),
		tostring(call(_G.UnitLevel, "pet")), HW:DescribePetFood())
	if meals == 0 and tooLow > 0 then
		HW.Shout("Your pet has outgrown the food in your bags.")
		return
	end
	HW.Shout(meals == 0 and "Out of food for your pet." or
		("Running low on pet food: enough for %d more feed%s."):format(meals, meals == 1 and "" or "s"))
end

-- What the client says about everything in the bags that could be food, for
-- the log: "name level yes/no".
local CONSUMABLE, TRADE_GOODS = 0, 7
function HW:DescribePetFood()
	local canEat = C_PetInfo and C_PetInfo.CanPetEatItem
	local itemInfo = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
	if type(canEat) ~= "function" or not (C_Container and C_Container.GetContainerItemInfo) then return "can't ask" end
	local out, seen = {}, {}
	for _, bag in ipairs(HW.BagIndices()) do
		for slot = 1, HW.ContainerSlots(bag) do
			local info = call(C_Container.GetContainerItemInfo, bag, slot)
			local id = type(info) == "table" and HW:Readable(info.itemID) or nil
			local _, _, classID = HW:ItemKind(id)
			local yes = type(id) == "number" and call(canEat, id)
			if type(id) == "number" and not seen[id] and #out < 25
				and (yes or classID == CONSUMABLE or classID == TRADE_GOODS) then
				seen[id] = true
				local ok, name, _, _, level = pcall(itemInfo, id)
				table.insert(out, ("%s %s %s"):format(ok and tostring(HW:Readable(name)) or tostring(id),
					ok and tostring(HW:Readable(level)) or "?", yes and "yes" or "no"))
			end
		end
	end
	return #out > 0 and table.concat(out, ", ") or "nothing edible seen"
end

-- Worth prompting for: a living pet below Happy, not already eating, and
-- food for it in the bags.
function HW:PetNeedsFeeding()
	if HW:PetState() ~= "out" or HW:PetJustFed() then return false end
	local mood = HW:PetHappiness()
	return mood ~= nil and mood < HAPPY and HW:FindPetFood() ~= nil
end

-------------------------------------------------
-- Training
-------------------------------------------------

-- Points alone aren't news: most of the time there's nothing to spend them
-- on. What the pet could learn is only listed while Beast Training is open,
-- so each look at it is kept, and the reminder comes when something on that
-- list has come within reach since: enough points, or the pet's level.
-- Whatever was already within reach at the last look was left on purpose.

-- Points the pet has left to spend, or nil when there's no saying.
function HW:TrainingPoints()
	if HW:PetState() ~= "out" then return nil end
	local fn = C_PetInfo and C_PetInfo.GetPetTrainingPoints or _G.GetPetTrainingPoints
	local total, used = call(fn)
	if type(total) ~= "number" or type(used) ~= "number" then return nil end
	return total - used
end

local function petKey()
	return tostring(call(_G.UnitGUID, "player")) .. ":" .. tostring(call(_G.UnitName, "pet"))
end

local function inReach(offer, points, level)
	return offer.cost <= points and offer.level <= level
end

local function rankOf(text) return tonumber(tostring(text or ""):match("%d+")) or 0 end

local function service(i)
	local ok, name, kind, _, needs, rank = pcall(_G.GetTrainerServiceInfo, i)
	if not ok then return nil end
	return (HW:Readable(name)), (HW:Readable(kind)), (HW:Readable(needs)), (HW:Readable(rank))
end

local function lookAtTraining()
	local pet = Enum and Enum.TrainerType and Enum.TrainerType.Pet
	if not pet or not C_Trainer or call(C_Trainer.GetTrainerType) ~= pet then return end
	local points, level = HW:TrainingPoints(), call(_G.UnitLevel, "pet")
	local n = call(_G.GetNumTrainerServices)
	if not points or type(level) ~= "number" or type(n) ~= "number" or n == 0 then return end
	local offers, knows = {}, {}
	for i = 1, n do
		local name, kind, needs, rank = service(i)
		local cost = call(_G.GetTrainerServiceCost, i)
		needs = tonumber(needs) or 0
		if name and kind == "used" then
			knows[name] = math.max(knows[name] or 0, rankOf(rank))
		-- No cost means a rank the pet has outdone. One that's shut for any
		-- reason but the pet's level isn't something it's about to learn.
		elseif name and type(cost) == "number" and cost > 0
			and (kind == "available" or (kind == "unavailable" and needs > level)) then
			table.insert(offers, { name = name, rank = rank, cost = cost, level = needs })
		end
	end
	for i = #offers, 1, -1 do
		local o = offers[i]
		if knows[o.name] and rankOf(o.rank) <= knows[o.name] then table.remove(offers, i)
		else o.told = inReach(o, points, level) end
	end
	HW.db.trainOffers[petKey()] = offers
	HW:RefreshReminders()
end
HW:On("TRAINER_SHOW", lookAtTraining)
HW:On("TRAINER_UPDATE", lookAtTraining)

-- The first thing newly within reach, and how many there are.
function HW:TrainingWaiting()
	local points = HW:TrainingPoints()
	local offers = points and HW.db.trainOffers[petKey()]
	local level = call(_G.UnitLevel, "pet")
	if not offers or type(level) ~= "number" then return nil, 0 end
	local first, n = nil, 0
	for _, o in ipairs(offers) do
		if not o.told and inReach(o, points, level) then
			first, n = first or o, n + 1
		end
	end
	return first, n
end

function HW:TrainingLabel()
	local o, n = HW:TrainingWaiting()
	if not o then return "Your pet can learn something new" end
	local what = o.name
	if o.rank and o.rank ~= "" then what = ("%s (%s)"):format(what, o.rank) end
	return "Your pet can learn " .. what .. (n > 1 and (" and %d more"):format(n - 1) or "")
end

-- You've opened Beast Training: don't mention these again.
function HW:NoteTrainingSeen()
	local points, level = HW:TrainingPoints(), call(_G.UnitLevel, "pet")
	if not points or type(level) ~= "number" then return end
	for _, o in ipairs(HW.db.trainOffers[petKey()] or {}) do
		if inReach(o, points, level) then o.told = true end
	end
	HW:After(0.5, function() HW:RefreshReminders() end)
end

local function trainingChanged()
	HW:After(0.5, function() HW:RefreshReminders() end)
end
HW:On("UNIT_PET_TRAINING_POINTS", trainingChanged)
HW:On("UNIT_LEVEL", trainingChanged)

-- Lines for the sigil's tooltip.
function HW:PetTooltipLines()
	if HW:PetState() ~= "out" then return {} end
	local mood, damage = HW:PetMood()
	local lines = {}
	local points = HW:TrainingPoints()
	if points and points > 0 then
		table.insert(lines, ("Training points left: |cffffffff%d|r"):format(points))
	end
	if not mood then return lines end
	local line = "Pet: |cffffffff" .. mood .. "|r"
	if damage then line = line .. ("  (%d%% damage)"):format(damage) end
	table.insert(lines, 1, line)
	if mood ~= MOODS[HAPPY] and not InCombatLockdown() and not HW:FindPetFood() then
		local _, _, tooLow = HW:FindPetFood()
		table.insert(lines, (tooLow or 0) > 0 and "|cffffd200Your pet has outgrown the food in your bags.|r"
			or "|cffffd200No suitable pet food in your bags.|r")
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
HW:On("UNIT_PET", function(self, unit)
	if unit ~= "player" then return end
	badgeSoon()
	if settledAt - GetTime() < 10 then settle(10) end
end)
HW:On("PLAYER_ENTERING_WORLD", function()
	badgeSoon()
	if settledAt - GetTime() < 10 then settle(10) end
end)
HW:On("PLAYER_REGEN_ENABLED", badgeSoon)
