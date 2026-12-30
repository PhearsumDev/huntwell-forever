-- Huntwell - Target.lua
-- Shows what your target is missing: Hunter's Mark, a sting, or any other
-- debuff you choose to track.
--
-- In combat the client hides a target's debuffs from addons, so Huntwell
-- doesn't try to read them. Each tile stands there crossed out for the whole
-- fight, and one of the game's own aura buttons, told which spells to
-- look for, lies exactly on top, lit up. The game shows that button when the debuff
-- is on and hides it when it goes, so the answer is always the game's own.
--
-- Only when that button can't be built does Huntwell work it out for
-- itself, from the aura IDs the client lists and from your own casts. Even
-- then a tile is never simply left out: an earlier build kept quiet when it
-- couldn't be sure, and so showed nothing at all in a real fight.

local ADDON_NAME, HW = ...

local TILE = 44
local GAP = 34
local POLL = 0.15              -- seconds between looks
local LANDS_WITHIN = 4         -- a shot in flight, then its debuff
local GIVE_UP_AFTER = 2        -- casts that left no debuff: immune, stop asking
local COVER = TILE * 1.2       -- hides the tile and its cross completely

-- Base ranks, for the client's own name for each spell. Any one of them
-- counts: a Hunter keeps one sting on a target at a time.
local BUILT_IN = {
	{ key = "mark", setting = "trackMark", label = "Hunter's Mark", color = { 0.90, 0.34, 0.26 }, anyones = true,
		spells = { { 1130, "Hunter's Mark" } } },
	{ key = "sting", setting = "trackSting", label = "Sting", pickLabel = "Any sting", color = { 0.45, 0.80, 0.30 },
		spells = { { 1978, "Serpent Sting" }, { 3043, "Scorpid Sting" }, { 3034, "Viper Sting" }, { 19386, "Wyvern Sting" } } },
}
-- Other casts that leave a debuff. Known so theirs isn't taken for a sting's.
local OTHERS = { { 5116, "Concussive Shot" }, { 2974, "Wing Clip" }, { 19503, "Scatter Shot" },
	{ 1513, "Scare Beast" }, { 20736, "Distracting Shot" }, { 19577, "Intimidation" },
	{ 19306, "Counterattack" }, { 1515, "Tame Beast", hidden = true } }
-- Never worth offering: no debuff, and always on.
local NEVER_OFFER = { { 75, "Auto Shot" } }

-- Every rank's spell ID, by base rank: the game's aura button matches on
-- these, not on names. Your own ranks and casts are added as they're seen.
local RANKS = {
	[1130] = { 14323, 14324, 14325 },
	[1978] = { 13549, 13550, 13551, 13552, 13553, 13554, 13555, 25295 },
	[3043] = { 14275, 14276, 14277 },
	[3034] = { 14279, 14280 },
	[19386] = { 24132, 24133, 24131, 24134, 24135 },
	[2974] = { 14267, 14268 },
	[1513] = { 14326, 14327 },
	[20736] = { 14274, 15629, 15630, 15631, 15632 },
	[19577] = { 24394 },       -- the stun it leaves
	[19306] = { 20909, 20910 },
}
-- Seconds each lasts, for when all there is to go on is your own cast.
local LASTS = { [1130] = 120, [1978] = 15, [3043] = 20, [3034] = 8, [19386] = 12 }
local LASTS_OTHERWISE = 8

local LIT = { 1, 0.80, 0.36 }  -- the glow of one that is on

local frame
local tiles = {}
local entries = {}             -- what is tracked, built from the settings
local leavesDebuff = {}        -- lower-case names of the casts worth following
local spellOf = {}             -- aura ID -> the spell's lower-case name, or "?" for
                               -- a side effect of something not followed
