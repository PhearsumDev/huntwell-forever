-- Huntwell - Reminders.lua
-- A row of one-click prompts under the sigil for the things a Hunter
-- forgets.
--
-- These only appear out of combat, which is not a limitation so much as
-- the point -- this client makes aura, item and cooldown data secret to
-- addon code during combat, and out of combat is when you'd fix these
-- anyway, and it is the job this addon exists to do.

local ADDON_NAME, HW = ...

local BUTTON_SIZE = 26
local SPACING = 6

-- Each prompt is one entry:
--
--   {
--     key = "remindPet",               -- db switch, defaulted in Core.lua
--     label = "No pet",                -- tooltip heading
--     spell = "Call Pet",              -- what it casts, resolved like a tile
--     spellFor = function() ... end,   -- optional: choose the spell at runtime;
--                                      -- re-chosen on every out-of-combat refresh
--     upgrades = { ... },              -- optional: better versions, best first
--     iconSpell = <spell ID>,
--     color = { r, g, b },
--     needed = function() return <true when the prompt should show> end,
--     labelFor, actionFor = ...,       -- optional: tooltip text chosen on hover
--     itemFor = function() ... end,    -- uses this item instead of a spell
--     bind = function(button) ... end, -- optional: extra secure attributes
--   }
--
-- A `needed` that can't read its data must answer anything but true: the
-- prompt only shows on a value it could actually read.

