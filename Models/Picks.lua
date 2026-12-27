--[[ Holy Math - Models/Picks.lua
     The Enchants & consumables tab: for each slot and each thing you can have on at once, what is worth the
     most to you in a raid, in healing power (Models/RaidValues.lua: raid logs, with your talents).

     The worth decides: what most healers do is not always the best (few use Cerebral Cortex Compound). How many
     healers of your spec use it (Models/RaidUse.lua, the same logs) only picks between two about equal (P.Even: the crit elixirs, Dark and Demonic Rune, Insight
     and Revelation on a Discipline Priest).

     Counted as in a raid: a crit elixir's own intellect or spirit is not (Arcane Intellect and Divine Spirit
     override it: 101 pairs of pulls in the logs, the same healer in the same gear with and without Elixir of the Owl: +0
     intellect with Arcane Intellect up, +28 to +31 without). Cerebral Cortex Compound, Gizzard Gum, Kreeg's Stout Beatdown and
     food do stack with the raid's buffs (the same check).
     Potions and runes: one use in a boss kill, its mana as if it were in your pool from the start.

     No game calls here: what you have on comes in as auras, an oil's enchant id and your items' enchant ids.
]]--

local _, ns = ...
local P = {}

P.ENCHANTS = {
  { key = "head", name = "Head", slot = 1 }, { key = "neck", name = "Neck", slot = 2 },
  { key = "shoulder", name = "Shoulders", slot = 3 }, { key = "back", name = "Back", slot = 15 },
  { key = "chest", name = "Chest", slot = 5 }, { key = "wrist", name = "Wrist", slot = 9 },
  { key = "hands", name = "Hands", slot = 10 }, { key = "legs", name = "Legs", slot = 7 },
  { key = "feet", name = "Feet", slot = 8 }, { key = "weapon", name = "Weapon", slot = 16 },
  { key = "offhand", name = "Off hand", slot = 17 },
}
P.CONSUMABLES = {
  { key = "flask", name = "Flask" }, { key = "elixirHeal", name = "Healing elixir" },
  { key = "elixirMp5", name = "MP5 elixir" }, { key = "elixirCrit", name = "Crit elixir" },
  { key = "elixirHealth", name = "Health elixir" }, { key = "food", name = "Food or tea" },
  { key = "rum", name = "Beverage" }, { key = "zanza", name = "Blasted Lands" },
  { key = "oil", name = "Weapon oil" }, { key = "potion", name = "Potion" }, { key = "rune", name = "Rune" },
}
-- potions and runes in the logs, by the model's key: the spell they cast. One not here (Restored Mana
-- Potion) was never used in a logged kill, so it is not offered.
P.CAST = { majorMana = 17531, superiorMana = 17530, greaterMana = 11903, majorMenders = 1251948,
  darkRune = 27869, demonicRune = 16666 }

-- An enchant's or item's name without what its row says: "Enchant Bracer - Healing Power" -> "Healing Power".
function P.Short(name) return (name:gsub("^Enchant .- %- ", ""):gsub("^Lesser Arcane Amalgamation", "Amalgamation")) end

-- best first; the same worth: the one more healers use, then the lower id
local function order(list)
  table.sort(list, function(a, b)
    if math.abs(a.d - b.d) > 1e-6 then return a.d > b.d end
    local x, y = a.use and a.use[2] or 0, b.use and b.use[2] or 0
    if x ~= y then return x > y end
    return (a.it.id or 0) < (b.it.id or 0)
  end)
  return list
end

-- About equal: less than RV.EVEN healing power apart, or 5% (the worth of a proc is no better known than that).
P.SAME = 0.05
function P.Even(RV, best, d) return best - d < math.max(RV.EVEN, P.SAME * best) end

-- the one to use: the best, or one about equal to it that more healers use
local function pick(RV, list)
  local top = list[1]
  local best = top
  for _, e in ipairs(list) do
    if e.d > 0 and P.Even(RV, top.d, e.d) and (e.use and e.use[2] or 0) > (best.use and best.use[2] or 0) then best = e end
  end
  return best
end

-- what is left to gain over yours (0 when yours is about equal), and whether yours will do
local function settle(RV, row)
  local b, c = row.best, row.cur
  if not b then row.gain = 0; return end
  if b.d <= 0 then                                     -- nothing here heals: whatever you have on will do
    row.gain, row.good = 0, c ~= nil
    return
  end
  row.good = c ~= nil and P.Even(RV, b.d, c.d)
  row.gain = row.good and 0 or b.d - (c and c.d or 0)
end

-- which spec's use: by its worth table (RV.TABLE's key)
local function specUse(RV, U, raid)
  for key, t in pairs(RV.TABLE) do if t == raid then return U.SPECS[key] end end
end

