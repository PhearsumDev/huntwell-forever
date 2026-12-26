-- Huntwell - Media.lua
-- Texture paths, palette, animation helpers, and the shared widget
-- factory (diamond icon tiles, checkboxes, sliders).
--
-- The sigil is a trophy ring of claws, fangs and feathers, and the tiles are diamonds: the
-- silhouette and the palette are what make each addon in the family
-- recognisable, so each has its own.

local ADDON_NAME, HW = ...

local PATH = "Interface\\AddOns\\Huntwell\\Media\\"

HW.MEDIA = {
	sigil     = PATH .. "sigil.tga",      -- the trophy ring (swapped per theme)
	switch     = PATH .. "switch.tga",    -- pill, for on/off settings
	tileframe  = PATH .. "tileframe.tga", -- iron frame round a spell tile
	tileinlay  = PATH .. "tileinlay.tga", -- thin line inside it, in the category's colour
	badge      = PATH .. "badge.tga",     -- pet mood badge: rim and backing
	badgepaw   = PATH .. "badgepaw.tga",  -- the paw on it, tinted by mood
	cross = PATH .. "cross.tga",      -- over a tracked spell the target is missing
	tileselect = PATH .. "tileselect.tga",-- rim round the tile that is open
	tilemask   = PATH .. "tilemask.tga",  -- cuts icons to a diamond
	glow      = PATH .. "glow.tga",
	mask      = PATH .. "mask.tga",       -- circle, for panel corners only
}

-------------------------------------------------
-- Themes
-------------------------------------------------
-- Themes are named after Aspects. A theme is a palette plus the one
-- texture drawn in colour (the sigil); every other texture is neutral and tinted from the
-- palette. Category tiles keep their own colours in every theme -- those
-- say what a row is, not what the addon looks like.
--
-- Roles:
--   accent  the theme's colour: sigil halo, accents (green, amber or teal)
--   hot     its bright core: lit notches, headings, values
--   bone    near-white text on the sigil      text   panel text
--   dim     secondary text                     muted  version number
--   danger  "no ammo" -- must stand out against the theme's own accent
--   panel   panel background                   sheen  panel top edge
--   bevel   hairlines                          card   card wash
--   track/fill/thumb  sliders                  unlit  unlit notches
--   checkOff/checkOn/checkGlow  checkboxes     hover  text under the mouse
--   close   the panel's close cross

