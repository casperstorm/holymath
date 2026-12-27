--[[ Holy Math - Options.lua
     A small window for /hm, built from Blizzard's own UI pieces so it looks like
     the default UI:
       window      PortraitFrameTemplate (title bar, portrait, close button)
       numbers     a box between the game's page arrows (Your spells)
       on/off      UICheckButtonTemplate
       dropdowns   WowStyle1DropdownTemplate (the game's dropdown: profiles). Chosen by
                   the user knowing it once tainted the Group Finder's menu
                   (ADDON_ACTION_BLOCKED on Search(), 20 Nov 2026).
       button      UIPanelButtonTemplate (Defaults, bottom left, as in the game's options)
     Tabs: Stats (what each stat is worth to your spec in raids, from Models/RaidValues.lua, and
     the settings your spell numbers use; key "settings"), Enchants & consumables (what to use in raids:
     UseTab.lua; key "use"), Math (Your spells, then the sheet),
     Options (tooltips, action bars). Nothing to choose for gear: it comes from raid logs and
     your talents.
     Profiles: a dropdown at the top right, on both tabs (ProfileControls).
       typing      InputBoxTemplate (the Math tab's cells)
     Each was checked against addons that already use it on this client (BugSack,
     OpenMap). Where a client lacks one, that widget falls back to a plain version,
     so the window always works.

     The Math tab is a sheet of Models/PriestMath.lua's lines: how each number is
     worked out and where it comes from. Boxed values can be typed over: your own
     value is then used everywhere until you put it back (a line at the bottom of
     every tab says so), and the settings your spell numbers use (overheal per
     spell, bounces, people reached) are typed there too; the Stats tab is only about gear.

     Every setting explains itself on hover. Everything recalculates by itself
     (settings, gear, buffs, talents), so there is no Recalculate button. Spell
     numbers are taken from the game by themselves (/hm check shows them), so
     the window never asks you to do anything about them. Your spells (every
     rank, the most efficient one, overheal per spell) is the Math tab's first
     section.
]]--

local ADDON, ns = ...
local E = setmetatable({}, { __index = function(_, k) return ns.model and ns.model[k] end })
local O = { rows = {}, controls = {} }
ns.Options = O

-- Two equal columns, equal outer margins.
local MARGIN, GAP = 22, 28
local LABEL_W, SLIDER_W, VALUE_W = 120, 150, 46
local COL_W = LABEL_W + SLIDER_W + VALUE_W
local LEFT = MARGIN
local RIGHT = LEFT + COL_W + GAP
local WIDTH = RIGHT + COL_W + MARGIN
-- The Math tab makes the window wider (like the game's character window does for
-- some of its tabs): its formulas need the room.
local MATH_WIDTH = 880
local HEIGHT = 560
local SETTINGS_HEIGHT = 324       -- the Stats tab: your spec, the two tables, the line under them
local USE_HEIGHT = 426            -- the Enchants & consumables tab: its two tables, the lines under them
local OPTIONS_HEIGHT = 370        -- the Options tab: tooltips, items, minimap, action bars, Defaults
local TOP, ROW_H = -66, 28

local function db() return ns.db end

local function try(kind, parent, template, name)
  local ok, f = pcall(CreateFrame, kind, name, parent, template)
  if ok and f then return f end
end

-- Hover help, laid out like the game's own settings: title white, text gold.
local function ShowTip(owner, title, text)
  if not (GameTooltip and title) then return end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:SetText(title, 1, 1, 1)
  if text then GameTooltip:AddLine(text, nil, nil, nil, true) end
  GameTooltip:Show()
end
local function HideTip() if GameTooltip then GameTooltip:Hide() end end

local function Tip(frame, title, text)
  if not (frame and frame.HookScript and title) then return end
  frame:HookScript("OnEnter", function(self) ShowTip(self, title, type(text) == "function" and text() or text) end)
  frame:HookScript("OnLeave", HideTip)
end

local function Label(parent, text, font, x, y, w)
  local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
  fs:SetPoint("TOPLEFT", x, y)
  if w then fs:SetWidth(w) end
  fs:SetJustifyH("LEFT")
  fs:SetText(text)
  return fs
end

-- A row's label, centred on the row (two-line labels too), with the row's
-- hover help on it.
local function RowLabel(parent, text, x, y, title, help, w)
  w = w or LABEL_W
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  fs:SetPoint("LEFT", parent, "TOPLEFT", x, y - ROW_H / 2)
  fs:SetWidth(w - 6)
  fs:SetJustifyH("LEFT")
  fs:SetText(text)
  local hit = CreateFrame("Frame", nil, parent)
  hit:SetPoint("TOPLEFT", x, y)
  hit:SetSize(w - 6, ROW_H)
  hit:EnableMouse(true)
  Tip(hit, title or text:gsub("\n", " "), help)
  return fs, hit
end

local function Header(parent, text, x, y)
  return Label(parent, text, "GameFontNormal", x, y)
end

-- A Blizzard push button; plain fallback only if the template is missing.
local function Button(parent, text, w, h, onClick)
  local b = try("Button", parent, "UIPanelButtonTemplate")
  if b and b.SetText then
    b:SetSize(w, h or 22)
    b:SetText(text)
  else
    b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(w, h or 22)
    b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    b:SetBackdropColor(0.14, 0.14, 0.17, 1)
    b:SetBackdropBorderColor(0.40, 0.34, 0.14, 1)
    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("CENTER")
    fs:SetText(text)
    b.label = fs
  end
  b:SetScript("OnClick", onClick)
  return b
end

-- [x] label    (the game's checkbox)
local function Check(parent, id, x, y, label, help, get, set)
  local c = try("CheckButton", parent, "UICheckButtonTemplate")
  if c and c.Text and c.SetChecked then
    c:SetSize(26, 26)
    c:SetPoint("TOPLEFT", x - 4, y)
    c.Text:SetText(label)
    c.Text:SetFontObject(GameFontHighlightSmall)
    if c.SetHitRectInsets and c.Text.GetStringWidth then c:SetHitRectInsets(0, -c.Text:GetStringWidth() - 4, 0, 0) end
    c:SetScript("OnClick", function(self) set(self:GetChecked() and true or false); O.Changed() end)
    Tip(c, label, help)
    O.controls[id] = c
    O.rows[#O.rows + 1] = function() c:SetChecked(get() and true or false) end
    return
  end
  RowLabel(parent, label, x, y + 2, nil, help)
  local b
  b = Button(parent, "", 50, 20, function() set(not get()); O.Changed() end)
  b:SetPoint("LEFT", parent, "TOPLEFT", x + LABEL_W, y - 11)
  Tip(b, label, help)
  O.controls[id] = b
  O.rows[#O.rows + 1] = function()
    local t = get() and "|cff40ff40On|r" or "|cff9d9d9dOff|r"
    if b.label then b.label:SetText(t) else b:SetText(t) end
  end
end

local function Window()
  local p = try("Frame", UIParent, "PortraitFrameTemplate", "HolyMathOptions")
  local blizzard = p and p.SetTitle
  if not blizzard then
    p = p or CreateFrame("Frame", "HolyMathOptions", UIParent, "BackdropTemplate")
    if p.SetBackdrop then
      p:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
        edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 32,
        insets = { left = 11, right = 12, top = 12, bottom = 11 } })
    end
  end
  p:SetSize(WIDTH, HEIGHT)
  p:SetPoint("CENTER")
  p:SetFrameStrata("DIALOG")
  p:SetMovable(true); p:EnableMouse(true); p:RegisterForDrag("LeftButton")
  p:SetClampedToScreen(true)
  p:SetToplevel(true)
  if blizzard then
    p:SetTitle("Holy Math")
    if p.SetPortraitToAsset then pcall(p.SetPortraitToAsset, p, "Interface\\Icons\\INV_Misc_Note_05") end
    -- The template's close button asks the game's panel manager to hide the window,
    -- and that goes through secure code that is blocked in combat. Our window is a
    -- plain frame: hide it directly, so it closes in combat too.
    if p.CloseButton and p.CloseButton.SetScript then
      p.CloseButton:SetScript("OnClick", function() p:Hide() end)
    end
    p.onCloseCallback = function() p:Hide() end
  else
    Label(p, "Holy Math", "GameFontNormal", MARGIN, -16)
    local close = try("Button", p, "UIPanelCloseButton")
    if close then close:SetPoint("TOPRIGHT", -4, -4); close:SetScript("OnClick", function() p:Hide() end) end
  end
  return p
end

local function Pane(p)
  local pane = CreateFrame("Frame", nil, p)
  pane:SetAllPoints(p)
  return pane
end

-- Fixed-width text cells, for the spell table.
local function Cell(parent, x, y, w, justify, font)
  local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
  fs:SetPoint("TOPLEFT", x, y)
  fs:SetWidth(w)
  fs:SetJustifyH(justify or "LEFT")
  fs:SetText("")
  return fs
end

local TABS = { { key = "settings", text = "Stats" }, { key = "use", text = "Enchants & consumables" }, { key = "math", text = "Math" },
               { key = "options", text = "Options" } }

function O.ShowTab(key)
  if key == "consumables" or key == "enchants" then key = "use" end   -- the two old tabs (gone in 2.12.0)
  O.tab = key
  if O.frame and O.frame.SetWidth then O.frame:SetWidth(MATH_WIDTH) end   -- every tab as wide
  if O.frame and O.frame.SetHeight then
    O.frame:SetHeight(key == "settings" and SETTINGS_HEIGHT or key == "use" and USE_HEIGHT or key == "options" and OPTIONS_HEIGHT or HEIGHT)
  end
  -- hide every other pane, then show this tab's
  for _, t in ipairs(TABS) do if t.key ~= key then O.panes[t.key]:Hide() end end
  for i, t in ipairs(TABS) do
    local pane, tab = O.panes[t.key], O.tabs[i]
    if t.key == key then pane:Show() end
    if tab.isBlizzard then
      if t.key == key and PanelTemplates_SelectTab then pcall(PanelTemplates_SelectTab, tab)
      elseif t.key ~= key and PanelTemplates_DeselectTab then pcall(PanelTemplates_DeselectTab, tab) end
    elseif tab.label then
      tab.label:SetText(t.key == key and ("|cffffd100" .. t.text .. "|r") or t.text)
    end
  end
  if O.frame and PanelTemplates_SetTab then
    for i, t in ipairs(TABS) do if t.key == key then pcall(PanelTemplates_SetTab, O.frame, i) end end
  end
  if O.frame and O.frame:IsShown() then O.Refresh() end   -- (opening the window refreshes too)
end

-- Blizzard's own tabs under the window (like the character window), plain buttons if missing.
local function Tabs(p)
  O.tabs = {}
  for i, t in ipairs(TABS) do
    local tab = try("Button", p, "PanelTabButtonTemplate", "HolyMathOptionsTab" .. i)
    if tab and tab.SetText then
      tab.isBlizzard = true
      tab:SetID(i)
      tab:SetText(t.text)
      if PanelTemplates_TabResize then pcall(PanelTemplates_TabResize, tab, 0) end
      tab:SetScript("OnClick", function() if PlaySound then pcall(PlaySound, 841) end; O.ShowTab(t.key) end)
    else
      tab = Button(p, t.text, 110, 24, function() O.ShowTab(t.key) end)
    end
    if i == 1 then tab:SetPoint("TOPLEFT", p, "BOTTOMLEFT", 12, 2)
    else tab:SetPoint("LEFT", O.tabs[i - 1], "RIGHT", 4, 0) end
    O.tabs[i] = tab
    O.controls["tab:" .. t.key] = tab
  end
  p.numTabs = #TABS
  if PanelTemplates_SetNumTabs then pcall(PanelTemplates_SetNumTabs, p, #TABS) end
end

local function Block(pane, x, y, w, h, title, help)
  local hit = CreateFrame("Frame", nil, pane)
  hit:SetPoint("TOPLEFT", x, y)
  hit:SetSize(w, h)
  hit:EnableMouse(true)
  Tip(hit, title, help)
  local fs = Label(pane, "", "GameFontHighlightSmall", x, y, w)
  fs:SetJustifyV("TOP")
  fs:SetHeight(h)
  return fs
end

local ROW_GAP = 16                      -- a sheet row's height (taller when its formula wraps)
local SCROLL_W = 26                     -- room for the game's scroll bar at the right

-- The game's own tooltip for a spell rank (hovering a line of Your spells).
local function ShowSpellTip(self)
  if not self.spellID or not GameTooltip then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  if not (GameTooltip.SetSpellByID and pcall(GameTooltip.SetSpellByID, GameTooltip, self.spellID)) then
    GameTooltip:SetText(self.title or "", 1, 1, 1)
  end
  GameTooltip:Show()
end

O.expanded = O.expanded or {}   -- spell key -> its ranks are open in Your spells

local function fmtInt(n) return tostring(math.floor((n or 0) + 0.5)) end
local function fmtHPM(v) return v == math.huge and "free" or string.format("%.2f", v) end

-- What a rank's line says in the last column: how much of your healing power
-- it gets, and (green) whether it is the spell's most efficient rank.
local function rankNote(rk)
  local full = rk.power >= 0.995
  local pct = math.floor(rk.power * 100 + 0.5)
  if rk.best then
    return "|cff40ff40most efficient|r|cff9d9d9d, " .. (full and "full power" or (pct .. "% power")) .. "|r"
  end
  return "|cff9d9d9d" .. (full and "full healing power" or (pct .. "% of your healing power")) .. "|r"
end

-- Math: a sheet of how every number in the window is worked out, with your
-- numbers in it and where each one comes from (Models/PriestMath.lua builds the
-- rows; this lays them out). A boxed value can be typed over: a number the model
-- uses becomes yours everywhere (db.overrides, until you put it back), a setting
-- your spell numbers use is set here and nowhere else.
local MATH_COLS = {   -- title, x, width, justify; then the revert icon
  { "Item", 0, 176, "LEFT" }, { "Formula", 176, 520, "LEFT" }, { "Value", 696, 90, "RIGHT" },
}
local REVERT_X = 790
-- Your spells (the sheet's first section) splits the Formula column into its own
-- columns; a spell's overheal sits in the Value column, as a setting.
local SPELL_COLS = {   -- title, x, width, justify, help
  { "Rank", 176, 44, "RIGHT", "Your highest rank of it." },
  { "Heal", 220, 64, "RIGHT", "One cast, all targets, after your overheal." },
  { "Mana", 284, 56, "RIGHT", "What one cast costs, with your talents." },
  { "Per mana", 340, 66, "RIGHT", "Healing per point of mana." },
  { "Per second", 406, 74, "RIGHT", "Healing per second of casting (instants count a global cooldown)." },
  { "Most efficient", 492, 200, "LEFT", "The rank of it that heals the most per point of mana. Often not your highest.\n\n" ..
    "Under a spell's ranks: how much of your healing power each rank gets. Ranks far below your level get " ..
    "less (down to 10%); the game's tooltip may not show this, but real heals have it." },
}
local SPELL_HELP = "Overheal: healing you expect to be wasted on players already at full health, for the whole spell " ..
  "(every rank). Click it to type your own."
local PAD = 4                       -- text inset in a cell
local MATH_TOP = TOP - 52           -- the sheet's first row (under the column titles)
local MATH_BOTTOM = 40              -- room for the line about your values at the bottom
local YOU = { 0.40, 0.73, 1.00 }

-- A flat colour (the grid's lines, stripes and boxes).
local function Flat(parent, layer, r, g, b, a)
  local t = parent.CreateTexture and parent:CreateTexture(nil, layer or "BACKGROUND")
  if not t then return nil end
  if t.SetColorTexture then t:SetColorTexture(r, g, b, a)
  elseif t.SetTexture then
    t:SetTexture("Interface\\Buttons\\WHITE8x8")
    if t.SetVertexColor then t:SetVertexColor(r, g, b, a) end
  end
  return t
end
local function Recolor(t, r, g, b, a)
  if not t then return end
  if t.SetColorTexture then t:SetColorTexture(r, g, b, a) elseif t.SetVertexColor then t:SetVertexColor(r, g, b, a) end
end
local function Vis(t, on) if t then if on then t:Show() else t:Hide() end end end

-- A box around an editable value (an input cell): dark inside, a 1-pixel frame.
local function Box(row)
  local b = { bg = Flat(row, "BORDER", 0, 0, 0, 0.45) }
  for _, side in ipairs({ "top", "bottom", "left", "right" }) do b[side] = Flat(row, "ARTWORK", 0.5, 0.44, 0.3, 0.9) end
  return b
end
local function PlaceBox(b, row, h)
  local cols = row.cols or MATH_COLS
  local x, w = cols[3][2] + 3, cols[3][3] - 6
  local y, bh = -2, h - 4
  local function at(t, tx, ty, tw, th)
    if not t then return end
    if t.ClearAllPoints then t:ClearAllPoints() end
    t:SetPoint("TOPLEFT", row, "TOPLEFT", tx, ty)
    t:SetSize(tw, th)
  end
  at(b.bg, x, y, w, bh)
  at(b.top, x, y, w, 1); at(b.bottom, x, y - bh + 1, w, 1)
  at(b.left, x, y, 1, bh); at(b.right, x + w - 1, y, 1, bh)
end
local function ShowBox(b, on, color)
  for _, k in ipairs({ "bg", "top", "bottom", "left", "right" }) do Vis(b[k], on) end
  if on then
    local c = color or { 0.5, 0.44, 0.3 }
    for _, k in ipairs({ "top", "bottom", "left", "right" }) do Recolor(b[k], c[1], c[2], c[3], 0.9) end
  end
end

local function plainText(t) return ((t or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- Hover: the whole row, its formula in full, where the number comes from, what a click does.
local function MathTip(owner, row)
  local r = row.data
  if not (r and GameTooltip) or r.head or r.note then return end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  if r.tipFn then
    r.tipFn(GameTooltip)
    return GameTooltip:Show()
  end
  if r.tbl == "cols" then
    GameTooltip:SetText("Your spells", 1, 1, 1)
    for _, c in ipairs(SPELL_COLS) do GameTooltip:AddLine(c[1] .. ": " .. c[5], nil, nil, nil, true) end
    GameTooltip:AddLine(SPELL_HELP, nil, nil, nil, true)
    return GameTooltip:Show()
  end
  GameTooltip:SetText(r.tipTitle or (r[1] or ""):gsub("^%s+", ""), 1, 1, 1)
  if r[2] and r[2] ~= "" then GameTooltip:AddLine(r[2] .. (r[3] ~= "" and (" = " .. r[3]) or ""), nil, nil, nil, true) end
  local e = r.edit
  if e and e.orig ~= nil then
    GameTooltip:AddLine(string.format("Typed by you. Before: %s (%s).", E.MathFormat(e.unit, e.orig),
      E.MATH_SOURCES[e.origSrc] or "worked out"), YOU[1], YOU[2], YOU[3], true)
  elseif E.MATH_SOURCES[r[4]] then
    GameTooltip:AddLine("Source: " .. E.MATH_SOURCES[r[4]], 0.62, 0.62, 0.62)
  else
    GameTooltip:AddLine("Worked out from the lines above.", 0.62, 0.62, 0.62)
  end
  if r.help then GameTooltip:AddLine(r.help, nil, nil, nil, true) end
  if e and e.id then
    GameTooltip:AddLine(e.orig ~= nil and "Click to change your value; right-click to put back the game's."
      or "Click to type your own value. It is used everywhere: Your spells, spell tooltips, what a stat is worth.", 0.25, 1, 0.25, true)
  elseif e and e.setting then
    GameTooltip:AddLine("Click to change this setting; right-click for its starting value.", 0.25, 1, 0.25, true)
  end
  GameTooltip:Show()
end

local function MathRow(i)
  local row = CreateFrame("Frame", nil, O.mathChild)
  row:SetSize(O.mathListW, ROW_GAP)
  if row.EnableMouse then row:EnableMouse(true) end
  -- the grid: a band behind section titles, every other row striped, lines between rows and columns
  row.band = Flat(row, "BACKGROUND", 0.55, 0.42, 0.1, 0.30)
  row.stripe = Flat(row, "BACKGROUND", 1, 1, 1, 0.04)
  for _, t in ipairs({ row.band, row.stripe }) do if t then t:SetAllPoints(row) end end
  row.hline = Flat(row, "BORDER", 1, 1, 1, 0.09)
  if row.hline then row.hline:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0); row.hline:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0); row.hline:SetHeight(1) end
  row.vlines = {}
  for _ = 1, #MATH_COLS do
    local v = Flat(row, "BORDER", 1, 1, 1, 0.07)
    if v then v:SetWidth(1) end
    row.vlines[#row.vlines + 1] = v
  end
  row.box = Box(row)
  row.cells = {}
  for n, c in ipairs(MATH_COLS) do
    local fs = Cell(row, c[2] + PAD, -3, c[3] - 2 * PAD, c[4])
    if fs.SetWordWrap then fs:SetWordWrap(n == 2) end      -- formulas wrap; the rest stay on one line
    row.cells[n] = fs
  end
  row.wide = Cell(row, PAD, -3, O.mathListW - 2 * PAD, "LEFT")   -- section titles and notes
  if row.wide.SetWordWrap then row.wide:SetWordWrap(true) end
  -- Your spells: its own columns, the game's [+]/[-] and list highlight (quest log, skills)
  row.tcells = {}
  for n, c in ipairs(SPELL_COLS) do
    local left = c[4] == "LEFT" and 12 or 0
    row.tcells[n] = Cell(row, c[2] + PAD + left, -3, c[3] - 2 * PAD - left, c[4])
  end
  local tg = row:CreateTexture(nil, "ARTWORK")
  if tg then tg:SetSize(14, 14); tg:SetPoint("TOPLEFT", row, "TOPLEFT", PAD, -1); tg:Hide() end
  row.toggle = tg
  local hl = row:CreateTexture(nil, "ARTWORK")   -- shown on hover by hand (a Frame, not a Button)
  if hl then
    hl:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0); hl:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -(O.mathListW - MATH_COLS[3][2]), 0)
    hl:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight"); hl:SetBlendMode("ADD"); hl:Hide()
  end
  row.hl = hl
  -- the value cell: click to type, right-click to put back
  local vb = CreateFrame("Button", nil, row)
  vb:SetSize(MATH_COLS[3][3], ROW_GAP)
  if vb.RegisterForClicks then vb:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
  vb:SetScript("OnClick", function(_, button)
    if button == "RightButton" then O.MathReset(row) else O.MathEdit(row) end
  end)
  vb:SetScript("OnEnter", function(self) MathTip(self, row) end)
  vb:SetScript("OnLeave", HideTip)
  row.valueBtn = vb
  -- the small revert arrow next to one of your values: puts the game's back
  local x = CreateFrame("Button", nil, row)
  x:SetSize(16, 16)
  x:SetPoint("TOPLEFT", row, "TOPLEFT", REVERT_X, -1)
  if x.SetNormalTexture then pcall(x.SetNormalTexture, x, "Interface\\Buttons\\UI-RefreshButton") end
  if x.SetHighlightTexture then pcall(x.SetHighlightTexture, x, "Interface\\Buttons\\ButtonHilight-Square", "ADD") end
  x:SetScript("OnClick", function() O.MathReset(row) end)
  Tip(x, "Put back", function()
    local e = row.data and row.data.edit
    if e and e.setting and e.default ~= nil then return "Back to its starting value: " .. E.MathFormat(e.unit, e.default) .. "." end
    return e and e.orig ~= nil and ("Use the game's value again: " .. E.MathFormat(e.unit, e.orig) .. ".") or "Use the game's value again."
  end)
  row.resetBtn = x
  -- a spell or rank line of Your spells: the game's tooltip; a spell's line also lights up and folds open
  row:SetScript("OnEnter", function(self)
    if self.click then Vis(self.hl, true) end
    if self.spellID then ShowSpellTip(self) else MathTip(self, row) end
  end)
  row:SetScript("OnLeave", function(self) Vis(self.hl, false); HideTip() end)
  row:SetScript("OnMouseUp", function(self) O.MathRowClick(self) end)
  O.mathRows[i] = row
  return row
end

-- A row's columns: the sheet's own.
local function LayoutRow(row, cols)
  if row.cols == cols then return end
  row.cols = cols
  for n, c in ipairs(MATH_COLS) do
    local fs, col = row.cells[n], cols[n]
    if fs.ClearAllPoints then fs:ClearAllPoints() end
    if col then
      fs:SetPoint("TOPLEFT", row, "TOPLEFT", col[2] + PAD, -3)
      fs:SetWidth(col[3] - 2 * PAD)
      if fs.SetJustifyH then fs:SetJustifyH(col[4]) end
    else
      fs:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -3)
      fs:SetWidth(1)
    end
    if not col then fs:SetText("") end
  end
  for n, v in ipairs(row.vlines) do
    if v then
      local col = cols[n + 1]
      local x = col and col[2] or (n == #cols and (cols[#cols][2] + cols[#cols][3])) or nil
      if v.ClearAllPoints then v:ClearAllPoints() end
      if x then
        v:SetPoint("TOPLEFT", row, "TOPLEFT", x, 0)
        v:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", x, 0)
      end
      v.inUse = x ~= nil
    end
  end
  local vb = row.valueBtn
  if vb.ClearAllPoints then vb:ClearAllPoints() end
  vb:SetPoint("TOPLEFT", row, "TOPLEFT", cols[3][2], 0)
  vb:SetWidth(cols[3][3])
end
-- the lines between a row's columns, on or off
local function ShowLines(row, on)
  for _, v in ipairs(row.vlines) do Vis(v, on and v.inUse) end
end

local function textHeight(fs)
  local h = fs.GetStringHeight and fs:GetStringHeight() or 0
  return (type(h) == "number" and h > 0) and h or 12
end

function O.LayoutTitles(cols)
  local top = O.mathTop or MATH_TOP
  if not O.mathTitles or (O.titleCols == cols and O.titleTop == top) then return end
  O.titleCols, O.titleTop = cols, top
  for n, fs in ipairs(O.mathTitles) do
    local c = cols[n]
    if fs.ClearAllPoints then fs:ClearAllPoints() end
    if c then
      fs:SetPoint("TOPLEFT", O.mathPane, "TOPLEFT", LEFT + c[2] + PAD, top + 15)
      fs:SetWidth(c[3] - 2 * PAD)
      if fs.SetJustifyH then fs:SetJustifyH(c[4]) end
      fs:SetText(c[1])
    else
      fs:SetPoint("TOPLEFT", O.mathPane, "TOPLEFT", LEFT, top + 15)
      fs:SetText("")
    end
  end
end

local function BuildMathPane(pane)
  O.mathPane = pane
  local W = MATH_WIDTH - 2 * MARGIN
  local y = TOP
  Header(pane, "How the numbers are worked out", LEFT, y)
  Label(pane, "|cff9d9d9dClick a boxed value to type your own (|r|cff66bbffblue|r|cff9d9d9d: yours, used everywhere); " ..
    "right-click it or its arrow to put it back. Hover a line for where its number comes from.|r",
    "GameFontHighlightSmall", LEFT, y - 18, W)
  O.mathListW = W - SCROLL_W
  -- column titles, like a sheet's
  O.mathTitles = {}
  for n in ipairs(MATH_COLS) do
    O.mathTitles[n] = Cell(pane, LEFT + PAD, MATH_TOP + 15, 10, "LEFT", "GameFontNormalSmall")
  end
  O.LayoutTitles(MATH_COLS)
  local under = Flat(pane, "BORDER", 1, 0.82, 0, 0.35)
  if under then under:SetSize(O.mathListW, 1) end
  O.mathUnder = under
  -- the table (its column titles too) in the game's dark inset, as the Stats tab's
  local inset = try("Frame", pane, "InsetFrameTemplate")
  O.mathInset = inset
  local sf = try("ScrollFrame", pane, "UIPanelScrollFrameTemplate") or CreateFrame("ScrollFrame", nil, pane)
  sf.scrollBarHideable = true
  if not sf.ScrollBar and sf.EnableMouseWheel then
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(self, d)
      local maxS = self.GetVerticalScrollRange and self:GetVerticalScrollRange() or 0
      local v = (self.GetVerticalScroll and self:GetVerticalScroll() or 0) - d * ROW_GAP * 3
      self:SetVerticalScroll(math.max(0, math.min(maxS, v)))
    end)
  end
  local child = CreateFrame("Frame", nil, sf)
  child:SetSize(O.mathListW, ROW_GAP)
  if sf.SetScrollChild then sf:SetScrollChild(child) end
  O.mathScroll, O.mathChild, O.mathRows = sf, child, {}
  O.PlaceSheet()
end

-- The sheet (its column titles, inset and scroll) under the line above it.
function O.PlaceSheet()
  local W = MATH_WIDTH - 2 * MARGIN
  local top = MATH_TOP
  if O.mathTop == top then return end
  O.mathTop = top
  local pane = O.mathPane
  local function at(f, x, y)
    if not f then return end
    if f.ClearAllPoints then f:ClearAllPoints() end
    f:SetPoint("TOPLEFT", pane, "TOPLEFT", x, y)
  end
  at(O.mathUnder, LEFT, top)
  if O.mathInset then
    at(O.mathInset, LEFT - 4, top + 22)
    O.mathInset:SetSize(W + 8, 22 + HEIGHT + top - MATH_BOTTOM + 6)
  end
  at(O.mathScroll, LEFT, top)
  O.mathScroll:SetSize(O.mathListW, HEIGHT + top - MATH_BOTTOM)
  O.LayoutTitles(O.titleCols or MATH_COLS)
end

-- One edit box for the whole sheet, moved onto the cell you click (the rows are
-- refilled on every change, so a box per row would lose what you are typing).
local function MathEditBox()
  if O.mathEdit then return O.mathEdit end
  local eb = try("EditBox", O.mathChild, "InputBoxTemplate") or CreateFrame("EditBox", nil, O.mathChild)
  if eb.SetAutoFocus then eb:SetAutoFocus(false) end
  if eb.SetFontObject then eb:SetFontObject("GameFontHighlightSmall") end
  if eb.SetJustifyH then eb:SetJustifyH("RIGHT") end
  if eb.SetMaxLetters then eb:SetMaxLetters(20) end
  eb:SetScript("OnEnterPressed", function(self) O.MathCommit(self:GetText()) end)
  eb:SetScript("OnTabPressed", function(self) O.MathCommit(self:GetText()) end)
  eb:SetScript("OnEscapePressed", function() O.MathCancel() end)
  eb:SetScript("OnEditFocusLost", function() O.MathCancel() end)
  eb:Hide()
  O.mathEdit = eb
  return eb
end

local function editing() return O.mathEdit and O.mathEdit.row ~= nil end

function O.MathEdit(row)
  local e = row and row.data and row.data.edit
  if not e then return end
  local eb = MathEditBox()
  if eb.row and eb.row ~= row and eb.row.cells then eb.row.cells[3]:SetText(eb.shown3) end   -- the cell it leaves gets its value back
  eb.row, eb.shown3 = row, row.cells[3].text or (row.cells[3].GetText and row.cells[3]:GetText())
  if eb.SetParent then eb:SetParent(row) end
  if eb.ClearAllPoints then eb:ClearAllPoints() end
  local cols = row.cols or MATH_COLS
  eb:SetPoint("TOPLEFT", row, "TOPLEFT", cols[3][2] + 8, 0)   -- the template's frame reaches ~5 px past its text
  eb:SetSize(cols[3][3] - 14, math.max(18, row.h or ROW_GAP))
  if eb.SetFrameLevel and row.GetFrameLevel then eb:SetFrameLevel(row:GetFrameLevel() + 5) end
  eb:SetText(E.MathEditText(e.unit, e.raw))
  row.cells[3]:SetText("")
  eb:Show()
  if eb.SetFocus then eb:SetFocus() end
  if eb.HighlightText then eb:HighlightText() end
end

local function closeEdit()
  local eb = O.mathEdit
  if not (eb and eb.row) then return end
  eb.row = nil                                   -- first, so losing focus doesn't cancel twice
  if eb.ClearFocus then eb:ClearFocus() end
  eb:Hide()
end

function O.MathCancel()
  if not editing() then return end
  closeEdit()
  O.FillMath(O.mathState)                       -- puts the value back (and catches up if something changed)
end

local function setSetting(path, v)
  local t = db().settings
  for i = 1, #path - 1 do t[path[i]] = t[path[i]] or {}; t = t[path[i]] end
  t[path[#path]] = v
end

local function complain(msg)
  if UIErrorsFrame and UIErrorsFrame.AddMessage then UIErrorsFrame:AddMessage(msg, 1, 0.1, 0.1) end
  if PlaySound then pcall(PlaySound, 846) end
end

-- What you typed into the box: your value, the game's again, or a setting.
function O.MathCommit(text)
  if not editing() then return end
  local row = O.mathEdit.row
  local e = row.data.edit
  local blank = not text or text:match("^%s*$")
  local v = not blank and E.MathParse(e.unit, text)
  if e.id then
    local game = e.orig ~= nil and e.orig or e.raw
    local same = v and (E.MathFormat(e.unit, v) == E.MathFormat(e.unit, game))
    if blank or same then
      db().overrides[e.id] = nil                  -- empty, or the game's own number: back to the game's
    elseif v and E.OverrideOK(e.id, v) then
      db().overrides[e.id] = v
    else
      return complain("Holy Math: " .. tostring(text) .. " can't be used here.")
    end
  elseif e.setting then
    local ok = v and E.MathSettingValue(e.setting, v)
    if not ok then return complain("Holy Math: " .. tostring(text) .. " can't be used for this setting.") end
    setSetting(e.setting, ok)
  end
  closeEdit()
  O.Changed(true)
end

-- A setting's starting value (what Defaults puts back), or nil.
local defaults   -- (the same all session)
function O.SettingDefault(path)
  defaults = defaults or ns.ClassDefaults(ns.model).settings
  local d = defaults
  for _, k in ipairs(path) do d = type(d) == "table" and d[k] or nil end
  return type(d) == "number" and d or nil
end

-- Right-click or the arrow: your value goes, or a setting goes back to its starting value.
function O.MathReset(row)
  local e = row and row.data and row.data.edit
  if not e then return end
  if editing() then closeEdit() end
  if e.id then
    if db().overrides[e.id] == nil then return end
    db().overrides[e.id] = nil
  elseif e.setting then
    local d = O.SettingDefault(e.setting)
    if d == nil then return end
    setSetting(e.setting, d)
  end
  O.Changed(true)
end

function O.FillMath(S)
  if not O.mathRows then return end
  O.mathState = S
  if editing() then O.mathStale = true; return end   -- never under your typing
  O.mathStale = false
  local ok, rows = pcall(E.MathPage, S, nil, nil, O.expanded)
  if not ok then
    if ns.LogError then ns.LogError("math", rows) end
    rows = { { note = "Could not work this out (/hm dump saves the error)." } }
  end
  if #rows == 0 then rows = { { note = "No numbers yet." } } end
  local cols = MATH_COLS
  O.LayoutTitles(cols)
  local y, stripe = 0, 0
  O.mathAnchors = {}
  for i, r in ipairs(rows) do
    local row = O.mathRows[i] or MathRow(i)
    row.data = r
    LayoutRow(row, (r.tbl or r.head or r.note) and MATH_COLS or cols)
    for _, c in ipairs(row.cells) do c:SetText("") end
    row.wide:SetText("")
    local h
    local data = not (r.head or r.note)
    Vis(row.band, r.head); Vis(row.hline, data or r.head)
    ShowLines(row, data)
    row.valueBtn:Hide(); row.resetBtn:Hide()
    -- rows are reused as the page changes: the spell table's bits start off
    for _, tc in ipairs(row.tcells) do tc:SetText("") end
    Vis(row.toggle, false); Vis(row.hl, false)
    row.click, row.spellID, row.title = nil, nil, nil
    if row.wide.ClearAllPoints then row.wide:ClearAllPoints() end
    row.wide:SetPoint("TOPLEFT", PAD, -3)
    if r.head then
      if i > 1 then y = y + 6 end
      if r.anchor then O.mathAnchors[r.anchor] = y end
      -- a section inside the one before (one cast of each spell): lighter, indented
      row.wide:SetFontObject(r.sub and "GameFontNormalSmall" or "GameFontNormal")
      Recolor(row.band, 0.55, 0.42, 0.1, r.sub and 0.14 or 0.30)
      if r.sub then row.wide:SetPoint("TOPLEFT", PAD + 12, -3) end
      row.wide:SetText(r.head)
      h = math.max(20, textHeight(row.wide) + 6)
      stripe = 0
      Vis(row.stripe, false); ShowBox(row.box, false)
    elseif r.tbl == "cols" then
      -- column titles inside a section (Your spells); hover: what each one means
      Vis(row.stripe, false); ShowBox(row.box, false)
      ShowLines(row, true)
      local c = row.cells
      c[1]:SetText("|cffffd100Spell|r"); c[3]:SetText("|cffffd100Overheal|r")
      for n, col in ipairs(SPELL_COLS) do row.tcells[n]:SetText("|cffffd100" .. col[1] .. "|r") end
      if c[1].ClearAllPoints then c[1]:ClearAllPoints() end
      c[1]:SetPoint("TOPLEFT", PAD, -3); c[1]:SetWidth(MATH_COLS[1][3] - 2 * PAD)
      h = ROW_GAP + 2
      stripe = 0
    elseif r.note then
      row.wide:SetFontObject("GameFontHighlightSmall")
      row.wide:SetText("|cff9d9d9d" .. r.note .. "|r")
      h = textHeight(row.wide) + 6
      Vis(row.stripe, false); ShowBox(row.box, false)
    else
      stripe = stripe + 1
      Vis(row.stripe, stripe % 2 == 0)
      local c, e = row.cells, r.edit
      local mine = e and e.orig ~= nil
      c[1]:SetText((r[1]:gsub("^%s+", ""))); c[2]:SetText("|cffc8c8c8" .. r[2] .. "|r")
      c[3]:SetText(mine and ("|cff66bbff" .. r[3] .. "|r") or ("|cffffffff" .. r[3] .. "|r"))
      row.src = r[4]
      -- sub-lines (two leading spaces) sit indented under their line
      if c[1].ClearAllPoints then c[1]:ClearAllPoints() end
      local indent = r[1]:match("^%s%s") and 10 or 0
      if r.tbl then
        -- Your spells: a spell (its highest rank) after its [+]/[-], or one of its ranks
        local sr, rk = r.spell, r.rank
        local v = rk or { heal = sr.topHeal, cost = sr.topCost, hpm = sr.topHPM, hps = sr.topHPS }
        local tc = row.tcells
        c[2]:SetText("")
        if not rk then c[1]:SetText("|cffffffff" .. r[1] .. "|r") end
        tc[1]:SetText(rk and "" or tostring(sr.top))
        tc[2]:SetText(fmtInt(v.heal)); tc[3]:SetText(fmtInt(v.cost))
        tc[4]:SetText((rk and rk.best) and ("|cff40ff40" .. fmtHPM(v.hpm) .. "|r") or fmtHPM(v.hpm))
        tc[5]:SetText(fmtInt(v.hps))
        if rk then tc[6]:SetText(rankNote(rk))
        elseif sr.bestRank == sr.top then tc[6]:SetText("|cff9d9d9dyour highest|r")
        else tc[6]:SetText(string.format("Rank %d  |cff40ff40%.2f|r per mana", sr.bestRank, sr.bestHPM)) end
        indent = rk and 30 or 18
        if not rk and row.toggle then
          row.toggle:SetTexture(r.open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
          row.toggle:Show()
        end
        row.click = not rk and { "spell", sr.key } or nil
        row.spellID = rk and rk.id or sr.id
        row.title = sr.name .. (rk and (" (Rank " .. rk.rank .. ")") or "")
      end
      c[1]:SetPoint("TOPLEFT", PAD + indent, -3); c[1]:SetWidth(MATH_COLS[1][3] - 2 * PAD - indent)
      h = math.max(ROW_GAP + 2, textHeight(c[2]) + 6)
      if e then
        PlaceBox(row.box, row, h)
        ShowBox(row.box, true, mine and YOU or nil)
        row.valueBtn:SetHeight(h); row.valueBtn:Show()
        -- the arrow: your value, or a setting changed from its starting value
        if e.setting then e.default = O.SettingDefault(e.setting) end
        if mine or (e.default ~= nil and math.abs(e.raw - e.default) > 1e-9) then row.resetBtn:Show() end
      else
        ShowBox(row.box, false)
      end
    end
    row.h = h
    if row.ClearAllPoints then row:ClearAllPoints() end
    row:SetPoint("TOPLEFT", O.mathChild, "TOPLEFT", 0, -y)
    row:SetHeight(h)
    row:Show()
    y = y + h
  end
  for i = #rows + 1, #O.mathRows do O.mathRows[i]:Hide(); O.mathRows[i].data = nil end
  O.mathChild:SetHeight(math.max(1, y))
  return rows
end

-- A click on a spell's line in Your spells folds its ranks out or in. (A rank's
-- line is only looked at: hover it for the game's tooltip.)
function O.MathRowClick(row)
  local c = row and row.click
  if not c then return end
  if editing() then closeEdit() end
  O.expanded[c[2]] = not O.expanded[c[2]] or nil
  if PlaySound then pcall(PlaySound, O.expanded[c[2]] and 856 or 857) end
  O.FillMath(O.mathState or ns.State())
end

-- Show the Math tab, scrolled to a section ("spells": Your spells; "worth": what a
-- stat is worth), or where it was.
function O.ShowMath(anchor)
  O.ShowTab("math")
  local sf = O.mathScroll
  local function scroll()
    local y = anchor and O.mathAnchors and O.mathAnchors[anchor]
    if sf and sf.SetVerticalScroll and y then
      local range = sf.GetVerticalScrollRange and sf:GetVerticalScrollRange() or y
      sf:SetVerticalScroll(math.min(y, math.max(0, range or 0)))
    end
  end
  if sf and sf.UpdateScrollChildRect then pcall(sf.UpdateScrollChildRect, sf) end
  scroll()
  if C_Timer and C_Timer.After then C_Timer.After(0, scroll) end   -- the range catches up a frame later
end

-- At the bottom of every tab while any of your values is in use.
local function YourValuesLine(frame)
  local b = CreateFrame("Frame", nil, frame)
  b:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -MARGIN + 4, 14)
  b:SetSize(470, 22)
  local reset = Button(b, "Put all back", 104, 22, function()
    if editing() then closeEdit() end
    db().overrides = {}
    O.Changed(true)
  end)
  reset:SetPoint("RIGHT", b, "RIGHT", 0, 0)
  O.controls.ResetValues = reset
  local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  fs:SetPoint("RIGHT", reset, "LEFT", -8, 0)
  fs:SetJustifyH("RIGHT")
  b.text = fs
  local hit = CreateFrame("Frame", nil, b)
  hit:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
  hit:SetSize(470 - 110, 22)
  if hit.EnableMouse then hit:EnableMouse(true) end
  local function list()
    local lines = {}
    for id, v in pairs(db().overrides or {}) do
      if E.OverrideOK(id, v) then lines[#lines + 1] = E.OverrideLabel(id) .. ": " .. E.MathFormat(E.OverrideUnit(id), v) end
    end
    table.sort(lines)
    return "Values you typed on the Math tab, used instead of the game's in every number " ..
      "(stat values, Your spells, spell tooltips):\n\n" .. table.concat(lines, "\n")
  end
  Tip(hit, "Your values", list)
  Tip(reset, "Put all back", "Use the game's own values again everywhere. Your settings stay as they are.")
  b:Hide()
  O.yourValues = b
end

function O.FillYourValues()
  local b = O.yourValues
  if not b then return end
  local n = ns.OverrideCount and ns.OverrideCount() or 0
  if n == 0 then b:Hide(); return end
  b.text:SetText(string.format("|cff66bbff%d value%s typed by you on the Math tab %s in every number|r",
    n, n == 1 and "" or "s", n == 1 and "is" or "are"))
  b:Show()
end

-- Tooltips, on the Options tab: the item lines, the spell lines.
local function TooltipSettings(p, x, y)
  local tips = function() return db().tooltips end
  local function opt(id, oy, label, help, key)
    Check(p, id, x, oy, label, help,
      function() return tips()[key] ~= false end, function(v) tips()[key] = v end)
  end
  Header(p, "Tooltips", x, y)
  Check(p, "tipItems", x, y - 24, "Show Holy Math on item tooltips",
    "Whether the item is better than what you wear, and by how much, in healing power: what each of its stats is worth " ..
    "to your spec in raid logs, with your talents and buffs. Set bonuses it completes or breaks, and an enchant on it, " ..
    "have a line of their own. Hold Shift for what each stat gives.",
    ns.ItemLines, ns.SetItemLines)
  opt("tipSpells", y - 48, "Show Holy Math on spell tooltips",
    "Lines on the tooltips of the healing spells you know: that rank's expected heal (with crits), heal per mana " ..
    "and per second before overheal, and which of your ranks is the most efficient (heals the most per mana).\n\n" ..
    "Hold Shift for the math: base heal + coefficient x healing power, talents, crits and your overheal, " ..
    "then every rank side by side.\n\nThe game's own spell tooltip can leave out downranking (in dungeons " ..
    "especially), so a downranked rank says what it really heals.", "spells")
end

-- Items, on the Options tab: the upgrade arrows on your bag and bank items (BagArrows.lua).
local function ItemSettings(p, x, y)
  local tips = function() return db().tooltips end
  Header(p, "Items", x, y)
  Check(p, "tipBagArrows", x, y - 24, "Show upgrade arrows in your bags and bank",
    "A green arrow on the icon of each item in your bags and bank that its tooltip calls an upgrade, and a " ..
    "red one pointing down on a downgrade. Same number as the tooltip: nothing on items that aren't gear " ..
    "for you, that you can't use, or that are about equal.",
    function() return tips().bagArrows ~= false end,
    function(v) tips().bagArrows = v; if ns.BagArrows then ns.BagArrows.Refresh() end end)
end

-- Action bars, on the Options tab: the numbers on your action buttons (ActionBars.lua),
-- each switch in its number's colour, and the corner marks.
local function ActionBarSettings(p, x, y)
  local AB = ns.ActionBars
  local bars = function() return db().actionBars end
  local function opt(id, ox, oy, label, help, key)
    Check(p, id, x + ox, oy, label, help,
      function() return bars()[key] ~= false end,
      function(v) bars()[key] = v; if AB then AB.Refresh() end end)
  end
  Header(p, "Numbers on your action bars", x, y)
  opt("barShow", 0, y - 24, "Show Holy Math on your action bars",
    "Numbers on the action buttons of the healing spells you know, for the rank on the button: the same as its " ..
    "spell tooltip (before overheal, on your target). Blizzard's bars, Bartender4, ElvUI and Dominos.", "show")
  local help = {
    expected = "What the rank heals in one cast, with crits (a shield: what it absorbs).",
    hpm = "Heal per mana: the expected heal over the spell's mana cost. Green on your most efficient rank, " ..
      "orange on a downranked one (the marks below).",
    hps = "Heal per second: the expected heal over its cast time (or the global cooldown).",
    oom = "How many times you can cast it back to back with the mana you have now, counting the mana you " ..
      "regenerate while casting (Meditation). Cooldowns aren't counted.",
  }
  local oy = y - 48
  for _, n in ipairs(AB and AB.NUMBERS or {}) do
    opt("bar:" .. n.key, 18, oy, AB.Hex(n.color) .. n.name .. "|r |cff9d9d9d(" .. n.where .. ")|r", help[n.key], n.key)
    oy = oy - 24
  end
  opt("bar:best", 18, oy, AB and (AB.Hex(AB.MARKS.best) .. "Mark your most efficient rank|r") or "Mark your most efficient rank",
    "The heal per mana in green on the rank that heals the most per mana (the spell tooltip's green rank); " ..
    "a green square in the top left corner when the heal per mana is switched off.", "best")
  opt("bar:downranked", 18, oy - 24, AB and (AB.Hex(AB.MARKS.downranked) .. "Mark a downranked rank|r") or "Mark a downranked rank",
    "The heal per mana in orange on a rank that gets less of your healing power because it is low for your " ..
    "level (12 levels past the next rank); an orange square when the heal per mana is switched off. " ..
    "Your most efficient rank stays green.", "downranked")
end

---------------------------------------------------------------------------
-- Profiles (Core.lua ns.Profiles): top right of the window, on both tabs.
--   Profile  [ 3 bounces  v ]
-- The menu lists every profile (hover: how it differs from your settings), then New / Rename / Delete. The
-- loaded profile saves itself: every change goes into it (Core.lua P.Sync). Names are asked for in the game's own popup (StaticPopup). Without the
-- game's dropdown (WowStyle1) there are no profiles in the window; /hm profile
-- still works.
---------------------------------------------------------------------------
local function editBoxOf(dialog)
  return dialog and ((dialog.GetEditBox and dialog:GetEditBox()) or dialog.editBox or dialog.EditBox)
end

-- Ask for a name; accept(name) returns an error text to ask again with, or nil.
function O.AskName(prompt, default, accept)
  if not (StaticPopupDialogs and StaticPopup_Show) then return end
  StaticPopupDialogs.HOLYMATH_PROFILE_NAME = StaticPopupDialogs.HOLYMATH_PROFILE_NAME or {
    text = "%s", button1 = ACCEPT or "Accept", button2 = CANCEL or "Cancel",
    hasEditBox = true, maxLetters = ns.Profiles.MAX_NAME, timeout = 0, whileDead = true,
    hideOnEscape = true, preferredIndex = 3,
    OnShow = function(self, data)
      local eb = editBoxOf(self)
      if eb then eb:SetText(data and data.default or ""); if eb.HighlightText then eb:HighlightText() end end
    end,
    OnAccept = function(self, data) data.done(editBoxOf(self) and editBoxOf(self):GetText()) end,
    EditBoxOnEnterPressed = function(eb, data)
      if StaticPopup_Hide then StaticPopup_Hide("HOLYMATH_PROFILE_NAME") end
      data.done(eb:GetText())
    end,
    EditBoxOnEscapePressed = function() if StaticPopup_Hide then StaticPopup_Hide("HOLYMATH_PROFILE_NAME") end end,
  }
  local data = { default = default }
  data.done = function(text)
    local problem = accept(text)
    if problem then   -- ask again, saying why
      local again = function() O.AskName(problem .. "\n\n" .. prompt, text, accept) end
      if C_Timer and C_Timer.After then C_Timer.After(0, again) else again() end
    end
  end
  StaticPopup_Show("HOLYMATH_PROFILE_NAME", prompt, nil, data)
end

local function nameProblem(name, except)
  local P = ns.Profiles
  local clean = P.CleanName(name)
  if not clean then return "|cffff5050A name needs 1 to " .. P.MAX_NAME .. " letters.|r" end
  for _, n in ipairs(P.List()) do
    if n ~= except and n:lower() == clean:lower() then return "|cffff5050There is already a profile called \"" .. n .. "\".|r" end
  end
end

function O.NewProfile()
  O.AskName("Name for a new profile with your settings now:", "", function(text)
    local problem = nameProblem(text)
    if problem then return problem end
    ns.Profiles.Save(text)
    O.Changed(true)
  end)
end

function O.RenameProfile(old)
  O.AskName("New name for \"" .. old .. "\":", old, function(text)
    local problem = nameProblem(text, old)
    if problem then return problem end
    ns.Profiles.Rename(old, text)
    O.Changed(true)
  end)
end

function O.DeleteProfile(name)
  if not (StaticPopupDialogs and StaticPopup_Show) then return end
  StaticPopupDialogs.HOLYMATH_PROFILE_DELETE = StaticPopupDialogs.HOLYMATH_PROFILE_DELETE or {
    text = "Delete the profile \"%s\"? Your settings now stay as they are.",
    button1 = DELETE or "Delete", button2 = CANCEL or "Cancel",
    timeout = 0, whileDead = true, hideOnEscape = true, showAlert = true, preferredIndex = 3,
    OnAccept = function(_, data) ns.Profiles.Delete(data); O.Changed(true) end,
  }
  StaticPopup_Show("HOLYMATH_PROFILE_DELETE", name, nil, name)
end

local function profileHelp() return "Keep several sets of the Math tab's settings under names and switch between them here: " ..
  "overheal per spell, " .. (E.SPELL_SUMMARY or "your spells") .. ". The loaded profile saves itself: whatever you change goes into it.\n\n" ..
  "Hover one in the list to see how it differs from your settings. They change your spell numbers, not what gear is worth.\n\n" ..
  "Values you typed over the game's on the Math tab (your stats, talents) are not part of a profile. " ..
  "/hm profile <name> loads one from a macro." end

local function profileTip(tooltip, name)
  local P = ns.Profiles
  tooltip:SetText(name, 1, 1, 1)
  local diff = P.Diff(name)
  if name == P.Loaded() then
    tooltip:AddLine("Loaded: what you change is saved into it.", nil, nil, nil, true)
  elseif #diff == 0 then
    tooltip:AddLine("The same as your settings now.", nil, nil, nil, true)
  else
    tooltip:AddLine("Differs from your settings now:", nil, nil, nil, true)
    for _, l in ipairs(diff) do tooltip:AddLine("  " .. l, 1, 1, 1) end
  end
end

local function ProfileControls(frame)
  local dd = try("DropdownButton", frame, "WowStyle1DropdownTemplate")
  if not (dd and dd.SetupMenu) then return end
  local P = ns.Profiles
  dd:SetSize(190, 26)
  dd:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -MARGIN, -30)
  local label = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  label:SetPoint("RIGHT", dd, "LEFT", -8, 0)
  label:SetText("Profile")
  if dd.SetDefaultText then dd:SetDefaultText("None") end
  local function isSelected(name) return P.Loaded() == name end
  local function setSelected(name) P.Load(name); O.Changed(true) end
  dd:SetupMenu(function(_, root)
    local names = P.List()
    if #names == 0 and root.CreateTitle then root:CreateTitle("No profiles yet") end
    for _, n in ipairs(names) do
      local radio = root:CreateRadio(n, isSelected, setSelected, n)
      if radio and radio.SetTooltip then radio:SetTooltip(function(tooltip) profileTip(tooltip, n) end) end
    end
    if not root.CreateButton then return end
    if root.CreateDivider then root:CreateDivider() end
    root:CreateButton("New profile...", O.NewProfile)
    local cur = P.Loaded()
    if cur then
      root:CreateButton("Rename \"" .. cur .. "\"...", function() O.RenameProfile(cur) end)
      root:CreateButton("Delete \"" .. cur .. "\"...", function() O.DeleteProfile(cur) end)
    end
  end)
  if dd.SetSelectionTranslator then dd:SetSelectionTranslator(function() return P.Loaded() or "None" end) end
  Tip(dd, "Profiles", profileHelp)
  O.controls.profile = dd
  O.rows[#O.rows + 1] = function() if dd.GenerateMenu then pcall(dd.GenerateMenu, dd) end end
end

-- "Holy Math 1.0.1", from the .toc (the packager writes the release's version
-- there; a copy straight from the repository still has its placeholder).
function O.VersionText()
  local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  local ok, v = false, nil
  if get then ok, v = pcall(get, ADDON, "Version") end
  if not ok or type(v) ~= "string" or v == "" then return "Holy Math" end
  if v:find("@", 1, true) then return "Holy Math (development copy)" end
  return "Holy Math " .. v
end

local function Build()
  if O.frame then return end
  local p = Window()
  p:SetScript("OnDragStart", p.StartMoving)
  p:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, rel, x, y = self:GetPoint()
    HolyMathDB.ui = { point = point, rel = rel, x = x, y = y }
  end)
  p:SetScript("OnShow", function(self)
    if PlaySound then pcall(PlaySound, 839) end   -- the sound Blizzard windows open with
    O.Refresh(true)
  end)
  p:SetScript("OnHide", function() if PlaySound then pcall(PlaySound, 840) end end)
  if UISpecialFrames then table.insert(UISpecialFrames, "HolyMathOptions") end   -- Esc closes it
  local ui = HolyMathDB.ui
  if ui and ui.point then p:ClearAllPoints(); p:SetPoint(ui.point, UIParent, ui.rel or ui.point, ui.x or 0, ui.y or 0) end

  O.panes = { settings = Pane(p), use = Pane(p), math = Pane(p), options = Pane(p) }
  local frame = p
  p = O.panes.settings

  -- The Stats tab: what each stat is worth to you, in the Math tab's look (gold section bands,
  -- striped rows). Only gear: what your spell numbers count with is set on the Math tab.
  --   Holy Priest  from raid logs, with your talents and buffs          [Your spells and overheal]
  --   +--------------------------------------------+---------------------------------------------+
  --   | What a point on your gear is worth         | From raid logs: Holy Priest                 |
  --   | Healing power |                    | 1.00  | 1 mana in your pool               | 0.0426  |
  --   | MP5           | mana back every 5 s| 1.75  | 1 MP5                             |  1.75   |
  --   | ...                                        | ...                                         |
  --   +--------------------------------------------+---------------------------------------------+
  --   All in healing power ...
  local W = MATH_WIDTH - 2 * MARGIN
  local y = TOP
  local ohb = Button(p, "Your spells and overheal", 176, 22, function() O.ShowMath("spells") end)
  ohb:SetPoint("TOPLEFT", p, "TOPLEFT", LEFT + W - 176, y)
  Tip(ohb, "Your spells", "Opens the Math tab at Your spells: every healing spell you know, all its ranks, " ..
    "the most efficient one, and the overheal you expect for it. What else your spell numbers count with " ..
    "is set there too, in each spell's working.")
  O.controls.YourSpells = ohb

  -- your spec, and where the numbers come from (or why there are none)
  O.spec = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  O.spec:SetPoint("TOPLEFT", LEFT, y - 4)
  O.spec:SetJustifyH("LEFT")
  O.spec:SetText("")
  O.specNote = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  O.specNote:SetPoint("BOTTOMLEFT", O.spec, "BOTTOMRIGHT", 6, 1)
  O.specNote:SetJustifyH("LEFT")
  local rhit = CreateFrame("Frame", nil, p)
  rhit:SetPoint("TOPLEFT", LEFT, y - 2)
  rhit:SetSize(W - 190, 18)
  rhit:EnableMouse(true)
  Tip(rhit, "Where this comes from", function()
    return "Holy Math counts gear with what each stat was worth to healers of your spec as they really played in " .. ns.RaidValues.KILLS ..
      " raid boss kills on Warcraft Logs (December 2026). Your spec is the talent tree you have the most points in. " ..
      "There is nothing to set: your talents, race, buffs and stats are read from the game.\n\n" ..
      "It is for raids only: dungeons are not in it."
  end)

  -- a table's pieces on pane tp, its two columns at CX, CW wide: a section's gold band, and
  -- a row's grid (every other one striped, a line under it, lines between its columns)
  local CW = math.floor((W - 12) / 2)
  local CX = { LEFT + 2, LEFT + 2 + CW + 8 }
  local RH, SH = 22, 22
  local function band(tp, col, by, title)
    local t = Flat(tp, "BACKGROUND", 0.55, 0.42, 0.1, 0.30)
    if t then t:SetPoint("TOPLEFT", tp, "TOPLEFT", CX[col], by); t:SetSize(CW, SH) end
    local l = Flat(tp, "BORDER", 1, 0.82, 0, 0.25)
    if l then l:SetPoint("TOPLEFT", tp, "TOPLEFT", CX[col], by - SH + 1); l:SetSize(CW, 1) end
    Label(tp, title, "GameFontNormal", CX[col] + 6, by - 4)
    return by - SH
  end
  local function grid(tp, col, ry, h, n, cols)
    if n % 2 == 0 then
      local st = Flat(tp, "BACKGROUND", 1, 1, 1, 0.04)
      if st then st:SetPoint("TOPLEFT", tp, "TOPLEFT", CX[col], ry); st:SetSize(CW, h) end
    end
    local hl = Flat(tp, "BORDER", 1, 1, 1, 0.09)
    if hl then hl:SetPoint("TOPLEFT", tp, "TOPLEFT", CX[col], ry - h + 1); hl:SetSize(CW, 1) end
    for _, cx in ipairs(cols or {}) do
      local v = Flat(tp, "BORDER", 1, 1, 1, 0.07)
      if v then v:SetPoint("TOPLEFT", tp, "TOPLEFT", CX[col] + cx, ry); v:SetSize(1, h) end
    end
  end

  -- the table: one inset, what a point on your gear is worth on the left, the raid logs' own values on the right
  local ROWS = 6
  local TT, TH = y - 30, SH + ROWS * RH
  local inset = try("Frame", p, "InsetFrameTemplate")
  if inset then inset:SetPoint("TOPLEFT", p, "TOPLEFT", LEFT - 4, TT + 4); inset:SetSize(W + 8, TH + 8) end
  local NAME_W, VAL_W = 90, 60
  local ry = band(p, 1, TT, "What a point on your gear is worth")
  O.weightCells = {}
  for r = 1, ROWS do
    grid(p, 1, ry, RH, r, { NAME_W, CW - VAL_W })
    local c = { name = Cell(p, CX[1] + 6, ry - 4, NAME_W - 10, "LEFT", "GameFontHighlightSmall"),
                note = Cell(p, CX[1] + NAME_W + 6, ry - 4, CW - NAME_W - VAL_W - 12, "LEFT", "GameFontDisableSmall"),
                value = Cell(p, CX[1] + CW - VAL_W + 6, ry - 4, VAL_W - 12, "RIGHT", "GameFontHighlightSmall") }
    -- one line each (a note too long is cut, never wrapped into the next row)
    for _, fs in ipairs({ c.name, c.note, c.value }) do if fs.SetWordWrap then fs:SetWordWrap(false) end end
    O.weightCells[r] = c
    ry = ry - RH
  end
  local whit = CreateFrame("Frame", nil, p)
  whit:SetPoint("TOPLEFT", CX[1], TT)
  whit:SetSize(CW, TH)
  whit:EnableMouse(true)
  Tip(whit, "What a point on your gear is worth",
    "What one of each stat on an item is worth to you, counted in healing power: MP5 1.75 means " ..
    "1 MP5 is as good as 1.75 healing power.\n\nGear gives crit and haste by the 1%, so those two are per 1%. " ..
    "The best of the others is green. Item tooltips add up a whole item for you; the Math tab shows how each value is worked out.\n\n" ..
    "The values change with your talents and buffs, not with your gear.")
  ry = band(p, 2, TT, "From raid logs")
  O.raidCells = {}
  for r = 1, ROWS do
    grid(p, 2, ry, RH, r, { CW - VAL_W })
    O.raidCells[r] = { name = Cell(p, CX[2] + 6, ry - 4, CW - VAL_W - 12, "LEFT", "GameFontHighlightSmall"),
                       value = Cell(p, CX[2] + CW - VAL_W + 6, ry - 4, VAL_W - 12, "RIGHT", "GameFontHighlightSmall") }
    for _, fs in pairs(O.raidCells[r]) do if fs.SetWordWrap then fs:SetWordWrap(false) end end
    ry = ry - RH
  end
  local shit = CreateFrame("Frame", nil, p)
  shit:SetPoint("TOPLEFT", CX[2], TT)
  shit:SetSize(CW, TH)
  shit:EnableMouse(true)
  Tip(shit, "From raid logs", "What the healers of your spec got out of each as they really played, in healing power, before your talents: " ..
    "a point of intellect or spirit on gear gives you some of these. The same for everyone of your spec.")

  -- under the tables: what the worth means
  O.result = Label(p, "", "GameFontDisableSmall", LEFT, TT - TH - 10, W)

  -- The Options tab: the rest of the settings. Left, tooltips, items (bag arrows) and the
  -- minimap button; right, your action bars. Defaults and the version at the bottom.
  --   Tooltips                                                Numbers on your action bars
  --   [x] Show Holy Math on item tooltips                     [x] Show Holy Math on your action bars
  --   ...                                                     ...
  local op = O.panes.options

  -- right: tooltips and the minimap button, then your action bars
  local RX = CX[2] + 8
  y = TOP
  TooltipSettings(op, LEFT, y)
  ItemSettings(op, LEFT, y - 82)
  Header(op, "Minimap", LEFT, y - 140)
  Check(op, "minimap", LEFT, y - 164, "Show the minimap button",
    "A small Holy Math button on the edge of the minimap: click opens this window, right-click opens it at " ..
    "the Options tab, drag moves it. /hm minimap does the same as this switch.",
    function() return ns.Minimap and ns.Minimap.Shown() end,
    function(v) if ns.Minimap then ns.Minimap.SetShown(v) end end)
  ActionBarSettings(op, RX, y)

  -- Defaults, bottom left, as in the game's own options --------------------------
  local def = Button(op, "Defaults", 110, 22, function()
    local d = ns.ClassDefaults(ns.model)
    db().settings, db().rotation, db().tooltips = d.settings, d.rotation, ns.TooltipDefaults()
    db().actionBars = ns.ActionBarDefaults()
    if ns.ActionBars then ns.ActionBars.Refresh() end
    if ns.BagArrows then ns.BagArrows.Refresh() end
    O.Changed(true)
  end)
  def:SetPoint("BOTTOMLEFT", MARGIN - 4, 14)
  Tip(def, "Defaults", "Put every setting in this window back to its starting value " ..
    "(in the loaded profile too, if one is loaded).")
  O.controls.Defaults = def
  -- which version this is, next to it
  local ver = op:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  ver:SetPoint("LEFT", def, "RIGHT", 12, 0)
  ver:SetText(O.VersionText())
  O.version = ver

  O.BuildUse(O.panes.use, { LEFT = LEFT, WIDTH = W, TOP = TOP, try = try, Flat = Flat, Label = Label, Cell = Cell })
  BuildMathPane(O.panes.math)
  Tabs(frame)
  YourValuesLine(frame)
  ProfileControls(frame)
  frame:Hide()
  O.frame = frame
  O.ShowTab("settings")
end

-- Fill in every control and the live result. force: rebuild from the game now.
function O.Refresh(force)
  if not O.frame then return end
  local S = ns.State(force)   -- before the rows: they read it too, and it's built once
  for _, f in ipairs(O.rows) do f() end
  local v = S and S.values
  for _, c in ipairs(O.weightCells) do c.name:SetText(""); c.value:SetText(""); c.note:SetText("") end
  for _, c in ipairs(O.raidCells) do c.name:SetText(""); c.value:SetText("") end
  if not v then
    O.spec:SetText("")
    local why = not S and "No data yet."
      or S.st.invalid and InCombatLockdown and InCombatLockdown()
        and "Your stats can't be read in combat. Holy Math fills them in when the fight ends."
      or S.st.invalid and S.info.how.secret
        and "The game hides your stats here (as in a battleground). Holy Math fills them in when it shows them again."
      or S.st.invalid and ("|cffff5050Could not read:|r " .. table.concat(S.info.how.missing, ", "))
      or "No data yet."
    O.specNote:SetText(why)
    O.result:SetText("")
  else
    local raid = S.raid
    O.spec:SetText(raid.name)
    O.specNote:SetText("from raid logs, with your talents and buffs" ..
      (S.held and "  -  your stats from before (hidden here)" or ""))
    -- (short enough for one line in the note column)
    local NOTE = { MP5 = "mana back every 5 seconds", Intellect = "a bigger mana pool, and crit",
      Spirit = "mana regen, and Spiritual Guidance" }
    for k, note in pairs(E.STAT_NOTES or {}) do NOTE[k] = note end
    local by = { { "MP5", v.mp5 }, { "Intellect", v.int }, { "Spirit", v.spirit } }
    table.sort(by, function(a, b) return a[2] > b[2] end)
    local rows = { { "Healing power", 1, "what the others are counted in" } }
    for _, r in ipairs(by) do rows[#rows + 1] = { r[1], r[2], NOTE[r[1]] } end
    rows[#rows + 1] = { "Crit", v.crit, "per 1% on gear" }
    rows[#rows + 1] = { "Haste", v.haste, "per 1% on gear" }
    for i, c in ipairs(O.weightCells) do
      c.name:SetText(rows[i][1])
      c.note:SetText(rows[i][3])
      c.value:SetText(string.format(i == 2 and "|cff40ff40%.2f|r" or "%.2f", rows[i][2]))
    end
    local logs = { { "1 mana in your pool", "%.4f", raid.mana }, { "1 MP5, or 1 regen while casting", "%.2f", raid.mp5 },
      { "1% crit", "%.1f", raid.crit }, { "1% haste", "%.1f", raid.haste },
      { "1 healing a second from a proc or trinket", "%.2f", 1 / raid.hps },
      { "Time out of the five-second rule", "%d%%", raid.rested * 100 + 0.5 } }
    for i, c in ipairs(O.raidCells) do
      c.name:SetText(logs[i][1])
      c.value:SetText(string.format(logs[i][2], logs[i][3]))
    end
    O.result:SetText(string.format("All in healing power: 1 %s on an item is as good as %.2f healing power. Hover a table for more; " ..
      "the Math tab shows the sums.", by[1][1], by[1][2]))
  end
  -- the sheet is filled only while you look at it (ShowTab refreshes when you go to it)
  O.mathState = S
  if O.tab == "math" then O.FillMath(S) end
  if O.tab == "use" then O.FillUse(S) end
  O.FillYourValues()
end

-- A setting changed: recalculate (item tooltips too) and show it. Clicks on
-- the arrows can come fast, so the recalculation waits for a short pause.
function O.Changed(now)
  ns.MarkDirty()
  if now or not (C_Timer and C_Timer.After) then return O.Refresh(true) end
  if O.pending then return end
  O.pending = true
  C_Timer.After(0.2, function() O.pending = false; O.Refresh(true) end)
end

function O.Toggle()
  Build()
  if O.frame:IsShown() then O.frame:Hide() else O.frame:Show() end
end