-- One row an enchant slot: { key, name, slot, list = { { it, d, use, plain } ... } best first, best, cur
-- (what is on yours: an entry, or { it = { unknown = true } }), good (yours is the best, or about equal), gain
-- (what the best adds in its place), noItem (nothing worn there) }. d: healing power over no enchant. use: { % of all, % of the top quarter } or nil.
-- plain: gives no healing (listed because many wear it); in a row with nothing else, the most worn is best.
-- a: E, D, U, RV, CR, S (the addon state), ids ({ [slot] = enchant id, false for an item without one }),
--    main ("weapon" or "twohand"), off ("offhand", "shield" or nil).
function P.Enchants(a)
  local E, D, S, RV, CR = a.E, a.D, a.S, a.RV, a.CR
  local use = specUse(RV, a.U, S.raid) or { enchants = {} }
  local function value(diff, input)
    return RV.Worth((not input or input == S.input) and S.values or RV.Values(E, input, S.raid), diff)
  end
  local out = {}
  for _, def in ipairs(P.ENCHANTS) do
    local row = { key = def.key, name = def.name, slot = def.slot, list = {} }
    local kind = def.key
    if kind == "weapon" then kind = a.main or "weapon" elseif kind == "offhand" then kind = a.off or "offhand" end
    local shares = use.enchants[def.key == "offhand" and "off" or kind] or {}
    local id = a.ids[def.slot]
    local cur
    if id and id ~= 0 then
      for _, e in ipairs(D.enchants) do if e.id == id and e.row == kind then cur = e end end
      cur = cur or { id = id, unknown = true, stats = {} }
    end
    local worn = cur and not cur.unknown and CR.EnchantChange(E, S, S.casts, cur, nil, value) or 0
    for _, e in ipairs(D.enchantByRow[kind] or {}) do
      local d = e == cur and worn or CR.EnchantChange(E, S, S.casts, cur, e, value) + worn
      row.list[#row.list + 1] = { it = e, d = d, use = shares[e.id] }
    end
    order(row.list)
    -- what many wear there that gives no healing
    local others = {}
    for _, o in ipairs(a.U.OTHER) do
      if o[5] == def.key then
        others[#others + 1] = { it = { id = o[1], item = o[2], spell = o[3], name = o[4], enchant = true, stats = {} }, d = 0,
                                plain = true, use = shares[o[1]] }
      end
    end
    for _, o in ipairs(order(others)) do row.list[#row.list + 1] = o end
    row.best = row.list[1] and pick(RV, row.list)
    if cur then
      for _, e in ipairs(row.list) do if e.it.id == cur.id then row.cur = e end end
      row.cur = row.cur or { it = cur, d = worn, use = shares[cur.id], plain = cur.unknown }
    end
    row.noItem = id == nil
    settle(RV, row)
    out[#out + 1] = row
  end
  return out
end

-- One row a kind of consumable, the same shape; cur: what you have on. An entry's extra: "+400 health" for one
-- that gives no healing; zone: what a Natural flask's crit gives in its zones. A row's any: % who had any of it.
-- a: E, D, U, RV, CR, S, auras ({ { id, amount } ... }), oil (your weapon's temporary enchant id).
function P.Consumables(a)
  local E, D, S, RV = a.E, a.D, a.S, a.RV
  local use = specUse(RV, a.U, S.raid) or { buffs = {}, oil = {}, casts = {} }
  local level = S.st.level or 60
  local active = a.CR.Active(D, a.auras, a.oil)
  local out = {}
  for _, def in ipairs(P.CONSUMABLES) do
    local row = { key = def.key, name = def.name, list = {}, any = def.key == "elixirCrit" and use.crit or nil }
    if def.key == "potion" or def.key == "rune" then
      for _, p in ipairs(E.POTIONS) do
        if p.group == def.key and P.CAST[p.key] and (p.lvl or 1) <= level then
          local d = p.mana and p.mana * S.raid.mana or (p.healing or 0) * (p.dur or 0) / RV.FIGHT
          row.list[#row.list + 1] = { it = { id = p.id, name = p.name, potion = p }, d = d, use = use.casts[P.CAST[p.key]] }
        end
      end
    else
      for _, it in ipairs(D.byRow[def.key] or {}) do
        if it.lvl <= level and it.prof == 0 then
          local e = { it = it, d = RV.Worth(S.values, it.stats), use = (def.key == "oil" and use.oil or use.buffs)[it.aura] }
          if it.health then e.extra = string.format("+%g health", it.health)
          elseif it.stamina then e.extra = string.format("+%g stamina", it.stamina) end
          if it.zoneCrit then e.zone = RV.Worth(S.values, { crit = it.zoneCrit }) end
          row.list[#row.list + 1] = e
        end
      end
    end
    order(row.list)
    -- the ones that give no healing: the most health or stamina first
    if row.list[1] and row.list[1].d <= 0 then
      table.sort(row.list, function(x, y)
        local m, n = (x.it.health or 0) + (x.it.stamina or 0), (y.it.health or 0) + (y.it.stamina or 0)
        if m ~= n then return m > n end
        local u, v = x.use and x.use[2] or 0, y.use and y.use[2] or 0
        if u ~= v then return u > v end
        return x.it.id < y.it.id
      end)
    end
    -- foods of a kind share one Well Fed buff, so the logs can't tell them apart: its use goes to the best one
    local seen = {}
    for _, e in ipairs(def.key == "food" and row.list or {}) do
      if seen[e.it.aura] then e.use = nil end
      seen[e.it.aura] = true
    end
    row.best = row.list[1] and pick(RV, row.list)
    local cur = active[def.key]
    if cur then
      for _, e in ipairs(row.list) do if e.it.id == cur.id then row.cur = e end end
      row.cur = row.cur or { it = cur, d = RV.Worth(S.values, cur.stats) }
    end
    settle(RV, row)
    out[#out + 1] = row
  end
  return out
end

if ns then ns.Picks = P end
return P
