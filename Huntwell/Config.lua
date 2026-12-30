-- Huntwell - Config.lua
-- The settings window: topics down the left, one topic at a time on the
-- right. Self-drawn; Blizzard's options API and dropdowns have churned
-- heavily in the Mainline family Forever is built on.
--
-- Every setting is one full-width row: what it is on the left with a line
-- saying what it does, its control on the right. Rows come from a handful of
-- builders below, so every page lines up with every other. A setting that
-- does nothing until another is on is greyed out until then.

local ADDON_NAME, HW = ...

local PANEL_NAME = "HuntwellConfigPanel"
if type(_G.UISpecialFrames) == "table" then table.insert(_G.UISpecialFrames, PANEL_NAME) end

local WIN_W, WIN_H = 690, 520
local NAV_W = 170                   -- topic list
local CX = NAV_W + 30               -- page's left edge
local CW = WIN_W - CX - 30          -- page's width
local FIRST_ROW = -82
local CONTROL_W = 190               -- sliders and buttons, on the right
local TEXT_W = CW - CONTROL_W - 16  -- a description never runs under a control
local ROW, ROW_TALL = 38, 48        -- without and with a description
local BOTTOM = 18                   -- clear space under the last row

local panel
local widgets = {}
local activePage = "look"

local function mix(a, b, t)
	return a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t
end

local function refreshAll()
	for _, w in ipairs(widgets) do
		if w.Refresh then w.Refresh() end
	end
end

local function label(parent, size, outline)
	local fs = parent:CreateFontString(nil, "OVERLAY")
	HW:SetFont(fs, size, outline)
	fs:SetJustifyH("LEFT")
	return fs
end

-------------------------------------------------
-- Rows
-------------------------------------------------

local Page = {}

-- The shared part of every row. opts: desc, needs (a db key that has to be
-- on for this to matter).
function Page:Row(name, opts, clickable)
	opts = opts or {}
	local h = opts.desc and ROW_TALL or ROW
	local row = CreateFrame(clickable and "Button" or "Frame", nil, self)
	row:SetSize(CW, h)
	row:SetPoint("TOPLEFT", self, "TOPLEFT", 0, self.y)
	table.insert(self.items, { top = self.y, h = h })
	self.y = self.y - h

	if not self.fresh then
		local cc = HW.COLORS.card
		local line = row:CreateTexture(nil, "BACKGROUND")
		line:SetColorTexture(cc[1], cc[2], cc[3], 0.10)
		line:SetHeight(1)
		line:SetPoint("TOPLEFT")
		line:SetPoint("TOPRIGHT")
	end
	self.fresh = false

	local text = label(row, 13)
	text:SetPoint("TOPLEFT", 0, opts.desc and -9 or -12)
	text:SetText(name)
	text:SetTextColor(unpack(HW.COLORS.text))
	row.text = text
	if opts.desc then
		local desc = label(row, 11)
		desc:SetPoint("TOPLEFT", 0, -27)
		desc:SetText(opts.desc)
		desc:SetTextColor(mix(HW.COLORS.dim, HW.COLORS.text, 0.35))
		row.desc = desc
	end

	row.needs = opts.needs
	-- Whether it has any effect right now.
	function row:Live() return not self.needs or HW.db[self.needs] and true or false end
	table.insert(widgets, row)
	return row
end

