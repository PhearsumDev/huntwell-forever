-- Huntwell - Casts.lua
-- A short log of the player's own casts.
--
-- The combat log is closed on this client, so anything that needs to know
-- "what did I just cast" is built on the player's own cast events. Features
-- hook in with HW:OnCast(fn): fn(event, spellID, castGUID) runs for every
-- cast, after it is logged. /hunt casts shows the log, which is how most
-- "it didn't fire" bugs get solved. Any value may arrive secret.

local ADDON_NAME, HW = ...

local CAST_LOG_MAX = 12
HW.castLog = {}

function HW.CastSpellName(spellID)
	if C_Spell and C_Spell.GetSpellInfo then
		local ok, info = pcall(C_Spell.GetSpellInfo, spellID)
		if ok and info and info.name then return (HW:Readable(info.name)) end
	end
	return nil
end

local function describeValue(v)
	if type(v) == "nil" then return "nil" end
	local readable, ok = HW:Readable(v)
	if not ok then return "secret " .. type(v) end
	return tostring(readable)
end

local function logCast(event, spellID, target)
	local id = HW:Readable(spellID)
	table.insert(HW.castLog, 1, {
		event = event,
		at = GetTime(),
		spellID = describeValue(spellID),
		name = (type(id) == "number" and HW.CastSpellName(id)) or "?",
		target = (event == "SENT") and describeValue(target) or nil,
	})
	HW.castLog[CAST_LOG_MAX + 1] = nil
end

local listeners = {}
function HW:OnCast(fn) table.insert(listeners, fn) end

local function notify(event, spellID, castGUID)
	for _, fn in ipairs(listeners) do
		local ok, err = pcall(fn, event, spellID, castGUID)
		if not ok then HW:Print("|cffff6060cast listener error|r: " .. tostring(err)) end
	end
end

HW:On("UNIT_SPELLCAST_SENT", function(self, unit, target, castGUID, spellID)
	if unit ~= "player" then return end
	logCast("SENT", spellID, target)
	notify("SENT", spellID, castGUID)
end)

for _, ev in ipairs({ "SUCCEEDED", "CHANNEL_START", "FAILED", "INTERRUPTED" }) do
	HW:On("UNIT_SPELLCAST_" .. ev, function(self, unit, castGUID, spellID)
		if unit ~= "player" then return end
		logCast(ev, spellID)
		notify(ev, spellID, castGUID)
	end)
end

function HW:ReportCasts()
	if #HW.castLog == 0 then
		HW:Print("no casts seen yet this session.")
		return
	end
	HW:Print("your last casts, newest first:")
	for i = 1, math.min(8, #HW.castLog) do
		local c = HW.castLog[i]
		HW:Print(("  %s %s (%s)%s"):format(c.event, c.name, c.spellID,
			c.target and ("  target=" .. c.target) or ""))
	end
end
