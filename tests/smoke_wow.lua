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
expect(HolyMathDB.dump.model and HolyMathDB.dump.model.ehps and HolyMathDB.dump.model.ehps > 0, "/hm dump has a model result")

-- item tooltip: better cowl over equipped cowl
GameTooltip.lines = {}; GameTooltip.fakeLink = "|Hitem:1002:0:|h"
postCalls[0](GameTooltip)
realprint("item tooltip ->", table.concat(GameTooltip.lines, " / "))
expect(table.concat(GameTooltip.lines, " / "):find("Over what you wear = |cff40ff40%+%d"), "upgrade shows a positive number, right-aligned under the header")

GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = "|Hitem:1001:0:|h"
postCalls[0](GameTooltip)
realprint("item tooltip ->", GameTooltip.lines[1])
do
  -- an equipped item: what it gives you, over an empty slot (the HPS the model loses
  -- without its stats), indented under a Holy Math header
  local l = GameTooltip.lines[2] or ""
  expect(GameTooltip.lines[1] == "|cffffd100Holy Math|r" and l:find("^  Equipped"), "equipped item says equipped, indented")
  local d = tonumber(l:match("= |cffffffff([%d%.]+) HPS|r$"))
  local S = ns.State()
  local st = ns.Game.ItemStats("|Hitem:1001:0:|h")
  local diff = {}
  for _, k in ipairs({ "healing", "int", "spirit", "mp5", "crit", "haste" }) do diff[k] = st[k] or 0 end
  local want = ns.model.Compare(S.rotation, S.st, S.input, diff)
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

