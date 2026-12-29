-- Huntwell - Core.lua
-- Namespace, saved variables, event dispatch, spell catalogue.
--
-- Targets WoW: Forever (Interface 16001, Mainline/Retail API family).
--
-- Note on RegisterEvent: this client refuses some event registrations
-- outright (ADDON_ACTION_FORBIDDEN). Every registration here is therefore
-- breadcrumbed and skippable, and any event the client refuses is recorded
-- so it can be skipped on later loads. See Diagnostics.lua and /hunt probe.

local ADDON_NAME, HW = ...
_G.Huntwell = HW

HW.ADDON_NAME = ADDON_NAME
HW.VERSION = "0.14.0"

-------------------------------------------------
-- Breadcrumbs
-------------------------------------------------
-- Defined before anything registers an event, because the forbidden-action
-- report carries no stack trace -- the trail of what we last did is all we
-- get. Note the client fires that event a frame or two late, so treat the
-- breadcrumb as a shortlist, not proof. /hunt probe is the definitive test.

local crumbs, crumbIndex, CRUMB_MAX = {}, 0, 24

function HW:Mark(tag)
	crumbIndex = crumbIndex + 1
	crumbs[(crumbIndex - 1) % CRUMB_MAX + 1] = {
		tag = tag,
		at = GetTime(),
		combat = InCombatLockdown() and true or false,
	}
	HW.lastMark = tag
end

function HW:GetCrumbs(limit)
	local out = {}
	for i = 0, CRUMB_MAX - 1 do
		local c = crumbs[(crumbIndex - 1 - i) % CRUMB_MAX + 1]
		if c then table.insert(out, c) end
		if #out >= (limit or 12) then break end
	end
	return out
end

-------------------------------------------------
-- Saved variables
-------------------------------------------------

local DB_DEFAULTS = {
	locked = false,
	sigilPoint = { "CENTER", "UIParent", "CENTER", -220, -60 },

	-- Layout. Tiles march along a straight edge, so the knobs are a gap
	-- and a spacing rather than an arc.
	sigilScale = 1.0,
	-- Look, named for Aspects: "wild" (moss on leather, default), "hawk"
	-- (gold) or "viper" (teal)
	theme = "wild",
	-- How visible the sigil is in combat, 0-100. 0 hides it and makes it
	-- unclickable until the fight ends.
	combatOpacity = 100,
	rowGap = 20,
	tileSpacing = 8,
	rowsAbove = true,
	closeAfterCast = false,


	-- Subsystems, for bisecting a blocked action
	modules = {
		spellButtons = true,
		cooldowns = true,
		tooltips = true,
		icons = true,
		reminders = true,
	},

	-- Downrank warnings. Dormant automatically if this client has no ranks.
	rankWarnings = true,
	rankWarnSound = false,
	rankIgnore = {},

	-- Move ammo from your other bags into your quiver or ammo pouch,
	-- out of combat, whenever there is room.
	stockAmmo = true,

	-- Warn once when ammo for your weapon drops below this many (0 = off),
	-- and once when it runs out.
	ammoWarnAt = 200,

	-- Out-of-combat prompts under the sigil.
	remindPet = true,       -- no pet out: Call it; dead: Revive it
	remindFeed = true,      -- pet less than happy: feed it from your bags
	remindAspect = true,    -- no Aspect active: cast the one you last used
	remindAmmo = true,      -- ammo slot empty or wrong for the weapon: equip some
	warnCheetah = true,     -- a fight starts with Cheetah or Pack on
	petBadge = true,        -- paw on the medallion, coloured by your pet's mood
	remindTraining = true,  -- your pet has training points to spend
	trainSeen = {},         -- per pet, the points it had when you last looked
	trapTimers = true,      -- count down the traps you've laid
	dungeonCheck = true,    -- on the way into a dungeon, say what you're short of
	petFoodWarnAt = 5,      -- warn once when fewer pet meals are left (0 = off)

	-- At a vendor who sells ammo: buy up to this many, spending at most
	-- this much silver a visit. Off by default, since it spends money.
	buyAmmo = false,
	buyAmmoBest = true,     -- false: stick with the ammo you have equipped
	buyAmmoTo = 1000,
	buyAmmoMax = 50,

	-- Target tracker: shows debuffs your target is missing (Target.lua)
	trackTarget = true,
	trackMark = true,
	trackSting = true,
	trackElites = false,    -- only for elites and bosses
	trackEarly = false,     -- also before the fight, on hostile targets
	trackExtra = {},        -- your own additions, by name
	trackPoint = { "CENTER", "CENTER", 0, -130 },

	-- Spells you've taken off the menu, by catalogue name
	hiddenSpells = {},

	-- Offer to put newly trained ranks on the action bars; and, per
	-- character, the best rank last seen of each spell (Bars.lua)
	barUpdates = true,
	ranks = {},
	-- Per character, by GUID: the last Aspect cast, and a pet known dead.
	lastAspect = {},
	petDead = {},

	-- Events this client refused to register, or you switched off, skipped
	-- until the client build changes (blockedEventsBuild says which build)
	blockedEvents = {},

	-- Features the client refused, keyed to the build that refused them
	featureBlocked = {},
}

local function copyDefaults(dst, src)
	for k, v in pairs(src) do
		if type(v) == "table" then
			if type(dst[k]) ~= "table" then dst[k] = {} end
			copyDefaults(dst[k], v)
		elseif dst[k] == nil then
			dst[k] = v
		end
	end
	return dst
end

HW.MODULE_LIST = {
	"spellButtons", "cooldowns", "tooltips", "icons", "reminders",
}

function HW:ModuleEnabled(name)
	local db = HW.db
	if not db or type(db.modules) ~= "table" then return true end
	local v = db.modules[name]
	if v == nil then return true end
	return v and true or false
end

function HW:SetModule(name, on)
	if not HW.db then return end
	HW.db.modules = HW.db.modules or {}
	HW.db.modules[name] = on and true or false
end