-- On or off. The whole row is the target, not just the little switch.
function Page:Switch(name, key, opts, onChange)
	local row = self:Row(name, opts, true)
	row.key = key

	local hover = row:CreateTexture(nil, "BACKGROUND")
	local cc = HW.COLORS.card
	hover:SetColorTexture(cc[1], cc[2], cc[3], 0.06)
	hover:SetPoint("TOPLEFT", -10, 0)
	hover:SetPoint("BOTTOMRIGHT", 10, 0)
	hover:Hide()

	local track = row:CreateTexture(nil, "ARTWORK")
	track:SetTexture(HW.MEDIA.switch)
	track:SetSize(38, 19)
	track:SetPoint("RIGHT", row, "RIGHT", 0, 0)
	local knob = row:CreateTexture(nil, "OVERLAY")
	knob:SetTexture(HW.MEDIA.mask)
	knob:SetSize(13, 13)

	row.Refresh = function()
		local on, live = HW.db[key] and true or false, row:Live()
		knob:ClearAllPoints()
		knob:SetPoint("CENTER", track, "CENTER", on and 9 or -9, 0)
		if on then
			track:SetVertexColor(unpack(HW.COLORS.fill))
			knob:SetVertexColor(1, 1, 0.96)
		else
			track:SetVertexColor(unpack(HW.COLORS.unlit))
			knob:SetVertexColor(unpack(HW.COLORS.dim))
		end
		row:SetAlpha(live and 1 or 0.35)
		row:EnableMouse(live)
		if not live then hover:Hide() end
	end
	row:SetScript("OnClick", function()
		HW.db[key] = not HW.db[key]
		if onChange then onChange(HW.db[key]) end
		refreshAll()
	end)
	row:SetScript("OnEnter", function() hover:Show() end)
	row:SetScript("OnLeave", function() hover:Hide() end)
	return row
end

function Page:Slider(name, key, minV, maxV, step, opts, onChange, format)
	local row = self:Row(name, opts)
	row.key = key
	local s = HW:CreateSlider(row, minV, maxV, step,
		function() return HW.db[key] end,
		function(v)
			HW.db[key] = v
			if onChange then onChange(v) end
		end,
		{ width = CONTROL_W, format = format })
	s:SetPoint("RIGHT", row, "RIGHT", 0, 0)
	row.slider = s
	row.Refresh = function()
		local live = row:Live()
		s.Refresh()
		s:SetLive(live)
		row:SetAlpha(live and 1 or 0.35)
	end
	return row
end

-- A button on the right. caption() gives its words, and false as well when
-- there is nothing for it to do.
function Page:Button(name, opts, caption, onClick)
	local row = self:Row(name, opts)
	local b = CreateFrame("Button", nil, row)
	b:SetSize(130, 26)
	b:SetPoint("RIGHT", row, "RIGHT", 0, 0)
	local fc = HW.COLORS.fill
	local edge = b:CreateTexture(nil, "BACKGROUND")
	edge:SetAllPoints()
	edge:SetColorTexture(fc[1], fc[2], fc[3], 0.75)
	local face = b:CreateTexture(nil, "BORDER")
	face:SetPoint("TOPLEFT", 1, -1)
	face:SetPoint("BOTTOMRIGHT", -1, 1)
	local text = label(b, 12)
	text:SetPoint("CENTER")
	local live = true
	local function paint(hover)
		local k = hover and 0.45 or 0.22
		face:SetColorTexture(fc[1] * k, fc[2] * k, fc[3] * k, 1)
	end
	row.Refresh = function()
		local words, enabled = caption()
		live = enabled ~= false and row:Live()
		text:SetText(words)
		text:SetTextColor(unpack(live and HW.COLORS.text or HW.COLORS.dim))
		edge:SetAlpha(live and 1 or 0.3)
		b:EnableMouse(live)
		row:SetAlpha(row:Live() and 1 or 0.35)
		paint(false)
	end
	b:SetScript("OnEnter", function() paint(live) end)
	b:SetScript("OnLeave", function() paint(false) end)
	b:SetScript("OnClick", function()
		if not live then return end
		onClick()
		refreshAll()
	end)
	row.button = b
	return row
end

-- A key binding, shown but set in the game's own Key Bindings.
function Page:Key(name, binding, opts)
	local row = self:Row(name, opts)
	local value = label(row, 12)
	value:SetPoint("RIGHT", row, "RIGHT", 0, 0)
	row.Refresh = function()
		local ok, key = pcall(_G.GetBindingKey, binding)
		key = ok and key or nil
		value:SetText(key or "No key set")
		value:SetTextColor(unpack(key and HW.COLORS.hot or HW.COLORS.dim))
	end
	return row
