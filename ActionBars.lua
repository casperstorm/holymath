--[[ Holy Math - ActionBars.lua
     Numbers on your action buttons, for the healing spells you know: the rank's expected
     heal, heal per mana, heal per second and how many casts until you run out of mana,
     each switched on or off in the window (Stats tab, Action bars...), each in its own
     colour and corner, clear of the keybind (top right; Spell Coda stacks its three in the
     middle, under it). The heal per mana turns green on your most efficient rank and orange
     on a downranked one (a square in its corner when it's switched off); a macro's name is
     hidden under the bottom numbers. The numbers are the spell tooltips' (Tooltips.lua
     ns.SpellRank): raw, before overheal, on your target, at the spell's full cost.

     Casts until out of mana: your mana now / (the rank's mana - what you regenerate while
     casting it), as if you cast it back to back (in combat regen, Meditation's share; no
     cooldowns). The client can hide your mana in combat ("secret"): then the number goes
     through the game's curve (UnitPowerPercent with a curve, as Spell Coda does), which
     works it out from the hidden value without the addon reading it.

     Buttons: Blizzard's bars, Bartender4, ElvUI and Dominos, found by name. Only font
     strings and a texture are added to a button (no frames), so nothing here is protected
     and it works in combat.
]]--

local ADDON, ns = ...
local AB = {}
ns.ActionBars = AB

-- What the action bars show, by default.
local DEFAULTS = { show = true, expected = true, hpm = true, hps = false, oom = true, best = true, downranked = true }
function ns.ActionBarDefaults()
  local d = {}
  for k, v in pairs(DEFAULTS) do d[k] = v end
  return d
end
local function cfg() return ns.db and ns.db.actionBars or DEFAULTS end

local function isSecret(v) return issecretvalue and issecretvalue(v) end

-- Short, for a 36-pixel button: 2184, 12.3k; 2.31, 12.4; free.
local function short(v)
  if v == math.huge then return "free" end
  if v >= 9999.5 then return string.format("%.1fk", v / 1000) end
  return string.format("%d", math.floor(v + 0.5))
end
local function perMana(v)
  if v == math.huge then return "free" end
  if v < 9.995 then return string.format("%.2f", v) end
  if v < 99.95 then return string.format("%.1f", v) end
  return short(v)
end

