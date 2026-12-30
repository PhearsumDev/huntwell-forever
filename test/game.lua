-- A small stand-in for the game: frames, units, bags, the spellbook and the
-- rules about what addons may touch in combat. Blizzard's own secure code is
-- loaded on top of it, so the menu is tested against the real thing.
local TEST = arg[1]
local MODE, LEVEL = (TEST == "warrior" and "warrior" or "hunter"), "low"
combat = false
now = 100
-- widget mock
local M = {}
local mt = { __index = M }
blocks = {}
local function prot(f)
	if f.explicit then
		return true, true
	end
	for _, c in ipairs(f.kids) do
		if prot(c) then
			return true, false
		end
	end
	return false, false
end
secureDepth = 0
local function guard(f, what)
	if combat and secureDepth == 0 and (prot(f)) then
		table.insert(blocks, what)
		return true
	end
end
local function runScript(self, s, ...)
	local fn = self.scripts[s]
	if fn then
		local d = secureDepth
		secureDepth = 0
		fn(self, ...)
		secureDepth = d
	end
end
function CreateFrame(kind, name, parent, tpl)
	local f = setmetatable(
		{ kind = kind, name = name, parent = parent, kids = {}, scripts = {}, attrs = {}, shown = true, alpha = 1, mouse = true, scale = 1 },
		mt
	)
	f[0] = f
	if tpl and tpl:find("Secure") then
		f.explicit = true
	end
	if parent then
		table.insert(parent.kids, f)
	end
	if tpl == "SecureHandlerClickTemplate" then
		f.tplClick = true
		f.scripts.OnClick = function(s, b, d)
			SecureHandler_OnClick(s, "_onclick", b, d)
		end
	end
	if name then
		_G[name] = f
	end
	return f
end
function M:IsProtected()
	return prot(self[0] or self)
end
function M:GetScript(s)
	return self.scripts[s]
end
function M:HasScript(s)
	return true
end
function M:SetScript(s, fn)
	self.scripts[s] = fn
end
function M:HookScript(s, fn)
	local o = self.scripts[s]
	self.scripts[s] = function(...)
		if o then
			o(...)
		end
		local d = secureDepth
		secureDepth = 0
		fn(...)
		secureDepth = d
	end
end
function M:Show()
	if guard(self, "Show") then
		return
	end
	if not self.shown then
		self.shown = true
		runScript(self, "OnShow")
	end
end
function M:Hide()
	if guard(self, "Hide") then
		return
	end
	if self.shown then
		self.shown = false
		runScript(self, "OnHide")
	end
end
function M:SetShown(v)
	if v then
		self:Show()
	else
		self:Hide()
	end
end
function M:IsShown()
	return self.shown
end
function M:IsVisible()
	return self.shown and (not self.parent or self.parent:IsVisible())
end
function M:SetAttribute(k, v)
	if guard(self, "SetAttribute") then
		return
	end
	self.attrs[k] = v
	if self.scripts.OnAttributeChanged then
		self.scripts.OnAttributeChanged(self, k, v)
	end
end
function M:GetAttribute(k)
	return self.attrs[k]
end
function M:EnableMouse(v)
	if guard(self, "EnableMouse") then
		return
	end
	self.mouse = v
end
function M:IsMouseEnabled()
	return self.mouse
end
function M:SetPoint(...)
	guard(self, "SetPoint")
	self.pt = { ... }
end
function M:ClearAllPoints()
	guard(self, "ClearAllPoints")
end
function M:SetScale(s)
	if guard(self, "SetScale") then
		return
	end
	self.scale = s
end
function M:GetScale()
	return self.scale
end
function M:SetAlpha(a)
	self.alpha = a
end
function M:GetAlpha()
	return self.alpha
end
function M:GetPoint()
	return "CENTER", nil, "CENTER", 0, 0
end
function M:GetName()
	return self.name
end
function M:HasAccessConstraints()
	return false
end
function M:HasAnyForbiddenAspects()
	return false
end
function M:IsForbidden()
	return false
end
function M:GetObjectType()
	return self.kind