end

function Page:Section(name)
	self.y = self.y - 14
	local fs = label(self, 11, "OUTLINE")
	fs:SetPoint("TOPLEFT", self, "TOPLEFT", 0, self.y)
	fs:SetText(name)
	fs:SetTextColor(unpack(HW.COLORS.hot))
	table.insert(self.items, { top = self.y, h = 18 })
	self.y = self.y - 20
	self.fresh = true
	return fs
end

-------------------------------------------------
-- Pages
-------------------------------------------------

local function layout() HW:RefreshLayout() end
local function reminders() HW:RefreshReminders() end
local function whole(v) return tostring(math.floor(v + 0.5)) end
local function orOff(v) return v <= 0 and "Off" or whole(v) end

-- Themes are picked by looking at them: each choice is its own medallion.
local function themeChoices(p)
	local gap = 12
	local n = #HW.THEME_ORDER
	local w, h = math.floor((CW - gap * (n - 1)) / n), 122
	p.themes = {}
	for i, key in ipairs(HW.THEME_ORDER) do
		local theme = HW.THEMES[key]
		local b = CreateFrame("Button", nil, p)
		b:SetSize(w, h)
		b:SetPoint("TOPLEFT", p, "TOPLEFT", (i - 1) * (w + gap), p.y)
		local ac = theme.colors.accent
		local edge = b:CreateTexture(nil, "BACKGROUND")
		edge:SetAllPoints()
		edge:SetColorTexture(ac[1], ac[2], ac[3], 1)
		local face = b:CreateTexture(nil, "BORDER")
		face:SetPoint("TOPLEFT", 1, -1)
		face:SetPoint("BOTTOMRIGHT", -1, 1)
		local art = b:CreateTexture(nil, "ARTWORK")
		art:SetTexture(theme.sigil)
		art:SetSize(88, 88)
		art:SetPoint("TOP", b, "TOP", 0, -6)
		local name = label(b, 12)
		name:SetPoint("BOTTOM", b, "BOTTOM", 0, 8)
		name:SetText(theme.label)
		local pc = HW.COLORS.panel
		local function paint(hover)
			local on = HW.db.theme == key
			edge:SetAlpha(on and 0.9 or hover and 0.5 or 0.18)
			local k = on and 0.12 or 0.04
			face:SetColorTexture(pc[1] + ac[1] * k, pc[2] + ac[2] * k, pc[3] + ac[3] * k, 1)
			art:SetAlpha((on or hover) and 1 or 0.6)
			name:SetTextColor(unpack((on or hover) and HW.COLORS.text or HW.COLORS.dim))
		end
		b.Refresh = function() paint(false) end
		b:SetScript("OnEnter", function() paint(true) end)
		b:SetScript("OnLeave", function() paint(false) end)
		b:SetScript("OnClick", function() if HW.db.theme ~= key then HW:ApplyTheme(key) end end)
		if i == 1 then b.key = "theme" end
		p.themes[key] = b
		table.insert(widgets, b)
	end
	table.insert(p.items, { top = p.y, h = h })
	p.y = p.y - h - 10
	p.fresh = true
end

