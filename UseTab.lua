--[[ Holy Math - UseTab.lua
     The Enchants & consumables tab: what to put on your gear and what to use in a raid. One pick a row, and
     whether you have it (Models/Picks.lua works it out). Only what to get: what it is worth and what to take
     instead are in the row's hover, and no shares from the logs anywhere (the maintainer's call, 2026-12-27).

       +--------------------------------------------+--------------------------------------------+
       | Enchants                              You  | Consumables                           You  |
       | Head       [i] Arcanum of Focus        v   | Flask      [i] Flask of Distilled..    v   |
       | ...                                        | ...                                        |
       +--------------------------------------------+--------------------------------------------+

     You: a tick, you have it (or one about equal); green, the healing power you'd gain; "bags", it's in your
     bags. Shift-click for the item's link. Nothing is worked out unless the tab is open. Built by Options.lua,
     which hands over its drawing helpers (H).
]]--

local _, ns = ...
local O = ns.Options

local TICK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14:14|t"
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local ROWS = 11
local RH, HEAD_H = 22, 22
local ICON = 16
-- the columns in a table: x, width
local COL = { slot = { 6, 76 }, icon = { 84, ICON }, name = { 104, 250 }, you = { 360, 44 } }

local function safe(fn, ...)
  if type(fn) ~= "function" then return nil end
  local r = { pcall(fn, ...) }
  if r[1] then return unpack(r, 2) end
end
local function plain(v)
  if v == nil or (issecretvalue and issecretvalue(v)) then return nil end
  return v
end