HW.THEMES = {
	wild = {
		label = "Wild", sigil = PATH .. "sigil.tga",
		colors = {
			accent = { 0.56, 0.84, 0.18 }, hot = { 0.95, 0.96, 0.60 }, bone = { 0.92, 0.90, 0.83 },
			text = { 0.92, 0.90, 0.83 }, dim = { 0.53, 0.52, 0.42 }, muted = { 0.47, 0.46, 0.37 },
			danger = { 0.92, 0.32, 0.26 }, ash = { 0.08, 0.07, 0.06 }, plate = { 0.14, 0.12, 0.09 },
			panel = { 0.06, 0.05, 0.04 }, sheen = { 0.40, 0.46, 0.26 }, bevel = { 0.60, 0.52, 0.35 },
			card = { 0.70, 0.85, 0.40 }, track = { 0.15, 0.15, 0.10 }, fill = { 0.46, 0.66, 0.26 },
			thumb = { 0.86, 0.80, 0.52 }, unlit = { 0.25, 0.24, 0.18 }, checkOff = { 0.46, 0.44, 0.32 },
			checkOn = { 0.62, 0.82, 0.36 }, checkGlow = { 0.60, 0.85, 0.32 }, hover = { 0.92, 0.88, 0.62 },
			close = { 0.62, 0.60, 0.48 },
		},
	},
	hawk = {
		label = "Hawk", sigil = PATH .. "sigil_hawk.tga",
		colors = {
			accent = { 0.91, 0.64, 0.17 }, hot = { 1.00, 0.91, 0.60 }, bone = { 0.94, 0.90, 0.82 },
			text = { 0.94, 0.90, 0.82 }, dim = { 0.58, 0.50, 0.40 }, muted = { 0.52, 0.45, 0.35 },
			danger = { 0.95, 0.22, 0.35 }, ash = { 0.10, 0.07, 0.05 }, plate = { 0.15, 0.11, 0.08 },
			panel = { 0.07, 0.05, 0.04 }, sheen = { 0.58, 0.42, 0.20 }, bevel = { 0.66, 0.52, 0.32 },
			card = { 1.00, 0.72, 0.30 }, track = { 0.20, 0.15, 0.10 }, fill = { 0.86, 0.58, 0.16 },
			thumb = { 1.00, 0.86, 0.52 }, unlit = { 0.30, 0.24, 0.17 }, checkOff = { 0.55, 0.45, 0.32 },
			checkOn = { 0.95, 0.70, 0.28 }, checkGlow = { 1.00, 0.70, 0.24 }, hover = { 1.00, 0.88, 0.60 },
			close = { 0.72, 0.62, 0.48 },
		},
	},
	viper = {
		label = "Viper", sigil = PATH .. "sigil_viper.tga",
		colors = {
			accent = { 0.18, 0.78, 0.69 }, hot = { 0.78, 1.00, 0.91 }, bone = { 0.86, 0.93, 0.90 },
			text = { 0.86, 0.93, 0.90 }, dim = { 0.44, 0.55, 0.52 }, muted = { 0.38, 0.50, 0.47 },
			danger = { 0.98, 0.48, 0.30 }, ash = { 0.04, 0.07, 0.07 }, plate = { 0.07, 0.11, 0.11 },
			panel = { 0.03, 0.05, 0.05 }, sheen = { 0.20, 0.48, 0.44 }, bevel = { 0.36, 0.56, 0.52 },
			card = { 0.30, 0.95, 0.85 }, track = { 0.09, 0.16, 0.15 }, fill = { 0.16, 0.64, 0.58 },
			thumb = { 0.70, 0.95, 0.82 }, unlit = { 0.15, 0.23, 0.22 }, checkOff = { 0.32, 0.48, 0.45 },
			checkOn = { 0.30, 0.85, 0.75 }, checkGlow = { 0.28, 0.88, 0.78 }, hover = { 0.75, 1.00, 0.88 },
			close = { 0.50, 0.66, 0.62 },
		},
	},
}
HW.THEME_ORDER = { "wild", "hawk", "viper" }

-- HW.COLORS holds the active palette. Its tables are filled in place, never
-- replaced, so code holding HW.COLORS.danger sees the new colour.
HW.COLORS = {}

local function loadTheme(key)
	local theme = HW.THEMES[key] or HW.THEMES.wild
	for role, c in pairs(theme.colors) do
		local slot = HW.COLORS[role]
		if not slot then
			slot = {}
			HW.COLORS[role] = slot
		end
		slot[1], slot[2], slot[3] = c[1], c[2], c[3]
	end
	HW.MEDIA.sigil = theme.sigil
	HW.activeTheme = HW.THEMES[key] and key or "wild"
end
loadTheme("wild")

-- Colours only, for before anything is drawn (at login).
function HW:LoadTheme(key) loadTheme(key) end

-- Colours, and everything already on screen.
function HW:ApplyTheme(key)
	loadTheme(key)
	if HW.db then HW.db.theme = HW.activeTheme end
	if HW.ApplySigilTheme then HW:ApplySigilTheme() end
	if HW.RebuildConfig then HW:RebuildConfig() end
end

function HW:Hex(c)
	local function b(v) return math.floor(math.max(0, math.min(1, v)) * 255 + 0.5) end
	return ("%02x%02x%02x"):format(b(c[1]), b(c[2]), b(c[3]))
end

-- The name, in the theme's two colours.
function HW:Wordmark()
	return ("|cff%sHunt|r|cff%swell|r"):format(HW:Hex(HW.COLORS.accent), HW:Hex(HW.COLORS.hot))
end

-------------------------------------------------
-- Easing + fade driver
-------------------------------------------------

HW.Ease = {}

function HW.Ease.outBack(t)
	local c1, c3 = 1.70158, 2.70158
	local u = t - 1
	return 1 + c3 * u * u * u + c1 * u * u