local function readable(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, v = pcall(fn, ...)
	if not ok then return nil end
	local r, isReadable = HW:Readable(v)
	if not isReadable then return nil end
	return r
end

local function myGUID()
	return readable(_G.UnitGUID, "player") or "player"
end

-------------------------------------------------
-- Pet: call it, or revive it
-------------------------------------------------
-- Whether a dead pet still exists as a unit isn't settled on this client.
-- So the prompt believes UnitIsDead("pet") when it can read it, and also
-- remembers the game's own "Your pet is dead" error: one Call that fails
-- that way turns the prompt into Revive. Kept per character, because a
-- dead pet is still dead after logging out.

local PET_DEAD_ERRORS = { "SPELL_FAILED_PET_IS_DEAD", "ERR_PET_SPELL_DEAD", "PETTAME_DEAD" }

local function petMarkedDead()
	return HW.db and HW.db.petDead and HW.db.petDead[myGUID()] == true
end
function HW:PetMarkedDead() return petMarkedDead() end

function HW:SetPetDead(dead)
	if not HW.db then return end
	HW.db.petDead = HW.db.petDead or {}
	HW.db.petDead[myGUID()] = dead and true or nil
	if HW.RefreshPetKey then HW:RefreshPetKey() end
end

-- "out", "dead", "none", or nil when it can't be read.
function HW:PetState()
	local exists = readable(_G.UnitExists, "pet")
	if exists == nil then return nil end
	if exists then
		local dead = readable(_G.UnitIsDead, "pet")
		if dead == nil then return nil end
		if dead then return "dead" end
		return "out"
	end
	return petMarkedDead() and "dead" or "none"
end

local function isPetDeadError(msg)
	if type(msg) ~= "string" then return false end
	local low = msg:lower()
	for _, key in ipairs(PET_DEAD_ERRORS) do
		local g = _G[key]
		if type(g) == "string" and g ~= "" and low:find(g:lower(), 1, true) then return true end
	end
	return low:find("pet is dead", 1, true) ~= nil
end
HW.IsPetDeadError = isPetDeadError

HW:On("UI_ERROR_MESSAGE", function(self, _, msg)
	local text = HW:Readable(msg)
	if isPetDeadError(text) then
		HW:SetPetDead(true)
		if HW.RefreshReminders then HW:RefreshReminders() end
	end
end)

-- A live pet clears the mark, however it got there.
HW:On("UNIT_PET", function(self, unit)
	if unit ~= "player" then return end
	if readable(_G.UnitExists, "pet") and readable(_G.UnitIsDead, "pet") == false then
		HW:SetPetDead(false)
	end
end)

-------------------------------------------------
-- Aspect: the one you last used
-------------------------------------------------

local DEFAULT_ASPECT = "Aspect of the Hawk"

-- The active Aspect's name; false for none; nil when any of the player's
-- buffs can't be read: an unread buff might be the Aspect, so "no Aspect"
-- can't be claimed.
function HW:CurrentAspect()
	local getAura = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
	for i = 1, 40 do
		local name
		if type(getAura) == "function" then
			local ok, aura = pcall(getAura, "player", i, "HELPFUL")
			if not ok then return nil end
			if not aura then break end
			local n, isReadable = HW:Readable(aura.name)
			if not isReadable then return nil end
			name = n
		elseif type(_G.UnitBuff) == "function" then
			local ok, n = pcall(_G.UnitBuff, "player", i)
			if not ok then return nil end
			if n == nil then break end
			local r, isReadable = HW:Readable(n)
			if not isReadable then return nil end
			name = r
		else
			return nil
		end
		if HW:IsAspect(name) then return name end
	end
	return false
end

function HW:AspectActive()
	local a = HW:CurrentAspect()
	if a == nil then return nil end
	return a ~= false
end

-- Cheetah and Pack daze you when you're hit. Buffs may already be hidden as
-- the fight starts, so the last one seen stands in for one that can't be read.
local seenAspect
function HW:CheckRiskyAspect()
	if not HW.db.warnCheetah then return end
	local a = HW:CurrentAspect()
	if a == nil then a = seenAspect end
	if a and (HW:IsSpell(a, 5118, "Aspect of the Cheetah") or HW:IsSpell(a, 13159, "Aspect of the Pack")) then
		HW.Shout(a .. " is on -- you'll be dazed if you're hit!", true)
	end
end

-- Remember the Aspect you cast, per character, so the prompt offers yours,
-- and clear a dead pet once it has been revived. Hooked at init: Casts.lua
-- loads after this file.
local function onCast(event, spellID)
	if event ~= "SUCCEEDED" or not HW.db then return end
	local id = HW:Readable(spellID)
	local name = type(id) == "number" and HW.CastSpellName and HW.CastSpellName(id)
	if not name then return end
	if HW:IsAspect(name) then
		HW.db.lastAspect = HW.db.lastAspect or {}
		HW.db.lastAspect[myGUID()] = name
	elseif HW:IsSpell(name, 982, "Revive Pet") then
		HW:SetPetDead(false)
	elseif HW:IsSpell(name, 5149, "Beast Training") then
		HW:NoteTrainingSeen()
	elseif HW:IsSpell(name, 6991, "Feed Pet") then
		HW:NotePetFed()
		HW:RefreshReminders()
	end
end

local function lastAspect()
	local last = HW.db and HW.db.lastAspect and HW.db.lastAspect[myGUID()]
	if last and HW:ResolveSpellName({ name = last }) then return last end
	return DEFAULT_ASPECT
end
HW.LastAspect = lastAspect

-------------------------------------------------
-- The prompts
-------------------------------------------------

HW.REMINDERS = HW.REMINDERS or {
	{
		key = "remindPet", label = "No pet", spell = "Call Pet", iconSpell = 883,
		color = { 0.86, 0.58, 0.22 },
		spellFor = function() return HW:PetState() == "dead" and "Revive Pet" or "Call Pet" end,
		needed = function()
			local state = HW:PetState()
			return state == "none" or state == "dead"
		end,
		labelFor = function() return HW:PetState() == "dead" and "Your pet is dead" or "No pet" end,
	},
	{
		key = "remindFeed", label = "Your pet is hungry", spell = "Feed Pet", iconSpell = 6991,
		color = { 0.80, 0.66, 0.34 },
		needed = function() return HW:PetNeedsFeeding() end,
		labelFor = function()
			local mood = HW:PetMood()
			return mood and ("Your pet is " .. mood:lower()) or "Your pet is hungry"
		end,
		actionFor = function()
			local food = HW:FindPetFood()
			return food and ("Click to feed it " .. food.name)
		end,
		-- The secure button hands the spell this bag slot, so one click
		-- both casts Feed Pet and picks the food.
		bind = function(b)
			local food = HW:FindPetFood()
			b:SetAttribute("target-bag", food and food.bag or nil)
			b:SetAttribute("target-slot", food and food.slot or nil)
		end,
	},
	{
		key = "remindTraining", label = "Training points to spend", spell = "Beast Training", iconSpell = 5149,
		color = { 0.62, 0.52, 0.86 },
		needed = function() return HW:TrainingWaiting() end,
		labelFor = function() return ("Your pet has %d training points"):format(HW:TrainingPoints() or 0) end,
		actionFor = function() return "Click to open Beast Training" end,
		clicked = function() HW:NoteTrainingSeen() end,
	},
	{
		key = "remindAspect", label = "No Aspect", spell = DEFAULT_ASPECT, iconSpell = 13165,
		upgrades = { "Aspect of the Dragonhawk" },
		color = { 0.56, 0.78, 0.24 },
		spellFor = lastAspect,
		needed = function() return HW:AspectActive() == false end,
	},
	{
		key = "remindAmmo", label = "No ammo equipped", color = { 0.84, 0.30, 0.24 },
		itemFor = function() return (HW:FindAmmoToEquip()) end,
		needed = function() return HW:FindAmmoToEquip() ~= nil end,
		labelFor = function()
			local _, empty = HW:FindAmmoToEquip()
			return empty and "No ammo equipped" or "Wrong ammo for your weapon"
		end,
		actionFor = function()
			local ammo = HW:FindAmmoToEquip()
			return ammo and ("Click to equip " .. ammo.name)
		end,
	},
}

local row, buttons

-------------------------------------------------
-- Build
-------------------------------------------------

local function buildButton(def)
	local b = HW:CreateIconButton(row, BUTTON_SIZE, "SecureActionButtonTemplate", def.color)
	-- Resolved against the spellbook for the same reason the rows are:
	-- this client renames spells.
	b:SetAttribute("type", "spell")
	b:RegisterForClicks("AnyDown", "AnyUp")
	b.def = def
	HW:BindReminderSpell(b)
	b:Hide()

	-- Re-read the spell's current name the moment before it casts: Forever
	-- renames Call Pet as the pet comes and goes (see Sigil.lua).
	b:HookScript("PreClick", function(self)
		if InCombatLockdown() then return end
		HW:RefreshSpellbook()
		HW:BindReminderSpell(self)
	end)

	-- Leave a trail: whether a click reached the button, and what it held.
	b:HookScript("OnClick", function(self, button, down)
		HW:Mark(("remind:%s -> %s %s"):format(self.def.key, tostring(self:GetAttribute("spell")),
			down and "down" or "up"))
		if self.def.clicked then self.def.clicked() end
	end)

	b:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(self.def.labelFor and self.def.labelFor() or self.def.label, 1, 0.82, 0.3)
		GameTooltip:AddLine(self.def.actionFor and self.def.actionFor()
			or ("Click to cast " .. (self.castName or self.def.spell or "?")), 0.85, 0.85, 0.9)
		GameTooltip:Show()
	end)
	b:HookScript("OnLeave", function() GameTooltip:Hide() end)

	return b