-- What you have on, read from the game --------------------------------------------------------------
-- your buffs: { { id = spell id, amount = its first value or nil } ... } (hidden ones in a fight: left out)
local function auras()
  local out = {}
  local get = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
  for i = 1, 60 do
    local a = safe(get, "player", i, "HELPFUL")
    if type(a) ~= "table" then break end
    local id = plain(a.spellId)
    local p = type(a.points) == "table" and plain(a.points[1]) or nil
    if type(id) == "number" then out[#out + 1] = { id = id, amount = type(p) == "number" and p or nil } end
  end
  return out
end

local function oil()
  local has, _, _, enchant = safe(GetWeaponEnchantInfo)
  return plain(has) and plain(enchant) or nil
end

-- the enchant on what you wear in a slot: its id, 0 for none, nil for no item
local function enchantOn(slot)
  local link = safe(GetInventoryItemLink, "player", slot)
  if type(link) ~= "string" then return nil end
  local e = ns.LinkEnchant(link, slot)
  return e and e.id or 0
end

-- in your bags or bank
local function owned(id) return (safe(C_Item and C_Item.GetItemCount or GetItemCount, id, true) or 0) > 0 end

-- An entry's item (a consumable, or what teaches or puts on the enchant), its picture and the game's own link.
local function itemOf(it)
  local id = it.id
  if it.enchant then id = it.item end
  return id and id > 0 and id or nil
end
local function iconOf(it)
  local id = itemOf(it)
  if id then return safe(C_Item and C_Item.GetItemIconByID or GetItemIcon, id) or QUESTION end
  return safe(C_Spell and C_Spell.GetSpellTexture or GetSpellTexture, it.spell) or QUESTION
end
-- (only links the game made go to chat: it refuses one an addon built)
local function linkOf(it)
  local id = itemOf(it)
  local link
  if id then link = select(2, safe(C_Item and C_Item.GetItemInfo or GetItemInfo, id))
  else link = safe(C_Spell and C_Spell.GetSpellLink or GetSpellLink, it.spell) end
  return type(link) == "string" and link or nil
end

-- The two lists for you now (nil: no stats yet).
function O.Picks(S)
  local P = ns.Picks
  if not (P and S and S.values and S.casts) then return nil end
  local ids = {}
  for _, def in ipairs(P.ENCHANTS) do ids[def.slot] = enchantOn(def.slot) end
  local offLink = safe(GetInventoryItemLink, "player", 17)
  local offLoc = offLink and select(2, ns.Game.SlotsFor(offLink))
  local args = { E = ns.model, D = ns.ConsumableData, U = ns.RaidUse, RV = ns.RaidValues, CR = ns.ConsumableRank, S = S,
                 ids = ids, main = ns.Game.TwoHanderEquipped() and "twohand" or "weapon",
                 off = offLoc == "INVTYPE_SHIELD" and "shield" or "offhand", auras = auras(), oil = oil() }
  return { enchants = P.Enchants(args), consumables = P.Consumables(args), twohand = args.main == "twohand" }
end

-- The hover: the pick, what to take instead, then what there is to know about it ---------------------
local SHOWN = 5
local NOTES = {
  shoulder = "Nothing for the shoulders gives healing. These are resistances: take the one the boss needs.",
  back = "Nothing for a cloak gives healing. These are armor and resistances.",
  elixirCrit = "In a raid they are all the same 2% crit, and it doesn't stack: take the cheapest. Arcane Intellect and " ..
    "Divine Spirit override their intellect and spirit.",
  elixirHealth = "Gives no healing, only health.",
  zanza = "From quests in the Blasted Lands; one of them at a time. It stacks with the raid's buffs and with food.",
  potion = "Worth: one in a boss kill. A second one in a long fight is worth the same again.",
  rune = "Worth: one in a boss kill. Dark and Demonic Rune are the same, and don't share the potion's cooldown.",
}
local function rowTip(self)
  local row = self.row
  if not (row and row.best and GameTooltip) then return end
  local gray = function(text) GameTooltip:AddLine(text, 0.6, 0.6, 0.6, true) end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetText(row.name, 1, 1, 1)
  local shown = {}
  local function line(e)
    shown[e] = true
    local what = e.d > 0.05 and string.format("+%.1f healing power", e.d) or e.extra or "no healing"
    local color = row.best == e and "|cffffd100" or "|cffffffff"
    GameTooltip:AddDoubleLine(color .. ns.Picks.Short(e.it.name or "?") .. "|r", color .. what .. "|r")
  end
  line(row.best)
  if #row.list > 1 then gray("Or instead:") end
  for i = 1, math.min(SHOWN, #row.list) do if not shown[row.list[i]] then line(row.list[i]) end end
  -- the most worn (Speed on boots), when it isn't among them
  local most
  for _, e in ipairs(row.list) do if e.use and (not most or e.use[2] > most.use[2]) then most = e end end
  if most and not shown[most] then line(most) end
  local cur = row.cur
  if cur and cur ~= row.best and row.best.d <= 0 then gray("Nothing here gives healing, so yours will do.")
  elseif cur and row.good and cur ~= row.best then gray("Yours (" .. ns.Picks.Short(cur.it.name or "another") .. ") is about as good.")
  elseif cur and not row.good then
    gray(cur.it.unknown and "Yours gives no healing." or
      string.format("Yours: %s, %+.1f.", ns.Picks.Short(cur.it.name), cur.d))
  end
  if row.best.it.proc then
    gray("A proc: its worth is an average, with how often it was up or went off in raid logs.")
  end
  for _, e in ipairs(row.list) do
    if e.zone then
      gray(string.format("%s also gives 2%% crit in Mount Hyjal, Hyjal Summit and The Barrow Deeps: +%.1f there.", e.it.name, e.zone))
    end
  end
  if NOTES[row.key] then gray(NOTES[row.key]) end
  GameTooltip:Show()
end

-- Building the tab ----------------------------------------------------------------------------------
local cells = {}      -- cells[1]: the enchants' rows, cells[2]: the consumables'

function O.BuildUse(pane, H)
  local L, W, top = H.LEFT, H.WIDTH, H.TOP
  local CW = math.floor((W - 12) / 2)
  local X = { L + 2, L + 2 + CW + 8 }
  O.useNote = H.Label(pane, "", "GameFontHighlight", L, top - 4, W - 260)
  local tableTop = top - 30
  local inset = H.try("Frame", pane, "InsetFrameTemplate")
  if inset then
    inset:SetPoint("TOPLEFT", pane, "TOPLEFT", L - 4, tableTop + 4)
    inset:SetSize(W + 8, HEAD_H + ROWS * RH + 8)
  end
  for c, title in ipairs({ "Enchants", "Consumables" }) do
    local x = X[c]
    local band = H.Flat(pane, "BACKGROUND", 0.55, 0.42, 0.1, 0.30)
    if band then band:SetPoint("TOPLEFT", pane, "TOPLEFT", x, tableTop); band:SetSize(CW, HEAD_H) end
    H.Label(pane, title, "GameFontNormal", x + 6, tableTop - 4)
    H.Cell(pane, x + COL.you[1], tableTop - 6, COL.you[2], "RIGHT", "GameFontNormalSmall"):SetText("You")
    cells[c] = {}
    for r = 1, ROWS do
      local y = tableTop - HEAD_H - (r - 1) * RH
      if r % 2 == 0 then
        local st = H.Flat(pane, "BACKGROUND", 1, 1, 1, 0.04)
        if st then st:SetPoint("TOPLEFT", pane, "TOPLEFT", x, y); st:SetSize(CW, RH) end
      end
      local line = H.Flat(pane, "BORDER", 1, 1, 1, 0.09)
      if line then line:SetPoint("TOPLEFT", pane, "TOPLEFT", x, y - RH + 1); line:SetSize(CW, 1) end
      local cell = {}
      for key, font in pairs({ slot = "GameFontDisableSmall", name = "GameFontHighlightSmall", you = "GameFontHighlightSmall" }) do
        local col = COL[key]
        cell[key] = H.Cell(pane, x + col[1], y - 5, col[2], (key == "slot" or key == "name") and "LEFT" or "RIGHT", font)
        if cell[key].SetWordWrap then cell[key]:SetWordWrap(false) end
      end
      local hit = CreateFrame("Button", nil, pane)
      hit:SetPoint("TOPLEFT", x, y)
      hit:SetSize(CW, RH)
      cell.icon = hit:CreateTexture(nil, "ARTWORK")
      cell.icon:SetPoint("TOPLEFT", hit, "TOPLEFT", COL.icon[1], -(RH - ICON) / 2)
      cell.icon:SetSize(ICON, ICON)
      hit:SetScript("OnEnter", rowTip)
      hit:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
      hit:SetScript("OnClick", function(self)
        if not (self.row and self.row.best and IsModifiedClick and IsModifiedClick("CHATLINK")) then return end
        local link = linkOf(self.row.best.it)
        if link and not (ChatEdit_InsertLink and ChatEdit_InsertLink(link)) and ChatFrame_OpenChat then ChatFrame_OpenChat(link) end
      end)
      cell.hit = hit
      cells[c][r] = cell
    end
  end
  O.useCells = cells
  O.useFoot = H.Label(pane, "", "GameFontDisableSmall", L, tableTop - HEAD_H - ROWS * RH - 10, W)
end

-- the You column: a tick, what you'd gain, or that it's in your bags
local function youText(row, consumable, noOff)
  if noOff then return "" end
  if row.good then return TICK end
  if consumable then
    local id = itemOf(row.best.it)
    return id and owned(id) and "|cff9d9d9dbags|r" or ""
  end
  if row.noItem or row.gain <= 0 then return "" end
  return string.format("|cff40ff40+%.1f|r", row.gain)
end

function O.FillUse(S)
  if not O.useCells then return end
  local picks = O.Picks(S)
  O.usePicks = picks
  O.useNote:SetText(picks and (S.raid.name .. "  |cff9d9d9dwhat to use in raids, from raid logs|r") or
    "|cff9d9d9dNo stats yet: Holy Math fills this in when the game shows them.|r")
  local missing = 0
  for c, key in ipairs({ "enchants", "consumables" }) do
    for r, cell in ipairs(cells[c]) do
      local row = picks and picks[key][r]
      cell.hit.row = row
      for _, k in ipairs({ "slot", "name", "you" }) do cell[k]:SetText("") end
      cell.icon:Hide()
      if row and row.best then
        local best = row.best
        local noOff = key == "enchants" and row.key == "offhand" and picks.twohand
        cell.slot:SetText(row.name)
        if noOff then
          cell.hit.row = nil
          cell.name:SetText("|cff9d9d9dnone with a two-hander|r")
        else
          local name = ns.Picks.Short(best.it.name)
          cell.name:SetText(best.d > 0.05 and name or ("|cff9d9d9d" .. name .. "|r"))    -- gray: no healing
          cell.icon:SetTexture(iconOf(best.it))
          cell.icon:Show()
          cell.you:SetText(youText(row, key == "consumables"))
          if key == "enchants" and not row.noItem then missing = missing + row.gain end
        end
      end
    end
  end
  O.useFoot:SetText(picks and ((missing > 0 and string.format("|cff40ff40+%.0f healing power|r to gain from better enchants. ", missing) or "") ..
    "Hover a row for what it's worth and what to take instead; shift-click links it.") or "")
end