end
function M:IsObjectType(t)
	return t == self.kind
end
function M:RegisterEvent(e)
	self.ev = self.ev or {}
	self.ev[e] = true
end
function M:UnregisterEvent(e)
	if self.ev then
		self.ev[e] = nil
	end
end
function M:UnregisterAllEvents()
	self.ev = {}
end
function M:CreateTexture()
	return setmetatable({ kids = {}, scripts = {}, attrs = {}, shown = true, alpha = 1 }, mt)
end
M.CreateFontString = M.CreateTexture
function M:GetStringHeight()
	return 12
end
function M:GetStringWidth()
	return 50
end
function M:SetCooldownFromDurationObject(d)
	swipes = (swipes or 0) + 1
end
function M:GetFrameLevel()
	return 1
end
function M:SetHeight(h)
	self.h = h
end
function M:GetWidth()
	return 100
end
function M:GetHeight()
	return 20
end
function M:SetVertexColor(...)
	self.vc = { ... }
end
function M:SetText(t)
	self.text = t
end
local noop = function() end
for _, n in ipairs({
	"SetForbidden",
	"SetShadowColor",
	"SetShadowOffset",
	"SetMultiLine",
	"SetAutoFocus",
	"SetMaxLetters",
	"SetTextInsets",
	"SetFocus",
	"ClearFocus",
	"HighlightText",
	"SetClampedToScreen",
	"SetSpacing",
	"SetSize",
	"SetWidth",
	"SetHitRectInsets",
	"SetMovable",
	"RegisterForDrag",
	"RegisterForClicks",
	"SetFrameStrata",
	"SetTexture",
	"SetBlendMode",
	"SetAllPoints",
	"SetFont",
	"SetTextColor",
	"SetMask",
	"SetColorTexture",
	"SetTexCoord",
	"SetDrawEdge",
	"SetSwipeColor",
	"SetUseCircularEdge",
	"SetSwipeTexture",
	"SetCooldown",
	"Clear",
	"SetJustifyH",
	"SetJustifyV",
	"SetWordWrap",
	"SetFrameLevel",
	"StartMoving",
	"StopMovingOrSizing",
	"SetFontObject",
	"SetOwner",
	"AddLine",
	"NumLines",
}) do
	M[n] = noop
end
UIParent = CreateFrame("Frame", "UIParent")
GameTooltip = CreateFrame("Frame", "GameTooltip")
-- globals
function GetTime()
	return now
end
function InCombatLockdown()
	return combat
end
function issecure()
	return true
end
function forceinsecure() end
function hooksecurefunc() end
function securecall(f, ...)
	if type(f) == "string" then
		f = _G[f]
	end
	return f(...)
end
securecallfunction = securecall
function scrub(...)
	return ...
end
function CopyTable(t)
	local o = {}
	for k, v in pairs(t) do
		o[k] = v
	end
	return o
end
function wipe(t)
	for k in pairs(t) do
		t[k] = nil
	end
	return t
end
table.wipe = wipe
function IsFrameWidget(f)
	return type(f) == "table" and f.kids ~= nil
end
function GetFrameMetatable()
	return mt
end
GetButtonMetatable = GetFrameMetatable
softerrors = {}
function SoftError(e)
	table.insert(softerrors, tostring(e))
end
function geterrorhandler()
	return SoftError
