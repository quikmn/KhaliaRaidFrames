local ADDON, ns = ...
local W, O, T = ns.Widgets, ns.Options, ns.Theme
local Bind = O.Bind

-- Now: the layout in use, the profile and the group, and the three layouts drawn small with the frame sizes and the
-- arrangement they have right now. The first page, here and in /edb. Drawn when the page opens; nothing runs by itself.
local EUI = LibStub("EverlookUI-1")
local LAYOUTS = { { "party", "Party", 5 }, { "raid", "Raid", 20 }, { "raid40", "Large raid", 40 } }
local function groupNow()
	local n = (GetNumGroupMembers and GetNumGroupMembers()) or 0
	if type(n) ~= "number" then n = 0 end
	if IsInRaid and IsInRaid() then
		local g = ns.db.general
		return (g.largeRaidLayout and n > (g.largeRaidThreshold or 25)) and "raid40" or "raid", "Raid of " .. n
	end
	if n > 0 then return "party", "Party of " .. n end
	return "party", "Solo"
end
O.GroupNow = groupNow

-- where frame i (from 0) of n sits, in frame steps: groups of five (or unitsPerColumn in one block) side by side
-- when players stack in columns, under each other when they run in rows
local function cellOf(L, i)
	local per = (L.mode == "combined") and math.max(1, L.unitsPerColumn or 5) or 5
	local wrap = (L.mode == "groups") and math.max(1, L.groupsPerLine or 8) or 99
	local line, pos = math.floor(i / per), i % per
	local block, inLine = math.floor(line / wrap), line % wrap
	if L.orientation == "HORIZONTAL" then return pos + block * (per + 0.5), inLine end
	return inLine, pos + block * (per + 0.5)
end
O.CellOf = cellOf

