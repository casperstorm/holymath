--[[ Holy Math - WhatIfUI.lua
     The Math tab's What if: try gear. Find an item by name in the search box (every healing item
     Holy Math knows for your class, up to your level, from Models/GearData.lua), or Shift-click any
     item link (bags, chat) while the Math tab is open, and it goes on in place of what you wear
     (Tooltips.lua ns.ItemSwap: its stats and effects, less those of what it replaces, and the set
     bonuses it completes or breaks, as the item tooltips count them). Models/WhatIf.lua runs your
     fight with them.
       a result line   your HPS now and with the items tried, waiting for mana, the playstyle; Clear
       a search box    and its results under it (hover one: the game's tooltip with Holy Math's line)
       the items tried one line each: what it replaces, its worth on its own and in order (these
                       add up to the change in your HPS); the cross takes it off
     With anything tried, the sheet below gets two columns more (each number with the items, and
     the difference) and, first, the spells the items move most.

     The items tried are kept per character class (HolyMathDB.<CLASS>.whatif), not in profiles.
     Working it out runs in the background (a few ms a frame, never in combat, only while the Math
     tab is open), as the Consumables tab's list does.
]]--

local _, ns = ...
local O = ns.Options
local E = setmetatable({}, { __index = function(_, k) return ns.model and ns.model[k] end })
local function WI() return ns.WhatIf end

local BAR_H, SEARCH_H, LINE_H, MAX_SHOWN, RESULTS = 28, 0, 18, 8, 12
local HEAD_H = 18
local P_linking = false   -- a tried item being linked into chat (not tried again)      -- the tried items' table: its column titles
local QUALITY = { [0] = "9d9d9d", [1] = "ffffff", [2] = "1eff00", [3] = "0070dd", [4] = "a335ee", [5] = "ff8000" }
local SLOT_NAMES = { head = "Head", neck = "Neck", shoulder = "Shoulder", back = "Back", chest = "Chest", wrist = "Wrist",
  hands = "Hands", waist = "Waist", legs = "Legs", feet = "Feet", finger = "Ring", trinket = "Trinket",
  twohand = "Two-hand", mainhand = "Main hand", offhand = "Off hand", wand = "Wand" }

local function db() return ns.db end
local function lines()
  local d = db()
  if type(d.whatif) ~= "table" then d.whatif = {} end
  -- only items now (an earlier version also tried stats, talents and consumables)
  for i = #d.whatif, 1, -1 do if type(d.whatif[i]) ~= "table" or d.whatif[i].kind ~= "gear" then table.remove(d.whatif, i) end end
  return d.whatif
end
O.WhatIfLines = lines

local function onMath() return O.tab == "math" and O.frame and O.frame:IsShown() end

local function f1(v) return string.format("%.1f", v or 0) end
local function signedPct(d, base)
  local s = WI().Signed(d, 1)
  if base and base > 0 and s ~= "0" then s = s .. string.format(" (%s%%)", WI().Signed(100 * d / base, 1)) end
  return s
end
local function colored(d, text)
  if not d or math.abs(d) < 0.05 then return text end
  return (d > 0 and "|cff40ff40" or "|cffff5050") .. text .. "|r"
end
local function worthText(d) return d and colored(d, WI().Signed(d, 1)) or "" end
local function grey(t) return "|cff9d9d9d" .. t .. "|r" end
local function blue(t) return "|cff66bbff" .. t .. "|r" end
local function Vis(f, on) if f then if on then f:Show() else f:Hide() end end end
local function qname(name, q) return "|cff" .. (QUALITY[q or 1] or "ffffff") .. (name or "?") .. "|r" end

local function itemIcon(id)
  local tex = id and C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)
  if not tex and id and GetItemIcon then tex = GetItemIcon(id) end
  return tex or "Interface\\Icons\\INV_Misc_QuestionMark"
end
-- an item data row's link for the game's tooltip (a random suffix in its place)
local function dataLink(it)
  local suffix = it.key:match(":(%d+)$")
  return suffix and ("item:" .. it.id .. "::::::" .. suffix) or ("item:" .. it.id)
end
local function linkName(link)
  if type(link) ~= "string" then return nil end
  local n = link:match("|h%[(.-)%]|h")
  if n then return n end
  local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local ok, name = pcall(function() return info and (info(link)) end)
  return ok and type(name) == "string" and name or nil
end
local function linkQuality(link)
  local col = type(link) == "string" and link:match("^|c%x%x(%x%x%x%x%x%x)")
  for q, c in pairs(QUALITY) do if c == col then return q end end
  return 1
end

---------------------------------------------------------------------------
-- The items tried
---------------------------------------------------------------------------
local function srcOf(c)
  if c.key and ns.GearData and ns.GearData.byKey[c.key] then return { it = ns.GearData.byKey[c.key] } end
  return { link = c.link }
end
local function changed() O.FillMath(O.mathState or ns.State()) end

