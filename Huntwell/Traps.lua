-- Huntwell - Traps.lua
-- How long the traps you've laid have left, and once one has gone off, how
-- long its freeze or ice has.
--
-- A trap waits for one minute, and Forever lets you have one Fire and one
-- Frost trap out at a time, so there is a tile for each. The clock starts
-- from your own cast, which addons can always see.
--
-- A trap going off isn't announced as such, but the game updates that trap
-- spell's cooldown as it goes, in a fight too and at any distance:
-- SPELL_UPDATE_COOLDOWN with the trap's spell ID. The same event comes as a
-- trap is laid, so one next to a cast of the same school doesn't count.
--
-- How long a freeze lasts goes by the trap's rank and the Clever Traps
-- talent. A mob breaking out early shows as one of your own auras fading:
-- which one is hidden, so another buff running out then ends the count too.
--
-- Nedyar worked these signals out for Hunter Trap Timer; the code is our own.

local ADDON_NAME, HW = ...

local LASTS = 60
local TILE, GAP = 44, 34               -- as the target tracker's
local HURRY = 10                       -- seconds left when the count turns red
local POLL = 0.1
local LAYING = 0.5                     -- cooldown updates this soon after the cast are it being laid
local SURE_AFTER = 0.4                 -- wait this long for a new cast to explain the update
local FROZEN = 1324500                 -- the client updates this one as a Freezing Trap catches something


-- What's left behind, by trap rank, in seconds.
local FREEZE = { [1499] = 10, [14310] = 15, [14311] = 20 }
local ICE = 30                         -- Frost Trap's patch on the ground
local ENDING = 3                       -- seconds left when that count turns red
local CLEVER_TRAPS, CLEVER_EACH = 19239, 0.15

local SCHOOLS = {
	{ key = "frost", color = { 0.45, 0.70, 1.00 },
		spells = { { 1499, "Freezing Trap" }, { 13809, "Frost Trap" } } },
	{ key = "fire", color = { 1.00, 0.55, 0.25 },
		spells = { { 13795, "Immolation Trap" }, { 13813, "Explosive Trap" } } },
}

local tiles = {}                       -- by school key
local out = {}                         -- school key -> { name, id, started, ends, goneAt }
local after = {}                       -- school key -> { name, id, started, ends, label }
local lastSent = {}                    -- school key -> when a trap of it was last cast
local frozenAt = -100
local aspectAt = -100                  -- swapping Aspects fades one too
local lastGone = "none yet"            -- for the log
local story = {}                       -- what the client said while a trap was out

local function note(text)
	table.insert(story, 1, text)
	story[25] = nil
end

local function noteFor(trap, text)
	note(("%s +%.1fs%s: %s"):format(trap.name, GetTime() - trap.started,
		InCombatLockdown() and " (fighting)" or "", text))
end

local function schoolOf(name)
	for _, s in ipairs(SCHOOLS) do
		for _, sp in ipairs(s.spells) do
			if HW:IsSpell(name, sp[1], sp[2]) then return s.key end
		end
	end
end

function HW:KnowsTraps()
	for _, s in ipairs(SCHOOLS) do
		for _, sp in ipairs(s.spells) do
			if HW:HighestRankFor(HW:SpellName(sp[1], sp[2])) then return true end
		end
	end
	return false
end

-------------------------------------------------
-- Going off
-------------------------------------------------

-- Whether the update that came at trap.goneAt was the trap going.
local function sprung(school, trap, now)
	if not trap.goneAt then return false end
	if trap.freezes and math.abs(frozenAt - trap.goneAt) <= LAYING then return true end
	if now - trap.goneAt < SURE_AFTER then return false end
	if (lastSent[school] or -100) >= trap.goneAt - SURE_AFTER then
		noteFor(trap, "that was a new cast, still out")
		trap.goneAt = nil
		return false
	end
	return true
end

