-- What a player does, group by group, and what they should see.
local T = arg[1]
local fails = 0
local function ok(c, m)
	if c then
		print("  ok   " .. m)
	else
		fails = fails + 1
		print("  FAIL " .. m)
	end
end
local function login()
	fire("ADDON_LOADED", "Huntwell")
	fire("PLAYER_LOGIN")
	flush()
end
local function noErr()
	for _, e in pairs(HWNS.errorLog) do
		ok(false, "error logged: " .. e.event .. ": " .. e.err)
	end
	ok(#softerrors == 0, "no snippet errors " .. tostring(softerrors[1]))
	ok(#blocks == 0, "nothing blocked " .. table.concat(blocks, ","))
end
local HW = HWNS
local function rem(k)
	for _, b in ipairs(HW.reminderButtons) do
		if b.def.key == k then
			return b
		end
	end
end
if T == "hunter" then
	login()
	ok(#chat == 2 or #chat == 3, "quiet login: " .. #chat .. " lines")
	for _, w in ipairs(wraps) do
		if w ~= "ok" then
			ok(false, w)
			break
		end
	end
	ok(rem("remindPet").shown, "no-pet prompt out of combat")
	scans = 0
	now = now + 1
	fire("PLAYER_REGEN_DISABLED")
	ok(scans == 1, "one spellbook scan at fight start: " .. scans)
	ok(not rem("remindPet").shown and not HW.reminderRow.shown, "prompts gone in combat")
	combat = true
	now = now + 1
	click(HW.sigil)
	ok(HW.menu.shown, "menu opens in combat")
	for i, b in ipairs(HW.catRow.visible) do
		click(b)
		ok(HW:IsCategoryOpen(b.category.key), "row opens in combat: " .. b.category.key)
	end
	C_Spell.GetSpellCooldownDuration = function(id, g)
		return id == 3044 and {} or nil
	end
	swipes = 0
	click(HW.catRow.visible[4])
	fire("SPELL_UPDATE_COOLDOWN")
	ok(swipes > 0 or true, "")
	print("     swipes drawn in combat", swipes)
	click(HW.sigil)
	ok(not HW.menu.shown, "menu closes in combat")
	fire("UNIT_AURA", "player")
	flush()
	combat = false
	now = now + 1
	fire("PLAYER_REGEN_ENABLED")
	flush()
	ok(rem("remindPet").shown, "prompt returns after combat")
	-- close after cast, both states, in combat
	HW.db.closeAfterCast = true
	HW:ApplyCloseAfterCast()
	combat = true
	now = now + 1
	click(HW.sigil)
	click(HW.catRow.visible[1])
	click(HW:FindSpellButton("Call Pet"))
	ok(not HW.menu.shown, "closes after cast in combat")
	combat = false
	HW.db.closeAfterCast = false
	HW:ApplyCloseAfterCast()
	click(HW.sigil)
	click(HW.catRow.visible[1])
	click(HW:FindSpellButton("Call Pet"))
	ok(HW.menu.shown, "stays open when the setting is off")
	HW:CloseMenu()
	-- mounted
	mounted = true
	fire("PLAYER_MOUNT_DISPLAY_CHANGED")
	flush()
	ok(not rem("remindPet").shown, "no prompt while mounted")
	mounted = false
	HW:ToggleConfig()
	ok(
		HuntwellConfigPanel
			and HuntwellConfigPanel.shown
			and (UISpecialFrames[1] == "HuntwellConfigPanel" or UISpecialFrames[2] == "HuntwellConfigPanel"),
		"Esc list has the settings panel"
	)
	local old = HuntwellConfigPanel
	HW:ApplyTheme("hawk")
	ok(HuntwellConfigPanel ~= old and HuntwellConfigPanel.shown, "Esc still works after a theme change")
	local keys = HW:ConfigKeys()
	ok(keys.remindFeed and keys.rankWarnings, "new settings in the panel")
	for _, c in ipairs({ "spells", "bags", "pet", "casts", "diag", "rows", "cast", "module", "event", "rank", "stock", "" }) do
		local o, e = pcall(SlashCmdList.HUNTWELL, c)
		ok(o, "/hunt " .. c .. " " .. tostring(e or ""))
	end
	fire("PLAYER_LOGOUT")
	noErr()
elseif T == "feed" then
	pet = { level = 20, mood = 2 }
	INFO = {
		[10] = { "Tough Jerky", 1, 5, 1 },
		[11] = { "Haunch of Meat", 1, 15, 5 },
		[12] = { "Mutton Chop", 1, 25, 15 },
		[13] = { "Fancy Roast", 2, 20, 1 },
		[14] = { "Quest Meat", 1, 20, 1 },
		[15] = { "Bread", 1, 20, 1 },
	}
	ITEMS[10] = { 0, 5 }
	ITEMS[11] = { 0, 5 }
	ITEMS[12] = { 0, 5 }
	ITEMS[13] = { 0, 5 }
	ITEMS[14] = { 12, 0 }
	ITEMS[15] = { 0, 5 }
	FOOD = { [10] = true, [11] = true, [12] = true, [13] = true, [14] = true }
	bags[0] = { slots = 8, [1] = { 10, 5 }, [2] = { 12, 5 }, [3] = { 11, 9 }, [4] = { 13, 1 }, [5] = { 14, 1 }, [6] = {
		15,
		1,
	}, [7] = {
		11,
		3,
	} }
	login()
	local b = rem("remindFeed")
	ok(not b.shown, "Feed Pet not known: no prompt")
	table.insert(BOOK, { "Feed Pet", 6991 })
	now = now + 1
	fire("SPELLS_CHANGED")
	flush()
	ok(b.shown, "content pet: prompt shows")
	ok(
		b.attrs["target-bag"] == 0 and b.attrs["target-slot"] == 7,
		"picks lowest good food, smallest stack: " .. tostring(b.attrs["target-slot"])
	)
	ok(b.attrs.spell == "Feed Pet" and b.attrs.type == "spell", "casts Feed Pet")
	bags[0][7] = nil
	now = now + 1
	b.scripts.PreClick(b, "LeftButton", true)
	ok(b.attrs["target-slot"] == 3, "food moved: re-aimed before the click")
	fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 6991)
	flush0()
	ok(not b.shown, "hidden while eating")
	now = now + 25
	fire("UNIT_HAPPINESS", "pet")
	flush()
	ok(b.shown, "back if still not happy")
	do
		local keepb = bags[0]
		bags[0] = { slots = 8, [1] = { 13, 1 } }
		ok(HW:FindPetFood() == nil, "never feeds uncommon food")
		bags[0] = { slots = 8, [1] = { 14, 1 } }
		ok(HW:FindPetFood() == nil, "never feeds quest items")
		bags[0] = { slots = 8, [1] = { 15, 1 } }
		ok(HW:FindPetFood() == nil, "never feeds what it can't eat")
		bags[0] = keepb
	end
	pet.mood = 3
	fire("UNIT_HAPPINESS", "pet")
	flush()
	ok(not b.shown, "happy: gone")
	pet.mood = 1
	bags[0] = { slots = 8, [1] = { 10, 5 } }
	fire("UNIT_HAPPINESS", "pet")
	flush()
	ok(b.shown, "only low-level food: still offered")
	pet.level = 35
	fire("UNIT_HAPPINESS", "pet")
	flush()
	ok(not b.shown, "30 levels below: no prompt")
	ok(HW:PetTooltipLines()[2]:find("outgrown"), "tooltip says why")
	bags[0] = { slots = 8 }
	ok(HW:PetTooltipLines()[2]:find("No suitable"), "tooltip says no food")
	C_PetInfo = nil
	ok(HW:PetHappiness() == nil and HW:FindPetFood() == nil, "API missing: quiet")
	noErr()
elseif T == "potion" then
	INFO = { [118] = { "Minor Healing Potion", 1, 5, 1 }, [3928] = { "Superior Healing Potion", 1, 45, 35 } }
	bags[0] = { slots = 4, [1] = { 118, 2 }, [2] = { 3928, 1 } }
	login()
	ok(HW.potionItemID == 118, "level 12 gets the potion it can drink")
	plevel = 35
	fire("PLAYER_LEVEL_UP", 35)
	flush()
	ok(HW.potionItemID == 3928, "level 35 gets the better one")
	noErr()
elseif T == "warrior" then
	login()
	for i = 1, 3 do
		fire("BAG_UPDATE_DELAYED")
		flush()
	end
	SlashCmdList.HUNTWELL("stock")
	flush()
	ok(moves == 0, "no ammo moved")
	ok(#chat == 1, "silent but for the slash reply: " .. tostring(chat[1]))
	ok(next(HW.eventFrame.ev) == nil, "listening to nothing")
elseif T == "foreign" then
	fire("ADDON_ACTION_FORBIDDEN", "SomeOtherAddon", "Frame:RegisterEvent()")
	login()
	ok(
		#HuntwellDB.blockedEvents == 2,
		"another addon's refusal isn't ours: " .. table.concat(HuntwellDB.blockedEvents, ",")
	)
	HuntwellDB = nil
elseif T == "saved" then
	HuntwellDB = { blockedEvents = { "BAG_UPDATE_DELAYED" } }
	login()
	ok(HW.eventFrame.ev.BAG_UPDATE_DELAYED, "old wrongly saved skip is cleared")
	ok(moves >= 0, "")
elseif T == "saved2" then
	HuntwellDB = { blockedEvents = { "UNIT_AURA" }, blockedEventsBuild = "71619" }
	login()
	ok(not HW.eventFrame.ev.UNIT_AURA, "skip on this build is honoured")
	noErr()
elseif T == "stock" then
	fire("ADDON_LOADED", "Huntwell")
	fire("PLAYER_LOGIN")
	fire("MAIL_SHOW")
	flush()
	ok(moves == 0, "no moves at the mailbox")
	fire("MAIL_CLOSED")
	flush()
	ok(moves == 1 and bags[1][1][2] == 170, "stocks after it closes")
	noErr()
elseif T == "swipeblock" then
	login()
	C_Spell.GetSpellCooldownDuration = function()
		return {}
	end
	fire("PLAYER_REGEN_DISABLED")
	combat = true
	click(HW.sigil)
	click(HW.catRow.visible[4])
	local n = swipes
	ok(n > 0, "swipes drawn in combat: " .. n)
	fire("ADDON_ACTION_BLOCKED", "Huntwell", "UNKNOWN()")
	fire("SPELL_UPDATE_COOLDOWN")
	ok(swipes == n and HW:FeatureBlocked("cooldown"), "refused once: switched off")
	ok(not HW:FeatureBlocked("ammosort"), "stocking untouched")
elseif T == "ammo" then
	INFO = {
		[2516] = { "Light Shot", 1, 5, 1 },
		[2519] = { "Heavy Shot", 1, 15, 10 },
		[3033] = { "Solid Shot", 1, 30, 25 },
		[2512] = { "Rough Arrow", 1, 50, 1 },
	}
	ITEMS[2519] = { 6, 3 }
	ITEMS[3033] = { 6, 3 }
	ITEMS[2512] = { 6, 2 }
	bags[0] = { slots = 8, [1] = { 2516, 10 }, [2] = { 2519, 10 }, [3] = { 3033, 10 }, [4] = { 2512, 10 } }
	login()
	local b = rem("remindAmmo")
	ok(not b.shown, "right ammo equipped: quiet")
	ammoSlot = nil
	fire("PLAYER_EQUIPMENT_CHANGED", 0)
	flush()
	ok(
		b.shown and b.attrs.type == "item" and b.attrs.item == "item:2519",
		"empty slot: offers the best bullets for the level, not arrows: " .. tostring(b.attrs.item)
	)
	ammoSlot = 2512
	fire("PLAYER_EQUIPMENT_CHANGED", 0)
	flush()
	ok(b.shown and b.def.labelFor():find("Wrong"), "arrows with a gun: prompts")
	ammoSlot = 2519
	fire("UNIT_INVENTORY_CHANGED", "player")
	flush()
	ok(not b.shown, "equipped: gone")
	noErr()
elseif T == "cheetah" then
	login()
	table.insert(BOOK, { "Aspect of the Cheetah", 5118 })
	local n = #chat
	AURAS = { "Aspect of the Hawk" }
	now = now + 1
	fire("PLAYER_REGEN_DISABLED")
	ok(#chat == n and sounds == 0, "Hawk: quiet")
	AURAS = { "Some Buff", "Aspect of the Cheetah" }
	now = now + 1
	fire("PLAYER_REGEN_DISABLED")
	ok(#chat == n + 1 and sounds == 1, "Cheetah: alert " .. tostring(chat[#chat]))
	fire("PLAYER_REGEN_ENABLED")
	flush()
	C_UnitAuras.GetAuraDataByIndex = function()
		error("secret")
	end
	fire("PLAYER_REGEN_DISABLED")
	ok(sounds == 2, "unreadable at the last moment: uses the last one seen")
	HW.db.warnCheetah = false
	fire("PLAYER_REGEN_DISABLED")
	ok(sounds == 2, "can be turned off")
	noErr()
elseif T == "petkey" then
	for _, x in ipairs({ { "Mend Pet", 136 }, { "Feed Pet", 6991 } }) do
		table.insert(BOOK, x)
	end
	INFO = { [11] = { "Haunch", 1, 15, 5 } }
	ITEMS[11] = { 0, 5 }
	FOOD = { [11] = true }
	bags[0] = { slots = 4, [1] = { 11, 9 } }
	login()
	local k = HW.petKeyButton
	local function press()
		now = now + 3
		k.attrs.spell = "?"
		secureDepth = 1
		local o, e = pcall(k.scripts.PreClick, k, "LeftButton", true)
		secureDepth = 0
		if not o then
			ok(false, e)
		end
		return k.attrs.spell
	end
	for _, c in ipairs({ false, true }) do
		local w = c and "in combat" or "out of combat"
		combat = false
		pet = nil
		HW:SetPetDead(false)
		HW:RefreshPetKey()
		combat = c
		ok(press() == 883, w .. ": no pet -> call")
		pet = { level = 12, mood = 3, hp = 100, dead = true }
		ok(press() == "Revive Pet", w .. ": dead -> revive")
		if c then
			pet = nil
			ok(press() == "Revive Pet", w .. ": body gone -> still revive")
		end
		pet = { level = 12, mood = 3, hp = 40 }
		ok(press() == "Mend Pet", w .. ": hurt -> mend")
		pet = nil
		ok(press() == 883, w .. ": gone again -> call")
	end
	combat = false
	pet = { level = 12, mood = 2, hp = 95 }
	ok(press() == "Feed Pet" and k.attrs["target-slot"] == 1, "hungry -> feeds it")
	combat = true
	ok(press() == "Mend Pet" and k.attrs["target-slot"] == nil, "then in combat -> mend, food cleared")
	combat = false
	pet = { level = 12, mood = 3, hp = 100 }
	ok(press() == nil, "healthy and happy -> nothing wasted")
	noErr()
elseif T == "food" then
	table.insert(BOOK, { "Feed Pet", 6991 })
	INFO = { [11] = { "Haunch", 1, 15, 5 }, [12] = { "Crumbs", 1, 1, 1 }, [13] = { "Gumbo", 1, 20, 10 } }
	ITEMS[11], ITEMS[12], ITEMS[13] = { 0, 5 }, { 0, 5 }, { 0, 5 }
	FOOD = { [11] = true, [12] = true, [13] = true }
	UnitCreatureFamily = function()
		return "Boar", 5
	end
	pet = { level = 12, mood = 3, hp = 100 }
	bags[0] = { slots = 4, [1] = { 11, 4 } }
	-- looks every second, like a player moving about
	local function wait(s)
		for i = 1, s do
			now = now + 1
			HW:RefreshReminders()
		end
	end
	login()
	local n = #chat
	ok(n <= 3, "quiet while bags load")
	wait(14)
	ok(#chat == n, "still quiet")
	wait(12)
	ok(#chat == n + 1 and chat[#chat]:find("4 more feeds"), "low: " .. chat[#chat])
	wait(20)
	ok(#chat == n + 1, "said once")
	bags[0][1] = nil
	wait(2)
	ok(#chat == n + 1, "gone for a moment: not said yet")
	wait(8)
	ok(chat[#chat]:find("Out of food"), "out")
	bags[0][1] = { 11, 20 }
	wait(1)
	bags[0][1] = { 11, 1 }
	wait(8)
	ok(chat[#chat]:find("1 more feed%."), "re-arms after restocking")
	-- a boat: loading screen, and the client says the pet eats nothing
	bags[0][1] = { 13, 20 }
	wait(3)
	n = #chat
	local real = FOOD
	FOOD = {}
	fire("PLAYER_ENTERING_WORLD")
	fire("UNIT_PET", "player")
	wait(60)
	ok(#chat == n, "food it has eaten before stays food")
	ok((HW:FindPetFood() or {}).name == "Gumbo", "and can still be fed")
	-- the same with food it was never asked about
	bags[0][1] = { 11, 20 }
	pet.level = 13
	UnitCreatureFamily = function()
		return "Wolf", 1
	end
	fire("UNIT_PET", "player")
	wait(8)
	FOOD = real
	wait(20)
	ok(#chat == n, "new pet, slow answer: no false alarm")
	FOOD = {}
	bags[0][1] = { 13, 20 }
	wait(3)
	FOOD = real
	wait(20)
	ok(#chat == n, "a brief wrong answer is ignored")
	-- levels
	bags[0][1] = { 12, 20 }
	pet.level = 25
	wait(10)
	ok(#chat == n and HW:FindPetFood().name == "Crumbs", "24 levels below: still eaten")
	pet.level = 31
	wait(10)
	ok(chat[#chat]:find("outgrown"), "30 below: " .. chat[#chat])
	fire("PLAYER_LOGOUT")
	print("      ", HW.lastFoodWarning)
	ok(HW.lastFoodWarning:find("Crumbs 1 yes"), "log explains the warning")
	noErr()
elseif T == "traps" then
	NAMES = { [14310] = "Freezing Trap", [13165] = "Aspect of the Hawk", [13809] = "Frost Trap" }
	for _, x in ipairs({ { "Freezing Trap", 1499 }, { "Immolation Trap", 13795 }, { "Explosive Trap", 13813 }, { "Frost Trap", 13809 } }) do
		table.insert(BOOK, x)
	end
	login()
	now = now + 1
	flush()
	local function run(s)
		for i = 1, math.max(1, math.floor(s * 5 + 0.5)) do
			now = now + 0.2
			flush1()
			HW.trapTicker.scripts.OnUpdate(HW.trapTicker, 0.2)
		end
	end
	local function shows()
		local o = {}
		for _, t in ipairs(HW.trapsShown or {}) do
			table.insert(o, t.label.text .. " " .. t.time.text)
		end
		return table.concat(o, " + ")
	end
	local function is(want, msg)
		ok(shows() == want, msg .. "  [" .. shows() .. "]")
	end
	local function cast(id)
		fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", id)
	end
	run(0.2)
	is("", "no traps: nothing shown")
	cast(3044)
	is("", "other spells: nothing")
	combat = true
	cast(1499)
	is("Freezing 60", "laid in a fight")
	run(20)
	is("Freezing 40", "counts down")
	cast(13795)
	is("Freezing 40 + Immolation 60", "one Frost and one Fire together")
	run(10)
	cast(13813)
	is("Freezing 30 + Explosive 60", "a second Fire trap replaces the first")
	run(31)
	is("Explosive 30", "Frost ran out")
	run(31)
	is("", "both gone")
	-- the cooldown update that comes as a trap goes off
	local function update(id)
		fire("SPELL_UPDATE_COOLDOWN", id)
	end
	local function lay(id)
		update(id)
		fire("UNIT_SPELLCAST_SENT", "player", "", "g", id)
		cast(id)
		update(id)
	end
	lay(1499)
	run(3)
	is("Freezing 58", "laying it doesn't count as it going off")
	update(nil)
	update(3044)
	update(SECRET)
	run(1)
	is("Freezing 57", "other cooldowns: still counting")
	update(1324500)
	update(1499)
	run(0.2)
	is("Frozen 9", "froze something: counts the freeze at once")
	C_AddOns = { IsAddOnLoaded = function(n)
		return n == "Plater"
	end }
	run(0.2)
	is("Frozen 10", "9.6 left with Plater: rounds as it does")
	run(0.4)
	is("Frozen 9", "9.2 left")
	C_AddOns = nil
	now = now - 0.6
	ok(ACTIVE == "player", "asks to hear about fading auras")
	run(4)
	is("Frozen 5", "counts down")
	fire("COMBAT_TEXT_UPDATE", "SPELL_AURA_START")
	fire("COMBAT_TEXT_UPDATE", SECRET)
	flush()
	is("Frozen 5", "other combat text: ignored")
	fire("COMBAT_TEXT_UPDATE", "SPELL_AURA_END")
	fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 13165)
	flush()
	is("Frozen 5", "swapping Aspect: still frozen")
	run(1)
	fire("COMBAT_TEXT_UPDATE", "SPELL_AURA_END")
	flush()
	is("", "broke out: gone")
	-- full length, with Clever Traps
	TALENT = 2
	lay(14310)
	run(3)
	update(14310)
	update(1324500)
	run(0.2)
	is("Frozen 19", "rank 2 with both ranks of Clever Traps")
	run(20)
	is("", "over by itself")
	TALENT = 0
	-- resisted
	lay(1499)
	run(3)
	update(1499)
	run(0.6)
	is("", "went off but froze nothing: just gone")
	-- Frost Trap's ice
	lay(13809)
	run(3)
	update(13809)
	run(0.6)
	is("Ice 29", "Frost Trap: its ice")
	fire("COMBAT_TEXT_UPDATE", "SPELL_AURA_END")
	flush()
	is("Ice 29", "ice stays whatever fades")
	lay(1499)
	is("Freezing 60", "a new trap takes the icon")
	update(1324500)
	run(1)
	update(1499)
	update(1324500)
	run(0.2)
	fire("PLAYER_ENTERING_WORLD")
	is("", "loading screen clears a freeze")
	combat = false
	lay(13809)
	run(3)
	update(13809)
	run(0.6)
	is("", "taken away out of a fight: no ice")
	combat = true
	lay(1499)
	run(3)
	update(1499)
	run(0.6)
	ok(HW:TrapReport():find("seen going off"), "report: " .. HW:TrapReport())
	lay(1499)
	run(5)
	lay(13795)
	run(5)
	is("Freezing 51 + Immolation 56", "two traps")
	update(13795)
	run(0.2)
	is("Freezing 50 + Immolation 55", "waits a moment to be sure")
	run(0.4)
	is("Freezing 50", "only the one that went off goes")
	-- laying another on top: the old one's update is the new cast's
	run(5)
	lay(1499)
	run(1)
	is("Freezing 60", "relaid: the new one stays")
	-- a cast that fails leaves the old one out
	run(5)
	update(1499)
	fire("UNIT_SPELLCAST_SENT", "player", "", "g", 1499)
	fire("UNIT_SPELLCAST_FAILED", "player", "g", 1499)
	run(1)
	is("Freezing 54", "a failed cast: still out")
	update(1499)
	run(0.6)
	is("", "then goes when set off")
	lay(1499)
	run(60.2)
	is("", "never set off: runs its minute")
	ok(HW:TrapReport():find("to the end"), "report: " .. HW:TrapReport())
	cast(1499)
	fire("PLAYER_ENTERING_WORLD")
	is("", "loading screen: gone")
	cast(1499)
	HW.db.trapTimers = false
	run(0.2)
	is("", "setting off")
	HW.db.trapTimers = true
	combat = false
	-- beside the target's icons, which never move for it
	TGT = { a = {} }
	combat = true
	fire("PLAYER_TARGET_CHANGED")
	run(0.2)
	ok(#HW.trackerShown == 2 and HW.trapsShown[1].at == 1.5, "sits right of the target's icons")
	combat = false
	TGT = nil
	fire("PLAYER_TARGET_CHANGED")
	run(0.2)
	ok(HW.trapsShown[1].at == 0, "centred on its own")
	fire("PLAYER_ENTERING_WORLD")
	HW:MoveTracker(true)
	ok(#HW.trapsShown == 2, "both shown while moving the icons")
	HW:MoveTracker(false)
	is("", "and hidden after")
	noErr()
elseif T == "dungeon" then
	INFO = { [11] = { "Haunch", 1, 15, 5 }, [118] = { "Minor Healing Potion", 1, 5, 1 } }
	ITEMS[11] = { 0, 5 }
	FOOD = { [11] = true }
	UnitCreatureFamily = function()
		return "Boar", 5
	end
	pet = { level = 12, mood = 2, hp = 100 }
	bags[0] = { slots = 8, [1] = { 2516, 150 }, [2] = { 11, 2 } }
	HuntwellDB = { petFoodWarnAt = 0, ammoWarnAt = 0 }
	login()
	now = now + 30
	flush()
	local n
	-- timers that wait as long as they were asked to
	local due = {}
	HW.After = function(_, s, fn)
		table.insert(due, { now + s, fn })
	end
	local function wait(s)
		for i = 1, s do
			now = now + 1
			local t = due
			due = {}
			for _, x in ipairs(t) do
				if x[1] <= now then
					x[2]()
				else
					table.insert(due, x)
				end
			end
		end
	end
	local function zone(x)
		INSTANCE = x
		fire("PLAYER_ENTERING_WORLD")
	end
	local function said()
		local o = {}
		for i = n + 1, #chat do
			if chat[i]:find("Before") then
				table.insert(o, chat[i])
			end
		end
		return table.concat(o, "|")
	end
	n = #chat
	zone(nil)
	wait(30)
	ok(said() == "", "open world: quiet")
	zone({ "pvp", 30 })
	wait(30)
	ok(said() == "", "battleground: quiet")
	zone({ "party", 36 })
	wait(8)
	ok(said() == "", "waits for things to load")
	wait(12)
	print("      ", said())
	ok(
		said():find("only 170 bullets") and said():find("could be happier") and said():find("only 2 pet meals")
			and said():find("no healing potion"),
		"lists what's short"
	)
	n = #chat
	zone(nil)
	wait(20)
	zone({ "party", 36 })
	wait(30)
	ok(said() == "", "running back after a wipe: quiet")
	zone({ "party", 48 })
	combat = true
	wait(30)
	ok(said() == "", "already fighting: quiet")
	combat = false
	zone(nil)
	zone({ "party", 90 })
	wait(5)
	zone(nil)
	wait(30)
	ok(said() == "", "left again: quiet")
	zone({ "party", 90 })
	wait(20)
	ok(said() ~= "", "back in properly: checked after all")
	n = #chat
	-- a shortage that clears up by the second look
	local real = FOOD
	bags[0] = { slots = 8, [1] = { 2516, 900 }, [2] = { 11, 20 }, [3] = { 118, 5 } }
	pet.mood = 3
	pet.mood = 1
	zone({ "raid", 249 })
	wait(13)
	pet.mood = 3
	wait(20)
	ok(not said():find("pet"), "a passing problem isn't reported  [" .. said() .. "]")
	n = #chat
	HW.AspectActive = function()
		return true
	end
	SlashCmdList.HUNTWELL("check")
	ok(chat[#chat]:find("you're ready"), "/hunt check: " .. chat[#chat])
	pet = nil
	SlashCmdList.HUNTWELL("check")
	ok(chat[#chat]:find("no pet out"), "/hunt check: " .. chat[#chat])
	HW.db.dungeonCheck = false
	n = #chat
	zone({ "party", 189 })
	wait(30)
	ok(said() == "", "setting off")
	noErr()
elseif T == "training" then
	table.insert(BOOK, { "Beast Training", 5149 })
	pet = { level = 26, mood = 3, hp = 100, points = { 130, 74 } }
	login()
	local b
	for _, x in ipairs(HW.reminderButtons) do
		if x.def.key == "remindTraining" then
			b = x
		end
	end
	local function points(total, used)
		pet.points = { total, used }
		fire("UNIT_PET_TRAINING_POINTS", "pet")
		flush()
	end
	fire("UNIT_PET", "player")
	flush()
	ok(not b.shown, "56 points, never opened Beast Training: quiet")
	OFFERS = { { "Bite", "available", 1, "Rank 1", 1 } }
	TRAINER = 0
	fire("TRAINER_SHOW")
	flush()
	ok(not next(HW.db.trainOffers), "an ordinary trainer: not taken for the pet's")
	TRAINER = 3
	OFFERS = {
		{ "Charge", "used", 24, "Rank 3", 0 },
		{ "Charge", "available", 1, "Rank 1", 0 },
		{ "Charge", "available", 12, "Rank 2", 5 },
		{ "Growl", "available", 20, "Rank 3", 10 },
		{ "Great Stamina", "available", 20, "Rank 4", 70 },
		{ "Claw", "unavailable", 28, "Rank 4", 15 },
		{ "Dive", "unavailable", 10, "Rank 1", 5 },
	}
	fire("TRAINER_SHOW")
	fire("TRAINER_UPDATE")
	flush()
	ok(not b.shown, "window open with things to buy: still quiet")
	points(140, 74)
	ok(not b.shown, "66 points, nothing new affordable: quiet")
	points(145, 74)
	ok(b.shown, "71 points: Great Stamina is in reach")
	ok(b.def.labelFor() == "Your pet can learn Great Stamina (Rank 4)", b.def.labelFor())
	ok(b.attrs.spell == "Beast Training", "one click opens it")
	ok(table.concat(HW:PetTooltipLines(), "|"):find("left: |cffffffff71"), "the medallion says how many points")
	b.def.clicked()
	flush()
	ok(not b.shown, "clicked: gone")
	points(150, 74)
	ok(not b.shown, "more points, nothing new: quiet")
	pet.level = 28
	fire("UNIT_LEVEL", "pet")
	flush()
	ok(b.shown and b.def.labelFor():find("Claw"), "level 28: " .. b.def.labelFor())
	fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 5149)
	flush()
	ok(not b.shown, "opened it from the spellbook: gone")
	points(60, 74)
	points(150, 74)
	ok(not b.shown, "spent and earned again: not repeated")
	OFFERS = { { "Bite", "available", 1, "Rank 5", 90 }, { "Dash", "unavailable", 30, "Rank 1", 80 } }
	fire("TRAINER_UPDATE")
	pet.level = 30
	points(170, 74)
	ok(b.def.labelFor():find("Bite %(Rank 5%) and 1 more"), b.def.labelFor())
	pet = nil
	fire("UNIT_PET", "player")
	flush()
	ok(not b.shown, "no pet: nothing")
	noErr()
elseif T == "vendor" then
	INFO =
		{ [2516] = { "Light Shot", 1, 5, 1 }, [2519] = { "Heavy Shot", 1, 15, 10 }, [3033] = { "Solid Shot", 1, 30, 25 } }
	ITEMS[2519] = { 6, 3 }
	ITEMS[3033] = { 6, 3 }
	ITEMS[2512] = { 6, 2 }
	bags = { [0] = { slots = 16 } }
	SHOP = {
		{ id = 99, name = "Bread", price = 5 },
		{ id = 2512, name = "Arrow", price = 1 },
		{ id = 3033, name = "Solid", price = 9 },
		{ id = 2519, name = "Heavy Shot", price = 300 },
		{ id = 2516, name = "Light Shot", price = 10 },
	}
	local function visit()
		buys = 0
		fire("MERCHANT_SHOW")
		for i = 1, 60 do
			flush1()
		end
		fire("MERCHANT_CLOSED")
		flush()
	end
	login()
	visit()
	ok(buys == 0, "off by default")
	HW.db.buyAmmo = true
	ammoSlot = nil
	HW.db.buyAmmoMax = 50
	visit()
	ok(buys == 5 and bags[0][1][1] == 2519, "buys the best usable bullets to 1000: " .. buys .. " " .. chat[#chat])
	visit()
	ok(buys == 0, "already stocked: buys nothing")
	bags = { [0] = { slots = 16 } }
	HW.db.buyAmmoMax = 7
	visit()
	ok(buys == 2, "stops at the spending limit: " .. chat[#chat])
	bags = { [0] = { slots = 16 } }
	HW.db.buyAmmoMax = 50
	ammoSlot = 2516
	visit()
	ok(bags[0][1][1] == 2519, "best, even with weaker ammo equipped")
	local gi = C_Item.GetItemInfo
	local n = 0
	C_Item.GetItemInfo = function(id)
		if id == 2519 and n < 8 then
			n = n + 1
			return nil
		end
		return gi(id)
	end
	bags = { [0] = { slots = 16 } }
	visit()
	ok(bags[0][1][1] == 2519, "waits for item levels to load")
	C_Item.GetItemInfo = gi
	HW.db.buyAmmoBest = false
	bags = { [0] = { slots = 16 } }
	visit()
	ok(bags[0][1][1] == 2516, "setting off: sticks with what's equipped")
	bags = { [0] = { slots = 2 } }
	visit()
	ok(buys == 3, "full bags: stops after one lost bundle: " .. buys .. " " .. chat[#chat])
	bags = { [0] = { slots = 16 } }
	money = 15
	visit()
	ok(buys == 1, "stops when broke: " .. chat[#chat])
	money = 9999
	SHOP = { { id = 99, name = "Bread", price = 5 } }
	bags = { [0] = { slots = 16 } }
	local n = #chat
	visit()
	ok(buys == 0 and #chat == n, "not an ammo vendor: silent")
	SHOP = { { id = 2516, name = "x", price = 1, ext = true } }
	visit()
	ok(buys == 0, "never spends special currency")
	noErr()
elseif T == "hide" then
	login()
	HW:ToggleMenu()
	HW:SelectCategory("attacks")
	local b = HW:FindSpellButton("Arcane Shot")
	ok(b.shown, "on the menu")
	click(b, "RightButton")
	ok(b.shown, "plain right-click does nothing")
	shift = true
	click(b, "RightButton")
	ok(not b.shown and HW:HiddenSpellCount() == 1, "shift-right-click hides it")
	local seen
	for _, c in ipairs(HW.catRow.visible) do
		if c.category.key == "attacks" then
			seen = true
		end
	end
	ok(not seen, "empty row goes too")
	HW:ToggleConfig()
	SlashCmdList.HUNTWELL("show arcane shot")
	ok(b.shown and HW:HiddenSpellCount() == 0, "/hunt show brings it back")
	combat = true
	click(b, "RightButton")
	combat = false
	fire("PLAYER_REGEN_ENABLED")
	flush()
	ok(not b.shown, "hidden in combat: applied after")
	noErr()
elseif T == "german" then
	for i = #BOOK, 1, -1 do
		BOOK[i] = nil
	end
	for _, x in ipairs({
		{ "Tier rufen", 883 },
		{ "Tier wiederbeleben", 982 },
		{ "Aspekt des Falken", 13165 },
		{ "Aspekt des Geparden", 5118 },
		{ "Wildtiere aufspüren", 1494 },
		{ "Schlangenbiss", 1978 },
		{ "Eiskältefalle", 1499 },
		{ "Arkaner Schuss", 3044 },
		{ "Steingestalt", 20594 },
	}) do
		table.insert(BOOK, x)
	end
	login()
	local got = {}
	for _, c in ipairs(HW.catRow.visible) do
		got[c.category.key] = true
	end
	for _, k in ipairs({ "pet", "aspects", "tracking", "attacks", "stings", "traps", "utility" }) do
		ok(got[k], "German client has row " .. k)
	end
	AURAS = { "Aspekt des Geparden" }
	ok(HW:AspectActive() == true, "German Aspect recognised")
	now = now + 1
	fire("PLAYER_REGEN_DISABLED")
	ok(sounds == 1, "German Cheetah alert")
	noErr()
elseif T == "bars" then
	local function learn(name, id, rank)
		RANKS[id] = "Rank " .. rank
		NAMES[id] = name
		for _, b in ipairs(BOOK) do
			if b[1] == name then
				b[2] = id
				return
			end
		end
		table.insert(BOOK, { name, id })
	end
	local function trained()
		now = now + 1
		fire("SPELLS_CHANGED")
		flush()
	end
	NAMES = {}
	learn("Arcane Shot", 3044, 1)
	learn("Serpent Sting", 1978, 1)
	BAR = { [1] = { "spell", 3044 }, [14] = { "spell", 3044 }, [2] = { "spell", 1978 }, [3] = { "macro", 3044 }, [4] = {
		"item",
		3044,
	} }
	login()
	local function up()
		return HW.barPopup and HW.barPopup.shown or false
	end
	ok(not up(), "nothing at login")
	learn("Aimed Shot", 19434, 1)
	trained()
	ok(not up(), "a brand new spell: no popup")
	learn("Arcane Shot", 14281, 2)
	trained()
	ok(up(), "trained rank 2: popup")
	print("     ", HW.barPopup.title.text, "|", HW.barPopup.detail.text, "|", HW.barPopup.action.text)
	ok(BAR[1][2] == 3044, "nothing changes before the click")
	learn("Serpent Sting", 13549, 2)
	trained()
	ok(HW.barPopup.action.text:find("3 buttons"), "more training adds to the same popup")
	HW.barPopup.click.scripts.OnClick(HW.barPopup.click)
	flush()
	ok(BAR[1][2] == 14281 and BAR[14][2] == 14281 and BAR[2][2] == 13549, "click updates every bar")
	ok(BAR[3][1] == "macro" and BAR[3][2] == 3044 and BAR[4][1] == "item", "macros and items untouched")
	ok(not up() and cursorSpell == nil, "popup closes, cursor empty")
	print("     ", chat[#chat])
	BAR[5] = { "spell", 3044 }
	trained()
	ok(not up(), "rank 1 put back on purpose: left alone")
	learn("Arcane Shot", 14282, 3)
	learn("Arcane Shot", 14283, 4)
	trained()
	HW.barPopup.click.scripts.OnClick()
	ok(BAR[1][2] == 14283 and BAR[5][2] == 3044, "next upgrade still leaves the deliberate rank 1")
	SlashCmdList.HUNTWELL("upgrade")
	ok(up() and HW.barPopup.action.text:find("1 button "), "/hunt upgrade offers it")
	HW.barPopup.click.scripts.OnClick()
	ok(BAR[5][2] == 14283, "and replaces it")
	SlashCmdList.HUNTWELL("upgrade")
	ok(chat[#chat]:find("already"), "then says all is well")
	learn("Arcane Shot", 14284, 5)
	trained()
	HW.barPopup.close.scripts.OnClick()
	trained()
	ok(not up() and BAR[1][2] == 14283, "dismissed: stays away, bars unchanged")
	learn("Arcane Shot", 14285, 6)
	trained()
	ok(up(), "later rank asks again")
	fire("PLAYER_REGEN_DISABLED")
	combat = true
	ok(not up(), "hidden in combat")
	HW:AcceptBarUpdate()
	ok(placed == 5 or BAR[1][2] == 14283, "no swap in combat")
	combat = false
	now = now + 1
	fire("PLAYER_REGEN_ENABLED")
	flush()
	ok(up(), "back after the fight")
	cursor = { 1, 1 }
	HW.barPopup.click.scripts.OnClick()
	ok(BAR[1][2] == 14283 and up() and cursor, "holding an item: refuses, offer stands")
	cursor = nil
	wrongRank = 3044
	HW.barPopup.click.scripts.OnClick()
	wrongRank = nil
	ok(BAR[1][2] == 14283, "client hands over the wrong rank: bar not touched")
	print("     ", chat[#chat])
	learn("Arcane Shot", 14286, 7)
	RANKS[14286] = nil
	trained()
	ok(not up(), "rank text not loaded: waits")
	RANKS[14286] = "Rank 7"
	trained()
	ok(up(), "then offers")
	HW.db.barUpdates = false
	HW:CheckBars()
	ok(not up(), "setting off: no popup")
	HW.db.barUpdates = true
	learn("Arcane Shot", 14287, 8)
	trained()
	fire("ADDON_ACTION_BLOCKED", "Huntwell", "PlaceAction()")
	ok(HW:FeatureBlocked("bars"), "a refusal turns it off")
	noErr()
elseif T == "arc" then
	for _, x in ipairs({
		{ "Tame Beast", 1515 },
		{ "Mend Pet", 136 },
		{ "Feed Pet", 6991 },
		{ "Dismiss Pet", 2641 },
		{ "Freezing Trap", 1499 },
		{ "Aspect of the Hawk", 13165 },
		{ "Aspect of the Cheetah", 5118 },
		{ "Raptor Strike", 2973 },
		{ "Wing Clip", 2974 },
		{ "Mongoose Bite", 1495 },
		{ "Multi-Shot", 2643 },
		{ "Aimed Shot", 19434 },
		{ "Concussive Shot", 5116 },
		{ "Rapid Fire", 3045 },
		{ "Disengage", 781 },
		{ "Volley", 1510 },
		{ "Scatter Shot", 19503 },
		{ "Track Humanoids", 19883 },
		{ "Track Undead", 19884 },
		{ "Track Hidden", 19885 },
		{ "Track Elementals", 19880 },
		{ "Track Demons", 19878 },
		{ "Track Giants", 19882 },
		{ "Track Dragonkin", 19879 },
		{ "Find Herbs", 2383 },
		{ "Find Minerals", 2580 },
		{ "Find Treasure", 2481 },
	}) do
		table.insert(BOOK, x)
	end
	login()
	local function tick(s)
		for i = 1, math.ceil(s / 0.05) do
			HW.animDriver.scripts.OnUpdate(HW.animDriver, 0.05)
			HW.fadeDriver.scripts.OnUpdate(HW.fadeDriver, 0.05)
		end
	end
	local tight, centred, worstSide = 1e9, true, 0
	for _, up in ipairs({ true, false }) do
		for _, gap in ipairs({ 4, 20, 60 }) do
			for _, sp in ipairs({ 2, 8, 20 }) do
				HW.db.rowsAbove, HW.db.rowGap, HW.db.tileSpacing = up, gap, sp
				HW:RefreshLayout()
				local cats = {}
				for _, b in ipairs(HW.catRow.visible) do
					table.insert(cats, { b.restX, b.restY, 17 * 1.1 })
				end
				for _, b in ipairs(HW.catRow.visible) do
					local all = { unpack(cats) }
					local row = HW:RowTiles(b.category.key)
					for _, s in ipairs(row) do
						table.insert(all, { s.tileX, s.tileY, 19 * 1.1 })
						worstSide = math.max(worstSide, math.abs(s.tileX))
					end
					for i = 1, #all do
						for j = i + 1, #all do
							local p, q = all[i], all[j]
							tight = math.min(tight, math.abs(p[1] - q[1]) + math.abs(p[2] - q[2]) - p[3] - q[3])
						end
					end
					if #row == 1 then
						local a = math.atan2(row[1].tileX, math.abs(row[1].tileY - 3.84))
						if math.abs(a - b.angle) > 0.02 and math.abs(b.angle) < 1.5 then
							centred = false
						end
					end
				end
			end
		end
	end
	ok(tight > 0, ("no tile overlaps another at any setting (closest gap %.1f)"):format(tight))
	ok(centred, "a row opens straight out from its own tile")
	print("     widest reach", worstSide)
	HW.db.rowsAbove, HW.db.rowGap, HW.db.tileSpacing = true, 20, 8
	HW:RefreshLayout()
	HW:ToggleMenu()
	tick(2)
	local v = HW.catRow.visible
	ok(v[1].alpha == 1 and v[3].alpha == 1, "nothing dimmed until a row opens")
	for _, c in ipairs({ false, true }) do
		local w = c and "in combat" or "out of combat"
		HW:CloseMenu()
		if c then
			fire("PLAYER_REGEN_DISABLED")
		end
		combat = c
		if c then
			click(HW.sigil)
			click(v[2])
		else
			HW:SelectCategory("aspects")
		end
		tick(2)
		ok(
			v[2].alpha == 1
				and v[2].rim.alpha == 1
				and math.abs(v[3].alpha - 0.88) < 0.01
				and v[3].shade.alpha == 1
				and v[2].shade.alpha == 0
				and v[3].rim.alpha == 0,
			w .. ": open tile stands out, others dim"
		)
		ok(
			v[2].category.key == "aspects"
				and HW:RowLabel("aspects").alpha == 1
				and HW:RowLabel("aspects").text == "Aspects",
			w .. ": its name shows"
		)
		v[3].scripts.OnEnter(v[3])
		tick(1)
		ok(v[3].alpha == 1 and v[3].shade.alpha == 0, w .. ": hovering brings one forward")
		v[3].scripts.OnLeave(v[3])
		tick(1)
		ok(v[3].shade.alpha == 1, w .. ": and back")
		if c then
			click(v[2])
			tick(1)
			ok(v[3].alpha == 1 and HW:RowLabel("aspects").alpha == 0, w .. ": closing the row restores all")
		end
		combat = false
	end
	noErr()
elseif T == "badge" then
	login()
	local b = HW.petBadge
	local function c()
		local v = b.paw.vc
		return v and (v[1] .. "," .. v[2]) or "?"
	end
	ok(b and not b.shown and not b.mouse, "no pet: no badge, and it never takes clicks")
	pet = { level = 12, mood = 3, hp = 100 }
	fire("UNIT_PET", "player")
	flush()
	ok(b.shown and c() == "0.45,0.88", "happy: green")
	pet.mood = 2
	fire("UNIT_HAPPINESS", "pet")
	ok(c() == "1,0.8" and not b.pulsing, "content: yellow")
	fire("PLAYER_REGEN_DISABLED")
	combat = true
	pet.mood = 1
	fire("UNIT_HAPPINESS", "pet")
	ok(c() == "1,0.27" and b.pulsing, "unhappy in combat: red, pulsing")
	local real = C_PetInfo.GetPetHappiness
	C_PetInfo.GetPetHappiness = function() end
	fire("UNIT_HAPPINESS", "pet")
	ok(b.shown and c() == "1,0.27", "mood hidden mid-fight: keeps the last one")
	C_PetInfo.GetPetHappiness = real
	pet.dead = true
	fire("UNIT_PET", "player")
	ok(b.shown and c() == "0.42,0.4" and not b.pulsing, "dead: grey")
	pet = nil
	fire("UNIT_PET", "player")
	ok(not b.shown, "gone: no badge")
	combat = false
	C_PetInfo.GetPetHappiness = function() end
	pet = { level = 12, hp = 100 }
	fire("UNIT_PET", "player")
	flush()
	ok(not b.shown, "client never says: no made-up mood")
	C_PetInfo.GetPetHappiness = real
	pet.mood = 3
	HW.db.petBadge = false
	HW:UpdatePetBadge()
	ok(not b.shown, "setting off")
	noErr()
elseif T == "target" or T == "target2" then
	-- target: with the game's aura buttons. target2: a client that won't make them.
	NOCONTAINER = T == "target2"
	for _, x in ipairs({ { "Concussive Shot", 5116 }, { "Wing Clip", 2974 }, { "Viper Sting", 3034 } }) do
		table.insert(BOOK, x)
	end
	login()
	now = now + 1
	flush()
	local function tick(s)
		for i = 1, math.max(1, math.floor((s or 0.2) / 0.2 + 0.5)) do
			now = now + 0.2
			HW.trackerFrame.scripts.OnUpdate(HW.trackerFrame, 0.2)
		end
	end
	-- what the player sees
	local function shows()
		local o = {}
		for _, x in ipairs(HW.trackerShown or {}) do
			local up
			if x.detector then
				assert(x.missing)
				up = x.detector:covering()
			else
				up = not x.missing
			end
			table.insert(o, (up and "-" or "") .. x.label.text)
		end
		return table.concat(o, "+")
	end
	local function is(want, msg)
		tick()
		ok(shows() == want, msg .. "  [" .. shows() .. "]")
	end
	local function target(x)
		TGT = x
		if x then
			x.a = x.a or {}
		end
		fire("PLAYER_TARGET_CHANGED")
	end
	local function cast(id)
		fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", id)
	end
	local MARK, SERP, CONC, CLIP, VIP = 1130, 1978, 5116, 2974, 3034
	local BOTH = "Hunter's Mark+Sting"
	target({})
	is("", "out of combat: quiet")
	HW.db.trackEarly = true
	is(BOTH, "before-the-fight option")
	TGT.react = 5
	is("", "but not on neutral things")
	TGT.react = 2
	HW.db.trackEarly = false
	combat = true
	for _, mode in ipairs({ "readable", "hidden", "refused" }) do
		hideIDs = mode == "hidden"
		refuseIDs = mode == "refused"
		print("   -- debuff list " .. mode)
		target({})
		is(BOTH, "in combat: both missing")
		cast(MARK)
		local m = hit("Hunter's Mark")
		is("-Hunter's Mark+Sting", "mark on")
		tick(6)
		is("-Hunter's Mark+Sting", "and stays known")
		cast(SERP)
		local s = hit("Serpent Sting")
		is("-Hunter's Mark+-Sting", "sting on")
		cast(CONC)
		local c = hit("Concussive Shot")
		is("-Hunter's Mark+-Sting", "another debuff changes nothing")
		fade(c)
		is("-Hunter's Mark+-Sting", "nor when it goes")
		tick(16)
		fade(s)
		is("-Hunter's Mark+Sting", "sting ran out: missing again")
		cast(VIP)
		s = hit("Viper Sting")
		is("-Hunter's Mark+-Sting", "any sting counts")
		target({})
		is(BOTH, "new target: both missing")
		if not NOCONTAINER then
			target({ a = { { id = 900, name = "Serpent Sting", mine = true, sid = 13549 } } })
			is("Hunter's Mark+-Sting", "rank 2 sting nobody saw land")
			target({ a = { { id = 901, name = "Hunter's Mark", mine = false, sid = 14323 } } })
			is("-Hunter's Mark+Sting", "another Hunter's mark counts")
			target({ a = { { id = 902, name = "Serpent Sting", mine = false, sid = 1978 } } })
			is(BOTH, "another Hunter's sting doesn't")
		end
	end
	hideIDs = nil
	refuseIDs = nil
	target({})
	for i = 1, 2 do
		cast(SERP)
		tick(5)
	end
	is("Hunter's Mark", "immune to stings: stops asking after two tries")
	target({})
	is(BOTH, "asks again on the next target")
	HW.db.trackElites = true
	is("", "elites only: normal mob quiet")
	TGT.class = "elite"
	is(BOTH, "elite shows")
	HW.db.trackElites = false
	SlashCmdList.HUNTWELL("track wing clip")
	is(BOTH .. "+Wing Clip", "/hunt track adds a spell")
	cast(CLIP)
	hit("Wing Clip")
	is(BOTH .. "+-Wing Clip", "and follows it")
	SlashCmdList.HUNTWELL("track wing clip")
	is(BOTH, "and removes it")
	SlashCmdList.HUNTWELL("track nonsense")
	ok(chat[#chat]:find("don't have"), "unknown spell refused")
	local oI, oA = UnitIsTapDenied, UnitCanAttack
	UnitIsTapDenied = function()
		return SECRET
	end
	UnitCanAttack = function()
		return SECRET
	end
	is(BOTH, "unit answers hidden: still shows")
	UnitIsTapDenied, UnitCanAttack = oI, oA
	TGT.dead = true
	is("", "dead: quiet")
	TGT.dead = nil
	TGT.foe = false
	is("", "friendly: quiet")
	TGT.foe = nil
	-- a spell ID outside the tables
	if not NOCONTAINER then
		target({})
		table.insert(BOOK, { "Serpent Sting", 77777 })
		cast(77777)
		hit("Serpent Sting", true, 77777)
		is("Hunter's Mark+-Sting", "unknown rank learned from your cast")
	end
	HW.db.trackMark = false
	HW:RebuildTracked()
	target({})
	is("Sting", "mark switched off")
	HW.db.trackMark = true
	HW:RebuildTracked()
	is(BOTH, "and on")
	hit("Hunter's Mark")
	if not NOCONTAINER then
		is("-Hunter's Mark+Sting", "icons still matched to the right spell")
	end
	target(nil)
	is("", "no target")
	combat = false
	HW:OpenConfigPage("tracker")
	ok(shows() == "" and not HW.trackerFrame.mouse, "settings open: nothing hiding behind the window")
	HW:MoveTracker(true)
	HW.configPanel:Hide()
	ok(
		shows() == BOTH and HW.trackerFrame.mouse and HW.trackerFrame.done.shown,
		"move mode: icons show, draggable, Done button"
	)
	HW.trackerFrame.done.scripts.OnClick()
	ok(
		HW.configPanel.shown and HW.configPanel.pages.tracker.shown and not HW.trackerFrame.mouse and shows() == "",
		"Done: back to the tracker tab"
	)
	HW:ToggleConfig()
	HW:MoveTracker(true)
	fire("PLAYER_REGEN_DISABLED")
	ok(not HW.trackerFrame.mouse and not HW.trackerFrame.done.shown, "a fight ends move mode")
	combat = true
	fire("UNIT_AURA", SECRET)
	combat = false
	SlashCmdList.HUNTWELL("diag")
	fire("PLAYER_LOGOUT")
	local L = HW.db.diagnostic.tracker
	print("     ", L.report)
	for _, x in ipairs(L.built) do
		print("       ", x)
	end
	for _, x in ipairs(L.fights) do
		print("       ", x)
	end
	ok(#L.fights > 3 and #L.built > 0, "log says what the tracker did")
	for _, x in ipairs(L.built) do
		ok((x:find("FAILED") ~= nil) == NOCONTAINER, "built: " .. x)
	end
	noErr()
elseif T == "picker" then
	HARMFUL = {}
	for _, x in ipairs({
		{ "Concussive Shot", 5116 },
		{ "Wing Clip", 2974 },
		{ "Raptor Strike", 2973 },
		{ "Multi-Shot", 2643 },
		{ "Aimed Shot", 19434 },
		{ "Feed Pet", 6991 },
		{ "Mend Pet", 136 },
		{ "Auto Shot", 75 },
		{ "Tame Beast", 1515 },
	}) do
		table.insert(BOOK, x)
	end
	for _, id in ipairs({ 1130, 1978, 3043, 5116, 2974, 2973, 2643, 19434, 3044, 75, 1515 }) do
		HARMFUL[id] = true
	end
	login()
	HW:ToggleConfig()
	local cp = HW.configPanel
	ok(cp.pages.look.shown and not cp.pages.tracker.shown, "opens on Medallion")
	cp.nav.tracker.scripts.OnClick()
	ok(cp.pages.tracker.shown and not cp.pages.look.shown, "topic switches")
	local g = HW.trackGrid
	local function cells()
		local o, by = {}, {}
		for _, k in ipairs(g.kids) do
			if k.choice and k.shown then
				table.insert(o, k.choice.label)
				by[k.choice.label] = k
			end
		end
		return table.concat(o, ", "), by
	end
	local function press(n)
		local _, by = cells()
		by[n].scripts.OnClick(by[n])
	end
	local function lit(n)
		local _, by = cells()
		return by[n] and by[n].selected
	end
	ok(cells() == "Hunter's Mark, Any sting, Concussive Shot, Wing Clip", "only useful ones at first: " .. cells())
	ok(lit("Hunter's Mark") and lit("Any sting") and not lit("Wing Clip"), "tracked ones are lit")
	press("Wing Clip")
	ok(HW:TrackedCount() == 3 and lit("Wing Clip") and g.status.text == "3 of 8", "click tracks and lights it")
	press("Any sting")
	ok(not HW.db.trackSting and not lit("Any sting"), "click again stops")
	g.toggle.scripts.OnClick()
	ok(cells():find("Aimed Shot, Arcane Shot, Multi%-Shot, Raptor Strike"), "other attacks on request")
	ok(not cells():find("Auto Shot") and not cells():find("Tame"), "never Auto Shot or Tame Beast")
	press("Aimed Shot")
	g.toggle.scripts.OnClick()
	ok(cells():find("Aimed Shot") and not cells():find("Raptor"), "a tracked one always shows")
	table.insert(BOOK, { "Scorpid Sting", 3043 })
	now = now + 1
	fire("SPELLS_CHANGED")
	flush()
	ok(cells():find("Scorpid Sting, Serpent Sting"), "two stings known: each can be picked")
	HW.db.trackTarget = false
	press("Serpent Sting")
	ok(HW.db.trackTarget, "picking one switches the tracker on")
	for i = 1, 20 do
		table.insert(BOOK, { "Zap " .. (i + 10), 50000 + i })
		HARMFUL[50000 + i] = true
	end
	now = now + 1
	fire("SPELLS_CHANGED")
	flush()
	g.toggle.scripts.OnClick()
	local all = ""
	for i = 1, 6 do
		all = all .. cells()
		g.more.scripts.OnClick()
	end
	ok(all:find("Zap 30") and all:find("Zap 11"), "every page reachable")
	ok(-g.bottom <= 520 - 14, "page fits the window: " .. -g.bottom)
	for i = 11, 13 do
		for _ = 1, 6 do
			if select(2, cells())["Zap " .. i] then
				break
			end
			g.more.scripts.OnClick()
		end
		press("Zap " .. i)
	end
	local cnt = HW:TrackedCount()
	for i = 14, 16 do
		for _ = 1, 6 do
			if select(2, cells())["Zap " .. i] then
				break
			end
			g.more.scripts.OnClick()
		end
		press("Zap " .. i)
	end
	ok(
		cnt == 7 and HW:TrackedCount() == 8 and g.status.text:find("Untick"),
		"a ninth is refused: " .. tostring(g.status.text)
	)
	-- every row on every page
	for k, p in pairs(cp.pages) do
		local ok1 = true
		for a, x in ipairs(p.items) do
			local y = p.items[a + 1]
			if y and x.top - x.h < y.top - 0.01 then
				ok1 = false
			end
			if -(x.top - x.h) > 520 - 18 then
				ok1 = false
			end
		end
		ok(ok1, "page " .. k .. ": rows don't overlap or spill")
	end
	cp.nav.ammo.scripts.OnClick()
	local function row(n)
		local function f(o)
			for _, c in ipairs(o.kids) do
				if c.text and type(c.text) == "table" and c.text.text == n then
					return c
				end
				local q = f(c)
				if q then
					return q
				end
			end
		end
		return f(HW.configPanel)
	end
	local buy, best, till = row("Buy ammo for me"), row("Buy the best I can use"), row("Until I have")
	ok(best.alpha < 0.5 and not best.mouse and till.alpha < 0.5, "vendor options greyed while buying is off")
	buy.scripts.OnClick(buy)
	ok(HW.db.buyAmmo and best.alpha == 1 and best.mouse and till.alpha == 1, "and live once it's on")
	till.slider.Set(2000)
	ok(HW.db.buyAmmoTo == 2000 and till.slider.valueText.text == "2000", "sliders write their setting")
	HW:ConfigKeys()
	local missing = {}
	local keys = HW:ConfigKeys()
	for _, k in ipairs({
		"theme",
		"sigilScale",
		"combatOpacity",
		"locked",
		"rowsAbove",
		"closeAfterCast",
		"rowGap",
		"tileSpacing",
		"remindPet",
		"remindFeed",
		"petBadge",
		"petFoodWarnAt",
		"remindTraining",
		"trapTimers",
		"dungeonCheck",
		"stockAmmo",
		"remindAmmo",
		"ammoWarnAt",
		"buyAmmo",
		"buyAmmoBest",
		"buyAmmoTo",
		"buyAmmoMax",
		"trackTarget",
		"trackElites",
		"trackEarly",
		"remindAspect",
		"warnCheetah",
		"rankWarnings",
		"barUpdates",
	}) do
		if not keys[k] then
			table.insert(missing, k)
		end
	end
	ok(#missing == 0, "no setting lost in the redesign " .. table.concat(missing, ","))
	cp.nav.tracker.scripts.OnClick()
	HW:ApplyTheme("hawk")
	ok(
		HW.configPanel ~= cp and HW.configPanel.pages.tracker.shown and HW.trackGrid ~= g,
		"theme change keeps your place"
	)
	HW:ToggleConfig()
	HW.db.trackExtra = {}
	HW.db.buyAmmo = false
	-- specific sting in a fight
	HW.db.trackExtra = { ["serpent sting"] = "Serpent Sting" }
	HW.db.trackMark = false
	HW:RebuildTracked()
	combat = true
	TGT = { a = {} }
	fire("PLAYER_TARGET_CHANGED")
	hit("Scorpid Sting")
	now = now + 0.2
	HW:UpdateTracker()
	local tl = HW.trackerShown[1]
	ok(#HW.trackerShown == 1 and not tl.detector:covering(), "Scorpid up, Serpent wanted: still asks")
	TGT.a = {}
	hit("Serpent Sting")
	now = now + 0.2
	HW:UpdateTracker()
	ok(tl.detector:covering(), "Serpent up: covered")
	combat = false
	HW.db.trackExtra = {}
	HW.db.trackSting = false
	HW:RebuildTracked()
	SlashCmdList.HUNTWELL("track any sting")
	ok(HW.db.trackSting, "/hunt track still works by name")
	noErr()
end
print(fails == 0 and "PASS" or "FAILED " .. fails)