-- Confirmed refused on Forever beta 1.60.1 (build 69913, interface 16001):
-- Blizzard blocks addon access to the combat log in this API generation.
-- Registering it is what produced the "blocked from an action only available
-- to the Blizzard UI" dialog at load, so we simply don't. Remove the entry
-- to re-test on a later build; /hunt probe tests it regardless.
local KNOWN_REFUSED_EVENTS = {
	COMBAT_LOG_EVENT_UNFILTERED = true,
	COMBAT_LOG_EVENT = true,
}

-- Events not to register. SavedVariables arrive only after every file has
-- run, so anything saved is applied at ADDON_LOADED (ApplySavedSkips).
local skipEvents = {}
for ev in pairs(KNOWN_REFUSED_EVENTS) do skipEvents[ev] = true end

local function clientBuild()
	local ok, _, build = pcall(GetBuildInfo)
	return ok and tostring(build) or "?"
end

function HW:SetEventSkipped(event, skipped)
	skipEvents[event] = skipped and true or nil
	if not HW.db then return end
	HW.db.blockedEvents = HW.db.blockedEvents or {}
	for i, ev in ipairs(HW.db.blockedEvents) do
		if ev == event then
			if not skipped then table.remove(HW.db.blockedEvents, i) end
			return
		end
	end
	if skipped then table.insert(HW.db.blockedEvents, event) end
end

-------------------------------------------------
-- Spell catalogue
-------------------------------------------------
-- IDs are the vanilla base-rank IDs, used for icons, tooltips and cooldowns.
-- Secure buttons cast by NAME so the client picks your highest known rank,
-- which is the long-standing behaviour for cast-by-name buttons.

-- Built from a live spellbook (build 70338). Forever
-- groups three families into spellbook flyouts of its own -- Aspect, Pet
-- Utilities and Tracking -- and those are the first three rows here. The
-- rest is grouped by what you reach for a spell to do, not by spellbook
-- tab: the Beast Mastery tab mixes Aspects with pet care, which is the
-- wrong cut for a menu.
--
-- Categories are consulted in this order and the first to claim a spell
-- keeps it, so a spell that fits two rows lands on the earlier one (Find
-- Treasure is a racial, but it is tracking first).
--
-- IDs are vanilla base ranks, used for icons and for finding renamed
-- spells: an ID match against the live book beats any name, which is what
-- finds "Call Bruce" from Call Pet's 883. Each tile casts by name, so you
-- always get your highest rank.
--
-- A spell entry can carry `upgrades = { "Better Spell", ... }`, best first:
-- the tile casts the best one the player actually knows. `discover` is a
-- pattern, a function of the spellbook entry, or a list of them; `exclude`
-- keeps named spells off a row so a later row can have them.
--
-- `discover` only understands English names. The listed spells work in every
-- language, because their IDs lead to whatever the client calls them -- so
-- anything known belongs in the list, and discovery is for the unknown.

local function isRacial(sp) return sp.rank == "Racial" end

HW.CATEGORIES = {
	{
		key = "pet", label = "Pet", iconSpell = 883, color = { 0.86, 0.58, 0.22 },
		-- Call, rez, heal, feed, dismiss: the order you reach for them.
		spells = {
			{ name = "Call Pet", id = 883, castByID = true },
			{ name = "Revive Pet", id = 982 },
			{ name = "Mend Pet", id = 136 },
			{ name = "Feed Pet", id = 6991 },
			{ name = "Dismiss Pet", id = 2641 },
			{ name = "Tame Beast", id = 1515 },
			{ name = "Beast Training", id = 5149 },
			{ name = "Beast Lore", id = 1462 },
			{ name = "Eyes of the Beast", id = 1002 },
			{ name = "Intimidation", id = 19577 },
			{ name = "Bestial Wrath", id = 19574 },
		},
		-- Call Pet 2-5 on clients that have a stable of callers.
		discover = { "^call ", " pet$" },
		-- Anything this row discovers named "Call ..." is renamed after the
		-- pet, so it casts by ID too.
		castByIDPattern = "^call ",
	},
	{
		key = "aspects", label = "Aspects", iconSpell = 13165, color = { 0.56, 0.78, 0.24 },
		-- Dragonhawk supersedes the first two, where a client has it.
		spells = {
			{ name = "Aspect of the Hawk", id = 13165, upgrades = { "Aspect of the Dragonhawk" } },
			{ name = "Aspect of the Monkey", id = 13163, upgrades = { "Aspect of the Dragonhawk" } },
			{ name = "Aspect of the Cheetah", id = 5118 },
			{ name = "Aspect of the Pack", id = 13159 },
			{ name = "Aspect of the Beast", id = 13161 },
			{ name = "Aspect of the Wild", id = 20043 },
			{ name = "Aspect of the Viper", id = 34074 },
		},
		discover = "^aspect of ",
	},
	{
		key = "tracking", label = "Tracking", iconSpell = 1494, color = { 0.80, 0.66, 0.34 },
		spells = {
			{ name = "Track Beasts", id = 1494 },
			{ name = "Track Humanoids", id = 19883 },
			{ name = "Track Undead", id = 19884 },
			{ name = "Track Hidden", id = 19885 },
			{ name = "Track Elementals", id = 19880 },
			{ name = "Track Demons", id = 19878 },
			{ name = "Track Giants", id = 19882 },
			{ name = "Track Dragonkin", id = 19879 },
			{ name = "Find Herbs", id = 2383 },
			{ name = "Find Minerals", id = 2580 },
			{ name = "Find Treasure", id = 2481 },
		},
		-- Hunter tracks, plus Find Treasure (Dwarf) and Find Herbs/Minerals.
		discover = { "^track ", "^find " },
	},
	{
		key = "attacks", label = "Attacks", iconSpell = 3044, color = { 0.84, 0.30, 0.24 },
		spells = {
			{ name = "Arcane Shot", id = 3044 },
			{ name = "Concussive Shot", id = 5116 },
			{ name = "Multi-Shot", id = 2643 },
			{ name = "Aimed Shot", id = 19434 },
			{ name = "Steady Shot", id = 56641 },
			{ name = "Kill Shot", id = 53351 },
			{ name = "Kill Command", id = 34026 },
			{ name = "Volley", id = 1510 },
			{ name = "Raptor Strike", id = 2973 },
			{ name = "Mongoose Bite", id = 1495 },
			{ name = "Wing Clip", id = 2974 },
			{ name = "Counterattack", id = 19306 },
		},
		discover = { "[ %-]shot$", " strike$", " bite$" },
		-- Auto Shot is a toggle that lives on your bar; the crowd-control
		-- shots belong under Utility.
		exclude = { ["auto shot"] = true, ["distracting shot"] = true,
			["scatter shot"] = true, ["tranquilizing shot"] = true },
	},
	{
		key = "stings", label = "Stings & Marks", iconSpell = 1978, color = { 0.70, 0.36, 0.78 },
		spells = {
			{ name = "Hunter's Mark", id = 1130 },
			{ name = "Serpent Sting", id = 1978 },
			{ name = "Scorpid Sting", id = 3043 },
			{ name = "Viper Sting", id = 3034 },
			{ name = "Wyvern Sting", id = 19386 },
		},
		discover = " sting$",
	},
	{
		key = "traps", label = "Traps", iconSpell = 1499, color = { 0.36, 0.52, 0.84 },
		spells = {
			{ name = "Immolation Trap", id = 13795 },
			{ name = "Freezing Trap", id = 1499 },
			{ name = "Frost Trap", id = 13809 },
			{ name = "Explosive Trap", id = 13813 },
			{ name = "Snake Trap", id = 34600 },
		},
		discover = " trap$",
	},
	{
		key = "utility", label = "Utility", iconSpell = 5384, color = { 0.29, 0.68, 0.64 },
		spells = {
			{ name = "Feign Death", id = 5384 },
			{ name = "Disengage", id = 781 },
			{ name = "Deterrence", id = 19263 },
			{ name = "Rapid Fire", id = 3045 },
			{ name = "Readiness", id = 23989 },
			{ name = "Misdirection", id = 34477 },
			{ name = "Flare", id = 1543 },
			{ name = "Eagle Eye", id = 6197 },
			{ name = "Scare Beast", id = 1513 },
			{ name = "Distracting Shot", id = 20736 },
			{ name = "Scatter Shot", id = 19503 },
			{ name = "Tranquilizing Shot", id = 19801 },
			{ name = "Camouflage", id = 51753 },
			{ name = "Master's Call", id = 53271 },
			-- Racials, for the races that can be Hunters somewhere.
			{ name = "Stoneform", id = 20594 },
			{ name = "Shadowmeld", id = 20580 },
			{ name = "Blood Fury", id = 20572 },
			{ name = "War Stomp", id = 20549 },
			{ name = "Berserking", id = 26297 },
			{ name = "Perception", id = 20600 },
			{ name = "Escape Artist", id = 20589 },
			{ name = "Will of the Forsaken", id = 7744 },
		},
		-- Your race's active ability (Stoneform, Shadowmeld, War Stomp...).
		discover = isRacial,
	},
}

