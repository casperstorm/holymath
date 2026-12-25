--[[ Holy Math - Models/ConsumableRank.lua
     What consumables and enchants are worth to you. The item tooltips' Enchant rows use
     CR.EnchantChange, and your weapon's proc enchant CR.ProcStats (Core.lua); the rest (CR.Rank,
     CR.RankEnchants, CR.EnchantCurve) drew the Consumables and Enchants tabs, gone in 2.12.0, and
     stays for the tests and tools. Consumables: for each row (one flask, one elixir of each kind, one food or drink, one
     weapon oil: Models/ConsumableData.lua), what each item you can use at your level adds to
     your healing per second, best first. Through the whole fight model (E.ConsumableCompare),
     with your stats as the game shows them, so what you have on is in them already: an item
     counts in place of the one of its row you have on (its stats less that one's).

     Potions and runes are the model's (E.POTIONS): each used as often as its cooldown lets you,
     against nothing on that cooldown (E.PotionGain).

     No game calls here: what you have on comes in as auras ({ id, amount }) and your weapon's
     temporary enchant id (the Consumables tab read them; it is gone in 2.12.0).
]]--

local _, ns = ...
local CR = {}

local KEYS = { "healing", "int", "spirit", "mp5", "crit", "mana" }

-- What you have on, by row: from your auras (a food or drink's Well Fed buff is shared by
-- many, told apart by its amount) and the weapon's temporary enchant (an oil).
-- auras: { { id = spell id, amount = the first value or nil } ... }; oil: enchant id or nil.
function CR.Active(D, auras, oil)
  local byAura = {}
  for _, it in ipairs(D.items or {}) do
    if it.row ~= "oil" then
      byAura[it.aura] = byAura[it.aura] or {}
      table.insert(byAura[it.aura], it)
    end
  end
  local active = {}
  for _, a in ipairs(auras or {}) do
    local list = byAura[a.id]
    if list then
      local pick
      if #list == 1 then pick = list[1]
      else
        for _, it in ipairs(list) do if a.amount and it.amount == a.amount then pick = it end end
      end
      -- several share the aura and its amount can't be read: the strongest of them you can use
      if not pick and not a.amount then
        for _, it in ipairs(list) do if not pick or it.lvl > pick.lvl then pick = it end end
      end
      if pick then active[pick.row] = pick end
    end
  end
  if oil and oil ~= 0 then
    for _, it in ipairs(D.items or {}) do if it.row == "oil" and it.aura == oil then active.oil = it end end
  end
  return active
end

-- A crit elixir's own stat (Owl's intellect, Sages' and Whale's spirit) that no class buff on you
-- overrides: { int = true } and so on. The game puts Arcane Intellect's and Divine Spirit's
-- intellect and spirit in place of the elixir's (a raid consumables guide, Discord, Dec 2026; not
-- checked in game by Holy Math), so it counts only without them. auras: as CR.Active's.
function CR.OwnCounts(D, auras)
  local on = {}
  for _, a in ipairs(auras or {}) do on[a.id] = true end
  local counts = {}
  for _, k in ipairs(KEYS) do
    local over = false
    for _, id in ipairs(D.raidBuffs and D.raidBuffs[k] or {}) do if on[id] then over = true end end
    counts[k] = not over
  end
  return counts
end

-- An item's stats as they count for you: with a crit elixir's own stat where counts says so.
function CR.StatsOf(it, counts)
  if not (it.own and counts) then return it.stats end
  local st = {}
  for k, v in pairs(it.stats) do st[k] = v end
  for k, v in pairs(it.own) do if counts[k] then st[k] = (st[k] or 0) + v end end
  return st
end

-- a beats b: as much of every stat (its own stat, stamina, health and zone crit too), more of one
local ALL = { "healing", "int", "spirit", "mp5", "crit", "mana", "stamina", "health", "zoneCrit" }
local function statOf(it, k)
  if k == "stamina" or k == "health" or k == "zoneCrit" then return it[k] or 0 end
  return ((it.stats or {})[k] or 0) + ((it.own or {})[k] or 0)
