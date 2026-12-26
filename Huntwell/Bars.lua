-- Huntwell - Bars.lua
-- After training a higher rank, offers to put it on your action bars.
--
-- Bar buttons hold one exact rank, so training Rank 5 leaves Rank 4 on the
-- bar. A popup says so, and one click swaps the new rank into every button
-- that held the old one.
--
-- Only the rank you have just outgrown is replaced. A lower rank than that
-- was put there on purpose (Rank 1 to save mana, say) and is left alone;
-- /hunt upgrade offers to replace those as well. Macros are never edited.

local ADDON_NAME, HW = ...

local SLOTS = 180              -- every action slot, whichever bar shows it
local POPUP_W, POPUP_H = 380, 74

local popup
local offer                    -- the list the popup is showing
local offerAll = false         -- came from /hunt upgrade
local settled = false          -- login has finished loading spells and bars

-------------------------------------------------
-- What has been outgrown
-------------------------------------------------

-- Per character: seen[spell] = { id, rank }, the best rank last time we
-- looked; old[id] = true for each rank outgrown and not yet replaced;
-- declined = the offer was closed, so stay quiet until the next new rank.
local function store()
	local ok, guid = pcall(_G.UnitGUID, "player")
	guid = ok and HW:Readable(guid) or nil
	if type(guid) ~= "string" then return nil end
	local all = HW.db.ranks
	all[guid] = all[guid] or { seen = {}, old = {} }
	return all[guid]
end

local function noteRanks()
	local s = store()
	if not s then return end
	for _, entry in ipairs(HW:RefreshSpellbook()) do
		local rank = HW:RankNumber(entry.rank)
		-- No readable rank: either it has none, or the client is still
		-- loading it. Leave the record alone so a later look can compare.
		if rank and entry.id then
			local key = entry.name:lower()
			local before = s.seen[key]
			if before and before.id ~= entry.id and rank > before.rank then
				s.old[before.id] = true
				s.declined = nil     -- something new to offer: ask again
			end
			s.seen[key] = { id = entry.id, rank = rank }
		end
	end
end

local function slotSpell(slot)
	if type(_G.GetActionInfo) ~= "function" then return nil end
	local ok, kind, id, sub = pcall(_G.GetActionInfo, slot)
	if not ok then return nil end
	kind, id, sub = (HW:Readable(kind)), (HW:Readable(id)), (HW:Readable(sub))
	if kind ~= "spell" or sub == "assistedcombat" or type(id) ~= "number" then return nil end
	return id
end

-- { slot, from, to, name, rank } for each button to change. `all` takes in
-- every lower rank, not just the ones outgrown since last time.
function HW:OutdatedSlots(all)
	local s = store()
	local out = {}
	if not s then return out end
	for slot = 1, SLOTS do
		local id = slotSpell(slot)
		if id and (all or s.old[id]) then
			local name = HW.CastSpellName(id)
			local known = name and HW:HighestRankFor(name)
			if known and HW:IsDownrank(id, known) then
				table.insert(out, { slot = slot, from = id, to = known.id, name = known.name, rank = known.rank })
			end
		end
	end
	return out
end

-------------------------------------------------
-- Swapping
-------------------------------------------------

local function cursorBusy()
	if type(_G.GetCursorInfo) ~= "function" then return true end
	local ok, kind = pcall(_G.GetCursorInfo)
	return not ok or type(kind) ~= "nil"
end

local function drop()
	if type(_G.ClearCursor) == "function" then pcall(_G.ClearCursor) end
end

-- Puts one spell in one slot, and says whether it is really there.
local function place(spellID, slot)
	local pick = C_Spell and C_Spell.PickupSpell
	if type(pick) ~= "function" or type(_G.PlaceAction) ~= "function" then return false end
	pcall(pick, spellID)
	local ok, kind, _, _, held = pcall(_G.GetCursorInfo)
	held = HW:Readable(held)
	-- Nothing, or the wrong rank, on the cursor: don't touch the bar.
	if not ok or HW:Readable(kind) ~= "spell" or (type(held) == "number" and held ~= spellID) then
		drop()
		return false
	end
	HW:Mark(("bars:%d -> %d"):format(slot, spellID))
	pcall(_G.PlaceAction, slot)
	drop()                       -- whatever was in the slot is now on the cursor
	return slotSpell(slot) == spellID