-- Healing potions, by item ID, ranked by how much they heal so the hotkey
-- always drinks the best one in the bags. A potion this table has never
-- heard of -- something Forever adds -- is still found by name (see
-- Healing.lua).
-- Healthstones, the fallback when there's no potion in the bags. Each tier
-- has the base stone and the two made with Improved Healthstone.
HW.HEALTHSTONE_TIERS = {
	[5512] = 1, [19004] = 1, [19005] = 1,     -- Minor
	[5511] = 2, [19006] = 2, [19007] = 2,     -- Lesser
	[5509] = 3, [19008] = 3, [19009] = 3,     -- Healthstone
	[5510] = 4, [19010] = 4, [19011] = 4,     -- Greater
	[9421] = 5, [19012] = 5, [19013] = 5,     -- Major
}

HW.HEALING_POTION_TIERS = {
	[118] = 1,                                -- Minor Healing Potion
	[858] = 2, [4596] = 2,                    -- Lesser, Discolored
	[929] = 3,                                -- Healing Potion
	[1710] = 4,                               -- Greater
	[3928] = 5, [18839] = 5, [17349] = 5,     -- Superior, Combat, Superior Draught
	[13446] = 6, [17348] = 6,                 -- Major, Major Draught
	[22829] = 7, [32947] = 7,                 -- Super, Auchenai
	[33447] = 8,                              -- Runic
}

-------------------------------------------------
-- Spellbook resolution
-------------------------------------------------
-- The catalogue above uses vanilla names, but Forever is a hybrid that
-- renames spells -- Call Pet is "Call <your pet's name>" -- so every entry
-- is checked against the live book rather than trusted. Rather than
-- guess at every rename, each entry is resolved against the player's actual
-- spellbook at login and whenever it changes. Anything that cannot be
-- resolved is hidden rather than left as a button that silently does
-- nothing.

-- Known renames, filled in from /hunt spells once a live book has been read.
-- Shape: ["Catalogue Name"] = { "What This Client Calls It", ... }
local SPELL_ALIASES = {}

