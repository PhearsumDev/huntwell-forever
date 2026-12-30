-- Huntwell - Diagnostics.lua
--
-- What this client permits was measured rather than guessed, and the
-- findings are recorded in the README. What remains here is the small
-- amount worth keeping:
--
--   * a reporter, so a blocked action names itself instead of being a
--     mystery dialog
--   * /hunt retest, which re-runs the two checks that matter on a future
--     build: can we register the combat log, and can we read auras in
--     combat. Forever is in beta; both may change.
--   * /hunt diag, a copyable report
--
-- Everything also lands in SavedVariables, written at logout. That file is
-- the main channel for finding out what this client actually has: the
-- spellbook, bag and pet snapshots are taken silently at login and again
-- at logout, so they are on disk whether or not anyone ran a command.

local ADDON_NAME, HW = ...

-------------------------------------------------
-- Timer helper
-------------------------------------------------

local pending = {}
local timerFrame = CreateFrame("Frame")
timerFrame:Hide()
timerFrame:SetScript("OnUpdate", function(self, elapsed)
	for i = #pending, 1, -1 do
		local t = pending[i]
		t.left = t.left - elapsed
		if t.left <= 0 then
			table.remove(pending, i)
			pcall(t.fn)
		end
	end
	if #pending == 0 then self:Hide() end
end)

function HW:After(seconds, fn)
	if C_Timer and C_Timer.After then
		C_Timer.After(seconds, fn)
	else
		table.insert(pending, { left = seconds, fn = fn })
		timerFrame:Show()
	end
end

-------------------------------------------------
-- Block reporting (Core records; we present)
-------------------------------------------------

function HW:OnBlockRecorded(rec)
	-- ADDON_ACTION_BLOCKED fires for every addon in the session, not just
	-- this one. Announcing other addons' problems makes this addon a
	-- nuisance and, with a sibling addon built from the same code
	-- installed, meant every block was reported twice -- once by the addon
	-- that caused it and once by the one watching. Still recorded for
	-- /hunt diag; just not narrated.
	if not rec.mine then
		HW:SaveDiagnostic()
		return
	end


	local colour = "|cffff6060"
	if rec.event then
		HW:Print(("%s%s|r registering |cffffd200%s|r -- this client refuses that event."):format(
			colour, rec.kind, rec.event))
	else
		HW:Print(("%s%s|r on |cffffd200%s|r  (addon: %s, just after: %s)"):format(
			colour, rec.kind, rec.func, rec.addon, rec.crumb))
	end

	-- A refused item move or swipe would otherwise be refused again on
	-- every bag update or cooldown. Switch the feature off instead.
	local feature = HW.FeatureForBlock and HW:FeatureForBlock(rec)
	if feature and not HW:FeatureBlocked(feature) then
		HW:BlockFeature(feature)
		rec.feature = feature
		HW:Print(("this client won't let addons do that, so I've turned off |cffffd200%s|r until the next client update."):format(
			HW.GUARDED_FEATURES[feature].label))
	end

	HW:SaveDiagnostic()

	if not HW.diagHintShown then
		HW.diagHintShown = true
		HW:Print("run |cfff2f59a/hunt diag|r for a copyable report.")
	end
end

-------------------------------------------------
-- Describe / try
-------------------------------------------------

