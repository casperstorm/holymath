--[[ Holy Math - Models/Engine.lua
     What every class's fight model shares, in plain Lua with no game calls: your own values
     typed over on the Math tab, pauses under the 5-second rule, potions and runes, stat
     values, item and consumable comparisons, the plan list, and a small LP solver.

     A class model (Models/Priest.lua, Models/Paladin.lua) calls Engine.Install(E) first;
     the functions below go on E and call back into the class's own E.Rotation, E.Talents,
     E.StatDelta, E.RULES and E.TALENT_RANGE, so they always work on that class's numbers.
]]--

local _, ns = ...
ns = ns or {}
local Engine = {}

function Engine.Install(E)
  local max, min, ceil = math.max, math.min, math.ceil

  -- Forever's downranking: a rank loses 5% of its coefficient for every level the
  -- player is past (its max level + 12), and never drops under 10% of it. For the
  -- usual rank (max level = learned + 5) that is "17 levels after it is learned".
  -- Prayer of Healing rank 1 (max 39) and Penance rank 1 (max 39) keep their full
  -- coefficient at level 49 in the client, which only this form explains.
  -- A rank with no max level in the data counts as learned + 5.
  -- The sheet's rule (rules.downrank = "learned"): 16 levels after it is learned.
  function E.Downrank(coeff, rk, playerLevel, rules)
    rules = rules or E.RULES
    local below
    if rules.downrank == "maxLevel" then
      local top = (rk.ml and rk.ml > 0) and rk.ml or (rk.lvl + 5)
      below = max(0, playerLevel - 12 - top)
    else
      below = max(0, (playerLevel - rules.downrankFreeLevels) - rk.lvl)
    end
    return max(coeff * 0.1, coeff - below * 0.05 * coeff)
  end

  local function copy(v) if type(v) ~= "table" then return v end local o = {} for k, x in pairs(v) do o[k] = copy(x) end return o end
  E.copy = copy

  -- Seconds one extra cast takes when you pause to regenerate its mana: wait out the
  -- 5-second rule, regenerate the cost at your out-of-combat spirit regen, cast it.
  -- The sheet's formula divides the cost by regen per 5 seconds as if it were per
  -- second, which made pauses look about 5 times more useful (rules.fiveSecond = "sheet").
  local function pauseCycle(cost, castTime, st, rules)
    local net = st.oocRegen - st.combatRegen          -- mana per 5 s gained by not casting
    if net <= 0 then return math.huge end
    if (rules or E.RULES).fiveSecond == "sheet" then return 5 + cost / net + 2 + st.haste end
    return 5 + cost / (net / 5) + castTime
  end
  E.PauseCycle = pauseCycle

  -- The range a typed value must be in (a bad saved value must never break a rebuild,
  -- and none in range may make a cost, cast time or heal go below zero).
  local STAT_RANGE = { healing = { 0, 1e5 }, crit = { 0, 1 }, critMulti = { 1, 5 },
                       haste = { 0, 2 }, manaPool = { 1, 1e6 }, mp5 = { 0, 1e4 }, oocRegen = { 0, 1e5 },
                       castingShare = { 0, 1 }, critPerInt = { 0.001, 1 } }
  function E.OverrideRange(id)
    if type(id) ~= "string" then return nil end
    local kind, field = id:match("^(%a+)%.(.+)$")
    local r
    if kind == "stat" then r = STAT_RANGE[field]
    elseif kind == "talent" then r = field:match("^%a+$") and ((E.TALENT_RANGE or {})[field] or { 0, 1 })
    end
    if r then return r[1], r[2] end
  end
  function E.OverrideOK(id, v)
    if type(v) ~= "number" or v ~= v then return false end
    local lo, hi = E.OverrideRange(id)
    return lo ~= nil and v >= lo and v <= hi
  end

  local function override(set, id)
    local o = set and set.overrides
    local v = o and o[id]
    if v ~= nil and E.OverrideOK(id, v) then return v end
  end
  E.OverrideFor = override

  -- Final stats with your values in them. Regen while casting follows regen from
  -- spirit (as a share of it), unless that share is typed over too. st.orig keeps
  -- what each replaced value was.
  -- A line for beside your stats when they hold what your items and weapon enchant give on
  -- average over the fight (Core.lua's st.wornAdded), which the game's numbers leave out.
  function E.WornNote(S)
    local add = S and S.st and S.st.wornAdded
    if not add then return nil end
    local parts = {}
    for _, f in ipairs({ { "healing", "healing" }, { "int", "intellect" }, { "spirit", "spirit" }, { "mp5", "MP5" } }) do
      local d = add[f[1]] or 0
      if math.abs(d) >= 0.5 then parts[#parts + 1] = string.format("%+.0f %s", d, f[2]) end
    end
    if math.abs((add.crit or 0) * 100) >= 0.05 then parts[#parts + 1] = string.format("%+.1f%% crit", add.crit * 100) end
    if #parts == 0 then return nil end
    return "These include what your items and weapon enchant give on average over a raid fight (" ..
      table.concat(parts, ", ") .. "), which the game's own numbers leave out. /hm check lists them."
  end

  function E.ApplyStatOverrides(st, o)
    if not (o and next(o)) then return st end
    local out, orig = copy(st), {}
    local share = (st.oocRegen or 0) > 0 and (st.combatRegen or 0) / st.oocRegen or 0
    for id, v in pairs(o) do
      local f = type(id) == "string" and id:match("^stat%.(.+)$")
      if f and f ~= "critPerInt" and f ~= "castingShare" and E.OverrideOK(id, v) then orig[f] = st[f]; out[f] = v end
    end
    local s = o["stat.castingShare"]
    if s ~= nil and E.OverrideOK("stat.castingShare", s) then orig.castingShare = share; share = s end
    if orig.oocRegen ~= nil or orig.castingShare ~= nil then
      if orig.combatRegen == nil then orig.combatRegen = st.combatRegen end
      out.combatRegen = out.oocRegen * share
    end
    out.orig = next(orig) and orig or nil
    return out
  end

  ---------------------------------------------------------------------------
  -- Potions and runes for the fight.
  -- From Wowhead's Forever item data (21-22 Nov 2026); the Mender's Potions'
  -- 2 min cooldown is from the client's own tooltip (Wowhead leaves it out).
  -- group: the items in one group share a cooldown, so together they fit only so
  -- many times in a fight. Potions all share the potion cooldown (Mender's
  -- Potions too, checked in game); runes have their own.
  --   mana = average mana restored; manaPct = share of your max mana;
  --   healing = extra healing power for dur seconds; sleep = seconds you can't cast.
  ---------------------------------------------------------------------------
  E.POTION_GROUPS = {
    potion = { name = "Potion cooldown", cd = 120, order = 1 },
    rune = { name = "Rune cooldown", cd = 120, order = 2 },
  }
  E.POTION_ALL = 99      -- a count this high means "as many as fit"
  E.POTIONS = {
    { key = "majorMana", id = 13444, name = "Major Mana Potion", lvl = 49, group = "potion", mana = (1350 + 2250) / 2, text = "1350 to 2250 mana" },
    { key = "superiorMana", id = 13443, name = "Superior Mana Potion", lvl = 41, group = "potion", mana = (900 + 1500) / 2, text = "900 to 1500 mana" },
    { key = "greaterMana", id = 6149, name = "Greater Mana Potion", lvl = 31, group = "potion", mana = (700 + 900) / 2, text = "700 to 900 mana" },
    { key = "mana", id = 3827, name = "Mana Potion", lvl = 22, group = "potion", mana = (455 + 585) / 2, text = "455 to 585 mana" },
    { key = "restoredMana", id = 282013, name = "Restored Mana Potion", lvl = 1, group = "potion", manaPct = 0.20, text = "20% of your mana" },
    { key = "majorRejuv", id = 18253, name = "Major Rejuvenation Potion", lvl = 50, group = "potion", mana = (1440 + 1760) / 2, text = "1440 to 1760 mana and health" },
    { key = "tessasTonic", id = 274935, name = "Tessa's Tonic", lvl = 35, group = "potion", mana = (720 + 880) / 2, text = "720 to 880 mana and health" },
    { key = "wildvine", id = 9144, name = "Wildvine Potion", lvl = 35, group = "potion", mana = (1 + 1500) / 2, text = "1 to 1500 mana and health" },
    { key = "greaterDreamless", id = 20002, name = "Greater Dreamless Sleep Potion", lvl = 55, group = "potion", mana = 2100, sleep = 12,
      text = "2100 mana and health, asleep for 12 s" },
    { key = "dreamless", id = 12190, name = "Dreamless Sleep Potion", lvl = 35, group = "potion", mana = 1200, sleep = 12,
      text = "1200 mana and health, asleep for 12 s" },
    { key = "majorMenders", id = 250949, name = "Major Mender's Potion", lvl = 55, group = "potion", healing = 88, dur = 30, text = "+88 healing for 30 s" },
    { key = "superiorMenders", id = 250948, name = "Superior Mender's Potion", lvl = 45, group = "potion", healing = 62, dur = 30, text = "+62 healing for 30 s" },
    { key = "greaterMenders", id = 250947, name = "Greater Mender's Potion", lvl = 35, group = "potion", healing = 44, dur = 30, text = "+44 healing for 30 s" },
    { key = "menders", id = 250946, name = "Mender's Potion", lvl = 25, group = "potion", healing = 31, dur = 30, text = "+31 healing for 30 s" },
    { key = "lesserMenders", id = 250945, name = "Lesser Mender's Potion", lvl = 15, group = "potion", healing = 20, dur = 30, text = "+20 healing for 30 s" },
    { key = "minorMenders", id = 250944, name = "Minor Mender's Potion", lvl = 5, group = "potion", healing = 13, dur = 30, text = "+13 healing for 30 s" },
    { key = "demonicRune", id = 12662, name = "Demonic Rune", lvl = 1, group = "rune", mana = (900 + 1500) / 2, text = "900 to 1500 mana for 600 to 1000 health" },
    { key = "darkRune", id = 20520, name = "Dark Rune", lvl = 1, group = "rune", mana = (900 + 1500) / 2, text = "900 to 1500 mana for 600 to 1000 health" },
  }
  E.POTION_BY_KEY = {}
  for _, p in ipairs(E.POTIONS) do E.POTION_BY_KEY[p.key] = p end

  -- The share of the fight you have something to heal (setting "Time with something to heal"):
  -- a raid boss isn't damage every global cooldown. The playstyles cast in that share of
  -- the fight's time; without the setting (the sheet, the tests), all of it.
  function E.ActiveShare(set)
    local a = set and set.activeShare
    if type(a) ~= "number" then return 1 end
    return max(0.05, min(1, a))
  end

  -- Mana ticks from other players' buffs. The game's regen numbers leave them out (the combat
  -- log shows them as their own energize ticks), so they're settings. Measured in the
  -- maintainer's raid (17 Dec 2026): Greater Blessing of Wisdom 36 every 5 s (its
  -- game data), Mana Spring Totem 10 every 2 s; Mana Tide takes the
  -- water totem's place for its 12 s. Without the settings (the sheet: its buffs are in your MP5), none.
  -- Mana Spring's ticks reach you about 70% of the time (you stand out of its range, the shaman
  -- moves or drops another water totem): 73% in that raid, 70% in the 187 top priests' fights on
  -- Warcraft Logs (Dec 2026); Blessing of Wisdom's all of it.
  E.BLESSING_TICK, E.SPRING_TICK, E.SPRING_UPTIME = 36, 10, 0.7
  function E.RaidManaParts(set, tides)
    local fl = set.fightLength
    local bow = set.blessingOfWisdom and fl / 5 or 0
    local spring = set.manaSpring and max(0, fl - 12 * (tides or 0)) / 2 * E.SPRING_UPTIME or 0
    return {
      { key = "blessing", mana = bow * E.BLESSING_TICK, ticks = bow, per = E.BLESSING_TICK },
      { key = "manaSpring", mana = spring * E.SPRING_TICK, ticks = spring, per = E.SPRING_TICK },
    }
  end

  -- How many times one cooldown fits in the fight: the first at 15 s, then one per
  -- cooldown (the sheet's count for mana potions).
  function E.PotionFits(fl, group)
    local g = E.POTION_GROUPS[group]
    return max(1, ceil((fl - 15) / (g and g.cd or 120)))
  end

  -- Settings saved before the potion list: "mana potion on cooldown" (and the
  -- sheet's cheaper potion) become the list. Changes s; true if it did.
  -- Saved settings from older versions, brought up to date (true if anything changed):
  -- the potion list (below), and Power Word: Shield's waste, 5% by default until 1.7, now
  -- 0 (a shield is cast where damage comes; set your own if yours run out unused).
  function E.MigrateSettings(s)
    if type(s) ~= "table" then return false end
    local changed = E.MigratePotions(s)
    if not s.shieldWasteV2 then
      if type(s.overheal) == "table" and s.overheal.PWS == 0.05 then s.overheal.PWS = 0; changed = true end
      s.shieldWasteV2 = true
    end
    -- 16 Dec 2026: Prayer of Mending heals about 3 people a cast in logs (top raid priests 3.1),
    -- not 4, and shields go unused about 11-15% of the time. Saved old defaults move to the new ones.
    if not s.defaultsV3 then
      if s.pomHits == 4 then s.pomHits = 3; changed = true end
      if type(s.overheal) == "table" and s.overheal.PWS == 0 then s.overheal.PWS = 0.15; changed = true end
      s.defaultsV3 = true
    end
    -- 19 Dec 2026: overheal from raid logs (E.RAID_OVERHEAL, priests). Saved overheal that is still
    -- the old starting values moves to it; overheal you set yourself stays.
    if not s.raidOverhealV4 then
      if E.RAID_OVERHEAL and type(s.overheal) == "table" then
        local same = true
        for k, v in pairs(E.DEFAULTS.settings.overheal) do if s.overheal[k] ~= v then same = false end end
        if same then s.overheal = copy(E.RAID_OVERHEAL); changed = true end
      end
      s.raidOverhealV4 = true
    end
    -- 24 Dec 2026: no Raid size setting any more. A spell's overheal that is still what the saved size
    -- filled in goes to the one default; overheal you set yourself stays.
    if s.raidSize ~= nil then
      local old = E.OLD_RAID_OVERHEAL and E.OLD_RAID_OVERHEAL[s.raidSize]
      if old and type(s.overheal) == "table" then
        for k, v in pairs(old) do if s.overheal[k] == v then s.overheal[k] = E.RAID_OVERHEAL[k] end end
      end
      s.raidSize, changed = nil, true
    end
    return E.MigrateToLogs(s) or changed
  end

  -- 25 Dec 2026: every assumed setting measured on raid logs (the class's E.RAID_DEFAULTS and
  -- E.RAID_OVERHEAL). A saved one that is still what it started at moves to the measured number, once;
  -- what you set yourself stays. People reached by group heals is a number per spell now.
  function E.MigrateToLogs(s)
    if s.raidLogsV5 then return false end
    local changed, was = false, E.OLD_DEFAULTS
    for k, v in pairs(E.RAID_DEFAULTS) do
      if s[k] ~= nil and s[k] == was[k] then s[k] = v; changed = true end
    end
    if type(s.overheal) == "table" then
      for k, v in pairs(was.overheal) do
        if s.overheal[k] == v then s.overheal[k] = E.RAID_OVERHEAL[k]; changed = true end
      end
    end
    if s.groupHits ~= nil then
      if s.groupHits ~= 5 then s.pohHits, s.novaHits = s.groupHits, s.groupHits end
      s.groupHits, changed = nil, true
    end
    s.raidLogsV5 = true
    return changed
  end

  function E.MigratePotions(s)
    if type(s) ~= "table" or s.potions ~= nil then return false end
    local list = {}
    if s.majorManaPotions ~= false then list[#list + 1] = { key = "majorMana", n = E.POTION_ALL } end
    if s.cheapManaPotions then list[#list + 1] = { key = "superiorMana", n = E.POTION_ALL } end
    s.potions, s.majorManaPotions, s.cheapManaPotions = list, nil, nil
    return true
  end

  -- The fight's potions: each listed item's uses (its group's cooldown shared in
  -- list order: an item takes what is left, up to its count), and what they add.
  -- Without a list (the sheet tests): the sheet's mana potion switches.
  -- st.potionBonus: a share more mana from each potion (not a rune), from an
  -- Alchemist's Stone you wear (Core.lua). plan.potionMana: the potions' mana without
  -- it, which GS.Effects values a stone by (ctx.potionMana).
  function E.PotionPlan(st, set)
    local fl = set.fightLength
    local plan = { items = {}, groups = {}, mana = 0, healing = 0, sleep = 0, count = 0, potionMana = 0 }
    if set.potions == nil then
      local n = E.PotionFits(fl, "potion")
      local each = (set.majorManaPotions and 1800 or 0) + (set.cheapManaPotions and 1200 or 0)
      plan.mana, plan.count, plan.sheet = n * each, each > 0 and n or 0, { n = n, per = each }
      plan.potionMana = plan.mana
      return plan
    end
    local bonus = st.potionBonus or 0
    for index, entry in ipairs(set.potions) do
      local def = E.POTION_BY_KEY[entry.key]
      if def then
        local g = plan.groups[def.group]
        if not g then
          g = { key = def.group, fits = E.PotionFits(fl, def.group), used = 0, scale = 1 }
          -- expected uses (settings.smoothCounts, see Priest.lua E.ManaParts): the whole uses are
          -- planned and shown, and each counts as the expected uses per whole one (at 180 s 1.9 of 2)
          if set.smoothCounts then
            local cd = (E.POTION_GROUPS[def.group] and E.POTION_GROUPS[def.group].cd) or 120
            g.scale = max(0.5, (fl - 15) / cd + 0.5) / g.fits
          end
          plan.groups[def.group] = g
        end
        local canUse = (def.lvl or 1) <= (st.level or 60)
        local n = canUse and max(0, min(entry.n or 0, g.fits - g.used)) or 0
        g.used = g.used + n
        local each = def.manaPct and def.manaPct * st.manaPool or def.mana or 0
        local bonusEach = def.group == "potion" and each * bonus or 0
        local used = n * g.scale
        if def.group == "potion" then plan.potionMana = plan.potionMana + used * each end
        local item = { key = def.key, def = def, n = n, want = entry.n or 0, tooLow = not canUse, manaEach = each + bonusEach,
                       bonusEach = bonusEach, index = index, mana = used * (each + bonusEach), sleep = used * (def.sleep or 0),
                       expected = g.scale ~= 1 and used or nil }
        if def.healing then
          item.uptime = min(1, used * def.dur / fl)
          item.healing = def.healing * item.uptime          -- healing power on average over the fight
        end
        plan.items[#plan.items + 1] = item
        plan.mana = plan.mana + item.mana
        plan.healing = plan.healing + (item.healing or 0)
        plan.sleep = plan.sleep + item.sleep
        plan.count = plan.count + n
      end
    end
    return plan
  end

  -- A copy of the settings with another potion list (and the spell ranks the
  -- playstyle chose with your list, so each trial doesn't search ranks again).
  local function withPotions(set, list, rankChoice)
    local s2 = {}
    for k, v in pairs(set) do s2[k] = v end
    s2.potions, s2.rankChoice = list, rankChoice or set.rankChoice
    return s2
  end

  -- The playstyle's HPS (after overheal) with a potion list; nil without a model.
  local function potionHPS(rotKey, st, t, set, list, rankChoice)
    local r = E.Rotation(rotKey, st, t, withPotions(set, list, rankChoice))
    return r and r.ehps
  end
  local function ranksNow(rotKey, st, t, set)
    local r = E.Rotation(rotKey, st, t, set)
    return r and r.rankChoice
  end

  -- A potion or rune's worth (the Consumables tab): your fight with it used as often as its
  -- cooldown lets you, against your fight with nothing on that cooldown (the rest of your
  -- potion list as it is). HPS after overheal, and as a share of the second.
  function E.PotionGain(rotKey, st, input, key)
    local def = E.POTION_BY_KEY[key]
    if not def then return nil end
    local t = E.Talents(input.talents, input.settings.rules, input.settings.overrides)
    local set = input.settings
    local rest = {}
    for _, e in ipairs(set.potions or {}) do
      local d = E.POTION_BY_KEY[e.key]
      if d and d.group ~= def.group then rest[#rest + 1] = e end
    end
    local with = { { key = key, n = E.POTION_ALL } }
    for _, e in ipairs(rest) do with[#with + 1] = e end
    local ranks = ranksNow(rotKey, st, t, withPotions(set, rest))
    local a, b = potionHPS(rotKey, st, t, set, with, ranks), potionHPS(rotKey, st, t, set, rest, ranks)
    if not (a and b) then return nil end
    return a - b, (a - b) / math.max(1, b)
  end

  -- The counts for your list that heal the most: every way of sharing each
  -- cooldown among the items on it (none to as many as fit), tried together.
  -- Returns a list like set.potions (same order) and its HPS, or nil.
  function E.BestPotions(rotKey, st, t, set)
    local list = set.potions or {}
    if #list == 0 then return nil end
    local fl = set.fightLength
    local byGroup, groups = {}, {}
    for i, entry in ipairs(list) do
      local def = E.POTION_BY_KEY[entry.key]
      if def and (def.lvl or 1) <= (st.level or 60) then
        if not byGroup[def.group] then byGroup[def.group] = {}; groups[#groups + 1] = def.group end
        table.insert(byGroup[def.group], i)
      end
    end
    -- every split of up to `fits` uses among n items
    local function splits(n, fits)
      local out = {}
      local function rec(i, left, cur)
        if i > n then out[#out + 1] = { unpack(cur) }; return end
        for k = 0, left do cur[i] = k; rec(i + 1, left - k, cur) end
        cur[i] = nil
      end
      rec(1, fits, {})
      return out
    end
    local options = {}
    for gi, g in ipairs(groups) do options[gi] = splits(#byGroup[g], E.PotionFits(fl, g)) end
    local rc = ranksNow(rotKey, st, t, set)
    -- Every split with the spell ranks held as they are now (quick), then the best
    -- few again with the ranks chosen for them: a potion can change which ranks are
    -- best (a Mender's Potion in a short fight makes higher ranks worth it).
    local trials, counts = {}, {}
    local function rec(gi)
      if #trials > 300 then return end
      if gi > #groups then
        local trial = {}
        for i, entry in ipairs(list) do trial[i] = { key = entry.key, n = counts[i] or 0 } end
        trials[#trials + 1] = { list = trial, quick = potionHPS(rotKey, st, t, set, trial, rc) or -math.huge }
        return
      end
      for _, split in ipairs(options[gi]) do
        for j, idx in ipairs(byGroup[groups[gi]]) do counts[idx] = split[j] end
        rec(gi + 1)
      end
    end
    rec(1)
    table.sort(trials, function(a, b) return a.quick > b.quick end)
    local best, bestHPS
    for i = 1, math.min(3, #trials) do
      local h = potionHPS(rotKey, st, t, set, trials[i].list)
      if h and (not bestHPS or h > bestHPS + 1e-9) then best, bestHPS = trials[i].list, h end
    end
    return best, bestHPS
  end

  -- What one item is worth to you: the HPS with it used as often as its cooldown
  -- allows (instead of the others on that cooldown), against none of them. Each
  -- with the spell ranks chosen for it.
  function E.PotionValue(rotKey, st, t, set, key)
    local def = E.POTION_BY_KEY[key]
    if not def then return nil end
    local others = {}
    for _, entry in ipairs(set.potions or {}) do
      local d = E.POTION_BY_KEY[entry.key]
      if d and d.group ~= def.group then others[#others + 1] = entry end
    end
    local with = { { key = key, n = E.POTION_ALL } }
    for _, e in ipairs(others) do with[#with + 1] = e end
    local a, b = potionHPS(rotKey, st, t, set, with), potionHPS(rotKey, st, t, set, others)
    return a and b and (a - b) or nil
  end

  -- Haste's extra casts (settings.hasteWorth, 19 Dec 2026): the model counts the time there's something
  -- to heal, and haste fits more casts into it, each worth an average cast. Damage to heal isn't time,
  -- though: across 187 top priests' fights on Warcraft Logs (Dec 2026), casting 10% more of the same boss
  -- healed about 6% more (0.58 +/- 0.04; across players, so a hint, not proof). So with hasteWorth the
  -- busy time shrinks as you get faster, leaving haste that share of its extra casts. nil (the sheet,
  -- the tests): all of them. dh: the haste added (0.01 = 1%).
  E.HASTE_CAST_WORTH = 0.6
  local function withHaste(set, st, dh)
    local k = set.hasteWorth
    if type(k) ~= "number" or not dh or dh == 0 then return set end
    local h0 = st.haste or 0
    local s = {}
    for key, v in pairs(set) do s[key] = v end
    local f = ((1 + h0) / (1 + h0 + dh)) ^ (1 - k)
    -- settings.adaptive: only the time to cast in shrinks; cooldowns and Power Infusion keep theirs
    -- (priests, E.BUSY_SCALE: the same without the plan; a smaller share also cut Penance's and the
    -- shields' cooldown casts, so haste went below zero in long fights: Fable's audit, 20 Dec 2026)
    if (set.adaptive and E.ADAPTIVE) or E.BUSY_SCALE then s.busyScale = (set.busyScale or 1) * f else s.activeShare = E.ActiveShare(set) * f end
    return s
  end
  E.WithHaste = withHaste

  local function addDelta(st, d, scale)
    local o = {}
    for k, v in pairs(st) do o[k] = v end
    for k, v in pairs(d) do o[k] = (o[k] or 0) + v * scale end
    return o
  end

  -- A stat's worth over a mix of fights (19 Dec 2026). Valued in one fight, a mana stat is worth
  -- all or nothing: it counts only if that fight runs you dry, so a potion or a flask flips MP5
  -- between its full worth and 0. Raids have both kinds: Casper's 8 Hyjal kills (150-250 s, casting
  -- 72% of the time) ended at 35% mana on average, his Onyxia kill (575 s, 62%) ran dry with two
  -- potions, two runes and an Innervate. So with settings.statMix a stat's worth (E.Weights) and an
  -- item's (E.Compare) are the average of three fights around yours: shorter and busier, yours,
  -- and three times as long with less to heal (Onyxia's 62% beside Hyjal's 72%). Your HPS is
  -- still your own fight's. nil (the sheet, the tests): your fight only.
  -- With the plan (settings.adaptive) each of the three also at 7.5 points either side (weights
  -- 1, 2, 1): nine fights, so a fight sitting on an edge (its mana just running out) is a twelfth
  -- or a sixth of the average, not a third. Without it (the paladin model): the three.
  E.FIGHT_MIX_3, E.FIGHT_MIX = {}, {}
  for _, f in ipairs({ { len = 0.75, share = 0.1, name = "shorter, busier" },
                       { len = 1, share = 0, name = "yours", yours = true },
                       { len = 3, share = -0.1, name = "3x as long, less to heal" } }) do
    E.FIGHT_MIX_3[#E.FIGHT_MIX_3 + 1] = { len = f.len, share = f.share, w = 1, name = f.name, yours = f.yours }
    for _, d in ipairs({ { -0.075, 1 }, { 0, 2 }, { 0.075, 1 } }) do
      E.FIGHT_MIX[#E.FIGHT_MIX + 1] = { len = f.len, share = f.share + d[1], w = d[2], name = f.name,
                                        yours = (f.yours and d[1] == 0) or nil }
    end
  end
  function E.FightMix(set)
    if not set.statMix then return { set }, 1 end
    local out, yours = {}, 1
    local share = E.ActiveShare(set)
    for i, f in ipairs((set.adaptive and E.ADAPTIVE) and E.FIGHT_MIX or E.FIGHT_MIX_3) do
      local s = {}
      for k, v in pairs(set) do s[k] = v end
      s.fightLength = set.fightLength * f.len
      s.activeShare = max(0.3, min(1, share + f.share))
      s.mixName, s.mixWeight = f.name, f.w or 1
      out[i] = s
      if f.yours then yours = i end
    end
    return out, yours
  end

  -- The Math tab's rows for a mix of fights (E.Weights' w.mix): { label, text } per fight, its
  -- stats worth as healing power's (as the table above them).
  -- One row per kind of fight (its shares together, by their weights).
  function E.MixRows(w)
    local out, byName, order = {}, {}, {}
    for _, m in ipairs(w and w.mix or {}) do
      local g = byName[m.name or ""]
      if not g then
        g = { name = m.name or "", fl = m.fightLength, lo = m.share, hi = m.share, wt = 0, ehps = 0, healing = 0,
              int = 0, spirit = 0, mp5 = 0, dry = 0 }
        byName[g.name] = g; order[#order + 1] = g
      end
      local wt = m.weight or 1
      g.lo, g.hi, g.wt = min(g.lo, m.share), max(g.hi, m.share), g.wt + wt
      for _, k in ipairs({ "ehps", "healing", "int", "spirit", "mp5" }) do g[k] = g[k] + (m[k] or 0) * wt end
      if m.dry then g.dry = g.dry + wt end
    end
    for _, g in ipairs(order) do
      local h = g.healing ~= 0 and g.healing or 1
      local shares = g.lo == g.hi and string.format("%d%%", g.lo * 100 + 0.5)
        or string.format("%d-%d%%", g.lo * 100 + 0.5, g.hi * 100 + 0.5)
      out[#out + 1] = { (g.name:gsub("^%l", string.upper)),
        string.format("%d s, %s with something to heal: %.0f HPS%s; intellect %.2f, spirit %.2f, MP5 %.2f",
          g.fl + 0.5, shares, g.ehps / g.wt, g.dry > 0 and (g.dry >= g.wt and " (uses all its mana)" or " (some use all their mana)") or "",
          g.int / h, g.spirit / h, g.mp5 / h) }
    end
    return out
  end

  -- The model's run for each fight of the mix, with your stats as they are, is the same for every
  -- item compared: kept (by what goes into it, so a setting or a stat changed in place runs it
  -- again), so an item's comparison runs only the fights with the item on. 19 Dec 2026: the plan
  -- (settings.adaptive) over nine fights made a comparison 4 times dearer.
  local function fp(v, depth)
    if type(v) ~= "table" then return tostring(v) end
    if depth > 3 then return "{}" end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local out = {}
    for i, k in ipairs(keys) do out[i] = tostring(k) .. "=" .. fp(v[k], depth + 1) end
    return "{" .. table.concat(out, ",") .. "}"
  end
  local runCache, runCount = {}, 0
  local function cachedRun(rotKey, st, t, set)
    local rot = E.ROTATIONS[rotKey]
    local key = tostring(rotKey) .. "|" .. tostring(rot) .. "|" .. tostring(E.SPELLS) .. "|" .. fp(st, 2) .. "|" .. fp(t, 2) .. "|" .. fp(set, 1)
    local hit = runCache[key]
    if hit ~= nil then return hit or nil end
    local r = E.Rotation(rotKey, st, t, set)
    if runCount >= 64 then runCache, runCount = {}, 0 end
    runCache[key], runCount = r or false, runCount + 1
    return r
  end
  E.ClearRunCache = function() runCache, runCount = {}, 0 end

  -- step: size of the bump. A bigger step smooths over the kinks where a spell
  -- stops being mana-limited, so weights don't jump around between nearby gear sets.
  -- With a mix of fights (E.FightMix) each is its own run; w.mix holds each fight's weights.
  -- base: the playstyle's result with these stats, when already worked out.
  function E.Weights(rotKey, st, input, step, base)
    step = step or 10
    local t = E.Talents(input.talents, input.settings.rules, input.settings.overrides)
    local set = input.settings
    base = base or E.Rotation(rotKey, st, t, set)
    if not base then return nil end
    local w = { base = base }
    local fights, yours = E.FightMix(set)
    for _, stat in ipairs(E.WEIGHT_STATS) do w[stat], w[stat .. "Raw"] = 0, 0 end
    if #fights > 1 then w.mix = {} end
    local wsum = 0
    for _, fs in ipairs(fights) do wsum = wsum + (#fights > 1 and fs.mixWeight or 1) end
    for i, fs in ipairs(fights) do
      local share = (#fights > 1 and fs.mixWeight or 1) / wsum
      local b = (#fights == 1 or i == yours) and base or cachedRun(rotKey, st, t, fs)
      if not b then return nil end
      -- same ranks as the base, so a weight is the stat's own effect (not a rank switch)
      local fixed = fs
      if b.rankChoice then
        fixed = {}
        for k, v in pairs(fs) do fixed[k] = v end
        fixed.rankChoice = b.rankChoice
      end
      local one = w.mix and { fightLength = fs.fightLength, share = E.ActiveShare(fs), name = fs.mixName, ehps = b.ehps,
                              manaLeft = b.manaLeft, pauseTime = b.pauseTime, weight = fs.mixWeight or 1,
                              dry = ((b.manaValue or 0) > 1e-6 or (b.pauseTime or 0) > 0.5 or (b.manaLeft or 1) < 1) or nil } or nil
      for _, stat in ipairs(E.WEIGHT_STATS) do
        local d = E.StatDelta(input, stat)
        local s = (stat == "crit" or stat == "haste") and 1 or step
        local up = E.Rotation(rotKey, addDelta(st, d, s), t, stat == "haste" and withHaste(fixed, st, d.haste * s) or fixed)
        w[stat] = w[stat] + (up.ehps - b.ehps) / s * share
        w[stat .. "Raw"] = w[stat .. "Raw"] + (up.hps - b.hps) / s * share
        w[stat .. "Step"] = s
        if one then one[stat] = (up.ehps - b.ehps) / s end
      end
      if one then w.mix[i] = one end
    end
    for _, stat in ipairs(E.WEIGHT_STATS) do w[stat .. "Up"] = base.ehps + w[stat] * w[stat .. "Step"] end
    return w
  end

  -- The built-in playstyles the "Counts you as" dropdown offers you (talents allowing),
  -- each with what it heals: { key = res }. accept(rot): leave one out (nil keeps all).
  -- pause: called before each one's run (a search or a check in the background, Core.lua).
  function E.BuiltinResults(st, t, set, accept, pause)
    local out = {}
    for key, rot in pairs(E.BUILTIN_ROTATIONS or {}) do
      if not rot.sheetOnly and not (rot.requires and (t[rot.requires] or 0) <= 0) and (not accept or accept(rot)) then
        if pause then pause() end
        local ok, res = pcall(E.Rotation, key, st, t, set)
        if ok and res then out[key] = res end
      end
    end
    return out
  end

  -- "Best for you" is never beaten by a built-in you could pick instead: best ({ def, res })
  -- or the built-in in results (E.BuiltinResults) that heals more, as blocks under its own
  -- name (top.builtin: its key).
  -- margin: how much more a built-in must heal (the plan: 0.2%, more than the noise of its settling passes)
  function E.BestOverBuiltins(best, results, margin)
    local top, topKey = best, nil
    for key, res in pairs(results) do
      if res.ehps > top.res.ehps * (1 + (margin or 0)) + 1e-6 then top, topKey = { res = res }, key end
    end
    if topKey then
      local rot = E.BUILTIN_ROTATIONS[topKey]
      top.def = E.PlaystyleFromRotation(rot)
      top.def.name, top.def.builtin, top.builtin = rot.name, topKey, topKey
    end
    return top
  end

  -- A playstyle as the fight model runs it: a built-in that won "Best for you" runs as
  -- itself (under its name), the rest from their blocks.
  function E.PlaystyleRotation(def)
    local b = def.builtin and E.BUILTIN_ROTATIONS[def.builtin]
    if not b then return E.RotationFromPlaystyle(def) end
    local rot = {}
    for k, v in pairs(b) do rot[k] = v end
    rot.name = def.name
    return rot
  end

  -- Score a bag of item stats in effective HPS, using weights (quick estimate).
  function E.Score(stats, w)
    local s = 0
    for _, k in ipairs(E.WEIGHT_STATS) do s = s + (stats[k] or 0) * (w[k] or 0) end
    return s
  end

  -- The playstyle with other stats: its own spell ranks for them, or the ranks it has now if
  -- those heal more. The rank search can settle on a worse mix when a little more mana lets
  -- it try bigger ranks (+20 MP5 once took Greater Heal from rank 4 to 2 and lost 11 HPS), but
  -- more of a stat never heals less than before: you could keep the ranks you have.
  -- E.breathe: set while the bag arrows work an item out a little each frame (BagArrows.lua): called
  -- between the model's runs, it puts the work down when the frame's time is up. nil otherwise.
  local function rerun(rotKey, s2, t, set, base)
    local pause = E.breathe
    if pause then pause() end
    -- (only what the runs heal is read here: E.Rotation's brief, the two sharing what they work out)
    local brief = {}
    local new = E.Rotation(rotKey, s2, t, set, brief)
    if base and base.rankChoice and not set.rankChoice then
      local keep = {}
      for k, v in pairs(set) do keep[k] = v end
      keep.rankChoice = base.rankChoice
      local r = E.Rotation(rotKey, s2, t, keep, brief)
      if r and (not new or r.ehps > new.ehps) then new = r end
    end
    return new
  end

  -- What the change is counted from: your result now, or your stats now with the new stats'
  -- ranks if those heal more. The search can miss a better rank with your stats (it tries ranks
  -- with Weakened Soul's figures for the ranks it started from) and find it once a stat moves:
  -- the stat isn't credited with that (Greater Heal rank 3 over 4 made +18 healing on Casper's
  -- bracers worth 0.23 HPS a point and the +24 healing enchant beside it 0.08, 19 Dec 2026).
  local function sameRanks(a, b)
    for k, v in pairs(a or {}) do if (b or {})[k] ~= v then return false end end
    for k, v in pairs(b or {}) do if (a or {})[k] ~= v then return false end end
    return true
  end
  local function countFrom(rotKey, st, t, set, base, new)
    if not (new and new.rankChoice) or set.rankChoice or sameRanks(new.rankChoice, base.rankChoice) then return base end
    local at = {}
    for k, v in pairs(set) do at[k] = v end
    at.rankChoice = new.rankChoice
    local r = E.Rotation(rotKey, st, t, at, true)
    return (r and r.ehps > base.ehps) and r or base
  end

  -- Exact item comparison: apply the stat DIFFERENCE (new item minus what it
  -- replaces) through the whole model and rerun it. Unlike weights, this stays
  -- right across the points where a spell stops being mana-limited.
  -- diff = { healing=, int=, spirit=, mp5=, crit= (in %), haste= (in %) }
  -- With a mix of fights (E.FightMix): the change averaged over them, and as a share of what
  -- you heal in your own fight.
  local function overMix(set, base, one)
    local fights, yours = E.FightMix(set)
    if #fights == 1 then
      local d, raw, b = one(set, base)
      if not d then return nil end
      return d, d / b.ehps, raw
    end
    local sum, rawSum, own, wsum = 0, 0, nil, 0
    for i, fs in ipairs(fights) do
      local d, raw, b = one(fs, i == yours and base or nil)
      if not d then return nil end
      local wt = fs.mixWeight or 1
      sum, rawSum, wsum = sum + d * wt, rawSum + raw * wt, wsum + wt
      if i == yours then own = b end
    end
    local d = sum / wsum
    return d, d / own.ehps, rawSum / wsum
  end

  function E.Compare(rotKey, st, input, diff)
    local t = E.Talents(input.talents, input.settings.rules, input.settings.overrides)
    local set = input.settings
    local s2 = st
    for _, stat in ipairs(E.WEIGHT_STATS) do
      local n = diff[stat]
      if n and n ~= 0 then s2 = addDelta(s2, E.StatDelta(input, stat), n) end
    end
    return overMix(set, nil, function(fs)
      local base = cachedRun(rotKey, st, t, fs)
      if not base then return nil end
      local new = rerun(rotKey, s2, t, withHaste(fs, st, (diff.haste or 0) / 100), base)
      base = countFrom(rotKey, st, t, fs, base, new)
      return new.ehps - base.ehps, new.hps - base.hps, base
    end)
  end

  -- A consumable's worth (the Consumables tab): as E.Compare, its stats as a buff gives them (a
  -- buff's intellect and spirit count as gear's do, through Kings and the talents), and maximum
  -- mana (diff.mana: Flask of Distilled Wisdom) straight onto the mana pool. A negative diff takes
  -- one off (the one it would take the place of). base: your playstyle's result now, when already
  -- worked out (or just its HPS).
  function E.ConsumableCompare(rotKey, st, input, diff, base)
    local t = E.Talents(input.talents, input.settings.rules, input.settings.overrides)
    local set = input.settings
    if type(base) == "number" then base = { ehps = base } end
    local s2 = st
    for _, stat in ipairs(E.WEIGHT_STATS) do
      local n = diff[stat]
      if n and n ~= 0 then s2 = addDelta(s2, E.StatDelta(input, stat), n) end
    end
    if diff.mana and diff.mana ~= 0 then
      s2 = addDelta(s2, { manaPool = diff.mana * ((input.race and input.race.gnome) and 1.05 or 1) }, 1)
    end
    local d, pct = overMix(set, base, function(fs, b)
      b = b or cachedRun(rotKey, st, t, fs)
      if not b then return nil end
      local new = rerun(rotKey, s2, t, withHaste(fs, st, (diff.haste or 0) / 100), b)
      b = countFrom(rotKey, st, t, fs, b, new)
      return new.ehps - b.ehps, 0, b
    end)
    return d, pct
  end

  -- Every healing plan with your stats, best first.
  function E.ComparePlans(st, input)
    local t = E.Talents(input.talents, input.settings.rules, input.settings.overrides)
    local out = {}
    local sheet = input.settings.rules and input.settings.rules.table == "sheet"
    for key, rot in pairs(E.ROTATIONS) do
      if (sheet or not rot.sheetOnly) and (not rot.requires or (t[rot.requires] or 0) > 0) then
        local r = E.Rotation(key, st, t, input.settings)
        if r then out[#out + 1] = { key = key, name = rot.name, ehps = r.ehps, hps = r.hps, result = r } end
      end
    end
    table.sort(out, function(a, b) return a.ehps > b.ehps end)
    return out
  end

  -- A small linear-programming solver (simplex, Bland's rule): maximise c.x
  -- subject to A.x <= b, x >= 0, with every b >= 0. Returns x and the maximum.
  function E.LP(c, A, b)
    local m, n = #A, #c
    local W = n + m + 1
    local T = {}
    for i = 1, m do
      local row = {}
      for j = 1, n do row[j] = A[i][j] or 0 end
      for j = 1, m do row[n + j] = (i == j) and 1 or 0 end
      row[W] = b[i]
      T[i] = row
    end
    local z = {}
    for j = 1, W do z[j] = 0 end
    for j = 1, n do z[j] = -c[j] end
    T[m + 1] = z
    local basis = {}
    for i = 1, m do basis[i] = n + i end
    local EPS = 1e-9
    -- the entering column: the most negative cost (Dantzig: few steps), or after a run of steps
    -- that gain nothing the first negative one (Bland's rule: never cycles)
    local stall, lastZ, solved = 0, nil, false
    for _ = 1, 1000 do
      local e
      local zr = T[m + 1]
      if stall < 20 then
        local most = -EPS
        for j = 1, n + m do if zr[j] < most then e, most = j, zr[j] end end
      else
        for j = 1, n + m do if zr[j] < -EPS then e = j; break end end
      end
      if not e then solved = true; break end
      if lastZ and zr[W] <= lastZ + EPS then stall = stall + 1 else stall = 0 end
      lastZ = zr[W]
      local l, best
      for i = 1, m do
        local a = T[i][e]
        if a > EPS then
          local r = T[i][W] / a
          if not best or r < best - EPS or (math.abs(r - best) <= EPS and basis[i] < basis[l]) then best, l = r, i end
        end
      end
      if not l then return nil end                -- unbounded: cannot happen with a mana and a time limit
      local pv = T[l][e]
      for j = 1, W do T[l][j] = T[l][j] / pv end
      for i = 1, m + 1 do
        if i ~= l then
          local f = T[i][e]
          if f ~= 0 then for j = 1, W do T[i][j] = T[i][j] - f * T[l][j] end end
        end
      end
      basis[l] = e
    end
    if not solved then return nil end             -- out of steps: no answer rather than a wrong one
    local x = {}
    for j = 1, n do x[j] = 0 end
    for i = 1, m do if basis[i] <= n then x[basis[i]] = T[i][W] end end
    -- the third value: what one more of each limit is worth (the rows' dual values)
    local y = {}
    for i = 1, m do y[i] = T[m + 1][n + i] end
    return x, T[m + 1][W], y
  end

end

ns.Engine = Engine
return Engine
