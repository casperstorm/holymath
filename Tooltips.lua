--[[ Holy Math - Tooltips.lua
     Item tooltips: how much effective HPS the item gains or loses you, by running
     the whole model with the item swapped in (not a weight shortcut), with the set
     bonuses it completes or breaks, and the verdict in a word (Upgrade, Downgrade).
     Spell tooltips (healing spells you know): what the rank heals per mana and per
     second after overheal, and which of your ranks is the most efficient - the same
     numbers as Your spells on the Math tab. The game's own tooltip can leave out
     downranking (and does in dungeons), so these come from the model, not from it.
]]--

local ADDON, ns = ...
local G = ns.Game
local E = setmetatable({}, { __index = function(_, k) return ns.model and ns.model[k] end })

local GREEN, RED, GRAY, GOLD = "|cff40ff40", "|cffff5050", "|cff9d9d9d", "|cffffd100"
local TAG = GOLD .. "Holy Math|r"

-- Hold Shift: the math (a spell's working and every rank; what each of an item's stats gives).
local function shiftDown() return IsShiftKeyDown and IsShiftKeyDown() and true or false end

local function fmtInt(n) return tostring(math.floor((n or 0) + 0.5)):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "") end

---------------------------------------------------------------------------
-- Items
---------------------------------------------------------------------------
local RELEVANT = { "healing", "int", "spirit", "mp5", "crit", "haste" }

local function sumStats(slots)
  local out, links = {}, {}
  for _, s in ipairs(slots) do
    local st, link = G.EquippedStats(s)
    for _, k in ipairs(RELEVANT) do out[k] = (out[k] or 0) + (st[k] or 0) end
    links[#links + 1] = link
  end
  return out, links
end

-- An item link's key in the item data: "id", or "id:suffix" when its first bonus ID is a
-- random suffix the data knows (the link's 13th field is how many bonus IDs follow).
function ns.LinkKey(link)
  local str = type(link) == "string" and link:match("item:([%-%d:]+)")
  if not str then return nil end
  local f = {}
  for v in (str .. ":"):gmatch("([^:]*):") do f[#f + 1] = v end
  local id, n, bonus = tonumber(f[1]), tonumber(f[13]), tonumber(f[14])
  if not id then return nil end
  if n and n > 0 and bonus then
    local key = id .. ":" .. bonus
    local D = ns.GearData
    if D and D.byKey and D.byKey[key] then return key end
  end
  return tostring(id), id
end

-- What a linked item's use and proc effects are worth to you (stats on average, healing
-- a second), from the item data, in your fight now: for the item tooltips everywhere.
-- r: the playstyle's result whose casts the procs roll on (default: yours).
function ns.GearEffectsFor(link, S, r)
  if not (S and S.weights and S.weights.base) then return nil end
  return ns.GearEffects(link, S.input.settings, r or S.weights.base)
end

-- The item data's row for a link, or nil.
function ns.GearItem(link)
  local D = ns.GearData
  local key = D and D.byKey and ns.LinkKey(link)
  return key and (D.byKey[key] or D.byKey[key:match("^(%d+)")]) or nil
end

-- The item data's row for a link with use or proc effects (it.fx), or nil.
function ns.GearItemFx(link)
  local it = ns.GearItem(link)
  return it and it.fx and it or nil
end

-- The same with your settings and a playstyle's result r (Core.lua counts what you wear
-- with it, before the rest of the state is there).
function ns.GearEffects(link, set, r)
  return ns.GearEffectsOf(ns.GearItemFx(link), set, r)
end
-- the same for an item data row
function ns.GearEffectsOf(it, set, r)
  local solver = ns.GearSolve
  if not (solver and it and it.fx and r) then return nil end
  local ctx = { fl = set.fightLength, casts = {}, oh = set.overheal and set.overheal.FLASH or 0, pull = set.pullEvery,
                potionMana = r.potions and r.potions.potionMana or 0 }
  local total = (r.fiveSecondCasts or 0) + (r.innerFocus and r.innerFocus.casts or 0)
  for _, s in ipairs(r.steps or {}) do
    ctx.casts[s.key] = (ctx.casts[s.key] or 0) + s.casts + (s.pauseCasts or 0)
    total = total + s.casts
  end
  ctx.cps = total / math.max(1, set.fightLength)
  return solver.Effects(it, ctx)
end

-- Set bonuses. The game's stats already have the bonuses of what you wear in them, so an
-- item is worth what it adds or takes away: the bonuses your gear gives with it on, less
-- those it gives now (the item data's sets: healing, intellect, spirit, MP5, crit in %, and
-- a mana proc, valued as MP5 at your casts a second as the Gear tab did).

-- An item's set: the item data's, else the client's (GetItemInfo's 16th value), or nil.
function ns.ItemSetID(link)
  local it = ns.GearItem(link)
  if it and it.set and it.set ~= 0 then return it.set end
  if it then return nil end
  local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if not info then return nil end
  local ok, id = pcall(function() return select(16, info(link)) end)
  return ok and type(id) == "number" and id > 0 and id or nil
end

local WORN_SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }

-- How many pieces of each set you wear: { [set id] = n }, leaving out the slots in skip.
function ns.WornSetCounts(skip)
  local out, off = {}, {}
  for _, s in ipairs(skip or {}) do off[s] = true end
  for _, slot in ipairs(WORN_SLOTS) do
    if not off[slot] then
      local link = GetInventoryItemLink("player", slot)
      local id = link and ns.ItemSetID(link)
      if id then out[id] = (out[id] or 0) + 1 end
    end
  end
  return out
end

-- A set's name as the tooltip shows it.
local function setName(id)
  local D = ns.GearData
  local n = D and D.setNames and D.setNames[id]
  return (n and n ~= "") and n or ("Set " .. id)
end