local function describe(value)
	local t = type(value)
	if value == nil then return "nil" end
	if t == "table" then
		local bits = {}
		for _, key in ipairs({ "name", "spellId", "duration", "expirationTime", "applications" }) do
			if value[key] ~= nil then
				table.insert(bits, key .. "=" .. tostring(value[key]))
			end
		end
		if #bits > 0 then return "table{" .. table.concat(bits, " ") .. "}" end
		return "table(" .. tostring(#value) .. " entries)"
	end
	if t == "function" then return "function" end
	return tostring(value)
end

local function tryAPI(label, fn)
	local ok, result = pcall(fn)
	if not ok then
		return { name = label, ok = false, value = "ERROR: " .. tostring(result) }
	end
	return { name = label, ok = true, value = describe(result) }
end

-------------------------------------------------
-- Retest
-------------------------------------------------
-- Two questions decide whether sting tracking and proc alerts are possible:
-- is the combat log registrable, and does aura data stay readable in
-- combat. Everything else follows from those.

local function auraBattery()
	local out = {}
	local function t(label, fn)
		local r = tryAPI(label, fn)
		r.combat = InCombatLockdown() and true or false
		table.insert(out, r)
	end

	t("GetPlayerAuraBySpellID(13165 Aspect of the Hawk)", function()
		return C_UnitAuras.GetPlayerAuraBySpellID(13165)
	end)
	t("GetAuraDataBySpellName(player, Aspect of the Hawk, HELPFUL)", function()
		return C_UnitAuras.GetAuraDataBySpellName("player", "Aspect of the Hawk", "HELPFUL")
	end)
	t("GetUnitAuraBySpellID(target, 1130 Hunter's Mark)", function()
		return C_UnitAuras.GetUnitAuraBySpellID("target", 1130)
	end)
	t("GetAuraDataByIndex(target,1,HARMFUL)", function()
		return C_UnitAuras.GetAuraDataByIndex("target", 1, "HARMFUL")
	end)
	t("GetBuffDataByIndex(player,1)", function()
		return C_UnitAuras.GetBuffDataByIndex("player", 1)
	end)
	t("C_Spell.GetSpellCooldown(5384 Feign Death)", function()
		local cd = C_Spell.GetSpellCooldown(5384)
		return cd and cd.duration
	end)

	return out
end

function HW:Retest()
	local combat = InCombatLockdown() and true or false
	HW:Print(("retest (|cffffd200%s|r)"):format(combat and "IN COMBAT" or "out of combat"))

	-- 1. Is the combat log registrable again?
	local scratch = CreateFrame("Frame")
	local before = #HW.blockRecords
	HW:Mark("retest:COMBAT_LOG_EVENT_UNFILTERED")
	local registered = pcall(scratch.RegisterEvent, scratch, "COMBAT_LOG_EVENT_UNFILTERED")

	HW:After(1.2, function()
		local combatLogOk = registered and (#HW.blockRecords == before)
		pcall(scratch.UnregisterAllEvents, scratch)

		if combatLogOk then
			HW:Print("|cff9fd45acombat log is registrable on this build.|r sting tracking becomes possible -- please report it.")
			HW:SetEventSkipped("COMBAT_LOG_EVENT_UNFILTERED", false)
		else
			HW:Print("|cffff6060combat log still refused.|r")
		end

		-- 2. Are auras readable in the current state?
		local auras = auraBattery()
		local blocked, ok = 0, 0
		for _, r in ipairs(auras) do
			if r.ok and r.value ~= "nil" then ok = ok + 1 else blocked = blocked + 1 end
			HW:Print(("  %s %s = %s"):format(
				r.ok and "|cff9fd45aok|r" or "|cffff6060!!|r", r.name, r.value))
		end
		HW:Print(("%d aura reads returned data, %d blocked or empty."):format(ok, blocked))

		HW.db.diagnostic = HW.db.diagnostic or {}
		local d = HW.db.diagnostic
		d.retest = d.retest or {}
		d.retest[combat and "inCombat" or "idle"] = {
			combatLogRegistrable = combatLogOk,
			auras = auras,
			hadTarget = UnitExists("target") and true or false,
		}

		HW:SaveDiagnostic()
		HW:Print("saved -- it's written to disk when you log out.")
	end)
end

-------------------------------------------------
-- Why a cast button might not fire
-------------------------------------------------
-- Splits the problem in two. If clickCount is zero the click never reached
-- the button, which is a UI layering problem. If it is non-zero, input is
-- fine and the secure cast itself is being refused -- which on this client
-- would most likely be the secure-snippet infrastructure, not our code.

function HW:TestCasting()
	local out = {}
	local function t(label, fn) table.insert(out, tryAPI(label, fn)) end

	HW:Print(("clicks the buttons have received this session: |cffffd200%d|r%s"):format(
		HW.clickCount or 0,
		HW.lastClick and ("  (last: " .. HW.lastClick .. ")") or ""))
	if (HW.clickCount or 0) == 0 then
		HW:Print("|cffffd200no clicks recorded.|r Open the menu, click a spell, then run this again.")
	end

	-- Is the secure-button machinery itself present?
	t("loadstring_untainted", function() return type(_G.loadstring_untainted) end)
	t("SecureActionButton_OnClick", function() return type(_G.SecureActionButton_OnClick) end)
	t("SecureHandlerWrapScript", function() return type(_G.SecureHandlerWrapScript) end)
	t("SecureCmdOptionParse", function() return type(_G.SecureCmdOptionParse) end)
	t("RunMacroText exists", function() return type(_G.RunMacroText) end)

	-- Do the attributes we set actually stick?
	local b = HW.GetSampleSpellButton and HW:GetSampleSpellButton()
	if b then
		t("button type attribute", function() return b:GetAttribute("type") end)
		t("button spell attribute", function() return b:GetAttribute("spell") end)
		t("ActionButtonUseKeyDown cvar", function()
			if type(_G.GetCVarBool) == "function" then return _G.GetCVarBool("ActionButtonUseKeyDown") end
			if C_CVar and C_CVar.GetCVarBool then return C_CVar.GetCVarBool("ActionButtonUseKeyDown") end
			return "no cvar API"
		end)
		t("button is shown", function() return b:IsShown() end)
		t("button mouse enabled", function() return b:IsMouseEnabled() end)
		t("button effective alpha", function() return b:GetEffectiveAlpha() end)
	else
		t("sample spell button", function() return nil end)
	end

	-- Does the client resolve and know these spells at all?
	for _, name in ipairs({ "Auto Shot", "Hunter's Mark", "Aspect of the Hawk" }) do
		t("GetSpellInfo(" .. name .. ")", function()
			local info = C_Spell.GetSpellInfo(name)
			return info and info.spellID
		end)
		t("IsSpellKnown(" .. name .. ")", function()
			local info = C_Spell.GetSpellInfo(name)
			if not info or not info.spellID then return "no spellID" end
			if C_SpellBook and C_SpellBook.IsSpellKnown then
				return C_SpellBook.IsSpellKnown(info.spellID)
			end
			if type(_G.IsSpellKnown) == "function" then
				return _G.IsSpellKnown(info.spellID)
			end
			return "no IsSpellKnown API"
		end)
	end

	for _, r in ipairs(out) do
		HW:Print(("  %s %s = %s"):format(r.ok and "|cff9fd45aok|r" or "|cffff6060!!|r", r.name, r.value))
	end

	HW.db.diagnostic = HW.db.diagnostic or {}
	HW.db.diagnostic.casting = {
		clickCount = HW.clickCount or 0,
		lastClick = HW.lastClick,
		results = out,
	}
	HW:SaveDiagnostic()
	HW:Print("saved -- it's written to disk when you log out.")
end

-------------------------------------------------
-- Spell resolution report
-------------------------------------------------
-- Dumps the whole spellbook plus how each catalogue entry resolved, so the
-- catalogue can be corrected against what this client actually calls
-- things rather than against vanilla names.

-- quiet: build and save the report without printing it. Used for the
-- snapshot taken at login and logout.
function HW:ReportSpells(quiet)
	local say = quiet and function() end or function(msg) HW:Print(msg) end
	local book = HW:RefreshSpellbook()
	say(("spellbook: |cffffd200%d|r castable entries"):format(#book))

	-- The rejects matter more than the accepts when a tile looks wrong.
	local rejected = HW.spellbookRejected or {}
	if #rejected > 0 then
		local bits = {}
		for _, r in ipairs(rejected) do
			table.insert(bits, ("%s (%s)"):format(r.name, r.why ~= "" and r.why or "?"))
		end
		say(("|cffffd200skipped %d spellbook entries|r -- not learned, passive or off-spec:"):format(#rejected))
		say("  " .. table.concat(bits, ", "))
	end

	say(("this client %s spell ranks."):format(
		HW.hasRanks and "|cff9fd45ahas|r" or "|cffff6060does not have|r"))

	local report, unresolved = {}, {}
	for _, cat in ipairs(HW.CATEGORIES) do
		for _, spell in ipairs(cat.spells) do
			local castName, how = HW:ResolveSpellName(spell)
			table.insert(report, {
				category = cat.key,
				wanted = spell.name,
				id = spell.id,
				resolved = castName,
				how = how,
			})
			if not castName then table.insert(unresolved, spell.name) end
			if castName and castName ~= spell.name then
				say(("  |cffffd200%s|r -> |cff9fd45a%s|r (%s)"):format(spell.name, castName, how))
			end
		end
	end

	if #unresolved == 0 then
		say("|cff9fd45aevery spell resolved.|r")
	else
		say(("|cffffd200not in your spellbook (%d)|r -- untrained, or absent from this client:"):format(#unresolved))
		say("  " .. table.concat(unresolved, ", "))
		say("these buttons stay hidden and appear on their own as you learn them.")
	end

	-- The other direction: spells you know that are on no tile. Huntwell
	-- only shows what it has been told to look for, so a utility spell it
	-- was never told about just silently isn't there. This makes the gap
	-- visible instead of leaving the player to hunt for it.
	if HW.TiledSpellNames then
		local tiled = HW:TiledSpellNames()
		local untiled = {}
		for _, sp in ipairs(book) do
			if not tiled[sp.name:lower()] then table.insert(untiled, sp.name) end
		end
		table.sort(untiled)
		if #untiled > 0 then
			say(("|cffffd200in your spellbook but on no tile (%d)|r:"):format(#untiled))
			say("  " .. table.concat(untiled, ", "))
			say("rotation spells live on your bars by design; if a utility spell is missing, say so.")
		end
	end

	HW.db.diagnostic = HW.db.diagnostic or {}
	HW.db.diagnostic.spells = { resolution = report, spellbook = book,
		rejected = rejected, hasRanks = HW.hasRanks }
	HW:SaveDiagnostic()
	say("saved -- it's written to disk when you log out.")
end

-------------------------------------------------
-- Pet probe
-------------------------------------------------
-- What this client will say about the pet, and what the feeding prompt
-- would do with it. Any of it may be missing or secret.

local function probe(fn, ...)
	if type(fn) ~= "function" then return "missing" end
	local ok, a, b, c = pcall(fn, ...)
	if not ok then return "error: " .. tostring(a) end
	local function show(v)
		if v == nil then return "nil" end
		local r, readable = HW:Readable(v)
		if not readable then return "secret " .. type(v) end
		return tostring(r)
	end
	if b == nil and c == nil then return show(a) end
	return show(a) .. ", " .. show(b) .. (c ~= nil and (", " .. show(c)) or "")
end

function HW:ReportPet(quiet)
	local say = quiet and function() end or function(msg) HW:Print(msg) end
	local r = {
		exists = probe(_G.UnitExists, "pet"),
		name = probe(_G.UnitName, "pet"),
		dead = probe(_G.UnitIsDead, "pet"),
		family = probe(_G.UnitCreatureFamily, "pet"),
		level = probe(_G.UnitLevel, "pet"),
		happiness = probe(C_PetInfo and C_PetInfo.GetPetHappiness),
		loyalty = probe(C_PetInfo and C_PetInfo.GetPetLoyalty),
		canEatAPI = type(C_PetInfo and C_PetInfo.CanPetEatItem),
		nextFood = probe(function()
			local food = HW:FindPetFood()
			return food and ("%s (bag %d, slot %d)"):format(food.name, food.bag, food.slot) or "none found"
		end),
		bagFood = probe(function() return HW:DescribePetFood() end),
		lastFoodWarning = HW.lastFoodWarning,
		trainingPoints = probe(C_PetInfo and C_PetInfo.GetPetTrainingPoints),
		trainingWaiting = HW:TrainingWaiting() and HW:TrainingLabel() or "nothing",
		hasPetUI = probe(_G.HasPetUI),
		petActions = probe(_G.GetPetActionInfo, 1),
		callPetSpells = {},
	}
	-- Call Pet 1-5, a single Call Pet, or "Call <pet name>" as on Forever.
	for _, sp in ipairs(HW.spellbook or {}) do
		local lower = sp.name:lower()
		-- "^call ", not "^call pet": Forever names the spell after the pet.
		if lower:find("^call ") or lower:find(" pet$") then
			table.insert(r.callPetSpells, sp.name)
		end
	end

	say("pet:")
	for _, k in ipairs({ "exists", "name", "dead", "family", "level", "happiness",
		"loyalty", "canEatAPI", "nextFood", "hasPetUI", "petActions" }) do
		say(("  %s: %s"):format(k, r[k]))
	end
	say("  the pet key would: " .. tostring(HW:PetKeyChoice() or "can't tell"))
	say(("  pet spells in your book: %s"):format(#r.callPetSpells > 0
		and table.concat(r.callPetSpells, ", ") or "none"))

	HW.db.diagnostic = HW.db.diagnostic or {}
	HW.db.diagnostic.pet = r
	HW:SaveDiagnostic()
	say("saved -- it's written to disk when you log out.")
	return r
end

-- The three reports, silently, so they are on disk even if nobody runs a
-- command. Each is guarded on its own: one failing must not cost the rest.
function HW:SnapshotClient()
	if not HW.db then return end
	for _, fn in ipairs({ "ReportSpells", "ReportBags", "ReportPet" }) do
		if HW[fn] then
			local ok, err = pcall(HW[fn], HW, true)
			if not ok then
				HW.db.diagnostic = HW.db.diagnostic or {}
				HW.db.diagnostic.snapshotErrors = HW.db.diagnostic.snapshotErrors or {}
				HW.db.diagnostic.snapshotErrors[fn] = tostring(err)
			end
		end
	end
end

HW:On("PLAYER_LOGIN", function()
	if HW:PlayerIsHunter() then HW:After(3, function() HW:SnapshotClient() end) end
end)

-------------------------------------------------
-- Persisted snapshot
-------------------------------------------------

local function safeDate()
	if type(_G.date) == "function" then
		local ok, stamp = pcall(_G.date, "%Y-%m-%d %H:%M:%S")
		if ok and stamp then return stamp end
	end
	return "unknown"
end

function HW:SaveDiagnostic()
	if not HW.db then return end

	local existing = HW.db.diagnostic or {}
	local snap = {
		version = HW.VERSION,
		savedAt = safeDate(),
		blocks = {},
		registered = HW:RegisteredEvents(),
		skipped = {},
		crumbs = {},
		modules = {},
		retest = existing.retest,
		casting = existing.casting,
		spells = existing.spells,
		bags = existing.bags,
		pet = existing.pet,
		snapshotErrors = existing.snapshotErrors,
		savedVariablesLoaded = HW.savedVariablesLoaded,
		sessionCount = HW.db.sessionCount,
	}

	local ok, version, build, _, tocversion = pcall(GetBuildInfo)
	if ok then
		snap.client = tostring(version)
		snap.build = tostring(build)
		snap.interface = tostring(tocversion)
	end

	for _, rec in ipairs(HW.blockRecords) do
		table.insert(snap.blocks, {
			kind = rec.kind, addon = rec.addon, func = rec.func,
			crumb = rec.crumb, event = rec.event, count = rec.count,
			combat = rec.combat, clock = rec.clock, mine = rec.mine,
			trail = rec.trail,
		})
	end

	for _, ev in ipairs((HW.db and HW.db.blockedEvents) or {}) do
		table.insert(snap.skipped, ev)
	end

	for _, c in ipairs(HW:GetCrumbs(16)) do
		table.insert(snap.crumbs, ("%.1f %s%s"):format(c.at, c.tag, c.combat and " [combat]" or ""))
	end

	for _, m in ipairs(HW.MODULE_LIST) do
		snap.modules[m] = HW:ModuleEnabled(m) and true or false
	end

	-- Lua errors go to the chat frame and nowhere else; the client's own
	-- Errors folder only captures engine asserts and crashes. Without this,
	-- an error seen mid-session is gone the moment the chat scrolls. Written
	-- at logout with everything else, so it can be read straight off disk.
	-- The game's own red error messages ("Your pet is dead.", "Unknown
	-- spell") -- the only word on why a click cast nothing.
	snap.uiErrors = {}
	for i, e in ipairs(HW.uiErrors or {}) do snap.uiErrors[i] = e end

	-- The last few casts as the client reported them -- the evidence for a
	-- cast that went off but was never recognised.
	snap.casts = {}
	for i, c in ipairs(HW.castLog or {}) do
		snap.casts[i] = ("%s %s (%s)%s"):format(c.event, tostring(c.name), tostring(c.spellID),
			c.target and (" target=" .. c.target) or "")
	end

	snap.errors = {}
	for _, e in pairs(HW.errorLog or {}) do
		table.insert(snap.errors, { event = e.event, err = e.err, count = e.count })
	end
	table.sort(snap.errors, function(a, b) return a.count > b.count end)

	if HW.TrackerLog then
		local okT, log = pcall(HW.TrackerLog, HW)
		snap.tracker = okT and log or { report = "failed: " .. tostring(log) }
		snap.traps = HW.TrapReport and HW:TrapReport() or nil
		snap.trapStory = HW.TrapStory and HW:TrapStory() or nil
	end

	HW.db.diagnostic = snap
end

HW:On("PLAYER_LOGOUT", function(self)
	-- Spells and bags again, as they stand at the end of the session. The
	-- pet is left as it was at login: at logout it may already be gone.
	if HW.db and HW:PlayerIsHunter() then
		for _, fn in ipairs({ "ReportSpells", "ReportBags" }) do
			if HW[fn] then pcall(HW[fn], HW, true) end
		end
	end
	HW:SaveDiagnostic()
end)

-------------------------------------------------
-- Report
-------------------------------------------------

function HW:BuildReport()
	local lines = {}
	local function add(fmt, ...)
		table.insert(lines, select("#", ...) > 0 and fmt:format(...) or fmt)
	end

	add("=== Huntwell v%s diagnostic ===", HW.VERSION)

	local ok, version, build, _, tocversion = pcall(GetBuildInfo)
	if ok then
		add("client %s (build %s), interface %s", tostring(version), tostring(build), tostring(tocversion))
	end
	add("in combat: %s", InCombatLockdown() and "yes" or "no")
	add("saved variables loaded at login: %s", HW.savedVariablesLoaded and "yes" or "NO")

	local mods = {}
	for _, name in ipairs(HW.MODULE_LIST) do
		table.insert(mods, ("%s=%s"):format(name, HW:ModuleEnabled(name) and "on" or "OFF"))
	end
	add("modules: %s", table.concat(mods, " "))

	add("")
	add("-- BLOCKED ACTIONS --")
	if #HW.blockRecords == 0 then
		add("none recorded this session")
	else
		for i, rec in ipairs(HW.blockRecords) do
			add("[%d] %s func=%s addon=%s%s", i, rec.kind, rec.func, rec.addon,
				rec.mine and "  <-- THIS ADDON" or "")
			add("    x%d at %s, combat: %s, just after: %s",
				rec.count, rec.clock, rec.combat and "yes" or "no", rec.crumb)
		end
	end

	add("")
	add("-- EVENTS --")
	add("registered: %s", table.concat(HW:RegisteredEvents(), ", "))
	local skipped = (HW.db and HW.db.blockedEvents) or {}
	add("skipped: %s", #skipped > 0 and table.concat(skipped, ", ") or "none")

	if HW.db and HW.db.diagnostic and HW.db.diagnostic.retest then
		add("")
		add("-- RETEST --")
		for state, data in pairs(HW.db.diagnostic.retest) do
			add("[%s] combat log registrable: %s", state, tostring(data.combatLogRegistrable))
			for _, r in ipairs(data.auras or {}) do
				add("    %s = %s", r.name, r.value)
			end
		end
	end

	add("")
	add("-- FEATURES --")
	add("potion button: %s", HW.potionItemID
		and ("item:" .. HW.potionItemID .. " " .. tostring(HW.potionName)) or "no healing potion in bags")
	add("changing action bars: %s", HW:FeatureBlocked("bars") and "REFUSED by this client build" or "allowed")
	add("target tracker: %s", HW:TrackerReport())
	add("trap timers: %s", HW:TrapReport())
	add("cooldowns in combat: %s", HW:FeatureBlocked("cooldown") and "REFUSED by this client build" or "allowed")
	if HW.AmmoStockStatus then add("ammo stocking: %s", HW:AmmoStockStatus()) end
	local d = HW.db and HW.db.diagnostic
	if d and d.spells then
		add("spellbook: %d castable, %d skipped, ranks: %s", #(d.spells.spellbook or {}),
			#(d.spells.rejected or {}), tostring(d.spells.hasRanks))
	end
	if d and d.bags then
		local kinds = {}
		for _, b in ipairs(d.bags.bags or {}) do table.insert(kinds, b.bag .. "=" .. tostring(b.kind)) end
		add("bags: %s", table.concat(kinds, " "))
		local ammo = d.bags.gear and d.bags.gear[1]
		add("ammo slot: %s; ammo stacks in bags: %d", ammo and ammo.itemID and ("item:" .. ammo.itemID) or "empty/none",
			#(d.bags.projectiles or {}))
	end
	if d and d.pet then
		add("pet: exists=%s dead=%s happiness=%s", tostring(d.pet.exists), tostring(d.pet.dead),
			tostring(d.pet.happiness))
	end

	add("")
	add("-- BREADCRUMBS (newest first) --")
	for _, c in ipairs(HW:GetCrumbs(12)) do
		add("%8.1f  %s%s", c.at, c.tag, c.combat and "  [combat]" or "")
	end

	add("")
	add("Paste this whole block into your bug report.")
	return table.concat(lines, "\n")
end

-------------------------------------------------
-- Copyable window
-------------------------------------------------

local window

local function buildWindow()
	local f = HW:CreatePanel(UIParent, 580, 400)
	f:SetPoint("CENTER")
	f:SetFrameStrata("DIALOG")
	f:EnableMouse(true)
	f:SetMovable(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", f.StopMovingOrSizing)
	f:Hide()

	local title = f:CreateFontString(nil, "OVERLAY")
	HW:SetFont(title, 14, "OUTLINE")
	title:SetPoint("TOPLEFT", 16, -12)
	title:SetText(HW:Wordmark() .. "  diagnostic")

	local hint = f:CreateFontString(nil, "OVERLAY")
	HW:SetFont(hint, 10)
	hint:SetPoint("TOPLEFT", 16, -31)
	hint:SetText("Ctrl+A then Ctrl+C to copy. Esc closes.")
	hint:SetTextColor(0.62, 0.55, 0.47)

	local close = CreateFrame("Button", nil, f)
	close:SetSize(20, 20)
	close:SetPoint("TOPRIGHT", -12, -12)
	local x = close:CreateFontString(nil, "OVERLAY")
	HW:SetFont(x, 16, "OUTLINE")
	x:SetPoint("CENTER")
	x:SetText("\195\151")
	x:SetTextColor(0.72, 0.62, 0.50)
	close:SetScript("OnClick", function() f:Hide() end)

	local edit = CreateFrame("EditBox", nil, f)
	edit:SetMultiLine(true)
	edit:SetAutoFocus(false)
	edit:SetPoint("TOPLEFT", 16, -50)
	edit:SetPoint("BOTTOMRIGHT", -16, 14)
	edit:SetMaxLetters(0)
	edit:SetTextInsets(4, 4, 4, 4)
	pcall(edit.SetFont, edit, "Fonts\\FRIZQT__.TTF", 11, "")
	edit:SetTextColor(0.93, 0.89, 0.82)
	edit:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
		f:Hide()
	end)
	f.edit = edit

	return f
end

function HW:ShowDiagnostics()
	window = window or buildWindow()
	window.edit:SetText(HW:BuildReport())
	window:Show()
	window.edit:SetFocus()
	window.edit:HighlightText()
end

-- Keep the last few error messages the game showed, for the diagnostic.
HW.uiErrors = HW.uiErrors or {}
HW:On("UI_ERROR_MESSAGE", function(self, _, msg)
	local text = HW:Readable(msg)
	if type(text) ~= "string" then return end
	table.insert(HW.uiErrors, 1, ("%.1f %s"):format(GetTime(), text))
	HW.uiErrors[9] = nil
	HW:Mark("error:" .. text)
end)
