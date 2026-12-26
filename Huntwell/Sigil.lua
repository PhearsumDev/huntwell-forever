-- Huntwell - Sigil.lua
-- The medallion sigil and its two tile rows.
--
-- Deliberately not a radial menu: tiles march along a straight edge in a
-- stagger. The silhouette and the motion are both part of the addon's
-- identity, so neither borrows from the circular bloom older class addons
-- are known for.
--
-- Combat safety. The spell tiles are SecureActionButtons, and since build
-- 70338 the client refuses not only moving, showing or hiding them in
-- combat but toggling their mouse too -- which is how the menu used to
-- open rows mid-fight. So the menu is built the way Blizzard's own action
-- bars are:
--
--   * every tile is always clickable; whether you can reach it depends only
--     on whether its container is shown;
--   * one container for the menu, one per category row inside it;
--   * clicking the sigil or a category tile runs a secure snippet, in the
--     client's restricted environment, which shows and hides containers --
--     the one thing it may do in combat;
--   * the addon's own code follows along from OnShow/OnHide and only ever
--     changes alpha and textures, both allowed in combat.
--
-- Out of combat the category row still fans out of the sigil; in combat
-- the tiles are already in place and simply fade in.

local ADDON_NAME, HW = ...

local SIGIL_SIZE = 128

-- Where the art sits in its square, as fractions of half the frame: the
-- ring's centre is a little above the middle, claws rise from the top and
-- fangs hang below. Measured from the texture.
local MEDALLION_RISE = 0.06     -- ring centre above the frame's centre
local EXTENT_TOP = 0.88         -- tip of the top claw
local EXTENT_BOTTOM = 0.89      -- tip of the longest fang

-- Distance in pixels from the frame's centre to the art's top or bottom.
function HW:SigilExtent()
	local half = SIGIL_SIZE * 0.5
	return half * EXTENT_TOP, half * EXTENT_BOTTOM
end
local CAT_SIZE = 34
local SPELL_SIZE = 38

local sigil, catRow
local spellRows = {}   -- categoryKey -> { buttons, resolved, t, open, frame }
local activeCategory
local menu             -- container for the whole menu; hidden = closed
local emptyHint        -- defined with the open/close code below
local header           -- secure handler holding the frame refs the snippets use

-- Secure snippets. They run in the client's restricted environment, which
-- has no globals: only the frames handed in, and their refs and attributes.

-- On the sigil: a left-click closes every row, then opens or closes the menu.
local SNIPPET_SIGIL = [[
	if button ~= "LeftButton" then return end
	local menu = owner:GetFrameRef("menu")
	local n = owner:GetAttribute("rows") or 0
	for i = 1, n do
		local r = owner:GetFrameRef("row" .. i)
		if r then r:Hide() end
	end
	if menu:IsShown() then menu:Hide() else menu:Show() end
]]

-- On a category tile: close every row, then open this one -- unless it was
-- the one already open, which leaves them all closed.
local SNIPPET_CATEGORY = [[
	local mine = self:GetFrameRef("row")
	local wasShown = mine:IsShown()
	local n = self:GetAttribute("rows") or 0
	for i = 1, n do
		local r = self:GetFrameRef("row" .. i)
		if r then r:Hide() end
	end
	if not wasShown then mine:Show() end
]]

-- After a spell tile casts: close the menu, if that setting is on. Runs
-- after the click proper, and only on the release, because the client casts
-- on one phase or the other and hiding a tile on the press could lose it.
local SNIPPET_AFTER_CAST = [[
	if down or button ~= "LeftButton" then return end
	if not owner:GetAttribute("closeAfterCast") then return end
	local n = owner:GetAttribute("rows") or 0
	for i = 1, n do
		local r = owner:GetFrameRef("row" .. i)
		if r then r:Hide() end
	end
	owner:GetFrameRef("menu"):Hide()
]]

local function secureAvailable()
	return type(_G.SecureHandlerWrapScript) == "function"
		and type(_G.SecureHandlerSetFrameRef) == "function"
end

-------------------------------------------------
-- Geometry
-------------------------------------------------

-- The menu is two arcs around the medallion's ring: categories on the
-- inner one, and outside it the open category's spells, centred on the tile
-- they belong to. Angles are measured from straight up (or straight down,
-- when the rows open downward), positive to the right.

local ARC_LIMIT = math.rad(90)     -- a row never reaches past the sides
local TILE_ROOM = 1.10             -- tile width with its frame, over its size

local function rowDirection()
	return (HW.db.rowsAbove == false) and -1 or 1
end

local function ringRise() return SIGIL_SIZE * 0.5 * MEDALLION_RISE end

-- Distance between neighbours along an arc, for tiles of this size.
local function pitch(size)
	return size * TILE_ROOM + (HW.db.tileSpacing or 8) * 0.5
end

-- The angle between neighbours at this radius, and the radius to use: a
-- crowded row moves outward until it fits between the two sides.
local function fitArc(radius, count, size)
	if count < 2 then return radius, 0 end
	local chord = pitch(size)
	local widest = 2 * ARC_LIMIT / (count - 1)
	radius = math.max(radius, chord * 0.5 / math.sin(math.min(widest, math.pi) * 0.5))
	return radius, 2 * math.asin(math.min(chord * 0.5 / radius, 1))
end

local function arcPoint(angle, radius)
	return radius * math.sin(angle), rowDirection() * radius * math.cos(angle) + ringRise()
end

-- Just clear of the claws (or fangs), plus the player's own distance.
local function categoryRadius()
	local top, bottom = HW:SigilExtent()
	local edge = (rowDirection() > 0) and (top - ringRise()) or (bottom + ringRise())
	return edge + CAT_SIZE * 0.5 + (HW.db.rowGap or 20) * 0.4
end

local function placeTile(region, x, y)
	region:ClearAllPoints()
	region:SetPoint("CENTER", sigil, "CENTER", x, y)
end

-------------------------------------------------
-- The sigil
-------------------------------------------------