-- an enchanted item: three lines, the item (the number Equipped had), the enchant (the Enchants
-- view's number for it, in gray) and the two together; a bare item keeps its one line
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
  local function num(l) return tonumber((l or ""):match("= |c%x%x%x%x%x%x%x%x([%+%-]?[%d%.]+) HPS")) end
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
  local CR, C, S = ns.ConsumableRank, ns.ConsumableData, ns.State()
  local r = CR.RankEnchants({ E = ns.model, D = C, S = S, ids = { [5] = 1893 }, only = "chest" })
  local want
  for _, e in ipairs(r.rows[1].items) do if e.worn then want = e.d end end
  expect(L[1] == "|cffffd100Holy Math|r" and (L[2] or ""):find("^  Item = |cffffffff") and item and eq and math.abs(item - eq) < 0.051,
    "enchanted: Item, the number Equipped had (" .. tostring(L[2]) .. ")")
  expect((L[3] or ""):find("^  Enchant %(%+10 Int%) = |cff9d9d9d") and ench and want and ench > 0 and math.abs(ench - want) < 0.051,
    string.format("... Enchant (+10 Int) in gray, the Enchants view's number (%s, %.2f)", tostring(L[3]), want or -1))
  expect((L[4] or ""):find("^  Total = |cffffffff") and total and math.abs(total - (item + ench)) < 0.11 and #L == 4,
    "... Total, the two together (" .. tostring(L[4]) .. ")")
  -- the same robe in your bags with Greater Stats (+4 intellect, +4 spirit): it is the one you
  -- wear as far as the tooltip goes, so the lines are the worn one's, your enchant with them
  local B = tip("|Hitem:3002:1891:|h")
  expect(table.concat(B, " / ") == table.concat(L, " / "), "an enchanted copy in your bags: the lines of the one you wear (" .. table.concat(B, " / ") .. ")")
  local want2
  for _, e in ipairs(r.rows[1].items) do if e.it.id == 1891 then want2 = e.d end end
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
  local verdict = xt > 0.05 and "Upgrade" or (xt < -0.05 and "Downgrade" or "No change")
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
  -- each stat as the model has it on its own (before the scaling that makes them add up)
  local S2 = ns.State()
  local hd = ns.model.Compare(S2.rotation, S2.st, S2.input, { healing = 22 })
  local hl
  for i = 3, 6 do if Z[i]:find("+22 Healing", 1, true) then hl = tonumber(Z[i]:match("|cff9d9d9d(.-)|r")) end end
  expect(hl and math.abs(hl - hd) < 0.1 * hd + 0.051, string.format("... +22 healing near its worth on its own (%.2f / %.2f)", hl or -1, hd))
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
  -- two pieces on: the crown makes three (8 MP5, worth nothing here with mana to spare: shown, in gray)
  worn[5], worn[8] = ROBE, SANDALS
  t = tip(CROWN)
  expect(t:find("  Completes Vestments of the Virtuous %(3%) = |cff9d9d9d%+0%.0 HPS"),
    "two pieces on: the crown completes the 3-piece bonus, shown even at +0.0 (" .. t .. ")")
  -- five on: the crown makes six (+23 healing)
  worn[10], worn[7], worn[6] = "|Hitem:226950:0:|h", "|Hitem:226946:0:|h", "|Hitem:226948:0:|h"
  t = tip(CROWN)
  realprint("crown, 5 pieces on ->", t)
  ns.ClearVerdicts()
  local six = ns.ItemVerdict(CROWN)
  local s = six and six.sets and six.sets[1]
  expect(s and s.gained and s.n == 6 and s.d > 0 and t:find("  Completes Vestments of the Virtuous %(6%) = |cff40ff40%+"),
    "five pieces on: the crown completes the 6-piece bonus, in green (" .. t .. ")")
  expect(s and math.abs(six.rows[1].d - alone.rows[1].d - s.d) < 1e-6,
    "the set's line is in the number above it (" .. tostring(six and six.rows[1].d) .. " = " .. tostring(alone and alone.rows[1].d) .. " + " .. tostring(s and s.d) .. ")")
  -- six on: a cowl in the crown's place breaks it
  worn[1] = CROWN
  t = tip("|Hitem:1002:0:|h")
  realprint("cowl over crown ->", t)
  expect(t:find("  Breaks Vestments of the Virtuous %(6%) = |cffff5050%-"), "a cowl over the crown breaks the 6-piece bonus, in red (" .. t .. ")")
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
SlashCmdList.HOLYMATH("set fight 180")
expect(HolyMathDB.PRIEST.settings.fightLength == 180, "/hm set fight 180 (saved per class)")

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
  expect(S2.weights.spirit > S0.weights.spirit and S2.info.how.insight,
    string.format("... a point of spirit worth more with it (%.3f -> %.3f HPS)", S0.weights.spirit, S2.weights.spirit))
  expect(S2.gameSt.spirit == S0.gameSt.spirit, "... the game's own numbers kept apart")
  -- the Consumables tab: Insight on now is what taking it off loses; no second Insight in your stats
  local CR, C = ns.ConsumableRank, ns.ConsumableData
  local r = CR.RankEnchants({ E = ns.model, D = C, S = S2, ids = { [16] = 8216 } })
  local r0 = CR.RankEnchants({ E = ns.model, D = C, S = S0 })
  local function val(res, n) for _, row in ipairs(res.rows) do if row.row == "weapon" then
    for _, e in ipairs(row.items) do if e.it.name == n then return e end end end end end
  local on, off = val(r, "Enchant Weapon - Insight"), val(r0, "Enchant Weapon - Insight")
  expect(on and off and on.worn and math.abs(on.d - off.d) < 0.05 * off.d,
    string.format("... worth the same on the tab worn (%.1f) as over none (%.1f)", on and on.d or -1, off and off.d or -1))
  local rev, rev0 = val(r, "Enchant Weapon - Revelation"), val(r0, "Enchant Weapon - Revelation")
  expect(rev and rev0 and math.abs(rev.d - (rev0.d - off.d)) < 0.05 * off.d,
    string.format("... Revelation in its place: its worth less Insight's (%.1f, %.1f - %.1f)", rev and rev.d or -1, rev0 and rev0.d or -1, off.d))
  -- Revelation on the weapon: its crit on average, and on the tab worth what it was over none
  GetInventoryItemLink = function(u, slot) if slot == 16 then return "|Hitem:2003:8217:|h" end return realInv(u, slot) end
  ns.MarkDirty(); local S3 = ns.State()
  local rc = S3.st.wornProc and S3.st.wornProc.revelation and S3.st.wornProc.revelation.crit or 0
  expect(rc > 0 and near(S3.st.crit, S0.st.crit + rc / 100) and S3.info.how.revelation and not S3.input.insightShare,
    string.format("Revelation on your weapon: +%.1f%% crit on average", rc))
  local r3 = CR.RankEnchants({ E = ns.model, D = C, S = S3, ids = { [16] = 8217 } })
  local onR = val(r3, "Enchant Weapon - Revelation")
  expect(onR and onR.worn and math.abs(onR.d - rev0.d) < 0.05 * math.max(1, rev0.d),
    string.format("... worth the same on the tab worn (%.1f) as over none (%.1f)", onR and onR.d or -1, rev0.d))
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
  expect((fx.healing or 0) == 0 and near(S1.st.healing, S0.st.healing) and S1.info.how.worn,
    string.format("Dormant Heart worn, a playstyle with no Greater Heal (%s): nothing on average", S1.rotation))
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
  local da, db = a and a.rows[1].d or 0, b and b.rows[1].d or 0
  expect(a and b and math.abs(da + db) < 0.1 * math.max(math.abs(da), math.abs(db), 1),
    string.format("Serenity Field over Dormant Heart %+.1f, the other way %+.1f", da, db))
  -- the one you wear: what it gives you
  local w = ns.ItemVerdict(SERENITY)
  expect(w and w.worth and w.worth.d > 0, "... and the one worn shows its worth")
  GetInventoryItemLink, C_UnitAuras.GetAuraDataByIndex = realInv, realAuras
  ns.ClearVerdicts(); ns.MarkDirty(); ns.State()
end

-- Alchemist's Stone worn: your potions give 20% more mana in the fight (st.potionBonus), counted
-- there once, not again as MP5 with your items' effects; the tooltips take it away with the stone
do
  local STONE, SERENITY, PLAIN = "|Hitem:13503:0:|h", "|Hitem:272439:0:|h", "|Hitem:3005:0:|h"
  ITEMS[STONE] = { loc = "INVTYPE_TRINKET", lines = { "Alchemist's Stone", "+4 Spirit",
    "Equip: Increases the effects that healing and mana potions have on the wearer by 20%." } }
  ITEMS[SERENITY] = ITEMS[SERENITY] or { loc = "INVTYPE_TRINKET", lines = { "Serenity Field", "Equip: Increases healing done by spells and effects by up to 21." } }
  ITEMS[PLAIN] = ITEMS[PLAIN] or { loc = "INVTYPE_TRINKET", lines = { "Big Trinket", "Equip: Increases healing done by spells and effects by up to 120." } }
  local realInv = GetInventoryItemLink
  local set = ns.db.settings
  local oldFight, oldPots = set.fightLength, set.potions
  set.fightLength, set.potions = 180, { { key = "majorMana", n = ns.model.POTION_ALL } }
  local worn = {}
  GetInventoryItemLink = function(u, slot) if worn[slot] then return worn[slot] end return realInv(u, slot) end
  local function wear(a, b) worn[13], worn[14] = a, b; ns.ClearVerdicts(); ns.MarkDirty(); return ns.State() end
  local function near(a, b, tol) return math.abs(a - b) <= (tol or 0.01) end
  local S0 = wear(nil, nil)
  local S1 = wear(STONE, nil)
  local p0, p1 = S0.weights.base.potions, S1.weights.base.potions
  expect(S1.st.potionBonus == 0.2 and not S0.st.potionBonus and near(p0.mana, 3600) and near(p1.mana, 4320)
    and near(p1.potionMana, 3600) and S1.info.how.potionBonus,
    string.format("Alchemist's Stone worn, 3-min fight: 2 Major Mana Potions give %.0f mana (%.0f without)", p1.mana, p0.mana))
  expect(near(S1.st.mp5, S0.st.mp5) and not (S1.st.wornFx and S1.st.wornFx.mp5) and not S1.info.how.worn and not S1.st.wornAdded,
    string.format("... and no MP5 on top for it (%.1f / %.1f)", S1.st.mp5, S0.st.mp5))
  local d = ns.model.Compare(S0.rotation, S0.st, S0.input, { mp5 = 20 })
  local gain = S1.weights.base.ehps - S0.weights.base.ehps
  expect(d > 0 and near(gain, d, 0.02 * d),
    string.format("... +%.2f HPS worn, as much as its 20 MP5 (%.2f): counted once", gain, d))
  -- taken off again: the potions as they were
  local S9 = wear(nil, nil)
  expect(not S9.st.potionBonus and near(S9.weights.base.potions.mana, 3600) and not S9.info.how.potionBonus,
    string.format("... taken off: no bonus, the potions give %.0f mana again", S9.weights.base.potions.mana))
  S1 = wear(STONE, nil)
  -- the Math tab with it worn: each potion's line says so
  local potRow
  for _, r in ipairs(ns.model.MathPage(S1)) do if r[1] == "Major Mana Potion" then potRow = r end end
  expect(potRow and potRow[2]:find("2 x 2160", 1, true) and potRow[3] == "4320" and potRow.help:find("Alchemist's Stone: +20%", 1, true),
    "... the Math tab: " .. (potRow and (potRow[2] .. " = " .. potRow[3] .. "; " .. potRow.help) or "no potion line"))
  -- the tooltips: what the stone gives worn, and one trinket in place of the other the other way round
  local w = ns.ItemVerdict(STONE)
  local want = ns.model.Compare(S0.rotation, S0.st, S0.input, { mp5 = 20, spirit = 4 })
  expect(w and w.worth and near(w.worth.d, want, 0.1 * want),
    string.format("... its worth worn: %.2f HPS (4 spirit and 20 MP5 over none: %.2f)", w and w.worth and w.worth.d or -1, want))
  -- Serenity Field in its place: the stone's 4 spirit and its 20 MP5 (the bonus) go
  local S2 = wear(STONE, PLAIN)
  local a = ns.ItemVerdict(SERENITY)
  local fx = ns.GearEffectsFor(SERENITY, S2)
  local swap = ns.model.Compare(S2.rotation, S2.st, S2.input, { healing = 21, spirit = (fx.spirit or 0) - 4, mp5 = -20 })
  expect(a and a.over == STONE and near(a.rows[1].d, swap, 0.01 * math.max(math.abs(swap), 1)),
    string.format("... Serenity Field in its place: %+.2f HPS, its own less the stone's 4 spirit and 20 MP5 (%+.2f)",
      a and a.rows[1].d or 0, swap))
  -- no mana potions in the list: nothing from it
  set.potions = {}
  wear(nil, nil)
  local none = ns.ItemVerdict(STONE)
  local spirit = ns.model.Compare(S0.rotation, ns.State().st, ns.State().input, { spirit = 4 })
  expect(none and near(none.rows[1].d, spirit, 0.05 * math.max(spirit, 1)),
    string.format("... no potions: worth its 4 spirit only (%.2f / %.2f)", none and none.rows[1].d or -1, spirit))
  set.fightLength, set.potions = oldFight, oldPots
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
expect(not said:find("Model:"), "/hm shows no model numbers when healing power is missing")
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
    expect(line:find(c[2]) and not line:find("HPS"), "can't equip: " .. c[3])
  end
  -- usable: a dagger, a priest-locked cloth item, an off-hand
  for _, u in ipairs({
      { item(4006, { loc = "INVTYPE_WEAPON", class = 2, sub = 15, subType = "Daggers", lines = { "Dagger", "+10 Intellect" } }), "dagger" },
      { item(4007, { loc = "INVTYPE_HEAD", class = 4, sub = 1, lines = { "Priest Hood", "+20 Intellect", "Classes: Priest" } }), "cloth locked to priests" },
      { item(4008, { loc = "INVTYPE_HOLDABLE", class = 4, sub = 0, lines = { "Orb", "+10 Intellect" } }), "held in off-hand" } }) do
    ns.ClearVerdicts()
    GameTooltip.lines = {}; GameTooltip.fpLink = nil; GameTooltip.fakeLink = u[1]
    postCalls[0](GameTooltip)
    expect(table.concat(GameTooltip.lines, " / "):find("HPS"), "usable, gets a number: " .. u[2])
  end
end

-- The options window, with Blizzard's templates ------------------------------
do
  local O = ns.Options
  SlashCmdList.HOLYMATH("")
  expect(O.frame and O.frame:IsShown(), "/hm opens the options window")
  expect(O.frame.title == "Holy Math", "window uses Blizzard's portrait frame with a title")
  expect(O.controls.fight and O.controls.fight.value and O.controls["fight-"] and O.controls["fight+"],
    "fight length: its value in a box, the game's arrows either side")
  expect(O.frame.width == 880, "the Stats tab is as wide as the Consumables and Math tabs")
  local before = O.hps.text
  expect(before and before:find("^%d+ HPS$"), "result: big HPS headline")
  expect((O.hpsNote.text or ""):find("after overheal") and (O.hpsNote.text or ""):find("%d+ before"), "result: before-overheal note")
  local names, values = {}, {}
  for i, c in ipairs(O.weightCells) do
    names[i] = (c.name.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    values[i] = tonumber(((c.value.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")))
  end
  -- two groups: per point (mp5, intellect, spirit) and per 1% (crit, haste), each best first
  local groups, sorted = { {}, {} }, true
  for i, c in ipairs(O.weightCells) do
    if names[i] ~= "" then table.insert(groups[c.group], { names[i], values[i] }) end
  end
  for _, g in ipairs(groups) do
    for i = 2, #g do if not g[i][2] or not g[i - 1][2] or g[i][2] > g[i - 1][2] then sorted = false end end
  end
  local function has(g, n) for _, e in ipairs(groups[g]) do if e[1] == n then return true end end end
  expect(#groups[1] == 3 and has(1, "Intellect") and has(1, "MP5") and has(1, "Spirit"), "stat values: per point: intellect, MP5, spirit")
  expect(#groups[2] == 2 and has(2, "Crit") and has(2, "Haste"), "stat values: per 1%: crit and haste")
  expect(sorted, "stat values: each group best first")
  expect(not table.concat(names, " "):find("Healing power"), "healing power is the unit (in the heading), not a row")
  local unit = ((O.result.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
  expect(unit:find("^Worth in healing power: 1 %w+ heals as much as [%d.]+ healing power%."), "stat values: the line under the table names the unit (" .. unit .. ")")
  -- each row says what the stat does; the best of each kind is green
  local green, notes = 0, 0
  for _, c in ipairs(O.weightCells) do
    if (c.value.text or ""):find("^|cff40ff40") then green = green + 1 end
    if (c.note.text or "") ~= "" then notes = notes + 1 end
  end
  expect(green == 2 and notes == 5, "stat values: a note on each row, the best of each kind green (" .. green .. ")")
  -- where your healing comes from: a row per spell with its share, adding up to about 100%
  local pcts, legend = 0, {}
  for _, r in ipairs(O.split.rows) do
    local t = ((r.name.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
    if t ~= "" then legend[#legend + 1] = t .. " " .. r.value.text; pcts = pcts + tonumber(r.value.text:match("(%d+)%%")) end
  end
  expect(#legend >= 2 and math.abs(pcts - 100) <= 3, "where your healing comes from: " .. table.concat(legend, ", "))
  -- potions and tooltips: a line and buttons; their settings in a panel beside the window
  expect(((O.potionSummary.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")):find("^Major Mana Potion %(all%)"),
    "the potions in a line: " .. tostring(O.potionSummary.text))
  local pp, tp = O.controls["panel:potions"], O.controls["panel:tooltips"]
  expect(pp and tp and not pp.shown and not tp.shown, "potions and tooltip options wait in panels")
  O.controls.Potions.scripts.OnClick(O.controls.Potions)
  expect(pp.shown and not tp.shown, "Potions... opens its panel beside the window")
  O.controls.TooltipOptions.scripts.OnClick(O.controls.TooltipOptions)
  expect(tp.shown and not pp.shown, "Tooltips and minimap... opens its own, the other closes")
  local bp = O.controls["panel:actionBars"]
  O.controls.ActionBarOptions.scripts.OnClick(O.controls.ActionBarOptions)
  expect(bp and bp.shown and not tp.shown and not pp.shown, "Action bars... opens its own panel, the others close")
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
  expect(not tp.shown and not pp.shown and not bp.shown, "another tab closes them")
  realprint("    result: " .. tostring(before) .. "  " .. (O.hpsNote.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
  local row = {}
  for i = 1, #names do if names[i] ~= "" then row[#row + 1] = names[i] .. " " .. tostring(values[i]) end end
  realprint("    values: " .. table.concat(row, "  |  "))
  O.controls.fight.onChange(nil, 240)
  expect(HolyMathDB.PRIEST.settings.fightLength == 240, "the fight length can be set")
  O.controls["fight+"].scripts.OnClick(O.controls["fight+"])
  expect(HolyMathDB.PRIEST.settings.fightLength == 270, "the right arrow adds 30 s")
  O.controls["fight-"].scripts.OnClick(O.controls["fight-"])
  O.Refresh()
  expect(HolyMathDB.PRIEST.settings.fightLength == 240 and O.controls.fight.value.text == "240 s", "the left arrow takes it back; the box shows it")
  expect(O.hps.text ~= before, "result updates after a change")
  expect(not O.controls.ohRENEW, "no overheal sliders on the Stats tab (they are on the Math tab)")
  O.controls.insp:SetChecked(false); O.controls.insp.scripts.OnClick(O.controls.insp)
  expect(HolyMathDB.PRIEST.settings.includeInspiration == false, "Blizzard checkbox turns Inspiration off")
  -- Counts you as: the game's dropdown, "Best for you" first and chosen; the built-ins after it, never edited
  local S0 = ns.State()
  local dd = O.controls.rot
  expect(dd and type(dd.gen) == "function" and HolyMathDB.PRIEST.rotation == ns.model.BEST and S0.rotation == ns.model.BEST
    and S0.best and #S0.best.steps >= 1, "Counts you as: the game's dropdown, the best for you by default")
  local radios = {}
  dd.gen(dd, { CreateRadio = function(_, text, isSel, setSel, data)
    local r = { text = text, isSel = isSel, setSel = setSel, data = data }
    function r:SetTooltip(fn) self.tip = fn end
    radios[#radios + 1] = r
    return r
  end, CreateDivider = function() end })
  local names = {}
  for _, r in ipairs(radios) do names[#names + 1] = r.text end
  expect(#radios == 6 and radios[1].data == ns.model.BEST and radios[1].text:find("^Best for you: .*filler")
    and radios[1].isSel(radios[1].data) and not table.concat(names, "|"):find("Renewed Hope"),
    "the menu: Best for you (picked), then the built-ins you can use (" .. table.concat(names, " | ") .. ")")
  local fake = { lines = {} }
  function fake:SetText(t) self.lines = { t } end
  function fake:AddLine(t) self.lines[#self.lines + 1] = t end
  radios[1].tip(fake)
  expect(#fake.lines == 3 and fake.lines[3]:find("^Heals %d+ per second"), "... each explains itself on hover, with what it heals")
  -- each with what it heals in brackets, and the best for you never below a built-in
  local bestN, top, every = nil, 0, true
  for i, r in ipairs(radios) do
    local n = tonumber(r.text:match(" %((%d+)%)$"))
    if not n then every = false elseif i == 1 then bestN = n else top = math.max(top, n) end
  end
  expect(every and bestN and bestN >= top and bestN == math.floor(S0.weights.base.ehps + 0.5),
    "... each with its HPS in brackets, Best for you the highest (" .. table.concat(names, " | ") .. ")")
  local quiet = {}
  O.quietMenu = true
  dd.gen(dd, { CreateRadio = function(_, text) quiet[#quiet + 1] = text; return {} end, CreateDivider = function() end })
  O.quietMenu = false
  expect(#quiet == #radios and not table.concat(quiet, "|"):find("%(%d+%)"), "... but a window refresh works out no HPS for it")
  -- a built-in that heals more than the search's pick with your stats now is Best for you
  do
    local M, realBuild = ns.model, ns.model.BuildPlaystyle
    M.BuildPlaystyle = function(use, st, input)
      local r = realBuild(use, st, input)
      r.def = { name = "Flash Heal filler", steps = { { spell = "FLASH", how = "fill", tank = true } } }
      return r
    end
    ns.db.settings.fightLength = ns.db.settings.fightLength + 1     -- searched again
    ns.MarkDirty()
    local S1 = ns.State()
    local top = 0
    for _, v in pairs(S1.menuHPS or {}) do top = math.max(top, v) end
    expect(S1.rotation == M.BEST and S1.best and S1.best.builtin and S1.best.name == M.BUILTIN_ROTATIONS[S1.best.builtin].name
      and math.abs(S1.weights.base.ehps - top) < 1e-6,
      "a built-in that heals more than the search's pick is Best for you (" .. tostring(S1.best and S1.best.name) .. ")")
    M.BuildPlaystyle = realBuild
    ns.db.settings.fightLength = ns.db.settings.fightLength - 1
    ns.MarkDirty()
    expect(not ns.State().best.builtin, "... and the search's own again once it heals most")
  end
  for _, r in ipairs(radios) do if r.data == "ghFill" then r.setSel(r.data) end end
  expect(HolyMathDB.PRIEST.rotation == "ghFill" and ns.State().rotation == "ghFill", "picking a built-in: Holy Math counts that")
  O.controls.Defaults.scripts.OnClick(O.controls.Defaults)
  expect(HolyMathDB.PRIEST.rotation == ns.model.BEST and ns.State().rotation == ns.model.BEST, "Defaults: the best for you again")
  HolyMathDB.PRIEST.rotation = "my1"; O.Changed(true)
  expect(ns.State().rotation == ns.model.BEST, "a playstyle that's gone (yours from the old editor): the best for you")
  HolyMathDB.PRIEST.rotation = ns.model.BEST; O.Changed(true)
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
  O.controls.insp.scripts.OnEnter(O.controls.insp)
  expect((GameTooltip.lines[2] or ""):find("armor"), "hovering a setting explains it")
  O.controls.Defaults.scripts.OnClick(O.controls.Defaults)
  local s = HolyMathDB.PRIEST.settings
  expect(s.fightLength == 120 and s.overheal.RENEW == 0.25 and #s.potions == 1 and s.potions[1].key == "majorMana"
    and s.potions[1].n == ns.model.POTION_ALL,
    "Defaults restores the settings")
  SlashCmdList.HOLYMATH("")
  expect(not O.frame:IsShown(), "/hm again closes it")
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
  expect(O.wiPanel.frame.shown and O.wiPanel.search and O.mathTop == -158,
    "Math tab: the Try gear line and its search box above the sheet (" .. tostring(O.mathTop) .. ")")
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
    and plain(renew.cells[3].text) == "25%", "Your spells: Renew's overheal (25%) is a boxed value on its line")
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
  local mathLines, head, hpsLine, srcs = {}, nil, nil, 0
  for _, row in ipairs(O.mathRows) do
    if row.shown then
      local w = plain(row.wide.text)
      if w ~= "" then mathLines[#mathLines + 1] = w; if w:find("^Renew rank %d+: the filler") then head = true end
      else
        mathLines[#mathLines + 1] = rowText(row)
        if plain(row.cells[1].text) == "Healing per second" then hpsLine = plain(row.cells[3].text) end
        if E_SOURCES[row.src or ""] then srcs = srcs + 1 end
      end
    end
  end
  for _, l in ipairs(mathLines) do realprint("    math: " .. l) end
  expect(head, "Math tab works out the fight's spells (Renew, the filler)")
  expect(hpsLine and (hpsLine .. " HPS") == plain(O.hps.text), "Math tab's HPS = the Stats tab's (" .. tostring(hpsLine) .. ")")
  expect(srcs >= 10, "Math lines know where their numbers come from (shown on hover)")
  expect(O.mathTitles[3].text == "Value" and O.mathTitles[4].text == "" and plain(O.mathRows[5].cells[4].text) == "",
    "no What if columns while nothing is tried")
  expect(O.frame.width == 880, "the Math tab is 880 wide")
  click(O.controls["tab:settings"])
  expect(O.frame.width == 880, "... and so is the Stats tab, as the Consumables tab")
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
  local hpsBefore = O.hps.text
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
  expect(O.hps.text ~= hpsBefore, "sheet: the Stats tab's HPS uses your value")
  expect(tipLine("|Hitem:1002:0:|h") ~= tipBefore and tipBefore ~= "", "sheet: item tooltips use your value too")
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
  expect(db.overrides["stat.critMulti"] == nil and O.hps.text == hpsBefore, "sheet: right-click puts back the game's value")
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
  expect(not cellRow("fightLength").resetBtn:IsShown(), "sheet: no arrow on a setting at its starting value")
  local ohRow = cellRow("overheal.RENEW")
  expect(ohRow.resetBtn:IsShown(), "sheet: an arrow on a changed setting")
  GameTooltip.lines = {}
  ohRow.resetBtn.scripts.OnEnter(ohRow.resetBtn)
  expect((GameTooltip.lines[2] or ""):find("starting value: 25%%"), "sheet: the arrow says the starting value")
  ohRow.resetBtn.scripts.OnClick(ohRow.resetBtn)
  expect(db.settings.overheal.RENEW == 0.25 and not cellRow("overheal.RENEW").resetBtn:IsShown(),
    "sheet: the arrow puts it back, and goes")
  press(cellRow("overheal.RENEW")); eb:SetText("30"); eb.scripts.OnEnterPressed(eb)
  press(cellRow("overheal.RENEW"), "RightButton")
  expect(db.settings.overheal.RENEW == 0.25, "sheet: right-click puts a setting back to its starting value")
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
  expect(mine() == 0 and not O.yourValues:IsShown() and O.hps.text == hpsBefore, "Put all back: the game's values everywhere")
  -- Try gear: items put on in place of yours (worked out in the background: at once here)
  local P = O.wiPanel
  local function sheetRow(label)   -- a row of the sheet, by its Item text (after the What if's spells)
    local past = false
    for _, row in ipairs(O.mathRows) do
      if row.shown and row.data then
        if row.data.head == "Your spells" then past = true end
        if past and not row.data.head and plain(row.cells[1].text) == label then return row end
      end
    end
  end
  click(O.controls["tab:math"])
  db.whatif = { { kind = "stat", stat = "int", n = 40 } }     -- an earlier version's change: dropped
  O.FillMath(O.mathState)
  expect(#db.whatif == 0 and not P.clear.shown and plain(P.hps.text) == "", "Try gear: nothing tried yet (an old stat change dropped)")
  local S0 = ns.State()
  local base = S0.weights.base.ehps
  O.WhatIfAddLink("|Hitem:1001:0:|h")
  expect(#db.whatif == 0, "Try gear: what you wear already isn't added")
  O.WhatIfAddLink("|Hitem:1002:0:|h")
  local c1 = db.whatif[1]
  expect(#db.whatif == 1 and c1.slots[1] == 1 and O.wiResult and not O.wiWorking, "Try gear: a Shift-clicked item goes on in its slot, worked out")
  local work = O.wiResult.work
  local v = ns.ItemVerdict("|Hitem:1002:0:|h")
  local d = work.total.ehps - work.base.ehps
  expect(v and math.abs(d - v.rows[1].d) < 0.01 * math.abs(v.rows[1].d) + 0.05,
    string.format("Try gear: its worth is the item tooltip's (%.2f vs %.2f)", d, v and v.rows[1].d or -1))
  local r1 = P.rows[1]
  expect(r1.shown and r1.remove.shown and plain(r1.alone.text) == ns.WhatIf.Signed(d, 1) and P.clear.shown,
    "Try gear: its line, with its worth (" .. plain(r1.alone.text) .. ")")
  local heads = {}
  for _, hd in ipairs(P.heads) do if hd.GetText and hd.shown then heads[#heads + 1] = hd:GetText() end end
  local spellSection = false
  for _, row in ipairs(O.mathRows) do if row.shown and row.data and row.data.anchor == "whatif" then spellSection = true end end
  expect(table.concat(heads, "|") == "Item|In place of|On its own|In order" and P.inset.shown and not spellSection,
    "Try gear: the items in a table with column titles (" .. table.concat(heads, "|") .. "), no spell section")
  expect(plain(P.hps.text):find(string.format("%.1f to %.1f HPS", base, work.total.ehps), 1, true), "Try gear: the result line (" .. plain(P.hps.text) .. ")")
  expect(O.mathTitles[4].text == "What if" and O.mathTitles[5].text == "Change", "Try gear: the sheet gets What if and Change columns")
  local hpsSheet = sheetRow("Healing per second")
  expect(hpsSheet and tonumber(plain(hpsSheet.cells[4].text)) == math.floor(work.total.ehps + 0.5),
    "Try gear: the sheet's fight shows its HPS beside yours (" .. tostring(hpsSheet and plain(hpsSheet.cells[4].text)) .. ")")
  expect(O.hps.text == hpsBefore, "Try gear: your own HPS is untouched")
  -- search: type, pick a result
  local found = O.WhatIfSearch("of healing")
  expect(#found > 0 and #found <= 12, "Try gear: search finds items by name (" .. #found .. ")")
  local headItem
  for _, it in ipairs(ns.GearData.items) do if it.slot == "head" and it.lvl <= 60 and it.H then headItem = it; break end end
  P.search:SetText(headItem.name:sub(1, 12))
  P.search.scripts.OnTextChanged(P.search)
  local hit
  for _, b in ipairs(P.results) do if b.shown and b.it == headItem then hit = b end end
  expect(P.resultBox.shown and hit, "Try gear: typing shows matching items under the box")
  hit.scripts.OnClick(hit)
  expect(#db.whatif == 1 and db.whatif[1].key == headItem.key and P.search:GetText() == "",
    "Try gear: a second head item takes the first one's place")
  O.WhatIfAddLink("|Hitem:1003:0:|h")
  work = O.wiResult.work
  local sum = work.base.ehps
  for _, l in ipairs(work.lines) do sum = sum + l.dOrder end
  expect(#db.whatif == 2 and math.abs(sum - work.total.ehps) < 1e-6, "Try gear: two items; In order adds up to the change in HPS")
  GameTooltip.lines = {}
  P.barHover.scripts.OnEnter(P.barHover)
  expect(table.concat(GameTooltip.lines, " / "):find(" = " .. string.format("%.1f", work.total.ehps), 1, true), "Try gear: the result line's hover shows the sum")
  P.rows[2].remove.scripts.OnClick(P.rows[2].remove)
  expect(#db.whatif == 1 and not P.rows[2].shown, "Try gear: the cross takes an item off")
  -- in combat a change waits for the fight's end
  local realCombat, realAfter, later = InCombatLockdown, C_Timer.After, {}
  InCombatLockdown = function() return true end
  C_Timer.After = function(_, fn) later[#later + 1] = fn end
  O.WhatIfAddLink("|Hitem:1002:0:|h")
  local n = #later
  for i = 1, n do later[i]() end            -- still in combat: it waits again
  expect(plain(P.hps.text):find("after the fight") and O.wiWorking and n >= 1 and #later > n,
    "Try gear: in combat it waits for the fight's end")
  InCombatLockdown, C_Timer.After = realCombat, realAfter
  later[#later]()
  expect(not O.wiWorking and P.rows[1].shown and plain(P.rows[1].alone.text) ~= "...", "Try gear: ... and works it out after")
  P.clear.scripts.OnClick(P.clear)
  expect(#db.whatif == 0 and O.mathTitles[3].text == "Value" and O.mathTitles[4].text == "" and O.hps.text == hpsBefore,
    "Try gear: Clear takes every item off, the sheet is yours again")
  expect(not P.inset.shown and not P.heads[1].shown, "Try gear: no table with nothing tried")
  local rings = {}
  for _, it in ipairs(ns.GearData.items) do if it.slot == "finger" and it.H and #rings < 2 then rings[#rings + 1] = it end end
  O.WhatIfAddItem({ it = rings[1] }); O.WhatIfAddItem({ it = rings[2] })
  expect(#db.whatif == 2 and db.whatif[1].slots[1] ~= db.whatif[2].slots[1], "Try gear: a second ring goes in the other ring slot")
  -- a staff on: a one-hander and an off-hand tried together both go in its place
  P.clear.scripts.OnClick(P.clear)
  ITEMS["|Hitem:2011:0:|h"] = { loc = "INVTYPE_2HWEAPON", lines = { "Test Staff", "+30 Intellect" } }
  ITEMS["|Hitem:2012:0:|h"] = { loc = "INVTYPE_WEAPON", lines = { "Test Dagger", "+12 Intellect" } }
  ITEMS["|Hitem:2013:0:|h"] = { loc = "INVTYPE_HOLDABLE", lines = { "Test Orb", "+10 Intellect" } }
  ITEMS["|Hitem:2014:0:|h"] = { loc = "INVTYPE_2HWEAPON", lines = { "Test Staff 2", "+40 Intellect" } }
  local invNow = GetInventoryItemLink
  GetInventoryItemLink = function(u, slot)
    if slot == 16 then return "|Hitem:2011:0:|h[Test Staff]|h" elseif slot == 17 then return nil end
    return invNow(u, slot)
  end
  O.WhatIfAddLink("|Hitem:2012:0:|h")
  local mh = db.whatif[1]
  expect(#db.whatif == 1 and #mh.slots == 2 and mh.claim and #mh.claim == 1 and mh.diff.int == -18
    and plain(P.rows[1].over.text):find("Test Staff, off hand empty", 1, true),
    "Try gear: a one-hander in place of your staff, the off hand empty (" .. plain(P.rows[1].over.text) .. ")")
  -- +: an enchant on it, its worth counted
  local r1 = P.rows[1]
  expect(mh.encRow == "weapon" and r1.plus.shown, "Try gear: a weapon gets a + for an enchant")
  O.WhatIfEnchantMenu(1, r1.plus)
  local names = {}
  for _, b in ipairs(P.encBox.buttons) do if b.shown then names[#names + 1] = plain(b.name.text) .. " " .. plain(b.what.text) end end
  expect(P.encBox.shown and #names >= 2 and plain(P.encBox.buttons[1].what.text) ~= "",
    "Try gear: the + lists the slot's enchants, best first, each with its worth (" .. table.concat(names, ", ") .. ")")
  local dBefore = O.wiResult.work.lines[1].d
  local mi
  for _, b in ipairs(P.encBox.buttons) do if b.shown and plain(b.name.text) == "Mighty Intellect" then mi = b end end
  mi.scripts.OnClick(mi)
  expect(not P.encBox.shown and db.whatif[1].ench == 2568 and db.whatif[1].diff.int == 4
    and plain(r1.name.text):find("+ Mighty Intellect", 1, true) and math.abs(O.wiResult.work.lines[1].d - dBefore) > 1e-6,
    -- counted, not "worth more": since 16 Dec's bigger Mana Tide this character has mana to spare, and the
    -- "best" playstyle search (E.BuildPlaystyle) then finds Renew + Greater Heal without the enchant but
    -- not with it, so the line can come out lower (a known gap in that search, not in the enchant)
    "Try gear: an enchant picked: +22 intellect on it, shown by its name, counted (" .. plain(r1.name.text) .. ")")
  O.WhatIfEnchantMenu(1, r1.plus)
  expect(plain(P.encBox.buttons[1].name.text) == "No enchant", "Try gear: ... and the menu can take it off")
  P.encBox.buttons[1].scripts.OnClick(P.encBox.buttons[1])
  expect(db.whatif[1].ench == nil and db.whatif[1].diff.int == -18, "Try gear: no enchant again")
  -- Shift-click a tried item: into chat, not tried again
  local realIns2, realShift2, linked = ChatEdit_InsertLink, IsShiftKeyDown, nil
  ChatEdit_InsertLink = function(l) linked = l; return true end
  IsShiftKeyDown = function() return true end
  r1.scripts.OnClick(r1)
  ChatEdit_InsertLink, IsShiftKeyDown = realIns2, realShift2
  expect(linked and linked:find("item:2012", 1, true) and #db.whatif == 1, "Try gear: Shift-click a tried item links it in chat (" .. tostring(linked) .. ")")
  local headIt
  for _, it in ipairs(ns.GearData.items) do if it.slot == "head" and it.H then headIt = it; break end end
  expect(O.WhatIfChatLink({ id = headIt.id, name = headIt.name, q = headIt.q, link = "item:" .. headIt.id }):find("|h[" .. headIt.name .. "]|h", 1, true),
    "Try gear: an item from the search links with its name")
  O.WhatIfAddLink("|Hitem:2013:0:|h")
  local oh = db.whatif[2]
  expect(#db.whatif == 2 and db.whatif[1] == mh and oh.slots[1] == 17 and oh.diff.int == 10
    and not plain(P.rows[1].over.text):find("off hand empty", 1, true),
    "Try gear: an off-hand tried with it goes in the empty off hand, both in the staff's place")
  O.WhatIfAddLink("|Hitem:2014:0:|h")
  expect(#db.whatif == 1 and db.whatif[1].diff.int == 10, "Try gear: a two-hander takes the place of both")
  GetInventoryItemLink = invNow
  P.clear.scripts.OnClick(P.clear)
  click(O.controls.YourSpells)
  expect(O.panes.math:IsShown() and O.mathAnchors.spells == 0, "Stats tab's 'Your spells' opens the sheet at Your spells")
  click(O.controls["tab:settings"])
  local insp = O.controls.insp
  expect(insp.enabled ~= false, "Inspiration's checkbox works: you have the talent")
  db.overrides["talent.inspiration"] = 0
  O.Changed(true)
  GameTooltip.lines = {}
  insp.scripts.OnEnter(insp)
  expect(insp.enabled == false and insp.shown ~= false, "... greyed out (still there) without it")
  expect((GameTooltip.lines[2] or ""):find("don't have the talent"), "... and its hover says why")
  db.overrides["talent.inspiration"] = nil
  O.Changed(true)
  expect(insp.enabled == true, "... and works again with it")
  db.overrides["stat.healing"] = 500
  SlashCmdList.HOLYMATH("reset")
  expect(mine() == 0, "/hm reset puts back every value")
  db.overrides["stat.crit"] = "broken"; db.overrides["stat.healing"] = -5
  O.Changed(true)
  expect(O.hps.text == hpsBefore and not O.yourValues:IsShown(), "a broken saved value is ignored")
  db.overrides = {}
  O.Changed(true)
  expect(tipLine("|Hitem:1002:0:|h") == tipBefore, "item tooltips back to the game's values")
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

  -- item tooltips: three options on the Stats tab, no Tooltips tab
  click(O.controls["tab:settings"])
  expect(not O.controls["tab:tooltips"] and not O.panes.tooltips, "no Tooltips tab")
  expect(O.controls.tipItems and O.controls.tipItemNumber and O.controls.tipItemPct, "Stats tab: show, number, % for item tooltips")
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
  expect(over(line):find("HPS %(%+[%d.]+%%%)%s*$") and not line:find("healing"),
    "item line shows the number and % by default, and no healing line (" .. line .. ")")
  c = O.controls.tipItemPct; c:SetChecked(false); click(c)
  line = plain(itemTip(better))
  expect(over(line):find("HPS%s*$") and not line:find("%%"), "% off: just the number (" .. line .. ")")
  c:SetChecked(true); click(c)
  c = O.controls.tipItemNumber; c:SetChecked(false); click(c)
  line = plain(itemTip(better))
  expect(over(line):find("^%+[%d.]+%%%s*$") and not line:find("HPS"), "number off: just the % (" .. line .. ")")
  O.controls.tipItemPct:SetChecked(false); click(O.controls.tipItemPct)
  expect(itemTip(better) == "", "number and % both off: no line")
  c:SetChecked(true); click(c); O.controls.tipItemPct:SetChecked(true); click(O.controls.tipItemPct)
  expect(not O.controls.tipItemHealing, "no healing-line switch")
  expect(not O.controls.tipStyles, "no playstyles to pick for item tooltips: they're for the one Holy Math counts you as")
  -- procs roll on a playstyle's own casts: Dormant Heart of the Mountain (+40
  -- healing after a Greater Heal) is worth more to Greater Heal filler than to Renew filler
  do
    local S = ns.State()
    local function rot(k)
      local t = ns.model.Talents(S.input.talents, S.input.settings.rules, S.input.settings.overrides)
      return ns.model.Rotation(k, S.st, t, S.input.settings)
    end
    local heart = "|cff0070dd|Hitem:249473::::::::|h[Dormant Heart of the Mountain]|h|r"
    local gh, renew = ns.GearEffectsFor(heart, S, rot("ghFill")), ns.GearEffectsFor(heart, S, rot("renew"))
    expect(gh and renew and (gh.healing or 0) > (renew.healing or 0) + 1,
      "... a proc on Greater Heal counts by each playstyle's Greater Heals (" ..
      tostring(gh and gh.healing) .. " vs " .. tostring(renew and renew.healing) .. ")")
  end
  ns.ClearVerdicts()
  local realInv = GetInventoryItemLink
  GetInventoryItemLink = function(u, slot) if slot == 5 then return "|Hitem:3001:0:|h" end return realInv(u, slot) end
  expect(itemTip(worse):find("%-%d"), "a worse item shows a loss")
  GetInventoryItemLink = realInv
  c = O.controls.tipItems; c:SetChecked(false); click(c)
  expect(itemTip(better) == "", "item tooltips off: no line")
  c:SetChecked(true); click(c)
  db.tooltips.itemPercent = false; db.tooltips.items = false; db.tooltips.spells = false
  click(O.controls.Defaults)
  expect(db.tooltips.items and db.tooltips.itemPercent and db.tooltips.itemNumber and db.tooltips.spells,
    "Defaults puts the tooltip options back too")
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

  -- the menu: every profile with its HPS, sorted
  m = menu()
  local names = {}
  for _, r in ipairs(m.radios) do names[#names + 1] = r.data end
  expect(table.concat(names, "|") == "1 bounce|3 bounces|long, flash", "menu lists the profiles by name (" .. table.concat(names, "|") .. ")")
  expect(m.radios[1].text:find("HPS"), "each with its HPS (" .. m.radios[1].text .. ")")
  local h1, h3 = P.HPS("1 bounce"), P.HPS("3 bounces")
  expect(h1 and h3 and h3 > h1, string.format("more bounces heal more: %.0f vs %.0f", h1 or 0, h3 or 0))
  -- hover: what differs from the settings now (loaded: long, flash)
  local fake = { lines = {} }
  function fake:SetText(t) self.lines = { t } end
  function fake:AddLine(t) self.lines[#self.lines + 1] = t end
  m.radios[1].tip(fake)
  local tipText = table.concat(fake.lines, "\n")
  expect(tipText:find("Prayer of Mending bounces: 1 %(now 3%)") and tipText:find("Fight length") and not tipText:find("Playstyle")
    and tipText:find("Overheal, Renew"), "hover lists the differences:\n" .. tipText)
  P.Load("long, flash")
  m.radios[3].tip(fake)
  expect(table.concat(fake.lines, " "):find("what you change is saved into it"), "the loaded one says it saves itself")

  -- load: settings and playstyle swap, HPS in the window follows
  local before = O.hps.text
  m.radios[1].setSel(m.radios[1].data)
  expect(db.settings.pomHits == 1 and db.settings.fightLength == 120 and db.settings.overheal.RENEW == 0.25,
    "loading a profile sets its settings")
  expect(O.hps.text ~= before and m.radios[1].isSel("1 bounce"), "the result follows; the profile is selected")
  local shown = ns.State().weights.base.ehps
  expect(math.abs(shown - h1) < 0.01, "its HPS in the menu is what you get when it's loaded")

  -- auto-save: a change goes into the loaded profile by itself, and only into it
  O.controls.insp:SetChecked(false); O.controls.insp.scripts.OnClick(O.controls.insp)
  expect(db.profiles["1 bounce"].settings.includeInspiration == false and closed() == "1 bounce",
    "a change on the Stats tab is saved into the loaded profile")
  expect(db.profiles["3 bounces"].settings.includeInspiration == true, "... and not into the others")
  db.settings.overheal.GH = 0.5; O.Changed(true)
  expect(db.profiles["1 bounce"].settings.overheal.GH == 0.5, "overheal set on the Math tab is saved into it too")
  expect(not button(menu(), "Save changes"), "nothing to save by hand")
  P.Load("3 bounces")
  expect(db.settings.includeInspiration == true and db.settings.overheal.GH == 0.25 and db.profiles["1 bounce"].settings.pomHits == 1,
    "switching profiles: each keeps its own settings")
  P.Load("1 bounce")
  expect(db.settings.includeInspiration == false and db.settings.overheal.GH == 0.5, "... and switching back brings them back")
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
  expect(table.concat(printed, " "):find("3 bounces %(%d+ HPS%)"), "/hm profile lists them with HPS")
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
  expect(#seen > 0 and not table.concat(seen, " "):find("HPS"), "a refresh works out no profile HPS (only the closed field)")
  local open = timed(function() O.Refresh(true); menu() end) - refresh
  realprint(string.format("     20 profiles (desktop Lua): refresh %.0f ms, opening the menu %.0f ms more", base, open))
  local m20 = menu()
  expect(#m20.radios == #P.List() and #m20.radios >= 20 and m20.radios[1].text:find("HPS"), "opening the menu shows every profile with its HPS")
  dd.GenerateMenu = noop

  for _, k in ipairs(P.List()) do P.Delete(k) end
  click(O.controls.Defaults)
  StaticPopupDialogs, StaticPopup_Show, StaticPopup_Hide = nil, nil, nil
end

-- Potions on the Stats tab: the list by cooldown, counts, add, remove, best mix
do
  local O, M = ns.Options, ns.model
  local db = HolyMathDB.PRIEST
  local function click(b) b.scripts.OnClick(b) end
  click(O.controls.Defaults)
  local function row(i) return O.controls["potion:" .. i] end
  local function shownRows()
    local out = {}
    for i = 1, 5 do local r = row(i); if r.index then out[#out + 1] = r end end
    return out
  end
  O.Refresh(true)
  local r1 = row(1)
  expect(r1.index == 1 and r1.name.text == "Major Mana Potion" and r1.count.text == "1",
    "default: Major Mana Potion, 1 in a 120 s fight (" .. tostring(r1.name.text) .. " " .. tostring(r1.count.text) .. ")")
  expect(O.controls.potionGroups[1].text:find("Potion cooldown: 1 fit in a 120 s fight"), "its cooldown line: " .. tostring(O.controls.potionGroups[1].text))
  -- "as many as fit" follows the fight length
  db.settings.fightLength = 300; O.Changed(true)
  expect(row(1).count.text == "3", "as many as fit follows the fight: 3 in 300 s")
  local manaBefore = ns.State().weights.base.mana

  -- Add potion: the game's dropdown, grouped by cooldown, each with its worth
  local add = O.controls.potionAdd
  expect(add and type(add.gen) == "function", "Add potion uses the game's dropdown")
  local m = { buttons = {}, titles = {} }
  add.gen(add, { CreateTitle = function(_, t) m.titles[#m.titles + 1] = t end,
                 CreateButton = function(_, t, fn) local b = { text = t, fn = fn }; function b:SetTooltip(f) self.tip = f end
                   m.buttons[#m.buttons + 1] = b; return b end })
  expect(m.titles[1] == "Potion cooldown" and m.titles[2] == "Rune cooldown", "menu: grouped by cooldown")
  local names = {}
  for _, b in ipairs(m.buttons) do names[#names + 1] = b.text end
  local all = table.concat(names, "\n")
  expect(not all:find("Major Mana Potion") and all:find("Major Mender's Potion") and all:find("Demonic Rune"),
    "menu: the ones not in your list yet")
  expect(all:find("Major Mender's Potion  |cff9d9d9d[+-]%d"), "menu: each with what it adds in HPS")
  local function pick(prefix) for _, b in ipairs(m.buttons) do if b.text:find(prefix, 1, true) == 1 then return b end end end
  pick("Major Mender's Potion").fn()
  pick("Demonic Rune").fn()
  local list = db.settings.potions
  expect(#list == 3 and list[2].key == "majorMenders" and list[3].key == "demonicRune", "added to the list")
  -- the Mender's comes after the Major Mana: nothing left on the potion cooldown for it
  local rows = shownRows()
  expect(#rows == 3 and rows[1].name.text == "Major Mana Potion" and rows[2].name.text == "Major Mender's Potion"
    and rows[2].count.text == "0" and rows[3].name.text == "Demonic Rune" and rows[3].count.text == "3",
    "shown by cooldown: Major Mana 3, Mender's 0 (no room), Demonic Rune 3 (its own cooldown)")
  expect(O.controls.potionGroups[2].text:find("Rune cooldown: 3 fit"), "the runes' cooldown line")
  expect(ns.State().weights.base.mana > manaBefore, "runes add mana on top of the potions")

  -- [-] on Major Mana frees a cooldown; [+] on Mender's takes it
  click(row(1).minus)
  expect(list[1].n == 2 and row(1).count.text == "2", "[-] takes one away")
  click(row(2).plus)
  expect(row(2).count.text == "1" and list[2].n == M.POTION_ALL, "[+] up to what fits: then it's as many as fit")
  local S = ns.State()
  expect(S.weights.base.potions.healing > 0, "the Mender's Potion adds healing power on average")
  click(row(2).minus); click(row(2).minus)
  expect(list[2].n == 0 and row(2).count.text == "0", "[-] down to 0")

  -- best for you, and Use it
  db.settings.fightLength = 60; O.Changed(true)
  local best, gain = O.PotionBest()
  expect(best and gain, "a best mix is worked out")
  realprint("     potions, 60 s fight: " .. tostring(O.potionBestText.text))
  if gain and gain > 0.05 then
    expect(O.potionBestText.text:find("Best for you:") and O.controls.potionUseBest.shown, "best mix shown with Use it")
    click(O.controls.potionUseBest)
    local _, after = O.PotionBest()
    expect(math.abs(after or 1) < 0.05 and O.potionBestText.text:find("best mix"), "Use it: the counts are the best mix")
  end
  -- Remove
  click(row(3).remove)
  expect(#list == 2 and list[2].key ~= "demonicRune" and list[1].key ~= "demonicRune", "Remove takes it out of the list")
  -- level: a potion you can't use yet says so
  local realLevel = UnitLevel
  UnitLevel = function() return 40 end
  ns.MarkDirty(); O.Refresh(true)
  local lowRow
  for _, r in ipairs(shownRows()) do if r.name.text:find("Major Mana Potion") then lowRow = r end end
  expect(lowRow and lowRow.name.text:find("level 49"), "a potion above your level: shown with the level it needs")
  UnitLevel = realLevel
  ns.MarkDirty(); O.Refresh(true)
  -- the Math tab lists them
  db.settings.fightLength = 300
  db.settings.potions = { { key = "majorMenders", n = 1 }, { key = "majorMana", n = M.POTION_ALL } }
  O.Changed(true)
  local text = {}
  for _, r in ipairs(ns.model.MathPage(ns.State())) do text[#text + 1] = (r[1] or r.note or "") .. " | " .. (r[2] or "") end
  text = table.concat(text, "\n")
  expect(text:find("Major Mana Potion | 2 x 1800") and text:find("Major Mender's Potion | %+88 healing")
    and text:find("Healing power here"), "Math tab: a line for each potion, and the healing power the casts use")
  -- profiles keep their own potions, and say how they differ
  local P = ns.Profiles
  P.Save("menders"); P.Save("no pots"); db.settings.potions = {}; O.Changed(true)   -- (the loaded one saves itself)
  local diff = table.concat(P.Diff("menders"), "\n")
  expect(diff:find("Potions: Major Mender's Potion x1, Major Mana Potion %(all%) %(now none%)"), "profile difference: " .. diff)
  P.Load("menders")
  expect(#db.settings.potions == 2, "loading a profile brings its potions back")
  P.Delete("menders"); P.Delete("no pots")
  -- speed: a refresh works out the best mix again (3 potions, a 5 min fight)
  db.settings.potions = { { key = "majorMenders", n = 1 }, { key = "majorMana", n = M.POTION_ALL }, { key = "demonicRune", n = M.POTION_ALL } }
  db.settings.fightLength = 300
  local t0 = os.clock()
  for _ = 1, 5 do O.Changed(true) end
  local ms = (os.clock() - t0) / 5 * 1000
  realprint(string.format("     potions: %.0f ms per window refresh with the best mix (desktop Lua)", ms))
  expect(ms < 300, "a refresh with 3 potions stays quick")
  -- /hm set pots on|off
  SlashCmdList.HOLYMATH("set pots off")
  expect(#db.settings.potions == 0, "/hm set pots off: no potions")
  SlashCmdList.HOLYMATH("set pots on")
  expect(#db.settings.potions == 1 and db.settings.potions[1].key == "majorMana", "/hm set pots on: Major Mana Potions")
  click(O.controls.Defaults)
end

-- A Mender's Potion's buff active when the stats are read: its healing is taken out
-- of healing power, but only after the tooltips (which have it in them) are read
do
  local M = ns.model
  local realAuras, realGetItemSpell, realDesc, realHeal = C_UnitAuras.GetAuraDataByIndex, C_Item.GetItemSpell,
    C_Spell.GetSpellDescription, GetSpellBonusHealing
  local function rk(S, key, rank) for _, r in ipairs(S.info.client) do if r.key == key and r.rank == rank then return r end end end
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

-- Saved settings from before the potion list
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

-- No Playstyles tab, no playstyle commands: Holy Math counts the best playstyle for you
do
  local O = ns.Options
  if not O.frame:IsShown() then SlashCmdList.HOLYMATH("") end
  expect(not O.controls["tab:playstyles"] and not O.panes.playstyles and not ns.Playstyles, "no Playstyles tab")
  printed = {}
  SlashCmdList.HOLYMATH("playstyle")
  expect(not table.concat(printed, " "):find("Renew filler"), "no /hm playstyle")
  O.frame:Hide()
end

-- People reached by group heals: a slider on the Stats tab and /hm set group
do
  local O, db = ns.Options, HolyMathDB.PRIEST
  expect(O.controls.group and O.controls.group.value and (db.settings.groupHits or 5) == 5, "people reached by group heals, 5 to start")
  -- Prayer of Healing heals fewer people: the model's Prayer of Healing filler heals less
  local function poh()
    local S = ns.State()
    return ns.model.Rotation("pohFill", S.st, S.t, S.input.settings).ehps
  end
  ns.MarkDirty()
  local h5 = poh()
  SlashCmdList.HOLYMATH("set group 2")
  local h2 = poh()
  expect(db.settings.groupHits == 2 and h2 < h5, string.format("/hm set group 2: Prayer of Healing filler heals less (%.0f -> %.0f)", h5, h2))
  SlashCmdList.HOLYMATH("set group 9")
  expect(db.settings.groupHits == 2, "... and only takes 1 to 5")
  O.controls.group:SetValue(4)
  expect(db.settings.groupHits == 4, "the Stats tab sets it")
  db.settings.groupHits = 5; ns.MarkDirty()
end

-- Stats hidden out of combat (secret values, as in Alterac Valley): the last good read is kept
do
  local secret = setmetatable({}, { __eq = function() error("compared a secret") end,
                                    __add = function() error("added a secret") end })
  local realSecret, realHeal, realStat = issecretvalue, GetSpellBonusHealing, UnitStat
  ns.MarkDirty()
  local good = ns.State()
  expect(good and not good.st.invalid and good.weights, "a good read first")
  issecretvalue = function(v) return v ~= nil and rawequal(v, secret) end
  GetSpellBonusHealing = function() return secret end
  UnitStat = function(u, i) return secret, secret end
  ns.MarkDirty()
  local S = ns.State()
  expect(S == good and S.held, "hidden stats: the last good read is kept")
  printed = {}
  SlashCmdList.HOLYMATH("show")
  local said = table.concat(printed, "\n")
  expect(said:find("hides your stats here") and said:find("Model:") and not said:find("Could not read"),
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
  expect(O.hpsNote:GetText():find("hides your stats here"), "the window says the game hides them, not \"could not read\"")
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
  O.controls["fight+"].scripts.OnClick(O.controls["fight+"])
  expect(HolyMathDB.PRIEST.settings.fightLength == 150, "fallback + button raises the fight length")
  local cb = O.controls.rot
  cb.scripts.OnClick(cb, "LeftButton")
  expect(HolyMathDB.PRIEST.rotation ~= ns3.model.BEST and ns3.model.BUILTIN_ROTATIONS[HolyMathDB.PRIEST.rotation],
    "fallback: a plain button steps from the best to a built-in")
  O.controls.insp.scripts.OnClick(O.controls.insp)
  expect(HolyMathDB.PRIEST.settings.includeInspiration == false, "fallback toggle turns Inspiration off")
  expect(O.hps.text and O.hps.text:find("HPS"), "fallback window shows the result")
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

-- The Consumables tab: what to eat, drink and use, a row per thing you can have at once
do
  local O, D = ns.Options, ns.ConsumableData
  if not O.frame or not O.frame:IsShown() then O.Toggle() end
  O.ShowTab("consumables")
  local r = O.consResult
  expect(r and r.now > 0 and not O.consWorking, "Consumables tab: worked out on open (" .. tostring(r and r.now) .. " HPS)")
  local shownRows = {}
  for _, row in ipairs(O.consRows) do if row.shown then shownRows[#shownRows + 1] = row.def.name end end
  expect(table.concat(shownRows, ",") == "Flask,Healing elixir,MP5 elixir,Crit elixir,Health elixir,Weapon oil,Food and drink,Beverage,Zanza buff,Potion,Rune",
    "11 rows: flask, four elixirs, weapon oil | food and drink, beverage, Zanza, potion, rune (" .. table.concat(shownRows, ",") .. ")")
  local function rowNamed(n) for _, row in ipairs(O.consRows) do if row.shown and row.def.name == n then return row end end end
  local flask = rowNamed("Flask")
  expect(flask.shown and flask.icons[1].entry and flask.icons[1].entry.it.name == "Flask of Distilled Wisdom"
    and flask.icons[1].entry.d > 0, "flask: Flask of Distilled Wisdom first, worth something")
  -- every row best first, nothing above your level, at most six
  local bad = {}
  for _, row in ipairs(O.consRows) do
    local last
    for _, b in ipairs(row.icons) do
      local e = b.entry
      if e then
        if last and e.d > last + 1e-6 then bad[#bad + 1] = row.def.name .. " out of order" end
        if (e.it.lvl or 1) > 60 then bad[#bad + 1] = e.it.name .. " too high" end
        last = e.d
      end
    end
  end
  expect(#bad == 0, "each row best first, nothing above your level (" .. table.concat(bad, "; ") .. ")")
  -- this character has mana to spare in a 2-minute fight: healing first, and more mana never costs
  local nonneg = true
  -- (a buff: a potion can cost healing, as a Dreamless Sleep Potion's 12 s asleep does here)
  for _, row in ipairs(O.consResult.rows) do
    if row.row ~= "potion" and row.row ~= "rune" then for _, e in ipairs(row.items) do if e.d < -1e-6 then nonneg = false end end end
  end
  expect(rowNamed("Healing elixir").icons[1].entry.it.name == "Greater Cleric's Elixir"
    and rowNamed("Food and drink").icons[1].entry.it.name == "Sage's Tea" and nonneg,
    "Greater Cleric's Elixir and Sage's Tea lead their rows; no buff worth less than none")
  expect(O.consNote.text:find("Level 60") and O.consNote.text:find("HPS now"), "above the rows: level, playstyle, fight (" .. O.consNote.text .. ")")
  -- the potion in your list (Stats tab: Major Mana Potion by default): a gold tick
  local pot = rowNamed("Potion")
  local mm
  for _, b in ipairs(pot.icons) do if b.entry and b.entry.it.name == "Major Mana Potion" then mm = b end end
  expect(mm and mm.entry.worn and mm.tick.shown, "your potion list's Major Mana Potion: ticked")
  mm.scripts.OnEnter(mm)
  local ptip = table.concat(GameTooltip.lines, " | ")
  expect(ptip:find("In your potion list") and ptip:find("HPS"), "its tooltip: what it gives you (" .. ptip .. ")")
  mm.scripts.OnLeave(mm)
  -- hover: the game's tooltip, then what it adds over none
  local fb = flask.icons[1]
  fb.scripts.OnEnter(fb)
  local tip = table.concat(GameTooltip.lines, " | ")
  expect(tip:find("item:13511", 1, true) and tip:find("Holy Math: best for you %(flask%)") and tip:find("Over none")
    and tip:find("HPS"), "hover: the item, then best for you and its worth over none (" .. tip .. ")")
  fb.scripts.OnLeave(fb)
  expect(not GameTooltip.hmTabTip and not GameTooltip.hmTabItem, "... and the mark is gone when you leave")
  -- right-click: its Wowhead page; shift-click: a link in chat
  local shown
  local realShow, realDialogs = StaticPopup_Show, StaticPopupDialogs
  StaticPopupDialogs = {}
  StaticPopup_Show = function(which, text, _, data) shown = { which = which, data = data } end
  fb.scripts.OnClick(fb, "RightButton")
  StaticPopup_Show, StaticPopupDialogs = realShow, realDialogs
  expect(shown and shown.data.url == "https://www.wowhead.com/forever/item=13511", "right-click: its Wowhead page")
  -- only the game's own link goes to chat: one we made up gets SendChatMessage blocked
  local linked
  local realMod, realIns, realInfo, realItem = IsModifiedClick, ChatEdit_InsertLink, GetItemInfo, Item
  local gameLink = "|cffffffff|Hitem:13511::::::::60:::::::|h[Flask of Distilled Wisdom]|h|r"
  local loaded, waiting = false, nil
  IsModifiedClick = function() return true end
  ChatEdit_InsertLink = function(l) linked = l; return true end
  GetItemInfo = function(id) if loaded and id == 13511 then return "Flask of Distilled Wisdom", gameLink end end
  Item = { CreateFromItemID = function(_, id)
    return { ContinueOnItemLoad = function(_, fn) waiting = fn end }
  end }
  fb.scripts.OnClick(fb, "LeftButton")
  expect(linked == nil and waiting, "shift-click before the game has the item: no made-up link, it waits for the item")
  loaded = true; waiting()
  expect(linked == gameLink, "... then the game's own link goes in")
  linked = nil
  fb.scripts.OnClick(fb, "LeftButton")
  expect(linked == gameLink, "shift-click: the game's link in chat")
  IsModifiedClick, ChatEdit_InsertLink, GetItemInfo, Item = realMod, realIns, realInfo, realItem

  -- what you have on: an elixir, a tea (a shared Well Fed buff, told by its amount), an oil
  local realAuras, realEnchant = C_UnitAuras.GetAuraDataByIndex, GetWeaponEnchantInfo
  C_UnitAuras.GetAuraDataByIndex = function(_, i)
    return ({ { name = "Greater Cleric's Elixir", spellId = 1250926 }, { name = "Well Fed", spellId = 1249927, points = { 33 } },
      { name = "Arcane Intellect", spellId = 10157 } })[i]
  end
  GetWeaponEnchantInfo = function() return true, 1800000, 0, 2625 end
  ns.MarkDirty(); O.Refresh(true)
  r = O.consResult
  expect(r.active.elixirHeal and r.active.elixirHeal.name == "Greater Cleric's Elixir"
    and r.active.food and r.active.food.name == "Sunny Tea" and r.active.oil and r.active.oil.name == "Lesser Mana Oil",
    "what you have on: the elixir, the tea by its amount (Sunny Tea), the oil by its enchant")
  local heb
  for _, b in ipairs(rowNamed("Healing elixir").icons) do if b.entry and b.entry.worn then heb = b end end
  expect(heb and heb.entry.it.name == "Greater Cleric's Elixir" and heb.entry.d > 0 and heb.tick.shown,
    "the elixir you have on: in its row, ticked, worth what it gives")
  heb.scripts.OnEnter(heb)
  expect(table.concat(GameTooltip.lines, " "):find("You have it on"), "... and its tooltip says you have it on")
  heb.scripts.OnLeave(heb)
  local sage
  for _, b in ipairs(rowNamed("Food and drink").icons) do if b.entry and b.entry.it.name == "Sage's Tea" then sage = b end end
  sage.scripts.OnEnter(sage)
  local stip = table.concat(GameTooltip.lines, " | ")
  expect(stip:find("In place of Sunny Tea"), "Sage's Tea: in place of the Sunny Tea you have on (" .. stip .. ")")
  sage.scripts.OnLeave(sage)
  -- no lesser healing elixir beside the Cleric's you have on; an MP5 elixir besides it
  local owlB, mageB
  for _, b in ipairs(rowNamed("Healing elixir").icons) do if b.entry and not b.entry.worn then owlB = b; break end end
  expect(not owlB, "the healing elixirs: the lesser ones aren't listed at 60 (Greater Cleric's, on you, beats them)")
  for _, b in ipairs(rowNamed("MP5 elixir").icons) do if b.entry then mageB = b; break end end
  mageB.scripts.OnEnter(mageB)
  expect(not table.concat(GameTooltip.lines, " "):find("In place of"), "an MP5 elixir: on top of the healing one")
  mageB.scripts.OnLeave(mageB)
  -- the crit elixirs: the same 2% crit; Arcane Intellect on you overrides the Owl's intellect, and
  -- no Divine Spirit lets Sages' and Whale's spirit count: they lead, then the Owl, then Mongoose
  local critIcons = rowNamed("Crit elixir").icons
  local critNames = {}
  for i, b in ipairs(critIcons) do if b.entry then critNames[i] = b.entry.it.name end end
  expect(critNames[1] == "Elixir of Sages" and critNames[2] == "Elixir of the Whale" and critNames[3] == "Elixir of the Owl"
    and critNames[4] == "Elixir of the Grizzly" and critNames[5] == "Elixir of the Mongoose" and not critNames[6],
    "crit elixirs: Sages, Whale (spirit counts), Owl (Arcane Intellect on), Grizzly, Mongoose (" .. table.concat(critNames, ", ") .. ")")
  critIcons[3].scripts.OnEnter(critIcons[3])
  local otip = table.concat(GameTooltip.lines, " | ")
  expect(otip:find("Its %+25 intellect isn't counted: your Arcane Intellect overrides it%. Without that buff it would add %+%d"),
    "the Owl's tooltip: its intellect isn't counted, Arcane Intellect is on (" .. otip .. ")")
  critIcons[3].scripts.OnLeave(critIcons[3])
  critIcons[1].scripts.OnEnter(critIcons[1])
  otip = table.concat(GameTooltip.lines, " | ")
  expect(otip:find("Its %+25 spirit is counted: no Divine Spirit on you"), "Sages' tooltip: its spirit counts (" .. otip .. ")")
  critIcons[1].scripts.OnLeave(critIcons[1])
  -- Flask of Natural Aggression: 0 HPS here, its crit only in Hyjal and The Barrow Deeps; its stamina no healing
  local aggB
  for _, b in ipairs(rowNamed("Flask").icons) do if b.entry and b.entry.it.name == "Flask of Natural Aggression" then aggB = b end end
  expect(aggB, "flask: Flask of Natural Aggression listed")
  aggB.scripts.OnEnter(aggB)
  otip = table.concat(GameTooltip.lines, " | ")
  expect(otip:find("In Mount Hyjal, Hyjal Summit and The Barrow Deeps it also gives %+2%% crit") and otip:find("Its %+30 stamina gives no healing"),
    "Natural Aggression's tooltip: its zone crit and its stamina (" .. otip .. ")")
  aggB.scripts.OnLeave(aggB)
  local bev = {}
  for _, b in ipairs(rowNamed("Beverage").icons) do if b.entry then bev[#bev + 1] = b.entry.it.name end end
  expect(table.concat(bev, ",") == "Kreeg's Stout Beatdown,Rumsey Rum Black Label", "beverages: Kreeg's, then Rumsey Black Label (" .. table.concat(bev, ",") .. ")")
  C_UnitAuras.GetAuraDataByIndex, GetWeaponEnchantInfo = realAuras, realEnchant

  -- in combat: the list stays as it is
  local kept = O.consResult
  local realCombat = InCombatLockdown
  InCombatLockdown = function() return true end
  C_UnitAuras.GetAuraDataByIndex = function() return nil end
  O.FillConsumables()
  expect(O.consResult == kept, "in combat: nothing worked out again")
  InCombatLockdown = realCombat
  C_UnitAuras.GetAuraDataByIndex = realAuras
  -- the work runs a few milliseconds a frame in game, and stops when the window closes
  local queue, realAfter = {}, C_Timer.After
  C_Timer.After = function(_, fn) queue[#queue + 1] = fn end
  local clock = 0
  debugprofilestop = function() clock = clock + 3; return clock end
  O.consKey = nil; O.FillConsumables()
  expect(O.consWorking and #queue == 1 and O.consNote.text:find("Updating"), "in game: it starts, and carries on next frame (the old list showing)")
  for _ = 1, 400 do local q = table.remove(queue, 1); if not q then break end; q() end
  expect(not O.consWorking and O.consResult, "... and finishes")
  O.consKey = nil; O.FillConsumables()
  O.frame:Hide()
  local q = table.remove(queue, 1); if q then q() end
  expect(not O.consWorking and O.consKey == nil, "closing the window stops the work")
  debugprofilestop, C_Timer.After = nil, realAfter
  O.frame:Show(); O.ShowTab("consumables")
  expect(not O.consWorking and O.consResult, "... and it's done again when you come back")

  -- Show: Enchants: a row per slot, each over the enchant on your item there
  local realInv = GetInventoryItemLink
  GetInventoryItemLink = function(u, slot)
    if slot == 9 then return "|cff0070dd|Hitem:1009:1884:0:0:0:0:0:0:60:0:0:0:0|h[Bracers]|h|r" end      -- Superior Spirit
    if slot == 16 then return "|cff0070dd|Hitem:1016:8216:0:0:0:0:0:0:60:0:0:0:0|h[Mace]|h|r" end       -- Insight
    return realInv(u, slot)
  end
  local realInvE = GetInventoryItemLink
  -- the Enchants tab: its own tab, beside Consumables, the window taller for it
  local tabNames = {}
  for _, t in ipairs(O.tabs) do tabNames[#tabNames + 1] = t.text or (t.label and t.label.text) or "?" end
  O.ShowTab("enchants"); O.consKey = nil; O.FillConsumables()
  expect(O.tab == "enchants" and #O.tabs == 4 and O.panes.enchants.shown and not O.panes.settings.shown,
    "an Enchants tab of its own (" .. table.concat(tabNames, ", ") .. ")")
  local er = O.consResult
  expect(er and er.view == "enchants" and #O.enchRows == 11 and O.enchRows[1].def.name == "Head" and O.enchRows[1].shown
    and O.enchRows[10].def.name == "Off hand" and O.enchRows[10].shown and not O.enchRows[11].shown and not O.consRows[1].shown,
    "Show Enchants: a slot row each in one column, head to off hand; no Shield for a priest (the Consumables rows hidden)")
  expect(#O.enchRows[1].icons == 3, "... the best three enchants a slot")
  local function erow(n) for _, row in ipairs(O.enchRows) do if row.shown and row.def.name == n then return row end end end
  local wr = erow("Wrist")
  local healing, spirit
  for _, b2 in ipairs(wr.icons) do
    if b2.entry and b2.entry.it.name == "Enchant Bracer - Healing Power" then healing = b2 end
    if b2.entry and b2.entry.it.name == "Enchant Bracer - Superior Spirit" then spirit = b2 end
  end
  expect(spirit and spirit.entry.worn and spirit.tick.shown and healing and healing.entry.d > 0,
    "wrist: the enchant on your bracers ticked; Healing Power over it")
  healing.scripts.OnEnter(healing)
  local et = table.concat(GameTooltip.lines, " | ")
  expect(et:find("In place of Enchant Bracer %- Superior Spirit") and et:find("Holy Math: "), "its tooltip: in place of yours (" .. et .. ")")
  healing.scripts.OnLeave(healing)
  local wp = erow("Weapon")
  expect(wp.icons[1].entry and wp.icons[1].entry.it.proc == "insight" and wp.icons[1].entry.worn,
    "weapon: Insight, on your weapon, first")
  wp.icons[1].scripts.OnEnter(wp.icons[1])
  expect(table.concat(GameTooltip.lines, " "):find("On your item now") and table.concat(GameTooltip.lines, " "):find("Insight: 35%%"),
    "... its tooltip: what it gives you, and how its proc counts")
  wp.icons[1].scripts.OnLeave(wp.icons[1])
  expect(wp.value.text == "on your item", "... and the row says it's the one on your item")
  -- the graph: the weapon's enchants as your spirit changes, Insight's line climbing
  local g = O.consGraph
  expect(g.shown and wp.sel.shown and g.title.text:find("^Weapon enchants") and O.curve and O.curve.row == "weapon",
    "the graph: the weapon's enchants first (" .. tostring(g.title.text) .. ")")
  local ins
  for i, s2 in ipairs(g.series or {}) do if s2.it.proc == "insight" then ins = i end end
  local first, last = ins and g.lines[ins][1], ins and g.lines[ins][#O.curve.xs - 1]
  expect(ins and first.shown and last.shown and last.y2 > first.y1,
    "... a line for Insight, climbing with spirit")
  expect(g.leg[ins].text.text:find("Insight") and g.leg[ins].text.text:find("now") and g.youText.text:find("^You %("),
    "... its legend: what it adds now and where it's the best (" .. tostring(g.leg[ins].text.text) .. "); you marked")
  local all = true
  for i = 1, #g.series do for k = 1, #O.curve.xs - 1 do
    local l = g.lines[i][k]
    if not (l.y1 >= -0.01 and l.y2 >= -0.01 and l.x2 > l.x1) then all = false end
  end end
  expect(all, "... every line inside the plot, left to right")
  expect(#g.series == 3 and not g.leg[3].text.text:find("^$"), "... three enchants at most, as each row shows")
  local labels = 0
  for _, fs in pairs(g.xText) do if fs.text and fs.text ~= "" then labels = labels + 1 end end
  expect(O.curve.xs[#O.curve.xs] >= 1000 and labels >= 3 and labels <= 6,
    "... spirit up to " .. O.curve.xs[#O.curve.xs] .. ", " .. labels .. " numbers under it")
  -- hovering the graph: each enchant at that spirit, best first
  g.plot.scripts.OnEnter(g.plot)
  O.GraphTipAt(500)
  local gt = table.concat(GameTooltip.lines, " | ")
  expect(gt:find("500 spirit") and gt:find("%(best%)") and gt:find("Insight") and g.hover.shown,
    "hovering the graph: a tooltip with each enchant at that spirit (" .. gt .. ")")
  g.plot.scripts.OnLeave(g.plot)
  expect(not g.hover.shown and not g.hovering, "... gone when the mouse leaves")
  -- the whole row picks the slot, the icons still their own
  expect(wr.hit and wp.icons[1].scripts.OnEnter, "a row is a button under its icons")
  wr.hit.scripts.OnClick(wr.hit)
  expect(g.title.text:find("^Wrist enchants") and wr.sel.shown and not wp.sel.shown and O.curve.row == "wrist"
    and HolyMathDB.consumables.graphRow == "wrist", "clicking a slot puts it on the graph (" .. tostring(g.title.text) .. ")")
  O.SelectGraphRow("weapon")
  -- the weapon rows follow what you hold
  local realInstant = C_Item.GetItemInfoInstant
  local held = {}
  C_Item.GetItemInfoInstant = function(link)
    local id = tonumber(link:match("item:(%d+)"))
    if held[id] then return id, "Weapon", "", held[id], 0, 2, 0 end
    return realInstant(link)
  end
  local function shownRows()
    local t = {}
    for _, row in ipairs(O.enchRows) do if row.shown and ({ weapon = 1, twohand = 1, offhand = 1, shield = 1 })[row.def.key] then t[#t + 1] = row.def.name end end
    return table.concat(t, ",")
  end
  held[1016] = "INVTYPE_2HWEAPON"; O.consKey = nil; O.FillConsumables()
  expect(shownRows() == "Two-hand" and g.title.text:find("^Two%-hand"),
    "a two-hander: only the Two-hand row, and it's on the graph (" .. shownRows() .. ")")
  held[1016] = "INVTYPE_WEAPON"; O.consKey = nil; O.FillConsumables()
  expect(shownRows() == "Weapon,Off hand" and g.title.text:find("^Weapon"), "a one-hander: Weapon and Off hand (" .. shownRows() .. ")")
  UnitClass = function() return "Paladin", "PALADIN" end
  expect(O.EnchantRowsShown().shield and O.EnchantRowsShown().offhand, "... a paladin with nothing in the off hand: Shield too")
  GetInventoryItemLink = function(u, slot)
    if slot == 17 then return "|cff0070dd|Hitem:1017:0:0:0:0:0:0:0:60:0:0:0:0|h[Shield]|h|r" end
    return realInvE(u, slot)
  end
  held[1017] = "INVTYPE_SHIELD"
  expect(O.EnchantRowsShown().shield and not O.EnchantRowsShown().offhand, "... with a shield: Shield, not Off hand")
  UnitClass = function() return "Priest", "PRIEST" end
  GetInventoryItemLink = realInvE
  C_Item.GetItemInfoInstant = realInstant
  O.consKey = nil; O.FillConsumables()
  GetInventoryItemLink = realInv
  O.ShowTab("consumables"); O.consKey = nil; O.FillConsumables()
  expect(O.consResult.view == "consumables" and O.consRows[1].def.name == "Flask" and not O.consRows[12].shown
    and not O.enchRows[1].shown and not g.shown, "... and back to Consumables (no slot rows, no graph)")

  -- the bag tooltips' item key: a worn item's random suffix is matched with it
  local GD = ns.GearData
  local sfxItem
  for _, it in ipairs(GD.items) do if it.suffix ~= "" then sfxItem = it; break end end
  local sid = sfxItem.key:match(":(%d+)$")
  expect(ns.LinkKey("|cff1eff00|Hitem:" .. sfxItem.id .. string.rep(":", 12) .. "1:" .. sid .. "|h[x]|h|r") == sfxItem.key
    and ns.LinkKey("|Hitem:" .. sfxItem.id .. string.rep(":", 12) .. "1:999999|h[x]|h") == tostring(sfxItem.id),
    "an item link's key carries its random suffix (" .. sfxItem.key .. ")")
  expect(not (ns.errors and ns.errors.consumables), "no errors on the Consumables tab (" ..
    tostring(ns.errors and ns.errors.consumables and ns.errors.consumables.last) .. ")")
  O.frame:Hide()
end

-- The minimap button: click opens the window, right-click the Consumables tab; a setting hides it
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
  expect(O.frame:IsShown() and O.tab == "consumables", "right-click: the window at the Consumables tab")
  O.ShowTab("settings")
  local c = O.controls.minimap
  expect(c and c.checked == true, "Stats tab: Show the minimap button, on")
  c:SetChecked(false); c.scripts.OnClick(c)
  expect(not b.shown and HolyMathDB.minimap.hide == true, "unticked: the button hides, and stays hidden (saved)")
  c:SetChecked(true); c.scripts.OnClick(c)
  expect(b.shown and not HolyMathDB.minimap.hide, "ticked again: it's back")
  b.scripts.OnEnter(b)
  expect(table.concat(GameTooltip.lines, " "):find("Right%-click"), "hover: what clicking does")
  O.frame:Hide()
end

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
  expect(S and S.weights and S.weights.base.ehps > 0, "paladin: healing per second worked out (" ..
    tostring(S and S.weights and math.floor(S.weights.base.ehps)) .. ")")
  expect(S.rotation == nsP.model.BEST and S.best and #S.best.steps >= 1, "paladin: counted with the best playstyle (" ..
    tostring(S.best and nsP.model.BuildName(S.best)) .. ")")
  expect(S.t.oath and S.t.vigil and S.t.shock and S.t.favor, "paladin: talents read (Oath of Light, Light's Vigil, Holy Shock, Divine Favor)")
  expect(nsP.GearData and nsP.GearData.items and #nsP.GearData.items > 4000, "paladin: the gear data keeps a paladin's items")
  local plate = false
  for _, it in ipairs(nsP.GearData.items) do if it.cls == 2 then plate = true; break end end
  expect(plate, "... plate and shields among them")
  SlashCmdList.HOLYMATH("")
  local O = nsP.Options
  expect(O.frame:IsShown() and O.controls.oath and O.controls.vigil and O.controls.tides and not O.controls.pom
    and not O.controls.insp, "paladin: the Stats tab has the paladin's fight rows")
  local db = HolyMathDB.PALADIN
  local was = db.settings.oathShare
  O.controls["oath-"].scripts.OnClick(O.controls["oath-"])
  expect(math.abs(db.settings.oathShare - (was - 0.1)) < 1e-9, "paladin: the Oath stepper takes 10% off")
  O.controls.vigil:SetValue(3)
  expect(db.settings.vigilHits == 3, "paladin: Light's Vigil's reach is set there")
  SlashCmdList.HOLYMATH("set oath 50")
  expect(math.abs(db.settings.oathShare - 0.5) < 1e-9, "paladin: /hm set oath 50")
  SlashCmdList.HOLYMATH("set vigil 5")
  expect(db.settings.vigilHits == 5, "paladin: /hm set vigil 5")
  O.ShowTab("math")
  local heads = {}
  for _, row in ipairs(O.mathRows or {}) do if row.data and row.data.head then heads[#heads + 1] = row.data.head end end
  local hs = table.concat(heads, " | ")
  expect(hs:find("Your spells") and hs:find("The fight") and hs:find("Flash of Light"), "paladin: the Math tab works it out (" .. hs:sub(1, 120) .. ")")
  O.ShowTab("consumables")
  O.consKey = nil; O.FillConsumables()
  expect(O.consResult and O.consRows[1].def.name == "Flask", "paladin: the Consumables tab fills")
  O.ShowTab("enchants"); O.consKey = nil; O.FillConsumables()
  expect(O.consResult and O.consResult.view == "enchants", "paladin: ... and its enchants")
  O.ShowTab("settings")
  printed = {}
  SlashCmdList.HOLYMATH("show")
  SlashCmdList.HOLYMATH("check")
  SlashCmdList.HOLYMATH("dump")
  local out = table.concat(printed, "\n")
  expect(out:find("healing per second") and out:find("where the numbers come from") and out:find("saved"),
    "paladin: /hm show, check and dump")
  -- tooltips: an item, and a spell (Flash of Light rank 6)
  GameTooltip.lines = {}
  GameTooltip.fakeLink = "|Hitem:1002:0:|h"
  postCalls[0](GameTooltip)
  expect(table.concat(GameTooltip.lines, " "):find("HPS"), "paladin: an item tooltip says what it heals")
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
  expect(S and S.weights and S.weights.base.ehps > 0, tag .. ": healing per second worked out (" ..
    tostring(S and S.weights and math.floor(S.weights.base.ehps)) .. ", " .. tostring(S and S.best and nsP.model.BuildName(S.best)) .. ")")
  expect((S.t.vigil and true or false) == (build.talents["Light's Vigil"] ~= nil), tag .. ": Light's Vigil only with the talent")
  SlashCmdList.HOLYMATH("")
  local O = nsP.Options
  O.ShowTab("math")
  expect(O.mathRows and #O.mathRows > 10, tag .. ": the Math tab")
  O.ShowTab("consumables"); O.consKey = nil; O.FillConsumables()
  expect(O.consResult ~= nil, tag .. ": the Consumables tab")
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