local flying = {}              -- { name, at, refresh } casts not yet accounted for
local seen, firstLook = {}, true   -- your IDs on this target
local fails = {}               -- spell name -> casts on this target that left nothing
local previewing = false       -- being moved: every tile shown, and draggable
local listState = "not tried yet"
local idsOf = {}               -- lower-case name -> { [spellID] = true }
local lasts = {}               -- lower-case name -> seconds
local castAt = {}              -- lower-case name -> when you last cast it on this target
local built = {}               -- how making the game's buttons went, for the log
local history, historyCount = {}, 0   -- what the tracker did in fights, ditto

-------------------------------------------------
-- What to track
-------------------------------------------------

local MAX_TILES = 8

-- Each entry has `names`: any of those debuffs satisfies it.
local detect                   -- set below

local function learn(name, id)
	local low = name:lower()
	local set = idsOf[low]
	if not set then set = {} idsOf[low] = set end
	if type(id) ~= "number" or set[id] then return false end
	set[id] = true
	return true
end

local function learnBase(name, id)
	learn(name, id)
	for _, rank in ipairs(RANKS[id] or {}) do learn(name, rank) end
	lasts[name:lower()] = LASTS[id]
end

function HW:RebuildTracked()
	wipe(entries) wipe(leavesDebuff)
	for _, o in ipairs(OTHERS) do learnBase(HW:SpellName(o[1], o[2]), o[1]) end
	for _, o in ipairs(OTHERS) do leavesDebuff[HW:SpellName(o[1], o[2]):lower()] = true end
	for _, def in ipairs(BUILT_IN) do
		local known
		local names = {}
		for _, sp in ipairs(def.spells) do
			local name = HW:SpellName(sp[1], sp[2])
			names[name:lower()] = true
			leavesDebuff[name:lower()] = true
			learnBase(name, sp[1])
			known = known or (HW:ResolveSpellName({ name = sp[2], id = sp[1] }) and name)
		end
		if known and HW.db[def.setting] then
			table.insert(entries, { key = def.key, label = #def.spells == 1 and known or def.label,
				spell = known, names = names, color = def.color, anyones = def.anyones })
		end
	end
	local extras = {}
	for low, name in pairs(HW.db.trackExtra) do
		if HW:HighestRankFor(name) then table.insert(extras, { low = low, name = name }) end
	end
	table.sort(extras, function(a, b) return a.low < b.low end)
	for _, x in ipairs(extras) do
		if #entries >= MAX_TILES then break end
		leavesDebuff[x.low] = true
		table.insert(entries, { key = x.low, label = x.name, spell = x.name, names = { [x.low] = true },
			color = { 0.55, 0.62, 0.86 } })
	end
	for i, e in ipairs(entries) do
		local t = tiles[i]
		if t then
			for name in pairs(e.names) do
				local mine = HW:HighestRankFor(name)
				learn(name, mine and mine.id)
			end
			local known = HW:HighestRankFor(e.spell)
			t.icon:SetTexture(HW:GetSpellIcon(known and known.id, e.spell))
			t.label:SetText(e.label)
			t.ringColor = e.color
			t.ring:SetVertexColor(e.color[1], e.color[2], e.color[3])
			detect(t, e)
		end
	end
end

-------------------------------------------------
-- The game's own aura buttons
-------------------------------------------------

local function step(what, ok, err)
	if #built < 24 then
		table.insert(built, what .. (ok and ": ok" or ": FAILED " .. tostring(err):sub(1, 160)))
	end
	return ok
end

local timeFormat, timeFailed
-- Nameplates show the same debuffs, so ours round the way they do: the
-- game's own round down, Plater's go to the nearest second.
local function platerRuns()
	local ok, on = pcall(function() return C_AddOns.IsAddOnLoaded("Plater") end)
	return ok and on and true or false
end

function HW:DebuffSeconds(left)
	return math.max(math.floor(left + (platerRuns() and 0.5 or 0)), 0)
end