end

function HW.Ease.outCubic(t)
	local u = 1 - t
	return 1 - u * u * u
end

function HW.Ease.inCubic(t)
	return t * t * t
end

local fades = {}
local fadeDriver = CreateFrame("Frame")
fadeDriver:SetScript("OnUpdate", function(_, elapsed)
	local any = false
	for region, f in pairs(fades) do
		any = true
		f.elapsed = f.elapsed + elapsed
		local p = f.duration > 0 and math.min(f.elapsed / f.duration, 1) or 1
		region:SetAlpha(f.from + (f.to - f.from) * HW.Ease.outCubic(p))
		if p >= 1 then fades[region] = nil end
	end
	if not any then fadeDriver:Hide() end
end)
fadeDriver:Hide()
HW.fadeDriver = fadeDriver   -- the tests tick it

function HW:FadeTo(region, to, duration)
	if not region then return end
	fades[region] = { from = region:GetAlpha(), to = to, duration = duration or 0.16, elapsed = 0 }
	fadeDriver:Show()
end

-------------------------------------------------
-- Diamond icon tile
-------------------------------------------------
-- `template` is passed straight to CreateFrame so callers can request
-- SecureActionButtonTemplate for the spell row and nil for plain UI
-- buttons. Deliberately no BackdropTemplate mixing on secure frames.

function HW:CreateIconButton(parent, size, template, color)
	local b = CreateFrame("Button", nil, parent, template)
	b:SetSize(size, size)

	local glow = b:CreateTexture(nil, "BACKGROUND")
	glow:SetTexture(HW.MEDIA.glow)
	glow:SetBlendMode("ADD")
	glow:SetPoint("CENTER")
	glow:SetSize(size * 2.05, size * 2.05)
	local accent = color or HW.COLORS.accent
	glow:SetVertexColor(accent[1], accent[2], accent[3])
	glow:SetAlpha(0)
	b.glow = glow

	local icon = b:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("CENTER")
	-- Diamond crop. A diamond covers half its bounding square, so the icon
	-- is drawn large and the mask trims it to sit just under the bezel. If
	-- this client has no SetMask, a small square crop that fits wholly
	-- inside the diamond stands in -- smaller, but nothing pokes out.
	if icon.SetMask and pcall(icon.SetMask, icon, HW.MEDIA.tilemask) then
		icon:SetSize(size * 0.92, size * 0.92)
		b.iconMasked = true
	else
		icon:SetSize(size * 0.40, size * 0.40)
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	end
	b.icon = icon

	-- Darkens the icon when the ability can't be used right now. Drawn
	-- with the diamond mask itself: a flat square would darken the
	-- corners outside the tile.
	local shade = b:CreateTexture(nil, "OVERLAY", nil, 1)
	shade:SetAllPoints(icon)
	if b.iconMasked then
		shade:SetTexture(HW.MEDIA.tilemask)
		shade:SetVertexColor(0, 0, 0, 0.55)
	else
		shade:SetColorTexture(0, 0, 0, 0.55)
	end
	shade:Hide()
	b.shade = shade

	-- Iron frame in its own colours, and inside it a thin line in the
	-- category's.
	local frame = b:CreateTexture(nil, "OVERLAY", nil, 2)
	frame:SetTexture(HW.MEDIA.tileframe)
	frame:SetPoint("CENTER")
	frame:SetSize(size * 1.14, size * 1.14)
	b.frameArt = frame

	local ring = b:CreateTexture(nil, "OVERLAY", nil, 3)
	ring:SetTexture(HW.MEDIA.tileinlay)
	ring:SetPoint("CENTER")
	ring:SetSize(size * 1.14, size * 1.14)
	ring:SetVertexColor(accent[1], accent[2], accent[3])
	b.ring = ring

	-- Drawn a size larger than the tile, so the open one looks bigger.
	-- Alpha is all that ever changes: the tile itself can't be resized in
	-- combat.
	local rim = b:CreateTexture(nil, "BACKGROUND", nil, 1)
	rim:SetTexture(HW.MEDIA.tileselect)
	rim:SetPoint("CENTER")
	rim:SetSize(size * 1.42, size * 1.42)
	rim:SetVertexColor(accent[1] * 0.6 + 0.4, accent[2] * 0.6 + 0.4, accent[3] * 0.6 + 0.4)
	rim:SetAlpha(0)
	b.rim = rim

	local cooldown
	local ok = HW:ModuleEnabled("cooldowns") and pcall(function()
		cooldown = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
		cooldown:SetAllPoints(icon)
		cooldown:SetDrawEdge(false)
		cooldown:SetSwipeColor(0, 0, 0, 0.7)
		if cooldown.SetUseCircularEdge then cooldown:SetUseCircularEdge(false) end
		-- The swipe takes the tile's shape where the client allows it;
		-- otherwise it is a square over a diamond, which still reads.
		if cooldown.SetSwipeTexture then
			pcall(cooldown.SetSwipeTexture, cooldown, HW.MEDIA.tilemask)
		end
	end)
	b.cooldown = ok and cooldown or nil

	b:HookScript("OnEnter", function(self)
		HW:FadeTo(self.glow, 0.85, 0.12)
		self.ring:SetVertexColor(1, 1, 1)
	end)
	b:HookScript("OnLeave", function(self)
		HW:FadeTo(self.glow, self.selected and 0.8 or 0, 0.22)
		local c = self.ringColor or HW.COLORS.accent
		self.ring:SetVertexColor(c[1], c[2], c[3])
	end)

	b.ringColor = color or HW.COLORS.accent
	return b