local function buildSigil()
	-- A secure button so that its middle click can drink a potion in
	-- combat (Healing.lua sets the item). Left and right carry no secure
	-- action at all; they reach the hook below and nothing else. The sigil
	-- was already protected by association with its secure tiles, so every
	-- geometry rule it lives by is unchanged.
	local f = CreateFrame("Button", "HuntwellSigil", UIParent, "SecureActionButtonTemplate")
	f:SetSize(SIGIL_SIZE, SIGIL_SIZE)
	-- Only the drawn part takes clicks: not the empty strips above and below.
	if f.SetHitRectInsets then
		local half = SIGIL_SIZE * 0.5
		pcall(f.SetHitRectInsets, f, 0, 0, half * (1 - EXTENT_TOP), half * (1 - EXTENT_BOTTOM))
	end
	f:SetMovable(true)
	f:SetClampedToScreen(true)
	f:RegisterForDrag("LeftButton")
	-- Middle on both phases, like every secure button here: the client acts
	-- on whichever one matches its cast-on-key-down setting.
	f:RegisterForClicks("LeftButtonUp", "RightButtonUp", "MiddleButtonDown", "MiddleButtonUp")
	f:SetFrameStrata("MEDIUM")

	local halo = f:CreateTexture(nil, "BACKGROUND")
	halo:SetTexture(HW.MEDIA.glow)
	halo:SetBlendMode("ADD")
	halo:SetPoint("CENTER", f, "CENTER", 0, SIGIL_SIZE * 0.5 * MEDALLION_RISE)
	halo:SetSize(SIGIL_SIZE * 1.7, SIGIL_SIZE * 1.7)
	halo:SetVertexColor(unpack(HW.COLORS.accent))
	halo:SetAlpha(0.32)
	f.halo = halo

	local plate = f:CreateTexture(nil, "BORDER")
	plate:SetTexture(HW.MEDIA.sigil)
	plate:SetAllPoints()
	f.plate = plate

	-- Rebuild exists for the layout code that calls it; with nothing struck
	-- on the face yet, there is nothing to rebuild.
	f.Rebuild = function() end

	local count = f:CreateFontString(nil, "OVERLAY")
	HW:SetFont(count, 21, "OUTLINE")
	-- On the glowing core, which sits a little above the frame's centre.
	count:SetPoint("CENTER", f, "CENTER", 0, SIGIL_SIZE * 0.5 * MEDALLION_RISE)
	count:SetTextColor(unpack(HW.COLORS.bone))
	f.countText = count

	f:SetScript("OnDragStart", function(self)
		if HW.db.locked or InCombatLockdown() then return end
		self.isMoving = true
		self:StartMoving()
	end)
	f:SetScript("OnDragStop", function(self)
		-- OnDragStop fires even when OnDragStart declined. Clicking the sigil
		-- mid-fight with the slightest mouse movement counts as a drag, and
		-- stopping a move that never started is still a protected call on a
		-- frame with secure children -- which is exactly what was blocked.
		-- Only ever stop a move we actually began.
		if not self.isMoving then return end
		if InCombatLockdown() then
			-- Began before combat, released inside it. Finish afterwards.
			HW.dragPending = true
			return
		end
		HW:FinishSigilDrag()
	end)

	-- HookScript, not SetScript: the template's own OnClick is what performs
	-- the secure middle-click action, and replacing it would silently break
	-- the potion it drinks.
	f:HookScript("OnClick", function(self, button)
		if button == "MiddleButton" then
			if HW.PotionClicked then HW:PotionClicked() end
			return
		end
		if button == "RightButton" then
			if HW.ToggleConfig then HW:ToggleConfig() end
			return
		end
		if HW.secureMenu then
			-- The snippet already opened or closed it; just explain an
			-- empty one.
			if #(catRow.visible or {}) == 0 then emptyHint() end
		else
			HW:ToggleMenu()
		end
	end)

	f:SetScript("OnEnter", function(self)
		HW:FadeTo(self.halo, 0.7, 0.15)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(HW:Wordmark())
		if HW.CountTooltipLines then
			for _, line in ipairs(HW:CountTooltipLines()) do
				GameTooltip:AddLine(line, 0.85, 0.7, 0.5)
			end
		end
		if HW.PetTooltipLines then
			for _, line in ipairs(HW:PetTooltipLines()) do
				GameTooltip:AddLine(line, 0.85, 0.7, 0.5)
			end
		end
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Left-click to open the toolkit", 0.8, 0.8, 0.8)
		GameTooltip:AddLine("Right-click for settings", 0.8, 0.8, 0.8)
		if HW.potionItemID then
			local key = HW.PotionBindingKey and HW:PotionBindingKey()
			GameTooltip:AddLine(("Middle-click to use %s%s"):format(HW.potionName or "a healing potion",
				key and (" (" .. key .. ")") or ""), 0.8, 0.8, 0.8)
		else
			GameTooltip:AddLine("Middle-click uses a healing potion or Healthstone -- none you can use in your bags", 0.55, 0.52, 0.48)
		end
		if not HW.db.locked then
			GameTooltip:AddLine("Drag to move", 0.55, 0.52, 0.48)
		end
		GameTooltip:Show()
	end)
	f:SetScript("OnLeave", function(self)
		HW:FadeTo(self.halo, self.pulsing and 0.55 or 0.32, 0.3)
		GameTooltip:Hide()
	end)

	return f
end

-- The sigil is a plain Button, but its children are SecureActionButtons,
-- which makes it protected by association: the client refuses to move,
-- scale or re-anchor a frame with protected descendants during combat. So
-- every call that changes the sigil's geometry comes through here, and is
-- queued rather than attempted when it would be refused.
local function applySigilGeometry()
	local p = HW.db.sigilPoint or { "CENTER", "UIParent", "CENTER", -220, -60 }
	sigil:ClearAllPoints()
	sigil:SetPoint(p[1], _G[p[2]] or UIParent, p[3], p[4], p[5])
	sigil:SetScale(HW.db.sigilScale or 1)
	if HW.AnchorReminders then HW:AnchorReminders() end
end

function HW:FinishSigilDrag()
	if not sigil or not sigil.isMoving then return end
	sigil:StopMovingOrSizing()
	sigil.isMoving = false
	HW.dragPending = nil
	local point, _, relPoint, x, y = sigil:GetPoint()
	HW.db.sigilPoint = { point, "UIParent", relPoint, x, y }
end

function HW:ApplySigilPosition()
	if not sigil then return end
	if InCombatLockdown() then
		HW.geometryDirty = true
		return
	end
	HW.geometryDirty = nil
	HW:SafeLayout(applySigilGeometry)
end

-------------------------------------------------
-- Count display
-------------------------------------------------
-- nil means there is nothing to count -- not zero. Zero is the one state
-- worth nagging about, and an unknown must never look like it.

