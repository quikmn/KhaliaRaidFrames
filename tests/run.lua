-- Offline test run for Khalia. Loads the addon in TOC order against wowmock.lua
-- and drives login, group changes, combat, options pages, preview and profiles.
local ROOT = ...
local ADDON = "KhaliaRaidFrames"
local ns = {}
local failures, passes = {}, 0

local function step(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passes = passes + 1
		print("  ok   " .. name)
	else
		failures[#failures + 1] = name .. ": " .. tostring(err)
		print("  FAIL " .. name .. "\n         " .. tostring(err))
	end
end

local function check(cond, msg) if not cond then error(msg, 2) end end

-- Taint guard: every global the addon assigns (at load or later) is recorded, and
-- Blizzard's party/raid frames record any :Hide() call. Addon code must not write
-- Blizzard globals or run Blizzard Lua on Blizzard frames (in WoW Forever that taints
-- Blizzard's UI and its secret-value checks fail, e.g. closing the character sheet).
local globalWrites = {}
local addonEnv = setmetatable({}, {
	__index = _G,
	__newindex = function(_, k, v) globalWrites[k] = true; _G[k] = v end,
})
local BLIZZARD_FRAMES = { "PartyFrame", "CompactPartyFrame", "CompactRaidFrameContainer" }
local blizzardHides = {}
for _, name in ipairs(BLIZZARD_FRAMES) do
	local f = _G[name]
	f:SetParent(UIParent)
	f.Hide = function() blizzardHides[#blizzardHides + 1] = name end
end

-- Load files listed in the TOC
step("load TOC files", function()
	local toc = assert(io.open(ROOT .. "/KhaliaRaidFrames.toc")):read("*a")
	for line in toc:gmatch("[^\r\n]+") do
		if not line:match("^%s*#") and line:match("%.lua%s*$") then
			local path = ROOT .. "/" .. line:gsub("\\", "/"):gsub("%s+$", "")
			local chunk, err = loadfile(path)
			if not chunk then error("syntax: " .. err) end
			setfenv(chunk, addonEnv)
			chunk(ADDON, ns)
		end
	end
end)

step("ADDON_LOADED + PLAYER_LOGIN", function()
	MOCK.Fire("ADDON_LOADED", ADDON)
	check(ns.db and ns.char, "db not initialised")
	ns.db.debug = true
	MOCK.Fire("PLAYER_LOGIN")
	MOCK.Fire("PLAYER_ENTERING_WORLD")
	MOCK.RunTimers()
	check(#ns.Buttons.all >= 5 + 40 + 40, "expected pre-created buttons, got " .. #ns.Buttons.all)
end)

local function shownUnits()
	local n, units = 0, {}
	for _, b in ipairs(ns.Buttons.all) do
		if b.unit then n = n + 1; units[#units + 1] = b.unit end
	end
	return n, units
end

step("solo shows nothing by default", function()
	MOCK.UpdateAllHeaders()
	local n, units = shownUnits()
	-- party header has showSolo=false by default
	check(n == 0, "solo should show 0 units, got " .. n .. " (" .. table.concat(units, ",") .. ")")
end)

step("party of 5", function()
	MOCK.SetGroup(5, false)
	MOCK.Fire("GROUP_ROSTER_UPDATE")
	MOCK.UpdateAllHeaders()
	MOCK.RunTimers()
	local n = shownUnits()
	check(n == 5, "party should show 5 units, got " .. n)
end)

step("unit events in party (secret values)", function()
	for _, u in ipairs({ "player", "party1", "party2", "party3", "party4" }) do
		for _, e in ipairs({ "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_POWER_UPDATE", "UNIT_HEAL_PREDICTION",
			"UNIT_ABSORB_AMOUNT_CHANGED", "UNIT_CONNECTION", "UNIT_NAME_UPDATE", "UNIT_FLAGS", "UNIT_IN_RANGE_UPDATE",
			"UNIT_THREAT_SITUATION_UPDATE", "UNIT_DISPLAYPOWER" }) do
			MOCK.Fire(e, u)
		end
	end
	MOCK.Fire("PLAYER_TARGET_CHANGED")
	MOCK.Fire("RAID_TARGET_UPDATE")
	MOCK.Fire("PARTY_LEADER_CHANGED")
	MOCK.RunTimers()
end)

step("all appearance modes render without touching secrets", function()
	for _, mode in ipairs({ "class", "custom", "gradient" }) do
		ns.db.appearance.healthColor = mode
		for _, st in ipairs({ "none", "percent", "deficit" }) do
			ns.db.appearance.statusText = st
			ns.Buttons:UpdateAllButtons()
		end
	end
end)

step("raid of 40 out of combat", function()
	MOCK.SetGroup(40, true)
	MOCK.Fire("GROUP_ROSTER_UPDATE")
	MOCK.RunTimers()
	MOCK.UpdateAllHeaders()
	local n = shownUnits()
	check(n >= 40, "raid should show 40 units, got " .. n)
	check(ns.Headers.activeLayout == "raid40", "expected large raid layout, got " .. tostring(ns.Headers.activeLayout))
end)

step("combat: roster change + events without protected calls", function()
	MOCK.Fire("PLAYER_REGEN_DISABLED")
	MOCK.combat = true
	MOCK.SetGroup(20, true)
	MOCK.Fire("GROUP_ROSTER_UPDATE") -- our handler must defer layout work
	MOCK.UpdateAllHeaders()          -- secure header reassigns units
	for i = 1, 20 do MOCK.Fire("UNIT_HEALTH", "raid" .. i) end
	MOCK.Fire("READY_CHECK", "Leader", 30)
	MOCK.Fire("READY_CHECK_CONFIRM", "raid2", true)
	MOCK.Fire("READY_CHECK_FINISHED", false)
	ns:ApplySettings("layout") -- queued
	MOCK.RunTimers()
	MOCK.combat = false
	MOCK.Fire("PLAYER_REGEN_ENABLED")
	MOCK.RunTimers()
	check(ns.Headers.activeLayout == "raid", "after combat expected raid layout, got " .. tostring(ns.Headers.activeLayout))
end)

step("raid groups: tanks on top of their group by default", function()
	local H = ns.Headers
	local function first(g)
		local c = H.raidGroups[g].__attrs.child1
		return c and c.__attrs.unit
	end
	MOCK.SetGroup(20, true)
	MOCK.Fire("GROUP_ROSTER_UPDATE")
	MOCK.RunTimers()
	H:ApplyRaid()
	MOCK.UpdateAllHeaders()
	check(ns.db.layouts.raid.innerSort == "TANK", "default order should be tanks first")
	check(first(1) == "raid2", "group 1: the tank (raid2) should be first, got " .. tostring(first(1)))
	check(first(2) == "raid6", "group 2 without a tank keeps group order, got " .. tostring(first(2)))
	-- a tank Khalia marks (guess or the player's own pick) moves up too
	ns.Roles:SetOverride("raid8", "tank")
	MOCK.RunTimers()
	H:ApplyRaid()
	MOCK.UpdateAllHeaders()
	check(first(2) == "raid8", "group 2: marked tank raid8 should be first, got " .. tostring(first(2)))
	ns.Roles:SetOverride("raid8", nil)
	-- group order: back to the roster order
	ns.db.layouts.raid.innerSort = "NONE"
	H:ApplyRaid()
	MOCK.UpdateAllHeaders()
	check(first(1) == "raid1", "group order: raid1 first, got " .. tostring(first(1)))
	ns.db.layouts.raid.innerSort = "TANK"
	H:ApplyRaid()
	MOCK.UpdateAllHeaders()
end)

step("click-cast bindings set attributes", function()
	ns.ClickCast:Add({ button = 1, mods = "shift", action = "spell", value = 774 })
	ns.ClickCast:Add({ button = 2, mods = "ctrl", action = "macro", value = "/cast [@mouseover] Renew" })
	MOCK.RunTimers()
	local b = ns.Buttons.all[1]
	check(b:GetAttribute("shift-type1") == "spell", "shift-type1 not set")
	check(b:GetAttribute("shift-spell1") == "Spell774", "shift-spell1 = " .. tostring(b:GetAttribute("shift-spell1")))
	check(b:GetAttribute("ctrl-type2") == "macro", "ctrl-type2 not set")
	check(b:GetAttribute("type1") == "target", "type1 should stay target")
	ns.ClickCast:Remove(1)
end)

step("aura containers + indicator by spell name", function()
	local ids = ns.Auras:ResolveSpells("Rejuvenation")
	check(#ids >= 2, "expected both Rejuvenation ranks, got " .. #ids)
	ns.Auras:AddIndicator("Rejuvenation", ids)
	MOCK.RunTimers()
	local b = ns.Buttons.all[1]
	check(b.auraContainers and #b.auraContainers >= 3, "expected aura containers on buttons")
	for _, style in ipairs({ "border", "both", "overlay", "icon" }) do
		ns.db.auras.dispel.style = style
		ns.Auras:Refresh()
	end
	ns.db.auras.debuffs.onlyDispellable = true
	ns.Auras:Refresh()
end)

step("pet frames follow the group", function()
	ns.db.general.showPets = true
	MOCK.SetGroup(3, false)
	MOCK.units.partypet2 = { name = "Imp", class = "WARRIOR", role = "NONE", hp = 100, maxhp = 200, power = 1, maxpower = 1, connected = true }
	ns:ApplySettingsNow("layout")
	MOCK.RunTimers()
	MOCK.UpdateAllHeaders()
	local found = {}
	for child in ns.Headers.Children(ns.Headers.pets) do
		local u = child:GetAttribute("unit")
		if u and child.__shown then found[u] = true end
		check(child.khaliaReady, "pet button not decorated (created late?)")
	end
	check(found.pet and found.partypet2, "expected pet and partypet2 frames")
	for _, b in ipairs(ns.Buttons.all) do
		if b.unit == "pet" then ns.Buttons:UpdateAll(b) end
	end
	ns.db.general.showPets = false
	ns:ApplySettingsNow("layout")
	MOCK.RunTimers()
end)

step("hover-cast keys", function()
	local HC = ns.HoverCast
	check(HC:Add({ key = "shift-1", action = "spell", value = 139, fallback = true }), "add failed")
	check(HC:Add({ key = "CTRL-SHIFT-2", action = "spell", value = 2061, fallback = false }), "add 2 failed")
	MOCK.RunTimers()
	check(MOCK.bindings["SHIFT-1"] == "KhaliaHoverCast2" or MOCK.bindings["SHIFT-1"] == "KhaliaHoverCast1", "SHIFT-1 not bound")
	local function textFor(key)
		local b = _G[MOCK.bindings[key]]
		return b and b:GetAttribute("macrotext") or ""
	end
	check(textFor("SHIFT-1"):find("[@mouseover,help,nodead][help,nodead]", 1, true), "fallback macro wrong: " .. textFor("SHIFT-1"))
	check(not textFor("CTRL-SHIFT-2"):find("[help,nodead]", 1, true), "no-fallback macro wrong: " .. textFor("CTRL-SHIFT-2"))
	check(not textFor("SHIFT-1"):find("@player", 1, true), "self fallback without asking")
	check(HC.MacroText({ action = "spell", value = 139, side = "harm", fallback = true, self = true }):find("[@mouseover,harm,nodead][harm,nodead] ", 1, true)
		and not HC.MacroText({ action = "spell", value = 139, side = "harm", self = true }):find("@player", 1, true), "enemy key")
	check(HC.MacroText({ action = "spell", value = 139, side = "help", fallback = true, self = true }):find("[help,nodead][@player] ", 1, true), "self fallback when asked")
	check(HC.MacroText({ action = "spell", value = 139, side = "any", fallback = false }):find("/cast [@mouseover,exists,nodead] ", 1, true), "either side")
	check(not textFor("SHIFT-1"):find("@player", 1, true), "must never target self")
	-- in combat: changes queue, no protected calls
	MOCK.combat = true
	HC:Remove(1)
	MOCK.RunTimers()
	MOCK.combat = false
	MOCK.Fire("PLAYER_REGEN_ENABLED")
	MOCK.RunTimers()
	local n = 0
	for _ in pairs(MOCK.bindings) do n = n + 1 end
	check(n == 1, "expected 1 binding after removal, got " .. n)
	HC:Remove(1)
	MOCK.RunTimers()
end)

step("summon and dead states", function()
	MOCK.SetGroup(5, false)
	MOCK.Fire("GROUP_ROSTER_UPDATE")
	MOCK.UpdateAllHeaders()
	MOCK.RunTimers()
	MOCK.summons.party1 = Enum.SummonStatus.Pending
	MOCK.units.party2.dead = true
	MOCK.units.party3.connected = false
	for _, u in ipairs({ "party1", "party2", "party3" }) do
		MOCK.Fire("INCOMING_SUMMON_CHANGED", u)
		MOCK.Fire("UNIT_HEALTH", u)
	end
	local shown
	for _, b in ipairs(ns.Buttons.all) do
		if b.unit == "party1" and b.visual.summon:IsShown() then shown = true end
	end
	check(shown, "summon icon not shown")
	for _, b in ipairs(ns.Buttons.all) do
		if b.unit == "party2" then check(b.visual.status:IsShown() and b.visual.status:GetText() == "Dead", "dead text not shown") end
	end
	MOCK.units.party2.dead = false
	MOCK.Fire("UNIT_HEALTH", "party2")
	for _, b in ipairs(ns.Buttons.all) do
		if b.unit == "party2" then check(not b.visual.status:IsShown(), "dead text should clear on resurrect") end
	end
	-- a new ready check must survive the previous one's clean-up timer
	MOCK.Fire("READY_CHECK", "Leader", 30)
	MOCK.Fire("READY_CHECK_FINISHED", false)
	MOCK.Fire("READY_CHECK", "Leader", 30)
	MOCK.RunTimers()
	check(ns.Buttons.readyState.party1 == "waiting", "old ready check timer wiped the new check")
	MOCK.Fire("READY_CHECK_FINISHED", false)
	MOCK.RunTimers()
	MOCK.summons.party1 = nil
end)

step("tank guessing: rules", function()
	local D = ns.Roles.Decide
	local function m(key, class, t) t = t or {}; t.key = key; t.class = class; t.assigned = t.assigned or "NONE"; return t end
	local function only(out, key)
		local n = 0
		for _ in pairs(out) do n = n + 1 end
		return n == 1 and out[key] ~= nil
	end
	-- five players, nothing to go on: the only warrior
	check(only(D({ m("p", "PRIEST"), m("w", "WARRIOR"), m("m", "MAGE"), m("r", "ROGUE"), m("h", "HUNTER") }, 5), "w"), "lone warrior")
	-- two warriors and no signal: no guess
	check(next(D({ m("w1", "WARRIOR"), m("w2", "WARRIOR"), m("p", "PRIEST"), m("m", "MAGE"), m("r", "ROGUE") }, 5)) == nil, "two warriors should not guess")
	-- a bear beats a warrior in battle stance
	check(only(D({ m("w", "WARRIOR"), m("d", "DRUID", { stance = true }), m("p", "PRIEST"), m("m", "MAGE"), m("r", "ROGUE") }, 5), "d"), "bear form")
	-- equal signals: warrior before paladin; two warriors in defensive stance: no guess
	check(only(D({ m("pa", "PALADIN", { stance = true }), m("w", "WARRIOR", { stance = true }), m("p", "PRIEST"), m("m", "MAGE"), m("r", "ROGUE") }, 5), "w"), "class tie-break")
	check(next(D({ m("w1", "WARRIOR", { stance = true }), m("w2", "WARRIOR", { stance = true }), m("p", "PRIEST"), m("m", "MAGE"), m("r", "ROGUE") }, 5)) == nil, "real tie")
	-- main tank flag beats a stance
	check(only(D({ m("w", "WARRIOR", { stance = true }), m("x", "PRIEST", { mainTank = true }), m("p", "PRIEST"), m("m", "MAGE"), m("r", "ROGUE") }, 5), "x"), "main tank")
	-- an assigned tank or a user choice stops guessing in five-player groups
	check(only(D({ m("w", "WARRIOR"), m("t", "PALADIN", { assigned = "TANK" }), m("p", "PRIEST"), m("m", "MAGE"), m("r", "ROGUE") }, 5), "t"), "assigned tank")
	check(only(D({ m("w", "WARRIOR"), m("x", "MAGE", { override = "tank" }), m("p", "PRIEST"), m("m", "MAGE"), m("r", "ROGUE") }, 5), "x"), "override tank")
	check(next(D({ m("w", "WARRIOR", { override = "notank" }), m("p", "PRIEST"), m("m", "MAGE"), m("r", "ROGUE"), m("h", "HUNTER") }, 5)) == nil, "override notank")
	-- assigned dps is trusted even in defensive stance
	check(next(D({ m("w", "WARRIOR", { stance = true, assigned = "DAMAGER" }), m("p", "PRIEST"), m("m", "MAGE"), m("r", "ROGUE"), m("h", "HUNTER") }, 5)) == nil, "assigned dps")
	-- raids: every stance/form/main tank counts, main assist alone doesn't, class alone doesn't
	local raid = D({ m("w1", "WARRIOR", { stance = true }), m("d", "DRUID", { stance = true }), m("mt", "PRIEST", { mainTank = true }),
		m("ma", "WARRIOR", { mainAssist = true }), m("w2", "WARRIOR") }, 20)
	check(raid.w1 and raid.d and raid.mt and not raid.ma and not raid.w2, "raid rules")
end)

step("tank guessing: in a party", function()
	MOCK.SetGroup(5, false)
	for _, u in ipairs({ "player", "party1", "party2", "party3", "party4" }) do MOCK.units[u].role = "NONE" end
	-- classes: player PRIEST, party1 WARRIOR, party2 MAGE, party3 DRUID, party4 ROGUE
	MOCK.Fire("GROUP_ROSTER_UPDATE")
	MOCK.UpdateAllHeaders()
	MOCK.RunTimers()
	local R = ns.Roles
	check(R:IsTank("party1"), "lone warrior should be the tank")
	local function roleShown(unit)
		for _, b in ipairs(ns.Buttons.all) do
			if b.unit == unit and b:IsVisible() then return b.visual.role:IsShown() end
		end
	end
	check(roleShown("party1"), "guessed tank should get a role icon")
	-- druid shifts to bear: rage bar, works in combat too
	MOCK.combat = true
	MOCK.units.party3.ptype = "RAGE"
	MOCK.Fire("UNIT_DISPLAYPOWER", "party3")
	MOCK.RunTimers()
	MOCK.combat = false
	MOCK.Fire("PLAYER_REGEN_ENABLED")
	MOCK.RunTimers()
	check(R:IsTank("party3") and not R:IsTank("party1"), "bear should take over")
	-- the user says the druid is not a tank
	SlashCmdList.KHALIARAIDFRAMES("notank party3")
	MOCK.RunTimers()
	check(not R:IsTank("party3") and R:IsTank("party1"), "notank override ignored")
	SlashCmdList.KHALIARAIDFRAMES("autotank party3")
	MOCK.units.party3.ptype = "MANA"
	MOCK.Fire("UNIT_DISPLAYPOWER", "party3")
	MOCK.RunTimers()
	-- defensive stance seen on the warrior's auras (read out of combat only)
	MOCK.units.party4.class = "WARRIOR"
	MOCK.auras.party1 = { { spellId = 71, name = "Defensive Stance" } }
	MOCK.Fire("UNIT_AURA", "party1")
	MOCK.RunTimers()
	check(R:IsTank("party1") and not R:IsTank("party4"), "defensive stance should pick party1")
	MOCK.combat = true
	MOCK.auras.party1 = nil
	MOCK.Fire("UNIT_AURA", "party1") -- unreadable in combat: keep the last answer
	MOCK.RunTimers()
	check(R:IsTank("party1"), "combat should keep the last answer")
	MOCK.combat = false
	MOCK.Fire("PLAYER_REGEN_ENABLED")
	MOCK.RunTimers()
	check(not R:IsTank("party1"), "stance gone after combat: two warriors, no guess")
	SlashCmdList.KHALIARAIDFRAMES("tanks")
	-- raid main tank flag
	MOCK.SetGroup(20, true)
	MOCK.assignments.raid7 = "MAINTANK"
	MOCK.Fire("GROUP_ROSTER_UPDATE")
	MOCK.RunTimers()
	check(not R:IsTank("raid7"), "assigned damage role should win over the main tank flag")
	MOCK.units.raid7.role = "NONE"
	MOCK.Fire("PLAYER_ROLES_ASSIGNED")
	MOCK.RunTimers()
	check(R:IsTank("raid7"), "main tank flag")
	MOCK.assignments = {}
	MOCK.auras = {}
end)

step("life tap groan: off by default, once per cast, group only", function()
	local played = 0
	local realPSF = PlaySoundFile
	PlaySoundFile = function() played = played + 1; return true end
	MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "party1", "Cast-LT-1", 11689)
	check(played == 0, "off by default")
	ns.db.general.lifeTapSound = true
	MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "party1", "Cast-LT-2", 11689)
	MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "raid1", "Cast-LT-2", 11689)
	check(played == 1, "one cast seen by two unit tokens plays once: " .. played)
	MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "target", "Cast-LT-3", 11689)
	MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "party1", "Cast-LT-4", 2050)
	check(played == 1, "not for targets outside the group, not for other spells")
	-- another player's cast: the spell ID is secret, the cast GUID still carries it
	MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "party2", "Cast-3-4170-0-1-468029-0000ABCDEF", MOCK.S(468029))
	check(played == 2, "a party warlock's Life Tap with a secret spell ID still groans: " .. played)
	ns.db.general.lifeTapSound = false
	PlaySoundFile = realPSF
end)

step("power bar: rules per power type and role", function()
	local allows = ns.Buttons.PowerRuleAllows
	local rules = ns.db.appearance.powerRules
	check(allows(rules, "MANA", "NONE") and allows(rules, "MANA", "HEALER"), "mana should show without a role and for healers")
	check(not allows(rules, "MANA", "DAMAGER"), "no mana bar for a player whose role is set to damage (shadow priest)")
	check(not allows(rules, "ENERGY", "NONE") and not allows(rules, "ENERGY", "TANK"), "energy should hide")
	check(allows(rules, "RAGE", "TANK") and not allows(rules, "RAGE", "NONE"), "rage only for tanks")
	check(allows(rules, "FOCUS", "NONE"), "other power types show")
	check(allows({ MANA = "tankheal" }, "MANA", "HEALER") and not allows({ MANA = "tankheal" }, "MANA", "DAMAGER"), "tankheal")

	MOCK.SetGroup(5, false)
	for _, u in ipairs({ "player", "party1", "party2", "party3", "party4" }) do MOCK.units[u].role = "NONE" end
	MOCK.units.party1.ptype = "RAGE"   -- warrior
	MOCK.units.party3.ptype = "ENERGY" -- druid in cat form
	MOCK.units.party4.ptype = "ENERGY" -- rogue
	MOCK.units.party2.class = "PRIEST" -- a healer's mana: mages' is hidden by default (checked below)
	MOCK.Fire("GROUP_ROSTER_UPDATE")
	MOCK.UpdateAllHeaders()
	MOCK.RunTimers()
	local function shown(unit)
		for _, b in ipairs(ns.Buttons.all) do
			if b.unit == unit and b:IsVisible() then return b.visual.power:IsShown() end
		end
		error("no button for " .. unit)
	end
	check(shown("player") and shown("party2"), "mana users should have a power bar")
	-- mages, warlocks and hunters keep their mana to themselves by default
	local cls2 = MOCK.units.party2.class
	for _, c in ipairs({ "MAGE", "WARLOCK", "HUNTER" }) do
		MOCK.units.party2.class = c
		MOCK.Fire("UNIT_DISPLAYPOWER", "party2")
		check(not shown("party2"), c .. "'s mana should be hidden by default")
	end
	ns.db.appearance.manaHideClasses.MAGE = false
	MOCK.units.party2.class = "MAGE"
	MOCK.Fire("UNIT_DISPLAYPOWER", "party2")
	check(shown("party2"), "a mage's mana shows when that class is switched back on")
	ns.db.appearance.manaHideClasses.MAGE = true
	MOCK.units.party2.class = cls2
	MOCK.Fire("UNIT_DISPLAYPOWER", "party2")
	check(shown("party1"), "lone warrior is the tank: rage shown")
	check(not shown("party4"), "rogue energy should be hidden")
	check(not shown("party3"), "cat form energy should be hidden")
	-- druid leaves cat form (mana), then goes bear in combat (rage, takes the tank spot)
	MOCK.units.party3.ptype = "MANA"
	MOCK.Fire("UNIT_DISPLAYPOWER", "party3")
	check(shown("party3"), "caster form should show mana")
	MOCK.combat = true
	MOCK.units.party3.ptype = "RAGE"
	MOCK.Fire("UNIT_DISPLAYPOWER", "party3")
	MOCK.RunTimers()
	check(shown("party3") and not shown("party1"), "bear should show rage, the warrior no longer tanks")
	MOCK.combat = false
	MOCK.Fire("PLAYER_REGEN_ENABLED")
	MOCK.RunTimers()
	-- the layout switch still turns everything off
	ns.db.layouts.party.showPower = false
	ns:ApplySettingsNow("layout")
	MOCK.RunTimers()
	check(not shown("player"), "layout switch should hide every power bar")
	ns.db.layouts.party.showPower = true
	ns:ApplySettingsNow("layout")
	MOCK.RunTimers()
end)

step("aura filters: lists reach the containers", function()
	local A = ns.Auras
	local sets = A.ListSets(ns.db.auras.lists)
	check(sets.show[10060] and sets.hide[12966], "defaults missing")
	check(sets.skip[10060] and sets.skip[12966], "skip should hold both lists")
	check(A.ListSets({}).show == nil and A.ListSets({ [5] = false }).skip == nil, "empty and removed entries")
	check(A.RAID_BUFFS[10938] and A.RAID_BUFFS[21564] and A.RAID_BUFFS[9885], "raid buffs: Fortitude, Prayer of Fortitude, Mark of the Wild")
	check(A.RAID_BUFFS[467] and A.RAID_BUFFS[9910], "raid buffs: Thorns, in the left row like Mark of the Wild")
	check(A.RaidBuffsShown() == not IsInRaid(), "raid buff row: party yes, raid no by default")
	local rb = ns.db.auras.raidbuffs
	local old = { which = rb.which, pick = rb.pick, extra = rb.extra }
	rb.which = "all"
	check(A:RaidBuffSet()[10938] and A:RaidBuffSet()[19740], "raid buffs: all")
	rb.which = "pick"; rb.pick = { intellect = true }
	check(A:RaidBuffSet()[10156] and not A:RaidBuffSet()[10938], "raid buffs: picked only")
	rb.extra = { 20911 }
	check(A:RaidBuffSet()[20911], "raid buffs: extra spells")
	rb.which, rb.pick, rb.extra = old.which, old.pick, old.extra
	check(ns.MissingBuff and ns.MissingBuff.HasBuff, "missing-buff module loaded")
	for _, entry in ipairs(A.PRESETS.PRIEST) do
		local name = type(entry) == "table" and entry.name or entry
		check(name ~= "Prayer of Mending", "presets are Classic spells only")
	end
	check(ns.Headers.tanks and ns.Headers.tankTargets, "tank headers made")
	check(ns.Headers.tankTargets:GetAttribute("unitsuffix") == "target", "tank target header shows targets")
	check(ns.Buttons.RangeSpell, "range spell lookup")
	MOCK.SetGroup(5, false)
	MOCK.Fire("GROUP_ROSTER_UPDATE")
	MOCK.UpdateAllHeaders()
	MOCK.RunTimers()
	A:SetListMode(774, "show")
	MOCK.RunTimers()
	local b
	for _, btn in ipairs(ns.Buttons.all) do if btn.unit == "party1" then b = btn end end
	local groups, slots = {}, {}
	for _, c in ipairs(b.auraContainers) do
		for k, g in pairs(c.__groups) do groups[k] = g end
		for k, sl in pairs(c.__slots) do slots[k] = sl end
	end
	local bl, bn = groups.buffsListed, groups.buffs
	check(bl and bl.filter == "HELPFUL" and bl.opts.candidateFilters.includeSpellIDs[774], "listed buff group")
	check(bl.opts.layout.layoutIndex < bn.opts.layout.layoutIndex, "listed buffs should come first")
	local ex = bn.opts.candidateFilters.excludeSpellIDs
	check(ex[774] and ex[12966] and bn.filter == "HELPFUL|PLAYER", "normal buff group should skip listed and hidden")
	check(groups.debuffsListed and groups.debuffs.opts.candidateFilters.excludeSpellIDs[11196], "debuff groups")
	check(slots.boss.opts.candidateFilters.isBossOrRoleAura and slots.boss.opts.candidateFilters.excludeSpellIDs[12966], "boss slot")
	check(slots.dispel.opts.candidateFilters.excludeSpellIDs[15007], "dispel slot")
	local def = slots.defensive.opts.candidateFilters.includeSpellIDs
	check(def and def[871] and not def[774] and slots.defensive.filter == "HELPFUL", "defensive slot shows only the defensive list")
	check(groups.debuffsDispel and groups.debuffsDispel.opts.candidateFilters.includeDispelTypes.Curse
		and groups.debuffs.opts.candidateFilters.maxDuration and groups.debuffs.opts.candidateFilters.excludeDispelTypes.Curse,
		"long debuffs nobody can dispel are skipped, dispellable ones kept")
	-- a priest's big dispel icon shows Magic and Disease: the row leaves those to it (no debuff shown twice)
	local _, cls = UnitClass("player")
	if cls == "PRIEST" then
		local inc = groups.debuffsDispel.opts.candidateFilters.includeDispelTypes
		check(not inc.Magic and not inc.Disease, "the row repeats what the big dispel icon shows")
	end
	check(not slots.dispel.opts.candidateFilters.excludeSpellIDs[774], "an always-show spell must not be hidden")

	-- removing a default sticks through logout/login
	A:SetListMode(12966, nil)
	check(ns.db.auras.lists[12966] == false, "removed default should be stored as false")
	A:SetListMode(774, nil)
	check(ns.db.auras.lists[774] == nil, "removed own entry should vanish")
	local p = ns.Util.CopyTable(ns.db)
	ns.Util.StripDefaults(p, ns.Defaults)
	check(p.auras.lists[12966] == false and p.auras.lists[10060] == nil, "strip should keep only changes")
	ns.Util.FillDefaults(p, ns.Defaults)
	check(p.auras.lists[12966] == false and p.auras.lists[10060] == "show", "fill should not bring back a removed default")
	check(not A.ListSets(p.auras.lists).skip[12966], "removed default still applied")
	check(not A:SetListMode("abc", "hide") and not A:SetListMode(0, "hide"), "bad ids accepted")
end)

step("aura filters: text import and export", function()
	local A = ns.Auras
	local text = A:ExportLists()
	check(text:find("show 10060", 1, true) and text:find("hide 11196", 1, true), "export missing lines: " .. text)
	check(not text:find("12966", 1, true), "removed default exported")
	local n, bad = A:ImportLists("# my list\nshow 774 Rejuvenation\nhide Healing Touch\nnever 9999\nbogus line\nhide NoSuchSpellAnywhere", true)
	check(n == 3 and #bad == 2 and bad[1] == "bogus line", "import counts: " .. n .. " / " .. #bad)
	check(A:ListMode(774) == "show" and A:ListMode(5185) == "hide" and A:ListMode(9999) == "hide", "imported modes")
	check(A:ListMode(10060) == nil and ns.db.auras.lists[10060] == false, "replace should drop defaults")
	A:ImportLists(text, true)
	check(A:ListMode(10060) == "show" and A:ListMode(774) == nil, "round trip")
	A:ResetLists()
	check(A:ListMode(12966) == "hide", "reset to defaults")
	MOCK.RunTimers()
end)

step("frame menu: Ctrl+Alt+Right-click", function()
	local W, M = ns.Widgets, ns.UnitMenu
	local b
	for _, btn in ipairs(ns.Buttons.all) do if btn.unit == "party1" then b = btn end end
	check(b:GetAttribute("alt-ctrl-type2") == M.TYPE, "menu click should be a no-op for the secure button")
	local real, last = W.OpenPopup, nil
	W.OpenPopup = function(_, items, current, onPick) last = { items = items, current = current, pick = onPick } end
	b.__scripts.PostClick(b, "RightButton")
	check(last == nil, "menu opened without modifiers")
	MOCK.mods = { ctrl = true, alt = true }
	b.__scripts.PostClick(b, "RightButton")
	check(last and last.items[1].title and last.current == "auto", "menu not opened")
	last.pick("notank")
	check(ns.Roles:Override(ns.Roles.Key("party1")) == "notank", "notank from menu")
	b.__scripts.PostClick(b, "RightButton")
	check(last.current == "notank", "menu should show the current choice")
	last.pick("auto")
	check(ns.Roles:Override(ns.Roles.Key("party1")) == nil, "auto from menu")
	-- aura picker
	MOCK.auras.party1 = { { spellId = 23170, name = "Brood Affliction: Bronze", harmful = true }, { spellId = 1243, name = "Power Word: Fortitude" } }
	b.__scripts.PostClick(b, "RightButton")
	last.pick("auras")
	check(#last.items == 3, "picker should list two auras")
	local fort
	for _, it in ipairs(last.items) do if it.text and it.text:find("Fortitude") then fort = it.value end end
	last.pick(fort)
	last.pick("hide")
	check(ns.Auras:ListMode(1243) == "hide", "picked aura not hidden")
	-- no picker in combat
	MOCK.combat = true
	b.__scripts.PostClick(b, "RightButton")
	local before = last
	last.pick("auras")
	check(last == before, "picker opened in combat")
	MOCK.combat = false
	MOCK.Fire("PLAYER_REGEN_ENABLED")
	MOCK.mods = {}
	W.OpenPopup = real
	ns.Auras:SetListMode(1243, nil)
	MOCK.auras = {}
	-- a user binding on that click wins
	ns.ClickCast:Add({ button = 2, mods = "alt-ctrl", action = "spell", value = 774 })
	MOCK.RunTimers()
	check(b:GetAttribute("alt-ctrl-type2") == "spell" and not M:Enabled(), "user binding should replace the menu")
	ns.ClickCast:Remove(ns.ClickCast:FindConflict(2, "alt-ctrl"))
	MOCK.RunTimers()
	check(b:GetAttribute("alt-ctrl-type2") == M.TYPE, "menu should come back")
	MOCK.RunTimers()
end)

step("priests get a Prayer of Mending icon once, top right, out of the buff row", function()
	local realClass = UnitClass
	UnitClass = function(u) if u == "player" then return "Priest", "PRIEST", 5 end return realClass(u) end
	wipe(ns.db.auras.indicators)
	ns.db.auras.mendingAdded = nil
	check(ns.Auras:AddMending(), "not added")
	local ind = ns.db.auras.indicators[1]
	check(ind and ind.style == "icon" and ind.point == "TOPRIGHT" and ind.size == ns.Auras.MENDING_SIZE, "wrong indicator")
	check(not ns.Auras:AddMending(), "added twice")
	wipe(ns.db.auras.indicators)
	check(not ns.Auras:AddMending(), "came back after being removed")
	UnitClass = function(u) if u == "player" then return "Mage", "MAGE", 8 end return realClass(u) end
	ns.db.auras.mendingAdded = nil
	check(not ns.Auras:AddMending(), "a mage got it")
	UnitClass = realClass
	-- the buff row leaves it to the icon
	wipe(ns.db.auras.indicators)
	ns.Auras:AddIndicator("Prayer of Mending", { 401859, 41637 }, { point = "TOPRIGHT", size = 20, style = "icon" }, true)
	ns.Auras:Refresh()
	MOCK.UpdateAllHeaders()
	MOCK.RunTimers()
	local b
	for _, btn in ipairs(ns.Buttons.all) do if btn.unit == "party1" then b = btn end end
	local bn
	for _, c in ipairs(b.auraContainers) do if c.__groups.buffs then bn = c.__groups.buffs end end
	check(bn and bn.opts.candidateFilters.excludeSpellIDs and bn.opts.candidateFilters.excludeSpellIDs[41637], "buff row shows it too")
	wipe(ns.db.auras.indicators)
	ns.Auras:Refresh()
end)

step("class presets add only known spells", function()
	local realClass = UnitClass
	UnitClass = function(u) if u == "player" then return "Druid", "DRUID", 11 end return realClass(u) end
	wipe(ns.db.auras.indicators)
	local before = 0
	local added, skipped = ns.Auras:AddClassPresets()
	UnitClass = realClass
	check(#added == 1 and added[1] == "Rejuvenation", "expected Rejuvenation only, got " .. table.concat(added, ","))
	check(#skipped >= 1, "expected unknown spells to be skipped")
	local ind = ns.db.auras.indicators[#ns.db.auras.indicators]
	check(#ind.spells >= 2, "expected every Rejuvenation rank")
	check(#ns.db.auras.indicators == before + 1, "wrong indicator count")
	MOCK.RunTimers()
	-- second press adds nothing
	UnitClass = function(u) if u == "player" then return "Druid", "DRUID", 11 end return realClass(u) end
	local again = ns.Auras:AddClassPresets()
	UnitClass = realClass
	check(#again == 0, "presets added twice")
end)

step("class presets skip spots already used", function()
	local realClass = UnitClass
	wipe(ns.db.auras.indicators)
	ns.Auras:AddIndicator("Renew", { 139 }, { point = "TOP", x = -12, y = -2 }, true)
	UnitClass = function(u) if u == "player" then return "Paladin", "PALADIN", 2 end return realClass(u) end
	local added = ns.Auras:AddClassPresets()
	UnitClass = realClass
	check(#added == 1 and added[1] == "Forbearance", "expected Forbearance, got " .. table.concat(added, ","))
	local ind = ns.db.auras.indicators[2]
	check(not (ind.point == "TOP" and ind.x == -12), "new preset placed on top of an existing indicator")
	wipe(ns.db.auras.indicators)
	ns.Auras:Refresh()
	MOCK.RunTimers()
end)

step("low health warning", function()
	MOCK.SetGroup(5, false)
	MOCK.Fire("GROUP_ROSTER_UPDATE")
	MOCK.UpdateAllHeaders()
	MOCK.RunTimers()
	local btn
	for _, b in ipairs(ns.Buttons.all) do if b.unit == "party1" then btn = b break end end
	check(btn, "no party1 button")
	ns.db.appearance.lowHealth = true
	ns.Buttons:UpdateAll(btn)
	check(btn.visual.low:IsShown(), "low health layer should show")
	ns.db.appearance.lowHealth = false
	ns.Buttons:UpdateAll(btn)
	check(not btn.visual.low:IsShown(), "low health layer should hide when off")
	ns.db.appearance.lowHealth = true
	MOCK.units.party1.dead = true
	ns.Buttons:UpdateAll(btn)
	check(not btn.visual.low:IsShown(), "no low health warning on the dead")
	MOCK.units.party1.dead = false
	ns.Buttons:UpdateAll(btn)
	check(ns.Secret.LowHealthCurve(0.3, 0.7) == ns.Secret.LowHealthCurve(0.3, 0.7), "curve should be cached")
end)

step("a health event reads each state once and still shows death and coming back", function()
	local B = ns.Buttons
	local btn
	local shown = 0
	for b in pairs(B.byUnit.party1 or {}) do if b.unit == "party1" then btn = btn or b; shown = shown + 1 end end
	check(btn and shown >= 1, "no party1 button")
	local colour = ns.db.appearance.healthColor
	ns.db.appearance.healthColor = "class" -- (by health % the colour is worked out again at every change)
	B:UpdateAll(btn)
	local calls = {}
	local real = {}
	for _, name in ipairs({ "UnitIsConnected", "UnitIsDeadOrGhost", "UnitHealthMax", "UnitHealth" }) do
		real[name] = _G[name]
		calls[name] = 0
		_G[name] = function(...) calls[name] = calls[name] + 1; return real[name](...) end
	end
	MOCK.Fire("UNIT_HEALTH", "party1")
	for name, fn in pairs(real) do _G[name] = fn end
	ns.db.appearance.healthColor = colour
	for name, n in pairs(calls) do
		check(n == shown, name .. " was asked " .. n .. " times for " .. shown .. " frame(s)")
	end
	-- an event for a unit no frame shows costs no reads at all
	local asked = 0
	local conn = UnitIsConnected
	UnitIsConnected = function(...) asked = asked + 1; return conn(...) end
	MOCK.Fire("UNIT_HEALTH", "nameplate3")
	UnitIsConnected = conn
	check(asked == 0, "a unit without a frame was read")
	-- death arrives with a health event: the bar empties, the word shows, the health text goes
	MOCK.units.party1.dead = true
	MOCK.Fire("UNIT_HEALTH", "party1")
	local v = btn.visual
	check(v.status:IsShown() and v.status:GetText() == (DEAD or "Dead"), "dead: no status word")
	check(v.health:GetValue() == 0 and not v.healthText:IsShown() and not v.healBar:IsShown(), "dead: bar or texts left")
	MOCK.units.party1.dead = false
	MOCK.Fire("UNIT_HEALTH", "party1")
	check(not v.status:IsShown() and v.healBar:IsShown() == (ns.db.appearance.healPrediction and true or false), "alive again: still shown as dead")
	-- the parts on their own still answer for themselves
	ns.db.appearance.statusText = "none"
	B:UpdateHealthText(btn)
	check(not v.healthText:IsShown(), "health text with the setting off")
	ns.db.appearance.statusText = "deficit"
	B:UpdateHealthText(btn)
	check(v.healthText:IsShown(), "health text didn't come back")
	-- the low health curve is found again without building its key
	local S = ns.Secret
	local a = S.LowHealthCurve(0.3, 0.7)
	local b = S.LowHealthCurve(0.5, 0.7)
	check(a ~= b and S.LowHealthCurve(0.3, 0.7) == a and S.LowHealthCurve(0.5, 0.7) == b, "low health curves mixed up")
end)

step("tank guess: a scan reuses its tables and gives the same answer", function()
	local R = ns.Roles
	local list = {}
	check(R:Roster(list) == list and #list == 5 and list[1] == "player", "roster into a given table")
	check(R:Roster() ~= list and #R:Roster() == 5, "roster without a table")
	MOCK.SetGroup(3, false)
	check(#R:Roster(list) == 3 and list[4] == nil, "a smaller group left old names behind")
	MOCK.SetGroup(5, false)
	R:Update()
	local before = R.tanks
	R:Update()
	R:Update()
	check(R.tanks == before, "the same tanks made a new answer")
end)

step("countdown numbers build", function()
	ns.db.auras.countdown = true
	ns.Auras:Refresh()
	MOCK.RunTimers()
	check(ns.Auras.lastError == nil, "aura build failed: " .. tostring(ns.Auras.lastError))
	ns.db.auras.countdown = false
	ns.Auras:Refresh()
	MOCK.RunTimers()
end)

step("options: dependents grey out at once, confirm buttons ask first", function()
	local W = ns.Widgets
	local holder = CreateFrame("Frame")
	local s = W.Stack(holder, 400)
	local parentOn = true
	local parent = W.Toggle(s, { label = "Parent", get = function() return parentOn end, set = function(v) parentOn = v end })
	local child = W.Toggle(s, { label = "Child", get = function() return false end, set = function() end,
		disabled = function() return not parentOn end })
	local color = W.Color(s, { label = "Color", get = function() return { 1, 1, 1, 1 } end, set = function() end,
		disabled = function() return not parentOn end })
	check(child:GetAlpha() == 1, "child should start enabled")
	parent:GetScript("OnClick")(parent)
	check(not parentOn, "parent toggle didn't change")
	check(child:GetAlpha() < 1 and color:GetAlpha() < 1, "dependents should grey out when the parent is turned off")
	local done = 0
	local b = W.ConfirmButton(holder, "Delete", function() done = done + 1 end)
	b:GetScript("OnClick")(b)
	check(done == 0, "confirm button acted on the first click")
	b:GetScript("OnClick")(b)
	check(done == 1, "confirm button didn't act on the second click")
end)

step("settings upgrade from schema 1", function()
	local sv = { schema = 1, profiles = { Default = {} }, chars = { ["A-B"] = { profile = "Default", bindings = {} } } }
	ns.Database:Migrate(sv)
	check(sv.schema == ns.Database.SCHEMA, "schema not bumped")
	check(type(sv.chars["A-B"].hover) == "table", "hover list not created")
	-- a thin mana bar saved before 0.10.9 takes the new height; a hidden (0) or thick one stays
	local thin = { schema = 5, profiles = { A = { appearance = { powerHeight = 1 } }, B = { appearance = { powerHeight = 0 } },
		C = { appearance = { powerHeight = 9 } } }, chars = {} }
	ns.Database:Migrate(thin)
	check(thin.profiles.A.appearance.powerHeight == nil, "thin bar kept")
	check(thin.profiles.B.appearance.powerHeight == 0 and thin.profiles.C.appearance.powerHeight == 9, "chosen heights changed")
end)

step("character key on client build 71037: GetRealmName \"\", GetRealmID 0, no realm from UnitFullName", function()
	local DB = ns.Database
	local realFull, realName, realID = UnitFullName, GetRealmName, GetRealmID
	check(DB:CharKey({}):match("%-MockRealm$"), "the usual key changed: " .. DB:CharKey({}))
	-- WoW Forever: the second value is the surname; the key stays what it always was
	UnitFullName = function() return "Mira", "Teststone" end
	check(DB:CharKey({}) == "Mira-Teststone", "surname key changed")
	-- nothing from UnitFullName and an empty realm name: the realm ID from the GUID, never "Mira-"
	UnitFullName = function() return "Mira", nil end
	GetRealmName = function() return "" end
	GetRealmID = function() return 0 end
	local sv = { chars = {} }
	local key = DB:CharKey(sv)
	check(key == "Mira-realm:1", "ID-only key expected, got " .. key)
	sv.realmNames = { [1] = "Mock Realm" }
	check(DB:CharKey(sv) == "Mira-MockRealm", "saved name for the ID not used")
	-- a character saved as "Mira-" is adopted when it is the only Mira; left (and reported) when another Mira exists
	sv = { chars = { ["Mira-"] = { profile = "Raid" } } }
	key = DB:CharKey(sv)
	check(DB:AdoptNameless(sv, key, "Mira") == nil and sv.chars[key].profile == "Raid" and not sv.chars["Mira-"], "not adopted")
	sv = { chars = { ["Mira-"] = { profile = "Raid" }, ["Mira-OtherRealm"] = { profile = "Default" } } }
	check(DB:AdoptNameless(sv, DB:CharKey(sv), "Mira") == "Mira-" and sv.chars["Mira-"], "an ambiguous one was moved")
	UnitFullName, GetRealmName, GetRealmID = realFull, realName, realID
end)

step("options window: every page builds", function()
	ns.Options:Open()
	for _, id in ipairs({ "general", "layout", "appearance", "auras", "aurafilters", "clickcast", "hovercast", "profiles" }) do
		ns.Options:ShowPage(id)
	end
	ns.Options:RebuildAll()
	ns.Options:ShowPage("auras")
	ns.Options:Toggle()
end)

step("options window: a family window that drags from its title bar; every page opens, with its line icon", function()
	local app = ns.app
	ns.Options:Open("general")
	local f = KhaliaOptionsWindow
	check(f == app.window and f:IsShown(), "not the EverlookUI app window")
	local bar = f.titleBar
	check(bar and bar.title:GetText() == "Khalia Raid Frames", "no title bar with the name")
	-- moving is the family's own (EverlookUI 30): the window follows the mouse, never the game's mover
	local EUI = LibStub("EverlookUI-1")
	rawset(f, "StartMoving", function() error("the game's mover must not be used") end)
	bar:GetScript("OnDragStart")(bar)
	check(EUI.IsMoving(f) == "move", "dragging the title bar doesn't move the window")
	bar:GetScript("OnDragStop")(bar)
	check(not EUI.IsMoving(), "letting go of the title bar doesn't end the move")
	f:GetScript("OnDragStart")(f) -- an empty area of the window
	check(EUI.IsMoving(f) == "move", "dragging the window doesn't move it")
	f:GetScript("OnDragStop")(f)
	check(not EUI.IsMoving(), "letting go doesn't end the move")
	rawset(f, "StartMoving", nil)
	check(f:GetWidth() <= 680, "window wider than it needs to be: " .. tostring(f:GetWidth()))
	local want = { general = "gear", layout = "grid", appearance = "palette", auras = "sparkle", aurafilters = "funnel",
		clickcast = "mouse", hovercast = "cursor", profiles = "user" }
	for _, id in ipairs({ "general", "layout", "appearance", "auras", "aurafilters", "clickcast", "hovercast", "profiles" }) do
		ns.Options:ShowPage(id)
		local s = app.sections[id]
		check(app.current == id and s.scroll and s.scroll:IsShown(), "page didn't open: " .. id)
		check(s.icon == want[id], "page icon: " .. id .. " = " .. tostring(s.icon))
		local b = f.navButtons[id]
		check(b and b.icon:IsShown() and b.bg:IsShown(), "sidebar row not lit or without its icon: " .. id)
		for other, ob in pairs(f.navButtons) do
			if other ~= id then check(not ob.bg:IsShown(), "two pages lit: " .. id .. ", " .. other) end
		end
	end
	-- the tools: Preview and Unlock follow the state; AI help and Report a bug are quiet links
	local labels = {}
	for _, b in ipairs(f.footer) do labels[#labels + 1] = b:GetText() end
	check(table.concat(labels, ",") == "Preview frames,Unlock to move,Report a bug", "tools: " .. table.concat(labels, ","))
	ns.TestMode:Start(5)
	check(f.footer[1]:GetText() == "Stop preview", "preview link doesn't follow the preview")
	ns.TestMode:Stop()
	check(f.footer[1]:GetText() == "Preview frames", "preview link didn't come back")
	ns.Options:Toggle()
	check(not f:IsShown(), "toggle didn't close it")
end)

step("options search: finds controls on every page, live, and puts them back", function()
	local O = ns.Options
	O:Open("general")
	local f = KhaliaOptionsWindow
	check(f.searchBox and f.results, "no search box")
	-- word starts on another page, with its path
	local results = O:Search("opacity out")
	check(#results >= 1 and results[1].entry.info.label == "Opacity when out of range", "range opacity not found first")
	check(results[1].entry.path:find("^General"), "path: " .. results[1].entry.path)
	local slider = results[1].entry.frame
	check(slider:GetParent() == f.results.child, "control not listed in the results")
	check(#O:Search("FRAMES show khalia") >= 1, "multi-word search")
	local seen = {}
	for _, e in ipairs(O:SearchEntries()) do seen[e.sectionId] = true end
	check(seen.general and seen.appearance and seen.layout, "pages not indexed")
	-- a toggle in the results works
	results = O:Search("fade players out of range")
	local toggle = results[1].entry.frame
	local before = ns.db.general.rangeFade
	toggle:GetScript("OnClick")(toggle)
	check(ns.db.general.rangeFade ~= before, "toggle in the results didn't change the setting")
	toggle:GetScript("OnClick")(toggle)
	-- nothing found, then clearing restores the page
	O:Search("zzqqxx")
	check(f.results.empty:IsShown(), "no 'nothing matches' text")
	O:Search("")
	check(slider:GetParent() ~= f.results.child and not slider.stackEntry.borrowed, "control not given back")
	-- Ctrl+F focuses; Escape clears, then closes
	MOCK.mods.ctrl = true
	local focused
	rawset(f.searchBox, "SetFocus", function() focused = true end)
	f:GetScript("OnKeyDown")(f, "F")
	MOCK.mods.ctrl = false
	rawset(f.searchBox, "SetFocus", nil)
	check(focused, "Ctrl+F didn't focus the box")
	f.searchBox:SetText("tank")
	O:Search("tank")
	f:GetScript("OnKeyDown")(f, "ESCAPE")
	check(f:IsShown() and f.searchBox:GetText() == "", "Escape should clear the search first")
	-- the path jumps to the page
	O:Search("opacity out")
	local row = f.results.paths[1]
	row:GetScript("OnClick")(row)
	check(not f.results:IsShown() and slider.eluiFlash and slider.eluiFlash:IsShown(), "jump didn't open the page and light it up")
	f:GetScript("OnKeyDown")(f, "ESCAPE")
	check(not f:IsShown(), "second Escape should close")
	-- a page rebuilt during a search stays searchable
	O:Open("general")
	O:Search("opacity out")
	O:RebuildPage("general")
	check(#O:Search("opacity out") >= 1, "rebuilt page lost from the search")
	O:Search("")
	O:Toggle()
end)

step("settings: the wheel scrolls the page, text areas only while typing, sliders never", function()
	ns.Options:Open()
	ns.Options:ShowPage("profiles")
	local function patch(sf)
		sf.SetVerticalScroll = function(self, v) self.__vs = v end
		sf.GetVerticalScroll = function(self) return self.__vs or 0 end
	end
	local page
	for _, c in ipairs(KhaliaOptionsWindow.content.__children) do
		if c.__kind == "ScrollFrame" and c:IsShown() then page = c end
	end
	check(page and page.track, "no page scroll with a bar")
	local inner
	for _, w in ipairs(MOCK.widgets) do
		if w.__kind == "ScrollFrame" and w ~= page then
			local p = w:GetParent()
			while p and p ~= page do p = p:GetParent() end
			if p then inner = w end
		end
	end
	check(inner, "no text area on the profiles page")
	patch(page); patch(inner)
	local box = inner.__children[1]
	local focus = false
	box.HasFocus = function() return focus end
	page.__h, page.child.__h = 400, 1500
	inner.__h, box.__h = 60, 200
	local wheel = inner:GetScript("OnMouseWheel")
	wheel(inner, -1)
	check(page:GetVerticalScroll() == 40 and inner:GetVerticalScroll() == 0, "wheel over a text area didn't scroll the page")
	focus = true
	wheel(inner, -1)
	check(inner:GetVerticalScroll() == 30 and page:GetVerticalScroll() == 40, "wheel while typing didn't scroll the text")
	inner.__vs = 140
	wheel(inner, -1)
	check(page:GetVerticalScroll() == 80, "text at its end didn't pass the wheel to the page")
	for _, w in ipairs(MOCK.widgets) do
		if w.__kind == "Slider" then check(not w.__scripts.OnMouseWheel, "a slider takes the mouse wheel") end
	end
	ns.Options:Toggle()
end)

step("preview mode all sizes", function()
	for _, n in ipairs({ 5, 10, 20, 25, 40 }) do
		ns.TestMode:Start(n)
		for _, mode in ipairs({ "class", "custom", "gradient" }) do
			ns.db.appearance.healthColor = mode
			ns.TestMode:Relayout()
		end
	end
	ns.TestMode:Stop()
end)

step("mover toggle", function()
	ns.Mover:Toggle()
	ns.Mover:Toggle()
end)

step("profiles: create, switch, export, import, delete", function()
	check(ns.Profiles:Create("Healer"), "create failed")
	ns.Profiles:Switch("Healer")
	check(ns.Database:ActiveName() == "Healer", "switch failed")
	ns.db.layouts.raid.width = 101
	local str = assert(ns.Profiles:Export())
	check(str:sub(1, 5) == "LAT1:", "bad export prefix")
	local ok, err = ns.Profiles:Import(str, "Imported")
	check(ok, "import failed: " .. tostring(err))
	check(ns.Database:ActiveName() == "Imported" and ns.db.layouts.raid.width == 101, "import switches to it")
	-- with click-casting, unnamed: gets a free name; same class takes the bindings
	ns.char.bindings[1].action = "menu"
	local withCast = assert(ns.Profiles:Export(nil, true))
	ns.char.bindings[1].action = "target"
	local ok2, name2, note = ns.Profiles:Import(withCast, nil, true)
	check(ok2 and name2 == "Imported 2", "free name: " .. tostring(name2))
	check(ns.char.bindings[1].action == "menu", "click-casting taken: " .. tostring(note))
	ns.char.bindings[1].action = "target"
	ns.Profiles:Switch("Default")
	check(ns.db.layouts.raid.width ~= 101, "profiles share data")
	check(ns.Profiles:Delete("Healer"), "delete failed")
end)

step("slash commands", function()
	SlashCmdList.KHALIARAIDFRAMES("")
	SlashCmdList.KHALIARAIDFRAMES("probe")
	SlashCmdList.KHALIARAIDFRAMES("status")
	SlashCmdList.KHALIARAIDFRAMES("preview 10")
	SlashCmdList.KHALIARAIDFRAMES("preview")
	SlashCmdList.KHALIARAIDFRAMES("hide 1243")
	assert(ns.Auras:ListMode(1243) == "hide", "slash hide")
	SlashCmdList.KHALIARAIDFRAMES("unlist 1243")
	assert(ns.Auras:ListMode(1243) == nil, "slash unlist")
	SlashCmdList.KHALIARAIDFRAMES("show nosuchspell")
	SlashCmdList.KHALIARAIDFRAMES("help")
end)

step("chat commands follow the shared EverlookDB pattern", function()
	check(SLASH_KHALIARAIDFRAMES1 == "/khalia" and SLASH_KHALIARAIDFRAMES2 == "/krf", "slash words")
	-- the words from before the rename stay for old macros (no other addon called Lattice is installed here)
	check(SLASH_KHALIARAIDFRAMES3 == "/lattice" and SLASH_KHALIARAIDFRAMES4 == "/lat" and SLASH_KHALIARAIDFRAMES5 == nil, "old slash words")
	check(rawget(_G, "SLASH_LATTICE1") == nil and SlashCmdList.LATTICE == nil and rawget(_G, "LatticeDB") == nil
		and rawget(_G, "Lattice") == nil, "a name that belongs to the other Lattice addon was set")
	local function logText() return table.concat(MOCK.log or {}, "\n") end
	MOCK.log = {}
	SlashCmdList.KHALIARAIDFRAMES("?")
	local help = logText()
	for _, want in ipairs({ "/khalia preview [5||10||20||25||40]", "/khalia tank [name]", "/khalia unlock || lock",
		"/khalia show <spell>", "/khalia search <words>", "/khalia status || version || help", "Also works as /krf" }) do
		check(help:find(want, 1, true), "help lacks " .. want .. ": " .. help)
	end
	MOCK.log = {}
	SlashCmdList.KHALIARAIDFRAMES("tnaks")
	check(logText():find("Did you mean /khalia tanks?", 1, true), "typo: " .. logText())
	MOCK.log = {}
	SlashCmdList.KHALIARAIDFRAMES("version")
	check(logText():find("Khalia", 1, true), "version: " .. logText())
	MOCK.log = {}
	SlashCmdList.KHALIARAIDFRAMES("get")
	check(logText():find("general.enabled|r = on", 1, true), "get lists the window's settings: " .. logText())
	SlashCmdList.KHALIARAIDFRAMES("search Range")
	check(KhaliaOptionsWindow:IsShown() and KhaliaOptionsWindow.searchBox:GetText() == "range", "search: " .. tostring(KhaliaOptionsWindow.searchBox:GetText()))
	ns.Options:StopSearch()
	SlashCmdList.KHALIARAIDFRAMES("")
	check(not KhaliaOptionsWindow:IsShown(), "bare /khalia toggles the window closed")
	SlashCmdList.KHALIARAIDFRAMES("config")
	check(KhaliaOptionsWindow:IsShown(), "/khalia config opens it")
end)

step("feedback link", function()
	SlashCmdList.KHALIARAIDFRAMES("feedback")
	local d = KhaliaFeedbackWindow
	check(d and d:IsShown(), "feedback window not shown")
	check(d.box:GetText() == ns.FEEDBACK_URL, "feedback box doesn't hold the URL")
	d.box:SetText("typed over")
	d.box:GetScript("OnTextChanged")(d.box, true)
	check(d.box:GetText() == ns.FEEDBACK_URL, "feedback URL can be edited away")
	d.box:GetScript("OnEscapePressed")(d.box)
	check(not d:IsShown(), "escape in the box didn't close the window")
	ns.ShowFeedback()
	d:GetScript("OnKeyDown")(d, "ESCAPE")
	check(not d:IsShown(), "escape didn't close the window")
	check(next(MOCK.popups) == nil, "a Blizzard StaticPopup was used")
end)

step("options window closes on Escape without UISpecialFrames", function()
	ns.Options:Open()
	check(KhaliaOptionsWindow:IsShown(), "options window not shown")
	KhaliaOptionsWindow:GetScript("OnKeyDown")(KhaliaOptionsWindow, "A")
	check(KhaliaOptionsWindow:IsShown(), "a normal key closed the window")
	KhaliaOptionsWindow:GetScript("OnKeyDown")(KhaliaOptionsWindow, "ESCAPE")
	check(not KhaliaOptionsWindow:IsShown(), "escape didn't close the window")
end)

step("no taint: Blizzard globals and frames left alone", function()
	local allowed = {
		KhaliaRaidFramesDB = true, SLASH_KHALIARAIDFRAMES1 = true, SLASH_KHALIARAIDFRAMES2 = true,
		SLASH_KHALIARAIDFRAMES3 = true, SLASH_KHALIARAIDFRAMES4 = true,
		KhaliaRaidFrames_OnCompartmentClick = true, KhaliaRaidFrames_OnCompartmentEnter = true, KhaliaRaidFrames_OnCompartmentLeave = true,
	}
	for k in pairs(globalWrites) do
		check(allowed[k], "addon assigned the global " .. tostring(k))
	end
	check(next(UISpecialFrames) == nil, "addon added to UISpecialFrames")
	check(next(StaticPopupDialogs) == nil, "addon added to StaticPopupDialogs")
	check(#blizzardHides == 0, "addon called :Hide() on Blizzard frame " .. tostring(blizzardHides[1]))
	for _, name in ipairs(BLIZZARD_FRAMES) do
		check(not _G[name]:IsVisible(), name .. " still visible with hideBlizzard on")
	end
end)

step("aura icons grow into the frame from any corner", function()
	local A = ns.Auras
	check(A.InwardGrow("TOPLEFT") == "RIGHT", "top-left buffs would grow out of the frame")
	check(A.InwardGrow("BOTTOMLEFT") == "RIGHT", "bottom-left would grow out of the frame")
	check(A.InwardGrow("TOPRIGHT") == "LEFT", "top-right would grow out of the frame")
	check(A.InwardGrow("RIGHT") == "LEFT", "right would grow out of the frame")
	check(A.InwardGrow("CENTER") == "RIGHT", "center should grow right")
end)

step("player tooltip on mouseover, in combat too unless turned off", function()
	local btn
	for _, b in ipairs(ns.Buttons.all) do if b.unit then btn = b; break end end
	check(btn, "no frame with a unit to hover")
	local shown
	rawset(GameTooltip, "SetUnit", function(_, u) shown = u end)
	local enter, leave = btn:GetScript("OnEnter"), btn:GetScript("OnLeave")
	MOCK.combat = true
	enter(btn); leave(btn)
	check(shown == btn.unit, "no tooltip in combat")
	shown = nil
	ns.db.general.tooltipsInCombat = false
	enter(btn); leave(btn)
	check(shown == nil, "tooltip shown in combat with Tooltip in combat too off")
	MOCK.combat = false
	enter(btn); leave(btn)
	check(shown == btn.unit, "no tooltip out of combat")
	ns.db.general.tooltipsInCombat = nil
	rawset(GameTooltip, "SetUnit", nil)
end)

step("Fear Ward is on Always show by default (Hide long buffs would drop it)", function()
	check(ns.Defaults.auras.lists[6346] == "show", "Fear Ward not on the default Always show list")
	local saved = ns.db.auras.lists
	ns.db.auras.lists = { [6346] = "show" }
	local sets = ns.Auras.ListSets(ns.db.auras.lists)
	check(sets.show and sets.show[6346], "Fear Ward not in the show set")
	ns.db.auras.lists = saved
end)

step("lock and unlock: explicit commands, chat line, combat drops a held box", function()
	local M = ns.Mover
	if M:IsUnlocked() then M:SetUnlocked(false, true) end
	local synced = 0
	ns:Listen("MoverChanged", function() synced = synced + 1 end)
	SlashCmdList.KHALIARAIDFRAMES("lock")
	check(not M:IsUnlocked(), "/khalia lock unlocked the frames")
	SlashCmdList.KHALIARAIDFRAMES("unlock")
	check(M:IsUnlocked(), "/khalia unlock didn't unlock")
	SlashCmdList.KHALIARAIDFRAMES("unlock")
	check(M:IsUnlocked(), "/khalia unlock twice locked again")
	check(synced == 1, "window not told about the change (" .. synced .. ")")
	local a = M:GetAnchor("party")
	local stopped = false
	rawset(a, "StopMovingOrSizing", function() stopped = true end)
	a.overlay:GetScript("OnDragStart")(a.overlay)
	check(a.moving, "drag didn't start")
	MOCK.Fire("PLAYER_REGEN_DISABLED")
	check(not M:IsUnlocked() and not a.moving and stopped, "combat didn't lock and drop the held box")
	check(not ns.TestMode:IsActive(), "preview from unlocking still up in combat")
	rawset(a, "StopMovingOrSizing", nil)
	MOCK.Fire("PLAYER_REGEN_ENABLED")
end)

step("preview stops when combat starts (it hides the real frames)", function()
	ns.TestMode:Toggle()
	check(ns.TestMode:IsActive(), "preview didn't start")
	MOCK.Fire("PLAYER_REGEN_DISABLED")
	check(not ns.TestMode:IsActive(), "preview still up in combat")
	MOCK.Fire("PLAYER_REGEN_ENABLED")
end)

step("imported click-casting and hover keys are cleaned", function()
	local b = ns.ClickCast.CleanBindings({
		{ button = 1, mods = "SHIFT", action = "spell", value = "774" },
		{ button = 9, action = "target" }, { button = 2, action = "explode" }, { button = 3, action = "spell" },
		{ button = 4, action = "macro", value = "" }, "junk", { action = "target" },
	})
	check(#b == 1 and b[1].mods == "shift" and b[1].value == 774, "bad bindings kept: " .. #b)
	local h = ns.HoverCast.CleanList({ { key = "shift-1", action = "spell", value = 2061 }, { key = "", action = "spell", value = 1 },
		{ key = "F", action = "nuke" }, 5 })
	check(#h == 1 and h[1].key == "SHIFT-1", "bad hover keys kept: " .. #h)
	check(#ns.ClickCast.CleanBindings(nil) == 0 and #ns.HoverCast.CleanList("x") == 0, "non-tables not handled")
end)

step("blank profile names are refused; chat escapes typed text", function()
	check(not ns.Profiles:Create("   "), "blank profile name accepted")
	check(not ns.Profiles:Rename(ns.Database:ActiveName(), ""), "blank rename accepted")
	check(ns.Escape("a|cffb") == "a||cffb", "| not escaped")
	SlashCmdList.KHALIARAIDFRAMES("hide |cffnothing")
	SlashCmdList.KHALIARAIDFRAMES("show")
end)

step("enemy hover keys list harmful spells, not everything that isn't helpful", function()
	local O = ns.Options
	local harmful = { [3] = true }
	C_SpellBook.IsSpellBookItemHelpful = function(slot) return slot == 1 end
	C_SpellBook.IsSpellBookItemHarmful = function(slot) return harmful[slot] == true end
	local harm = O.SpellbookSpells("harm")
	check(#harm == 1 and harm[1].value == 5185, "harm list: " .. #harm)
	check(#O.SpellbookSpells("help") == 1 and #O.SpellbookSpells("any") == 2, "help/any lists")
	C_SpellBook.IsSpellBookItemHelpful = function() return true end
	C_SpellBook.IsSpellBookItemHarmful = nil
	check(not ns.HoverCast.MacroText({ action = "spell", value = 774, side = "any", fallback = false }):find("@player", 1, true),
		"either side without self falls back to you")
end)

step("AFK: the status and the health text never share the spot", function()
	local btn
	for _, b in ipairs(ns.Buttons.all) do if b.unit and b:IsVisible() then btn = b; break end end
	check(btn, "no frame with a unit")
	ns.db.appearance.statusText = "deficit"
	local afk = true
	UnitIsAFK = function() return afk end
	ns.Buttons:UpdateAll(btn)
	local v = btn.visual
	check(v.status:IsShown() and v.status:GetText() == "AFK", "AFK not shown")
	MOCK.Fire("UNIT_HEALTH", btn.unit)
	check(not v.healthText:IsShown(), "health text drawn over AFK after a health change")
	afk = false
	MOCK.Fire("PLAYER_FLAGS_CHANGED", btn.unit)
	check(not v.status:IsShown() and v.healthText:IsShown(), "health text didn't come back after AFK")
	UnitIsAFK = function() return false end
end)

step("names sit above the aura icons; the leader icon beside the role icon", function()
	local btn = ns.Buttons.all[1]
	local v = btn.visual
	check(v.name:GetParent() == v.text and v.text:GetFrameLevel() >= v.over:GetFrameLevel() + 10,
		"name not above the big dispel icon")
	local anchor
	rawset(v.leader, "SetPoint", function(_, point, rel, relPoint) anchor = { point, rel, relPoint } end)
	ns.Buttons:ApplyLayout(btn)
	check(anchor and anchor[2] == v.role and anchor[1] == "LEFT" and anchor[3] == "RIGHT", "leader not beside the role icon")
	ns.db.appearance.roleIconPoint = "TOPRIGHT"
	ns.Buttons:ApplyLayout(btn)
	check(anchor[1] == "RIGHT" and anchor[3] == "LEFT", "leader should sit left of a top-right role icon")
	ns.db.appearance.roleIconPoint = "TOPLEFT"
	rawset(v.leader, "SetPoint", nil)
	ns.Buttons:ApplyLayout(btn)
end)

step("settings search finds sections made of buttons and lists", function()
	local O = ns.Options
	O:Open()
	for _, q in ipairs({ "export", "import", "preset", "indicator", "filter", "reset position", "copy profile" }) do
		check(#O:Search(q) >= 1, "search found nothing for " .. q)
	end
	O:StopSearch()
	O:Toggle()
end)

step("one failing out-of-combat job doesn't drop the others", function()
	MOCK.combat = true
	local ran = false
	ns:RunOutOfCombat("test-broken", function() error("boom") end)
	ns:RunOutOfCombat("test-after", function() ran = true end)
	MOCK.combat = false
	local before = #MOCK.errors
	MOCK.Fire("PLAYER_REGEN_ENABLED")
	check(ran, "the job after a failing one never ran")
	check(#MOCK.errors == before + 1, "the failure wasn't reported")
	table.remove(MOCK.errors)
end)

step("hover-casting: \"cast on me\" is on for new keys in a fresh profile, off in profiles saved before", function()
	-- this run started with no saved variables: a new install
	check(ns.db.general.hoverCastSelf == true, "fresh profile: expected on, got " .. tostring(ns.db.general.hoverCastSelf))
	check(KhaliaRaidFramesDB.schema == ns.Database.SCHEMA, "a new install should start at the newest schema")
	-- saved before the change (schema 3): every profile without the key gets an explicit off
	local sv = { schema = 3, profiles = {
		Default = {},
		Healer = { general = { rangeFade = false } },
		On = { general = { hoverCastSelf = true } },
		Off = { general = { hoverCastSelf = false } },
	}, chars = {} }
	ns.Database:Migrate(sv)
	check(sv.schema == ns.Database.SCHEMA, "schema not bumped")
	check(sv.profiles.Default.general.hoverCastSelf == false, "existing profile without the key: expected off")
	check(sv.profiles.Healer.general.hoverCastSelf == false and sv.profiles.Healer.general.rangeFade == false, "other settings lost")
	check(sv.profiles.On.general.hoverCastSelf == true, "explicit on changed")
	check(sv.profiles.Off.general.hoverCastSelf == false, "explicit off changed")
	-- the explicit off survives logout's default stripping, and filling defaults keeps it
	local p = sv.profiles.Default
	ns.Util.StripDefaults(p, ns.Defaults)
	check(p.general and p.general.hoverCastSelf == false, "logout stripped the explicit off")
	ns.Util.FillDefaults(p, ns.Defaults)
	check(p.general.hoverCastSelf == false, "defaults overwrote the explicit off")
	-- already migrated: a profile made later (new or reset) gets the new default
	local later = { schema = ns.Database.SCHEMA, profiles = { New = {} }, chars = {} }
	ns.Database:Migrate(later)
	check(later.profiles.New.general == nil, "a migration ran again on new data")
	check(ns.Util.FillDefaults(later.profiles.New, ns.Defaults).general.hoverCastSelf == true, "new profile: expected on")
	-- the settings window: the switch, its search, and a new key's starting value follow it
	local O = ns.Options
	O:Open("hovercast")
	local found
	for _, r in ipairs(O:Search("cast on me")) do
		if r.entry.info.label == "New keys cast on me when nobody else fits" then found = r.entry end
	end
	check(found, "search 'cast on me' doesn't find the setting")
	local selfCast
	for _, r in ipairs(O:Search("self cast")) do
		if r.entry.info.label == "New keys cast on me when nobody else fits" then selfCast = true end
	end
	check(selfCast, "search 'self cast' doesn't find the setting")
	O:StopSearch()
	local draftSwitch, setting
	for _, e in ipairs(O:SearchEntries()) do
		if e.sectionId == "hovercast" and e.info.label == "If there's still nobody, cast on me (friendly spells only)" then draftSwitch = e.frame end
		if e.info.label == "New keys cast on me when nobody else fits" then setting = e.frame end
	end
	check(draftSwitch and setting, "hover-cast page controls missing")
	check(setting.setting.opt.get() == true and draftSwitch.setting.opt.get() == true, "a new key should start with cast on me on")
	setting:GetScript("OnClick")(setting)
	check(ns.db.general.hoverCastSelf == false and draftSwitch.setting.opt.get() == false, "turning the default off didn't reach the new key")
	setting:GetScript("OnClick")(setting)
	check(ns.db.general.hoverCastSelf == true, "back on")
	O:Toggle()
end)

step("AI help: /khalia ai lists the window's settings by page, per layout, and nothing that isn't a setting", function()
	local app = ns.app
	MOCK.log = {}
	check(app:HandleSlash("ai") == "ai", "/khalia ai not handled")
	local f = KhaliaAiHelpWindow
	check(f and f:IsShown(), "AI help window not shown")
	local t = f.box:GetText()
	for _, want in ipairs({
		"Khalia Raid Frames draws party and raid frames",
		"General \194\187 Range:\n- general.rangeFade: Fade players who are out of range. On/off. Now: on. Default: on.",
		"- layouts.party.width: Width (Party). Number 30 to 200, step 1. Now: 116. Default: 116.",
		"- layouts.raid40.width: Width (Large raid). Number 30 to 200, step 1.",
		"- layouts.raid.mode: Raid style (Raid). Choice: groups = One column per raid group; combined = All players in one grid.",
		"- layouts.party.showSolo:",
		"- general.hoverCastSelf: New keys cast on me when nobody else fits. On/off. Now: on. Default: on.",
		"- appearance.backgroundColor: Background colour. Colour: hex rrggbb, or r g b a",
		"- general.hideBlizzard:",
		"- auras.raidbuffs.which:",
		"MORE ABOUT KHALIA RAID FRAMES",
	}) do
		check(t:find(want, 1, true), "AI text lacks: " .. want)
	end
	for _, unwanted in ipairs({ "Layout to edit", "layouts.raid.showSolo", "layouts.party.mode", "If nobody fitting is under the mouse",
		"Preview group size", "Mouse button" }) do
		check(not t:find(unwanted, 1, true), "AI text lists what isn't a setting: " .. unwanted)
	end
	f:Hide()
	-- the settings window's button: plain (the page keeps its one gold button), opens it, closes nothing
	ns.Options:Open("general")
	local b = KhaliaOptionsWindow.aiButton
	check(b, "no AI help button in the settings window")
	check(b.def and b.def.style ~= "accent", "the AI help button is a gold/primary one")
	b:GetScript("OnClick")(b)
	check(f:IsShown() and KhaliaOptionsWindow:IsShown(), "the button didn't open AI help, or closed the settings window")
	f:Hide()
	ns.Options:Toggle()
end)

step("AI help: /khalia apply previews, changes only listed settings with valid values, and waits for combat", function()
	local app, db = ns.app, ns.db
	local text = table.concat({
		"# wider raid frames",
		"/khalia layouts.raid.width 100",
		"layouts.raid.width 5000",
		"layouts.party.orientation sideways",
		"general.rangeAlpha 0.5",
		"appearance.texture flat",
		"appearance.backgroundColor 1 0 0 0.5",
		"appearance.borderColor 3 0 0",
		"layouts.raid.showSolo on",
		"debug on",
		"general.hoverCastSelf off",
		"/run print('hi')",
		"reset",
		"tank Bob",
		"/khalia show 1243",
		"__index on",
		"layouts.__index.width 90",
	}, "\n")
	local rows = app:PlanApply(text)
	local kinds = {}
	for _, r in ipairs(rows) do kinds[#kinds + 1] = r.err and "err" or r.kind end
	check(table.concat(kinds, " ") == "set err err set set set err err err set err err err err err err",
		"rows: " .. table.concat(kinds, " "))
	check(db.layouts.raid.width == 90, "planning changed something")
	check((app:PreviewLine(rows[1])) == "Width (Raid) (layouts.raid.width): 90 -> 100", "preview: " .. (app:PreviewLine(rows[1])))
	MOCK.log = {}
	local changed, skipped = app:ApplyText(text)
	MOCK.RunTimers()
	check(changed == 5 and skipped == 11, ("changed %d, skipped %d"):format(changed, skipped))
	check(db.layouts.raid.width == 100 and db.layouts.party.width == 116, "layout width")
	check(math.abs(db.general.rangeAlpha - 0.5) < 1e-9 and db.appearance.texture == "flat", "values")
	check(db.appearance.backgroundColor[1] == 1 and db.appearance.backgroundColor[4] == 0.5, "colour")
	check(db.general.hoverCastSelf == false, "hover default")
	check(ns.Auras:ListMode(1243) == nil, "the apply window ran a command")
	-- the apply window: /khalia apply opens it with the lines
	check(app:HandleSlash("apply layouts.raid.width 90 ; general.hoverCastSelf on") == "apply", "/khalia apply")
	local w = KhaliaAiApplyWindow
	check(w and w:IsShown() and w.changes == 2, "apply window: " .. tostring(w and w.changes))
	w:Hide()
	-- in combat: nothing changes until it ends, then everything that waited
	MOCK.combat = true
	local c2, _, _, msg, queued = app:ApplyText("layouts.raid.width 90\ngeneral.hoverCastSelf on\nappearance.texture smooth")
	check(c2 == 0 and queued == 3, "in combat: changed " .. c2 .. ", queued " .. tostring(queued))
	check(msg:find("3 apply when combat ends", 1, true), "message: " .. msg)
	check(db.layouts.raid.width == 100 and db.general.hoverCastSelf == false and db.appearance.texture == "flat", "changed in combat")
	MOCK.combat = false
	MOCK.Fire("PLAYER_REGEN_ENABLED")
	MOCK.RunTimers()
	check(db.layouts.raid.width == 90 and db.general.hoverCastSelf == true and db.appearance.texture == "smooth", "not applied after combat")
	-- back to the defaults for the tests after this one
	db.layouts.raid.width, db.general.rangeAlpha, db.appearance.texture = 86, 0.35, "khalia"
	db.appearance.backgroundColor = ns.Util.CopyTable(ns.Defaults.appearance.backgroundColor)
	ns:ApplySettings("all")
	MOCK.RunTimers()
end)

-- 5-second rule: mana spells start it (seen from the cast + the spell's mana cost, never from mana values)
local COSTS = {
	[2050] = { { type = 0, cost = 55 } },        -- Lesser Heal
	[1] = {},                                    -- a free spell
	[5019] = { { type = 0, cost = 0 } },         -- Shoot (wand)
	[75] = { { type = 0, cost = 10 } },          -- Auto Shot (ignored even if the client lists a cost)
	[100] = { { type = 1, cost = 10 } },         -- a rage spell
	[7777] = "secret fields",
	[8888] = "error",
	[9999] = "secret table",
}
local function MockCosts(id)
	local c = COSTS[id]
	if c == "error" then error("bad spell") end
	if c == "secret table" then return MOCK.S({ { type = 0, cost = 50 } }) end
	if c == "secret fields" then return { { type = MOCK.S(0), cost = MOCK.S(50) } } end
	return c
end
local function ButtonFor(unit)
	for btn in pairs(ns.Buttons.byUnit[unit] or {}) do
		if btn.unit == unit then return btn end
	end
end
local function Tick(dt)
	MOCK.time = MOCK.time + dt
	local d = ns.FiveSecond.driver
	if d:IsShown() then d:GetScript("OnUpdate")(d, dt) end
end
local function Cast(unit, id) MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", unit, "Cast-1", id) end

step("5-second rule: mana spells start it; free spells, Shoot, Auto Shot and secret cast info don't (and don't error)", function()
	local FS = ns.FiveSecond
	C_Spell.GetSpellPowerCost = MockCosts
	check(FS.SpellCostsMana(2050) == true, "a mana spell")
	for _, id in ipairs({ 1, 5019, 75, 100, 7777, 8888, 9999, 424242 }) do
		check(FS.SpellCostsMana(id) == false, "not a mana spend: " .. id)
	end
	check(FS.SpellCostsMana(MOCK.S(2050)) == false and FS.SpellCostsMana(nil) == false, "a secret spell ID")
	local C = ns.db.appearance.fiveSecond
	check(C.enabled == true and C.who == "healers" and C.seconds == false, "defaults: on, you and healers, no number")

	MOCK.SetGroup(5, false)
	MOCK.Fire("GROUP_ROSTER_UPDATE")
	MOCK.UpdateAllHeaders()
	MOCK.RunTimers()
	wipe(FS.spent)
	local me = ButtonFor("player")
	check(me, "no frame for the player")
	check(not FS.driver:IsShown(), "the driver runs while nothing counts")
	for _, id in ipairs({ 1, 5019, 75, 100, 7777, 8888, 9999 }) do Cast("player", id) end
	Cast("player", MOCK.S(2050))
	Cast("target", 2050)
	Cast("nameplate1", 2050)
	check(me.fsrPhase == nil and next(FS.spent) == nil and not FS.driver:IsShown(), "something that isn't a mana spend started it")
	Cast("player", 2050)
	check(me.fsrPhase == "count" and FS.driver:IsShown(), "a mana spell didn't start the countdown")
	local f = me.visual.fsr
	check(f and f:IsShown() and f.bar:IsShown() and math.abs(f.bar:GetValue() - 5) < 1e-6, "the bar isn't full at the start")
	check(not f.text:IsShown(), "seconds number shown while it's off")
	-- a member whose GUID is secret: nothing, no error
	local guid = UnitGUID
	UnitGUID = function(u) if u == "party3" then return MOCK.S("x") end return guid(u) end
	MOCK.units.party3.role = "NONE"
	Cast("party3", 2050)
	UnitGUID = guid
	check(ButtonFor("party3").fsrPhase == nil, "a secret GUID started it")
	MOCK.units.party3.role = "DAMAGER"
end)

step("5-second rule: drains over 5 seconds, then shows mana coming back until full", function()
	local FS, C = ns.FiveSecond, ns.db.appearance.fiveSecond
	local me = ButtonFor("player")
	local f = me.visual.fsr
	Tick(2)
	check(me.fsrPhase == "count" and math.abs(f.bar:GetValue() - 3) < 1e-6, "after 2 s: " .. tostring(f.bar:GetValue()))
	C.seconds = true
	ns:ApplySettings("appearance")
	check(f.text:IsShown() and f.text:GetText() == "3", "seconds number: " .. tostring(f.text:GetText()))
	-- a second spend starts it over
	Cast("player", 2050)
	check(math.abs(f.bar:GetValue() - 5) < 1e-6, "a new spend didn't restart the countdown")
	Tick(5.1)
	check(me.fsrPhase == "regen" and f.regen:IsShown() and not f.bar:IsShown() and not f.text:IsShown(), "after 5 s: expected mana coming back")
	check(not FS.driver:IsShown() and next(FS.active) == nil, "the driver keeps running after the countdown")
	-- mana is secret (combat, instances): keep showing; with the client's percent curve, the glow's alpha comes from it
	UnitPowerPercent = function() return MOCK.S(1) end
	MOCK.Fire("UNIT_POWER_UPDATE", "player", "MANA")
	check(me.fsrPhase == "regen" and f:IsShown(), "secret mana hid the glow")
	UnitPowerPercent = nil
	MOCK.Fire("UNIT_POWER_UPDATE", "player", "MANA")
	check(me.fsrPhase == "regen" and f:GetAlpha() == 1, "without the curve the glow stays on")
	-- readable and not full: still on; full: off, and the spend is forgotten
	MOCK.secretsOn = false
	MOCK.units.player.power = 60
	MOCK.Fire("UNIT_POWER_UPDATE", "player", "MANA")
	check(me.fsrPhase == "regen", "not full yet")
	MOCK.units.player.power = 100
	MOCK.Fire("UNIT_POWER_UPDATE", "player", "MANA")
	check(me.fsrPhase == nil and not f:IsShown() and next(FS.spent) == nil, "full mana didn't hide it")
	MOCK.secretsOn = true
	MOCK.units.player.power = 50
	-- in combat, unreadable: shown until combat ends
	Cast("player", 2050)
	Tick(6)
	check(me.fsrPhase == "regen", "expected mana coming back")
	MOCK.secretsOn = false
	MOCK.units.player.power = 100
	MOCK.Fire("PLAYER_REGEN_ENABLED")
	check(me.fsrPhase == nil, "full mana after combat didn't hide it")
	MOCK.secretsOn = true
	MOCK.units.player.power = 50
	-- dying ends it
	Cast("player", 2050)
	MOCK.units.player.dead = true
	FS:Update(me)
	check(me.fsrPhase == nil and next(FS.spent) == nil, "a dead player still counts")
	MOCK.units.player.dead = false
	C.seconds = false
	ns:ApplySettings("appearance")
	FS:Tick()
	check(not FS.driver:IsShown(), "driver left running")
end)

step("5-second rule: between full checks only the strip moves; death and the end of the count are still seen", function()
	local FS, C = ns.FiveSecond, ns.db.appearance.fiveSecond
	local me = ButtonFor("player")
	wipe(FS.spent)
	Cast("player", 2050)
	local f = me.visual.fsr
	check(me.fsrPhase == "count", "no countdown")
	local reads = 0
	local exists = UnitExists
	UnitExists = function(...) reads = reads + 1; return exists(...) end
	for _ = 1, 9 do Tick(0.04) end
	UnitExists = exists
	check(reads <= 1, "the unit was read " .. reads .. " times in 9 ticks")
	check(math.abs(f.bar:GetValue() - (5 - 9 * 0.04)) < 1e-6, "strip after 9 ticks: " .. tostring(f.bar:GetValue()))
	C.seconds = true
	ns:ApplySettings("appearance")
	Tick(1)
	check(f.text:IsShown() and f.text:GetText() == "4", "seconds number: " .. tostring(f.text:GetText()))
	C.seconds = false
	ns:ApplySettings("appearance")
	-- dying is seen at the next full check, within half a second
	MOCK.units.player.dead = true
	for _ = 1, 12 do Tick(0.04) end
	check(me.fsrPhase == nil and not f:IsShown(), "a dead player still counts after 0.5 s")
	MOCK.units.player.dead = false
	-- the end of the count is seen on the tick it happens
	Cast("player", 2050)
	Tick(4.99)
	check(me.fsrPhase == "count", "ended early")
	Tick(0.04)
	check(me.fsrPhase == "regen", "the count ended but the strip stayed")
	wipe(FS.spent)
	FS:UpdateAll()
	FS:Tick()
end)

step("5-second rule: who it shows for, settings, chat and search", function()
	local FS, C = ns.FiveSecond, ns.db.appearance.fiveSecond
	wipe(FS.spent)
	-- party1 warrior tank (rage), party2 mage, party3 druid (no role), party4 rogue (energy)
	MOCK.units.party1.ptype = "RAGE"
	MOCK.units.party4.ptype = "ENERGY"
	MOCK.units.party3.role = "NONE"
	local function phases()
		local out = {}
		for _, u in ipairs({ "party1", "party2", "party3", "party4" }) do
			wipe(FS.spent)
			Cast(u, 2050)
			out[#out + 1] = ButtonFor(u).fsrPhase or "-"
		end
		wipe(FS.spent)
		FS:UpdateAll()
		return table.concat(out, " ")
	end
	local p = phases()
	check(p == "- - count -", "healers (druid with no role): " .. p)
	C.who = "all"
	p = phases()
	check(p == "- count count -", "everyone with mana: " .. p)
	C.who = "me"
	p = phases()
	check(p == "- - - -", "only me: " .. p)
	Cast("player", 2050)
	check(ButtonFor("player").fsrPhase == "count", "only me: my frame")
	C.enabled = false
	ns:ApplySettings("appearance")
	check(ButtonFor("player").fsrPhase == nil and not ButtonFor("player").visual.fsr:IsShown(), "turning it off didn't hide it")
	Cast("player", 2050)
	check(ButtonFor("player").fsrPhase == nil, "off, but a cast started it")
	C.enabled, C.who = true, "healers"
	-- a druid healer shifting out of mana form: hidden
	MOCK.units.party3.role = "HEALER"
	Cast("party3", 2050)
	check(ButtonFor("party3").fsrPhase == "count", "healer role")
	MOCK.units.party3.ptype = "ENERGY"
	MOCK.Fire("UNIT_DISPLAYPOWER", "party3")
	check(ButtonFor("party3").fsrPhase == nil, "cat form still shows it")
	MOCK.units.party3.ptype, MOCK.units.party3.role = nil, "DAMAGER"
	MOCK.units.party1.ptype, MOCK.units.party4.ptype = nil, nil
	wipe(FS.spent)
	FS:UpdateAll()
	FS:Tick()

	-- chat: the shared settings syntax
	local app = ns.app
	app:HandleSlash("appearance.fiveSecond.who all")
	check(C.who == "all", "chat didn't set who: " .. tostring(C.who))
	app:HandleSlash("appearance.fiveSecond.seconds on")
	check(C.seconds == true, "chat didn't turn the number on")
	app:HandleSlash("appearance.fiveSecond.who healers")
	app:HandleSlash("appearance.fiveSecond.seconds off")
	MOCK.RunTimers()
	check(C.who == "healers" and C.seconds == false, "chat: back to defaults")
	-- the typed command goes through lower case: keys still match
	SlashCmdList.KHALIARAIDFRAMES("appearance.fiveSecond.who all")
	check(C.who == "all", "typed (lower-cased) setting key didn't match")
	SlashCmdList.KHALIARAIDFRAMES("5sr off")
	check(C.enabled == false, "/khalia 5sr off")
	SlashCmdList.KHALIARAIDFRAMES("5sr")
	check(C.enabled == true, "/khalia 5sr flips it")
	SlashCmdList.KHALIARAIDFRAMES("5sr healers")
	check(C.enabled and C.who == "healers", "/khalia 5sr healers")
	MOCK.log = {}
	SlashCmdList.KHALIARAIDFRAMES("5sr sometimes")
	check(C.who == "healers" and table.concat(MOCK.log, " "):find("Example", 1, true), "a wrong word: no example given")
	MOCK.log = {}
	ns.app:HandleSlash("help")
	check(table.concat(MOCK.log, " "):find("5sr", 1, true), "help doesn't list 5sr")
	ns.app:HandleSlash("ai")
	local ai = KhaliaAiHelpWindow.box:GetText()
	check(ai:find("- appearance.fiveSecond.who: Show it for. Choice: me = Only me; healers = Me and healers; all = Everyone who uses mana", 1, true)
		and ai:find("- appearance.fiveSecond.countColor:", 1, true), "AI help lacks the 5-second rule settings")
	KhaliaAiHelpWindow:Hide()

	-- the settings window: found by its names
	local O = ns.Options
	O:Open("appearance")
	for _, q in ipairs({ "5sr", "five second rule", "mana regen", "spirit", "countdown color" }) do
		check(#O:Search(q) >= 1, "search found nothing for " .. q)
	end
	local labels = {}
	for _, r in ipairs(O:Search("5sr")) do labels[r.entry.info.label] = true end
	for _, l in ipairs({ "Show the 5-second rule", "Show it for", "Seconds left as a number", "Countdown colour", "Mana coming back colour" }) do
		check(labels[l], "search '5sr' misses " .. l)
	end
	O:StopSearch()
	O:Toggle()
end)

step("Unlock frames in a raid shows the raid box, even after a party preview", function()
	ns.TestMode:Start(5); ns.TestMode:Stop()
	MOCK.SetGroup(10, true)
	MOCK.Fire("GROUP_ROSTER_UPDATE")
	ns.Mover:SetUnlocked(true, true)
	check(ns.TestMode.size > 5, "unlock in a raid previews a party")
	check(KhaliaAnchor_raid.overlay:IsShown() and not KhaliaAnchor_party.overlay:IsShown(), "raid box hidden in a raid")
	ns.Mover:SetUnlocked(false, true)
	MOCK.SetGroup(5, false)
	MOCK.Fire("GROUP_ROSTER_UPDATE")
	ns.Mover:SetUnlocked(true, true)
	check(ns.TestMode.size == 5 and KhaliaAnchor_party.overlay:IsShown(), "party box hidden in a party")
	ns.Mover:SetUnlocked(false, true)
end)

step("5-second rule: raid frames match by player, the preview shows samples", function()
	local FS = ns.FiveSecond
	MOCK.SetGroup(10, true)
	MOCK.Fire("GROUP_ROSTER_UPDATE")
	MOCK.UpdateAllHeaders()
	MOCK.RunTimers()
	wipe(FS.spent)
	-- the game names you "player" in the event; your raid frame is "raid1"
	Cast("player", 2050)
	check(ButtonFor("raid1").fsrPhase == "count", "your raid frame didn't start")
	Tick(5.1)
	check(ButtonFor("raid1").fsrPhase == "regen" and not FS.driver:IsShown(), "raid: expected mana coming back")
	wipe(FS.spent)
	FS:UpdateAll()
	ns.TestMode:Start(5)
	local shown = 0
	for _, w in ipairs(MOCK.widgets) do
		if rawget(w, "fake") and rawget(w, "visual") and w.visual.fsr and w.visual.fsr:IsVisible() then shown = shown + 1 end
	end
	check(shown >= 1, "the preview shows no sample")
	check(not FS.driver:IsShown(), "preview samples run the driver")
	ns.TestMode:Stop()
end)

local function Later(dt)
	MOCK.time = MOCK.time + dt
	MOCK.RunTimers()
end
-- the client ends a fade-out by itself; the mock needs a nudge
local function Settle()
	local f = ns.FiveSecondWidget.frame
	if f.fadeOut:IsPlaying() then
		f.fadeOut:Stop()
		f.fadeOut:GetScript("OnFinished")(f.fadeOut)
	end
end
local function Fight(on)
	MOCK.combat = on
	MOCK.Fire(on and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED")
end

step("5Sr bar: defaults, built at login, label, never takes the mouse, no numbers anywhere", function()
	local FW, W = ns.FiveSecondWidget, ns.db.appearance.fiveSecond.widget
	check(W.enabled == true and W.combatOnly == true and W.width == 120 and W.height == 10 and W.mp5 == true,
		"defaults: on, only in combat, 120 x 10, mp5 text")
	for _, k in ipairs(FW.GONE) do check(W[k] == nil, "old ring setting kept: " .. k) end
	local f = FW.frame
	check(f and _G.KhaliaFiveSecondBar == f, "the bar wasn't built")
	check(FW.anchor:GetWidth() == 120 and FW.anchor:GetHeight() == 10, "size")
	-- one "5Sr", beside the bar: the move box adds none of its own (it showed twice while moving)
	check(f.label:GetText() == "5Sr" and (FW.anchor.label:GetText() or "") == "" and not FW.anchor.label:IsShown(), "label: " .. tostring(f.label:GetText()))
	check(not f:IsMouseEnabled() and not FW.anchor.overlay:IsShown(), "takes the mouse while locked")
	-- no Cooldown frame (nothing can draw countdown numbers) and no text but the label and mp5
	local function walk(w, fn)
		fn(w)
		for _, c in ipairs(rawget(w, "__children") or {}) do walk(c, fn) end
	end
	walk(f, function(w)
		check(w.__kind ~= "Cooldown", "a Cooldown frame in the bar")
		if w.__kind == "FontString" then check(w == f.label or w == f.mp5, "an extra text on the bar") end
	end)
	-- a /reload mid-fight: placed at once (it isn't secure), not after combat
	local placed = false
	rawset(FW.anchor, "SetPoint", function() placed = true end)
	MOCK.combat = true
	ns.Mover:RestorePosition(FW.anchor)
	MOCK.combat = false
	rawset(FW.anchor, "SetPoint", nil)
	check(placed, "the bar waits for combat to end to be placed")
end)

step("5Sr bar (not only in combat): counts up, bright with mp5, hidden at full", function()
	local FW, W, FS = ns.FiveSecondWidget, ns.db.appearance.fiveSecond.widget, ns.FiveSecond
	local f = FW.frame
	wipe(FS.spent)
	FW.spentAt = nil
	W.combatOnly = false
	MOCK.secretsOn = false
	GetManaRegen = function() return 8.4, 1.2 end
	MOCK.units.player.power = 100
	MOCK.Fire("UNIT_POWER_UPDATE", "player", "MANA")
	Settle()
	check(FW.state == nil and not f:IsShown(), "full mana out of combat: shown, got " .. tostring(FW.state))
	-- a spend: counts up from empty over 5 s, muted, no text
	Cast("player", 2050)
	check(FW.state == "count" and f:IsShown() and f.bar:GetValue() == 0 and FS.driver:IsShown(), "a spend didn't start counting")
	check(not f.mp5:IsShown() and not f.glow:IsShown(), "text or glow while counting")
	Tick(2)
	check(math.abs(f.bar:GetValue() - 2) < 1e-6, "after 2 s: " .. tostring(f.bar:GetValue()))
	Cast("player", 2050)
	check(FW.state == "count" and f.bar:GetValue() == 0, "a new spend didn't restart it")
	-- the 5 s are over, mana not full: bright, mp5 beside it, the driver stops
	MOCK.units.player.power = 60
	Tick(5.05)
	check(FW.state == "bright" and f.bar:GetValue() == 5 and f.glow:IsShown() and f.glow.breathe:IsPlaying(), "not bright after 5 s: " .. tostring(FW.state))
	check(f.mp5:IsShown() and f.mp5:GetText() == "mp5: 42", "mp5 text: " .. tostring(f.mp5:GetText()))
	check(not FS.driver:IsShown(), "the driver keeps running")
	W.mp5 = false
	ns:ApplySettings("appearance")
	check(not f.mp5:IsShown(), "mp5 text off but shown")
	W.mp5 = true
	GetManaRegen = function() return MOCK.Secret(8.4), MOCK.Secret(1.2) end
	ns:ApplySettings("appearance")
	check(FW.state == "bright" and not f.mp5:IsShown(), "secret mp5 shown")
	GetManaRegen = nil
	ns:ApplySettings("appearance")
	check(FW.state == "bright" and not f.mp5:IsShown(), "no regen data: text shown")
	-- full mana out of combat: fades away
	MOCK.units.player.power = 100
	MOCK.Fire("UNIT_POWER_UPDATE", "player", "MANA")
	check(FW.state == nil and f.fadeOut:IsPlaying(), "full mana: no fade out")
	Settle()
	check(not f:IsShown() and not f.glow.breathe:IsPlaying(), "faded but still shown")
	MOCK.secretsOn = true
	MOCK.units.player.power = 50
	W.combatOnly = true
	ns:ApplySettings("appearance")
	Settle()
	FS:Tick()
end)

step("5Sr bar: only in combat (shows when a fight starts, fades out after; full and secret mana never hide it in combat)", function()
	local FW, FS = ns.FiveSecondWidget, ns.FiveSecond
	local f = FW.frame
	FW.spentAt = nil
	check(FW.state == nil and not f:IsShown(), "out of combat: shown")
	Cast("player", 2050)
	check(FW.state == nil and not f:IsShown() and FW.spentAt and not FW.counting, "out of combat: a spend showed it")
	Later(1)
	Fight(true)
	check(FW.state == "count" and f:IsShown() and f.fadeIn:IsPlaying() and math.abs(f.bar:GetValue() - 1) < 1e-6, "combat start mid-count")
	Tick(4.1)
	check(FW.state == "bright", "in combat after 5 s: " .. tostring(FW.state))
	-- secret mana at full: the bar stays; only the glow is turned off by the client
	UnitPowerPercent = function(_, _, _, curve) check(curve, "no curve") return MOCK.S(0) end
	MOCK.Fire("UNIT_POWER_UPDATE", "player", "MANA")
	check(FW.state == "bright" and f:IsShown() and f:GetAlpha() == 1 and MOCK.isSecret(f.glow:GetAlpha()), "secret full mana hid the bar")
	UnitPowerPercent = nil
	MOCK.Fire("UNIT_POWER_UPDATE", "player", "MANA")
	check(f.glow:GetAlpha() == 1, "without the curve the glow stays")
	-- readable full mana in combat: a dim full bar
	MOCK.secretsOn = false
	MOCK.units.player.power = 100
	MOCK.Fire("UNIT_POWER_UPDATE", "player", "MANA")
	check(FW.state == "full" and f:IsShown() and not f.glow:IsShown() and not f.mp5:IsShown(), "full mana in combat hid the bar")
	MOCK.secretsOn = true
	MOCK.units.player.power = 50
	-- rapid casts
	for _ = 1, 12 do
		Tick(0.3)
		Cast("player", 2050)
	end
	check(FW.state == "count" and f.bar:GetValue() == 0 and FS.driver:IsShown(), "rapid casts")
	-- combat ends mid-count: fades out, the driver stops
	Fight(false)
	check(FW.state == nil and f.fadeOut:IsPlaying(), "combat end: snapped away instead of fading")
	FS:Tick()
	check(not FW.counting, "the bar still counts while hidden")
	Settle()
	check(not f:IsShown() and f:GetAlpha() == 1, "faded out but still shown")
	Fight(true)
	Fight(false)
	Fight(true)
	check(f:IsShown() and not f.fadeOut:IsPlaying(), "a new fight during the fade")
	Fight(false)
	Settle()
	-- moving always shows it, out of combat too
	SlashCmdList.KHALIARAIDFRAMES("5sr move")
	check(FW.state == "bright" and f:IsShown(), "moving out of combat: hidden")
	SlashCmdList.KHALIARAIDFRAMES("5sr lock")
	Settle()
	check(FW.state == nil and not f:IsShown(), "locked out of combat: still shown")
	-- off: nothing, even in combat
	FW:SetEnabled(false)
	Fight(true)
	check(not f:IsShown(), "off but shown in combat")
	Fight(false)
	FW:SetEnabled(true)
	Settle()
end)

step("5-second rule: the cost of another player's spell is asked once, your own every time", function()
	local FS = ns.FiveSecond
	local get, asked = C_Spell.GetSpellPowerCost, 0
	C_Spell.GetSpellPowerCost = function(id) asked = asked + 1; return { { type = 0, cost = 40 } } end
	FS.costKnown[31337] = nil
	Cast("raid2", 31337); Cast("raid3", 31337); Cast("raid2", 31337)
	check(asked == 1, "asked " .. asked .. " times for three casts of the others")
	check(FS.costKnown[31337] == true, "the answer is kept")
	asked = 0
	Cast("player", 31337); Cast("player", 31337)
	check(asked == 2, "asked " .. asked .. " times for two casts of your own")
	C_Spell.GetSpellPowerCost = get
	FS.costKnown[31337] = nil
end)

step("5Sr bar: spends seen in combat (secret spell ID, secret cost, other unit names, secret power type)", function()
	local FW, FS = ns.FiveSecondWidget, ns.FiveSecond
	local f = FW.frame
	local function Fresh() FW.spentAt = nil; FW:Update() end
	Fight(true)
	Fresh()
	MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3-4170-0-1-2050-0000ABCDEF", MOCK.S(2050))
	check(FW.state == "count", "secret spell ID: not counted")
	check(FS.SpellFromCast(MOCK.S("Cast-3-1-1-1-2050-0")) == nil and FS.SpellFromCast("junk") == nil, "bad cast GUIDs")
	check(FS.SpellCostsMana(2050) == true, "cost not learned")
	local get = C_Spell.GetSpellPowerCost
	C_Spell.GetSpellPowerCost = function() return MOCK.S({ { type = 0, cost = 55 } }) end
	Fresh()
	Cast("player", 2050)
	check(FW.state == "count", "secret cost: not counted")
	C_Spell.GetSpellPowerCost = function() return { { type = MOCK.S(0), cost = MOCK.S(55) } } end
	Fresh()
	Cast("player", 2050)
	check(FW.state == "count", "secret cost fields: not counted")
	Fresh()
	Cast("player", 1)
	check(FW.state ~= "count", "a free spell counted (never read)")
	C_Spell.GetSpellPowerCost = get
	Fight(false)
	local costs = C_Spell.GetSpellPowerCost
	C_Spell.GetSpellPowerCost = function(id) if id == 774 then return { { type = 0, cost = 30 } } end return costs(id) end
	FS:LearnCosts()
	C_Spell.GetSpellPowerCost = costs
	check(FS.costKnown[774] == true, "spellbook costs not learned")
	Fight(true)
	local isUnit = UnitIsUnit
	UnitIsUnit = function() return MOCK.S(true) end
	Fresh()
	Cast("raid1", 2050)
	UnitIsUnit = isUnit
	check(FW.state == "count", "your cast under raid1: not counted")
	local ptype = UnitPowerType
	UnitPowerType = function() return MOCK.S(0), MOCK.S("MANA") end
	FW:Update()
	check(FW.state == "count" and f:IsShown(), "secret power type hid it")
	UnitPowerType = ptype
	Fight(false)
	Settle()
	FS:Tick()
end)

step("5Sr bar: the frames' line off, other classes, death, size, old ring settings dropped", function()
	local FW, W, FS, C = ns.FiveSecondWidget, ns.db.appearance.fiveSecond.widget, ns.FiveSecond, ns.db.appearance.fiveSecond
	local f = FW.frame
	Fight(true)
	wipe(FS.spent)
	C.enabled = false
	ns:ApplySettings("appearance")
	Cast("player", 2050)
	check(FW.state == "count" and next(FS.spent) == nil, "frames' line off: the bar didn't count")
	FW:SetEnabled(false)
	check(FW.state == nil and not f:IsShown(), "off but shown")
	FW.spentAt = nil
	Cast("player", 2050)
	check(FW.state == nil and FW.spentAt == nil, "off, but a cast started it")
	C.enabled = true
	FW:SetEnabled(true)
	MOCK.units.player.ptype = "RAGE"
	MOCK.Fire("UNIT_DISPLAYPOWER", "player")
	check(FW.state == nil and not FW:Wanted(), "shown for rage")
	MOCK.units.player.ptype = nil
	MOCK.Fire("UNIT_DISPLAYPOWER", "player")
	Cast("player", 2050)
	MOCK.units.player.dead = true
	MOCK.Fire("PLAYER_DEAD")
	check(FW.state == nil and FW.spentAt == nil and not f:IsShown(), "dead: still shown")
	MOCK.units.player.dead = false
	MOCK.Fire("PLAYER_ALIVE")
	W.width, W.height = 200, 14
	ns:ApplySettings("appearance")
	check(FW.anchor:GetWidth() == 200 and FW.anchor:GetHeight() == 14, "size not applied")
	W.width, W.height = 1, 1000
	ns:ApplySettings("appearance")
	check(FW.anchor:GetWidth() == FW.MIN_W and FW.anchor:GetHeight() == FW.MAX_H, "size not clamped")
	W.width, W.height = 120, 10
	W.size, W.lightning, W.hideIdle = 64, true, false
	ns:ApplySettings("appearance")
	check(W.size == nil and W.lightning == nil and W.hideIdle == nil, "old ring settings kept")
	-- saved by the ring: the upgrade drops its settings, keeps on/off and Only in combat
	local sv = { schema = 4, profiles = { P = { appearance = { fiveSecond = { widget = {
		enabled = false, combatOnly = false, size = 40, lightning = false, hideIdle = false, fillColor = { 1, 0, 0, 1 } } } } } }, chars = {} }
	ns.Database:Migrate(sv)
	local w = sv.profiles.P.appearance.fiveSecond.widget
	check(w.enabled == false and w.combatOnly == false and w.size == nil and w.lightning == nil and w.hideIdle == nil and w.fillColor == nil,
		"upgrade from the ring")
	Fight(false)
	Settle()
	wipe(FS.spent)
	FS:UpdateAll()
	FS:Tick()
end)

step("5Sr bar: move and lock (on its own, with the frames, combat locks it)", function()
	local FW, M = ns.FiveSecondWidget, ns.Mover
	local f, a = FW.frame, FW.anchor
	MOCK.log = {}
	SlashCmdList.KHALIARAIDFRAMES("5sr move")
	check(M:IsSolo("fiveSecond") and not M:IsUnlocked(), "5sr move didn't move only the bar")
	check(a.overlay:IsShown() and FW.state == "bright" and f:IsShown(), "moving: no box or no sample")
	check(table.concat(MOCK.log, " "):find("5sr lock", 1, true), "no hint how to lock")
	a.overlay:GetScript("OnDragStart")(a.overlay)
	check(a.moving, "drag didn't start")
	a.overlay:GetScript("OnDragStop")(a.overlay)
	check(ns.db.positions.fiveSecond.y == 0, "position not saved")
	SlashCmdList.KHALIARAIDFRAMES("5sr lock")
	check(not M:IsSolo("fiveSecond") and not a.overlay:IsShown() and not f:IsMouseEnabled(), "5sr lock")
	M:SetUnlocked(true, true)
	check(a.overlay:IsShown() and FW.state == "bright", "unlock frames: the bar has no box")
	FW:SetEnabled(false)
	check(not a.overlay:IsShown() and not f:IsShown(), "bar off: its box still shows")
	FW:SetEnabled(true)
	check(a.overlay:IsShown(), "bar on: no box")
	M:SetUnlocked(false, true)
	check(not a.overlay:IsShown() and not FW:IsMoving(), "locked: still moving")
	Settle()
	FW:SetMoving(true)
	Fight(true)
	check(not M:IsSolo("fiveSecond") and not a.overlay:IsShown(), "combat didn't lock the bar")
	check(FW:SetMoving(true) == false, "moved in combat")
	Fight(false)
	Settle()
	ns.db.positions = ns.Util.CopyTable(ns.Defaults.positions)
	M:RestoreAll()
	check(ns.db.positions.fiveSecond.y == -140, "reset")
end)

step("5Sr bar: chat, help, settings button and search", function()
	local W = ns.db.appearance.fiveSecond.widget
	SlashCmdList.KHALIARAIDFRAMES("5sr widget off")
	check(W.enabled == false, "/khalia 5sr widget off")
	SlashCmdList.KHALIARAIDFRAMES("5sr widget on")
	check(W.enabled == true, "/khalia 5sr widget on")
	SlashCmdList.KHALIARAIDFRAMES("5sr widget")
	check(W.enabled == false, "/khalia 5sr widget flips it")
	SlashCmdList.KHALIARAIDFRAMES("5sr bar on")
	check(W.enabled == true, "/khalia 5sr bar on")
	MOCK.log = {}
	SlashCmdList.KHALIARAIDFRAMES("5sr widget maybe")
	check(W.enabled == true and table.concat(MOCK.log, " "):find("Example", 1, true), "a wrong word: no example")
	check(ns.db.appearance.fiveSecond.enabled == true, "bar commands changed the frames' line")
	ns.app:HandleSlash("appearance.fiveSecond.widget.width 160")
	MOCK.RunTimers()
	check(W.width == 160 and ns.FiveSecondWidget.anchor:GetWidth() == 160, "chat setting for the width")
	ns.app:HandleSlash("appearance.fiveSecond.widget.width 120")
	ns.app:HandleSlash("appearance.fiveSecond.widget.combatOnly off")
	check(W.combatOnly == false, "chat setting for only in combat")
	ns.app:HandleSlash("appearance.fiveSecond.widget.combatOnly on")
	MOCK.RunTimers()
	Settle()
	MOCK.log = {}
	ns.app:HandleSlash("help")
	check(table.concat(MOCK.log, " "):find("widget on", 1, true), "help doesn't list the bar")
	local O = ns.Options
	O:Open("appearance")
	local btn
	for _, w in ipairs(MOCK.widgets) do
		if rawget(w, "label") and w.label.GetText and w.label:GetText() == "Move the bar" then btn = w end
	end
	check(btn, "no Move the bar button")
	btn:GetScript("OnClick")(btn)
	check(ns.Mover:IsSolo("fiveSecond") and btn.label:GetText() == "Lock the bar", "the button didn't start moving")
	btn:GetScript("OnClick")(btn)
	check(not ns.Mover:IsSolo("fiveSecond") and btn.label:GetText() == "Move the bar", "the button didn't lock")
	Settle()
	for _, q in ipairs({ "5sr", "five second rule", "mana", "regen", "mp5", "bar", "spirit", "combat", "only in combat" }) do
		check(#O:Search(q) >= 1, "search found nothing for " .. q)
	end
	local labels = {}
	for _, r in ipairs(O:Search("5sr")) do labels[r.entry.info.label] = true end
	for _, l in ipairs({ "Show the 5Sr bar", "Only in combat", "Bar width", "Bar height", "Show mp5 beside the bar",
		"Counting up colour", "Mana coming back colour (bright)" }) do
		check(labels[l], "search '5sr' misses " .. l)
	end
	for l in pairs(labels) do check(not l:lower():find("ring", 1, true), "a ring setting is still there: " .. l) end
	O:StopSearch()
	O:Toggle()
end)

------------------------------------------------------------------------
-- No way to get stuck: every mode has a way out on screen, and Escape
------------------------------------------------------------------------
local function widgetLabelled(text)
	local found
	for _, w in ipairs(MOCK.widgets) do
		local l = rawget(w, "label")
		if type(l) == "table" and l.GetText and l:GetText() == text and (not w.IsVisible or w:IsShown()) then found = w end
	end
	return found
end

step("unlocked frames: a panel with Lock, and Escape locks", function()
	local M = ns.Mover
	if ns.TestMode:IsActive() then ns.TestMode:Stop() end
	if M:IsUnlocked() then M:SetUnlocked(false, true) end
	check(M:Mode() == nil, "something is still going on: " .. tostring(M:Mode()))
	check(not (M:Panel() and M:Panel():IsShown()), "panel up with nothing going on")
	MOCK.log = {}
	M:SetUnlocked(true)
	check(table.concat(MOCK.log, " "):find("Escape", 1, true), "the chat line doesn't say how to end it")
	local p = M:Panel()
	check(p and p:IsShown(), "no panel while unlocked")
	check(p.button:GetText() == "Lock", "button says " .. tostring(p.button:GetText()))
	check(p.hint:GetText():find("Esc", 1, true), "no Escape hint: " .. tostring(p.hint:GetText()))
	check(ns.TestMode:IsActive(), "unlocking solo shows no preview")
	-- the button
	p.button:GetScript("OnClick")(p.button)
	check(not M:IsUnlocked(), "the button didn't lock")
	check(not ns.TestMode:IsActive(), "the preview that came with unlocking stayed")
	check(not p:IsShown(), "panel still up after locking")
	-- Escape
	M:SetUnlocked(true, true)
	check(p:IsShown(), "panel not back")
	p:GetScript("OnKeyDown")(p, "ESCAPE")
	check(not M:IsUnlocked() and not ns.TestMode:IsActive() and not p:IsShown(), "Escape didn't lock")
	-- another key does nothing
	M:SetUnlocked(true, true)
	p:GetScript("OnKeyDown")(p, "W")
	check(M:IsUnlocked() and p:IsShown(), "a movement key ended the mode")
	-- combat ends it, panel and all
	MOCK.Fire("PLAYER_REGEN_DISABLED")
	check(not M:IsUnlocked() and not p:IsShown(), "combat left the panel up")
	MOCK.Fire("PLAYER_REGEN_ENABLED")
end)

step("closing the settings window while unlocked keeps the boxes' preview; locking ends it", function()
	local M = ns.Mover
	ns.Options:Open("general")
	M:SetUnlocked(true, true)
	check(ns.TestMode:IsActive(), "no preview with unlocked frames")
	ns.app:Close()
	check(M:IsUnlocked() and ns.TestMode:IsActive(), "closing the window took the preview from under the boxes")
	check(M:Panel():IsShown(), "no way out on screen once the window is closed")
	M:EndMode()
	check(not M:IsUnlocked() and not ns.TestMode:IsActive() and not M:Panel():IsShown(), "not back to how it was")
end)

step("a preview you started: the panel has Stop preview; it outlives lock and ends on Escape", function()
	local M = ns.Mover
	ns.TestMode:Toggle()
	local p = M:Panel()
	check(ns.TestMode:IsActive() and p:IsShown(), "no panel for the preview")
	check(p.button:GetText() == "Stop preview", "button says " .. tostring(p.button:GetText()))
	-- unlocking and locking again leaves your own preview as it was
	M:SetUnlocked(true, true)
	check(p.button:GetText() == "Lock", "moving comes first")
	p:GetScript("OnKeyDown")(p, "ESCAPE")
	check(not M:IsUnlocked(), "Escape didn't lock")
	check(ns.TestMode:IsActive() and p:IsShown() and p.button:GetText() == "Stop preview", "locking stopped a preview you started yourself")
	p:GetScript("OnKeyDown")(p, "ESCAPE")
	check(not ns.TestMode:IsActive() and not p:IsShown(), "Escape didn't stop the preview")
	check(M:EndMode() == false, "EndMode with nothing going on")
end)

step("the 5Sr bar moved on its own: the panel locks it", function()
	local M, FW = ns.Mover, ns.FiveSecondWidget
	local was = ns.db.appearance.fiveSecond.widget.enabled
	check(FW:SetMoving(true), "the bar didn't start moving")
	local p = M:Panel()
	check(p:IsShown() and p.button:GetText() == "Lock", "no panel for the bar: " .. tostring(p.button:GetText()))
	p.button:GetScript("OnClick")(p.button)
	check(not M:IsSolo("fiveSecond") and not p:IsShown(), "the button didn't lock the bar")
	FW:SetEnabled(was)
	Settle()
end)

step("hover-cast key box: Escape keeps the key picked before; combat ends the wait; Remove asks", function()
	local HC = ns.HoverCast
	ns.Options:Open("hovercast")
	local b = widgetLabelled("Click, then press a key")
	check(b and b.IsCapturing, "no key box")
	b:GetScript("OnClick")(b)
	check(b.IsCapturing() and b:GetText():find("Esc cancels", 1, true), "not waiting for a key, or no hint")
	b:GetScript("OnKeyDown")(b, "ESCAPE")
	check(not b.IsCapturing() and b:GetText() == "Click, then press a key", "Escape didn't cancel")
	b:GetScript("OnClick")(b)
	b:GetScript("OnKeyDown")(b, "F5")
	local picked = b:GetText()
	check(not b.IsCapturing() and picked ~= "Click, then press a key", "the key wasn't taken")
	-- again, then Escape: the key picked before is still on the button (it is still the key that will be added)
	b:GetScript("OnClick")(b)
	b:GetScript("OnKeyDown")(b, "ESCAPE")
	check(b:GetText() == picked, "cancelling wiped the key off the button: " .. tostring(b:GetText()))
	-- combat while it waits: it lets go of the keyboard
	b:GetScript("OnClick")(b)
	check(b.IsCapturing(), "not waiting")
	b:GetScript("OnEvent")(b, "PLAYER_REGEN_DISABLED")
	check(not b.IsCapturing() and b:GetText() == picked, "still taking keys in combat")
	-- Remove on a key asks first
	HC:Add({ key = "F6", action = "spell", value = 139, fallback = true, side = "help" })
	MOCK.RunTimers()
	ns.Options:RebuildPage("hovercast")
	local n = #HC:List()
	local rm = widgetLabelled("Remove")
	check(rm, "no Remove button")
	rm:GetScript("OnClick")(rm)
	check(#HC:List() == n, "Remove didn't ask first")
	check(rm:GetText() == "Click again", "no question on the button: " .. tostring(rm:GetText()))
	rm:GetScript("OnClick")(rm)
	check(#HC:List() == n - 1, "the second click didn't remove")
	MOCK.RunTimers()
	ns.app:Close()
end)

step("click-cast bindings: Remove asks first", function()
	local CC = ns.ClickCast
	CC:Add({ button = 3, mods = "shift", action = "macro", value = "/say hi" })
	MOCK.RunTimers()
	ns.Options:Open("clickcast")
	ns.Options:RebuildPage("clickcast")
	local n = #ns.char.bindings
	local rm = widgetLabelled("Remove")
	check(rm, "no Remove button")
	rm:GetScript("OnClick")(rm)
	check(#ns.char.bindings == n, "Remove didn't ask first")
	rm:GetScript("OnClick")(rm)
	check(#ns.char.bindings == n - 1, "the second click didn't remove")
	MOCK.RunTimers()
	ns.app:Close()
end)

------------------------------------------------------------------------
-- The rename (Lattice -> Khalia Raid Frames, 0.12.0): settings come over, the other Lattice addon is left alone
------------------------------------------------------------------------
local function oldSettings()
	return { schema = 6, profiles = { Default = { layouts = { raid = { width = 91 } }, appearance = { texture = "lattice" } } },
		chars = { ["Old-Realm"] = { profile = "Default" } }, tankOverrides = {} }
end

-- runs fn with C_AddOns and the globals of the rename swapped in, and puts everything back
local function withAddons(loaded, fn)
	local saveA, saveDB = C_AddOns, KhaliaRaidFramesDB
	local off = {}
	C_AddOns = {
		GetAddOnMetadata = function(name, k) if k == "Author" then return loaded[name] end return saveA.GetAddOnMetadata(name, k) end,
		IsAddOnLoaded = function(name) return loaded[name] ~= nil end,
		DoesAddOnExist = function(name) return loaded[name] ~= nil end,
		DisableAddOn = function(name) off[#off + 1] = name end,
	}
	local ok, err = pcall(fn, off)
	C_AddOns, KhaliaRaidFramesDB = saveA, saveDB
	LatticeDB, KhaliaRaidFrames_LatticeHandover = nil, nil
	if not ok then error(err, 0) end
end

-- the stand-in shipped in the old folder: its file runs, the game reads the old settings file, ADDON_LOADED fires
local function runStandIn(saved)
	local frames = {}
	local env = setmetatable({ CreateFrame = function()
		local f = { RegisterEvent = function() end, UnregisterEvent = function() end }
		function f:SetScript(_, fn) self.fn = fn end
		frames[#frames + 1] = f
		return f
	end }, { __index = _G, __newindex = function(_, k, v) _G[k] = v end })
	local chunk = assert(loadfile(ROOT .. "/Compat/LatticePartyRaidFrames/Handover.lua"))
	setfenv(chunk, env)
	chunk("LatticePartyRaidFrames", {})
	for k, v in pairs(saved) do _G[k] = v end -- the saved variables file
	frames[1].fn(frames[1], "ADDON_LOADED", "SomethingElse")
	frames[1].fn(frames[1], "ADDON_LOADED", "LatticePartyRaidFrames")
end

step("rename: the stand-in in the old folder hands the Lattice settings over and lets go of LatticeDB", function()
	withAddons({ LatticePartyRaidFrames = "quikmn" }, function(off)
		local old = oldSettings()
		runStandIn({ LatticeDB = old })
		check(rawget(_G, "LatticeDB") == nil, "LatticeDB was left set")
		check(KhaliaRaidFrames_LatticeHandover.settings == old, "the settings weren't handed over")
		KhaliaRaidFramesDB = nil
		check(ns.Handover:Run() == "moved", "the settings weren't adopted")
		check(KhaliaRaidFramesDB == old, "KhaliaRaidFramesDB isn't the old settings")
		check(KhaliaRaidFrames_LatticeHandover.settings == nil and KhaliaRaidFrames_LatticeHandover.done == true, "the stand-in still holds them")
		check(#off == 1 and off[1] == "LatticePartyRaidFrames", "the stand-in wasn't turned off")
		-- the settings upgrade renames the bar texture
		ns.Database:Migrate(old)
		check(old.schema == ns.Database.SCHEMA and old.profiles.Default.appearance.texture == "khalia", "texture not renamed")
		check(old.profiles.Default.layouts.raid.width == 91, "a setting was lost")
	end)
end)

step("rename: with the other Lattice addon loaded first, its LatticeDB is put back untouched", function()
	withAddons({ LatticePartyRaidFrames = "quikmn", Lattice = "DrVeoj" }, function(off)
		local theirs, old = { skin = "glass" }, oldSettings()
		LatticeDB = theirs
		runStandIn({ LatticeDB = old })
		check(LatticeDB == theirs, "the other addon's LatticeDB was replaced")
		KhaliaRaidFramesDB = nil
		check(ns.Handover:Run() == "moved" and KhaliaRaidFramesDB == old, "the settings weren't adopted")
		check(#off == 1 and off[1] == "LatticePartyRaidFrames", "turned off: " .. table.concat(off, ","))
	end)
	-- the old file holds nothing of ours (already moved, or the other addon's table was saved into it): nothing taken
	withAddons({ LatticePartyRaidFrames = "quikmn", Lattice = "DrVeoj" }, function()
		local theirs = { skin = "glass" }
		LatticeDB = theirs
		runStandIn({ LatticeDB = { skin = "stale" }, KhaliaRaidFrames_LatticeHandover = { done = true } })
		check(LatticeDB == theirs and KhaliaRaidFrames_LatticeHandover.settings == nil, "took a table that isn't ours")
	end)
end)

step("rename: settings already in the new folder win; the other Lattice alone is never read or turned off", function()
	withAddons({ LatticePartyRaidFrames = "quikmn" }, function(off)
		local mine = oldSettings()
		runStandIn({ LatticeDB = oldSettings() })
		KhaliaRaidFramesDB = mine
		check(ns.Handover:Run() == nil and KhaliaRaidFramesDB == mine, "saved settings were replaced")
		check(#off == 1, "the stand-in stays on though there is nothing to move")
	end)
	withAddons({ Lattice = "DrVeoj" }, function(off)
		LatticeDB = oldSettings() -- even if it looked like ours
		KhaliaRaidFramesDB = nil
		check(ns.Handover:Run() == nil and KhaliaRaidFramesDB == nil, "read the other addon's settings")
		check(#off == 0, "turned the other addon off")
	end)
end)

step("rename: the whole old addon still installed: settings copied, it is turned off, this one waits for /reload", function()
	withAddons({ LatticePartyRaidFrames = "quikmn" }, function(off)
		local old = oldSettings()
		LatticeDB = old
		KhaliaRaidFramesDB = nil
		check(ns.Handover:Run() == "idle", "expected to stand down")
		check(KhaliaRaidFramesDB ~= old and KhaliaRaidFramesDB.profiles.Default.layouts.raid.width == 91, "no copy of the settings")
		check(#off == 1 and off[1] == "LatticePartyRaidFrames", "the old addon wasn't turned off")
	end)
end)

step("rename: /lattice and /lat are left to the other Lattice addon when it is installed", function()
	local keep = _G.KhaliaRaidFrames
	withAddons({ Lattice = "DrVeoj" }, function()
		local other = {}
		local chunk = assert(loadfile(ROOT .. "/Core/Init.lua"))
		setfenv(chunk, addonEnv)
		chunk(ADDON, other)
		check(other.SLASH == "/khalia" and #other.SLASHES == 2 and other.SLASHES[2] == "/krf", "words: " .. table.concat(other.SLASHES, " "))
	end)
	_G.KhaliaRaidFrames = keep
	check(#ns.SLASHES == 4, "without it: " .. table.concat(ns.SLASHES, " "))
end)

step("profile strings from before the rename still import", function()
	local str = ns.Profiles:Export()
	if str then
		local profile, payload = ns.Profiles:Decode(str)
		check(type(profile) == "table" and payload.addon == "Lattice", "the string's tag changed: older versions couldn't read it")
	end
	check(ns.Buttons.TEXTURES.lattice == ns.Buttons.TEXTURES.khalia, "the old texture name isn't known")
end)

step("Now: the first page; the layout in use follows the group, the small previews follow the layout", function()
	local O = ns.Options
	check(ns.app.order[1] == "now", "the app's first page is " .. tostring(ns.app.order[1]))
	local key, group = O.GroupNow()
	check((key == "party" or key == "raid" or key == "raid40") and type(group) == "string", "GroupNow: " .. tostring(key) .. ", " .. tostring(group))
	-- five to a group: columns side by side when players stack down, rows under each other when they run across
	local L = { mode = "groups", groupsPerLine = 8, orientation = "VERTICAL" }
	local x, y = O.CellOf(L, 7)
	check(x == 1 and y == 2, "frame 8 in columns: " .. x .. ", " .. y)
	L.orientation = "HORIZONTAL"
	x, y = O.CellOf(L, 7)
	check(x == 2 and y == 1, "frame 8 in rows: " .. x .. ", " .. y)
	L = { mode = "combined", unitsPerColumn = 10, orientation = "VERTICAL" }
	x, y = O.CellOf(L, 25)
	check(x == 2 and y == 5, "frame 26, ten to a column: " .. x .. ", " .. y)
	O:Open("now")
	check(ns.app.current == "now", "the page opens")
	ns.app:Close()
	-- the page in /edb: every page of the window is a tab, and the status line says the layout in numbers
	local page = LibStub("EverlookUI-1").homePages[ADDON]
	check(page, "no home page registered")
	local labels = {}
	for _, r in ipairs(page.rows) do labels[#labels + 1] = r.label end
	check(table.concat(labels, ",") == "Now,General,Layout,Appearance,Auras,Aura filters,Click-casting,Hover-casting,Profiles", "tabs: " .. table.concat(labels, ","))
	local _, group = O.GroupNow()
	check(tostring(page.status()):find("^" .. group .. ": %a[%a ]*, %d+ x %d+, players in "), "status: " .. tostring(page.status()))
	page.rows[7].onClick()
	check(ns.app.current == "clickcast", "the Click-casting tab opens " .. tostring(ns.app.current))
	ns.app:Close()
end)

step("rez: a cast on a dead player shows Rezzing until it stops, fails, is interrupted, they live or time runs out", function()
	local B = ns.Buttons
	MOCK.SetGroup(5, false)
	MOCK.Fire("GROUP_ROSTER_UPDATE")
	MOCK.UpdateAllHeaders()
	MOCK.RunTimers()
	MOCK.units.party2.dead = true
	MOCK.Fire("UNIT_HEALTH", "party2")
	local btn = ButtonFor("party2")
	check(btn, "no party2 button")
	local v = btn.visual
	local function status() return v.status:IsShown() and v.status:GetText() or nil end
	check(status() == "Dead" and not v.rez:IsShown(), "starts as Dead")
	local n = 0
	local function Start(caster, id)
		n = n + 1
		local guid = "Cast-3-4170-0-1-" .. id .. "-" .. n
		MOCK.Fire("UNIT_SPELLCAST_START", caster, guid, MOCK.S(id)) -- other players' spell IDs are secret
		return guid
	end
	MOCK.units.party1target = MOCK.units.party2
	MOCK.units.party3target = MOCK.units.party2

	-- started on a dead target, then stopped
	local g = Start("party1", 2006)
	check(status() == "Rezzing" and v.rez:IsShown(), "Rezzing not shown, got " .. tostring(status()))
	local r, gg = v.status:GetTextColor()
	check(gg > 0.9 and r < 0.5, "Rezzing is not green")
	MOCK.Fire("UNIT_SPELLCAST_STOP", "party1", g, MOCK.S(2006))
	check(status() == "Dead" and not v.rez:IsShown(), "stop did not clear")
	check(select(2, v.status:GetTextColor()) == 1 and select(1, v.status:GetTextColor()) == 1, "Dead is not white again")
	-- failed, interrupted
	for _, event in ipairs({ "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED" }) do
		g = Start("party1", 7328)
		check(status() == "Rezzing", "not marked before " .. event)
		MOCK.Fire(event, "party1", g, MOCK.S(7328))
		check(status() == "Dead" and not v.rez:IsShown(), event .. " did not clear")
	end
	Later(B.REZ_STOP_GRACE + 0.1)
	check(next(B.rezCasts) == nil, "marks left after the ends")

	-- the target comes back to life (somebody else's rez, a soulstone)
	g = Start("party1", 2008)
	MOCK.units.party2.dead = false
	MOCK.Fire("UNIT_HEALTH", "party2")
	check(not v.status:IsShown() and not v.rez:IsShown(), "alive player still marked")
	check(next(B.rezCasts) == nil, "mark kept on a living player")
	MOCK.Fire("UNIT_SPELLCAST_STOP", "party1", g, MOCK.S(2008))
	MOCK.units.party2.dead = true
	MOCK.Fire("UNIT_HEALTH", "party2")
	check(status() == "Dead", "Dead again")

	-- expiry: no end event ever comes
	g = Start("party1", 20484) -- Rebirth, 2 s
	MOCK.time = MOCK.time + 1
	MOCK.RunTimers()
	check(status() == "Rezzing", "gone before the cast time")
	MOCK.time = MOCK.time + 2 + B.REZ_MARGIN
	MOCK.RunTimers()
	check(status() == "Dead" and next(B.rezCasts) == nil, "mark did not expire")
	MOCK.Fire("UNIT_SPELLCAST_STOP", "party1", g, MOCK.S(20484)) -- a late end does nothing

	-- two casters on one target: the mark stays until both are done
	local g1 = Start("party1", 2006)
	local g3 = Start("party3", 2008)
	check(status() == "Rezzing", "two casters: not marked")
	MOCK.Fire("UNIT_SPELLCAST_STOP", "party1", g1, MOCK.S(2006))
	check(status() == "Rezzing", "two casters: one stop cleared it")
	MOCK.Fire("UNIT_SPELLCAST_INTERRUPTED", "party3", g3, MOCK.S(2008))
	check(status() == "Dead", "two casters: not cleared")

	-- the same cast seen under a second token counts once
	MOCK.units.raid2 = MOCK.units.party1
	MOCK.units.raid2target = MOCK.units.party2
	g = Start("party1", 2006)
	MOCK.Fire("UNIT_SPELLCAST_START", "raid2", g, MOCK.S(2006))
	local count = 0
	for _ in pairs(B.rezCasts) do count = count + 1 end
	check(count == 1, "one cast marked twice: " .. count)
	MOCK.Fire("UNIT_SPELLCAST_STOP", "raid2", g, MOCK.S(2006))
	check(status() == "Dead", "stop under the other token did not clear")
	MOCK.units.raid2, MOCK.units.raid2target = nil, nil

	-- no target, a living target, a heal, someone outside the group: nothing
	MOCK.units.party1target = nil
	Start("party1", 2006)
	Later(B.REZ_STOP_GRACE + 0.1)
	check(status() == "Dead" and next(B.rezCasts) == nil, "caster without a target marked someone")
	MOCK.units.party1target = MOCK.units.party3
	Start("party1", 2006)
	check(next(B.rezCasts) == nil, "a living target was marked")
	MOCK.units.party1target = MOCK.units.party2
	Start("party1", 2050)
	check(next(B.rezCasts) == nil, "a heal was taken for a rez")
	MOCK.units.target = MOCK.units.party4
	MOCK.units.targettarget = MOCK.units.party2
	Start("target", 2006)
	check(next(B.rezCasts) == nil, "a cast from the target token was counted")
	MOCK.units.target, MOCK.units.targettarget = nil, nil
	-- a secret cast GUID and a secret spell ID: no way to tell the spell, no error
	MOCK.Fire("UNIT_SPELLCAST_START", "party1", MOCK.S("Cast-x"), MOCK.S(2006))
	MOCK.Fire("UNIT_SPELLCAST_STOP", "party1", MOCK.S("Cast-x"), MOCK.S(2006))
	check(next(B.rezCasts) == nil, "secret cast marked")
	-- a rank the list doesn't have is found by its name
	local realName = C_Spell.GetSpellName
	C_Spell.GetSpellName = function(id) if id == 470001 then return "Resurrection" end return realName(id) end
	g = Start("party1", 470001)
	check(status() == "Rezzing", "a rez found by name not marked")
	MOCK.Fire("UNIT_SPELLCAST_STOP", "party1", g, 470001)
	C_Spell.GetSpellName = realName
	check(status() == "Dead", "name-found rez not cleared")
	MOCK.units.party1target, MOCK.units.party3target = nil, nil
end)

step("rez: your own cast names its target; a cast that lands shows Rez pending until accepted or the offer runs out", function()
	local B = ns.Buttons
	local v = ButtonFor("party2").visual
	local function status() return v.status:IsShown() and v.status:GetText() or nil end
	MOCK.secretsOn = false -- group members' names are readable in game
	-- click-cast on the frame: your target is someone else, the spell names who it is on
	MOCK.units.target = MOCK.units.party3
	MOCK.units.playertarget = MOCK.units.party3
	local g = "Cast-3-4170-0-1-2006-own1"
	MOCK.Fire("UNIT_SPELLCAST_SENT", "player", "Member3", g, 2006)
	MOCK.Fire("UNIT_SPELLCAST_START", "player", g, 2006)
	check(status() == "Rezzing", "own cast not marked, got " .. tostring(status()))
	MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", g, 2006)
	check(status() == "Rez pending" and v.rez:IsShown(), "landed rez: no Rez pending, got " .. tostring(status()))
	MOCK.Fire("UNIT_SPELLCAST_STOP", "player", g, 2006) -- the stop after success keeps it
	check(status() == "Rez pending", "stop after success cleared Rez pending")
	-- they accept: alive
	MOCK.units.party2.dead = false
	MOCK.Fire("UNIT_HEALTH", "party2")
	check(not v.status:IsShown() and not v.rez:IsShown(), "accepted rez still shown")
	Later(B.REZ_STOP_GRACE + 0.1)
	-- offer never accepted: gone after the offer time
	MOCK.units.party2.dead = true
	MOCK.Fire("UNIT_HEALTH", "party2")
	g = "Cast-3-4170-0-1-2006-own2"
	MOCK.Fire("UNIT_SPELLCAST_SENT", "player", "Member3-MockRealm", g, 2006)
	MOCK.Fire("UNIT_SPELLCAST_START", "player", g, 2006)
	MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", g, 2006)
	check(status() == "Rez pending", "name with realm not matched")
	MOCK.time = MOCK.time + 30
	MOCK.RunTimers()
	check(status() == "Rez pending", "Rez pending gone early")
	MOCK.time = MOCK.time + B.REZ_PENDING_TIME
	MOCK.RunTimers()
	check(status() == "Dead" and next(B.rezCasts) == nil, "Rez pending did not run out")
	MOCK.units.target, MOCK.units.playertarget = nil, nil
	MOCK.secretsOn = true
end)

step("rez: the game's own flag works alone, a secret flag shows the icon, the setting turns it all off", function()
	local B = ns.Buttons
	local btn = ButtonFor("party2")
	local v = btn.visual
	local function status() return v.status:IsShown() and v.status:GetText() or nil end
	local real = UnitHasIncomingResurrection
	local flag = false
	UnitHasIncomingResurrection = function(u) return u == "party2" and flag end
	flag = true
	MOCK.Fire("INCOMING_RESURRECT_CHANGED", "party2")
	check(status() == "Rezzing" and v.rez:IsShown(), "API alone: not shown")
	flag = false
	MOCK.Fire("INCOMING_RESURRECT_CHANGED", "party2")
	check(status() == "Dead" and not v.rez:IsShown(), "API alone: not cleared")
	-- secret: the icon follows it, the text can't
	flag = MOCK.S(true)
	MOCK.Fire("INCOMING_RESURRECT_CHANGED", "party2")
	check(status() == "Dead" and v.rez:IsShown(), "secret flag: icon not shown")
	flag = false
	MOCK.Fire("INCOMING_RESURRECT_CHANGED", "party2")
	check(not v.rez:IsShown() or v.rez:GetAlpha() == 1 and not v.rez:IsShown(), "secret flag: icon left on")
	check(v.rez:GetAlpha() == 1, "icon alpha left at the secret value")
	-- off: neither source shows anything
	ns.db.appearance.rezStatus = false
	flag = true
	MOCK.units.party1target = MOCK.units.party2
	MOCK.Fire("UNIT_SPELLCAST_START", "party1", "Cast-3-4170-0-1-2006-off", MOCK.S(2006))
	MOCK.Fire("INCOMING_RESURRECT_CHANGED", "party2")
	check(status() == "Dead" and not v.rez:IsShown(), "shown with the setting off")
	MOCK.Fire("UNIT_SPELLCAST_STOP", "party1", "Cast-3-4170-0-1-2006-off", MOCK.S(2006))
	ns.db.appearance.rezStatus = true
	flag = false
	UnitHasIncomingResurrection = real
	MOCK.units.party1target = nil
	MOCK.units.party2.dead = false
	MOCK.Fire("UNIT_HEALTH", "party2")
	Later(B.REZ_STOP_GRACE + 0.1)
	check(next(B.rezCasts) == nil, "marks left at the end")
	-- the preview shows one player being rezzed
	ns.TestMode:Start(20)
	local seen = 0
	for _, w in ipairs(MOCK.widgets) do
		if w.__text == "Rezzing" and w:IsVisible() then seen = seen + 1 end
	end
	ns.TestMode:Stop()
	check(seen == 1, "preview should have one Rezzing sample, has " .. seen)
end)

step("rez: Khalia's message names the target exactly; a guess never replaces it; outsiders are ignored", function()
	local B = ns.Buttons
	MOCK.secretsOn = false
	local v2, v3 = ButtonFor("party2").visual, ButtonFor("party3").visual
	local function status(v) return v.status:IsShown() and v.status:GetText() or nil end
	MOCK.units.party2.dead, MOCK.units.party3.dead = true, true
	MOCK.Fire("UNIT_HEALTH", "party2")
	MOCK.Fire("UNIT_HEALTH", "party3")
	Later(5)
	check(next(B.rezCasts) == nil, "marks left from earlier steps")
	local function Msg(text, sender) MOCK.Fire("CHAT_MSG_ADDON", B.REZ_PREFIX, text, "PARTY", sender or "Member2") end

	-- your own cast sends the exact target, a stop sends REZX, a landed cast REZOK and no REZX
	wipe(MOCK.addonMessages)
	local g = "Cast-3-4170-0-1-2006-m1"
	MOCK.Fire("UNIT_SPELLCAST_SENT", "player", "Member3", g, 2006)
	MOCK.Fire("UNIT_SPELLCAST_START", "player", g, 2006)
	MOCK.Fire("UNIT_SPELLCAST_STOP", "player", g, 2006)
	check(#MOCK.addonMessages == 2 and MOCK.addonMessages[1].text == "REZ:Member3:100" and MOCK.addonMessages[2].text == "REZX",
		"own cast messages: " .. #MOCK.addonMessages .. " " .. tostring(MOCK.addonMessages[1] and MOCK.addonMessages[1].text))
	check(MOCK.addonMessages[1].prefix == B.REZ_PREFIX and MOCK.addonMessages[1].channel == "PARTY", "prefix or channel")
	wipe(MOCK.addonMessages)
	g = "Cast-3-4170-0-1-2006-m2"
	MOCK.Fire("UNIT_SPELLCAST_SENT", "player", "Member3", g, 2006)
	MOCK.Fire("UNIT_SPELLCAST_START", "player", g, 2006)
	MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "player", g, 2006)
	MOCK.Fire("UNIT_SPELLCAST_STOP", "player", g, 2006)
	check(#MOCK.addonMessages == 2 and MOCK.addonMessages[2].text == "REZOK", "landed cast: REZOK only")
	-- a heal sends nothing
	wipe(MOCK.addonMessages)
	MOCK.Fire("UNIT_SPELLCAST_SENT", "player", "Member3", "Cast-3-4170-0-1-2050-m3", 2050)
	MOCK.Fire("UNIT_SPELLCAST_START", "player", "Cast-3-4170-0-1-2050-m3", 2050)
	check(#MOCK.addonMessages == 0, "a heal sent a message")
	MOCK.units.party2.dead = false
	MOCK.Fire("UNIT_HEALTH", "party2")
	MOCK.units.party2.dead = true
	MOCK.Fire("UNIT_HEALTH", "party2")
	Later(5)

	-- a message from party1 (Member2) marks the player it names, with no cast event seen at all (out of range)
	Msg("REZ:Member3:100")
	check(status(v2) == "Rezzing", "message did not mark Member3")
	Msg("REZX")
	check(status(v2) == "Dead", "REZX did not clear")
	Msg("REZ:Member3:100")
	Msg("REZOK")
	check(status(v2) == "Rez pending", "REZOK did not show Rez pending")
	MOCK.units.party2.dead = false
	MOCK.Fire("UNIT_HEALTH", "party2")
	MOCK.units.party2.dead = true
	MOCK.Fire("UNIT_HEALTH", "party2")
	-- a message that is never followed up goes after its own time
	Msg("REZ:Member3:20")
	Later(2 + B.REZ_MARGIN + 0.1)
	check(status(v2) == "Dead" and next(B.rezCasts) == nil, "message mark did not expire")

	-- guess and message disagree: party1 targets Member4 (party3) but rezzes Member3 (party2) by click-cast
	MOCK.units.party1target = MOCK.units.party3
	local gc = "Cast-3-4170-0-1-2006-c1"
	Msg("REZ:Member3:100")                                            -- the message first
	MOCK.Fire("UNIT_SPELLCAST_START", "party1", gc, MOCK.S(2006))
	check(status(v2) == "Rezzing" and status(v3) == "Dead", "a guess replaced the message: " .. tostring(status(v2)) .. "/" .. tostring(status(v3)))
	MOCK.Fire("UNIT_SPELLCAST_STOP", "party1", gc, MOCK.S(2006))      -- the cast event clears the exact mark too
	check(status(v2) == "Dead" and status(v3) == "Dead", "stop did not clear the exact mark")
	Later(B.REZ_STOP_GRACE + 0.1)
	gc = "Cast-3-4170-0-1-2006-c2"
	MOCK.Fire("UNIT_SPELLCAST_START", "party1", gc, MOCK.S(2006))      -- the guess first
	check(status(v3) == "Rezzing", "guess not shown")
	Msg("REZ:Member3:100")                                            -- then the message moves it
	check(status(v2) == "Rezzing" and status(v3) == "Dead", "the message did not replace the guess")
	MOCK.Fire("UNIT_SPELLCAST_SUCCEEDED", "party1", gc, MOCK.S(2006))
	check(status(v2) == "Rez pending" and status(v3) == "Dead", "landed on the wrong player")
	MOCK.units.party1target = nil
	MOCK.units.party2.dead = false
	MOCK.Fire("UNIT_HEALTH", "party2")
	MOCK.units.party2.dead = true
	MOCK.Fire("UNIT_HEALTH", "party2")

	-- outsiders, your own echo, junk: nothing
	Msg("REZ:Member3:100", "Stranger")
	Msg("REZ:Member3:100", "Tester")
	Msg("REZ:Member3:99999")
	Msg("REZ::")
	Msg("hello")
	MOCK.Fire("CHAT_MSG_ADDON", "OtherAddon", "REZ:Member3:100", "PARTY", "Member2")
	MOCK.Fire("CHAT_MSG_ADDON", B.REZ_PREFIX, MOCK.Secret("REZ:Member3:100"), "PARTY", "Member2")
	do local k, c = next(B.rezCasts); check(status(v2) == "Dead" and k == nil, "an ignored message marked someone: " .. tostring(k) .. " " .. tostring(c and c.state) .. " " .. tostring(c and c.target) .. " " .. tostring(c and c.expires) .. " now " .. GetTime()) end
	-- a message naming a living player or someone outside the group marks nothing
	Msg("REZ:Member5:100")
	Msg("REZ:Nobody:100")
	check(next(B.rezCasts) == nil, "living or unknown target marked")
	-- with a realm in the sender's name
	Msg("REZ:Member3:100", "Member2-MockRealm")
	check(status(v2) == "Rezzing", "sender with realm not matched")
	Msg("REZX", "Member2-MockRealm")
	Later(B.REZ_STOP_GRACE + 0.1)
	check(status(v2) == "Dead" and next(B.rezCasts) == nil, "left over at the end")
	MOCK.units.party2.dead, MOCK.units.party3.dead = false, false
	MOCK.Fire("UNIT_HEALTH", "party2")
	MOCK.Fire("UNIT_HEALTH", "party3")
	MOCK.secretsOn = true
end)

------------------------------------------------------------------------
-- Timer bars: Weakened Soul and Renew along the top of the frame
------------------------------------------------------------------------
local function TimerSlot(btn, key)
	for _, c in ipairs(btn.auraContainers or {}) do
		local s = c.__slots and c.__slots[key]
		if s then return s.button, s end
	end
end
local function Rebuild()
	ns.Auras:Refresh()
	MOCK.RunTimers()
end
local function WS(extra)
	local a = { spellId = 6788, name = "Weakened Soul", harmful = true, fromPlayer = true, duration = 15, expires = MOCK.time + 15 }
	for k, v in pairs(extra or {}) do a[k] = v end
	return a
end
local function Renew(extra)
	local a = { spellId = 10929, name = "Renew", mine = true, fromPlayer = true, duration = 15, expires = MOCK.time + 15 }
	for k, v in pairs(extra or {}) do a[k] = v end
	return a
end

step("timer bars: defaults on; Renew on top and Weakened Soul under it, drain over the time left, clear on removal", function()
	local D = ns.db.auras.timers
	check(D.ws == true and D.renew == true and D.rejuv == true and D.regrowth == true and D.others == true
		and D.renewSource == nil and D.size == 4, "defaults")
	MOCK.SetGroup(5, false)
	MOCK.Fire("GROUP_ROSTER_UPDATE")
	MOCK.UpdateAllHeaders()
	MOCK.RunTimers()
	Rebuild()
	local btn = ButtonFor("party1")
	local ws, wsSlot = TimerSlot(btn, "timerWS")
	local rn, rnSlot = TimerSlot(btn, "timerRenew")
	check(ws and rn, "no timer slots on the frame")
	check(wsSlot.filter == "HARMFUL" and rnSlot.filter == "HELPFUL|PLAYER", "filters " .. wsSlot.filter .. " / " .. rnSlot.filter)
	check(ws.__durationBar and ws.__durationBar.bar == ws.timerBar, "Weakened Soul bar not handed to the client")
	check(ws.__durationBar.opts.direction == Enum.StatusBarTimerDirection.RemainingTime, "bar does not run down")
	check(rn.__durationBar and rn.__durationBar.bar == rn.timerBar, "Renew bar not handed to the client")
	check(ws.__points.ALL and ws.__points.ALL.rel == btn.visual.wsHolder, "Weakened Soul bar not on its holder")
	check(rn.__points.ALL and rn.__points.ALL.rel == btn.visual.renewHolder, "Renew bar not on its holder")
	local c = ns.Auras.WS_COLOR
	check(c[2] < c[1] + 0.05 and c[3] > c[2], "Weakened Soul colour should not be green")
	check(ns.Auras.RENEW_COLOR[2] > ns.Auras.RENEW_COLOR[1] + 0.4, "Renew colour should be green")

	-- nothing on the player: both empty
	MOCK.auras.party1 = {}
	MOCK.ApplyAuras("party1")
	check(not ws:IsShown() and not rn:IsShown(), "bars shown with no auras")
	-- shielded and renewed: full, then half after 7.5 s
	MOCK.auras.party1 = { WS(), Renew() }
	MOCK.ApplyAuras("party1")
	check(ws:IsShown() and rn:IsShown(), "bars not shown")
	check(math.abs(MOCK.BarFill(ws.timerBar) - 1) < 1e-6 and math.abs(MOCK.BarFill(rn.timerBar) - 1) < 1e-6, "not full at the start")
	MOCK.time = MOCK.time + 7.5
	check(math.abs(MOCK.BarFill(ws.timerBar) - 0.5) < 1e-6, "Weakened Soul not half way: " .. MOCK.BarFill(ws.timerBar))
	check(math.abs(MOCK.BarFill(rn.timerBar) - 0.5) < 1e-6, "Renew not half way")
	-- recast Renew: back to full; Weakened Soul runs on
	MOCK.auras.party1 = { WS({ expires = MOCK.time + 7.5 }), Renew() }
	MOCK.ApplyAuras("party1")
	check(math.abs(MOCK.BarFill(rn.timerBar) - 1) < 1e-6, "refresh did not reset Renew")
	check(math.abs(MOCK.BarFill(ws.timerBar) - 0.5) < 1e-6, "Weakened Soul reset by a Renew refresh")
	-- Weakened Soul runs out: its bar goes, Renew stays
	MOCK.time = MOCK.time + 7.5
	MOCK.auras.party1 = { Renew({ expires = MOCK.time + 7.5 }) }
	MOCK.ApplyAuras("party1")
	check(not ws:IsShown() and rn:IsShown(), "removal: Weakened Soul still shown or Renew gone")
	MOCK.auras.party1 = {}
	MOCK.ApplyAuras("party1")
	check(not rn:IsShown(), "removal: Renew still shown")

	-- other debuffs don't take the Weakened Soul bar: magic, a boss's, a long one; anyone's Weakened Soul does
	MOCK.auras.party1 = {
		{ spellId = 10894, harmful = true, fromPlayer = true, dispel = "Magic", duration = 12, expires = MOCK.time + 12 },
		{ spellId = 20475, harmful = true, duration = 8, expires = MOCK.time + 8 },
		{ spellId = 11196, harmful = true, fromPlayer = true, duration = 60, expires = MOCK.time + 60 },
	}
	MOCK.ApplyAuras("party1")
	check(not ws:IsShown(), "another debuff took the Weakened Soul bar: " .. tostring(ws.__aura and ws.__aura.spellId))
	table.insert(MOCK.auras.party1, WS({ mine = false }))
	MOCK.ApplyAuras("party1")
	check(ws:IsShown() and ws.__aura.spellId == 6788, "another priest's Weakened Soul not shown")
	-- in combat too (the game hides debuff spell IDs on friendly players from addons)
	MOCK.combat = true
	MOCK.ApplyAuras("party1")
	check(ws:IsShown() and ws.__aura.spellId == 6788, "Weakened Soul not shown in combat")
	MOCK.combat = false
	MOCK.auras.party1 = nil
	MOCK.ApplyAuras("party1")
end)

step("timer bars: a never-secret Weakened Soul is picked by its ID; other ranks of Renew; yours on top, other players' at the bottom", function()
	local A = ns.Auras
	MOCK.secrecy[6788] = Enum.SecrecyLevel.NeverSecret
	Rebuild()
	local btn = ButtonFor("party1")
	local ws, wsSlot = TimerSlot(btn, "timerWS")
	check(wsSlot.opts.candidateFilters.includeSpellIDs and wsSlot.opts.candidateFilters.includeSpellIDs[6788], "not picked by ID")
	MOCK.combat = true
	MOCK.auras.party1 = { { spellId = 12345, harmful = true, fromPlayer = true, duration = 10, expires = MOCK.time + 10 }, WS() }
	MOCK.ApplyAuras("party1")
	check(ws:IsShown() and ws.__aura.spellId == 6788, "by ID in combat: wrong aura " .. tostring(ws.__aura and ws.__aura.spellId))
	MOCK.combat = false
	MOCK.secrecy[6788] = nil
	Rebuild()
	check(not TimerSlot(ButtonFor("party1"), "timerWS") or
		not select(2, TimerSlot(ButtonFor("party1"), "timerWS")).opts.candidateFilters.includeSpellIDs, "ID filter kept for a secret spell")

	-- every priest rank and the Forever versions are in the set
	local set = A:RenewSet()
	for _, id in ipairs({ 139, 6074, 6078, 10929, 25315, 425270 }) do check(set[id], "Renew " .. id .. " missing") end
	check(not set[774], "Rejuvenation in the Renew set")

	-- someone else's Renew: not on your Renew bar at the top, on the bottom one; yours the other way round
	btn = ButtonFor("party2")
	local rn, rnSlot = TimerSlot(btn, "timerRenew")
	local orn, ornSlot = TimerSlot(btn, "timerOtherRenew")
	check(rnSlot.filter == "HELPFUL|PLAYER" and ornSlot and ornSlot.filter == "HELPFUL|!PLAYER", "filters "
		.. rnSlot.filter .. " / " .. tostring(ornSlot and ornSlot.filter))
	MOCK.auras.party2 = { Renew({ mine = false, spellId = 6078 }) }
	MOCK.ApplyAuras("party2")
	check(not rn:IsShown() and orn:IsShown(), "another player's Renew: top " .. tostring(rn:IsShown()) .. ", bottom " .. tostring(orn:IsShown()))
	MOCK.auras.party2 = { Renew() }
	MOCK.ApplyAuras("party2")
	check(rn:IsShown() and not orn:IsShown(), "your Renew shown twice or not at the top")
	-- both: one bar each
	MOCK.auras.party2 = { Renew({ mine = false, spellId = 6078 }), Renew() }
	MOCK.ApplyAuras("party2")
	check(rn:IsShown() and rn.__aura.mine and orn:IsShown() and not orn.__aura.mine, "yours and another's: wrong bars")
	-- a Rejuvenation never takes a Renew bar
	MOCK.auras.party2 = { { spellId = 774, mine = true, duration = 12, expires = MOCK.time + 12 } }
	MOCK.ApplyAuras("party2")
	check(not rn:IsShown() and not orn:IsShown(), "Rejuvenation took a Renew bar")
	MOCK.auras.party2 = nil
end)

step("timer bars: secret times draw without errors; a client without duration bars shows a full band", function()
	MOCK.auras.party1 = { WS({ duration = MOCK.S(15), expires = MOCK.S(MOCK.time + 15) }),
		Renew({ duration = MOCK.S(15), expires = MOCK.S(MOCK.time + 6) }) }
	local btn = ButtonFor("party1")
	MOCK.combat = true
	MOCK.ApplyAuras("party1")
	MOCK.Fire("UNIT_AURA", "party1")
	ns.Buttons:UpdateAll(btn)
	local ws, rn = TimerSlot(btn, "timerWS"), TimerSlot(btn, "timerRenew")
	check(ws:IsShown() and rn:IsShown(), "secret times: bars not shown")
	check(MOCK.isSecret(rn.timerBar.__timer.d.duration), "the bar should get the secret as it is")
	MOCK.combat = false
	MOCK.Fire("PLAYER_REGEN_ENABLED")
	-- no SetDurationBar: the bar is full while the aura is up
	MOCK.noDurationBar = true
	Rebuild()
	ws = TimerSlot(ButtonFor("party1"), "timerWS")
	check(ws.SetDurationBar == false and ws.timerBar, "test setup")
	MOCK.ApplyAuras("party1")
	check(ws:IsShown() and ws.timerBar:GetValue() == 1 and ws.timerBar.__timer == nil, "no duration bars: not a full band")
	MOCK.noDurationBar = nil
	Rebuild()
	MOCK.auras.party1 = nil
	check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("timer bars: the settings turn each bar off; Weakened Soul moves to the top without Renew", function()
	local T = ns.db.auras.timers
	local v = ButtonFor("party1").visual
	local px = v.wsHolder.__h
	check(v.wsHolder.__points.TOPLEFT.y == -px and v.renewHolder.__points.TOPLEFT.y == 0, "Weakened Soul not under Renew")
	T.renew = false
	ns:ApplySettingsNow("auras")
	MOCK.RunTimers()
	check(not TimerSlot(ButtonFor("party1"), "timerRenew"), "Renew slot still built")
	check(TimerSlot(ButtonFor("party1"), "timerWS"), "Weakened Soul slot gone with Renew off")
	check(v.wsHolder.__points.TOPLEFT.y == 0, "Weakened Soul not at the top with Renew off")
	T.ws = false
	ns:ApplySettingsNow("auras")
	MOCK.RunTimers()
	check(not TimerSlot(ButtonFor("party1"), "timerWS"), "Weakened Soul slot still built")
	T.ws, T.renew = true, true
	ns:ApplySettingsNow("auras")
	MOCK.RunTimers()
	check(TimerSlot(ButtonFor("party1"), "timerRenew") and v.wsHolder.__points.TOPLEFT.y == -px, "not back")
	-- the options page has the settings
	ns.Options:Open("auras")
	local found = {}
	for _, w in ipairs(MOCK.widgets) do
		local t = w.__text
		if type(t) == "string" and (t:find("Weakened Soul bar", 1, true) or t:find("Renew bar", 1, true)
			or t:find("Rejuvenation bar", 1, true) or t:find("Regrowth bar", 1, true)
			or t == "Other players' HoTs (bottom)" or t == "Bar thickness") then found[t] = true end
		check(t ~= "Whose Renew", "the old Whose Renew setting is still on the page")
	end
	local n = 0
	for _ in pairs(found) do n = n + 1 end
	check(n >= 6, "options page misses timer bar settings, found " .. n)
	ns.app:Close()
end)

step("timer bars: thickness scales with the frame height, sits on the health bar and leaves the frame size alone", function()
	local A = ns.Auras
	check(A.TimerBarPx(4, 44) == 4 and A.TimerBarPx(4, 48) == 4 and A.TimerBarPx(4, 42) == 4 and A.TimerBarPx(4, 34) == 3, "default sizes")
	local L = ns.db.layouts.party
	local oldH, oldW = L.height, L.width
	local btn = ButtonFor("party1")
	local v = btn.visual
	for _, case in ipairs({ { 20, 2 }, { 80, 7 } }) do
		L.height = case[1]
		ns:ApplySettingsNow("layout")
		MOCK.RunTimers()
		check(v.wsHolder.__h == case[2] and v.renewHolder.__h == case[2], ("height %d: bars %s / %s, want %d"):format(case[1],
			tostring(v.wsHolder.__h), tostring(v.renewHolder.__h), case[2]))
		check(v.renewHolder.__points.TOPLEFT.rel == v.health and v.renewHolder.__points.TOPRIGHT.rel == v.health
			and v.renewHolder.__points.TOPLEFT.y == 0, "Renew bar not along the top of the health bar")
		check(v.wsHolder.__points.TOPLEFT.y == -case[2], "Weakened Soul not right under Renew")
		check(btn:GetHeight() == case[1] and btn:GetWidth() == oldW, "frame size changed: " .. btn:GetWidth() .. "x" .. btn:GetHeight())
	end
	-- thicker setting, through the slider's scope (no aura rebuild needed)
	L.height = 44
	ns.db.auras.timers.size = 8
	local rev = A.rev
	ns:ApplySettingsNow("appearance")
	-- a priest has 5 rows (Renew, Weakened Soul; three of other players): 8 pixels each would cover too much
	check(v.wsHolder.__h == A.TimerBarPx(8, 44, 5) and v.wsHolder.__h > 4 and A.rev == rev, "thickness: " .. tostring(v.wsHolder.__h))
	ns.db.auras.timers.size = 4
	L.height, L.width = oldH, oldW
	ns:ApplySettingsNow("layout")
	MOCK.RunTimers()
	check(v.wsHolder.__h == A.TimerBarPx(4, oldH), "not back to the default")
end)

step("timer bars: icons at the top sit below the bars, the others stay put", function()
	local A, T = ns.Auras, ns.db.auras.timers
	local v = ButtonFor("party1").visual
	local px = v.renewHolder.__h
	check(A.IconAnchor(v, "TOPLEFT") == v.topEdge and A.IconAnchor(v, "TOP") == v.topEdge
		and A.IconAnchor(v, "TOPRIGHT") == v.topEdge, "top icons not on the edge below the bars")
	check(A.IconAnchor(v, "LEFT") == v.health and A.IconAnchor(v, "RIGHT") == v.health
		and A.IconAnchor(v, "CENTER") == v.health, "other icons moved")
	check(v.topEdge.__points.TOPLEFT.rel == v.health and v.topEdge.__points.TOPLEFT.y == -2 * px, "edge not below both bars: "
		.. tostring(v.topEdge.__points.TOPLEFT.y))
	T.renew = false
	ns:ApplySettingsNow("auras")
	MOCK.RunTimers()
	check(v.topEdge.__points.TOPLEFT.y == -px, "edge not below the one bar")
	T.ws = false
	ns:ApplySettingsNow("auras")
	MOCK.RunTimers()
	check(v.topEdge.__points.TOPLEFT.y == 0, "edge not at the top with no bars")
	T.ws, T.renew = true, true
	ns:ApplySettingsNow("auras")
	MOCK.RunTimers()
	check(v.topEdge.__points.TOPLEFT.y == -2 * px, "not back")
	check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("timer bars: preview frames show them, and follow the settings", function()
	local function count()
		local ws, rn = 0, 0
		for _, w in ipairs(MOCK.widgets) do
			if w.fake and w:IsVisible() then
				if w.visual.fakeWS:IsVisible() then ws = ws + 1 end
				if w.visual.fakeRenew:IsVisible() then rn = rn + 1 end
			end
		end
		return ws, rn
	end
	ns.TestMode:Start(20)
	local ws, rn = count()
	check(ws > 0 and rn > 0, ("preview: %d Weakened Soul, %d Renew bars"):format(ws, rn))
	ns.db.auras.timers.ws = false
	ns.db.auras.timers.renew = false
	ns.TestMode:Relayout()
	ws, rn = count()
	check(ws == 0 and rn == 0, "preview shows bars that are turned off")
	ns.db.auras.timers.ws, ns.db.auras.timers.renew = true, true
	ns.TestMode:Stop()
end)

step("timer bars: cost with 40 frames (no per-frame Lua; layout and rebuild timed)", function()
	MOCK.SetGroup(40, true)
	MOCK.Fire("GROUP_ROSTER_UPDATE")
	MOCK.RunTimers()
	MOCK.UpdateAllHeaders()
	MOCK.RunTimers()
	local shown = {}
	for _, b in ipairs(ns.Buttons.all) do if b.unit and b:IsVisible() then shown[#shown + 1] = b end end
	check(#shown >= 40, "40 frames expected, got " .. #shown)
	local T = ns.db.auras.timers
	local function rebuildTime()
		local t0 = os.clock()
		for _ = 1, 10 do Rebuild() end
		return (os.clock() - t0) / 10
	end
	T.ws, T.renew, T.others = false, false, false
	local off = rebuildTime()
	T.ws, T.renew, T.others = true, true, true
	local on = rebuildTime()
	-- the bars' own layout pass for 40 frames (a frame size change)
	local t0 = os.clock()
	for _ = 1, 100 do
		for _, b in ipairs(shown) do b.visual.timerPx = nil; ns.Auras:LayoutTimers(b) end
	end
	local layout = (os.clock() - t0) / 100
	-- nothing of ours runs per frame or per aura change: no OnUpdate on the bars, holders or slot buttons
	local onUpdates = 0
	for _, b in ipairs(shown) do
		local v = b.visual
		local list = {}
		for _, row in ipairs(ns.Auras.TIMER_ROWS) do list[#list + 1] = v.timerHolder[row] end
		for _, key in ipairs({ "timerWS", "timerRenew", "timerOtherRenew", "timerOtherRejuv", "timerOtherRegrowth" }) do
			list[#list + 1] = TimerSlot(b, key)
		end
		for _, f in ipairs(list) do
			if f.__scripts.OnUpdate then onUpdates = onUpdates + 1 end
			if f.timerBar and f.timerBar.__scripts.OnUpdate then onUpdates = onUpdates + 1 end
		end
	end
	check(onUpdates == 0, onUpdates .. " OnUpdate scripts")
	print(("         40 frames: rebuild %.2f ms with bars, %.2f ms without; bar layout %.3f ms; OnUpdate scripts %d")
		:format(on * 1000, off * 1000, layout * 1000, onUpdates))
	MOCK.SetGroup(5, false)
	MOCK.Fire("GROUP_ROSTER_UPDATE")
	MOCK.UpdateAllHeaders()
	MOCK.RunTimers()
end)

------------------------------------------------------------------------
-- Timer bars: Rejuvenation and Regrowth; your own HoTs on top, other players' along the bottom
------------------------------------------------------------------------
local function Hot(id, extra)
	local a = { spellId = id, mine = true, fromPlayer = true, duration = 12, expires = MOCK.time + 12 }
	for k, v in pairs(extra or {}) do a[k] = v end
	return a
end
local function AsClass(class)
	MOCK.units.player.class = class
	Rebuild()
	ns:ApplySettingsNow("layout")
	MOCK.RunTimers()
end
local function Y(f, side) return f.__points[side .. "LEFT"] and f.__points[side .. "LEFT"].y end

step("HoT bars: a druid gets Rejuvenation and Regrowth on top; anyone's HoTs along the bottom, in order", function()
	local A = ns.Auras
	AsClass("DRUID")
	local btn = ButtonFor("party1")
	local v = btn.visual
	local H = v.timerHolder
	local px = H.ws.__h
	check(px == A.TimerBarPx(4, ns.db.layouts.party.height, 6), "thickness " .. tostring(px))
	check(not TimerSlot(btn, "timerRenew"), "a druid got a bar for their own Renew")
	for _, key in ipairs({ "timerRejuv", "timerRegrowth", "timerWS", "timerOtherRenew", "timerOtherRejuv", "timerOtherRegrowth" }) do
		check(TimerSlot(btn, key), key .. " missing")
	end
	-- top: Rejuvenation, Regrowth, Weakened Soul from the top edge down
	check(Y(H.rejuv, "TOP") == 0 and Y(H.regrowth, "TOP") == -px and Y(H.ws, "TOP") == -2 * px, ("top order %s %s %s")
		:format(tostring(Y(H.rejuv, "TOP")), tostring(Y(H.regrowth, "TOP")), tostring(Y(H.ws, "TOP"))))
	-- bottom: Renew, Rejuvenation, Regrowth from the bottom edge up, on the health bar
	check(H.otherRenew.__points.BOTTOMLEFT.rel == v.health and Y(H.otherRenew, "BOTTOM") == 0
		and Y(H.otherRejuv, "BOTTOM") == px and Y(H.otherRegrowth, "BOTTOM") == 2 * px, "bottom order")
	check(H.otherRejuv.__h == px and H.otherRegrowth.__h == px, "bottom bars not the same thickness")
	-- one colour per spell, the same in both stacks, and none like another
	local rj, rjSlot = TimerSlot(btn, "timerRejuv")
	local orj, orjSlot = TimerSlot(btn, "timerOtherRejuv")
	local rg = TimerSlot(btn, "timerRegrowth")
	local org, orgSlot = TimerSlot(btn, "timerOtherRegrowth")
	local function col(b) return { b.timerBar:GetStatusBarColor() } end
	local function same(a, b) return math.abs(a[1] - b[1]) + math.abs(a[2] - b[2]) + math.abs(a[3] - b[3]) < 1e-6 end
	local function far(a, b) return math.abs(a[1] - b[1]) + math.abs(a[2] - b[2]) + math.abs(a[3] - b[3]) > 0.5 end
	check(same(col(rj), col(orj)) and same(col(rg), col(org)), "a spell has two colours")
	local cs = { A.RENEW_COLOR, A.REJUV_COLOR, A.REGROWTH_COLOR, A.WS_COLOR }
	for i = 1, #cs do for j = i + 1, #cs do check(far(cs[i], cs[j]), "colours " .. i .. " and " .. j .. " too alike") end end
	check(rjSlot.filter == "HELPFUL|PLAYER" and orjSlot.filter == "HELPFUL|!PLAYER" and orgSlot.filter == "HELPFUL|!PLAYER", "filters")

	-- yours on top, another druid's at the bottom; both drain
	MOCK.auras.party1 = { Hot(9841), Hot(9858, { mine = false, duration = 21, expires = MOCK.time + 21 }) }
	MOCK.ApplyAuras("party1")
	check(rj:IsShown() and not orj:IsShown(), "your Rejuvenation: top " .. tostring(rj:IsShown()) .. ", bottom " .. tostring(orj:IsShown()))
	check(org:IsShown() and not rg:IsShown(), "another druid's Regrowth not at the bottom only")
	check(math.abs(MOCK.BarFill(rj.timerBar) - 1) < 1e-6 and math.abs(MOCK.BarFill(org.timerBar) - 1) < 1e-6, "not full")
	MOCK.time = MOCK.time + 6
	check(math.abs(MOCK.BarFill(rj.timerBar) - 0.5) < 1e-6, "Rejuvenation not half way: " .. MOCK.BarFill(rj.timerBar))
	check(math.abs(MOCK.BarFill(org.timerBar) - 15 / 21) < 1e-6, "Regrowth not draining: " .. MOCK.BarFill(org.timerBar))
	-- your Regrowth refreshes the top bar; the other's stays at the bottom
	MOCK.auras.party1 = { Hot(9841, { expires = MOCK.time + 6 }), Hot(9858, { duration = 21, expires = MOCK.time + 21 }),
		Hot(9858, { mine = false, duration = 21, expires = MOCK.time + 15 }) }
	MOCK.ApplyAuras("party1")
	check(rg:IsShown() and rg.__aura.mine and org:IsShown() and not org.__aura.mine, "both Regrowths: wrong bars")
	MOCK.auras.party1 = {}
	MOCK.ApplyAuras("party1")
	check(not (rj:IsShown() or rg:IsShown() or orj:IsShown() or org:IsShown()), "bars stay after the HoTs end")

	-- every rank is in its set and the sets don't mix
	local rej, reg = A:HotSet("rejuv"), A:HotSet("regrowth")
	for _, id in ipairs({ 774, 1058, 9841, 25299, 417057 }) do check(rej[id], "Rejuvenation " .. id .. " missing") end
	for _, id in ipairs({ 8936, 8941, 9858, 436937 }) do check(reg[id], "Regrowth " .. id .. " missing") end
	check(not rej[8936] and not reg[774] and not rej[139] and not A:RenewSet()[774], "sets mix")
	-- a Healing Touch (no HoT) or another buff takes no bar
	MOCK.auras.party1 = { Hot(9889), Hot(10157, { mine = false }) }
	MOCK.ApplyAuras("party1")
	check(not (rj:IsShown() or rg:IsShown() or orj:IsShown() or org:IsShown()), "another buff took a HoT bar")
	MOCK.auras.party1 = nil
	AsClass("PRIEST")
	check(TimerSlot(ButtonFor("party1"), "timerRenew") and not TimerSlot(ButtonFor("party1"), "timerRejuv"), "priest rows")
	check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("HoT bars: a spell or the bottom stack turned off; the others close up; bottom icons follow", function()
	local A, T = ns.Auras, ns.db.auras.timers
	AsClass("DRUID")
	local v = ButtonFor("party1").visual
	local H = v.timerHolder
	local px = H.ws.__h
	check(A.IconAnchor(v, "BOTTOMLEFT") == v.bottomEdge and A.IconAnchor(v, "BOTTOM") == v.bottomEdge
		and A.IconAnchor(v, "BOTTOMRIGHT") == v.bottomEdge, "bottom icons not on the edge above the bars")
	check(v.bottomEdge.__points.BOTTOMLEFT.rel == v.health and Y(v.bottomEdge, "BOTTOM") == 3 * px, "bottom edge "
		.. tostring(Y(v.bottomEdge, "BOTTOM")))
	check(Y(v.topEdge, "TOP") == -3 * px, "top edge " .. tostring(Y(v.topEdge, "TOP")))
	-- the debuff row (bottom right by default) hangs from the bottom edge
	local deb
	for _, c in ipairs(ButtonFor("party1").auraContainers) do
		if c.__groups and c.__groups.debuffs then deb = c end
	end
	check(deb and deb.__points.BOTTOMRIGHT and deb.__points.BOTTOMRIGHT.rel == v.bottomEdge, "debuffs not above the bottom bars")

	-- Rejuvenation off: Regrowth takes its place in both stacks
	T.rejuv = false
	ns:ApplySettingsNow("auras")
	MOCK.RunTimers()
	px = H.ws.__h
	check(not TimerSlot(ButtonFor("party1"), "timerRejuv") and not TimerSlot(ButtonFor("party1"), "timerOtherRejuv"), "Rejuvenation still built")
	check(Y(H.regrowth, "TOP") == 0 and Y(H.ws, "TOP") == -px, "top did not close up")
	check(Y(H.otherRenew, "BOTTOM") == 0 and Y(H.otherRegrowth, "BOTTOM") == px, "bottom did not close up")
	check(Y(v.bottomEdge, "BOTTOM") == 2 * px and Y(v.topEdge, "TOP") == -2 * px, "edges")
	-- Renew off as well: Regrowth at the very bottom
	T.renew = false
	ns:ApplySettingsNow("auras")
	MOCK.RunTimers()
	px = H.ws.__h
	check(Y(H.otherRegrowth, "BOTTOM") == 0 and Y(v.bottomEdge, "BOTTOM") == px, "Regrowth not at the very bottom")
	-- the bottom stack off: no slots, icons back on the bottom edge
	T.renew, T.rejuv, T.others = true, true, false
	ns:ApplySettingsNow("auras")
	MOCK.RunTimers()
	local btn = ButtonFor("party1")
	check(not TimerSlot(btn, "timerOtherRenew") and not TimerSlot(btn, "timerOtherRejuv") and not TimerSlot(btn, "timerOtherRegrowth"),
		"bottom slots still built")
	check(TimerSlot(btn, "timerRejuv") and TimerSlot(btn, "timerRegrowth"), "top went with the bottom")
	check(Y(v.bottomEdge, "BOTTOM") == 0, "bottom edge not back down: " .. tostring(Y(v.bottomEdge, "BOTTOM")))
	-- and back
	T.others = true
	ns:ApplySettingsNow("auras")
	MOCK.RunTimers()
	px = H.ws.__h
	check(TimerSlot(ButtonFor("party1"), "timerOtherRejuv") and Y(v.bottomEdge, "BOTTOM") == 3 * px, "not back")
	AsClass("PRIEST")
	check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("HoT bars: at 20 pixels high the bars thin out and no icon covers a bar", function()
	local A, T = ns.Auras, ns.db.auras.timers
	local L = ns.db.layouts.party
	local oldH = L.height
	AsClass("DRUID")
	local btn = ButtonFor("party1")
	local v = btn.visual
	for _, case in ipairs({ { 20, 4 }, { 20, 10 }, { 16, 10 }, { 34, 10 } }) do
		L.height, T.size = case[1], case[2]
		ns:ApplySettingsNow("layout")
		MOCK.RunTimers()
		local px = v.timerHolder.ws.__h
		local total = 6 * px
		check(px >= 1 and total <= math.floor(case[1] * A.TIMER_MAX_SHARE), ("height %d size %d: %d px bars, %d in all")
			:format(case[1], case[2], px, total))
		-- top icons start below the lowest top bar, bottom icons above the highest bottom bar
		local lowestTop = -Y(v.timerHolder.ws, "TOP") + px
		local highestBottom = Y(v.timerHolder.otherRegrowth, "BOTTOM") + px
		check(-Y(v.topEdge, "TOP") >= lowestTop and Y(v.bottomEdge, "BOTTOM") >= highestBottom,
			("height %d: edges %d / %d, bars to %d / %d"):format(case[1], Y(v.topEdge, "TOP"), Y(v.bottomEdge, "BOTTOM"), lowestTop, highestBottom))
		check(btn:GetHeight() == case[1], "frame height changed")
	end
	L.height, T.size = 20, 4
	ns:ApplySettingsNow("layout")
	MOCK.RunTimers()
	check(v.timerHolder.ws.__h == 2, "20 px default: " .. v.timerHolder.ws.__h)
	L.height, T.size = oldH, 4
	AsClass("PRIEST")
	check(v.timerHolder.ws.__h == A.TimerBarPx(4, oldH, 5), "not back")
end)

step("HoT bars: preview frames show the bottom bars and follow the settings", function()
	local T = ns.db.auras.timers
	local function count()
		local top, bottom = 0, 0
		for _, w in ipairs(MOCK.widgets) do
			if w.fake and w:IsVisible() then
				for row, f in pairs(w.visual.fakeTimer) do
					if f:IsVisible() then
						if row:sub(1, 5) == "other" then bottom = bottom + 1 else top = top + 1 end
					end
				end
			end
		end
		return top, bottom
	end
	ns.TestMode:Start(20)
	local top, bottom = count()
	check(top > 0 and bottom > 0, ("preview: %d top, %d bottom bars"):format(top, bottom))
	local kinds = {}
	for _, w in ipairs(MOCK.widgets) do
		if w.fake and w:IsVisible() then
			for row, f in pairs(w.visual.fakeTimer) do if f:IsVisible() then kinds[row] = true end end
		end
	end
	check(kinds.otherRejuv and kinds.otherRegrowth and kinds.otherRenew, "preview misses a bottom bar")
	T.others = false
	ns.TestMode:Relayout()
	top, bottom = count()
	check(bottom == 0 and top > 0, "preview: bottom bars with the stack off")
	T.others = true
	T.rejuv = false
	ns.TestMode:Relayout()
	kinds = {}
	for _, w in ipairs(MOCK.widgets) do
		if w.fake and w:IsVisible() then
			for row, f in pairs(w.visual.fakeTimer) do if f:IsVisible() then kinds[row] = true end end
		end
	end
	check(not kinds.otherRejuv and kinds.otherRegrowth, "preview: Rejuvenation shown while off")
	T.rejuv = true
	ns.TestMode:Stop()
end)

step("HoT bars: settings saved with \"Whose Renew\" upgrade", function()
	local sv = { schema = 7, profiles = { A = { auras = { timers = { renewSource = "any" } } },
		B = { auras = { timers = { renewSource = "mine", size = 6 } } }, C = {} }, chars = {} }
	ns.Database:Migrate(sv)
	check(sv.schema == ns.Database.SCHEMA, "schema not bumped")
	local a, b = sv.profiles.A.auras.timers, sv.profiles.B.auras.timers
	check(a.renewSource == nil and a.others == true, "any: others not on")
	check(b.renewSource == nil and b.others == nil and b.size == 6, "mine: wrong")
end)

step("icons: smaller defaults that follow the frame's height; dispellable debuffs in the middle, the rest in the row", function()
	local A = ns.Auras
	check(A.IconPx(12, 48) == 12 and A.IconPx(12, 44) == 12 and A.IconPx(12, 34) == 9 and A.IconPx(10, 20) == 5,
		"IconPx: " .. A.IconPx(12, 34) .. " / " .. A.IconPx(10, 20))
	local D = ns.Defaults.auras
	check(D.dispel.iconSize == 7 and D.dispel.thickness == 1 and D.debuffs.size == 12 and D.buffs.size == 11
		and D.raidbuffs.size == 12 and D.debuffs.point == "BOTTOMRIGHT" and D.debuffs.x == -2
		and D.buffs.point == "TOPLEFT" and D.buffs.x == 2, "defaults")
	AsClass("PRIEST")
	local L = ns.db.layouts.party
	local oldH = L.height
	local btn = ButtonFor("party1")
	local icon = TimerSlot(btn, "dispelIcon")
	check(icon and icon:GetWidth() == A.DispelIconPx(7, L.height) and icon:GetWidth() == 7, "middle icon " .. tostring(icon and icon:GetWidth()))
	-- a lower frame builds its icons again, smaller
	L.height = 34
	ns:ApplySettingsNow("layout")
	MOCK.RunTimers()
	icon = TimerSlot(btn, "dispelIcon")
	check(icon and icon:GetWidth() == 6, "middle icon at 34 px (floor 6): " .. tostring(icon and icon:GetWidth()))
	check(btn.visual.role:GetWidth() == A.IconPx(10, 34), "role icon " .. btn.visual.role:GetWidth())
	L.height = oldH
	ns:ApplySettingsNow("layout")
	MOCK.RunTimers()
	-- preview, as a priest: Magic in the middle with the border; Poison (a priest can't remove it) in the debuff row
	ns.TestMode:Start(5)
	local seen = {}
	for _, w in ipairs(MOCK.widgets) do
		if w.fake and w:IsVisible() and w.data and w.data.dispel then
			local v = w.visual
			seen[w.data.dispel] = { mid = v.fakeDispelIcon:IsShown(), row = v.fakeDebuff2:IsShown(), edge = v.fakeDispel.top:IsShown() }
		end
	end
	check(seen.Magic and seen.Magic.mid and seen.Magic.edge and not seen.Magic.row, "preview: Magic not in the middle")
	check(seen.Poison and not seen.Poison.mid and not seen.Poison.edge and seen.Poison.row, "preview: Poison not in the row")
	ns.TestMode:Stop()
	check(#MOCK.errors == 0, "errors: " .. tostring(MOCK.errors[1]))
end)

step("icons: settings saved before 0.12.6 upgrade", function()
	local sv = { schema = 8, profiles = {
		A = { auras = { debuffs = { x = 5 }, buffs = { x = -4 }, indicators = { { name = "Prayer of Mending", size = 20, spells = { 1 } } } } },
		B = { auras = { debuffs = { y = -2, size = 18 }, indicators = { { name = "Prayer of Mending", size = 24, spells = { 1 } } } } },
		C = { auras = { dispel = { iconSize = 24 } } }, E = { auras = { dispel = { iconSize = 14 } } },
		F = { auras = { dispel = { iconSize = 10 } } } }, chars = {} }
	ns.Database:Migrate(sv)
	check(sv.schema == ns.Database.SCHEMA, "schema not bumped")
	check(sv.profiles.C.auras.dispel.iconSize == nil and sv.profiles.E.auras.dispel.iconSize == nil
		and sv.profiles.F.auras.dispel.iconSize == 10, "middle icon size migration")
	local a, b = sv.profiles.A.auras, sv.profiles.B.auras
	check(a.debuffs.point == "BOTTOMLEFT" and a.debuffs.x == 5, "a nudged debuff row lost its side")
	check(a.buffs.point == "TOPRIGHT" and a.buffs.x == -4, "a nudged buff row lost its side")
	check(b.debuffs.point == nil and b.debuffs.y == -2 and b.debuffs.size == 18, "a size or nudge set by hand changed")
	check(a.indicators[1].size == 14 and b.indicators[1].size == 24, "Prayer of Mending size")
end)

step("logout strips defaults", function()
	MOCK.Fire("PLAYER_LOGOUT")
	local p = KhaliaRaidFramesDB.profiles.Default
	check(p.general == nil or next(p.general) == nil, "defaults not stripped from general")
end)

-- Guarded calls (S.Try / pcall) report failures to chat in debug mode; treat those as failures too.
for _, line in ipairs(MOCK.log) do
	if line:find("failed") or line:find("unavailable") then
		failures[#failures + 1] = "swallowed error: " .. line
		print("  FAIL swallowed: " .. line)
	end
end

print(string.format("\n%d passed, %d failed", passes, #failures))
if #MOCK.errors > 0 then
	print("error handler captured:")
	for _, e in ipairs(MOCK.errors) do print("  " .. tostring(e)) end
end
return #failures