end

function HW:SetButtonSelected(button, selected)
	button.selected = selected
	HW:FadeTo(button.glow, selected and 0.8 or 0, 0.18)
	HW:FadeTo(button.rim, selected and 1 or 0, 0.18)
end

function HW:SetButtonUsable(button, usable)
	if usable then
		button.shade:Hide()
		button.icon:SetVertexColor(1, 1, 1)
	else
		button.shade:Show()
		button.icon:SetVertexColor(0.80, 0.52, 0.42)
	end
end

-------------------------------------------------
-- Panel chrome
-------------------------------------------------

-- Nine-sliced. Stretching a single rounded texture across the whole frame
-- scales its corners with the frame, so a tall narrow panel came out as a
-- lozenge. The corner art is drawn at a fixed size instead, with flat fills
-- between it, which stays crisp at any width or height.
function HW:CreatePanel(parent, width, height, alpha)
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(width, height)

	local R = 14
	local pc = HW.COLORS.panel
	local cr, cg, cb, ca = pc[1], pc[2], pc[3], alpha or 0.96

	-- The circular mask gives four quarter-circles, one per corner.
	local quads = {
		{ "TOPLEFT",     0,   0.5, 0,   0.5 },
		{ "TOPRIGHT",    0.5, 1,   0,   0.5 },
		{ "BOTTOMLEFT",  0,   0.5, 0.5, 1   },
		{ "BOTTOMRIGHT", 0.5, 1,   0.5, 1   },
	}
	for _, q in ipairs(quads) do
		local t = f:CreateTexture(nil, "BACKGROUND")
		t:SetTexture(HW.MEDIA.mask)
		t:SetTexCoord(q[2], q[3], q[4], q[5])
		t:SetVertexColor(cr, cg, cb, ca)
		t:SetSize(R, R)
		t:SetPoint(q[1])
	end

	local function strip(layer)
		local t = f:CreateTexture(nil, layer or "BACKGROUND")
		t:SetColorTexture(cr, cg, cb, ca)
		return t
	end

	local top = strip()
	top:SetPoint("TOPLEFT", R, 0)
	top:SetPoint("TOPRIGHT", -R, 0)
	top:SetHeight(R)

	local bottom = strip()
	bottom:SetPoint("BOTTOMLEFT", R, 0)
	bottom:SetPoint("BOTTOMRIGHT", -R, 0)
	bottom:SetHeight(R)

	local mid = strip()
	mid:SetPoint("TOPLEFT", 0, -R)
	mid:SetPoint("BOTTOMRIGHT", 0, R)

	-- A faint line along the top so the panel reads as a surface.
	local sheen = f:CreateTexture(nil, "BORDER")
	local sc = HW.COLORS.sheen
	sheen:SetColorTexture(sc[1], sc[2], sc[3], 0.55)
	sheen:SetPoint("TOPLEFT", R, -1)
	sheen:SetPoint("TOPRIGHT", -R, -1)
	sheen:SetHeight(1)

	return f
