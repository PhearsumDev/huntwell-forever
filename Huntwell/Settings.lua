-- Huntwell - Settings.lua
--
-- Early Forever beta builds wrote SavedVariables at logout but did not read
-- them back at login, so anything changed in-game was lost on the next
-- launch. On a build like that, this file is where your settings live:
-- edit it, then restart the client.
--
-- Precedence is SavedVariables > this file > built-in defaults, so on a
-- build that loads SavedVariables properly, this file quietly stops
-- mattering. Delete a line to fall back to the default.

HuntwellSettings = {

	-- Where the sigil sits. Point, relative-to, relative-point, x, y.
	sigilPoint = { "CENTER", "UIParent", "CENTER", -220, -60 },

	sigilScale = 1.0,     -- 0.7 to 1.6
	theme = "wild",       -- "wild" (moss on leather), "hawk" (gold) or "viper" (teal)
	locked = false,       -- true stops the sigil being dragged
	combatOpacity = 100,  -- 0-100 in combat; 0 hides it until the fight ends

	-- Tile rows
	rowGap = 20,          -- distance from the sigil to the category row
	tileSpacing = 8,      -- space between tiles, and between the two rows
	rowsAbove = true,     -- false opens the rows downward instead
	closeAfterCast = false,

	stockAmmo = true,     -- move backup ammo from your bags into your quiver/ammo pouch
	ammoWarnAt = 200,     -- warn once when ammo drops below this (0 = off)

	remindPet = true,     -- prompt to Call or Revive your pet, out of combat
	remindFeed = true,    -- prompt to feed your pet when it is less than happy
	remindAmmo = true,    -- prompt to equip ammo when the slot is empty or wrong
	warnCheetah = true,   -- warn when a fight starts with Cheetah or Pack on
	petBadge = true,      -- paw on the medallion showing your pet's mood
	remindTraining = true, -- prompt when your pet can afford something new to learn
	trapTimers = true,    -- count down the traps you've laid
	dungeonCheck = true,  -- on the way into a dungeon, say what you're short of
	petFoodWarnAt = 5,    -- warn once when fewer pet meals than this are left (0 = off)

	buyAmmo = false,      -- buy ammo at vendors
	buyAmmoBest = true,   -- the best you can use; false sticks with what you have equipped
	buyAmmoTo = 1000,     -- until you own this many
	buyAmmoMax = 50,      -- spending at most this much silver a visit

	barUpdates = true,    -- offer to put newly trained ranks on your action bars

	trackTarget = true,   -- show debuffs your target is missing
	trackMark = true,     -- Hunter's Mark
	trackSting = true,    -- any sting
	trackElites = false,  -- only on elites and bosses
	trackEarly = false,   -- also before the fight, on hostile targets

	remindAspect = true,  -- prompt to cast your last Aspect when none is active
}