end
function CR.Beats(a, b)
  local more = false
  for _, k in ipairs(ALL) do
    local x, y = statOf(a, k), statOf(b, k)
    if x < y then return false end
    if x > y then more = true end
  end
  return more
end

-- The change in stats from putting it in place of the one of its row you have on. counts: which
-- own stats of a crit elixir count (CR.OwnCounts; nil: none, as in a raid).
function CR.Diff(it, active, counts)
  local cur = active[it.row]
  local a, b = CR.StatsOf(it, counts), cur and CR.StatsOf(cur, counts)
  local diff = {}
  for _, k in ipairs(KEYS) do diff[k] = (a[k] or 0) - (b and b[k] or 0) end
  return diff, cur
end

-- Every row's list, best first: { row = key, items = { { it, d, pct, worn, over } ... } }, and
-- the potion and rune rows. args: E, D, S (the addon state: st, input, rotation), auras, oil,
-- yield (called between model runs, or nil). An item you have on: d is what it gives you
-- (against none of its row), worn true; the rest: d in its place. over: against none of its
-- row, which orders the list (one that beats yours comes before it). A crit elixir whose own
-- stat a class buff on you overrides: ownD, what that stat would add without the buff, and
-- ownBy, the stat; equal ones (the same 2% crit) are ordered by it, so Owl's intellect and Sages'
-- and Whale's spirit come before Mongoose's agility.
function CR.Rank(a)
  local E, D, S = a.E, a.D, a.S
  local yield = a.yield or function() end
  local level = S.st.level or 60
  local active = CR.Active(D, a.auras, a.oil)
  local counts = CR.OwnCounts(D, a.auras)
  local t = E.Talents(S.input.talents, S.input.settings.rules, S.input.settings.overrides)
  local base = E.Rotation(S.rotation, S.st, t, S.input.settings)
  if not base then return nil, "no model for your playstyle" end
  local out = { active = active, now = base.ehps, rows = {} }
  -- what the one of a row you have on gives you: you without it (as a share of that)
  local function worth(row)
    local d = E.ConsumableCompare(S.rotation, S.st, S.input, (CR.Diff({ row = row, stats = {} }, active, counts)), base) or 0
    return -d, -d / math.max(1, base.ehps + d)
  end
  for _, row in ipairs(D.rows) do
    local list = {}
    local cur = active[row]
    local curD, curPct = 0, 0
    if cur then curD, curPct = worth(row) end
    for _, it in ipairs(D.byRow[row] or {}) do
      if it.lvl <= level and it.prof == 0 then
        local e
        if cur and cur.id == it.id then
          e = { it = it, d = curD, pct = curPct, worn = true, over = curD }
        else
          local diff = CR.Diff(it, active, counts)
          local d, pct = E.ConsumableCompare(S.rotation, S.st, S.input, diff, base)
          e = { it = it, d = d or 0, pct = pct or 0, over = (d or 0) + curD }
        end
        list[#list + 1] = e
        yield()
        -- a Natural flask's crit, only in some zones: what it would be worth there
        if it.zoneCrit then
          local diff = e.worn and {} or CR.Diff(it, active, counts)
          diff.crit = (diff.crit or 0) + it.zoneCrit
          e.zoneD = (E.ConsumableCompare(S.rotation, S.st, S.input, diff, base) or 0) + (e.worn and e.d or 0)
          yield()
        end
        -- its own stat, overridden by a class buff on you: what it would add without that buff
        for k, v in pairs(it.own or {}) do
          if not counts[k] then
            local diff = CR.Diff(it, active, counts)
            diff[k] = (diff[k] or 0) + v
            local full = E.ConsumableCompare(S.rotation, S.st, S.input, diff, base) or 0
            e.ownD, e.ownBy = full - ((e.worn and 0) or e.d), k
            yield()
          end
        end
      end
    end
    -- what another of the row you can use beats in every stat isn't listed (Runn Tum Tuber Surprise
    -- under the 20-intellect foods at 60), unless you have it on; every crit elixir is listed (in a raid
    -- they give the same 2% crit: the cheapest will do)
    local kept = {}
    for _, e in ipairs(list) do
      local beaten = false
      if not e.worn and row ~= "elixirCrit" then         -- the crit elixirs: their crit doesn't stack, all kept
        for _, f in ipairs(list) do if f ~= e and CR.Beats(f.it, e.it) then beaten = true; break end end
      end
      if not beaten then kept[#kept + 1] = e end
    end
    list = kept
    -- the one you have on is shown too, even when you couldn't pick it now (a level-1 sweet)
    if cur and (cur.hidden or cur.lvl > level or cur.prof ~= 0) then
      list[#list + 1] = { it = cur, d = curD, pct = curPct, worn = true, over = curD }
    end
    table.sort(list, function(x, y)
      if math.abs(x.over - y.over) > 1e-6 then return x.over > y.over end
      local xo, yo = x.ownD or 0, y.ownD or 0
      if math.abs(xo - yo) > 1e-6 then return xo > yo end
      if x.it.lvl ~= y.it.lvl then return x.it.lvl > y.it.lvl end
      return x.it.id < y.it.id
    end)
    out.rows[#out.rows + 1] = { row = row, items = list }
  end
  -- potions and runes: each on its cooldown, against nothing there
  local inList = {}
  for _, e in ipairs(S.input.settings.potions or {}) do if (e.n or 0) > 0 then inList[e.key] = true end end
  for _, grp in ipairs({ "potion", "rune" }) do
    local list = {}
    for _, p in ipairs(E.POTIONS) do
      if p.group == grp and (p.lvl or 1) <= level then
        local d, pct = E.PotionGain(S.rotation, S.st, S.input, p.key)
        list[#list + 1] = { it = { id = p.id, name = p.name, lvl = p.lvl or 1, row = grp, potion = p }, d = d or 0,
                            pct = pct or 0, worn = inList[p.key] or nil }
        yield()
      end
    end
    table.sort(list, function(x, y)
      if math.abs(x.d - y.d) > 1e-6 then return x.d > y.d end
      return x.it.lvl > y.it.lvl
    end)
    out.rows[#out.rows + 1] = { row = grp, items = list }
  end
  return out
end

---------------------------------------------------------------------------
-- Enchants: for each slot, what each enchant adds over the one on your item there
---------------------------------------------------------------------------
-- the character window's slot for each row
CR.ENCHANT_SLOT = { head = 1, neck = 2, shoulder = 3, back = 15, chest = 5, wrist = 9, hands = 10, legs = 7, feet = 8,
  weapon = 16, twohand = 16, offhand = 17, shield = 17 }

-- Your fight's casts: a second, and the share that aren't Renew (Revelation spends its crit on
-- the next spell, and Renew can't crit).
local function castsOf(r, fl)
  local total, renew = (r.fiveSecondCasts or 0) + (r.innerFocus and r.innerFocus.casts or 0), 0
  for _, s in ipairs(r.steps or {}) do
    total = total + s.casts
    if s.key == "RENEW" then renew = renew + s.casts end
  end
  return total / math.max(1, fl), total > 0 and (1 - renew / total) or 1
end

-- Revelation on a priest, per cast of each block (wowsims' evidence EV-0149 and a raid log of
-- Mercy's, 17 Dec 2026: 60 procs). The chance rolls on each heal that lands and doesn't crit:
-- Penance's three bolts each roll, Power Word: Shield and Renew's ticks never do. The buff's one
-- charge goes to the next Lesser Heal, Heal, Flash Heal, Greater Heal, Prayer of Healing, Holy
-- Nova or Penance cast, and that cast crits (every target of Prayer of Healing and Holy Nova);
-- Power Word: Shield, Renew and Prayer of Mending leave it (28 of 28 shields in the log). On
-- Penance one bolt takes it: 30 of 30 in the log crit and took the charge as they landed. A
-- spell far under your level rolls less: clamp((its level + 32 - yours) / 20, 0, 1) of the chance.
-- Any other block: one roll and no spend.
local REVELATION_PRIEST = {
  ROLLS = { PENANCE = 3, PWS = 0, RENEW = 0 },
  SPENDS = { LESSER = 1, HEAL = 1, FLASH = 1, BH = 1, GH = 1, POH = 1, NOVA = 1, PENANCE = 1 / 3 },   -- of a cast's heal
  NO_CRIT = { PWS = true, RENEW = true },
}

local function levelShare(E, key, rank, level)
  local sp = E.SPELLS and E.SPELLS[key]
  local rk = sp and sp.ranks and sp.ranks[rank or #sp.ranks]
  if not rk or not rk.lvl then return 1 end
  return math.max(0, math.min(1, (rk.lvl + 32 - level) / 20))
end

-- Revelation's average as a crit chance on every heal that can crit (the engine's flat crit):
-- what its crits add, over what all those heals are. A proc from Penance's first or second bolt
-- goes to the next bolt; any other to the next cast that uses it, by how often you cast each, if
-- one comes within the buff's 15 s. The filler's casts in the pauses (5-second rule) and Inner
-- Focus's Prayers of Healing count with the blocks. c: your crit without it (crits don't roll
-- it, and a crit it forces on one that would have anyway adds nothing). nil: nothing to count.
local function revelationPriest(E, S, base, c)
  local level = S.st.level or S.input.level or 60
  local fl = math.max(1, base.fl or S.input.settings.fightLength or 1)
  local T = REVELATION_PRIEST
  local blocks = {}
  for _, s in ipairs(base.steps or {}) do
    blocks[#blocks + 1] = { key = s.key, rank = s.rank, n = (s.casts or 0) + (s.pauseCasts or 0),
                            per = s.perCast or (s.casts or 0) > 0 and (s.raw or 0) / s.casts or 0 }
  end
  local inf = base.innerFocus
  if inf and (inf.casts or 0) > 0 then blocks[#blocks + 1] = { key = "POH", rank = inf.rank, n = inf.casts, per = inf.perCast or 0 } end
  local rolls, inside, spendCasts, spendHeal, critable = 0, 0, 0, 0, 0
  for _, b in ipairs(blocks) do
    if b.n > 0 then
      local r = b.n * (T.ROLLS[b.key] or 1) * levelShare(E, b.key, b.rank, level)
      if b.key == "PENANCE" then
        -- the first two bolts' procs crit the next bolt; the last one's waits for the next cast
        inside = inside + r * 2 / 3 * b.per / 3
        r = r / 3
      end
      rolls = rolls + r
      if T.SPENDS[b.key] then
        spendCasts = spendCasts + b.n
        spendHeal = spendHeal + b.n * b.per * T.SPENDS[b.key]
      end
      if not T.NO_CRIT[b.key] then critable = critable + b.n * b.per end
    end
  end
  if critable <= 0 then return nil end
  -- the heal its crits land on, over the fight
  local landed = inside
  if spendCasts > 0 then
    landed = landed + rolls * (1 - math.exp(-15 * spendCasts / fl)) * spendHeal / spendCasts
  end
  return 100 * 0.08 * (1 - c) * landed * (1 - c) / critable
end

-- A proc as the stats it gives on average over your fight (gear units: E.StatDelta's).
--   Insight: 35% a heal, then 45 s before it can again, +100% spirit for 10 s (the game's spell
--     row): your spirit that much more on average. In raids it is up for the share it was in raid
--     logs (base.insight, Models/RaidValues.lua); in a fight of the old model, 10 / (45 + the wait
--     for a proc).
--   Revelation: 8% on a heal that doesn't crit (wowsims' rate; Mercy's raid log: 38 of 418 Penance
--     bolts, 7 of 75 Greater Heals), and the next spell that uses it crits. A priest's is counted
--     per block (revelationPriest); a paladin's: each direct heal 6.8% more likely to crit, of what
--     wasn't a crit (raid logs, Dec 2026: 28,545 procs in 424,488 heals of 8,518 paladins).
function CR.ProcStats(E, S, proc, base)
  local cps, direct = castsOf(base, base.fl or S.input.settings.fightLength)
  if proc == "insight" then
    local rate = 0.35 * cps
    if rate <= 0 then return {} end
    local share = base.insight or math.min(1, 10 / (45 + 1 / rate))
    local m = E.Multipliers(S.input)
    -- st.insightSpirit: the average already in your stats (Insight on your weapon, Core.lua)
    local spirit = S.st.spirit - (S.st.insightSpirit or 0)
    return { spirit = share * spirit / math.max(0.01, m.spirit) }, share
  elseif proc == "revelation" then
    if E.SPELLS and E.SPELLS.PENANCE then
      -- your crit without Revelation's average (Core.lua adds it to your stats when it's on your weapon)
      local worn = S.st.wornProc and S.st.wornProc.revelation and S.st.wornProc.revelation.crit or 0
      local crit = revelationPriest(E, S, base, math.max(0, math.min(1, (S.st.crit or 0) - worn / 100)))
      if crit then return { crit = crit }, 0.08 end
    end
    return { crit = 6.8 * direct * (1 - math.min(1, S.st.crit or 0)) }, 0.068
  end
  return {}
end

-- Your enchant in each row (from the item there): { row = enchant or { id = n, unknown = true } }.
-- ids: { [slot] = enchant id } read from your item links.
function CR.ActiveEnchants(D, ids)
  local byId = {}
  for _, e in ipairs(D.enchants or {}) do byId[e.id] = byId[e.id] or {}; byId[e.id][e.row] = e end
  local out = {}
  for _, row in ipairs(D.enchantRows or {}) do
    local id = ids and ids[CR.ENCHANT_SLOT[row]]
    if id and id ~= 0 then out[row] = (byId[id] and byId[id][row]) or { id = id, unknown = true, stats = {} } end
  end
  return out
end

-- Taking off the enchant e on your item: the stats that go (a negative diff: its own, and its
-- proc's average where that is in your stats already), and the input to count with then (nil:
-- yours). Insight or Revelation on your weapon is in your stats (Core.lua): it comes off like a
-- stat, and without Insight a point of spirit is only that point (no insightShare).
function CR.EnchantOff(E, S, e)
  local off, inp = {}, nil
  if not e or e.unknown then return off, nil end
  for k, v in pairs(e.stats or {}) do off[k] = -v end
  local inStats = e.proc and S.st.wornProc and S.st.wornProc[e.proc]
  if inStats then
    for k, v in pairs(inStats) do off[k] = (off[k] or 0) - v end
    inp = E.copy(S.input)
    inp.insightShare = nil
  end
  return off, inp
end

-- One enchant as the item tooltips count it: e in place of cur, the
-- one on your item there (nil or unknown: none that heals); with e nil, what cur gives you, over
-- no enchant. base: the casts its procs roll on (S.casts, the raid's). value(diff, input): what a
-- change in gear stats is worth (the tooltips: healing power, Models/RaidValues.lua); without it,
-- effective HPS from the fight model (the tests' and tools' lists).
function CR.EnchantChange(E, S, base, cur, e, value)
  local function compare(diff, input)
    if value then return value(diff, input or S.input) end
    return E.ConsumableCompare(S.rotation, S.st, input or S.input, diff, base) or 0
  end
  local off, inp = CR.EnchantOff(E, S, cur)
  -- a proc that isn't in your stats: what it gives you is what it would add
  local curProc = 0
  local procOut = cur and not cur.unknown and cur.proc and not inp
  if procOut then curProc = compare((CR.ProcStats(E, S, cur.proc, base))) end
  if not e then return procOut and curProc or -compare(off, inp) end
  local diff = {}
  for k, v in pairs(off) do diff[k] = v end
  for k, v in pairs(e.stats or {}) do diff[k] = (diff[k] or 0) + v end
  if e.proc then
    for k, v in pairs(CR.ProcStats(E, S, e.proc, base)) do diff[k] = (diff[k] or 0) + v end
  end
  return compare(diff, inp) - curProc
end

-- Every enchant row, best first: { row, items = { { it, d, pct, worn, over } ... } }. d: what it
-- adds in place of the one on your item there (the one on it: what that one gives you); over:
-- what it gives over no enchant, which orders the row (so one that beats yours comes before it).
-- args: E, D, S, ids ({ [slot] = enchant id }), yield; only: one row's key (that row alone).
function CR.RankEnchants(a)
  local E, D, S = a.E, a.D, a.S
  local yield = a.yield or function() end
  local t = E.Talents(S.input.talents, S.input.settings.rules, S.input.settings.overrides)
  local base = E.Rotation(S.rotation, S.st, t, S.input.settings)
  if not base then return nil, "no model for your playstyle" end
  local active = CR.ActiveEnchants(D, a.ids)
  local out = { active = active, now = base.ehps, rows = {} }
  local procCache = {}
  local function effective(e)
    local st = {}
    for k, v in pairs(e.stats or {}) do st[k] = v end
    if e.proc then
      procCache[e.proc] = procCache[e.proc] or CR.ProcStats(E, S, e.proc, base)
      for k, v in pairs(procCache[e.proc]) do st[k] = (st[k] or 0) + v end
    end
    return st
  end
  local function compare(diff, input) return E.ConsumableCompare(S.rotation, S.st, input or S.input, diff, base) or 0 end
  for _, row in ipairs(D.enchantRows or {}) do
   if not a.only or a.only == row then
    local list = {}
    local cur = active[row]
    -- what the one on now gives you: its stats are in yours (take them off), its proc isn't
    local curOff, curProc, inp = {}, 0, nil
    if cur and not cur.unknown then
      curOff, inp = CR.EnchantOff(E, S, cur)
      if cur.proc and not inp then curProc = compare(effective({ stats = {}, proc = cur.proc })) end
    end
    -- what the one on now gives you (none: nothing; one that gives no healing: nothing)
    local curWorth = 0
    if cur and not cur.unknown then curWorth = (cur.proc and not inp) and curProc or -compare(curOff, inp) end
    for _, e in ipairs(D.enchantByRow and D.enchantByRow[row] or {}) do
      if cur and cur.id == e.id then
        local d = curWorth
        list[#list + 1] = { it = e, d = d, pct = d / math.max(1, base.ehps - d), worn = true, over = d }
      else
        local diff = {}
        for k, v in pairs(curOff) do diff[k] = v end
        for k, v in pairs(effective(e)) do diff[k] = (diff[k] or 0) + v end
        local d = compare(diff, inp) - curProc
        list[#list + 1] = { it = e, d = d, pct = d / math.max(1, base.ehps), over = d + curWorth }
      end
      yield()
    end
    table.sort(list, function(x, y)
      if math.abs(x.over - y.over) > 1e-6 then return x.over > y.over end
      return x.it.id < y.it.id
    end)
    if #list > 0 then out.rows[#out.rows + 1] = { row = row, items = list } end
   end
  end
  return out
end

-- The spirit the Enchants graph runs along: as on your character sheet, less Insight's
-- average (Insight on your weapon, Core.lua).
function CR.CurveSpirit(st) return (st.spirit or 0) - (st.insightSpirit or 0) end

-- The spirit values the graph is worked out at, in steps of 50: from 150 under yours (never
-- under 0) to 1000, or 150 over yours past that.
function CR.CurveXs(spirit)
  local lo = math.max(0, math.floor((spirit - 150) / 50 + 0.5) * 50)
  local hi = math.max(1000, math.ceil((spirit + 150) / 50) * 50)
  local xs = {}
  for x = lo, hi, 50 do xs[#xs + 1] = x end
  return xs
end

-- One enchant row as your spirit changes: at each spirit in xs (CR.CurveSpirit's kind),
-- what each enchant there gives over no enchant (CR.RankEnchants' over), so the lines
-- cross where one overtakes another, whichever is on your item.
-- Only spirit moves; your playstyle stays the one Holy Math counts you as.
-- args: E, D, S, ids, row, xs, yield. Returns { row, xs, now = your spirit, series =
-- { { it = enchant, ys = { HPS at each x } } ... } } (the row's enchants, best at your spirit first).
function CR.EnchantCurve(a)
  local E, S = a.E, a.S
  local m = E.Multipliers(S.input)
  local share = S.input.insightShare or 0
  local now = CR.CurveSpirit(S.st)
  local out = { row = a.row, xs = a.xs, now = now, series = {} }
  local byId = {}
  for i, x in ipairs(a.xs) do
    -- gear spirit to add: each point is m.spirit on the sheet, and with Insight on your
    -- weapon that much more on average (E.StatDelta), which Insight's own part follows
    local n = (x - now) / math.max(0.01, m.spirit)
    local st = E.copy(S.st)
    for k, v in pairs(E.StatDelta(S.input, "spirit")) do st[k] = (st[k] or 0) + v * n end
    if st.wornProc and st.wornProc.insight and share > 0 then
      st.wornProc.insight.spirit = (st.wornProc.insight.spirit or 0) + n * share
      st.insightSpirit = (st.insightSpirit or 0) + n * share * m.spirit
    end
    local r = CR.RankEnchants({ E = E, D = a.D, S = { st = st, input = S.input, rotation = S.rotation },
                                ids = a.ids, only = a.row, yield = a.yield })
    for _, e in ipairs(r and r.rows[1] and r.rows[1].items or {}) do
      local s = byId[e.it.id]
      if not s then s = { it = e.it, ys = {} }; byId[e.it.id] = s; out.series[#out.series + 1] = s end
      s.ys[i] = e.over
    end
  end
  -- best at your spirit first
  local function at(s)
    for i = 1, #a.xs - 1 do
      local x1, x2 = a.xs[i], a.xs[i + 1]
      if now >= x1 and now <= x2 and s.ys[i] and s.ys[i + 1] then
        return s.ys[i] + (s.ys[i + 1] - s.ys[i]) * (now - x1) / (x2 - x1)
      end
    end
    return s.ys[1] or 0
  end
  table.sort(out.series, function(x, y) return at(x) > at(y) end)
  return out
end

-- Where along the curve each enchant is the best: { [enchant id] = { { from, to } ... } },
-- the spirit where one takes over from another found between the points (straight lines
-- between them, as the graph draws), to the nearest point of spirit.
function CR.BestRanges(curve)
  local xs, series = curve.xs, curve.series
  local out = {}
  if #xs < 2 or #series == 0 then return out end
  local function val(s, x)
    for i = 1, #xs - 1 do
      if x <= xs[i + 1] or i == #xs - 1 then
        local y1, y2 = s.ys[i] or 0, s.ys[i + 1] or 0
        return y1 + (y2 - y1) * (x - xs[i]) / (xs[i + 1] - xs[i])
      end
    end
  end
  local cur, from
  for x = xs[1], xs[#xs], 5 do
    -- the best here (a tie keeps the one that was)
    local best, bv = cur, cur and val(cur, x)
    for _, s in ipairs(series) do
      local v = val(s, x)
      if not bv or v > bv + 1e-9 then best, bv = s, v end
    end
    if best ~= cur then
      local at = x
      if cur then
        -- where the two cross, in the last 5 (the points are 50 apart, so both are straight there)
        local d0, d1 = val(best, x - 5) - val(cur, x - 5), val(best, x) - val(cur, x)
        if d1 > d0 then at = math.floor(x - 5 + 5 * math.max(0, math.min(1, -d0 / (d1 - d0))) + 0.5) end
        table.insert(out[cur.it.id], { from = from, to = at })
      end
      cur, from = best, at
      out[cur.it.id] = out[cur.it.id] or {}
    end
  end
  table.insert(out[cur.it.id], { from = from, to = xs[#xs] })
  return out
end

if ns then ns.ConsumableRank = CR end
return CR