local function secondsFormat()
	if timeFormat ~= nil then return timeFormat end
	timeFormat = false
	if platerRuns() then
		pcall(function()
			local f = C_StringUtil.CreateNumericRuleFormatter()
			f:AddBreakpoint({ threshold = 0, step = 1, format = "%d" })
			f:AddBreakpoint({ threshold = 60, format = "%dm", components = { { div = 60 } } })
			timeFormat = f
		end)
		if timeFormat then return timeFormat end
	end
	pcall(function()
		local f = C_StringUtil.CreateSecondsFormatter()
		f:SetDefaultAbbreviation(Enum.SecondsFormatterAbbreviation.OneLetter)
		f:SetStripIntervalWhitespace(Enum.SecondsFormatterIntervalWhitespace.Strip)
		f:SetMinInterval(Enum.SecondsFormatterInterval.Seconds)
		f:SetRounding(Enum.SecondsFormatterRounding.Truncate)
		f:SetDesiredUnitCount(1)
		timeFormat = f
	end)
	return timeFormat
end

-- Draws one button. The game calls this once as it makes each, and shuts
-- addons out of it afterwards, so everything is dressed before it's handed
-- over. Its background is solid, to hide the crossed-out tile
-- underneath.
local function dress(button)
	button:SetSize(COVER, COVER)       -- the game places these but doesn't size them
	pcall(button.EnableMouse, button, false)

	local glow = button:CreateTexture(nil, "BACKGROUND", nil, -2)
	glow:SetTexture(HW.MEDIA.glow)
	glow:SetBlendMode("ADD")
	glow:SetPoint("CENTER")
	glow:SetSize(TILE * 2.2, TILE * 2.2)
	glow:SetVertexColor(LIT[1], LIT[2], LIT[3], 0.9)

	local back = button:CreateTexture(nil, "BACKGROUND")
	back:SetAllPoints(button)
	back:SetTexture(HW.MEDIA.tilemask)
	back:SetVertexColor(0.05, 0.05, 0.04, 1)

	local icon = button:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("CENTER")
	icon:SetSize(TILE * 0.92, TILE * 0.92)
	if not (icon.SetMask and pcall(icon.SetMask, icon, HW.MEDIA.tilemask)) then
		icon:SetSize(TILE * 0.40, TILE * 0.40)
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	end

	local bezel = button:CreateTexture(nil, "OVERLAY", nil, 2)
	bezel:SetTexture(HW.MEDIA.tileframe)
	bezel:SetPoint("CENTER")
	bezel:SetSize(TILE * 1.14, TILE * 1.14)

	local ring = button:CreateTexture(nil, "OVERLAY", nil, 3)
	ring:SetTexture(HW.MEDIA.tileinlay)
	ring:SetPoint("CENTER")
	ring:SetSize(TILE * 1.14, TILE * 1.14)
	ring:SetVertexColor(LIT[1], LIT[2], LIT[3])

	local left = button:CreateFontString(nil, "OVERLAY", nil, 4)
	HW:SetFont(left, 15, "OUTLINE")
	left:SetPoint("CENTER")
	left:SetTextColor(1, 0.98, 0.90)

	button:SetIcon(icon)
	local format = secondsFormat()
	local ok, err = pcall(button.SetDurationText, button, left, format and { textFormatter = format } or {})
	if not ok and not timeFailed then
		timeFailed = true
		step("time left", false, err)
	end
end

local function idsFor(e)
	local ids = {}
	for name in pairs(e.names) do
		for id in pairs(idsOf[name] or {}) do ids[id] = true end
	end
	return ids
end