function HW:ScanSpellbook()
	local out, seen = {}, {}
	local function rankOf(id)
		if not id then return nil end
		if C_Spell and C_Spell.GetSpellSubtext then
			local ok, sub = pcall(C_Spell.GetSpellSubtext, id)
			if ok and sub and sub ~= "" then return sub end
		end
		if type(_G.GetSpellSubtext) == "function" then
			local ok, sub = pcall(_G.GetSpellSubtext, id)
			if ok and sub and sub ~= "" then return sub end
		end
		return nil
	end

	-- The slot is worth keeping: a tooltip drawn from the spellbook slot is
	-- the same one you get hovering the spell in your spellbook, rank and
	-- all, which a base-rank spell ID is not.
	local function rankNum(text)
		return tonumber((text or ""):match("(%d+)")) or 0
	end

	-- A spellbook does not necessarily list a spell once. On a client with
	-- ranks it can carry one slot per rank, in ascending order, and keeping
	-- the first one you meet means keeping Rank 1 -- which is how an
	-- earlier build's tile quoted Rank 1 numbers for a spell known at Rank 2.
	-- Later duplicates win when they are a higher rank.
	local function add(name, id, slot, bank)
		if type(name) ~= "string" or name == "" then return end
		local entry = { name = name, id = id, rank = rankOf(id),
			slot = slot, bank = bank }

		local prev = seen[name]
		if prev then
			local better = rankNum(entry.rank) > rankNum(prev.rank)
			-- With no rank text at all, later in the book is the best guess.
			if not better and rankNum(entry.rank) == rankNum(prev.rank) then
				better = (slot or 0) > (prev.slot or 0)
			end
			if better then
				for k, v in pairs(entry) do prev[k] = v end
			end
			return
		end

		seen[name] = entry
		table.insert(out, entry)
	end

	-- The spellbook is not a list of spells you know. It also carries
	-- FutureSpell entries -- the greyed-out ones you will learn at a higher
	-- level -- plus passives, flyouts and off-spec lines. Taking every row
	-- at face value is what put unlearnable spells on the tiles, wearing a
	-- question-mark icon because the client had no art to give them.
	local rejected = {}
	local function reject(name, why)
		if type(name) == "string" and name ~= "" then
			table.insert(rejected, { name = name, why = why })
		end
	end

	-- Only the ranges the client actually reports. Walking a fixed 1..500
	-- runs off the end of the player's book into whatever the client
	-- happens to return there.
	local function playerRanges()
		local ranges = {}
		if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines
			and C_SpellBook.GetSpellBookSkillLineInfo then
			local okN, n = pcall(C_SpellBook.GetNumSpellBookSkillLines)
			if okN and type(n) == "number" and n > 0 then
				for line = 1, n do
					local ok, info = pcall(C_SpellBook.GetSpellBookSkillLineInfo, line)
					if ok and info and info.numSpellBookItems and info.itemIndexOffset then
						-- offSpecID is non-zero for a spec you are not in.
						if not info.offSpecID or info.offSpecID == 0 then
							table.insert(ranges, {
								from = info.itemIndexOffset + 1,
								to = info.itemIndexOffset + info.numSpellBookItems,
							})
						end
					end
				end
			end
		end
		return ranges
	end

	-- Every gate an entry has to clear to earn a button.
	local function castableNow(index, bank, item)
		if Enum and Enum.SpellBookItemType and item.itemType ~= nil then
			if item.itemType ~= Enum.SpellBookItemType.Spell then
				return false, "not a castable spell"
			end
		end
		if item.isPassive then return false, "passive" end
		if item.isOffSpec then return false, "off-spec" end

		-- The authoritative answer where the client offers one.
		if C_SpellBook and C_SpellBook.IsSpellBookItemKnown then
			local ok, known = pcall(C_SpellBook.IsSpellBookItemKnown, index, bank)
			if ok and known ~= nil then
				return known and true or false, known and "" or "not learned"
			end
		end

		local id = item.spellID or item.actionID
		if id and C_Spell then
			-- By name, not ipairs over the functions themselves: if the first
			-- is missing on this client, ipairs would stop at that nil and
			-- never try the second.
			for _, fname in ipairs({ "IsSpellKnownOrOverridesKnown", "IsSpellKnown" }) do
				local fn = C_Spell[fname]
				if type(fn) == "function" then
					local ok, known = pcall(fn, id)
					if ok and known ~= nil then
						return known and true or false, known and "" or "not learned"
					end
				end
			end
		end

		return true, ""
	end

	-- Modern spellbook API.
	if C_SpellBook and C_SpellBook.GetSpellBookItemInfo and Enum and Enum.SpellBookSpellBank then
		local bank = Enum.SpellBookSpellBank.Player
		local ranges = playerRanges()
		if #ranges == 0 then
			-- No skill-line info on this build: walk conservatively and stop
			-- after a run of empty slots rather than scanning to a fixed cap.
			ranges = { { from = 1, to = 500, stopOnGap = true } }
		end

		for _, range in ipairs(ranges) do
			local misses = 0
			for i = range.from, range.to do
				local ok, item = pcall(C_SpellBook.GetSpellBookItemInfo, i, bank)
				if ok and item and item.name then
					misses = 0
					local usable, why = castableNow(i, bank, item)
					if usable then
						add(item.name, item.spellID or item.actionID, i, bank)
					else
						reject(item.name, why)
					end
				else
					misses = misses + 1
					if range.stopOnGap and misses >= 8 then break end
				end
			end
		end
	end

	-- Legacy fallback, in case this build still exposes it. IsSpellKnown is
	-- the only gate available here, so an unlearned entry that slips through
	-- is caught by the icon check in Sigil.lua instead.
	if #out == 0 and type(_G.GetSpellBookItemName) == "function" then
		for i = 1, 500 do
			local ok, name, _, id = pcall(_G.GetSpellBookItemName, i, "spell")
			if not ok or not name then break end
			local known = true
			if id and type(_G.IsSpellKnown) == "function" then
				local okK, k = pcall(_G.IsSpellKnown, id)
				if okK and k ~= nil then known = k and true or false end
			end
			if known then add(name, id) else reject(name, "not learned") end
		end
	end

	HW.spellbookRejected = rejected
	return out
end

-- What a secure button should carry in its "spell" attribute. Normally the
-- name, which casts your highest rank. A spell Forever renames on the fly
-- (`castByID` on its catalogue entry) carries its ID instead: Call Pet was
-- seen as "Call Bruce", "Call Bear" and "Call Pet" within minutes, with no
-- event to say so, and a stale name casts nothing at all. The secure
-- template casts a numeric attribute by ID.
function HW:CastAttribute(entry, castName, castID)
	if entry and entry.castByID and type(castID) == "number" then return castID end
	return castName
end

-- Re-reads one secure button's spell name just before it casts. Out of
-- combat only: a secure attribute can't change in combat, and the book is
-- re-read first because a rename (Call Pet <-> "Call Bruce") arrives with
-- no event that says so.
function HW:RefreshCastName(b)
	if InCombatLockdown() or not b or not b.spell then return end
	HW:RefreshSpellbook()
	local name = HW:ResolveSpellName(b.spell)
	if name and name ~= b.castName then
		b.castName = name
		local entry = HW:HighestRankFor(name)
		b.castID = (entry and entry.id) or b.castID
		b:SetAttribute("spell", HW:CastAttribute(b.spell, name, b.castID))
		HW:Mark("recast:" .. name)
	end
end

