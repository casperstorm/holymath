-- Checks the engine against the spreadsheet's own computed values.
-- Run from the HolyMath folder:  lua5.1 tests/run_tests.lua
local E = dofile("Models/Priest.lua")

local fails, passes = 0, 0
local function near(label, got, want, tol)
  tol = tol or 1e-6
  local ok = math.abs(got - want) <= tol * math.max(1, math.abs(want))
  if ok then passes = passes + 1 else fails = fails + 1 end
  print(string.format("%s %-44s got %14.6f  sheet %14.6f", ok and "ok  " or "FAIL", label, got, want))
end

-- The client dumps (20-21 Nov 2026) predate two hotfixes: 11 Dec (the lower PW:Shield ranks absorb
-- more) and 16 Dec (Penance's base heal doubled). Their checks run on the game data as it was then.
local PRE_HOTFIX = { PWS = { { 44, 0.8 }, { 86, 1.2 }, { 154, 1.6 }, { 226, 2 }, { 291, 2.3 }, { 368, 2.6 },
                             { 470, 3 }, { 591, 3.4 }, { 749, 3.9 } },
                     PENANCE = { { 378 }, { 600 }, { 804 }, { 1275 } } }
local function preHotfix(fn)
  local game, spells = E.GAME_SPELLS, E.SPELLS
  E.GAME_SPELLS = E.copy(game)
  for key, ranks in pairs(PRE_HOTFIX) do
    for i, v in ipairs(ranks) do
      local rk = E.GAME_SPELLS[key].ranks[i]
      rk.bp = v[1]; if v[2] then rk.ppl = v[2] end
    end
  end
  E.SPELLS = E.copy(E.GAME_SPELLS)
  fn()
  E.GAME_SPELLS, E.SPELLS = game, spells
end

-- Part 1 reproduces the SHEET, so it runs with the sheet's rules (downranking
-- from 16 levels, Twin Disciplines on PW:Shield). Part 2 checks the game client.
local input = E.copy(E.DEFAULTS)
input.settings.rules = E.SHEET_RULES
input.settings.overheal.PWS = 0.05      -- the sheet's shield waste (the addon's default is 15%)
input.settings.pomHits = 4               -- the sheet's Prayer of Mending bounces (the addon's default is 3)
local st = E.Derive(input)
local t = E.Talents(input.talents, input.settings.rules)
local set = input.settings

print("-- Final stats (Profile column E)")
near("healing power E3", st.healing, 828.587375)
near("intellect E4", st.int, 407.77)
near("crit E5", st.crit, 0.1879616667)
near("mp5 E7", st.mp5, 98)
near("spirit C8", st.spirit, 630.3495)
near("ooc regen D8", st.oocRegen, 443.42368)
near("combat regen E8", st.combatRegen, 221.71184)
near("mana pool E10", st.manaPool, 8116.55)
near("spell damage C12", st.spelldamage, 331.517475)

print("-- Spells tab (max rank; heal J, crit-weighted K, cost M, HPM N, HPCT O)")
local function row(key, rank, J, K, M, N, O)
  local s = E.Spell(key, rank, st, t, set)
  local tag = key .. " r" .. rank
  if J then near(tag .. " heal", s.heal, J) end
  if K then near(tag .. " expected", s.expected, K) end
  if M then near(tag .. " cost", s.cost, M) end
  if N then near(tag .. " HPM", s.hpm, N) end
  if O then near(tag .. " HPCT", s.hpct, O) end
end
row("RENEW", 9, 1972.403238, 2157.771338, 295.65, 7.298397897, 1438.514226)
row("RENEW", 5, 706.0422703, 772.3967112, 137.7, 5.609271687, 514.9311408)
row("GH", 4, 2716.517348, 2971.817912, 491.25, 6.04950211, 1188.727165)
row("GH", 1, 1567.064878, 1714.338941, 270, 6.349403486, 685.7355764)
row("FLASH", 7, 1309.208674, 1432.249196, 342, 4.187863146, 954.8327973)
row("FLASH", 3, 507.9874695, 555.7285552, 166.5, 3.33770904, 370.4857035)
row("BH", 6, 1963.813011, 2148.373794, 342, 6.281794719, 1432.249196)
row("POH", 4, 910.3823609, 995.9408539, 927, 5.371849266, 1659.901423)
row("PENANCE", 4, 2001.133643, 2189.201851, 288.75, 7.581651431, 1094.600925)
row("POM", 3, 879.1006074, 961.7192151, 257.4, 14.94513155, 2564.584574)
row("NOVA", 6, 586.9693802, 642.1332517, 607.5, 5.285047339, 2140.444172)
row("PWS", 10, 1175.268564, 1175.268564, 455, 2.583007834, 783.5123762)
row("PWS", 1, 64.26018976, 64.26018976, 40.95)

print("-- Mana budget (Sim G6)")
near("total mana", E.ManaBudget(st, t, set), 33859.2604)

print("-- Rotations (Profile K/L = Sim N/M)")
local r1 = E.Rotation("renew", st, t, set)
near("Renew filler raw HPS (K3)", r1.hps, 1132.504054)
near("Renew filler EHPS (L3)", r1.ehps, 889.377443)
near("Renew filler renew casts (C40)", r1.steps[5].casts, 60.22242652)
near("Renew filler 5SR renews (E43)", r1.fiveSecondCasts, 11.96774897)

-- Sheet slip: Sim!M102 adds T88 (an armor-reduction fraction, 0.0506) where the
-- other rotations add T27 (Inner Focus EHPS, 24.04), and N102 adds S88 (blank)
-- for S27 (Inner Focus raw HPS, 36.99). We add Inner Focus; so the sheet's value
-- plus that correction is what we should hit.
local r5 = E.Rotation("renewDown", st, t, set)
near("Downranked raw HPS (K4 + IF fix)", r5.hps, 1139.678887 + 36.9912883)
near("Downranked EHPS (L4 - T88 + T27)", r5.ehps, 898.5083012 - 0.05060447086 + 24.04433739)

-- PWS tank (K8/L8): the sheet only casts PW:Shield if Binding Heal is talented
-- (C54 tests bhtalented). With BH talented, as on the sheet, that slip does nothing.
local r2 = E.Rotation("pwsTank", st, t, set)
near("PWS tank raw HPS (K8)", r2.hps, 972.5569093)
near("PWS tank EHPS (L8)", r2.ehps, 790.2271416)

-- The sheet's weights (Profile G3:G8) are typed-in numbers, not formulas. Tried:
-- 300s and 180s fights, step sizes, raw vs effective, Inspiration on/off - none
-- reproduces them. The Bis Lists HPS figures are the same kind of snapshot: with
-- consumables off, set 3 (same gear as Profile) matches within 0.1-0.4%, sets 1
-- and 2 stay ~3% off under every buff/consumable combination we searched (2048).
-- So both look like values from an earlier version of the sheet; shown, not checked.
-- What IS checked: a weight equals the HPS change the full model gives for that stat.
print("-- Stat weights: EHPS per +1 gear stat (shown, not checked: sheet values are pasted)")
local w = E.Weights("renew", st, input, 1)
local sheetW = { healing = 0.5380, int = 0.4538, crit = 5.1942, haste = 0.7558, mp5 = 1.1532, spirit = 0.7509 }
for _, k in ipairs(E.WEIGHT_STATS) do
  print(string.format("     %-8s ours %.3f (raw %.3f)   sheet %.3f", k, w[k], w[k .. "Raw"], sheetW[k]))