-- Points a tile's button at a spell, making it the first time. t.detector
-- is the game's button, or false when this client wouldn't make one.
function detect(t, e)
	if t.detector == false then return end
	local filter = e.anyones and "HARMFUL" or "HARMFUL|PLAYER"
	local ids = idsFor(e)
	local c = t.detector
	if c then
		local ok, err = pcall(function()
			c:SetAuraGroupFilterString("on", filter)
			c:SetAuraGroupCandidateFilters("on", { includeSpellIDs = ids })
			c:UpdateAllAuras()
		end)
		if not ok then step("change " .. e.label, false, err) end
		return
	end

	if C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.LoadAddOn
		and not C_AddOns.IsAddOnLoaded("Blizzard_AuraContainer") then
		pcall(C_AddOns.LoadAddOn, "Blizzard_AuraContainer")
	end
	local dressed, why = false, "never asked for a button"
	local ok, err = pcall(function()
		c = CreateFrame("AuraContainer", nil, t, "CustomAuraContainerTemplate")
		c:SetSize(1, 1)
		c:SetPoint("TOPLEFT", t, "CENTER", -COVER / 2, COVER / 2)
		c:SetFrameLevel(t:GetFrameLevel() + 12)
		c:AddAuraGroup("on", filter, {
			maxFrameCount = 1,
			candidateFilters = { includeSpellIDs = ids },
			layout = { elementWidth = COVER, elementHeight = COVER, elementSpacing = 0, lineSpacing = 0 },
			-- An error in here never reaches us otherwise: the game swallows it.
			initializeFrame = function(button)
				local fine, problem = pcall(dress, button)
				if fine then dressed = true else why = problem end
			end,
		})
		if not dressed then error(why, 0) end
		c:SetUnit("target")
		c:UpdateAllAuras()
	end)
	step("the game's button for " .. e.label, ok, err)
	if ok then
		t.detector = c
	else
		if c then pcall(c.Hide, c) end
		t.detector = false
	end
end

local function refreshDetectors()
	for _, t in ipairs(tiles) do
		if t.detector then pcall(t.detector.UpdateAllAuras, t.detector) end
	end
end

-------------------------------------------------
-- Reading the target
-------------------------------------------------

-- Aura IDs on the target, or nil if the client won't list them.
local function auraIDs(filter)
	local fn = C_UnitAuras and C_UnitAuras.GetUnitAuraInstanceIDs
	if type(fn) ~= "function" then listState = "no such function" return nil end
	local ok, list = pcall(fn, "target", filter)
	if not ok or type(list) ~= "table" then listState = "refused" return nil end
	local out = {}
	local okL = pcall(function()
		for _, id in ipairs(list) do
			local n = HW:Readable(id)
			if type(n) ~= "number" then error("secret") end
			table.insert(out, n)
		end
	end)
	if not okL then listState = "hidden" return nil end
	listState = "ok"
	return out
end

-- Name it outright if the client allows that.
local function readName(id)
	local fn = C_UnitAuras.GetAuraDataByAuraInstanceID
	if type(fn) ~= "function" then return nil end
	local ok, name = pcall(function()
		local aura = fn("target", id)
		return aura and (HW:Readable(aura.name))
	end)
	return ok and type(name) == "string" and name:lower() or nil
end

-- A yes-or-no question about a unit. An answer the client keeps to itself
-- counts as `otherwise`: not being told is no reason to show nothing.
local function ask(otherwise, fn, ...)
	if type(fn) ~= "function" then return otherwise end
	local ok, v = pcall(fn, ...)
	if not ok or (issecretvalue and issecretvalue(v)) then return otherwise end
	return v and true or false
end

