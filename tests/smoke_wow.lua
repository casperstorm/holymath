-- Loads the whole addon against a FAKE game API and drives it: login, /hm,
-- /hm check, /hm dump, an item tooltip and a spell tooltip. This only catches
-- Lua errors and wiring mistakes - it says nothing about the real client's
-- behaviour (that's what /hm dump in game is for).
-- Run from the HolyMath folder:  lua5.1 tests/smoke_wow.lua

local printed = {}
local realprint = print
print = function(...) local t = {} for i = 1, select("#", ...) do t[#t + 1] = tostring(select(i, ...)) end printed[#printed + 1] = table.concat(t, " "); realprint(...) end

-- fake frames ---------------------------------------------------------------
local frames = {}
local noop = function() end
local function newFontString()
  local fs = {}
  for _, m in ipairs({ "SetPoint", "ClearAllPoints", "SetWidth", "SetHeight", "SetJustifyH", "SetJustifyV", "SetFontObject",
                       "SetDrawLayer", "SetShadowOffset" }) do fs[m] = noop end
  function fs:SetFont(file, size, flags) self.font = { file, size, flags } end
  function fs:SetTextColor(r, g, b) self.color = { r, g, b } end
  function fs:SetFormattedText(fmt, ...) self.text = string.format(fmt, ...) end
  function fs:Show() self.shown = true end
  function fs:Hide() self.shown = false end
  function fs:SetText(t) self.text = t end
  function fs:GetText() return self.text end
  return fs
end
local function newFrame(name)
  local f = { scripts = {}, events = {}, lines = {} }
  function f:RegisterEvent(e) self.events[e] = true end
  function f:SetScript(s, fn) self.scripts[s] = fn end
  function f:HookScript(s, fn) self.scripts[s] = fn end
  function f:HasScript() return true end
  function f:AddLine(t) self.lines[#self.lines + 1] = t end
  function f:AddDoubleLine(l, r) self.lines[#self.lines + 1] = l .. " = " .. r end
  function f:SetOwner() end
  function f:ClearLines() self.lines = {} end
  function f:Show() self.shown = true; if self.scripts.OnShow then self.scripts.OnShow(self) end end
  function f:Hide() local was = self.shown; self.shown = false; if was and self.scripts.OnHide then self.scripts.OnHide(self) end end
  function f:IsShown() return self.shown == true end
  function f:CreateFontString() return newFontString() end
  function f:UnregisterEvent(e) self.events[e] = nil end
  function f:UnregisterAllEvents() self.events = {} end
  function f:IsMouseOver() return self.mouseOver == true end
  function f:GetPoint() return "CENTER", nil, "CENTER", 0, 0 end
  local function sized(self, w) self.width = w end
  for _, m in ipairs({ "SetSize", "SetWidth", "SetHeight", "SetPoint", "ClearAllPoints", "SetFrameStrata", "SetMovable",
      "EnableMouse", "RegisterForDrag", "SetClampedToScreen", "SetToplevel", "StartMoving", "StopMovingOrSizing",
      "SetBackdrop", "SetBackdropColor", "SetBackdropBorderColor", "Raise", "SetAllPoints", "SetID" }) do f[m] = noop end
  f.SetWidth = sized
  function f:SetSize(w) self.width = w end
  function f:CreateTexture()
    local t = { shown = true }
    for _, m in ipairs({ "SetColorTexture", "SetTexture", "SetVertexColor", "SetPoint", "SetAllPoints", "SetSize",
                         "SetWidth", "SetHeight", "ClearAllPoints", "SetBlendMode", "SetTexCoord", "SetAlpha" }) do t[m] = noop end
    function t:SetTexture(x) self.texture = x end
    function t:SetSize(w) self.width = w end
    function t:SetWidth(w) self.width = w end
    function t:Show() self.shown = true end
    function t:Hide() self.shown = false end
    return t
  end
  -- a line (the game's line object): where it runs is kept, to check the graph's lines
  function f:CreateLine()
    local l = { shown = true }
    for _, m in ipairs({ "SetThickness", "SetColorTexture", "SetDrawLayer" }) do l[m] = noop end
    function l:SetStartPoint(_, _, x, y) self.x1, self.y1 = x, y end
    function l:SetEndPoint(_, _, x, y) self.x2, self.y2 = x, y end
    function l:Show() self.shown = true end
    function l:Hide() self.shown = false end
    return l
  end
  frames[#frames + 1] = f
  if name then _G[name] = f end
  return f
end
-- Blizzard templates the options window uses, faked just enough to drive them.
local missingTemplates = {}      -- names listed here "don't exist" in this fake client
local TEMPLATES = {
  UIPanelButtonTemplate = function(f) function f:SetText(t) self.text = t end; function f:GetText() return self.text end end,
  InputBoxTemplate = function(f)
    function f:SetText(t) self.text = t end
    function f:GetText() return self.text end
    function f:SetFocus() self.focus = true end
    function f:HasFocus() return self.focus == true end
    function f:ClearFocus()
      local had = self.focus; self.focus = false
      if had and self.scripts.OnEditFocusLost then self.scripts.OnEditFocusLost(self) end
    end
    for _, m in ipairs({ "HighlightText", "SetAutoFocus", "SetMaxLetters", "SetJustifyH", "SetFontObject" }) do f[m] = noop end
  end,
  PortraitFrameTemplate = function(f)
    function f:SetTitle(t) self.title = t end
    f.SetPortraitToAsset = noop
    f.CloseButton = newFrame()
    -- like the real template: the close button goes through the game's panel manager,
    -- which does nothing in combat
    f.CloseButton:SetScript("OnClick", function() if not InCombatLockdown() then f:Hide() end end)
  end,
  UICheckButtonTemplate = function(f)
    f.Text = newFontString()
    function f:SetChecked(v) self.checked = v end
    function f:SetEnabled(v) self.enabled = v and true or false end
    function f:GetChecked() return self.checked end
  end,
  MinimalSliderWithSteppersTemplate = function(f)
    f.Slider = { SetObeyStepOnDrag = noop }
    function f:Init(v, lo, hi, steps, formatters) self.value, self.lo, self.hi, self.fmt = v, lo, hi, formatters end
    function f:RegisterCallback(_, fn) self.onChange = fn end
    function f:SetValue(v) self.value = v; if self.onChange then self.onChange(nil, v) end end
  end,
  -- like the game's: the menu is built (radios asked if they're selected, the closed
  -- field's text worked out) as soon as it is set up, and on GenerateMenu
  WowStyle1DropdownTemplate = function(f)
    function f:GenerateMenu()
      if not self.gen then return end
      local root = {}
      local item
      item = function()
        local e = { SetTooltip = noop, SetEnabled = noop, SetScrollMode = noop }
        function e:CreateButton() return item() end
        function e:CreateCheckbox(text, isSel, setSel, data) isSel(data); return item() end
        return e
      end
      function root:CreateRadio(text, isSel, setSel, data) isSel(data); return item() end
      function root:CreateCheckbox(text, isSel, setSel, data) isSel(data); return item() end
      function root:CreateButton() return item() end
      root.CreateTitle, root.CreateDivider = noop, noop
      self.gen(self, root)
      if self.translate then self.closedText = self.translate({}) end
    end
    function f:SetupMenu(gen) self.gen = gen; self:GenerateMenu() end
    function f:SetSelectionTranslator(fn) self.translate = fn end
    f.SetDefaultText = noop
  end,
}
requestedTemplates = {}
CreateFrame = function(kind, name, parent, template)
  if template then requestedTemplates[template] = true end
  if template and missingTemplates[template] then error("Couldn't find inherited node: " .. template) end
  local f = newFrame(name)
  f.parent = parent
  if template and TEMPLATES[template] then TEMPLATES[template](f) end
  return f
end
MinimalSliderWithSteppersMixin = { Label = { Right = 3 }, Event = { OnValueChanged = "OnValueChanged" } }
GameFontHighlightSmall = {}
GameFontDisableSmall = {}
UISpecialFrames = {}
PlaySound = noop
GameTooltip = newFrame(); GameTooltip.ProcessInfo = function() end
function GameTooltip:SetText(t) self.lines = { t } end
GameTooltip.SetAction = function() end
function GameTooltip:SetHyperlink(link) self.lines = { link } end
hooksecurefunc = function(obj, name, fn)
  if type(obj) == "string" then obj, name, fn = _G, obj, name end   -- a global function
  local orig = obj[name]
  if type(orig) ~= "function" then error("no method " .. name) end
  obj[name] = function(...) orig(...); fn(...) end
end
-- the bags and bank: what's in each slot, by "bag:slot"
bagItems = {}
C_Container = { GetContainerItemLink = function(bag, slot) return bagItems[bag .. ":" .. slot] end }
GetActionInfo = function(slot) return "spell", 107 end
C_Timer = { After = function(_, fn) fn() end }   -- runs at once in the fake client
ItemRefTooltip = newFrame()

local postCalls = {}
TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) postCalls[kind] = fn end }
Enum = { TooltipDataType = { Item = 0, Spell = 1, Macro = 25 }, SpellBookSpellBank = { Player = 0 } }

-- player -------------------------------------------------------------------
UnitClass = function() return "Priest", "PRIEST" end
UnitRace = function() return "Human", "Human" end
UnitLevel = function() return 60 end
GetSpellBonusHealing = function() return 828.587 end
GetSpellBonusDamage = function() return 331.5 end
UnitStat = function(_, i) local v = ({ 50, 50, 60, 407.77, 630.35 })[i]; return v, v, 0, 0 end
UnitPowerMax = function() return 8116.55 end
GetSpellCritChance = function(school) return school == 2 and 18.80 or 13.80 end -- Holy Spec 5 included
UnitSpellHaste = function() return 0 end
-- like the real client (20 Nov dump): both numbers include mp5
GetManaRegen = function() return (443.42 + 98) / 5, (221.71 + 98) / 5 end
InCombatLockdown = function() return false end
time = os.time; date = os.date
GetBuildInfo = function() return "1.16.0", "70000", "Nov 2026", 16001 end

-- talents: Forever's single trait tree
local TAL = { ["Twin Disciplines"] = 5, ["Improved Power Word: Shield"] = 2, ["Mental Agility"] = 3,
  ["Inner Focus"] = 1, ["Meditation"] = 3, ["Mental Strength"] = 5, ["Improved Renew"] = 3,
  ["Holy Specialization"] = 5, ["Divine Fury"] = 5, ["Inspiration"] = 3, ["Improved Healing"] = 3,
  ["Litany of Light"] = 2, ["Spiritual Guidance"] = 5, ["Spiritual Healing"] = 3, ["Prayer of Mending"] = 1 }
local talentList = {}
for name, r in pairs(TAL) do talentList[#talentList + 1] = { name = name, rank = r } end
C_ClassTalents = { GetActiveConfigID = function() return 1 end }
C_Traits = {
  GetConfigInfo = function() return { treeIDs = { 7 } } end,
  GetTreeNodes = function() local n = {} for i = 1, #talentList do n[i] = i end return n end,
  GetNodeInfo = function(_, id) return { ranksPurchased = talentList[id].rank, maxRanks = 5, activeEntry = { entryID = id } } end,
  GetEntryInfo = function(_, id) return { definitionID = id } end,
  GetDefinitionInfo = function(id) return { overrideName = talentList[id].name, spellID = 9000 + id } end,
}

-- spellbook: 100 + rank ids per spell
local BOOK = { { "Renew", 9 }, { "Greater Heal", 4 }, { "Flash Heal", 7 }, { "Binding Heal", 6 },
  { "Prayer of Healing", 4 }, { "Prayer of Mending", 3 }, { "Power Word: Shield", 10 }, { "Holy Nova", 6 } }
local spellIds, idInfo = {}, {}
for si, b in ipairs(BOOK) do
  for r = 1, b[2] do local id = si * 100 + r; spellIds[#spellIds + 1] = id; idInfo[id] = { b[1], "Rank " .. r } end
end
C_Spell = {
  GetSpellName = function(id) return idInfo[id] and idInfo[id][1] end,
  GetSpellSubtext = function(id) return idInfo[id] and idInfo[id][2] end,
  GetSpellDescription = function(id)
    -- what the game data predicts at 828.6 healing, level 60 (Renew r9 1990.5, GH r4 2757.8)
    if id == 109 then return "Heals the target of 1,990 damage over 15 sec." end
    if id == 204 then return "A slow casting spell that heals a single target for 2,640 to 2,876." end
    return ""
  end,
  GetSpellPowerCost = function(id) if id == 201 then return { { cost = 320 } } end return {} end, -- data: 370, 315 with Improved Healing
  -- cast times as the game gives them: haste and Divine Fury 5/5 (Greater Heal 3 - 0.5 s) in them; instants 0
  GetSpellInfo = function(id) return { castTime = ({ 0, 2500, 1500, 1500, 3000, 0, 0, 0 })[math.floor(id / 100)] } end,
}
C_SpellBook = {
  GetNumSpellBookSkillLines = function() return 1 end,
  GetSpellBookSkillLineInfo = function() return { itemIndexOffset = 0, numSpellBookItems = #spellIds } end,
  GetSpellBookItemInfo = function(i) return { spellID = spellIds[i] } end,
}
C_UnitAuras = { GetAuraDataByIndex = function(_, i) return ({ { name = "Greater Blessing of Kings" }, { name = "Arcane Intellect" } })[i] end }

-- items ----------------------------------------------------------------------
local ITEMS = {
  ["|Hitem:1001:0:|h"] = { loc = "INVTYPE_HEAD", lines = { "Cowl", "+20 Intellect", "+15 Spirit", "Equip: Increases healing done by spells and effects by up to 44." } },
  ["|Hitem:1002:0:|h"] = { loc = "INVTYPE_HEAD", lines = { "Better Cowl", "+22 Intellect", "+18 Spirit",
      "Equip: Increases healing done by spells and effects by up to 62.", "Equip: Improves your chance to get a critical strike with spells by 1%." } },
  ["|Hitem:1003:0:|h"] = { loc = "INVTYPE_TRINKET", lines = { "Trinket", "Use: Restores 900 mana." } },
}
C_TooltipInfo = { GetHyperlink = function(link)
  local it = ITEMS["|Hitem:" .. link:match("item:(%d+)") .. ":0:|h"]; if not it then return { lines = {} } end
  local l = {} for i, t in ipairs(it.lines) do l[i] = { leftText = t } end return { lines = l } end }
C_Item = { GetItemInfoInstant = function(link)
  local it = ITEMS["|Hitem:" .. link:match("item:(%d+)") .. ":0:|h"]
  return 1, "Armor", it and it.subType or "Cloth", it and it.loc, 0, it and it.class or 4, it and it.sub or 1
end }
ITEM_CLASSES_ALLOWED = "Classes: %s"
GetInventoryItemLink = function(_, slot) return slot == 1 and "|Hitem:1001:0:|h" or nil end
-- item icons, what you have, your side
ownedItems = {}
GetItemIcon = function(id) return "icon:" .. id end
GetItemCount = function(id) return ownedItems[id] and 1 or 0 end
GetInventoryItemID = function() return nil end
UnitFactionGroup = function() return "Horde" end
Minimap = newFrame("Minimap")
function Minimap:GetWidth() return 140 end
function Minimap:GetCenter() return 1000, 600 end
TooltipUtil = { GetDisplayedItem = function(tt) return "x", tt.fakeLink end }
SlashCmdList = {}

-- load the addon -------------------------------------------------------------
-- the files as the game loads them: HolyMath.toc's list, in order
function addonFiles()
  local list = {}
  for line in io.lines("HolyMath.toc") do
    local f = line:match("^([%w\\/_]+%.lua)%s*$")
    if f then list[#list + 1] = (f:gsub("\\", "/")) end
  end
  return list
end
local ns = {}
for _, f in ipairs(addonFiles()) do
  assert(loadfile(f))("HolyMath", ns)
end
local core = frames[#frames]                      -- Core's event frame
core.scripts.OnEvent(core, "PLAYER_LOGIN")
assert(ns.enabled, "should enable on a priest")

local fails = 0
local function expect(cond, what) if not cond then fails = fails + 1; realprint("FAIL " .. what) else realprint("ok   " .. what) end end

expect(ns.warmed, "your stats are read once after login, out of combat")

-- No setting in the window moves what gear is worth: every stepper and checkbox at its lowest and
-- highest, and every setting on the Math tab, one at a time. The same stat values, item numbers and
-- bag arrows each time, with no enchant, Revelation and Insight on your weapon: an enchant of each
-- kind on another weapon, the piece that completes a set's mana proc, and trinkets that proc or
-- heal. (Your own stats and talents typed on the Math tab are yours, not settings: they do count.)
local MATH_ROW = {}   -- (a Math tab row's setting, by its path)
function MATH_ROW.find(O, path)
  O.ShowTab("math")
  for _, row in ipairs(O.mathRows or {}) do
    local e = row.shown ~= false and row.data and row.data.edit
    if e and e.setting and table.concat(e.setting, ".") == path then return row end
  end
end
-- type a value into it, as you would; false when the row isn't there
function MATH_ROW.type(O, path, text)
  local row = MATH_ROW.find(O, path)
  if not row then return false end
  O.MathEdit(row); O.MathCommit(text)
  return true
end
local function gearStays(ns, tag, want)
  local O, M, D = ns.Options, ns.model, ns.GearData
  local LOC = { twohand = "2HWEAPON", trinket = "TRINKET", head = "HEAD", chest = "CHEST", feet = "FEET", hands = "HAND", legs = "LEGS",
    waist = "WAIST", shoulder = "SHOULDER", wrist = "WRIST" }
  local SLOT = { head = 1, shoulder = 3, chest = 5, waist = 6, legs = 7, feet = 8, wrist = 9, hands = 10 }
  local function item(id, slot, lines, ench)
    ITEMS["|Hitem:" .. id .. ":0:|h"] = ITEMS["|Hitem:" .. id .. ":0:|h"] or { loc = "INVTYPE_" .. LOC[slot], lines = lines,
      class = slot == "twohand" and 2 or nil, sub = slot == "twohand" and (tag == "priest" and 10 or 5) or nil }
    return "|Hitem:" .. id .. ":" .. (ench or 0) .. ":|h"
  end
  local bag, worn = {}, { [13] = false, [14] = false, [17] = false }
  item(9001, "twohand", { "Old Staff", "+10 Intellect", "Equip: Increases healing done by spells and effects by up to 40." })
  item(9002, "twohand", { "New Staff", "+12 Intellect", "Equip: Increases healing done by spells and effects by up to 41." })
  for name, e in pairs({ bare = 0, Revelation = 8217, Insight = 8216 }) do bag[name] = item(9002, "twohand", nil, e) end
  -- the first set with a mana proc: one piece short of it, the next in your bags
  local pieces, set = {}, nil
  for _, it in ipairs(D.items) do
    local need
    for n, b in pairs(D.sets[it.set] or {}) do if b.proc then need = n end end
    if need and SLOT[it.slot] and (not set or set == it.set) and #pieces < need and not worn[SLOT[it.slot]] then
      set = it.set
      pieces[#pieces + 1] = it
      local link = item(it.id, it.slot, { it.name, "+10 Intellect" })
      if #pieces < need then worn[SLOT[it.slot]] = link else bag["set proc"] = link; worn[SLOT[it.slot]] = false end
    end
  end
  for _, it in ipairs(D.items) do
    if it.slot == "trinket" and it.fx then
      for _, f in ipairs(it.fx) do
        local kind = f.on and "trinket on a spell" or (f.p or 0) > 0 and "trinket proc" or f.heal and "trinket heal" or f.potion and "trinket potions"
        if kind and not bag[kind] then bag[kind] = item(it.id, "trinket", { it.name, "+4 Intellect" }) end
      end
    end
  end
  local realInv = GetInventoryItemLink
  GetInventoryItemLink = function(u, slot) if worn[slot] ~= nil then return worn[slot] or nil end return realInv(u, slot) end
  local function flat(v, out, at)
    if type(v) == "number" then out[#out + 1] = at .. "=" .. string.format("%.9g", v)
    elseif type(v) == "table" then
      local ks = {}
      for k in pairs(v) do ks[#ks + 1] = tostring(k) end
      table.sort(ks)
      for _, k in ipairs(ks) do local x = v[k]; if x == nil then x = v[tonumber(k)] end; flat(x, out, at .. "." .. k) end
    end
  end
  local function look()
    local out, n = {}, 0
    for _, on in ipairs({ 0, 8217, 8216 }) do
      worn[16] = "|Hitem:9001:" .. on .. ":|h"
      ns.ClearVerdicts(); ns.MarkDirty()
      flat(ns.State(true).values, out, on .. " values")
      local all = { worn = worn[16] }
      for k, l in pairs(bag) do all[k] = l end
      for k, l in pairs(all) do
        local v = ns.ItemVerdict(l)
        if v then n = n + 1 end
        flat(v, out, on .. " " .. k)
        out[#out + 1] = on .. " " .. k .. " arrow=" .. tostring(ns.ItemUpgrade(l))
      end
    end
    table.sort(out)
    return table.concat(out, "\n"), n
  end
  if not O.frame then SlashCmdList.HOLYMATH("") end
  O.Refresh(true)
  local db = ns.db
  local kept = { M.copy(db.settings), M.copy(db.tooltips), M.copy(db.actionBars) }
  local function restore()
    for i, t in ipairs({ db.settings, db.tooltips, db.actionBars }) do
      for k in pairs(t) do t[k] = nil end
      for k, v in pairs(M.copy(kept[i])) do t[k] = v end
    end
  end
  local before, n = look()
  local tried, moved, names = 0, {}, {}
  local function check(name)
    tried = tried + 1
    names[name:match("^%S+")] = true
    if look() ~= before then moved[#moved + 1] = name end
    restore()
  end
  local ids = {}
  for id in pairs(O.controls) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local c = O.controls[id]
    if id:find("[%-+]$") and O.controls[id:sub(1, -2)] then
      for _ = 1, 12 do c.scripts.OnClick(c) end
      check(id:sub(1, -2) .. (id:find("%-$") and " lowest" or " highest"))
    elseif c.SetChecked and c.GetChecked and c.scripts and c.scripts.OnClick then
      for _, on in ipairs({ false, true }) do
        c:SetChecked(on); c.scripts.OnClick(c)
        check(id .. (on and " on" or " off"))
      end
      if id == "minimap" then c:SetChecked(true); c.scripts.OnClick(c) end
    end
  end
  -- the Math tab's: overheal per spell (Power Word: Shield's: shield waste), Litany's share...
  local paths = { litanyAlternation = db.settings.litanyAlternation and { "litanyAlternation" } or nil }
  for k in pairs(db.settings.overheal) do paths["overheal." .. k] = { "overheal", k } end
  ns.MarkDirty()
  for _, r in ipairs(M.MathPage(ns.State(true))) do
    if r.edit and r.edit.setting then paths[table.concat(r.edit.setting, ".")] = r.edit.setting end
  end
  for name, path in pairs(paths) do
    for _, hi in ipairs({ false, true }) do
      local t = db.settings
      for i = 1, #path - 1 do t = t[path[i]] end
      local share = (t[path[#path]] or 0) < 1 or name == "oathShare"
      t[path[#path]] = share and (hi and 0.95 or 0) or (hi and 5 or 1)
      check(name .. (hi and " high" or " low"))
    end
  end
  local missing = {}
  for _, k in ipairs(want) do if not names[k] then missing[#missing + 1] = k end end
  expect(#missing == 0, tag .. ": every setting tried (missing: " .. table.concat(missing, ", ") .. ")")
  local kinds = {}
  for k in pairs(bag) do kinds[#kinds + 1] = k end
  table.sort(kinds)
  expect(n == 3 * (#kinds + 1) and bag["set proc"] and bag["trinket proc"], tag .. ": items tried: " .. table.concat(kinds, ", ") .. ", and the weapon worn (" .. n .. " verdicts)")
  expect(#moved == 0, string.format("%s: no setting moves a stat value, an item or an arrow (%d tried; moved by: %s)", tag, tried, table.concat(moved, ", ")))
  -- your own typed values do reach the items
  db.overrides["stat.critPerInt"] = 0.05
  expect(look() ~= before, tag .. ": a stat you type on the Math tab does reach the items")
  db.overrides["stat.critPerInt"] = nil
  expect(look() == before, tag .. ": ... and putting it back brings back the same numbers")
  GetInventoryItemLink = realInv
  ns.ClearVerdicts(); ns.MarkDirty(); ns.State(true); O.Refresh()
end

-- what a change in gear stats is worth, straight from the state's values (Models/RaidValues.lua)
local function worthOf(S, diff) return ns.RaidValues.Worth(S.values, diff) end

-- What gear is worth comes from one table per spec, from raid logs: this priest (19 points in
-- Discipline, 30 in Holy) gets the Holy one, with the talents and buffs the game shows.
do
  local s = ns.db.settings
  local S = ns.State(true)
  local RV, M = ns.RaidValues, ns.model
  expect(S.raid == RV.TABLE.HOLY and S.values and S.values.healing == 1, "the spec: Holy Priest, from the talents")
  local v, r = S.values, S.raid
  expect(math.abs(v.mp5 - r.mp5) < 1e-9 and math.abs(v.haste - r.haste) < 1e-9 and math.abs(v.crit - r.crit) < 0.01 * r.crit,
    string.format("... MP5 %.2f, 1%% crit %.2f, 1%% haste %.2f: the table's own", v.mp5, v.crit, v.haste))
  local d = M.StatDelta(S.input, "int")
  expect(math.abs(v.int - (d.manaPool * r.mana + 100 * d.crit * r.crit)) < 1e-9 and v.int > 0.6 and v.int < 1.2,
    string.format("... intellect %.2f: its mana and its crit", v.int))
  expect(v.spirit > 0.7 and v.spirit < 1.2, string.format("... spirit %.2f: Spiritual Guidance and regen", v.spirit))
  local ohSame = true
  for k, x in pairs(M.RAID_OVERHEAL) do if s.overheal[k] ~= x then ohSame = false end end
  expect(s.raidStats == true and s.raidSize == nil and ohSame, "defaults: raid stats, one overheal per spell, no raid size")
  -- raid stats: Warchief's Blessing comes off, the class buffs you don't have go on
  local G = ns.Game
  local st = { haste = 0.15, mp5 = 30, int = 300, spirit = 250, manaPool = 6000, healing = 500, crit = 0.1 }
  local rs = G.ToRaidStats(st, S.input, { [355366] = true }, { ["Arcane Brilliance"] = true })
  local ai = false
  for _, n in ipairs(rs.added) do if n == "Arcane Intellect" then ai = true end end
  expect(rs.warchief and math.abs(st.haste) < 1e-9 and st.mp5 == 20 and not ai and #rs.added == 2 and st.spirit > 250 + 55,
    string.format("raid stats: Warchief's off (haste %.3f, MP5 %d), added %s (spirit %.0f)", st.haste, st.mp5, table.concat(rs.added, ", "), st.spirit))

  -- the same item, the same number: buffed in town, or with none of the buffs G.ToRaidStats covers
  local PROC = "|Hitem:249473:0:|h"
  ITEMS[PROC] = { loc = "INVTYPE_TRINKET", lines = { "Dormant Heart of the Mountain" } }
  local realAuras, realStat = C_UnitAuras.GetAuraDataByIndex, UnitStat
  local function with(names, int, spi)
    C_UnitAuras.GetAuraDataByIndex = function(_, i, f) return f ~= "HARMFUL" and names[i] or nil end
    UnitStat = function(u, i)
      local x = realStat(u, i) + (i == 4 and int or i == 5 and spi or 0)
      return x, x, 0, 0
    end
    ns.ClearVerdicts(); ns.MarkDirty()
    local X = ns.State(true)
    local out = {}
    for _, l in ipairs({ "|Hitem:1002:0:|h", "|Hitem:1001:0:|h", PROC }) do
      local w = ns.ItemVerdict(l)
      out[#out + 1] = string.format("%.3f", w and (w.worth or w.d) or -999)
    end
    return table.concat(out, " "), X
  end
  local KINGS = { name = "Greater Blessing of Kings" }
  local bare = with({ KINGS }, -31 * 1.1, 0)
  local all = with({ KINGS, { name = "Arcane Intellect" }, { name = "Mark of the Wild" }, { name = "Divine Spirit" },
    { name = "Warchief's Blessing", spellId = 355366 }, { name = "Rallying Cry of the Dragonslayer", spellId = 22888 } }, 12 * 1.1, 52 * 1.1)
  expect(bare == all and not bare:find("-999", 1, true), "the same items without raid and town buffs (" .. bare .. ") and with them (" .. all .. ")")
  C_UnitAuras.GetAuraDataByIndex, UnitStat = realAuras, realStat

  -- the tests below read your stats as they are, with the sheet's overheal
  s.raidStats, s.overheal = false, M.copy(M.DEFAULTS.settings.overheal)
  ns.ClearVerdicts(); ns.MarkDirty()
end

SlashCmdList.HOLYMATH("show")
SlashCmdList.HOLYMATH("check")
-- /hm minimap hides and shows the minimap button (and says so)
do
  local b = ns.Minimap.button
  printed = {}
  SlashCmdList.HOLYMATH("minimap")
  local hid = b and not b.shown and HolyMathDB.minimap.hide == true and table.concat(printed, " "):find("hidden")
  SlashCmdList.HOLYMATH("minimap")
  expect(hid and b.shown and not HolyMathDB.minimap.hide, "/hm minimap hides the minimap button, and again shows it")
end
SlashCmdList.HOLYMATH("dump")
expect(type(HolyMathDB.dump) == "table" and #HolyMathDB.dump.spells > 0, "/hm dump saved spells")
expect(HolyMathDB.dump.model and HolyMathDB.dump.model.spec == "Holy Priest" and HolyMathDB.dump.model.values.int > 0,
  "/hm dump has the spec and what a stat is worth")

-- item tooltip: better cowl over equipped cowl
GameTooltip.lines = {}; GameTooltip.fakeLink = "|Hitem:1002:0:|h"
postCalls[0](GameTooltip)
realprint("item tooltip ->", table.concat(GameTooltip.lines, " / "))
expect(table.concat(GameTooltip.lines, " / "):find("Over what you wear = |cff40ff40%+%d"), "upgrade shows a positive number, right-aligned under the header")

GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = "|Hitem:1001:0:|h"
postCalls[0](GameTooltip)
realprint("item tooltip ->", GameTooltip.lines[1])
do
  -- an equipped item: what it gives you, over an empty slot, indented under a Holy Math header
  local l = GameTooltip.lines[2] or ""
  expect(GameTooltip.lines[1] == "|cffffd100Holy Math|r" and l:find("^  Equipped"), "equipped item says equipped, indented")
  local d = tonumber(l:match("= |cffffffff([%d%.]+) healing power|r$"))
  local S = ns.State()
  local st = ns.Game.ItemStats("|Hitem:1001:0:|h")
  local diff = {}
  for _, k in ipairs({ "healing", "int", "spirit", "mp5", "crit", "haste" }) do diff[k] = st[k] or 0 end
  local want = worthOf(S, diff)
  expect(d and d > 0 and want and math.abs(d - want) < 0.051, "equipped item shows its worth over an empty slot, in white with no sign or %: " .. l)
  expect(l:find("^  Equipped = "), "equipped worth: just Equipped, the value on the right")
end

GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = "|Hitem:1003:0:|h"
postCalls[0](GameTooltip)
realprint("item tooltip ->", table.concat(GameTooltip.lines, " / "))

-- spell tooltips: per mana and per second of that rank, and your most efficient rank
expect(postCalls[1] ~= nil, "spell tooltip hook registered")
do
  local function spellTip(id)
    GameTooltip.lines = {}; GameTooltip.hmSpell = nil
    postCalls[1](GameTooltip, { id = id })
    return GameTooltip.lines
  end
  local S = ns.State()
  local ranks = ns.model.SpellRanks("RENEW", S.st, S.t, S.input.settings)
  local best
  for _, rk in ipairs(ranks) do if rk.bestRaw then best = rk end end
  local top = spellTip(109)
  realprint("spell tooltip (Renew 9) ->", table.concat(top, " / "))
  local function line(lines, label)
    for _, l in ipairs(lines) do if l:find(label, 1, true) then return l end end
  end
  expect(top[1] and top[1]:find("Holy Math"), "a known healing rank gets a Holy Math header")
  local r9
  for _, rk in ipairs(ranks) do if rk.rank == 9 then r9 = rk end end
  local function int(n) return tostring(math.floor(n + 0.5)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "") end
  expect(line(top, "Expected heal = " .. int(r9.raw.expected)), "... the expected heal: raw, with crits, on your target")
  expect(line(top, "Heal per mana = " .. string.format("%.2f", r9.raw.hpm)) and line(top, "Heal per second = " .. int(r9.raw.hps)),
    "... per mana and per second, raw like Spell Coda (before overheal)")
  expect(r9.raw.hpm > r9.hpm, "... which is more than after overheal (Your spells)")
  expect(#top == 6 and top[#top]:find("Shift: the math and every rank", 1, true),
    "... header, three rows, the most efficient rank, and the Shift hint last")
  local sp9 = ns.model.Spell("RENEW", 9, S.st, S.t, S.input.settings)
  expect(math.abs(r9.raw.hpm - sp9.expected * sp9.targets / (sp9.cost + sp9.parts.refund)) < 1e-6,
    "... per mana at the spell's full cost (no Litany of Light refund), like Spell Coda")
  expect(not line(top, "Holy Binding"), "... Renew: no heal on you")
  expect(not line(top, "Downranked"), "... a full-power rank says nothing about downranking")
  if best.rank == 9 then
    expect(top[#top - 1]:find("Your most efficient rank"), "... the top rank is the most efficient")
  else
    expect(top[#top - 1]:find("Most efficient: Rank " .. best.rank, 1, true), "... and names the most efficient rank (" .. best.rank .. ")")
    local b = spellTip(100 + best.rank)
    expect(b[#b - 1]:find("Your most efficient rank"), "the most efficient rank says so on its own tooltip")
  end
  -- a downranked rank: what it really heals, with its share of your healing power
  local low
  for _, rk in ipairs(ranks) do if rk.power < 0.995 and not low then low = rk end end
  expect(low ~= nil, "Renew has a downranked rank at this level")
  local lt = spellTip(100 + low.rank)
  realprint("spell tooltip (Renew " .. low.rank .. ") ->", table.concat(lt, " / "))
  expect(line(lt, "Downranked: heals " .. int(low.raw.heal) .. " (" .. math.floor(low.power * 100 + 0.5) .. "% of your healing power)"),
    "... a downranked rank says what it really heals")
  -- Shift: the working of the rank, then every rank
  local realShift = IsShiftKeyDown
  IsShiftKeyDown = function() return true end
  local sh = spellTip(109)
  realprint("spell tooltip (Renew 9, Shift) ->\n    " .. table.concat(sh, "\n    "))
  expect(GameTooltip.hmShift == true, "Shift: the tooltip knows it was drawn with Shift down")
  local work = sh[2] or ""
  local p9 = sp9.parts
  expect(work:find("(" .. int(p9.base) .. " + ", 1, true) and work:find("healing power) x ", 1, true) and work:find("talents = " .. int(r9.raw.heal), 1, true),
    "Shift: base + coefficient x healing power, times talents, is the heal: " .. work)
  expect(math.abs((p9.base + sp9.coeff * p9.healing) * p9.talentMult - r9.raw.heal) < 0.5, "... and that sum is the heal")
  expect(line(sh, "with crits (") and line(sh, "= " .. int(r9.raw.expected)), "... then with crits: the expected heal")
  local oh = S.input.settings.overheal.RENEW
  expect(line(sh, "after " .. math.floor(oh * 100 + 0.5) .. "% overheal = |cff40ff40" .. int(r9.raw.expected * (1 - oh))),
    "... then after your overheal")
  expect(line(sh, "Rank = Heal / Mana = Per mana"), "... then a table of every rank")
  local shown, foldedLine = 0, nil
  for _, l in ipairs(sh) do
    if l:find("Rank %d+|r") then shown = shown + 1 end
    if l:find("Ranks %d+%-%d+: ") then foldedLine = l end
  end
  local floorN = 0
  for _, rk in ipairs(ranks) do if rk.power <= 0.1 + 1e-6 then floorN = floorN + 1 end end
  expect(floorN < 2 or foldedLine, "... ranks at the 10% floor share one line")
  expect(shown + (foldedLine and floorN or 0) >= #ranks, "... and every other rank has its own row")
  expect(line(sh, "Rank " .. best.rank .. "|r") and line(sh, "Rank " .. best.rank .. "|r"):find("|cff40ff40", 1, true),
    "... the most efficient rank in green")
  expect(line(sh, "|cffffffff  Rank 9|r"), "... the rank you hover in white")
  expect(line(sh, "Rank " .. low.rank .. "|r|cffff9933 (" .. math.floor(low.power * 100 + 0.5) .. "%)"), "... a downranked rank's share in orange")
  expect(not line(sh, "Shift:"), "... and no Shift hint")
  -- Shift pressed or let go over the tooltip: drawn again
  local redrawn = 0
  local realRefresh, realIsShown = GameTooltip.RefreshData, GameTooltip.IsShown
  GameTooltip.RefreshData = function() redrawn = redrawn + 1 end
  GameTooltip.IsShown = function() return true end
  ns.RefreshSpellTip(GameTooltip)
  expect(redrawn == 0, "Shift unchanged: not drawn again")
  IsShiftKeyDown = function() return false end
  ns.RefreshSpellTip(GameTooltip)
  expect(redrawn == 1 and GameTooltip.hmSpell == nil, "Shift let go: drawn again")
  GameTooltip.RefreshData, GameTooltip.IsShown = realRefresh, realIsShown
  IsShiftKeyDown = realShift
  expect(#spellTip(999) == 0, "a spell that isn't a known healing rank: no line")
  local once = #spellTip(109)
  postCalls[1](GameTooltip, { id = 109 })
  expect(#GameTooltip.lines == once, "the lines are added once per tooltip")
  -- a hidden ("secret") spell ID in combat: comparing it errors in the real client
  local secret = setmetatable({}, { __eq = function() error("compared a secret") end })
  local realSecret = issecretvalue
  issecretvalue = function(v) return v == nil and false or rawequal(v, secret) end
  local okSecret = pcall(spellTip, secret)
  expect(okSecret and #GameTooltip.lines == 0, "a secret spell ID: no line and no error")
  issecretvalue = realSecret
  HolyMathDB.PRIEST.tooltips.spells = false
  expect(#spellTip(109) == 0, "spell tooltips off: no line")
  HolyMathDB.PRIEST.tooltips.spells = true
end

-- macro tooltips (#showtooltip): the lines of the spell the button's macro casts now, so a
-- [help] heal / [harm] nuke macro shows them on the heal and nothing on the nuke
expect(postCalls[25] ~= nil, "macro tooltip hook registered")
do
  local realAction, realMacro, realOwner = GetActionInfo, GetMacroSpell, GameTooltip.GetOwner
  local friendly = true
  GetActionInfo = function(slot)
    if slot == 7 then return "macro", 12 end            -- classic: the macro's index
    if slot == 8 then return "macro", 301, "spell" end  -- newer clients: the macro's spell
    return "spell", 107
  end
  GetMacroSpell = function(i) if i == 12 then return friendly and 109 or 999 end end   -- Renew, or a nuke
  local b7, b8 = newFrame("ActionButton7"), newFrame("ActionButton8")
  b7.action, b8.action = 7, 8
  local owner = b7
  GameTooltip.GetOwner = function() return owner end
  local function tip(kind, data)
    GameTooltip.lines = {}; GameTooltip.hmSpell = nil
    postCalls[kind](GameTooltip, data)
    return table.concat(GameTooltip.lines, " | ")
  end
  local renew, flash = tip(1, { id = 109 }), tip(1, { id = 301 })
  expect(renew:find("Heal per mana") and flash:find("Heal per mana"), "macro: the spell tooltips to match")
  expect(tip(25, { type = 25 }) == renew, "macro, [help]: Renew's lines, as on the spell")
  friendly = false
  expect(tip(25, { type = 25 }) == "", "macro, [harm]: a nuke, no lines")
  owner = b8
  expect(tip(25, { type = 25 }) == flash, "macro (newer client, spell in the slot): Flash Heal's lines")
  -- not on an action button (the macro window): the tooltip's own spell line; an item's is not a spell
  owner = newFrame()
  expect(tip(25, { lines = { { tooltipID = 109, tooltipType = 1 } } }) == renew, "macro, no button: the tooltip's spell line")
  expect(tip(25, { lines = { { tooltipID = 109, tooltipType = 0 } } }) == "", "macro showing an item: no lines")
  expect(tip(25, { lines = { { tooltipID = 109 } } }) == "", "macro, a line of no kind: not taken as a spell")
  -- the client hides the action (secret): nothing, and no error
  local realSecret = issecretvalue
  owner = b7
  issecretvalue = function(v) return v == 12 end
  expect(tip(25, { type = 25, lines = { { tooltipID = 109, tooltipType = 1 } } }) == "", "macro, hidden action: no lines")
  issecretvalue = realSecret
  -- Shift: the math and every rank, as on the spell
  friendly = true
  IsShiftKeyDown = function() return true end
  local renewShift = tip(1, { id = 109 })
  expect(tip(25, { type = 25 }) == renewShift and renewShift:find("Rank", 1, true), "macro, Shift: the math and every rank")
  IsShiftKeyDown = nil
  -- a client with no macro post-call: the SetAction hook adds it, once
  GameTooltip.lines = {}; GameTooltip.hmSpell = nil
  GameTooltip:SetAction(7)
  expect(table.concat(GameTooltip.lines, " | ") == renew, "macro via SetAction: Renew's lines")
  GameTooltip.lines = {}; GameTooltip.hmSpell = nil
  postCalls[25](GameTooltip, { type = 25 }); GameTooltip:SetAction(7)
  expect(table.concat(GameTooltip.lines, " | ") == renew, "macro via both hooks: the lines once")
  GameTooltip.lines = {}; GameTooltip.hmSpell = nil
  GameTooltip:SetAction(9)
  expect(#GameTooltip.lines == 0, "SetAction on a spell: left to the spell post-call")
  GetActionInfo, GetMacroSpell, GameTooltip.GetOwner = realAction, realMacro, realOwner
  GameTooltip.lines = {}; GameTooltip.hmSpell = nil
end

-- arrows on your bags and bank: green up on an item the tooltip calls an Upgrade, red down on a
-- Downgrade, nothing on the cowl you wear or what isn't gear; off in the window, back on. Forever's
-- bags as AHPrice reads them: the combined bags (EnumerateValidItems, GetBagID/GetID), the bank's
-- panel (a button pool, GetBankTabID/GetContainerSlotID) and the older bank slots (BankFrameItemN)
do
  local BA = ns.BagArrows
  ITEMS["|Hitem:1004:0:|h"] = { loc = "INVTYPE_HEAD", lines = { "Worse Cowl", "+5 Intellect" } }
  local function shownFrame(name)
    local f = newFrame(name); f.shown = true
    f.IsVisible = function(self) return self.shown == true end
    return f
  end
  local function button(bag, slot, bankTab)
    local b = shownFrame()
    if bankTab then b.GetBankTabID = function() return bag end; b.GetContainerSlotID = function() return slot end
    else b.GetBagID = function() return bag end; b.GetID = function() return slot end end
    return b
  end
  local bags = shownFrame("ContainerFrameCombinedBags")
  local btns = {}
  local contents = { "|Hitem:1002:0:|h", "|Hitem:1004:0:|h", "|Hitem:1001:0:|h", "|Hitem:7777:0:|h" }
  for i = 1, 4 do btns[i] = button(0, i); bagItems["0:" .. i] = contents[i] end
  function bags:EnumerateValidItems()
    local i = 0
    return function() i = i + 1; if btns[i] then return i, btns[i] end end
  end
  BankFrame = shownFrame("BankFrame")
  BankFrame.BankPanel = shownFrame()
  local tabBtn = button(6, 3, true)
  bagItems["6:3"] = "|Hitem:1002:0:|h"
  BankFrame.BankPanel.itemButtonPool = { EnumerateActive = function()
    local done = false
    return function() if not done then done = true; return tabBtn, true end end
  end }
  local old = shownFrame("BankFrameItem1"); old.GetID = function() return 1 end
  bagItems["-1:1"] = "|Hitem:1004:0:|h"
  BA.Flush()
  local function arrows()
    local t = {}
    for i = 1, 4 do t[i] = BA.Describe(btns[i]) or "-" end
    t[5] = BA.Describe(tabBtn) or "-"
    t[6] = BA.Describe(old) or "-"
    return table.concat(t, " ")
  end
  realprint("bag arrows ->", arrows())
  expect(HolyMathDB.PRIEST.tooltips.bagArrows == true, "bag arrows: on by default")
  expect(arrows() == "up down - - up down", "bag arrows: up on an upgrade, down on a downgrade (bags, bank tab, old bank), none on what you wear or isn't gear")
  expect(ns.ItemUpgrade("|Hitem:1002:0:|h") == 1 and ns.ItemUpgrade("|Hitem:1004:0:|h") == -1 and ns.ItemUpgrade("|Hitem:1001:0:|h") == 0,
    "bag arrows: the item tooltip's verdict (Upgrade, Downgrade, equipped)")
  local a = BA.active[btns[2]]
  expect(a and a.tex and a.tex.texture and a.btn == btns[2], "bag arrows: a frame of ours over the button (the fake client has no atlas: the fallback)")
  expect(a and a.border and #a.border == 4 and a.width == 16, "bag arrows: in a 16-pixel box with a border, as AHPrice's badges")
  expect(a and a.glow and a.glow.shown and BA.active[btns[1]] and not BA.active[btns[1]].glow.shown,
    "bag arrows: the down arrow has its second layer (not faded), the up arrow none")
  local touched = false
  for k in pairs(btns[2]) do if k ~= "scripts" and k ~= "events" and k ~= "lines" and k ~= "shown" and type(btns[2][k]) ~= "function" then touched = touched or k end end
  expect(not touched, "bag arrows: nothing written onto the game's button (" .. tostring(touched) .. ")")
  -- the tooltip says the same word
  GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = "|Hitem:1004:0:|h"
  postCalls[0](GameTooltip)
  expect((GameTooltip.lines[1] or ""):find("Downgrade"), "bag arrows: the down arrow's item tooltip says Downgrade")
  GameTooltip.lines = {}; GameTooltip.fpLink = nil
  -- the bags closed: gone at once; open again: back
  bags.shown = false; for i = 1, 4 do btns[i].shown = false end
  BA.Tick(0)
  expect(arrows() == "- - - - up down", "bag arrows: a closed bag's arrows go at once")
  bags.shown = true; for i = 1, 4 do btns[i].shown = true end
  BA.Flush()
  expect(arrows() == "up down - - up down", "bag arrows: open again, back")
  -- switched off in the window: gone; on again: back
  HolyMathDB.PRIEST.tooltips.bagArrows = false
  BA.Refresh()
  expect(arrows() == "- - - - - -", "bag arrows: switched off, none")
  HolyMathDB.PRIEST.tooltips.bagArrows = true
  BA.Refresh(); BA.Flush()
  expect(arrows() == "up down - - up down", "bag arrows: on again, back")
  -- an item moved: the slot shows the new one's
  bagItems["0:1"] = "|Hitem:1004:0:|h"
  BA.Flush()
  expect(arrows():sub(1, 4) == "down", "bag arrows: a slot follows what's in it")
  -- your state changed (gear, buffs): worked out again, the arrows kept meanwhile
  ns.MarkDirty()
  BA.Tick(2)
  expect(arrows():sub(1, 4) == "down", "bag arrows: kept while your state is worked out again")
  BA.Flush()
  expect(arrows() == "down down - - up down", "bag arrows: the same after your state changed")
  printed = {}
  SlashCmdList.HOLYMATH("bags")
  local out = table.concat(printed, "\n")
  expect(out:find("bag arrows: on; buttons found: bank panel 1, bank slots 1, combined bags 4") and out:find("bag 0 slot 2 |Hitem:1004:0:|h: should %-1, known %-1, shows down"),
    "/hm bags: where the buttons are and each gear item's arrow")
  local errs = {}
  for k, e in pairs(ns.errors) do if k == "bagArrows" or k == "itemArrow" then errs[#errs + 1] = k .. ": " .. e.last end end
  expect(#errs == 0, "bag arrows: no errors " .. table.concat(errs, "; "))
  bagItems = {}
  bags.shown = false; BankFrame.shown = false
  BA.Tick(0)
  ContainerFrameCombinedBags, BankFrame = nil, nil
end

-- numbers on your action bars: the spell tooltip's, on the buttons of the healing spells
-- you know, Blizzard's and Bartender's (LibActionButton's state), a macro's spell too
do
  local AB = ns.ActionBars
  local bars = HolyMathDB.PRIEST.actionBars
  expect(AB and bars and bars.show and bars.expected and bars.hpm and not bars.hps and bars.oom,
    "action bars: on by default, with expected heal, per mana and casts until out of mana")
  local slots = { [1] = { "spell", 109 }, [2] = { "spell", 204 }, [3] = { "macro", 601, "spell" }, [5] = { "spell", 301 },
                  [6] = { "spell", 999 } }
  local realAction, realPower = GetActionInfo, UnitPower
  GetActionInfo = function(slot) local a = slots[slot]; if a then return a[1], a[2], a[3] end end
  local mana = 5000
  UnitPower = function() return mana end
  local b1, b2, b3 = newFrame("ActionButton1"), newFrame("ActionButton2"), newFrame("MultiBarBottomLeftButton3")
  b1.action, b2.action, b3.action = 1, 2, 3
  local bt = newFrame("BT4Button5"); bt._state_type, bt._state_action = "action", 5
  local other = newFrame("BT4Button6"); other._state_type, other._state_action = "action", 6
  AB.Refresh()
  local S = ns.State()
  local regen = (S.st.mp5 + S.st.combatRegen) / 5
  local function want(id)
    local this, best, n = ns.SpellRank(id)
    local oom = math.floor(mana / (this.cost - regen * this.time))
    local hpm = this.raw.hpm < 9.995 and string.format("%.2f", this.raw.hpm) or string.format("%.1f", this.raw.hpm)
    local mark = (n > 1 and best.rank == this.rank) and "best" or (this.power < 0.995 and "downranked" or nil)
    return { hpm, string.format("%d", math.floor(this.raw.expected + 0.5)), tostring(oom) }, mark, this
  end
  local function same(a, b) return table.concat(a, " ") == table.concat(b, " ") end
  for _, c in ipairs({ { b1, 109, "Renew 9" }, { b2, 204, "Greater Heal 4" }, { b3, 601, "a macro's Prayer of Mending 1" },
                       { bt, 301, "Bartender: Flash Heal 1" } }) do
    local d = AB.Describe(c[1])
    local lines, mark = want(c[2])
    realprint("    action bar " .. c[3] .. ": " .. table.concat(d.lines, " / ") .. "  mark " .. tostring(d.mark))
    expect(d.spell == c[2] and same(d.lines, lines) and d.mark == mark,
      "action bar, " .. c[3] .. ": " .. table.concat(lines, " / ") .. " mark " .. tostring(mark))
  end
  local _, _, fh1 = want(301)
  expect(fh1.power < 0.995, "Flash Heal 1 is downranked at 60")
  expect(#AB.Describe(other).lines == 0, "a spell that isn't a known healing rank: nothing on its button")
  -- each number in its colour and corner, clear of the keybind; the heal per mana green or
  -- orange on the most efficient or a downranked rank (no square then)
  local o = AB.buttons[b1]
  expect(o.lines.expected.color[1] == 1 and o.lines.hpm.color[3] == 1 and o.lines.oom.color[1] < 1, "each number in its colour")
  local ob, op = AB.buttons[bt], AB.buttons[b3]
  expect(ob.lines.hpm.color[1] == 1 and ob.lines.hpm.color[2] < 1 and op.lines.hpm.color[2] == 1 and op.lines.hpm.color[1] < 1
    and not (ob.mark and ob.mark.shown), "heal per mana: orange on a downranked rank, green on the most efficient, no square")
  bars.hpm = false; AB.Refresh()
  expect(ob.mark and ob.mark.shown and AB.Describe(bt).mark == "downranked" and #AB.Describe(bt).lines == 2,
    "heal per mana off: the mark is a square in its corner")
  bars.hpm = true; AB.Refresh()
  expect(not ob.mark.shown, "and back on the number")
  -- a macro's name hides under the numbers, and comes back when they go
  b3.Name = { alpha = 1, SetAlpha = function(self, a) self.alpha = a end }
  AB.Refresh()
  expect(b3.Name.alpha == 0, "a macro's name hides under the numbers")
  -- heal per second on: four lines, smaller
  bars.hps = true; AB.Refresh()
  local this = ns.SpellRank(109)
  local d = AB.Describe(b1)
  expect(#d.lines == 4 and d.hps == string.format("%d", math.floor(this.raw.hps + 0.5)) and o.lines.hps.font[2] == 10,
    "heal per second on: four lines, " .. table.concat(d.lines, " / "))
  bars.hps = false; AB.Refresh()
  -- marks off
  bars.best, bars.downranked = false, false; AB.Refresh()
  expect(AB.Describe(bt).mark == nil and AB.Describe(b1).mark == nil, "marks off: no corner marks")
  bars.best, bars.downranked = true, true; AB.Refresh()
  -- your mana changes: casts until out of mana follows, a few times a second
  mana = 2000
  local f = frames[#frames]
  for _, fr in ipairs(frames) do if fr.events.UNIT_POWER_UPDATE then f = fr end end
  f.scripts.OnEvent(f, "UNIT_POWER_UPDATE", "player")
  AB.Tick(0.25)
  expect(AB.Describe(b1).oom == tostring(want(109)[3]), "casts until out of mana follows your mana: " .. AB.Describe(b1).oom)
  -- your mana hidden in combat: through the game's curve, the same number
  local secret = setmetatable({}, { __eq = function() error("compared a secret") end })
  local realSecret = issecretvalue
  issecretvalue = function(v) return v ~= nil and rawequal(v, secret) end
  UnitPower = function() return secret end
  C_CurveUtil = { CreateCurve = function()
    local c = { pts = {} }
    function c:SetType() end
    function c:ClearPoints() self.pts = {} end
    function c:AddPoint(x, y) self.pts[#self.pts + 1] = { x, y } end
    function c:Eval(x)
      local p = self.pts
      if x <= p[1][1] then return p[1][2] end
      for i = 2, #p do
        if x <= p[i][1] then return p[i - 1][2] + (p[i][2] - p[i - 1][2]) * (x - p[i - 1][1]) / (p[i][1] - p[i - 1][1]) end
      end
      return p[#p][2]
    end
    return c
  end }
  Enum.LuaCurveType = { Linear = 0 }
  UnitPowerPercent = function(_, _, _, curve) return curve:Eval(mana / S.st.manaPool) end
  AB.Refresh()
  expect(AB.Describe(b1).oom == tostring(want(109)[3]) and AB.Describe(b2).oom == tostring(want(204)[3]),
    "secret mana: casts until out of mana through the curve, " .. AB.Describe(b1).oom .. " and " .. AB.Describe(b2).oom)
  mana = 30
  AB.Refresh()
  expect(AB.Describe(b2).oom == "0", "secret mana, too little for a cast: 0")
  -- a hidden spell ID: the button keeps what it showed, no error
  local keep = AB.Describe(b1).lines[1]
  slots[1] = { "spell", secret }
  AB.Refresh()
  expect(AB.Describe(b1).lines[1] == keep, "a secret spell ID on a button: it keeps its numbers")
  issecretvalue, C_CurveUtil, UnitPowerPercent, Enum.LuaCurveType = realSecret, nil, nil, nil
  mana = 5000; UnitPower = function() return mana end
  slots[1] = { "spell", 109 }
  -- the button gets another spell, or none
  slots[1] = nil
  AB.Tick(0.5)
  expect(#AB.Describe(b1).lines == 0, "a button emptied: its numbers go")
  slots[1] = { "spell", 109 }
  AB.Tick(0.5)
  expect(#AB.Describe(b1).lines == 3, "a spell put back: its numbers come back")
  -- off: nothing anywhere
  bars.show = false; AB.Refresh()
  expect(#AB.Describe(b1).lines == 0 and AB.Describe(bt).mark == nil and b3.Name.alpha == 1,
    "action bars off: no numbers, no marks, the macro's name back")
  bars.show = true; AB.Refresh()
  expect(#AB.Describe(b1).lines == 3, "and on again")
  local errs = {}
  for k in pairs(ns.errors or {}) do if k == "actionBars" then errs[#errs + 1] = tostring(ns.errors[k].last) end end
  expect(#errs == 0, "action bars: no errors (" .. table.concat(errs, ", ") .. ")")
  GetActionInfo, UnitPower = realAction, realPower
  AB.Refresh()
end

-- inside an instance: tooltips aren't read for heals (the ones from outside are kept)
do
  local realDesc, realInside = C_Spell.GetSpellDescription, IsInInstance
  ns.clientSeen = nil; ns.MarkDirty()
  local S = ns.State()
  local function gh4(state) for _, r in ipairs(state.info.client) do if r.key == "GH" and r.rank == 4 then return r end end end
  local outside = gh4(S)
  expect(outside.baseFrom == "client" and not S.info.inInstance, "outside: Greater Heal 4 read from its tooltip")
  IsInInstance = function() return true, "party" end
  C_Spell.GetSpellDescription = function(id)       -- a dungeon tooltip showing far more
    if id == 204 then return "A slow casting spell that heals a single target for 3,960 to 4,314." end
    return realDesc(id)
  end
  ns.MarkDirty(); S = ns.State()
  local inside = gh4(S)
  expect(S.info.inInstance and inside.client == nil and inside.baseFrom == "earlier" and inside.base == outside.base,
    "inside an instance: the heal read outside is kept")
  printed = {}
  SlashCmdList.HOLYMATH("check")
  local out = table.concat(printed, "\n")
  expect(out:find("in an instance") and out:find("kept from outside the instance"), "/hm check says why")
  SlashCmdList.HOLYMATH("dump")
  expect(HolyMathDB.dump.inInstance == true and HolyMathDB.dump.instanceType == "party", "/hm dump records the instance")
  IsInInstance = realInside; C_Spell.GetSpellDescription = realDesc
  ns.MarkDirty(); S = ns.State()
  expect(not S.info.inInstance and gh4(S).baseFrom == "client", "back outside: read again")
  SlashCmdList.HOLYMATH("dump")
  expect(HolyMathDB.dump.inInstance == false, "/hm dump outside says so")
end

-- tooltip text not loaded yet: ask the game for it once, and look again when it says it's there
do
  local asked = {}
  C_Spell.RequestLoadSpellData = function(id) asked[#asked + 1] = id end
  ns.requestedText = nil; ns.MarkDirty(); ns.State()
  expect(ns.textPending and #asked > 0, "missing tooltip text is asked for (" .. #asked .. " spells)")
  local n = #asked
  ns.MarkDirty(); ns.State()
  expect(#asked == n, "... once per spell per session")
  expect(core.events.SPELL_TEXT_UPDATE and core.events.SPELL_DATA_LOAD_RESULT and core.events.PLAYER_ENTERING_WORLD,
    "listens for spell text and for entering or leaving an instance")
  ns.State()
  core.scripts.OnEvent(core, "SPELL_DATA_LOAD_RESULT", 105, true)
  local S0 = ns.State()
  core.scripts.OnEvent(core, "SPELL_TEXT_UPDATE", 105)
  expect(ns.State() ~= S0, "spell text arriving makes it look again")
  ns.textPending = false
  local S1 = ns.State()
  core.scripts.OnEvent(core, "SPELL_TEXT_UPDATE", 105)
  expect(ns.State() == S1, "... but not when nothing was missing")
  C_Spell.RequestLoadSpellData = nil
  -- a raid's buffs coming and going (UNIT_AURA many times a second): no rebuild each time, and none
  -- at all while your stats and buffs are what they were (19 Dec 2026: it lagged the game in a raid)
  local G, builds = ns.Game, 0
  local realBuild = G.BuildInput
  G.BuildInput = function(...) builds = builds + 1; return realBuild(...) end
  local realTime = GetTime
  local now = 100
  GetTime = function() return now end
  ns.MarkDirty(); local SA = ns.State(true)
  builds = 0
  local wakes, realAB, realBA, realSync = 0, ns.ActionBars.StateChanged, ns.BagArrows.StateChanged, ns.Profiles.Sync
  ns.ActionBars.StateChanged = function() wakes = wakes + 1 end
  ns.BagArrows.StateChanged = function() wakes = wakes + 1 end
  ns.Profiles.Sync = function() wakes = wakes + 1 end
  for _ = 1, 50 do core.scripts.OnEvent(core, "UNIT_AURA", "player") end
  expect(builds == 0 and wakes == 0, "buffs changing: nothing read, the bars, bags and profile left alone (" .. builds .. " reads, " .. wakes .. " wakes)")
  ns.ActionBars.StateChanged, ns.BagArrows.StateChanged, ns.Profiles.Sync = realAB, realBA, realSync
  for _ = 1, 50 do ns.State() end
  expect(builds == 0 and ns.State() == SA, "asked within 5 s: the state you have (" .. builds .. " reads)")
  now = 106
  local SB = ns.State()
  expect(builds == 1 and SB == SA, "... then read once, and with the same stats nothing worked out again (" .. builds .. " reads)")
  core.scripts.OnEvent(core, "PLAYER_EQUIPMENT_CHANGED")
  expect(ns.State() ~= SA, "gear changed: worked out again at once")
  G.BuildInput, GetTime = realBuild, realTime
  -- what's dear only when asked for
  local SL = ns.State()
  expect(rawget(SL, "spells") == nil and rawget(SL, "values"), "a rebuild works out no spell table until asked")
  expect(SL.spells and rawget(SL, "spells") == SL.spells, "... the first time it's asked for, once")
  -- a fight going on (you not in it yet, or the boss pull's first moment): no rebuild, the last state
  for _, f in ipairs({ "UnitAffectingCombat", "IsEncounterInProgress" }) do
    local real = _G[f]
    _G[f] = function() return true end
    ns.MarkDirty()
    expect(ns.State() == SL and ns.State(true) == SL, f .. ": no rebuild, the last state kept")
    _G[f] = real
  end
  -- only your stats changed: a new state at once, nothing left for later
  local realStat2 = UnitStat
  UnitStat = function(u, i) if i == 5 then local v = realStat2(u, i) + 40; return v, v, 0, 0 end return realStat2(u, i) end
  ns.MarkDirty()
  local t0 = os.clock()
  local SN = ns.State()
  local rebuildMs = (os.clock() - t0) * 1000
  expect(SN ~= SL and SN.values, "stats changed: a new state at once")
  realprint(string.format("     rebuild after a stats change %.1f ms (desktop Lua)", rebuildMs))
  expect(rebuildMs < 60, "... in a moment")
  UnitStat = realStat2
  ns.MarkDirty(); ns.State()
end

-- Only when the numbers are needed, a little each frame, and nothing in a fight (20 Dec 2026: the
-- game lagged in a raid and when the bags opened).
do
  local BA, G, RV = ns.BagArrows, ns.Game, ns.RaidValues
  local realTime = GetTime
  local now = 5000
  GetTime = function() return now end
  ns.MarkDirty(); ns.State()
  local S = ns.State()
  -- items weighed, counted (each asks what its stats are worth)
  local runs, realWorth = 0, RV.Worth
  RV.Worth = function(...) runs = runs + 1; return realWorth(...) end
  -- a bag of 24 pieces of gear
  local LOCS = { "INVTYPE_HEAD", "INVTYPE_LEGS", "INVTYPE_FEET", "INVTYPE_HAND", "INVTYPE_WAIST", "INVTYPE_WRIST" }
  local function item(id, i)
    local link = "|Hitem:" .. id .. ":0:|h"
    ITEMS[link] = { loc = LOCS[(i - 1) % #LOCS + 1], lines = { "Bag item " .. id, "+" .. (8 + i) .. " Intellect", "+" .. (30 - i) .. " Spirit",
      "Equip: Increases healing done by spells and effects by up to " .. (20 + 3 * i) .. "." } }
    return link
  end
  local bags = newFrame("ContainerFrameCombinedBags"); bags.shown = true
  bags.IsVisible = function(self) return self.shown == true end
  local btns = {}
  for i = 1, 24 do
    local b = newFrame(); b.shown = true
    b.IsVisible = function(self) return self.shown == true end
    b.GetBagID = function() return 0 end
    b.GetID = function() return i end
    btns[i] = b
    bagItems["0:" .. i] = item(6000 + i, i)
  end
  function bags:EnumerateValidItems()
    local i = 0
    return function() i = i + 1; if btns[i] then return i, btns[i] end end
  end
  local function shownArrows()
    local t = {}
    for i = 1, 24 do t[i] = BA.Describe(btns[i]) or "-" end
    return table.concat(t, " ")
  end
  local function known()
    local n = 0
    for i = 1, 24 do if BA.Describe(btns[i]) then n = n + 1 end end
    return n
  end
  -- those that should have one: every item but the about equal ones
  local function wanted()
    local n = 0
    for i = 1, 24 do if (ns.ItemUpgrade(bagItems["0:" .. i]) or 0) ~= 0 then n = n + 1 end end
    return n
  end
  -- frames until the arrows stand still (the garbage collector off, so the time is the work's)
  local function frames(most, dt)
    local n, worst, most1, still = 0, 0, 0, 0
    collectgarbage("stop")
    while n < most and still < 40 do
      local r0, t0 = runs, os.clock()
      BA.Tick(dt or 1 / 60)
      worst = math.max(worst, (os.clock() - t0) * 1000)
      most1 = math.max(most1, runs - r0)
      still = (runs == r0) and still + 1 or 0
      n = n + 1
    end
    collectgarbage("restart")
    return n - still, worst, most1
  end

  -- the bags open: a look and your state in the first frame, then the items within the frame's share
  runs = 0
  BA.longest = 0
  local f0 = os.clock()
  BA.Tick(0.3)   -- (the bags are looked through four times a second)
  local first = (os.clock() - f0) * 1000
  expect(#BA.slots == 24 and first < 15,
    string.format("bags opened: the frame that sees them keeps to its share (%.1f ms, %d of 24 items)", first, known()))
  local n, worst = frames(3000, 1 / 200)   -- (200 frames a second: 1 ms of each)
  realprint(string.format("     24 items in the bags: %d more frames, the longest %.1f ms, the longest go at the items %.1f ms (desktop Lua)",
    n, worst, BA.longest))
  expect(known() == wanted() and known() > 20, "... every item has its arrow in the end (" .. known() .. " of 24, the others about equal)")
  expect(BA.longest < 15 and worst < 15, string.format("... no frame of it is long (%.1f ms)", worst))
  -- the same arrows as each item worked out in one go
  local sliced = shownArrows()
  ns.ClearVerdicts()
  local whole = {}
  for i = 1, 24 do
    local k = ns.ItemUpgrade(bagItems["0:" .. i])
    whole[i] = k == 1 and "up" or k == -1 and "down" or "-"
  end
  expect(sliced == table.concat(whole, " ") and sliced:find("up") and sliced:find("down"),
    "... and they are the arrows of the items worked out in one go (" .. sliced .. ")")
  runs = 0
  for _ = 1, 60 do BA.Tick(1 / 60) end
  expect(runs == 0, "bags open and every item known: nothing more worked out (" .. runs .. " runs)")

  -- in a fight: new items wait, whatever says there's a fight
  for _, f in ipairs({ "UnitAffectingCombat", "IsEncounterInProgress", "InCombatLockdown" }) do
    local real = _G[f]
    _G[f] = function() return true end
    for i = 1, 4 do bagItems["0:" .. i] = item(6100 + i + (f == "UnitAffectingCombat" and 0 or f == "IsEncounterInProgress" and 10 or 20), i) end
    runs = 0
    for _ = 1, 90 do BA.Tick(1 / 60) end
    expect(runs == 0, f .. ": bags open with new items, nothing worked out (" .. runs .. " runs)")
    _G[f] = real
  end
  -- (an item you point at in a fight still gets its line: one item, asked for by you)
  do
    local real = UnitAffectingCombat
    UnitAffectingCombat = function() return true end
    GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = bagItems["0:1"]
    postCalls[0](GameTooltip)
    expect((GameTooltip.lines[1] or ""):find("grade"), "... an item's tooltip in a fight still has its line (" .. tostring(GameTooltip.lines[1]) .. ")")
    GameTooltip.lines = {}; GameTooltip.fpLink = nil
    UnitAffectingCombat = real
  end
  runs = 0
  frames(3000)
  expect(runs > 0 and known() == wanted(), "... the fight over: they get their arrows (" .. known() .. " of 24)")

  -- the bags closed with items still waiting: nothing worked out, and they are asked for again when it opens
  for i = 1, 24 do bagItems["0:" .. i] = item(6200 + i, i) end
  BA.Refresh()
  BA.Tick(1 / 60)
  bags.shown = false; for i = 1, 24 do btns[i].shown = false end
  runs = 0
  for _ = 1, 90 do BA.Tick(1 / 60) end
  expect(runs == 0 and known() == 0, "bags closed with items waiting: nothing worked out (" .. runs .. " runs)")
  bags.shown = true; for i = 1, 24 do btns[i].shown = true end
  frames(3000)
  expect(known() == wanted() and known() > 20, "... open again: worked out (" .. known() .. " of 24)")

  -- a fight's end with the stats you had: the state, the items' numbers and the arrows are kept
  local before = shownArrows()
  S = ns.State()
  local builds, realBuild = 0, G.BuildInput
  G.BuildInput = function(...) builds = builds + 1; return realBuild(...) end
  core.scripts.OnEvent(core, "PLAYER_REGEN_ENABLED")
  core.scripts.OnEvent(core, "ENCOUNTER_END")
  expect(builds == 0, "a fight's end: nothing read or worked out by itself (" .. builds .. " reads)")
  now = now + 10
  runs = 0
  local same = ns.State() == S
  for _ = 1, 150 do BA.Tick(1 / 60) end
  ns.ItemUpgrade(bagItems["0:1"])
  expect(same and builds == 1 and runs == 0 and shownArrows() == before,
    "... and with the stats you had: the same state when asked, no item worked out again (" .. builds .. " read, " .. runs .. " runs)")
  -- with other stats: a new state when something asks, and the bags follow
  local realStat = UnitStat
  UnitStat = function(u, i) if i == 5 then local v = realStat(u, i) + 60; return v, v, 0, 0 end return realStat(u, i) end
  core.scripts.OnEvent(core, "PLAYER_REGEN_ENABLED")
  now = now + 10
  local S2 = ns.State()
  expect(S2 ~= S, "... with other stats: a new state when asked")
  runs = 0
  now = now + 3
  frames(3000)
  expect(runs > 0 and known() == wanted(), "... and the open bags are worked out again with it")
  UnitStat = realStat
  G.BuildInput = realBuild

  -- what the tooltips, the bars and the bags read is the state: never the whole spell table
  ns.MarkDirty()
  local SL = ns.State()
  ns.ItemUpgrade(bagItems["0:2"])
  GameTooltip.lines = {}; GameTooltip.hmSpell = nil
  postCalls[1](GameTooltip, { id = 106 })
  GameTooltip.lines = {}; GameTooltip.hmSpell = nil
  ns.ActionBars.Refresh()
  frames(3000)
  expect(rawget(SL, "spells") == nil, "an item, a spell tooltip, the action bars and the bags: no spell table worked out")

  local errs = {}
  for k, e in pairs(ns.errors) do if k == "bagArrows" or k == "itemArrow" or k == "rebuild" then errs[#errs + 1] = k .. ": " .. e.last end end
  expect(#errs == 0, "a little each frame: no errors " .. table.concat(errs, "; "))
  RV.Worth = realWorth
  for i = 1, 24 do bagItems["0:" .. i] = nil; ITEMS["|Hitem:" .. (6000 + i) .. ":0:|h"] = nil end
  bags.shown = false; for i = 1, 24 do btns[i].shown = false end
  BA.Tick(0)
  ContainerFrameCombinedBags = nil
  GetTime = realTime
  ns.MarkDirty(); ns.State()
end

-- Item text -> stats, on the real text of 18 items from the 20 Nov dump, plus
-- the robe from the 20 Nov screenshot. Expected values read off the item text.
do
  local EXPECT = {
    ["Bad Mojo Mask"] = { int = 21 },                      -- shadow-only damage: not healing
    ["Triune Amulet"] = { spirit = 7, healing = 8 },
    ["Death Speaker Mantle"] = { int = 11, healing = 6 },
    ["Neophyte's Shirt"] = {},
    ["Civinad Robes"] = { spirit = 12, healing = 26 },     -- "healing done by up to 26 and damage ..." (was missed)
    ["Makeshift Belt"] = { int = 12, spirit = 10, healing = 6 },
    ["Marshdweller's Pants"] = { int = 8, spirit = 10, healing = 11 },
    ["Library Walkers"] = { int = 9, healing = 13 },       -- (was missed)
    ["Spidertank Oilrag"] = { mp5 = 3, healing = 9 },
    ["Jumanza Grips"] = { int = 7, healing = 18, mp5 = 4 }, -- (was missed)
    ["Bloodmaster's Ring"] = { int = 6, healing = 9 },
    ["Snake Hoop"] = { int = 5, healing = 6 },
    ["Roogug's Severed Head"] = { spirit = 6, hasUse = true },
    ["Carrot on a Stick"] = {},
    ["Chainlink Towel"] = { int = 3, spirit = 10 },
    ["Farraki Kris"] = { healing = 54, hasUse = true },
    ["Omega Orb"] = { mp5 = 3, healing = 9 },
    ["Dudd's Second-Favorite Wand"] = { int = 5, mp5 = 1 },
  }
  local items = dofile("tests/fixture_items.lua")
  items[#items + 1] = { name = "Beastbond Robe", lines = { "Soulbound", "Chest", "78 Armor", "+16 Intellect", "+16 Spirit",
    "Equip: Your spells pierce 5 Magical Resistance.", "Durability 80 / 80", "Requires Level 50" } }
  EXPECT["Beastbond Robe"] = { int = 16, spirit = 16 }
  -- the 3 Dec screenshot: a percent with a decimal ("1.0%" was read as nothing)
  items[#items + 1] = { name = "Eye of the Beast", lines = { "Soulbound", "Unique-Equipped", "Trinket",
    "Equip: Improves your chance to get a Critical Strike with Spells by 1.0%.",
    "Use: Increases your Spell Hit chance by 7% for 20 sec. (5 Min Cooldown)" } }
  EXPECT["Eye of the Beast"] = { crit = 1, hasUse = true }
  -- the 19 Dec screenshot: plain "a critical strike" (Forever's shared crit rating) is spell crit too
  items[#items + 1] = { name = "Sorrow's Reflection", lines = { "Binds when picked up", "Ranged", "Wand",
    "107 - 201 Nature Damage", "+4 Stamina", "Equip: Improves your chance to get a critical strike by 0.5%.",
    "Equip: Increases healing done by up to 24 and damage done by up to 8 for all magical spells and effects.",
    "Requires Level 60" } }
  EXPECT["Sorrow's Reflection"] = { crit = 0.5, healing = 24 }
  for _, it in ipairs(items) do
    local got, want = ns.Game.StatsFromLines(it.lines), EXPECT[it.name]
    local same = want ~= nil
    for _, k in ipairs({ "int", "spirit", "healing", "mp5", "crit", "haste", "hasUse" }) do
      if want and got[k] ~= want[k] then same = false end
    end
    expect(same, "item text: " .. it.name)
  end
end

-- The game's own item stats (20 Nov dump) agree with our text reading on all 18 items
do
  local text = dofile("tests/fixture_items.lua")
  local game = dofile("tests/fixture_items_game.lua")
  local same = 0
  for _, it in ipairs(text) do
    local a = ns.Game.StatsFromLines(it.lines)
    local b = ns.Game.StatsFromGame(game[it.name]) or {}
    local ok = true
    for key in pairs(ns.Game.FROM_GAME) do if (a[key] or 0) ~= (b[key] or 0) then ok = false; realprint("    differs: " .. it.name .. " " .. key) end end
    if ok then same = same + 1 end
  end
  expect(same == #text and #text == 18, "game item stats == text reading on all 18 dumped items")

  -- the game's table wins: an item whose wording we don't recognise still counts
  ITEMS["|Hitem:5001:0:|h"] = { loc = "INVTYPE_WAIST", lines = { "Odd Sash", "Equip: Mends allies for up to 30 more." } }
  C_Item.GetItemStats = function(link)
    if link:find("item:5001") then return { ITEM_MOD_SPELL_HEALING_DONE_SHORT = 30, ITEM_MOD_INTELLECT_SHORT = 5 } end
  end
  ns.Game.ClearItemCache()
  local st = ns.Game.ItemStats("|Hitem:5001:0:|h")
  expect(st.healing == 30 and st.int == 5 and st.source == "game", "unrecognised wording: healing taken from the game's stat table")
  expect((ns.counts.itemStatMismatch or 0) >= 1, "text/game disagreement counted for /hm dump")
  C_Item.GetItemStats = nil
  ns.Game.ClearItemCache()
end

-- the screenshot's comparison: Beastbond Robe (+16 int, +16 spirit) replacing
-- Civinad Robes (+12 spirit, +26 healing) must be a LOSS for a healer
do
  ITEMS["|Hitem:3001:0:|h"] = { loc = "INVTYPE_CHEST", lines = { "Civinad Robes", "+7 Stamina", "+12 Spirit",
    "Equip: Increases healing done by up to 26 and damage done by up to 9 for all magical spells and effects." } }
  ITEMS["|Hitem:3002:0:|h"] = { loc = "INVTYPE_CHEST", lines = { "Beastbond Robe", "+16 Intellect", "+16 Spirit" } }
  local realInv = GetInventoryItemLink
  GetInventoryItemLink = function(u, slot) if slot == 5 then return "|Hitem:3001:0:|h" end return realInv(u, slot) end
  ns.ClearVerdicts()
  GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = "|Hitem:3002:0:|h"
  postCalls[0](GameTooltip)
  realprint("robe swap ->", table.concat(GameTooltip.lines, " / "))
  expect(table.concat(GameTooltip.lines, " / "):find("%-%d"), "Beastbond over Civinad Robes shows a loss")
  GetInventoryItemLink = realInv
  ns.ClearVerdicts()
end

-- an enchanted item: three lines, the item (the number Equipped had), the enchant (in gray) and the two together; a bare item keeps its one line
do
  ITEMS["|Hitem:3002:0:|h"] = ITEMS["|Hitem:3002:0:|h"] or { loc = "INVTYPE_CHEST", lines = { "Beastbond Robe", "+16 Intellect", "+16 Spirit" } }
  local realInv = GetInventoryItemLink
  local worn = "|Hitem:3002:0:|h"
  GetInventoryItemLink = function(u, slot) if slot == 5 then return worn end return realInv(u, slot) end
  ns.ClearVerdicts()
  local function tip(link)
    GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = link
    postCalls[0](GameTooltip)
    return GameTooltip.lines
  end
  local function num(l) return tonumber((l or ""):match("= |c%x%x%x%x%x%x%x%x([%+%-]?[%d%.]+) healing power")) end
  local bare = tip(worn)
  local eq = num(bare[2])
  expect(#bare == 2 and (bare[2] or ""):find("^  Equipped = ") and eq,
    "a bare item you wear: just Equipped (" .. table.concat(bare, " / ") .. ")")
  -- Major Intellect (+10 intellect, enchant 1893) on the robe you wear
  worn = "|Hitem:3002:1893:|h"
  ns.ClearVerdicts()
  local L = tip(worn)
  realprint("enchanted robe ->", table.concat(L, " / "))
  local item, ench, total = num(L[2]), num(L[3]), num(L[4])
  local S = ns.State()
  local want = worthOf(S, { int = 10 })
  expect(L[1] == "|cffffd100Holy Math|r" and (L[2] or ""):find("^  Item = |cffffffff") and item and eq and math.abs(item - eq) < 0.051,
    "enchanted: Item, the number Equipped had (" .. tostring(L[2]) .. ")")
  expect((L[3] or ""):find("^  Enchant %(%+10 Int%) = |cff9d9d9d") and ench and want and ench > 0 and math.abs(ench - want) < 0.051,
    string.format("... Enchant (+10 Int) in gray, its 10 intellect (%s, %.2f)", tostring(L[3]), want or -1))
  expect((L[4] or ""):find("^  Total = |cffffffff") and total and math.abs(total - (item + ench)) < 0.11 and #L == 4,
    "... Total, the two together (" .. tostring(L[4]) .. ")")
  -- the same robe in your bags with Greater Stats (+4 intellect, +4 spirit): it is the one you
  -- wear as far as the tooltip goes, so the lines are the worn one's, your enchant with them
  local B = tip("|Hitem:3002:1891:|h")
  expect(table.concat(B, " / ") == table.concat(L, " / "), "an enchanted copy in your bags: the lines of the one you wear (" .. table.concat(B, " / ") .. ")")
  local want2 = worthOf(S, { int = 4 - 10, spirit = 4 })
  -- another robe in your bags, enchanted: the item, its enchant in place of yours, and the two together
  ITEMS["|Hitem:3003:0:|h"] = { loc = "INVTYPE_CHEST", lines = { "Third Robe", "+20 Intellect", "+20 Spirit" } }
  ns.ClearVerdicts()
  local plainRobe = tip("|Hitem:3003:0:|h")
  local over = num(plainRobe[2])
  expect((plainRobe[2] or ""):find("^  Over what you wear = ") and #plainRobe == 2,
    "a bare robe over yours: its one line, your enchant moved over (" .. table.concat(plainRobe, " / ") .. ")")
  ns.ClearVerdicts()
  local X = tip("|Hitem:3003:1891:|h")
  realprint("other robe ->", table.concat(X, " / "))
  local xi, xe, xt = num(X[2]), num(X[3]), num(X[4])
  expect((X[2] or ""):find("^  Item = |cff40ff40%+") and xi and math.abs(xi - over) < 0.051
    and (X[3] or ""):find("^  Enchant %(%+4 Int, %+4 Spirit%) = ") and xe and math.abs(xe - want2) < 0.051
    and (X[4] or ""):find("^  Total = ") and xt and math.abs(xt - (xi + xe)) < 0.11,
    "an enchanted robe from your bags: Item, its enchant in place of yours, Total (" .. table.concat(X, " / ") .. ")")
  local verdict = xt >= 1 and "Upgrade" or (xt <= -1 and "Downgrade" or "About equal")
  expect(X[1]:find(verdict), "... the verdict from the total (" .. X[1] .. ")")
  -- the same enchant as yours: nothing changes, so its one line
  ns.ClearVerdicts()
  local Y = tip("|Hitem:3003:1893:|h")
  expect((Y[2] or ""):find("^  Over what you wear = ") and #Y == 2, "... with your own enchant on it: its one line (" .. table.concat(Y, " / ") .. ")")
  -- Shift: what each stat gives, in gray under Item, best first, adding up to it; a stat that
  -- does nothing for healing with a dash
  ITEMS["|Hitem:3004:0:|h"] = { loc = "INVTYPE_CHEST", lines = { "Fourth Robe", "+7 Stamina", "+10 Intellect", "+8 Spirit",
    "Equip: Increases healing done by spells and effects by up to 22." } }
  worn = "|Hitem:3004:1893:|h"
  ns.ClearVerdicts()
  local realShift = IsShiftKeyDown
  IsShiftKeyDown = function() return true end
  local Z = tip(worn)
  realprint("shift robe ->", table.concat(Z, " / "))
  local zi = num(Z[2])
  local parts, sum, last, sorted = {}, 0, math.huge, true
  for i = 3, #Z do
    local label, val = Z[i]:match("^    (.-) = |cff9d9d9d(.-)|r$")
    if not label then break end
    parts[#parts + 1] = label
    local n = tonumber(val)
    if n then sum = sum + n; if n > last + 1e-9 then sorted = false end; last = n end
  end
  local joined = table.concat(parts, ",")
  expect((Z[2] or ""):find("^  Item = ") and #parts == 4 and joined:find("+22 Healing", 1, true) and joined:find("+10 Intellect", 1, true)
    and joined:find("+8 Spirit", 1, true) and parts[4] == "+7 Stamina" and Z[6]:find("= |cff9d9d9d%-|r$"),
    "Shift: a line for each stat under Item, stamina last with a dash (" .. table.concat(Z, " / ") .. ")")
  expect(sorted and zi and math.abs(sum - zi) < 0.25, string.format("... best first, adding up to Item (%.1f / %.1f)", sum, zi or -1))
  expect((Z[7] or ""):find("^  Enchant %(") and (Z[8] or ""):find("^  Total = ") and #Z == 8, "... then Enchant and Total as without Shift")
  -- +22 healing is 22 healing power: the unit
  local hl
  for i = 3, 6 do if Z[i]:find("+22 Healing", 1, true) then hl = tonumber(Z[i]:match("|cff9d9d9d(.-)|r")) end end
  expect(hl == 22, "... +22 healing is 22.0 healing power (" .. tostring(hl) .. ")")
  -- over what you wear: each stat's change, the stamina it loses with a dash
  local O = tip("|Hitem:3003:0:|h")
  realprint("shift other ->", table.concat(O, " / "))
  local oj = table.concat(O, " / ")
  expect((O[2] or ""):find("^  Over what you wear = ") and oj:find("    +10 Intellect = |cff9d9d9d+", 1, true)
    and oj:find("    -22 Healing = |cff9d9d9d-", 1, true) and oj:find("    -7 Stamina = |cff9d9d9d-|r", 1, true),
    "Shift over what you wear: what each stat's change gives (" .. oj .. ")")
  -- let go: drawn again without them
  local redrawn = 0
  local realRefresh, realIsShown = GameTooltip.RefreshData, GameTooltip.IsShown
  GameTooltip.RefreshData = function() redrawn = redrawn + 1 end
  GameTooltip.IsShown = function() return true end
  ns.RefreshItemTip(GameTooltip)
  expect(redrawn == 0, "item tooltip, Shift unchanged: not drawn again")
  IsShiftKeyDown = function() return false end
  ns.RefreshItemTip(GameTooltip)
  expect(redrawn == 1 and GameTooltip.fpLink == nil, "item tooltip, Shift let go: drawn again")
  GameTooltip.RefreshData, GameTooltip.IsShown = realRefresh, realIsShown
  local Z2 = tip(worn)
  expect(#Z2 == 4 and (Z2[3] or ""):find("^  Enchant"), "... the three lines again (" .. table.concat(Z2, " / ") .. ")")
  IsShiftKeyDown = realShift
  GetInventoryItemLink = realInv
  ns.ClearVerdicts()
end

-- a ring: of the two you wear, it says which one the number is against (the one it
-- does best over)
do
  ITEMS["|Hitem:4001:0:|h"] = { loc = "INVTYPE_FINGER", lines = { "Snake Hoop", "+5 Intellect" } }
  ITEMS["|Hitem:4002:0:|h"] = { loc = "INVTYPE_FINGER", lines = { "Healer's Band", "+8 Intellect",
    "Equip: Increases healing done by spells and effects by up to 40." } }
  ITEMS["|Hitem:4003:0:|h"] = { loc = "INVTYPE_FINGER", lines = { "Circle of Hope", "+6 Intellect",
    "Equip: Increases healing done by spells and effects by up to 9." } }
  local realInv = GetInventoryItemLink
  GetInventoryItemLink = function(u, slot)
    if slot == 11 then return "|cff1eff00|Hitem:4002:0:|h[Healer's Band]|h|r" end
    if slot == 12 then return "|cff1eff00|Hitem:4001:0:|h[Snake Hoop]|h|r" end
    return realInv(u, slot)
  end
  ns.ClearVerdicts()
  GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = "|cff0070dd|Hitem:4003:0:|h[Circle of Hope]|h|r"
  postCalls[0](GameTooltip)
  local t = table.concat(GameTooltip.lines, " / ")
  expect(t:find("%+%d") and t:find("In place of |cff1eff00Snake Hoop|r = |cff40ff40+", 1, true),
    "a ring's tooltip names the ring it replaces (" .. t .. ")")
  -- ...and a line for each ring you wear, the better swap first
  expect(#GameTooltip.lines == 3 and GameTooltip.lines[2]:find("Snake Hoop", 1, true)
    and GameTooltip.lines[3]:find("^  In place of |cff1eff00Healer's Band|r = |cffff5050%-"),
    "a ring: one line for each worn ring, best first (" .. t .. ")")
  -- a ring you wear, in either slot: its worth over an empty slot, not weighed against the other
  for _, worn in ipairs({ "|cff1eff00|Hitem:4002:0:|h[Healer's Band]|h|r", "|cff1eff00|Hitem:4001:0:|h[Snake Hoop]|h|r" }) do
    ns.ClearVerdicts()
    GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = worn
    postCalls[0](GameTooltip)
    t = table.concat(GameTooltip.lines, " / ")
    expect(t:find("Equipped = |cffffffff%d") and not t:find("Equipped = |cffffffff%+") and not t:find("in place of"),
      "a worn ring shows its worth (" .. t .. ")")
  end
  GameTooltip.fakeLink = "|cff0070dd|Hitem:4003:0:|h[Circle of Hope]|h|r"
  -- one empty ring slot: it goes there
  GetInventoryItemLink = function(u, slot)
    if slot == 11 then return "|cff1eff00|Hitem:4002:0:|h[Healer's Band]|h|r" end
    return realInv(u, slot)
  end
  ns.ClearVerdicts()
  GameTooltip.lines = {}; GameTooltip.fpLink = nil
  postCalls[0](GameTooltip)
  t = table.concat(GameTooltip.lines, " / ")
  expect(t:find("In place of an empty slot = ", 1, true), "with a ring slot empty, it goes there (" .. t .. ")")
  expect(#GameTooltip.lines == 3 and GameTooltip.lines[2]:find("empty slot", 1, true) and GameTooltip.lines[3]:find("Healer's Band", 1, true),
    "with a ring slot empty: the empty slot first, then the ring you wear (" .. t .. ")")
  -- two of the same ring worn: one line
  GetInventoryItemLink = function(u, slot)
    if slot == 11 or slot == 12 then return "|cff1eff00|Hitem:4001:0:|h[Snake Hoop]|h|r" end
    return realInv(u, slot)
  end
  ns.ClearVerdicts()
  GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = "|cff0070dd|Hitem:4003:0:|h[Circle of Hope]|h|r"
  postCalls[0](GameTooltip)
  t = table.concat(GameTooltip.lines, " / ")
  local _, inPlace = t:gsub("In place of", "")
  expect(inPlace == 1 and t:find("In place of |cff1eff00Snake Hoop|r = ", 1, true) and #GameTooltip.lines == 2,
    "two of the same ring worn: one line (" .. t .. ")")
  -- a head item: no such line
  GetInventoryItemLink = realInv
  ns.ClearVerdicts()
  GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = "|Hitem:1002:0:|h"
  postCalls[0](GameTooltip)
  local one = table.concat(GameTooltip.lines, " ")
  expect(not one:find("In place of") and one:find("Over what you wear"), "one-slot items say over what you wear, not which item")
  ns.ClearVerdicts()
end

-- set bonuses: Vestments of the Virtuous (3: 8 MP5, 4: 5% a cast for 200 mana, 6: +23 healing)
do
  local CROWN, ROBE, SANDALS = "|Hitem:226947:0:|h", "|Hitem:226945:0:|h", "|Hitem:226952:0:|h"
  ITEMS["|Hitem:226947:0:|h"] = { loc = "INVTYPE_HEAD", lines = { "Virtuous Crown", "+15 Intellect", "+10 Spirit",
    "Equip: Increases healing done by spells and effects by up to 33." } }
  ITEMS["|Hitem:226945:0:|h"] = { loc = "INVTYPE_CHEST", lines = { "Virtuous Robe", "+15 Intellect" } }
  ITEMS["|Hitem:226952:0:|h"] = { loc = "INVTYPE_FEET", lines = { "Virtuous Sandals", "+10 Intellect" } }
  expect(ns.ItemSetID(CROWN) == 1675 and ns.ItemSetID("|Hitem:1001:0:|h") == nil, "an item's set, from the item data")
  -- the bonuses a change of pieces gains or loses; the mana proc as MP5 at the casts a second
  local ch = ns.SetChanges({ [1675] = 3 }, { [1675] = 4 }, 1)
  expect(#ch == 1 and ch[1].gained and ch[1].n == 4 and math.abs(ch[1].diff.mp5 - 50) < 1e-9,
    "4th piece: the 200-mana proc, 5% of 1 cast a second = 50 MP5")
  ch = ns.SetChanges({ [1675] = 6 }, { [1675] = 2 }, 0)
  expect(#ch == 1 and not ch[1].gained and ch[1].n == 6 and ch[1].diff.healing == -23 and ch[1].diff.mp5 == -8,
    "6 to 2 pieces: every bonus lost, named by the biggest")
  expect(#ns.SetChanges({ [1675] = 1 }, { [1675] = 2 }, 1) == 0, "no bonus crossed: no change")

  local realInv = GetInventoryItemLink
  local worn = {}
  GetInventoryItemLink = function(u, slot) if worn[slot] ~= nil then return worn[slot] or nil end return realInv(u, slot) end
  local function tip(link)
    ns.ClearVerdicts()
    GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = link
    postCalls[0](GameTooltip)
    return table.concat(GameTooltip.lines, " / ")
  end
  -- the crown with no other piece on: no set line
  local t = tip(CROWN)
  ns.ClearVerdicts()
  local alone = ns.ItemVerdict(CROWN)
  expect(not t:find("Virtuous %("), "the crown alone: no set line (" .. t .. ")")
  -- two pieces on: the crown makes three (8 MP5)
  worn[5], worn[8] = ROBE, SANDALS
  t = tip(CROWN)
  expect(t:find(string.format("  Completes Vestments of the Virtuous (3) = |cff40ff40+%.1f healing power", 8 * ns.State().values.mp5), 1, true),
    "two pieces on: the crown completes the 3-piece bonus (" .. t .. ")")
  -- five on: the crown makes six (+23 healing)
  worn[10], worn[7], worn[6] = "|Hitem:226950:0:|h", "|Hitem:226946:0:|h", "|Hitem:226948:0:|h"
  t = tip(CROWN)
  realprint("crown, 5 pieces on ->", t)
  ns.ClearVerdicts()
  local six = ns.ItemVerdict(CROWN)
  local s = six and six.sets and six.sets[1]
  expect(s and s.gained and s.n == 6 and s.d > 0 and t:find("  Completes Vestments of the Virtuous %(6%) = |cff40ff40%+"),
    "five pieces on: the crown completes the 6-piece bonus, in green (" .. t .. ")")
  expect(s and math.abs(six.d - alone.d - s.d) < 1e-6 and s.d == 23,
    "the set's line is in the number above it (" .. tostring(six and six.d) .. " = " .. tostring(alone and alone.d) .. " + " .. tostring(s and s.d) .. ")")
  -- six on: a cowl in the crown's place breaks it
  worn[1] = CROWN
  t = tip("|Hitem:1002:0:|h")
  realprint("cowl over crown ->", t)
  expect(t:find("  Breaks Vestments of the Virtuous %(6%) = |cffff5050%-"), "a cowl over the crown breaks the 6-piece bonus, in red (" .. t .. ")")
  -- the set line is part of the breakdown, not a second total: Item, the set, then Total (the
  -- two added up), the verdict and the bag arrow from Total (the maintainer's ask, 2026-12-21)
  do
    local L = GameTooltip.lines
    local function n(line) return tonumber((line or ""):match("= |c%x%x%x%x%x%x%x%x([%+%-][%d%.]+) healing power")) end
    local ni, ns_, nt = n(L[2]), n(L[3]), n(L[4])
    expect((L[2] or ""):find("^  Item = ") and (L[3] or ""):find("^  Breaks Vestments") and (L[4] or ""):find("^  Total = ")
      and #L == 4 and ni and ns_ and nt and math.abs(nt - (ni + ns_)) < 0.11,
      "a set it breaks: Item, the set's line and Total, which adds them up (" .. t .. ")")
    local word = nt >= 1 and "Upgrade" or (nt <= -1 and "Downgrade" or "About equal")
    ns.ClearVerdicts()
    local arrow = ns.ItemUpgrade("|Hitem:1002:0:|h")
    expect(L[1]:find(word) and arrow == (nt >= 1 and 1 or (nt <= -1 and -1 or 0)),
      "... the verdict and the bag arrow from Total (" .. L[1] .. ", arrow " .. tostring(arrow) .. ")")
    -- Shift: the stats under Item, the set's line once, Total last
    local realShift = IsShiftKeyDown
    IsShiftKeyDown = function() return true end
    local ts = tip("|Hitem:1002:0:|h")
    IsShiftKeyDown = realShift
    local _, sets = ts:gsub("Breaks Vestments", "")
    expect(sets == 1 and GameTooltip.lines[#GameTooltip.lines]:find("^  Total = "), "... with Shift: the set's line once, Total last (" .. ts .. ")")
  end
  -- the crown you wear: its worth holds the bonus up
  t = tip(CROWN)
  realprint("crown worn ->", t)
  expect(t:find("  Equipped = ") and t:find("  Part of Vestments of the Virtuous %(6%) = |cffffffff%d"),
    "the crown you wear: Equipped, and the bonus it holds up (" .. t .. ")")
  -- a piece the item data doesn't have: its set from the client (GetItemInfo's 16th value)
  ITEMS["|Hitem:9901:0:|h"] = { loc = "INVTYPE_HAND", lines = { "Odd Virtuous Gloves", "+5 Intellect" } }
  GetItemInfo = function(link) if tostring(link):find("item:9901") then return "Odd", nil, 3, 60, 60, "Armor", "Cloth", 1, "INVTYPE_HAND", 0, 0, 4, 1, 1, 0, 1675 end end
  expect(ns.ItemSetID("|Hitem:9901:0:|h") == 1675, "a piece not in the item data: its set from the client")
  worn = { [5] = ROBE, [8] = SANDALS }
  t = tip("|Hitem:9901:0:|h")
  expect(t:find("Completes Vestments of the Virtuous %(3%)"), "... and it counts (" .. t .. ")")
  GetItemInfo = nil
  GetInventoryItemLink = realInv
  ns.ClearVerdicts()
end

-- a tooltip already on screen gets the lines: shown again so it sizes to them (else the
-- number on the right is cut off, as on Atal'ai Gloves with <Random enchantment>)
do
  ITEMS["|Hitem:9950:0:|h"] = { loc = "INVTYPE_HAND", lines = { "Atal'ai Gloves", "47 Armor",
    "Equip: Increases damage done to Humanoids by magical spells and effects by up to 14.", "<Random enchantment>" } }
  ITEMS["|Hitem:226950:0:|h"] = { loc = "INVTYPE_HAND", lines = { "Virtuous Mitts", "+12 Intellect",
    "Equip: Increases healing done by spells and effects by up to 22." } }
  local realInv = GetInventoryItemLink
  GetInventoryItemLink = function(u, slot) if slot == 10 then return "|Hitem:226950:0:|h" end return realInv(u, slot) end
  local shows, realShow = 0, GameTooltip.Show
  GameTooltip.Show = function(self) shows = shows + 1; return realShow(self) end
  ns.ClearVerdicts()
  GameTooltip.shown = true
  GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = "|Hitem:9950:0:|h"
  postCalls[0](GameTooltip)
  local t = table.concat(GameTooltip.lines, " / ")
  expect(shows == 1 and t:find("Over what you wear = |cffff5050%-"), "a tooltip on screen is shown again after the lines go in (" .. t .. ")")
  postCalls[0](GameTooltip)
  expect(shows == 1, "... once: nothing added, not shown again")
  GameTooltip.shown = false; shows = 0
  GameTooltip.lines = {}; GameTooltip.fpLink = nil
  postCalls[0](GameTooltip)
  expect(shows == 0, "a tooltip not on screen yet: left for the game to show")
  GameTooltip.Show = realShow
  GetInventoryItemLink = realInv
  ns.ClearVerdicts()
end

-- /hm check reports the tooltip comparison
printed = {}
SlashCmdList.HOLYMATH("check")
local chk = table.concat(printed, "\n")
expect(chk:find("ranks known, read from the game"), "/hm check: says the spells' numbers come from the game")
expect(not chk:find("Renew 9:") and not chk:find("Greater Heal 4:"), "/hm check: Renew r9 and GH r4 agree with the game data, so aren't listed")
expect(chk:find("Greater Heal 1: costs 320 %(game data with your talents 315%), from the game"), "/hm check: the game's cost is used (talents taken out)")

-- action bars: a spell's line comes through the tooltip pipeline's Spell post-call, which
-- action-bar spell tooltips go through too; the SetAction hook only adds a macro's
GameTooltip.lines = {}
GameTooltip:SetAction(1)
expect(#GameTooltip.lines == 0, "no separate action-bar hook")

-- settings change recalculates
SlashCmdList.HOLYMATH("set pomhits 4")
expect(HolyMathDB.PRIEST.settings.pomHits == 4, "/hm set pomhits 4 (saved per class)")
SlashCmdList.HOLYMATH("set pomhits 3")

-- an off-hand while a staff is equipped: no verdict (it would be compared to an empty slot)
ITEMS["|Hitem:2001:0:|h"] = { loc = "INVTYPE_2HWEAPON", lines = { "Staff", "+30 Intellect" } }
ITEMS["|Hitem:2002:0:|h"] = { loc = "INVTYPE_HOLDABLE", lines = { "Orb", "+10 Intellect" } }
local realInv = GetInventoryItemLink
GetInventoryItemLink = function(u, slot) if slot == 16 then return "|Hitem:2001:0:|h" end return realInv(u, slot) end
ns.ClearVerdicts()
GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = "|Hitem:2002:0:|h"
postCalls[0](GameTooltip)
expect(#GameTooltip.lines == 0, "off-hand next to an equipped staff: no verdict")
-- a one-hander while a staff is equipped: weighed against the staff, with an empty off hand
ITEMS["|Hitem:2003:0:|h"] = { loc = "INVTYPE_WEAPON", lines = { "Lorespinner", "+6 Intellect", "+5 Spirit",
  "Equip: Increases healing done by up to 124 and damage done by up to 41 for all magical spells and effects.",
  "Equip: Restores 3 mana per 5 sec." } }
ITEMS["|Hitem:2004:0:|h"] = { loc = "INVTYPE_WEAPONMAINHAND", lines = { "Mace", "+2 Intellect" } }
ns.ClearVerdicts()
GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = "|Hitem:2003:0:|h"
postCalls[0](GameTooltip)
local t2h = table.concat(GameTooltip.lines, " / ")
realprint("one-hander over staff ->", t2h)
expect(t2h:find("Holy Math|r: |cff40ff40Upgrade") and t2h:find("Over what you wear = |cff40ff40%+")
  and t2h:find("With nothing in your off hand"), "a one-hander over a staff: an upgrade, with nothing in the off hand (" .. t2h .. ")")
ns.ClearVerdicts()
GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = "|Hitem:2004:0:|h"
postCalls[0](GameTooltip)
t2h = table.concat(GameTooltip.lines, " / ")
expect(t2h:find("Downgrade") and t2h:find("Over what you wear = |cffff5050%-") and t2h:find("With nothing in your off hand"),
  "a weak main hand over a staff: a loss (" .. t2h .. ")")
GetInventoryItemLink = realInv
ns.ClearVerdicts()
GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = "|Hitem:2003:0:|h"
postCalls[0](GameTooltip)
expect(not table.concat(GameTooltip.lines, " / "):find("off hand"), "no staff on: no off-hand note")

-- Insight: its buff up now comes out of what's read; on your weapon it's counted on average
do
  ns.MarkDirty(); local S0 = ns.State()
  local m = ns.model.Multipliers(S0.input)
  local med = ns.model.CastingRegenShare(S0.input.talents)
  local per = ns.model.DATA.regen.perSpirit
  local realStat, realHeal2, realDmg, realRegen, realAuras =
    UnitStat, GetSpellBonusHealing, GetSpellBonusDamage, GetManaRegen, C_UnitAuras.GetAuraDataByIndex
  local sp = S0.gameSt.spirit
  -- the client with the buff up: spirit doubled, and what that spirit gives with it
  UnitStat = function(u, i) if i == 5 then return sp * 2, sp * 2, 0, 0 end return realStat(u, i) end
  GetSpellBonusHealing = function() return realHeal2() + sp * m.healingPerSpirit end
  GetSpellBonusDamage = function(s) return realDmg(s) + sp * m.spellDamagePerSpirit end
  GetManaRegen = function() local b, c = realRegen(); return b + per * sp, c + per * sp * med end
  C_UnitAuras.GetAuraDataByIndex = function(u, i, f)
    if i == 3 then return { name = "Insight", spellId = 1299796 } end
    return realAuras(u, i, f)
  end
  ns.MarkDirty(); local S1 = ns.State()
  local function near(a, b) return math.abs(a - b) < 0.01 end
  expect(near(S1.st.spirit, S0.st.spirit) and near(S1.st.healing, S0.st.healing) and near(S1.st.spelldamage, S0.st.spelldamage)
    and near(S1.st.oocRegen, S0.st.oocRegen) and near(S1.st.combatRegen, S0.st.combatRegen)
    and near(S1.st.healingFromSpirit, S0.st.healingFromSpirit),
    string.format("Insight's buff up: stats as without it (spirit %.1f / %.1f, healing %.1f / %.1f)",
      S1.st.spirit, S0.st.spirit, S1.st.healing, S0.st.healing))
  expect(S1.info.how.insightBuff and not S1.info.how.insight and not S1.input.insightShare,
    "... said in /hm check; no average without Insight on the weapon")
  UnitStat, GetSpellBonusHealing, GetSpellBonusDamage, GetManaRegen, C_UnitAuras.GetAuraDataByIndex =
    realStat, realHeal2, realDmg, realRegen, realAuras
  -- Insight on the weapon (enchant 8216 in the link): up about a fifth of the fight
  ITEMS["|Hitem:2003:0:|h"] = { loc = "INVTYPE_WEAPONMAINHAND", lines = { "Mace", "+10 Intellect" } }
  local realInv = GetInventoryItemLink
  GetInventoryItemLink = function(u, slot) if slot == 16 then return "|Hitem:2003:8216:|h" end return realInv(u, slot) end
  ns.MarkDirty(); local S2 = ns.State()
  local share = S2.input.insightShare or 0
  expect(share > 0.15 and share < 0.25 and near(S2.st.insightSpirit, S0.st.spirit * share)
    and near(S2.st.spirit, S0.st.spirit * (1 + share)) and S2.st.healing > S0.st.healing,
    string.format("Insight on your weapon: +%.0f%% spirit on average (%.1f -> %.1f)", share * 100, S0.st.spirit, S2.st.spirit))
  expect(S2.values.spirit > S0.values.spirit and S2.info.how.insight,
    string.format("... a point of spirit worth more with it (%.3f -> %.3f healing power)", S0.values.spirit, S2.values.spirit))
  expect(S2.gameSt.spirit == S0.gameSt.spirit, "... the game's own numbers kept apart")
  -- a weapon's enchant in the tooltip: Insight worn gives what it would add over none
  local CR = ns.ConsumableRank
  local function enchant(S, cur, e)
    local function value(diff, input) return ns.RaidValues.Worth(ns.RaidValues.Values(ns.model, input or S.input, S.raid), diff) end
    return CR.EnchantChange(ns.model, S, S.casts, cur, e, value)
  end
  local INS, REV
  for _, e in ipairs(ns.ConsumableData.enchants) do if e.proc == "insight" then INS = e elseif e.proc == "revelation" then REV = e end end
  local on, off = enchant(S2, INS, nil), enchant(S0, nil, INS)
  expect(on > 0 and math.abs(on - off) < 0.05 * off, string.format("... worth the same worn (%.1f) as over none (%.1f)", on, off))
  local rev, rev0 = enchant(S2, INS, REV), enchant(S0, nil, REV)
  expect(rev0 > 0 and math.abs(rev - (rev0 - off)) < 0.05 * off,
    string.format("... Revelation in its place: its worth less Insight's (%.1f, %.1f - %.1f)", rev, rev0, off))
  -- Revelation on the weapon: its crit on average, and on the tab worth what it was over none
  GetInventoryItemLink = function(u, slot) if slot == 16 then return "|Hitem:2003:8217:|h" end return realInv(u, slot) end
  ns.MarkDirty(); local S3 = ns.State()
  local rc = S3.st.wornProc and S3.st.wornProc.revelation and S3.st.wornProc.revelation.crit or 0
  expect(rc > 0 and near(S3.st.crit, S0.st.crit + rc / 100) and S3.info.how.revelation and not S3.input.insightShare,
    string.format("Revelation on your weapon: +%.1f%% crit on average", rc))
  local onR = enchant(S3, REV, nil)
  expect(math.abs(onR - rev0) < 0.05 * math.max(1, rev0),
    string.format("... worth the same worn (%.1f) as over none (%.1f)", onR, rev0))
  GetInventoryItemLink = realInv
  ns.MarkDirty(); ns.State()
end

-- what you wear with use and proc effects: counted on average; their buffs up now come out
do
  local HEART, SERENITY, WIND, PLAIN = "|Hitem:249473:0:|h", "|Hitem:272439:0:|h", "|Hitem:11819:0:|h", "|Hitem:3005:0:|h"
  ITEMS[HEART] = { loc = "INVTYPE_TRINKET", lines = { "Dormant Heart of the Mountain" } }
  ITEMS[SERENITY] = { loc = "INVTYPE_TRINKET", lines = { "Serenity Field", "Equip: Increases healing done by spells and effects by up to 21." } }
  ITEMS[WIND] = { loc = "INVTYPE_TRINKET", lines = { "Second Wind" } }
  ITEMS[PLAIN] = { loc = "INVTYPE_TRINKET", lines = { "Big Trinket", "Equip: Increases healing done by spells and effects by up to 120." } }
  local realInv, realHeal2, realStat, realRegen, realAuras =
    GetInventoryItemLink, GetSpellBonusHealing, UnitStat, GetManaRegen, C_UnitAuras.GetAuraDataByIndex
  local worn = {}
  GetInventoryItemLink = function(u, slot) if worn[slot] then return worn[slot] end return realInv(u, slot) end
  local function wear(a, b) worn[13], worn[14] = a, b; ns.ClearVerdicts(); ns.MarkDirty(); return ns.State() end
  local aura
  C_UnitAuras.GetAuraDataByIndex = function(u, i, f)
    if aura and i == 3 and f ~= "HARMFUL" then return { name = "buff", spellId = aura } end
    return realAuras(u, i, f)
  end
  local function near(a, b, tol) return math.abs(a - b) <= (tol or 0.01) end
  local S0 = wear(nil, nil)
  local S1 = wear(HEART, nil)
  local fx = S1.st.wornFx or {}
  expect((fx.healing or 0) > 0.5 and (fx.healing or 0) < 40 and near(S1.st.healing, S0.st.healing + fx.healing) and S1.info.how.worn,
    string.format("Dormant Heart worn: +%.1f healing on average, by the Greater Heals of a raid's priests", fx.healing or -1))
  -- its buff up now: +40 healing in what the game shows, taken out
  aura = 1249119
  GetSpellBonusHealing = function() return realHeal2() + 40 end
  local S2 = wear(HEART, nil)
  expect(near(S2.st.healing, S1.st.healing) and S2.info.how.itemBuffs,
    string.format("... its buff up: the same healing (%.1f / %.1f)", S2.st.healing, S1.st.healing))
  GetSpellBonusHealing = realHeal2
  -- Serenity Field's use up: +72 spirit (with what it gives) taken out
  local m = ns.model.Multipliers(S0.input)
  local med = ns.model.CastingRegenShare(S0.input.talents)
  local per = ns.model.DATA.regen.perSpirit
  aura = nil
  local S3 = wear(SERENITY, nil)
  aura = 1291103
  local sp = 72 * m.spirit
  UnitStat = function(u, i) if i == 5 then local v = realStat(u, i) + sp; return v, v, 0, 0 end return realStat(u, i) end
  GetSpellBonusHealing = function() return realHeal2() + sp * m.healingPerSpirit end
  GetManaRegen = function() local b, c = realRegen(); return b + per * sp, c + per * sp * med end
  local S4 = wear(SERENITY, nil)
  local sf = S3.st.wornFx and S3.st.wornFx.spirit or 0
  expect(sf > 0 and near(S3.st.spirit, S0.st.spirit + sf * m.spirit) and S3.st.healing > S0.st.healing,
    string.format("Serenity Field worn: +%.1f spirit on average in your stats, and its Spiritual Guidance healing", sf))
  expect(near(S4.st.spirit, S3.st.spirit) and near(S4.st.healing, S3.st.healing) and near(S4.st.oocRegen, S3.st.oocRegen)
    and near(S4.st.combatRegen, S3.st.combatRegen),
    string.format("Serenity Field's use up: the same spirit (%.1f / %.1f), healing and regen", S4.st.spirit, S3.st.spirit))
  UnitStat, GetSpellBonusHealing, GetManaRegen = realStat, realHeal2, realRegen
  -- what's shown says so: /hm and the Math tab; a spirit you typed stays yours
  aura = nil
  wear(SERENITY, nil)
  printed = {}
  SlashCmdList.HOLYMATH("show")
  expect(table.concat(printed, " "):find("These include what your items and weapon enchant give on average"),
    "/hm: your stats say they include your items' effects on average")
  ns.db.overrides = { ["stat.healing"] = 900 }
  local S7 = wear(SERENITY, nil)
  expect(S7.st.healing == 900 and S7.st.orig and near(S7.st.orig.healing, S0.st.healing),
    string.format("healing power you typed wins over the average (%.1f; the game's %.1f)", S7.st.healing, S7.st.orig and S7.st.orig.healing or -1))
  ns.db.overrides = {}
  -- Second Wind: mana ticks, which the game's regen doesn't show: nothing to take out
  aura = nil
  local S5 = wear(WIND, nil)
  aura = 15604
  local S6 = wear(WIND, nil)
  expect(not S6.info.how.itemBuffs, "... and /hm check doesn't name it as taken out")
  -- the client's while-casting regen the same as out of combat (seen in game with Second Wind
  -- up, in combat): spirit's regen from the game data's formula, MP5 the rest
  local realRegen3 = GetManaRegen
  GetManaRegen = function() local b = realRegen3(); return b, b end
  local S8 = wear(WIND, nil)
  local formula = 5 * (ns.model.DATA.regen.base + ns.model.DATA.regen.perSpirit * S8.gameSt.spirit)
  local b0 = realRegen3() * 5
  expect(near(S8.gameSt.oocRegen, formula) and near(S8.gameSt.mp5, b0 - formula) and S8.info.how.regen:find("didn't fit"),
    string.format("while-casting regen read as out of combat: spirit %.1f (formula %.1f), MP5 %.1f", S8.gameSt.oocRegen, formula, S8.gameSt.mp5))
  GetManaRegen = realRegen3
  expect(near(S6.st.mp5, S5.st.mp5) and (S5.st.wornFx and S5.st.wornFx.mp5 or 0) > 0,
    string.format("Second Wind: its mana on average (+%.1f MP5), its ticks never taken out (%.1f / %.1f)",
      S5.st.wornFx and S5.st.wornFx.mp5 or -1, S6.st.mp5, S5.st.mp5))
  aura = nil
  -- the tooltips: one trinket in place of the other is the other way round in reverse
  wear(HEART, PLAIN)
  local a = ns.ItemVerdict(SERENITY)
  wear(SERENITY, PLAIN)
  local b = ns.ItemVerdict(HEART)
  local da, db = a and a.d or 0, b and b.d or 0
  expect(a and b and math.abs(da + db) < 0.1 * math.max(math.abs(da), math.abs(db), 1),
    string.format("Serenity Field over Dormant Heart %+.1f, the other way %+.1f", da, db))
  -- the one you wear: what it gives you
  local w = ns.ItemVerdict(SERENITY)
  expect(w and w.worth and w.worth > 0, "... and the one worn shows its worth")
  GetInventoryItemLink, C_UnitAuras.GetAuraDataByIndex = realInv, realAuras
  ns.ClearVerdicts(); ns.MarkDirty(); ns.State()
end

-- Alchemist's Stone: 20% more mana from the potions raid healers drink, in the tooltip only (not in
-- your stats), and said on Shift
do
  local STONE = "|Hitem:13503:0:|h"
  ITEMS[STONE] = { loc = "INVTYPE_TRINKET", lines = { "Alchemist's Stone", "+4 Spirit",
    "Equip: Increases the effects that healing and mana potions have on the wearer by 20%." } }
  local realInv = GetInventoryItemLink
  local worn = {}
  GetInventoryItemLink = function(u, slot) if worn[slot] then return worn[slot] end return realInv(u, slot) end
  local function wear(a, b) worn[13], worn[14] = a, b; ns.ClearVerdicts(); ns.MarkDirty(); return ns.State() end
  local function near(a, b, tol) return math.abs(a - b) <= (tol or 0.01) end
  local S0 = wear(nil, nil)
  local RV = ns.RaidValues
  local mp5 = 0.2 * S0.raid.potionMana / RV.FIGHT * 5
  local want = worthOf(S0, { mp5 = mp5, spirit = 4 })
  local v = ns.ItemVerdict(STONE)
  expect(v and near(v.d, want), string.format("Alchemist's Stone: 4 spirit and %.1f MP5 from raid potions, %.1f healing power (%.1f)", mp5, v and v.d or -1, want))
  local S1 = wear(STONE, nil)
  expect(near(S1.st.mp5, S0.st.mp5) and not S1.st.wornAdded, "... worn: nothing added to your stats for it")
  local w = ns.ItemVerdict(STONE)
  expect(w and w.worth and near(w.worth, want), string.format("... its worth worn: the same (%.1f)", w and w.worth or -1))
  local realShift = IsShiftKeyDown
  IsShiftKeyDown = function() return true end
  wear(nil, nil)
  GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = STONE
  postCalls[0](GameTooltip)
  local text = table.concat(GameTooltip.lines, " / ")
  realprint("stone, shift ->", text)
  expect(text:find("estimate from raid logs", 1, true), "... on Shift: said to be an estimate from raid logs")
  IsShiftKeyDown = realShift
  GetInventoryItemLink = realInv
  ns.ClearVerdicts(); ns.MarkDirty(); ns.State()
end

-- about equal: a total under 1 healing power either way says so, with no arrow, and its lines
-- still have their numbers
do
  ITEMS["|Hitem:3101:0:|h"] = { loc = "INVTYPE_WAIST", lines = { "Sash", "Equip: Increases healing done by spells and effects by up to 20." } }
  ITEMS["|Hitem:3102:0:|h"] = { loc = "INVTYPE_WAIST", lines = { "Cord", "Equip: Restores 5 mana per 5 sec.",
    "Equip: Increases healing done by spells and effects by up to 12." } }   -- 5 x about 1.5 + 12: a little under 20
  ITEMS["|Hitem:3103:0:|h"] = { loc = "INVTYPE_WAIST", lines = { "Belt", "Equip: Increases healing done by spells and effects by up to 21." } }
  local realInv = GetInventoryItemLink
  GetInventoryItemLink = function(u, slot) if slot == 6 then return "|Hitem:3101:0:|h" end return realInv(u, slot) end
  ns.ClearVerdicts(); ns.MarkDirty(); ns.State()
  local function tip(link)
    GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = link
    postCalls[0](GameTooltip)
    return table.concat(GameTooltip.lines, " / ")
  end
  local t = tip("|Hitem:3102:0:|h")
  expect(t:find("About equal", 1, true) and t:find(string.format("= |cff9d9d9d%.1f healing power", 5 * ns.State().values.mp5 + 12 - 20), 1, true) and ns.ItemUpgrade("|Hitem:3102:0:|h") == 0,
    "under 1 healing power: About equal, its number in gray, no arrow (" .. t .. ")")
  t = tip("|Hitem:3103:0:|h")
  expect(t:find("Upgrade", 1, true) and ns.ItemUpgrade("|Hitem:3103:0:|h") == 1, "1 healing power more: an upgrade (" .. t .. ")")
  GetInventoryItemLink = realInv
  ns.ClearVerdicts(); ns.MarkDirty(); ns.State()
end

-- a spellbook API that throws: /hm dump still saves the other sections
local realSB = C_SpellBook.GetNumSpellBookSkillLines
C_SpellBook.GetNumSpellBookSkillLines = function() error("boom") end
SlashCmdList.HOLYMATH("dump")
expect(HolyMathDB.dump.api and HolyMathDB.dump.items, "dump keeps other sections when one API throws")
C_SpellBook.GetNumSpellBookSkillLines = realSB

-- healing power unreadable: no numbers anywhere, and /hm says why
local realHeal = GetSpellBonusHealing
GetSpellBonusHealing = nil
printed = {}
SlashCmdList.HOLYMATH("show")
local said = table.concat(printed, "\n")
expect(said:find("Could not read:.-GetSpellBonusHealing"), "/hm names the failed read")
expect(not said:find("What a stat on gear"), "/hm shows no model numbers when healing power is missing")
ns.ClearVerdicts()
GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = "|Hitem:1002:0:|h"
postCalls[0](GameTooltip)
expect(#GameTooltip.lines == 0, "no item verdict when healing power is missing")
-- the same in combat (the game won't give stats out then): it says so, not "could not read"
local realCombat = InCombatLockdown
InCombatLockdown = function() return true end
printed = {}
SlashCmdList.HOLYMATH("show")
said = table.concat(printed, "\n")
expect(said:find("can't be read in combat") and not said:find("Could not read"), "/hm in combat: stats can't be read until the fight ends")
InCombatLockdown = realCombat
GetSpellBonusHealing = realHeal
expect(ns.counts.itemHook, "item hook counter recorded")

-- Items a priest can't use say so instead of giving a number ------------------
do
  ns.MarkDirty()      -- the previous test left healing power unreadable; it's back now
  local function item(id, def) ITEMS["|Hitem:" .. id .. ":0:|h"] = def; return "|Hitem:" .. id .. ":0:|h" end
  local cases = {
    { item(4001, { loc = "INVTYPE_HAND", class = 4, sub = 4, subType = "Plate", lines = { "Heartflame Gauntlets",
        "Binds when picked up", "Hands", "410 Armor", "+14 Intellect",
        "Equip: Improves your chance to get a critical strike by 1.0%.",
        "Equip: Increases damage done by Holy spells and effects by up to 18.", "Requires Level 58" } }),
      "can't wear Plate", "plate gloves (the screenshot's Heartflame Gauntlets)" },
    { item(4002, { loc = "INVTYPE_CHEST", class = 4, sub = 2, subType = "Leather", lines = { "Tunic", "+10 Intellect" } }),
      "can't wear Leather", "leather chest" },
    { item(4003, { loc = "INVTYPE_WEAPON", class = 2, sub = 7, subType = "One-Handed Swords", lines = { "Sword", "+10 Intellect" } }),
      "can't use One%-Handed Swords", "one-handed sword" },
    { item(4004, { loc = "INVTYPE_SHIELD", class = 4, sub = 6, subType = "Shields", lines = { "Shield", "+10 Intellect" } }),
      "can't use shields", "shield" },
    { item(4005, { loc = "INVTYPE_HEAD", class = 4, sub = 1, lines = { "Mage Hood", "+20 Intellect", "Classes: Mage" } }),
      "for Mage only", "cloth locked to mages" },
  }
  for _, c in ipairs(cases) do
    GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = c[1]
    postCalls[0](GameTooltip)
    local line = GameTooltip.lines[1] or ""
    expect(line:find(c[2]) and not line:find("healing power"), "can't equip: " .. c[3])
  end
  -- usable: a dagger, a priest-locked cloth item, an off-hand
  for _, u in ipairs({
      { item(4006, { loc = "INVTYPE_WEAPON", class = 2, sub = 15, subType = "Daggers", lines = { "Dagger", "+10 Intellect" } }), "dagger" },
      { item(4007, { loc = "INVTYPE_HEAD", class = 4, sub = 1, lines = { "Priest Hood", "+20 Intellect", "Classes: Priest" } }), "cloth locked to priests" },
      { item(4008, { loc = "INVTYPE_HOLDABLE", class = 4, sub = 0, lines = { "Orb", "+10 Intellect" } }), "held in off-hand" } }) do
    ns.ClearVerdicts()
    GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = u[1]
    postCalls[0](GameTooltip)
    expect(table.concat(GameTooltip.lines, " / "):find("healing power"), "usable, gets a number: " .. u[2])
  end
end

-- The options window, with Blizzard's templates ------------------------------
do
  local O = ns.Options
  SlashCmdList.HOLYMATH("")
  expect(O.frame and O.frame:IsShown(), "/hm opens the options window")
  expect(O.frame.title == "Holy Math", "window uses Blizzard's portrait frame with a title")
  for _, k in ipairs({ "raid", "pom", "group" }) do
    expect(not O.controls[k] and not O.controls[k .. "-"], "the Stats tab is only about gear: no " .. k .. " row")
  end
  expect(O.frame.width == 880, "the Stats tab is as wide as the Math tab")
  local function bare(fs) return ((fs.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  expect(bare(O.spec) == "Holy Priest" and bare(O.specNote):find("from raid logs"), "your spec at the top, and where the numbers come from")
  local names, values = {}, {}
  for i, c in ipairs(O.weightCells) do names[i], values[i] = bare(c.name), tonumber(bare(c.value)) end
  local v = ns.State().values
  expect(#names == 6 and names[1] == "Healing power" and values[1] == 1 and names[5] == "1% crit" and names[6] == "1% haste"
    and math.abs(values[5] - v.crit) < 0.006 and math.abs(values[6] - v.haste) < 0.006,
    "what a point is worth: healing power first (the unit), crit and haste per 1% last (" .. table.concat(names, ", ") .. ")")
  expect(values[2] >= values[3] and values[3] >= values[4] and table.concat(names, " "):find("Intellect")
    and table.concat(names, " "):find("Spirit") and names[2] == "MP5", "... MP5, intellect and spirit between them, best first")
  local green, notes = 0, 0
  for _, c in ipairs(O.weightCells) do
    if (c.value.text or ""):find("^|cff40ff40") then green = green + 1 end
    if (c.note.text or "") ~= "" then notes = notes + 1 end
  end
  expect(green == 1 and notes == 6, "... a note on each row, the best of them green")
  for i, c in ipairs(O.weightCells) do realprint("    " .. names[i] .. "  " .. bare(c.value) .. "  " .. bare(c.note)) end
  -- intellect and spirit: simple math that adds up to the number beside it
  for i, c in ipairs(O.weightCells) do
    if names[i] == "Intellect" or names[i] == "Spirit" then
      local a, b = bare(c.note):match("^(%d+%.%d%d) from .+ %+ (%d+%.%d%d) from .+$")
      expect(a and math.abs(a + b - values[i]) < 1e-6, "... " .. names[i] .. " " .. values[i] .. " = " .. bare(c.note))
    end
  end
  expect(not O.raidCells, "one table: the raid logs' own values are on the Math tab")
  expect(bare(O.result):find(string.format("^All in healing power: 1 MP5 on an item is as good as %.2f healing power", v.mp5)), "the line under them names the unit (" .. bare(O.result) .. ")")
  -- no healing per second, playstyle, fight, mana or potions anywhere in the window
  for _, k in ipairs({ "rot", "fight", "active", "tides", "Potions", "insp", "panel:potions" }) do
    expect(not O.controls[k], "nothing left of the fight model on the window: " .. k)
  end
  expect(not (O.hps or O.split or O.potionSummary), "no healing per second, no split, no potions line")
  -- the settings: all on the Options tab (your fight, potions, tooltips, action bars); potions in a panel
  local tabNames = {}
  for _, t in ipairs(O.tabs) do tabNames[#tabNames + 1] = t.text or (t.label and t.label.text) or "?" end
  expect(table.concat(tabNames, ",") == "Stats,Enchants & consumables,Math,Options", "four tabs (" .. table.concat(tabNames, ",") .. ")")
  local function onPane(c, pane)
    local f = c
    while f do if f == pane then return true end; f = f.parent end
    return false
  end
  expect(onPane(O.controls.YourSpells, O.panes.settings), "the Stats tab has a button to your spells")
  expect(onPane(O.controls.tipItems, O.panes.options)
    and onPane(O.controls["bar:hps"], O.panes.options) and onPane(O.controls.minimap, O.panes.options)
    and onPane(O.controls.Defaults, O.panes.options) and not onPane(O.controls.tipItems, O.panes.settings),
    "tooltips, minimap, action bars and Defaults are on the Options tab")
  expect(not O.controls["panel:tooltips"] and not O.controls["panel:actionBars"] and not O.controls.TooltipOptions,
    "no tooltip or action bar panels any more")
  O.ShowTab("options")
  expect(O.panes.options.shown and not O.panes.settings.shown, "Options shows its own page")
  do
    local bars = HolyMathDB.PRIEST.actionBars
    local ok = true
    for _, k in ipairs({ "barShow", "bar:expected", "bar:hpm", "bar:hps", "bar:oom", "bar:best", "bar:downranked" }) do
      if not O.controls[k] then ok = false; realprint("missing " .. k) end
    end
    expect(ok, "Action bars: a switch for showing them, each number and each mark")
    local c = O.controls["bar:hps"]
    c:SetChecked(true); c.scripts.OnClick(c)
    expect(bars.hps == true, "ticking Heal per second shows it")
    c:SetChecked(false); c.scripts.OnClick(c)
    expect(bars.hps == false, "and unticking hides it")
    expect(not ((O.controls["bar:hpm"].Text.text or ""):find("\194\183")), "no middle dots")
  end
  O.ShowTab("math"); O.ShowTab("settings")
  -- the bounces and people reached are set on the Math tab, and can be set back from the lowest value
  for _, p in ipairs({ "pomHits", "pohHits", "novaHits" }) do
    local set = HolyMathDB.PRIEST.settings
    expect(MATH_ROW.type(O, p, "1") and set[p] == 1, p .. ": set to 1 on the Math tab")
    expect(MATH_ROW.type(O, p, "4") and set[p] == 4, "... the row is still there, and sets it to 4")
  end
  expect(MATH_ROW.type(O, "litanyAlternation", "0") and MATH_ROW.type(O, "litanyAlternation", "50")
    and HolyMathDB.PRIEST.settings.litanyAlternation == 0.5, "Litany of Light's share too, from 0%")
  HolyMathDB.PRIEST.settings.pohHits, HolyMathDB.PRIEST.settings.novaHits = 4.77, 2.94
  O.ShowTab("settings"); O.Changed(true)
  expect(ns.State().values.int == v.int and ns.State().values.spirit == v.spirit, "... what gear is worth doesn't move with it")
  expect(not O.controls.ohRENEW, "no overheal sliders on the Stats tab (they are on the Math tab)")
  expect(O.status == nil and O.statusHit == nil, "no warning line in the window: spell numbers are taken from the game")
  -- a patch: Greater Heal 4 heals 20% more in game (a new session); taken by itself
  local realDesc = C_Spell.GetSpellDescription
  C_Spell.GetSpellDescription = function(id)
    if id == 204 then return "A slow casting spell that heals a single target for 3,168 to 3,452." end
    return realDesc(id)
  end
  ns.clientSeen = nil
  O.Changed(true)
  local S = ns.State()
  local gh4
  for _, r in ipairs(S.info.client) do if r.key == "GH" and r.rank == 4 then gh4 = r end end
  expect(gh4 and gh4.baseFrom == "client" and math.abs(gh4.after - 3310) <= 1, "patch: Greater Heal 4 +20% in game is used, no warning")
  -- later in the same session the same jump back is a buff ending... the session's reading stays
  C_Spell.GetSpellDescription = realDesc
  O.Changed(true)
  S = ns.State()
  for _, r in ipairs(S.info.client) do if r.key == "GH" and r.rank == 4 then gh4 = r end end
  expect(gh4.baseFrom == "earlier", "session: a jump later in the session keeps the first reading")
  ns.clientSeen = nil
  O.Changed(true)
  expect(not O.controls.Recalculate and not O.controls.Dump and not O.controls.Check, "only one button left (Defaults)")
  GameTooltip.lines = {}
  O.controls.Defaults.scripts.OnEnter(O.controls.Defaults)
  expect(GameTooltip.lines[1] == "Defaults" and (GameTooltip.lines[2] or ""):find("starting value"), "hovering Defaults explains it")
  O.controls.Defaults.scripts.OnClick(O.controls.Defaults)
  local s = HolyMathDB.PRIEST.settings
  expect(s.pomHits == ns.model.RAID_DEFAULTS.pomHits and s.pohHits == ns.model.RAID_DEFAULTS.pohHits and s.overheal.RENEW == ns.model.RAID_OVERHEAL.RENEW and s.raidStats,
    "Defaults restores the settings")
  s.raidStats = false     -- the tests below: your stats as read
  ns.MarkDirty()
  SlashCmdList.HOLYMATH("")
  expect(not O.frame:IsShown(), "/hm again closes it")
end

-- Enchants & consumables tab ----------------------------------------------------
do
  local O = ns.Options
  local realInv, realAuras, realWeapon = GetInventoryItemLink, C_UnitAuras.GetAuraDataByIndex, GetWeaponEnchantInfo
  local realTwo, realSlots = ns.Game.TwoHanderEquipped, ns.Game.SlotsFor
  local function bare(fs) return ((fs.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
  local on, wearing, oil = {}, {}, nil
  GetInventoryItemLink = function(_, slot) return wearing[slot] and "|Hitem:1001:" .. wearing[slot] .. ":|h" or nil end
  C_UnitAuras.GetAuraDataByIndex = function(_, i) return on[i] and { name = "x", spellId = on[i], points = {} } or nil end
  GetWeaponEnchantInfo = function() if oil then return true, 1000, 0, oil end return false end
  ns.Game.SlotsFor = function(link) if link:find("1001") then return { 17 }, "INVTYPE_HOLDABLE" end return realSlots(link) end
  if not O.frame:IsShown() then SlashCmdList.HOLYMATH("") end
  O.useNote.text = nil
  O.ShowTab("settings"); O.Changed(true)
  expect(O.useNote.text == nil, "Enchants & consumables: nothing worked out while the tab is closed")
  O.ShowTab("use")
  expect(O.panes.use.shown and not O.panes.settings.shown and not O.panes.math.shown, "... shows its own page")
  expect(bare(O.useNote):find("from raid logs"), "... says where it comes from (" .. bare(O.useNote) .. ")")
  local function dump(c)
    for _, cell in ipairs(O.useCells[c]) do
      realprint(string.format("    %-14s %-38s %s", bare(cell.slot), bare(cell.name), bare(cell.you)))
    end
  end
  dump(1); dump(2)
  local full = 0
  for c = 1, 2 do for _, cell in ipairs(O.useCells[c]) do
    if bare(cell.slot) ~= "" and bare(cell.name) ~= "" and cell.icon.texture then full = full + 1 end
  end end
  expect(full == 22, "... all 22 rows filled, each with an icon (" .. full .. ")")
  local function at(c, name) for _, cell in ipairs(O.useCells[c]) do if bare(cell.slot) == name then return cell end end end
  expect(at(1, "Wrist").you.text == "" and not bare(O.useFoot):find("to gain"), "... no items on: nothing to gain")
  -- bracers without an enchant, boots with the best, a flask in the bags, an oil on the weapon
  wearing = { [15] = 903, [3] = 999999, [9] = 0, [8] = at(1, "Feet").hit.row.best.it.id }
  local flask, food = at(2, "Flask").hit.row.best.it, at(2, "Food or tea").hit.row.best.it
  ownedItems[flask.id] = true
  on, oil = { food.aura }, at(2, "Weapon oil").hit.row.best.it.aura
  O.Changed(true)
  local wrist = at(1, "Wrist")
  expect(bare(wrist.you) == string.format("+%.1f", wrist.hit.row.best.d), "... bracers with no enchant: all of it to gain (" .. bare(wrist.you) .. ")")
  expect((at(1, "Feet").you.text or ""):find("ReadyCheck"), "... the best on your boots: a tick")
  expect((at(1, "Back").you.text or ""):find("ReadyCheck") and (at(1, "Shoulders").you.text or ""):find("ReadyCheck"),
    "... any enchant on your cloak and shoulders (nothing there heals): a tick")
  expect(bare(at(2, "Flask").you) == "bags", "... the flask is in your bags")
  expect(at(2, "Food or tea").you.text:find("ReadyCheck") and at(2, "Weapon oil").you.text:find("ReadyCheck"), "... the food and the oil you have on: a tick")
  expect(bare(O.useFoot):find("^%+24 healing power to gain"), "... the line under it adds up what's to gain (" .. bare(O.useFoot):sub(1, 40) .. ")")
  -- secret aura ids (a fight): left out, no error
  issecretvalue = function(v) return v == food.aura end
  O.Changed(true)
  expect(not (at(2, "Food or tea").you.text or ""):find("ReadyCheck"), "... an aura the game hides counts as not seen")
  issecretvalue = nil
  -- every row's hover
  local short, shares = 0, 0
  for c = 1, 2 do for _, cell in ipairs(O.useCells[c]) do
    GameTooltip.lines = {}
    cell.hit.scripts.OnEnter(cell.hit)
    if #GameTooltip.lines < 2 then short = short + 1 end
    if table.concat(GameTooltip.lines, " "):find("top 25") then shares = shares + 1 end
    cell.hit.scripts.OnLeave(cell.hit)
  end end
  expect(short == 0 and shares == 0 and not bare(O.useFoot):find("25"), "... every row has a hover, and no shares from the logs")
  GameTooltip.lines = {}
  wrist.hit.scripts.OnEnter(wrist.hit)
  for _, l in ipairs(GameTooltip.lines) do realprint("    tip: " .. tostring(l)) end
  expect((GameTooltip.lines[2] or ""):find("Healing Power|r = |cffffd100%+24.0 healing power") and (GameTooltip.lines[3] or ""):find("instead")
    and (GameTooltip.lines[4] or ""):find("Superior Spirit"), "... the pick with its worth, then the alternatives")
  -- shift-click: the game's own link, and nothing when the game has none
  local sent
  local realInfo, realMod, realInsert = GetItemInfo, IsModifiedClick, ChatEdit_InsertLink
  IsModifiedClick = function(k) return k == "CHATLINK" end
  ChatEdit_InsertLink = function(l) sent = l; return true end
  GetItemInfo = function(id) return "Flask", "|Hitem:" .. id .. "|h[Flask]|h" end
  local f = at(2, "Flask").hit
  f.scripts.OnClick(f)
  expect(sent == "|Hitem:" .. flask.id .. "|h[Flask]|h", "... shift-click links the item")
  sent = nil
  GetItemInfo = function() return nil end
  f.scripts.OnClick(f)
  expect(sent == nil, "... nothing to link when the game hasn't the item yet")
  GetItemInfo, IsModifiedClick, ChatEdit_InsertLink = realInfo, realMod, realInsert
  -- a two-hander: its own enchants, no off hand
  ns.Game.TwoHanderEquipped = function() return true end
  O.Changed(true)
  local off = O.useCells[1][11]
  local mighty
  for _, e in ipairs(at(1, "Weapon").hit.row.list) do if e.it.name == "Enchant 2H Weapon - Mighty Healing Power" then mighty = e end end
  expect(mighty and mighty.d == 100 and bare(off.name):find("two%-hander") and off.hit.row == nil and not off.icon.shown,
    "... a two-hander: Mighty Healing Power among its enchants, and no off hand")
  ns.Game.TwoHanderEquipped = realTwo
  -- no stats yet
  O.FillUse(nil)
  expect(bare(O.useNote):find("No stats yet") and bare(O.useCells[1][1].name) == "" and O.useFoot.text == "", "... no stats yet: it says so, the rows empty")
  O.ShowTab("consumables")
  expect(O.tab == "use" and bare(O.useCells[1][1].name) ~= "", "... the old Consumables tab's key opens it")
  expect(not next(ns.errors or {}), "... no errors")
  ownedItems[flask.id] = nil
  GetInventoryItemLink, C_UnitAuras.GetAuraDataByIndex, GetWeaponEnchantInfo = realInv, realAuras, realWeapon
  ns.Game.SlotsFor = realSlots
  O.ShowTab("settings"); O.Changed(true)
  O.frame:Hide()
end

-- Tabs: Your spells, Tooltips -------------------------------------------------
do
  local O = ns.Options
  local db = ForeverHealerDB and ForeverHealerDB.PRIEST or HolyMathDB.PRIEST
  SlashCmdList.HOLYMATH("")
  expect(O.frame:IsShown() and O.panes.settings:IsShown(), "window opens on the Stats tab")
  local function click(b) b.scripts.OnClick(b) end
  expect(not O.controls["tab:spells"] and not O.panes.spells, "no Your spells tab: it is the Math tab's first section")
  expect((O.version and O.version.text or ""):find("^Holy Math"), "Stats tab: the version at the bottom (" .. tostring(O.version and O.version.text) .. ")")
  local hadAddOns = C_AddOns
  C_AddOns = { GetAddOnMetadata = function(name, field) return name == "HolyMath" and field == "Version" and "1.2.3" or nil end }
  expect(O.VersionText() == "Holy Math 1.2.3", "version: a release shows its number")
  C_AddOns.GetAddOnMetadata = function() return "@project-version@" end
  expect(O.VersionText() == "Holy Math (development copy)", "version: a copy from the repository says so")
  C_AddOns.GetAddOnMetadata = function() error("no") end
  expect(O.VersionText() == "Holy Math", "version: an API that fails shows just the name")
  C_AddOns = hadAddOns
  click(O.controls["tab:math"])
  expect(O.panes.math:IsShown() and not O.panes.settings:IsShown(), "Math tab shows its own page")
  local function plain(t) return ((t or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("\n", " / ")) end
  local function rowText(row)
    local t = { plain(row.cells[1].text) }
    for _, c in ipairs(row.tcells) do t[#t + 1] = plain(c.text) end
    t[#t + 1] = plain(row.cells[3].text)
    return table.concat(t, " | ")
  end
  -- Your spells: the sheet's first section
  local function lines(kind)
    local t = {}
    for _, row in ipairs(O.mathRows) do if row.shown and row.data and row.data.tbl == kind then t[#t + 1] = row end end
    return t
  end
  local spellLines = lines("spell")
  expect(O.mathRows[1].data.head == "Your spells", "Math tab: Your spells is its first section")
  expect(not O.wiPanel and not O.WhatIfAddLink and not ns.WhatIf, "Math tab: no Try gear line above the sheet (gone in 2.12.0)")
  expect(#lines("cols") == 1 and plain(lines("cols")[1].tcells[2].text) == "Heal", "Your spells: its own column titles")
  expect(#spellLines >= 6 and tonumber(spellLines[1].tcells[2].text), "Your spells: every known spell, with heal per cast")
  local ov = {}
  for _, row in ipairs(spellLines) do ov[#ov + 1] = rowText(row) end
  for _, l in ipairs(ov) do realprint("    spell: " .. l) end
  GameTooltip.lines = {}
  spellLines[1].scripts.OnEnter(spellLines[1])
  expect((GameTooltip.lines[1] or "") ~= "" and spellLines[1].hl.shown, "Your spells: hovering a spell shows its tooltip and highlights it")
  spellLines[1].scripts.OnLeave(spellLines[1])
  -- a spell's overheal: its value cell, a setting for every rank
  local renew
  for _, row in ipairs(spellLines) do if row.data.spell.key == "RENEW" then renew = row end end
  expect(renew and renew.data.edit and renew.data.edit.setting[2] == "RENEW" and renew.valueBtn:IsShown()
    and plain(renew.cells[3].text) == "39%", "Your spells: Renew's overheal (39%: raid logs') is a boxed value on its line")
  GameTooltip.lines = {}
  renew.valueBtn.scripts.OnEnter(renew.valueBtn)
  expect(GameTooltip.lines[1] == "Overheal: Renew", "Your spells: hovering the overheal says what it is")
  -- click a spell: its ranks fold down under it; again: they fold up
  expect(#lines("rank") == 0, "Your spells starts folded up")
  renew.scripts.OnMouseUp(renew)
  local rk = lines("rank")
  local renewTop = tonumber(renew.tcells[1].text)
  expect(O.expanded.RENEW and #rk == renewTop and plain(rk[1].cells[1].text) == "Rank " .. renewTop
    and plain(rk[#rk].cells[1].text) == "Rank 1", "click Renew: all its ranks fold down, highest first")
  for _, row in ipairs(O.mathRows) do if row.data and row.data.spell and row.data.spell.key == "RENEW" and row.data.tbl == "spell" then renew = row end end
  expect(renew.toggle.shown and (renew.toggle.texture or ""):find("Minus"), "Renew's [+] became a [-]")
  expect(rk[1].tcells[2].text == renew.tcells[2].text and rk[1].tcells[3].text == renew.tcells[3].text,
    "the highest rank's line matches the spell's line")
  expect(not rk[1].valueBtn:IsShown(), "a rank line has no overheal of its own (it is the spell's)")
  local best, low, blank = 0, 0, 0
  for _, r in ipairs(rk) do
    local t = plain(r.tcells[6].text)
    if t:find("most efficient") then best = best + 1 end
    if t:find("%d+%% of your healing power") then low = low + 1 end
    if t == "" then blank = blank + 1 end
  end
  expect(best == 1, "exactly one rank marked most efficient")
  expect(low >= 1, "low ranks say how much healing power they get")
  expect(blank == 0, "every rank line says something (full healing power too)")
  for _, r in ipairs(rk) do realprint("    renew: " .. rowText(r)) end
  GameTooltip.lines = {}
  rk[#rk].scripts.OnEnter(rk[#rk])
  expect(rk[#rk].spellID and rk[#rk].spellID ~= renew.spellID, "hovering a rank shows that rank's tooltip")
  -- a rank's line is only looked at: a click does nothing, and it doesn't light up
  local realShow, jumped = O.ShowMath, false
  O.ShowMath = function(...) jumped = true; return realShow(...) end
  rk[1].scripts.OnMouseUp(rk[1])
  O.ShowMath = realShow
  expect(not jumped and O.expanded.RENEW and #lines("rank") == renewTop, "clicking a rank does nothing (no jump down the sheet)")
  rk[1].scripts.OnEnter(rk[1])
  expect(not rk[1].hl.shown and (GameTooltip.lines[1] or "") ~= "", "hovering a rank shows its tooltip, no highlight")
  rk[1].scripts.OnLeave(rk[1])
  -- typing while a spell is clicked: the box closes and the click still works
  renew.valueBtn.scripts.OnClick(renew.valueBtn, "LeftButton")
  expect(O.mathEdit:IsShown(), "the overheal box opens")
  renew.scripts.OnMouseUp(renew)
  expect(not O.mathEdit:IsShown() and not O.expanded.RENEW, "clicking a spell closes the box and folds it up")
  local E_SOURCES = ns.model.MATH_SOURCES
  local mathLines, heads, srcs, worthRow = {}, {}, 0, {}
  for _, row in ipairs(O.mathRows) do
    if row.shown then
      local w = plain(row.wide.text)
      if row.data.head then heads[#heads + 1] = row.data.head end
      if w ~= "" then mathLines[#mathLines + 1] = w
      else
        mathLines[#mathLines + 1] = rowText(row)
        worthRow[plain(row.cells[1].text)] = plain(row.cells[3].text)
        if E_SOURCES[row.src or ""] then srcs = srcs + 1 end
      end
    end
  end
  for _, l in ipairs(mathLines) do realprint("    math: " .. l) end
  local hs = table.concat(heads, " | ")
  expect(hs:find("What a stat is worth: Holy Priest", 1, true) and not hs:find("The fight"), "Math tab: how a stat's worth is worked out, no fight (" .. hs .. ")")
  local vs = ns.State().values
  expect(worthRow.Intellect == string.format("%.2f", vs.int) and worthRow.Spirit == string.format("%.2f", vs.spirit),
    "Math tab's intellect and spirit = the Stats tab's (" .. tostring(worthRow.Intellect) .. ", " .. tostring(worthRow.Spirit) .. ")")
  expect(worthRow["1 healing a second"] == "6.37", "Math tab: what a proc's healing a second is worth (" .. tostring(worthRow["1 healing a second"]) .. ")")
  expect(not table.concat(mathLines, " "):find("Healing per second"), "... and no healing per second of a fight")
  expect(srcs >= 10, "Math lines know where their numbers come from (shown on hover)")
  expect(O.mathTitles[3].text == "Value" and not O.mathTitles[4] and not O.mathRows[5].cells[4],
    "no What if columns: Item, the math, Value")
  expect(O.frame.width == 880, "the Math tab is 880 wide")
  click(O.controls["tab:settings"])
  expect(O.frame.width == 880, "... and so is the Stats tab")
  click(O.controls["tab:math"])
  expect(O.panes.math:IsShown(), "Math tab opens from its tab too")

  -- the sheet: type your own value, see it used everywhere, put it back
  local function cellRow(match)
    for _, row in ipairs(O.mathRows) do
      local e = row.shown and row.data and row.data.edit
      if e and (e.id == match or (e.setting and table.concat(e.setting, ".") == match)) then return row end
    end
  end
  local function press(row, button) row.valueBtn.scripts.OnClick(row.valueBtn, button or "LeftButton") end
  local function mine() local n = 0; for _ in pairs(db.overrides) do n = n + 1 end; return n end
  local function renewHeal() return ns.State().spells and ns.model.SpellRanks("RENEW", ns.State().st, ns.State().t, ns.State().input.settings)[1].raw.expected end
  local healBefore = renewHeal()
  local function tipLine(link)
    ns.ClearVerdicts()
    GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = link
    postCalls[0](GameTooltip)
    return table.concat(GameTooltip.lines, " / ")
  end
  local tipBefore = tipLine("|Hitem:1002:0:|h")
  local cm = cellRow("stat.critMulti")
  expect(cm and cm.valueBtn:IsShown() and cm.box.top.shown, "sheet: 'a crit heals for' is a boxed value")
  press(cm)
  local eb = O.mathEdit
  expect(eb and eb:IsShown() and eb:HasFocus() and eb:GetText() == "1.5", "sheet: clicking it opens a box with 1.5 in it")
  expect(requestedTemplates.InputBoxTemplate, "sheet: the box is the game's own input box")
  O.Refresh(true)
  expect(eb:IsShown() and eb.row == cm and eb:GetText() == "1.5", "sheet: a change in game while typing leaves the box alone")
  eb:SetText("x2"); eb.scripts.OnEnterPressed(eb)
  expect(db.overrides["stat.critMulti"] == 2, "sheet: typing x2 makes crits heal for x2")
  expect(not eb:IsShown(), "sheet: Enter closes the box")
  expect(renewHeal() > healBefore, "sheet: your spells use your value")
  cm = cellRow("stat.critMulti")
  expect(plain(cm.cells[3].text) == "x2" and cm.resetBtn:IsShown(), "sheet: your value, with an arrow to put it back")
  GameTooltip.lines = {}
  cm.resetBtn.scripts.OnEnter(cm.resetBtn)
  expect((GameTooltip.lines[2] or ""):find("x1.5"), "sheet: the arrow says what it puts back")
  expect(O.yourValues:IsShown() and plain(O.yourValues.text.text):find("^1 value typed by you"), "a line at the bottom: 1 value is yours")
  GameTooltip.lines = {}
  cm.valueBtn.scripts.OnEnter(cm.valueBtn)
  local tipText = table.concat(GameTooltip.lines, " / ")
  expect(tipText:find("Before: x1.5") and tipText:find("right%-click"), "sheet: hovering your value says what it was")
  press(cm); eb:SetText("lots"); eb.scripts.OnEnterPressed(eb)
  expect(eb:IsShown() and db.overrides["stat.critMulti"] == 2, "sheet: text it can't read keeps the box open, saves nothing")
  eb.scripts.OnEscapePressed(eb)
  expect(not eb:IsShown() and plain(cellRow("stat.critMulti").cells[3].text) == "x2", "sheet: Esc closes the box, value unchanged")
  local mana = cellRow("stat.manaPool")
  press(cellRow("stat.critMulti")); press(mana)
  expect(plain(cellRow("stat.critMulti").cells[3].text) == "x2" and eb.row == mana, "sheet: opening another cell gives the first its value back")
  eb.scripts.OnEscapePressed(eb)
  press(cellRow("stat.critMulti"), "RightButton")
  expect(db.overrides["stat.critMulti"] == nil and renewHeal() == healBefore, "sheet: right-click puts back the game's value")
  expect(not O.yourValues:IsShown(), "the bottom line goes with it")
  press(cellRow("stat.critMulti")); eb:SetText("1.5"); eb.scripts.OnEnterPressed(eb)
  expect(mine() == 0, "sheet: typing the game's own value is not 'yours'")
  -- overheal is a setting on the sheet now
  local oh = cellRow("overheal.RENEW")
  expect(oh, "sheet: Renew's overheal is on it")
  press(oh); eb:SetText("40%"); eb.scripts.OnEnterPressed(eb)
  expect(db.settings.overheal.RENEW == 0.4 and mine() == 0, "sheet: typing 40% sets Renew's overheal (a setting, not 'yours')")
  press(cellRow("overheal.RENEW")); eb:SetText("300"); eb.scripts.OnEnterPressed(eb)
  expect(eb:IsShown() and db.settings.overheal.RENEW == 0.4, "sheet: 300% overheal is refused")
  eb.scripts.OnEscapePressed(eb)
  expect(not cellRow("overheal.GH").resetBtn:IsShown(), "sheet: no arrow on a setting at its starting value")
  local ohRow = cellRow("overheal.RENEW")
  expect(ohRow.resetBtn:IsShown(), "sheet: an arrow on a changed setting")
  GameTooltip.lines = {}
  ohRow.resetBtn.scripts.OnEnter(ohRow.resetBtn)
  expect((GameTooltip.lines[2] or ""):find("starting value: 39%%"), "sheet: the arrow says the starting value")
  ohRow.resetBtn.scripts.OnClick(ohRow.resetBtn)
  expect(db.settings.overheal.RENEW == 0.39 and not cellRow("overheal.RENEW").resetBtn:IsShown(),
    "sheet: the arrow puts it back, and goes")
  press(cellRow("overheal.RENEW")); eb:SetText("30"); eb.scripts.OnEnterPressed(eb)
  press(cellRow("overheal.RENEW"), "RightButton")
  expect(db.settings.overheal.RENEW == 0.39, "sheet: right-click puts a setting back to its starting value")
  -- your values on a spell rank, then all put back at once
  press(cellRow("talent.twinDisc")); eb:SetText("+20%"); eb.scripts.OnEnterPressed(eb)
  expect(math.abs((db.overrides["talent.twinDisc"] or 0) - 1.2) < 1e-12, "sheet: a talent typed as +20%")
  press(cellRow("talent.litanyRefund")); eb:SetText("20"); eb.scripts.OnEnterPressed(eb)
  expect(mine() == 2 and math.abs(db.overrides["talent.litanyRefund"] - 0.2) < 1e-12, "sheet: Twin Disciplines and Litany 20% typed")
  expect(plain(O.yourValues.text.text):find("^2 values typed by you"), "the bottom line counts 2")
  GameTooltip.lines = {}
  O.controls.ResetValues.scripts.OnEnter(O.controls.ResetValues)
  click(O.controls["tab:settings"])
  expect(O.yourValues:IsShown(), "the bottom line shows on the Stats tab too")
  click(O.controls.ResetValues)
  expect(mine() == 0 and not O.yourValues:IsShown() and renewHeal() == healBefore, "Put all back: the game's values everywhere")
  click(O.controls.YourSpells)
  expect(O.panes.math:IsShown() and O.mathAnchors.spells == 0, "Stats tab's 'Your spells' opens the sheet at Your spells")
  click(O.controls["tab:settings"])
  db.overrides["stat.healing"] = 500
  SlashCmdList.HOLYMATH("reset")
  expect(mine() == 0, "/hm reset puts back every value")
  db.overrides["stat.crit"] = "broken"; db.overrides["stat.healing"] = -5
  O.Changed(true)
  expect(renewHeal() == healBefore and not O.yourValues:IsShown(), "a broken saved value is ignored")
  db.overrides = {}
  O.Changed(true)
  expect(tipLine("|Hitem:1002:0:|h") == tipBefore, "item tooltips as they were")
  click(O.controls["tab:math"])
  -- open every spell: all stay open, the sheet grows (it scrolls)
  local total = 0
  for _, sr in ipairs(ns.State().spells) do total = total + 1 + sr.top end
  -- (clicking refills the sheet, so each spell's line is looked up again)
  local function spellRow(key) for _, row in ipairs(lines("spell")) do if row.data.spell.key == key then return row end end end
  local keys = {}
  for _, row in ipairs(lines("spell")) do keys[#keys + 1] = row.data.spell.key end
  for _, k in ipairs(keys) do if not O.expanded[k] then local row = spellRow(k); row.scripts.OnMouseUp(row) end end
  local open = 0
  for _ in pairs(O.expanded) do open = open + 1 end
  expect(open == #ov and #lines("spell") + #lines("rank") == total, "every spell open at once: " .. total .. " lines")
  for _, k in ipairs(keys) do if O.expanded[k] then local row = spellRow(k); row.scripts.OnMouseUp(row) end end
  expect(next(O.expanded) == nil and #lines("rank") == 0, "click them again: all folded up")
  -- rows reused for other lines lose the table's bits
  local leftover = 0
  for _, row in ipairs(O.mathRows) do
    if row.shown and row.data and not row.data.tbl and (row.click or row.toggle.shown or plain(row.tcells[2].text) ~= "") then leftover = leftover + 1 end
  end
  expect(leftover == 0, "sheet lines below Your spells show none of its columns")
  expect(not (O.castRows or O.notesText or O.controls.useBest), "no 'how to play' instructions left")

  -- item tooltips: one switch on the Options tab, no Tooltips tab
  click(O.controls["tab:settings"])
  expect(not O.controls["tab:tooltips"] and not O.panes.tooltips, "no Tooltips tab")
  expect(O.controls.tipItems and not O.controls.tipItemNumber and not O.controls.tipItemPct, "one switch for item tooltips")
  expect(O.controls.tipSpells, "Stats tab: spell tooltips on or off")
  O.controls.tipSpells:SetChecked(false); click(O.controls.tipSpells)
  expect(db.tooltips.spells == false, "unticking it turns the spell line off")
  O.controls.tipSpells:SetChecked(true); click(O.controls.tipSpells)
  expect(not (O.controls.tipOnlyUp or O.controls.tipShift or O.controls.tipCantEquip or O.controls.tipUseNote),
    "... and no other tooltip options")
  local c
  local function itemTip(link)
    ns.ClearVerdicts()
    GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = link
    postCalls[0](GameTooltip)
    return table.concat(GameTooltip.lines, " / ")
  end
  local better, worse = "|Hitem:1002:0:|h", "|Hitem:3002:0:|h"
  -- the value line ("Over what you wear = ...") on its own
  local function over(t) return t:match("Over what you wear = ([^/]*)") or "" end
  local line = plain(itemTip(better))
  expect(over(line):find("^%+[%d.]+ healing power%s*$") and not line:find("HPS") and not line:find("%%"),
    "item line: the change in healing power, no HPS and no % (" .. line .. ")")
  ns.ClearVerdicts()
  local realInv = GetInventoryItemLink
  GetInventoryItemLink = function(u, slot) if slot == 5 then return "|Hitem:3001:0:|h" end return realInv(u, slot) end
  expect(itemTip(worse):find("%-%d"), "a worse item shows a loss")
  GetInventoryItemLink = realInv
  c = O.controls.tipItems; c:SetChecked(false); click(c)
  expect(itemTip(better) == "", "item tooltips off: no line")
  c:SetChecked(true); click(c)
  -- 2.12.1 could switch off its two numbers: with both off there was no line, and there is none now; ticking brings it back
  db.tooltips.itemNumber, db.tooltips.itemPercent = false, false
  O.Refresh(true)
  expect(itemTip(better) == "" and not c.checked, "both of the old number switches off: still no line, and the box unticked")
  c:SetChecked(true); click(c)
  expect(itemTip(better) ~= "", "... ticked: the line is back")
  db.tooltips.itemNumber = false
  expect(itemTip(better) ~= "", "one of the old switches off: the line stays")
  db.tooltips.items = false; db.tooltips.spells = false
  click(O.controls.Defaults)
  expect(db.tooltips.items and db.tooltips.spells, "Defaults puts the tooltip options back too")
  click(O.controls["tab:settings"])
  SlashCmdList.HOLYMATH("")
end

-- Profiles: named sets of settings, in a dropdown at the top right; the loaded one saves itself
do
  local O, P = ns.Options, ns.Profiles
  local db = HolyMathDB.PRIEST
  local popups = {}
  StaticPopupDialogs = {}
  StaticPopup_Show = function(which, a1, a2, data) popups[#popups + 1] = { which = which, text = a1, data = data } end
  StaticPopup_Hide = function() end
  local function menu()
    local m = { radios = {}, buttons = {}, titles = {} }
    local root = {
      CreateRadio = function(_, text, isSel, setSel, data)
        local r = { text = text, isSel = isSel, setSel = setSel, data = data }
        function r:SetTooltip(fn) self.tip = fn end
        m.radios[#m.radios + 1] = r; return r end,
      CreateButton = function(_, text, fn) m.buttons[#m.buttons + 1] = { text = text, fn = fn } end,
      CreateTitle = function(_, text) m.titles[#m.titles + 1] = text end,
      CreateDivider = function() end,
    }
    O.controls.profile.gen(O.controls.profile, root)
    return m
  end
  local function button(m, start) for _, b in ipairs(m.buttons) do if b.text:find(start, 1, true) == 1 then return b end end end
  local function closed() return O.controls.profile.translate and O.controls.profile.translate() end
  -- answer the last name popup with a name
  local function answer(name) local p = popups[#popups]; p.data.done(name) end

  local function click(b) b.scripts.OnClick(b) end
  click(O.controls.Defaults)
  expect(O.controls.profile and requestedTemplates.WowStyle1DropdownTemplate, "profile dropdown (the game's) in the window")
  local m = menu()
  expect(#m.radios == 0 and m.titles[1] == "No profiles yet" and closed() == "None", "no profiles: says so, field shows None")
  expect(button(m, "New profile") and not button(m, "Rename"), "menu: New profile; nothing to rename yet")

  -- New profile: asks for a name in the game's popup, saves the settings now
  db.settings.pomHits = 1
  button(m, "New profile").fn()
  expect(popups[#popups] and popups[#popups].which == "HOLYMATH_PROFILE_NAME" and StaticPopupDialogs.HOLYMATH_PROFILE_NAME.hasEditBox,
    "New profile asks for a name (popup with a text box)")
  answer("  1 bounce ")
  expect(P.Exists("1 bounce") and db.profiles["1 bounce"].settings.pomHits == 1 and P.Loaded() == "1 bounce", "saved as \"1 bounce\" (trimmed), now loaded")
  expect(closed() == "1 bounce", "field shows the loaded profile")
  db.settings.pomHits = 3; P.Save("3 bounces")
  db.settings.overheal.RENEW = 0.4; db.settings.fightLength = 300; P.Save("long, flash")
  -- the same name again, or empty: asked again, saying why
  local n = #popups
  button(menu(), "New profile").fn(); answer("3 BOUNCES")
  expect(#popups == n + 2 and popups[#popups].text:find("already a profile"), "a taken name asks again, saying why")
  answer("")
  expect(popups[#popups].text:find("1 to"), "an empty name asks again too")
  answer("5 bounces"); P.Delete("5 bounces")

  -- the menu: every profile, sorted
  m = menu()
  local names = {}
  for _, r in ipairs(m.radios) do names[#names + 1] = r.data end
  expect(table.concat(names, "|") == "1 bounce|3 bounces|long, flash", "menu lists the profiles by name (" .. table.concat(names, "|") .. ")")
  expect(m.radios[1].text == "1 bounce", "... just their names (" .. m.radios[1].text .. ")")
  -- hover: what differs from the settings now (loaded: long, flash)
  local fake = { lines = {} }
  function fake:SetText(t) self.lines = { t } end
  function fake:AddLine(t) self.lines[#self.lines + 1] = t end
  m.radios[1].tip(fake)
  local tipText = table.concat(fake.lines, "\n")
  expect(tipText:find("Prayer of Mending bounces: 1 %(now 3%)") and not tipText:find("Fight length") and not tipText:find("Playstyle")
    and tipText:find("Overheal, Renew"), "hover lists the differences:\n" .. tipText)
  P.Load("long, flash")
  m.radios[3].tip(fake)
  expect(table.concat(fake.lines, " "):find("what you change is saved into it"), "the loaded one says it saves itself")

  -- load: the settings swap
  m.radios[1].setSel(m.radios[1].data)
  expect(db.settings.pomHits == 1 and db.settings.fightLength == 120 and db.settings.overheal.RENEW == 0.39,
    "loading a profile sets its settings")
  expect(m.radios[1].isSel("1 bounce"), "the profile is selected")

  -- auto-save: a change goes into the loaded profile by itself, and only into it
  MATH_ROW.type(O, "pohHits", "3")
  expect(db.profiles["1 bounce"].settings.pohHits == 3 and closed() == "1 bounce",
    "a change on the Math tab is saved into the loaded profile")
  expect(db.profiles["3 bounces"].settings.pohHits == 4.77, "... and not into the others")
  db.settings.overheal.GH = 0.5; O.Changed(true)
  expect(db.profiles["1 bounce"].settings.overheal.GH == 0.5, "overheal set on the Math tab is saved into it too")
  expect(not button(menu(), "Save changes"), "nothing to save by hand")
  P.Load("3 bounces")
  expect(db.settings.pohHits == 4.77 and db.settings.overheal.GH == 0.21 and db.profiles["1 bounce"].settings.pomHits == 1,
    "switching profiles: each keeps its own settings")
  P.Load("1 bounce")
  expect(db.settings.pohHits == 3 and db.settings.overheal.GH == 0.5, "... and switching back brings them back")
  -- profiles hold no typed Math-tab values
  db.overrides["stat.healing"] = 1000
  P.Save("1 bounce")
  expect(db.profiles["1 bounce"].overrides == nil and db.profiles["1 bounce"].settings.overrides == nil, "typed values are not saved in a profile")
  P.Load("3 bounces")
  expect(db.overrides["stat.healing"] == 1000, "loading a profile leaves typed values alone")
  db.overrides = {}

  -- rename (asks, refuses a taken name) and delete (asks first)
  P.Load("1 bounce")
  button(menu(), "Rename").fn(); answer("long, Flash")
  expect(popups[#popups].text:find("already a profile") and P.Exists("1 bounce"), "rename to a taken name: asked again")
  answer("one bounce")
  expect(P.Exists("one bounce") and not P.Exists("1 bounce") and P.Loaded() == "one bounce", "renamed, still loaded")
  button(menu(), "Delete").fn()
  local del = popups[#popups]
  expect(del.which == "HOLYMATH_PROFILE_DELETE" and P.Exists("one bounce"), "Delete asks first")
  StaticPopupDialogs.HOLYMATH_PROFILE_DELETE.OnAccept(nil, del.data)
  expect(not P.Exists("one bounce") and P.Loaded() == nil and closed() == "None" and db.settings.pomHits == 1,
    "deleted; your settings stay, nothing loaded")

  -- Defaults leaves the profiles alone
  click(O.controls.Defaults)
  expect(P.Exists("3 bounces") and P.Exists("long, flash"), "Defaults keeps the profiles")

  -- an older profile missing a setting gets its default when loaded
  db.profiles.old = { settings = { pomHits = 2 }, rotation = "nope" }   -- an old profile: its playstyle is ignored
  P.Load("old")
  expect(db.settings.pomHits == 2 and db.settings.fightLength == 120,
    "an old profile is filled in with defaults")
  P.Delete("old")

  -- /hm profile: list, and load by name (any case) for macros
  printed = {}
  SlashCmdList.HOLYMATH("profile")
  expect(table.concat(printed, " "):find("3 bounces", 1, true) and not table.concat(printed, " "):find("HPS"), "/hm profile lists them")
  SlashCmdList.HOLYMATH("profile LONG, FLASH")
  expect(P.Loaded() == "long, flash" and db.settings.fightLength == 300, "/hm profile <name> loads one")
  printed = {}
  SlashCmdList.HOLYMATH("profile nothing")
  expect(table.concat(printed, " "):find("no profile called"), "/hm profile with an unknown name says so")

  -- a window refresh doesn't nudge values typed off the sliders' steps (that would be saved)
  db.settings.fightLength = 125; db.settings.overheal.GH = 0.33; db.settings.pomHits = 4
  P.Save("odd values"); O.Changed(true); O.Refresh(true)
  local odd = db.profiles["odd values"].settings
  expect(odd.fightLength == 125 and odd.overheal.GH == 0.33 and odd.pomHits == 4, "values typed off the slider steps stay as typed")
  -- Defaults with a profile loaded: that profile is reset too (it saves itself)
  click(O.controls.Defaults)
  expect(db.profiles["odd values"].settings.fightLength == 120, "Defaults resets the loaded profile")
  -- "|" can't get into a name (it starts colour codes)
  expect(P.CleanName("|cffff0000red|r") == "cffff0000redr", "\"|\" is taken out of names")
  -- many profiles: a window refresh stays quick
  for i = 1, 20 do db.settings.pomHits = 1 + i % 5; db.settings.fightLength = 60 + i * 30; P.Save("p" .. i) end
  -- like the game's dropdown: a refresh builds the menu again for the closed field's text
  local dd, seen = O.controls.profile, {}
  dd.GenerateMenu = function(self)
    self.gen(self, { CreateRadio = function(_, text) seen[#seen + 1] = text; return {} end,
                     CreateButton = function() end, CreateTitle = function() end, CreateDivider = function() end })
  end
  local function timed(fn) local t0 = os.clock(); for _ = 1, 5 do ns.MarkDirty(); fn() end; return (os.clock() - t0) / 5 * 1000 end
  local refresh = timed(function() O.Refresh(true) end)
  local base = refresh
  expect(#seen > 0 and not table.concat(seen, " "):find("HPS"), "a refresh: only the closed field")
  local open = timed(function() O.Refresh(true); menu() end) - refresh
  realprint(string.format("     20 profiles (desktop Lua): refresh %.0f ms, opening the menu %.0f ms more", base, open))
  local m20 = menu()
  expect(#m20.radios == #P.List() and #m20.radios >= 20 and not m20.radios[1].text:find("HPS"), "opening the menu shows every profile")
  dd.GenerateMenu = noop

  for _, k in ipairs(P.List()) do P.Delete(k) end
  click(O.controls.Defaults)
  StaticPopupDialogs, StaticPopup_Show, StaticPopup_Hide = nil, nil, nil
end

-- A Mender's Potion's buff active when the stats are read: its healing is taken out
-- of healing power, but only after the tooltips (which have it in them) are read
do
  local M = ns.model
  local realAuras, realGetItemSpell, realDesc, realHeal = C_UnitAuras.GetAuraDataByIndex, C_Item.GetItemSpell,
    C_Spell.GetSpellDescription, GetSpellBonusHealing
  local function rk(S, key, rank) for _, r in ipairs(S.info.client) do if r.key == key and r.rank == rank then return r end end end
  ns.db.settings.raidStats = false   -- your stats as read
  ns.clientSeen = nil; ns.MarkDirty()
  local S0 = ns.State(true)
  local before, renewBase, ghBase = S0.st.healing, rk(S0, "RENEW", 9).base, rk(S0, "GH", 4).base
  -- the buff: the game's healing power and its spell tooltips are 88 higher
  local up = {}
  for k, v in pairs(S0.st) do up[k] = v end
  up.healing = before + 88
  local renewUp = M.ModelTooltipHeal("RENEW", 9, up, S0.t, S0.input.settings)
  local ghUp = M.ModelTooltipHeal("GH", 4, up, S0.t, S0.input.settings)
  C_Item.GetItemSpell = function(id) if id == 250949 then return "Healing Brew", 555001 end end
  C_UnitAuras.GetAuraDataByIndex = function(_, i)
    return ({ { name = "Greater Blessing of Kings" }, { name = "Healing Brew", spellId = 555001 } })[i]
  end
  GetSpellBonusHealing = function() return realHeal() + 88 end
  C_Spell.GetSpellDescription = function(id)
    if id == 109 then return string.format("Heals the target of %d damage over 15 sec.", math.floor(renewUp + 0.5)) end
    if id == 204 then
      return string.format("A slow casting spell that heals a single target for %d to %d.", math.floor(ghUp - 118 + 0.5), math.floor(ghUp + 118 + 0.5))
    end
    return realDesc(id)
  end
  ns.clientSeen = nil; ns.MarkDirty()
  local S = ns.State(true)
  expect(math.abs(S.st.healing - before) < 1e-6 and S.info.how.potionBuff and S.info.how.potionBuff:find("Major Mender's Potion"),
    "Major Mender's buff active: its +88 is taken out of the game's healing power")
  expect(math.abs(rk(S, "RENEW", 9).base - renewBase) < 1 and math.abs(rk(S, "GH", 4).base - ghBase) < 1,
    string.format("... after the tooltips are read: base heals unchanged (Renew %.1f/%.1f, GH %.1f/%.1f)",
      rk(S, "RENEW", 9).base, renewBase, rk(S, "GH", 4).base, ghBase))
  printed = {}
  SlashCmdList.HOLYMATH("check")
  expect(table.concat(printed, "\n"):find("Potion: Major Mender's Potion active"), "/hm check says so")
  SlashCmdList.HOLYMATH("dump")
  local found = false
  for _, b in ipairs(HolyMathDB.dump.buffIds or {}) do if b.spellId == 555001 then found = true end end
  expect(found and HolyMathDB.dump.potionSpells.majorMenders.spellId == 555001, "/hm dump keeps buff and potion spell IDs")
  C_UnitAuras.GetAuraDataByIndex, C_Item.GetItemSpell, GetSpellBonusHealing, C_Spell.GetSpellDescription =
    realAuras, realGetItemSpell, realHeal, realDesc
  ns.clientSeen = nil; ns.MarkDirty(); ns.State(true)
end

-- Saved settings from before the potion list (kept in the file: an older version finds them as they were)
do
  local function login(saved)
    HolyMathDB = { PRIEST = saved }
    local ns5 = {}
    for _, f in ipairs(addonFiles()) do
      assert(loadfile(f))("HolyMath", ns5)
    end
    local core5 = frames[#frames]
    core5.scripts.OnEvent(core5, "PLAYER_LOGIN")
    return HolyMathDB.PRIEST
  end
  local keep, keepSlash = HolyMathDB, SlashCmdList.HOLYMATH
  local a = login({ settings = { majorManaPotions = true, fightLength = 120 } })
  expect(#a.settings.potions == 1 and a.settings.potions[1].key == "majorMana" and a.settings.majorManaPotions == nil,
    "saved 'mana potion on cooldown' on: Major Mana Potions")
  local b = login({ settings = { majorManaPotions = false, fightLength = 120 },
                    profiles = { old = { settings = { majorManaPotions = true, pomHits = 2 }, rotation = "renew" } } })
  expect(#b.settings.potions == 0, "saved off: no potions, and it stays empty (not refilled from the default)")
  expect(#b.profiles.old.settings.potions == 1 and b.profiles.old.settings.majorManaPotions == nil, "an old profile's switch moves over too")
  local c = login({ settings = { potions = {}, fightLength = 120 } })
  expect(#c.settings.potions == 0, "an emptied list stays empty at the next login")
  HolyMathDB, SlashCmdList.HOLYMATH = keep, keepSlash
end

-- No Playstyles tab, no playstyle commands
do
  local O = ns.Options
  if not O.frame:IsShown() then SlashCmdList.HOLYMATH("") end
  expect(not O.controls["tab:playstyles"] and not O.panes.playstyles and not ns.Playstyles, "no Playstyles tab")
  printed = {}
  SlashCmdList.HOLYMATH("playstyle")
  expect(not table.concat(printed, " "):find("Renew filler"), "no /hm playstyle")
  O.frame:Hide()
end

-- People reached by group heals: on the Math tab and /hm set group
do
  local O, db = ns.Options, HolyMathDB.PRIEST
  expect(MATH_ROW.find(O, "pohHits") and MATH_ROW.find(O, "novaHits") and db.settings.groupHits == nil and db.settings.pohHits == 4.77
    and db.settings.novaHits == 2.94, "people reached by group heals: raid logs' to start, a number per spell")
  -- Prayer of Healing heals fewer people
  local function poh()
    local S = ns.State()
    return ns.model.SpellRanks("POH", S.st, S.t, S.input.settings)[1].raw.hpm
  end
  ns.MarkDirty()
  local h5 = poh()
  SlashCmdList.HOLYMATH("set group 2")
  local h2 = poh()
  expect(db.settings.pohHits == 2 and db.settings.novaHits == 2 and h2 < h5, string.format("/hm set group 2: Prayer of Healing heals less per mana (%.2f -> %.2f)", h5, h2))
  SlashCmdList.HOLYMATH("set group 9")
  expect(db.settings.pohHits == 2, "... and only takes 1 to 5")
  MATH_ROW.type(O, "pohHits", "4")
  expect(db.settings.pohHits == 4 and db.settings.novaHits == 2, "the Math tab sets it")
  db.settings.pohHits, db.settings.novaHits = 4.77, 2.94; ns.MarkDirty()
end

-- Stats hidden out of combat (secret values, as in Alterac Valley): the last good read is kept
do
  local secret = setmetatable({}, { __eq = function() error("compared a secret") end,
                                    __add = function() error("added a secret") end })
  local realSecret, realHeal, realStat = issecretvalue, GetSpellBonusHealing, UnitStat
  ns.MarkDirty()
  local good = ns.State()
  expect(good and not good.st.invalid and good.values, "a good read first")
  issecretvalue = function(v) return v ~= nil and rawequal(v, secret) end
  GetSpellBonusHealing = function() return secret end
  UnitStat = function(u, i) return secret, secret end
  ns.MarkDirty()
  local S = ns.State()
  expect(S == good and S.held, "hidden stats: the last good read is kept")
  printed = {}
  SlashCmdList.HOLYMATH("show")
  local said = table.concat(printed, "\n")
  expect(said:find("hides your stats here") and said:find("What a stat on gear") and not said:find("Could not read"),
    "/hm show: numbers from the last read, and why")
  -- no good read yet (logged in there): says why, not "could not read", and reads again
  local held = S
  S.st.invalid = true      -- as if that read was never good
  ns.MarkDirty()
  S = ns.State()
  expect(S ~= held and S.st.invalid and S.info.how.secret, "no good read: the hidden one is shown as hidden")
  expect(S.info.how.why and S.info.how.why.GetSpellBonusHealing == "secret", "the dump says why: secret")
  local O = ns.Options
  SlashCmdList.HOLYMATH("")
  expect(O.specNote:GetText():find("hides your stats here"), "the window says the game hides them, not \"could not read\"")
  O.frame:Hide()
  issecretvalue, GetSpellBonusHealing, UnitStat = realSecret, realHeal, realStat
  ns.MarkDirty()
  S = ns.State()
  expect(not S.st.invalid and not S.held, "shown again: a fresh read")
end

-- The window closes in combat: close button, /hm and Esc
do
  local O = ns.Options
  local realCombat = InCombatLockdown
  InCombatLockdown = function() return true end
  SlashCmdList.HOLYMATH("")
  expect(O.frame:IsShown(), "opens in combat")
  O.frame.CloseButton.scripts.OnClick(O.frame.CloseButton)
  expect(not O.frame:IsShown(), "close button closes it in combat")
  SlashCmdList.HOLYMATH(""); SlashCmdList.HOLYMATH("")
  expect(not O.frame:IsShown(), "/hm closes it in combat")
  local inSpecial = false
  for _, n in ipairs(UISpecialFrames) do if n == "HolyMathOptions" then inSpecial = true end end
  expect(inSpecial, "Esc closes it (listed in UISpecialFrames)")
  printed = {}
  SlashCmdList.HOLYMATH("dump")
  expect(table.concat(printed, " "):find("you're in combat"), "/hm dump warns when in combat")
  expect(HolyMathDB.dump.inCombat == true, "dump records that it was taken in combat")
  InCombatLockdown = realCombat
end

-- The options window on a client WITHOUT those templates: plain fallbacks
do
  for _, t in ipairs({ "PortraitFrameTemplate", "MinimalSliderWithSteppersTemplate", "UICheckButtonTemplate",
                       "WowStyle1DropdownTemplate", "UIPanelButtonTemplate", "UIPanelCloseButton" }) do missingTemplates[t] = true end
  local ns3 = {}
  for _, f in ipairs(addonFiles()) do
    assert(loadfile(f))("HolyMath", ns3)
  end
  local core3 = frames[#frames]
  core3.scripts.OnEvent(core3, "PLAYER_LOGIN")
  local O = ns3.Options
  SlashCmdList.HOLYMATH("")
  expect(O.frame and O.frame:IsShown(), "fallback window opens")
  local cb = O.controls.tipSpells
  cb.scripts.OnClick(cb)
  expect(HolyMathDB.PRIEST.tooltips.spells == false, "fallback toggle turns the spell lines off")
  expect(O.spec.text == "Holy Priest", "fallback window shows what a stat is worth")
  O.ShowTab("settings")
  O.controls.Defaults.scripts.OnClick(O.controls.Defaults)
  missingTemplates = {}
end

-- default fight length 120 s; a saved 300 s (the old default) moves to 120 once
do
  local function login(db)
    HolyMathDB = { PRIEST = db }
    local ns4 = {}
    for _, f in ipairs(addonFiles()) do
      assert(loadfile(f))("HolyMath", ns4)
    end
    local core4 = frames[#frames]
    core4.scripts.OnEvent(core4, "PLAYER_LOGIN")
    return HolyMathDB.PRIEST
  end
  local saved = HolyMathDB
  expect(login(nil).settings.fightLength == 120, "new setup: 120 s fight")
  expect(login({ settings = { fightLength = 300 } }).settings.fightLength == 120, "saved 300 s (old default) becomes 120 s")
  local again = login({ settings = { fightLength = 300 }, fight120 = true })
  expect(again.settings.fightLength == 300, "after that, a chosen 300 s is kept")
  expect(login({ settings = { fightLength = 180 } }).settings.fightLength == 180, "other saved lengths are kept")
  HolyMathDB = saved
end

-- (Defaults above brought back raid stats)
ns.db.settings.raidStats = false
ns.db.settings.overheal = ns.model.copy(ns.model.DEFAULTS.settings.overheal)
ns.MarkDirty()

-- Settings saved by 2.12.1 and before (a playstyle, potions, a fight, switches that are gone): no
-- errors anywhere, and the same worth as with a new file
do
  local keep, keepSlash = HolyMathDB, SlashCmdList.HOLYMATH
  local function login(saved)
    HolyMathDB = { PRIEST = saved }
    local nsO = {}
    for _, f in ipairs(addonFiles()) do assert(loadfile(f))("HolyMath", nsO) end
    local coreO = frames[#frames]
    coreO.scripts.OnEvent(coreO, "PLAYER_LOGIN")
    local O = nsO.Options
    SlashCmdList.HOLYMATH("")
    for _, tab in ipairs({ "use", "math", "options", "settings" }) do O.ShowTab(tab) end
    printed = {}
    for _, c in ipairs({ "show", "check", "dump", "bags", "profile" }) do SlashCmdList.HOLYMATH(c) end
    GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = "|Hitem:1002:0:|h"
    postCalls[0](GameTooltip)
    local tip = table.concat(GameTooltip.lines, " / ")
    O.frame:Hide()
    local errs = {}
    for k, e in pairs(nsO.errors or {}) do errs[#errs + 1] = k .. ": " .. tostring(e.last) end
    return table.concat(errs, "; "), tip
  end
  local e0, tip0 = login(nil)
  local e1, tip1 = login({ rotation = "ghFill", fight120 = true, playstyles = { my1 = { name = "Mine", steps = {} } },
    settings = { fightLength = 300, activeShare = 0.4, statMix = true, raidSize = 40, includeInspiration = false, manaTides = 3,
      innervate = true, potions = { { key = "majorMenders", n = 1 }, { key = "demonicRune", n = 2 } }, penanceUse = 0.75, adaptive = false },
    tooltips = { items = true, itemNumber = false, itemPercent = true, spells = true, styles = { ghFill = true } },
    profile = "old", profiles = { old = { rotation = "renew", settings = { potions = {}, fightLength = 60 } } } })
  expect(e0 == "" and e1 == "", "settings saved by an older version: no errors (" .. e0 .. e1 .. ")")
  expect(tip0 == tip1 and tip1:find("healing power"), "... and an item is worth the same as with none saved (" .. tip1 .. ")")
  local _, tipOff = login({ tooltips = { items = true, itemNumber = false, itemPercent = false } })
  expect(tipOff == "", "... lines switched off stay off")
  HolyMathDB, SlashCmdList.HOLYMATH = keep, keepSlash
end

-- The bag tooltips' item key: a worn item's random suffix is matched with it
do
  -- (in the game only a set's items and those with an effect are kept, none of them with a random
  -- suffix now: one is put there)
  local GD = ns.GearData
  local sfxItem, sid = { id = 999001, key = "999001:77", set = 0 }, "77"
  GD.byKey[sfxItem.key] = sfxItem
  expect(ns.LinkKey("|cff1eff00|Hitem:" .. sfxItem.id .. string.rep(":", 12) .. "1:" .. sid .. "|h[x]|h|r") == sfxItem.key
    and ns.LinkKey("|Hitem:" .. sfxItem.id .. string.rep(":", 12) .. "1:999999|h[x]|h") == tostring(sfxItem.id),
    "an item link's key carries its random suffix (" .. sfxItem.key .. ")")
  GD.byKey[sfxItem.key] = nil
end

-- The minimap button: click opens the window, right-click the Options tab; a setting hides it
do
  local O = ns.Options
  local b = ns.Minimap and ns.Minimap.button
  expect(b and b.shown and b.icon.texture:find("Note_05"), "a minimap button at login, with Holy Math's icon")
  if O.frame and O.frame:IsShown() then O.frame:Hide() end
  b.scripts.OnClick(b, "LeftButton")
  expect(O.frame:IsShown(), "click: the window opens")
  b.scripts.OnClick(b, "LeftButton")
  expect(not O.frame:IsShown(), "click again: it closes")
  b.scripts.OnClick(b, "RightButton")
  expect(O.frame:IsShown() and O.tab == "options", "right-click: the window at the Options tab")
  O.ShowTab("settings")
  local c = O.controls.minimap
  expect(c and c.checked == true, "Options tab: Show the minimap button, on")
  c:SetChecked(false); c.scripts.OnClick(c)
  expect(not b.shown and HolyMathDB.minimap.hide == true, "unticked: the button hides, and stays hidden (saved)")
  c:SetChecked(true); c.scripts.OnClick(c)
  expect(b.shown and not HolyMathDB.minimap.hide, "ticked again: it's back")
  b.scripts.OnEnter(b)
  expect(table.concat(GameTooltip.lines, " "):find("Right%-click"), "hover: what clicking does")
  O.frame:Hide()
end

gearStays(ns, "priest", { "pomHits", "pohHits", "novaHits", "overheal.RENEW", "overheal.PWS", "litanyAlternation",
  "tipItems", "tipSpells", "tipBagArrows", "minimap", "barShow", "bar:hpm" })

-- a Holy Paladin: the paladin model, its own fight settings, and every tab without errors
do
  UnitClass = function() return "Paladin", "PALADIN" end
  for i = #talentList, 1, -1 do talentList[i] = nil end
  for name, r in pairs({ ["Divine Intellect"] = 5, ["Healing Light"] = 3, ["Reverence"] = 2, ["Illumination"] = 5,
                         ["Divine Favor"] = 1, ["Infusion of Light"] = 2, ["Holy Shock"] = 1, ["Oath of Light"] = 1,
                         ["Holy Power"] = 5, ["Light's Vigil"] = 1, ["Boundless Light"] = 2 }) do
    talentList[#talentList + 1] = { name = name, rank = r }
  end
  for i = #spellIds, 1, -1 do spellIds[i] = nil end
  for k in pairs(idInfo) do idInfo[k] = nil end
  for si, b in ipairs({ { "Flash of Light", 6 }, { "Holy Light", 9 }, { "Holy Shock", 4 }, { "Light's Vigil", 3 } }) do
    for r = 1, b[2] do local id = si * 100 + r; spellIds[#spellIds + 1] = id; idInfo[id] = { b[1], "Rank " .. r } end
  end
  local keep = HolyMathDB
  HolyMathDB = {}
  local nsP = {}
  for _, f in ipairs(addonFiles()) do assert(loadfile(f))("HolyMath", nsP) end
  local coreP = frames[#frames]
  coreP.scripts.OnEvent(coreP, "PLAYER_LOGIN")
  expect(nsP.enabled and nsP.model == nsP.Models.PALADIN, "paladin: Holy Math turns on, with the paladin model")
  local S = nsP.State(true)
  local v = S and S.values
  expect(v and S.raid == nsP.RaidValues.TABLE.PALADIN and v.mp5 == nsP.RaidValues.TABLE.PALADIN.mp5 and v.int > 1 and v.spirit > 0 and v.crit > 18,
    string.format("paladin: the Holy Paladin table (intellect %.2f, spirit %.2f, MP5 %.2f, 1%% crit %.1f)", v.int, v.spirit, v.mp5, v.crit))
  expect(S.t.oath and S.t.vigil and S.t.shock and S.t.favor, "paladin: talents read (Oath of Light, Light's Vigil, Holy Shock, Divine Favor)")
  -- every item a paladin can wear with a set or an effect, and no others (the data whole: as the tools load it)
  local realClass = UnitClass
  UnitClass = nil
  local whole = dofile("Models/GearData.lua")
  UnitClass = realClass
  local want, plate, kept = 0, false, true
  for _, it in ipairs(whole.items) do
    if it.cls >= 2 and (it.set ~= 0 or it.fx) then
      want = want + 1
      local k = nsP.GearData.byKey[it.key]
      if not k or k.set ~= it.set or (k.fx == nil) ~= (it.fx == nil) then kept = false end
      if it.cls == 2 then plate = true end
    end
  end
  expect(#whole.items > 4000 and want > 100 and kept and #nsP.GearData.items == want,
    string.format("paladin: the gear data keeps a paladin's set items and items with effects (%d of %d)", want, #whole.items))
  expect(plate, "... plate and shields among them")
  SlashCmdList.HOLYMATH("")
  local O = nsP.Options
  expect(O.frame:IsShown() and not O.controls.oath and not O.controls.vigil and not O.controls.pom
    and O.spec.text == "Holy Paladin", "paladin: the Stats tab, only about gear")
  local db = HolyMathDB.PALADIN
  -- the Oath's share and the Vigil's reach: on the Math tab, and still there at 0% and 1 person
  expect(MATH_ROW.type(O, "oathShare", "0") and db.settings.oathShare == 0 and MATH_ROW.type(O, "oathShare", "70")
    and math.abs(db.settings.oathShare - 0.7) < 1e-9, "paladin: the Oath's share is set on the Math tab, from 0% too")
  expect(MATH_ROW.type(O, "vigilHits", "1") and db.settings.vigilHits == 1 and MATH_ROW.type(O, "vigilHits", "3")
    and db.settings.vigilHits == 3, "paladin: Light's Vigil's reach too, from 1 person")
  SlashCmdList.HOLYMATH("set oath 50")
  expect(math.abs(db.settings.oathShare - 0.5) < 1e-9, "paladin: /hm set oath 50")
  SlashCmdList.HOLYMATH("set vigil 5")
  expect(db.settings.vigilHits == 5, "paladin: /hm set vigil 5")
  O.ShowTab("math")
  local heads = {}
  for _, row in ipairs(O.mathRows or {}) do if row.data and row.data.head then heads[#heads + 1] = row.data.head end end
  local hs = table.concat(heads, " | ")
  expect(hs:find("Your spells") and hs:find("What a stat is worth: Holy Paladin") and not hs:find("The fight"), "paladin: the Math tab works it out (" .. hs:sub(1, 120) .. ")")
  O.ShowTab("options")
  expect(O.panes.options.shown and O.controls.tipItems, "paladin: the Options tab")
  O.ShowTab("use")
  expect(O.useNote.text:find("^Holy Paladin") and O.useCells[1][5].name.text == "Major Intellect" and O.useCells[2][1].name.text == "Flask of Distilled Wisdom",
    "paladin: the Enchants & consumables tab")
  O.ShowTab("settings")
  printed = {}
  SlashCmdList.HOLYMATH("show")
  SlashCmdList.HOLYMATH("check")
  SlashCmdList.HOLYMATH("dump")
  local out = table.concat(printed, "\n")
  expect(out:find("What a stat on gear is worth") and out:find("where the numbers come from") and out:find("saved"),
    "paladin: /hm show, check and dump")
  -- tooltips: an item, and a spell (Flash of Light rank 6)
  GameTooltip.lines = {}
  GameTooltip.fakeLink = "|Hitem:1002:0:|h"
  postCalls[0](GameTooltip)
  expect(table.concat(GameTooltip.lines, " "):find("healing power"), "paladin: an item tooltip says what it's worth")
  GameTooltip.lines = {}
  GameTooltip.hmSpell = nil
  postCalls[1](GameTooltip, { id = 106 })
  expect(table.concat(GameTooltip.lines, " "):find("Heal per mana"), "paladin: a spell tooltip")
  IsShiftKeyDown = function() return true end
  GameTooltip.lines = {}
  GameTooltip.hmSpell = nil
  postCalls[1](GameTooltip, { id = 106 })
  realprint("paladin spell tooltip (Shift) ->\n    " .. table.concat(GameTooltip.lines, "\n    "))
  expect(table.concat(GameTooltip.lines, " "):find("Heal / Mana = Per mana", 1, true), "paladin: Shift shows every rank")
  IsShiftKeyDown = nil
  local errs = {}
  for k in pairs(nsP.errors or {}) do errs[#errs + 1] = k end
  for _, k in ipairs(errs) do realprint("  error " .. k .. ": " .. tostring(nsP.errors[k].last)) end
  expect(#errs == 0, "paladin: no errors (" .. table.concat(errs, ", ") .. ")")
  gearStays(nsP, "paladin", { "oathShare", "vigilHits", "overheal.FLASH", "tipItems", "tipBagArrows", "barShow" })
  O.frame:Hide()
  HolyMathDB = keep
end

-- a level 42 paladin (a friend's, the first one checked in game): a 33-point Holy build,
-- and one with no Holy talents; every tab and /hm dump without errors
for _, build in ipairs({
  { name = "Holy", talents = { ["Spiritual Focus"] = 5, ["Divine Strength"] = 2, ["Healing Light"] = 3, ["Reverence"] = 2,
      ["Divine Favor"] = 1, ["Illumination"] = 5, ["Infusion of Light"] = 2, ["Oath of Light"] = 1, ["Holy Shock"] = 1,
      ["Boundless Light"] = 2, ["Holy Power"] = 5, ["Light's Vigil"] = 1, ["Divine Intellect"] = 3 },
    spells = { { "Flash of Light", 4 }, { "Holy Light", 6 }, { "Holy Shock", 2 }, { "Light's Vigil", 1 } } },
  { name = "no Holy", talents = { ["Divine Intellect"] = 5 },
    spells = { { "Flash of Light", 4 }, { "Holy Light", 6 } } },
}) do
  local realLevel = UnitLevel
  UnitLevel = function() return 42 end
  UnitClass = function() return "Paladin", "PALADIN" end
  for i = #talentList, 1, -1 do talentList[i] = nil end
  for name, r in pairs(build.talents) do talentList[#talentList + 1] = { name = name, rank = r } end
  for i = #spellIds, 1, -1 do spellIds[i] = nil end
  for k in pairs(idInfo) do idInfo[k] = nil end
  for si, b in ipairs(build.spells) do
    for r = 1, b[2] do local id = si * 100 + r; spellIds[#spellIds + 1] = id; idInfo[id] = { b[1], "Rank " .. r } end
  end
  local keep = HolyMathDB
  HolyMathDB = {}
  local nsP = {}
  for _, f in ipairs(addonFiles()) do assert(loadfile(f))("HolyMath", nsP) end
  local coreP = frames[#frames]
  coreP.scripts.OnEvent(coreP, "PLAYER_LOGIN")
  local S = nsP.State(true)
  local tag = "paladin 42 (" .. build.name .. ")"
  expect(S and S.values and S.raid.name == "Holy Paladin" and S.values.int > 0, tag .. ": what a stat is worth")
  expect((S.t.vigil and true or false) == (build.talents["Light's Vigil"] ~= nil), tag .. ": Light's Vigil only with the talent")
  SlashCmdList.HOLYMATH("")
  local O = nsP.Options
  O.ShowTab("math")
  expect(O.mathRows and #O.mathRows > 10, tag .. ": the Math tab")
  O.ShowTab("use")
  local above = 0
  for _, row in ipairs(O.usePicks.consumables) do for _, e in ipairs(row.list) do if (e.it.lvl or 1) > 42 then above = above + 1 end end end
  expect(O.useCells[1][9].hit.row.best and above == 0, tag .. ": the Enchants & consumables tab, nothing above your level")
  O.ShowTab("options")
  expect(O.panes.options.shown, tag .. ": the Options tab")
  O.ShowTab("settings")
  printed = {}
  SlashCmdList.HOLYMATH("show"); SlashCmdList.HOLYMATH("check"); SlashCmdList.HOLYMATH("dump")
  expect(HolyMathDB.dump and HolyMathDB.dump.level == 42 and next(HolyMathDB.dump.sectionErrors) == nil,
    tag .. ": /hm dump, every section")
  local errs = {}
  for k in pairs(nsP.errors or {}) do errs[#errs + 1] = k .. ": " .. tostring(nsP.errors[k].last) end
  expect(#errs == 0, tag .. ": no errors (" .. table.concat(errs, ", ") .. ")")
  O.frame:Hide()
  HolyMathDB = keep
  UnitLevel = realLevel
end

-- a class with no model yet (warrior): loads without errors and stays quiet
do
  UnitClass = function() return "Warrior", "WARRIOR" end
  local ns2 = {}
  for _, f in ipairs(addonFiles()) do assert(loadfile(f))("HolyMath", ns2) end
  local core2 = frames[#frames]
  core2.scripts.OnEvent(core2, "PLAYER_LOGIN")
  expect(not ns2.enabled, "warrior: addon stays off")
  expect(ns2.GearData == nil or ns2.GearData.items == nil, "warrior: the gear data isn't unpacked")
  printed = {}
  SlashCmdList.HOLYMATH("")
  expect(table.concat(printed, " "):find("made for priests"), "warrior: /hm says it is made for priests")
end

realprint(fails == 0 and "\nsmoke test passed" or ("\n" .. fails .. " smoke failures"))
os.exit(fails == 0 and 0 or 1)