end

-------------------------------------------------
-- Refresh
-------------------------------------------------

local function layout(active)
	local width = #active * BUTTON_SIZE + math.max(#active - 1, 0) * SPACING
	row:SetSize(math.max(width, 1), BUTTON_SIZE)

	for i, b in ipairs(active) do
		b:ClearAllPoints()
		b:SetPoint("LEFT", row, "LEFT", (i - 1) * (BUTTON_SIZE + SPACING), 0)
		b:Show()
	end
end

-- Nothing to act on while dead, mounted or on a flight path: you can't
-- cast, and the pet is put away for you.
local function cantAct()
	return readable(_G.UnitIsDeadOrGhost, "player") == true
		or readable(_G.IsMounted) == true
		or readable(_G.UnitOnTaxi, "player") == true
end

function HW:RefreshReminders()
	if not row or not buttons then return end
	if not HW:ModuleEnabled("reminders") then return end

	-- Every read these checks depend on is a secret value during combat,
	-- and showing or hiding a secure button then is forbidden anyway.
	if InCombatLockdown() then return end

	local aspect = HW:CurrentAspect()
	if aspect ~= nil then seenAspect = aspect end
	HW:CheckPetFood()

	local active = {}
	local idle = cantAct()
	for _, b in ipairs(buttons) do
		local def = b.def
		-- A prompt whose spell depends on the moment (Call or Revive, your
		-- last Aspect) is re-pointed now, while out of combat it may be.
		if def.spellFor or def.bind or def.itemFor then HW:BindReminderSpell(b) end
		-- A check that cannot read its data answers "not needed". Popping a
		-- reminder on the strength of a secret value would nag the player
		-- about something that is probably fine.
		local okNeeded, needed = pcall(def.needed)
		local want = not idle and b.castName and HW.db[def.key] and okNeeded and needed == true
		if want then
			table.insert(active, b)
		else
			b:Hide()
		end
	end

	layout(active)
	row:SetShown(#active > 0)
end

-------------------------------------------------
-- Init
-------------------------------------------------

-- The reminders sit opposite the tile rows, so an open menu never lands on
-- top of them. Called again whenever that direction is flipped in options.
function HW:AnchorReminders()
	if not row then return end

	-- The row holds SecureActionButtons, so re-anchoring it is refused in
	-- combat for the same reason the sigil is. Decline and let the caller's
	-- queue pick it up when the fight ends.
	if InCombatLockdown() then
		HW.geometryDirty = true
		return
	end

	-- Measured from the medallion's drawn edges, not its square frame,
	-- whose corners are empty.
	local anchor = HW.sigil or UIParent
	local top, bottom = 50, 50
	if HW.SigilExtent then top, bottom = HW:SigilExtent() end
	row:ClearAllPoints()
	if HW.db and HW.db.rowsAbove == false then
		row:SetPoint("BOTTOM", anchor, "CENTER", 0, top + 8)
	else
		row:SetPoint("TOP", anchor, "CENTER", 0, -(bottom + 8))
	end
end

-- Points a reminder button at the best version of its spell the player
-- knows. Called at build and again whenever the spellbook changes, so a
-- spell trained mid-session updates its reminder too.
function HW:BindReminderSpell(b)
	local def = b.def
	if def.itemFor then
		local item = def.itemFor()
		b.castName = item and item.name or nil
		b:SetAttribute("type", "item")
		b:SetAttribute("item", item and ("item:" .. item.itemID) or nil)
		local getIcon = C_Item and C_Item.GetItemIconByID
		local okIcon, icon = false, nil
		if item and type(getIcon) == "function" then okIcon, icon = pcall(getIcon, item.itemID) end
		b.icon:SetTexture(okIcon and icon or "Interface\\Icons\\INV_Ammo_Arrow_02")
		return
	end
	local spell = def.spellFor and def.spellFor() or def.spell
	-- The catalogue ID belongs to the default spell; one chosen at runtime
	-- is found by name alone.
	local KNOWN_IDS = { ["Call Pet"] = 883, ["Revive Pet"] = 982 }
	local castName = HW:ResolveSpellName({ name = spell,
		id = KNOWN_IDS[spell] or ((spell == def.spell) and def.iconSpell or nil),
		upgrades = (spell == def.spell) and def.upgrades or nil })
	b.castName = castName
	local entry = castName and HW:HighestRankFor(castName)
	-- Call Pet is renamed after the pet on the fly; cast it by ID.
	local byID = (spell == "Call Pet") and ((entry and entry.id) or 883) or nil
	b:SetAttribute("spell", byID or castName or spell)
	if def.bind then def.bind(b) end
	-- The icon comes from the spellbook entry for whatever we resolved to,
	-- the same source the tiles use -- the catalogue's own ID belongs to the
	-- default spell, and would show the wrong art for an upgrade.
	b.icon:SetTexture(HW:GetSpellIcon((entry and entry.id) or def.iconSpell, castName or spell))
end

function HW:InitReminders()
	if HW.OnCast and not HW.remindersHooked then
		HW:OnCast(onCast)
		HW.remindersHooked = true
	end
	if not HW:ModuleEnabled("reminders") then return end

	row = CreateFrame("Frame", "HuntwellReminders", HW.sigil or UIParent)
	HW:AnchorReminders()
	row:SetSize(1, BUTTON_SIZE)
	HW.reminderRow = row

	buttons = {}
	HW.reminderButtons = buttons       -- for /hunt diag and the tests
	for _, def in ipairs(HW.REMINDERS) do
		table.insert(buttons, buildButton(def))
	end

	HW:StartPetFoodWatch()
	HW:RefreshReminders()
end

-- Re-bind after training. Setting a secure button's attribute is refused in
-- combat, so a change made mid-fight waits for it to end.
local rebindPending = false
local function rebindReminders()
	if not buttons then return end
	if InCombatLockdown() then rebindPending = true return end
	rebindPending = false
	-- This handler is registered before the sigil's, so on SPELLS_CHANGED
	-- it runs first -- against a spellbook that has not been rescanned yet.
	-- Resolving without refreshing left the reminder one change behind.
	HW:RefreshSpellbook()
	for _, b in ipairs(buttons) do HW:BindReminderSpell(b) end
	HW:RefreshReminders()
end
HW:On("SPELLS_CHANGED", rebindReminders)

HW:On("PLAYER_REGEN_ENABLED", function() if rebindPending then rebindReminders() end end)

-- Small delay so bag and aura state has settled before we look. Auras can
-- change many times a second; one look covers the lot.
local queued = false
local function queueRefresh()
	if queued or not buttons then return end
	queued = true
	HW:After(0.4, function()
		queued = false
		HW:RefreshReminders()
	end)
end

HW:On("BAG_UPDATE_DELAYED", queueRefresh)
HW:On("UNIT_PET", function(self, unit)
	if unit ~= "player" then return end
	-- The pet coming or going renames Call Pet; re-read the book before
	-- the prompt picks its spell.
	HW:After(0.3, function()
		if InCombatLockdown() then rebindPending = true return end
		HW:RefreshSpellbook()
		HW:RefreshReminders()
	end)
end)
HW:On("PLAYER_REGEN_DISABLED", function()
	HW:CheckRiskyAspect()
	-- Out-of-combat prompts leave as the fight starts. This is the last
	-- moment they can: once lockdown begins they'd be stuck on screen, still
	-- saying "No pet" after the pet was back.
	if not buttons then return end
	for _, b in ipairs(buttons) do b:Hide() end
	row:Hide()
end)
HW:On("PLAYER_REGEN_ENABLED", queueRefresh)
HW:On("PLAYER_ENTERING_WORLD", queueRefresh)
for _, ev in ipairs({ "PLAYER_MOUNT_DISPLAY_CHANGED", "PLAYER_ALIVE", "PLAYER_UNGHOST",
	"PLAYER_CONTROL_GAINED" }) do
	HW:On(ev, queueRefresh)
end
HW:On("UNIT_HAPPINESS", queueRefresh)
HW:On("PLAYER_EQUIPMENT_CHANGED", queueRefresh)
HW:On("UNIT_INVENTORY_CHANGED", function(self, unit)
	if unit == "player" then queueRefresh() end
end)
-- The unit itself can be hidden in combat, and comparing a hidden value is
-- an error; the prompts are out-of-combat things anyway.
HW:On("UNIT_AURA", function(self, unit)
	if HW:Readable(unit) == "player" then queueRefresh() end
end)