-- A scan reads every spellbook entry, and one moment (a fight starting, a
-- spell learned) can have several callers. So a second call in the same
-- frame gets the first one's answer, unless the book changed in between.
local scannedAt
function HW:SpellbookChanged() scannedAt = nil end

function HW:RefreshSpellbook()
	if HW.spellbook and scannedAt == GetTime() then return HW.spellbook end
	scannedAt = GetTime()
	HW.spellbook = HW:ScanSpellbook()
	HW.spellbookByName = {}
	HW.hasRanks = false
	for _, s in ipairs(HW.spellbook) do
		HW.spellbookByName[s.name:lower()] = s
		if s.rank and s.rank:match("%d") then HW.hasRanks = true end
	end
	return HW.spellbook
end

-- After the scan, one entry per name, holding the highest rank found. That
-- is the answer to "what should I be casting" -- and to what a tooltip,
-- icon and cooldown should be drawn from.
function HW:HighestRankFor(spellName)
	if not HW.spellbookByName then HW:RefreshSpellbook() end
	return HW.spellbookByName[(spellName or ""):lower()]
end

function HW:RankNumber(rankText)
	if not rankText then return nil end
	return tonumber(rankText:match("(%d+)"))
end

-- What the client calls a spell in its own language, or the English name
-- when it won't say.
function HW:SpellName(id, english)
	if C_Spell and C_Spell.GetSpellInfo then
		local ok, info = pcall(C_Spell.GetSpellInfo, id)
		local name = ok and info and HW:Readable(info.name) or nil
		if type(name) == "string" and name ~= "" then return name end
	end
	return english
end

function HW:IsSpell(name, id, english)
	if type(name) ~= "string" then return false end
	local low = name:lower()
	return low == english:lower() or low == HW:SpellName(id, english):lower()
end

-- Is this the name of an Aspect, in any language?
function HW:IsAspect(name)
	if type(name) ~= "string" then return false end
	if name:lower():find("^aspect of ") then return true end
	for _, cat in ipairs(HW.CATEGORIES) do
		if cat.key == "aspects" then
			for _, sp in ipairs(cat.spells) do
				if HW:IsSpell(name, sp.id, sp.name) then return true end
			end
		end
	end
	return false
end

-- Returns castName, howItResolved
function HW:ResolveSpellName(entry)
	if not HW.spellbookByName then HW:RefreshSpellbook() end
	local book = HW.spellbookByName

	-- 0. A better version the player has trained. Checked first, because
	-- the spell it supersedes usually stays in the book too -- an "exact"
	-- match on the old spell would otherwise win forever.
	for _, better in ipairs(entry.upgrades or {}) do
		if book[better:lower()] then return better, "upgrade" end
	end

	-- 1. The catalogue name, as-is.
	if book[entry.name:lower()] then return entry.name, "exact" end

	-- 2. A book entry with this exact spell ID, whatever it is called.
	-- Forever names Call Pet after the pet ("Call Bruce"), so the name
	-- changes with every tame but the ID does not.
	if entry.id then
		for _, s in ipairs(HW.spellbook or {}) do
			if s.id == entry.id then return s.name, "bookID" end
		end
	end

	-- 3. Whatever the client currently calls this spell ID.
	if entry.id and C_Spell and C_Spell.GetSpellInfo then
		local ok, info = pcall(C_Spell.GetSpellInfo, entry.id)
		if ok and info and info.name and book[info.name:lower()] then
			return info.name, "spellID"
		end
	end

	-- 4. Known renames.
	for _, alias in ipairs(SPELL_ALIASES[entry.name] or {}) do
		if book[alias:lower()] then return alias, "alias" end
	end

	return nil, "unresolved"
end

-------------------------------------------------
-- Utilities
-------------------------------------------------

function HW:Print(msg)
	if DEFAULT_CHAT_FRAME then
		local mark = HW.Wordmark and HW:Wordmark() or "Huntwell"
		DEFAULT_CHAT_FRAME:AddMessage(mark .. ": " .. tostring(msg))
	end
end

-- Returns nil when the client has no art for this spell. A missing icon is
-- a reliable tell that the spell is not really available to the player --
-- it is what put question marks on the tiles -- so callers that are about
-- to build a castable button use this and skip the entry when it fails.
function HW:GetSpellIconStrict(spellID, spellName)
	-- Not ipairs({ spellID, spellName }): ipairs stops at the first nil, so
	-- a nil ID meant the name was never tried and every icon came back as a
	-- question mark. Try each key explicitly.
	if C_Spell and C_Spell.GetSpellInfo then
		for _, key in ipairs({ "id", "name" }) do
			local k = (key == "id") and spellID or spellName
			if k ~= nil then
				local ok, info = pcall(C_Spell.GetSpellInfo, k)
				if ok and info and info.iconID then return info.iconID end
			end
		end
	end
	if type(_G.GetSpellTexture) == "function" then
		local ok, tex = pcall(_G.GetSpellTexture, spellID or spellName)
		if ok and tex then return tex end
	end
	return nil
end

function HW:GetSpellIcon(spellID, spellName)
	if not HW:ModuleEnabled("icons") then
		return "Interface\\Icons\\INV_Misc_QuestionMark"
	end
	return HW:GetSpellIconStrict(spellID, spellName)
		or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- A value on this client can be "secret": Blizzard's own UI can display it,
-- but any comparison, arithmetic or string operation on it from addon code
-- throws. This is NOT only a combat thing. A cooldown came back secret with
-- InCombatLockdown() false, during a dungeon encounter, so InCombatLockdown
-- is never a safe proxy for "can I read this". Test the value itself.
--
-- Returns the value and true if it can be used, or nil and false if not.
function HW:Readable(v)
	local t = type(v)                  -- type() is permitted on secrets
	if t == "nil" then return nil, false end

	if type(_G.issecretvalue) == "function" then
		local ok, secret = pcall(_G.issecretvalue, v)
		if ok then
			if secret then return nil, false end
			return v, true
		end
	end

	-- No oracle on this build: try the operation that would actually fail.
	local ok = true
	if t == "number" then
		ok = pcall(function() return v < 0 end)
	elseif t == "string" then
		ok = pcall(function() return v .. "" end)
	end
	if ok then return v, true end
	return nil, false