local function say(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, v = pcall(fn, ...)
	if not ok then return nil end
	return (HW:Readable(v))
end

local TOUGH = { elite = true, rareelite = true, worldboss = true, boss = true }

-- Whether to show anything for this target, and if not, why not.
local function worthWatching()
	if not ask(false, _G.UnitExists, "target") then return false, "no target" end
	if not ask(true, _G.UnitCanAttack, "player", "target") then return false, "can't be attacked" end
	if ask(false, _G.UnitIsDead, "target") then return false, "dead" end
	if ask(false, _G.UnitIsTapDenied, "target") then return false, "someone else's" end
	if HW.db.trackElites and not TOUGH[say(_G.UnitClassification, "target") or ""] then return false, "not elite" end
	if InCombatLockdown() or ask(false, _G.UnitAffectingCombat, "player") then return true end
	-- Before the pull, only for things that would attack you: 1-3 is hostile.
	if HW.db.trackEarly and (say(_G.UnitReaction, "target", "player") or 9) <= 3 then return true end
	return false, "not in a fight"
end

local function newTarget()
	wipe(flying) wipe(seen) wipe(fails) wipe(castAt)
	firstLook = true
end

-- The cast a newly arrived ID belongs to: the oldest in flight, but a
-- refresh only if there is nothing else, since refreshing a debuff that is
-- already up normally keeps its ID.
local function claimCast()
	for _, wantRefresh in ipairs({ false, true }) do
		for i, c in ipairs(flying) do
			if c.refresh == wantRefresh then return table.remove(flying, i) end
		end
	end
end

-- entry key -> aura ID for what is on the target; and whether any of your
-- debuffs there is a mystery. nil when nothing can be read.
local function look()
	local mine = auraIDs("HARMFUL|PLAYER")
	if not mine then return nil end
	local now = GetTime()
	local on, mystery, present = {}, false, {}

	for _, id in ipairs(mine) do
		present[id] = true
		local name = readName(id)
		if name then
			spellOf[id] = name
			-- Seen by name: whatever was in flight for it has landed.
			for i = #flying, 1, -1 do
				if flying[i].name == name then table.remove(flying, i) end
			end
		elseif not spellOf[id] and not seen[id] and not firstLook then
			-- Watched it arrive: a cast still in flight, else a side effect
			-- of something we don't follow.
			local cast = claimCast()
			spellOf[id] = cast and cast.name or "?"
		end
		if not spellOf[id] then mystery = true end
	end
	for id in pairs(seen) do
		if not present[id] then spellOf[id] = nil end
	end
	seen, firstLook = present, false

	for _, e in ipairs(entries) do
		for id in pairs(present) do
			if spellOf[id] and e.names[spellOf[id]] then on[e.key] = id end
		end
		-- Another Hunter's Mark is as good as yours, when it can be read.
		if e.anyones and not on[e.key] then
			for _, id in ipairs(auraIDs("HARMFUL") or {}) do
				if not present[id] then
					spellOf[id] = readName(id) or spellOf[id]
					if spellOf[id] and e.names[spellOf[id]] then on[e.key] = id end
				end
			end
		end
	end

	-- A cast whose debuff never came: resisted, or the target is immune.
	-- Refreshing one that is already on makes no new ID, and is fine.
	local landed = {}
	for id in pairs(present) do
		if spellOf[id] then landed[spellOf[id]] = true fails[spellOf[id]] = nil end
	end
	for i = #flying, 1, -1 do
		local c = flying[i]
		if now - c.at > LANDS_WITHIN then
			table.remove(flying, i)
			if not landed[c.name] then fails[c.name] = (fails[c.name] or 0) + 1 end
		end
	end
	return on, mystery
end

HW:OnCast(function(event, spellID)
	if event ~= "SUCCEEDED" then return end
	local id = HW:Readable(spellID)
	local name = type(id) == "number" and HW.CastSpellName(id)
	name = name and name:lower()
	if not name or not leavesDebuff[name] then return end
	castAt[name] = GetTime()
	-- A rank nobody told us about: the game's button should know it too.
	if learn(name, id) then
		for i, e in ipairs(entries) do
			if e.names[name] and tiles[i] then detect(tiles[i], e) end
		end
	end
	local refresh = false
	for aura in pairs(seen) do
		if spellOf[aura] == name then refresh = true end
	end
	table.insert(flying, { name = name, at = GetTime(), refresh = refresh })
end)

-------------------------------------------------
-- Showing it
-------------------------------------------------

local function place(shown)
	for i, t in ipairs(shown) do
		t:ClearAllPoints()
		t:SetPoint("CENTER", frame, "CENTER", (i - (#shown + 1) / 2) * (TILE + GAP), 0)
	end
end

-- `missing` is dark with a cross. The lit look here is only for tiles
-- without a game button; with one, the button is what lights up.
local function setTile(t, missing, auraID)
	t.missing = missing
	t.cross:SetShown(missing)
	t.shade:SetShown(missing)
	if t.icon.SetDesaturated then pcall(t.icon.SetDesaturated, t.icon, missing) end
	local c = missing and { 0.45, 0.45, 0.45 } or LIT
	t.ring:SetVertexColor(c[1], c[2], c[3])
	t.glow:SetAlpha(missing and 0 or 0.9)
	if t.cooldown and t.auraID ~= auraID then
		t.auraID = auraID
		pcall(t.cooldown.Clear, t.cooldown)
		local get = C_UnitAuras and C_UnitAuras.GetAuraDuration
		if auraID and type(get) == "function" and t.cooldown.SetCooldownFromDurationObject then
			local ok, duration = pcall(get, "target", auraID)
			if ok and duration then pcall(t.cooldown.SetCooldownFromDurationObject, t.cooldown, duration, true) end
		end
	end
end

-- Without a game button: is it on, as far as we can tell? The aura ID if
-- one was matched, or true going by when you cast it.
local function workedOut(e, on)
	if on and on[e.key] then return on[e.key] end
	local now = GetTime()
	for name in pairs(e.names) do
		-- A readable list settles it, once the shot has had time to land.
		local good = on and LANDS_WITHIN or lasts[name] or LASTS_OTHERWISE
		if castAt[name] and now - castAt[name] < good then return true end
	end
	return false
end

-- Cast it repeatedly and nothing stuck. Only believed when every debuff of
-- yours on the target is accounted for.
local function immuneTo(e, on, mystery)
	if not on or mystery then return false end
	for id in pairs(seen) do
		if spellOf[id] == "?" then return false end
	end
	for name, n in pairs(fails) do
		if e.names[name] and n >= GIVE_UP_AFTER then return true end
	end
	return false
end

-- Kept for the log written at logout, so a fight that went wrong can be
-- looked into afterwards.
local function remember(why, shown)
	if not InCombatLockdown() or why == "no target" then return end
	local line = ("%s; showing %d of %d; debuff list %s"):format(why or "watching", shown, #entries, listState)
	if not history[line] then
		if historyCount >= 20 then return end
		historyCount = historyCount + 1
		history[line] = 0
	end
	history[line] = history[line] + 1
end

function HW:UpdateTracker()
	if not frame then return end
	local shown = {}
	if previewing then
		for i in ipairs(entries) do
			setTile(tiles[i], true)
			table.insert(shown, tiles[i])
		end
	elseif HW.db.trackTarget and #entries > 0 then
		local worth, why = worthWatching()
		local on, mystery
		if why ~= "no target" then on, mystery = look() end
		if worth then
			for i, e in ipairs(entries) do
				local t = tiles[i]
				if not immuneTo(e, on, mystery) then
					local up = not t.detector and workedOut(e, on)
					setTile(t, not up, type(up) == "number" and up or nil)
					table.insert(shown, t)
				end
			end
		end
		remember(why, #shown)
	end
	local want = {}
	for _, t in ipairs(shown) do want[t] = true end
	local changed = false
	for _, t in ipairs(tiles) do
		if t:IsShown() ~= (want[t] or false) then
			changed = true
			t:SetShown(want[t] or false)
		end
	end
	if changed then place(shown) end
	HW.trackerShown = shown
end

-- Moving it: settings step aside, the tiles all show and can be dragged,
-- and Done brings settings back. Showing them behind an open window, as an
-- earlier build did, left nothing to grab.
function HW:MoveTracker(on)
	if not frame then return end
	previewing = on and (#entries > 0 or (HW.db.trapTimers and HW:KnowsTraps())) or false
	HW.trackerMoving = previewing
	frame:EnableMouse(previewing)
	frame.hint:SetShown(previewing)
	frame.done:SetShown(previewing)
	HW:UpdateTracker()
	HW:UpdateTraps()
	return previewing
end

function HW:InitTracker()
	frame = CreateFrame("Frame", nil, UIParent)
	HW.trackerFrame = frame
	frame:SetSize(190, TILE + 34)
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(false)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function(self) if previewing then self:StartMoving() end end)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, relPoint, x, y = self:GetPoint()
		HW.db.trackPoint = { point, relPoint, x, y }
	end)
	local p = HW.db.trackPoint
	frame:SetPoint(p[1], UIParent, p[2], p[3], p[4])

	local hint = frame:CreateFontString(nil, "OVERLAY")
	HW:SetFont(hint, 11, "OUTLINE")
	hint:SetPoint("BOTTOM", frame, "TOP", 0, 2)
	hint:SetText("Drag to move")
	hint:Hide()
	frame.hint = hint

	local done = CreateFrame("Button", nil, frame)
	done:SetSize(90, 26)
	done:SetPoint("TOP", frame, "BOTTOM", 0, -4)
	local backing = done:CreateTexture(nil, "BACKGROUND")
	backing:SetAllPoints()
	backing:SetColorTexture(0.06, 0.06, 0.05, 0.92)
	local doneText = done:CreateFontString(nil, "OVERLAY")
	HW:SetFont(doneText, 13, "OUTLINE")
	doneText:SetPoint("CENTER")
	doneText:SetText("Done")
	done:SetScript("OnClick", function()
		HW:MoveTracker(false)
		HW:OpenConfigPage("tracker")
	end)
	done:Hide()
	frame.done = done

	for i = 1, MAX_TILES do
		local t = HW:CreateIconButton(frame, TILE, nil, { 1, 1, 1 })
		t:EnableMouse(false)
		t.glow:SetVertexColor(LIT[1], LIT[2], LIT[3])
		if t.iconMasked then t.shade:SetVertexColor(0, 0, 0, 0.30) end   -- still tell which spell it is
		local cross = t:CreateTexture(nil, "OVERLAY", nil, 5)
		cross:SetTexture(HW.MEDIA.cross)
		cross:SetPoint("CENTER")
		cross:SetSize(TILE * 1.1, TILE * 1.1)
		t.cross = cross
		local label = t:CreateFontString(nil, "OVERLAY")
		HW:SetFont(label, 12, "OUTLINE")
		label:SetPoint("TOP", t, "BOTTOM", 0, -8)
		t.label = label
		t:Hide()
		tiles[i] = t
	end
	HW.trackerTiles = tiles

	local since = 0
	frame:SetScript("OnUpdate", function(_, elapsed)
		since = since + elapsed
		if since < POLL then return end
		since = 0
		HW:UpdateTracker()
	end)
	HW:RebuildTracked()
end

-- A fight is no time to be arranging icons.
HW:On("PLAYER_REGEN_DISABLED", function() if previewing then HW:MoveTracker(false) end end)
HW:On("PLAYER_TARGET_CHANGED", function()
	newTarget()
	HW:UpdateTracker()
	refreshDetectors()
end)
HW:On("SPELLS_CHANGED", function() HW:After(0.5, function() HW:RefreshSpellbook() HW:RebuildTracked() end) end)

-------------------------------------------------
-- Choosing what to track
-------------------------------------------------

local function harmful(id)
	local fn = C_Spell and C_Spell.IsSpellHarmful
	if type(fn) ~= "function" then return true end      -- can't tell: offer it
	local ok, yes = pcall(fn, id)
	return ok and yes == true
end

-- Everything that could be tracked, from the spellbook: first what is known
-- to leave a debuff, then the rest of what can be cast on an enemy.
-- Each: { label, id, on = function, set = function(on) }.
function HW:TrackChoices()
	local debuffs, rest, isDebuff = {}, {}, {}
	HW:RefreshSpellbook()

	local function extra(entry)
		local low = entry.name:lower()
		return { label = entry.name, id = entry.id, low = low,
			on = function() return HW.db.trackExtra[low] ~= nil end,
			set = function(v) HW.db.trackExtra[low] = v and entry.name or nil end }
	end

	local top = {}
	for _, def in ipairs(BUILT_IN) do
		local first
		local each = {}
		for _, sp in ipairs(def.spells) do
			local name = HW:SpellName(sp[1], sp[2])
			isDebuff[name:lower()] = true
			local known = HW:ResolveSpellName({ name = sp[2], id = sp[1] }) and HW:HighestRankFor(name)
			if known then
				first = first or known
				if #def.spells > 1 then table.insert(each, extra(known)) end
			end
		end
		-- A sting can be picked by itself too, once there is more than one
		-- to choose between. One already picked stays, so it can be undone.
		for _, c in ipairs(each) do
			if #each > 1 or c.on() then table.insert(debuffs, c) end
		end
		if first then
			table.insert(top, { label = def.pickLabel or first.name, id = first.id, low = first.name:lower(),
				on = function() return HW.db[def.setting] end,
				set = function(v) HW.db[def.setting] = v and true or false end })
		end
	end
	for _, o in ipairs(OTHERS) do
		local name = HW:SpellName(o[1], o[2])
		isDebuff[name:lower()] = true
		local known = not o.hidden and HW:HighestRankFor(name)
		if known then table.insert(debuffs, extra(known)) end
	end
	for _, o in ipairs(NEVER_OFFER) do isDebuff[HW:SpellName(o[1], o[2]):lower()] = true end
	for _, entry in ipairs(HW.spellbook or {}) do
		if not isDebuff[entry.name:lower()] and entry.id and harmful(entry.id) then
			table.insert(rest, extra(entry))
		end
	end
	local byName = function(a, b) return a.label < b.label end
	table.sort(debuffs, byName) table.sort(rest, byName)
	for i, c in ipairs(top) do table.insert(debuffs, i, c) end
	return debuffs, rest
end

function HW:TrackedCount() return #entries, MAX_TILES end

-- Ticks or unticks one choice. False, and why, when there's no room.
function HW:SetTracked(choice, on)
	if on and not choice.on() and #entries >= MAX_TILES then
		return false, ("That's all %d. Untick one first."):format(MAX_TILES)
	end
	choice.set(on)
	-- Picking something is asking for the tracker.
	if on then HW.db.trackTarget = true end
	HW:RebuildTracked()
	HW:UpdateTracker()
	if HW.RefreshConfig then HW:RefreshConfig() end
	return true
end

-- "/hunt track" switches it on or off; "/hunt track <spell>" adds or
-- removes one by name.
function HW:TrackCommand(which)
	which = (which or ""):lower()
	if which == "" then
		HW.db.trackTarget = not HW.db.trackTarget
		HW:Print("target tracker: " .. (HW.db.trackTarget and "|cff9fd45aon|r" or "off"))
		HW:UpdateTracker()
		if HW.RefreshConfig then HW:RefreshConfig() end
		return
	end
	local debuffs, rest = HW:TrackChoices()
	for _, list in ipairs({ debuffs, rest }) do
		for _, c in ipairs(list) do
			if c.label:lower() == which then
				local on = not c.on()
				local ok, why = HW:SetTracked(c, on)
				HW:Print(ok and ((on and "tracking " or "no longer tracking ") .. c.label .. ".") or why)
				return
			end
		end
	end
	HW:Print("you don't have a spell called \"" .. which .. "\" that works on enemies.")
end

-- For /hunt diag, and for the log written at logout.
function HW:TrackerReport()
	local names, own = {}, 0
	for i, e in ipairs(entries) do
		table.insert(names, e.label)
		if tiles[i] and tiles[i].detector then own = own + 1 end
	end
	local _, why = worthWatching()
	return ("%s; tracking %s; game's own buttons: %d of %d; right now: %s; target debuff list: %s"):format(
		HW.db.trackTarget and "on" or "off", #names > 0 and table.concat(names, ", ") or "nothing you know yet",
		own, #entries, why or "watching", listState)
end

function HW:TrackerLog()
	local log = { report = HW:TrackerReport(), built = {}, fights = {} }
	for i, line in ipairs(built) do log.built[i] = line end
	for line, n in pairs(history) do table.insert(log.fights, ("%dx %s"):format(n, line)) end
	table.sort(log.fights)
	return log
end