end
loadstring_untainted = loadstring
SlashCmdList = {}
chat = {}
DEFAULT_CHAT_FRAME = {
	AddMessage = function(_, m)
		table.insert(chat, (m:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")))
	end,
}
UIErrorsFrame = { AddMessage = noop }
timers = {}
C_Timer = {
	After = function(s, f)
		table.insert(timers, f)
	end,
}
function flush()
	for _ = 1, 10 do
		local t = timers
		timers = {}
		for _, f in ipairs(t) do
			f()
		end
		if #timers == 0 then
			break
		end
	end
end
function UnitClass()
	return "x", MODE == "warrior" and "WARRIOR" or "HUNTER"
end
pet = nil
plevel = 12
mounted = false
function UnitExists(u)
	if u == "target" then
		return TGT ~= nil
	end
	return u == "pet" and pet ~= nil
end
function UnitLevel(u)
	return u == "pet" and pet and pet.level or plevel
end
function IsMounted()
	return mounted
end
function UnitIsDead(u)
	if u == "target" then
		return TGT.dead or false
	end
	return u == "pet" and pet and pet.dead or false
end
function UnitHealth()
	return pet and pet.hp or 0
end
function UnitHealthMax()
	return 100
end
shift = false
function IsShiftKeyDown()
	return shift
end
sounds = 0
function PlaySound()
	sounds = sounds + 1
end
SOUNDKIT = { RAID_WARNING = 8959 }
ammoSlot = 2516
function UnitGUID()
	return "P1"
end
function UnitName()
	return "N"
end
function GetBuildInfo()
	return "1.60.1", "71619", "", 16001
end
function GetCursorInfo()
	if cursorSpell then
		return "spell", 1, "spell", cursorSpell
	end
	return cursor and "item" or nil
end
RANKS = {}
BAR = {}
SOUNDS = 0
placed = 0
function GetActionInfo(s)
	local a = BAR[s]
	if a then
		return a[1], a[2], a[3]
	end
end
function PlaceAction(s)
	if combat then
		table.insert(blocks, "PlaceAction")
		return
	end
	if refusePlace then
		return
	end
	placed = placed + 1
	local old = BAR[s]
	BAR[s] = { "spell", cursorSpell }
	cursorSpell = old and old[2]
end
function ClearCursor()
	cursor = nil
	cursorSpell = nil
end
INFO = {}
TALENT = 0
C_ClassTalents = { GetActiveConfigID = function()
	return 7
end }
C_Traits = {
	GetConfigInfo = function()
		return { treeIDs = { 1 } }
	end,
	GetTreeNodes = function()
		return { 11, 12 }
	end,
	GetNodeInfo = function(_, node)
		return { entryIDs = { node * 10 }, activeRank = node == 12 and TALENT or 1 }
	end,
	GetEntryInfo = function(_, entry)
		return { definitionID = entry }
	end,
	GetDefinitionInfo = function(def)
		return { spellID = def == 120 and 19239 or 1 }
	end,
}
ACTIVE = nil
C_CombatText = {
	GetActiveUnit = function()
		return ACTIVE
	end,
	SetActiveUnit = function(u)
		ACTIVE = u
	end,
}
TRAINER = 3
C_Trainer = { GetTrainerType = function()
	return TRAINER
end }
OFFERS = {} -- { name, kind, level, rank, cost }
function GetNumTrainerServices()
	return #OFFERS
end
function GetTrainerServiceInfo(i)
	local o = OFFERS[i]
	return o[1], o[2], 1, o[3], o[4]
end
function GetTrainerServiceCost(i)
	return OFFERS[i][5], false
end
INSTANCE = nil -- { "party", id }
function IsInInstance()
	return INSTANCE ~= nil, INSTANCE and INSTANCE[1] or "none"
end
function GetInstanceInfo()
	return "Deadmines", INSTANCE and INSTANCE[1] or "none", 1, "", 5, 0, false, INSTANCE and INSTANCE[2] or 0
end
UISpecialFrames = {}
C_PetInfo = {
	GetPetHappiness = function()
		if pet then
			return pet.mood, pet.mood * 25 + 50, 0
		end
	end,
	GetPetTrainingPoints = function()
		if pet and pet.points then
			return pet.points[1], pet.points[2]
		end
	end,
	CanPetEatItem = function(id)
		return FOOD[id] or false
	end,
}
FOOD = {}
ITEMS = { [1] = { 2, 3 }, [2516] = { 6, 3 } } -- a gun; bullets
bags = { [0] = { slots = 4, [1] = { 2516, 150 } }, [1] = { slots = 4, fam = 2, [1] = { 2516, 20 } } }
moves = 0
C_Item = {
	GetItemInfoInstant = function(id)
		local i = ITEMS[id]
		if i then
			return id, "", "", "", 0, i[1], i[2]
		end
	end,
	GetItemInfo = function(id)
		local n = INFO[id]
		if n then
			return n[1], "", n[2], n[3], n[4]
		end
		return "Item" .. id, "", 1, 1, 0
	end,
	GetItemFamily = function()
		return 2
	end,
	GetItemMaxStackSize = function()
		return 200
	end,
}
C_Container = {
	GetContainerNumSlots = function(b)
		return bags[b] and bags[b].slots or 0
	end,
	GetContainerItemInfo = function(b, s)
		local i = bags[b] and bags[b][s]
		if i then
			return { itemID = i[1], stackCount = i[2] }
		end
	end,
	GetContainerNumFreeSlots = function(b)
		return 0, bags[b] and (bags[b].fam or 0) or nil
	end,
	PickupContainerItem = function(b, s)
		if cursor then
			local d = bags[b][s]
			if d then
				d[2] = d[2] + cursor[2]
			else
				bags[b][s] = cursor
			end
			cursor = nil
			moves = moves + 1
		else
			cursor = bags[b][s]
			bags[b][s] = nil
		end
	end,
	SplitContainerItem = function(b, s, n)
		local i = bags[b][s]
		i[2] = i[2] - n
		cursor = { i[1], n }
	end,
}
NUM_BAG_SLOTS = 4
function GetInventoryItemID(u, s)
	if s == 18 then
		return 1
	elseif s == 0 then
		return ammoSlot
	end
end
BOOK = nil
local names = {
	{ "Call Pet", 883 },
	{ "Revive Pet", 982 },
	{ "Aspect of the Monkey", 13163 },
	{ "Track Beasts", 1494 },
	{ "Arcane Shot", 3044 },
	{ "Serpent Sting", 1978 },
	{ "Hunter's Mark", 1130 },
	{ "Stoneform", 20594 },
}
BOOK = names
if LEVEL == "high" then
	table.insert(names, { "Freezing Trap", 1499 })
	table.insert(names, { "Feign Death", 5384 })
end
Enum = { TrainerType = { General = 0, Pet = 3 }, SpellBookSpellBank = { Player = 0 }, SpellBookItemType = { Spell = 1 } }
scans = 0
C_SpellBook = {
	GetNumSpellBookSkillLines = function()
		scans = scans + 1
		return 1
	end,
	GetSpellBookSkillLineInfo = function()
		return { numSpellBookItems = #names, itemIndexOffset = 0 }
	end,
	GetSpellBookItemInfo = function(i)
		local n = names[i]
		return n and { name = n[1], spellID = n[2], itemType = 1 }
	end,
}
HARMFUL = {}
C_Spell = {
	IsSpellHarmful = function(id)
		return HARMFUL[id] or false
	end,
	PickupSpell = function(id)
		cursorSpell = wrongRank or id
	end,
	GetSpellSubtext = function(id)
		return RANKS[id] or ""
	end,
	GetSpellInfo = function(k)
		if NAMES and NAMES[k] then
			return { name = NAMES[k], spellID = k, iconID = 5 }
		end
		for _, n in ipairs(names) do
			if n[1] == k or n[2] == k then
				return { name = n[1], spellID = n[2], iconID = 5 }
			end
		end
		return { name = "?" .. tostring(k), iconID = 5 }
	end,
}
AURAS = {}
TGT = nil
nextAura = 100
function hit(name, mine, sid)
	if not sid then
		for _, x in ipairs(BOOK) do
			if x[1] == name then
				sid = x[2]
			end
		end
	end
	nextAura = nextAura + 1
	table.insert(TGT.a, { id = nextAura, name = name, mine = mine ~= false, sid = sid })
	return nextAura
end
function fade(id)
	for i, a in ipairs(TGT.a) do
		if a.id == id then
			table.remove(TGT.a, i)
			return
		end
	end
end
function UnitCanAttack()
	return TGT and TGT.foe ~= false or false
end
function UnitClassification()
	return TGT and TGT.class or "normal"
end
function UnitReaction()
	return TGT and TGT.react or 2
end
function UnitAffectingCombat()
	return combat
end
SECRET = setmetatable({}, {
	__eq = function()
		error("secret compared")
	end,
	__concat = function()
		error("secret")
	end,
})
C_UnitAuras = {
	GetUnitAuraInstanceIDs = function(u, f)
		if refuseIDs then
			error("no access")
		end
		local o = {}
		for _, a in ipairs(TGT and TGT.a or {}) do
			if a.mine or not f:find("PLAYER") then
				table.insert(o, hideIDs and SECRET or a.id)
			end
		end
		return o
	end,
	GetAuraDataByAuraInstanceID = function(u, id)
		for _, a in ipairs(TGT.a) do
			if a.id == id then
				return { name = (combat and not a.open) and SECRET or a.name }
			end
		end
	end,
	GetAuraDuration = function(u, id)
		return {}
	end,
	GetAuraDataByIndex = function(u, i)
		return AURAS[i] and { name = AURAS[i] }
	end,
}
GetGlobalEnvironment = function()
	return _G
end
GetCurrentEnvironment = GetGlobalEnvironment
SwapToGlobalEnvironment = noop
tostringall = function(...)
	return ...
end
for _, t in ipairs({ string, math, table }) do
	for k, v in pairs(t) do
		if _G[k] == nil then
			_G[k] = v
		end
	end
end
mod = math.fmod
strlower = string.lower
strupper = string.upper
strrev = string.reverse
strrep = string.rep
strlen = string.len
strsub = string.sub
strfind = string.find
strmatch = string.match
gmatch = string.gmatch
strbyte = string.byte
strchar = string.char
tinsert = table.insert
tremove = table.remove
function issecretvalue(v)
	return rawequal(v, SECRET)
end
function issecrettable()
	return false
end
function canaccessvalue()
	return true
end
function canaccesstable()
	return true
end
C_Widget = { IsFrameWidget = IsFrameWidget }
BLZ = {}
setmetatable(_G, {
	__index = function(t, k)
		if type(k) == "string" and k:find("^C_") then
			return setmetatable({}, {
				__index = function()
					return noop
				end,
			})
		end
	end,
})
money = 100000
SHOP = {}
function GetMoney()
	return money
end
function GetMerchantNumItems()
	return #SHOP
end
function GetMerchantItemID(i)
	return SHOP[i].id
end
buys = 0
C_MerchantFrame = {
	GetItemInfo = function(i)
		local s = SHOP[i]
		return {
			name = s.name,
			price = s.price,
			stackCount = 200,
			numAvailable = -1,
			isPurchasable = true,
			isUsable = s.usable ~= false,
			hasExtendedCost = s.ext or false,
		}
	end,
}
function BuyMerchantItem(i, q)
	assert(q == nil)
	buys = buys + 1
	money = money - SHOP[i].price
	for s = 1, bags[0].slots do
		if not bags[0][s] then
			bags[0][s] = { SHOP[i].id, 200 }
			return
		end
	end
end
LOCALE = nil
-- Blizzard's real files
for _, f in ipairs({
	"RestrictedInfrastructure",
	"RestrictedEnvironment",
	"RestrictedExecution",
	"RestrictedFrames",
	"SecureHandlers",
}) do
	local fn, e = loadfile("test/blizzard/" .. f .. ".lua")
	if not fn then
		print(e)
		os.exit(1)
	end
	local ok, e = xpcall(function()
		fn("Blizzard_Restricted", BLZ)
	end, debug.traceback)
	if not ok then
		print("LOAD " .. f, e)
		os.exit(1)
	end
end
setmetatable(_G, nil)
function click(f, b)
	for _, d in ipairs({ true, false }) do
		for _, sc in ipairs({ "PreClick", "OnClick", "PostClick" }) do
			local fn = f.scripts[sc]
			if fn and not (f == HWNS.sigil and d) and not (sc == "OnClick" and f.tplClick and d) then
				secureDepth = 1
				local ok, e = pcall(fn, f, b or "LeftButton", d)
				secureDepth = 0
				if not ok then
					table.insert(softerrors, sc .. " " .. tostring(e))
				end
			end
		end
	end
end
-- Huntwell
local HW = {}
_G.HWNS = HW
wraps = {}
local realWrap = SecureHandlerWrapScript
SecureHandlerWrapScript = function(...)
	local ok, e = pcall(realWrap, ...)
	table.insert(wraps, ok and "ok" or tostring(e))
	if not ok then
		error(e, 0)
	end
end
for line in io.lines("Huntwell/Huntwell.toc") do
	local f = line:match("^(%w+%.lua)")
	if f then
		assert(loadfile("Huntwell/" .. f))("Huntwell", HW)
	end
end
function fire(ev, ...)
	HW.eventFrame.scripts.OnEvent(HW.eventFrame, ev, ...)
end
function flush0()
	local t = timers
	timers = {}
	for _, f in ipairs(t) do
		if #t > 0 then
			f()
		end
	end
end
function flush1()
	local t = timers
	timers = {}
	for _, f in ipairs(t) do
		f()
	end
end

-- The game's aura container, as far as Huntwell uses it: same argument checks
-- as Blizzard's, buttons shut to addons once made, works off the real auras.
NOCONTAINER = false
do
	local plain = CreateFrame
	local function layoutOK(l)
		assert(type(l) == "table")
		for k, v in pairs(l) do
			assert(
				({ elementWidth = 1, elementHeight = 1, elementSpacing = 1, lineSpacing = 1 })[k]
					and type(v) == "number",
				"layout." .. k
			)
		end
	end
	local function filtersOK(f)
		assert(type(f) == "table")
		for k in pairs(f) do
			assert(k == "includeSpellIDs", k)
		end
		assert(type(f.includeSpellIDs) == "table")
		for k, v in pairs(f.includeSpellIDs) do
			assert(type(k) == "number" and v == true)
		end
	end
	local function filterOK(s)
		assert(s == "HARMFUL" or s == "HARMFUL|PLAYER", "filter " .. tostring(s))
	end
	function CreateFrame(kind, name, parent, tpl)
		if kind ~= "AuraContainer" then
			return plain(kind, name, parent, tpl)
		end
		assert(tpl == "CustomAuraContainerTemplate")
		if NOCONTAINER then
			error("Couldn't find template")
		end
		local c = plain("Frame", name, parent)
		c.isContainer = true
		c.AddAuraGroup = function(self, key, filter, o)
			assert(key ~= "" and not self.key)
			filterOK(filter)
			for k in pairs(o) do
				assert(({ maxFrameCount = 1, candidateFilters = 1, layout = 1, initializeFrame = 1 })[k], k)
			end
			filtersOK(o.candidateFilters)
			layoutOK(o.layout)
			self.key, self.filter, self.ids, self.made = key, filter, o.candidateFilters.includeSpellIDs, 0
			for i = 1, 10 do
				local b = plain("Button", nil, self)
				b.SetIcon = function(x, t)
					assert(t.parent == nil or true)
					x.gotIcon = t
				end
				b.SetDurationText = function(x, t, op)
					assert(type(op) == "table")
					x.gotTime = t
				end
				pcall(o.initializeFrame, b)
				if b.gotIcon then
					self.made = self.made + 1
				end
				for _, m in ipairs({ "SetPoint", "Show", "Hide", "SetAlpha", "IsShown", "SetShown" }) do
					b[m] = function()
						error("access denied")
					end
				end
			end
		end
		c.SetAuraGroupFilterString = function(self, k, f)
			assert(k == self.key)
			filterOK(f)
			self.filter = f
		end
		c.SetAuraGroupCandidateFilters = function(self, k, f)
			assert(k == self.key)
			filtersOK(f)
			self.ids = f.includeSpellIDs
		end
		c.SetUnit = function(self, u)
			assert(u == "target")
			self.unit = u
		end
		c.UpdateAllAuras = function() end
		c.covering = function(self)
			if not (self.unit and TGT) then
				return false
			end
			for _, a in ipairs(TGT.a) do
				if self.ids[a.sid] and (a.mine or self.filter == "HARMFUL") then
					return true
				end
			end
			return false
		end
		return c
	end
end