end

-- Returns start, duration, enabled -- or nil when the client will not let
-- us read them. Callers must treat nil as "unknown", not "ready".
function HW:GetSpellCooldown(spellID)
	if not HW:ModuleEnabled("cooldowns") then return 0, 0, true end
	if C_Spell and C_Spell.GetSpellCooldown then
		local ok, cd = pcall(C_Spell.GetSpellCooldown, spellID)
		if ok and cd then
			local start, okS = HW:Readable(cd.startTime or 0)
			local duration, okD = HW:Readable(cd.duration or 0)
			if not (okS and okD) then return nil end
			return start, duration, cd.isEnabled
		end
	end
	return 0, 0, true
end

-- A tooltip setter can return without error and still draw nothing, which
-- is what a wrong API signature looks like. This is how callers tell.
function HW:TooltipHasContent()
	if not GameTooltip or type(GameTooltip.NumLines) ~= "function" then return true end
	local ok, n = pcall(GameTooltip.NumLines, GameTooltip)
	if not ok then return true end
	return (n or 0) > 0
end

function HW:PlayerIsHunter()
	local _, classToken = UnitClass("player")
	return classToken == "HUNTER"
end

function HW:SetFont(fontString, size, flags)
	pcall(function()
		fontString:SetFont("Fonts\\FRIZQT__.TTF", size, flags or "OUTLINE")
	end)
end

-- Moving, resizing, showing or hiding a protected frame during combat is
-- forbidden, so layout work that touches secure frames funnels through here.
function HW:SafeLayout(fn)
	if InCombatLockdown() then return false end
	local ok, err = pcall(fn)
	if not ok then HW:Print("|cffff6060layout error|r: " .. tostring(err)) end
	return ok
end

-------------------------------------------------
-- Guarded features
-------------------------------------------------
-- Some features act on the world rather than just drawing -- ammo stocking
-- moves items between bags, and cooldown swipes are drawn on the tiles
-- mid-fight. If this client refuses one, the refusal arrives as ADDON_ACTION_BLOCKED a frame
-- or two later -- and would arrive again on every bag update. So a refusal
-- switches the feature off, and keeps it off until the client build
-- changes, when it is worth trying again.
--
-- Each feature leaves a breadcrumb tagged "<key>:" right before it acts;
-- that is how a block is traced back to it.

HW.GUARDED_FEATURES = {
	ammosort = { label = "ammo stocking", func = "PickupContainerItem" },
	buyammo = { label = "buying ammo", func = "BuyMerchantItem" },
	bars = { label = "updating action bars", func = "PlaceAction" },
	cooldown = { label = "cooldown swipes in combat", func = "SetCooldown" },
}

local sessionBlocked = {}

function HW:FeatureBlocked(key)
	if sessionBlocked[key] then return true end
	local saved = HW.db and type(HW.db.featureBlocked) == "table" and HW.db.featureBlocked[key]
	return saved ~= nil and saved == clientBuild()
end

function HW:BlockFeature(key)
	sessionBlocked[key] = true
	if HW.db then
		if type(HW.db.featureBlocked) ~= "table" then HW.db.featureBlocked = {} end
		HW.db.featureBlocked[key] = clientBuild()
	end
end

-- Which guarded feature, if any, a fresh block record points at: either the
-- refused function is the one it calls, or it acted in the last two seconds.
function HW:FeatureForBlock(rec)
	local func = tostring(rec and rec.func or "")
	for key, f in pairs(HW.GUARDED_FEATURES) do
		if func:find(f.func, 1, true) then return key end
	end
	local now = GetTime()
	-- A block can arrive with no function name. In combat, the only thing
	-- the addon does by itself near a secure button is draw a swipe.
	if rec.combat and func:find("UNKNOWN", 1, true) and HW.lastSwipeAt and now - HW.lastSwipeAt <= 1 then
		return "cooldown"
	end
	for _, c in ipairs(HW:GetCrumbs(8)) do
		if now - c.at <= 2 then
			for key in pairs(HW.GUARDED_FEATURES) do
				if c.tag:find(key .. ":", 1, true) == 1 then return key end
			end
		end
	end
	return nil
end

-------------------------------------------------
-- Event dispatch
-------------------------------------------------

local frame = CreateFrame("Frame", "HuntwellEventFrame")
HW.eventFrame = frame

local callbacks = {}
local registered = {}

function HW:On(event, fn)
	callbacks[event] = callbacks[event] or {}
	table.insert(callbacks[event], fn)

	if registered[event] then return end
	if skipEvents[event] then
		HW:Mark("RegisterEvent:" .. event .. " (skipped)")
		return
	end

	HW:Mark("RegisterEvent:" .. event)
	local ok = pcall(frame.RegisterEvent, frame, event)
	registered[event] = ok and true or nil
	if not ok then
		HW.failedRegistrations = HW.failedRegistrations or {}
		table.insert(HW.failedRegistrations, event)
	end
end

function HW:IsEventRegistered(event) return registered[event] == true end

function HW:RegisteredEvents()
	local out = {}
	for ev in pairs(registered) do table.insert(out, ev) end
	table.sort(out)
	return out
end

-- Some events fire many times a second. A handler that fails on every one
-- of them used to fill the chat frame mid-fight; each distinct error is now
-- announced once per session and counted after that.
HW.errorLog = {}

-- For failures caught outside an event: said once, kept for /hunt diag.
function HW:LogError(where, err)
	local key = where .. "|" .. tostring(err)
	local seen = HW.errorLog[key]
	if seen then seen.count = seen.count + 1 return end
	HW.errorLog[key] = { event = where, err = tostring(err), count = 1 }
	HW:Print("|cffff6060error|r in " .. where .. ": " .. tostring(err))
end

-- Everything but these waits for HW.active, which is only ever set on a
-- Hunter: the feature files register their events as they load, before
-- anyone knows what class is logging in.
local ALWAYS = { ADDON_LOADED = true, PLAYER_LOGIN = true,
	ADDON_ACTION_FORBIDDEN = true, ADDON_ACTION_BLOCKED = true }

