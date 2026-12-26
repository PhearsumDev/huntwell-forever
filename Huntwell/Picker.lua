-- Huntwell - Picker.lua
-- The spells on the settings window's Target tracker page. Each is its own
-- icon: lit when tracked, dark when not, and clicking it switches.

local ADDON_NAME, HW = ...

local PER_LINE = 6
local CELL_H = 74
local TILE = 38

local grid                     -- replaced along with the window
local cells = {}               -- reused; built as needed
local page = 1
local showAll = false          -- attacks not known to leave a debuff as well

local function getCell(i)
	if cells[i] then return cells[i] end
	local w = grid.w / PER_LINE
	local cell = HW:CreateIconButton(grid, TILE, nil, HW.COLORS.accent)
	cell:SetPoint("TOP", grid, "TOPLEFT",
		((i - 1) % PER_LINE + 0.5) * w, -30 - math.floor((i - 1) / PER_LINE) * CELL_H)
	local name = cell:CreateFontString(nil, "OVERLAY")
	HW:SetFont(name, 10)
	name:SetPoint("TOP", cell, "BOTTOM", 0, -5)
	name:SetWidth(w - 6)
	name:SetJustifyH("CENTER")
	name:SetWordWrap(true)
	cell.name = name
	cell:SetScript("OnClick", function(self)
		local ok, why = HW:SetTracked(self.choice, not self.choice.on())
		grid.note = not ok and why or nil
		HW:RefreshConfig()
	end)
	cell:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		local ok = GameTooltip.SetSpellByID and pcall(GameTooltip.SetSpellByID, GameTooltip, self.choice.id)
		if not ok then GameTooltip:SetText(self.choice.label, 1, 0.82, 0.3) end
		GameTooltip:Show()
	end)
	cell:HookScript("OnLeave", function() GameTooltip:Hide() end)
	cells[i] = cell
	return cell
end

local function link(point, x, onClick)
	local b = CreateFrame("Button", nil, grid)
	b:SetSize(170, 20)
	local fs = b:CreateFontString(nil, "OVERLAY")
	HW:SetFont(fs, 11)
	fs:SetPoint(point)
	fs:SetTextColor(unpack(HW.COLORS.hot))
	b.text = fs
	b:SetScript("OnEnter", function() fs:SetTextColor(unpack(HW.COLORS.hover)) end)
	b:SetScript("OnLeave", function() fs:SetTextColor(unpack(HW.COLORS.hot)) end)
	b:SetScript("OnClick", onClick)
	return b
end

-- On `parent` from y down, w wide, with at most `room` of height. Whatever
-- is in parent.tail is kept directly underneath.
function HW:BuildTrackGrid(parent, w, y, room)
	grid, cells, page = CreateFrame("Frame", nil, parent), {}, 1
	HW.trackGrid = grid
	grid.w, grid.top = w, y
	grid.lines = math.max(1, math.floor((room - 30 - 26) / CELL_H))
	grid.tail = parent.tail
	grid:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
	grid:SetSize(w, room)

	local head = grid:CreateFontString(nil, "OVERLAY")
	HW:SetFont(head, 11, "OUTLINE")
	head:SetPoint("TOPLEFT")
	head:SetText("CLICK A SPELL TO TRACK IT")
	head:SetTextColor(unpack(HW.COLORS.hot))
	local status = grid:CreateFontString(nil, "OVERLAY")
	HW:SetFont(status, 11)
	status:SetPoint("TOPRIGHT")
	grid.status = status
	local empty = grid:CreateFontString(nil, "OVERLAY")
	HW:SetFont(empty, 12)
	empty:SetPoint("TOPLEFT", 0, -34)
	empty:SetText("Nothing yet. Spells appear here as you learn them.")
	empty:SetTextColor(unpack(HW.COLORS.dim))
	grid.empty = empty

	grid.toggle = link("LEFT", 0, function()
		showAll, page = not showAll, 1
		HW:RefreshTrackGrid()
	end)
	grid.more = link("RIGHT", 0, function()
		page = page + 1
		HW:RefreshTrackGrid()
	end)
end

function HW:RefreshTrackGrid()
	if not grid or not grid:IsVisible() then return end
	local debuffs, rest = HW:TrackChoices()
	local list = {}
	for _, c in ipairs(debuffs) do table.insert(list, c) end
	for _, c in ipairs(rest) do
		-- One that is tracked always shows, or it couldn't be switched off.
		if showAll or c.on() then table.insert(list, c) end
	end

	local perPage = grid.lines * PER_LINE
	local pages = math.max(1, math.ceil(#list / perPage))
	if page > pages then page = 1 end
	local from = (page - 1) * perPage
	local n = math.min(#list - from, perPage)
	for i = 1, n do
		local cell, choice = getCell(i), list[from + i]
		local on = choice.on() and true or false
		cell.choice = choice
		cell.icon:SetTexture(HW:GetSpellIcon(choice.id, choice.label))
		if cell.icon.SetDesaturated then pcall(cell.icon.SetDesaturated, cell.icon, not on) end
		cell.shade:SetShown(not on)
		HW:SetButtonSelected(cell, on)
		cell.name:SetText(choice.label)
		cell.ringColor = on and HW.COLORS.accent or HW.COLORS.unlit
		cell.ring:SetVertexColor(unpack(cell.ringColor))
		local d, t = HW.COLORS.dim, HW.COLORS.text
		if on then
			cell.name:SetTextColor(unpack(t))
		else
			cell.name:SetTextColor(d[1] + (t[1] - d[1]) * 0.3, d[2] + (t[2] - d[2]) * 0.3, d[3] + (t[3] - d[3]) * 0.3)
		end
		cell:Show()
	end
	for i = n + 1, #cells do cells[i].choice = nil cells[i]:Hide() end

	local lines = math.max(1, math.ceil(n / PER_LINE))
	local y = -30 - lines * CELL_H
	grid.empty:SetShown(n == 0)
	grid.toggle:SetShown(#rest > 0)
	grid.toggle:ClearAllPoints()
	grid.toggle:SetPoint("TOPLEFT", grid, "TOPLEFT", 0, y)
	grid.toggle.text:SetText(showAll and "Hide other attacks" or "Show other attacks")
	grid.more:SetShown(pages > 1)
	grid.more:ClearAllPoints()
	grid.more:SetPoint("TOPRIGHT", grid, "TOPRIGHT", 0, y)
	grid.more.text:SetText(("More (%d of %d)"):format(page, pages))
	if grid.tail then
		grid.tail:ClearAllPoints()
		grid.tail:SetPoint("TOPLEFT", grid, "TOPLEFT", 0, y - 26)
	end
	grid.bottom = grid.top + y - 26 + (grid.tail and grid.tail.y or 0)

	local count, max = HW:TrackedCount()
	grid.status:SetText(grid.note or ("%d of %d"):format(count, max))
	grid.status:SetTextColor(unpack(grid.note and { 1, 0.45, 0.35 } or HW.COLORS.dim))
end

HW:On("SPELLS_CHANGED", function() HW:After(0.6, function() HW:RefreshTrackGrid() end) end)