end

-------------------------------------------------
-- Slider
-------------------------------------------------
-- A thin track with a round knob, and the value to its right. Drag the knob
-- or click anywhere along the track. The caller supplies the label.
--
-- opts.width:  overall width, value included (default 190)
-- opts.format: function(value) -> the text shown
--
-- Refresh() only redraws. It used to go through the setter, so merely
-- opening the panel re-ran every slider's side effect -- a full relayout
-- per slider, every time.

local VALUE_W = 54

function HW:CreateSlider(parent, minV, maxV, step, getter, setter, opts)
	opts = opts or {}
	local total = opts.width or 190
	local width = total - VALUE_W
	local f = CreateFrame("Frame", nil, parent)
	f:SetSize(total, 24)

	local valueText = f:CreateFontString(nil, "OVERLAY")
	HW:SetFont(valueText, 12)
	valueText:SetPoint("RIGHT", f, "RIGHT", 0, 0)
	valueText:SetTextColor(unpack(HW.COLORS.text))
	f.valueText = valueText

	local track = f:CreateTexture(nil, "BACKGROUND")
	track:SetColorTexture(unpack(HW.COLORS.unlit))
	track:SetSize(width, 3)
	track:SetPoint("LEFT", f, "LEFT", 0, 0)

	local fill = f:CreateTexture(nil, "BORDER")
	fill:SetColorTexture(unpack(HW.COLORS.fill))
	fill:SetHeight(3)
	fill:SetPoint("LEFT", track, "LEFT", 0, 0)

	local knob = f:CreateTexture(nil, "OVERLAY")
	knob:SetTexture(HW.MEDIA.mask)
	knob:SetSize(13, 13)
	knob:SetVertexColor(unpack(HW.COLORS.text))

	local function snap(value)
		value = math.max(minV, math.min(maxV, value))
		if step and step > 0 then
			value = math.floor((value - minV) / step + 0.5) * step + minV
		end
		return value
	end

	local function show(value)
		local pct = (value - minV) / (maxV - minV)
		fill:SetWidth(math.max(1, width * pct))
		knob:ClearAllPoints()
		knob:SetPoint("CENTER", track, "LEFT", 6 + (width - 12) * pct, 0)
		valueText:SetText(opts.format and opts.format(value) or tostring(math.floor(value + 0.5)))
	end

	local last
	local function set(value)
		value = snap(value)
		show(value)
		if value ~= last then
			last = value
			setter(value)
		end
	end

	local function fromCursor()
		local scale = f:GetEffectiveScale()
		local x = GetCursorPosition() / scale - track:GetLeft()
		set(minV + (maxV - minV) * math.max(0, math.min(1, (x - 6) / (width - 12))))
	end

	-- One target for the track and its knob, a comfortable height.
	local dragging = false
	local hit = CreateFrame("Button", nil, f)
	hit:SetSize(width, 24)
	hit:SetPoint("LEFT", f, "LEFT", 0, 0)
	hit:SetScript("OnMouseDown", function() dragging = true fromCursor() end)
	hit:SetScript("OnMouseUp", function() dragging = false end)
	hit:SetScript("OnHide", function() dragging = false end)
	hit:SetScript("OnEnter", function() knob:SetVertexColor(1, 1, 1) end)
	hit:SetScript("OnLeave", function() knob:SetVertexColor(unpack(HW.COLORS.text)) end)
	f:SetScript("OnUpdate", function() if dragging then fromCursor() end end)

	function f:SetLive(live) hit:EnableMouse(live) end
	f.Refresh = function()
		local v = snap(tonumber(getter()) or minV)
		last = v
		show(v)
	end
	f.Set = set           -- for the tests: what a drag to `value` does
	f.Refresh()
	return f
end