frame:SetScript("OnEvent", function(self, event, ...)
	if not HW.active and not ALWAYS[event] then return end
	local list = callbacks[event]
	if not list then return end
	for _, fn in ipairs(list) do
		local ok, err = pcall(fn, HW, ...)
		if not ok then HW:LogError(event, err) end
	end
end)

-------------------------------------------------
-- Blocked-action capture
-------------------------------------------------
-- Registered first so it can witness everything that follows. Presentation
-- lives in Diagnostics.lua; this only records.

HW.blockRecords = {}

-- The block recorder must never itself throw: if it does, the one thing
-- that can tell us what the client refused goes silent.
local function nowClock()
	if type(_G.date) == "function" then
		local ok, stamp = pcall(_G.date, "%H:%M:%S")
		if ok and stamp then return stamp end
	end
	return ("%.1fs uptime"):format(GetTime())
end

local function recordBlock(kind, addonName, funcName)
	addonName = tostring(addonName or "?")
	funcName = tostring(funcName or "?")
	local crumb = HW.lastMark or "(nothing yet)"
	local key = kind .. "|" .. addonName .. "|" .. funcName .. "|" .. crumb

	for _, rec in ipairs(HW.blockRecords) do
		if rec.key == key then
			rec.count = rec.count + 1
			return rec, false
		end
	end

	local rec = {
		key = key,
		kind = kind,
		addon = addonName,
		func = funcName,
		crumb = crumb,
		count = 1,
		combat = InCombatLockdown() and true or false,
		clock = nowClock(),
		mine = (addonName == ADDON_NAME),
	}

	-- A block named UNKNOWN() carries no function name at all, so the only
	-- evidence is what this addon did in the moments before. Keep the last
	-- eight steps with the record rather than one breadcrumb.
	rec.trail = {}
	for _, c in ipairs(HW:GetCrumbs(8)) do
		table.insert(rec.trail, ("%.1f %s%s"):format(c.at, c.tag, c.combat and " [combat]" or ""))
	end

	-- If one of our own registrations was refused, remember the event so
	-- later sessions skip it. Only ours: this event reports every addon's
	-- blocks, and another addon's refusal says nothing about our last step.
	local ev = crumb:match("^RegisterEvent:([%w_]+)") or crumb:match("^probe:([%w_]+)")
	if ev and rec.mine and funcName:find("RegisterEvent") then
		rec.event = ev
		HW:SetEventSkipped(ev, true)
	end

	table.insert(HW.blockRecords, rec)
	return rec, true
end

HW:On("ADDON_ACTION_FORBIDDEN", function(self, addonName, funcName)
	local rec, isNew = recordBlock("FORBIDDEN", addonName, funcName)
	if isNew and HW.OnBlockRecorded then HW:OnBlockRecorded(rec) end
end)

HW:On("ADDON_ACTION_BLOCKED", function(self, addonName, funcName)
	local rec, isNew = recordBlock("BLOCKED", addonName, funcName)
	if isNew and HW.OnBlockRecorded then HW:OnBlockRecorded(rec) end
end)

-------------------------------------------------
-- Boot
-------------------------------------------------

local INIT_ORDER = { "InitSigil", "InitBags", "InitStock", "InitReminders", "InitHealing", "InitPetKey", "InitPetBadge",
	"InitRankCheck", "InitBars", "InitTracker", "InitTraps" }

-- Events skipped on an earlier login. Each was registered as the files
-- loaded, so drop it again now. A new client build gets a clean slate.
local function applySavedSkips()
	local db = HW.db
	if db.blockedEventsBuild ~= clientBuild() then
		db.blockedEvents = {}
		db.blockedEventsBuild = clientBuild()
	end
	for _, ev in ipairs(db.blockedEvents) do
		skipEvents[ev] = true
		if registered[ev] then
			pcall(frame.UnregisterEvent, frame, ev)
			registered[ev] = nil
		end
	end
	-- And anything refused before the db existed.
	for ev in pairs(skipEvents) do HW:SetEventSkipped(ev, true) end
end

-- First in line, so every later handler sees a fresh book.
HW:On("SPELLS_CHANGED", function() HW:SpellbookChanged() end)
HW:On("LEARNED_SPELL_IN_SKILL_LINE", function() HW:SpellbookChanged() end)

HW:On("ADDON_LOADED", function(self, loadedAddon)
	if loadedAddon ~= ADDON_NAME then return end

	-- If the client read SavedVariables back, the table arrives populated.
	HW.savedVariablesLoaded = (type(_G.HuntwellDB) == "table"
		and next(_G.HuntwellDB) ~= nil) and true or false

	if type(_G.HuntwellDB) ~= "table" then
		_G.HuntwellDB = {}
	end
	HW.db = _G.HuntwellDB

	-- Precedence: SavedVariables, then Settings.lua, then built-in defaults.
	if type(_G.HuntwellSettings) == "table" then
		copyDefaults(HW.db, _G.HuntwellSettings)
	end
	copyDefaults(HW.db, DB_DEFAULTS)
	HW.db.sessionCount = (HW.db.sessionCount or 0) + 1

	-- The palette has to be in place before anything is drawn at login.
	if HW.LoadTheme then HW:LoadTheme(HW.db.theme) end

	applySavedSkips()
end)

HW:On("PLAYER_LOGIN", function(self)
	if not HW:PlayerIsHunter() then
		-- Not a word and not an event: other classes shouldn't notice it.
		pcall(frame.UnregisterAllEvents, frame)
		return
	end
	HW.active = true

	for _, step in ipairs(INIT_ORDER) do
		if HW[step] then
			HW:Mark("init:" .. step)
			local ok, err = pcall(HW[step], HW)
			if not ok then HW:LogError("init:" .. step, err) end
		end
	end

	HW:Mark("login complete")
	HW:Print(("v%s ready. |cfff2f59a/hunt|r for options."):format(HW.VERSION))

	if not HW.savedVariablesLoaded then
		HW:Print("settings don't persist on this build -- edit |cfff2f59aSettings.lua|r in the addon folder.")
	end

	if #HW.blockRecords > 0 then
		HW:Print("|cffffd200the client blocked something this session -- run |r|cfff2f59a/hunt diag|r")
	end
end)

HW:On("PLAYER_REGEN_ENABLED", function(self)
	if HW.RelayoutRows then HW:RelayoutRows() end
end)