local function NowPreview(s)
	local f = CreateFrame("Frame")
	local order = CLASS_SORT_ORDER or {}
	local blocks, tex = {}, {}
	for bi, e in ipairs(LAYOUTS) do
		local b = { key = e[1], name = e[2], n = e[3], title = W.Text(f, 11, T.muted), cells = {} }
		for i = 1, e[3] do b.cells[i] = f:CreateTexture(nil, "ARTWORK") end
		blocks[bi] = b
	end
	function f:Refresh()
		local inUse = groupNow()
		-- how many frame steps each arrangement is wide and high
		local span = {}
		for bi, b in ipairs(blocks) do
			local L = ns.db.layouts[b.key]
			local mx, my = 0, 0
			for i = 0, b.n - 1 do
				local x, y = cellOf(L, i)
				if x > mx then mx = x end
				if y > my then my = y end
			end
			span[bi] = { mx + 1, my + 1 }
		end
		-- one scale for all three, the largest at which they fit side by side; whole pixels per frame, so every
		-- frame of a layout is drawn the same size
		local MIN, GAP = 104, 20 -- a block is never narrower than its title
		local avail = (s.width or 420) - 48
		local k, step = 0.8, {}
		for _ = 1, 24 do
			local total, atMin = 0, true
			for bi, b in ipairs(blocks) do
				local L = ns.db.layouts[b.key]
				local sx = math.max(3, math.floor((L.width + L.spacing) * k))
				local sy = math.max(3, math.floor((L.height + L.spacing) * k))
				step[bi] = step[bi] or {}
				step[bi][1], step[bi][2] = sx, sy
				if span[bi][1] * sx > MIN then atMin = false end
				total = total + math.max(span[bi][1] * sx, MIN) + (bi > 1 and GAP or 0)
			end
			if total <= avail or atMin then break end
			k = k * 0.9
		end
		local x0, tallest = 0, 0
		for bi, b in ipairs(blocks) do
			local L = ns.db.layouts[b.key]
			local sx, sy = step[bi][1], step[bi][2]
			b.title:ClearAllPoints()
			b.title:SetPoint("TOPLEFT", x0, 0)
			b.title:SetText(b.name .. "  " .. L.width .. " x " .. L.height .. (b.key == inUse and "  |cffffd100in use|r" or ""))
			for i = 0, b.n - 1 do
				local t = b.cells[i + 1]
				local x, y = cellOf(L, i)
				local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[order[(i % math.max(1, #order)) + 1]]
				t:ClearAllPoints()
				t:SetPoint("TOPLEFT", x0 + math.floor(x * sx), -18 - math.floor(y * sy))
				t:SetSize(math.max(2, sx - 1), math.max(2, sy - 1))
				t:SetColorTexture(c and c.r or 0.18, c and c.g or 0.8, c and c.b or 0.44, b.key == inUse and 0.9 or 0.45)
			end
			x0 = x0 + math.max(span[bi][1] * sx, MIN) + GAP
			if span[bi][2] * sy > tallest then tallest = span[bi][2] * sy end
		end
		f.wanted = math.ceil(tallest + 24)
	end
	f:Refresh()
	return s:Add(f, f.wanted or 140, 8)
end

O:RegisterPage("now", "Now", "eye", function(s)
	W.Header(s, "Now", "The layout in use, and the three layouts as they are set.")
	if EUI.Row then
		EUI.Row(s, { icon = "grid", text = "Layout in use", onClick = function() O:Open("layout") end,
			value = function() return O.NowLine() end })
		EUI.Row(s, { icon = "user", text = "Group", value = function() local _, g = groupNow() return g end })
		EUI.Row(s, { icon = "user", text = "Profile", onClick = function() O:Open("profiles") end,
			value = function() return tostring(ns.Database:ActiveName() or "Default") end })
		EUI.Row(s, { icon = "eye", text = "Frames", onClick = function() O:Open("general") end,
			value = function() return ns.db.general.enabled and (ns.Mover:IsUnlocked() and "On, unlocked" or "On") or "Off" end })
	end
	NowPreview(s)
	W.ButtonRow(s, { search = false,
		{ label = "Preview frames", width = 150, onClick = function() ns.TestMode:Toggle() end },
		{ label = ns.Mover:IsUnlocked() and "Lock" or "Unlock to move", width = 150, onClick = function() ns.Mover:Toggle(); O:RebuildPage("now") end },
	})
end)

-- Khalia's page in /edb: every page as a tab (the page made from the window alone stops at six), with the layout in
-- use as the status line.
local function nowLine()
	local key = groupNow()
	local L = ns.db.layouts[key]
	for _, e in ipairs(LAYOUTS) do if e[1] == key then key = e[2] end end
	return ("%s, %d x %d, %s"):format(key, L.width, L.height, L.orientation == "HORIZONTAL" and "players in rows" or "players in columns")
end
O.NowLine = nowLine
function O.HomePage()
	local function row(id, label, icon, desc) return { label = label, icon = icon, desc = desc, onClick = function() O:Open(id) end } end
	return {
		addon = ADDON,
		status = function()
			if not (ns.db and ns.db.general and ns.db.layouts) then return nil end
			if not ns.db.general.enabled then return "Frames off" end
			local _, group = groupNow()
			return group .. ": " .. nowLine()
		end,
		rows = {
			row("now", "Now", "eye", "The layout in use, your group and profile."),
			row("general", "General", "gear", "The basics: on or off, range, tanks."),
			row("layout", "Layout", "grid", "Size and arrangement for party, raid and large raid."),
			row("appearance", "Appearance", nil, "Colours, bars, names and the 5-second rule."),
			row("auras", "Auras", nil, "Buffs, debuffs, indicators and dispels."),
			row("aurafilters", "Aura filters", nil, "Buffs and debuffs that always or never show."),
			row("clickcast", "Click-casting", nil, "Spells on mouse clicks on a frame."),
			row("hovercast", "Hover-casting", nil, "Spells on keys while the mouse is over a frame."),
			row("profiles", "Profiles", "user", "Switch, copy and share your setup."),
		},
		primary = { label = "Preview frames", onClick = function() ns.TestMode:Toggle() end },
		open = function() O:Open() end,
		settings = function() O:Open("general") end,
	}
end
if EUI.RegisterHomePage then EUI.RegisterHomePage(O.HomePage()) end

O:RegisterPage("general", "General", nil, function(s)
	W.Header(s, "General", "The basics, saved in the active profile.")

	local function off() return not ns.db.general.enabled end
	W.Toggle(s, Bind("general.enabled", "layout", {
		label = "Show Khalia frames", keywords = { "enable", "disable", "on", "off" },
		desc = "Turn off to hide all Khalia party and raid frames.",
	}))
	W.Toggle(s, {
		label = "Hide Blizzard's party and raid frames", key = "general.hideBlizzard", keywords = { "default frames", "compact", "blizzard" },
		desc = "Turning this off brings Blizzard's frames back after a /reload.",
		get = function() return ns.db.general.hideBlizzard end,
		set = function(v)
			ns.db.general.hideBlizzard = v
			if v then ns.Headers:HideBlizzard() else ns:Print("Type /reload to get Blizzard's party and raid frames back.") end
		end,
	})
	W.Toggle(s, Bind("general.smoothBars", "appearance", {
		label = "Smooth health bars", keywords = { "animation", "animate" },
		desc = "Health slides to its new value instead of jumping.",
		disabled = off,
	}))
	W.Toggle(s, Bind("general.tooltips", "appearance", {
		label = "Player tooltip on mouseover",
		disabled = off,
	}))
	W.Toggle(s, Bind("general.tooltipsInCombat", "appearance", {
		label = "Tooltip in combat too",
		desc = "Off: the tooltip shows only out of combat, so it never covers anything mid-fight.",
		disabled = function() return off() or ns.db.general.tooltips == false end,
	}))

	W.Header(s, "Range")
	local function noFade() return not ns.db.general.rangeFade end
	W.Toggle(s, Bind("general.rangeFade", "appearance", { label = "Fade players who are out of range" }))
	W.Slider(s, Bind("general.rangeAlpha", "appearance", {
		label = "Opacity when out of range", keywords = { "alpha", "transparency", "fade" }, min = 0.1, max = 0.9, step = 0.05,
		desc = "Lower is fainter.",
		disabled = noFade,
	}))
	W.Toggle(s, Bind("general.rangeBySpell", "appearance", {
		label = "Use my heal's range (40 yards)", keywords = { "distance", "range check" },
		desc = "Priests, druids, shamans and paladins: fade by the range of a heal you know. Other classes use the game's rougher check.",
		disabled = noFade,
	}))

	W.Header(s, "Tanks", "Most groups here have no roles set, so Khalia guesses the tank.")
	W.Toggle(s, {
		label = "Guess the tank when no roles are set", key = "general.guessTank",
		desc = "Uses the raid's main tank mark, Defensive Stance, Bear Form and Righteous Fury. In a group of five it picks one player, or the only Warrior.",
		get = function() return ns.db.general.guessTank end,
		set = function(v) ns.db.general.guessTank = v; ns.Roles:Update() end,
	})
	local function noTankFrames() return not ns.db.general.tankFrames end
	W.Toggle(s, Bind("general.tankFrames", "layout", {
		label = "Tank frames in raids",
		desc = "Each tank in a small block of its own. Unlock to move it.",
	}))
	W.Toggle(s, Bind("general.tankTargets", "layout", {
		label = "Show what each tank is targeting", keywords = { "target of target", "tot", "main tank" },
		disabled = noTankFrames,
	}))
	W.Toggle(s, Bind("general.tankFramesInParty", "layout", {
		label = "Tank frames in a party too",
		disabled = noTankFrames,
	}))
	W.Note(s, "Wrong guess? |cffffffffCtrl+Alt+Right-click|r the player's frame, or type |cffffffff/khalia tank <name>|r, |cffffffff/khalia notank <name>|r or |cffffffff/khalia autotank <name>|r. |cffffffff/khalia tanks|r shows who counts as tank.")

	W.Header(s, "Fun", nil, { "life tap", "warlock", "sound", "groan" })
	local lt = Bind("general.lifeTapSound", "appearance", {
		label = "Groan when a warlock Life Taps",
		desc = "Plays a pained grunt whenever you or a warlock in your group casts Life Tap. Turning it on plays it once.",
	})
	local setLt = lt.set
	lt.set = function(v) setLt(v); if v then ns.LifeTap:Play() end end
	W.Toggle(s, lt)
	local own = Bind("general.lifeTapCustom", "appearance", {
		label = "Use my own sound",
		desc = "Put lifetap.ogg or lifetap.mp3 in your game's Interface\\Khalia folder and restart the game once.",
	})
	local setOwn = own.set
	own.set = function(v) setOwn(v); if ns.db.general.lifeTapSound then ns.LifeTap:Play() end end
	W.Toggle(s, own)

	W.Header(s, "Preview")
	W.Note(s, "Preview shows made-up frames so you can try settings while solo. Pick a group size:")
	W.Dropdown(s, {
		label = "Preview group size", keywords = { "test mode", "fake", "preview" },
		items = { { value = 5, text = "Party (5)" }, { value = 10, text = "Raid (10)" }, { value = 20, text = "Raid (20)" },
			{ value = 25, text = "Raid (25)" }, { value = 40, text = "Raid (40)" } },
		get = function() return ns.TestMode.size end,
		set = function(v)
			ns.TestMode:SetSize(v)
			if not ns.TestMode:IsActive() then ns.TestMode.manual = true; ns.TestMode:Start(v) end
		end,
	})

	W.Header(s, "Troubleshooting", nil, { "status", "probe", "error", "bug" })
	W.Note(s, "|cffffffff/khalia status|r explains why frames or auras are or aren't showing. |cffffffff/khalia probe|r lists which values the game is hiding from addons right now; handy inside a dungeon or in combat.")
	W.Toggle(s, {
		label = "Debug messages in chat", keywords = { "logging", "verbose", "troubleshoot" },
		get = function() return ns.db.debug end,
		set = function(v) ns.db.debug = v end,
	})
end)
