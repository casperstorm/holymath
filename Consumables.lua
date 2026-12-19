--[[ Holy Math - Consumables.lua
     The Consumables tab: what to eat, drink and use for the most healing, worked out for your
     character as it is (level, talents, stats, the playstyle Holy Math counts you as, the fight
     on the Stats tab) by Models/ConsumableRank.lua. A row per thing you can have at once
     (one flask; a healing, an MP5, a crit and a health elixir; one weapon oil; one food or drink; a beverage; a Zanza
     buff; a potion; a rune), laid out as KeystoneLoot's
     loot window:

       Level 60, Renew filler, 120 s fight.
       +--------------------------------------------------------------------------+
       | [icon] Flask            [best][2nd]...   | [icon] Food        [best]...  |
       | [icon] Healing elixir   [best][2nd]...   | [icon] Food and drink [best]...|
       +--------------------------------------------------------------------------+

     The first is the best for you. A gold tick: you have it on (a potion or rune: it's in
     your potion list on the Stats tab; an enchant: it's on your item); a white one: it's in
     your bags. The Enchants tab (this file's too, on the same pane): a row per slot in one column, its
     best three enchants and what the best adds over the one on your item there; beside it,
     a graph of one slot's enchants (the row clicked, the weapon at first) as your spirit
     changes up to 1000, each over no enchant, with where each is the best (CR.EnchantCurve)
     and a tooltip with each at the spirit under the cursor:

       +-------------------------------------+-------------------------------------+
       | [icon] Head     [best][2nd][3rd] +x | Weapon enchants as your spirit ...  |
       | [icon] Neck     ...                 |   HPS |      /  Insight              |
       | ...                                 |       |-----/----- Revelation       |
       | [icon] Shield   ...                 |       +--------- spirit             |
       +-------------------------------------+-------------------------------------+
]]--

local ADDON, ns = ...
local O = ns.Options
local U

local W = 836                         -- the tab's width inside the margins
local GAP = 12
local COL_W = math.floor((W - GAP) / 2)
local ROW_H, ICON, ROW_ICON = 44, 34, 28
local LABEL_W = 98
local ROWS_TOP = -90
local ICONS = 7                       -- per row: the best, then the next best
local ICON_STEP = ICON + 5
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local EMPTY = "Interface\\PaperDoll\\UI-Backpack-EmptySlot"
local TICK = "Interface\\RaidFrame\\ReadyCheck-Ready"

-- one row per thing you can have at once, two columns
local ROWS = {
  { key = "flask", name = "Flask" },
  { key = "elixirHeal", name = "Healing elixir" },
  { key = "elixirMp5", name = "MP5 elixir" },
  { key = "elixirCrit", name = "Crit elixir" },
  { key = "elixirHealth", name = "Health elixir" },
  { key = "oil", name = "Weapon oil" },
  { key = "food", name = "Food and drink" },
  { key = "rum", name = "Beverage" },
  { key = "zanza", name = "Zanza buff" },
  { key = "potion", name = "Potion" },
  { key = "rune", name = "Rune" },
}
local PER_COL = 6
O.CONS_ROWS = ROWS
-- enchants: a row per slot (shoulders and back have none for a healer yet)
local ENCHANT_ROWS = {
  { key = "head", name = "Head", inv = "HeadSlot" },
  { key = "neck", name = "Neck", inv = "NeckSlot" },
  { key = "chest", name = "Chest", inv = "ChestSlot" },
  { key = "wrist", name = "Wrist", inv = "WristSlot" },
  { key = "hands", name = "Hands", inv = "HandsSlot" },
  { key = "legs", name = "Legs", inv = "LegsSlot" },
  { key = "feet", name = "Feet", inv = "FeetSlot" },
  { key = "weapon", name = "Weapon", inv = "MainHandSlot" },
  { key = "twohand", name = "Two-hand", inv = "MainHandSlot" },
  { key = "offhand", name = "Off hand", inv = "SecondaryHandSlot" },
  { key = "shield", name = "Shield", inv = "SecondaryHandSlot" },
}
O.ENCHANT_ROWS = ENCHANT_ROWS
-- the Enchants view: one column of slots on the left, the best three of each, and on the
-- right a graph of one slot's enchants as your spirit changes
local E_ROW_H, E_ICON, E_ROW_ICON, E_ICONS, E_LABEL_W = 34, 28, 22, 3, 92
local GRAPH_H = #ENCHANT_ROWS * E_ROW_H
local GRAPH_SERIES = 3                 -- as many as each row shows
local PL, PR, PT, PB, LEG_LINE = 40, 12, 40, 34, 14
local PW = COL_W - PL - PR
local PH = GRAPH_H - PT - PB - GRAPH_SERIES * LEG_LINE - 8
-- the lines' colours: the game's gold, then its green, blue, purple and orange
local SERIES_COLORS = { { 1, 0.82, 0 }, { 0.12, 0.85, 0.12 }, { 0.25, 0.6, 1 }, { 0.75, 0.45, 1 }, { 1, 0.5, 0 } }
local YOU_COLOR = { 0.40, 0.73, 1.00 }
-- the window's height for each of the two tabs (Options.lua O.ShowTab)
function O.ConsHeight()
  if O.ConsumablesView and O.ConsumablesView() == "enchants" then return -ROWS_TOP + GRAPH_H + 73 end
  return -ROWS_TOP + PER_COL * ROW_H + 73
end
local SLOT_TEXTURE = { HeadSlot = "Head", NeckSlot = "Neck", ChestSlot = "Chest", WristSlot = "Wrists",
  HandsSlot = "Hands", LegsSlot = "Legs", FeetSlot = "Feet", MainHandSlot = "MainHand", SecondaryHandSlot = "SecondaryHand" }
local function slotIcon(inv)
  if GetInventorySlotInfo then
    local ok, _, tex = pcall(GetInventorySlotInfo, inv)
    if ok and tex then return tex end
  end
  return "Interface\\PaperDoll\\UI-PaperDoll-Slot-" .. (SLOT_TEXTURE[inv] or "Chest")
end
-- which tab this is: Enchants or Consumables (both are this file's, on one pane)
local function view()
  HolyMathDB.consumables = type(HolyMathDB.consumables) == "table" and HolyMathDB.consumables or {}
  return O.tab == "enchants" and "enchants" or "consumables"
end
local function onTab() return O.tab == "consumables" or O.tab == "enchants" end
O.OnConsumablesTab = onTab
O.ConsumablesView = view
local QUALITY = { [0] = "9d9d9d", [1] = "ffffff", [2] = "1eff00", [3] = "0070dd", [4] = "a335ee", [5] = "ff8000" }

local function data() return ns.ConsumableData end
local function rank() return ns.ConsumableRank end

local function spellIcon(id)
  local tex = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)
  if not tex and GetSpellTexture then tex = GetSpellTexture(id) end
  return tex or QUESTION
end
local function itemIcon(id)
  local tex = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)
  if not tex and GetItemIcon then tex = GetItemIcon(id) end
  return tex or QUESTION
end

-- in your bags or bank
local function inBags(id)
  local count = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id, true)) or (GetItemCount and GetItemCount(id, true))
  return (count or 0) > 0
