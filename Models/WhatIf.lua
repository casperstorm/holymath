--[[ Holy Math - Models/WhatIf.lua
     The Math tab's What if: a list of changes (a stat, a talent's rank, a consumable) tried on
     your fight without touching your real numbers, each with what it's worth. No game calls here
     (Options.lua reads the game and draws it; tests/run_tests.lua checks it). Both classes' models
     work with it: it only calls what every model has (E.StatDelta, E.Multipliers, E.Talents,
     E.Rotation, E.BuildPlaystyle).

     A change:
       { kind = "stat", stat = "int", n = 40 }          n in points; crit and haste in percent
       { kind = "talent", key = "divineAegis", rank = 3 }
       { kind = "item", id = 250341 }                   a consumable (Models/ConsumableData.lua), in place of
                                                        the one of its row you have on
       { kind = "item", row = "flask" }                 none of that row (takes yours off)
       { kind = "gear", name = "Virtuous Crown", diff = { healing = 12, ... }, heal = 0 }
                                                        an item put on in place of what you wear: what it
                                                        changes in your stats (Tooltips.lua ns.ItemSwap
                                                        works it out, with the game) and its own heals a second
       off = true                                       left out (ticked off in the list)

     WI.Run(E, S, changes, ctx, yield): your fight with those changes (S: the addon's state, Core.lua).
     WI.Work(E, S, lines, ctx, yield): the base, every line "on its own" and "in order" (each on top of
     the lines above it, so they add up to the total), and the total.
     ctx: { D = the consumable data, active = what you have on by row (ConsumableRank's CR.Active) }.

     The playstyle: the one Holy Math counts you with, with its spell ranks picked again (or kept, if
     those heal more, as E.Compare does). With "Best for you" the best playstyle for the changed
     character is searched too (a talent can change it), and the better of the two counts; the base
     the same way, so a change that changes nothing is worth 0.
]]--

local _, ns = ...
local WI = {}

WI.KEY = "whatif"           -- the playstyle a what-if runs under (sheet only, never listed)

-- The stats a line can change: model field, name in a line, step of the menu's amounts.
WI.STATS = {
  { key = "healing", name = "healing power", amounts = { 10, 25, 50, 100 } },
  { key = "int", name = "intellect", amounts = { 10, 20, 40, 80 } },
  { key = "spirit", name = "spirit", amounts = { 10, 20, 40, 80 } },
  { key = "mp5", name = "MP5", amounts = { 5, 10, 20, 40 } },
  { key = "crit", name = "crit", pct = true, amounts = { 1, 2, 3, 5 } },
  { key = "haste", name = "haste", pct = true, amounts = { 1, 2, 5, 10 } },
}
local STAT_BY_KEY = {}
for _, s in ipairs(WI.STATS) do STAT_BY_KEY[s.key] = s end
WI.STAT_BY_KEY = STAT_BY_KEY
WI.MAX_LINES = 12

local function copy(v)
  if type(v) ~= "table" then return v end
  local o = {}
  for k, x in pairs(v) do o[k] = copy(x) end
  return o
end
local function shallow(v) local o = {} for k, x in pairs(v or {}) do o[k] = x end return o end

local function trim(v, d)
  local s = string.format("%." .. (d or 1) .. "f", v or 0)
  if s:find("%.") then s = s:gsub("0+$", ""):gsub("%.$", "") end
  return s
end
WI.Trim = trim

---------------------------------------------------------------------------
-- Talents
---------------------------------------------------------------------------
-- A talent's ranks: the game data's curve, or 1 (a talent that teaches a spell).
function WI.TalentMax(E, key)
  local c = E.DATA and E.DATA.talents and E.DATA.talents[key]
  return type(c) == "table" and #c or 1
end

-- The talents a line can change, by name: { key, name, rank (yours), max }.
function WI.TalentList(E, S)
  local out = {}
  local ranks = S and S.input and S.input.talents or {}
  for key, name in pairs(E.TALENT_NAMES or {}) do
    out[#out + 1] = { key = key, name = name, rank = ranks[key] or 0, max = WI.TalentMax(E, key) }
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

-- The ranks after a talent line, with what the class's model works out from them (the spells
-- a talent teaches: Penance, Prayer of Mending, Holy Shock... as if you had trained its
-- highest rank for your level).
local function newRanks(E, input, set, key, rank)
  local r = shallow(input.talents)
  r[key] = rank
  -- known: the spellbook (in game); without one (tests) the level decides, and the talent alone
  local teaches = E.TALENT_TEACHES and E.TALENT_TEACHES[key]
  if teaches and set.known then
    set.known = shallow(set.known)
    if rank > 0 then
      if not set.known[teaches] then set.known[teaches] = E.MaxRank(teaches, input.level or 60, nil, set) end
    else
      set.known[teaches] = nil
    end
  end
  if E.AdjustTalents and set.known then
    local byName = {}
    for k, name in pairs(E.TALENT_NAMES or {}) do byName[name] = { rank = r[k] or 0 } end
    E.AdjustTalents(r, set.known, byName)
  end
  return r
end

-- What the game's own numbers have in them from your talents, moved to the new ranks: the
-- talents that raise intellect (Mental Strength, Divine Intellect: with its mana and crit),
-- turn spirit into healing (Spiritual Guidance), keep regen going while casting (Meditation,
-- Reverence) and add crit (Holy Specialization, Conviction).
local function moveTalentStats(E, st, input, input2)
  local m1, m2 = E.Multipliers(input), E.Multipliers(input2)
  if m1.int > 0 and math.abs(m2.int - m1.int) > 1e-9 then
    local d = (st.int or 0) / m1.int * (m2.int - m1.int)
    st.int = (st.int or 0) + d
    st.crit = (st.crit or 0) + d * (m2.critPctPerInt or 0) / 100
    st.manaPool = (st.manaPool or 0) + d * (m2.manaPerInt or 15)
  end
  local dh = (m2.healingPerSpirit or 0) - (m1.healingPerSpirit or 0)
  if math.abs(dh) > 1e-9 then
    st.healing = math.max(0, (st.healing or 0) + (st.spirit or 0) * dh)
    st.healingFromSpirit = (st.spirit or 0) * (m2.healingPerSpirit or 0)
  end
  local ds = (m2.spellDamagePerSpirit or 0) - (m1.spellDamagePerSpirit or 0)
  if math.abs(ds) > 1e-9 then st.spelldamage = (st.spelldamage or 0) + (st.spirit or 0) * ds end
  local typedShare = E.OverrideFor and E.OverrideFor(input.settings, "stat.castingShare")
  if not typedShare and E.CastingRegenShare then
    local d = E.CastingRegenShare(input2.talents) - E.CastingRegenShare(input.talents)
    if math.abs(d) > 1e-9 then st.combatRegen = math.max(0, (st.combatRegen or 0) + (st.oocRegen or 0) * d) end
  end
  if E.SHEET_CRIT_TALENTS then
    local t1 = E.Talents(input.talents, input.settings.rules, input.settings.overrides)
    local t2 = E.Talents(input2.talents, input2.settings.rules, input2.settings.overrides)
    for _, f in ipairs(E.SHEET_CRIT_TALENTS) do st.crit = (st.crit or 0) + (t2[f] or 0) - (t1[f] or 0) end
  end
  if E.CritTalent then
    local a, b = E.CritTalent(input.talents), E.CritTalent(input2.talents)
    if (a or 0) ~= (b or 0) then st.crit = (st.crit or 0) + ((b or 0) - (a or 0)) * 0.01 end
  end
end

---------------------------------------------------------------------------
-- Consumables
---------------------------------------------------------------------------
function WI.Item(ctx, id)
  for _, it in ipairs(ctx and ctx.D and ctx.D.items or {}) do if it.id == id then return it end end
end
local function itemRow(ctx, c)
  if c.row then return c.row end
  local it = WI.Item(ctx, c.id)
  return it and it.row
end

---------------------------------------------------------------------------
-- Applying a list
---------------------------------------------------------------------------
local function addDelta(E, st, input, stat, n)
  for k, v in pairs(E.StatDelta(input, stat) or {}) do st[k] = (st[k] or 0) + v * n end
end

-- Your stats and input with the changes in (copies: S is never changed). Returns st, input, t.
function WI.Apply(E, S, changes, ctx)
  local st = copy(S.st)
  local input = shallow(S.input)
  input.talents = shallow(S.input.talents)
  input.settings = shallow(S.input.settings)
  local active = shallow(ctx and ctx.active)
  local heal = 0
  for _, c in ipairs(changes or {}) do
    if not c.off then
      if c.kind == "gear" and type(c.diff) == "table" then
        for _, stat in ipairs(E.WEIGHT_STATS) do
          local n = c.diff[stat]
          if n and n ~= 0 then addDelta(E, st, input, stat, n) end
        end
        -- maximum mana (an enchant: Arcane Amalgamation's +150) straight onto the pool
        local mana = tonumber(c.diff.mana) or 0
        if mana ~= 0 then st.manaPool = (st.manaPool or 0) + mana * ((input.race and input.race.gnome) and 1.05 or 1) end
        heal = heal + (c.heal or 0)
      end
      if c.kind == "stat" and STAT_BY_KEY[c.stat] and type(c.n) == "number" then
        addDelta(E, st, input, c.stat, c.n)
      elseif c.kind == "talent" and E.TALENT_NAMES and E.TALENT_NAMES[c.key] then
        local rank = math.max(0, math.min(WI.TalentMax(E, c.key), math.floor(tonumber(c.rank) or 0)))
        local input2 = shallow(input)
        input2.settings = shallow(input.settings)
        input2.talents = newRanks(E, input, input2.settings, c.key, rank)
        moveTalentStats(E, st, input, input2)
        input = input2
      elseif c.kind == "item" then
        local row = itemRow(ctx, c)
        local it = c.id and WI.Item(ctx, c.id)
        if row and (it or not c.id) then
          local cur = active[row]
          local stats = it and it.stats or {}
          local curStats = cur and cur.stats or {}
          for _, stat in ipairs(E.WEIGHT_STATS) do
            local n = (stats[stat] or 0) - (curStats[stat] or 0)
            if n ~= 0 then addDelta(E, st, input, stat, n) end
          end
          local mana = (stats.mana or 0) - (curStats.mana or 0)
          if mana ~= 0 then st.manaPool = (st.manaPool or 0) + mana * ((input.race and input.race.gnome) and 1.05 or 1) end
          active[row] = it or nil
        end
      end
    end
  end
  st.healing = math.max(0, st.healing or 0)
  st.crit = math.max(0, st.crit or 0)
  local t = E.Talents(input.talents, input.settings.rules, input.settings.overrides)
  return st, input, t, active, heal
end

-- pcall for a function that yields (Lua 5.1 can't yield across pcall): it runs in a coroutine of
-- its own, gets coroutine.yield as its last argument, and each of its yields is passed on.
local function yieldingPcall(yield, fn, ...)
  local args, n = { ... }, select("#", ...)
  args[n + 1] = coroutine.yield
  local co = coroutine.create(function() return fn(unpack(args, 1, n + 1)) end)
  local res = { coroutine.resume(co) }
  while res[1] and coroutine.status(co) ~= "dead" do
    yield()
    res = { coroutine.resume(co) }
  end
  return unpack(res)
end

-- One run of a playstyle; nil when it can't be run (a spell it needs is gone).
local function runKey(E, rotKey, st, t, set, keepRanks)
  local ok, r = pcall(E.Rotation, rotKey, st, t, set)
  r = ok and r or nil
  if keepRanks and keepRanks.rankChoice and not set.rankChoice then
    local keep = shallow(set)
    keep.rankChoice = keepRanks.rankChoice
    local ok2, r2 = pcall(E.Rotation, rotKey, st, t, keep)
    if ok2 and r2 and (not r or r2.ehps > r.ehps) then r = r2 end
  end
  return r
end

-- Your fight with the changes: { ehps, hps, r (the fight's result), name (playstyle), def (a
-- searched one, or nil), rotKey, st, input, t }.
function WI.Run(E, S, changes, ctx, yield)
  yield = yield or function() end
  local st, input, t, active, heal = WI.Apply(E, S, changes, ctx)
  local set = input.settings
  local rotKey = S.rotation
  local base = S.weights and S.weights.base
  local r = rotKey and E.ROTATIONS[rotKey] and runKey(E, rotKey, st, t, set, base)
  local out = { r = r, rotKey = rotKey, name = r and E.ROTATIONS[rotKey] and E.ROTATIONS[rotKey].name,
                st = st, input = input, t = t, active = active }
  if (rotKey == E.BEST or not r) and E.BuildPlaystyle then
    local use = {}
    for _, k in ipairs(E.BUILD_SPELLS or {}) do use[k] = true end
    local ok, b = yieldingPcall(yield, E.BuildPlaystyle, use, st, input)
    if ok and b and b.result and (not r or b.result.ehps > r.ehps + 1e-6) then
      out.r, out.def, out.name, out.rotKey = b.result, b.def, b.def.name, nil
    end
  end
  if not out.r then return nil end
  -- an item's own heals (a trinket's use) on top, as the item tooltips count them
  out.heal = heal
  out.ehps, out.hps = out.r.ehps + heal, out.r.hps + heal
  return out
end

-- The list worked out. lines: the changes as listed (off ones too). Returns
-- { base, total, lines = { [i] = { alone = run, inOrder = run, d, dOrder } } } (an off line: {}).
function WI.Work(E, S, lines, ctx, yield)
  yield = yield or function() end
  local base = WI.Run(E, S, {}, ctx, yield)
  if not base then return nil, "no model for your playstyle" end
  local out = { base = base, lines = {} }
  local prev, upto = base, {}
  for i, c in ipairs(lines) do
    local row = {}
    out.lines[i] = row
    if not c.off then
      upto[#upto + 1] = c
      local inOrder = WI.Run(E, S, upto, ctx, yield)
      yield()
      local alone = inOrder
      if #upto > 1 then alone = WI.Run(E, S, { c }, ctx, yield); yield() end
      row.inOrder, row.alone = inOrder, alone
      row.dOrder = inOrder and prev and (inOrder.ehps - prev.ehps) or nil
      row.d = alone and (alone.ehps - base.ehps) or nil
      if inOrder then prev = inOrder end
    end
  end
  out.total = prev
  out.count = #upto
  return out
end

---------------------------------------------------------------------------
-- Words
---------------------------------------------------------------------------
local function signed(v, d)
  local s = trim(math.abs(v), d)
  if s == "0" then return "0" end
  return (v < 0 and "-" or "+") .. s
end
WI.Signed = signed

-- "+40 intellect", "Divine Aegis 0 to 3", "Greater Mageblood Elixir", "No flask".
function WI.Label(E, c, ctx, S)
  if c.kind == "stat" then
    local s = STAT_BY_KEY[c.stat]
    if not s then return "?" end
    return signed(c.n or 0, 2) .. (s.pct and "% " or " ") .. s.name
  elseif c.kind == "talent" then
    local name = E.TALENT_NAMES and E.TALENT_NAMES[c.key] or c.key
    local now = S and S.input and S.input.talents and S.input.talents[c.key] or 0
    return string.format("%s %d to %d", name, now, c.rank or 0)
  elseif c.kind == "gear" then
    return c.name or "?"
  elseif c.kind == "item" then
    local it = c.id and WI.Item(ctx, c.id)
    if it then return it.name end
    return "No " .. (WI.ROW_NAMES[c.row] or c.row or "?"):lower()
  end
  return "?"
end

WI.ROW_NAMES = { flask = "Flask", elixirHeal = "Healing elixir", elixirMp5 = "Mana elixir", elixirCrit = "Crit elixir", elixirHealth = "Health elixir",
                 food = "Food", rum = "Beverage", zanza = "Zanza", oil = "Weapon oil" }

-- What a consumable gives: "+20 MP5", "+2000 mana".
local ITEM_STATS = { { "healing", " healing" }, { "int", " intellect" }, { "spirit", " spirit" }, { "mp5", " MP5" },
                     { "crit", "% crit" }, { "mana", " mana" } }
function WI.ItemText(it)
  local parts = {}
  for _, f in ipairs(ITEM_STATS) do
    local v = it and it.stats and it.stats[f[1]]
    if v and v ~= 0 then parts[#parts + 1] = signed(v, 1) .. f[2] end
  end
  return table.concat(parts, ", ")
end

-- The line's own words, for the sheet's Formula column.
function WI.What(E, c, ctx, S)
  if c.kind == "stat" then
    local s = STAT_BY_KEY[c.stat]
    if not s then return "" end
    if c.stat == "int" or c.stat == "spirit" then
      local d = E.StatDelta(S.input, c.stat)
      local got = (c.stat == "int" and d.int or d.spirit) * (c.n or 0)
      if math.abs(got - (c.n or 0)) > 0.05 then
        return "on gear; " .. signed(got, 0) .. " " .. s.name .. " with your buffs and talents"
      end
    end
    return s.pct and "on top of yours" or "on gear"
  elseif c.kind == "talent" then
    local max = WI.TalentMax(E, c.key)
    return string.format("talent, rank %d of %d", c.rank or 0, max)
  elseif c.kind == "gear" then
    return c.overName and ("in place of your " .. c.overName) or "in an empty slot"
  elseif c.kind == "item" then
    local it = c.id and WI.Item(ctx, c.id)
    local row = itemRow(ctx, c)
    local cur = ctx and ctx.active and row and ctx.active[row]
    local what = it and WI.ItemText(it) or "none"
    if cur and (not it or cur.id ~= it.id) then return what .. ", in place of your " .. cur.name end
    if cur and it and cur.id == it.id then return what .. " (you have it on)" end
    return what
  end
  return ""
end

---------------------------------------------------------------------------
-- The fight in numbers, for hovers and the sheet
---------------------------------------------------------------------------
-- Seconds of the fight spent waiting for mana.
function WI.Waiting(run) return run and run.r and run.r.pauseTime or 0 end

---------------------------------------------------------------------------
-- The sheet: the what-if's value beside each of yours
---------------------------------------------------------------------------
-- A row's key: its section's anchor (or title) and its label, so the two sheets' rows meet
-- even where one has rows the other doesn't.
-- (A label twice in a section, as Divine Favor's mana and its heal in the fight: the second is "#2".)
function WI.RowKeys(rows)
  local keys, section, seen = {}, "", {}
  for i, r in ipairs(rows or {}) do
    if r.head then section = r.anchor or r.head
    elseif not r.note and not r.tbl and r[1] then
      local k = section .. "|" .. (r[1]:gsub("^%s+", ""))
      seen[k] = (seen[k] or 0) + 1
      keys[i] = seen[k] > 1 and (k .. "#" .. seen[k]) or k
    end
  end
  return keys
end

-- "1,234.5" "18.8%" "x1.5" "2.5 s" "+15%" -> 1234.5 (and what the text puts around the number).
function WI.Number(text)
  if type(text) ~= "string" then return nil end
  local t = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  local pre, num, post = t:match("^%s*([x%+%-]?)([%d,]*%.?%d+)%s*(.-)%s*$")
  if not num then return nil end
  local v = tonumber((num:gsub(",", "")))
  if not v then return nil end
  if pre == "-" then v = -v end
  if post ~= "" and post ~= "%" and post ~= "s" and post ~= "per 5 s" then return nil end
  local dec = num:match("%.(%d+)$")
  return v, post, dec and #dec or 0, pre
end

-- The change from a to b, in a's own format: "+12", "-0.81%", "-5.8 s"; nil when they don't
-- read as numbers in the same unit, "" when equal.
function WI.Change(a, b)
  local va, ua, da = WI.Number(a)
  local vb, ub, db = WI.Number(b)
  if not (va and vb) or ua ~= ub then return nil end
  local dec = math.max(da or 0, db or 0)
  local d = vb - va
  if math.abs(d) < 0.5 * 10 ^ -dec then return "" end
  local s = string.format("%." .. dec .. "f", math.abs(d))
  if (a:find(",") or b:find(",")) and dec == 0 then
    s = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
  end
  return (d < 0 and "-" or "+") .. s .. (ua == "" and "" or (ua == "%" and "%" or (" " .. ua)))
end

-- For each row of yours (by index): { value = the what-if's, change = the difference }.
function WI.SheetValues(rows, rows2)
  local k1, k2 = WI.RowKeys(rows), WI.RowKeys(rows2)
  local byKey = {}
  for i, k in pairs(k2) do byKey[k] = rows2[i] end
  local out = {}
  for i, k in pairs(k1) do
    local r2 = byKey[k]
    if r2 then out[i] = { value = r2[3], change = WI.Change(rows[i][3], r2[3]) } end
  end
  return out
end

-- The state of a what-if run, as Core.lua builds yours (S), for the sheet: its stats, input
-- and talents, its fight with stat weights (as E.Weights works them out: same ranks as the
-- fight, 10 points or 1%) and its spells. A searched playstyle runs as WI.KEY while it works.
function WI.State(E, S, run, yield)
  yield = yield or function() end
  local key, rot = run.rotKey, nil
  if not key then
    key = WI.KEY
    rot = (E.PlaystyleRotation or E.RotationFromPlaystyle)(run.def)
    rot.sheetOnly = true
  end
  local function rotate(st, t, set)
    local old = E.ROTATIONS[key]
    if rot then E.ROTATIONS[key] = rot end
    local ok, r = pcall(E.Rotation, key, st, t, set)
    if rot then E.ROTATIONS[key] = old end
    return ok and r or nil
  end
  local set, base = run.input.settings, run.r
  local fixed = set
  if base.rankChoice then fixed = shallow(set); fixed.rankChoice = base.rankChoice end
  local w = { base = base }
  for _, stat in ipairs(E.WEIGHT_STATS) do
    local s = (stat == "crit" or stat == "haste") and 1 or 10
    local st2 = shallow(run.st)
    for k, v in pairs(E.StatDelta(run.input, stat) or {}) do st2[k] = (st2[k] or 0) + v * s end
    local up = rotate(st2, run.t, fixed)
    if up then
      w[stat] = (up.ehps - base.ehps) / s
      w[stat .. "Raw"] = (up.hps - base.hps) / s
      w[stat .. "Up"], w[stat .. "Step"] = up.ehps, s
    else
      w[stat], w[stat .. "Raw"] = 0, 0
    end
    yield()
  end
  local ok, spells = pcall(E.SpellTable, run.st, run.t, set)
  return { st = run.st, input = run.input, t = run.t, info = S.info, rotation = key, weights = w,
           spells = ok and spells or nil, whatif = true }
end

if ns then ns.WhatIf = WI end
return WI