end

-- Returns how many were swapped and how many weren't, or nil and why.
function HW:UpdateBars(list)
	if InCombatLockdown() then return nil, "wait until you're out of combat" end
	if HW:FeatureBlocked("bars") then return nil, "this client won't let addons change your bars" end
	if cursorBusy() then return nil, "put down what you're holding first" end
	local done, failed = 0, 0
	for _, c in ipairs(list) do
		-- Only if the button still holds what the offer was about.
		if slotSpell(c.slot) == c.from then
			if place(c.to, c.slot) then
				done = done + 1
			else
				failed = failed + 1
				-- Never leave a hole where a working spell was.
				if slotSpell(c.slot) ~= c.from then place(c.from, c.slot) end
			end
		end
	end
	return done, failed
end

-------------------------------------------------
-- Popup
-------------------------------------------------

local function plural(n, word) return ("%d %s%s"):format(n, word, n == 1 and "" or "s") end

-- One line per spell, however many buttons it sits on.
local function summary(list)
	local seen, lines = {}, {}
	for _, c in ipairs(list) do
		if not seen[c.to] then
			seen[c.to] = true
			table.insert(lines, c.name .. " (" .. tostring(c.rank) .. ")")
		end
	end
	return lines
end

local function forget()
	local s = store()
	if s then s.old, s.declined = {}, nil end
	offer, offerAll = nil, false
	if popup then popup:Hide() end
end

local function buildPopup()
	local f = HW:CreatePanel(UIParent, POPUP_W, POPUP_H)
	f.theme = HW.db.theme
	f:SetPoint("TOP", UIParent, "TOP", 0, -170)
	f:SetFrameStrata("DIALOG")
	f:Hide()

	local icon = f:CreateTexture(nil, "ARTWORK")
	icon:SetSize(56, 56)
	icon:SetPoint("LEFT", 10, 0)
	icon:SetTexture(HW.MEDIA.sigil)

	local title = f:CreateFontString(nil, "OVERLAY")
	HW:SetFont(title, 13, "OUTLINE")
	title:SetPoint("TOPLEFT", 74, -12)
	title:SetTextColor(unpack(HW.COLORS.hot))
	f.title = title

	local detail = f:CreateFontString(nil, "OVERLAY")
	HW:SetFont(detail, 11)
	detail:SetPoint("TOPLEFT", 74, -31)
	detail:SetWidth(POPUP_W - 74 - 14)
	detail:SetJustifyH("LEFT")
	detail:SetWordWrap(false)
	f.detail = detail

	local action = f:CreateFontString(nil, "OVERLAY")
	HW:SetFont(action, 12)
	action:SetPoint("TOPLEFT", 74, -49)
	action:SetTextColor(unpack(HW.COLORS.hover))
	f.action = action

	local click = CreateFrame("Button", nil, f)
	click:SetAllPoints()
	click:SetScript("OnClick", function() HW:AcceptBarUpdate() end)
	click:SetScript("OnEnter", function(self)
		if not offer then return end
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
		GameTooltip:SetText("Update your action bars", 1, 0.82, 0.3)
		for _, line in ipairs(summary(offer)) do GameTooltip:AddLine(line, 0.85, 0.85, 0.9) end
		GameTooltip:AddLine(offerAll and "Replaces every lower rank on your bars."
			or "Lower ranks you keep on purpose stay as they are.", 0.62, 0.55, 0.46)
		GameTooltip:Show()
	end)
	click:SetScript("OnLeave", function() GameTooltip:Hide() end)
	f.click = click

	local close = CreateFrame("Button", nil, f)
	close:SetSize(22, 22)
	close:SetPoint("TOPRIGHT", -4, -4)
	close:SetFrameLevel((click:GetFrameLevel() or 1) + 2)
	local x = close:CreateFontString(nil, "OVERLAY")
	HW:SetFont(x, 14, "OUTLINE")
	x:SetPoint("CENTER")
	x:SetText("x")
	close:SetScript("OnClick", function() HW:DismissBarUpdate() end)
	f.close = close
	return f