end

---------------------------------------------------------------------------
-- What you have on: your buffs, and your weapon's temporary enchant
---------------------------------------------------------------------------
local function plain(v)
  if v == nil or (issecretvalue and issecretvalue(v)) then return nil end
  return v
end

-- { { id = spell id, amount = its first value or nil } ... }
function O.ConsumableAuras()
  local out = {}
  local get = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
  for i = 1, 40 do
    local id, amount
    if get then
      local ok, a = pcall(get, "player", i, "HELPFUL")
      if not ok or type(a) ~= "table" then break end
      id = plain(a.spellId)
      local p = type(a.points) == "table" and plain(a.points[1]) or nil
      amount = type(p) == "number" and p or nil
    elseif UnitBuff then
      local ok, name, _, _, _, _, _, _, _, _, sid = pcall(UnitBuff, "player", i)
      if not ok or not name then break end
      id = plain(sid)
    else
      break
    end
    if type(id) == "number" then out[#out + 1] = { id = id, amount = amount } end
  end
  return out
end

function O.ConsumableOil()
  if not GetWeaponEnchantInfo then return nil end
  local ok, has, _, _, enchant = pcall(GetWeaponEnchantInfo)
  if ok and plain(has) then return plain(enchant) end
  return nil
end

---------------------------------------------------------------------------
-- The tooltip: the game's item tooltip, then Holy Math's lines
---------------------------------------------------------------------------
local ROW_WORD = {}
for _, r in ipairs(ROWS) do ROW_WORD[r.key] = r.name:lower() end
for _, r in ipairs(ENCHANT_ROWS) do ROW_WORD["e:" .. r.key] = r.name:lower() .. " enchant" end

-- an entry's item to show and link: a consumable's own, an enchant's formula or scroll (or its spell)
local function entryIcon(it)
  if it.enchant then return (it.item or 0) > 0 and itemIcon(it.item) or spellIcon(it.spell) end
  return itemIcon(it.id)
end
local function entryItem(it) if it.enchant then return (it.item or 0) > 0 and it.item or nil end return it.id end

-- a crit elixir's own stat, and the class buff that overrides it (ConsumableRank's CR.OwnCounts)
local OWN_WORD = { int = "intellect", spirit = "spirit" }
local OWN_BUFF = { int = "Arcane Intellect", spirit = "Divine Spirit" }

local function valueText(d, pct, worth)
  if ns.TipValue then return ns.TipValue({ d = d, pct = pct }, worth) end
  return string.format("%+.1f HPS (%+.1f%%)", d, pct * 100)
end