-------------------------------------------------
-- Slash commands
-------------------------------------------------

SLASH_HUNTWELL1 = "/hunt"
SLASH_HUNTWELL2 = "/hw"
SlashCmdList["HUNTWELL"] = function(msg)
	msg = (msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
	local cmd, rest = msg:match("^(%S*)%s*(.*)$")
	cmd = (cmd or ""):lower()

	if not HW.active then
		HW:Print("asleep -- this character isn't a Hunter.")
		return
	end

	if cmd == "lock" then
		HW.db.locked = true
		HW:Print("medallion locked.")
	elseif cmd == "unlock" then
		HW.db.locked = false
		HW:Print("medallion unlocked -- drag it anywhere.")
	elseif cmd == "reset" then
		HW.db.sigilPoint = { "CENTER", "UIParent", "CENTER", -220, -60 }
		if HW.ApplySigilPosition then HW:ApplySigilPosition() end
		HW:Print("position reset.")
	elseif cmd == "config" or cmd == "options" then
		if HW.ToggleConfig then HW:ToggleConfig() end

	elseif cmd == "diag" then
		if HW.ShowDiagnostics then HW:ShowDiagnostics() end

	elseif cmd == "retest" then
		if HW.Retest then HW:Retest() end

	elseif cmd == "cast" then
		if HW.TestCasting then HW:TestCasting() end

	elseif cmd == "bags" or cmd == "ammo" then
		if HW.ReportBags then HW:ReportBags() end

	elseif cmd == "stock" then
		HW.db.stockAmmo = not HW.db.stockAmmo
		HW:Print("keep quiver/pouch stocked: " .. (HW.db.stockAmmo and "|cff9fd45aon|r" or "off"))
		if HW.db.stockAmmo then HW:QueueAmmoStock() end

	elseif cmd == "buy" then
		HW.db.buyAmmo = not HW.db.buyAmmo
		HW:Print("buy ammo at vendors: " .. (HW.db.buyAmmo and ("|cff9fd45aon|r, up to %d, at most %s a visit"):format(
			HW.db.buyAmmoTo, HW:MoneyText(HW.db.buyAmmoMax * 100)) or "off"))

	elseif cmd == "check" then
		HW:CheckNow()

	elseif cmd == "track" then
		HW:TrackCommand(rest)

	elseif cmd == "upgrade" then
		HW:OfferAllRanks()

	elseif cmd == "show" then
		HW:ShowSpells(rest)

	elseif cmd == "pet" then
		if HW.ReportPet then HW:ReportPet() end

	elseif cmd == "casts" then
		if HW.ReportCasts then HW:ReportCasts() end

	elseif cmd == "spells" then
		if HW.ReportSpells then HW:ReportSpells() end

	elseif cmd == "rows" or cmd == "rings" then
		if HW.ReportRows then HW:ReportRows() end

	elseif cmd == "rank" then
		local target = rest:match("^ignore%s+(.+)$")
		if target then
			HW.db.rankIgnore = HW.db.rankIgnore or {}
			HW.db.rankIgnore[target:lower()] = true
			HW:Print(("no longer warning about downranked |cffffd200%s|r."):format(target))
		else
			HW.db.rankWarnings = not HW.db.rankWarnings
			HW:Print("downrank warnings: " .. (HW.db.rankWarnings and "|cff9fd45aon|r" or "off"))
		end

	elseif cmd == "module" then
		local name, state = rest:match("^(%S+)%s*(%S*)$")
		if not name or name == "" then
			HW:Print("subsystems:")
			for _, m in ipairs(HW.MODULE_LIST) do
				HW:Print(("  %s: %s"):format(m, HW:ModuleEnabled(m) and "|cff9fd45aon|r" or "|cffff6060OFF|r"))
			end
			HW:Print("usage: /hunt module <name> on|off, then /reload")
		else
			local on = (state:lower() ~= "off")
			HW:SetModule(name, on)
			HW:Print(("%s is now %s -- /reload to apply."):format(name, on and "on" or "off"))
		end

	elseif cmd == "event" then
		local name, state = rest:match("^(%S+)%s*(%S*)$")
		if not name or name == "" then
			HW:Print("refused/skipped events:")
			local any = false
			for _, ev in ipairs((HW.db and HW.db.blockedEvents) or {}) do
				HW:Print("  " .. ev); any = true
			end
			if not any then HW:Print("  (none)") end
			HW:Print("usage: /hunt event <EVENT_NAME> on|off, then /reload")
		else
			local skip = (state:lower() == "off")
			HW:SetEventSkipped(name:upper(), skip)
			HW:Print(("%s will be %s -- /reload to apply."):format(
				name:upper(), skip and "skipped" or "registered"))
		end

	else
		HW:Print("|cfff2f59aconfig|r  |cfff2f59alock|r  |cfff2f59aunlock|r  |cfff2f59areset|r")
		HW:Print("|cfff2f59aspells|r what resolved  |cfff2f59acast|r why buttons may not fire  |cfff2f59adiag|r report")
		HW:Print("|cfff2f59arows|r tile state  |cfff2f59arank|r downrank warnings on/off")
		HW:Print("|cfff2f59abags|r every bag, what kind it is, and your ammo slot  |cfff2f59apet|r your pet's mood, and what it would eat next")
		HW:Print("|cfff2f59acasts|r your last few casts, as the client reported them")
		HW:Print("|cfff2f59astock|r keep your quiver/ammo pouch topped up from your bags, on/off")
		HW:Print("|cfff2f59abuy|r top up ammo at vendors, on/off  |cfff2f59ashow|r bring back spells you've hidden  |cfff2f59aupgrade|r put your highest ranks on your bars")
		HW:Print("|cfff2f59atrack|r target tracker on/off, |cfff2f59atrack|r and a spell name adds or removes one  |cfff2f59acheck|r what you're short of before a dungeon")
		HW:Print("One key can call, revive, feed or mend your pet: bind it in Key Bindings, under Huntwell.")
		HW:Print("Middle-click the medallion to use your best healing potion (or a Healthstone if you have none), or bind a key: Key Bindings, under Huntwell.")
	end
end