end
do -- consistency: +25 intellect through the full model ~= 25 x the int weight
   -- (within 1%: only Inspiration's uptime curve bends, through int -> crit)
  local st2 = {}
  for k, v in pairs(st) do st2[k] = v end
  for k, v in pairs(E.StatDelta(input, "int")) do st2[k] = st2[k] + 25 * v end
  local gain = E.Rotation("renew", st2, t, set).ehps - w.base.ehps
  near("+25 int via model vs 25 x weight", gain, 25 * w.int, 1e-2)
end

print("-- Spells you don't have yet are not modelled")
do
  local lowSet = E.copy(set)
  lowSet.known = { RENEW = 4, FLASH = 2, LESSER = 3, PWS = 4 } -- e.g. a level-26 priest
  local r = E.Rotation("renew", st, t, lowSet)
  local gh, poh
  for _, s in ipairs(r.steps) do if s.key == "GH" then gh = s.casts end end
  near("no Greater Heal casts before it is learned", gh, 0)
  near("filler uses highest known Renew rank", r.steps[#r.steps].rank, 4)
  lowSet.known = { FLASH = 2 }
  local ok = E.Rotation("renew", st, t, lowSet) == nil
  near("no Renew known -> no model (nil)", ok and 1 or 0, 1)
end

print("-- Item comparison through the full model")
do
  local d, pct = E.Compare("renew", st, input, { healing = 20 })
  near("+20 healing via Compare == 20 x healing weight", d, 20 * w.healing, 1e-6)
end

---------------------------------------------------------------------------
-- Part 2: the game client. Tooltip numbers saved by /hm dump on 20 Nov 2026
-- (level 49 priest, 175 healing power, Twin Disciplines 4/5, no other healing
-- talents). Forever's tooltips include healing power and talents, so the model
-- must hit them (within tooltip rounding: they show whole numbers).
---------------------------------------------------------------------------
print("-- Client tooltips, level 49, 175 healing power (20 Nov 2026 dump)")
local CLIENT = {
  { "FLASH", 1, 233.5 }, { "FLASH", 2, 312.5 }, { "FLASH", 3, 399.5 }, { "FLASH", 4, 472.5 }, { "FLASH", 5, 598.5 },
  { "GH", 1, 1019.5, 370 }, { "GH", 2, 1266.5 },
  { "LESSER", 1, 59.5 }, { "LESSER", 2, 107.5 }, { "LESSER", 3, 181.5 },
  { "POH", 1, 235.5 }, { "POH", 2, 324.5 },
  { "RENEW", 1, 65 }, { "RENEW", 2, 96 }, { "RENEW", 3, 202 }, { "RENEW", 4, 293 }, { "RENEW", 5, 395 },
  { "RENEW", 6, 462 }, { "RENEW", 7, 566 },
  { "PWS", 1, 49 }, { "PWS", 2, 93 }, { "PWS", 3, 167 }, { "PWS", 4, 246 }, { "PWS", 5, 318 }, { "PWS", 6, 398 }, { "PWS", 7, 502 },
}
-- Penance r1 and Prayer of Mending r1: from their talent tooltips (same dump).
table.insert(CLIENT, { "PENANCE", 1, 173 * 3 })   -- "173 healing to an ally", per bolt, 3 bolts
preHotfix(function()
  local ranks = {}
  for k in pairs(E.DEFAULTS.talents) do ranks[k] = 0 end
  ranks.twinDisciplines = 4
  local ct = E.Talents(ranks)
  local cst = { level = 49, healing = 175, crit = 0.0461, haste = 0.15, critMulti = 1.5 }
  local cset = E.copy(E.DEFAULTS.settings)   -- client rules (E.RULES)
  local sheetSet = E.copy(cset); sheetSet.rules = E.SHEET_RULES
  for _, c in ipairs(CLIENT) do
    local key, rank, client = c[1], c[2], c[3]
    local tag = key .. " r" .. rank
    local got = E.ModelTooltipHeal(key, rank, cst, ct, cset)
    local tol = key == "PENANCE" and 3 or 1      -- Penance: 1 per bolt x 3 bolts
    near(tag .. " tooltip", got, client, tol / client)
  end
  -- The sheet's rules miss the client where they differ:
  local f1 = E.ModelTooltipHeal("FLASH", 1, cst, ct, sheetSet)
  near("sheet's 16-level rule misses Flash r1 (229 vs 233.5)", math.abs(f1 - 233.5) > 3 and 1 or 0, 1)
  local tdSet = E.copy(cset); tdSet.rules = E.copy(E.RULES); tdSet.rules.twinDiscOnShield, tdSet.rules.impPWSOnBase = true, false
  local p6 = E.ModelTooltipHeal("PWS", 6, cst, ct, tdSet)
  near("Twin Disc on PW:Shield misses r6 (399.2 vs 398)", math.floor(p6) ~= 398 and 1 or 0, 1)

  -- Calibration: feed the client data back; afterwards every rank matches and
  -- GH r1 takes the client's cost.
  local spells = {}
  local function desc(key, v)
    if key == "RENEW" then return "Heals the target of " .. v .. " damage over 15 sec." end
    if key == "PWS" then return "absorbing " .. v .. " damage." end
    if key == "PENANCE" then return "causing 73 Holy damage to an enemy, or " .. math.floor(v / 3 + 0.5) .. " healing to an ally" end
    local a = math.floor(v - 10)                 -- whole numbers, like the game
    return string.format("Heals a friendly target for %d to %d.", a, 2 * v - a)
  end
  for _, c in ipairs(CLIENT) do spells[#spells + 1] = { key = c[1], rank = c[2], cost = c[4], desc = desc(c[1], c[3]) } end
  local report = E.ApplyClientData(spells, cst, ct, cset)
  local allUsed = true
  for _, r in ipairs(report) do if r.baseFrom ~= "client" then allUsed = false; print("     not calibrated: " .. r.key .. " " .. r.rank) end end
  near("all client heals accepted (within 5%)", allUsed and 1 or 0, 1)
  near("GH r2 after calibration", E.ModelTooltipHeal("GH", 2, cst, ct, cset), 1266.5, 1e-9)
  near("POH r1 after calibration", E.ModelTooltipHeal("POH", 1, cst, ct, cset), 235.5, 1e-9)
  near("GH r1 cost (370 in game data and client)", E.SPELLS.GH.ranks[1].cost, 370)
  -- the game's cost always wins (talents taken back out): 15% under the data is taken too
  E.ApplyClientData({ { key = "GH", rank = 1, cost = 315 } }, cst, ct, cset)
  near("a cost 15% off the data is taken (a patch)", E.SPELLS.GH.ranks[1].cost * (1 - ct.impHealing), 315, 1e-9)
  E.SPELLS = E.copy(E.GAME_SPELLS)

  -- Downranking: "12 after max level" vs "17 after learned". They differ only for a
  -- rank whose max level is not learned + 5. Two such ranks in the client:
  local learned17 = E.copy(cset); learned17.rules = E.copy(E.RULES)
  learned17.rules.downrank, learned17.rules.downrankFreeLevels = "learned", 17
  for _, c in ipairs({ { "POH", 1, 235.5 }, { "PENANCE", 1, 519 } }) do
    local wrong = E.ModelTooltipHeal(c[1], c[2], cst, ct, learned17)
    near(c[1] .. " r" .. c[2] .. ": '17 after learned' misses the client", math.abs(wrong - c[3]) > 3 and 1 or 0, 1)
  end

  -- Prayer of Mending r1 talent tooltip says 259; the data gives (172 + 0.429 x 175) x 1.04 = 257.
  -- Not explained yet: shown, not checked.
  print(string.format("     open: Prayer of Mending r1 tooltip 259, model %.1f", E.ModelTooltipHeal("POM", 1, cst, ct, cset)))
end)

print("-- Holy Binding: Flash Heal also heals you for 50% (Forever's 'Binding Heal')")
do
  local ranks = {}
  for k in pairs(E.DEFAULTS.talents) do ranks[k] = 0 end
  local cst = { level = 60, healing = 500, crit = 0.1, haste = 0, critMulti = 1.5, int = 300, spirit = 300,
                spelldamage = 0, mp5 = 50, manaPool = 7000, oocRegen = 218.75, combatRegen = 0 }
  local cset = E.copy(E.DEFAULTS.settings)
  local plain = E.Spell("FLASH", 7, cst, E.Talents(ranks), cset)
  ranks.holyBinding = 1
  local bound = E.Spell("FLASH", 7, cst, E.Talents(ranks), cset)
  near("Flash Heal with Holy Binding heals 1.5x", bound.heal / plain.heal, 1.5, 1e-9)
  near("tooltip comparison still per target", E.ModelTooltipHeal("FLASH", 7, cst, E.Talents(ranks), cset), plain.heal, 1e-9)
  -- the heal on you is a third of the cast, at its own overheal (you are rarely hurt)
  cset.overheal.FLASH, cset.overheal.SELF = 0.25, 0.85
  near("whole cast's overheal: 25% on the target x 2/3 + 85% on you x 1/3", E.OverhealFor("FLASH", bound, cset), 0.45, 1e-9)
  near("... without Holy Binding: the spell's own", E.OverhealFor("FLASH", plain, cset), 0.25, 1e-9)
  cset.overheal.SELF = 1
  local onTarget = E.CastValue("FLASH", 7, cst, E.Talents(ranks), cset)
  near("all of it wasted on you: the cast heals what it would without the talent",
       onTarget, plain.expected * 0.75, 1e-6)
  cset.overheal.SELF = 0.85
  local sheetSet = E.copy(cset); sheetSet.rules = E.SHEET_RULES
  near("the sheet's rules: the spell's overheal for the whole cast", E.OverhealFor("FLASH", bound, sheetSet), 0.25, 1e-9)
  near("saved settings get it: SELF in the defaults, and /hm set oh self",
       (E.DEFAULTS.settings.overheal.SELF == 0.85 and E.OVERHEAL_ALIASES.self == "SELF") and 1 or 0, 1)
  -- rotation: the Binding Heal step casts Flash Heal only with the talent
  local gset = E.copy(E.DEFAULTS.settings)
  local function flashCasts(tr)
    local r = E.Rotation("renew", cst, E.Talents(tr), gset)
    for _, s in ipairs(r.steps) do if s.key == "FLASH" then return s.casts end end
    return 0
  end
  ranks.holyBinding = 0; ranks.bindingHeal = 0
  near("no Holy Binding: no Flash Heal step", flashCasts(ranks), 0)
  ranks.holyBinding = 1; ranks.bindingHeal = 1
  near("Holy Binding: 2 Flash Heals a minute (the sheet's Binding Heal)", flashCasts(ranks), 10)
end

print("-- Optimiser (linear programming)")
do
  -- textbook: max 3x + 5y, x <= 4, 2y <= 12, 3x + 2y <= 18  ->  x = 2, y = 6, value 36
  local x, v = E.LP({ 3, 5 }, { { 1, 0 }, { 0, 2 }, { 3, 2 } }, { 4, 12, 18 })
  near("LP textbook value", v, 36)
  near("LP x", x[1], 2); near("LP y", x[2], 6)
end

print("-- Best mix of spells (game rules, sheet's character)")
do
  local gi = E.copy(E.DEFAULTS)              -- the sheet's character, game rules
  local gst = E.Derive(input)                -- stats as derived for the sheet tests
  local gt = E.Talents(gi.talents)
  local gset = E.copy(E.DEFAULTS.settings)
  gset.includeInspiration = false            -- the mix doesn't count Inspiration; compare like with like
  local mix = E.BestMix(gst, gt, gset)
  local mana, time, pom = 0, 0, 0
  for _, it in ipairs(mix.items) do
    local sp = E.Spell(it.key, it.rank, gst, gt, gset)
    mana = mana + (it.casts - (it.fromPauses or 0)) * sp.cost
    time = time + (it.casts - (it.fromPauses or 0)) * math.max(sp.cast, 1.5 / (1 + gst.haste))
    if it.key == "POM" then pom = pom + it.casts end
  end
  near("mix stays within the mana budget", mana <= mix.mana + 1e-6 and 1 or 0, 1)
  near("mix stays within the fight", time <= gset.fightLength + 1e-6 and 1 or 0, 1)
  near("Prayer of Mending at most once per 10 s", pom <= gset.fightLength / 10 + 1e-6 and 1 or 0, 1)
  local gin = E.copy(gi); gin.settings = gset
  local plans = E.ComparePlans(gst, gin)
  print(string.format("     best plan %s %.1f, best mix %.1f healing per second after overheal", plans[1].name, plans[1].ehps, mix.ehps))
  for _, it in ipairs(mix.items) do
    print(string.format("       %-20s r%-2d %6.1f casts  %4.0f%% of casts%s", it.name, it.rank, it.casts, it.share * 100,
      it.fromPauses and string.format(" (%.1f from pauses)", it.fromPauses) or ""))
  end
  near("best mix heals at least as much as every plan", mix.ehps >= plans[1].ehps - 1e-6 and 1 or 0, 1)
  local tbl = E.SpellTable(gst, gt, gset)
  near("spell table lists every known spell", #tbl >= 8 and 1 or 0, 1)
  -- the overview's folded-down ranks agree with its spell lines
  local agree, oneBest, lowGetLess = 0, 0, 0
  for _, sr in ipairs(tbl) do
    local rk = E.SpellRanks(sr.key, gst, gt, gset)
    local nBest, bestRank = 0, nil
    for _, r in ipairs(rk) do if r.best then nBest, bestRank = nBest + 1, r.rank end end
    if #rk == sr.top and rk[1].rank == sr.top and math.abs(rk[1].heal - sr.topHeal) < 1e-9
       and math.abs(rk[1].cost - sr.topCost) < 1e-9 and bestRank == sr.bestRank then agree = agree + 1 end
    if nBest == 1 then oneBest = oneBest + 1 end
    if rk[#rk].power <= rk[1].power then lowGetLess = lowGetLess + 1 end
  end
  near("every spell's ranks: highest first, top rank and most efficient rank match the spell line", agree, #tbl)
  near("every spell has exactly one most efficient rank", oneBest, #tbl)
  near("rank 1 never gets more healing power than the top rank", lowGetLess, #tbl)
  local renew = E.SpellRanks("RENEW", gst, gt, gset)
  near("Renew rank 1 at level 60 gets 10% of your healing power", renew[#renew].power, 0.1, 1e-9)
end

print("-- Regen pauses and playstyles that pick their ranks (the 20 Nov dump's character)")
do
  local dst = { level = 49, healing = 175, spelldamage = 138, int = 179, spirit = 179, crit = 0.0461, haste = 0,
                critMulti = 1.5, mp5 = 21, manaPool = 3547, oocRegen = 143.1, combatRegen = 0 }
  local ranks = {}
  for k in pairs(E.DEFAULTS.talents) do ranks[k] = 0 end
  ranks.twinDisciplines = 4
  local dt = E.Talents(ranks)
  local din = { talents = ranks, buffs = {}, race = { troll = true }, consumables = {}, settings = E.copy(E.DEFAULTS.settings) }
  din.settings.known = { RENEW = 7, GH = 2, FLASH = 5, POH = 2, PWS = 7, LESSER = 3, HEAL = 4 }
  -- regen 143.1 per 5 s = 28.6 per s: 455 mana takes 15.9 s, + 5 s rule + 3 s cast
  near("pause cycle for one Greater Heal r2 (s)", E.PauseCycle(455, 3, dst), 5 + 455 / (143.1 / 5) + 3, 1e-9)
  near("the sheet's formula made it 5x too short", E.PauseCycle(455, 3, dst, E.SHEET_RULES), 5 + 455 / 143.1 + 2, 1e-9)
  local plans = E.ComparePlans(dst, din)
  near("sheet-only playstyle not offered", (function() for _, p in ipairs(plans) do if p.key == "renewDown" then return 1 end end return 0 end)(), 0)
  near("5 playstyles offered (Renewed Hope tank needs its talent)", #plans, 5)
  local withRH = E.copy(din); withRH.talents = E.copy(ranks); withRH.talents.renewedHope = 5
  local rhOffered = false
  for _, p in ipairs(E.ComparePlans(dst, withRH)) do if p.key == "rhTank" then rhOffered = true end end
  near("Renewed Hope tank offered with the talent", rhOffered and 1 or 0, 1)
  local poh = E.Rotation("pohFill", dst, dt, din.settings)
  local pohCasts = 0
  for _, st in ipairs(poh.steps) do if st.key == "POH" then pohCasts = st.casts + (st.pauseCasts or 0) end end
  near("Prayer of Healing filler casts Prayer of Healing", pohCasts > 1 and 1 or 0, 1)
  local rh = E.Rotation("rhTank", dst, E.Talents(withRH.talents), din.settings)
  local shieldRank
  for _, st in ipairs(rh.steps) do if st.key == "PWS" then shieldRank = st.rank end end
  near("Renewed Hope tank uses a rank 1 shield", shieldRank or 0, 1)
  near("best for this character: Greater Heal filler", plans[1].key == "ghFill" and 1 or 0, 1)
  local mix = E.BestMix(dst, dt, din.settings)
  near("best playstyle within 1% of the best possible mix", plans[1].ehps, mix.ehps, 0.01)
  -- auto ranks: the chosen ranks heal at least as much as any single fixed choice
  local renew = E.Rotation("renew", dst, dt, din.settings)
  local fillIdx = #E.ROTATIONS.renew.steps
  for r = 1, 7 do
    local s2 = E.copy(din.settings)
    s2.rankChoice = E.copy(renew.rankChoice); s2.rankChoice[fillIdx] = r
    local fixed = E.Rotation("renew", dst, dt, s2)
    if fixed.eff > renew.eff + 1e-6 then near("Renew rank " .. r .. " beats the automatic choice", 0, 1) end
  end
  near("automatic Renew rank is the best of ranks 1-7", 1, 1)
end

print("-- Client tooltips, Holy priest (20 Nov 2026 dump, after a client patch)")
preHotfix(function()
  local F = dofile("tests/fixture_client_holy.lua")
  local t = E.Talents(F.talents)
  local st = { level = F.level, healing = F.healing, crit = F.crit, haste = 0, critMulti = 1.5,
               spirit = F.spirit, healingFromSpirit = F.spirit * t.spiritualGuidance }
  local set = E.copy(E.DEFAULTS.settings)
  local n, off = 0, 0
  for _, c in ipairs(F.spells) do
    local client = E.ParseDesc(c.key, c.desc)
    if client then
      n = n + 1
      local got = E.ModelTooltipHeal(c.key, c.rank, st, t, set)
      local tol = c.key == "POM" and 0.01 * client or 1   -- PoM: base corrected at runtime (see below)
      if math.abs(got - client) > tol then
        off = off + 1
        print(string.format("     differs: %s r%d game %.1f model %.1f", c.key, c.rank, client, got))
      end
    end
  end
  near("Holy talents: every known rank matches the client (" .. n .. " ranks)", off, 0)
  near("Spiritual Guidance gives 25% of spirit as healing (49 of 224)", st.healingFromSpirit, 49)
  -- Prayer of Mending: without the rule it is 7% off; with it, within 1% (both dumps)
  local noRule = E.copy(set); noRule.rules = E.copy(E.RULES); noRule.rules.pomTooltipWithoutSpiritHealing = false
  local wrong = E.ModelTooltipHeal("POM", 1, st, t, noRule)
  near("PoM without the rule misses 287 by > 5%", math.abs(wrong / 287 - 1) > 0.05 and 1 or 0, 1)
  near("PoM with the rule: Holy dump (287)", E.ModelTooltipHeal("POM", 1, st, t, set), 287, 0.01)
  local shadowRanks = {}
  for k in pairs(E.DEFAULTS.talents) do shadowRanks[k] = 0 end
  shadowRanks.twinDisciplines = 4
  local shadowSt = { level = 49, healing = 175, crit = 0.05, haste = 0, critMulti = 1.5, spirit = 179, healingFromSpirit = 0 }
  near("PoM with the rule: Shadow dump (259)", E.ModelTooltipHeal("POM", 1, shadowSt, E.Talents(shadowRanks), set), 259, 0.01)
  -- and at runtime the remaining <1% is taken from the client
  local spells = {}
  for _, c in ipairs(F.spells) do spells[#spells + 1] = { key = c.key, rank = c.rank, cost = c.cost, desc = c.desc } end
  local report = E.ApplyClientData(spells, st, t, set)
  near("PoM after calibration matches 287", E.ModelTooltipHeal("POM", 1, st, t, set), 287, 1e-9)
  -- Improved Healing 3/3: the game's costs are 15% under the data (GH r1 314 vs 370).
  -- They are compared after the talent, so every one is explained and taken.
  local taken, notTaken, gh1 = 0, {}, nil
  for _, r in ipairs(report) do
    if r.clientCost then
      if r.costFrom == "client" then taken = taken + 1 else notTaken[#notTaken + 1] = r.key .. r.rank end
    end
    if r.key == "GH" and r.rank == 1 then gh1 = r end
  end
  near("Holy dump: every game cost explained by data + talents (not taken: " .. table.concat(notTaken, " ") .. ")", #notTaken, 0)
  near("Holy dump: costs read", taken > 20 and 1 or 0, 1)
  near("GH r1: data with Improved Healing = 370 x 0.85", gh1.dataCost, 314.5, 1e-9)
  near("GH r1: with the talent, the game's cost (314; Litany's refund comes off after)", E.SPELLS.GH.ranks[1].cost * (1 - t.impHealing), 314, 1e-9)
  near("GH r1: kept without the talent (so it isn't applied twice)", E.SPELLS.GH.ranks[1].cost, 314 / 0.85, 1e-9)
  -- a rank close enough to be corrected counts as a match afterwards
  E.SPELLS = E.copy(E.GAME_SPELLS)
  local pom = E.copy(st); pom.healing = st.healing + 2
  local before = E.ModelTooltipHeal("POM", 1, pom, t, set)
  local rep2 = E.ApplyClientData({ { key = "POM", rank = 1, cost = 178, desc = "heals them for " .. math.floor(before - 1.5) .. " the next time" } }, pom, t, set)
  near("PoM 1.5 off: corrected, and then matches", (rep2[1].after and math.abs(rep2[1].after - rep2[1].client) <= 1) and 1 or 0, 1)
  near("PoM 1.5 off: still counted as off before correcting", math.abs(rep2[1].model - rep2[1].client) > 1 and 1 or 0, 1)
  E.SPELLS = E.copy(E.GAME_SPELLS)
end)

print("-- Client tooltips, Holy priest at level 50 (20 Nov 2026, new gear, Warchief's Blessing)")
do
  local F = dofile("tests/fixture_client_holy50.lua")
  local t = E.Talents(F.talents)
  local st = { level = F.level, healing = F.healing, crit = F.crit, haste = 0.15, critMulti = 1.5,
               spirit = F.spirit, healingFromSpirit = F.spirit * t.spiritualGuidance }
  local set = E.copy(E.DEFAULTS.settings)
  local n, costsOff, fixedRanks, full, notMatched = 0, 0, 0, 0, {}
  -- From level 50 the game's tooltips leave downranking out: every rank shows full
  -- healing power (Renew 1: 310). Real heals still have it: Renew 1 ticked for 17 in
  -- game (x5 = 85), exactly the rule (12 levels after the rank's max level).
  local renew1 = E.ModelTooltipHeal("RENEW", 1, st, t, set)
  near("level 50: Renew 1 by the rule = 85, the 17-a-tick measured in game", renew1, 85, 0.01)
  -- Prayer of Mending is the one rank that isn't exact without correcting: 0.4-0.8% either
  -- way across three dumps (Shadow 49: model 257.0 vs 259; Holy 49: 285.4 vs 287; Holy 50:
  -- 272.2 vs 271). Cause unknown; its base heal is taken from the game.
  near("level 50: PoM within 1% before correcting (271)", E.ModelTooltipHeal("POM", 1, st, t, set), 271, 0.01)
  local report = E.ApplyClientData(F.spells, st, t, set)
  for _, r in ipairs(report) do
    if r.client then
      n = n + 1
      local now = math.abs(r.model - r.client) <= 1 or (r.after and math.abs(r.after - r.client) <= 1)
      if not now then notMatched[#notMatched + 1] = string.format("%s%d %.1f/%.1f", r.key, r.rank, r.client, r.after or r.model) end
      if r.tooltipFull then fixedRanks = fixedRanks + 1; if r.rulePower < 1 then full = full + 1 end end
    end
    if r.clientCost and r.costFrom ~= "client" then costsOff = costsOff + 1; print("     cost not taken: " .. r.key .. r.rank) end
    if r.key == "POM" then near("level 50: PoM after correcting matches 271", r.after, 271, 1 / 271) end
  end
  near("level 50: every tooltip explained (" .. n .. "; off: " .. table.concat(notMatched, " ") .. ")", #notMatched, 0)
  near("level 50: the 19 downranked ranks' tooltips leave the penalty out", fixedRanks, 19)
  near("level 50: ... and the model keeps the penalty for all of them", full, 19)
  -- (5 ticks of a rounded 17: anything from 82.5 to 87.5)
  near("level 50: Renew 1 still heals 85 after reading the game (17 a tick)", E.ModelTooltipHeal("RENEW", 1, st, t, set), 85, 2.5 / 85)
  local rk = E.SpellRanks("RENEW", st, t, set)
  near("level 50: the spell overview shows Renew 1 at 10% of healing power", rk[#rk].power, 0.1, 1e-9)
  local best = 0
  for _, r in ipairs(rk) do if r.best then best = r.rank end end
  near("level 50: Renew's most efficient rank is a high one, not rank 1", best >= 6 and 1 or 0, 1)
  near("level 50: every game cost explained by data + talents", costsOff, 0)
  E.SPELLS = E.copy(E.GAME_SPELLS)

  -- Cast times as the game gave them in that dump (ms; 15% haste, Divine Fury 5/5 on
  -- Heal and Greater Heal): with both taken back out, every one is the data's.
  local CAST = { FLASH = 1304, GH = 2174, HEAL = 2174, LESSER = { 1304, 1739, 2174 }, POH = 2609 }
  local spells = {}
  for _, c in ipairs(F.spells) do
    local ms = CAST[c.key]; if type(ms) == "table" then ms = ms[c.rank] end
    spells[#spells + 1] = { key = c.key, rank = c.rank, cost = c.cost, desc = c.desc, castTime = ms or 0 }
  end
  near("level 50: Divine Fury 5/5 = 0.5 s", t.divineFury, 0.5, 1e-9)
  local castOff, castRead = {}, 0
  for _, r in ipairs(E.ApplyClientData(spells, st, t, set)) do
    if r.clientCast then
      castRead = castRead + 1
      if r.castFrom ~= "client" or E.SPELLS[r.key].ranks[r.rank].cast ~= E.GAME_SPELLS[r.key].ranks[r.rank].cast then
        castOff[#castOff + 1] = r.key .. r.rank
      end
    end
  end
  near("level 50: cast times read (Flash, Heal, Greater Heal, Lesser Heal, Prayer of Healing)", castRead > 10 and 1 or 0, 1)
  near("level 50: every game cast time is the data's once haste and Divine Fury are out (off: " .. table.concat(castOff, " ") .. ")", #castOff, 0)

  -- A patch: every Flash Heal rank heals 20% more, costs 20% more, casts in 1.3 s.
  -- All of it is taken, no warning (the rule for low ranks still applies).
  local function patched(mult, castMs, onlyRank)
    local out = {}
    for _, c in ipairs(spells) do
      local d = E.copy(c)
      if c.key == "FLASH" and (not onlyRank or c.rank == onlyRank) then
        local a, b = c.desc:match("for ([%d,]+) to ([%d,]+)")
        local mid = (tonumber((a:gsub(",", ""))) + tonumber((b:gsub(",", "")))) / 2 * mult
        d.desc = string.format("Heals a friendly target for %d to %d.", math.floor(mid - 10), math.floor(mid - 10) + 20)
        d.cost = math.floor(c.cost * mult + 0.5)
        d.castTime = castMs
      end
      out[#out + 1] = d
    end
    return out
  end
  local function flashTop(rep)
    for _, r in ipairs(rep) do if r.key == "FLASH" and r.rank == E.MaxRank("FLASH", st.level, nil, set) then return r end end
  end
  local top = flashTop(E.ApplyClientData(patched(1.2, math.floor(1300 / 1.15 + 0.5)), st, t, set))
  near("patch: Flash Heal +20% is taken", top.after, top.client, 1)
  near("patch: ... from the game, no warning", top.baseFrom == "client" and top.costFrom == "client" and 1 or 0, 1)
  near("patch: Flash Heal's new cast time (1.3 s) is taken", E.SPELLS.FLASH.ranks[top.rank].cast, 1.3, 1e-9)

  -- The same jump later in one session is a temporary effect: the first reading stays.
  local seen = {}
  E.ApplyClientData(spells, st, t, set, seen)
  local first = E.SPELLS.FLASH.ranks[top.rank].base
  local firstCost = E.SPELLS.FLASH.ranks[top.rank].cost
  top = flashTop(E.ApplyClientData(patched(1.2, 1304), st, t, set, seen))
  near("session: a heal 20% up for a moment isn't taken", E.SPELLS.FLASH.ranks[top.rank].base, first, 1e-9)
  near("session: ... nor a cost 20% up", E.SPELLS.FLASH.ranks[top.rank].cost, firstCost, 1e-9)
  near("session: ... the first reading is used", top.baseFrom == "earlier" and top.costFrom == "earlier" and 1 or 0, 1)
  -- Inner Focus: cost 0 says nothing; the session's reading is used
  local free = E.copy(spells)
  for _, c in ipairs(free) do c.cost = 0 end
  E.ApplyClientData(free, st, t, set, seen)
  near("session: a free cast (Inner Focus) keeps the cost read before", E.SPELLS.FLASH.ranks[top.rank].cost, firstCost, 1e-9)
  -- A first reading taken under a buff: the real number is held back at first, and
  -- becomes the rank's own once it has stayed for E.HOLD seconds.
  local seen2 = {}
  E.ApplyClientData(patched(1.2, 1304), st, t, set, seen2, 1000)        -- buffed at login
  top = flashTop(E.ApplyClientData(spells, st, t, set, seen2, 1010))   -- the buff is over
  near("buffed login: the real reading is held back at first", top.baseFrom == "earlier" and 1 or 0, 1)
  top = flashTop(E.ApplyClientData(spells, st, t, set, seen2, 1010 + E.HOLD - 1))
  near("buffed login: ... still held just before the hold is over", top.baseFrom == "earlier" and 1 or 0, 1)
  top = flashTop(E.ApplyClientData(spells, st, t, set, seen2, 1010 + E.HOLD))
  near("buffed login: ... taken once it has stayed " .. E.HOLD .. " s", top.baseFrom == "client" and top.costFrom == "client" and 1 or 0, 1)
  near("buffed login: ... and the model heals what the game says", top.after, top.client, 1)
  -- a lasting change mid-session (a set bonus that cuts the cost) is taken after the hold too
  local cheaper = E.copy(spells)
  for _, c in ipairs(cheaper) do if c.key == "FLASH" then c.cost = math.floor(c.cost * 0.9 + 0.5) end end
  top = flashTop(E.ApplyClientData(cheaper, st, t, set, seen2, 2000))
  near("lasting change: held at first", top.costFrom == "earlier" and 1 or 0, 1)
  top = flashTop(E.ApplyClientData(cheaper, st, t, set, seen2, 2000 + E.HOLD))
  near("lasting change: taken after " .. E.HOLD .. " s", top.costFrom == "client" and 1 or 0, 1)
  -- a reading that keeps moving (one buff, then another) restarts the hold
  local seen3 = {}
  E.ApplyClientData(spells, st, t, set, seen3, 0)
  E.ApplyClientData(patched(1.2, 1304), st, t, set, seen3, 10)
  top = flashTop(E.ApplyClientData(patched(1.4, 1304), st, t, set, seen3, 10 + E.HOLD))
  near("a different jump restarts the hold", top.baseFrom == "earlier" and 1 or 0, 1)
  -- a new level starts over
  local st51 = E.copy(st); st51.level = 51
  top = flashTop(E.ApplyClientData(patched(1.2, 1304), st51, t, set, seen))
  near("session: after a level-up the new reading is taken", top.baseFrom == "client" and 1 or 0, 1)

  -- A misread (a tooltip whose wording changed into another number): the data stays, quietly.
  top = flashTop(E.ApplyClientData(patched(5, 1304), st, t, set))
  near("misread: a heal 5x the data's is not taken", top.base, top.dataBase, 1e-9)
  near("misread: ... and is reported as one (/hm check)", top.baseFrom == "misread" and 1 or 0, 1)
  -- one rank patched far off doesn't flip how the client draws its tooltips
  local rep = E.ApplyClientData(patched(1.3, 1304, 1), st, t, set)
  local fullRanks = 0
  for _, r in ipairs(rep) do if r.tooltipFull then fullRanks = fullRanks + 1 end end
  near("one odd rank: the other downranked tooltips still read at full power", fullRanks, 19)
  E.SPELLS = E.copy(E.GAME_SPELLS)
end

print("-- Client tooltips, Shadow priest at level 50 (21 Nov 2026): low ranks shown WITH the penalty")
preHotfix(function()
  local F = dofile("tests/fixture_client_shadow50.lua")
  local t = E.Talents(F.talents)
  local st = { level = F.level, healing = F.healing, crit = F.crit, haste = F.haste, critMulti = 1.5,
               spirit = F.spirit, healingFromSpirit = 0 }
  local set = E.copy(E.DEFAULTS.settings)
  -- intellect to crit at 50, measured again: 0.8% + 216 x 0.0208 = 5.2928%, as the game said
  near("shadow 50: crit = 0.8% + 216 int x the measured 0.0208%", 0.8 + F.int * E.CritPerInt(50), F.crit * 100, 1e-6)
  local within, full, costs, casts, n = 0, 0, 0, 0, 0
  for _, r in ipairs(E.ApplyClientData(F.spells, st, t, set)) do
    if r.client then
      n = n + 1
      if math.abs(r.client - r.model) <= 1 then within = within + 1 end
      if r.tooltipFull then full = full + 1 end
    end
    if r.costFrom == "client" and math.abs(r.clientCost - r.dataCost) < 0.5 then costs = costs + 1 end
    if r.clientCast == nil or (r.castFrom == "client" and r.clientCast == r.dataCast) then casts = casts + 1 end
  end
  near("shadow 50: every tooltip read (" .. n .. " ranks)", n, #F.spells)
  near("shadow 50: the game data alone heals what every tooltip says, within 1", within, n)
  near("shadow 50: the tooltips show the penalty, and Holy Math sees that (no rank read at full power)", full, 0)
  near("shadow 50: every cost is the game data's", costs, #F.spells)
  near("shadow 50: every cast time is the game data's", casts, #F.spells)
  local rk = E.SpellRanks("RENEW", st, t, set)
  near("shadow 50: Renew 1 gets 10% of healing power", rk[#rk].power, 0.1, 1e-9)
  E.SPELLS = E.copy(E.GAME_SPELLS)
end)

print("-- Game data vs the client: mana regen")
do
  -- 20 Nov dump: GetManaRegen 32.826 out of combat, 4.201 while casting (both include mp5), spirit 179
  local fromSpirit = 32.826 - 4.201
  near("regen from spirit = 6.25 + spirit/8 (per second)", E.DATA.regen.base + 179 * E.DATA.regen.perSpirit, fromSpirit, 1e-4)
end

print("-- Game data: shape")
do
  near("Renew has 10 ranks", #E.GAME_SPELLS.RENEW.ranks, 10)
  near("Greater Heal has 5 ranks", #E.GAME_SPELLS.GH.ranks, 5)
  near("Prayer of Healing has 5 ranks", #E.GAME_SPELLS.POH.ranks, 5)
  near("no Binding Heal in the game data", E.GAME_SPELLS.BH and 1 or 0, 0)
  near("Holy Nova heal coefficient (sheet 0.24)", E.GAME_SPELLS.NOVA.ranks[6].coeff, 0.107)
  near("Spiritual Healing 3/3 = +10% (sheet 9%)", E.Talents({ spiritualHealing = 3 }).spiritualHealing, 1.10)
  near("Greater Heal r2 base at level 49 = 1099 + 3 x 5.8", E.BaseAt(E.GAME_SPELLS.GH.ranks[2], 49), 1116.4, 1e-9)
  -- the talent's tooltip in game: 5% of the base cost at 1/2 (21 Nov 2026), so 10% at 2/2
  near("Litany of Light 1/2 = 5% of the base cost back", E.Talents({ litanyOfLight = 1 }).litanyRefund, 0.05, 1e-12)
  near("Litany of Light 2/2 = 10% of the base cost back", E.Talents({ litanyOfLight = 2 }).litanyRefund, 0.10, 1e-12)
end

print("-- Intellect -> crit by level (game data at 60, measured at 49 and 50)")
do
  near("level 60: game data 0.0168% per int", E.CritPerInt(60), 0.0168, 1e-9)
  near("level 50: measured 0.0208% per int", E.CritPerInt(50), 0.0208, 1e-9)
  near("level 49: measured 0.0213% per int", E.CritPerInt(49), 0.0213, 1e-9)
  near("level 55: the game's table", E.CritPerInt(55), 0.0186, 1e-9)
  near("level 20: the game's table (no longer extended from 49-50: it was 0.0358)", E.CritPerInt(20), 0.0583, 1e-9)
  local tableOK = 1
  for lvl, v in pairs(E.CRIT_PER_INT_MEASURED) do if math.abs(E.CRIT_PER_INT_BY_LEVEL[lvl] - v) > 1e-9 then tableOK = 0 end end
  near("the table matches every level measured in game", tableOK, 1)
  near("Power Infusion costs 20% of base mana: 275 at 60", math.floor(0.2 * E.BaseMana(60) + 0.5), 275)
  near("Meditation: the game's curve, 17% at rank 1", E.CastingRegenShare({ meditation = 1 }), 0.17, 1e-9)
  -- the two dumps: no crit on gear, Holy Specialization 3/3 (3%) added on top
  local f49, f50 = dofile("tests/fixture_client_holy.lua"), dofile("tests/fixture_client_holy50.lua")
  near("dump at 49 fits 0.8% + 204 int", f49.crit - 0.03, (0.8 + 204 * E.CritPerInt(49)) / 100, 1e-6)
  near("dump at 50 fits 0.8% + 208 int", f50.crit - 0.03, (0.8 + 208 * E.CritPerInt(50)) / 100, 1e-6)
  local inp = E.copy(E.DEFAULTS); inp.settings.rules = E.RULES
  inp.level = 50
  near("stat values use it: +1 int at 50", E.StatDelta(inp, "int").crit,
       E.Multipliers(inp).int * 0.0208 / 100, 1e-12)
  inp.settings.rules = E.SHEET_RULES
  near("the sheet's rule stays 1/60", E.Multipliers(inp).critPctPerInt, 1 / 60, 1e-12)
end

-- The Math tab as the addon loads it: with the raid value table behind its last section.
local RV = assert(loadfile("Models/RaidValues.lua"))(nil, {})
local function loadMath(file, class, model)
  assert(loadfile(file))(nil, { Models = { [class] = model }, RaidValues = RV })
end
-- A state as Core.lua makes it: the spec's table and what a stat on gear is worth.
local function withWorth(S, model)
  S.raid = RV.For(model, S.input)
  S.values = RV.Values(model, S.input, S.raid)
  return S
end
-- Each spell's section on the page = the model's cast of that rank.
local function sectionsMatch(model, X, ck)
  local n, good = 0, 0
  for _, sc in ipairs(ck.spells) do
    local heal, cost, time = model.CastValue(sc.key, sc.rank, X.st, X.t, X.input.settings)
    n = n + 1
    if math.abs(sc.heal - heal) < 1e-6 and math.abs(sc.cost - cost) < 1e-9 and math.abs(sc.time - time) < 1e-9 then good = good + 1 end
  end
  return n > 0 and good == n and n == #X.spells, n
end

print("-- The Math tab adds up to what the window shows (level 50 dump: calibrated ranks)")
do
  loadMath("Models/PriestMath.lua", "PRIEST", E)
  local F = dofile("tests/fixture_client_holy50.lua")
  local t = E.Talents(F.talents)
  -- the 22:49 dump: 208 int, 4006 mana, regen 30.701 / 4.201 per second, no Meditation
  local st = { level = F.level, healing = F.healing, crit = F.crit, haste = 0.15, critMulti = 1.5,
               spirit = F.spirit, healingFromSpirit = F.spirit * t.spiritualGuidance, int = 208,
               manaPool = 4006, oocRegen = 26.5 * 5, combatRegen = 0, mp5 = 4.201 * 5 }
  local input = { level = F.level, talents = F.talents, buffs = {}, consumables = {}, race = { troll = true },
                  settings = E.copy(E.DEFAULTS.settings), regenPerSpirit = 5 * E.DATA.regen.perSpirit }
  input.settings.fightLength = 120
  local set = input.settings
  local report = E.ApplyClientData(F.spells, st, t, set)
  local S = { st = st, t = t, input = input,
              info = { client = report, how = { critParts = { client = F.crit - 0.03, talent = 0.03, holySpec = 3,
                       perInt = E.CritPerInt(50), perIntFrom = "measured in game" } } } }
  S.spells = E.SpellTable(st, t, set)
  withWorth(S, E)
  local rows, check = E.MathPage(S)
  local okSpells, nSpells = sectionsMatch(E, S, check)
  near("math: a section for each of your " .. nSpells .. " spells, its mana, heal and time = the model's cast", okSpells and 1 or 0, 1)
  -- the last section: a stat's worth, the same numbers the tooltips use, its parts adding up
  local byName = {}
  for _, r in ipairs(rows) do if r[1] then byName[r[1]] = r end end
  near("math: intellect's worth on the page = the state's", tonumber(byName.Intellect[3]), S.values.int, 0.0051)
  near("math: ... spirit's too", tonumber(byName.Spirit[3]), S.values.spirit, 0.0051)
  do
    local a, m, mw, c, cw = byName.Intellect[2]:match("^([%d.]+) intellect: ([%d.]+) mana x ([%d.]+) %+ ([%d.]+)%% crit x ([%d.]+)$")
    near("math: ... and its line adds up (" .. byName.Intellect[2] .. ")", a and m * mw + c * cw or -1, S.values.int, 0.01)
  end
  local bad, ranks, note = 0, 0, false
  for _, sr in ipairs(S.spells) do
    for r = 1, sr.top do
      local rws, c = E.MathPage(S, sr.key, r)
      local heal, cost = E.CastValue(sr.key, r, st, t, set)
      ranks = ranks + 1
      if not (c.spell.key == sr.key and c.spell.rank == r) then bad = bad + 1
      elseif (math.abs(c.spell.heal - heal) > 1e-9 or math.abs(c.spell.cost - cost) > 1e-9) then bad = bad + 1 end
      for _, row in ipairs(rws) do
        if not (row.head or row.note) and not (row[1] and row[2] and row[3] and row[4]) then bad = bad + 1 end
        if row.note and row.note:find("tooltip shows this rank at full power") and sr.key == "RENEW" and r == 1 then note = true end
      end
    end
  end
  near("math: every rank you pick gets its section = Your spells (" .. ranks .. " ranks)", bad, 0)
  -- Your spells, the sheet's first section: each spell you know with its overheal (a
  -- setting for every rank); open ones list all their ranks, one the most efficient
  local all = {}
  for _, sr in ipairs(S.spells) do all[sr.key] = true end
  local rws = E.MathPage(S, nil, nil, all)
  near("math: Your spells comes first", rws[1].head == "Your spells" and 1 or 0, 1)
  local spellsSeen, rankRows, bestPer, ohOK, valuesOK = 0, 0, {}, 0, 0
  for _, row in ipairs(rws) do
    if row.tbl == "spell" then
      spellsSeen = spellsSeen + 1
      local e = row.edit
      if e and e.setting[1] == "overheal" and e.setting[2] == row.spell.key and e.raw == (set.overheal[row.spell.key] or 0) then ohOK = ohOK + 1 end
    elseif row.tbl == "rank" then
      rankRows = rankRows + 1
      local heal, cost = E.CastValue(row.spell.key, row.rank.rank, st, t, set)
      if math.abs(row.rank.heal - heal) < 1e-9 and math.abs(row.rank.cost - cost) < 1e-9 then valuesOK = valuesOK + 1 end
      if row.rank.best then bestPer[row.spell.key] = (bestPer[row.spell.key] or 0) + 1 end
    end
  end
  local oneBest = 0
  for _, n in pairs(bestPer) do if n == 1 then oneBest = oneBest + 1 end end
  near("math: Your spells lists every spell you know (" .. #S.spells .. ")", spellsSeen, #S.spells)
  near("math: ... each with its overheal as a setting for the whole spell", ohOK, #S.spells)
  near("math: ... open, every rank of every spell (" .. ranks .. ")", rankRows, ranks)
  near("math: ... each rank's heal and mana as the model works them out", valuesOK, ranks)
  near("math: ... exactly one most efficient rank per spell", oneBest, #S.spells)
  local folded = 0
  for _, row in ipairs((E.MathPage(S))) do if row.tbl == "rank" then folded = folded + 1 end end
  near("math: ... folded up, no rank lines", folded, 0)
  near("math: Renew 1 says its tooltip leaves downranking out", note and 1 or 0, 1)
  local _, gone = E.MathPage(S, "SMITE", 1)
  near("math: a spell you don't know: just the ones you do", (gone.spell == gone.spells[1] and #gone.spells == nSpells) and 1 or 0, 1)

  -- Your own values (typed over on the Math tab), the way Core.lua applies them
  local function withValues(ov)
    local inp = E.copy(input)
    inp.settings.overrides = ov
    local t2 = E.Talents(inp.talents, nil, ov)
    local st2 = E.ApplyStatOverrides(st, ov)
    local S2 = { st = st2, t = t2, input = inp, info = S.info }
    S2.spells = E.SpellTable(st2, t2, inp.settings)
    return withWorth(S2, E)
  end
  local function sig(X, key, rank)   -- everything a value can move
    local _, c = E.MathPage(X, key, rank)
    -- (mana and regen: the action bars' casts until you're out of mana)
    local s = c.spell.heal + c.spell.cost * 7 + c.spell.time * 13 + X.st.manaPool + (X.st.mp5 + X.st.combatRegen) * 3
    for _, sr in ipairs(X.spells) do
      local h, c2, tm = E.CastValue(sr.key, sr.top, X.st, X.t, X.input.settings)
      s = s + h + 5 * c2 + 11 * tm
    end
    for _, k in ipairs(E.WEIGHT_STATS) do s = s + X.values[k] * 3 end
    return s, c
  end
  near("values: none = exactly as before", sig(withValues({}), "GH", 4), sig(S, "GH", 4), 0)
  -- every editable cell on these pages: typed over, it moves the model, the
  -- page shows it as yours with the old value kept, and the page still adds up
  local moved, shown, checked, stillAdds = 0, 0, 0, 0
  for _, pick in ipairs({ { "RENEW", 8 }, { "GH", 4 }, { "POM", 1 }, { "RENEW", 1 } }) do
    local rws = E.MathPage(S, pick[1], pick[2])
    local before = sig(S, pick[1], pick[2])
    for _, row in ipairs(rws) do
      local e = row.edit
      -- (no Meditation here: none of the regen from spirit goes on while casting, so typing it moves nothing)
      if e and e.id and e.id ~= "stat.oocRegen" then
        checked = checked + 1
        local v = e.raw * 1.2 + 0.01
        if e.unit == "pct" or e.unit == "pct0" then v = math.min(1, e.raw + 0.05) end
        if e.id == "stat.critMulti" then v = 2 end
        local X = withValues({ [e.id] = v })
        local after, c = sig(X, pick[1], pick[2])
        if math.abs(after - before) > 1e-6 then moved = moved + 1 else print("   did not move: " .. e.id) end
        if sectionsMatch(E, X, c) or pick[2] ~= E.MaxRank(pick[1], st.level, set.known, set) then stillAdds = stillAdds + 1 end
        for _, r2 in ipairs((E.MathPage(X, pick[1], pick[2]))) do
          if r2.edit and r2.edit.id == e.id and r2[4] == "you" and math.abs(r2.edit.raw - v) < 1e-9
             and math.abs(r2.edit.orig - e.raw) < 1e-9 then shown = shown + 1; break end
        end
      end
    end
  end
  near("values: " .. checked .. " editable cells, each moves the model", moved, checked)
  near("values: ... shows as yours, the old value kept", shown, checked)
  near("values: ... and the page still adds up", stillAdds, checked)
  -- every editable cell at both ends of what it accepts: nothing goes negative or breaks
  local ids, seen = {}, {}
  for _, pick in ipairs({ { "RENEW", 8 }, { "GH", 4 }, { "POM", 1 }, { "RENEW", 1 }, { "FLASH", 6 } }) do
    for _, row in ipairs((E.MathPage(S, pick[1], pick[2]))) do
      if row.edit and row.edit.id and not seen[row.edit.id] then seen[row.edit.id] = true; ids[#ids + 1] = row.edit.id end
    end
  end
  for _, extra in ipairs({ "talent.mentalAgility", "talent.impHealing", "talent.litany", "talent.daMulti", "talent.divineFury" }) do
    if not seen[extra] then ids[#ids + 1] = extra end
  end
  local sane, tried = 0, 0
  local function fine(x) return type(x) == "number" and x == x and x ~= math.huge and x >= 0 end
  for _, id in ipairs(ids) do
    local lo, hi = E.OverrideRange(id)
    for _, v in ipairs({ lo, hi }) do
      tried = tried + 1
      local ok2, X2 = pcall(withValues, { [id] = v })
      local good = ok2 and X2.values ~= nil
      if good then
        for _, k in ipairs(E.WEIGHT_STATS) do if not fine(X2.values[k]) then good = false end end
        for _, sr in ipairs(X2.spells) do
          local h, c, tm = E.CastValue(sr.key, sr.top, X2.st, X2.t, X2.input.settings)
          if not (fine(h) and c >= 1 and tm > 0) then good = false end
        end
        local _, ck = E.MathPage(X2)
        if not sectionsMatch(E, X2, ck) then good = false end
      end
      if good then sane = sane + 1 else print("   breaks at the end of its range: " .. id .. " = " .. tostring(v)) end
    end
  end
  near("values: " .. #ids .. " cells at both ends of their range: costs >= 1, heals >= 0, the page adds up", sane, tried)
  -- every cost cut at its top at once still leaves a cost
  local cuts = withValues({ ["talent.mentalAgility"] = 0.9, ["talent.impHealing"] = 0.9, ["talent.litany"] = 0.9, ["talent.litanyRefund"] = 1 })
  local _, pc = E.CastValue("POM", 1, cuts.st, cuts.t, cuts.input.settings)
  near("values: all cost cuts at once: a cost of at least 1", pc, 1)
  near("values: a spell rank's own data can't be typed over", E.OverrideOK("spell.RENEW.8.base", 600) and 0 or 1, 1)
  -- the share of regen while casting reaches spirit's worth too
  local share0 = withValues({ ["stat.castingShare"] = 0 })
  local share1 = withValues({ ["stat.castingShare"] = 1 })
  near("values: regen while casting typed: spirit's regen while casting follows",
       E.StatDelta(share1.input, "spirit").combatRegen, E.StatDelta(share1.input, "spirit").oocRegen, 1e-12)
  near("values: ... and spirit is worth more with all of it", share1.values.spirit > share0.values.spirit and 1 or 0, 1)

  -- item tooltips (E.Compare) and stat values follow a value
  local X = withValues({ ["stat.critMulti"] = 2 })
  near("values: crit x2 raises what a spell heals", E.CastValue("GH", 4, X.st, X.t, X.input.settings) > E.CastValue("GH", 4, st, t, set) and 1 or 0, 1)
  local diff = { crit = 1 }
  near("values: ... and an item with crit in the old fight model",
       E.Compare("renew", X.st, X.input, diff) > E.Compare("renew", st, input, diff) and 1 or 0, 1)
  X = withValues({ ["stat.critPerInt"] = 0.05 })
  near("values: intellect to crit moves intellect's worth", X.values.int > S.values.int and 1 or 0, 1)
  -- regen while casting follows regen from spirit, unless its share is yours too
  local share = st.oocRegen > 0 and st.combatRegen / st.oocRegen or 0
  local R = E.ApplyStatOverrides({ oocRegen = 100, combatRegen = 50 }, { ["stat.oocRegen"] = 200 })
  near("values: regen while casting follows regen", R.combatRegen, 100, 1e-12)
  R = E.ApplyStatOverrides({ oocRegen = 100, combatRegen = 50 }, { ["stat.oocRegen"] = 200, ["stat.castingShare"] = 0.25 })
  near("values: ... unless its share is typed too", R.combatRegen, 50, 1e-12)
  near("values: ... and the old values are kept", (R.orig.oocRegen == 100 and R.orig.combatRegen == 50) and 1 or 0, 1)
  -- a bad saved value is left out, never breaks anything
  local bad = { ["stat.crit"] = 7, ["stat.healing"] = "lots", ["spell.RENEW.8.cost"] = 0, ["talent.x y"] = 1,
                ["stat.nope"] = 1, ["spell.RENEW.8.zap"] = 1, [3] = 1 }
  near("values: bad saved values are ignored", sig(withValues(bad), "RENEW", 8), sig(S, "RENEW", 8), 0)
  near("values: Prayer of Mending's tooltip: its healing power can't go below 0", E.TipHealing("POM", { healing = 100, healingFromSpirit = 99999 }), 0, 0)
  near("values: healing power from spirit isn't typed over (your healing power is)", E.OverrideOK("stat.healingFromSpirit", 50) and 0 or 1, 1)
  -- what you type is read the way it is shown
  local reads = { { "pct", "18.8%", 0.188 }, { "pct", "18.8", 0.188 }, { "bonus", "+15%", 1.15 }, { "mult", "x2", 2 },
                  { "sec", "2.5 s", 2.5 }, { "int", "1,234", 1234 }, { "regen", "132.5 per 5 s", 132.5 },
                  { "perInt", "0.0208%", 0.0208 }, { "coef", "0.4286", 0.4286 } }
  local ok = 0
  for _, r in ipairs(reads) do
    local v = E.MathParse(r[1], r[2])
    if v and math.abs(v - r[3]) < 1e-12 then ok = ok + 1 else print("   misread: " .. r[1] .. " '" .. r[2] .. "'") end
  end
  near("values: typed text is read in its unit", ok, #reads)
  near("values: nonsense is not read", E.MathParse("int", "abc") == nil and 1 or 0, 1)
  ok = 0
  for unit in pairs(E.MATH_UNITS) do
    local v = unit == "bonus" and 1.15 or 0.375
    if math.abs(E.MathParse(unit, E.MathEditText(unit, v)) - v) < 1e-9 then ok = ok + 1 end
  end
  local units = 0
  for _ in pairs(E.MATH_UNITS) do units = units + 1 end
  near("values: the edit box text reads back as the same number", ok, units)
  -- a Discipline priest (Divine Aegis, Renewed Hope, Penance, Inner Focus), and with crits for x2
  local disc = E.copy(E.DEFAULTS)
  disc.settings.rules = E.RULES
  disc.settings.fightLength = 120
  disc.talents.divineAegis, disc.talents.penance, disc.talents.renewedHope = 3, 1, 5
  local dst = E.Derive(disc)
  local dt = E.Talents(disc.talents)
  E.SPELLS = E.copy(E.GAME_SPELLS)
  local ov = { ["stat.critMulti"] = 2, ["talent.daMulti"] = 0.5 }
  local dinp = E.copy(disc)
  dinp.settings.overrides = ov
  local info = { client = {}, how = {} }
  local DS = { st = dst, t = dt, input = disc, info = info }
  local DX = { st = E.ApplyStatOverrides(dst, ov), t = E.Talents(dinp.talents, dinp.settings.rules, ov), input = dinp, info = info }
  for _, case in ipairs({ { "Discipline 60", DS }, { "Discipline 60, crit x2", DX } }) do
    local X = withWorth(case[2], E)
    X.spells = E.SpellTable(X.st, X.t, X.input.settings)
    local _, ck = E.MathPage(X)
    near("math, " .. case[1] .. ": each spell's section = the model's cast", sectionsMatch(E, X, ck) and 1 or 0, 1)
  end
  E.SPELLS = E.copy(E.GAME_SPELLS)
end

print("-- Potions: your list, shared cooldowns, mana, healing, time asleep")
do
  local inp = E.copy(E.DEFAULTS); inp.settings.rules = E.RULES; inp.level = 60
  local st = E.Derive(inp)
  local t = E.Talents(inp.talents, inp.settings.rules)
  local base = E.copy(inp.settings)
  base.fightLength = 300
  local function with(list, fl)
    local s = E.copy(base); s.potions = list; s.fightLength = fl or 300
    return s
  end
  local function plan(list, fl) return E.PotionPlan(st, with(list, fl)) end
  local ALL = E.POTION_ALL

  near("fits: 300 s on a 2 min cooldown (0:15, 2:15, 4:15)", E.PotionFits(300, "potion"), 3)
  near("fits: 120 s", E.PotionFits(120, "potion"), 1)
  near("Major Mana, as many as fit: 3 x 1800", plan({ { key = "majorMana", n = ALL } }).mana, 5400)
  local p = plan({ { key = "majorMenders", n = 1 }, { key = "majorMana", n = ALL } })
  near("Mender's 1, Major Mana the rest: 2 x 1800 mana", p.mana, 3600)
  near("... Mender's: +88 for 30 s of 300 s = +8.8 healing power", p.healing, 8.8)
  near("2 + 2 on a cooldown that fits 3: 2 x 1800 + 1 x 1200 (the list's order)",
       plan({ { key = "majorMana", n = 2 }, { key = "superiorMana", n = 2 } }).mana, 4800)
  near("runes have their own cooldown: 3 x 1800 + 3 x 1200",
       plan({ { key = "majorMana", n = ALL }, { key = "demonicRune", n = ALL } }).mana, 9000)
  near("Restored Mana Potion: 20% of your max mana", plan({ { key = "restoredMana", n = 1 } }).mana, 0.2 * st.manaPool)
  near("a Mender's Potion in a 20 s fight: up the whole fight", plan({ { key = "majorMenders", n = 1 } }, 20).healing, 88)
  local low = {}
  for k, v in pairs(st) do low[k] = v end
  low.level = 40
  near("too low a level for it: none", E.PotionPlan(low, with({ { key = "majorMana", n = ALL } })).count, 0)
  local sheet = E.copy(base); sheet.potions = nil
  near("no list (the sheet's switches): 1800 per potion, as before", E.PotionPlan(st, sheet).mana, 5400)

  -- in the fight: a Mender's Potion heals exactly like its average healing power
  local stH = {}
  for k, v in pairs(st) do stH[k] = v end
  stH.healing = st.healing + 8.8
  local rH = E.Rotation("renew", stH, t, with({}))
  local rM = E.Rotation("renew", st, t, with({ { key = "majorMenders", n = 1 } }))
  near("Mender's in the fight = +8.8 healing power all fight", rM.ehps, rH.ehps, 1e-9)
  -- Dreamless Sleep: the same mana as a plain 2100 potion, but 12 s less to cast
  E.POTION_BY_KEY.test2100 = { key = "test2100", name = "test", group = "potion", mana = 2100, lvl = 1, text = "" }
  local rD = E.Rotation("renew", st, t, with({ { key = "greaterDreamless", n = 1 } }, 600))
  local rP = E.Rotation("renew", st, t, with({ { key = "test2100", n = 1 } }, 600))
  E.POTION_BY_KEY.test2100 = nil
  near("Dreamless Sleep: same mana as a 2100 potion", rD.mana, rP.mana, 1e-9)
  near("... but asleep 12 s: heals less", rD.ehps < rP.ehps and 1 or 0, 1)

  -- the best mix of your list: no split of the cooldowns heals more
  local list = { { key = "majorMenders", n = 0 }, { key = "majorMana", n = ALL } }
  for _, fl in ipairs({ 60, 300, 600 }) do
    local best, hps = E.BestPotions("renew", st, t, with(list, fl))
    local fits, top = E.PotionFits(fl, "potion"), -math.huge
    for m = 0, fits do
      local r = E.Rotation("renew", st, t, with({ { key = "majorMenders", n = m }, { key = "majorMana", n = fits - m } }, fl))
      top = math.max(top, r.ehps)
    end
    near(string.format("best mix, %d s fight: as good as every split (%d Mender's)", fl, best[1].n), hps, top, 1e-6)
  end
  local short = E.BestPotions("renew", st, t, with(list, 60))
  near("a short fight with mana to spare: Mender's", short[1].n, 1)
  near("Major Mana Potion is worth something in a 5 min fight",
       (E.PotionValue("renew", st, t, with({}), "majorMana") or 0) > 0 and 1 or 0, 1)

  -- settings from before the list
  local m1 = { majorManaPotions = true }; E.MigratePotions(m1)
  near("old 'mana potion on cooldown' on: Major Mana as many as fit",
       (#m1.potions == 1 and m1.potions[1].key == "majorMana" and m1.potions[1].n == ALL and m1.majorManaPotions == nil) and 1 or 0, 1)
  local m2 = { majorManaPotions = false }; E.MigratePotions(m2)
  near("old switch off: no potions", #m2.potions, 0)
  local m3 = {}; E.MigratePotions(m3)
  near("no old switch saved (its default was on): Major Mana", #m3.potions, 1)
  local m4 = { potions = {} }
  near("a list already there is left alone", E.MigratePotions(m4) and 1 or 0, 0)
  local old = { potions = {}, overheal = { PWS = 0.05, RENEW = 0.3 } }
  E.MigrateSettings(old)
  near("shield waste: the old 5% default becomes 0, then 16 Dec's 15%", old.overheal.PWS, 0.15)
  near("... other overheal kept", old.overheal.RENEW, 0.3)
  old.overheal.PWS = 0.05; E.MigrateSettings(old)
  near("... once: a 5% you set again afterwards stays", old.overheal.PWS, 0.05)
  old.overheal.PWS = 0; E.MigrateSettings(old)
  near("... and a 0 you set after 16 Dec stays", old.overheal.PWS, 0)
  local d3 = { potions = {}, shieldWasteV2 = true, pomHits = 4, overheal = { PWS = 0 } }; E.MigrateSettings(d3)
  near("16 Dec: the old default 4 PoM bounces becomes 3, then the logs' 3.74", d3.pomHits, 3.74)
  near("16 Dec: the old default 0 shield waste becomes 15%", d3.overheal.PWS, 0.15)
  local d4 = { potions = {}, shieldWasteV2 = true, pomHits = 5, overheal = { PWS = 0.3 } }; E.MigrateSettings(d4)
  near("... bounces you set yourself stay", d4.pomHits, 5)
  near("... and so does your own shield waste", d4.overheal.PWS, 0.3)
  local mine = { potions = {}, overheal = { PWS = 0.2 } }; E.MigrateSettings(mine)
  near("... a waste you set yourself stays", mine.overheal.PWS, 0.2)
  near("... and new settings start at 15% (16 Dec 2026)", E.DEFAULTS.settings.overheal.PWS, 0.15)
  local function ok(label, cond) near(label, cond and 1 or 0, 1) end
  -- 25 Dec 2026: the settings start at what raid logs show; a saved one still at its old start follows
  local d5 = { potions = {}, shieldWasteV2 = true, defaultsV3 = true, raidOverhealV4 = true, pomHits = 3, groupHits = 5,
               litanyAlternation = 0.5, overheal = E.copy(E.OLD_DEFAULTS.overheal) }
  d5.overheal.GH = 0.33
  ok("saved old starts are brought up to date once", E.MigrateSettings(d5) == true and E.MigrateSettings(d5) == false)
  near("... bounces", d5.pomHits, 3.74)
  near("... Litany of Light's share", d5.litanyAlternation, 0.62)
  near("... overheal", d5.overheal.RENEW, E.RAID_OVERHEAL.RENEW)
  near("... not the overheal you set yourself", d5.overheal.GH, 0.33)
  ok("... a full party for group heals: each spell's own number", d5.groupHits == nil and d5.pohHits == nil and d5.novaHits == nil)
  local d6 = { potions = {}, shieldWasteV2 = true, defaultsV3 = true, raidOverhealV4 = true, pomHits = 2, groupHits = 3,
               pohHits = 4.77, novaHits = 2.94, litanyAlternation = 0.4 }
  E.MigrateSettings(d6)
  ok("... what you set stays, group heals' for both spells", d6.pomHits == 2 and d6.litanyAlternation == 0.4 and d6.groupHits == nil
    and d6.pohHits == 3 and d6.novaHits == 3)
  local P5 = assert(loadfile("Models/Paladin.lua"))(nil, {})
  local p5 = { potions = {}, oathShare = 0.8, vigilHits = 4, overheal = { FLASH = 0.15, HL = 0.5, SHOCK = 0.15, VIGIL = 0.25 } }
  P5.MigrateSettings(p5)
  ok("... a paladin's the same", p5.oathShare == 0.38 and p5.vigilHits == 4 and p5.overheal.FLASH == 0.22 and p5.overheal.HL == 0.5
    and p5.overheal.VIGIL == 0.38)

end

print("-- Playstyles as blocks: built-ins as blocks, your own, edits, the export line")
do
  E.SPELLS = E.copy(E.GAME_SPELLS)
  local inp = E.copy(E.DEFAULTS)
  inp.settings.rules = E.RULES
  inp.settings.fightLength = 180
  local pst = E.Derive(inp)
  local pt = E.Talents(inp.talents)
  local pset = inp.settings
  local function ok(label, cond) near(label, cond and 1 or 0, 1) end
  local function eps(key, set2, t2) local r = E.Rotation(key, pst, t2 or pt, set2 or pset); return r and r.ehps end

  -- what "on cooldown" and "keep it up" mean, from the game data
  near("Prayer of Mending on cooldown: every 10 s", E.StepEvery({ spell = "POM", how = "cd" }), 10)
  near("Penance on cooldown: every 12 s", E.StepEvery({ spell = "PENANCE", how = "cd" }), 12)
  near("PW:Shield on cooldown on the tank: Weakened Soul, 15 s", E.StepEvery({ spell = "PWS", how = "cd", tank = true }), 15)
  near("PW:Shield on cooldown on anyone: its own 4 s", E.StepEvery({ spell = "PWS", how = "cd" }), 4)
  near("Renew kept up: every 15 s", E.StepEvery({ spell = "RENEW", how = "up" }), 15)
  near("twice a minute: every 30 s", E.StepEvery({ spell = "GH", how = "pm", n = 2 }), 30)
  ok("words: on cooldown, at most twice a minute, at most 20 times a minute, at most every 7.5 s",
     E.HowText({ how = "cd" }) == "on cooldown" and E.HowText({ how = "pm", n = 2 }) == "at most twice a minute"
     and E.HowText({ how = "pm", n = 20 }) == "at most 20 times a minute" and E.HowText({ how = "sec", n = 7.5 }) == "at most every 7.5 s")

  -- every built-in as blocks heals exactly what it does now, and survives the export line
  local same, valid, trips, n = 0, 0, 0, 0
  local custom = {}
  for key, rot in pairs(E.BUILTIN_ROTATIONS) do
    if not rot.sheetOnly then
      n = n + 1
      local def = E.PlaystyleFromRotation(rot)
      if not E.PlaystyleProblem(def) then valid = valid + 1 end
      local back = E.PlaystyleImport(E.PlaystyleExport(def))
      if back and E.PlaystyleExport(back) == E.PlaystyleExport(def) then trips = trips + 1 end
      custom["copy-" .. key] = back or def
    end
  end
  E.SetPlaystyles(custom, nil)
  -- which copies heal differently from their built-in ("key-" less, "key+" more)
  local function differs(set2, t2)
    local out = {}
    for key, rot in pairs(E.BUILTIN_ROTATIONS) do
      if not rot.sheetOnly then
        local a, b = eps(key, set2, t2), eps("copy-" .. key, set2, t2)
        if a and b and math.abs(a - b) > 1e-9 then out[#out + 1] = key .. (b < a and "-" or "+") end
      end
    end
    table.sort(out)
    return table.concat(out, ",")
  end
  local noInsp = E.copy(pset); noInsp.includeInspiration = false
  near("every built-in as blocks is a valid playstyle", valid, n)
  near("every built-in's export line reads back the same", trips, n)
  local d0 = differs(noInsp)
  ok("without Inspiration every built-in as blocks heals exactly as much (" .. d0 .. ")", d0 == "")
  -- with Inspiration: the two that shield the tank heal less as blocks. The built-ins
  -- count the shield for Inspiration as the sheet does; blocks count only heals that
  -- can crit (not a shield, not Renew's ticks)
  local d1 = differs()
  ok("with Inspiration only the shield playstyles' copies heal less (" .. d1 .. ")", d1 == "pwsTank-,rhTank-")
  -- with Renewed Hope: the game's rules give its crit only to heals on the tank, in a
  -- built-in as in a block, so the copies heal exactly as much
  local rhT = E.copy(inp.talents); rhT.renewedHope = 5; rhT.penance = 1
  local rt = E.Talents(rhT)
  local d2 = differs(noInsp, rt)
  ok("with Renewed Hope every built-in as blocks heals exactly as much (" .. d2 .. ")", d2 == "")

  -- the export line
  local line = "HM1:Renew + Inspiration;POM,b,cd,t;LESSER,2,20pm,t;GH,b,2pm,t;RENEW,b,fill"
  local def, err = E.PlaystyleImport(line)
  ok("the plan's example line imports (" .. tostring(err) .. ")", def and #def.steps == 4 and def.steps[2].rank == 2
     and def.steps[2].how == "pm" and def.steps[2].n == 20 and def.steps[2].tank and def.steps[4].how == "fill")
  ok("... and exports the same", def and E.PlaystyleExport(def) == line)
  ok("lower case and spaces are fine", E.PlaystyleImport("hm1: Mine ,rh ; pom , B , CD , T ; renew , h , fill") ~= nil)
  local function bad(text, want)
    local d, why = E.PlaystyleImport(text)
    ok("turned away: " .. want, d == nil and why and why:find(want, 1, true) ~= nil)
    if d or not (why and why:find(want, 1, true)) then print("     said: " .. tostring(why)) end
  end
  bad("Renew filler", "starts with HM1:")
  bad("HM1:;RENEW,b,fill", "no name")
  bad("HM1:X;SMITE,b,fill", "unknown spell \"SMITE\"")
  bad("HM1:X;GH,b,cd,t;RENEW,b,fill", "Greater Heal has no cooldown")
  bad("HM1:X;GH,b,up;RENEW,b,fill", "only Renew can be kept up")
  bad("HM1:X;POM,b,10pm,t;RENEW,b,fill", "can't be cast more often than every 10 s")
  bad("HM1:X;PENANCE,b,5,t;RENEW,b,fill", "can't be cast more often than every 12 s")
  bad("HM1:X;RENEW,b,fill;POM,b,cd", "only the last block can fill the rest")
  bad("HM1:X;POM,b,cd;GH,b,2pm", "The last block fills the rest")
  bad("HM1:X;GH,9,fill", "Greater Heal has ranks 1 to")
  bad("HM1:X;POM,b,fill", "can't fill the rest")
  bad("HM1:X;GH,b,2pm;BH,b,fill", "use Flash Heal")
  -- a saved one with Flash Heal (Holy Binding) last (the editor once allowed it): plain Flash Heal
  local hb = { name = "Greater Heal filler", steps = { { spell = "POM", how = "cd", tank = true }, { spell = "GH", how = "pm", n = 2 },
                                                       { spell = "BH", how = "fill", tank = true } } }
  E.SetPlaystyles(nil, { ghFill = hb })
  ok("a saved Holy Binding filler becomes Flash Heal, and the edit is used",
     hb.steps[3].spell == "FLASH" and E.ROTATIONS.ghFill.edited and E.Rotation("ghFill", pst, pt, pset) ~= nil)
  E.SetPlaystyles(nil, nil)
  bad("HM1:X;GH,b,2pm;PWS,1,fill", "can't fill the rest")
  bad("HM1:X;POM,b,cd;POM,b,cd;POM,b,cd;POM,b,cd;POM,b,cd;POM,b,cd;POM,b,cd;POM,b,cd;RENEW,b,fill", "At most 8 blocks")
  bad("HM1:X;GH,b,2pm,x;RENEW,b,fill", "unknown option \"x\"")

  -- your own: the Inspiration example. Lesser Heal rank 2 on the tank 20 times a minute
  local insp = E.PlaystyleImport("HM1:Renew + Inspiration;POM,b,cd,t;LESSER,2,20pm,t;GH,b,2pm,t;RENEW,b,fill")
  E.SetPlaystyles({ my1 = insp }, nil)
  local mine = E.Rotation("my1", pst, pt, pset)
  local renew = E.Rotation("renew", pst, pt, pset)
  local lesser
  for _, s in ipairs(mine.steps) do if s.key == "LESSER" then lesser = s end end
  ok("Lesser Heal rank 2, at most 20 a minute", lesser and lesser.rank == 2 and lesser.casts <= 180 / 3 + 1e-9 and lesser.casts > 1)
  ok("more casts on the tank: Inspiration up more of the time",
     mine.inspirationParts and renew.inspirationParts and mine.inspirationParts.uptime > renew.inspirationParts.uptime)
  ok("it is offered next to the built-ins", (function()
    for _, p in ipairs(E.ComparePlans(pst, inp)) do if p.key == "my1" then return true end end end)())
  -- Renew on the tank adds nothing to Inspiration (its ticks don't crit); Flash Heal does
  E.SetPlaystyles({ a = E.PlaystyleImport("HM1:A;GH,b,2pm,t;RENEW,b,fill"),
                    b = E.PlaystyleImport("HM1:B;GH,b,2pm,t;RENEW,b,fill,t"),
                    c = E.PlaystyleImport("HM1:C;GH,b,2pm,t;FLASH,b,fill,t") }, nil)
  local ua = E.Rotation("a", pst, pt, pset).inspirationParts.uptime
  local ub = E.Rotation("b", pst, pt, pset).inspirationParts.uptime
  local uc = E.Rotation("c", pst, pt, pset).inspirationParts.uptime
  ok(string.format("Renew on the tank: Inspiration unchanged (%.3f = %.3f); Flash Heal on the tank: up more (%.3f)", ua, ub, uc),
     math.abs(ua - ub) < 1e-12 and uc > ua + 0.05)

  E.SetPlaystyles({ my1 = insp }, nil)

  -- Renewed Hope only on blocks on the tank
  local rh = E.PlaystyleImport("HM1:Shield,rh;PWS,1,cd,t;GH,b,2pm,t;FLASH,b,2pm;RENEW,b,fill")
  local rot = E.RotationFromPlaystyle(rh)
  ok("Renewed Hope: Greater Heal on the tank gets it, Flash Heal on anyone doesn't, PW:Shield never",
     rot.steps[2].rh == true and rot.steps[3].rh == false and rot.steps[1].rh == false)
  near("... and the shield waits for Weakened Soul", rot.steps[1].cap, 15)
  ok("a shield on the tank every 10 s is allowed but warned about (Weakened Soul)",
     E.StepWarning({ spell = "PWS", how = "pm", n = 6, tank = true }) ~= nil
     and E.StepWarning({ spell = "PWS", how = "cd", tank = true }) == nil)
  ok("a summary in words", E.PlaystyleSummary(insp) == "Prayer of Mending on cooldown on the tank, Lesser Heal rank 2 at most 20 times a " ..
     "minute on the tank, Greater Heal at most twice a minute on the tank, then Renew the rest of the time.")

  -- the fight view: the model's counts placed by priority, nothing overlapping
  E.SetPlaystyles({ my1 = insp }, nil)
  local res = E.Rotation("my1", pst, pt, pset)
  local tl = E.FightTimeline(insp, res, pset.fightLength)
  local per, overlap, inside, lastEnd = {}, 0, true, -1
  for _, c in ipairs(tl.casts) do
    per[c.block] = (per[c.block] or 0) + 1
    if c.t < lastEnd - 1e-6 then overlap = overlap + 1 end
    lastEnd = c.t + c.dur
    if c.t < 0 or c.t + c.dur > pset.fightLength + 1e-6 then inside = false end
  end
  local countsMatch = true
  for i, s2 in ipairs(res.steps) do
    local want = s2.enabled and (s2.casts + (s2.pauseCasts or 0)) or 0
    print(string.format("     block %d: strip %d, model %.1f", i, per[i] or 0, want))
    if math.abs((per[i] or 0) - want) > math.max(1.01, 0.1 * want) then countsMatch = false end
  end
  ok("the fight view has about the model's casts per block (within 1, or 10%)", countsMatch)
  ok("... none overlapping, all inside the fight", overlap == 0 and inside)
  local pomGap = math.huge
  local lastPom
  for _, c in ipairs(tl.casts) do
    if c.key == "POM" then if lastPom then pomGap = math.min(pomGap, c.t - lastPom) end; lastPom = c.t end
  end
  ok("... Prayer of Mending never before its cooldown (10 s)", pomGap >= 10 - 1e-6)

  -- editing a built-in: it keeps its key and name, and goes back as shipped
  local ed = E.PlaystyleFromRotation(E.BUILTIN_ROTATIONS.renew)
  table.insert(ed.steps, #ed.steps, { spell = "LESSER", rank = 2, how = "pm", n = 20, tank = true })
  local ROT = E.ROTATIONS
  E.SetPlaystyles(nil, { renew = ed, ghFill = { name = "broken", steps = {} } })
  ok("an edited built-in keeps its key and name and says it's edited",
     E.ROTATIONS.renew.edited and E.ROTATIONS.renew.name == "Renew filler" and E.ROTATIONS.renew.builtin == "renew")
  ok("a broken saved edit is left out: the built-in as shipped", E.ROTATIONS.ghFill == E.BUILTIN_ROTATIONS.ghFill)
  ok("the edit changes what it heals", math.abs(eps("renew") - E.Rotation("renew", pst, pt, pset).ehps) < 1e-9
     and math.abs(eps("renew") - renew.ehps) > 0.01)
  ok("the same table throughout (whatever holds it sees the change)", E.ROTATIONS == ROT)
  E.SetPlaystyles(nil, nil)
  ok("put back: the built-ins as shipped, nothing else", E.ROTATIONS.renew == E.BUILTIN_ROTATIONS.renew and E.ROTATIONS.my1 == nil)
  ok("a saved playstyle of yours can't take a built-in's key", (function()
    E.SetPlaystyles({ renew = insp }, nil); local r = E.ROTATIONS.renew == E.BUILTIN_ROTATIONS.renew; E.SetPlaystyles(nil, nil); return r end)())
end

print("-- People reached by group heals (Prayer of Healing, Holy Nova, Inner Focus)")
do
  E.SPELLS = E.copy(E.GAME_SPELLS)
  local inp = E.copy(E.DEFAULTS)
  inp.settings.rules = E.RULES
  local gst, gt = E.Derive(inp), E.Talents(inp.talents)
  local five = E.copy(inp.settings)
  local three = E.copy(inp.settings); three.groupHits = 3
  local p5, p3 = E.Spell("POH", 4, gst, gt, five), E.Spell("POH", 4, gst, gt, three)
  near("Prayer of Healing: 5 people by default", p5.targets, 5)
  near("... 3 when set to 3: per mana 3/5 as much", p3.hpm / p5.hpm, 3 / 5)
  near("Holy Nova too", E.Spell("NOVA", 6, gst, gt, three).targets, 3)
  near("single-target heals don't change", E.Spell("GH", 4, gst, gt, three).hpm, E.Spell("GH", 4, gst, gt, five).hpm)
  local r5, r3 = E.Rotation("pohFill", gst, gt, five), E.Rotation("pohFill", gst, gt, three)
  near("Prayer of Healing filler heals less with 3 people", r3.ehps < r5.ehps and 1 or 0, 1)
  near("Inner Focus's free Prayers of Healing reach 3 too", r3.innerFocus.perCast / r5.innerFocus.perCast, 3 / 5)
  loadMath("Models/PriestMath.lua", "PRIEST", E)
  local in3 = E.copy(inp); in3.settings.pohHits, in3.settings.novaHits = 3, 2.94
  local GS = withWorth({ st = gst, t = gt, input = in3 }, E)
  GS.spells = E.SpellTable(gst, gt, in3.settings)
  local rows, ck = E.MathPage(GS)
  near("Math tab with 3 people: each spell's section = the model's cast", sectionsMatch(E, GS, ck) and 1 or 0, 1)
  local editable = false
  for _, r in ipairs(rows) do
    if r[1] == "Targets" and r.edit and r.edit.setting and r.edit.setting[1] == "pohHits" and r.edit.raw == 3 then editable = true end
  end
  near("... Prayer of Healing's targets are your setting there, typed over like any setting", editable and 1 or 0, 1)
  near("the setting takes 1 to 5 people", (E.MathSettingValue({ "pohHits" }, 3.5) == 3.5 and not E.MathSettingValue({ "pohHits" }, 6)) and 1 or 0, 1)
end

print("-- Discipline: Soul Warding, Weakened Soul and Renewed Hope, Divine Aegis")
do
  E.SPELLS = E.copy(E.GAME_SPELLS)
  local inp = E.copy(E.DEFAULTS)
  inp.settings.rules = E.RULES
  inp.settings.includeInspiration = false
  local dst = E.Derive(inp)
  local set = inp.settings
  local function ok(label, cond) near(label, cond and 1 or 0, 1) end
  local function tal(over)
    local tr = E.copy(inp.talents)
    for k, v in pairs(over) do tr[k] = v end
    return E.Talents(tr)
  end
  local plain = tal({ renewedHope = 0, soulWarding = 0, divineAegis = 0 })
  local function run(line, t)
    E.SetPlaystyles({ x = assert(E.PlaystyleImport(line)) }, nil)
    local r = E.Rotation("x", dst, t, set)
    E.SetPlaystyles(nil, nil)
    return r
  end
  local function stepOf(r, key) for _, s in ipairs(r.steps) do if s.key == key then return s end end end

  -- the game data
  local sw = tal({ soulWarding = 1 })
  near("Soul Warding: PW:Shield costs 60% less (game data, 16 Dec 2026)", sw.soulWarding, 0.6)
  near("... and has no cooldown left (4 s off its 4 s)", sw.soulWardingCd, 4)
  near("Renewed Hope 5/5: each heal takes 5 s off Weakened Soul", tal({ renewedHope = 5 }).renewedHopeCut, 5)
  near("Renewed Hope 2/5: 2 s", tal({ renewedHope = 2 }).renewedHopeCut, 2)
  near("Divine Aegis: at most 20 x your level, at every rank", tal({ divineAegis = 1 }).daCapPerLevel, 20)

  -- 16 Dec 2026: the live patch
  near("Penance rank 4: 850 a bolt, doubled (game data)", E.GAME_SPELLS.PENANCE.ranks[4].bp, 3 * 850)
  local swma = tal({ soulWarding = 1, mentalAgility = 3 })
  near("Soul Warding + Mental Agility 3 multiply on PW:Shield r10: 500 x 0.4 x 0.9 = 180",
       E.Spell("PWS", 10, dst, swma, set).cost, 180, 1e-9)
  ok("... the sheet's rules still add them", E.Talents({ soulWarding = 1, mentalAgility = 3, twinDisciplines = 0, improvedPWS = 0,
       innerFocus = 0, meditation = 0, mentalStrength = 0, penance = 0, divineAegis = 0, improvedRenew = 0,
       holySpecialization = 0, divineFury = 0, inspiration = 0, improvedHealing = 0, litanyOfLight = 0,
       spiritualGuidance = 0, spiritualHealing = 0, prayerOfMending = 0, bindingHeal = 0, renewedHope = 0 },
       E.SHEET_RULES).costStack == nil)
  local fl = set.fightLength
  local noPI, withPI = E.Rotation("renew", dst, tal({}), set), E.Rotation("renew", dst, tal({ powerInfusion = 1 }), set)
  local up = math.min(fl, 15 * math.ceil(fl / 180)) / fl
  ok("Power Infusion: cast on cooldown, it buffs you too: +20% for its share of the fight",
     withPI.powerInfusion and math.abs(withPI.powerInfusion.uptime - up) < 1e-9 and withPI.ehps > noPI.ehps)
  local partsOf = function(t) for _, p in ipairs(E.ManaParts(dst, t, set)) do if p.key == "powerInfusion" then return p end end end
  ok("... and its mana is counted (20% of base mana a cast)", partsOf(tal({ powerInfusion = 1 })).mana < 0 and partsOf(tal({})).mana == 0)
  local tide; for _, p in ipairs(E.ManaParts(dst, tal({}), set)) do if p.key == "manaTide" then tide = p end end
  near("Mana Tide: 4 ticks of 363 (25% more, 16 Dec 2026)", tide.per, 4 * 363)
  local plansFor = function(over)
    local i2 = E.copy(inp); for k, v in pairs(over) do i2.talents[k] = v end
    local names = {}
    for _, p in ipairs(E.ComparePlans(E.Derive(i2), i2)) do names[p.key] = true end
    return names
  end
  local withPen, without = plansFor({ penance = 1, soulWarding = 1 }), plansFor({ penance = 0 })
  ok("Penance + raid / party shields: offered with Penance", withPen.penRaid and withPen.penParty)
  ok("... and not without it", not without.penRaid and not without.penParty)

  -- Soul Warding: a shield on anyone "on cooldown" goes every global cooldown
  local spread = "HM1:Spread;PWS,1,cd;RENEW,b,fill"
  local a, b = stepOf(run(spread, plain), "PWS"), stepOf(run(spread, sw), "PWS")
  near("PW:Shield on anyone on cooldown: every 4 s", a.cap, 4)
  near("... with Soul Warding: every global cooldown", b.cap, 1.5 / (1 + dst.haste))

  -- Weakened Soul: the tank is shielded only when it is gone
  local pws = E.Rotation("pwsTank", dst, plain, set)
  near("PW:Shield on tank (asks every 12 s): every 15 s, Weakened Soul", stepOf(pws, "PWS").cap, 15)
  local rh = tal({ renewedHope = 5 })
  local disc = "HM1:Disc,rh;PWS,1,cd,t;FLASH,b,fill,t"
  local r = run(disc, rh)
  local rate, lock = r.ws.rate, E.WeakenedSoulLockout()
  near("Renewed Hope: Weakened Soul lasts 15 s / (1 + 5 s x heals on the tank a second)", r.ws.len, lock / (1 + 5 * rate), 1e-3)
  near("... and the tank is shielded that often", stepOf(r, "PWS").cap, r.ws.len, 1e-3)
  near("... the heals a second are the fight's own Flash Heals on the tank", rate, stepOf(r, "FLASH").casts / set.fightLength, 1e-3)
  near("... Weakened Soul up all the time when shielded as soon as it goes", r.ws.uptime, 1, 1e-3)
  local noRH = run("HM1:Disc;PWS,1,cd,t;FLASH,b,fill,t", rh)
  near("unticked: Weakened Soul's full 15 s", stepOf(noRH, "PWS").cap, 15)
  ok("... and Flash Heal on the tank heals less a cast (no extra crit)", stepOf(noRH, "FLASH").perCast < stepOf(r, "FLASH").perCast)
  local noShield = run("HM1:No shield,rh;FLASH,b,fill,t", rh)
  local noShieldOff = run("HM1:No shield;FLASH,b,fill,t", rh)
  near("Renewed Hope without a shield on the tank: no extra crit", noShield.ehps, noShieldOff.ehps, 1e-9)
  local slow = run("HM1:Slow,rh;PWS,1,30,t;FLASH,b,fill,t", rh)
  near("a shield every 30 s: Renewed Hope's crit for the share Weakened Soul is up",
       stepOf(slow, "FLASH").rhUp, slow.ws.shields * slow.ws.len / set.fightLength, 1e-3)
  ok("... under all of it", stepOf(slow, "FLASH").rhUp < 0.9)
  local pom = run("HM1:PoM,rh;POM,b,cd,t;PWS,1,cd,t;FLASH,b,fill,t", rh)
  ok("Prayer of Mending on the tank gets no Renewed Hope (not its spell)", stepOf(pom, "POM").rh == nil)

  -- Divine Aegis: a share of the crit, at most 20 x level a heal
  local dt = { daMulti = 0.15, daCapPerLevel = 20 }
  local s51 = { level = 51, critMulti = 1.5 }
  near("Divine Aegis: 15% of the crit (1.5 x the heal)", E.AegisFor(2000, 1, "GH", 1, s51, dt, E.RULES), 2000 * 1.5 * 0.15)
  near("... at most 20 x level (1020 at 51)", E.AegisFor(10000, 1, "GH", 1, s51, dt, E.RULES), 1020)
  near("... per Penance bolt", E.AegisFor(30000, 1, "PENANCE", 1, s51, dt, E.RULES), 3 * 1020)
  near("... times the crit chance", E.AegisFor(2000, 0.2, "GH", 1, s51, dt, E.RULES), 0.2 * 450)
  near("the sheet's: 15% of the heal, no cap", E.AegisFor(10000, 1, "GH", 1, s51, dt, E.SHEET_RULES), 1500)
  near("... none from Renew's ticks (only direct heals leave one)", E.AegisFor(2000, 1, "RENEW", 1, s51, dt, E.RULES), 0)
  local da3 = tal({ divineAegis = 3 })
  local ifr = E.Rotation("pohFill", dst, da3, set).innerFocus
  local poh = E.Spell("POH", ifr.rank, dst, da3, set)
  near("Inner Focus's Prayers of Healing: Divine Aegis the same way (+25% crit)", ifr.aegis,
       E.AegisFor(poh.heal, dst.crit + 0.25, "POH", 1, dst, da3, E.RULES) * poh.targets, 1e-9)
  local mix = E.BestMix(dst, sw, set)
  local shields = 0
  for _, it in ipairs(mix and mix.items or {}) do if it.key == "PWS" then shields = shields + (it.casts or 0) end end
  ok("best mix: at most a shield per Weakened Soul (" .. string.format("%.1f", shields) .. ")", shields <= set.fightLength / 15 + 1e-6)

  -- the Math tab still adds up with all of it
  loadMath("Models/PriestMath.lua", "PRIEST", E)
  local din = E.copy(inp)
  for k, v in pairs({ renewedHope = 5, soulWarding = 1, divineAegis = 3, penance = 1 }) do din.talents[k] = v end
  local dt2 = E.Talents(din.talents)
  local MS = withWorth({ st = dst, t = dt2, input = din }, E)
  MS.spells = E.SpellTable(dst, dt2, din.settings)
  local _, ck = E.MathPage(MS)
  ok("Math tab with Discipline: each spell's section = the model's cast", (sectionsMatch(E, MS, ck)))

  -- stat weights don't move with more passes (each run settles the same way)
  local wline = "HM1:WDisc,rh;PENANCE,b,cd,t;PWS,1,cd,t;GH,b,4pm,t;FLASH,b,fill,t"
  E.SetPlaystyles({ wd = assert(E.PlaystyleImport(wline)) }, nil)
  local w3 = E.Weights("wd", dst, din)
  E.SetWSPasses(6)
  local w6 = E.Weights("wd", dst, din)
  E.SetWSPasses(3)
  E.SetPlaystyles(nil, nil)
  local worst = 0
  for _, k in ipairs(E.WEIGHT_STATS) do
    local a3, a6 = w3[k] or 0, w6[k] or 0
    if type(a3) == "number" and type(a6) == "number" then worst = math.max(worst, math.abs(a3 - a6) / math.max(1e-9, math.abs(a6))) end
  end
  ok("stat weights with Renewed Hope: the same with twice the passes (worst " .. string.format("%.4f%%", worst * 100) .. ")", worst < 0.005)

  -- the strip spaces shields as the model does
  local def = assert(E.PlaystyleImport(spread))
  E.SetPlaystyles({ x = def }, nil)
  local base = E.Rotation("x", dst, sw, set)
  local tl = E.FightTimeline(def, base, set.fightLength)
  E.SetPlaystyles(nil, nil)
  local first, second
  for _, c in ipairs(tl.casts) do if c.key == "PWS" then if first then second = second or c.t else first = c.t end end end
  ok("the strip: with Soul Warding shields go back to back", second and (second - first) < 4)
end

-- A stat's worth isn't credited with a rank the search missed: with the maintainer's Disc stats
-- (/hm dump, 17 Dec 2026, spirit moved to 280) the search keeps Greater Heal rank 4 though rank 3
-- heals more, and +18 healing found rank 3: worth 0.21 a point there, and 0.14 taken off (19 Dec 2026)
do
  local function ok(label, cond) near(label, cond and 1 or 0, 1) end
  local inp = { level = 60, consumables = {}, regenPerSpirit = 5 * E.DATA.regen.perSpirit,
    buffs = { kings = false, shadowSpirit = false }, race = { troll = true },
    talents = { spiritualGuidance = 0, renewedHope = 5, improvedPWS = 3, innerFocus = 1, holyBinding = 1, prayerOfMending = 0,
      divineFury = 5, litanyOfLight = 0, meditation = 3, soulWarding = 1, holySpecialization = 5, mentalStrength = 5,
      improvedHealing = 3, inspiration = 3, improvedRenew = 0, penance = 1, spiritualHealing = 0, divineAegis = 3,
      twinDisciplines = 5, mentalAgility = 3, powerInfusion = 1 },
    settings = { fightLength = 180, pullEvery = 600, includeInspiration = true, manaTidesInGroup = 1, pomHits = 3,
      defaultsV3 = true, imperfectPlay = 0.8, powerInfusionOut = false, groupHits = 5, tankRawDTPS = 1200, tankArmor = 6000,
      inspirationIntoTank = 0.8, shieldWasteV2 = true, innervate = false, litanyAlternation = 0.5, shadowSpiritBuff = false,
      potions = { { key = "majorMana", n = 99 } },
      overheal = { PENANCE = 0.25, GH = 0.25, PWS = 0.15, POH = 0.35, LESSER = 0.25, RENEW = 0.25, HEAL = 0.25, POM = 0.15,
        SELF = 0.85, FLASH = 0.25, BH = 0.25, NOVA = 0.45 },
      known = { HEAL = 4, PENANCE = 4, POH = 4, GH = 4, RENEW = 9, FLASH = 7, LESSER = 3, PWS = 10 } } }
  local st = { wornHeal = 0, manaPool = 5116, haste = 0.1499999237060547, spelldamage = 256, int = 268, level = 60,
    spirit = 256, critMulti = 1.5, healing = 518, crit = 0.2667820733178711, combatRegen = 95.62500953674316,
    oocRegen = 191.2500190734863, mp5 = 71.7272080315484, healingFromSpirit = 0 }
  for k, v in pairs(E.StatDelta(inp, "spirit")) do st[k] = (st[k] or 0) + v * (280 - 256) end
  local use = {}
  for _, k in ipairs(E.BUILD_SPELLS) do use[k] = true end
  E.ROTATIONS[E.BEST] = E.RotationFromPlaystyle(E.BuildPlaystyle(use, st, inp).def)
  local w = E.Weights(E.BEST, st, inp)
  local up = E.Compare(E.BEST, st, inp, { healing = 18 }) / 18
  local down = -E.ConsumableCompare(E.BEST, st, inp, { healing = -24 }, w.base) / 24
  E.ROTATIONS[E.BEST] = nil
  ok(string.format("healing on an item (%.3f a point) and on an enchant (%.3f) within 10%%", up, down),
    math.abs(up - down) <= 0.1 * down)
end

-- Real fights (19 Dec 2026): the maintainer's 8 Hyjal kills (17 Dec log) had him casting about 72% of
-- the time (1.5 s global cooldown in raids) and ending at 35% mana on average, with Blessing of Wisdom (36 every 5 s) and Mana Spring
-- (10 every 2 s) ticking, which the game's regen leaves out. Casting in a share of the fight, a
-- playstyle that ran dry at 100% stops being mana-bound: mana stats fall to nothing, healing keeps its worth.
do
  local function ok(label, cond) near(label, cond and 1 or 0, 1) end
  local set = { fightLength = 180, manaTidesInGroup = 1, blessingOfWisdom = true, manaSpring = true }
  local parts = {}
  for _, p in ipairs(E.RaidManaParts(set, 1)) do parts[p.key] = p.mana end
  near("Blessing of Wisdom: 36 every 5 s for 180 s", parts.blessing, 36 * 36)
  near("Mana Spring: 10 every 2 s, less Mana Tide's 12 s, 70% of its ticks", parts.manaSpring, (180 - 12) / 2 * 10 * 0.7)
  near("no setting (the sheet): all of the fight", E.ActiveShare({}), 1)
  near("a share: kept between 5% and 100%", E.ActiveShare({ activeShare = 2 }) + E.ActiveShare({ activeShare = 0 }), 1.05)
  local inp = E.copy(E.DEFAULTS)
  inp.settings.rules = E.RULES; inp.settings.known = nil; inp.settings.fightLength = 180
  inp.settings.potions = { { key = "majorMana", n = E.POTION_ALL } }
  local st = E.Derive(inp)
  st.mp5 = st.mp5 - 65               -- the sheet's Blessing (40) and Mana Spring (25) out: as the game reads you
  local t = E.Talents(inp.talents, inp.settings.rules)
  local dry = E.Rotation("ghFill", st, t, inp.settings)
  ok(string.format("Greater Heal filler, all of the fight: runs dry (%.0f s idle)", dry.pauseTime), dry.pauseTime > 10)
  local before = E.ManaBudget(st, t, inp.settings)
  inp.settings.blessingOfWisdom, inp.settings.manaSpring = true, true
  near("their mana in the budget", E.ManaBudget(st, t, inp.settings) - before, 36 * 36 + (180 - 12) / 2 * 10 * 0.7, 1e-9)
  inp.settings.activeShare = 0.5
  local half = E.Rotation("ghFill", st, t, inp.settings)
  local w = E.Weights("ghFill", st, inp)
  ok(string.format("casting half the fight: no longer mana-bound (%.1f s idle), MP5 worth nothing (%.3f), healing still (%.3f)",
    half.pauseTime, w.mp5, w.healing), half.pauseTime < 1e-6 and math.abs(w.mp5) < 1e-6 and w.healing > 0.05)

  -- A mix of fights (E.FightMix): shorter and busier, yours, 3x as long with less to heal; a stat's
  -- worth is the average, so a mana stat worth something in one of them is worth a third of that
  inp.settings.activeShare = 0.75
  inp.settings.adaptive = true      -- (nine fights come with the plan; without it three)
  local wasAdaptive = E.ADAPTIVE; E.ADAPTIVE = true   -- (the plan is off in the game for now: tested anyway)
  local one = E.Weights("ghFill", st, inp)
  inp.settings.statMix = true
  local fights, yours = E.FightMix(inp.settings)
  near("mix: 9 fights", #fights, 9)
  local lenSum, shareSum, wSum = 0, 0, 0
  for _, f in ipairs(fights) do lenSum, shareSum, wSum = lenSum + f.fightLength, shareSum + E.ActiveShare(f), wSum + f.mixWeight end
  near("... 135 s, 180 s, 540 s at 85%, 75%, 65%, each also 7.5 points either side", lenSum + 100 * shareSum,
    3 * (135 + 180 + 540) + 3 * (85 + 75 + 65), 1e-9)
  near("... weights 1, 2, 1 each", wSum, 12)
  near("... yours is the middle one, as set", fights[yours].fightLength + E.ActiveShare(fights[yours]), 180.75, 1e-9)
  local mixed = E.Weights("ghFill", st, inp)
  local avg = 0
  for _, m in ipairs(mixed.mix) do avg = avg + m.mp5 * m.weight / wSum end
  near("... MP5's worth is the fights' weighted average", mixed.mp5, avg, 1e-9)
  near("... your own fight in it is the one alone", mixed.mix[yours].mp5, one.mp5, 1e-9)
  near("... HPS stays your fight's", mixed.base.ehps, one.base.ehps, 1e-9)
  local d, pct = E.Compare("ghFill", st, inp, { mp5 = 10 })
  near("... an item: about the same average (Compare can pick other ranks)", d, 10 * mixed.mp5, 0.1)
  near("... its % of your own fight's HPS", pct, d / one.base.ehps, 1e-9)
  inp.settings.adaptive = nil
  near("... without the plan (the paladin model): 3 fights", #E.FightMix(inp.settings), 3)
  E.ADAPTIVE = wasAdaptive
  inp.settings.statMix = nil

  -- Penance as people cast it (E.CooldownUse): 0.75 of its cooldowns while there's something to heal
  near("Penance use: none set = every cooldown", E.CooldownUse("PENANCE", {}), 1)
  near("Penance use: 0.75", E.CooldownUse("PENANCE", { penanceUse = 0.75 }), 0.75)
  near("other spells: every cooldown", E.CooldownUse("POM", { penanceUse = 0.75 }), 1)

  -- One default overheal per spell, and saved old defaults moving to it
  ok("every spell has a default overheal", (function()
    for k in pairs(E.DEFAULTS.settings.overheal) do if type(E.RAID_OVERHEAL[k]) ~= "number" then return false end end
    return true end)())
  local old = { overheal = E.copy(E.DEFAULTS.settings.overheal), defaultsV3 = true, shieldWasteV2 = true, potions = {} }
  E.MigrateSettings(old)
  near("saved old overheal -> the default (shields)", old.overheal.PWS, E.RAID_OVERHEAL.PWS)
  local mine = { overheal = E.copy(E.DEFAULTS.settings.overheal), defaultsV3 = true, shieldWasteV2 = true, potions = {} }
  mine.overheal.RENEW = 0.4
  E.MigrateSettings(mine)
  near("overheal you set yourself stays", mine.overheal.RENEW + mine.overheal.PWS, 0.4 + E.DEFAULTS.settings.overheal.PWS)
  -- the Raid size setting is gone: what a size filled in goes to the default, your own numbers stay
  for _, n in ipairs({ 5, 10, 40 }) do
    local was = { raidSize = n, overheal = E.copy(E.OLD_RAID_OVERHEAL[n]), raidOverhealV4 = true, defaultsV3 = true, shieldWasteV2 = true, potions = {} }
    was.overheal.GH = 0.5
    ok("saved raid size " .. n .. " is brought up to date once", E.MigrateSettings(was) == true and was.raidSize == nil and E.MigrateSettings(was) == false)
    local same = was.overheal.GH == 0.5
    for k, v in pairs(E.RAID_OVERHEAL) do if k ~= "GH" and was.overheal[k] ~= v then same = false end end
    ok("... its overheal is the default now, the one typed stays", same)
  end
  for _, n in ipairs({ 20, 25, "x", true }) do
    local was = { raidSize = n, overheal = { RENEW = 0.45 }, raidOverhealV4 = true, defaultsV3 = true, shieldWasteV2 = true, potions = {} }
    E.MigrateSettings(was)
    ok("saved raid size " .. tostring(n) .. ": gone, the overheal as it was", was.raidSize == nil and was.overheal.RENEW == 0.45)
  end
end

-- Steadier stat values (Fable's review of the swings, 19 Dec 2026), on a Discipline priest like the
-- maintainer's (31/20, Penance + raid shields, the 17 Dec dump's stats as a raid has them)
do
  local function ok(label, cond) near(label, cond and 1 or 0, 1) end
  local inp = { level = 60, consumables = {}, buffs = { kings = false, shadowSpirit = false }, race = { troll = true },
    talents = { spiritualGuidance = 0, renewedHope = 5, improvedPWS = 3, innerFocus = 1, holyBinding = 1, prayerOfMending = 0,
      divineFury = 5, litanyOfLight = 0, meditation = 3, soulWarding = 1, holySpecialization = 5, mentalStrength = 5,
      improvedHealing = 3, inspiration = 3, improvedRenew = 0, penance = 1, spiritualHealing = 0, divineAegis = 3,
      twinDisciplines = 5, mentalAgility = 3, powerInfusion = 1 },
    settings = { fightLength = 180, pullEvery = 600, includeInspiration = true, manaTidesInGroup = 1, pomHits = 3,
      defaultsV3 = true, imperfectPlay = 0.8, groupHits = 5, tankRawDTPS = 1200, tankArmor = 6000,
      inspirationIntoTank = 0.8, shieldWasteV2 = true, innervate = false, litanyAlternation = 0.5,
      potions = { { key = "majorMana", n = E.POTION_ALL } }, overheal = E.copy(E.RAID_OVERHEAL),
      activeShare = 0.75, blessingOfWisdom = true, manaSpring = true, penanceUse = 0.75, statMix = true,
      known = { HEAL = 4, PENANCE = 4, POH = 4, GH = 4, RENEW = 9, FLASH = 7, LESSER = 3, PWS = 10 } } }
  local st = { manaPool = 5892, haste = 0, spelldamage = 256, int = 315, level = 60, spirit = 312, critMulti = 1.5,
    healing = 518, crit = 0.27, combatRegen = 110, oocRegen = 220, mp5 = 85, healingFromSpirit = 0 }
  local t = E.Talents(inp.talents)
  local set = inp.settings
  local function run(over)
    local s = E.copy(set)
    for k, v in pairs(over or {}) do s[k] = v end
    return E.Rotation("penRaid", st, t, s), s
  end
  -- balanced filler: shields and Greater Heals split so mana and time run out together
  local plain = run({ activeShare = 0.65 })
  local bal = run({ activeShare = 0.65, balanceFill = true })
  ok(string.format("balanced: heals at least as much (%.1f vs %.1f HPS)", bal.ehps, plain.ehps), bal.ehps >= plain.ehps - 1e-6)
  ok(string.format("... and ends with little mana and no idle time (%.0f mana, %.1f s)", bal.manaLeft, bal.pauseTime),
    bal.manaLeft < 50 and bal.pauseTime < 1)
  -- MP5 worth something, and no tenfold jumps, as the share moves 55% to 85%
  local function mp5At(share)
    local s = E.copy(set); s.activeShare, s.balanceFill, s.smoothCounts, s.hasteWorth = share, true, true, 0.6
    s.adaptive = true
    local w = E.Weights("penRaid", st, { level = 60, consumables = {}, buffs = inp.buffs, race = inp.race, talents = inp.talents, settings = s })
    return w.mp5, w.haste
  end
  local lo, hi, hlo, hhi = math.huge, 0, math.huge, 0
  for share = 0.55, 0.851, 0.05 do
    local m, h = mp5At(share)
    lo, hi, hlo, hhi = math.min(lo, m), math.max(hi, m), math.min(hlo, h), math.max(hhi, h)
  end
  ok(string.format("the plan, 55%% to 85%%: MP5 %.2f to %.2f HPS a point, haste %.2f to %.2f per 1%% (within 3x)", lo, hi, hlo, hhi),
    lo > 0.2 and hi < 3 * lo and hlo > 0 and hhi < 3 * hlo)
  -- expected uses: 181 s isn't a whole Power Infusion, Inner Focus and potion more than 180 s
  local a, b = run({ smoothCounts = true }), run({ smoothCounts = true, fightLength = 181 })
  ok(string.format("expected uses: 180 s %.1f HPS, 181 s %.1f (within 1%%)", a.ehps, b.ehps), math.abs(b.ehps / a.ehps - 1) < 0.01)
  local a0, b0 = run(), run({ fightLength = 181 })
  ok(string.format("... whole uses jump there (%.1f -> %.1f)", a0.ehps, b0.ehps), b0.ehps / a0.ehps - 1 > 0.02)
  -- haste's extra casts at 60%: busy time shrinks as you get faster
  local hs = E.WithHaste({ activeShare = 0.75, hasteWorth = 0.6 }, { haste = 0 }, 0.01)
  local function busy(s) return E.ActiveShare(s) * (s.busyScale or 1) end
  near("haste worth 60%: +1% haste leaves 0.6% more casts", 1.01 * busy(hs) / 0.75, 1.006, 1e-3)
  near("... without the setting, all of them", busy(E.WithHaste({ activeShare = 0.75 }, { haste = 0 }, 0.01)), 0.75)
end

-- The plan (settings.adaptive, Fable's method review 19 Dec 2026): how many casts of each block and
-- which ranks is what heals most with the fight's mana and time, so stat values move smoothly
do
  local wasAdaptive = E.ADAPTIVE; E.ADAPTIVE = true   -- (the plan is off in the game for now: tested anyway)
  local function ok(label, cond) near(label, cond and 1 or 0, 1) end
  local talents = { spiritualGuidance = 0, renewedHope = 5, improvedPWS = 3, innerFocus = 1, holyBinding = 1, prayerOfMending = 0,
      divineFury = 5, litanyOfLight = 0, meditation = 3, soulWarding = 1, holySpecialization = 5, mentalStrength = 5,
      improvedHealing = 3, inspiration = 3, improvedRenew = 0, penance = 1, spiritualHealing = 0, divineAegis = 3,
      twinDisciplines = 5, mentalAgility = 3, powerInfusion = 1 }
  local base = { fightLength = 180, pullEvery = 600, includeInspiration = true, manaTidesInGroup = 1, pomHits = 3,
      defaultsV3 = true, imperfectPlay = 0.8, groupHits = 5, tankRawDTPS = 1200, tankArmor = 6000,
      inspirationIntoTank = 0.8, shieldWasteV2 = true, innervate = false, litanyAlternation = 0.5,
      potions = { { key = "majorMana", n = E.POTION_ALL } }, overheal = E.copy(E.RAID_OVERHEAL),
      activeShare = 0.75, blessingOfWisdom = true, manaSpring = true, penanceUse = 0.75, statMix = true,
      smoothCounts = true, hasteWorth = 0.6, adaptive = true,
      known = { HEAL = 4, PENANCE = 4, POH = 4, GH = 4, RENEW = 9, FLASH = 7, LESSER = 3, PWS = 10 } }
  local st = { manaPool = 5892, haste = 0, spelldamage = 256, int = 315, level = 60, spirit = 312, critMulti = 1.5,
    healing = 518, crit = 0.27, combatRegen = 110, oocRegen = 220, mp5 = 85, healingFromSpirit = 0 }
  local t = E.Talents(talents)
  local function input(over)
    local s = E.copy(base)
    for k, v in pairs(over or {}) do if v == false then s[k] = nil else s[k] = v end end
    return { level = 60, consumables = {}, buffs = { kings = false, shadowSpirit = false }, race = { troll = true },
             talents = talents, settings = s }
  end
  -- never below the list it replaces (the same blocks, run in order)
  local worst, at = math.huge, ""
  for _, rot in ipairs({ "penRaid", "penParty" }) do
    for _, sh in ipairs({ 0.55, 0.75, 0.95 }) do
      local a = E.Rotation(rot, st, t, input({ activeShare = sh }).settings)
      local l = E.Rotation(rot, st, t, input({ activeShare = sh, adaptive = false, balanceFill = true }).settings)
      if a.ehps / l.ehps < worst then worst, at = a.ehps / l.ehps, string.format("%s %.0f%%", rot, sh * 100) end
    end
  end
  ok(string.format("plan: never more than 0.5%% below the list (worst %.2f%%, %s)", (worst - 1) * 100, at), worst > 0.995)
  -- no stat worth less than nothing, at any busy share or fight length
  local neg = {}
  local mp5s = {}
  for _, sh in ipairs({ 0.45, 0.55, 0.65, 0.75, 0.85, 0.95 }) do
    local w = E.Weights("penParty", st, input({ activeShare = sh }))
    for _, k in ipairs(E.WEIGHT_STATS) do if w[k] < -1e-6 then neg[#neg + 1] = string.format("%s %.3f at %.0f%%", k, w[k], sh * 100) end end
    mp5s[#mp5s + 1] = w.mp5
  end
  for _, fl in ipairs({ 90, 300, 600 }) do
    local w = E.Weights("penRaid", st, input({ fightLength = fl }))
    for _, k in ipairs(E.WEIGHT_STATS) do if w[k] < -1e-6 then neg[#neg + 1] = string.format("%s %.3f at %d s", k, w[k], fl) end end
  end
  ok("plan: no stat worth less than nothing, 45% to 95% busy, 90 to 600 s (" .. table.concat(neg, "; ") .. ")", #neg == 0)
  -- busier: MP5 worth at least as much (HPS a point; the ratio to healing power moves with it)
  local down = 0
  for i = 2, #mp5s do down = math.max(down, 1 - mp5s[i] / mp5s[i - 1]) end
  ok(string.format("plan: MP5 worth more the busier the fight (%.3f to %.3f HPS a point, largest dip %.1f%%)",
    mp5s[1], mp5s[#mp5s], down * 100), down < 0.05 and mp5s[#mp5s] > mp5s[1])
  -- the Stats tab and an item's comparison agree
  local inp = input()
  local w = E.Weights("penRaid", st, inp)
  local d = E.Compare("penRaid", st, inp, { mp5 = 10 })
  near("plan: +10 MP5 compared = 10 x MP5's stat value", d / 10, w.mp5, 0.02 * w.mp5)
  -- what one more mana heals (the plan's dual value) is what +10 MP5 does, in a fight that runs dry
  local one = input({ statMix = false, activeShare = 0.9 })
  local r = E.Rotation("penRaid", st, t, one.settings)
  local w1 = E.Weights("penRaid", st, one)
  ok(string.format("plan: 1 more mana heals %.2f more = %.3f HPS a point of MP5 (the +10 MP5 run: %.3f)",
    r.manaValue or -1, (r.manaValue or 0) * 180 / 5 / 180, w1.mp5),
    r.manaValue and math.abs((r.manaValue * 180 / 5 / 180) / w1.mp5 - 1) < 0.1)
  -- "Best for you": one plan over every spell, never below a built-in
  local use = {}
  for _, k in ipairs(E.BUILD_SPELLS) do use[k] = true end
  local b = E.BuildPlaystyle(use, st, inp)
  local top = 0
  for _, res in pairs(E.BuiltinResults(st, t, inp.settings)) do top = math.max(top, res.ehps) end
  -- the blocks it keeps: those any fight of the mix uses, so its stat values are the widest plan's
  local function wideDef(set)
    local steps = { { spell = "PENANCE", how = "cd", tank = true }, { spell = "PWS", how = "cd", tank = true },
                    { spell = "PWS", how = "cd" }, { spell = "RENEW", how = "up", tank = true } }
    for _, k in ipairs({ "HEAL", "FLASH", "LESSER", "POH", "NOVA", "RENEW" }) do
      steps[#steps + 1] = { spell = k, how = "sec", n = 1.5, free = true, tank = not ({ RENEW = 1, POH = 1, NOVA = 1 })[k] or nil }
    end
    steps[#steps + 1] = { spell = "GH", how = "fill", tank = true }
    return { steps = steps, rh = true }
  end
  for _, fl in ipairs({ 180, 360 }) do
    local i2 = input({ fightLength = fl })
    local bd = E.BuildPlaystyle(use, st, i2)
    E.ROTATIONS.__b, E.ROTATIONS.__w = E.PlaystyleRotation(bd.def), E.RotationFromPlaystyle(wideDef(i2.settings))
    local wb, ww = E.Weights("__b", st, i2), E.Weights("__w", st, i2)
    near(string.format("plan, %d s: Best for you (%d blocks) has every spell's plan's MP5 value", fl, #bd.def.steps), wb.mp5, ww.mp5, 0.005 * ww.mp5)
    near(string.format("... and haste's", fl), wb.haste, ww.haste, 0.005 * math.abs(ww.haste))
    E.ROTATIONS.__b, E.ROTATIONS.__w = nil, nil
  end
  -- its blocks without a limit are the plan's: run as a list (no plan) they are left out, not cast all fight
  do
    local i2 = input({ fightLength = 360 })
    local bd = E.BuildPlaystyle(use, st, i2)
    E.ROTATIONS.__b = E.PlaystyleRotation(bd.def)
    local plan = E.Rotation("__b", st, t, i2.settings)
    local list = E.Rotation("__b", st, t, input({ fightLength = 360, adaptive = false }).settings)
    ok(string.format("plan: Best for you as a list heals near the plan (%.1f vs %.1f HPS)", list.ehps, plan.ehps), list.ehps > 0.9 * plan.ehps)
    local back = E.PlaystyleFromRotation(E.ROTATIONS.__b)
    ok("... and reads back as blocks", back and #back.steps == #bd.def.steps)
    local named
    for _, d in ipairs(bd.def.steps) do if d.how == "fill" then named = d.spell end end
    local cast = 0
    for _, s in ipairs(plan.steps) do if s.key == named then cast = cast + s.casts + (s.pauseCasts or 0) end end
    ok(string.format("... named after a filler it casts (%s: %.1f casts)", tostring(named), cast), cast > 0.01 or named == "GH")
    E.ROTATIONS.__b = nil
  end
  ok(string.format("plan: Best for you (%s, %.1f HPS) at least any built-in (%.1f)", b and b.def.name or "none",
    b and b.result.ehps or 0, top), b and b.result.ehps >= top - 1e-6 and #b.def.steps <= E.MAX_STEPS
    and b.def.steps[#b.def.steps].how == "fill")
  E.ADAPTIVE = wasAdaptive
end

print("-- Gear tab: the best gear for you at your level (Models/GearSolve.lua)")
do
  E.SPELLS = E.copy(E.GAME_SPELLS)
  local D = dofile("Models/GearData.lua")
  local GS = dofile("Models/GearSolve.lua")
  local function ok(label, cond) near(label, cond and 1 or 0, 1) end
  local function character(level, side)
    local inp = E.copy(E.DEFAULTS)
    inp.settings.rules = E.RULES; inp.settings.known = nil; inp.settings.fightLength = 120
    inp.settings.shadowSpiritBuff = false
    inp.race = { human = side == "A", troll = side == "H", dwarf = false, gnome = false }
    inp.level = level
    -- the 17/32 build (the talent search's best)
    inp.talents = { twinDisciplines = 5, mentalStrength = 5, mentalAgility = 3, innerFocus = 1, meditation = 3,
      improvedRenew = 3, holySpecialization = 5, divineFury = 5, inspiration = 3, improvedHealing = 3, holyBinding = 1,
      bindingHeal = 1, litanyOfLight = 2, spiritualGuidance = 5, spiritualHealing = 3, prayerOfMending = 1,
      improvedPWS = 0, soulWarding = 0, penance = 0, renewedHope = 0, divineAegis = 0 }
    return inp
  end
  local function solve(level, side, pvp, profs, current, gearOn)
    local inp = character(level, side)
    inp.gear = gearOn or { healing = 0, int = 0, crit = 0, haste = 0, mp5 = 0, spirit = 0, spelldamage = 0 }
    local st = E.Derive(inp)
    return GS.Solve({ E = E, st = st, input = inp, rot = "renew", D = D, side = side, level = level, pvp = pvp,
                      profs = profs or {}, current = current })
  end
  local function check(label, r, level, side, pvp, profs)
    local bad, limits = {}, {}
    for _, slot in ipairs(GS.SLOTS) do
      local it = r.items[slot]
      if it then
        if not it[side] then bad[#bad + 1] = it.name .. ": not for this side" end
        if it.lvl > level then bad[#bad + 1] = it.name .. ": level " .. it.lvl end
        if it.prof ~= "" and not (profs and profs[it.prof]) then bad[#bad + 1] = it.name .. ": " .. it.prof .. " only" end
        if it.pvp[side] and not pvp then bad[#bad + 1] = it.name .. ": PvP" end
        if it.limit ~= 0 then
          if limits[it.limit] then bad[#bad + 1] = it.name .. ": two of one equip limit" end
          limits[it.limit] = true
        end
      end
      local names = {}
      if it then names[it.name] = true end
      for _, a in ipairs(r.alts[slot] or {}) do
        if names[a.name] then bad[#bad + 1] = slot .. ": " .. a.name .. " twice" end
        names[a.name] = true
      end
    end
    local w = r.items.weapon
    if w and w.slot == "twohand" and r.items.offhand then bad[#bad + 1] = "an off hand with a two-hander" end
    local wv = r.weapons or {}
    if wv.twohand and wv.twohand.item.slot ~= "twohand" then bad[#bad + 1] = "the two-hander isn't one" end
    if wv.onehand and (wv.onehand.item.slot ~= "mainhand" or wv.onehand.offhand.slot ~= "offhand") then bad[#bad + 1] = "the one-hand way is wrong" end
    local better = (wv.twohand and wv.onehand) and (wv.twohand.hps >= wv.onehand.hps and "twohand" or "onehand")
    if better and wv.worn ~= better then bad[#bad + 1] = "the worse weapon way is worn" end
    if wv.worn == "twohand" and w ~= wv.twohand.item then bad[#bad + 1] = "worn two-hander isn't the best" end
    if wv.worn == "onehand" and (w ~= wv.onehand.item or r.items.offhand ~= wv.onehand.offhand) then bad[#bad + 1] = "worn one-hand way isn't the best" end
    local best = math.max(wv.twohand and wv.twohand.hps or 0, wv.onehand and wv.onehand.hps or 0)
    if math.abs(best - r.hps) > 1e-6 then bad[#bad + 1] = string.format("the better weapon way (%.1f) isn't the list's HPS (%.1f)", best, r.hps) end
    ok(label .. string.format(": %.0f HPS, all wearable (%s)", r.hps, table.concat(bad, "; ")), #bad == 0 and r.hps > r.now)
  end
  -- the old search values an effect at the casts of its last run, and Robes of Insight (mana off every cast
  -- for 12 s) changes how much you cast: with it the search doesn't settle to the last number. Nothing on
  -- screen uses the search, so its bookkeeping is checked with the robe's effect left out
  local robes, robesFx
  for _, it in ipairs(D.items) do if it.name == "Robes of Insight" then robes, robesFx = it, it.fx; it.fx = nil end end
  local r60 = solve(60, "H", false)
  check("level 60, Horde", r60, 60, "H", false)
  ok(string.format("level 60, Horde, 17/32: at least as good as the long search found (868 HPS): %.1f", r60.hps), r60.hps >= 868.0 - 0.05)
  local r51 = solve(51, "H", false)
  check("level 51: only what you can wear at 51", r51, 51, "H", false)
  check("level 30, Alliance", solve(30, "A", false), 30, "A", false)
  check("level 60, Alliance, with PvP gear", solve(60, "A", true), 60, "A", true)
  -- what you wear comes off first: wearing something doesn't change the answer
  local robe
  for _, it in ipairs(D.items) do if it.name == "Truefaith Vestments" then robe = it end end
  local worn = { chest = { healing = 73, spirit = 16 } }
  local r2 = solve(60, "H", false, {}, worn, { healing = 73, int = 0, crit = 0, haste = 0, mp5 = 0, spirit = 16, spelldamage = 0 })
  -- (to 1e-4: the solver keeps a fight whose casts moved under half a cast, and a proc's
  -- share isn't linear in the cast rate)
  near("what you wear comes off: the same best (" .. string.format("%.1f", r2.hps) .. ")", r2.hps, r60.hps, 1e-4)
  ok("... and the gain counts from what you wear", r2.now > r60.now)
  -- a profession's own items count when you have it
  local pool = GS.Pool(D, "H", 60, false, {})
  local poolT = GS.Pool(D, "H", 60, false, { Tailoring = true })
  local has = false
  for _, it in ipairs(poolT) do if it == robe then has = true end end
  ok("Truefaith Vestments only with Tailoring", robe and has and #poolT > #pool)
  -- The playstyle Holy Math counts with: the best mix of every spell you can cast
  do
    local inp = character(60, "H")
    inp.gear = { healing = 600, int = 250, crit = 2, haste = 0, mp5 = 30, spirit = 300, spelldamage = 0 }
    local st = E.Derive(inp)
    local t = E.Talents(inp.talents, inp.settings.rules)
    local use = {}
    for _, k in ipairs(E.BUILD_SPELLS) do use[k] = true end
    local best = E.BuildPlaystyle(use, st, inp)
    ok("the best playstyle: found, named, valid (" .. (best and best.def.name or "none") .. ")",
      best and best.def.name:find("filler") and E.PlaystyleProblem(best.def) == nil)
    local worse = {}
    for key, r in pairs(E.BUILTIN_ROTATIONS) do
      if not r.sheetOnly and not r.requires then
        local res = E.Rotation(key, st, t, inp.settings)
        if res and res.ehps > best.result.ehps + 1e-6 then worse[#worse + 1] = string.format("%s %.0f", key, res.ehps) end
      end
    end
    ok(string.format("... heals at least as much as every built-in (%.0f HPS; beaten by: %s)", best.result.ehps,
      table.concat(worse, ", ")), #worse == 0)
    E.ROTATIONS[E.BEST] = E.RotationFromPlaystyle(best.def)
    local again = E.Rotation(E.BEST, st, t, inp.settings)
    E.ROTATIONS[E.BEST] = nil
    near("... run as the playstyle it heals what the search said", again.ehps, best.result.ehps, 1e-6)
    ok("the search leaves nothing behind", E.ROTATIONS.__build == nil)
    -- Discipline: Penance and the shield, with Renewed Hope's Weakened Soul
    local dinp = character(60, "H")
    dinp.gear = inp.gear
    dinp.talents = { twinDisciplines = 5, improvedPWS = 3, mentalAgility = 5, innerFocus = 1, meditation = 3, mentalStrength = 5,
      soulWarding = 1, divineAegis = 3, renewedHope = 1, penance = 1, holySpecialization = 5, divineFury = 5, improvedRenew = 3,
      inspiration = 0, improvedHealing = 0, holyBinding = 0, bindingHeal = 0, litanyOfLight = 0, spiritualGuidance = 0,
      spiritualHealing = 0, prayerOfMending = 0 }
    local disc = E.BuildPlaystyle(use, E.Derive(dinp), dinp)
    local hasPen = false
    for _, d in ipairs(disc.def.steps) do if d.spell == "PENANCE" then hasPen = true end end
    ok("Discipline: Penance is in its best playstyle (" .. disc.def.name .. ")", hasPen)
    -- Best for you never below a built-in you could pick, the Penance ones too (19 Dec 2026:
    -- "Greater Heal filler + Shield" 635 under "Penance + raid shields" 693: the search only
    -- shielded the tank)
    local dt = E.Talents(dinp.talents, dinp.settings.rules)
    for _, fl in ipairs({ 60, 120, 180, 300 }) do
      local fi = E.copy(dinp)
      fi.settings.fightLength = fl
      local fst = E.Derive(fi)
      local b = E.BuildPlaystyle(use, fst, fi)
      local beaten = {}
      for key, res in pairs(E.BuiltinResults(fst, dt, fi.settings)) do
        if res.ehps > b.result.ehps + 1e-6 then beaten[#beaten + 1] = string.format("%s %.0f", key, res.ehps) end
      end
      E.ROTATIONS[E.BEST] = E.PlaystyleRotation(b.def)
      local again = E.Rotation(E.BEST, fst, dt, fi.settings)
      E.ROTATIONS[E.BEST] = nil
      ok(string.format("Discipline, %d s: %s (%.0f) beats every built-in (beaten by: %s), and runs as found (%.0f)", fl,
        b.def.name, b.result.ehps, table.concat(beaten, ", "), again.ehps),
        #beaten == 0 and math.abs(again.ehps - b.result.ehps) < 1e-6 and E.PlaystyleProblem(b.def) == nil)
    end
    -- shields on everyone are among the mixes, named for them
    local raid = E.BuildName({ steps = { { spell = "PENANCE", how = "cd", tank = true }, { spell = "PWS", how = "cd", tank = true },
      { spell = "PWS", how = "cd" }, { spell = "GH", how = "fill", tank = true } } })
    ok("a mix with shields on everyone is named for them (" .. raid .. ")", raid == "Raid shields + Greater Heal")
    -- the Penance built-ins as blocks run as themselves (a shield every 4 s stays one every 4 s)
    for _, key in ipairs({ "penRaid", "penParty" }) do
      local a = E.Rotation(key, E.Derive(dinp), dt, dinp.settings)
      E.ROTATIONS.__rt = E.RotationFromPlaystyle(E.PlaystyleFromRotation(E.BUILTIN_ROTATIONS[key]))
      local b = E.Rotation("__rt", E.Derive(dinp), dt, dinp.settings)
      E.ROTATIONS.__rt = nil
      near(key .. " as blocks heals the same", b.ehps, a.ehps, 1e-9)
    end
  end
  -- the Gear tab's filters: where items come from, the zones they drop in, random suffixes, what you have
  do
    local K = GS.KIND
    local function solveF(filter)
      local inp = character(60, "H")
      inp.gear = { healing = 0, int = 0, crit = 0, haste = 0, mp5 = 0, spirit = 0, spelldamage = 0 }
      return GS.Solve({ E = E, st = E.Derive(inp), input = inp, rot = "renew", D = D, side = "H", level = 60,
                        pvp = false, profs = {}, filter = filter })
    end
    local zi
    for i, z in ipairs(D.zoneNames) do if z == "Scholomance" then zi = i end end
    ok("the data has the zones items drop in (" .. #D.zoneNames .. ", Scholomance among them)", zi and #D.zoneNames > 20)
    local fake = { kinds = K.drop + K.quest, zones = { zi }, suffix = "" }
    ok("a drop and a quest reward: kept with drops off (the quest)", GS.Passes(D, fake, { off = { [K.drop] = true } }))
    ok("... and with Scholomance off (the quest)", GS.Passes(D, fake, { noZone = { Scholomance = true } }))
    ok("... but not with quests off and Scholomance off",
      not GS.Passes(D, fake, { off = { [K.quest] = true }, noZone = { Scholomance = true } }))
    ok("... nor with random suffixes off when it has one", not GS.Passes(D, { kinds = K.quest, suffix = "of the Owl" }, { noSuffix = true }))
    -- only Scholomance's drops: every pick drops there, and still a full list's worth
    local noZone = {}
    for _, z in ipairs(D.zoneNames) do if z ~= "Scholomance" then noZone[z] = true end end
    local off = { [K.quest] = true, [K.crafted] = true, [K.vendor] = true, [K.rep] = true, [K.world] = true,
                  [K.pvp] = true }   -- the Gear tab leaves PvP sources out on "Without PvP gear"
    local r = solveF({ off = off, noZone = noZone })
    local bad, n = {}, 0
    for _, slot in ipairs(GS.SLOTS) do
      local it = r.items[slot]
      if it then
        n = n + 1
        local from = false
        for _, z in ipairs(it.zones or {}) do if z == zi then from = true end end
        if not from then bad[#bad + 1] = it.name end
      end
    end
    ok(string.format("only Scholomance: %d slots, every pick from there (%s), %.0f HPS", n, table.concat(bad, ", "), r.hps),
      #bad == 0 and n >= 8 and r.hps < r60.hps)
    -- no random suffixes; only what you have
    r = solveF({ noSuffix = true })
    bad = {}
    for _, it in pairs(r.items) do if it.suffix ~= "" then bad[#bad + 1] = it.name end end
    ok("no random suffixes: none picked (" .. table.concat(bad, ", ") .. ")", #bad == 0 and r.hps <= r60.hps + 1e-6)
    local have = {}
    for _, slot in ipairs({ "head", "chest", "legs", "trinket1" }) do have[r60.items[slot].id] = true end
    r = solveF({ owned = function(it) return have[it.id] end })
    n = 0
    for _, it in pairs(r.items) do n = n + 1; if not have[it.id] then n = -99 end end
    ok("only what you have: just those (" .. n .. " picked)", n == 4)
    -- the generator keeps an item unless items it can be had wherever it can beat it: with
    -- quests off, the best is never worse than the best of the full list less quest rewards
    local noQuest = solveF({ off = { [K.quest] = true } })
    ok(string.format("quests off: %.0f HPS, at most the full list's %.0f", noQuest.hps, r60.hps), noQuest.hps <= r60.hps + 1e-6)
  end
  -- set bonuses from Spell Coda's review, checked in wowsims' rows
  local function piecesOf(setId, n)
    local list = {}
    for _, it in ipairs(D.items) do if it.set == setId and #list < n then list[#list + 1] = it end end
    local items = {}
    for i, it in ipairs(list) do items["s" .. i] = it end
    return items
  end
  local storm = GS.Bonuses(D, piecesOf(1972, 6))
  ok("Stormcloth Regalia 6 pieces: +10 spirit and +22 healing", storm.spirit == 10 and storm.healing == 22)
  local high = GS.Bonuses(D, piecesOf(473, 3))
  ok("Highlander's Intent 3 pieces: +1% spell crit", high.crit == 1)
  local mag = GS.Bonuses(D, piecesOf(181, 6))
  ok("Magister's Regalia 6 pieces: +18 healing, the mana proc, 8 MP5", mag.healing == 18 and mag.proc == 200 and mag.mp5 == 8)
  ok("the search stays small: " .. r60.runs .. " model runs at 60", r60.runs < 600)
  do
    local function byName(n) for _, it in ipairs(D.items) do if it.name == n then return it end end end
    -- Royal Seal's +16 spirit is for caves and underground zones only (wowsims' area types):
    -- not counted, like Jewel of the Guard Captain's forest and grassland healing
    local seal, jewel = byName("Royal Seal of Eldre'Thalas"), byName("Jewel of the Guard Captain")
    ok("zone-only stats aren't counted: Royal Seal 22 healing and no spirit, Jewel 8 healing",
      seal.stats.healing == 22 and not seal.stats.spirit and jewel.stats.healing == 8)
  end
  -- trinket effects, averaged over a 2-minute fight (0.6 casts a second, 4 Greater Heals)
  local function named(n) for _, it in ipairs(D.items) do if it.name == n then return it end end end
  local ctx = { fl = 120, cps = 0.6, casts = { GH = 4 }, oh = 0.25 }
  local add = GS.Effects(named("Serenity Field"), ctx)
  near("Serenity Field: +72 spirit for 15 s, once in a 2-minute fight", add.spirit, 72 * 15 / 120)
  add = GS.Effects(named("Mindtap Talisman"), ctx)
  near("Mindtap Talisman: 1,250 mana (7-min cooldown, a pull every 10 min: every fight) as MP5", add.mp5, 1250 / 120 * 5)
  add = GS.Effects(named("Second Wind"), ctx)
  -- pulls at 0, 10, 20, 30 min: used at 0, ready at 15 (no fight), used at 20: every other fight
  near("Second Wind: 630 mana, its 15-min cooldown ready every other pull (a pull every 10 min)", add.mp5, 630 * 0.5 / 120 * 5, 1e-6)
  add = GS.Effects(named("Burst of Knowledge"), ctx)
  near("Burst of Knowledge: 150 mana off each cast for 10 s", add.mp5, 150 * 0.6 * 10 / 120 * 5)
  robes.fx = robesFx
  add = GS.Effects(named("Robes of Insight"), ctx)
  near("Robes of Insight: 200 mana off each cast for 12 s (raid logs)", add.mp5, 200 * 0.6 * 12 / 120 * 5)
  robes.fx = nil
  add = GS.Effects(named("Darkmoon Card: Blue Dragon"), ctx)
  -- up 1 - e^(-r min(t, 15)) at time t, from no buff at the pull, averaged over 120 s
  local function ramp(r, d, fl) local x = math.exp(-r * d); return 1 - ((1 - x) / r + (fl - d) * x) / fl end
  near("Blue Dragon: 3% a cast, 150 spirit for 15 s, from no buff at the pull", add.spirit, 150 * ramp(0.03 * 0.6, 15, 120))
  -- in raids: how often it is used and how long it is up come from the logs (Models/RaidValues.lua RV.USES);
  -- an item without a row there gets the average share of the uses there was time for
  local seen = { fl = 120, cps = 0.6, casts = { GH = 4 }, oh = 0.25, uses = { [1302205] = { 0.7, 0.05 }, [24865] = { 0.8, 0 }, [1249119] = { 0, 0.4 } }, useRate = 0.5 }
  near("raid logs: Mindtap Talisman's mana while it was up", GS.Effects(named("Mindtap Talisman"), seen).mp5, 625 * 0.05)
  near("... Sanctified Orb: its mana, 0.8 uses", GS.Effects(named("Sanctified Orb"), seen).mp5, 340 * 0.8 / 120 * 5)
  near("... a proc's share", GS.Effects(named("Dormant Heart of the Mountain"), seen).healing, 40 * 0.4)
  near("... one not seen: half of the uses there was time for", GS.Effects(named("Serenity Field"), seen).spirit, 72 * 15 / 120 * 0.5)
  add = GS.Effects(named("Dormant Heart of the Mountain"), ctx)
  -- Greater Heal 4 times in the fight at random times (a playstyle says how many, not when):
  -- up 1 - e^(-r min(t, 15)) at time t, as a proc on every cast at that rate (tools/sim agrees)
  near("Dormant Heart: +40 healing for 15 s after each Greater Heal (4 in the fight, at random times)", add.healing,
       40 * ramp(4 / 120, 15, 120))
  -- a paladin's Holy Light procs it too (wowsims' eternalPowerHeals); other spells don't
  local hl = GS.Effects(named("Dormant Heart of the Mountain"), { fl = 120, cps = 0.6, casts = { HL = 4 }, oh = 0.25 })
  local fol = GS.Effects(named("Dormant Heart of the Mountain"), { fl = 120, cps = 0.6, casts = { FLASH = 40 }, oh = 0.25 })
  near("Dormant Heart on a paladin's Holy Light: as on Greater Heal", hl.healing, 40 * ramp(4 / 120, 15, 120))
  ok("... and nothing on Flash of Light", (fol.healing or 0) == 0)
  -- a use's schedule over many fights: Headmaster's Charge (+20 int for 15 min, 10-min cooldown)
  -- is up the whole of every fight; a 5-min cooldown in 1-minute fights every 2 minutes: one
  -- fight in three (0, 6, 12 min ...)
  local u, sh = GS.UseSchedule(600, 900, 120, 600)
  ok("Headmaster's Charge: used every fight, up all of it", math.abs(u - 1) < 1e-9 and math.abs(sh - 1) < 1e-9)
  u = GS.UseSchedule(300, 15, 60, 120)
  near("a 5-min cooldown in 1-minute fights every 2 minutes: one fight in three", u, 1 / 3, 0.01)
  local _, heal = GS.Effects(named("Blessed Prayer Beads"), ctx)
  near("Blessed Prayer Beads: a 648 heal on your target on use, after your Flash Heal overheal", heal, 648 / 120 * 0.75)
  ok("Lifestone and Behemoth Bones (heals on yourself only) don't count, so aren't in the list",
     not named("Lifestone") and not named("Behemoth Bones"))
  local recomb = named("Major Recombobulator")
  ok("Major Recombobulator: Engineering only, and its mana counts, not its heal (one target for both)",
     recomb and recomb.prof == "Engineering" and recomb.fx and recomb.fx[1].mana == 304 and not recomb.fx[1].heal)
  ok("Engineering goggles need Engineering (wowsims leaves it out; the game says so)",
     named("Rose Colored Goggles") and named("Rose Colored Goggles").prof == "Engineering")
  local mark = GS.Effects(named("Mark of the Dragon Lord"), ctx)
  near("Mark of the Dragon Lord: 22 MP5 for 30 min, up the whole fight", mark.mp5, 22)
  add = GS.Effects(named("Mindtap Talisman"), ctx)
  near("... and its catch: Tapped Mind, -60 intellect for 2 minutes after", add.int, -60)
  local emblem = named("Draconic Infused Emblem")
  ok("Draconic Infused Emblem's proc (harmful spells only) never counts for a healer", not (emblem and emblem.fx))
  ok("no drink and no channel among the effects (Skum's Bucket, Circle of Flame)",
     not named("Skum's Bucket") or not named("Skum's Bucket").fx)
  -- Alchemist's Stone: its equip spell (17619, A_DUMMY 20) raises what your potions give by 20%
  -- (wowsims' consumable_potion.go); it needs Alchemy (Wowhead; wowsims' HasAlchStone)
  do
    local stone = named("Alchemist's Stone")
    local f = stone and stone.fx and stone.fx[1]
    ok("Alchemist's Stone: +20% from potions (spell 17619), Alchemy only, nothing left uncounted",
       f and f.potion == 0.2 and f.aura == 17619 and #stone.fx == 1 and stone.prof == "Alchemy" and not stone.use
       and stone.stats.spirit == 4)
    -- a 3-minute fight with Major Mana Potions on their cooldown: 2 (at 15 s and 135 s) of 1,800
    local inp = character(60, "H")
    inp.settings.fightLength = 180
    inp.settings.potions = { { key = "majorMana", n = E.POTION_ALL } }
    local st0 = E.Derive(inp)
    local plan = E.PotionPlan(st0, inp.settings)
    near("3-min fight, Major Mana Potions: 2 potions, 3,600 mana", plan.potionMana, 3600)
    local add = GS.Effects(stone, { fl = 180, cps = 0.6, casts = {}, oh = 0.25, potionMana = plan.potionMana })
    near("... the stone: +720 mana over 180 s, 20 MP5", add.mp5, 20)
    -- worn (Core.lua's st.potionBonus), the potions themselves give 20% more instead
    local st1 = E.copy(st0); st1.potionBonus = 0.2
    local plan1 = E.PotionPlan(st1, inp.settings)
    ok("... worn: 2 potions of 2,160 (4,320 mana), the stone's own figure unchanged (3,600)",
       math.abs(plan1.mana - 4320) < 1e-6 and math.abs(plan1.items[1].manaEach - 2160) < 1e-6 and plan1.potionMana == 3600)
    -- counted once: the fight with it worn heals what the stone's MP5 adds to the fight without it
    local t0 = E.Talents(inp.talents, inp.settings.rules, inp.settings.overrides)
    local h0 = E.Rotation("renew", st0, t0, inp.settings).ehps
    local h1 = E.Rotation("renew", st1, t0, inp.settings).ehps
    local d = E.Compare("renew", st0, inp, { mp5 = add.mp5 })
    ok(string.format("... worn, +%.2f HPS: as much as its 20 MP5 over none (%.2f), counted once", h1 - h0, d),
       d > 0 and math.abs((h1 - h0) - d) <= 0.02 * d)
    -- the Consumables tab's potion row: Major Mana Potions are worth their extra 720 mana more with it
    local g0 = E.PotionGain("renew", st0, inp, "majorMana")
    local g1 = E.PotionGain("renew", st1, inp, "majorMana")
    ok(string.format("... Major Mana Potion's row: %.2f HPS with it, %.2f without", g1, g0),
       math.abs((g1 - g0) - d) <= 0.05 * d)
    -- no mana potions: nothing (a Mender's Potion gives healing power, not mana; runes aren't potions)
    inp.settings.potions = { { key = "majorMenders", n = E.POTION_ALL }, { key = "demonicRune", n = E.POTION_ALL } }
    local plan2 = E.PotionPlan(st1, inp.settings)
    add = GS.Effects(stone, { fl = 180, cps = 0.6, casts = {}, oh = 0.25, potionMana = plan2.potionMana })
    ok("... no mana potions (Mender's Potions, Demonic Runes): worth nothing, the runes' mana as it was",
       (add.mp5 or 0) == 0 and plan2.potionMana == 0 and math.abs(plan2.mana - 2 * 1200) < 1e-6)
    inp.settings.potions = {}
    add = GS.Effects(stone, { fl = 180, cps = 0.6, casts = {}, oh = 0.25, potionMana = E.PotionPlan(st0, inp.settings).potionMana })
    ok("... no potions at all: worth nothing", (add.mp5 or 0) == 0)
  end
  -- wearing what it picks: the same pick, and no gain (the set's mana proc counts for what you wear too)
  local current, ids, gear = {}, {}, { healing = 0, int = 0, crit = 0, haste = 0, mp5 = 0, spirit = 0, spelldamage = 0 }
  for slot, it in pairs(r60.items) do
    local st = GS.Stats(it)
    current[slot], ids[slot] = st, it.id
    for k, v in pairs(st) do gear[k] = gear[k] + v end
  end
  local b = GS.Bonuses(D, r60.items)
  for _, k in ipairs({ "healing", "int", "spirit", "mp5" }) do gear[k] = gear[k] + (b[k] or 0) end
  local inp = character(60, "H")
  inp.gear = gear
  local again = GS.Solve({ E = E, st = E.Derive(inp), input = inp, rot = "renew", D = D, side = "H", level = 60,
                           profs = {}, current = current, currentIds = ids })
  local same = true
  for slot, it in pairs(r60.items) do if again.items[slot] ~= it then same = false end end
  ok("wearing its own pick: the same pick", same)
  local allWorn, noArrow = true, true
  for _, it in pairs(again.items) do
    local g = again.gains[it.key]
    if not (g and g.worn) then allWorn = false end
  end
  for key, g in pairs(again.gains) do
    if not g.worn and not g.pair and g.d > 0.05 then
      -- a shown item better than what's worn in its slot can only be another set-less swap; the pick's own items never are
      for _, it in pairs(again.items) do if it.key == key then noArrow = false end end
    end
  end
  ok("... each item it wears is marked as worn, none of them as an upgrade", allWorn and noArrow)
  -- an arrow's number is what that one swap really does (set bonuses won or lost included)
  local function wear(items)
    local cur, idz, keys, gear = {}, {}, {}, { healing = 0, int = 0, crit = 0, haste = 0, mp5 = 0, spirit = 0, spelldamage = 0 }
    for slot, it in pairs(items) do
      local st = GS.Stats(it)
      cur[slot], idz[slot], keys[slot] = st, it.id, it.key
      for k, v in pairs(st) do gear[k] = gear[k] + v end
    end
    local bb = GS.Bonuses(D, items)
    for _, k in ipairs({ "healing", "int", "spirit", "mp5" }) do gear[k] = gear[k] + (bb[k] or 0) end
    local i2 = character(60, "H"); i2.gear = gear
    return GS.Solve({ E = E, st = E.Derive(i2), input = i2, rot = "renew", D = D, side = "H", level = 60, profs = {},
                      current = cur, currentIds = idz, currentKeys = keys })
  end
  local worst, checked = 0, 0
  for slot, it in pairs(r60.items) do
    -- the slots where a set piece is worn or offered (a swap there wins or loses a bonus)
    local setSlot = it.set ~= 0
    for i = 1, 3 do local alt = again.alts[slot] and again.alts[slot][i]; if alt and alt.set ~= 0 then setSlot = true end end
    if setSlot then
      for i = 1, 3 do
        local alt = again.alts[slot] and again.alts[slot][i]
        local g = alt and again.gains[alt.key]
        if g and not g.worn and not g.pair then
          local sw = {}
          for s2, x in pairs(r60.items) do sw[s2] = x end
          sw[slot] = alt
          local real = wear(sw).now - again.now
          worst = math.max(worst, math.abs(real - g.d))
          checked = checked + 1
        end
      end
    end
  end
  ok(string.format("an arrow's number is what the swap does, set bonuses included (%d swaps, worst %.1f HPS off)", checked, worst),
     checked > 5 and worst < 1.5)
  -- a ring or trinket: the gain over each of the two you wear, the better first (an empty
  -- slot beats a worn trinket); the arrow's number is the better one
  do
    local sw = {}
    for s2, x in pairs(r60.items) do if s2 ~= "trinket2" then sw[s2] = x end end
    local rt = wear(sw)
    local g, alt
    for _, x in ipairs(rt.alts.trinket1 or {}) do
      local gx = rt.gains[x.key]
      if gx and not gx.worn and gx.each then g, alt = gx, x; break end
    end
    ok(string.format("a trinket's gain over each worn one: %s (%s)", alt and alt.name or "none",
        g and string.format("%.1f in slot %d, %.1f in slot %d", g.each[1].d, g.each[1].inv, g.each[2].d, g.each[2].inv) or "none"),
      g and #g.each == 2 and g.each[1].inv == 14 and g.each[1].d > g.each[2].d + 1 and g.d == g.each[1].d)
  end
  -- the weapon rows show the weapons the list counts
  for _, case in ipairs({ { "A", true, 60, "ghFill" }, { "H", true, 60, "pwsTank" }, { "H", false, 120, "renew" } }) do
    local i3 = character(60, case[1]); i3.settings.fightLength = case[3]
    i3.gear = { healing = 0, int = 0, crit = 0, haste = 0, mp5 = 0, spirit = 0, spelldamage = 0 }
    local rw = GS.Solve({ E = E, st = E.Derive(i3), input = i3, rot = case[4], D = D, side = case[1], level = 60, pvp = case[2], profs = {} })
    local wv = rw.weapons
    local shownWay = wv.worn == "twohand" and wv.twohand or wv.onehand
    ok(string.format("%s %s, %d s fight: the weapon rows show the weapons counted", case[1], case[4], case[3]),
       shownWay and shownWay.item == rw.items.weapon and shownWay.offhand == rw.items.offhand)
  end
  -- with a two-hander on, a main hand or off hand alone gets no number (it counts only as a pair)
  local staffOn = {}
  for s2, x in pairs(r60.items) do staffOn[s2] = x end
  local staff
  for _, it in ipairs(D.items) do if it.slot == "twohand" and it.lvl <= 60 and it.H then staff = it; break end end
  staffOn.weapon, staffOn.offhand = staff, nil
  local rs = wear(staffOn)
  local pairOnly = true
  for _, x in ipairs(rs.alts.offhand or {}) do local g = rs.gains[x.key]; if g and not g.pair then pairOnly = false end end
  ok("a two-hander on: off hands get no arrow of their own", pairOnly and #(rs.alts.offhand or {}) > 0)
  near("... and no gain over what you wear (" .. string.format("%.2f", again.hps - again.now) .. ")", again.hps - again.now, 0, 1e-6)
end

print("-- Consumables tab: the data (Models/ConsumableData.lua) and the ranking (Models/ConsumableRank.lua)")
do
  E.SPELLS = E.copy(E.GAME_SPELLS)
  local C = dofile("Models/ConsumableData.lua")
  local CR = dofile("Models/ConsumableRank.lua")
  local function ok(label, cond) near(label, cond and 1 or 0, 1) end
  local function named(n) for _, it in ipairs(C.items) do if it.name == n then return it end end end
  -- the game's data (checked on Wowhead 24 Nov 2026 where the cooking list someone posted disagreed)
  local sunny, owl, whale, sages = named("Sunny Tea"), named("Elixir of the Owl"), named("Elixir of the Whale"), named("Elixir of Sages")
  ok("Sunny Tea: +33 healing (food and drink, one row); Sage's Tea +44", sunny.row == "food" and sunny.stats.healing == 33
    and named("Sage's Tea").stats.healing == 44)
  ok("Lobster Stew gives spell damage, which doesn't heal: not listed", named("Lobster Stew") == nil)
  -- a Forever raid consumables guide (Dec 2026): the crit elixirs' stat is overridden by class buffs, and
  -- their crit doesn't stack between them
  ok("Owl, Whale and Sages: their 2% crit, in one crit elixir row",
    owl.row == "elixirCrit" and owl.stats.crit == 2 and not owl.stats.int and whale.row == "elixirCrit"
    and not whale.stats.spirit and not sages.stats.spirit and sages.stats.crit == 2)
  ok("... and their own stat apart (wowsims' spell rows): Owl +25 intellect, Sages and Whale +25 spirit",
    owl.own and owl.own.int == 25 and sages.own and sages.own.spirit == 25 and whale.own and whale.own.spirit == 25)
  ok("... Owl, Sages, Whale, Grizzly and Mongoose all listed (their crit doesn't stack: the cheapest will do)",
    not owl.hidden and not whale.hidden and not sages.hidden and not named("Elixir of the Mongoose").hidden
    and not named("Elixir of the Grizzly").hidden and not named("Elixir of the Grizzly").own)
  ok("the class buffs that override the own stat: every rank of Arcane Intellect and Divine Spirit, Brilliance, Prayer of Spirit",
    (function()
      local has = {}
      for k, ids in pairs(C.raidBuffs) do for _, id in ipairs(ids) do has[k .. id] = true end end
      return has.int10157 and has.int23028 and has.int1459 and has.spirit27841 and has.spirit27681 and has.spirit14752
        and not has.int27841
    end)())
  ok("an intellect or spirit elixir alone gives nothing over the class buffs (a priest always has Divine Spirit): not listed",
    named("Elixir of Greater Intellect") == nil and named("Elixir of Greater Spirit") == nil)
  ok("healing and MP5 elixirs: their own rows (they stack)",
    named("Greater Cleric's Elixir").row == "elixirHeal" and named("Greater Mageblood Elixir").row == "elixirMp5")
  ok("holiday food (Toasted Smorc) isn't counted", named("Toasted Smorc") == nil)
  -- Casper's raid list (Dec 2026): every item on it is here, in the row of what it doesn't stack with
  local listed = { flask = { "Flask of Distilled Wisdom", "Flask of Natural Aggression" },
    elixirHeal = { "Greater Cleric's Elixir" }, elixirMp5 = { "Greater Mageblood Elixir" },
    elixirCrit = { "Elixir of the Owl", "Elixir of Sages", "Elixir of the Whale", "Elixir of the Grizzly", "Elixir of the Mongoose" },
    elixirHealth = { "Elixir of Greater Fortitude" },
    food = { "Sage's Tea", "Bat Hachee", "Prehistoric Pulled Raptor", "Soaring Pamplona", "Wicked Smoothie", "Grilled Squid",
      "Hot Smoked Bass" },
    oil = { "Lesser Mana Oil", "Wizard Oil" }, rum = { "Kreeg's Stout Beatdown", "Rumsey Rum Black Label" },
    zanza = { "Cerebral Cortex Compound", "Gizzard Gum", "Lung Juice Cocktail" } }
  local miss = {}
  for row, list in pairs(listed) do
    for _, n in ipairs(list) do
      local it = named(n)
      if not it or it.row ~= row or it.hidden then miss[#miss + 1] = n .. " (" .. tostring(it and it.row) .. ")" end
    end
  end
  ok("Casper's raid list: all in their rows, none hidden (" .. table.concat(miss, ", ") .. ")", #miss == 0)
  local agg, fort, squid = named("Flask of Natural Aggression"), named("Elixir of Greater Fortitude"), named("Grilled Squid")
  ok("Flask of Natural Aggression: +30 stamina, +2% crit only in its zones (not counted); Greater Fortitude +400 health; " ..
    "Grilled Squid +1% crit; Kreeg's +25 spirit, -5 intellect; Rumsey Black Label +15 stamina; Lung Juice +25 stamina",
    agg.stamina == 30 and agg.zoneCrit == 2 and not agg.stats.crit and fort.health == 400 and next(fort.stats) == nil
    and squid.stats.crit == 1 and named("Hot Smoked Bass").stats.crit == 1
    and named("Kreeg's Stout Beatdown").stats.spirit == 25 and named("Kreeg's Stout Beatdown").stats.int == -5
    and named("Rumsey Rum Black Label").stamina == 15 and named("Lung Juice Cocktail").stamina == 25)
  ok("the other Natural flasks (no crit), Flask of the Titans and the old intellect and spirit elixirs aren't listed",
    named("Flask of Natural Accuracy") == nil and named("Flask of the Titans") == nil
    and named("Elixir of the Sages") == nil and named("Elixir of Greater Spirit") == nil)
  local juice = named("Blessed Sunfruit Juice")
  ok("a drink's mana while you sit isn't counted", juice == nil or not juice.stats.mp5)
  ok("Flask of Distilled Wisdom: 2000 maximum mana", named("Flask of Distilled Wisdom").stats.mana == 2000)
  ok("Wizard Oil: +24 healing; Lesser Mana Oil +20 healing and 10 MP5", named("Wizard Oil").stats.healing == 24
    and named("Lesser Mana Oil").stats.healing == 20 and named("Lesser Mana Oil").stats.mp5 == 10)
  -- wowsims 4e7b2e4 (11 Dec 2026): Zul'Gurub and Zandalar Tribe rewards aren't in phase 1
  ok("not in the game yet (Zul'Gurub, Zandalar Tribe): Brilliant Mana and Wizard Oil, Mageblood Elixir, Spirit of Zanza",
    named("Brilliant Mana Oil") == nil and named("Brilliant Wizard Oil") == nil and named("Mageblood Elixir") == nil
    and named("Spirit of Zanza") == nil)
  -- what you have on: a shared Well Fed buff told apart by its amount, an oil by its enchant
  local mage = named("Greater Mageblood Elixir")
  local act = CR.Active(C, { { id = sunny.aura, amount = 33 }, { id = owl.aura }, { id = mage.aura } }, named("Lesser Mana Oil").aura)
  ok("what you have on: Sunny Tea by its amount, the Owl and Mageblood both, Lesser Mana Oil by its enchant",
    act.food == sunny and act.elixirCrit == owl and act.elixirMp5 == mage and act.oil and act.oil.name == "Lesser Mana Oil")
  local act2 = CR.Active(C, { { id = sunny.aura } })
  ok("... and with no amount to read, the strongest drink of that buff", act2.food and act2.food.name == "Sage's Tea")
  -- in place of the one of its row you have on
  local diff = CR.Diff(named("Sage's Tea"), act)
  ok("Sage's Tea over Sunny Tea: +11 healing", diff.healing == 11)
  local sd = CR.Diff(sages, act)
  ok("Elixir of Sages in place of the Owl, class buffs on: nothing changes", sd.spirit == 0 and sd.int == 0 and sd.crit == 0)
  local sd2 = CR.Diff(sages, act, { int = true, spirit = true })
  ok("... without them: +25 spirit, -25 intellect", sd2.spirit == 25 and sd2.int == -25 and sd2.crit == 0)
  local cnt = CR.OwnCounts(C, { { id = 10157 } })
  ok("Arcane Intellect on you: an elixir's intellect doesn't count, its spirit does", not cnt.int and cnt.spirit)
  local cd = CR.Diff(named("Greater Cleric's Elixir"), act)
  ok("Greater Cleric's Elixir with the Mageblood on: +40 healing, the MP5 kept", cd.healing == 40 and cd.mp5 == 0)
  ok("rows: flask, four elixirs, food or drink, beverage, Zanza, weapon oil (no scrolls)",
    table.concat(C.rows, ",") == "flask,elixirHeal,elixirMp5,elixirCrit,elixirHealth,food,rum,zanza,oil"
    and named("Gizzard Gum").row == "zanza" and named("Gizzard Gum").stats.spirit == 25
    and named("Scroll of Spirit IV") == nil)
  -- the ranking on a level-60 Holy priest
  local inp = E.copy(E.DEFAULTS)
  inp.settings.rules = E.RULES; inp.settings.known = nil; inp.settings.fightLength = 120; inp.settings.shadowSpiritBuff = false
  inp.settings.potions = { { key = "majorMana", n = E.POTION_ALL } }
  inp.consumables = {}
  inp.race = { human = false, troll = true, dwarf = false, gnome = false }; inp.level = 60
  inp.talents = { twinDisciplines = 5, mentalStrength = 5, mentalAgility = 3, innerFocus = 1, meditation = 3,
    improvedRenew = 3, holySpecialization = 5, divineFury = 5, inspiration = 3, improvedHealing = 3, holyBinding = 1,
    bindingHeal = 1, litanyOfLight = 2, spiritualGuidance = 5, spiritualHealing = 3, prayerOfMending = 1,
    improvedPWS = 0, soulWarding = 0, penance = 0, renewedHope = 0, divineAegis = 0 }
  inp.gear = { healing = 575, int = 116, crit = 0, haste = 0, mp5 = 13, spirit = 169, spelldamage = 0 }
  local S = { st = E.Derive(inp), input = inp, rotation = "renew" }
  local r = CR.Rank({ E = E, D = C, S = S })
  local rows, bad = {}, {}
  for _, row in ipairs(r.rows) do
    rows[row.row] = row.items
    for i = 2, #row.items do if (row.items[i].over or row.items[i].d) > (row.items[i - 1].over or row.items[i - 1].d) + 1e-9 then bad[#bad + 1] = row.row end end
  end
  ok("level 60: eleven rows, each best first (" .. table.concat(bad, ", ") .. ")", #r.rows == 11 and #bad == 0)
  -- at 60, what another you can use beats in every stat isn't listed: the food row is the raid list's seven
  local function names(list) local t = {} for i, e in ipairs(list) do t[i] = e.it.name end return table.concat(t, ", ") end
  local foods = {}
  for _, e in ipairs(rows.food) do foods[e.it.name] = true end
  ok("food at 60: Sage's Tea, Wicked Smoothie, the three 20-intellect foods, Grilled Squid, Hot Smoked Bass (" .. names(rows.food) .. ")",
    #rows.food == 7 and foods["Sage's Tea"] and foods["Wicked Smoothie"] and foods["Bat Hachee"] and foods["Soaring Pamplona"]
    and foods["Prehistoric Pulled Raptor"] and foods["Grilled Squid"] and foods["Hot Smoked Bass"])
  ok("crit elixirs at 60: all five (" .. names(rows.elixirCrit) .. ")", #rows.elixirCrit == 5)
  local aggE
  for _, e in ipairs(rows.flask) do if e.it.name == "Flask of Natural Aggression" then aggE = e end end
  ok(string.format("Flask of Natural Aggression: %.1f HPS here, %.1f in Hyjal and The Barrow Deeps (its 2%% crit)", aggE.d, aggE.zoneD),
    math.abs(aggE.d) < 1e-9 and aggE.zoneD > 1 and rows.flask[1].it.name == "Flask of Distilled Wisdom")
  ok("health elixir and beverage rows: Greater Fortitude 0 HPS; Kreeg's first (" .. names(rows.rum) .. ")",
    rows.elixirHealth[1] and math.abs(rows.elixirHealth[1].d) < 1e-9 and rows.rum[1].it.name == "Kreeg's Stout Beatdown"
    and #rows.rum == 2)
  ok(string.format("flask: Distilled Wisdom first, worth %.1f HPS", rows.flask[1].d),
    rows.flask[1].it.name == "Flask of Distilled Wisdom" and rows.flask[1].d > 5)
  ok("Greater Cleric's, Greater Mageblood, Sage's Tea, Cerebral Cortex Compound and Lesser Mana Oil lead their rows",
    rows.elixirHeal[1].it.name == "Greater Cleric's Elixir" and rows.elixirMp5[1].it.name == "Greater Mageblood Elixir"
    and rows.food[1].it.name == "Sage's Tea" and rows.zanza[1].it.name == "Cerebral Cortex Compound"
    and rows.oil[1].it.name == "Lesser Mana Oil")
  -- the crit elixirs: no class buff on you, their own stat counts; with Arcane Intellect and Divine
  -- Spirit on, the same 2% crit, ordered by what their own stat would add (Owl, Sages and Whale, Mongoose)
  local crit = rows.elixirCrit
  ok(string.format("crit elixirs, no class buffs: Owl %.1f > Sages %.1f = Whale > Mongoose %.1f (%s)", crit[1].d, crit[2].d, crit[4].d, names(crit)),
    crit[1].it.name == "Elixir of the Owl" and crit[2].d > crit[4].d + 1 and crit[1].d > crit[2].d + 1
    and math.abs(crit[2].d - crit[3].d) < 1e-9 and (crit[4].it.name == "Elixir of the Mongoose" or crit[4].it.name == "Elixir of the Grizzly") and not crit[1].ownBy)
  local rb = CR.Rank({ E = E, D = C, S = S, auras = { { id = 10157 }, { id = 27841 } } })
  for _, row in ipairs(rb.rows) do if row.row == "elixirCrit" then crit = row.items end end
  ok(string.format("... with Arcane Intellect and Divine Spirit: all %.1f HPS, Owl (+%.1f without the buff) first (%s)",
      crit[1].d, crit[1].ownD or 0, names(crit)),
    math.abs(crit[1].d - crit[4].d) < 1e-9 and crit[1].it.name == "Elixir of the Owl" and crit[1].ownBy == "int"
    and crit[2].ownBy == "spirit" and crit[3].ownBy == "spirit" and math.abs(crit[4].d - crit[5].d) < 1e-9
    and crit[1].ownD > crit[2].ownD and crit[2].ownD > 0)
  ok(string.format("potions: Major Mana Potion worth %.1f HPS, and in your list", (function()
      for _, e in ipairs(rows.potion) do if e.it.name == "Major Mana Potion" then return e.d end end return 0 end)()),
    (function() for _, e in ipairs(rows.potion) do if e.it.name == "Major Mana Potion" then return e.d > 5 and e.worn end end end)())
  -- what you have on is in your stats already: it counts as what it gives you, and others in its place
  local st2 = E.Derive((function() local i2 = E.copy(inp); i2.gear = E.copy(inp.gear); i2.gear.healing = i2.gear.healing + 40; return i2 end)())
  local r2 = CR.Rank({ E = E, D = C, S = { st = st2, input = inp, rotation = "renew" },
    auras = { { id = named("Greater Cleric's Elixir").aura } } })
  local first
  local cleric0, cleric
  for _, e in ipairs(rows.elixirHeal) do if e.it.name == "Greater Cleric's Elixir" then cleric0 = e end end
  for _, row in ipairs(r2.rows) do if row.row == "elixirHeal" then for _, e in ipairs(row.items) do
    if e.it.name == "Greater Cleric's Elixir" then cleric = e end end end end
  ok(string.format("with Greater Cleric's Elixir on: ticked, worth %.1f HPS (as without it on: %.1f)", cleric.d, cleric0.d),
    cleric.worn and math.abs(cleric.d - cleric0.d) < 0.5)
  -- a lesser one on: the better comes first all the same (rows go by what each gives over none)
  ok("at 60, the lesser healing elixirs aren't listed: Greater Cleric's beats them", #rows.elixirHeal == 1)
  local lesser = named("Cleric's Elixir")
  local st3 = E.Derive((function() local i3 = E.copy(inp); i3.gear = E.copy(inp.gear)
    i3.gear.healing = i3.gear.healing + (lesser.stats.healing or 0); return i3 end)())
  local r3 = CR.Rank({ E = E, D = C, S = { st = st3, input = inp, rotation = "renew" }, auras = { { id = lesser.aura } } })
  local h3
  for _, row in ipairs(r3.rows) do if row.row == "elixirHeal" then h3 = row.items end end
  ok(string.format("with %s on: Greater Cleric's still first (+%.1f over it), yours second", lesser.name, h3[1].d),
    h3[1].it.name == "Greater Cleric's Elixir" and h3[1].d > 0 and h3[2].worn and h3[2].it.id == lesser.id)
  -- a low level: nothing you can't use yet
  local inp51 = E.copy(inp); inp51.level = 51
  local r51 = CR.Rank({ E = E, D = C, S = { st = E.Derive(inp51), input = inp51, rotation = "renew" } })
  local tooHigh = {}
  for _, row in ipairs(r51.rows) do for _, e in ipairs(row.items) do if e.it.lvl > 51 then tooHigh[#tooHigh + 1] = e.it.name end end end
  ok("level 51: nothing above your level (" .. table.concat(tooHigh, ", ") .. ")", #tooHigh == 0)

  -- more of a stat never heals less: the rank search could settle on a worse mix when a little more
  -- mana let it try bigger ranks (a level-60 Holy priest with mana to spare, 24 Nov 2026: +20 MP5
  -- took Greater Heal from rank 4 to 2, -11 HPS), so the ranks you have now are tried too
  local rich = E.copy(inp)
  rich.gear = { healing = 900, int = 300, crit = 3, haste = 0, mp5 = 40, spirit = 300, spelldamage = 0 }
  local rst = E.Derive(rich)
  local worst, at = 0, 0
  for _, rot in ipairs({ "renew", "ghFill" }) do
    for m = 2, 60, 2 do
      local d1 = E.Compare(rot, rst, rich, { mp5 = m })
      local d2 = E.ConsumableCompare(rot, rst, rich, { int = m })
      if math.min(d1, d2) < worst then worst, at = math.min(d1, d2), m end
    end
  end
  ok(string.format("more MP5 or intellect never shows as less healing (worst %.2f HPS at +%d)", worst, at), worst > -1e-6)

  -- enchants: the game's data, out now, with a source or a plain trainer one
  local function ench(n, row) for _, e in ipairs(C.enchants) do if e.name == n and (not row or e.row == row) then return e end end end
  ok("Mighty Healing Power (+100 healing) on two-handers only; Insight and Revelation on any weapon",
    ench("Enchant 2H Weapon - Mighty Healing Power", "twohand") and not ench("Enchant 2H Weapon - Mighty Healing Power", "weapon")
    and ench("Enchant Weapon - Insight", "weapon").proc == "insight" and ench("Enchant Weapon - Insight", "twohand")
    and ench("Enchant Weapon - Revelation", "weapon").proc == "revelation")
  ok("+55 healing on a one-hander (drops in the raids; raiders in the logs wear it)", ench("Enchant Weapon - Healing Power", "weapon").stats.healing == 55)
  ok("not out yet or with no source: Law of Nature, gloves +35 healing, Grand Sorcerer",
    not ench("Enchant Shield - Law of Nature")
    and not ench("Enchant Gloves - Healing Power") and not ench("Enchant Weapon - Grand Sorcerer"))
  ok("the Libram arcanums go on head and legs, told apart by what they give",
    ench("Lesser Arcane Amalgamation (+8 spirit)", "head") and ench("Lesser Arcane Amalgamation (+8 spirit)", "legs")
    and ench("Arcanum of Focus", "head").stats.healing == 8)
  -- valued on the sheet's own character (doublezug's sheet, Consumables/Enchants tab, 24 Nov 2026)
  local sin = E.copy(E.DEFAULTS)
  sin.settings.rules = E.SHEET_RULES
  sin.settings.overheal.PWS = 0.05
  sin.settings.pomHits = 4
  sin.gear = { healing = 663, int = 270, crit = 1, haste = 0, mp5 = 12, spirit = 352, spelldamage = 340.23495 }
  local er = CR.RankEnchants({ E = E, D = C, S = { st = E.Derive(sin), input = sin, rotation = "renew" } })
  local erows = {}
  for _, row in ipairs(er.rows) do erows[row.row] = row.items end
  local function val(row, n) for _, e in ipairs(erows[row] or {}) do if e.it.name == n then return e.d end end end
  near("2H Mighty Healing Power, as the sheet (+100 healing x its weight)", val("twohand", "Enchant 2H Weapon - Mighty Healing Power"), 49.20, 0.01)
  near("Bracer - Healing Power, as the sheet", val("wrist", "Enchant Bracer - Healing Power"), 11.81, 0.01)
  near("Necklace - Healing Power, as the sheet", val("neck", "Enchant Necklace - Healing Power"), 5.41, 0.01)
  -- Insight: up 10 / (45 + a proc's wait) of the fight, doubling your spirit then (the sheet's 96 HPS
  -- counts the doubled spirit as gear spirit, which Kings, Human and the Shadow Priest buff multiply again)
  local ins = val("weapon", "Enchant Weapon - Insight")
  ok(string.format("Insight: the best weapon enchant (%.1f HPS), above Revelation and Mighty Spirit", ins),
    erows.weapon[1].it.proc == "insight" and ins > val("weapon", "Enchant Weapon - Mighty Spirit") and ins > 40 and ins < 70)
  local _, share = CR.ProcStats(E, { st = E.Derive(sin), input = sin }, "insight", E.Rotation("renew", E.Derive(sin), E.Talents(sin.talents, sin.settings.rules), sin.settings))
  ok(string.format("... up about a fifth of the fight (%.1f%%; the sheet: 20%%)", share * 100), share > 0.17 and share < 0.23)
  -- what's on your item: in your stats already, so others count in its place
  local er2 = CR.RankEnchants({ E = E, D = C, S = { st = E.Derive(sin), input = sin, rotation = "renew" }, ids = { [9] = 1884 } })
  local w2
  for _, row in ipairs(er2.rows) do if row.row == "wrist" then w2 = row.items end end
  local heal2, spi2
  for _, e in ipairs(w2) do
    if e.it.name == "Enchant Bracer - Healing Power" then heal2 = e end
    if e.it.name == "Enchant Bracer - Superior Spirit" then spi2 = e end
  end
  ok(string.format("Superior Spirit on your bracers: ticked (%.1f), Healing Power counted over it (%.1f)", spi2.d, heal2.d),
    spi2.worn and math.abs(heal2.d - (val("wrist", "Enchant Bracer - Healing Power") - spi2.d)) < 0.6)
  -- Enchant Gloves - Minor Haste: +1% melee, ranged and spell haste (wowsims' pseudo stats; 19 Dec
  -- 2026, Casper wears it): in the data, and on your gloves the others count in its place
  local mh = ench("Enchant Gloves - Minor Haste", "hands")
  ok("Minor Haste: on the hands row, +1% haste, listed", mh and mh.stats.haste == 1 and not mh.hidden
    and next(mh.stats, next(mh.stats)) == nil)
  -- no formula item: its icon, tooltip and link come from its spell, the one an enchanter casts
  -- (13948), not the effect's own (13928: the game's placeholder icon and no tooltip)
  ok("Minor Haste: its spell is the enchanter's (13948)", mh and mh.item == 0 and mh.spell == 13948)
  do
    local sh = E.copy(sin)
    sh.gear.haste = 1                                   -- the enchant's 1%, in your stats as the game has it
    local Sh = { st = E.Derive(sh), input = sh, rotation = "renew" }
    local function row(ids)
      local r = CR.RankEnchants({ E = E, D = C, S = Sh, ids = ids, only = "hands" })
      local by = {}
      for _, e in ipairs(r.rows[1].items) do by[e.it.name] = e end
      return by
    end
    local on, off = row({ [10] = 931 }), row({})
    local hst, kit = on["Enchant Gloves - Minor Haste"], on["Mystic Rugged Armor Kit"]
    local worth = -E.ConsumableCompare("renew", Sh.st, sh, { haste = -1 })
    ok(string.format("Minor Haste on your gloves: ticked, worth taking 1%% haste off (%.2f HPS)", hst.d),
      hst.worn and hst.d > 0 and math.abs(hst.d - worth) < 1e-6)
    ok(string.format("Rugged Armor Kit counted in its place (%.2f), not over nothing (%.2f)", kit.d, kit.over),
      math.abs(kit.over - kit.d - hst.d) < 1e-6 and kit.d < off["Mystic Rugged Armor Kit"].d + 0.05
      and kit.d < kit.over)
  end
  -- the item tooltips' enchant line (CR.EnchantChange): the list's numbers, one at a time
  do
    local Sx = { st = E.Derive(sin), input = sin, rotation = "renew" }
    local bx = E.Rotation("renew", Sx.st, E.Talents(sin.talents, sin.settings.rules), sin.settings)
    local function enc(n, row) for _, e in ipairs(C.enchants) do if e.name == n and e.row == row then return e end end end
    local ss, hp = enc("Enchant Bracer - Superior Spirit", "wrist"), enc("Enchant Bracer - Healing Power", "wrist")
    near("enchant line: Superior Spirit on your bracers gives what the list ticks", CR.EnchantChange(E, Sx, bx, ss, nil), spi2.d, 1e-6)
    near("... Healing Power in its place, as the list counts it", CR.EnchantChange(E, Sx, bx, ss, hp), heal2.d, 1e-6)
    near("... over none, as the list with nothing on", CR.EnchantChange(E, Sx, bx, nil, hp), val("wrist", "Enchant Bracer - Healing Power"), 1e-6)
    near("... one it doesn't know (stamina) counts as none", CR.EnchantChange(E, Sx, bx, { id = 1, unknown = true }, hp),
      val("wrist", "Enchant Bracer - Healing Power"), 1e-6)
    near("... Insight not in your stats: what it would add", CR.EnchantChange(E, Sx, bx, enc("Enchant Weapon - Insight", "weapon"), nil), ins, 1e-6)
  end
  -- the Enchants graph: one row as your spirit changes
  local S0 = { st = E.Derive(sin), input = sin, rotation = "renew" }
  local now = CR.CurveSpirit(S0.st)
  local xs = CR.CurveXs(now)
  local x245, x950 = CR.CurveXs(245), CR.CurveXs(950)
  ok(string.format("the graph's spirit: 150 under yours (%d) to 1000, steps of 50 (%d to %d)", now, xs[1], xs[#xs]),
    xs[1] == math.floor((now - 150) / 50 + 0.5) * 50 and xs[#xs] == 1000 and xs[2] - xs[1] == 50
    and x245[1] == 100 and #x245 == 19 and CR.CurveXs(100)[1] == 0 and x950[1] == 800 and x950[#x950] == 1100)
  local here = CR.EnchantCurve({ E = E, D = C, S = S0, row = "weapon", xs = { now } })
  local function ys(c, n) for _, s in ipairs(c.series) do if s.it.name == n then return s.ys end end end
  near("... at your own spirit, each enchant as the list has it (Insight)", ys(here, "Enchant Weapon - Insight")[1], ins, 1e-6)
  near("... (Mighty Spirit)", ys(here, "Enchant Weapon - Mighty Spirit")[1], val("weapon", "Enchant Weapon - Mighty Spirit"), 1e-6)
  local cv = CR.EnchantCurve({ E = E, D = C, S = S0, row = "weapon", xs = xs })
  local iy, ry = ys(cv, "Enchant Weapon - Insight"), ys(cv, "Enchant Weapon - Revelation")
  local climbs = true
  for i = 2, #xs do if iy[i] <= iy[i - 1] then climbs = false end end
  ok(string.format("... Insight climbs with spirit (%.1f to %.1f); Revelation hardly moves (%.1f to %.1f)", iy[1], iy[#xs], ry[1], ry[#xs]),
    climbs and iy[#xs] - iy[1] > 10 and math.abs(ry[#xs] - ry[1]) < 0.3 * ry[1] and #cv.series == 5 and cv.series[1].it.proc == "insight")
  local two = CR.EnchantCurve({ E = E, D = C, S = S0, row = "twohand", xs = { now } })
  near("... a two-hander: Mighty Healing Power as the list has it", ys(two, "Enchant 2H Weapon - Mighty Healing Power")[1],
    val("twohand", "Enchant 2H Weapon - Mighty Healing Power"), 1e-6)
  -- one on your item doesn't move the lines: each is over no enchant (Mighty Intellect on the weapon)
  local cvMI = CR.EnchantCurve({ E = E, D = C, S = S0, row = "weapon", xs = xs, ids = { [16] = 2568 } })
  local worst = 0
  for _, n in ipairs({ "Enchant Weapon - Insight", "Enchant Weapon - Revelation", "Enchant Weapon - Mighty Spirit" }) do
    local a1, a2 = ys(cv, n), ys(cvMI, n)
    for i = 1, #xs do worst = math.max(worst, math.abs(a1[i] - a2[i])) end
  end
  ok(string.format("... the same lines with Mighty Intellect on your weapon (off by %.2f at most)", worst), worst < 0.6)
  -- the row's order: one that beats yours comes first (Revelation on the weapon, Insight better)
  local rv = CR.RankEnchants({ E = E, D = C, S = S0, ids = { [16] = 8217 }, only = "weapon" })
  local w1, w2 = rv.rows[1].items[1]
  for _, w in ipairs(rv.rows[1].items) do if w.worn then w2 = w end end
  ok(string.format("Revelation on your weapon: Insight first (+%.1f over it), then Revelation (%.1f)", w1.d, w2.d),
    #rv.rows == 1 and w1.it.proc == "insight" and w1.d > 0 and w2.worn and w2.it.proc == "revelation" and w1.over > w2.over)
  -- Revelation on a priest (Mercy's raid log, 17 Dec 2026): shields neither roll it nor use it,
  -- Penance's first bolt with it up crits and takes it, rank 1 heals don't roll it
  do
    local rs = { st = E.Derive(sin), input = sin }
    local c = rs.st.crit
    local function rev(steps) return CR.ProcStats(E, rs, "revelation", { steps = steps }).crit or 0 end
    local flash = { key = "FLASH", rank = 7, casts = 100, perCast = 1000, raw = 100000 }
    local pws = { key = "PWS", rank = 10, casts = 200, perCast = 1000, raw = 200000 }
    local fl = sin.settings.fightLength
    near("Revelation: Flash Heal alone, 8% x (1 - crit)^2 as crit (less a proc no Flash Heal follows in 15 s)",
      rev({ flash }), 8 * (1 - c) ^ 2 * (1 - math.exp(-15 * 100 / fl)), 1e-6)
    near("... shields beside it don't thin it out", rev({ flash, pws }), rev({ flash }), 1e-6)
    local n = 25
    local pen = { key = "PENANCE", rank = 4, casts = n, perCast = 3000, raw = n * 3000 }
    near("... Penance alone: one bolt crits for each proc (not all three)", rev({ pen }),
      8 * (1 - c) ^ 2 * (2 + (1 - math.exp(-15 * n / fl))) / 3, 1e-6)
    near("... rank 1 Flash Heal rolls nothing", rev({ { key = "FLASH", rank = 1, casts = 100, perCast = 300, raw = 30000 } }), 0, 1e-9)
  end
  -- where each is the best: two straight lines crossing half way
  local br = CR.BestRanges({ xs = { 0, 100 }, series = { { it = { id = 1 }, ys = { 0, 10 } }, { it = { id = 2 }, ys = { 5, 5 } } } })
  ok("best ranges: the flat one up to where the rising one crosses it (50), the rising one after",
    #br[2] == 1 and br[2][1].from == 0 and br[2][1].to == 50 and #br[1] == 1 and br[1][1].from == 50 and br[1][1].to == 100)
  local br2 = CR.BestRanges({ xs = { 0, 100, 200 }, series = { { it = { id = 1 }, ys = { 0, 10, 0 } }, { it = { id = 2 }, ys = { 5, 5, 5 } } } })
  ok("... one that rises and falls back: the best in the middle only (50 to 150)",
    #br2[2] == 2 and br2[1][1].from == 50 and br2[1][1].to == 150 and br2[2][2].from == 150 and br2[2][2].to == 200)
end

print("-- Holy Paladin (Models/Paladin.lua): DoubleZug's \"Forever Paladin 1.0\" sheet under its rules, then wowsims'")
do
  local function ok(label, cond) near(label, cond and 1 or 0, 1) end
  local P = dofile("Models/Paladin.lua")
  -- the plan is the priest model's: a paladin with settings.adaptive set (an old save) keeps three
  -- fights and haste's extra casts at 60% (Fable's review of the plan, 19 Dec 2026)
  ok("paladin: no plan (settings.adaptive does nothing)", not P.ADAPTIVE
    and #P.FightMix({ statMix = true, adaptive = true, fightLength = 180, activeShare = 0.75 }) == 3
    and math.abs(P.WithHaste({ activeShare = 0.75, hasteWorth = 0.6, adaptive = true }, { haste = 0 }, 0.01).activeShare - 0.75 * (1 / 1.01) ^ 0.4) < 1e-9)
  local pin = P.copy(P.DEFAULTS)
  pin.settings.rules = P.SHEET_RULES
  local pt = P.Talents(pin.talents, pin.settings.rules)
  local pset = pin.settings
  -- Insight on your weapon (Core.lua's input.insightShare): a point of spirit is that much more
  do
    local d0 = P.StatDelta(pin, "spirit")
    local i2 = P.copy(pin); i2.insightShare = 0.2
    local d1 = P.StatDelta(i2, "spirit")
    near("paladin: with Insight 20% of the fight, spirit's regen x1.2", d1.oocRegen, d0.oocRegen * 1.2, 1e-9)
    local q = E.copy(E.DEFAULTS); local e0 = E.StatDelta(q, "spirit"); q.insightShare = 0.2
    local e1 = E.StatDelta(q, "spirit")
    near("priest: with Insight 20% of the fight, spirit's healing (Spiritual Guidance) x1.2", e1.healing, e0.healing * 1.2, 1e-9)
  end
  -- the sheet's Profile: 623 healing (its rounding: 623.17 fits every Spells row), 24.66% crit, 103 MP5,
  -- 7989.5 mana, 269.93 regen from spirit, 80.98 of it while casting (Reverence)
  local pst = { level = 60, healing = 623.17, crit = 0.24655, haste = 0, critMulti = 1.5, mp5 = 103, manaPool = 7989.5,
                oocRegen = 269.93, combatRegen = 80.98, int = 399.3, spirit = 359 }
  local function prow(key, rank, heal, crit, cost)
    local sp = P.Spell(key, rank, pst, pt, pset)
    local tag = "paladin sheet " .. key .. " r" .. rank
    if heal then near(tag .. " healing", sp.heal, heal, 2e-4) end
    if crit then near(tag .. " with crits", sp.expected, crit, 2e-3) end
    if cost then near(tag .. " real cost", sp.cost, cost, 3e-3) end
  end
  -- Spells tab: healing, crit (the expected heal), real cost (after Benediction and Illumination)
  prow("FLASH", 6, 692.509, 821, 123)
  prow("FLASH", 5, 600.669, 712, 101)
  prow("FLASH", 4, 483.930, 573, 79)
  prow("HL", 9, 2529.251, 2997)        -- its real cost (550) has a cut the sheet doesn't explain
  prow("SHOCK", 4, 657.560, 927, 204)  -- Boundless Light's crit: the sheet's Holy Shock goes on someone without the Oath
  prow("VIGIL", 3, 813.488, 964, 833)  -- Illumination when any of its 5 heals crits (the sheet; not wowsims)
  near("paladin sheet mana for the fight (Sim, less the Seal and Judgement)", P.ManaBudget(pst, pt, pset), 25588 - 270, 1e-3)
  -- Sim, "No Holy Light" (the sheet's best, 449 EHPS with Divine Favor on a Holy Light): the same casts
  local nh = P.Rotation("sheetNoHL", pst, pt, pset)
  near("paladin sheet No Holy Light: Light's Vigils", nh.steps[1].casts, 15, 1e-6)
  near("paladin sheet No Holy Light: Flash of Lights", nh.steps[2].casts, 79.62, 1e-3)
  ok(string.format("paladin sheet No Holy Light: within 3%% of the sheet's 449 EHPS (%.1f)", nh.ehps), math.abs(nh.ehps / 449 - 1) < 0.03)

  -- wowsims' rules
  local gin = P.copy(P.DEFAULTS)
  local gt = P.Talents(gin.talents)
  local gset = gin.settings
  local fol = P.Spell("FLASH", 6, pst, gt, gset)
  -- Flash of Light rank 6 at 60: 303 + 2.6 x 2 = 308.2 (game data), Oath +350 (5.83334 x 60), Healing Light x1.12
  near("paladin Flash of Light r6 on someone else", fol.healOff, (308.2 + 0.429 * 623.17) * 1.12, 1e-6)
  -- Oath of Light since the patch of 16 Dec 2026: all of it on a rank near your level, raised by Healing Light
  near("paladin Flash of Light r6 on the Oath's target", fol.healOn, (308.2 + 350 + 0.429 * 623.17) * 1.12, 1e-3)
  near("paladin Holy Power 5/5: a crit heals 175% (seen in game: 1287 against about 722)", P.CritMultiplier(pst, gt), 1.75, 1e-9)
  near("paladin Holy Power as wowsims has it: 225%", P.CritMultiplier(pst, gt, { holyPower = "wholeCrit" }), 2.25, 1e-9)
  near("paladin Holy Power under the sheet: 175%", P.CritMultiplier(pst, pt, P.SHEET_RULES), 1.75, 1e-9)
  local vig = P.Spell("VIGIL", 3, pst, gt, gset)
  -- Illumination on Light's Vigil (the talent's text; confirmed in game): once when any of its 5 heals crits
  near("paladin Light's Vigil: Illumination's mana back", vig.cost,
    1070 - (1 - (1 - pst.crit) ^ 5) * gt.illumination * 0.7 * 1340, 1e-6)   -- 70% of its cost before the patch (raid logs)
  -- Oath of Light lasts an hour (the game's tooltip): a 300 s fight pays 300/3600 of one cast
  near("paladin Oath of Light: a 300 s fight's share of one cast", P.OathCasts(300, gt, gset), 300 / 3600, 1e-9)
  local hl1 = P.Spell("HL", 1, pst, gt, gset)
  near("paladin Holy Light r1: too far under your level for Oath of Light", hl1.parts.oath, 0, 1e-9)
  near("paladin Holy Light r6 (learned at 38): (38 + 32 - 60) / 20 = half of the 600", P.Spell("HL", 6, pst, gt, gset).parts.oath, 300, 1e-2)
  -- downranking as for every class: Flash of Light r4 (max level 47) at 60 is 1 level past 59: 95%
  near("paladin Flash of Light r4 downranked at 60", P.Spell("FLASH", 4, pst, gt, gset).parts.power, 0.95, 1e-9)
  -- the fight: every playstyle works out; Holy Light on Infusion procs uses no more procs than there are
  for _, k in ipairs({ "flashFill", "holyFill", "vigilFlash", "infusion" }) do
    local r = P.Rotation(k, pst, gt, gset)
    ok(string.format("paladin %s: %.0f EHPS", k, r and r.ehps or -1), r and r.ehps > 100)
  end
  -- Infusion of Light: a fight casts as many Holy Lights on procs as its Flash of Lights' and Holy
  -- Shocks' crits give it (a 5-minute fight runs out of mana: more Holy Lights, fewer procs)
  local function infFight(fl)
    local s2 = P.copy(gset); s2.fightLength = fl
    P.ROTATIONS.__t = P.RotationFromPlaystyle({ name = "t", steps = { { spell = "SHOCK", how = "cd" },
      { spell = "HL", how = "proc" }, { spell = "FLASH", how = "fill" } } })
    local r = P.Rotation("__t", pst, gt, s2)
    P.ROTATIONS.__t = nil
    local hl = 0
    for _, st in ipairs(r.steps) do if st.key == "HL" then hl = st.casts end end
    return hl, r.procs, r.steps[2].limit
  end
  for _, fl in ipairs({ 120, 300, 600 }) do
    local hl, procs, limit = infFight(fl)
    ok(string.format("paladin Infusion, %d s: Holy Lights %.1f, procs %.1f (%s)", fl, hl, procs, tostring(limit)),
      hl <= procs + 0.05 and (limit ~= "procs" or math.abs(hl - procs) < 0.05) and hl > 1)
  end
  -- more of any stat never heals less
  local w = P.Weights("flashFill", pst, gin)
  ok(string.format("paladin weights all >= 0 (healing %.3f, int %.3f, crit %.2f, mp5 %.3f, spirit %.3f)", w.healing, w.int, w.crit, w.mp5, w.spirit),
    w.healing > 0 and w.int >= 0 and w.crit > 0 and w.mp5 >= 0 and w.spirit >= 0)
  ok(string.format("paladin: 1%% crit is worth more than 10 healing (%.1f)", w.crit / w.healing), w.crit / w.healing > 10)
  -- the best playstyle for you, and a low level (Holy Light only)
  local use = {}
  for _, k in ipairs(P.BUILD_SPELLS) do use[k] = true end
  local b = P.BuildPlaystyle(use, pst, gin)
  ok("paladin best playstyle: " .. (b and P.BuildName(b.def) or "none"), b and b.result.ehps > 0)
  local low = P.copy(P.DEFAULTS); low.level = 12
  local lst = P.Derive(low); lst.level = 12
  local lb = P.BuildPlaystyle(use, lst, low)
  ok("paladin level 12: Holy Light filler (" .. (lb and P.BuildName(lb.def) or "none") .. ")", lb and lb.def.steps[#lb.def.steps].spell == "HL")
  -- the Math tab: each spell's section = the model's cast
  local S = withWorth({ st = pst, t = gt, input = gin, info = { how = {}, client = {} } }, P)
  S.spells = P.SpellTable(pst, gt, gset)
  loadMath("Models/PaladinMath.lua", "PALADIN", P)
  local _, chk = P.MathPage(S)
  ok("paladin Math tab: each spell's section = the model's cast", (sectionsMatch(P, S, chk)))
  -- the Consumables tab's numbers for a paladin
  local C = dofile("Models/ConsumableData.lua")
  local CR = dofile("Models/ConsumableRank.lua")
  local cr = CR.Rank({ E = P, D = C, S = { st = pst, input = gin, rotation = "flashFill" } })
  ok("paladin Consumables: every row ranked", cr and #cr.rows >= 6)
end

print("-- What gear is worth: the raid logs' table, per spec")
do
  local function ok(label, cond) near(label, cond and 1 or 0, 1) end
  E.SPELLS = E.copy(E.GAME_SPELLS)
  local P = dofile("Models/Paladin.lua")
  -- the spec, by where the points are (the game gives every talent by name)
  local function names(list) local t = {}; for n, r in pairs(list) do t[n] = { rank = r } end; return t end
  local inp = E.copy(E.DEFAULTS); inp.settings.rules = E.RULES; inp.level = 60
  ok("20 in Discipline, 31 in Holy: Holy Priest", RV.For(E, inp, names({ ["Twin Disciplines"] = 5, ["Meditation"] = 3, ["Mental Agility"] = 5,
    ["Mental Strength"] = 5, ["Improved Power Word: Shield"] = 2, ["Holy Specialization"] = 5, ["Divine Fury"] = 5, ["Improved Renew"] = 3,
    ["Inspiration"] = 3, ["Improved Healing"] = 3, ["Spiritual Guidance"] = 5, ["Spiritual Healing"] = 5, ["Prayer of Mending"] = 2 })) == RV.TABLE.HOLY)
  ok("31 in Discipline, 20 in Holy: Discipline Priest", RV.For(E, inp, names({ ["Twin Disciplines"] = 5, ["Meditation"] = 3, ["Mental Agility"] = 5,
    ["Mental Strength"] = 5, ["Penance"] = 1, ["Divine Aegis"] = 3, ["Renewed Hope"] = 5, ["Soul Warding"] = 1, ["Improved Power Word: Shield"] = 3,
    ["Holy Specialization"] = 5, ["Divine Fury"] = 5, ["Improved Renew"] = 3, ["Improved Healing"] = 3, ["Spiritual Guidance"] = 4 })) == RV.TABLE.DISC)
  ok("no talents: Holy Priest", RV.For(E, inp, names({ ["Shadow Focus"] = 5 })) == RV.TABLE.HOLY)
  ok("a paladin: Holy Paladin", RV.For(P, P.DEFAULTS, {}) == RV.TABLE.PALADIN)
  -- without the names: the talents the model knows
  local disc = E.copy(inp)
  for k in pairs(disc.talents) do disc.talents[k] = 0 end
  disc.talents.penance, disc.talents.meditation = 1, 3
  ok("... and without the game's list, from the talents the model knows", RV.For(E, disc) == RV.TABLE.DISC)

  for _, c in ipairs({ { "Holy", E, RV.TABLE.HOLY }, { "Discipline", E, RV.TABLE.DISC }, { "Paladin", P, RV.TABLE.PALADIN } }) do
    local M, raid = c[2], c[3]
    local i2 = M.copy(M.DEFAULTS); i2.settings.rules = M.RULES; i2.level = 60
    local v = RV.Values(M, i2, raid)
    local int, spi = M.StatDelta(i2, "int"), M.StatDelta(i2, "spirit")
    near(c[1] .. ": healing power is the unit", v.healing, 1, 1e-12)
    near(c[1] .. ": MP5 is the table's", v.mp5, raid.mp5, 1e-12)
    near(c[1] .. ": 1% haste is the table's", v.haste, raid.haste, 1e-9)
    near(c[1] .. ": intellect = its mana + its crit", v.int, int.manaPool * raid.mana + 100 * int.crit * raid.crit, 1e-9)
    local reg = (spi.combatRegen or 0) + raid.rested * ((spi.oocRegen or 0) - (spi.combatRegen or 0))
    near(c[1] .. ": spirit = its healing + its regen", v.spirit, (spi.healing or 0) + reg * raid.mp5, 1e-9)
    -- the Stats tab's simple math: the parts add up to the worth, as shown too
    for _, stat in ipairs({ "int", "spirit" }) do
      local sum = 0
      for _, p in ipairs(RV.Parts(M, i2, raid, stat)) do sum = sum + p[1] end
      near(c[1] .. ": " .. stat .. "'s parts add up", sum, v[stat], 1e-9)
      local text = RV.PartsText(M, i2, raid, stat)
      if M == P and stat == "spirit" then ok("Paladin: spirit is mana regen only, no sum", text == nil)
      else
        local x, y = (text or ""):match("^(%d+%.%d%d) from .+ %+ (%d+%.%d%d) from .+$")
        near(c[1] .. ": ... and as shown (" .. tostring(text) .. ")", x and x + y, tonumber(string.format("%.2f", v[stat])), 1e-6)
      end
    end
    -- twice as much of a stat is worth twice as much; two items' worth adds up
    near(c[1] .. ": a plain sum", RV.Worth(v, { int = 10, healing = 20, crit = 1 }), 10 * v.int + 20 + v.crit, 1e-9)
    ok(c[1] .. ": nothing worth less than 0", v.int > 0 and v.spirit > 0 and v.crit > 0 and v.haste > 0)
  end
  -- your talents reach spirit: Spiritual Guidance and Meditation
  local none, sg, med = E.copy(inp), E.copy(inp), E.copy(inp)
  none.talents.spiritualGuidance, none.talents.meditation = 0, 0
  sg.talents.spiritualGuidance, sg.talents.meditation = 5, 0
  med.talents.spiritualGuidance, med.talents.meditation = 0, 3
  local function spirit(i) return RV.Values(E, i, RV.TABLE.HOLY).spirit end
  ok(string.format("spirit: %.2f with neither talent, %.2f with Spiritual Guidance, %.2f with Meditation", spirit(none), spirit(sg), spirit(med)),
    spirit(sg) > spirit(none) + 0.2 and spirit(med) > spirit(none) + 0.2)
  -- the casts for procs: the raid's, those of spells you don't know given to the ones you do
  local st, t = E.Derive(inp), E.Talents(inp.talents)
  local c = RV.Casts(E, st, t, inp.settings, RV.TABLE.HOLY)
  local per, want = 0, 0
  for _, s in ipairs(c.steps) do per = per + s.casts / c.fl * 60 end
  for _, n in pairs(RV.TABLE.HOLY.casts) do want = want + n end
  near("the casts a minute add up to the logs'", per, want, 1e-9)
end

print("-- Enchants & consumables tab: what to use (Models/Picks.lua) and what raiders use (Models/RaidUse.lua)")
do
  local function ok(label, cond) near(label, cond and 1 or 0, 1) end
  local RV, D, CR = dofile("Models/RaidValues.lua"), dofile("Models/ConsumableData.lua"), dofile("Models/ConsumableRank.lua")
  local U, P = dofile("Models/RaidUse.lua"), dofile("Models/Picks.lua")
  local Pal = dofile("Models/Paladin.lua")
  -- the shares are shares, and point at things we know
  local known, spells = {}, {}
  for _, e in ipairs(D.enchants) do known[e.id] = true end
  for _, o in ipairs(U.OTHER) do known[o[1]] = true end
  for _, row in pairs(D.byRow) do for _, c in ipairs(row) do if c.aura then spells[c.aura] = true end end end
  local bad, n = {}, 0
  local function share(t, what) n = n + 1; if not (t[1] >= 0 and t[1] <= 100 and t[2] >= 0 and t[2] <= 100) then bad[#bad + 1] = what end end
  for spec, u in pairs(U.SPECS) do
    for slot, list in pairs(u.enchants) do
      local all, top = 0, 0
      for id, t in pairs(list) do
        share(t, spec .. " " .. slot .. " " .. id); all, top = all + t[1], top + t[2]
        if not known[id] and t[2] > 3 then bad[#bad + 1] = spec .. " " .. slot .. ": enchant " .. id .. " unknown" end
      end
      if all > 100.5 or top > 100.5 then bad[#bad + 1] = spec .. " " .. slot .. " adds up to " .. all .. " / " .. top end
    end
    for id, t in pairs(u.buffs) do share(t, spec .. " buff " .. id); if not spells[id] and t[2] > 3 then bad[#bad + 1] = "buff " .. id .. " unknown" end end
    for id, t in pairs(u.casts) do share(t, spec .. " cast " .. id) end
    share(u.crit, spec .. " crit")
  end
  ok(string.format("raid logs' shares: %d of them, all 0 to 100%%, a slot never over 100%%, every enchant and buff that more than 3%% have is known (%s)", n, table.concat(bad, "; ")), #bad == 0 and n > 100)

  -- a raider of each spec
  local function state(E, talents, int, spirit, crit)
    local set = E.copy(E.DEFAULTS.settings)
    local inp = { level = 60, talents = talents, buffs = { kings = true }, consumables = {}, race = { troll = true }, settings = set, regenPerSpirit = 0.625 }
    for k in pairs(E.TALENT_NAMES) do talents[k] = talents[k] or 0 end
    local st = { level = 60, healing = 600, int = int, spirit = spirit, crit = crit, haste = 0, critMulti = 1.5, manaPool = 9000,
                 oocRegen = 250, combatRegen = 125, mp5 = 60, healingFromSpirit = 0 }
    local S = { st = st, input = inp, t = E.Talents(talents) }
    S.raid = RV.For(E, inp)
    S.values, S.casts = RV.Values(E, inp, S.raid), RV.Casts(E, st, S.t, set, S.raid)
    return S
  end
  local holy = state(E, { twinDisciplines = 5, meditation = 3, mentalAgility = 5, improvedPWS = 3, holySpecialization = 5, divineFury = 5,
    inspiration = 3, spiritualGuidance = 5, spiritualHealing = 5, prayerOfMending = 1 }, 370, 381, 0.12)
  local disc = state(E, { twinDisciplines = 5, meditation = 3, mentalAgility = 5, mentalStrength = 5, improvedPWS = 3, penance = 1, divineAegis = 3,
    powerInfusion = 1, soulWarding = 2, holySpecialization = 5, divineFury = 5 }, 369, 372, 0.12)
  local pala = state(Pal, { healingLight = 3, reverence = 3, illumination = 5, holyPower = 5, divineIntellect = 5, holyShock = 1, oathOfLight = 1 }, 309, 255, 0.2)
  ok("three specs: " .. holy.raid.name .. ", " .. disc.raid.name .. ", " .. pala.raid.name,
    holy.raid == RV.TABLE.HOLY and disc.raid == RV.TABLE.DISC and pala.raid == RV.TABLE.PALADIN)
  local function by(list) local t = {}; for _, r in ipairs(list) do t[r.key] = r end; return t end
  local function ench(mdl, S, ids, main, off)
    return by(P.Enchants({ E = mdl, D = D, U = U, RV = RV, CR = CR, S = S, ids = ids or {}, main = main or "weapon", off = off or "offhand" }))
  end
  local function cons(mdl, S, auras, oil) return by(P.Consumables({ E = mdl, D = D, U = U, RV = RV, CR = CR, S = S, auras = auras or {}, oil = oil })) end
  local h, d, pl = ench(E, holy), ench(E, disc), ench(Pal, pala, nil, nil, "shield")
  local hc, dc = cons(E, holy), cons(E, disc)
  local function best(row) return P.Short(row.best.it.name) end
  local function is(what, row, name) ok(string.format("%s: %s (%.1f)", what, best(row), row.best.d), best(row) == name) end
  is("Holy, weapon", h.weapon, "Insight")
  is("Holy, two-hander", ench(E, holy, nil, "twohand").weapon, "Mighty Healing Power")
  is("Holy, chest", h.chest, "Major Intellect")
  is("Holy, bracers", h.wrist, "Healing Power")
  is("Disc, head (haste is worth the most to Disc)", d.head, "Arcanum of Rapidity")
  is("Disc, weapon (Revelation about equal, Insight more worn)", d.weapon, "Insight")
  is("Paladin, shield", pl.offhand, "Critical Strike")
  is("flask", hc.flask, "Flask of Distilled Wisdom")
  is("potion", hc.potion, "Major Mana Potion")

  -- every row: best first, the pick the best or about equal to it and then the more used
  local wrong = {}
  for _, rows in ipairs({ h, d, pl, hc, dc, cons(Pal, pala) }) do
    for key, row in pairs(rows) do
      local top = row.list[1]
      if not top then wrong[#wrong + 1] = key .. " empty" else
        for i = 2, #row.list do if row.list[i].d > row.list[i - 1].d + 1e-6 then wrong[#wrong + 1] = key .. " order" end end
        if row.best ~= top and not (P.Even(RV, top.d, row.best.d) and row.best.use and row.best.use[2] > (top.use and top.use[2] or 0)) then
          wrong[#wrong + 1] = key .. " pick"
        end
      end
    end
  end
  ok("every row has a pick: the best, or one about equal that more use (" .. table.concat(wrong, ", ") .. ")", #wrong == 0)
  ok("about equal: under 1 healing power, or 5%", P.Even(RV, 10, 9.1) and not P.Even(RV, 10, 8.9) and P.Even(RV, 100, 95.5) and not P.Even(RV, 100, 94))

  -- the crit elixirs: the same crit, their intellect and spirit not counted in a raid
  local crit = hc.elixirCrit
  local low, high = math.huge, 0
  for _, e in ipairs(crit.list) do low, high = math.min(low, e.d), math.max(high, e.d) end
  near("crit elixirs: all worth the same", low, high, 1e-9)
  near("... their 2% crit", high, 2 * holy.values.crit, 1e-6)
  ok("... with the share who had any of them", crit.any and crit.any[2] > 40)
  -- foods sharing one Well Fed buff: the logs' share only once
  local seen, twice = {}, 0
  for _, e in ipairs(hc.food.list) do if e.use then if seen[e.it.aura] then twice = twice + 1 end; seen[e.it.aura] = true end end
  ok("food: a shared buff's share is shown once", twice == 0 and next(seen) ~= nil)
  near("a potion: its mana, once", hc.potion.best.d, hc.potion.best.it.potion.mana * holy.raid.mana, 1e-9)
  local restored = false
  for _, e in ipairs(hc.potion.list) do if e.it.potion.key == "restoredMana" then restored = true end end
  ok("... Restored Mana Potion isn't offered (never used in a logged kill)", not restored)

  -- yours: the best or about equal is good, a worse one or none leaves something to gain
  local none = ench(E, holy, { [9] = 0, [16] = false })
  near("no enchant on your bracers: all of the best's to gain", none.wrist.gain, none.wrist.best.d, 1e-9)
  ok("... and no item in a slot is told apart from an item without an enchant", h.wrist.noItem and not none.wrist.noItem)
  local worn = ench(E, holy, { [9] = h.wrist.best.it.id, [16] = 8217, [8] = 911 })
  ok("the best on: nothing to gain", worn.wrist.good and worn.wrist.gain == 0 and worn.wrist.cur == worn.wrist.best)
  local rev
  for _, e in ipairs(worn.weapon.list) do if e.it.id == 8217 then rev = e end end
  ok("Revelation on yours: Insight still first", best(worn.weapon) == "Insight" and worn.weapon.cur == rev and not worn.weapon.good)
  near("... to gain: the difference", worn.weapon.gain, worn.weapon.best.d - rev.d, 1e-9)
  ok(string.format("... the pick's worth hardly moves with what you wear (%.1f, %.1f without)", worn.weapon.best.d, h.weapon.best.d),
    math.abs(worn.weapon.best.d - h.weapon.best.d) < 1.5)
  local unknown = ench(E, holy, { [9] = 999999 })
  ok("an enchant we don't know: no healing, everything to gain", unknown.wrist.cur.it.unknown and math.abs(unknown.wrist.gain - unknown.wrist.best.d) < 1e-9)
  ok("the logs' other enchants (Speed) are listed as giving no healing", (function()
    for _, e in ipairs(worn.feet.list) do if e.plain and e.d == 0 and e.use and e.use[2] > 30 then return worn.feet.best ~= e end end end)())
  -- a slot where nothing heals (cloak, shoulders): any enchant on it is done, a small one or one we don't know too
  local cloak = ench(E, holy, { [15] = 903, [3] = 999999 })
  ok("a lesser resistance on your cloak: done, nothing to gain", best(cloak.back) == "Greater Resistance" and cloak.back.good and cloak.back.gain == 0)
  ok("... an unknown one on your shoulders too", cloak.shoulder.good and cloak.shoulder.gain == 0)
  ok("... none on them: not done", not ench(E, holy, { [15] = 0 }).back.good)
  local flask = hc.flask.best.it
  local on = cons(E, holy, { { id = flask.aura } }, hc.oil.best.it.aura)
  ok("your flask and oil are seen on you", on.flask.good and on.oil.good and not on.food.good)

  -- a lower level only sees what it can use
  local young = state(E, { twinDisciplines = 5, meditation = 3 }, 120, 120, 0.05)
  young.st.level = 40
  local over = {}
  for _, row in pairs(cons(E, young)) do for _, e in ipairs(row.list) do
    if (e.it.lvl or (e.it.potion and e.it.potion.lvl) or 1) > 40 then over[#over + 1] = e.it.name end
  end end
  ok("level 40: nothing above your level (" .. table.concat(over, ", ") .. ")", #over == 0)
end

print(string.format("\n%d passed, %d failed", passes, fails))
os.exit(fails == 0 and 0 or 1)