local PAGES = {
	{ key = "look", nav = "Medallion", title = "Medallion",
		sub = "Left-click it for spells, right-click for settings, drag to move it.",
		build = function(p)
			themeChoices(p)
			p:Slider("Size", "sigilScale", 0.7, 1.6, 0.05, nil, layout,
				function(v) return whole(v * 100) .. "%" end)
			p:Slider("Visibility in combat", "combatOpacity", 0, 100, 5,
				{ desc = "At 0 it hides until the fight ends." },
				function(v) HW:PreviewCombatOpacity(v) end,
				function(v) return v <= 0 and "Hidden" or whole(v) .. "%" end)
			p:Switch("Lock in place", "locked", { desc = "Stops you dragging it by accident." })
			p:Button("Position", { desc = "Lost it? This puts it back near the middle." },
				function() return "Reset" end,
				function()
					HW.db.sigilPoint = { "CENTER", "UIParent", "CENTER", -220, -60 }
					HW:ApplySigilPosition()
				end)
			p:Key("Healing potion key", "CLICK HuntwellPotionButton:LeftButton",
				{ desc = "Uses your best potion. Set it in Key Bindings, under Huntwell." })
		end },

	{ key = "menu", nav = "Spell menu", title = "Spell menu",
		sub = "The spells that open around the medallion when you click it.",
		build = function(p)
			p:Switch("Open upward", "rowsAbove",
				{ desc = "Turn off if the medallion is near the top of your screen." }, layout)
			p:Switch("Close after casting", "closeAfterCast", nil, function() HW:ApplyCloseAfterCast() end)
			p:Slider("Distance from the medallion", "rowGap", 4, 60, 2, nil, layout)
			p:Slider("Space between spells", "tileSpacing", 2, 20, 1, nil, layout)
			p:Button("Hidden spells", { desc = "Shift-right-click a spell in the menu to hide it." },
				function()
					local n = HW:HiddenSpellCount()
					if n == 0 then return "None hidden", false end
					return ("Show all (%d)"):format(n)
				end,
				function() HW:ShowSpells() end)
		end },

	{ key = "pet", nav = "Pet", title = "Pet",
		sub = "Help keeping your pet alive, fed and happy.",
		build = function(p)
			p:Switch("Missing or dead", "remindPet",
				{ desc = "Shows a button to call or revive it." }, reminders)
			p:Switch("Hungry", "remindFeed",
				{ desc = "Shows a button to feed it from your bags." }, reminders)
			p:Switch("Mood on the medallion", "petBadge",
				{ desc = "Green is happy, yellow is content, red is unhappy." },
				function() HW:UpdatePetBadge() end)
			p:Switch("Pet can learn something", "remindTraining",
				{ desc = "When it can afford a rank it couldn't before." }, reminders)
			p:Slider("Low food warning", "petFoodWarnAt", 0, 40, 1,
				{ desc = "When you have fewer meals than this." }, reminders, orOff)
			p:Key("Pet key", "CLICK HuntwellPetButton:LeftButton",
				{ desc = "Calls, revives, feeds or mends it. Set it in Key Bindings." })
		end },

	{ key = "ammo", nav = "Ammo", title = "Ammo",
		sub = "Keeps you stocked, so you never run dry mid-fight.",
		build = function(p)
			p:Switch("Keep my quiver or pouch full", "stockAmmo",
				{ desc = "Moves spare ammo there from your other bags." },
				function() HW:QueueAmmoStock() end)
			p:Switch("Nothing equipped", "remindAmmo",
				{ desc = "Shows a button to equip your best ammo." }, reminders)
			p:Slider("Low ammo warning", "ammoWarnAt", 0, 1000, 50,
				{ desc = "When you have fewer shots than this." },
				function() HW:RefreshCount() end, orOff)
			p:Section("AT VENDORS")
			p:Switch("Buy ammo for me", "buyAmmo", { desc = "Happens when you open a vendor who sells it." })
			p:Switch("Buy the best I can use", "buyAmmoBest",
				{ desc = "Off buys more of what you have equipped.", needs = "buyAmmo" })
			p:Slider("Until I have", "buyAmmoTo", 200, 4000, 200, { needs = "buyAmmo" })
			p:Slider("Spending no more than", "buyAmmoMax", 5, 500, 5, { needs = "buyAmmo" }, nil,
				function(v) return HW:MoneyText(math.floor(v + 0.5) * 100) end)
		end },

	{ key = "tracker", nav = "Target tracker", title = "Target tracker",
		sub = "In a fight, each spell is crossed out until it's on your target.",
		build = function(p)
			p:Switch("Use the tracker", "trackTarget", nil, function() HW:UpdateTracker() end)
			-- The spells take as many lines as they need; the options follow.
			local tail = CreateFrame("Frame", nil, p)
			tail:SetSize(CW, 10)
			for k, v in pairs(Page) do tail[k] = v end
			tail.items, tail.y, tail.fresh = {}, 0, false
			tail:Switch("Only on elites and bosses", "trackElites", { needs = "trackTarget" })
			tail:Switch("Before the fight too", "trackEarly", { needs = "trackTarget" })
			tail:Button("Position", { needs = "trackTarget" },
				function() return "Move it" end,
				function()
					if HW:TrackedCount() == 0 and not HW:KnowsTraps() then
						HW:Print("pick a spell first, so there's something to move.")
						return
					end
					panel:Hide()
					HW:MoveTracker(true)
				end)
			p.tail = tail
			HW:BuildTrackGrid(p, CW, p.y - 14, WIN_H + p.y - 14 + tail.y - BOTTOM)
		end },

	{ key = "alerts", nav = "Alerts", title = "Alerts",
		sub = "Other things worth a nudge.",
		build = function(p)
			p:Switch("No Aspect", "remindAspect",
				{ desc = "Shows a button for the last one you used." }, reminders)
			p:Switch("Cheetah or Pack in a fight", "warnCheetah",
				{ desc = "Being hit with either one on dazes you." })
			p:Switch("Trap timers", "trapTimers",
				{ desc = "Beside the target tracker's icons." }, function() HW:UpdateTraps() end)
			p:Switch("Dungeon check", "dungeonCheck",
				{ desc = "Lists what you're short of when you go in." })
			p:Switch("Casting an old rank", "rankWarnings",
				{ desc = "Tells you when a button isn't your highest rank." })
			p:Switch("New ranks", "barUpdates",
				{ desc = "Offers to update your action bars after training." },
				function() HW:CheckBars() end)
		end },
}

