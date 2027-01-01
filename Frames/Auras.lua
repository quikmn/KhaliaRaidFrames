-- Khalia: aura indicators via Blizzard's CustomAuraContainer (Forever 1.60.1).
--
-- In combat, addon code may not read aura data at all. Blizzard's AuraContainer
-- lets us *declare* what to show (filter strings + candidate filters) and gives
-- it our own icon/cooldown/text regions; secure code fills them in, in combat too.
--
-- Constraints honoured here:
--  * All per-button styling happens inside initializeFrame (buttons get locked after).
--  * Containers can't be restyled later, so a style change builds fresh containers
--    (out of combat) and disables the old ones.
--  * Spell-ID matching works for helpful auras on group members (HoTs/buffs),
--    not for debuffs on friendly units (Blizzard blocks that on purpose).
local _, ns = ...
local U, S = ns.Util, ns.Secret
local A = {}
ns.Auras = A

A.rev = 1 -- bump to force containers to be rebuilt

local DISPEL_TYPES = { "Magic", "Curse", "Poison", "Disease", "Bleed" }
A.DISPEL_TYPES = DISPEL_TYPES

ns.Defaults.auras = {
	enabled = true,
	tooltips = false,          -- aura icons capture the mouse if on (blocks click-casting under them)
	countdown = false,         -- seconds left as numbers on buff, debuff, boss and defensive icons

	-- Icon sizes are in pixels on a frame 44 pixels high or more; lower frames get smaller icons (A.IconPx).
	-- Debuffs you can't dispel sit at the right edge of the frame, growing left; the ones you can dispel show in the
	-- middle (dispel.icon below), so the two never share a spot.
	debuffs = { enabled = true, max = 3, size = 12, point = "BOTTOMRIGHT", x = -2, y = 2, grow = "AUTO",
		onlyDispellable = false, swipe = true, stacks = true,
		hideLong = true },  -- skip long debuffs nobody can dispel (Boosted Rest, an hour-long lockout); dispellable ones always show
	-- buffs top left (top right before 0.12.6): the right edge is the debuffs' now, and a frame is too low for both
	buffs   = { enabled = true, max = 3, size = 11, point = "TOPLEFT", x = 2, y = -2, grow = "AUTO",
		source = "mine", swipe = true, stacks = true,  -- mine = my HoTs/buffs, all = raid buffs
		hideLong = true },  -- skip buffs that last over LONG_BUFF seconds (Fortitude, Mark of the Wild): HoTs and shields stay
	-- the long class buffs (Fortitude, Mark of the Wild...) in their own row beside the frame, from anyone; party only
	-- unless inRaid. side = RIGHT | LEFT (outside the frame).
	-- which: "mine" (buffs you can cast) | "all" | "pick" (the families ticked in pick); extra = more spell IDs
	raidbuffs = { enabled = true, side = "LEFT", size = 12, max = 6, inRaid = false, which = "mine",
		pick = { fortitude = true, spirit = true, shadow = true, wild = true, thorns = true, intellect = true,
			might = true, wisdom = true, kings = true, light = true },
		extra = {} },
	missingBuff = true, -- mark players missing your class's long buff (Modules/MissingBuff.lua)
	-- Timer bars that drain as the time runs out. Along the top: your own Renew (priests) or Rejuvenation and
	-- Regrowth (druids), then Weakened Soul (anyone's). Along the bottom (others = true): the same HoTs cast by other
	-- players. renew / rejuv / regrowth turn a spell off in both places. size = thickness in pixels on a 44 pixel
	-- high frame (scaled with the frame's height).
	timers = { ws = true, renew = true, rejuv = true, regrowth = true, others = true, size = 4 },
	boss    = { enabled = true, size = 16, point = "CENTER", x = 0, y = 0 },
	defensive = { enabled = true, size = 12, point = "LEFT", x = 2, y = 0 },
	-- icon: an icon of the debuff you can dispel in the middle of the frame, a little above the health text, edged
	-- in its type's colour, with a soft pulse. Small enough that the name and the health stay readable.
	dispel  = { enabled = true, style = "border", onlyMine = true, thickness = 1,
		icon = true, iconSize = 7, iconPulse = true,
		colors = {
			Magic   = { 0.20, 0.60, 1.00, 1 },
			Curse   = { 0.60, 0.00, 1.00, 1 },
			Poison  = { 0.00, 0.70, 0.20, 1 },
			Disease = { 0.70, 0.45, 0.00, 1 },
			Bleed   = { 0.90, 0.10, 0.10, 1 },
		} },
	-- Grid2-style spell indicators: { name, spells = {ids}, mine, point, size, style = square|icon, color, swipe }
	indicators = {},
	-- Aura filters: [spellID] = "show" (always show, first) | "hide" (never show).
	-- A default the user removed is stored as false so it doesn't come back.
	lists = {
		-- Always show (from anyone): cooldowns a healer wants to see
		[10060] = "show", -- Power Infusion
		[29166] = "show", -- Innervate
		[6346] = "show", -- Fear Ward (10 minutes: "Hide long buffs" would drop it from the buff row)
		[1022] = "show", [5599] = "show", [10278] = "show", -- Blessing of Protection
		[20707] = "show", [20762] = "show", [20763] = "show", [20764] = "show", [20765] = "show", -- Soulstone Resurrection
		-- Always show: raid debuffs that need action (only where the game allows it, see CanFilterDebuff)
		[20475] = "show", -- Living Bomb (Baron Geddon)
		[18173] = "show", -- Burning Adrenaline (Vaelastrasz)
		[23170] = "show", -- Brood Affliction: Bronze (Chromaggus)
		[24328] = "show", -- Corrupted Blood (Hakkar)
		[28169] = "show", -- Mutating Injection (Grobbulus)
		[27808] = "show", -- Frost Blast (Kel'Thuzad)
		[28410] = "show", -- Chains of Kel'Thuzad
		[27819] = "show", -- Detonate Mana (Kel'Thuzad)
		-- Never show: short procs and noise
		[16870] = "hide", [12536] = "hide", [16246] = "hide", -- Clearcasting (druid, mage, shaman)
		[12966] = "hide", [16257] = "hide", -- Flurry (warrior, shaman)
		[12880] = "hide", -- Enrage (warrior talent)
		[15271] = "hide", -- Spirit Tap
		[16886] = "hide", -- Nature's Grace
		[14893] = "hide", -- Inspiration
		[16177] = "hide", -- Ancestral Fortitude
		[11196] = "hide", -- Recently Bandaged
		[15007] = "hide", -- Resurrection Sickness
		-- Never show: tracking (it shows on everyone who has it on)
		[2383] = "hide", [8387] = "hide", -- Find Herbs
		[2580] = "hide", [8388] = "hide", -- Find Minerals
		[2481] = "hide", -- Find Treasure
		[43308] = "hide", -- Find Fish
		[1494] = "hide", [1284017] = "hide", -- Track Beasts
		[5225] = "hide", [19883] = "hide", -- Track Humanoids
		[5500] = "hide", -- Sense Demons
		[5502] = "hide", [5503] = "hide", [1241115] = "hide", -- Sense Undead
		-- Never show: WoW Forever world buffs and lockouts
		[460939] = "hide", [460940] = "hide", [1304678] = "hide", -- Might of Stormwind
		[1229451] = "hide", -- Boosted Rest (camp tent lockout)
	},
}

A.LIST_MODES = { show = "Always show", hide = "Never show" }

------------------------------------------------------------------------
-- The debuff types the big dispel icon shows: the ones your class can dispel, when the icon is on and shows only
-- yours (with "anyone's", nothing is taken out of the debuff row: the icon may show a type you can't dispel).
local CLASS_DISPELS = {
	PRIEST = { Magic = true, Disease = true }, PALADIN = { Magic = true, Poison = true, Disease = true },
	DRUID = { Curse = true, Poison = true }, SHAMAN = { Poison = true, Disease = true }, MAGE = { Curse = true },
}
function A.BigIconTypes()
	local d = ns.db and ns.db.auras and ns.db.auras.dispel
	if not (d and d.icon and d.onlyMine) then return {} end
	local _, class = UnitClass("player")
	local out = {}
	for t in pairs(CLASS_DISPELS[class] or {}) do out[t] = true end
	return out
end

-- Icon size in pixels for a frame this high: `size` on a frame 44 pixels high or more, smaller on lower frames
-- (34 pixel raid frames get about three quarters). Sizes never grow past what is set.
A.ICON_REF_HEIGHT = 44
function A.IconPx(size, height)
	local scale = math.min(1, (height or A.ICON_REF_HEIGHT) / A.ICON_REF_HEIGHT)
	return math.max(4, math.floor((size or 16) * scale + 0.5))
end

-- Availability
------------------------------------------------------------------------
function A:Available()
	if self.available ~= nil then return self.available end
	local ok = pcall(function()
		local probe = CreateFrame("AuraContainer", nil, UIParent, "CustomAuraContainerTemplate")
		assert(probe and probe.AddAuraSlot)
		probe:Hide()
		self.probe = probe
	end)
	self.available = ok
	if not ok and ns.db.debug then ns:Print("Aura containers unavailable on this client; aura indicators disabled.") end
	return ok
end

------------------------------------------------------------------------
-- Frame initializers (run once per aura button, before Blizzard locks it)
------------------------------------------------------------------------
local function NoMouse(b)
	if not ns.db.auras.tooltips then
		pcall(b.EnableMouse, b, false)
	end
end

-- countdown: the client draws the seconds left (the duration itself is hidden from us in combat), sized to the icon.
local function AddCooldown(b, reverse, countdown, size)
	local cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
	cd:SetAllPoints()
	cd:SetReverse(reverse and true or false)
	cd:SetDrawEdge(false)
	if cd.SetHideCountdownNumbers then cd:SetHideCountdownNumbers(not countdown) end
	if countdown and cd.GetCountdownFontString then pcall(function()
		local fs = cd:GetCountdownFontString()
		if fs then U.SetFont(fs, math.max(8, math.floor((size or 16) * 0.55)), "OUTLINE") end
	end) end
	b:SetDurationCooldown(cd)
	return cd
end

local function AddStacks(b, size)
	local n = b:CreateFontString(nil, "OVERLAY")
	U.SetFont(n, math.max(8, math.floor(size * 0.6)), "OUTLINE")
	n:SetPoint("BOTTOMRIGHT", 2, -1)
	b:SetApplicationCount(n)
end

local function IconInit(size, swipe, stacks, countdown)
	return function(b)
		b:SetSize(size, size)
		NoMouse(b)
		local bg = b:CreateTexture(nil, "BACKGROUND")
		bg:SetTexture(U.WHITE)
		bg:SetVertexColor(0, 0, 0, 1)
		bg:SetPoint("TOPLEFT", -1, 1)
		bg:SetPoint("BOTTOMRIGHT", 1, -1)
		local icon = b:CreateTexture(nil, "ARTWORK")
		icon:SetAllPoints()
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		b:SetIcon(icon)
		if swipe or countdown then
			local cd = AddCooldown(b, true, countdown, size)
			if not swipe and cd.SetDrawSwipe then cd:SetDrawSwipe(false) end
		end
		if stacks then AddStacks(b, size) end
	end
end

-- Raid buff icons sit outside the frame, so they never block click-casting: they always take the mouse (tooltip
-- with the time left) and a clock sweep for the time left.
local function RaidBuffInit(size)
	return function(b)
		b:SetSize(size, size)
		pcall(b.EnableMouse, b, true)
		if b.SetMouseClickEnabled then pcall(b.SetMouseClickEnabled, b, false) end
		if b.SetTooltipAnchorPoint then pcall(b.SetTooltipAnchorPoint, b, "ANCHOR_BOTTOMLEFT") end
		local bg = b:CreateTexture(nil, "BACKGROUND")
		bg:SetTexture(U.WHITE)
		bg:SetVertexColor(0, 0, 0, 1)
		bg:SetPoint("TOPLEFT", -1, 1)
		bg:SetPoint("BOTTOMRIGHT", 1, -1)
		local icon = b:CreateTexture(nil, "ARTWORK")
		icon:SetAllPoints()
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		b:SetIcon(icon)
		-- clock sweep over the icon: how much of the buff is used up, nearly black so it reads at this size
		local cd = AddCooldown(b, true)
		if cd.SetSwipeColor then pcall(cd.SetSwipeColor, cd, 0, 0, 0, 0.92) end
	end
end

-- Debuff icons also get a thin dispel-coloured frame.
local function DebuffInit(size, swipe, stacks, countdown)
	local base = IconInit(size, swipe, stacks, countdown)
	return function(b)
		base(b)
		if b.AddDispelTypeTexture then
			local edge = b:CreateTexture(nil, "BORDER")
			edge:SetTexture(U.WHITE)
			edge:SetPoint("TOPLEFT", -1, 1)
			edge:SetPoint("BOTTOMRIGHT", 1, -1)
			pcall(b.AddDispelTypeTexture, b, edge, A:DispelTextureOptions(true))
		end
	end
end

------------------------------------------------------------------------
-- Timer bars (Renew, Rejuvenation, Regrowth, Weakened Soul)
------------------------------------------------------------------------
-- The bars are aura slots like the icons: the client picks the aura and drains the bar itself
-- (AuraButton:SetDurationBar), in combat too, where addons can't read other players' aura times. No Lua runs
-- while a bar drains. Each aura button is anchored to a plain holder frame of ours (v.timerHolder[row]), so a new
-- frame size or thickness only moves the holders and the locked buttons follow.
-- Top stack, from the top edge down: your own Renew, Rejuvenation, Regrowth (only the ones your class casts), then
-- Weakened Soul. Bottom stack, from the bottom edge up: the same HoTs cast by other players. Rows are fixed: a row
-- that is on keeps its place while its spell is not up.
A.WS_COLOR       = { 0.78, 0.68, 1.00, 1 } -- pale lavender: not a dispel colour, not green
A.RENEW_COLOR    = { 0.25, 0.92, 0.35, 1 } -- green
A.REJUV_COLOR    = { 1.00, 0.35, 0.78, 1 } -- pink
A.REGROWTH_COLOR = { 0.10, 0.85, 0.80, 1 } -- teal
A.TIMER_TRACK = { 0, 0, 0, 0.75 }       -- behind the bar: the part already run out
A.TIMER_REF_HEIGHT = 44
A.TIMER_MAX_SHARE = 0.6 -- all bars together cover at most this much of the frame's height; thinner bars beyond that

A.WS_ID = 6788
A.WS_MAX = 15.5 -- Weakened Soul lasts 15 seconds
-- Every spell of that name in the Forever client (all ranks, the Forever and NPC versions), from ForeverAuras'
-- scan of the client's spell names (SpellNameData.lua, client build 70374).
A.RENEW_IDS = { 139, 890, 6074, 6075, 6076, 6077, 6078, 8362, 10927, 10928, 10929, 11640, 22168, 23895, 25058, 25315,
	27606, 28807, 425268, 425269, 425270, 425271, 425272, 425273, 425274, 425275, 425276, 425277, 438341, 450658,
	1232734, 1236151, 1289450 }
A.REJUV_IDS = { 774, 1058, 1430, 2090, 2091, 3627, 8070, 8910, 9839, 9840, 9841, 9842, 9843, 12160, 15981, 20664,
	20701, 25299, 25972, 27532, 28716, 28722, 28723, 28724, 417057, 417058, 417059, 417060, 417061, 417062, 417063,
	417064, 417065, 417066, 417068, 1219706, 1219707, 1219708, 1236307, 1242979, 1280564, 1308568, 1310499, 1310502,
	1317516 }
-- Regrowth: the heal and the HoT have the same spell ID; only the HoT is an aura, so the bar follows it
A.REGROWTH_IDS = { 8936, 8938, 8939, 8940, 8941, 9750, 9856, 9857, 9858, 16561, 20665, 22373, 22695, 27637, 28744,
	436937, 436938, 436939, 436940, 436942, 436943, 436944, 436945, 436946, 1306482 }
-- The names in the client languages, for ranks in your spellbook the lists above don't have
A.RENEW_NAMES = { "Renew", "Erneuerung", "Rénovation", "Renovar", "Rinnovamento", "Обновление", "恢复", "恢復", "소생" }
A.REJUV_NAMES = { "Rejuvenation", "Verjüngung", "Récupération", "Rejuvenecimiento", "Ringiovanimento", "Омоложение",
	"回春术", "回春術", "회복" }
A.REGROWTH_NAMES = { "Regrowth", "Nachwachsen", "Rétablissement", "Recrecimiento", "Ricrescita", "Восстановление",
	"愈合", "癒合", "재생" }

-- The HoTs with bars, in stack order. class = who casts it (their own bar sits at the top).
A.TIMER_HOTS = {
	{ key = "renew",    slot = "Renew",    class = "PRIEST", color = A.RENEW_COLOR,    ids = A.RENEW_IDS,    names = A.RENEW_NAMES },
	{ key = "rejuv",    slot = "Rejuv",    class = "DRUID",  color = A.REJUV_COLOR,    ids = A.REJUV_IDS,    names = A.REJUV_NAMES },
	{ key = "regrowth", slot = "Regrowth", class = "DRUID",  color = A.REGROWTH_COLOR, ids = A.REGROWTH_IDS, names = A.REGROWTH_NAMES },
}
A.TIMER_ROWS = { "renew", "rejuv", "regrowth", "ws", "otherRenew", "otherRejuv", "otherRegrowth" }

-- Thickness in pixels for a frame this high: `size` at 44 pixels, scaled, at least 2, at most a quarter of the frame.
-- With `rows` bars on, all of them together stay within TIMER_MAX_SHARE of the frame (1 pixel each at the least).
function A.TimerBarPx(size, height, rows)
	height = height or A.TIMER_REF_HEIGHT
	local px = math.floor((size or 4) * height / A.TIMER_REF_HEIGHT + 0.5)
	px = math.max(2, math.min(px, math.floor(height / 4)))
	if rows and rows > 0 then
		local cap = math.floor(height * A.TIMER_MAX_SHARE)
		if px * rows > cap then px = math.max(1, math.floor(cap / rows)) end
	end
	return px
end

-- The rows that are on, as { top = { row ids from the top edge }, bottom = { row ids from the bottom edge } }.
-- Your own bar of a HoT shows only if your class casts it.
function A.TimerRows(cfg)
	cfg = cfg or (ns.db and ns.db.auras.timers) or ns.Defaults.auras.timers
	local _, class = UnitClass("player")
	local top, bottom = {}, {}
	for _, h in ipairs(A.TIMER_HOTS) do
		if cfg[h.key] and h.class == class then top[#top + 1] = h.key end
	end
	if cfg.ws then top[#top + 1] = "ws" end
	if cfg.others then
		for _, h in ipairs(A.TIMER_HOTS) do
			if cfg[h.key] then bottom[#bottom + 1] = "other" .. h.slot end
		end
	end
	return { top = top, bottom = bottom }
end

-- The spell IDs of a HoT, worked out once per aura rebuild (not once per button).
local hotSets, hotRev = {}, nil
function A:HotSet(key)
	if hotRev ~= self.rev then hotSets, hotRev = {}, self.rev end
	if hotSets[key] then return hotSets[key] end
	local hot
	for _, h in ipairs(A.TIMER_HOTS) do if h.key == key then hot = h end end
	local set = {}
	for _, id in ipairs(hot.ids) do set[id] = true end
	for _, id in ipairs(self:ResolveSpells(table.concat(hot.names, ","), true)) do set[id] = true end
	hotSets[key] = set
	return set
end
function A:RenewSet() return self:HotSet("renew") end

-- Which auras the Weakened Soul bar takes. The game lets addons pick a debuff on a friendly player by spell ID only
-- when the spell is never secret. Otherwise the bar takes what only Weakened Soul looks like in a group: a debuff
-- with no dispel type, put on by a player, lasting 15 seconds or less.
function A:WeakenedSoulFilters()
	if self:CanFilterDebuff(A.WS_ID) then return { includeSpellIDs = { [A.WS_ID] = true } } end
	local typed = {}
	for _, t in ipairs(DISPEL_TYPES) do typed[t] = true end
	return { excludeDispelTypes = typed, maxDuration = A.WS_MAX, isFromPlayerOrPlayerPet = true }
end

-- Holders: plain frames on the health bar, one per row; created with the button, placed by LayoutTimers.
function A:BuildTimers(btn)
	local v = btn.visual
	if not v or v.timerHolder then return end
	v.timerHolder = {}
	for _, row in ipairs(A.TIMER_ROWS) do v.timerHolder[row] = CreateFrame("Frame", nil, v.over) end
	v.wsHolder, v.renewHolder = v.timerHolder.ws, v.timerHolder.renew
	v.timerRowOn = {}
	-- The edges the aura icons at a TOP or BOTTOM point hang from: the health bar's top and bottom, moved past the
	-- timer bars.
	v.topEdge = CreateFrame("Frame", nil, v.over)
	v.topEdge:SetPoint("TOPLEFT", v.health, "TOPLEFT", 0, 0)
	v.topEdge:SetPoint("TOPRIGHT", v.health, "TOPRIGHT", 0, 0)
	v.topEdge:SetHeight(1)
	v.bottomEdge = CreateFrame("Frame", nil, v.over)
	v.bottomEdge:SetPoint("BOTTOMLEFT", v.health, "BOTTOMLEFT", 0, 0)
	v.bottomEdge:SetPoint("BOTTOMRIGHT", v.health, "BOTTOMRIGHT", 0, 0)
	v.bottomEdge:SetHeight(1)
end

-- What an aura icon at `point` is placed against: below the top bars for the TOP points, above the bottom bars for
-- the BOTTOM points, else the health bar.
function A.IconAnchor(v, point)
	if type(point) == "string" then
		if v.topEdge and point:sub(1, 3) == "TOP" then return v.topEdge end
		if v.bottomEdge and point:sub(1, 6) == "BOTTOM" then return v.bottomEdge end
	end
	return v.health
end

local function PlaceRow(holder, health, side, y, px)
	holder:ClearAllPoints()
	holder:SetPoint(side .. "LEFT", health, side .. "LEFT", 0, y)
	holder:SetPoint(side .. "RIGHT", health, side .. "RIGHT", 0, y)
	holder:SetHeight(px)
end

function A:LayoutTimers(btn)
	local v = btn.visual
	if not (v and v.timerHolder) then return end
	local cfg = ns.db.auras.timers or ns.Defaults.auras.timers
	local L = btn.khaliaLayout or ns.db.layouts.party
	local rows = A.TimerRows(cfg)
	local nTop, nBottom = #rows.top, #rows.bottom
	local px = A.TimerBarPx(cfg.size, L.height, nTop + nBottom)
	local sig = table.concat(rows.top, ",") .. "|" .. table.concat(rows.bottom, ",")
	if v.timerPx == px and v.timerSig == sig then return end
	v.timerPx, v.timerSig = px, sig
	for k in pairs(v.timerRowOn) do v.timerRowOn[k] = nil end
	for i, row in ipairs(rows.top) do
		PlaceRow(v.timerHolder[row], v.health, "TOP", -(i - 1) * px, px)
		v.timerRowOn[row] = true
	end
	for i, row in ipairs(rows.bottom) do
		PlaceRow(v.timerHolder[row], v.health, "BOTTOM", (i - 1) * px, px)
		v.timerRowOn[row] = true
	end
	-- rows that are off have no slot and draw nothing; their holders wait at the top
	for _, row in ipairs(A.TIMER_ROWS) do
		if not v.timerRowOn[row] then PlaceRow(v.timerHolder[row], v.health, "TOP", 0, px) end
	end
	-- icons at the top and bottom move past the bars that are on, so they don't cover them
	local top, bottom = nTop * px, nBottom * px
	v.topEdge:ClearAllPoints()
	v.topEdge:SetPoint("TOPLEFT", v.health, "TOPLEFT", 0, -top)
	v.topEdge:SetPoint("TOPRIGHT", v.health, "TOPRIGHT", 0, -top)
	v.bottomEdge:ClearAllPoints()
	v.bottomEdge:SetPoint("BOTTOMLEFT", v.health, "BOTTOMLEFT", 0, bottom)
	v.bottomEdge:SetPoint("BOTTOMRIGHT", v.health, "BOTTOMRIGHT", 0, bottom)
end

-- A dark track the size of the holder with the coloured bar on it. Full until the client drives it, so a client
-- without duration bars still shows a full band while the aura is up.
function A.NewTimerBar(parent, color)
	local track = parent:CreateTexture(nil, "BACKGROUND")
	track:SetTexture(U.WHITE)
	track:SetVertexColor(A.TIMER_TRACK[1], A.TIMER_TRACK[2], A.TIMER_TRACK[3], A.TIMER_TRACK[4])
	track:SetAllPoints()
	local bar = CreateFrame("StatusBar", nil, parent)
	bar:SetAllPoints()
	bar:SetStatusBarTexture(U.WHITE)
	bar:SetStatusBarColor(color[1], color[2], color[3], color[4] or 1)
	bar:SetMinMaxValues(0, 1)
	bar:SetValue(1)
	return bar, track
end

local function TimerBarInit(holder, color)
	return function(b)
		NoMouse(b)
		b:ClearAllPoints()
		b:SetAllPoints(holder)
		local bar = A.NewTimerBar(b, color)
		b.timerBar = bar
		if b.SetDurationBar then
			local dir = Enum.StatusBarTimerDirection
			pcall(b.SetDurationBar, b, bar, { direction = dir and dir.RemainingTime })
		end
	end
end

local function SquareInit(size, color, swipe)
	return function(b)
		b:SetSize(size, size)
		NoMouse(b)
		local border = b:CreateTexture(nil, "BACKGROUND")
		border:SetTexture(U.WHITE)
		border:SetVertexColor(0, 0, 0, 1)
		border:SetPoint("TOPLEFT", -1, 1)
		border:SetPoint("BOTTOMRIGHT", 1, -1)
		local sq = b:CreateTexture(nil, "ARTWORK")
		sq:SetTexture(U.WHITE)
		sq:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
		sq:SetAllPoints()
		if swipe then AddCooldown(b, true) end
	end
end

function A:DispelTextureOptions(forIcon)
	local map = {}
	for _, t in ipairs(DISPEL_TYPES) do
		local c = ns.db.auras.dispel.colors[t]
		if c then map[t] = CreateColor(c[1], c[2], c[3], c[4] or 1) end
	end
	map.None = CreateColor(0, 0, 0, forIcon and 1 or 0)
	local style = Enum.CustomAuraButtonDispelTypeTextureStyle
	return {
		style = style and style.PreserveAsset or nil,
		showWhenHarmful = true,
		customDispelColorMap = map,
	}
end

-- Big dispel icon: the debuff's icon with a thick edge in its dispel colour, and a soft pulse around it so it
-- catches the eye. The colours come from the client (the debuff's type is hidden from us in combat).
A.DISPEL_ICON_EDGE = 1   -- the edge in the debuff type's colour, in pixels
A.DISPEL_GLOW = { 3, 0.10, 0.40 } -- the pulse: pixels beyond the icon, lowest and highest alpha
A.DISPEL_ICON_MIN = 6    -- the middle icon never gets smaller than this on low frames
function A.DispelIconPx(size, height)
	return math.max(A.DISPEL_ICON_MIN, A.IconPx(size or 7, height))
end
-- Up from the middle so the health text under it stays readable.
function A.DispelIconY(size) return math.floor(size * 0.35 + 0.5) end

local function DispelIconInit(health, size, pulse)
	return function(b)
		b:SetSize(size, size)
		NoMouse(b)
		b:ClearAllPoints()
		b:SetPoint("CENTER", health, "CENTER", 0, A.DispelIconY(size))
		if b.SetFrameLevel then b:SetFrameLevel(b:GetFrameLevel() + 6) end
		local opts = A:DispelTextureOptions(true)
		local edge = b:CreateTexture(nil, "BACKGROUND")
		edge:SetTexture(U.WHITE)
		local e = A.DISPEL_ICON_EDGE
		edge:SetPoint("TOPLEFT", -e, e)
		edge:SetPoint("BOTTOMRIGHT", e, -e)
		local icon = b:CreateTexture(nil, "ARTWORK")
		icon:SetAllPoints()
		icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		b:SetIcon(icon)
		if b.AddDispelTypeTexture then pcall(b.AddDispelTypeTexture, b, edge, opts) end
		AddCooldown(b, true)
		if pulse then pcall(function()
			-- the glow lives on its own frame so its alpha can be animated
			local holder = CreateFrame("Frame", nil, b)
			local G = A.DISPEL_GLOW
			holder:SetPoint("TOPLEFT", -G[1], G[1])
			holder:SetPoint("BOTTOMRIGHT", G[1], -G[1])
			holder:SetFrameLevel(math.max(0, b:GetFrameLevel() - 1))
			local glow = holder:CreateTexture(nil, "BACKGROUND")
			glow:SetTexture(U.WHITE)
			glow:SetAllPoints()
			if b.AddDispelTypeTexture then pcall(b.AddDispelTypeTexture, b, glow, opts) end
			local ag = holder:CreateAnimationGroup()
			ag:SetLooping("BOUNCE")
			local a = ag:CreateAnimation("Alpha")
			a:SetFromAlpha(G[2])
			a:SetToAlpha(G[3])
			a:SetDuration(0.6)
			a:SetSmoothing("IN_OUT")
			holder:SetAlpha(G[2])
			ag:Play()
		end) end
	end
end

-- Dispel highlight: the slot frame covers the health bar; its textures are
-- recoloured by the secure code according to the debuff's dispel type.
local function DispelInit(btnVisual)
	local D = ns.db.auras.dispel
	return function(b)
		NoMouse(b)
		b:ClearAllPoints()
		b:SetAllPoints(btnVisual)
		local opts = A:DispelTextureOptions(false)
		local function tex(layer)
			local t = b:CreateTexture(nil, layer or "OVERLAY")
			t:SetTexture(U.WHITE)
			pcall(b.AddDispelTypeTexture, b, t, opts)
			return t
		end
		if D.style == "overlay" or D.style == "both" then
			local t = tex("ARTWORK")
			t:SetAllPoints()
			t:SetAlpha(D.style == "both" and 0.22 or 0.35)
		end
		if D.style == "overlay" then
			return
		elseif D.style == "icon" then
			b:ClearAllPoints()
			b:SetSize(14, 14)
			b:SetPoint("TOPRIGHT", btnVisual, "TOPRIGHT", -2, -2)
			local t = tex("ARTWORK")
			t:SetAllPoints()
		else -- border (and "both")
			local th = D.thickness
			local top = tex(); top:SetPoint("TOPLEFT"); top:SetPoint("TOPRIGHT"); top:SetHeight(th)
			local bot = tex(); bot:SetPoint("BOTTOMLEFT"); bot:SetPoint("BOTTOMRIGHT"); bot:SetHeight(th)
			local lft = tex(); lft:SetPoint("TOPLEFT"); lft:SetPoint("BOTTOMLEFT"); lft:SetWidth(th)
			local rgt = tex(); rgt:SetPoint("TOPRIGHT"); rgt:SetPoint("BOTTOMRIGHT"); rgt:SetWidth(th)
		end
	end
end

------------------------------------------------------------------------
-- Container construction
------------------------------------------------------------------------
local GROW = {
	RIGHT = { 1, -1, 0 }, LEFT = { -1, -1, 0 },   -- horizontal axis
	UP    = { 1, 1, 1 },  DOWN = { 1, -1, 1 },    -- vertical axis
}

local function NewContainer(btn)
	local c = CreateFrame("AuraContainer", nil, btn.visual.over, "CustomAuraContainerTemplate")
	if c.SetEditModePreviewEnabled then pcall(c.SetEditModePreviewEnabled, c, false) end
	return c
end

-- grow "AUTO" (the default): icons in a corner grow into the frame: a left corner grows right, a right corner left. Growing the other way puts
-- them outside the frame, under the raid buff row (left) or off to the side, where they can't be seen.
function A.InwardGrow(point)
	return point and point:find("RIGHT") and "LEFT" or "RIGHT"
end

local function ConfigureFlow(c, point, grow)
	local g = GROW[(grow == nil or grow == "AUTO") and A.InwardGrow(point) or grow] or GROW.RIGHT
	local FD = AnchorUtil and AnchorUtil.FlowDirection
	local FA = AnchorUtil and AnchorUtil.FlowLayoutAxis
	if FA then c:SetFlowLayoutAxis(g[3] == 1 and FA.Vertical or FA.Horizontal) end
	c:SetFlowLayoutAnchorPoint(point)
	if FD then
		local h = g[1] == 1 and FD.Right or FD.Left
		local v = g[2] == 1 and FD.Up or FD.Down
		c:SetFlowLayoutGrowthDirection(h, v)
	end
end

local function AddGroup(c, key, filter, max, init, sortMethod, candidate, order)
	c:AddAuraGroup(key, filter, {
		maxFrameCount = max,
		initializeFrame = init,
		sortMethod = sortMethod or AuraContainerSortMethod.Default,
		candidateFilters = candidate,
		layout = { elementSpacing = 1, lineSpacing = 1, layoutIndex = order },
	})
end

-- One flowing row of icons. Spells on the "always show" list come first (from
-- anyone); the normal group skips both listed and hidden spells.
local LONG_BUFF = 601   -- 10 minutes: Thorns, Inner Fire and Fear Ward stay; hour-long buffs (Fortitude, Mark) go

-- Big defensives (Classic): the game's BIG_DEFENSIVE flag lets ordinary buffs through on Forever (Arcane Intellect,
-- Find Herbs), so the slot only shows these. Spells the game won't let addons check by ID simply don't show.
local BIG_DEFENSIVES = {}
for _, id in ipairs({
	871, -- Shield Wall
	12975, 12976, -- Last Stand
	5277, -- Evasion
	642, 1020, -- Divine Shield
	498, 5573, -- Divine Protection
	1022, 5599, 10278, -- Blessing of Protection
	11958, -- Ice Block
	19263, -- Deterrence
	22812, -- Barkskin
	22842, 22845, -- Frenzied Regeneration
}) do BIG_DEFENSIVES[id] = true end
A.BIG_DEFENSIVES = BIG_DEFENSIVES
local LONG_DEBUFF = 600

-- The long class buffs, every rank in the Forever client (EverlookDB spells table: Fortitude, Prayer of Fortitude,
-- Divine Spirit, Prayer of Spirit, Shadow Protection, Prayer of Shadow Protection, Mark and Gift of the Wild, Arcane
-- Intellect and Brilliance, the Blessings and Greater Blessings; item and NPC versions included).
A.BUFF_FAMILIES = {
	fortitude = { 1243, 1244, 1245, 2791, 10937, 10938, 10939, 10940, 13864, 23947, 23948, -- Power Word: Fortitude
		21562, 21564, 450086 }, -- Prayer of Fortitude
	spirit    = { 14752, 14818, 14819, 16875, 27841, 27681 }, -- Divine Spirit, Prayer of Spirit
	shadow    = { 976, 977, 1279, 7235, 7241, 7242, 7243, 7244, 10957, 10958, 16874, 17548, 27683 }, -- Shadow Protection
	wild      = { 1126, 5232, 5234, 5286, 5287, 6756, 8907, 8908, 9884, 9885, 16878, 24752, 364163, 1291335, 1310503,
		21849, 21850 }, -- Mark of the Wild, Gift of the Wild
	thorns    = { 467, 782, 1075, 8914, 9756, 9910, 15438, 16877, 21335, 21337, 22128, 22351, 22696, 25640, 25777,
		438294, 438326, 1213813, 1213816, 1213834, 1236308, 1291338, 1312955 }, -- Thorns (every Thorns in the client)
	intellect = { 1459, 1460, 1461, 10156, 10157, 13326, 16876, 364161, 23028 }, -- Arcane Intellect, Arcane Brilliance
	might     = { 19740, 19834, 19835, 19836, 19837, 19838, 25291, 25782, 25916 }, -- Blessing of Might, Greater
	wisdom    = { 19742, 19850, 19852, 19853, 19854, 25290, 25894, 25918 }, -- Blessing of Wisdom, Greater
	kings     = { 20217, 1213408, 25898 }, -- Blessing of Kings, Greater
	light     = { 26650 }, -- Blessing of Light
}
-- in the order the options list them; cast = the spell that tells us you can give it
A.BUFF_FAMILY_INFO = {
	{ key = "fortitude", label = "Fortitude", class = "Priest", cast = "Power Word: Fortitude" },
	{ key = "spirit",    label = "Divine Spirit", class = "Priest", cast = "Divine Spirit" },
	{ key = "shadow",    label = "Shadow Protection", class = "Priest", cast = "Shadow Protection" },
	{ key = "wild",      label = "Mark of the Wild", class = "Druid", cast = "Mark of the Wild" },
	{ key = "thorns",    label = "Thorns", class = "Druid", cast = "Thorns" },
	{ key = "intellect", label = "Arcane Intellect", class = "Mage", cast = "Arcane Intellect" },
	{ key = "might",     label = "Blessing of Might", class = "Paladin", cast = "Blessing of Might" },
	{ key = "wisdom",    label = "Blessing of Wisdom", class = "Paladin", cast = "Blessing of Wisdom" },
	{ key = "kings",     label = "Blessing of Kings", class = "Paladin", cast = "Blessing of Kings" },
	{ key = "light",     label = "Blessing of Light", class = "Paladin", cast = "Blessing of Light" },
}
local RAID_BUFFS = {}
for _, list in pairs(A.BUFF_FAMILIES) do
	for _, id in ipairs(list) do RAID_BUFFS[id] = true end
end
A.RAID_BUFFS = RAID_BUFFS

-- The families you can cast yourself (from your spellbook). Empty for classes without a raid buff.
function A:MyBuffFamilies()
	local mine = {}
	for _, f in ipairs(A.BUFF_FAMILY_INFO) do
		if #self:ResolveSpells(f.cast, true) > 0 then mine[f.key] = true end
	end
	return mine
end

-- The spell IDs the raid buff row shows, per the "which" setting. Classes with no raid buff of their own see all
-- of them under "mine". Extra IDs are always added; the Aura filters' never-show list still hides spells.
function A:RaidBuffSet()
	local cfg = ns.db.auras.raidbuffs
	local which = cfg.which or "mine"
	local families
	if which == "pick" then
		families = cfg.pick or {}
	elseif which == "mine" then
		families = self:MyBuffFamilies()
		if not next(families) then which = "all" end
	end
	local set = {}
	for key, list in pairs(A.BUFF_FAMILIES) do
		if which == "all" or families[key] then
			for _, id in ipairs(list) do set[id] = true end
		end
	end
	for _, id in ipairs(cfg.extra or {}) do
		if tonumber(id) then set[tonumber(id)] = true end
	end
	return set
end

-- Learning a buff (or a new rank) changes "mine": rebuild then, not on every SPELLS_CHANGED.
local mineKey
ns:RegisterEvent("SPELLS_CHANGED", function()
	if not ns.db or (ns.db.auras.raidbuffs.which or "mine") ~= "mine" then return end
	local keys = {}
	for key in pairs(A:MyBuffFamilies()) do keys[#keys + 1] = key end
	table.sort(keys)
	local k = table.concat(keys, ",")
	if mineKey ~= nil and k ~= mineKey then A:Refresh() end
	mineKey = k
end)

-- The raid buff row shows in a party (and solo); in a raid only when asked to.
function A.RaidBuffsShown()
	local cfg = ns.db.auras.raidbuffs
	return cfg and cfg.enabled and (cfg.inRaid or not IsInRaid()) and true or false
end

local function AddGroupContainer(btn, key, filter, cfg, init, sortMethod, lists, listedFilter, mainExtra)
	local c = NewContainer(btn)
	c:ClearAllPoints()
	c:SetPoint(cfg.point, A.IconAnchor(btn.visual, cfg.point), cfg.point, cfg.x or 0, cfg.y or 0)
	ConfigureFlow(c, cfg.point, cfg.grow)
	if lists.show then
		AddGroup(c, key .. "Listed", listedFilter, cfg.max, init, sortMethod, { includeSpellIDs = lists.show }, 1)
	end
	local candidate = mainExtra or {}
	if lists.skip then candidate.excludeSpellIDs = lists.skip end
	AddGroup(c, key, filter, cfg.max, init, sortMethod, next(candidate) and candidate or nil, 2)
	return c
end

------------------------------------------------------------------------
-- Aura filters (always show / never show)
------------------------------------------------------------------------
-- Turn the saved list into the spell-ID sets the containers take.
-- Returns { show = {[id]=true} | nil, hide = ... | nil, skip = show+hide | nil }.
function A.ListSets(lists)
	local show, hide, skip = {}, {}, {}
	for key, mode in pairs(lists or {}) do
		local id = tonumber(key)
		if id and mode == "show" then show[id] = true; skip[id] = true end
		if id and mode == "hide" then hide[id] = true; skip[id] = true end
	end
	return { show = next(show) and show or nil, hide = next(hide) and hide or nil, skip = next(skip) and skip or nil }
end

function A:ListMode(id)
	local m = ns.db.auras.lists[tonumber(id) or id]
	return (m == "show" or m == "hide") and m or nil
end

-- mode: "show" | "hide" | nil (remove). Rebuilds containers out of combat.
function A:SetListMode(id, mode, noRefresh)
	id = tonumber(id)
	if not id or id < 1 or id ~= math.floor(id) then return false end
	local lists = ns.db.auras.lists
	if mode == "show" or mode == "hide" then
		lists[id] = mode
	elseif ns.Defaults.auras.lists[id] ~= nil then
		lists[id] = false -- remember that a default was removed
	else
		lists[id] = nil
	end
	if not noRefresh then self:Refresh() end
	return true
end

-- Sorted entries for the options page: { id, mode, name }.
function A:ListEntries(mode)
	local out = {}
	for id, m in pairs(ns.db.auras.lists) do
		if m == mode then
			out[#out + 1] = { id = id, mode = m, name = ns.ClickCast.SpellName(id) or ("Spell " .. id) }
		end
	end
	table.sort(out, function(a, b)
		if a.name ~= b.name then return a.name < b.name end
		return a.id < b.id
	end)
	return out
end

function A:ResetLists()
	ns.db.auras.lists = U.CopyTable(ns.Defaults.auras.lists)
	self:Refresh()
end

-- Debuffs on friendly players can only be filtered by spell ID when the game
-- marks the spell "never secret" (Blizzard's rule). true / false / nil (unknown).
function A:CanFilterDebuff(id)
	if not (C_Secrets and C_Secrets.GetSpellAuraSecrecy) then return nil end
	local ok, level = pcall(C_Secrets.GetSpellAuraSecrecy, id)
	if not ok or S.IsSecret(level) or level == nil then return nil end
	local never = Enum.SecrecyLevel and Enum.SecrecyLevel.NeverSecret or 0
	return level == never
end

-- Plain-text export: one "show <id> <name>" / "hide <id> <name>" per line.
function A:ExportLists()
	local lines = { "# Khalia aura filters: show = always show, hide = never show" }
	for _, mode in ipairs({ "show", "hide" }) do
		for _, e in ipairs(self:ListEntries(mode)) do
			lines[#lines + 1] = string.format("%s %d %s", mode, e.id, e.name)
		end
	end
	return table.concat(lines, "\n")
end

local MODE_WORDS = { show = "show", always = "show", whitelist = "show", hide = "hide", never = "hide", blacklist = "hide" }

-- Reads the export format back. Also accepts spell names ("hide Flurry") when
-- the name can be looked up. replace = start from an empty list.
-- Returns the number of entries read and the lines that couldn't be read.
function A:ImportLists(text, replace)
	local changes, bad = {}, {}
	for raw in (text or ""):gmatch("[^\r\n]+") do
		local line = raw:gsub("#.*$", ""):gsub("^%s+", ""):gsub("%s+$", "")
		if line ~= "" then
			local word, rest = line:match("^(%a+)%s+(.+)$")
			local mode = word and MODE_WORDS[word:lower()]
			local ids = {}
			if mode then
				local num = tonumber(rest:match("^(%d+)"))
				if num then ids = { num } else ids = self:ResolveSpells(rest) end
			end
			if mode and #ids > 0 then
				for _, id in ipairs(ids) do changes[#changes + 1] = { id, mode } end
			else
				bad[#bad + 1] = raw
			end
		end
	end
	if replace and #changes > 0 then
		local ids = {}
		for id in pairs(ns.db.auras.lists) do ids[#ids + 1] = id end
		for _, id in ipairs(ids) do self:SetListMode(id, nil, true) end
	end
	for _, c in ipairs(changes) do self:SetListMode(c[1], c[2], true) end
	self:Refresh()
	return #changes, bad
end

-- The auras a player has right now, for the picker. Out of combat only (addons
-- can't read auras in combat). Returns a list, or nil and a reason.
function A:CurrentAuras(unit)
	if not unit or not UnitExists(unit) then return nil, "Nobody to read auras from." end
	if not ns.Roles.AurasReadable() then return nil, "Auras can't be read in combat." end
	local byIndex = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
	if not byIndex then return nil, "This client can't list auras." end
	local out, seen = {}, {}
	for _, filter in ipairs({ "HARMFUL", "HELPFUL" }) do
		for i = 1, 40 do
			local ok, data = pcall(byIndex, unit, i, filter)
			if not ok or type(data) ~= "table" then break end
			local id = S.Plain(data.spellId, nil)
			if id and not seen[id] then
				seen[id] = true
				out[#out + 1] = {
					id = id, harmful = filter == "HARMFUL",
					name = S.Plain(data.name, nil) or ns.ClickCast.SpellName(id) or ("Spell " .. id),
					icon = S.Plain(data.icon, nil),
				}
			end
		end
	end
	return out
end

function A:BuildContainers(btn)
	local D = ns.db.auras
	local set = {}
	local v = btn.visual
	local lists = A.ListSets(D.lists)
	local h = (btn.khaliaLayout or ns.db.layouts.party).height
	local function px(size) return A.IconPx(size, h) end
	-- Hidden spells are skipped everywhere (boss slot, dispel highlight, defensives too).
	local function hidden(extra)
		if not lists.hide then return extra end
		extra = extra or {}
		extra.excludeSpellIDs = lists.hide
		return extra
	end

	if D.debuffs.enabled then
		local cfg = D.debuffs
		-- The game doesn't let addons filter other players' debuffs by spell, so long lockouts can't be listed away.
		-- Instead: dispellable debuffs always show; the rest only when they last LONG_DEBUFF seconds or less.
		local typed = {}
		for _, t in ipairs(DISPEL_TYPES) do typed[t] = true end
		-- what the big dispel icon in the middle already shows (the types you can dispel) stays out of this row,
		-- so a debuff isn't shown twice on one frame
		local mine = A.BigIconTypes()
		local rowTyped = {}
		for t in pairs(typed) do if not mine[t] then rowTyped[t] = true end end
		local init = DebuffInit(px(cfg.size), cfg.swipe, cfg.stacks, D.countdown)
		local extra
		if cfg.hideLong then extra = { excludeDispelTypes = typed, maxDuration = LONG_DEBUFF }
		elseif next(mine) then extra = { excludeDispelTypes = mine } end
		local c = AddGroupContainer(btn, "debuffs", "HARMFUL", cfg, init,
			AuraContainerSortMethod.UnitFrameDebuff, lists, "HARMFUL", extra)
		if cfg.hideLong and next(rowTyped) then
			AddGroup(c, "debuffsDispel", "HARMFUL", cfg.max, init, AuraContainerSortMethod.UnitFrameDebuff,
				hidden({ includeDispelTypes = rowTyped }), 2)
		end
		if cfg.onlyDispellable and c.SetAuraProcessingPolicy and CustomAuraContainerAuraProcessingPolicy then
			c:SetAuraProcessingPolicy(CustomAuraContainerAuraProcessingPolicy.ProcessAura, { displayOnlyDispellableDebuffs = true })
		end
		set[#set + 1] = c
	end

	local rbSet = D.raidbuffs and D.raidbuffs.enabled and self:RaidBuffSet() or nil
	if rbSet and not next(rbSet) then rbSet = nil end
	if rbSet then
		local cfg = D.raidbuffs
		local c = NewContainer(btn)
		c:ClearAllPoints()
		local left = cfg.side == "LEFT"
		if left then c:SetPoint("TOPRIGHT", btn, "TOPLEFT", -2, 0) else c:SetPoint("TOPLEFT", btn, "TOPRIGHT", 2, 0) end
		ConfigureFlow(c, left and "TOPRIGHT" or "TOPLEFT", left and "LEFT" or "RIGHT")
		-- sorted by name: the same buff sits in the same column on every frame, and nothing shifts as timers run
		AddGroup(c, "raidbuffs", "HELPFUL", cfg.max, RaidBuffInit(px(cfg.size)),
			AuraContainerSortMethod.NameOnly or AuraContainerSortMethod.Default,
			hidden({ includeSpellIDs = rbSet }), 1)
		c:SetShown(A.RaidBuffsShown())
		btn.raidBuffs = c
		set[#set + 1] = c
	else
		btn.raidBuffs = nil
	end

	if D.buffs.enabled then
		local cfg = D.buffs
		-- RAID_IN_COMBAT relies on a per-spell "show on raid frames" flag that classic-era
		-- spells (Renew, Rejuvenation) may not carry on Forever, so it hid them.
		local filter = cfg.source == "all" and "HELPFUL" or "HELPFUL|PLAYER"
		-- long buffs (30-minute raid buffs) hidden by default; the "always show" list still shows them
		-- the raid buff row has those: keep them out of this row while it shows
		local own = lists
		-- spells with their own icon (Prayer of Mending in the corner) stay out of this row: one icon each
		local iconIds = {}
		for _, ind in ipairs(D.indicators or {}) do
			if ind.enabled ~= false and ind.style == "icon" and not ind.harmful then
				for _, id in ipairs(ind.spells or {}) do iconIds[id] = true end
			end
		end
		if rbSet or next(iconIds) then
			local skip = {}
			for id in pairs(lists.skip or {}) do skip[id] = true end
			for id in pairs(rbSet or {}) do skip[id] = true end
			for id in pairs(iconIds) do skip[id] = true end
			own = { show = lists.show, hide = lists.hide, skip = skip }
		end
		set[#set + 1] = AddGroupContainer(btn, "buffs", filter, cfg, IconInit(px(cfg.size), cfg.swipe, cfg.stacks, D.countdown),
			AuraContainerSortMethod.ExpirationOnly, own, "HELPFUL", cfg.hideLong and { maxDuration = LONG_BUFF } or nil)
	end

	-- One container for all manually-anchored slots.
	local slots = NewContainer(btn)
	slots:SetAllPoints(v.health)
	local anySlot = false

	if D.dispel.enabled then
		local filter = D.dispel.onlyMine and "HARMFUL|RAID" or "HARMFUL|RAID_PLAYER_DISPELLABLE"
		slots:AddAuraSlot("dispel", filter, { initializeFrame = DispelInit(v), candidateFilters = hidden() })
		anySlot = true
	end
	-- the big icon follows the same "who can dispel it" choice; it works even with the highlight off
	if D.dispel.icon then
		local filter = D.dispel.onlyMine and "HARMFUL|RAID" or "HARMFUL|RAID_PLAYER_DISPELLABLE"
		slots:AddAuraSlot("dispelIcon", filter, {
			initializeFrame = DispelIconInit(v.health, A.DispelIconPx(D.dispel.iconSize, h), D.dispel.iconPulse ~= false),
			candidateFilters = hidden(),
			sortMethod = AuraContainerSortMethod.UnitFrameDebuff,
		})
		anySlot = true
	end

	if D.boss.enabled then
		local cfg = D.boss
		slots:AddAuraSlot("boss", "HARMFUL", {
			candidateFilters = hidden({ isBossOrRoleAura = true }),
			sortMethod = AuraContainerSortMethod.UnitFrameDebuff,
			initializeFrame = function(b)
				IconInit(px(cfg.size), true, true, D.countdown)(b)
				b:ClearAllPoints()
				b:SetPoint(cfg.point, A.IconAnchor(v, cfg.point), cfg.point, cfg.x, cfg.y)
			end,
		})
		anySlot = true
	end

	if D.defensive.enabled then
		local cfg = D.defensive
		local ids = {}
		for id in pairs(BIG_DEFENSIVES) do if not (lists.hide and lists.hide[id]) then ids[id] = true end end
		slots:AddAuraSlot("defensive", "HELPFUL", {
			sortMethod = AuraContainerSortMethod.BigDefensive,
			candidateFilters = { includeSpellIDs = ids },
			initializeFrame = function(b)
				IconInit(px(cfg.size), true, false, D.countdown)(b)
				b:ClearAllPoints()
				b:SetPoint(cfg.point, A.IconAnchor(v, cfg.point), cfg.point, cfg.x, cfg.y)
			end,
		})
		anySlot = true
	end

	-- Each timer bar is added on its own: a slot the client refuses loses that bar, not the frame's other auras.
	local function timerSlot(key, filter, holder, color, candidate)
		local ok, err = pcall(slots.AddAuraSlot, slots, key, filter, { initializeFrame = TimerBarInit(holder, color), candidateFilters = candidate })
		if not ok then
			self.lastError = tostring(err)
			if ns.db.debug then ns:Print("Timer bar " .. key .. " refused: " .. tostring(err)) end
		end
		return ok
	end
	local T = D.timers
	if T then
		local rows = A.TimerRows(T)
		local on = {}
		for _, row in ipairs(rows.top) do on[row] = true end
		for _, row in ipairs(rows.bottom) do on[row] = true end
		local H = v.timerHolder
		-- your own HoTs at the top: "PLAYER" takes only auras you cast
		for _, h in ipairs(A.TIMER_HOTS) do
			if on[h.key] then
				timerSlot("timer" .. h.slot, "HELPFUL|PLAYER", H[h.key], h.color, { includeSpellIDs = self:HotSet(h.key) })
				anySlot = true
			end
		end
		if on.ws then
			local f = self:WeakenedSoulFilters()
			if not timerSlot("timerWS", "HARMFUL", H.ws, A.WS_COLOR, f) and f.isFromPlayerOrPlayerPet then
				-- a client without the "cast by a player" filter: the bar takes typeless short debuffs from anyone
				f.isFromPlayerOrPlayerPet = nil
				timerSlot("timerWS2", "HARMFUL", H.ws, A.WS_COLOR, f)
			end
			anySlot = true
		end
		-- other players' HoTs at the bottom: "!PLAYER" takes only auras you did not cast, so your own never shows
		-- twice. A client that refuses the filter gets no bottom bar (not one that would take yours as well).
		for _, h in ipairs(A.TIMER_HOTS) do
			local row = "other" .. h.slot
			if on[row] then
				timerSlot("timerOther" .. h.slot, "HELPFUL|!PLAYER", H[row], h.color, { includeSpellIDs = self:HotSet(h.key) })
				anySlot = true
			end
		end
	end

	for i, ind in ipairs(D.indicators) do
		if ind.enabled ~= false and ind.spells and #ind.spells > 0 then
			local ids = {}
			for _, id in ipairs(ind.spells) do ids[id] = true end
			local init = ind.style == "icon" and IconInit(px(ind.size), ind.swipe, true) or SquareInit(px(ind.size), ind.color, ind.swipe)
			-- harmful = a debuff marker (Weakened Soul, Forbearance); it shows only if the game lets addons pick it by ID
			local filter = ind.harmful and "HARMFUL" or ind.mine and "HELPFUL|PLAYER" or "HELPFUL"
			slots:AddAuraSlot("ind" .. i, filter, {
				candidateFilters = { includeSpellIDs = ids },
				initializeFrame = function(b)
					init(b)
					b:ClearAllPoints()
					b:SetPoint(ind.point, A.IconAnchor(v, ind.point), ind.point, ind.x or 0, ind.y or 0)
				end,
			})
			anySlot = true
		end
	end

	if anySlot then
		set[#set + 1] = slots
	else
		slots:Hide()
	end
	return set
end

------------------------------------------------------------------------
-- Button hooks (called from Buttons)
------------------------------------------------------------------------
function A:Build(btn)
	btn.auraContainers = {}
	self:BuildTimers(btn)
end

local function DisableSet(set)
	for _, c in ipairs(set or {}) do
		pcall(c.SetEnabled, c, false)
		c:Hide()
	end
end

-- Settings or the frame's height changed since this button's containers were built.
function A:Stale(btn)
	return btn.auraRev ~= self.rev or btn.auraH ~= (btn.khaliaLayout or ns.db.layouts.party).height
end

-- (Re)build this button's containers if settings changed. Out of combat only.
function A:Layout(btn)
	self:LayoutTimers(btn) -- plain frames: fine in combat, and for preview buttons
	if btn.fake then return end
	-- icon sizes follow the frame's height: a new height builds the containers again (out of combat)
	local h = (btn.khaliaLayout or ns.db.layouts.party).height
	if btn.auraRev == self.rev and btn.auraH == h then return end
	if InCombatLockdown() then return end
	-- Built lazily: only buttons that actually show a player get containers.
	if not btn.unit and not btn.auraContainers[1] then return end
	if not ns.db.auras.enabled or not self:Available() then
		DisableSet(btn.auraContainers)
		btn.auraContainers = {}
		btn.auraRev, btn.auraH = self.rev, h
		return
	end
	DisableSet(btn.auraContainers)
	local ok, set = pcall(self.BuildContainers, self, btn)
	if not ok then
		self.lastError = tostring(set)
		if ns.db.debug then ns:Print("Aura setup failed: " .. tostring(set)) end
		set = {}
	end
	btn.auraContainers = set
	btn.auraRev, btn.auraH = self.rev, h
	self:SetUnit(btn, btn.unit)
end

function A:SetUnit(btn, unit)
	for _, c in ipairs(btn.auraContainers or {}) do
		pcall(function()
			if unit then
				c:SetUnit(unit)
				c:SetEnabled(true)
			else
				c:SetEnabled(false)
			end
		end)
	end
end

function A:Update(btn)
	if btn.fake then return end
	if btn.unit and self:Stale(btn) and not InCombatLockdown() then
		self:Layout(btn) -- also sets the unit
		btn.auraUnit = btn.unit
		return
	end
	if btn.auraUnit ~= btn.unit then
		btn.auraUnit = btn.unit
		self:SetUnit(btn, btn.unit)
	end
end

-- Settings changed: rebuild every button's containers (deferred if in combat).
function A:Refresh()
	self.rev = self.rev + 1
	ns:RunOutOfCombat("auras-refresh", function()
		for _, btn in ipairs(ns.Buttons.all) do self:Layout(btn) end
		if ns.TestMode then ns.TestMode:Relayout() end
	end)
end

-- Joining or leaving a raid shows or hides the raid buff rows (plain frames: fine in combat too).
ns:RegisterEvent("GROUP_ROSTER_UPDATE", function()
	if not ns.Buttons then return end
	local shown = A.RaidBuffsShown()
	for _, btn in ipairs(ns.Buttons.all) do
		if btn.raidBuffs then btn.raidBuffs:SetShown(shown) end
	end
end)

-- Buttons that got a player during combat build their containers afterwards.
ns:RegisterEvent("PLAYER_REGEN_ENABLED", function()
	if not ns.Buttons then return end
	for _, btn in ipairs(ns.Buttons.all) do
		if btn.unit and A:Stale(btn) then A:Layout(btn) end
	end
end)

------------------------------------------------------------------------
-- Spell lookup for indicator setup (spell info is never secret)
------------------------------------------------------------------------
-- Accepts "774, 8936" or "Rejuvenation". For names, every rank in the player's
-- spellbook is included (Forever keeps separate IDs per rank).
function A:ResolveSpells(text, knownOnly)
	local ids, seen = {}, {}
	local function add(id)
		if type(id) == "number" and not seen[id] then seen[id] = true; ids[#ids + 1] = id end
	end
	for piece in (text or ""):gmatch("[^,;]+") do
		local token = piece:gsub("^%s+", ""):gsub("%s+$", "")
		local num = tonumber(token)
		if num then
			add(num)
		elseif token ~= "" then
			local lower = token:lower()
			if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines then
				local bank = Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
				for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
					local info = C_SpellBook.GetSpellBookSkillLineInfo(line)
					if info then
						for slot = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
							local item = C_SpellBook.GetSpellBookItemInfo(slot, bank)
							if item and item.spellID and item.name and item.name:lower() == lower then
								add(item.spellID)
							end
						end
					end
				end
			end
			if not knownOnly and C_Spell and C_Spell.GetSpellInfo then
				local info = C_Spell.GetSpellInfo(token)
				if info and info.spellID then add(info.spellID) end
			end
		end
	end
	return ids
end

function A:AddIndicator(name, spells, extra, noRefresh)
	local list = ns.db.auras.indicators
	local ind = {
		enabled = true, name = name, spells = spells, mine = true,
		point = "TOPLEFT", x = 2, y = -2, size = 8, style = "square",
		color = { 0.3, 1, 0.4, 1 }, swipe = false,
	}
	for k, v in pairs(extra or {}) do ind[k] = v end
	list[#list + 1] = ind
	if not noRefresh then self:Refresh() end
	return #list
end

------------------------------------------------------------------------
-- Class presets: the HoTs and shields a healer usually tracks, as small
-- coloured squares along the top edge. Only spells you know are added.
------------------------------------------------------------------------
local PRESET_SLOTS = {
	{ point = "TOP", x = -12, y = -2, color = { 0.30, 1.00, 0.40, 1 } },
	{ point = "TOP", x = 0,   y = -2, color = { 1.00, 0.85, 0.20, 1 } },
	{ point = "TOP", x = 12,  y = -2, color = { 0.35, 0.65, 1.00, 1 } },
	{ point = "TOP", x = 24,  y = -2, color = { 1.00, 0.45, 0.85, 1 } },
}

-- Classic spells only. A table entry is a spell you don't cast yourself (a debuff from your own spell): its IDs are
-- given, and harmful markers show from anyone.
A.PRESETS = {
	PRIEST  = { "Renew", "Power Word: Shield", { name = "Weakened Soul", ids = { 6788 }, harmful = true,
		color = { 1.00, 0.30, 0.30, 1 } }, "Fear Ward" },
	DRUID   = { "Rejuvenation", "Regrowth", "Abolish Poison" },
	SHAMAN  = { { name = "Ancestral Fortitude", ids = { 16177 }, any = true } },
	PALADIN = { "Blessing of Protection", "Blessing of Freedom", "Blessing of Sacrifice",
		{ name = "Forbearance", ids = { 25771 }, harmful = true, color = { 1.00, 0.30, 0.30, 1 } } },
}

-- Prayer of Mending (WoW Forever: the cast spells of ranks 1-3 and the buff IDs it puts on players): a bigger icon in
-- the top-right corner with the charges left on it. Every priest gets it once (A:AddMending at login); it can be
-- moved, resized or removed like any spell indicator, and it isn't added again.
A.MENDING_IDS = { 401859, 1240826, 1240827, 41637, 401863, 401877, 401880, 401882, 1240848, 1240849 }
A.MENDING_SIZE = 14 -- was 20 before 0.12.6 (Database.lua migration 9)
function A:AddMending()
	local D = ns.db and ns.db.auras
	if not D or D.mendingAdded then return false end
	local _, class = UnitClass("player")
	if class ~= "PRIEST" then return false end
	D.mendingAdded = true
	for _, ind in ipairs(D.indicators) do
		if ind.name and ind.name:lower() == "prayer of mending" then return false end
	end
	local ids = {}
	for i, id in ipairs(self.MENDING_IDS) do ids[i] = id end
	self:AddIndicator("Prayer of Mending", ids, { point = "TOPRIGHT", x = -1, y = -1, size = A.MENDING_SIZE, style = "icon", swipe = true })
	return true
end

-- Returns the names added and the names skipped (not in your spellbook).
function A:AddClassPresets()
	local _, class = UnitClass("player")
	local names = self.PRESETS[class]
	if not names then return {}, {} end
	local have, taken = {}, {}
	for _, ind in ipairs(ns.db.auras.indicators) do
		if ind.name then have[ind.name:lower()] = true end
		taken[(ind.point or "") .. ":" .. (ind.x or 0) .. ":" .. (ind.y or 0)] = true
	end
	-- the next preset spot no indicator sits on yet (clicking again later adds new presets beside the old ones)
	local slot = 0
	local function nextSlot()
		repeat
			slot = slot + 1
			local p = PRESET_SLOTS[slot]
			if p and not taken[p.point .. ":" .. p.x .. ":" .. p.y] then return p end
		until not p
	end
	local added, skipped = {}, {}
	for _, entry in ipairs(names) do
		local fixed = type(entry) == "table" and entry or nil
		local name = fixed and fixed.name or entry
		if not have[name:lower()] then
			local ids = fixed and fixed.ids or self:ResolveSpells(name, true)
			local p = #ids > 0 and nextSlot()
			if p then
				self:AddIndicator(name, ids, { point = p.point, x = p.x, y = p.y, color = fixed and fixed.color or p.color,
					harmful = fixed and fixed.harmful or nil, mine = not (fixed and (fixed.harmful or fixed.any)) }, true)
				added[#added + 1] = name
			else
				skipped[#skipped + 1] = name
			end
		end
	end
	if #added > 0 then self:Refresh() end
	return added, skipped
end
