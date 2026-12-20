--[[ Holy Math - BagArrows.lua
     An arrow on the icon of each item in your bags and bank: green and pointing up on an
     item its tooltip calls an Upgrade, red and pointing down on a Downgrade. The verdict is
     the item tooltip's (Tooltips.lua ns.ItemUpgrade): the same items, the same number, the
     same 0.05 HPS either way. No arrow on what isn't gear for you, what you can't use, a copy
     of what you wear or anything that changes nothing.

     Each sits top right in a small dark box with a border in its colour, as AHPrice's bag badges
     look (Casper's pick, 2026-12-19). The arrow is Blizzard's own bag upgrade arrow (atlas
     bags-greenarrow); the down arrow is the same one turned round, grayed and tinted red.

     Forever's bags are the newer kind (ContainerFrameCombinedBags or ContainerFrame1..N with
     EnumerateValidItems, buttons with GetBagID and GetID), and its bank is BankFrame.BankPanel
     (tabs, buttons with GetBankTabID and GetContainerSlotID) or the older BankFrameItem1..N;
     the bank bags are ContainerFrames too. All read the way AHPrice reads them (UI/BagFrames.lua).
     Nothing is written onto the game's frames or buttons, nothing hooked on them and nothing
     made on them (AHPrice found that taints the bank, #1285, #1755): each arrow is a small frame
     of ours on UIParent, anchored to its button, a stratum above the bag, at the bag's scale.
     The open bags are looked through four times a second while one is shown; an arrow goes
     the moment its button hides.

     Working out an item runs the model some hundred times, so it is done a little each frame:
     one item at a time, in a coroutine that puts the work down between the model's runs once
     the frame's share is used (1 to 3 ms, 15% of the frame, the look through the bags counted
     in it: the model's E.breathe), only while a bag or the bank is open and never in a fight.
     What's worked out is kept by link until
     your state changes (gear, stats, talents, settings); the state is asked for when a bag
     opens and, while one is open, at most every 2 s; until an item is worked out again its
     arrow keeps what it showed. Switched off in the window (Tooltips and minimap:
     db.tooltips.bagArrows).
     (20 Dec 2026: an item took 20 to 40 ms in one go, so an open bag stuttered for seconds,
     and again after every fight.)
]]--

local ADDON, ns = ...
local BA = {}
ns.BagArrows = BA

local ATLAS = "bags-greenarrow"
local FALLBACK = "Interface\\Buttons\\UI-MicroStream-Green"   -- points down
local SIZE = 16
BA.RED = { 1, 0.15, 0.1 }
local HIGHER = { BACKGROUND = "LOW", LOW = "MEDIUM", MEDIUM = "HIGH", HIGH = "DIALOG", DIALOG = "FULLSCREEN",
                 FULLSCREEN = "FULLSCREEN_DIALOG", FULLSCREEN_DIALOG = "TOOLTIP" }

local function on()
  return ns.enabled and not (ns.db and ns.db.tooltips and ns.db.tooltips.bagArrows == false)
end
local function isSecret(v) return issecretvalue and issecretvalue(v) end
local function num(v) if type(v) == "number" and not isSecret(v) then return v end end
-- obj:method() when it has it, nil when it errors or gives a secret
local function call(obj, method)
  local fn = type(obj) == "table" and obj[method]
  if type(fn) ~= "function" then return nil end
  local ok, v = pcall(fn, obj)
  if ok and not isSecret(v) then return v end
end
local function visible(f) return call(f, "IsVisible") == true end

local known = {}       -- link -> 1 (upgrade), -1 (downgrade), 0 (none), false (none, not loaded yet)
local stale = {}       -- link -> true: known from before your state changed, to work out again
local pending, queued = {}, {}
BA.slots = {}          -- the last look: { btn, bag, slot, link } for each item button shown
BA.found = {}          -- where the last look found buttons (for /hm bags)

local function containerLink(bag, slot)
  if C_Container and C_Container.GetContainerItemLink then
    local ok, l = pcall(C_Container.GetContainerItemLink, bag, slot)
    if ok then return l end
  end
  if GetContainerItemLink then
    local ok, l = pcall(GetContainerItemLink, bag, slot)
    if ok then return l end
  end
  return nil
end

---------------------------------------------------------------------------
-- Finding the buttons (read only)
---------------------------------------------------------------------------
-- The item buttons of a bag or the bank's panel.
local function buttonsOf(host)
  local out = {}
  local function add(a, b)
    local btn = (type(b) == "table" and b) or (type(a) == "table" and a) or nil
    if btn then out[#out + 1] = btn end
  end
  if type(host.EnumerateValidItems) == "function" then
    pcall(function() for a, b in host:EnumerateValidItems() do add(a, b) end end)
    if #out > 0 then return out end
  end
  local p = host.itemButtonPool
  if type(p) == "table" and type(p.EnumerateActive) == "function" then
    pcall(function() for a, b in p:EnumerateActive() do add(a, b) end end)
    if #out > 0 then return out end
  end
  if type(host.Items) == "table" then
    for i = 1, #host.Items do add(host.Items[i]) end
    if #out > 0 then return out end
  end
  local name = call(host, "GetName")
  if type(name) == "string" then
    for i = 1, num(host.size) or 36 do add(_G[name .. "Item" .. i]) end
  end
  return out
end

-- The bag and slot of an item button: the bank tab's or bag's ID, else its bag frame's; the slot its own.
local function bagSlot(btn, host)
  local bag = num(call(btn, "GetBankTabID")) or num(call(btn, "GetBagID"))
  if bag == nil then bag = num(call(call(btn, "GetParent"), "GetID")) end
  if bag == nil and host then bag = num(call(host, "GetID")) end
  local slot = num(call(btn, "GetContainerSlotID")) or num(call(btn, "GetID"))
  if bag == nil or slot == nil or slot <= 0 then return nil end
  return bag, slot
end

-- Every item button shown in your bags and the bank, with what's in it: { btn, bag, slot, link }.
function BA.Collect()
  local out, seen, hosts, found = {}, {}, {}, {}
  local function host(f, what)
    if type(f) == "table" and not hosts[f] and visible(f) then hosts[f] = what; hosts[#hosts + 1] = f end
  end
  host(_G.ContainerFrameCombinedBags, "combined bags")
  local cfc = _G.ContainerFrameContainer
  if type(cfc) == "table" and type(cfc.ContainerFrames) == "table" then
    for _, f in ipairs(cfc.ContainerFrames) do host(f, "bags") end
  end
  for i = 1, num(_G.NUM_CONTAINER_FRAMES) or 13 do host(_G["ContainerFrame" .. i], "bags") end
  local bank = _G.BankFrame
  if visible(bank) then host(bank.BankPanel, "bank panel") end
  local function take(btn, h)
    if not visible(btn) then return end
    local bag, slot = bagSlot(btn, h)
    if not bag then return end
    local key = bag .. ":" .. slot
    if seen[key] then return end
    seen[key] = true
    out[#out + 1] = { btn = btn, bag = bag, slot = slot, link = containerLink(bag, slot), host = h }
  end
  for _, h in ipairs(hosts) do
    local list = buttonsOf(h)
    found[hosts[h]] = (found[hosts[h]] or 0) + #list
    for _, btn in ipairs(list) do take(btn, h) end
  end
  -- the older bank: BankFrameItem1..N in the bank's own container
  if visible(bank) then
    local bi = Enum and Enum.BagIndex
    local main = (bi and num(bi.Bank)) or num(_G.BANK_CONTAINER) or -1
    local n = 0
    for i = 1, math.max(28, num(_G.NUM_BANKGENERIC_SLOTS) or 28) do
      local btn = _G["BankFrameItem" .. i]
      if type(btn) == "table" and visible(btn) then
        n = n + 1
        local slot = num(call(btn, "GetID")) or i
        local key = main .. ":" .. slot
        if not seen[key] then
          seen[key] = true
          out[#out + 1] = { btn = btn, bag = main, slot = slot, link = containerLink(main, slot), host = bank }
        end
      end
    end
    if n > 0 then found["bank slots"] = n end
  end
  BA.found = found
  return out
end

---------------------------------------------------------------------------
-- Arrows: frames of ours on UIParent, over the buttons
---------------------------------------------------------------------------
local pool, active = {}, {}    -- active[btn] = arrow
BA.active = active

-- A small box as AHPrice's bag badges have: 16 x 16, dark, a 1-pixel border in the arrow's
-- colour, the arrow 13 x 13 in the middle.
local BOX, ICON = 16, 13
local BG = { 0.04, 0.05, 0.08, 0.9 }
BA.GREEN = { 0.25, 1, 0.25 }
local function newArrow()
  local f = CreateFrame("Frame", nil, UIParent)
  if f.EnableMouse then f:EnableMouse(false) end
  f.ignoreInLayout = true
  f:SetSize(BOX, BOX)
  local bg = f:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(f)
  bg:SetColorTexture(BG[1], BG[2], BG[3], BG[4])
  f.border = {}
  for i, side in ipairs({ { "TOPLEFT", "TOPRIGHT", "h" }, { "BOTTOMLEFT", "BOTTOMRIGHT", "h" },
                          { "TOPLEFT", "BOTTOMLEFT", "w" }, { "TOPRIGHT", "BOTTOMRIGHT", "w" } }) do
    local e = f:CreateTexture(nil, "OVERLAY")
    e:SetPoint(side[1], f, side[1], 0, 0)
    e:SetPoint(side[2], f, side[2], 0, 0)
    if side[3] == "h" then e:SetHeight(1) else e:SetWidth(1) end
    f.border[i] = e
  end
  local t = f:CreateTexture(nil, "ARTWORK")
  local hasAtlas = t.SetAtlas and (not C_Texture or not C_Texture.GetAtlasInfo or C_Texture.GetAtlasInfo(ATLAS))
  if hasAtlas and pcall(t.SetAtlas, t, ATLAS, false) then f.atlas = true else t:SetTexture(FALLBACK) end
  t:SetSize(ICON, ICON)
  t:SetPoint("CENTER", f, "CENTER", 0, 0)
  f.tex = t
  -- the down arrow's second layer, added on top (ADD): grayed and tinted, one layer is a dull
  -- dark red (Casper found it faded, 2026-12-19); the two together are full red
  local glow = f:CreateTexture(nil, "ARTWORK", nil, 1)
  if f.atlas then pcall(glow.SetAtlas, glow, ATLAS, false) else glow:SetTexture(FALLBACK) end
  glow:SetSize(ICON, ICON)
  glow:SetPoint("CENTER", f, "CENTER", 0, 0)
  if glow.SetBlendMode then glow:SetBlendMode("ADD") end
  glow:Hide()
  f.glow = glow
  f:Hide()
  return f
end

-- Up: the game's green arrow as it is, a green border. Down: turned round, grayed and tinted
-- red, twice (the second added on top, so it isn't faded), a red border.
local function look(a, kind)
  if a.kind == kind then return end
  local t, up = a.tex, kind == 1
  local turned = (up and not a.atlas) or (not up and a.atlas)   -- the fallback points down
  for _, x in ipairs({ t, a.glow }) do
    if x.SetRotation then pcall(x.SetRotation, x, turned and math.pi or 0) end
    if x.SetDesaturated then x:SetDesaturated(not up) end
    if up then x:SetVertexColor(1, 1, 1) else x:SetVertexColor(BA.RED[1], BA.RED[2], BA.RED[3]) end
  end
  if up then a.glow:Hide() else a.glow:Show() end
  local c = up and BA.GREEN or BA.RED
  for _, e in ipairs(a.border) do e:SetColorTexture(c[1], c[2], c[3], 0.95) end
  a.kind = kind
end

-- On top of the button: a stratum above it, at its scale, top right (1 pixel in, as AHPrice's
-- sit bottom left; the bottom right has the stack count).
local function place(a, btn, host)
  if a.btn ~= btn then
    a:ClearAllPoints()
    a:SetPoint("TOPRIGHT", btn, "TOPRIGHT", -1, -1)
    a.btn = btn
  end
  local strata = call(btn, "GetFrameStrata") or call(host, "GetFrameStrata") or "MEDIUM"
  if a.SetFrameStrata then a:SetFrameStrata(HIGHER[strata] or "HIGH") end
  local lvl = num(call(btn, "GetFrameLevel"))
  if a.SetFrameLevel and lvl then a:SetFrameLevel(math.min(10000, lvl + 5)) end
  local s, u = num(call(btn, "GetEffectiveScale")), num(call(UIParent, "GetEffectiveScale"))
  if a.SetScale and s and u and s > 0 and u > 0 and a.scale ~= s / u then a:SetScale(s / u); a.scale = s / u end
end

local function release(btn)
  local a = active[btn]
  if not a then return end
  a:Hide()
  a.btn = nil
  active[btn] = nil
  pool[#pool + 1] = a
end

local function show(btn, host, kind)
  local a = active[btn]
  if not a then
    a = table.remove(pool) or newArrow()
    active[btn] = a
  end
  place(a, btn, host)
  look(a, kind)
  a:Show()
end

function BA.HideAll()
  for btn in pairs(active) do release(btn) end
end

local function want(link)
  if not queued[link] then queued[link] = true; pending[#pending + 1] = link end
end

-- Look through the open bags and bank: each button's arrow from what's known, the items not
-- known yet (or from before your state changed) queued.
local hosts = {}       -- the bags and bank of the last look
function BA.Pass()
  hosts = {}
  if not on() then BA.HideAll(); BA.slots = {}; return end
  local slots = BA.Collect()
  BA.slots = slots
  local keep, seen = {}, {}
  for _, s in ipairs(slots) do
    if s.host and not seen[s.host] then seen[s.host] = true; hosts[#hosts + 1] = s.host end
    local k = s.link and known[s.link]
    if s.link and (known[s.link] == nil or stale[s.link]) then want(s.link) end
    if k == 1 or k == -1 then show(s.btn, s.host, k); keep[s.btn] = true end
  end
  for btn in pairs(active) do if not keep[btn] then release(btn) end end
end

-- The clock the work is timed with (ms): the game's, else Lua's (the tests).
local precise = GetTimePreciseSec
local now = (precise and function() return precise() * 1000 end) or debugprofilestop
  or (os and os.clock and function() return os.clock() * 1000 end)
local job              -- the item being worked out: { link, co }
local started, deadline, breaths = 0, 0, 0
local MOST = 100       -- runs of the model in one frame at most, whatever the clock says
-- The frame's share is used: by the clock, or by the count with none (or one set back, as
-- debugprofilestart does to the game's).
local function spent()
  if not now then return breaths >= 30 end
  local t = now()
  return t >= deadline or t < started or breaths >= MOST
end
-- Between two runs of the model (its E.breathe): put the work down when the frame's share is used.
local function breather()
  breaths = breaths + 1
  if spent() then coroutine.yield() end
end
BA.longest = 0         -- the longest the work kept one frame (ms), for /hm bags and the tests

-- An item's arrow, on every slot of the last look that holds it.
local function mark(link, k)
  for _, s in ipairs(BA.slots) do
    if s.link == link then
      if k == 1 or k == -1 then show(s.btn, s.host, k) else release(s.btn) end
    end
  end
end

-- The items in the queue, worked out for budgetMs with your state S, each one's arrow set when
-- it's done.
local function work(budgetMs, S)
  local E = ns.model
  started = now and now() or 0
  deadline, breaths = started + budgetMs, 0
  while job or #pending > 0 do
    if not job then
      local link = table.remove(pending, 1)
      queued[link] = nil
      job = { link = link, co = coroutine.create(function() return ns.ItemUpgradeSliced(link, S) end) }
    end
    E.breathe = breather
    local ok, k = coroutine.resume(job.co)
    E.breathe = nil
    if not ok then ns.LogError("itemArrow", k); k = nil end
    if not ok or coroutine.status(job.co) == "dead" then
      local link = job.link
      job = nil
      if k == nil then
        -- not gear for you, or not loaded yet (asked again once the game has it)
        local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
        local loaded = not info or (select(1, info(link)) ~= nil)
        k = loaded and 0 or false
      end
      local was = known[link]
      known[link], stale[link] = k, nil
      if was ~= k then mark(link, k) end
    end
    if spent() then break end
  end
  if now then BA.longest = math.max(BA.longest, now() - started) end
end

---------------------------------------------------------------------------
-- Updates
---------------------------------------------------------------------------
local frame, lastState
local wantState, wantPass, tState, tPass = true, true, 0, 0
local PASS_EVERY = 0.25
local open = false     -- a bag or the bank is shown

function BA.StateChanged() wantState = true end
function BA.Refresh() wantPass = true; if frame then BA.Tick(0) end end

-- Nothing to work out: what was queued is asked for again when it shows.
local function idle()
  if job or #pending > 0 then job, pending, queued = nil, {}, {} end
end

-- Your state for the arrows: asked for (read again when your buffs or gear changed) when a bag
-- opens and, while one is open, when something changed it, at most every 2 s (ask: now); between
-- those the one there is. A new one: what's known is from before, and what's shown is queued.
local function stateFor(ask)
  local S, asked
  if ask or not open or (wantState and tState >= 2) then
    open, wantState, tState, asked = true, false, 0, true
    S = ns.State and ns.State()
  else
    S = ns.StateNow and ns.StateNow()
  end
  if S ~= lastState then
    lastState, job, asked = S, nil, true
    for link in pairs(known) do stale[link] = true end
    for _, s in ipairs(BA.slots) do if s.link then want(s.link) end end
  end
  return S, asked
end

function BA.Tick(elapsed)
  if not ns.enabled then return end
  elapsed = elapsed or 0
  local t0 = now and now()
  tState, tPass = tState + elapsed, tPass + elapsed
  -- an arrow goes the moment its button hides (a bag closed), and a closed bag is looked at again
  -- at once (its items aren't worked out any more)
  for btn in pairs(active) do if not visible(btn) then release(btn); wantPass = true end end
  for _, h in ipairs(hosts) do if not visible(h) then wantPass = true; break end end
  if not on() then
    if next(active) then BA.HideAll() end
    idle()
    return
  end
  local looked = false
  if wantPass or tPass >= PASS_EVERY then
    wantPass, tPass, looked = false, 0, true
    BA.Pass()
  end
  -- no bag open: nothing is worked out
  if #BA.slots == 0 then
    open = false
    idle()
    return
  end
  -- in a fight the arrows keep what they showed
  if ns.Fighting and ns.Fighting() then return end
  local S, asked = stateFor()
  if not (job or #pending > 0) or not S then return end
  -- 15% of the frame, 1 to 3 ms, less what the look through the bags and your state took of it
  -- (the frame a bag opens: all of it)
  local budget = math.max(1, math.min(3, elapsed * 150))
  if t0 then
    budget = budget - (now() - t0)
    if budget < 0.5 or now() < t0 then return end
  elseif looked or asked then
    return
  end
  -- a new state's own result (S.base: one run of the model) is a frame's work
  if rawget(S, "base") == nil then local _ = S.base; return end
  work(budget, S)
end

function BA.Init()
  if frame or not ns.enabled then return end
  frame = CreateFrame("Frame")
  for _, ev in ipairs({ "GET_ITEM_INFO_RECEIVED", "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "PLAYERBANKSLOTS_CHANGED" }) do
    pcall(frame.RegisterEvent, frame, ev)
  end
  frame:SetScript("OnEvent", function(_, event)
    if event == "GET_ITEM_INFO_RECEIVED" then
      -- an item the game had to load: those not known for it are asked again
      for link, k in pairs(known) do if k == false then known[link] = nil end end
    end
    wantPass = true
  end)
  frame:SetScript("OnUpdate", function(_, elapsed)
    local ok, err = pcall(BA.Tick, elapsed or 0)
    if not ok then ns.LogError("bagArrows", err) end
  end)
end

---------------------------------------------------------------------------
-- For /hm bags and the tests
---------------------------------------------------------------------------
-- What a button shows: "up", "down" or nil.
function BA.Describe(btn)
  local a = active[btn]
  if not (a and a.kind) then return nil end
  if a.IsShown and not a:IsShown() then return nil end
  return a.kind == 1 and "up" or "down"
end
-- Work the whole queue out now, then look again.
function BA.Flush()
  BA.Pass()
  local S = stateFor(true)
  if S and S.base then
    while job or #pending > 0 do work(1e9, S) end
  end
  BA.Pass()
end

-- /hm bags: where the buttons were found and, for each gear item, the arrow it should have.
function BA.Report(say)
  BA.Pass()
  local parts = {}
  for what, n in pairs(BA.found) do parts[#parts + 1] = string.format("%s %d", what, n) end
  table.sort(parts)
  local n = 0
  for _ in pairs(active) do n = n + 1 end
  say("bag arrows: %s; buttons found: %s; %d items shown, %d arrows, %d items queued.",
    on() and "on" or "off", #parts > 0 and table.concat(parts, ", ") or "none (open your bags first)",
    #BA.slots, n, #pending)
  local e = ns.errors and (ns.errors.bagArrows or ns.errors.itemArrow)
  if e then say("  error (%d): %s", e.n, e.last) end
  for _, s in ipairs(BA.slots) do
    if s.link then
      local now = ns.ItemUpgrade and ns.ItemUpgrade(s.link)
      if now ~= nil then
        say("  bag %d slot %d %s: should %s, known %s, shows %s", s.bag, s.slot, s.link,
          tostring(now), tostring(known[s.link]), tostring(BA.Describe(s.btn)))
      end
    end
  end
end
