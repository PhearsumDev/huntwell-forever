-- Huntwell - Ready.lua
-- On the way into a dungeon or raid, one line about anything you're short
-- of. Nothing is said when you're ready, and each dungeon is only checked
-- once in a while, so running back after a wipe stays quiet. /hunt check
-- asks any time, anywhere.

local ADDON_NAME, HW = ...

local SETTLE = 12                      -- seconds after the loading screen
local LOOK_AGAIN = 3                   -- a shortage has to show up twice
local QUIET_FOR = 30 * 60              -- seconds before the same dungeon is checked again
local FEW_MEALS = 5

-- What's missing, in the order it matters: { { key, text } ... }
function HW:Shortages()
	local list = {}
	local function add(key, text) table.insert(list, { key = key, text = text }) end

	local count, stale, kind = HW:AmmoCount()
	if type(count) == "number" and kind and not stale then
		local label = kind == "arrow" and "arrows" or "bullets"
		-- A dungeon takes more than questing: twice your usual warning.
		local enough = math.max(2 * (tonumber(HW.db.ammoWarnAt) or 0), 400)
		if count == 0 then add("ammo", "no " .. label)
		elseif count < enough then add("ammo", ("only %d %s"):format(count, label)) end
	end
	local swap, empty = HW:FindAmmoToEquip()
	if swap then add("equip", empty and "no ammo equipped" or "the wrong ammo equipped") end

	if HW:ResolveSpellName({ name = "Call Pet", id = 883 }) then
		local state = HW:PetState()
		if state == "dead" then add("pet", "your pet is dead")
		elseif state == "none" then add("pet", "no pet out")
		elseif state == "out" then
			local mood = HW:PetHappiness()
			if mood and mood < 3 then add("mood", mood == 1 and "your pet is unhappy" or "your pet could be happier") end
			local _, meals = HW:FindPetFood()
			if meals == 0 then add("food", "no pet food")
			elseif meals and meals < FEW_MEALS then
				add("food", ("only %d pet meal%s"):format(meals, meals == 1 and "" or "s"))
			end
		end
	end

	if not HW:FindBestPotion() then add("potion", "no healing potion") end
	if HW:AspectActive() == false and HW:ResolveSpellName({ name = HW.LastAspect() }) then
		add("aspect", "no Aspect on")
	end
	return list
end

local function say(list, prefix)
	local parts = {}
	for _, x in ipairs(list) do table.insert(parts, x.text) end
	HW.Shout(prefix .. table.concat(parts, ", ") .. ".")
end

function HW:CheckNow()
	if InCombatLockdown() then HW:Print("can't check in a fight.") return end
	local list = HW:Shortages()
	if #list == 0 then HW:Print("you're ready: ammo, pet, food, potion and Aspect are all fine.") return end
	say(list, "Before you go: ")
end

local function dungeon()
	if type(_G.IsInInstance) ~= "function" then return nil end
	local ok, inside, kind = pcall(_G.IsInInstance)
	if not ok or not HW:Readable(inside) then return nil end
	kind = HW:Readable(kind)
	if kind ~= "party" and kind ~= "raid" then return nil end
	local okI, name, _, _, _, _, _, _, id = pcall(_G.GetInstanceInfo)
	return okI and (HW:Readable(id) or HW:Readable(name)) or kind
end

local checked = {}                     -- dungeon -> when
local visit = 0

local function check(mine, where, first)
	if mine ~= visit or dungeon() ~= where or not HW.db.dungeonCheck then return end
	-- Already fighting: most answers are hidden, and it's too late to shop.
	if InCombatLockdown() then return end
	checked[where] = GetTime()
	local list = HW:Shortages()
	if not first then
		if #list > 0 then
			local before = {}
			for _, x in ipairs(list) do before[x.key] = true end
			HW:After(LOOK_AGAIN, function() check(mine, where, before) end)
		end
		return
	end
	local sure = {}
	for _, x in ipairs(list) do
		if first[x.key] then table.insert(sure, x) end
	end
	if #sure > 0 then say(sure, "Before you pull: ") end
end

HW:On("PLAYER_ENTERING_WORLD", function()
	visit = visit + 1
	local where = dungeon()
	if not where then return end
	if checked[where] and GetTime() - checked[where] < QUIET_FOR then return end
	local mine = visit
	HW:After(SETTLE, function() check(mine, where) end)
end)