-- Ranks of Clever Traps, each making freezes and ice last longer.
local cleverNode
local function cleverRank()
	local config
	local spec = C_SpecializationInfo
	if spec and spec.GetActiveSpecGroup and spec.GetCombatConfigIDForSpecGroup then
		config = spec.GetCombatConfigIDForSpecGroup(spec.GetActiveSpecGroup())
	end
	config = config or C_ClassTalents.GetActiveConfigID()
	if not cleverNode then
		for _, tree in ipairs(C_Traits.GetConfigInfo(config).treeIDs) do
			for _, node in ipairs(C_Traits.GetTreeNodes(tree)) do
				for _, entry in ipairs(C_Traits.GetNodeInfo(config, node).entryIDs or {}) do
					local info = C_Traits.GetEntryInfo(config, entry)
					local def = info and info.definitionID and C_Traits.GetDefinitionInfo(info.definitionID)
					if def and def.spellID == CLEVER_TRAPS then cleverNode = node end
				end
			end
		end
	end
	return cleverNode and C_Traits.GetNodeInfo(config, cleverNode).activeRank or 0
end

local function longer()
	local ok, rank = pcall(cleverRank)
	return 1 + CLEVER_EACH * (ok and tonumber((HW:Readable(rank))) or 0)
end

-- What the trap leaves behind, if it's the frost kind and caught something.
local function leaveBehind(school, trap)
	if school ~= "frost" then return end
	local lasts, label
	if trap.freezes then
		if math.abs(frozenAt - trap.goneAt) > LAYING then return end   -- resisted
		lasts, label = FREEZE[trap.id] or 20, "Frozen"
	elseif trap.fighting then
		lasts, label = ICE, "Ice"
	else
		return                             -- out of a fight, it was only taken away
	end
	lasts = lasts * longer()
	after[school] = { name = trap.name, id = trap.id, started = trap.goneAt,
		ends = trap.goneAt + lasts, label = label, freeze = trap.freezes }
	noteFor(after[school], ("%s for %.1fs"):format(label:lower(), lasts))
end

-------------------------------------------------
-- Drawing
-------------------------------------------------

local function preview() return HW.trackerMoving and HW.db.trapTimers and HW:KnowsTraps() end