end

local function showOffer(list, all)
	offer, offerAll = list, all or false
	if not popup or popup.theme ~= HW.db.theme then
		if popup then popup:Hide() end
		popup = buildPopup()
		HW.barPopup = popup
	end
	local fresh = not popup:IsShown()
	popup.title:SetText(all and "Your bars have older spell ranks" or "You've learned new spell ranks!")
	popup.detail:SetText(table.concat(summary(list), ", "))
	popup.action:SetText(("Click here to update %s on your bars"):format(plural(#list, "button")))
	popup:Show()
	if fresh and type(_G.PlaySound) == "function" and SOUNDKIT and SOUNDKIT.IG_QUEST_LIST_OPEN then
		pcall(_G.PlaySound, SOUNDKIT.IG_QUEST_LIST_OPEN)
	end
end

function HW:DismissBarUpdate()
	local s = store()
	if s and not offerAll then s.declined = true end
	offer, offerAll = nil, false
	if popup then popup:Hide() end
end

function HW:AcceptBarUpdate()
	if not offer then return end
	local done, failed = HW:UpdateBars(offer)
	if not done then
		HW:Print("your bars weren't changed: " .. failed .. ".")
		return                     -- the offer stands
	end
	if failed > 0 then
		HW:Print(("updated %s; %d couldn't be changed. Drag those from your spellbook."):format(
			plural(done, "button"), failed))
		HW:DismissBarUpdate()
	else
		HW:Print("updated " .. plural(done, "button") .. " on your bars.")
		forget()
	end
end

-------------------------------------------------
-- When to look
-------------------------------------------------

function HW:CheckBars()
	if not settled then return end
	noteRanks()
	if InCombatLockdown() or offerAll then return end
	local s = store()
	if not HW.db.barUpdates or HW:FeatureBlocked("bars") or not s or s.declined then
		offer = nil
		if popup then popup:Hide() end
		return
	end
	local list = HW:OutdatedSlots()
	if #list > 0 then
		showOffer(list)
	else
		-- Nothing on the bars used the old ranks, so there is nothing to
		-- remember -- and one put there later is there on purpose.
		forget()
	end
end

-- "/hunt upgrade": offer every lower rank on the bars, deliberate or not.
function HW:OfferAllRanks()
	if InCombatLockdown() then HW:Print("wait until you're out of combat.") return end
	HW:RefreshSpellbook()
	local list = HW:OutdatedSlots(true)
	if #list == 0 then
		HW:Print("every spell on your bars is already your highest rank.")
		return
	end
	showOffer(list, true)
end

-- "Train all" fires many changes in a row; one look covers them. A second
-- look catches rank text the client was slow to load.
local queued = false
local function queueCheck()
	if queued then return end
	queued = true
	HW:After(1, function() queued = false HW:CheckBars() end)
	HW:After(4, function() HW:CheckBars() end)
end

function HW:InitBars()
	HW:After(5, function()
		settled = true
		HW:CheckBars()
	end)
end

HW:On("SPELLS_CHANGED", queueCheck)
HW:On("PLAYER_REGEN_DISABLED", function() if popup then popup:Hide() end end)
HW:On("PLAYER_REGEN_ENABLED", function()
	if offerAll and offer then showOffer(offer, true) else queueCheck() end
end)
-- A button changed by hand may settle the matter, or change the count.
HW:On("ACTIONBAR_SLOT_CHANGED", function()
	if popup and popup:IsShown() and not offerAll then queueCheck() end
end)
