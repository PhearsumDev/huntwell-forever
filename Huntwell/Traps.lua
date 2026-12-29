-- Huntwell - Traps.lua
-- How long the traps you've laid have left.
--
-- A trap waits for one minute, and Forever lets you have one Fire and one
-- Frost trap out at a time, so there is a tile for each. The clock starts
-- from your own cast, which addons can always see.
--
-- What the client doesn't announce is a trap going off. If it keeps traps
-- in its totem slots, the slot emptying says so and the tile goes at once;
-- if it doesn't, the tile counts out the full minute. /hunt diag and the
-- log written at logout say which of the two this client does.

local ADDON_NAME, HW = ...

local LASTS = 60
local TILE, GAP = 44, 34               -- as the target tracker's
local HURRY = 10                       -- seconds left when the count turns red
local POLL = 0.1
local MATCH_WITHIN = 2                 -- a slot that filled this near the cast is the trap

local SCHOOLS = {
	{ key = "frost", color = { 0.45, 0.70, 1.00 },
		spells = { { 1499, "Freezing Trap" }, { 13809, "Frost Trap" } } },
	{ key = "fire", color = { 1.00, 0.55, 0.25 },
		spells = { { 13795, "Immolation Trap" }, { 13813, "Explosive Trap" } } },
}

local tiles = {}                       -- by school key
local out = {}                         -- school key -> { name, id, started, ends, slot }
local slotsUsed = "no trap laid yet"   -- for the log

local function readable(fn, ...)
	if type(fn) ~= "function" then return nil end
	local r = { pcall(fn, ...) }
	if not r[1] then return nil end
	local v = {}
	for i = 2, 8 do v[i - 1] = (HW:Readable(r[i])) end
	return v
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
-- The client's totem slots
-------------------------------------------------

local function slotCount()
	local n = readable(_G.GetNumTotemSlots)
	return n and tonumber(n[1]) or tonumber(_G.MAX_TOTEMS) or 4
end

-- The slot a trap went into, if it went into one.
local function findSlot(trap)
	for slot = 1, slotCount() do
		local v = readable(_G.GetTotemInfo, slot)
		if v and v[1] == true and (v[7] == trap.id or v[2] == trap.name
			or (type(v[3]) == "number" and v[3] > 0 and math.abs(v[3] - trap.started) < MATCH_WITHIN)) then
			trap.slot = slot
			if type(v[3]) == "number" and type(v[4]) == "number" and v[3] > 0 and v[4] > 0 then
				trap.ends = v[3] + v[4]
			end
			slotsUsed = "yes: slot " .. slot
			return true
		end
	end
	slotsUsed = "no: a trap sprung early still counts down"
	return false
end

-- Only a slot that is readably empty counts as gone.
local function sprung(trap)
	if not trap.slot then return false end
	local v = readable(_G.GetTotemInfo, trap.slot)
	return v ~= nil and v[1] == false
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
		if trap and (now >= trap.ends or sprung(trap)) then
			out[s.key], trap = nil, nil
		end
		local name, left
		if preview() then
			name, left = HW:SpellName(s.spells[1][1], s.spells[1][2]), 42
		elseif trap and HW.db.trapTimers then
			name, left = trap.name, trap.ends - now
		end
		if name then
			if t.shows ~= name then
				t.shows = name
				local known = HW:HighestRankFor(name)
				t.icon:SetTexture(HW:GetSpellIcon((trap and trap.id) or (known and known.id) or s.spells[1][1], name))
				t.label:SetText((name:gsub(" Trap$", "")))   -- two full names side by side collide
			end
			t.time:SetText(tostring(math.ceil(left)))
			if left <= HURRY then t.time:SetTextColor(1, 0.40, 0.30) else t.time:SetTextColor(1, 0.98, 0.90) end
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
	return ("%s; client keeps traps in totem slots: %s"):format(HW.db.trapTimers and "on" or "off", slotsUsed)
end

HW:OnCast(function(event, spellID)
	if event ~= "SUCCEEDED" then return end
	local id = HW:Readable(spellID)
	local name = type(id) == "number" and HW.CastSpellName(id)
	local school = name and schoolOf(name)
	if not school then return end
	local now = GetTime()
	local trap = { name = name, id = id, started = now, ends = now + LASTS }
	out[school] = trap
	HW:UpdateTraps()
	-- The slot can fill a moment after the cast.
	HW:After(0.5, function()
		if out[school] ~= trap or findSlot(trap) then return end
		HW:After(1, function() if out[school] == trap then findSlot(trap) end end)
	end)
end)

-- Traps don't follow you through a loading screen.
HW:On("PLAYER_ENTERING_WORLD", function()
	wipe(out)
	HW:UpdateTraps()
end)
HW:On("PLAYER_TOTEM_UPDATE", function() HW:UpdateTraps() end)