-- The Holy Math lines under the item's tooltip (tt.hmTabItem: which entry). Added by the
-- item tooltips' own hook (Tooltips.lua) each time the game draws the tooltip.
function O.TabTipLines(tt)
  local g = tt and tt.hmTabItem
  local e, extra = g and g.entry, g and g.extra
  if not e then return end
  tt.hmTabAdded = true
  local r = O.consResult
  tt:AddLine(" ")
  tt:AddLine("Holy Math" .. (extra and extra.head and (": " .. extra.head) or ""), 1, 0.82, 0)
  local it = e.it
  if it.enchant then
    local cur = r and r.active and r.active[it.row]
    if e.worn then
      tt:AddDoubleLine("  On your item now", valueText(e.d, e.pct, true), 1, 1, 1, 1, 1, 1)
    else
      local label = cur and (cur.unknown and "In place of your enchant (it gives no healing)" or ("In place of " .. cur.name)) or "Over none"
      tt:AddDoubleLine("  " .. label, valueText(e.d, e.pct), 1, 1, 1, 1, 1, 1)
    end
    if it.proc == "insight" then
      tt:AddLine("Insight: 35% a heal, then 45 s before it can again; +100% spirit for 10 s. Counted as the spirit it " ..
        "gives on average over your fight.", 0.6, 0.6, 0.6, true)
    elseif it.proc == "revelation" then
      local priest = ns.model and ns.model.SPELLS and ns.model.SPELLS.PENANCE
      tt:AddLine("Revelation: 8% on a heal that doesn't crit (a rate measured in play, not from the game's files), " ..
        "and your next spell crits" .. (priest and (": Power Word: Shield, Renew and Prayer of Mending don't roll it or " ..
        "use it, and on Penance it crits one bolt") or "; wasted on a heal over time") ..
        ". Counted as the crit it gives your heals on average.", 0.6, 0.6, 0.6, true)
    end
  elseif it.potion then
    if e.worn then
      tt:AddDoubleLine("  In your potion list", valueText(e.d, e.pct, true), 1, 1, 1, 1, 1, 1)
    else
      tt:AddDoubleLine("  Over none on its cooldown", valueText(e.d, e.pct), 1, 1, 1, 1, 1, 1)
    end
    tt:AddLine("Used as often as its cooldown lets you; your potion list is on the Stats tab (Potions...).",
      0.6, 0.6, 0.6, true)
  elseif e.worn then
    tt:AddDoubleLine("  You have it on", valueText(e.d, e.pct, true), 1, 1, 1, 1, 1, 1)
  else
    local cur = r and r.active and r.active[it.row]
    tt:AddDoubleLine("  " .. (cur and ("In place of " .. cur.name) or "Over none"), valueText(e.d, e.pct), 1, 1, 1, 1, 1, 1)
  end
  -- a crit elixir's own stat: counted, or overridden by a class buff on you
  for k, v in pairs(it.own or {}) do
    local word, buff = OWN_WORD[k] or k, OWN_BUFF[k] or "a class buff"
    if e.ownBy == k then
      tt:AddLine(string.format("Its +%g %s isn't counted: your %s overrides it. Without that buff it would add %+.1f HPS more.",
        v, word, buff, e.ownD or 0), 0.6, 0.6, 0.6, true)
    else
      tt:AddLine(string.format("Its +%g %s is counted: no %s on you (in a raid, that buff overrides it).", v, word, buff),
        0.6, 0.6, 0.6, true)
    end
  end
  -- a Natural flask's crit, only in some zones
  if it.zoneCrit then
    tt:AddLine(string.format("In Mount Hyjal, Hyjal Summit and The Barrow Deeps it also gives +%g%% crit: %s there. " ..
      "Not counted above (Onyxia's Lair and elsewhere: none).", it.zoneCrit, valueText(e.zoneD or 0, (e.zoneD or 0) / math.max(1, r and r.now or 1))),
      0.6, 0.6, 0.6, true)
  end
  -- stamina or health: no healing, listed to see you have it
  if it.stamina or it.health then
    local parts = {}
    if it.stamina then parts[#parts + 1] = string.format("+%g stamina", it.stamina) end
    if it.health then parts[#parts + 1] = string.format("+%g health", it.health) end
    tt:AddLine("Its " .. table.concat(parts, " and ") .. " gives no healing (0 HPS here).", 0.6, 0.6, 0.6, true)
  end
  if extra and extra.note then tt:AddLine(extra.note, 0.6, 0.6, 0.6, true) end
  tt:AddLine("Right-click: a Wowhead link (where to get it).", 0.6, 0.6, 0.6)
end

local function itemTip(owner, entry, extra)
  if not (GameTooltip and entry) then return end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip.hmTabTip = true
  GameTooltip.hmTabItem = { entry = entry, extra = extra }
  GameTooltip.hmTabAdded = nil
  local id = entryItem(entry.it)
  local link = id and ("item:" .. id) or ("enchant:" .. (entry.it.spell or 0))
  local ok = GameTooltip.SetHyperlink and pcall(GameTooltip.SetHyperlink, GameTooltip, link)
  if not ok then GameTooltip:SetText(entry.it.name) end
  -- the hook adds the lines when the game draws an item tooltip; a plain one gets them here
  if not GameTooltip.hmTabAdded then O.TabTipLines(GameTooltip) end
  GameTooltip:Show()
end

-- Shift-click: the item's link into chat; right-click: its Wowhead page.
-- Only links the game made go to chat. The client won't send a link it didn't make
-- (our own name, colour or format): SendChatMessage is blocked and Holy Math gets the
-- blame (ADDON_ACTION_BLOCKED). So nil while the game hasn't loaded the item yet.
local function linkOf(it)
  local id = entryItem(it)
  if not id then
    local spellLink = (C_Spell and C_Spell.GetSpellLink) or GetSpellLink
    local ok, link = false, nil
    if spellLink and (it.spell or 0) > 0 then ok, link = pcall(spellLink, it.spell) end
    return ok and type(link) == "string" and link or nil
  end
  local info = GetItemInfo or (C_Item and C_Item.GetItemInfo)
  local link = info and select(2, info(id))
  return type(link) == "string" and link or nil
end
O.ConsumableLink = linkOf

local function insertLink(link)
  if ChatEdit_InsertLink and ChatEdit_InsertLink(link) then return end
  if ChatFrame_OpenChat then ChatFrame_OpenChat(link) end
end

-- The link into chat; an item the game hasn't loaded yet goes in once it has.
local function linkToChat(it)
  local link = linkOf(it)
  if link then return insertLink(link) end
  local id = entryItem(it)
  if not id then return end
  local item = Item and Item.CreateFromItemID and Item:CreateFromItemID(id)
  if item and item.ContinueOnItemLoad then
    item:ContinueOnItemLoad(function() local l = linkOf(it); if l then insertLink(l) end end)
  elseif C_Item and C_Item.RequestLoadItemDataByID then
    pcall(C_Item.RequestLoadItemDataByID, id)   -- a second shift-click finds it
  end
end
O.ConsumableLinkToChat = linkToChat

function O.ShowWowhead(it)
  if not it then return end
  local id = entryItem(it)
  local url = id and ("https://www.wowhead.com/forever/item=" .. id) or ("https://www.wowhead.com/forever/spell=" .. (it.spell or 0))
  if not (StaticPopupDialogs and StaticPopup_Show) then return print("|cffffd100Holy Math|r: " .. url) end
  StaticPopupDialogs.HOLYMATH_WOWHEAD = StaticPopupDialogs.HOLYMATH_WOWHEAD or {
    text = "%s", button1 = CLOSE or "Close", hasEditBox = true, editBoxWidth = 350, maxLetters = 0,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    OnShow = function(self, d)
      local eb = U.editBoxOf(self)
      if eb then eb:SetText(d.url); if eb.HighlightText then eb:HighlightText() end; if eb.SetFocus then eb:SetFocus() end end
    end,
    EditBoxOnEnterPressed = function() if StaticPopup_Hide then StaticPopup_Hide("HOLYMATH_WOWHEAD") end end,
    EditBoxOnEscapePressed = function() if StaticPopup_Hide then StaticPopup_Hide("HOLYMATH_WOWHEAD") end end,
    -- keep the link as it is, whatever is typed into the box
    EditBoxOnTextChanged = function(eb, d)
      if d and eb:GetText() ~= d.url then eb:SetText(d.url); if eb.HighlightText then eb:HighlightText() end end
    end,
  }
  StaticPopup_Show("HOLYMATH_WOWHEAD", it.name .. " on Wowhead. Press Ctrl+C to copy the link, then paste it in your browser.",
    nil, { url = url })
end

---------------------------------------------------------------------------
-- Building the tab
---------------------------------------------------------------------------
-- An item box: its picture with the action buttons' border, a tick, or an empty box.
local function ItemIcon(parent, size)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size, size)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetAllPoints(b)
  local border = b:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Buttons\\UI-Quickslot2")
  border:SetPoint("CENTER", b, "CENTER", 0, 0)
  border:SetSize(size * 66 / 36, size * 66 / 36)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetTexture("Interface\\Buttons\\ButtonHilight-Square")
  hl:SetBlendMode("ADD")
  hl:SetAllPoints(b)
  if b.RegisterForClicks then b:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
  b.tick = b:CreateTexture(nil, "OVERLAY", nil, 7)
  b.tick:SetTexture(TICK)
  b.tick:SetSize(math.floor(size / 2), math.floor(size / 2))
  b.tick:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 3, -3)
  b.tick:Hide()
  b:SetScript("OnEnter", function(self) if self.entry then O.consHover = self; itemTip(self, self.entry, self.extra) end end)
  b.SetEntryIcon = entryIcon
  b:SetScript("OnLeave", function()
    O.consHover = nil
    if GameTooltip then GameTooltip.hmTabTip, GameTooltip.hmTabItem = nil, nil end
    U.HideTip()
  end)
  b:SetScript("OnClick", function(self, button)
    if not self.entry then return end
    if button == "RightButton" then return O.ShowWowhead(self.entry.it) end
    if IsModifiedClick and IsModifiedClick("CHATLINK") then linkToChat(self.entry.it) end
  end)
  function b:SetEntry(entry, extra)
    self.entry, self.extra = entry, extra
    self:Show()
    if not entry then
      self.icon:SetTexture(EMPTY)
      if self.icon.SetDesaturated then self.icon:SetDesaturated(true) end
      if self.icon.SetAlpha then self.icon:SetAlpha(0.45) end
      self.tick:Hide()
      return
    end
    self.icon:SetTexture(entryIcon(entry.it))
    if self.icon.SetDesaturated then self.icon:SetDesaturated(false) end
    if self.icon.SetAlpha then self.icon:SetAlpha(1) end
    -- you have it on: a gold tick; in your bags: a green (white-tinted) one
    if entry.worn then
      self.tick:SetVertexColor(1, 0.82, 0); self.tick:Show()
    elseif entryItem(entry.it) and inBags(entryItem(entry.it)) then
      self.tick:SetVertexColor(1, 1, 1); self.tick:Show()
    else
      self.tick:Hide()
    end
  end
  return b
end