-------------------------------------------------
-- Window
-------------------------------------------------

local function build()
	local f = HW:CreatePanel(UIParent, WIN_W, WIN_H, 0.985)
	f:SetPoint("CENTER", UIParent, "CENTER", 0, 30)
	f:SetFrameStrata("DIALOG")
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", f.StopMovingOrSizing)
	f:Hide()

	local cc = HW.COLORS.card
	local mark = f:CreateTexture(nil, "ARTWORK")
	mark:SetTexture(HW.MEDIA.sigil)
	mark:SetSize(40, 40)
	mark:SetPoint("TOPLEFT", 16, -16)
	local word = label(f, 16, "OUTLINE")
	word:SetPoint("TOPLEFT", 62, -20)
	word:SetText(HW:Wordmark())
	local version = label(f, 10)
	version:SetPoint("TOPLEFT", 63, -39)
	version:SetText("v" .. HW.VERSION)
	version:SetTextColor(unpack(HW.COLORS.dim))

	local divider = f:CreateTexture(nil, "BORDER")
	divider:SetColorTexture(cc[1], cc[2], cc[3], 0.14)
	divider:SetWidth(1)
	divider:SetPoint("TOPLEFT", f, "TOPLEFT", NAV_W, -16)
	divider:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", NAV_W, 16)

	local help = label(f, 10)
	help:SetPoint("BOTTOMLEFT", 20, 18)
	help:SetText("/hunt lists commands")
	help:SetTextColor(unpack(HW.COLORS.dim))

	local close = CreateFrame("Button", nil, f)
	close:SetSize(26, 26)
	close:SetPoint("TOPRIGHT", -12, -12)
	close:SetFrameLevel((f:GetFrameLevel() or 1) + 10)
	local cross = label(close, 17, "OUTLINE")
	cross:SetPoint("CENTER")
	cross:SetText("\195\151")
	cross:SetTextColor(unpack(HW.COLORS.close))
	close:SetScript("OnEnter", function() cross:SetTextColor(unpack(HW.COLORS.hover)) end)
	close:SetScript("OnLeave", function() cross:SetTextColor(unpack(HW.COLORS.close)) end)
	close:SetScript("OnClick", function() f:Hide() end)

	f.pages, f.nav = {}, {}
	for i, def in ipairs(PAGES) do
		local p = CreateFrame("Frame", nil, f)
		p:SetPoint("TOPLEFT", f, "TOPLEFT", CX, 0)
		p:SetSize(CW, WIN_H)
		p:Hide()
		for k, v in pairs(Page) do p[k] = v end
		p.items, p.y, p.fresh = {}, FIRST_ROW, true

		local title = label(p, 19)
		title:SetPoint("TOPLEFT", 0, -22)
		title:SetText(def.title)
		title:SetTextColor(unpack(HW.COLORS.text))
		local sub = label(p, 11)
		sub:SetPoint("TOPLEFT", 0, -49)
		sub:SetText(def.sub)
		sub:SetTextColor(mix(HW.COLORS.dim, HW.COLORS.text, 0.35))
		def.build(p)
		f.pages[def.key] = p

		local b = CreateFrame("Button", nil, f)
		b:SetSize(NAV_W - 1, 34)
		b:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -78 - (i - 1) * 36)
		local back = b:CreateTexture(nil, "BACKGROUND")
		back:SetAllPoints()
		back:SetColorTexture(cc[1], cc[2], cc[3], 0.10)
		local bar = b:CreateTexture(nil, "ARTWORK")
		bar:SetColorTexture(unpack(HW.COLORS.fill))
		bar:SetWidth(3)
		bar:SetPoint("TOPLEFT")
		bar:SetPoint("BOTTOMLEFT")
		local text = label(b, 13)
		text:SetPoint("LEFT", b, "LEFT", 20, 0)
		text:SetText(def.nav)
		b.paint = function(hover)
			local on = activePage == def.key
			back:SetAlpha(on and 1 or hover and 0.5 or 0)
			bar:SetAlpha(on and 1 or 0)
			text:SetTextColor(mix(HW.COLORS.dim, HW.COLORS.text, on and 1 or hover and 0.8 or 0.4))
		end
		b:SetScript("OnEnter", function() b.paint(true) end)
		b:SetScript("OnLeave", function() b.paint(false) end)
		b:SetScript("OnClick", function() f:ShowPage(def.key) end)
		f.nav[def.key] = b
	end

	function f:ShowPage(key)
		activePage = f.pages[key] and key or "look"
		for k, p in pairs(f.pages) do p:SetShown(k == activePage) end
		for _, b in pairs(f.nav) do b.paint(false) end
		refreshAll()
		HW:RefreshTrackGrid()
	end
	f:HookScript("OnShow", function()
		HW:MoveTracker(false)
		f:ShowPage(activePage)
	end)
	return f