-- Enchants: the Enchants tab's data (ns.ConsumableData), its row for the item's slot
local ENCH_ROW_OF_LOC = { INVTYPE_HEAD = "head", INVTYPE_NECK = "neck", INVTYPE_SHOULDER = "shoulder",
  INVTYPE_CLOAK = "back", INVTYPE_CHEST = "chest", INVTYPE_ROBE = "chest", INVTYPE_WRIST = "wrist",
  INVTYPE_HAND = "hands", INVTYPE_LEGS = "legs", INVTYPE_FEET = "feet", INVTYPE_WEAPON = "weapon",
  INVTYPE_WEAPONMAINHAND = "weapon", INVTYPE_2HWEAPON = "twohand", INVTYPE_WEAPONOFFHAND = "offhand",
  INVTYPE_HOLDABLE = "offhand", INVTYPE_SHIELD = "shield" }
local ENCH_ROW_OF_SLOT = { head = "head", neck = "neck", shoulder = "shoulder", back = "back", chest = "chest",
  wrist = "wrist", hands = "hands", legs = "legs", feet = "feet", mainhand = "weapon", twohand = "twohand",
  offhand = "offhand" }
local function enchants(row)
  local D = ns.ConsumableData
  return (row and D and D.enchantByRow and D.enchantByRow[row]) or {}
end
local function enchantRow(src)
  local loc
  if src.link and ns.Game and ns.Game.SlotsFor then
    local ok, _, l = pcall(ns.Game.SlotsFor, src.link)
    loc = ok and l or nil
  elseif src.it then
    local info = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if info then
      local ok, _, _, _, l = pcall(info, src.it.id)
      loc = ok and l or nil
    end
  end
  local row = (loc and ENCH_ROW_OF_LOC[loc]) or (src.it and ENCH_ROW_OF_SLOT[src.it.slot])
  return row and #enchants(row) > 0 and row or nil
end
local function enchantById(id, row)
  local D, any = ns.ConsumableData, nil
  for _, e in ipairs(D and D.enchants or {}) do
    if e.id == id then
      if not row or e.row == row then return e end
      any = any or e
    end
  end
  return any
end
local function shortEnchant(n) return (tostring(n or "?"):gsub("^Enchant [^%-]+%- ", "")) end
-- What an enchant on the tried item changes: its stats (and its proc, on average over your fight),
-- less the enchant on what the item replaces, which comes off with it. Without one picked, both
-- items are counted without enchants (yours moves over).
local function enchantDiff(id, row, slots, S)
  local e = id and enchantById(id, row)
  if not (e and S and S.st and S.weights) then return nil end
  local diff = {}
  for k, v in pairs(e.stats or {}) do diff[k] = v end
  local CR = ns.ConsumableRank
  if e.proc and CR and CR.ProcStats then
    local ok, ps = pcall(CR.ProcStats, E, S, e.proc, S.weights.base)
    if ok and ps then for k, v in pairs(ps) do diff[k] = (diff[k] or 0) + v end end
  end
  local ids = O.EnchantIds and O.EnchantIds() or {}
  for _, s in ipairs(slots or {}) do
    local cur = ids[s] and enchantById(ids[s])
    if cur then
      for k, v in pairs(cur.stats or {}) do diff[k] = (diff[k] or 0) - v end
      local inStats = cur.proc and S.st.wornProc and S.st.wornProc[cur.proc]
      if inStats then for k, v in pairs(inStats) do diff[k] = (diff[k] or 0) - v end end
    end
  end
  return diff
end
local function withEnchant(c, S)
  local base = c.swapDiff or c.diff or {}
  c.swapDiff = base
  local ed = c.ench and enchantDiff(c.ench, c.encRow, c.slots, S)
  local d = {}
  for k, v in pairs(base) do d[k] = v end
  for k, v in pairs(ed or {}) do d[k] = (d[k] or 0) + v end
  c.diff = d
end

-- A tried item's link for chat: the game's own when it has it, else made from the item data
local function chatLink(c)
  if type(c.link) == "string" and c.link:find("|H", 1, true) then return c.link end
  local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if info and c.id then
    local ok, _, link = pcall(info, c.link or c.id)
    if ok and type(link) == "string" then return link end
  end
  local body = type(c.link) == "string" and c.link:match("item:[%-%d:]+") or ("item:" .. (c.id or 0))
  return "|cff" .. (QUALITY[c.q or 1] or "ffffff") .. "|H" .. body .. "|h[" .. (c.name or "?") .. "]|h|r"
end
local function linkToChat(c)
  local link = chatLink(c)
  P_linking = true
  local ok, done = false, false
  if type(ChatEdit_InsertLink) == "function" then ok, done = pcall(ChatEdit_InsertLink, link)
  elseif ChatFrameUtil and type(ChatFrameUtil.InsertLink) == "function" then ok, done = pcall(ChatFrameUtil.InsertLink, link) end
  if not (ok and done) and type(ChatFrame_OpenChat) == "function" then pcall(ChatFrame_OpenChat, link) end
  P_linking = false
  return link