-- The numbers, top to bottom, each with its colour (the window's switches show it too).
-- Each in a corner of its own, clear of the keybind (top right):
--   2.78         X        heal per mana        keybind
--               704                            heal per second
--   1056        58        expected heal        casts until out of mana
AB.NUMBERS = {
  { key = "hpm", name = "Heal per mana", color = { 0.4, 0.85, 1 }, point = "TOPLEFT", x = 2, y = -2, justify = "LEFT",
    where = "top left", text = function(rk) return perMana(rk.raw.hpm) end },
  { key = "expected", name = "Expected heal", color = { 1, 1, 1 }, point = "BOTTOMLEFT", x = 2, y = 2, justify = "LEFT",
    where = "bottom left", text = function(rk) return short(rk.raw.expected) end },
  { key = "oom", name = "Casts until out of mana", color = { 0.78, 0.6, 1 }, point = "BOTTOMRIGHT", x = -2, y = 2,
    justify = "RIGHT", where = "bottom right" },   -- set by setOOM
  { key = "hps", name = "Heal per second", color = { 1, 0.82, 0 }, point = "RIGHT", x = -2, y = 0, justify = "RIGHT",
    where = "right, in the middle", text = function(rk) return short(rk.raw.hps) end },
}
AB.MARKS = { best = { 0.25, 1, 0.25 }, downranked = { 1, 0.6, 0.2 } }   -- the tooltips' green and orange
function AB.Hex(c) return string.format("|cff%02x%02x%02x", c[1] * 255, c[2] * 255, c[3] * 255) end

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------
-- Every action button there is, by name: Blizzard's (the names Spell Coda checks),
-- Bartender4, Dominos, ElvUI. Looked for again now and then (bars made later).
local NAMES
local function buttonNames()
  if NAMES then return NAMES end
  NAMES = {}
  for _, p in ipairs({ "Action", "Bonus", "MultiBarRight", "MultiBarLeft", "MultiBarBottomRight", "MultiBarBottomLeft",
                       "MultiBar0", "MultiBar1", "MultiBar2", "MultiBar3", "MultiBar4", "MultiBar5", "MultiBar6", "MultiBar7" }) do
    for j = 1, 12 do NAMES[#NAMES + 1] = p .. "ActionButton" .. j; NAMES[#NAMES + 1] = p .. "Button" .. j end
  end
  for i = 1, 180 do NAMES[#NAMES + 1] = "BT4Button" .. i; NAMES[#NAMES + 1] = "DominosActionButton" .. i end
  for i = 1, 15 do for j = 1, 12 do NAMES[#NAMES + 1] = "ElvUI_Bar" .. i .. "Button" .. j end end
  return NAMES
end

AB.buttons = {}      -- button -> its overlay { lines, mark, slot, spell }
local list = {}      -- the same buttons, in order

local function findButtons()
  for _, name in ipairs(buttonNames()) do
    local b = _G[name]
    if type(b) == "table" and b.CreateFontString and not AB.buttons[b] then
      AB.buttons[b] = { name = name, lines = {} }
      list[#list + 1] = b
    end
  end
end

-- The action slot a button shows now (bars page, so it is asked each time):
-- LibActionButton's state (Bartender4, ElvUI), Blizzard's .action, or the attribute.
local function actionOf(b)
  if b._state_type ~= nil then
    if b._state_type ~= "action" then return nil end
    return tonumber(b._state_action)
  end
  local a = b.action
  if type(a) ~= "number" and ActionButton_GetPagedID then
    local ok, v = pcall(ActionButton_GetPagedID, b)
    if ok then a = v end
  end
  if type(a) ~= "number" and b.GetAttribute then
    local ok, v = pcall(b.GetAttribute, b, "action")
    if ok then a = tonumber(v) end
  end
  if isSecret(a) or type(a) ~= "number" or a <= 0 then return nil end
  return a
end

-- The spell in an action slot: a spell, or a macro's spell. false: the client hid it.
local function spellOf(slot)
  if not (slot and GetActionInfo) then return nil end
  local ok, kind, id, sub = pcall(GetActionInfo, slot)
  if not ok then return nil end
  if isSecret(kind) or isSecret(id) or isSecret(sub) then return false end
  if kind == "spell" then return type(id) == "number" and id or nil end
  if kind == "macro" then
    if sub == "spell" then return type(id) == "number" and id or nil end
    if GetMacroSpell then
      local okM, sid = pcall(GetMacroSpell, id)
      if okM and type(sid) == "number" and not isSecret(sid) then return sid end
    end
  end
  return nil
end

-- The spell a button casts now (a macro's too, its [help]/[harm] read as it stands), for the
-- macro tooltips in Tooltips.lua. nil: not an action button, or no spell; false: hidden.
function AB.SpellOfButton(b)
  if type(b) ~= "table" then return nil end
  local slot = actionOf(b)
  if not slot then return nil end
  return spellOf(slot)
end

-- The spell a macro in an action slot casts now; nil when the slot holds no macro.
function AB.MacroSpellOfSlot(slot)
  if not GetActionInfo or isSecret(slot) or type(slot) ~= "number" then return nil end
  local ok, kind = pcall(GetActionInfo, slot)
  if not ok or isSecret(kind) or kind ~= "macro" then return nil end
  return spellOf(slot) or nil
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local function fontFile()
  local f = NumberFontNormal and NumberFontNormal.GetFont and NumberFontNormal:GetFont()
  return f or "Fonts\\ARIALN.TTF"
end

local function line(o, b, n)
  local fs = o.lines[n.key]
  if not fs then
    fs = b:CreateFontString(nil, "OVERLAY")
    if fs.SetDrawLayer then fs:SetDrawLayer("OVERLAY", 2) end   -- above the hotkey and macro name
    if fs.SetShadowOffset then fs:SetShadowOffset(1, -1) end
    fs:SetPoint(n.point, b, n.point, n.x, n.y)
    if fs.SetJustifyH then fs:SetJustifyH(n.justify) end
    o.lines[n.key] = fs
  end
  return fs
end

local function markOf(o, b)
  if not o.mark then
    local edge = b:CreateTexture(nil, "OVERLAY", nil, 6)
    edge:SetSize(8, 8)
    edge:SetPoint("TOPLEFT", b, "TOPLEFT", 2, -2)
    edge:SetColorTexture(0, 0, 0, 0.9)
    local dot = b:CreateTexture(nil, "OVERLAY", nil, 7)
    dot:SetSize(6, 6)
    dot:SetPoint("CENTER", edge, "CENTER", 0, 0)
    o.mark, o.markEdge = dot, edge
  end
  return o.mark
end

-- A macro's name runs along the bottom, under the numbers there: hidden while they show.
local function macroName(b, o, hide)
  local name = b.Name
  if not (name and name.SetAlpha) then return end
  if hide and not o.nameHidden then name:SetAlpha(0); o.nameHidden = true
  elseif not hide and o.nameHidden then name:SetAlpha(1); o.nameHidden = nil end
end

local function clear(o, b)
  for _, fs in pairs(o.lines) do fs:SetText(""); fs:Hide(); fs.oom = nil end
  if o.mark then o.mark:Hide(); o.markEdge:Hide() end
  if b then macroName(b, o, false) end
  o.shown, o.markKind = nil, nil
end

-- Casts until out of mana on one line: your mana / net (mana a cast costs, less what
-- you regenerate while casting it). Secret mana goes through a curve: y = x * max / net
-- less a half, so the game's rounding floors it, and 0 below that.
local function setOOM(fs)
  local net, max = fs.oom, fs.oomMax
  if not net then return end
  if net <= 0 then fs:SetText(""); return end
  local ok, mana = pcall(UnitPower, "player", 0)
  if ok and type(mana) == "number" and not isSecret(mana) then
    fs:SetText(string.format("%d", math.floor(mana / net)))
    return
  end
  if ok and isSecret(mana) and C_CurveUtil and C_CurveUtil.CreateCurve and UnitPowerPercent
    and Enum and Enum.LuaCurveType and max and max > 0 then
    local okC = pcall(function()
      if not fs.curve then
        fs.curve = C_CurveUtil.CreateCurve()
        fs.curve:SetType(Enum.LuaCurveType.Linear)
      end
      if fs.curveNet ~= net or fs.curveMax ~= max then
        fs.curveNet, fs.curveMax = net, max
        fs.curve:ClearPoints()
        local x0 = math.min(0.5 * net / max, 1)
        fs.curve:AddPoint(0, 0)
        fs.curve:AddPoint(x0, 0)
        if x0 < 1 then fs.curve:AddPoint(1, max / net - 0.5) end
      end
      fs:SetFormattedText("%.0f", UnitPowerPercent("player", 0, true, fs.curve))
    end)
    if okC then return end
  end
  fs:SetText("")
end

-- The rank of a spell id, once per state (Tooltips.lua's, with its cache).
local rankCache = { state = nil, byId = {} }
local function rankFor(id)
  local S = ns.State and ns.State()
  if not S then return nil end
  if rankCache.state ~= S then rankCache = { state = S, byId = {} } end
  local c = rankCache.byId[id]
  if c == nil then
    local ok, this, best, n, _, _, S2 = pcall(ns.SpellRank, id)
    if not ok then ns.LogError("actionBars", this); this = nil end
    c = this and { this = this, best = best, n = n, S = S2 } or false
    rankCache.byId[id] = c
  end
  return c or nil
end

local function draw(b, o)
  local c = cfg()
  local id = o.spell
  local r = (c.show ~= false and ns.enabled and id) and rankFor(id) or nil
  if not r then clear(o, b); return end
  local rk, S = r.this, r.S
  -- your most efficient rank, else a downranked one: the heal per mana in green or orange
  -- (the spell tooltip's colours), or a square in its corner when it's switched off
  local kind
  if c.best ~= false and r.n > 1 and r.best and r.best.rank == rk.rank then kind = "best"
  elseif c.downranked ~= false and rk.power and rk.power < 0.995 then kind = "downranked" end
  o.markKind = kind
  local h = (b.GetHeight and b:GetHeight()) or 36
  if type(h) ~= "number" or h <= 0 then h = 36 end
  local size = math.max(7, math.min(14, math.floor(h * 0.27 + 0.5)))
  local file = fontFile()
  local any = false
  for _, n in ipairs(AB.NUMBERS) do
    local fs = o.lines[n.key]
    if c[n.key] == false then
      if fs then fs:SetText(""); fs:Hide(); fs.oom = nil end
    else
      any = true
      fs = line(o, b, n)
      if fs.SetFont and (fs.hmSize ~= size or fs.hmFile ~= file) then
        fs:SetFont(file, size, "OUTLINE"); fs.hmSize, fs.hmFile = size, file
      end
      local color = (n.key == "hpm" and kind) and AB.MARKS[kind] or n.color
      if fs.SetTextColor then fs:SetTextColor(color[1], color[2], color[3]) end
      if n.key == "oom" then
        local regen = ((S.st.mp5 or 0) + (S.st.combatRegen or 0)) / 5     -- mana a second while casting
        -- your max mana: the curve's x is a share of it (the game's, or the last read)
        local okM, mx = pcall(UnitPowerMax, "player", 0)
        if not okM or isSecret(mx) or type(mx) ~= "number" or mx <= 0 then mx = S.st.manaPool end
        fs.oom, fs.oomMax = (rk.cost or 0) - regen * (rk.time or 1.5), mx
        setOOM(fs)
      else
        fs.oom = nil
        fs:SetText(n.text(rk))
      end
      fs:Show()
    end
  end
  macroName(b, o, any)
  if kind and c.hpm == false then
    local color, m = AB.MARKS[kind], markOf(o, b)
    m:SetColorTexture(color[1], color[2], color[3], 1)
    m:Show(); o.markEdge:Show()
  elseif o.mark then
    o.mark:Hide(); o.markEdge:Hide()
  end
  o.shown = true
end

-- Every button: what it holds now; drawn again when that changed, or all of them (all).
local function scan(all)
  for _, b in ipairs(list) do
    local o = AB.buttons[b]
    local slot = actionOf(b)
    local id = spellOf(slot)
    if id == false then id = o.spell end           -- hidden for now: keep what it showed
    if all or id ~= o.spell or slot ~= o.slot then
      o.slot, o.spell = slot, id
      local ok, err = pcall(draw, b, o)
      if not ok then ns.LogError("actionBars", err) end
    end
  end
end

local function updateOOM()
  for _, b in ipairs(list) do
    local o = AB.buttons[b]
    if o.shown then for _, fs in pairs(o.lines) do if fs.oom then setOOM(fs) end end end
  end
end

---------------------------------------------------------------------------
-- Updates: what the buttons hold every half second (bars page without telling), your
-- mana a few times a second, everything when your state changes (gear, buffs, talents,
-- settings: ns.MarkDirty), at most every 2 s (a rebuild takes 10-20 ms). New bars every 10 s.
---------------------------------------------------------------------------
local frame, lastState, force
local wantAll, wantScan, wantOOM, wantFind = true, true, true, true
local tScan, tOOM, tAll, tFind = 0, 0, 0, 0

-- wait: look no sooner than that many seconds from now (after a fight)
function AB.StateChanged(wait)
  wantAll = true
  if wait then tAll = math.min(tAll, 2 - wait) end
end
function AB.Refresh()
  wantAll, wantFind, force = true, true, true
  if frame then AB.Tick(2) end
end

function AB.Tick(elapsed)
  tScan, tOOM, tAll, tFind = tScan + elapsed, tOOM + elapsed, tAll + elapsed, tFind + elapsed
  local c = cfg()
  if c.show == false or not ns.enabled then
    if not AB.cleared then
      for _, b in ipairs(list) do clear(AB.buttons[b], b) end
      AB.cleared = true
    end
    return
  end
  if AB.cleared then AB.cleared, wantAll, force = false, true, true end
  local inCombat = InCombatLockdown and InCombatLockdown()
  if wantFind or (tFind >= 10 and not inCombat) then
    wantFind, tFind = false, 0
    local had = #list
    findButtons()
    if #list > had then wantAll, force = true, true end
  end
  if wantAll and tAll >= 2 then
    wantAll, tAll = false, 0
    -- in combat the state is held (Core.lua), so mostly nothing to draw again
    local S = ns.State and ns.State()
    if S ~= lastState or force then
      lastState, force, tScan = S, false, 0
      scan(true)
      return
    end
  end
  if wantScan or tScan >= 0.5 then
    wantScan, tScan = false, 0
    scan(false)
  end
  if c.oom ~= false and (wantOOM and tOOM >= 0.2 or tOOM >= 2) then
    wantOOM, tOOM = false, 0
    updateOOM()
  end
end

function AB.Init()
  if frame or not ns.enabled then return end
  frame = CreateFrame("Frame")
  for _, ev in ipairs({ "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR",
                        "UPDATE_MACROS", "PLAYER_ENTERING_WORLD", "UNIT_POWER_UPDATE", "UNIT_MAXPOWER" }) do
    pcall(frame.RegisterEvent, frame, ev)
  end
  frame:SetScript("OnEvent", function(_, event, unit)
    if event == "UNIT_POWER_UPDATE" or event == "UNIT_MAXPOWER" then
      if unit == "player" then wantOOM = true end
    elseif event == "PLAYER_ENTERING_WORLD" then
      wantFind = true
    else
      wantScan = true
    end
  end)
  frame:SetScript("OnUpdate", function(_, elapsed)
    local ok, err = pcall(AB.Tick, elapsed or 0)
    if not ok then ns.LogError("actionBars", err) end
  end)
  tAll = 2
end

-- What a button shows (for /hm dump and the tests): its lines, top to bottom, and its mark.
function AB.Describe(b)
  local o = AB.buttons[b]
  if not o then return nil end
  local out = { spell = o.spell, slot = o.slot, lines = {} }
  -- in the window's order: heal per mana, expected heal, casts until out of mana, heal per second
  for _, n in ipairs(AB.NUMBERS) do
    local fs = o.lines[n.key]
    if fs and fs.shown ~= false and (fs:GetText() or "") ~= "" then out.lines[#out.lines + 1] = fs:GetText(); out[n.key] = fs:GetText() end
  end
  out.mark = o.markKind
  return out
end