end

-- Every setting the window offers, by db key. The tests check nothing in
-- the db has gone missing from it.
function HW:ConfigKeys()
	local out = {}
	for _, w in ipairs(widgets) do
		if w.key then out[w.key] = true end
	end
	return out
end

-- A theme change draws the window again in the new colours: cheaper and far
-- less error-prone than re-tinting every texture. It reopens where it was.
function HW:RebuildConfig()
	if not panel then return end
	local wasShown = panel:IsShown()
	local point, _, relPoint, px, py = panel:GetPoint()
	panel:Hide()
	panel = nil
	widgets = {}
	if wasShown then
		HW:ToggleConfig()
		if point then
			panel:ClearAllPoints()
			panel:SetPoint(point, UIParent, relPoint, px, py)
		end
	end
end

function HW:RefreshConfig()
	if panel and panel:IsShown() then
		refreshAll()
		HW:RefreshTrackGrid()
	end
end

function HW:ToggleConfig()
	if not panel then
		panel = build()
		-- The game closes the frames named in its list on Esc. Pointing the
		-- name at the current window keeps that true after a theme change.
		_G[PANEL_NAME] = panel
	end
	HW.configPanel = panel
	if panel:IsShown() then panel:Hide() else panel:Show() end
end

function HW:OpenConfigPage(key)
	activePage = key
	if panel and panel:IsShown() then panel:ShowPage(key) else HW:ToggleConfig() end
end