end
O.WhatIfChatLink = chatLink

-- An item to try: src = { it = an item data row } or { link = an item link }.
-- the slots a tried item takes: a one-hander tried in place of your two-hander takes only the
-- main hand, though it is compared with the two-hander (and an empty off hand)
local function claimOf(c) return c.claim or c.slots or {} end
function O.WhatIfAddItem(src)
  local L = lines()
  local used = {}
  for _, c in ipairs(L) do for _, s in ipairs(claimOf(c)) do used[s] = true end end
  local sw, why = ns.ItemSwap(src, used)
  if not sw then return O.UI.complain("Holy Math: can't try that (" .. tostring(why) .. ").") end
  if sw.same then return O.UI.complain("Holy Math: you wear that already.") end
  local c = { kind = "gear", key = src.it and src.it.key or nil, link = src.link or (src.it and dataLink(src.it)),
              id = src.it and src.it.id or tonumber((src.link or ""):match("item:(%d+)")),
              name = src.it and src.it.name or linkName(src.link) or "?",
              q = src.it and src.it.q or linkQuality(src.link),
              slots = sw.slots, claim = sw.claim, diff = sw.diff, swapDiff = sw.diff, heal = sw.heal,
              encRow = enchantRow(src),
              overName = sw.over[1] and linkName(sw.over[1]) or nil,
              sets = #sw.sets > 0 and sw.sets or nil, forState = tostring(ns.State()) }
  -- items tried in the same slots before: this one in their place (a two-hander takes both hands)
  local at
  for i = #L, 1, -1 do
    local hit = false
    for _, s in ipairs(claimOf(L[i])) do
      for _, s2 in ipairs(claimOf(c)) do if s == s2 then hit = true end end
    end
    if hit then table.remove(L, i); at = i end
  end
  if at then table.insert(L, at, c); return changed() end
  if #L >= WI().MAX_LINES then
    return O.UI.complain("Holy Math: at most " .. WI().MAX_LINES .. " items. Take one off first.")
  end
  L[#L + 1] = c
  changed()
end
function O.WhatIfAddLink(link)
  if type(link) ~= "string" or not link:find("item:", 1, true) then return end
  O.WhatIfAddItem({ link = link })
end
-- An enchant on tried item i (id; nil: none)
function O.WhatIfSetEnchant(i, id)
  local c = lines()[i]
  if not c then return end
  c.ench = id
  withEnchant(c, ns.State())
  c.forState = nil
  changed()
end
function O.WhatIfRemove(i)
  if lines()[i] then table.remove(lines(), i); changed() end
end
function O.WhatIfClear()
  local L = lines()
  for i = #L, 1, -1 do L[i] = nil end
  changed()
end

-- Your stats, gear or buffs moved: each item's change worked out again with them (same slots).
local function refresh(S)
  local now = tostring(S)
  for _, c in ipairs(lines()) do
    if c.forState ~= now then
      local ok, sw = pcall(ns.ItemSwap, srcOf(c), nil, c.slots)
      if ok and sw then
        c.swapDiff, c.heal, c.sets = sw.diff, sw.heal, #sw.sets > 0 and sw.sets or nil
        if c.encRow == nil then c.encRow = enchantRow(srcOf(c)) end   -- tried before enchants
        withEnchant(c, S)
        c.overName = sw.over[1] and linkName(sw.over[1]) or nil
        c.same = sw.same or nil
      end
      c.forState = now
    end
  end
end

---------------------------------------------------------------------------
-- Working it out, in the background
---------------------------------------------------------------------------
-- the list; with your state, the job's key
local function fingerprint(S, L)
  local parts = {}
  for _, c in ipairs(L) do
    parts[#parts + 1] = (c.key or c.link or "?") .. "@" .. table.concat(c.slots or {}, ",") .. "+" .. tostring(c.ench or "")
  end
  local list = table.concat(parts, "|")
  return tostring(S) .. "|" .. list, list
end

local job
function O.WhatIfNow(S, L, key, listKey)
  if O.wiKey == key then return end            -- working on it, or done
  O.wiKey = key
  local model = ns.model
  local list = {}
  for i, c in ipairs(L) do list[i] = c end      -- as it is now (the saved list may change meanwhile)
  local co = coroutine.create(function()
    local work, why = WI().Work(model, S, list, {}, coroutine.yield)
    if not work then return nil, why end
    if work.count > 0 then
      local S2 = WI().State(model, S, work.total, coroutine.yield)
      local ok, rows2 = pcall(model.MathPage, S2)
      work.S2, work.rows2 = S2, ok and rows2 or nil
    end
    return work
  end)
  job = co
  O.wiWorking = true
  local function step()
    if job ~= co then return end
    if InCombatLockdown and InCombatLockdown() then
      if C_Timer and C_Timer.After then C_Timer.After(1, step) end
      return
    end
    -- the window closed or another tab: stop, and start again when the tab is back
    if not onMath() then
      job, O.wiWorking, O.wiKey = nil, false, nil
      return
    end
    local t0 = debugprofilestop and debugprofilestop()
    while true do
      local ok, res, why = coroutine.resume(co)
      if not ok or coroutine.status(co) == "dead" then
        job, O.wiWorking = nil, false
        if ok then O.wiResult = { key = key, listKey = listKey, work = res, why = why }
        else
          O.wiResult = { key = key, listKey = listKey, why = "could not work it out" }
          if ns.LogError then ns.LogError("whatif", res) end
        end
        if not O.wiFilling and onMath() then O.FillMath(O.mathState) end
        return
      end
      if t0 and debugprofilestop() - t0 > 10 then break end
    end
    if C_Timer and C_Timer.After then C_Timer.After(0, step) else step() end
  end
  if C_Timer and C_Timer.After then C_Timer.After(0, step) else step() end
end

---------------------------------------------------------------------------
-- Search
---------------------------------------------------------------------------
-- Items whose name has the text in it, up to your level, for your faction: highest level first.
function O.WhatIfSearch(text)
  local D, S = ns.GearData, O.mathState
  local q = type(text) == "string" and text:lower():gsub("^%s+", ""):gsub("%s+$", "") or ""
  if not (D and D.items) or #q < 2 then return {} end
  local level = S and S.st and S.st.level or 60
  local side = UnitFactionGroup and UnitFactionGroup("player")
  local out = {}
  for _, it in ipairs(D.items) do
    if it.lvl <= level and (not side or (side == "Alliance" and it.A) or (side == "Horde" and it.H) or (side ~= "Alliance" and side ~= "Horde"))
      and it.name:lower():find(q, 1, true) then
      out[#out + 1] = it
    end
  end
  table.sort(out, function(a, b)
    if a.lvl ~= b.lvl then return a.lvl > b.lvl end
    if a.q ~= b.q then return a.q > b.q end
    return a.name < b.name
  end)
  for i = #out, RESULTS + 1, -1 do out[i] = nil end
  return out
end

---------------------------------------------------------------------------
-- The panel
---------------------------------------------------------------------------
local P = {}            -- its widgets
O.wiPanel = P

local function text(parent, font, x, y, w, justify)
  local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
  fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  if w then fs:SetWidth(w) end
  if fs.SetJustifyH then fs:SetJustifyH(justify or "LEFT") end
  if fs.SetWordWrap then fs:SetWordWrap(false) end
  return fs
end
local function itemTip(owner, link, extra)
  if not GameTooltip then return end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  if link and GameTooltip.SetHyperlink then pcall(GameTooltip.SetHyperlink, GameTooltip, link) end
  if extra then extra(GameTooltip) end
  GameTooltip:Show()
end
local function hideTip() if GameTooltip then GameTooltip:Hide() end end

-- A drop-down box over the table: on top of it, and opaque (a tooltip's backdrop is see-through)
local function solidBox(box, f)
  if box.SetFrameStrata then box:SetFrameStrata("DIALOG") end
  if box.SetFrameLevel and f.GetFrameLevel then box:SetFrameLevel((f:GetFrameLevel() or 0) + 50) end
  if box.SetBackdropColor then pcall(box.SetBackdropColor, box, 0.04, 0.04, 0.06, 1) end
  local bg = box.CreateTexture and box:CreateTexture(nil, "BACKGROUND", nil, -8)
  if bg then
    if bg.SetColorTexture then bg:SetColorTexture(0.04, 0.04, 0.06, 1)
    elseif bg.SetTexture then bg:SetTexture("Interface\\Buttons\\WHITE8x8"); if bg.SetVertexColor then bg:SetVertexColor(0.04, 0.04, 0.06, 1) end end
    bg:SetPoint("TOPLEFT", box, "TOPLEFT", 3, -3)
    bg:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -3, 3)
  end
  box.solid = bg
end

local function showResults(list)
  P.found = list
  for i = 1, RESULTS do
    local b, it = P.results[i], list[i]
    if it then
      b.it = it
      if b.icon then b.icon:SetTexture(itemIcon(it.id)) end
      b.name:SetText(qname(it.name, it.q))
      b.what:SetText(grey((SLOT_NAMES[it.slot] or it.slot) .. ", level " .. it.lvl))
      b:Show()
    else
      b.it = nil
      b:Hide()
    end
  end
  local n = math.min(#list, RESULTS)
  P.resultBox:SetHeight(n * LINE_H + 8)
  Vis(P.resultBox, n > 0)
end
function O.WhatIfSearchText(t)
  showResults(O.WhatIfSearch(t))
end

local function buildSearch(f, W)
  local eb = O.UI.try("EditBox", f, "InputBoxTemplate") or CreateFrame("EditBox", nil, f)
  eb:SetSize(300, 20)
  eb:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -4)
  if eb.SetAutoFocus then eb:SetAutoFocus(false) end
  if eb.SetFontObject then eb:SetFontObject("GameFontHighlightSmall") end
  if eb.SetMaxLetters then eb:SetMaxLetters(60) end
  P.search = eb
  local hint = text(eb, "GameFontDisableSmall", 4, -4, 290)
  hint:SetText("Try gear: search items, or Shift-click one")
  P.searchHint = hint
  eb:SetScript("OnTextChanged", function(self)
    local t = self:GetText() or ""
    Vis(hint, t == "")
    O.WhatIfSearchText(t)
  end)
  eb:SetScript("OnEscapePressed", function(self) self:SetText(""); if self.ClearFocus then self:ClearFocus() end end)
  eb:SetScript("OnEnterPressed", function(self)
    local it = P.found and P.found[1]
    if it then self:SetText(""); O.WhatIfAddItem({ it = it }) end
    if self.ClearFocus then self:ClearFocus() end
  end)
  -- the results, over the sheet under the box
  local box = O.UI.try("Frame", f, "TooltipBackdropTemplate") or CreateFrame("Frame", nil, f)
  box:SetPoint("TOPLEFT", eb, "BOTTOMLEFT", -6, -2)
  box:SetSize(360, LINE_H)
  solidBox(box, f)
  box:Hide()
  P.resultBox, P.results = box, {}
  for i = 1, RESULTS do
    local b = CreateFrame("Button", nil, box)
    b:SetSize(348, LINE_H)
    b:SetPoint("TOPLEFT", box, "TOPLEFT", 6, -4 - (i - 1) * LINE_H)
    local ic = b:CreateTexture(nil, "ARTWORK")
    if ic then ic:SetSize(16, 16); ic:SetPoint("TOPLEFT", b, "TOPLEFT", 0, -1) end
    b.icon = ic
    b.name = text(b, "GameFontHighlightSmall", 20, -3, 210)
    b.what = text(b, "GameFontHighlightSmall", 232, -3, 116, "RIGHT")
    if b.SetHighlightTexture then pcall(b.SetHighlightTexture, b, "Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD") end
    b:SetScript("OnClick", function(self)
      if not self.it then return end
      local it = self.it
      eb:SetText("")
      if eb.ClearFocus then eb:ClearFocus() end
      O.WhatIfAddItem({ it = it })
    end)
    b:SetScript("OnEnter", function(self) if self.it then itemTip(self, dataLink(self.it)) end end)
    b:SetScript("OnLeave", hideTip)
    P.results[i] = b
  end
end

-- The tried items' table: columns (x inside a row, width), as the sheet's own
local TABLE_Y = -(BAR_H + SEARCH_H + 4)
local function cols(RW)
  return { name = { 22, 232 }, over = { 258, RW - 258 - 200 }, alone = { RW - 196, 80 }, order = { RW - 110, 80 } }
end
local function buildTable(f, W)
  local RW = W - 8
  local inset
  local ok, fr = pcall(CreateFrame, "Frame", nil, f, "InsetFrameTemplate")
  inset = ok and fr or CreateFrame("Frame", nil, f)
  inset:SetPoint("TOPLEFT", f, "TOPLEFT", -4, TABLE_Y)
  inset:SetSize(W + 8, HEAD_H + 6)
  P.inset = inset
  local C = cols(RW)
  P.heads = {}
  for _, h in ipairs({ { "Item", "name", "LEFT" }, { "In place of", "over", "LEFT" },
                       { "On its own", "alone", "RIGHT", "Your HPS with only this item on." },
                       { "In order", "order", "RIGHT", "What it adds after the items above it. These add up to the total." } }) do
    local c = C[h[2]]
    local fs = text(f, "GameFontNormalSmall", 4 + c[1], TABLE_Y - 5, c[2], h[3])
    fs:SetText(h[1])
    P.heads[#P.heads + 1] = fs
    if h[4] then
      local hv = CreateFrame("Frame", nil, f)
      hv:SetPoint("TOPLEFT", f, "TOPLEFT", 4 + c[1], TABLE_Y - 2)
      hv:SetSize(c[2], HEAD_H - 2)
      if hv.EnableMouse then hv:EnableMouse(true) end
      O.UI.Tip(hv, h[1], h[4])
      P.heads[#P.heads + 1] = hv
    end
  end
  local under = O.UI.Flat(f, "BORDER", 1, 0.82, 0, 0.35)
  if under then
    under:SetSize(RW, 1)
    under:SetPoint("TOPLEFT", f, "TOPLEFT", 4, TABLE_Y - HEAD_H)
    P.heads[#P.heads + 1] = under
  end
end
-- The enchant menu: tried item i's slot's enchants, best first, each with what it adds on its own
local function buildEnchantMenu(f)
  local box = O.UI.try("Frame", f, "TooltipBackdropTemplate") or CreateFrame("Frame", nil, f)
  box:SetSize(280, LINE_H)
  solidBox(box, f)
  box:Hide()
  box.buttons = {}
  P.encBox = box
  return box
end
local function encButton(i)
  local box = P.encBox
  if box.buttons[i] then return box.buttons[i] end
  local b = CreateFrame("Button", nil, box)
  b:SetSize(268, LINE_H)
  b:SetPoint("TOPLEFT", box, "TOPLEFT", 6, -4 - (i - 1) * LINE_H)
  b.name = text(b, "GameFontHighlightSmall", 2, -3, 196)
  b.what = text(b, "GameFontHighlightSmall", 200, -3, 66, "RIGHT")
  if b.SetHighlightTexture then pcall(b.SetHighlightTexture, b, "Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD") end
  b:SetScript("OnClick", function(self)
    box:Hide()
    O.WhatIfSetEnchant(box.index, self.ench)
  end)
  b:SetScript("OnEnter", function(self)
    local e = self.ench and enchantById(self.ench, box.row)
    if not (e and GameTooltip) then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if (e.item or 0) > 0 and GameTooltip.SetHyperlink then pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. e.item)
    else GameTooltip:SetText(e.name, 1, 1, 1) end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", hideTip)
  box.buttons[i] = b
  return b
end
-- Open (or close) the menu for tried item i under its +
function O.WhatIfEnchantMenu(i, anchor)
  local box, c, S = P.encBox, lines()[i], ns.State()
  if not (box and c and c.encRow and S and S.weights) then return end
  if box:IsShown() and box.index == i then box:Hide(); return end
  local list = {}
  for _, e in ipairs(enchants(c.encRow)) do
    local diff = enchantDiff(e.id, c.encRow, c.slots, S) or {}
    local ok, d = pcall(E.ConsumableCompare, S.rotation, S.st, S.input, diff, S.weights.base)
    list[#list + 1] = { e = e, d = ok and d or nil }
  end
  table.sort(list, function(a, b)
    if (a.d or -1e9) ~= (b.d or -1e9) then return (a.d or -1e9) > (b.d or -1e9) end
    return a.e.id < b.e.id
  end)
  if c.ench then table.insert(list, 1, { none = true }) end
  box.index, box.row = i, c.encRow
  for n = 1, math.max(#list, #box.buttons) do
    local x = list[n]
    if x then
      local b = encButton(n)
      b.ench = x.e and x.e.id or nil
      if x.none then
        b.name:SetText(grey("No enchant"))
        b.what:SetText("")
      else
        local mine = c.ench == x.e.id
        b.name:SetText((mine and "|cff1eff00" or "|cffffffff") .. shortEnchant(x.e.name) .. "|r")
        b.what:SetText(x.d and worthText(x.d) or "")
      end
      b:Show()
    elseif box.buttons[n] then
      box.buttons[n]:Hide()
    end
  end
  box:SetHeight(#list * LINE_H + 8)
  if box.ClearAllPoints then box:ClearAllPoints() end
  box:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", -6, -2)
  box:Show()
end

local function lineRow(i)
  if P.rows[i] then return P.rows[i] end
  local f = P.frame
  local RW = P.W - 8
  local C = cols(RW)
  local r = CreateFrame("Button", nil, f)
  r:SetSize(RW, LINE_H)
  r:SetPoint("TOPLEFT", f, "TOPLEFT", 4, TABLE_Y - HEAD_H - 2 - (i - 1) * LINE_H)
  if i % 2 == 0 then
    local st = O.UI.Flat(r, "BACKGROUND", 1, 1, 1, 0.04)
    if st then st:SetAllPoints(r) end
  end
  local hl = O.UI.Flat(r, "HIGHLIGHT", 1, 1, 1, 0.08)
  if hl then hl:SetAllPoints(r) end
  local ic = r:CreateTexture(nil, "ARTWORK")
  if ic then ic:SetSize(16, 16); ic:SetPoint("TOPLEFT", r, "TOPLEFT", 2, -1) end
  r.icon = ic
  r.name = text(r, "GameFontHighlightSmall", C.name[1], -3, C.name[2])
  r.over = text(r, "GameFontHighlightSmall", C.over[1], -3, C.over[2])
  r.alone = text(r, "GameFontHighlightSmall", C.alone[1], -3, C.alone[2], "RIGHT")
  r.order = text(r, "GameFontHighlightSmall", C.order[1], -3, C.order[2], "RIGHT")
  r:SetScript("OnEnter", function(self)
    local c = lines()[self.index]
    if not c then return end
    itemTip(self, c.link, function(tt)
      if self.l and self.l.d then
        tt:AddLine(" ")
        tt:AddLine("What if: on its own " .. signedPct(self.l.d, self.base) .. " HPS, in order " ..
          signedPct(self.l.dOrder, self.base) .. " HPS", 0.4, 0.73, 1, true)
      end
    end)
  end)
  r:SetScript("OnLeave", hideTip)
  -- Shift-click: the item into chat
  r:SetScript("OnClick", function(self)
    local c = lines()[self.index]
    if c and IsShiftKeyDown and IsShiftKeyDown() then linkToChat(c) end
  end)
  -- +: an enchant on it (when its slot takes one)
  local plus = CreateFrame("Button", nil, r)
  plus:SetSize(14, 14)
  plus:SetPoint("TOPLEFT", r, "TOPLEFT", C.name[1] + C.name[2] - 14, -2)
  if plus.SetNormalTexture then pcall(plus.SetNormalTexture, plus, "Interface\\Buttons\\UI-PlusButton-Up") end
  if plus.SetPushedTexture then pcall(plus.SetPushedTexture, plus, "Interface\\Buttons\\UI-PlusButton-Down") end
  if plus.SetHighlightTexture then pcall(plus.SetHighlightTexture, plus, "Interface\\Buttons\\UI-PlusButton-Hilight", "ADD") end
  plus:SetScript("OnClick", function(self) O.WhatIfEnchantMenu(r.index, self) end)
  O.UI.Tip(plus, "Enchant", "Put an enchant on it, in place of yours.")
  r.plus = plus
  local x = CreateFrame("Button", nil, r)
  x:SetSize(14, 14)
  x:SetPoint("TOPLEFT", r, "TOPLEFT", RW - 18, -2)
  if x.SetNormalTexture then pcall(x.SetNormalTexture, x, "Interface\\Buttons\\UI-StopButton") end
  if x.SetHighlightTexture then pcall(x.SetHighlightTexture, x, "Interface\\Buttons\\ButtonHilight-Square", "ADD") end
  x:SetScript("OnClick", function() O.WhatIfRemove(r.index) end)
  O.UI.Tip(x, "Take it off", "Take this item out of the What if.")
  r.remove = x
  P.rows[i] = r
  return r
end

-- The panel: x, y on the pane, w wide. Returns its height.
function O.BuildWhatIfPanel(pane, x, y, w)
  if not WI() then return 0 end
  local f = CreateFrame("Frame", nil, pane)
  f:SetPoint("TOPLEFT", pane, "TOPLEFT", x, y)
  f:SetSize(w, BAR_H + SEARCH_H)
  P.frame, P.W, P.rows = f, w, {}
  -- no label: the search box's hint says what it is
  local HX = 8 + 300 + 12
  P.hps = text(f, "GameFontHighlight", HX, -8, w - HX - 80, "RIGHT")
  P.clear = O.UI.Button(f, "Clear", 70, 22, function() O.WhatIfClear() end)
  P.clear:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -1)
  O.UI.Tip(P.clear, "Clear", "Take every item off.")
  local hover = CreateFrame("Frame", nil, f)
  hover:SetPoint("TOPLEFT", f, "TOPLEFT", HX, 0)
  hover:SetSize(w - HX - 80, BAR_H)
  if hover.EnableMouse then hover:EnableMouse(true) end
  hover:SetScript("OnEnter", function(self)
    local res = O.wiShown
    local work = res and res.work
    if not GameTooltip then return end
    if res and not work then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText("Try gear", 1, 1, 1)
      GameTooltip:AddLine(tostring(res.why or "?"), 1, 0.31, 0.31, true)
      GameTooltip:Show()
      return
    end
    if not (work and work.count > 0) then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Try gear", 1, 1, 1)
    local parts = { f1(work.base.ehps) }
    for _, l in ipairs(work.lines) do if l.dOrder then parts[#parts + 1] = WI().Signed(l.dOrder, 1) end end
    GameTooltip:AddLine(table.concat(parts, " ") .. " = " .. f1(work.total.ehps) .. " HPS", 1, 1, 1, true)
    GameTooltip:AddLine(string.format("Waiting for mana: %s s to %s s", f1(WI().Waiting(work.base)), f1(WI().Waiting(work.total))), 0.62, 0.62, 0.62)
    if work.total.name ~= work.base.name then GameTooltip:AddLine("Playstyle: " .. tostring(work.total.name), 0.62, 0.62, 0.62) end
    GameTooltip:Show()
  end)
  hover:SetScript("OnLeave", hideTip)
  P.barHover = hover
  buildSearch(f, w)
  buildTable(f, w)
  buildEnchantMenu(f)
  -- Shift-click an item link while the Math tab is open: try it
  local function onLink(link)
    if P_linking or not (onMath() and P.frame:IsShown()) then return end
    local active = ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow()
    if active and not (P.search.HasFocus and P.search:HasFocus()) then return end   -- typing in chat: the link goes there
    O.WhatIfAddLink(link)
  end
  if hooksecurefunc then
    if type(ChatEdit_InsertLink) == "function" then hooksecurefunc("ChatEdit_InsertLink", onLink)
    elseif ChatFrameUtil and type(ChatFrameUtil.InsertLink) == "function" then hooksecurefunc(ChatFrameUtil, "InsertLink", onLink) end
  end
  return BAR_H + SEARCH_H
end

-- The panel filled in from the list and the result shown (res: nil while working).
local function fillPanel(S, res)
  if not P.frame then return end
  local L = lines()
  local work = res and res.work
  O.wiShown = res
  Vis(P.clear, #L > 0)
  local shown = math.min(#L, MAX_SHOWN)
  local h = BAR_H + SEARCH_H + (shown > 0 and (4 + HEAD_H + 2 + shown * LINE_H + 4) or 0)
  Vis(P.inset, shown > 0)
  if P.inset then P.inset:SetHeight(HEAD_H + 2 + shown * LINE_H + 4) end
  for _, hd in ipairs(P.heads or {}) do Vis(hd, shown > 0) end
  P.frame:SetHeight(h)
  O.PlaceSheet(h)
  local base = S.weights.base.ehps
  if #L == 0 then
    P.hps:SetText("")
    if P.encBox then P.encBox:Hide() end
  elseif not res then
    P.hps:SetText(f1(base) .. grey((InCombatLockdown and InCombatLockdown()) and " to ... after the fight" or " to ..."))
  elseif not work then
    P.hps:SetText(f1(base) .. " HPS  |cffff5050could not work it out|r")
  else
    local d = work.total.ehps - work.base.ehps
    P.hps:SetText(f1(work.base.ehps) .. grey(" to ") .. blue(f1(work.total.ehps) .. " HPS") .. "  " ..
      colored(d, signedPct(d, work.base.ehps)))
  end
  local bEhps = work and work.base.ehps or base
  for i = 1, math.max(#L, #P.rows) do
    local c = L[i]
    if c and i <= MAX_SHOWN then
      local r = lineRow(i)
      local l = work and work.lines[i]
      r.index, r.l, r.base = i, l, bEhps
      if r.icon then r.icon:SetTexture(itemIcon(c.id)) end
      local e = c.ench and enchantById(c.ench, c.encRow)
      r.name:SetText(qname(c.name, c.q) .. (e and ("|cff1eff00 + " .. shortEnchant(e.name) .. "|r") or ""))
      if r.plus then
        Vis(r.plus, c.encRow ~= nil)
        local sw = r.name.GetStringWidth and r.name:GetStringWidth() or nil
        local C = cols(P.W - 8)
        local px = C.name[1] + math.min((sw or (C.name[2] - 18)) + 4, C.name[2] - 14)
        if r.plus.ClearAllPoints then r.plus:ClearAllPoints() end
        r.plus:SetPoint("TOPLEFT", r, "TOPLEFT", px, -2)
      end
      local setText = ""
      for _, sc in ipairs(c.sets or {}) do
        setText = setText .. string.format(", %s %s %d", sc.gained and "completes" or "breaks", sc.name, sc.n)
      end
      local where = c.overName or grey("empty slot")
      -- a one-hander in place of your two-hander: say the off hand is empty, unless one is tried too
      if c.claim and #c.slots > #c.claim then
        local offTried = false
        for _, x in ipairs(L) do
          for _, s in ipairs(claimOf(x)) do if s == 17 then offTried = true end end
        end
        if not offTried then where = where .. grey(", off hand empty") end
      end
      r.over:SetText(where .. grey(setText))
      r.alone:SetText(l and l.d and worthText(l.d) or grey("..."))
      r.order:SetText(l and l.dOrder and worthText(l.dOrder) or "")
      r:Show(); r.remove:Show()
    elseif P.rows[i] then
      P.rows[i]:Hide(); P.rows[i].remove:Hide()
    end
  end
end

---------------------------------------------------------------------------
-- The sheet: every number with the items, beside yours
---------------------------------------------------------------------------
-- Rows before the sheet's (none now), each sheet row's number with the items, and whether the
-- sheet shows the What if and Change columns. Fills the panel too.
function O.WhatIfRows(S, rows)
  local out = {}
  local ok = WI() and S and S.weights and S.st and not S.st.invalid
  if P.frame then Vis(P.frame, ok and true or false) end
  if not ok then
    if P.frame then O.PlaceSheet(0) end
    return out, nil, false
  end
  local L = lines()
  if #L == 0 then
    fillPanel(S, nil)
    return out, nil, false
  end
  if not (InCombatLockdown and InCombatLockdown()) then refresh(S) end
  local key, listKey = fingerprint(S, L)
  local res = O.wiResult and O.wiResult.key == key and O.wiResult or nil
  if not res and onMath() then
    O.wiFilling = true
    O.WhatIfNow(S, L, key, listKey)
    O.wiFilling = false
    res = O.wiResult and O.wiResult.key == key and O.wiResult or nil   -- done at once (a fast client)
  end
  -- your stats moved (a buff, a tick) but not the list: the last numbers stay up while it works again
  if not res and O.wiResult and O.wiResult.listKey == listKey and O.wiResult.work then res = O.wiResult end
  fillPanel(S, res)
  local values
  if res and res.work and res.work.count > 0 then
    if res.work.rows2 then values = WI().SheetValues(rows, res.work.rows2) end
  end
  return out, values, true
end