-- The count has to fit the glowing core, about 51px across, and Hunters
-- carry ammo in the thousands. Up to four digits shrink to fit; past that
-- it abbreviates, since five digits only fit at a size nobody can read at
-- a glance. Returns the text and its font size.
local COUNT_SIZES = { 21, 21, 18, 15 }     -- by number of characters shown
function HW:CountText(count)
	local text
	if count >= 10000 then
		text = ("%dk"):format(math.floor(count / 1000))
	else
		text = tostring(math.floor(count))
	end
	return text, COUNT_SIZES[#text] or COUNT_SIZES[#COUNT_SIZES]
end

function HW:UpdateCountDisplay(count, stale)
	if not sigil then return end

	if type(count) ~= "number" then
		sigil.countText:SetText("")
		sigil.pulsing = false
		sigil.halo:SetVertexColor(unpack(HW.COLORS.accent))
		sigil.halo:SetAlpha(0.32)
		return
	end

	local text, size = HW:CountText(count)
	if sigil.countSize ~= size then
		HW:SetFont(sigil.countText, size, "OUTLINE")
		sigil.countSize = size
	end
	sigil.countText:SetText(text)
	-- A last-known count (the live one turned unreadable) is drawn dim, so
	-- it never passes for a fresh reading.
	local warnAt = tonumber(HW.db and HW.db.ammoWarnAt) or 0
	local low = warnAt > 0 and count < warnAt
	sigil.countText:SetTextColor(unpack(count == 0 and HW.COLORS.danger
		or stale and HW.COLORS.dim or low and HW.COLORS.hot or HW.COLORS.bone))

	sigil.pulsing = (count == 0)
	if sigil.pulsing then
		sigil.pulseColor = HW.COLORS.danger
		if HW.animDriver then HW.animDriver:Show() end
	else
		sigil.halo:SetVertexColor(unpack(HW.COLORS.accent))
		sigil.halo:SetAlpha(0.32)
	end
end

-- A theme change: new art, new halo, and the count redrawn in
-- the new palette. Textures and colours only -- nothing here moves or
-- shows a frame, so it is as safe in combat as out.
function HW:ApplySigilTheme()
	if not sigil then return end
	sigil.plate:SetTexture(HW.MEDIA.sigil)
	sigil.halo:SetVertexColor(unpack(HW.COLORS.accent))
	if HW.RefreshCount then HW:RefreshCount() else HW:UpdateCountDisplay(nil) end
end

-------------------------------------------------
-- Rows
-------------------------------------------------

-- Buttons are built on demand rather than up front, because a category can
-- discover its members from the spellbook and we do not know how many there
-- will be until we have looked.
local function makeSpellButton(cat, spell)
	local row = spellRows[cat.key]
	local b = HW:CreateIconButton(row.frame, SPELL_SIZE, "SecureActionButtonTemplate", cat.color)
	-- Both click phases: secure buttons gate the cast on the phase
	-- matching the client's cast-on-keydown setting.
	b:RegisterForClicks("LeftButtonDown", "LeftButtonUp", "RightButtonUp")
	-- Right-click casts nothing; with Shift it takes the spell off the menu.
	b:SetAttribute("*type2", "none")
	b.spell = spell
	b:SetAlpha(0)
	-- Always clickable: whether it can be reached is up to its row's
	-- container, which a secure snippet may show or hide in combat.
	b:EnableMouse(true)

	-- Forever renames some spells as things change -- Call Pet is "Call
	-- Bruce" while Bruce is out and "Call Pet" once he isn't -- and casting
	-- a name the spellbook no longer uses does nothing at all. So, out of
	-- combat, the name is re-read the moment before the click casts.
	b:HookScript("PreClick", function(self) HW:RefreshCastName(self) end)

	b:HookScript("OnClick", function(self, button)
		if button ~= "LeftButton" then
			if type(_G.IsShiftKeyDown) == "function" and _G.IsShiftKeyDown() then HW:HideSpell(self) end
			return
		end
		HW.clickCount = (HW.clickCount or 0) + 1
		HW.lastClick = self.spell.name
		HW.lastClickCast = self.castName
		HW.lastClickAt = GetTime()
		HW:Mark("click:" .. self.spell.name .. " -> " .. tostring(self:GetAttribute("spell")))
	end)

	b:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		local shown = false
		if HW:ModuleEnabled("tooltips") then
			-- Best: the spellbook slot itself, which is exactly what you
			-- would read hovering the spell in your spellbook. Falling
			-- back to the highest-rank spell ID, and only then to the
			-- catalogue's base-rank ID, which describes Rank 1 and will
			-- quote the wrong numbers.
			local e = self.bookEntry
			if e and e.slot and GameTooltip.SetSpellBookItem then
				-- pcall succeeding is not proof anything was drawn: a
				-- wrong slot signature returns cleanly and leaves the
				-- tooltip empty. Count the lines instead.
				shown = pcall(GameTooltip.SetSpellBookItem, GameTooltip, e.slot, e.bank)
					and HW:TooltipHasContent()
			end
			if not shown and GameTooltip.SetSpellByID and self.castID then
				shown = pcall(GameTooltip.SetSpellByID, GameTooltip, self.castID)
					and HW:TooltipHasContent()
			end
		end
		if not shown then GameTooltip:SetText(self.castName or self.spell.name) end
		-- Only worth printing when the client actually has ranks and the
		-- tooltip did not already say so itself.
		if HW.hasRanks and self.bookEntry and self.bookEntry.rank then
			GameTooltip:AddLine(self.bookEntry.rank, 0.62, 0.55, 0.46)
		end
		GameTooltip:AddLine("Shift-right-click to hide", 0.55, 0.52, 0.48)
		GameTooltip:Show()
	end)
	b:HookScript("OnLeave", function() GameTooltip:Hide() end)

	-- Close the menu after a cast, from a secure snippet so it works in
	-- combat. Whether it does is an attribute on the header.
	if HW.secureMenu then
		local ok, err = pcall(_G.SecureHandlerWrapScript, b, "PostClick", header, SNIPPET_AFTER_CAST)
		if not ok then HW:LogError("close after cast", err) end
	else
		b:HookScript("PostClick", function(_, button, down)
			if HW.db.closeAfterCast and button == "LeftButton" and not down then HW:CloseMenu() end
		end)
	end

	return b
end

