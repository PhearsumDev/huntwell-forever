-- Huntwell - RankCheck.lua
-- Warns when you cast a lower rank than the one you know.
--
-- The classic vanilla trap: you train Rank 5, your action bar still holds
-- Rank 4, and nothing tells you. The addon's own tile buttons cast by name
-- so they always use your highest rank -- this is for everything else you
-- cast, from bars and macros.
--
-- Stays dormant if this client has no spell ranks at all. Cataclysm removed
-- them and Forever uses Cataclysm-era spell names, so that is a real
-- possibility; the spellbook scan decides rather than an assumption here.

local ADDON_NAME, HW = ...

local THROTTLE = 20   -- seconds between repeat warnings for the same spell
local lastWarned = {}

-------------------------------------------------
-- Cast inspection
-------------------------------------------------

local function spellNameFor(spellID)
	if C_Spell and C_Spell.GetSpellInfo then
		local ok, info = pcall(C_Spell.GetSpellInfo, spellID)
		if ok and info and info.name then return info.name end
	end
	return nil
end

local function spellRankFor(spellID)
	if C_Spell and C_Spell.GetSpellSubtext then
		local ok, sub = pcall(C_Spell.GetSpellSubtext, spellID)
		if ok and sub and sub ~= "" then return sub end
	end
	if type(_G.GetSpellSubtext) == "function" then
		local ok, sub = pcall(_G.GetSpellSubtext, spellID)
		if ok and sub and sub ~= "" then return sub end
	end
	return nil
end

-- Returns true only when we are reasonably sure this was a downrank, not
-- merely a spell whose ID does not match the spellbook entry for some
-- other reason.
function HW:IsDownrank(castID, known)
	local castRank = HW:Readable(spellRankFor(castID))
	if not known or not known.id then return false end
	if known.id == castID then return false end

	local castNum = HW:RankNumber(castRank)
	local knownNum = HW:RankNumber(known.rank)

	-- When both ranks are legible, trust the numbers.
	if castNum and knownNum then return castNum < knownNum end

	-- One of them has no rank to read. Plenty of effects share a spell's name
	-- under another ID, so a mismatch alone proves nothing.
	return false
end

-------------------------------------------------
-- Warning
-------------------------------------------------

local function warn(name, castRank, known)
	local now = GetTime()
	if lastWarned[name] and (now - lastWarned[name]) < THROTTLE then return end
	lastWarned[name] = now

	local castLabel = castRank or "a lower rank"
	local knownLabel = known.rank or "a higher rank"

	-- Huntwell's own tiles are supposed to cast your highest rank. If one
	-- of them just produced a downrank, that is this addon's bug, not a
	-- stale action bar, and the warning must say which.
	local fromTile = HW.lastClickAt and (now - HW.lastClickAt) < 2
		and HW.lastClickCast and HW.lastClickCast:lower() == name:lower()
	HW:Mark(("downrank:%s %s%s"):format(name, castLabel, fromTile and " (tile)" or ""))

	HW:Print(("|cffffd200downranked|r %s -- cast |cffff8080%s|r, you know |cff9fd45a%s|r%s"):format(
		name, castLabel, knownLabel,
		fromTile and "  |cffff6060(from a Huntwell tile -- please report)|r"
			or ". |cfff2f59a/hunt upgrade|r updates your bars."))

	if HW.db.rankWarnSound then
		pcall(function()
			if SOUNDKIT and SOUNDKIT.IG_QUEST_FAILED then
				PlaySound(SOUNDKIT.IG_QUEST_FAILED)
			end
		end)
	end
end

-------------------------------------------------
-- Init
-------------------------------------------------

function HW:InitRankCheck()
	if not HW.spellbook then HW:RefreshSpellbook() end
end

HW:On("UNIT_SPELLCAST_SUCCEEDED", function(self, unit, _, spellID)
	if unit ~= "player" then return end
	if not HW.db or not HW.db.rankWarnings then return end
	if not HW.hasRanks then return end

	-- Same trap as the cooldowns: during an encounter the cast's spell ID can
	-- arrive secret, and comparing it against the spellbook would throw on
	-- every cast. A downrank check we cannot perform is one we skip.
	spellID = HW:Readable(spellID)
	if not spellID then return end

	local name = HW:Readable(spellNameFor(spellID))
	if not name then return end
	if HW.db.rankIgnore and HW.db.rankIgnore[name:lower()] then return end

	local known = HW:HighestRankFor(name)
	if not known then return end

	local castRank = HW:Readable(spellRankFor(spellID))
	if HW:IsDownrank(spellID, known) then
		warn(name, castRank, known)
	end
end)

-- Training a new rank changes what counts as highest.
HW:On("SPELLS_CHANGED", function(self)
	if InCombatLockdown() then return end
	wipe(lastWarned)
end)