-- the row's picture: a consumable row's best item's (the highest level in the data), an enchant
-- row's slot
local function rowIcon(def)
  if def.inv then return slotIcon(def.inv) end
  local key = def.key
  local D = data()
  if key == "potion" or key == "rune" then
    local E = ns.model
    for _, p in ipairs(E and E.POTIONS or {}) do
      if p.group == key and (key ~= "potion" or p.key == "majorMana") then return itemIcon(p.id) end
    end
    return QUESTION
  end
  local list = D and D.byRow and D.byRow[key] or {}
  return list[#list] and itemIcon(list[#list].id) or QUESTION
end

-- where row i goes when a view has n rows: two columns, the first the longer
local function place(row, i, n)
  local per = math.ceil(n / 2)
  local col, r = (i > per) and 1 or 0, (i - 1) % per
  row:ClearAllPoints()
  row:SetPoint("TOPLEFT", row.pane, "TOPLEFT", U.LEFT + col * (COL_W + GAP), ROWS_TOP - r * ROW_H)
  if row.band and row.band.SetAlpha then row.band:SetAlpha((r % 2 == 0) and 1 or 0.4) end
end

-- an Enchants row: one column, top to bottom
local function placeEnchant(row, i)
  row:ClearAllPoints()
  row:SetPoint("TOPLEFT", row.pane, "TOPLEFT", U.LEFT, ROWS_TOP - (i - 1) * E_ROW_H)
  if row.band and row.band.SetAlpha then row.band:SetAlpha((i % 2 == 1) and 1 or 0.4) end
end

-- dims: the Enchants view's smaller rows (h, icon, rowIcon, icons, label), else the Consumables'
local function Row(pane, i, dims)
  local h, icon, rIcon, n, labelW = ROW_H, ICON, ROW_ICON, ICONS, LABEL_W
  if dims then h, icon, rIcon, n, labelW = dims.h, dims.icon, dims.rowIcon, dims.icons, dims.label end
  local row = CreateFrame("Frame", nil, pane)
  row.pane = pane
  row:SetSize(COL_W, h)
  -- a light band, and a line under it, as KeystoneLoot's rows
  row.band = U.Flat(row, "BACKGROUND", 1, 1, 1, 0.05)
  if row.band then row.band:SetAllPoints(row) end
  row.line = U.Flat(row, "BORDER", 1, 1, 1, 0.08)
  if row.line then
    row.line:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
    row.line:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
    row.line:SetHeight(1)
  end
  row.rowIcon = row:CreateTexture(nil, "ARTWORK")
  row.rowIcon:SetSize(rIcon, rIcon)
  row.rowIcon:SetPoint("LEFT", row, "LEFT", 8, 0)
  row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  row.name:SetPoint("LEFT", row, "LEFT", rIcon + 14, 0)
  row.name:SetWidth(labelW); row.name:SetJustifyH("LEFT")
  if dims then
    -- the whole row picks the graph's slot (made before the icons, so they stay on top)
    row.hit = CreateFrame("Button", nil, row)
    row.hit:SetAllPoints(row)
  end
  row.icons = {}
  for a = 1, n do
    local b = ItemIcon(row, icon)
    b:SetPoint("LEFT", row, "LEFT", rIcon + 18 + labelW + (a - 1) * (icon + 5), 0)
    if row.hit and b.SetFrameLevel and row.hit.GetFrameLevel then b:SetFrameLevel(row.hit:GetFrameLevel() + 1) end
    row.icons[a] = b
  end
  if dims then
    -- what the best adds, after the icons
    row.value = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.value:SetPoint("LEFT", row, "LEFT", rIcon + 22 + labelW + n * (icon + 5), 0)
    row.value:SetWidth(COL_W - (rIcon + 30 + labelW + n * (icon + 5))); row.value:SetJustifyH("LEFT")
    -- the slot on the graph: highlighted, picked by clicking anywhere on the row but its icons
    row.sel = U.Flat(row, "BACKGROUND", 1, 0.82, 0, 0.14)
    if row.sel then row.sel:SetAllPoints(row); row.sel:Hide() end
    local hl = row.hit.CreateTexture and row.hit:CreateTexture(nil, "HIGHLIGHT")
    if hl then hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight"); hl:SetBlendMode("ADD"); hl:SetAllPoints(row.hit) end
    row.hit:SetScript("OnClick", function()
      if row.def and O.SelectGraphRow then O.SelectGraphRow(row.def.key) end
    end)
    row.hit:SetScript("OnEnter", function(self)
      if row.def then U.ShowTip(self, row.def.name, "Click to see this slot's enchants on the graph.") end
    end)
    row.hit:SetScript("OnLeave", function() U.HideTip() end)
  end
  return row
end

---------------------------------------------------------------------------
-- The graph: one slot's enchants as your spirit changes
---------------------------------------------------------------------------
local function shortName(n) return (n:gsub("^Enchant [^%-]+%- ", "")) end

local function hex(c) return string.format("%02x%02x%02x", c[1] * 255, c[2] * 255, c[3] * 255) end

-- a straight line in the plot: the game's line object, or nothing on a client without one
local function NewLine(plot, layer)
  if not plot.CreateLine then return nil end
  local l = plot:CreateLine(nil, layer or "ARTWORK")
  if l.SetThickness then l:SetThickness(2) end
  return l
end

local function BuildGraph(pane)
  local g = CreateFrame("Frame", nil, pane)
  g:SetPoint("TOPLEFT", pane, "TOPLEFT", U.LEFT + COL_W + GAP, ROWS_TOP)
  g:SetSize(COL_W, GRAPH_H)
  g.title = U.Label(g, "", "GameFontNormal", 8, -6, COL_W - 16)
  g.sub = U.Label(g, "", "GameFontDisableSmall", 8, -24, COL_W - 16)
  local plot = CreateFrame("Frame", nil, g)
  plot:SetPoint("TOPLEFT", g, "TOPLEFT", PL, -PT)
  plot:SetSize(PW, PH)
  g.plot = plot
  local bg = U.Flat(plot, "BACKGROUND", 0, 0, 0, 0.3)
  if bg then bg:SetAllPoints(plot) end
  -- what the axes are: healing per second up, spirit across
  g.yName = plot:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  g.yName:SetPoint("BOTTOMRIGHT", plot, "TOPLEFT", -4, 8)
  g.yName:SetText("HPS")
  g.xName = plot:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  g.xName:SetPoint("TOP", plot, "BOTTOM", 0, -18)
  g.xName:SetText("Spirit")
  -- grid lines across, each with its HPS on the left
  g.grid, g.yText = {}, {}
  for k = 1, 6 do
    local t = U.Flat(plot, "BORDER", 1, 1, 1, 0.08)
    if t then t:SetHeight(1); t:SetWidth(PW) end
    g.grid[k] = t
    local fs = plot:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    fs:SetWidth(PL - 6); fs:SetJustifyH("RIGHT")
    g.yText[k] = fs
  end
  -- spirit under the plot (made as needed)
  g.xText = {}
  function g.xLabel(k)
    if not g.xText[k] then
      local fs = plot:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
      fs:SetWidth(40); fs:SetJustifyH("CENTER")
      g.xText[k] = fs
    end
    return g.xText[k]
  end
  -- you: a line up the plot at your spirit
  g.you = NewLine(plot, "OVERLAY")
  if g.you then g.you:SetColorTexture(YOU_COLOR[1], YOU_COLOR[2], YOU_COLOR[3], 0.8); if g.you.SetThickness then g.you:SetThickness(1) end end
  g.youText = plot:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  -- the lines, a set for each enchant shown (made as needed; none on a client without lines)
  g.lines = {}
  for s = 1, GRAPH_SERIES do g.lines[s] = {} end
  function g.line(s, k)
    if not g.lines[s][k] then
      local l = NewLine(plot)
      if not l then return nil end
      local c = SERIES_COLORS[s]; l:SetColorTexture(c[1], c[2], c[3], 1)
      g.lines[s][k] = l
    end
    return g.lines[s][k]
  end
  -- hover: a line at the spirit under the cursor, and a tooltip with each enchant there
  g.hover = NewLine(plot, "OVERLAY")
  if g.hover then g.hover:SetColorTexture(1, 1, 1, 0.5); if g.hover.SetThickness then g.hover:SetThickness(1) end; g.hover:Hide() end
  plot:EnableMouse(true)
  plot:SetScript("OnEnter", function() g.hovering = true end)
  plot:SetScript("OnLeave", function()
    g.hovering, g.tipX = false, nil
    if g.hover then g.hover:Hide() end
    U.HideTip()
  end)
  plot:SetScript("OnUpdate", function(self)
    if not (g.hovering and g.curve and GetCursorPosition and self.GetLeft) then return end
    local cx = GetCursorPosition()
    local left, scale = self:GetLeft(), self.GetEffectiveScale and self:GetEffectiveScale() or 1
    if not (cx and left and scale and scale > 0) then return end
    local xs = g.curve.xs
    local f = math.max(0, math.min(1, (cx / scale - left) / PW))
    local x = math.floor((xs[1] + f * (xs[#xs] - xs[1])) / 5 + 0.5) * 5
    if x ~= g.tipX then O.GraphTipAt(x) end
  end)
  -- under it, each enchant: its colour, what it adds now, where it's the best
  g.leg = {}
  for s = 1, GRAPH_SERIES do
    local y = -(PT + PH + PB + 4 + (s - 1) * LEG_LINE)
    local sw = U.Flat(g, "ARTWORK", SERIES_COLORS[s][1], SERIES_COLORS[s][2], SERIES_COLORS[s][3], 1)
    if sw then sw:SetSize(10, 10); sw:SetPoint("TOPLEFT", g, "TOPLEFT", 10, y - 1) end
    local fs = U.Label(g, "", "GameFontHighlightSmall", 26, y, COL_W - 34)
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    g.leg[s] = { swatch = sw, text = fs }
  end
  return g
end

-- where one enchant is the best, in words
local function bestText(ranges, xs)
  if not ranges or #ranges == 0 then return "|cff9d9d9dnot the best here|r" end
  local lo, hi = xs[1], xs[#xs]
  local parts = {}
  for _, r in ipairs(ranges) do
    if r.from <= lo and r.to >= hi then parts[#parts + 1] = "the best all the way"
    elseif r.from <= lo then parts[#parts + 1] = "the best up to " .. r.to .. " spirit"
    elseif r.to >= hi then parts[#parts + 1] = "the best from " .. r.from .. " spirit"
    else parts[#parts + 1] = "the best from " .. r.from .. " to " .. r.to .. " spirit" end
  end
  return table.concat(parts, ", ")
end

-- a round step for the HPS lines: 1, 2 or 5 times a power of ten, at most 5 steps
local function niceStep(span)
  local p = 10 ^ math.floor(math.log10(math.max(span, 1e-6) / 5))
  for _, m in ipairs({ 1, 2, 5, 10 }) do if span / (m * p) <= 5 then return m * p end end
  return 10 * p
end

local function hideSeries(g, from)
  for s = from, GRAPH_SERIES do
    for _, l in pairs(g.lines[s]) do l:Hide() end
    if g.leg[s].swatch then g.leg[s].swatch:Hide() end
    g.leg[s].text:SetText("")
  end
end

-- curve: CR.EnchantCurve's, or nil (title only: msg under it)
local function FillGraph(g, def, curve, msg)
  g.title:SetText(def and (def.name .. " enchants as your spirit changes") or "")
  g.series = curve and {} or nil
  g.curve = curve and #curve.series > 0 and curve or nil
  if g.hover then g.hover:Hide() end
  if not curve or #curve.series == 0 then
    g.sub:SetText(msg or (curve and "No healing enchants for this slot.") or "")
    hideSeries(g, 1)
    for _, t in ipairs(g.grid) do if t then t:Hide() end end
    for _, fs in ipairs(g.yText) do fs:SetText("") end
    for _, fs in ipairs(g.xText) do fs:SetText("") end
    if g.you then g.you:Hide() end
    g.youText:SetText("")
    return
  end
  g.sub:SetText("")
  local CR = rank()
  local ranges = CR.BestRanges(curve)
  -- the enchants shown, three at most: any that is ever the best, then the best at your spirit
  local pick, seen = {}, {}
  for _, s in ipairs(curve.series) do
    if ranges[s.it.id] and #pick < GRAPH_SERIES then pick[#pick + 1] = s; seen[s] = true end
  end
  for _, s in ipairs(curve.series) do
    if not seen[s] and #pick < GRAPH_SERIES then pick[#pick + 1] = s end
  end
  local xs = curve.xs
  local lo, hi
  for _, s in ipairs(pick) do
    for i = 1, #xs do
      local v = s.ys[i] or 0
      lo, hi = math.min(lo or v, v), math.max(hi or v, v)
    end
  end
  lo = math.min(0, lo)
  local step = niceStep(hi - lo)
  lo, hi = math.floor(lo / step) * step, math.ceil(hi / step) * step
  if hi <= lo then hi = lo + step end
  local function px(x) return (x - xs[1]) / (xs[#xs] - xs[1]) * PW end
  local function py(v) return (v - lo) / (hi - lo) * PH end
  for k, t in ipairs(g.grid) do
    local v = lo + (k - 1) * step
    local fs = g.yText[k]
    if v <= hi + 1e-9 then
      if t then t:ClearAllPoints(); t:SetPoint("BOTTOMLEFT", g.plot, "BOTTOMLEFT", 0, py(v)); t:Show() end
      fs:ClearAllPoints(); fs:SetPoint("RIGHT", g.plot, "BOTTOMLEFT", -4, py(v))
      fs:SetText(string.format(step < 1 and "%.1f" or "%d", v))
    else
      if t then t:Hide() end
      fs:SetText("")
    end
  end
  -- spirit under the plot: every 100, or 200 on a long run, at most 6
  local every = (xs[#xs] - xs[1]) > 600 and 200 or 100
  local n = 0
  for _, fs in pairs(g.xText) do fs:SetText("") end
  for _, x in ipairs(xs) do
    if x % every == 0 then
      n = n + 1
      local fs = g.xLabel(n)
      fs:ClearAllPoints(); fs:SetPoint("TOP", g.plot, "BOTTOMLEFT", px(x), -4); fs:SetText(tostring(x))
    end
  end
  for si, s in ipairs(pick) do
    for k = 1, #xs - 1 do
      local l = g.line(si, k)
      if l then
        l:SetStartPoint("BOTTOMLEFT", g.plot, px(xs[k]), py(s.ys[k] or 0))
        l:SetEndPoint("BOTTOMLEFT", g.plot, px(xs[k + 1]), py(s.ys[k + 1] or 0))
        l:Show()
      end
    end
    for k, l in pairs(g.lines[si]) do if k >= #xs then l:Hide() end end
    -- what it adds at your spirit (straight between the points), and where it's the best
    local now = s.ys[1] or 0
    for k = 1, #xs - 1 do
      if curve.now >= xs[k] and curve.now <= xs[k + 1] then
        now = (s.ys[k] or 0) + ((s.ys[k + 1] or 0) - (s.ys[k] or 0)) * (curve.now - xs[k]) / (xs[k + 1] - xs[k])
      end
    end
    local c = SERIES_COLORS[si]
    if g.leg[si].swatch then g.leg[si].swatch:Show() end
    g.leg[si].text:SetText(string.format("|cff%s%s|r  %+.1f now, %s", hex(c), shortName(s.it.name), now,
      bestText(ranges[s.it.id], xs)))
    g.series[#g.series + 1] = s
  end
  hideSeries(g, #pick + 1)
  if g.you then
    local x = px(math.max(xs[1], math.min(xs[#xs], curve.now)))
    g.you:SetStartPoint("BOTTOMLEFT", g.plot, x, 0)
    g.you:SetEndPoint("BOTTOMLEFT", g.plot, x, PH)
    g.you:Show()
  end
  g.youText:ClearAllPoints()
  g.youText:SetPoint("TOPLEFT", g.plot, "BOTTOMLEFT", px(math.max(xs[1], math.min(xs[#xs], curve.now))) + 3, PH - 2)
  g.youText:SetText(string.format("You (%d)", curve.now + 0.5))
end

-- an enchant's HPS at any spirit on the graph: straight between the points, as drawn
local function valAt(s, xs, x)
  for k = 1, #xs - 1 do
    if x <= xs[k + 1] or k == #xs - 1 then
      local y1, y2 = s.ys[k] or 0, s.ys[k + 1] or 0
      return y1 + (y2 - y1) * (x - xs[k]) / (xs[k + 1] - xs[k])
    end
  end
  return s.ys[1] or 0
end

-- The graph's tooltip at one spirit (the cursor's, to the nearest 5): each enchant shown,
-- best first, and a line up the plot there.
function O.GraphTipAt(x)
  local g = O.consGraph
  if not (g and g.curve and g.series and #g.series > 0 and GameTooltip) then return end
  g.tipX = x
  local xs, now = g.curve.xs, g.curve.now
  if g.hover then
    local hx = (x - xs[1]) / (xs[#xs] - xs[1]) * PW
    g.hover:SetStartPoint("BOTTOMLEFT", g.plot, hx, 0)
    g.hover:SetEndPoint("BOTTOMLEFT", g.plot, hx, PH)
    g.hover:Show()
  end
  local list = {}
  for i, s in ipairs(g.series) do list[#list + 1] = { s = s, c = SERIES_COLORS[i], v = valAt(s, xs, x) } end
  table.sort(list, function(a, b) return a.v > b.v end)
  GameTooltip:SetOwner(g.plot, "ANCHOR_CURSOR")
  GameTooltip:SetText(string.format("%d spirit", x), 1, 1, 1)
  if math.abs(x - now) < 2.5 then GameTooltip:AddLine("About your spirit now", 0.6, 0.6, 0.6)
  else GameTooltip:AddLine(string.format("%+d from yours (%d)", x - now + (x > now and 0.5 or -0.5), now + 0.5), 0.6, 0.6, 0.6) end
  for i, e in ipairs(list) do
    GameTooltip:AddDoubleLine(string.format("|cff%s%s|r", hex(e.c), shortName(e.s.it.name)),
      string.format("%+.1f HPS%s", e.v, i == 1 and " (best)" or ""), 1, 1, 1, 1, 1, 1)
  end
  GameTooltip:Show()
end

local FOOT = {
  consumables = "Each row is one thing you can have at once: one flask; one healing, one MP5, one crit and one health elixir " ..
    "(the crit ones' intellect or spirit counts only without Arcane Intellect or Divine Spirit on you); one weapon oil; " ..
    "one food or drink; one beverage; one Zanza buff; and a potion and a rune on their cooldowns; the best for you first. What each adds to your healing per second, worked out for your stats, " ..
    "the playstyle Holy Math counts you as and your fight (Stats tab); in place of the one you have on. A gold tick: " ..
    "you have it on (a potion or rune: it's in your potion list); a white one: it's in your bags. Right-click an item " ..
    "for its Wowhead page.",
  enchants = "A row per slot, the three best enchants for you, best first, and what the best adds to your healing " ..
    "per second over the enchant on your item there (a gold tick). The weapon rows follow what you hold: a " ..
    "two-hander, Two-hand; a one-hander, Weapon and your off hand. The graph: the row you click, as your spirit " ..
    "changes; hover it for each enchant at that spirit. A white tick: its formula or scroll " ..
    "is in your bags. Right-click for its Wowhead page.",
}

function O.BuildConsumables(pane)
  U = O.UI
  local y = U.TOP
  O.consNote = U.Label(pane, "", "GameFontDisableSmall", U.LEFT, y, W)
  -- the rows sit in an inset, as the game's own lists do
  local inset = U.try("Frame", pane, "InsetFrameTemplate")
  if inset then
    inset:SetPoint("TOPLEFT", pane, "TOPLEFT", U.LEFT - 4, ROWS_TOP + 4)
    inset:SetSize(W + 8, PER_COL * ROW_H + 8)
  end
  O.consInset, O.consPane = inset, pane
  O.consRows = {}
  for i = 1, 2 * PER_COL do O.consRows[i] = Row(pane, i); place(O.consRows[i], i, 2 * PER_COL) end
  -- the Enchants view: its own smaller rows in one column, and the graph beside them
  O.enchRows = {}
  local dims = { h = E_ROW_H, icon = E_ICON, rowIcon = E_ROW_ICON, icons = E_ICONS, label = E_LABEL_W }
  for i = 1, #ENCHANT_ROWS do
    O.enchRows[i] = Row(pane, i, dims); placeEnchant(O.enchRows[i], i); O.enchRows[i]:Hide()
  end
  O.consGraph = BuildGraph(pane)
  O.consGraph:Hide()
  -- the tooltip's "this is the tab's" mark never outlives the tooltip
  if GameTooltip and GameTooltip.HookScript then
    pcall(GameTooltip.HookScript, GameTooltip, "OnHide", function(tt) tt.hmTabTip, tt.hmTabItem = nil, nil end)
  end
  O.consFoot = U.Label(pane, "", "GameFontDisableSmall", U.LEFT, ROWS_TOP - PER_COL * ROW_H - 12, W)

  local ev = CreateFrame("Frame")
  if ev.RegisterEvent then
    ev:RegisterEvent("BAG_UPDATE_DELAYED")
    ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    ev:RegisterEvent("UNIT_INVENTORY_CHANGED")
    ev:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    ev:SetScript("OnEvent", function(_, event, arg)
      -- an item's data came in: its icon, and its tooltip if open
      if event == "GET_ITEM_INFO_RECEIVED" then
        local b = O.consHover
        if b and b.entry and entryItem(b.entry.it) == arg and b:IsShown() then itemTip(b, b.entry, b.extra) end
      end
      -- an oil put on (or worn off), an item or its enchant changed: worked out again
      if event == "UNIT_INVENTORY_CHANGED" and arg ~= "player" then return end
      if event == "UNIT_INVENTORY_CHANGED" or event == "PLAYER_EQUIPMENT_CHANGED" then O.consKey = nil end
      if onTab() and O.frame and O.frame:IsShown() then O.FillConsumables() end
    end)
  end
end

---------------------------------------------------------------------------
-- The work: a few milliseconds a frame, again only when your state changes
---------------------------------------------------------------------------
-- the enchant on each item you wear: { [slot] = enchant id }
function O.EnchantIds()
  local out = {}
  if not GetInventoryItemLink then return out end
  for _, slot in pairs((rank() or {}).ENCHANT_SLOT or {}) do
    local ok, link = pcall(GetInventoryItemLink, "player", slot)
    link = ok and plain(link)
    local id = type(link) == "string" and tonumber(link:match("item:%-?%d+:(%-?%d*)") or "")
    if id and id ~= 0 then out[slot] = id end
  end
  return out
end

local job
local function fingerprint(v, auras, oil, ids)
  local parts = {}
  for _, a in ipairs(auras) do parts[#parts + 1] = a.id .. ":" .. tostring(a.amount) end
  table.sort(parts)
  local e = {}
  for slot, id in pairs(ids) do e[#e + 1] = slot .. "=" .. id end
  table.sort(e)
  return v .. "|" .. table.concat(parts, ",") .. "|" .. tostring(oil) .. "|" .. table.concat(e, ",")
end

function O.ConsumablesNow(S)
  local D, CR = data(), rank()
  if not (D and CR and S and S.st and S.input and ns.model) then return end
  local v = view()
  local auras, oil = O.ConsumableAuras(), O.ConsumableOil()
  local ids = O.EnchantIds()
  local key = fingerprint(v, auras, oil, ids)
  if O.consState == S and O.consKey == key then return end
  -- in combat your stats aren't read again: keep the list
  if InCombatLockdown and InCombatLockdown() and O.consResult and O.consResult.view == v then return end
  O.consState, O.consKey = S, key
  local args = { E = ns.model, D = D, S = S, auras = auras, oil = oil, ids = ids, yield = coroutine.yield }
  local co = coroutine.create(function()
    local r, why
    if v == "enchants" then r, why = CR.RankEnchants(args) else r, why = CR.Rank(args) end
    if r then r.view = v end
    return r, why
  end)
  job = co
  O.consWorking = true
  local function step()
    if job ~= co then return end
    if InCombatLockdown and InCombatLockdown() then
      if C_Timer and C_Timer.After then C_Timer.After(1, step) end
      return
    end
    -- the window closed or another tab: stop, and start again when the tab is back
    if O.frame and not (O.frame:IsShown() and onTab()) then
      job, O.consWorking, O.consKey, O.consState = nil, false, nil, nil
      return
    end
    local t0 = debugprofilestop and debugprofilestop()
    while true do
      local ok, res, why = coroutine.resume(co)
      if not ok or coroutine.status(co) == "dead" then
        job, O.consWorking = nil, false
        if ok then O.consResult, O.consWhy = res, why
        else O.consResult, O.consWhy = nil, "could not work it out"; if ns.LogError then ns.LogError("consumables", res) end end
        if onTab() then O.FillConsumables() end
        return
      end
      if t0 and debugprofilestop() - t0 > 10 then break end
    end
    if C_Timer and C_Timer.After then C_Timer.After(0, step) else step() end
  end
  step()
end

-- The graph's slot: the one you clicked (kept), else the weapon.
-- what you hold in a hand (16 main, 17 off): the item's equip slot ("INVTYPE_2HWEAPON",
-- "INVTYPE_SHIELD"...), "?" when the game can't say yet, nil when the hand is empty
local function equipLoc(slot)
  if not GetInventoryItemLink then return nil end
  local ok, link = pcall(GetInventoryItemLink, "player", slot)
  link = ok and plain(link)
  if type(link) ~= "string" or not link:match("item:%d+") then return nil end
  local info = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  if not info then return "?" end
  local ok2, _, _, _, loc = pcall(info, link)
  loc = ok2 and plain(loc)
  return (type(loc) == "string" and loc ~= "") and loc or "?"
end

-- The weapon rows for what you hold: a two-hander, only Two-hand; a one-hander, Weapon and
-- the off hand you hold (a held item or a shield; both while it's empty); nothing or not
-- known yet, all of them. Shields only for paladins (priests can't use them).
function O.EnchantRowsShown()
  local show = {}
  for _, d in ipairs(ENCHANT_ROWS) do show[d.key] = true end
  local main, off = equipLoc(16), equipLoc(17)
  if main == "INVTYPE_2HWEAPON" then
    show.weapon, show.offhand, show.shield = false, false, false
  elseif main == "INVTYPE_WEAPON" or main == "INVTYPE_WEAPONMAINHAND" then
    show.twohand = false
    if off == "INVTYPE_SHIELD" then show.offhand = false
    elseif off == "INVTYPE_HOLDABLE" or off == "INVTYPE_WEAPONOFFHAND" then show.shield = false end
  end
  local cls = UnitClass and select(2, UnitClass("player"))
  if cls ~= "PALADIN" then show.shield = false end
  return show
end

-- The graph's slot: the one you clicked (kept) while it's shown, else your weapon's row.
local function graphRow(show)
  local k = HolyMathDB.consumables and HolyMathDB.consumables.graphRow
  for _, d in ipairs(ENCHANT_ROWS) do if d.key == k and (not show or show[k]) then return d end end
  local want = (show and not show.weapon and show.twohand) and "twohand" or "weapon"
  for _, d in ipairs(ENCHANT_ROWS) do if d.key == want then return d end end
end

function O.SelectGraphRow(key)
  HolyMathDB.consumables = type(HolyMathDB.consumables) == "table" and HolyMathDB.consumables or {}
  HolyMathDB.consumables.graphRow = key
  O.FillConsumables()
end

-- The graph's numbers: worked out after the list, as the list is (a few milliseconds a frame,
-- never in combat), again only when the list's state or the slot changes.
local curveJob
function O.CurveNow(S, row)
  local D, CR = data(), rank()
  if not (D and CR and CR.EnchantCurve) then return end
  local key = tostring(O.consKey) .. "|" .. row
  if O.curveKey == key and O.curveState == S then return end
  if InCombatLockdown and InCombatLockdown() and O.curve then return end
  O.curveKey, O.curveState = key, S
  local args = { E = ns.model, D = D, S = S, ids = O.EnchantIds(), row = row,
                 xs = CR.CurveXs(CR.CurveSpirit(S.st)), yield = coroutine.yield }
  local co = coroutine.create(function() return CR.EnchantCurve(args) end)
  curveJob = co
  O.curveWorking = true
  local function step()
    if curveJob ~= co then return end
    if InCombatLockdown and InCombatLockdown() then
      if C_Timer and C_Timer.After then C_Timer.After(1, step) end
      return
    end
    if O.frame and not (O.frame:IsShown() and onTab()) then
      curveJob, O.curveWorking, O.curveKey, O.curveState = nil, false, nil, nil
      return
    end
    local t0 = debugprofilestop and debugprofilestop()
    while true do
      local ok, res = coroutine.resume(co)
      if not ok or coroutine.status(co) == "dead" then
        curveJob, O.curveWorking = nil, false
        if ok then O.curve = res else O.curve = nil; if ns.LogError then ns.LogError("enchant graph", res) end end
        if onTab() then O.FillConsumables() end
        return
      end
      if t0 and debugprofilestop() - t0 > 10 then break end
    end
    if C_Timer and C_Timer.After then C_Timer.After(0, step) else step() end
  end
  step()
end

-- the Enchants view's rows and graph (r: the list, worked out)
local function FillEnchants(S, r)
  local byRow = {}
  for _, row in ipairs(r.rows) do byRow[row.row] = row.items end
  local show = O.EnchantRowsShown()
  local sel = graphRow(show)
  O.consAsked = O.consAsked or {}
  local ask = C_Item and C_Item.RequestLoadItemDataByID
  local at = 0
  for i, row in ipairs(O.enchRows) do
    local def = ENCHANT_ROWS[i]
    row.def = def
    if not show[def.key] then row:Hide() else
    at = at + 1
    placeEnchant(row, at)
    row:Show()
    row.rowIcon:SetTexture(rowIcon(def))
    local list = byRow[def.key] or {}
    row.name:SetText(#list == 0 and ("|cff9d9d9d" .. def.name .. "|r") or def.name)
    if row.rowIcon.SetDesaturated then row.rowIcon:SetDesaturated(#list == 0) end
    if row.sel then if sel and def.key == sel.key then row.sel:Show() else row.sel:Hide() end end
    local word = ROW_WORD["e:" .. def.key] or def.key
    for a = 1, E_ICONS do
      local e = list[a]
      local id = e and entryItem(e.it)
      if id and ask and not O.consAsked[id] then O.consAsked[id] = true; pcall(ask, id) end
      row.icons[a]:SetEntry(e, e and { head = a == 1 and ("best for you (" .. word .. ")") or ("next best (" .. word .. ")") })
    end
    -- the best: on your item, or what it adds over yours (over none when the slot has none)
    local best = list[1]
    row.value:SetText(not best and "" or best.worn and "on your item"
      or string.format(r.active[def.key] and "%+.1f HPS over yours" or "%+.1f HPS", best.d))
    end
  end
  O.consGraph:Show()
  if not sel then return FillGraph(O.consGraph, nil, nil, "") end
  if #(byRow[sel.key] or {}) == 0 then return FillGraph(O.consGraph, sel, { series = {}, xs = {} }) end
  O.CurveNow(S, sel.key)
  -- the last graph worked out for this slot stays up while a newer one is worked out
  local c = O.curve
  if c and c.row == sel.key then
    FillGraph(O.consGraph, sel, c)
  else
    FillGraph(O.consGraph, sel, nil, "Working it out...")
  end
end

function O.FillConsumables()
  if not O.consRows then return end
  local v = view()
  O.consFoot:SetText(FOOT[v])
  -- the Enchants view: one column of slots and the graph; Consumables: two columns
  local tall = v == "enchants" and GRAPH_H or PER_COL * ROW_H
  if O.consInset then O.consInset:SetSize(W + 8, tall + 8) end
  O.consFoot:ClearAllPoints(); O.consFoot:SetPoint("TOPLEFT", O.consPane, "TOPLEFT", U.LEFT, ROWS_TOP - tall - 12)
  if v ~= "enchants" then
    for _, row in ipairs(O.enchRows or {}) do row:Hide() end
    if O.consGraph then O.consGraph:Hide() end
  else
    for _, row in ipairs(O.consRows) do row:Hide() end
  end
  local S = ns.State and ns.State()
  if not (S and S.weights) then
    O.consNote:SetText((InCombatLockdown and InCombatLockdown() and S and S.st and S.st.invalid)
      and "Your stats can't be read in combat; this fills in when the fight ends."
      or (S and S.st and S.st.invalid and S.info.how.secret)
      and "The game hides your stats here (as in a battleground); this fills in when it shows them again."
      or "No model yet (see the Stats tab).")
    for _, r in ipairs(O.consRows) do r:Hide() end
    for _, r in ipairs(O.enchRows or {}) do r:Hide() end
    if O.consGraph then O.consGraph:Hide() end
    return
  end
  O.ConsumablesNow(S)
  local r = O.consResult
  if not r or r.view ~= v then
    O.consNote:SetText(O.consWorking and "Working out what's best for you..." or ("No list: " .. tostring(O.consWhy or "")))
    for _, row in ipairs(O.consRows) do row:Hide() end
    for _, row in ipairs(O.enchRows or {}) do row:Hide() end
    if O.consGraph then O.consGraph:Hide() end
    return
  end
  local E = ns.model
  local rot = E and E.ROTATIONS and E.ROTATIONS[S.rotation]
  O.consNote:SetText(string.format("Level %d, %s, %d s fight: %d HPS now.%s", S.st.level or 60,
    rot and rot.name or "your playstyle", S.input.settings.fightLength or 0, r.now + 0.5,
    O.consWorking and "  Updating..." or ""))
  if v == "enchants" then return FillEnchants(S, r) end
  local byRow = {}
  for _, row in ipairs(r.rows) do byRow[row.row] = row.items end
  local defs = ROWS
  -- the game loads the items shown (their names, icons and tooltips), once each
  O.consAsked = O.consAsked or {}
  local ask = C_Item and C_Item.RequestLoadItemDataByID
  for i, row in ipairs(O.consRows) do
    local def = defs[i]
    if not def then row:Hide() else
      place(row, i, #defs)
      row:Show()
      row.def = def
      row.rowIcon:SetTexture(rowIcon(def))
      local list = byRow[def.key] or {}
      row.name:SetText(#list == 0 and ("|cff9d9d9d" .. def.name .. "|r") or def.name)
      if row.rowIcon.SetDesaturated then row.rowIcon:SetDesaturated(#list == 0) end
      local word = ROW_WORD[def.key] or def.key
      for a = 1, ICONS do
        local e = list[a]
        local id = e and entryItem(e.it)
        if id and ask and not O.consAsked[id] then O.consAsked[id] = true; pcall(ask, id) end
        row.icons[a]:SetEntry(e, e and { head = a == 1 and ("best for you (" .. word .. ")") or ("next best (" .. word .. ")") })
      end
    end
  end
end