local function buildSpellRow(cat)
	local row = { buttons = {}, byName = {}, t = 0, open = false, key = cat.key }
	-- Protected in its own right. A plain frame only counts as protected
	-- while it has a secure child, so a row with no spells yet (Traps on a
	-- young Hunter) was off limits to the snippets in combat -- and one
	-- refusal stopped the whole menu from opening.
	local f = CreateFrame("Frame", nil, menu, "SecureFrameTemplate")
	f:SetSize(1, 1)
	f:SetPoint("CENTER", sigil, "CENTER", 0, 0)
	f:Hide()
	row.frame = f

	local label = f:CreateFontString(nil, "OVERLAY")
	HW:SetFont(label, 15, "OUTLINE")
	label:SetText(cat.label)
	-- Mostly white with a tint: the pure colours are hard to read on grass.
	label:SetTextColor(cat.color[1] * 0.4 + 0.6, cat.color[2] * 0.4 + 0.6, cat.color[3] * 0.4 + 0.6)
	if label.SetShadowOffset then
		label:SetShadowColor(0, 0, 0, 0.9)
		label:SetShadowOffset(1, -1)
	end
	label:SetAlpha(0)
	row.label = label
	-- The addon follows whatever the secure snippet did.
	f:HookScript("OnShow", function()
		row.open = true
		row.t = 0
		activeCategory = row.key
		for _, b in ipairs(catRow and catRow.buttons or {}) do
			HW:SetButtonSelected(b, b.category.key == row.key)
		end
		if HW.UpdateSpellUsability then HW:UpdateSpellUsability() end
		if HW.animDriver then HW.animDriver:Show() end
	end)
	f:HookScript("OnHide", function()
		row.open = false
		row.t = 0
		for _, b in ipairs(row.resolved or row.buttons) do b:SetAlpha(0) end
		row.label:SetAlpha(0)
		for _, b in ipairs(catRow and catRow.buttons or {}) do
			if b.category.key == row.key then HW:SetButtonSelected(b, false) end
		end
		if activeCategory == row.key then activeCategory = nil end
	end)
	return row
end

-- What this category should hold on THIS client. A static list names spells
-- worth having where the client agrees with vanilla; `discover` asks the
-- spellbook what it actually calls them, so spells nobody listed -- and
-- ones Forever renames -- still find their row.
local function desiredSpells(cat)
	local list, seen = {}, {}
	local function want(entry)
		local key = entry.name:lower()
		if not seen[key] then
			seen[key] = true
			table.insert(list, entry)
		end
	end

	for _, sp in ipairs(cat.spells or {}) do want(sp) end

	-- `discover` is a pattern, a function given the spellbook entry, or a
	-- list of either; `exclude` names spells this row must leave for another.
	if cat.discover then
		local rules = type(cat.discover) == "table" and cat.discover or { cat.discover }
		local found = {}
		for _, sp in ipairs(HW.spellbook or {}) do
			local lname = sp.name:lower()
			if not (cat.exclude and cat.exclude[lname]) then
				for _, rule in ipairs(rules) do
					local hit
					if type(rule) == "function" then
						local ok, v = pcall(rule, sp)
						hit = ok and v
					else
						hit = lname:find(rule)
					end
					if hit then table.insert(found, sp) break end
				end
			end
		end
		table.sort(found, function(a, b) return a.name < b.name end)
		for _, sp in ipairs(found) do
			want({ name = sp.name, id = sp.id, discovered = true,
				castByID = cat.castByIDPattern and sp.name:lower():find(cat.castByIDPattern) and true or nil })
		end
	end

	return list
end

-- Brings one row in line with the spellbook: creates any button it is
-- missing, and resolves each entry. Placing them is layoutMenu's job. `claimed`
-- is shared across categories so a spell can only appear on one row.
local function syncRow(cat, row, claimed)
	local resolved = {}

	-- Clear first: a discovered spell can disappear from the book, and its
	-- button must not keep casting from a previous scan.
	for _, b in ipairs(row.buttons) do
		b.castName, b.resolvedBy = nil, "no longer in this category"
	end

	for _, spell in ipairs(desiredSpells(cat)) do
		local key = spell.name:lower()
		local b = row.byName[key]
		if not b then
			b = makeSpellButton(cat, spell)
			row.byName[key] = b
			table.insert(row.buttons, b)
		end
		b.spell = spell

		local castName, how = HW:ResolveSpellName(spell)

		-- One spell, one tile. Categories are consulted in catalogue order,
		-- so the first to claim a name keeps it -- which is what stops a
		-- spell that fits two rows (Find Treasure: tracking, and a racial)
		-- appearing on both.
		if castName and claimed[castName:lower()] then
			how = "already on the " .. claimed[castName:lower()] .. " row"
			castName = nil
		end

		-- Taken off the menu by the player. Still claimed, or another row
		-- would discover it and put it straight back.
		if castName and HW.db.hiddenSpells[key] then
			claimed[castName:lower()] = cat.key
			castName, how = nil, "hidden by you"
		end

		-- The catalogue carries vanilla base-rank IDs, which are fine for
		-- finding a spell and wrong for describing one: the button casts
		-- your highest rank, so anything the player reads has to come from
		-- that rank. The spellbook entry is that rank.
		b.bookEntry = castName and HW:HighestRankFor(castName) or nil
		b.castID = (b.bookEntry and b.bookEntry.id) or spell.id

		-- Last gate before a tile exists. If the client cannot produce art
		-- for the spell, the player does not really have it, whatever the
		-- spellbook said -- that combination is exactly what a question-mark
		-- tile is. Skipped when icons are switched off, since then nothing
		-- has an icon by design.
		if castName and HW:ModuleEnabled("icons") then
			b.iconID = HW:GetSpellIconStrict(b.castID, castName)
			if not b.iconID then
				castName, how = nil, "no icon (not really available)"
			end
		end

		b.castName, b.resolvedBy = castName, how
		if castName then
			claimed[castName:lower()] = cat.key
			table.insert(resolved, b)
		end
	end

	HW:SafeLayout(function()
		for _, b in ipairs(row.buttons) do
			if b.castName then
				b:SetAttribute("type", "spell")
				b:SetAttribute("spell", HW:CastAttribute(b.spell, b.castName, b.castID))
				b.icon:SetTexture(b.iconID or HW:GetSpellIcon(b.castID, b.castName))
				b:Show()
			else
				b:SetAttribute("type", nil)
				b:SetAttribute("spell", nil)
				b:Hide()
			end
		end
	end)

	row.resolved = resolved
end

function HW:ResolveAllRows()
	if not sigil then return end

	-- Positioning a secure button is forbidden in combat, so a rescan now
	-- would half-apply and leave a tile in the wrong place. Remember that
	-- one is owed and do it the moment the fight ends.
	if InCombatLockdown() then
		HW.rowsDirty = true
		return
	end
	HW.rowsDirty = nil

	HW:RefreshSpellbook()

	local claimed = {}
	for _, cat in ipairs(HW.CATEGORIES) do
		local row = spellRows[cat.key]
		if row then syncRow(cat, row, claimed) end
	end

	HW:RefreshCategoryRow()
end