-- What going from the pieces in old to those in new does to your set bonuses, set by
-- set: { { id, name, n (the bonus's pieces), gained (true: new bonus; false: lost),
-- diff = { stat = change } } }, only the sets whose bonuses change. proc: the mana
-- proc's MP5 for 200 mana (5% a cast at cps casts a second).
function ns.SetChanges(old, new, cps)
  local D = ns.GearData
  local out = {}
  if not (D and D.sets) then return out end
  local ids = {}
  for id in pairs(old) do ids[id] = true end
  for id in pairs(new) do ids[id] = true end
  local sorted = {}
  for id in pairs(ids) do sorted[#sorted + 1] = id end
  table.sort(sorted)
  for _, id in ipairs(sorted) do
    local a, b = old[id] or 0, new[id] or 0
    local tiers = D.sets[id]
    if tiers and a ~= b then
      local diff, top, any = {}, nil, false
      for pieces, bonus in pairs(tiers) do
        local sign = (b >= pieces and a < pieces) and 1 or ((a >= pieces and b < pieces) and -1 or 0)
        if sign ~= 0 then
          any = true
          if not top or pieces > top then top = pieces end
          for stat, v in pairs(bonus) do
            if stat == "proc" then
              diff.mp5 = (diff.mp5 or 0) + sign * 0.05 * v * (cps or 0) * 5
            elseif stat ~= "text" then
              diff[stat] = (diff[stat] or 0) + sign * v
            end
          end
        end
      end
      if any then out[#out + 1] = { id = id, name = setName(id), n = top, gained = b > a, diff = diff } end
    end
  end
  return out
end

-- Your casts a second in a playstyle's result (what procs on casts roll on), counted as
-- ns.GearEffects counts them.
local function castsPerSecond(r, fl)
  local total = (r.fiveSecondCasts or 0) + (r.innerFocus and r.innerFocus.casts or 0)
  for _, s in ipairs(r.steps or {}) do total = total + s.casts end
  return total / math.max(1, fl or 1)
end

local function itemID(link) return link and tonumber(link:match("item:(%d+)")) end

-- Two links are the same item: the same ID, and the same random suffix ("of Healing")
-- where the item data knows it (the link key above).
local function sameItem(a, b)
  if not (a and b) then return false end
  local key = ns.LinkKey
  if key then
    local ka, kb = key(a), key(b)
    if ka and kb then return ka == kb end
  end
  return itemID(a) == itemID(b)
end

-- An item link's name in its quality colour ("an empty slot" for none), to say which
-- of two rings or trinkets a number is against.
function ns.ItemLinkName(link)
  if type(link) ~= "string" then return "an empty slot" end
  local name = link:match("|h%[(.-)%]|h")
  if not name then return "an empty slot" end
  local col = link:match("^(|c%x%x%x%x%x%x%x%x)")
  return col and (col .. name .. "|r") or name
end

-- An item's value as the item tooltips show it (the Consumables tab's too): "+16.2 HPS (+1.8%)",
-- or one of them (the settings Show HPS and Show %), in green, red or gray. r = { d, pct }.
-- worth: what an item you wear gives you, not a change, so in white with no sign and no %
-- ("5.9 HPS"; the % only when the number is switched off; a loss still red with its minus).
-- With both switched off (item tooltips then add nothing) the Consumables tab still shows both.
function ns.TipValue(r, worth)
  local tip = ns.db and ns.db.tooltips or {}
  local showNumber, showPct = tip.itemNumber ~= false, tip.itemPercent ~= false
  if not (showNumber or showPct) then showNumber, showPct = true, true end
  local col = r.d > 0.05 and GREEN or (r.d < -0.05 and RED or GRAY)
  local fmt = "%+.1f"
  if worth and r.d >= 0 then col, fmt = "|cffffffff", "%.1f" end
  local pct = string.format(fmt .. "%%", (r.pct or 0) * 100)
  local text = showNumber and string.format(fmt .. " HPS", r.d) or pct
  if showNumber and showPct and not worth then text = text .. " (" .. pct .. ")" end
  return col .. text .. "|r"
end

-- The enchant on an item link, for the item in slot: the enchant data's row for it
-- (ns.ConsumableData's enchants, the Enchants view's), { id, unknown = true } for one the data
-- hasn't (it gives no healing: stamina, speed), or nil for none.
function ns.LinkEnchant(link, slot)
  local id = type(link) == "string" and tonumber(link:match("item:%-?%d+:(%-?%d*)") or "")
  if not id or id == 0 then return nil end
  local D, CR = ns.ConsumableData, ns.ConsumableRank
  for _, e in ipairs(D and D.enchants or {}) do
    if e.id == id and CR and CR.ENCHANT_SLOT[e.row] == slot then return e end
  end
  return { id = id, unknown = true }
end

-- An enchant in a few words for its tooltip line: what it gives ("+8 Int", "+4 Int, +4 Spirit"),
-- or its proc's name (Insight).
local ENCHANT_WORDS = { { "healing", "+%d Healing" }, { "int", "+%d Int" }, { "spirit", "+%d Spirit" },
  { "mp5", "+%d MP5" }, { "crit", "+%d%% Crit" }, { "mana", "+%d Mana" }, { "haste", "+%g%% Haste" } }
function ns.EnchantWords(e)
  if e.proc then return (e.proc:gsub("^%l", string.upper)) end
  local parts = {}
  for _, w in ipairs(ENCHANT_WORDS) do
    local v = e.stats and e.stats[w[1]]
    if v and v ~= 0 then parts[#parts + 1] = string.format(w[2], v) end
  end
  if #parts > 0 then return table.concat(parts, ", ") end
  return (tostring(e.name or "?"):gsub("^Enchant [^%-]+%- ", ""))
end

-- An item's stats that do nothing for healing (stamina, agility, resistances), read from its
-- text: { [the stat's words] = n }; with over (the links it replaces), what it changes: its
-- own less theirs. Shown on Shift with a dash, so you can see they were looked at.
local function otherOf(link)
  local out = {}
  if type(link) ~= "string" then return out end
  for _, text in ipairs(G.tooltipLines(G.StripEnchant(link))) do
    local n, name = text:match("^%+(%d+) (%a[%a ]-)$")
    local low = name and name:lower()
    if n and not (low == "intellect" or low == "spirit" or low:find("heal") or low:find("spell power")
        or low:find("mana")) then
      out[name] = (out[name] or 0) + tonumber(n)
    end
  end
  return out
end
function ns.OtherStats(link, over)
  local out = otherOf(link)
  for _, l in ipairs(over or {}) do
    for name, n in pairs(otherOf(l)) do out[name] = (out[name] or 0) - n end
  end
  return out
end

-- Shift's lines under Item: what each of the item's stats gives you, through the whole model, one
-- stat at a time, then its use or proc effect and the set bonuses it makes or breaks (or holds up).
-- Stats work together (intellect's mana is what spirit refills), so the stats and the effect are
-- scaled to add up to the item's number with the sets' shares: a little off one at a time, never
-- in sum. The stats that do nothing for healing come last, with no number.
-- p: the verdict's parts. Returns { { label, d (nil: nothing for healing), set = c } ... }.
local STAT_WORDS = { { "healing", "%s%d Healing" }, { "int", "%s%d Intellect" }, { "spirit", "%s%d Spirit" },
  { "mp5", "%s%d MP5" }, { "crit", "%s%g%% Crit" }, { "haste", "%s%g%% Haste" } }
local function fxWords(link)
  local it = ns.GearItemFx and ns.GearItemFx(link)
  local use, proc = false, false
  for _, f in ipairs(it and it.fx or {}) do if f.use then use = true else proc = true end end
  return (use and not proc) and "Use effect" or ((proc and not use) and "Proc effect" or "Effects")
end
function ns.ItemPartRows(p, link)
  if p.rows then return p.rows end
  local S = ns.State()
  if not (S and S.st and S.input) then return {} end
  local rows, sum = {}, 0
  for _, w in ipairs(STAT_WORDS) do
    local n = p.stats[w[1]] or 0
    if math.abs(n) > 1e-9 then
      local d = E.Compare(p.key, S.st, S.input, { [w[1]] = n }) or 0
      rows[#rows + 1] = { label = string.format(w[2], n < 0 and "-" or "+", math.abs(n)), d = d }
      sum = sum + d
    end
  end
  local anyFx = (p.heal or 0) ~= 0
  for _, v in pairs(p.fx or {}) do if math.abs(v) > 1e-9 then anyFx = true end end
  if anyFx then
    local d = (next(p.fx or {}) and E.Compare(p.key, S.st, S.input, p.fx) or 0) + (p.heal or 0)
    rows[#rows + 1] = { label = fxWords(link), d = d }
    sum = sum + d
  end
  local target = p.total
  for _, c in ipairs(p.sets or {}) do target = target - (c.d or 0) end
  local f = math.abs(sum) > 0.05 and target / sum or 1
  if f > 0.5 and f < 2 then for _, r in ipairs(rows) do r.d = r.d * f end end
  table.sort(rows, function(a, b) return a.d > b.d end)
  for _, c in ipairs(p.sets or {}) do
    local verb = p.worth and "Part of" or (c.gained and "Completes" or "Breaks")
    rows[#rows + 1] = { label = string.format("%s %s (%d)", verb, c.name, c.n), d = c.d or 0 }
  end
  local names = {}
  for name, n in pairs(p.others or {}) do if n ~= 0 then names[#names + 1] = name end end
  table.sort(names)
  for _, name in ipairs(names) do
    local n = p.others[name]
    rows[#rows + 1] = { label = string.format("%s%d %s", n < 0 and "-" or "+", math.abs(n), name) }
  end
  p.rows = rows
  return rows
end

local verdictCache, baseCache = {}, {}
function ns.ClearVerdicts() verdictCache, baseCache = {}, {} end

-- The playstyle item tooltips are worked out for: the one Holy Math counts you as
-- (Core.lua's best playstyle for you).
function ns.TooltipStyles(S)
  S = S or ns.State()
  return { S and S.rotation }
end

-- A playstyle's result with your stats now (yours is already worked out).
local function baseFor(S, key)
  if key == S.rotation and S.weights and S.weights.base then return S.weights.base end
  if baseCache[key] == nil then
    local input = S.input
    local t = E.Talents(input.talents, input.settings.rules, input.settings.overrides)
    baseCache[key] = E.Rotation(key, S.st, t, input.settings) or false
  end
  return baseCache[key] or nil
end

-- What the item does for you in each playstyle: { rows = { { key, name, d, pct } },
-- same, over, hasUse }. A ring or trinket is weighed against the one it beats most
-- in the first playstyle, and the others against that same one.
local function Verdict(link)
  local S = ns.State()
  if not S or not S.weights then return nil end
  if verdictCache[link] then return verdictCache[link] end
  local slots = G.SlotsFor(link)
  if not slots then return nil end
  local new = G.ItemStats(link)
  if not new then return nil end

  local candidates = {}
  if slots.both then candidates[1] = { 16, 17 }
  else for _, s in ipairs(slots) do candidates[#candidates + 1] = { s } end end

  -- With a two-hander on: a main hand or one-hander takes its place with nothing in the
  -- off hand (said under the number); an off-hand needs a main hand we don't know, so
  -- stays silent.
  local offEmpty = false
  if not slots.both and (slots[1] == 16 or slots[1] == 17) and G.TwoHanderEquipped() then
    if slots[1] == 17 then
      verdictCache[link] = false
      return nil
    end
    candidates, offEmpty = { { 16, 17 } }, true
  end

  -- a ring or trinket you wear in one of its two slots: that slot only, so it shows its
  -- worth instead of being weighed against the other one
  if #candidates > 1 then
    for _, cand in ipairs(candidates) do
      local _, links = sumStats(cand)
      if sameItem(links[1], link) then candidates = { cand }; break end
    end
  end

  -- use and proc effects (trinkets above all), on average over your fight with the
  -- playstyle's casts: the item's, less those of what it replaces (ns.GearEffectsFor, from the
  -- item data)
  local function effects(l, r)
    if not (l and ns.GearEffectsFor) then return nil, 0 end
    local ok, add, heal = pcall(ns.GearEffectsFor, l, S, r)
    if ok and add then return add, heal or 0 end
    return nil, 0
  end
  -- set bonuses: the sets you wear now, and the item's
  local setsNow = ns.WornSetCounts()
  local itemSet = ns.ItemSetID(link)
  local fl = S.input.settings.fightLength
  -- diff (and heal, healing a second of the item's own) with the set bonuses that change
  -- added, through the whole model: d, and each set's share of it (c.d: d less d without
  -- that set's change)
  local function compare(key, base, diff, heal, changes)
    local full = {}
    for k, v in pairs(diff) do full[k] = v end
    for _, c in ipairs(changes) do for k, v in pairs(c.diff) do full[k] = (full[k] or 0) + v end end
    local d = E.Compare(key, S.st, S.input, full)
    if not d then return nil end
    for _, c in ipairs(changes) do
      local without = {}
      for k, v in pairs(full) do without[k] = v end
      for k, v in pairs(c.diff) do without[k] = without[k] - v end
      local dw = E.Compare(key, S.st, S.input, without)
      c.d = dw and (d - dw) or 0
      c.pct = base.ehps > 0 and c.d / base.ehps or 0
    end
    return d + heal
  end
  -- the item in place of one candidate, in one playstyle: d (effective HPS), pct, and the
  -- set bonuses it completes or breaks (sets)
  local function weigh(cand, key)
    local base = baseFor(S, key)
    if not base then return nil end
    local newFx, newHeal = effects(link, base)
    local old, links = sumStats(cand)
    local same = sameItem(links[1], link)
    local diff, any = {}, newFx ~= nil or newHeal > 0
    local heal = newHeal
    -- kept apart for Shift's lines: the stats' change and the effects'
    local stats, fxd = {}, {}
    for k, v in pairs(newFx or {}) do fxd[k] = v end
    for _, k in ipairs(RELEVANT) do
      stats[k] = (new[k] or 0) - (old[k] or 0)
      diff[k] = stats[k] + (newFx and newFx[k] or 0)
      if (new[k] or 0) ~= 0 or (old[k] or 0) ~= 0 then any = true end
    end
    for _, l in ipairs(links) do
      local oldFx, oldHeal = effects(l, base)
      if oldFx then
        any = true
        for k, v in pairs(oldFx) do diff[k] = (diff[k] or 0) - v; fxd[k] = (fxd[k] or 0) - v end
      end
      heal = heal - oldHeal
    end
    local sets = {}
    if not same then
      local after = ns.WornSetCounts(cand)
      if itemSet then after[itemSet] = (after[itemSet] or 0) + 1 end
      sets = ns.SetChanges(setsNow, after, castsPerSecond(base, fl))
      if #sets > 0 then any = true end
    end
    if not (any or same) then return nil end
    local d = compare(key, base, diff, heal, sets)
    if not d then return nil end
    local pct = base.ehps > 0 and d / base.ehps or 0
    return { d = d, pct = pct, same = same, links = links, newFx = newFx, sets = sets,
             parts = { key = key, stats = stats, fx = fxd, heal = heal, sets = sets, total = d } }
  end

  local styles = ns.TooltipStyles(S)
  local first, pick, best = styles[1], nil, nil
  local each = {}   -- two rings or trinkets: the item in place of each, best first
  for _, cand in ipairs(candidates) do
    local w = weigh(cand, first)
    if w then each[#each + 1] = { over = w.links[1] or false, d = w.d, pct = w.pct } end
    if w and (not best or w.d > best.d) then best, pick = w, cand end
  end
  if not best then verdictCache[link] = false; return nil end
  local out = { rows = {}, same = best.same }
  if #candidates > 1 then
    out.over = best.links[1] or false   -- false = an empty slot
    table.sort(each, function(a, b) return a.d > b.d end)
    -- two of the same item worn: one line says it
    if #each == 2 and each[1].over and each[2].over and sameItem(each[1].over, each[2].over) then each[2] = nil end
    out.each = each
  end
  for i, key in ipairs(styles) do
    local w = i == 1 and best or weigh(pick, key)
    if w then
      local r = E.ROTATIONS[key]
      out.rows[#out.rows + 1] = { key = key, name = r and r.name or key, d = w.d, pct = w.pct }
    end
  end
  -- an enchant on the item (one in your bags): on it, it takes the place of the one on yours,
  -- which the number above keeps (as if moved over). Shown when the two differ: the item, the
  -- enchant (the Enchants view's number for it in place of yours) and the two together.
  local CR = ns.ConsumableRank
  if not best.same and #out.rows == 1 and not out.each and CR and CR.EnchantChange then
    local e = ns.LinkEnchant(link, pick[1])
    local cur = best.links[1] and ns.LinkEnchant(best.links[1], pick[1])
    if e and not e.unknown and not (cur and cur.id == e.id) then
      local base = baseFor(S, first)
      local ok, ed = pcall(CR.EnchantChange, E, S, base, cur, e)
      if ok and ed then
        local total = out.rows[1].d + ed
        out.enchant = { e = e, d = ed, pct = base.ehps > 0 and ed / base.ehps or 0,
                        total = { d = total, pct = base.ehps > 0 and total / base.ehps or 0 } }
      elseif not ok then ns.LogError("itemEnchant", ed) end
    end
  end
  if not best.same and #out.rows == 1 and not out.each then
    out.parts = best.parts
    out.parts.others = ns.OtherStats(link, best.links)
  end
  out.offEmpty = offEmpty and not best.same or nil
  out.hasUse = new.hasUse and not best.newFx   -- an effect the data has is in the number
  out.sets = best.sets
  -- the item you wear: what it gives you, against an empty slot, in the first playstyle,
  -- with the set bonuses it holds up (they go when it comes off)
  if best.same then
    local base = baseFor(S, first)
    local fx, heal = effects(link, base)
    local diff = {}
    for _, k in ipairs(RELEVANT) do diff[k] = (new[k] or 0) + (fx and fx[k] or 0) end
    local sets = ns.SetChanges(ns.WornSetCounts(pick), setsNow, castsPerSecond(base, fl))
    local d = compare(first, base, diff, heal, sets)
    if d then
      -- a share of your healing now, which has the item in it
      out.worth = { d = d, pct = base.ehps > 0 and d / base.ehps or 0 }
      out.sets = sets
      local own = {}
      for _, k in ipairs(RELEVANT) do own[k] = new[k] or 0 end
      out.parts = { key = first, stats = own, fx = fx or {}, heal = heal or 0, sets = sets, total = d, worth = true,
                    others = ns.OtherStats(link) }
      -- the enchant on it: Item, as above (the enchant left on), what the enchant gives you (the
      -- Enchants view's number) and the two together. The game's stats have it in them.
      local CR = ns.ConsumableRank
      local _, worn = sumStats(pick)
      local e = CR and CR.EnchantChange and ns.LinkEnchant(worn[1], pick[1])
      if e and not e.unknown then
        local ok, ed = pcall(CR.EnchantChange, E, S, base, e, nil)
        if ok and ed then
          local total = d + ed
          out.enchant = { e = e, d = ed, pct = base.ehps > 0 and ed / base.ehps or 0,
                          total = { d = total, pct = base.ehps > 0 and total / base.ehps or 0 } }
        elseif not ok then ns.LogError("itemEnchant", ed) end
      end
    end
  end
  verdictCache[link] = out
  return out
end
ns.ItemVerdict = Verdict

-- The item data's slot names as the game's slot numbers (a two-hander takes both hands).
local DATA_SLOTS = { head = { 1 }, neck = { 2 }, shoulder = { 3 }, back = { 15 }, chest = { 5 }, wrist = { 9 },
  hands = { 10 }, waist = { 6 }, legs = { 7 }, feet = { 8 }, finger = { 11, 12 }, trinket = { 13, 14 },
  twohand = { 16, both = true }, mainhand = { 16 }, offhand = { 17 }, wand = { 18 } }

-- An item put on in place of what you wear, for the Math tab's What if: what it changes in your
-- stats as the item tooltips count it (its stats and effects, less those of what it replaces,
-- and the set bonuses it completes or breaks) and its own heals a second. src: { link } (an item
-- link) or { it } (an item data row). used: slots already taken by another item tried (a second
-- ring goes in the other ring slot). slots: the slots to use (as chosen before).
-- Returns { slots, over (the links it replaces), diff, heal, sets, same } or nil, why.
function ns.ItemSwap(src, used, slots)
  local S = ns.State()
  if not (S and S.weights) then return nil, "no numbers yet" end
  local base = S.weights.base
  local it = src.it or (src.link and ns.GearItem(src.link))
  local link = src.link
  local fits, loc
  if link then fits, loc = G.SlotsFor(link) else fits = it and DATA_SLOTS[it.slot] end
  if not fits then return nil, "not something you wear" end
  local new, newFx, newHeal
  if src.it then
    new = ns.GearSolve.Stats(src.it)
    newFx, newHeal = ns.GearEffectsOf(src.it, S.input.settings, base)
  else
    new = G.ItemStats(link)
    if not new then return nil, "the game hasn't loaded it yet" end
    local ok, a, h = pcall(ns.GearEffectsFor, link, S, base)
    if ok then newFx, newHeal = a, h end
  end
  newHeal = newHeal or 0
  local itemSet = (it and it.set and it.set ~= 0 and it.set) or (link and ns.ItemSetID(link)) or nil
  local candidates, claim = {}, nil
  if slots then candidates[1] = slots
  elseif fits.both then candidates[1] = { 16, 17 }
  else
    for _, s in ipairs(fits) do
      if not (used and used[s]) then candidates[#candidates + 1] = { s } end
    end
    if #candidates == 0 then candidates[1] = { fits[1] } end
    -- a one-hander with a two-hander on: in its place, nothing in the off hand
    -- (it takes only the main hand: an off-hand tried with it goes in the empty off hand)
    if fits[1] == 16 and G.TwoHanderEquipped() then candidates, claim = { { 16, 17 } }, { 16 } end
  end
  local setsNow = ns.WornSetCounts()
  local fl = S.input.settings.fightLength
  local best
  for _, cand in ipairs(candidates) do
    local old, links = sumStats(cand)
    local same = links[1] ~= nil and ((link and sameItem(links[1], link))
      or (src.it and ns.LinkKey(links[1]) == src.it.key))
    local diff, heal = {}, newHeal
    for _, k in ipairs(RELEVANT) do diff[k] = (new[k] or 0) - (old[k] or 0) + (newFx and newFx[k] or 0) end
    for _, l in ipairs(links) do
      local ok, oldFx, oldHeal = pcall(ns.GearEffectsFor, l, S, base)
      if ok and oldFx then for k, v in pairs(oldFx) do diff[k] = (diff[k] or 0) - v end end
      heal = heal - (ok and oldHeal or 0)
    end
    local sets = {}
    if not same then
      local after = ns.WornSetCounts(cand)
      if itemSet then after[itemSet] = (after[itemSet] or 0) + 1 end
      sets = ns.SetChanges(setsNow, after, castsPerSecond(base, fl))
      for _, c in ipairs(sets) do for k, v in pairs(c.diff) do diff[k] = (diff[k] or 0) + v end end
    end
    local d = 0
    if #candidates > 1 then d = (E.Compare(S.rotation, S.st, S.input, diff) or 0) + heal end
    if not best or d > best.d then
      best = { slots = cand, claim = claim, over = links, diff = diff, heal = heal, sets = sets, same = same, d = d }
    end
  end
  return best
end

local function addItemLines(tt, link)
  ns.Count("itemHook")
  -- the Consumables tab's own tooltip: its lines instead, each time the game draws it
  if ns.enabled and tt.hmTabTip then
    if ns.Options and ns.Options.TabTipLines and tt.hmTabItem then pcall(ns.Options.TabTipLines, tt) end
    return
  end
  if not ns.enabled or type(link) ~= "string" or tt.fpLink == link then return end
  local tip = ns.db and ns.db.tooltips or {}
  local showNumber, showPct = tip.itemNumber ~= false, tip.itemPercent ~= false
  if tip.items == false or not (showNumber or showPct) then return end
  local okEq, why = pcall(G.CannotEquip, link)
  if not okEq then ns.LogError("cannotEquip", why); why = nil end
  if why then
    tt.fpLink = link
    tt:AddLine(TAG .. ": " .. GRAY .. why .. "|r")
    return
  end
  local ok, v = pcall(Verdict, link)
  if not ok then ns.LogError("itemTooltip", v); return end
  if not v or #v.rows == 0 then return end
  local isSame = v.same
  for _, r in ipairs(v.rows) do if math.abs(r.d) >= 0.05 then isSame = false end end
  tt.fpLink = link
  -- "+16.2 HPS (+1.8%)", or one of them, in green, red or gray. worth: what an item you
  -- wear gives you, not a change, so in white with no sign and no % ("5.9 HPS"; the %
  -- only when the number is switched off; a loss still red with its minus)
  local function value(r, worth) return ns.TipValue(r, worth) end
  -- the set bonuses the item completes or breaks (or, worn, holds up), each with its
  -- share of the number above
  local function setLines(worth)
    -- shown even when worth nothing to you (8 MP5 with mana to spare: +0.0, in gray)
    for _, c in ipairs(v.sets or {}) do
      local verb = worth and "Part of" or (c.gained and "Completes" or "Breaks")
      tt:AddDoubleLine(string.format("  %s %s (%d)", verb, c.name, c.n), value(c, worth), 1, 1, 1, 1, 1, 1)
    end
  end
  -- the verdict in a word after the header, in the number's colour
  local function header(d)
    if d > 0.05 then tt:AddLine(TAG .. ": " .. GREEN .. "Upgrade|r")
    elseif d < -0.05 then tt:AddLine(TAG .. ": " .. RED .. "Downgrade|r")
    else tt:AddLine(TAG .. ": " .. GRAY .. "No change|r") end
  end
  -- an enchant on the item: three lines, the item, the enchant in gray and the two together
  --     Item                  10.4 HPS
  --     Enchant (+8 Int)       4.8 HPS
  --     Total                 15.2 HPS
  -- Shift: under the item's line, what each of its stats gives (ns.ItemPartRows), in gray
  --     Item                 10.4 HPS
  --       +15 Healing         4.6
  --       +12 Intellect       3.9
  --       +22 Stamina           -
  local shift = shiftDown() and v.parts ~= nil
  tt.hmItemShift, tt.hmItemParts = shiftDown(), v.parts ~= nil
  local function partLines(worth)
    if not shift then return end
    local ok, rows = pcall(ns.ItemPartRows, v.parts, link)
    if not ok then ns.LogError("itemParts", rows); return end
    for _, r in ipairs(rows) do
      local val = "-"
      if r.d then val = string.format((worth and r.d >= 0) and "%.1f" or "%+.1f", r.d) end
      tt:AddDoubleLine("    " .. r.label, GRAY .. val .. "|r", 0.62, 0.62, 0.62, 1, 1, 1)
    end
  end
  local function enchantLines(item, worth)
    local en = v.enchant
    tt:AddDoubleLine("  Item", value(item, worth), 1, 1, 1, 1, 1, 1)
    partLines(worth)
    local ev = value(en, worth)
    if worth and en.d >= 0 then ev = ev:gsub("^|c%x%x%x%x%x%x%x%x", GRAY) end
    tt:AddDoubleLine("  Enchant (" .. ns.EnchantWords(en.e) .. ")", ev, 0.62, 0.62, 0.62, 1, 1, 1)
    tt:AddDoubleLine("  Total", value(en.total, worth), 1, 1, 1, 1, 1, 1)
  end
  if isSame and v.worth and v.enchant and math.abs(v.enchant.total.d) >= 0.05 then
    --   Holy Math
    --     Item / Enchant (+8 Int) / Total, then the set bonuses it holds up
    tt:AddLine(TAG)
    enchantLines(v.worth, true)
    if not shift then setLines(true) end
  elseif isSame and v.worth and math.abs(v.worth.d) >= 0.05 then
    -- what the item you wear gives you, over an empty slot; indented under the header
    -- like the game's own lists (Disenchant results)
    --   Holy Math
    --     Equipped                          26.2 HPS
    --     Part of Vestments of the Virtuous (3)   3.1 HPS
    tt:AddLine(TAG)
    tt:AddDoubleLine("  Equipped", value(v.worth, true), 1, 1, 1, 1, 1, 1)
    partLines(true)
    if not shift then setLines(true) end
  elseif isSame then
    tt:AddLine(TAG .. ": equipped")
  elseif #v.rows == 1 then
    -- the verdict, then the value right-aligned under it, like the game's own lists; the
    -- set bonuses it completes or breaks are in the number, and each has a line
    --   Holy Math: Upgrade
    --     Over what you wear                  +20.5 HPS (+1.9%)
    --     Completes Vestments of the Virtuous (3)  +3.1 HPS (+0.3%)
    -- a ring or trinket: a line for each of the two you wear, best first
    --     In place of Snake Hoop               +7.1 HPS (+0.7%)
    --     In place of Healer's Band            -3.0 HPS (-0.3%)
    header(v.enchant and v.enchant.total.d or v.rows[1].d)
    if v.enchant then
      -- an enchanted item from your bags: its enchant in place of yours
      --   Holy Math: Upgrade
      --     Item                  +2.1 HPS (+0.2%)
      --     Enchant (+4 Int, +4 Spirit)  -1.0 HPS (-0.1%)
      --     Total                 +1.1 HPS (+0.1%)
      enchantLines(v.rows[1], false)
    elseif v.each and #v.each > 0 then
      for _, e in ipairs(v.each) do
        tt:AddDoubleLine("  In place of " .. ns.ItemLinkName(e.over or nil), value(e), 1, 1, 1, 1, 1, 1)
      end
    else
      tt:AddDoubleLine("  Over what you wear", value(v.rows[1]), 1, 1, 1, 1, 1, 1)
      partLines(false)
    end
    if not (shift and not (v.each and #v.each > 0)) then setLines(false) end
  else
    --   Holy Math: Upgrade
    --     Renew filler          +16.2 HPS (+1.8%)
    --     Flash Heal filler     +12.0 HPS (+1.9%)
    header(v.rows[1].d)
    for _, r in ipairs(v.rows) do tt:AddDoubleLine("  " .. r.name, value(r), 1, 0.82, 0, 1, 1, 1) end
    setLines(false)
  end
  if not isSame and #v.rows > 1 and v.over ~= nil then tt:AddLine(GRAY .. "  in place of|r " .. ns.ItemLinkName(v.over or nil)) end
  if v.offEmpty then tt:AddLine(GRAY .. "  With nothing in your off hand|r") end
  if v.hasUse then tt:AddLine(GRAY .. "  Use or proc effect not counted|r") end
end

-- The item tooltip's verdict as a number, for the arrows on your bags (BagArrows.lua): 1 Upgrade,
-- -1 Downgrade, 0 No change (or the item you wear); nil when the tooltip has no verdict (not gear
-- for you, can't use it, no numbers yet). Same rules as addItemLines above.
function ns.ItemUpgrade(link)
  if not ns.enabled or type(link) ~= "string" then return nil end
  local okEq, why = pcall(G.CannotEquip, link)
  if not okEq then ns.LogError("cannotEquip", why); why = nil end
  if why then return nil end
  local ok, v = pcall(Verdict, link)
  if not ok then ns.LogError("itemArrow", v); return nil end
  if not v or #v.rows == 0 then return nil end
  local isSame = v.same
  for _, r in ipairs(v.rows) do if math.abs(r.d) >= 0.05 then isSame = false end end
  if isSame then return 0 end
  local d = v.enchant and v.enchant.total.d or v.rows[1].d
  if d > 0.05 then return 1 elseif d < -0.05 then return -1 end
  return 0
end

-- The game sizes a tooltip to its lines when it shows it. One already on screen that the
-- game fills in again (an item it had to load first, such as one with a random enchantment)
-- keeps the width it had, and the right-hand text of the lines added after (the number) is
-- left out. Showing it again, once lines were added, sizes it to them.
local function AddItemLine(tt, link)
  local had = tt.fpLink
  addItemLines(tt, link)
  if tt.fpLink ~= nil and tt.fpLink ~= had and tt.IsShown and tt:IsShown() then tt:Show() end
end

---------------------------------------------------------------------------
-- Spells
---------------------------------------------------------------------------
-- Per state (rebuilt when gear, buffs, talents or settings change): spell ID ->
-- the known rank, and each spell's ranks as Your spells works them out.
local spellCache = { state = nil, byId = {}, ranks = {} }

local function SpellRank(id)
  local S = ns.State()
  if not S or not S.weights or not S.info or not S.info.spellIds then return nil end
  if spellCache.state ~= S then
    spellCache = { state = S, byId = {}, ranks = {} }
    for _, s in ipairs(S.info.spellIds) do spellCache.byId[s.id] = s end
  end
  local s = spellCache.byId[id]
  if not s then return nil end
  local ranks = spellCache.ranks[s.key]
  if ranks == nil then
    ranks = E.SpellRanks(s.key, S.st, S.t, S.input.settings) or {}
    spellCache.ranks[s.key] = ranks
  end
  local this, best
  for _, rk in ipairs(ranks) do
    if rk.rank == s.rank then this = rk end
    if rk.bestRaw then best = rk end   -- by the raw per mana the tooltip shows
  end
  return this, best, #ranks, ranks, s.key, S
end
ns.SpellRank = SpellRank   -- the action bar numbers (ActionBars.lua) use the same

local function fmtHPM(v) return v == math.huge and "free" or string.format("%.2f", v) end
local function fmtPct(v) return string.format("%d%%", math.floor(v * 100 + 0.5)) end
local function trim(v, d)
  local s = string.format("%." .. d .. "f", v)
  if s:find("%.") then s = s:gsub("0+$", ""):gsub("%.$", "") end
  return s
end
local ORANGE, WHITE = "|cffff9933", "|cffffffff"

-- The client can hide values in combat ("secret"): even comparing one errors, so
-- that is checked before anything else.
local function isSecret(v) return issecretvalue and issecretvalue(v) end

-- The working of one rank, raw (before overheal, on your target), each line from the
-- one before: the heal, with crits (and Divine Aegis), on all its targets, after overheal.
--   (830 + 1 x 814 healing power) x 1.328 talents = 2,184
--   x 1.089 with crits (17.8% x 0.5) = 2,379
--   x 0.75 after 25% overheal = 1,784
local function addWorking(tt, key, this, S)
  local set = S.input.settings
  local ok, sp = pcall(E.Spell, key, this.rank, S.st, S.t, set)
  if not ok or type(sp) ~= "table" or not sp.parts then return end
  local p, raw = sp.parts, this.raw
  local function line(text) tt:AddLine(GRAY .. "  " .. text .. "|r") end
  local shield = p.shield
  -- the heal from base and healing power: only when the parts add up to it, so a rule
  -- the line can't show (Oath of Light's share, Twin Disciplines on a shield) never
  -- shows a sum that is off
  local hp = p.healing or S.st.healing
  local plain = (p.base or 0) + (sp.coeff or 0) * hp
  local mult = p.talentMult or p.healingLight or 1
  local heal = raw.heal
  -- a paladin's Oath of Light: the sum is the heal off your Oath's target, then its share
  local oathShare = (p.oathShare or 0) > 0 and sp.healOff and sp.healOn and p.oathShare
  local first = oathShare and sp.healOff or heal
  if plain > 0 and math.abs(plain * mult - first) <= 0.5 then
    local hpText = fmtInt(hp) .. " healing power"
    if hp < S.st.healing - 0.5 then hpText = hpText .. " (no Spiritual Guidance)" end
    local text = "(" .. fmtInt(p.base) .. " + " .. trim(sp.coeff, 3) .. " x " .. hpText .. ")"
    if math.abs(mult - 1) > 1e-4 then
      text = text .. " x " .. trim(mult, 3) .. (p.talentMult and " talents" or " Healing Light")
    end
    line(text .. " = " .. fmtInt(first))
  else
    line((shield and "Absorbs " or "Heals ") .. fmtInt(first) .. " before crits")
  end
  if oathShare then
    line("+ " .. fmtInt(sp.healOn - sp.healOff) .. " Oath of Light on " .. fmtPct(oathShare) .. " of casts = " .. fmtInt(heal))
  end
  if this.power and this.power < 0.995 and p.fullCoeff then
    line("Coefficient " .. trim(sp.coeff, 3) .. " = " .. trim(p.fullCoeff, 3) .. " x " .. fmtPct(this.power) .. " (downranked)")
  end
  local value = raw.expected
  if not shield and heal > 0 and value > heal + 0.05 then
    local crit = p.crit or sp.crit or 0
    line(string.format("x %s with crits (%s x %s) = %s", trim(value / heal, 3), string.format("%.1f%%", crit * 100),
      trim((p.critMulti or sp.critMulti or 1.5) - 1, 2), fmtInt(value)))
  end
  local b = sp.bodies or 1
  local aegis = (sp.aegis or 0) / b
  if aegis > 0.5 then
    value = value + aegis
    line("+ " .. fmtInt(aegis) .. " Divine Aegis = " .. fmtInt(value))
  end
  local targets = raw.targets or 1
  if math.abs(targets - 1) > 1e-6 then
    value = value * targets
    line("x " .. trim(targets, 1) .. " targets = " .. fmtInt(value) .. " a cast")
  end
  local oh = set.overheal and set.overheal[key] or 0
  if oh > 0 and aegis <= 0.5 and (raw.onYou or 0) <= 0.5 then
    line("x " .. trim(1 - oh, 2) .. " after " .. fmtPct(oh) .. " overheal = " .. GREEN .. fmtInt(value * (1 - oh)) .. "|r")
  elseif this.heal and this.heal > 0 and math.abs(this.heal - value) > 0.5 then
    line("After overheal, all of it: " .. GREEN .. fmtInt(this.heal) .. "|r")
  end
end

-- Every rank: its heal (raw, with crits, on one target) / its mana = heal per mana.
-- The rank you hover in white, the most efficient in green, a downranked one's share
-- of your healing power in orange. Ranks at the floor (10%) share one line.
local function addRankTable(tt, this, best, ranks)
  local low, floor = 0, math.huge
  for _, rk in ipairs(ranks) do floor = math.min(floor, rk.power or 1) end
  local function atFloor(rk) return floor < 0.995 and math.abs((rk.power or 1) - floor) < 1e-6 end
  for _, rk in ipairs(ranks) do if atFloor(rk) then low = low + 1 end end
  local fold = low >= 2
  tt:AddDoubleLine("  Rank", "Heal / Mana = Per mana", 0.62, 0.62, 0.62, 0.62, 0.62, 0.62)
  local folded = {}
  for _, rk in ipairs(ranks) do
    local isThis, isBest = rk.rank == this.rank, best and rk.rank == best.rank
    if fold and atFloor(rk) and not isThis and not isBest then
      folded[#folded + 1] = rk.rank
    else
      local raw = rk.raw
      local cost = (rk.cost or 0) + (raw.refund or 0)
      local left = (isThis and WHITE or GOLD) .. "  Rank " .. rk.rank .. "|r"
      if rk.power and rk.power < 0.995 then left = left .. ORANGE .. " (" .. fmtPct(rk.power) .. ")|r" end
      local right = fmtInt(raw.expected) .. " / " .. fmtInt(cost) .. " = " .. fmtHPM(raw.hpm)
      if isBest then right = GREEN .. right .. "|r" end
      tt:AddDoubleLine(left, right, 1, 1, 1, 1, 1, 1)
    end
  end
  if #folded > 0 then
    table.sort(folded)
    tt:AddLine(string.format("%s  Ranks %d-%d: %s of your healing power|r", GRAY, folded[1], folded[#folded], fmtPct(floor)))
  end
end

local function AddSpellLine(tt, id)
  ns.Count("spellHook")
  if isSecret(id) or type(id) ~= "number" or not ns.enabled or tt.hmSpell == id then return end
  local tip = ns.db and ns.db.tooltips or {}
  if tip.spells == false then return end
  local ok, this, best, n, ranks, key, S = pcall(SpellRank, id)
  if not ok then ns.LogError("spellTooltip", this); return end
  if not this then return end
  tt.hmSpell, tt.hmShift = id, shiftDown()
  -- rows, raw like other addons show them: before overheal, at the spell's full cost, on
  -- your target (Holy Binding's heal on you is a row of its own)
  local raw = this.raw
  local function row(label, value) tt:AddDoubleLine("  " .. label, value, 1, 0.82, 0, 1, 1, 1) end
  local def = E.SPELLS and E.SPELLS[key]
  local shield = def and def.shield
  tt:AddLine(TAG)
  if tt.hmShift then
    local okW, err = pcall(addWorking, tt, key, this, S)
    if not okW then ns.LogError("spellTooltip", err) end
    if raw.onYou > 0.5 then row("Also on you (Holy Binding)", fmtInt(raw.onYou)) end
    if n > 1 then addRankTable(tt, this, best, ranks) end
    return
  end
  row(shield and "Absorbs" or "Expected heal", fmtInt(raw.expected))
  row("Heal per mana", fmtHPM(raw.hpm))
  row("Heal per second", fmtInt(raw.hps))
  if raw.onYou > 0.5 then row("Also on you (Holy Binding)", fmtInt(raw.onYou)) end
  -- a downranked rank: what it really heals (the game's tooltip can leave the penalty out)
  if this.power and this.power < 0.995 then
    tt:AddLine(string.format("%s  Downranked: %s %s (%s of your healing power)|r", ORANGE,
      shield and "absorbs" or "heals", fmtInt(raw.heal), fmtPct(this.power)))
  end
  if n > 1 and best then
    if best.rank == this.rank then
      tt:AddLine(GREEN .. "  Your most efficient rank|r")
    else
      tt:AddLine(string.format("%s  Most efficient: Rank %d (%s per mana)|r", GRAY, best.rank, fmtHPM(best.raw.hpm)))
    end
  end
  tt:AddLine(GRAY .. "  Shift: the math and every rank|r")
end

-- Shift pressed or let go over a spell tooltip: draw it again with the other view.
-- Action buttons redraw their tooltips on their own every so often; the spellbook doesn't.
local function RefreshSpellTip(tt)
  if not (tt and tt.hmSpell and tt.IsShown and tt:IsShown()) then return end
  if tt.hmShift == shiftDown() then return end
  tt.hmSpell = nil
  if tt.RefreshData then
    tt:RefreshData()
  else
    local owner = tt.GetOwner and tt:GetOwner()
    local onEnter = owner and owner.GetScript and owner:GetScript("OnEnter")
    if onEnter then onEnter(owner) end
  end
end
ns.RefreshSpellTip = RefreshSpellTip

-- The same for an item tooltip with Shift's lines to show or take away.
local function RefreshItemTip(tt)
  if not (tt and tt.fpLink and tt.hmItemParts and tt.IsShown and tt:IsShown()) then return end
  if tt.hmItemShift == shiftDown() then return end
  tt.fpLink = nil
  if tt.RefreshData then
    tt:RefreshData()
  else
    local owner = tt.GetOwner and tt:GetOwner()
    local onEnter = owner and owner.GetScript and owner:GetScript("OnEnter")
    if onEnter then onEnter(owner) end
  end
end
ns.RefreshItemTip = RefreshItemTip

---------------------------------------------------------------------------
-- Hooks: the newer tooltip pipeline when GameTooltip runs it (Forever does),
-- otherwise the classic scripts. Same checks StatCap uses.
---------------------------------------------------------------------------
local function hasScript(frame, name)
  if not (frame and frame.HasScript) then return false end
  local ok, yes = pcall(frame.HasScript, frame, name)
  return ok and yes == true
end

-- A macro's tooltip (#showtooltip) comes as its own kind, not a spell, even when it shows
-- one. Its spell: the button's macro as it stands now (GetMacroSpell reads [help]/[harm]
-- and the other conditions each time the tooltip is drawn), else the tooltip's own spell
-- line, else what the tooltip says it shows. A macro showing an item gives nothing.
local function MacroSpell(tt, data)
  local owner = tt.GetOwner and tt:GetOwner()
  local AB = ns.ActionBars
  if owner and AB and AB.SpellOfButton then
    local id = AB.SpellOfButton(owner)
    if id == false then return nil end   -- the client hid it
    if id then return id end
  end
  local lines = type(data) == "table" and data.lines
  if type(lines) == "table" then
    for _, line in ipairs(lines) do
      if type(line) == "table" then
        local id, kind = line.tooltipID, line.tooltipType
        if isSecret(id) or isSecret(kind) then return nil end
        if type(id) == "number" and kind ~= nil and kind == Enum.TooltipDataType.Spell then return id end
      end
    end
  end
  if tt.GetSpell then
    local ok, _, id = pcall(tt.GetSpell, tt)
    if ok and not isSecret(id) and type(id) == "number" then return id end
  end
  return nil
end
ns.MacroSpell = MacroSpell

function ns.HookTooltips()
  local pipeline = type(GameTooltip.ProcessInfo) == "function" and TooltipDataProcessor
    and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType
  ns.hookPath = pipeline and "pipeline" or "classic scripts"
  if pipeline then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt)
      if tt ~= GameTooltip and tt ~= ItemRefTooltip then return end
      local link
      if TooltipUtil and TooltipUtil.GetDisplayedItem then link = select(2, TooltipUtil.GetDisplayedItem(tt))
      elseif tt.GetItem then link = select(2, tt:GetItem()) end
      AddItemLine(tt, link)
    end)
    -- spells: the spellbook, action bars and spell links
    if Enum.TooltipDataType.Spell then
      TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Spell, function(tt, data)
        if tt ~= GameTooltip and tt ~= ItemRefTooltip then return end
        local ok, err = pcall(function()
          local id = type(data) == "table" and data.id or nil
          if not isSecret(id) and id == nil and tt.GetSpell then id = select(2, tt:GetSpell()) end
          AddSpellLine(tt, id)
        end)
        if not ok then ns.LogError("spellTooltip", err) end
      end)
    end
    -- macros on your action bars that show a healing spell (#showtooltip)
    if Enum.TooltipDataType.Macro then
      TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Macro, function(tt, data)
        if tt ~= GameTooltip then return end
        local ok, err = pcall(function() AddSpellLine(tt, MacroSpell(tt, data)) end)
        if not ok then ns.LogError("spellTooltip", err) end
      end)
    end
  else
    if hasScript(GameTooltip, "OnTooltipSetItem") then
      GameTooltip:HookScript("OnTooltipSetItem", function(tt) AddItemLine(tt, select(2, tt:GetItem())) end)
    end
    if hasScript(GameTooltip, "OnTooltipSetSpell") then
      GameTooltip:HookScript("OnTooltipSetSpell", function(tt)
        local ok, err = pcall(function() AddSpellLine(tt, select(2, tt:GetSpell())) end)
        if not ok then ns.LogError("spellTooltip", err) end
      end)
    end
  end
  -- a macro on an action button, for a client that doesn't send it through the macro
  -- post-call above: after the tooltip is set, the macro's spell (skipped when a hook
  -- above already added it, since tt.hmSpell holds it then)
  if hooksecurefunc and type(GameTooltip.SetAction) == "function" then
    hooksecurefunc(GameTooltip, "SetAction", function(tt, slot)
      local ok, err = pcall(function()
        local AB = ns.ActionBars
        local id = AB and AB.MacroSpellOfSlot and AB.MacroSpellOfSlot(slot)
        if id then AddSpellLine(tt, id) end
      end)
      if not ok then ns.LogError("spellTooltip", err) end
    end)
  end
  for _, tt in ipairs({ GameTooltip, ItemRefTooltip }) do
    if tt and hasScript(tt, "OnTooltipCleared") then
      tt:HookScript("OnTooltipCleared", function(t) t.fpLink = nil; t.hmSpell = nil; t.hmItemParts = nil end)
    end
  end
  -- Shift over a spell tooltip switches it to the math and every rank (and back)
  local mods = CreateFrame("Frame")
  mods:RegisterEvent("MODIFIER_STATE_CHANGED")
  mods:SetScript("OnEvent", function(_, _, which)
    if which ~= "LSHIFT" and which ~= "RSHIFT" then return end
    for _, tt in ipairs({ GameTooltip, ItemRefTooltip }) do
      local ok, err = pcall(RefreshSpellTip, tt)
      if not ok then ns.LogError("spellTooltip", err) end
      ok, err = pcall(RefreshItemTip, tt)
      if not ok then ns.LogError("itemTooltip", err) end
    end
  end)
end