function HW:UpdateTraps()
	if not HW.trackerFrame or not next(tiles) then return end
	local now = GetTime()
	local shown = {}
	for _, s in ipairs(SCHOOLS) do
		local t, trap = tiles[s.key], out[s.key]
		if trap then
			local gone = sprung(s.key, trap, now)
			if gone or now >= trap.ends then
				noteFor(trap, gone and "went off" or "ran out")
				lastGone = gone and "seen going off" or "counted to the end"
				if gone then leaveBehind(s.key, trap) end
				out[s.key], trap = nil, nil
			end
		end
		local rest = after[s.key]
		if rest and now >= rest.ends then
			noteFor(rest, "over")
			after[s.key], rest = nil, nil
		end
		local name, left, label
		if preview() then
			name, left = HW:SpellName(s.spells[1][1], s.spells[1][2]), 42
		elseif trap and HW.db.trapTimers then
			name, left = trap.name, trap.ends - now
		elseif rest and HW.db.trapTimers then
			name, left, label = rest.name, rest.ends - now, rest.label
		end
		if name then
			local shows = name .. (label or "")
			if t.shows ~= shows then
				t.shows = shows
				local known = HW:HighestRankFor(name)
				t.icon:SetTexture(HW:GetSpellIcon((trap and trap.id) or (known and known.id) or s.spells[1][1], name))
				t.label:SetText(label or (name:gsub(" Trap$", "")))   -- two full names side by side collide
			end
			t.time:SetText(tostring(label and HW:DebuffSeconds(left) or math.ceil(left)))
			if left <= (label and ENDING or HURRY) then t.time:SetTextColor(1, 0.40, 0.30)
			elseif label then t.time:SetTextColor(0.62, 0.88, 1)
			else t.time:SetTextColor(1, 0.98, 0.90) end
			table.insert(shown, t)
		end
		t:SetShown(name ~= nil)
	end
	-- To the right of the target's icons, so those never shift in a fight.
	local beside = HW.trackerShown and #HW.trackerShown or 0
	for i, t in ipairs(shown) do
		local at = beside > 0 and (beside + 1) / 2 + i - 1 or i - (#shown + 1) / 2
		if t.at ~= at then
			t.at = at
			t:ClearAllPoints()
			t:SetPoint("CENTER", HW.trackerFrame, "CENTER", at * (TILE + GAP), 0)
		end
	end
	HW.trapsShown = shown
end

function HW:InitTraps()
	if not HW.trackerFrame then return end
	for _, s in ipairs(SCHOOLS) do
		local t = HW:CreateIconButton(HW.trackerFrame, TILE, nil, s.color)
		t:EnableMouse(false)
		t.glow:SetAlpha(0.7)
		local time = t:CreateFontString(nil, "OVERLAY", nil, 6)
		HW:SetFont(time, 15, "OUTLINE")
		time:SetPoint("CENTER")
		t.time = time
		local label = t:CreateFontString(nil, "OVERLAY")
		HW:SetFont(label, 12, "OUTLINE")
		label:SetPoint("TOP", t, "BOTTOM", 0, -8)
		label:SetWidth(TILE + GAP - 4)
		label:SetWordWrap(false)
		t.label = label
		t:Hide()
		tiles[s.key] = t
	end
	local ticker = CreateFrame("Frame", nil, HW.trackerFrame)
	local since = 0
	ticker:SetScript("OnUpdate", function(_, elapsed)
		since = since + elapsed
		if since < POLL then return end
		since = 0
		HW:UpdateTraps()
	end)
	HW.trapTicker = ticker
end

function HW:TrapReport()
	return ("%s; last trap: %s"):format(HW.db.trapTimers and "on" or "off", lastGone)
end
function HW:TrapStory() return story end

local function isAspect(name)
	for _, a in ipairs({ { 13165, "Aspect of the Hawk" }, { 13163, "Aspect of the Monkey" },
		{ 5118, "Aspect of the Cheetah" }, { 13159, "Aspect of the Pack" }, { 13161, "Aspect of the Beast" },
		{ 20043, "Aspect of the Wild" }, { 34074, "Aspect of the Viper" } }) do
		if HW:IsSpell(name, a[1], a[2]) then return true end
	end
	return false
end

-- The client only reports auras fading once it's told whose to report.
-- Blizzard's combat text does that when it's on; if nothing has, we do.
local function watchFades()
	local api = C_CombatText
	if not (api and api.GetActiveUnit and api.SetActiveUnit) then return end
	local ok, unit = pcall(api.GetActiveUnit)
	if not ok then return end
	local u, seen = HW:Readable(unit)
	if type(unit) == "nil" or (seen and u == "") then pcall(api.SetActiveUnit, "player") end
end

HW:OnCast(function(event, spellID)
	if event ~= "SUCCEEDED" and event ~= "SENT" then return end
	local id = HW:Readable(spellID)
	local name = type(id) == "number" and HW.CastSpellName(id)
	if name and event == "SUCCEEDED" and isAspect(name) then aspectAt = GetTime() end
	local school = name and schoolOf(name)
	if not school then return end
	local now = GetTime()
	if event == "SENT" then lastSent[school] = now return end
	local trap = { name = name, id = id, started = now, ends = now + LASTS,
		freezes = HW:IsSpell(name, 1499, "Freezing Trap") }
	out[school] = trap
	after[school] = nil
	noteFor(trap, "laid")
	watchFades()
	HW:UpdateTraps()
end)

HW:On("SPELL_UPDATE_COOLDOWN", function(_, spellID)
	if not next(out) then return end
	local id = HW:Readable(spellID)
	if type(id) ~= "number" then return end
	local now = GetTime()
	if id == FROZEN then
		frozenAt = now
		for _, trap in pairs(out) do
			if trap.freezes then noteFor(trap, "something froze") end
		end
	end
	for _, trap in pairs(out) do
		if trap.id == id then
			noteFor(trap, "cooldown update")
			if not trap.goneAt and now - trap.started >= LAYING then
				trap.goneAt, trap.fighting = now, InCombatLockdown() and true or false
			end
		end
	end
end)

HW:On("COMBAT_TEXT_UPDATE", function(_, kind)
	local f = after.frost
	if not (f and f.freeze) or HW:Readable(kind) ~= "SPELL_AURA_END" then return end
	local now = GetTime()
	if now - f.started < 0.3 then return end
	noteFor(f, "one of your auras faded")
	-- The cast behind an Aspect swap can come just after the fade.
	HW:After(0.2, function()
		if after.frost ~= f or math.abs(aspectAt - now) < 0.5 then return end
		noteFor(f, "broke out")
		after.frost = nil
		HW:UpdateTraps()
	end)
end)

-- Traps don't follow you through a loading screen.
HW:On("PLAYER_ENTERING_WORLD", function()
	wipe(out)
	wipe(after)
	HW:UpdateTraps()
end)