function HW:HideSpell(b)
	local label = b.castName or b.spell.name
	HW.db.hiddenSpells[b.spell.name:lower()] = label
	if GameTooltip then GameTooltip:Hide() end
	HW:Print(("%s is off the menu%s. |cfff2f59a/hunt show|r brings hidden spells back."):format(label,
		InCombatLockdown() and " once this fight ends" or ""))
	HW:ResolveAllRows()
	if HW.RefreshConfig then HW:RefreshConfig() end
end

function HW:HiddenSpellCount()
	local n = 0
	for _ in pairs(HW.db.hiddenSpells) do n = n + 1 end
	return n
end

-- "/hunt show" brings everything back; "/hunt show <name>" just one.
function HW:ShowSpells(which)
	which = (which or ""):lower()
	local names = {}
	for key, label in pairs(HW.db.hiddenSpells) do
		if which == "" or key == which or tostring(label):lower() == which then
			table.insert(names, tostring(label))
			HW.db.hiddenSpells[key] = nil
		end
	end
	table.sort(names)
	HW:Print(#names > 0 and ("back on the menu: " .. table.concat(names, ", ") .. ".")
		or "no hidden spells" .. (which ~= "" and " by that name." or "."))
	HW:ResolveAllRows()
	if HW.RefreshConfig then HW:RefreshConfig() end
end

-- Every tile's resting place. A spell row is centred on its category's own
-- angle, then slid along the arc if an end would pass the side. Out of
-- combat only.
local function layoutMenu()
	local visible = catRow.visible or {}
	local radius, step = fitArc(categoryRadius(), #visible, CAT_SIZE)
	for i, b in ipairs(visible) do
		b.angle = (i - (#visible + 1) / 2) * step
		b.restX, b.restY = arcPoint(b.angle, radius)
		if not catRow.open then
			b:SetScale(1)
			placeTile(b, b.restX, b.restY)
		end

		local row = spellRows[b.category.key]
		local n = #row.resolved
		local spacing = HW.db.tileSpacing or 8
		local r, s = fitArc(radius + (CAT_SIZE + SPELL_SIZE) * 0.5 * TILE_ROOM + spacing, n, SPELL_SIZE)
		local half = (n - 1) / 2 * s
		local room = math.max(ARC_LIMIT - half, 0)
		local centre = math.max(-room, math.min(room, b.angle))
		for k, spell in ipairs(row.resolved) do
			spell.tileX, spell.tileY = arcPoint(centre - half + (k - 1) * s, r)
			placeTile(spell, spell.tileX, spell.tileY)
		end

		-- The category's name, on the far side of its spells. It grows away
		-- from the medallion, so it never runs back over a tile.
		local side = math.sin(centre)
		local up = rowDirection() > 0
		local x, y = arcPoint(centre, r + SPELL_SIZE * 0.5 * TILE_ROOM + 5)
		row.label:ClearAllPoints()
		row.label:SetPoint(side < -0.35 and "RIGHT" or side > 0.35 and "LEFT" or (up and "BOTTOM" or "TOP"),
			sigil, "CENTER", x, y)
	end
	if HW.animDriver then HW.animDriver:Show() end
end

-- A category with nothing in it is not a category. Traps never appear
-- before you learn one, and the row closes up around the gap.
function HW:RefreshCategoryRow()
	if not catRow then return end

	local visible = {}
	for _, b in ipairs(catRow.buttons) do
		local row = spellRows[b.category.key]
		local count = (row and row.resolved and #row.resolved) or 0
		b.available = count
		if count > 0 then
			table.insert(visible, b)
			-- A discovered category has no dependable icon ID of its own,
			-- so it borrows the first spell it actually found.
			if not b.iconBound then
				local icon = HW:GetSpellIconStrict(b.category.iconSpell)
					or (row.resolved[1] and row.resolved[1].iconID)
				if icon then
					b.icon:SetTexture(icon)
					b.iconBound = true
				end
			end
		end
	end
	catRow.visible = visible
	-- Out of combat only (ResolveAllRows guards it): which tiles exist,
	-- and where they rest. In combat they are already where they belong.
	if not InCombatLockdown() then
		for _, b in ipairs(catRow.buttons) do b:SetShown((b.available or 0) > 0) end
		HW:SafeLayout(layoutMenu)
	end
	HW:UpdateCategoryFaces()

	-- If the open category just emptied out, shut it.
	if activeCategory then
		local row = spellRows[activeCategory]
		if not row or not row.resolved or #row.resolved == 0 then
			HW:SelectCategory(activeCategory)
		end
	end
end

-- A category can wear a face chosen at runtime -- the Pet tile showing the
-- pet you last called, say. `face` on the category is a function returning
-- a spell name; a plain button, so this is fine in combat.
function HW:UpdateCategoryFaces()
	if not catRow then return end
	for _, b in ipairs(catRow.buttons) do
		local face = type(b.category.face) == "function" and b.category.face()
		if face and HW:ResolveSpellName({ name = face }) then
			local entry = HW:HighestRankFor(face)
			local icon = HW:GetSpellIconStrict(entry and entry.id, face)
			if icon then
				b.icon:SetTexture(icon)
				b.iconBound = true
			end
		end
	end
end

function HW:RelayoutRows()
	if not sigil then return end
	HW:SafeLayout(function()
		for _, row in pairs(spellRows) do
			for _, b in ipairs(row.resolved or {}) do
				if b.tileX then placeTile(b, b.tileX, b.tileY) end
			end
		end
	end)
end


local function buildCategoryRow()
	local row = { buttons = {}, t = 0, open = false }
	local cats = HW.CATEGORIES
	local n = #cats

	for i, cat in ipairs(cats) do
		spellRows[cat.key] = buildSpellRow(cat)
		local b = HW:CreateIconButton(menu, CAT_SIZE,
			HW.secureMenu and "SecureHandlerClickTemplate" or nil, cat.color)
		b:RegisterForClicks("LeftButtonUp")
		local catIcon = HW:GetSpellIconStrict(cat.iconSpell)
		if catIcon then
			b.icon:SetTexture(catIcon)
			b.iconBound = true
		end
		b.category = cat
		b.index = i
		b.shade:SetAlpha(0)      -- driven by the dimming, see driveCategoryRow
		b.shade:Show()
		b:SetAlpha(0)

		if HW.secureMenu then
			-- Opening a row is the snippet's job; see SNIPPET_CATEGORY.
			_G.SecureHandlerSetFrameRef(b, "row", spellRows[cat.key].frame)
			b:SetAttribute("_onclick", SNIPPET_CATEGORY)
		else
			b:SetScript("OnClick", function(self)
				HW:SelectCategory(self.category.key)
			end)
		end
		b:HookScript("OnClick", function(self) HW:Mark("select:" .. self.category.key) end)
		b:HookScript("OnEnter", function(self)
			GameTooltip:SetOwner(self, "ANCHOR_TOP")
			GameTooltip:SetText(self.category.label,
				self.category.color[1], self.category.color[2], self.category.color[3])
			local row = spellRows[self.category.key]
			local known = row and row.resolved and #row.resolved or 0
			GameTooltip:AddLine(("%d available"):format(known), 0.75, 0.7, 0.62)
			GameTooltip:Show()
		end)
		b:HookScript("OnLeave", function() GameTooltip:Hide() end)
		b:HookScript("OnEnter", function(self) self.hovered = true HW.animDriver:Show() end)
		b:HookScript("OnLeave", function(self) self.hovered = false HW.animDriver:Show() end)

		row.buttons[i] = b
		b.available = 0
	end

	-- Every tile, and the header, can reach every row.
	if HW.secureMenu then
		for i, cat in ipairs(cats) do
			for _, b in ipairs(row.buttons) do
				_G.SecureHandlerSetFrameRef(b, "row" .. i, spellRows[cat.key].frame)
			end
			_G.SecureHandlerSetFrameRef(header, "row" .. i, spellRows[cat.key].frame)
		end
		for _, b in ipairs(row.buttons) do b:SetAttribute("rows", n) end
		header:SetAttribute("rows", n)
	end

	return row
end

-------------------------------------------------
-- Open / close
-------------------------------------------------

-- Drops a row to fully closed in one frame, with no fade. Alpha only,
-- which combat permits; the row's container is what stops the clicks.
local function snapRowClosed(row)
	row.open = false
	row.t = 0
	for _, b in ipairs(row.resolved or row.buttons) do b:SetAlpha(0) end
end

-- The addon's own way in, for settings, slash commands and the tests.
-- Out of combat only: in combat only the secure snippets may show or hide
-- the menu, and the player's clicks reach them directly.
local function hideAllRows()
	for _, row in pairs(spellRows) do
		if row.frame:IsShown() then row.frame:Hide() end
	end
end

-- An empty menu opening onto nothing reads as a broken addon, so say why.
local lastEmptyHint = -10
emptyHint = function()
	local now = GetTime()
	if now - lastEmptyHint > 2 then
		lastEmptyHint = now
		HW:Print("no spells to show yet. They appear as you learn them; |cfff2f59a/hunt spells|r lists what it found.")
	end
end

function HW:ToggleMenu()
	if InCombatLockdown() then return false end
	if menu:IsShown() then
		HW:CloseMenu()
	elseif #(catRow.visible or {}) == 0 then
		emptyHint()
	else
		hideAllRows()
		menu:Show()
	end
	return true
end

function HW:CloseMenu()
	if InCombatLockdown() then return false end
	hideAllRows()
	if menu:IsShown() then menu:Hide() end
	return true
end

function HW:SelectCategory(key)
	if InCombatLockdown() then return false end
	local row = spellRows[key]
	if not row then return false end
	local opening = not row.frame:IsShown()
	HW:Mark(("select:%s %s"):format(key, opening and "open" or "close"))
	hideAllRows()
	if opening then
		if not menu:IsShown() then menu:Show() end
		row.frame:Show()
	end
	return true
end

-- The close-after-cast setting lives on the secure header, where the
-- snippet can read it. Out of combat only, like any attribute.
function HW:ApplyCloseAfterCast()
	if header and not InCombatLockdown() then
		header:SetAttribute("closeAfterCast", HW.db.closeAfterCast and true or false)
	end
end

function HW:IsCategoryOpen(key)
	local row = spellRows[key]
	return (row and row.open) and true or false
end

-- Every spell name currently on a tile, lower-cased. Lets /hunt spells
-- show what is in the spellbook but on no tile at all.
function HW:TiledSpellNames()
	local out = {}
	for _, row in pairs(spellRows) do
		for _, b in ipairs(row.resolved or {}) do
			if b.castName then out[b.castName:lower()] = true end
		end
	end
	return out
end

-- Finds the button built from a given catalogue entry. Used by the tests
-- and by /hunt when a single tile is misbehaving.
function HW:FindSpellButton(catalogueName)
	for _, cat in ipairs(HW.CATEGORIES) do
		local row = spellRows[cat.key]
		for _, b in ipairs((row and row.buttons) or {}) do
			if b.spell.name == catalogueName then return b end
		end
	end
end

-- One row's tiles and its name, for the tests.
function HW:RowTiles(key) return spellRows[key] and spellRows[key].resolved or {} end
function HW:RowLabel(key) return spellRows[key] and spellRows[key].label end

function HW:GetSampleSpellButton()
	for _, cat in ipairs(HW.CATEGORIES) do
		local row = spellRows[cat.key]
		if row and row.buttons and row.buttons[1] then return row.buttons[1] end
	end
end

-------------------------------------------------
-- Usability
-------------------------------------------------

function HW:UpdateSpellUsability()
	for _, row in pairs(spellRows) do
		for _, b in ipairs(row.buttons) do
			-- `usable` on a catalogue entry is a function that says whether
			-- it can be cast right now (ammo, pet alive...). None do yet.
			local usable = true
			if type(b.spell.usable) == "function" then
				local ok, v = pcall(b.spell.usable)
				usable = not (ok and v == false)
			end
			HW:SetButtonUsable(b, usable)

			HW:UpdateSwipe(b, row.open)
		end
	end
end

-- Out of combat the numbers are readable, so the global cooldown can be
-- left out. In combat they are secret; the client hands over an opaque
-- duration instead, which the swipe can draw without the addon ever seeing
-- it. Only the open row is drawn then -- a row opened later is brought up
-- to date as it opens -- and if a build refuses, the feature turns itself
-- off (see GUARDED_FEATURES).
function HW:UpdateSwipe(b, rowOpen)
	local cd, id = b.cooldown, b.castID
	if not cd or not id or not b.castName then return end
	if not InCombatLockdown() then
		local start, duration = HW:GetSpellCooldown(id)
		-- nil means unknown, which is not the same as ready: leave it be.
		if start and duration then
			if duration > 1.6 then
				pcall(cd.SetCooldown, cd, start, duration)
			else
				pcall(cd.Clear, cd)
			end
		end
		return
	end
	if not rowOpen or not HW:ModuleEnabled("cooldowns") or HW:FeatureBlocked("cooldown") then return end
	local get = C_Spell and C_Spell.GetSpellCooldownDuration
	if type(get) ~= "function" or not cd.SetCooldownFromDurationObject then return end
	local ok, duration = pcall(get, id, true)      -- true: ignore the global cooldown
	if not ok then return end
	HW.lastSwipeAt = GetTime()
	if duration then
		pcall(cd.SetCooldownFromDurationObject, cd, duration, true)
	else
		pcall(cd.Clear, cd)
	end
end

-------------------------------------------------
-- Animation
-------------------------------------------------

local function stepToward(current, target, rate, elapsed)
	if current < target then return math.min(current + rate * elapsed, target) end
	if current > target then return math.max(current - rate * elapsed, target) end
	return current
end

-- The category row fans out of the sigil: every tile starts hidden at the
-- sigil's centre, small and transparent, and travels out along a straight
-- line to its place with a slight overshoot. Tiles nearest the middle leave
-- first, so the row opens from the centre outwards. Closing plays the same
-- motion backwards -- a small outward lift, then everything drawn back in,
-- outermost first.
--
-- Out of combat only: the tiles are secure, so in a fight they stay in
-- their places and fade.
local FAN_STAGGER = 0.07   -- extra delay per step out from the centre
local FAN_MIN_SCALE = 0.3  -- size a tile starts at, tucked inside the sigil
-- The other categories while one is open are darkened, not faded: see-through
-- tiles get lost against bright ground.
local DIM_ALPHA = 0.88
local DIM_FRAME = 0.55

local function driveCategoryRow(elapsed)
	local target = catRow.open and 1 or 0
	catRow.t = stepToward(catRow.t, target, 3.2, elapsed)
	local t = catRow.t
	local list = catRow.visible or {}
	local n = #list
	-- Geometry only out of combat: the tiles are protected. In combat they
	-- are already at rest in their places, and only fade.
	local moving = not InCombatLockdown()

	local dimming = false
	local maxDelay = ((n - 1) / 2) * FAN_STAGGER
	for i, b in ipairs(list) do
		local delay = math.abs(i - (n + 1) / 2) * FAN_STAGGER
		-- Each tile's own progress. Squeezing it into [delay, delay+span]
		-- keeps every tile finishing by t = 1 however many there are.
		local span = 1 - maxDelay
		local p = math.max(0, math.min((t - delay) / span, 1))
		if moving and b.restX then
			local e = HW.Ease.outBack(p)
			local sc = math.max(0.05, FAN_MIN_SCALE + (1 - FAN_MIN_SCALE) * e)
			b:SetScale(sc)
			-- A child's offsets are measured in its OWN scaled units, so a
			-- tile at scale 0.3 given an offset of 100 only moves 30. Divide
			-- by the scale so the path is straight in the sigil's space.
			placeTile(b, b.restX * e / sc, b.restY * e / sc)
		end
		-- While a row is open the other categories step back; one under the
		-- mouse comes forward again. Colour and alpha only, so it works in combat too.
		local want = (activeCategory and b.category.key ~= activeCategory and not b.hovered) and 1 or 0
		b.dim = stepToward(b.dim or 0, want, 7, elapsed)
		if b.dim ~= want then dimming = true end
		b.shade:SetAlpha(b.dim)
		local lit = 1 - (1 - DIM_FRAME) * b.dim
		b.frameArt:SetVertexColor(lit, lit, lit)
		b.ring:SetAlpha(lit)
		b:SetAlpha((p <= 0.001 and 0 or math.min(p * 2.5, 1)) * (1 - (1 - DIM_ALPHA) * b.dim))
		b.fanP = p
	end
	return catRow.t ~= target or dimming
end

local function driveSpellRow(row, elapsed)
	local target = row.open and 1 or 0
	row.t = stepToward(row.t, target, 2.2, elapsed)
	local t = row.t
	-- Alpha only: the row's container decides what can be clicked.
	for i, b in ipairs(row.resolved or row.buttons) do
		local delay = (i - 1) * 0.05
		local p = math.max(0, math.min((t - delay) / 0.2, 1))
		b:SetAlpha((t <= 0.001) and 0 or p)
	end
	row.label:SetAlpha(math.min(t * 3, 1))
	return row.t ~= target
end

-- Tiles come to rest, full size, in their places -- so that a menu
-- opened mid-fight, when nothing protected may move, is right as it is.
local function settleTiles()
	if InCombatLockdown() or not catRow then return end
	for _, b in ipairs(catRow.visible or {}) do
		if b.restX then
			b:SetScale(1)
			placeTile(b, b.restX, b.restY)
		end
	end
end

local function drivePulse(elapsed)
	if not sigil or not sigil.pulsing then return false end
	sigil.pulseT = (sigil.pulseT or 0) + elapsed
	local wave = 0.5 + 0.5 * math.sin(sigil.pulseT * 3.2)
	local c = sigil.pulseColor or HW.COLORS.accent
	sigil.halo:SetVertexColor(c[1], c[2], c[3])
	sigil.halo:SetAlpha(0.28 + wave * 0.42)
	return true
end

-------------------------------------------------
-- Combat opacity
-------------------------------------------------
-- The sigil fades to the chosen opacity when a fight starts and comes back
-- when it ends. Alpha only: the sigil is a secure button, so hiding it in
-- combat is refused -- but SetAlpha is allowed, and an alpha of 0 is as
-- good as hidden once nothing on it can be clicked.
--
-- Both switches happen on PLAYER_REGEN_DISABLED / _ENABLED, which fire
-- just outside lockdown, so even the mouse changes on secure buttons land.

local function setClickable(on)
	pcall(sigil.EnableMouse, sigil, on)
	-- Everything that lives on the sigil and could catch a click: the
	-- reminder prompts (secure, and they cast) and any badge beside it.
	for _, b in ipairs(HW.reminderButtons or {}) do pcall(b.EnableMouse, b, on) end
	for _, b in ipairs(HW.sigilBadges or {}) do pcall(b.EnableMouse, b, on) end
end

function HW:ApplyCombatOpacity(inCombat)
	if not sigil then return end
	local pct = math.max(0, math.min(100, tonumber(HW.db.combatOpacity) or 100))
	local alpha = inCombat and (pct / 100) or 1
	local hidden = inCombat and alpha <= 0

	if hidden then
		-- An invisible open menu is a row of invisible buttons that cast.
		if catRow and catRow.open then HW:CloseMenu() end
		setClickable(false)
		HW:FadeTo(sigil, 0, 0)   -- also cancels a preview fade in flight
		sigil:SetAlpha(0)
	else
		if HW.sigilHidden then setClickable(true) end
		HW:FadeTo(sigil, alpha, inCombat and 0.35 or 0.25)
	end
	HW.sigilHidden = hidden
	HW.previewingOpacity = nil
end

-- Moving the slider out of combat shows what it will look like, then puts
-- the sigil back. Nothing is made unclickable by a preview.
local previewToken = 0
function HW:PreviewCombatOpacity(pct)
	if not sigil then return end
	if InCombatLockdown() then
		-- Changed mid-fight: follow it, short of hiding -- making things
		-- unclickable is left to the next fight's start.
		if pct and pct > 0 and not HW.sigilHidden then HW:FadeTo(sigil, pct / 100, 0.15) end
		return
	end
	previewToken = previewToken + 1
	local mine = previewToken
	HW.previewingOpacity = true
	HW:FadeTo(sigil, math.max(0, math.min(100, pct or 100)) / 100, 0.15)
	local restore = function()
		if mine ~= previewToken or InCombatLockdown() then return end
		HW.previewingOpacity = nil
		HW:FadeTo(sigil, 1, 0.3)
	end
	if HW.After then HW:After(1.5, restore) end
end

-------------------------------------------------
-- Diagnostics
-------------------------------------------------

function HW:ReportRows()
	HW:Print(("animation driver running: %s"):format(
		tostring(HW.animDriver and HW.animDriver:IsShown())))
	HW:Print(("active category: %s  |  in combat: %s"):format(
		tostring(activeCategory), tostring(InCombatLockdown())))

	for _, cat in ipairs(HW.CATEGORIES) do
		local row = spellRows[cat.key]
		if row then
			local bits = {}
			for _, b in ipairs(row.resolved or row.buttons) do
				table.insert(bits, ("%s a=%.2f%s%s"):format(
					b.castName or b.spell.name, b:GetAlpha(),
					b:IsShown() and "" or " HIDDEN",
					b:IsMouseEnabled() and " click" or ""))
			end
			HW:Print(("|cfff2f59a%s|r open=%s t=%.2f  %s"):format(
				cat.label, tostring(row.open), row.t or -1,
				#bits > 0 and table.concat(bits, ", ") or "(no spells known)"))
		end
	end
end

-------------------------------------------------
-- Init
-------------------------------------------------

function HW:InitSigil()
	sigil = buildSigil()
	HW.sigil = sigil
	sigil:Rebuild()
	HW:ApplySigilPosition()

	-- The menu's container, and the secure handler its snippets run on.
	menu = CreateFrame("Frame", "HuntwellMenu", sigil, "SecureFrameTemplate")
	menu:SetSize(1, 1)
	menu:SetPoint("CENTER", sigil, "CENTER", 0, 0)
	menu:Hide()
	HW.menu = menu
	HW.secureMenu = secureAvailable()
	if HW.secureMenu then
		header = CreateFrame("Frame", "HuntwellMenuHeader", sigil, "SecureHandlerBaseTemplate")
		_G.SecureHandlerSetFrameRef(header, "menu", menu)
		_G.SecureHandlerWrapScript(sigil, "OnClick", header, SNIPPET_SIGIL)
	else
		HW:Print("this client has no secure handlers -- the menu can only be opened out of combat.")
	end
	menu:HookScript("OnShow", function()
		catRow.open = true
		catRow.t = 0
		HW.animDriver:Show()
	end)
	menu:HookScript("OnHide", function()
		catRow.open = false
		catRow.t = 0
		for _, b in ipairs(catRow.buttons) do b:SetAlpha(0) end
		settleTiles()
	end)

	catRow = buildCategoryRow()
	HW.catRow = catRow
	HW:ResolveAllRows()
	HW:ApplyCloseAfterCast()

	local driver = CreateFrame("Frame")
	HW.animDriver = driver
	driver:SetScript("OnUpdate", function(_, elapsed)
		local busy = driveCategoryRow(elapsed)
		for _, row in pairs(spellRows) do
			if driveSpellRow(row, elapsed) then busy = true end
		end
		if drivePulse(elapsed) then busy = true end
		if not busy then driver:Hide() end
	end)
	driver:Show()

	if HW:ModuleEnabled("cooldowns") then
		HW:On("SPELL_UPDATE_COOLDOWN", function() HW:UpdateSpellUsability() end)
	end
	-- Learning a spell rebuilds the rows on the spot -- no reload, no
	-- relog. SPELLS_CHANGED covers training, and LEARNED_SPELL_IN_SKILL_LINE is
	-- registered too because it is the more specific signal where the
	-- client offers it; a refused registration is skipped harmlessly.
	HW:On("SPELLS_CHANGED", function() HW:ResolveAllRows() end)

	-- A pet appearing or vanishing renames Call Pet without a
	-- SPELLS_CHANGED, so the spellbook is re-read here too. Deferred a
	-- moment for the book to catch up, and to the end of combat if need be.
	HW:On("UNIT_PET", function(self, unit)
		if unit ~= "player" then return end
		HW:After(0.3, function()
			HW:ResolveAllRows()      -- waits for the end of a fight by itself
		end)
	end)
	HW:On("LEARNED_SPELL_IN_SKILL_LINE", function() HW:ResolveAllRows() end)

	-- Anything deferred while the player was in combat happens here.
	-- Entering combat while dragging: PLAYER_REGEN_DISABLED fires just
	-- before lockdown takes hold, so the move can still be ended cleanly
	-- here instead of leaving the sigil glued to the cursor for the fight.
	HW:On("PLAYER_REGEN_DISABLED", function()
		-- The last moment before lockdown: whatever the buttons will cast
		-- during this fight is settled now, from a fresh read of the book.
		HW:ResolveAllRows()
		-- Tiles mid-fan would be frozen half-way for the fight.
		settleTiles()
		if sigil and sigil.isMoving then HW:FinishSigilDrag() end
		HW:ApplyCombatOpacity(true)
	end)

	HW:On("PLAYER_REGEN_ENABLED", function()
		HW:ApplyCombatOpacity(false)
		if HW.dragPending then HW:FinishSigilDrag() end
		if HW.geometryDirty then HW:ApplySigilPosition() end
		if HW.rowsDirty then HW:ResolveAllRows() end
	end)
end

function HW:RefreshLayout()
	if not sigil then return end

	-- Changing a setting mid-fight used to fire straight at a protected
	-- frame and produce "Interface action failed because of an AddOn".
	if InCombatLockdown() then
		HW.geometryDirty = true
		HW.rowsDirty = true
		return
	end

	HW:ApplySigilPosition()
	sigil:Rebuild()
	HW:ResolveAllRows()
	if HW.RefreshCount then HW:RefreshCount() end
	HW.animDriver:Show()
end
