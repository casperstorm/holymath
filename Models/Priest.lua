--[[ Holy Math - Models/Priest.lua
     The healing-priest model, in plain Lua with no game calls, so it runs in the
     game AND under a desktop Lua (tests/run_tests.lua checks it against the sheet).

     Ported from doublezug's healer-priest spreadsheet (tabs "Profile", "Spells", "Sim"):
     https://docs.google.com/spreadsheets/d/19SaCaDQJzhMFL-nIW4ryzFwI53FmsnDvaxRfLbvM-CE/edit?gid=1807392634#gid=1807392634
     The sheet's spell table is the default; stats, talent ranks and known spell
     ranks come from the game (Game.lua).

     Where the sheet has a formula slip, this model does the intended thing and the
     test file names the slip and the size of the difference.

     WHAT A CLASS MODEL PROVIDES (so another healer can be added as Models/<Class>.lua):
       SPELLS, SHEET_SPELLS, SPELL_KEYS (spell name -> key), TALENT_NAMES (key -> name),
       OVERHEAL_ALIASES, DEFAULTS.settings, DEFAULT_ROTATION, ROTATIONS, WEIGHT_STATS,
       EVENTS_PER_CAST, Talents, AdjustTalents, CritTalent, CastingRegenShare,
       Multipliers, StatDelta, Spell, MaxRank, Downrank, ManaBudget, Rotation,
       Weights, Score, Compare, copy
]]--

local _, ns = ...
ns = ns or {}
local E = {}
ns.Models = ns.Models or {}
ns.Models.PRIEST = E

-- What every class shares (Models/Engine.lua): overrides, potions, stat values, comparisons.
local Engine = ns.Engine or (dofile and dofile("Models/Engine.lua"))
E.TALENT_RANGE = { impRenew = { 0.1, 3 }, twinDisc = { 0.1, 3 }, spiritualHealing = { 0.1, 3 }, impPWS = { 0.1, 3 },
                       mentalStrength = { 0.1, 3 }, mentalAgility = { 0, 0.9 }, impHealing = { 0, 0.9 },
                       soulWarding = { 0, 0.9 }, litany = { 0, 0.9 }, litanyRefund = { 0, 1 }, daMulti = { 0, 2 },
                       divineFury = { 0, 2.5 } }                         -- any other talent value: 0 to 1
Engine.Install(E)
local copy, override, pauseCycle = E.copy, E.OverrideFor, E.PauseCycle

-- Game spell names (English client) -> keys below
E.SPELL_KEYS = {
  ["Renew"] = "RENEW", ["Greater Heal"] = "GH", ["Flash Heal"] = "FLASH",
  ["Heal"] = "HEAL", ["Prayer of Healing"] = "POH", ["Penance"] = "PENANCE",
  ["Prayer of Mending"] = "POM", ["Holy Nova"] = "NOVA", ["Power Word: Shield"] = "PWS",
  ["Lesser Heal"] = "LESSER",
}

-- Talents the model uses: key -> name in Forever's talent tree
E.TALENT_NAMES = {
  twinDisciplines = "Twin Disciplines", improvedPWS = "Improved Power Word: Shield",
  mentalAgility = "Mental Agility", innerFocus = "Inner Focus", meditation = "Meditation",
  mentalStrength = "Mental Strength", soulWarding = "Soul Warding", penance = "Penance",
  divineAegis = "Divine Aegis", improvedRenew = "Improved Renew",
  holySpecialization = "Holy Specialization", divineFury = "Divine Fury",
  inspiration = "Inspiration", improvedHealing = "Improved Healing",
  litanyOfLight = "Litany of Light", spiritualGuidance = "Spiritual Guidance",
  spiritualHealing = "Spiritual Healing", prayerOfMending = "Prayer of Mending",
  renewedHope = "Renewed Hope", holyBinding = "Holy Binding", powerInfusion = "Power Infusion",
}

-- Talents that teach a spell (the What if counts the spell's highest rank for your level).
E.TALENT_TEACHES = { penance = "PENANCE", prayerOfMending = "POM" }

-- Short names for /hm set oh <spell> <percent>
E.OVERHEAL_ALIASES = { renew = "RENEW", pws = "PWS", gh = "GH", poh = "POH", penance = "PENANCE",
                       flash = "FLASH", nova = "NOVA", pom = "POM", lesser = "LESSER", heal = "HEAL",
                       self = "SELF" }

E.DEFAULT_ROTATION = "renew"

-- What a priest can wear and wield (item class/subclass ids are the game's own,
-- the same in every language). Weapon list as StatCap uses it: a BAN list, so a
-- weapon type missing here is shown, never hidden.
--   priests use: one-handed maces (4), staves (10), daggers (15), wands (19)
E.EQUIP = {
  armorRank = 1,                 -- 1 cloth, 2 leather, 3 mail, 4 plate
  noShield = true,
  noWeapon = { [0] = true, [1] = true, [2] = true, [3] = true, [5] = true, [6] = true, [7] = true,
               [8] = true, [9] = true, [13] = true, [16] = true, [18] = true },
  -- 0 1H axe, 1 2H axe, 2 bow, 3 gun, 5 2H mace, 6 polearm, 7 1H sword, 8 2H sword,
  -- 9 warglaive, 13 fist weapon, 16 thrown, 18 crossbow
}

-- Some talents only matter as "do you have the spell": Prayer of Mending,
-- Penance and Inner Focus are talents that teach a spell. Forever has no Binding
-- Heal spell: the Holy Binding talent makes Flash Heal on someone else also heal
-- you for 50% as much, which is what the sheet's "Binding Heal" stands for.
function E.AdjustTalents(ranks, known, byName)
  ranks.prayerOfMending = known.POM and 1 or 0
  ranks.penance = known.PENANCE and 1 or 0
  ranks.bindingHeal = (ranks.holyBinding or 0) > 0 and known.FLASH and 1 or 0
  ranks.innerFocus = (byName["Inner Focus"] and byName["Inner Focus"].rank or 0) > 0 and 1 or 0
  return ranks
end

-- The talent that adds crit to this class's healing school only (Holy
-- Specialization: +1% per rank to Holy spells), the school the heals are in,
-- and another school to compare against, to see if the client already counts it.
function E.CritTalent(ranks)
  return ranks.holySpecialization or 0, 2, 6, "Holy Spec"
end

-- Share of spirit regen that continues while casting (Meditation, the game's curve).
function E.CastingRegenShare(ranks)
  local r = ranks.meditation or 0
  local c = E.DATA and E.DATA.talents and E.DATA.talents.meditation
  if c and r > 0 then return c[math.min(r, #c)] / 100 end   -- the game's curve: 17/33/50%
  return r * (0.5 / 3)
end

local max, min, ceil, exp = math.max, math.min, math.ceil, math.exp

---------------------------------------------------------------------------
-- Spell data (sheet "Spells" tab). base = total heal over the whole spell
-- (Renew: whole HoT; PoH/Nova: per target; Penance: all 3 ticks; PoM: per hit).
-- coeff = healing-power coefficient before talents and downranking.
---------------------------------------------------------------------------
local function R(cost, base, lvl) return { cost = cost, base = base, lvl = lvl } end

-- THE SHEET'S spell table, kept only so tests/run_tests.lua can still check that
-- the sheet's own numbers are reproduced (rules.table = "sheet"). The game uses
-- E.SPELLS, built below from the game's data.
E.SHEET_SPELLS = {
  PWS = { name = "Power Word: Shield", coeff = 0.1, cast = "gcd", shield = true,
    ranks = { R(45,48,6), R(80,92,12), R(130,162,18), R(175,236,24), R(210,303,30),
              R(250,381,36), R(300,485,42), R(355,608,48), R(425,769,54), R(500,950,60) } },
  RENEW = { name = "Renew", coeff = 1.0, cast = "gcd",
    ranks = { R(30,45,8), R(65,75,14), R(105,125,20), R(140,160,26), R(170,205,32),
              R(205,270,38), R(250,370,44), R(305,510,50), R(365,670,56) } },
  GH = { name = "Greater Heal", coeff = 3 / 3.5, cast = "gh",
    -- In the client rank 1 costs 370 (sheet 360) and rank 2 heals ~1% less than
    -- the sheet's base; ApplyClientData corrects both from the game at runtime.
    ranks = { R(360,869.5,40), R(455,1128,46), R(545,1436,52), R(655,1782,58) } },
  FLASH = { name = "Flash Heal", coeff = 1.5 / 3.5, cast = 1.5,
    ranks = { R(125,203,20), R(155,260,26), R(185,324,32), R(215,397,38),
              R(265,523,44), R(315,662,50), R(380,846,56) } },
  BH = { name = "Binding Heal", coeff = 1.5 / 3.5, cast = 1.5, bodies = 1.5,
    ranks = { R(155,260,26), R(185,324,32), R(215,397,38), R(265,523,44),
              R(315,662,50), R(380,846,56) } },
  POH = { name = "Prayer of Healing", coeff = 0.2887, cast = 3, targets = "group",
    ranks = { R(410,185,30), R(560,273.5,40), R(770,412.5,50), R(1030,596,60) } },
  PENANCE = { name = "Penance", coeff = 2 / 3.5, cast = 2,
    ranks = { R(150,402,30), R(220,627,40), R(270,837,50), R(385,1275,60) } },
  POM = { name = "Prayer of Mending", coeff = 1.5 / 3.5, cast = "gcd", targets = "pomhits",
    ranks = { R(210,172,40), R(305,298,50), R(390,413,60) } },
  NOVA = { name = "Holy Nova", coeff = 0.24, cast = "gcd", targets = "group",
    ranks = { R(185,54,20), R(290,85,28), R(400,120,36), R(520,163,44), R(635,243,52), R(750,314,60) } },
  LESSER = { name = "Lesser Heal",
    ranks = { -- each rank has its own cast time and coefficient
      { cost = 30, base = 52,  lvl = 1,  cast = 1.5, coeff = 1.5 / 3.5 },
      { cost = 45, base = 97.5, lvl = 4, cast = 2.0, coeff = 2.0 / 3.5 },
      -- The sheet uses 74.75 here (the average of ranks 1 and 2, a slip); its own
      -- test cells at C154:C156 measure rank 3 at 157-181, average 169.
      { cost = 75, base = 169, lvl = 10, cast = 2.5, coeff = 2.5 / 3.5 } } },
}


-- THE GAME'S spell table: Models/PriestData.lua, generated from the game data in
-- wowsims/forever (tools/gen_priest_data.py). Each rank: base heal bp at level bl,
-- growing ppl per level up to ml; coefficient; cost; learned level; cast time.
local DATA = ns.PriestData or (dofile and dofile("Models/PriestData.lua"))   -- desktop tests load it by path
E.DATA = DATA
-- targets: "group" = the people Prayer of Healing or Holy Nova reaches (a setting each);
-- "pomhits" = Prayer of Mending's bounces (your setting)
local SHAPE = { PWS = { shield = true }, POH = { targets = "group" }, NOVA = { targets = "group" }, POM = { targets = "pomhits" } }
E.GAME_SPELLS = {}
for key, sp in pairs(DATA.spells) do
  local def = { name = sp.name, ranks = {} }
  for k, v in pairs(SHAPE[key] or {}) do def[k] = v end
  for i, r in ipairs(sp.ranks) do
    def.ranks[i] = { id = r.id, cost = r.cost, lvl = r.lvl, bl = r.bl, ml = r.ml, bp = r.bp, ppl = r.ppl,
                     coeff = r.coeff, cast = r.cast > 0 and r.cast / 1000 or "gcd" }
  end
  E.GAME_SPELLS[key] = def
end
-- E.SPELLS is the working copy: ApplyClientData may correct it from the client's tooltips.
E.SPELLS = copy(E.GAME_SPELLS)

local function tableFor(set)
  return (set and set.rules and set.rules.table == "sheet") and E.SHEET_SPELLS or E.SPELLS
end
E.tableFor = tableFor

-- A rank's bonus coefficient: its full coefficient times the share of your
-- healing power it gets (the downranking rule). rk.power overrides that share;
-- ApplyClientData sets it only for a moment, to see a rank at full power.
local function rankCoeff(rk, defCoeff, level, rules)
  local full = rk.coeff or defCoeff
  if rk.power then return full * rk.power end
  return E.Downrank(full, rk, level, rules)
end

-- A rank's base heal at a player level: it grows from its base level up to its max level.
-- (The sheet's table has one fixed number per rank, which it calls base.)
local function baseAt(rk, level)
  if rk.base then return rk.base end
  local top = (rk.ml and rk.ml > 0) and min(level, rk.ml) or level
  return rk.bp + rk.ppl * max(0, top - rk.bl)
end
E.BaseAt = baseAt

-- Litany of Light refunds part of a heal's base cost when it follows a DIFFERENT heal
-- (game data; wowsims models it the same way). These are the heals it counts: in raid logs each gave
-- 10% of its cost back on 96 to 99% of the casts after a different heal (Dec 2026; Prayer of Mending's
-- comes up to a second after the cast). Power Word: Shield never does.
E.LITANY_SPELLS = { FLASH = true, LESSER = true, HEAL = true, GH = true, RENEW = true, PENANCE = true, POH = true, POM = true,
                    NOVA = true }

-- How many separate heal events one cast makes on one target (used to compare
-- the model with single combat-log lines): Renew ticks 5 times, Penance 3 times,
-- Binding Heal's 1.5 "bodies" are two events (target + self, self = half).
E.EVENTS_PER_CAST = { RENEW = 5, PENANCE = 3, BH = 1.5 }

-- Which talents scale each spell's base heal and its coefficient, and which cut its cost.
local function talentMult(key, t)
  if key == "RENEW" then return t.impRenew * t.twinDisc * t.spiritualHealing end
  if key == "PENANCE" or key == "POM" or key == "NOVA" then return t.spiritualHealing * t.twinDisc end
  if key == "PWS" then return 1 end
  return t.spiritualHealing
end

local function costMult(key, t)
  -- Soul Warding and Mental Agility are two percent cost rows on the shield, which the game
  -- multiplies (wowsims spell_mod.go: two SPELLMOD_COST percent rows multiply). The sheet adds them.
  if key == "PWS" then
    if t.costStack == "multiply" then return (1 - t.soulWarding) * (1 - t.mentalAgility) end
    return 1 - t.soulWarding - t.mentalAgility
  end
  if key == "RENEW"   then return 1 - t.mentalAgility - t.litany end
  if key == "GH" or key == "HEAL" or key == "LESSER" or key == "PENANCE" then return 1 - t.impHealing - t.litany end
  if key == "POM"     then return 1 - t.litany - t.impHealing - t.mentalAgility end
  if key == "NOVA"    then return 1 - t.litany - t.mentalAgility end
  return 1 - t.litany -- Flash, Binding Heal, Prayer of Healing
end

-- E.RULES: the game (game data + what the client's tooltips showed, 20 Nov 2026).
-- E.SHEET_RULES: reproduces the sheet exactly (used by the sheet tests only).
E.RULES = {
  table = "game",              -- spell table from the game data
  talents = "game",            -- talent values per rank from the game data
  downrank = "maxLevel",       -- penalty starts 12 levels after the rank's max level
  twinDiscOnShield = false,    -- Twin Disciplines does not raise PW:Shield's absorb
  litany = "refund",           -- Litany of Light refunds mana when a heal follows a different one
  fiveSecond = "seconds",      -- regen pauses: mana per 5 s converted to per second (see pauseCycle)
  autoRanks = true,            -- playstyles pick the ranks that heal most
  pomTooltipWithoutSpiritHealing = true, -- Prayer of Mending's TOOLTIP leaves out Spiritual Guidance's healing (see tipHealing)
  pomCrit = 0.016,             -- Prayer of Mending's crit has yours in it twice (Holy Specialization once), less this: 27% where
                               -- direct heals crit 17% (2.4 million heals of 24,258 Holy priests, 18-25 Dec 2026: 1% crit on gear
                               -- gave it 1.9 points and the other heals 1, and it is within 3 points at every talent rank)
  impPWSOnBase = true,         -- Improved Power Word: Shield raises the shield's own amount, not your healing power's share
                               -- (15,190 priests with 3/3 in the same logs: within 1% that way, 120 healing power off the other)
  selfOverheal = true,         -- Holy Binding's heal on you has its own overheal (overheal.SELF), see E.OverhealFor
  critPerInt = "game",         -- intellect -> crit by level (E.CritPerInt); the sheet uses 1 / 60 at every level
  aegisFromCrit = true,        -- Divine Aegis: a share of the crit's own amount, at most its cap per heal (the sheet: of the non-crit heal)
  weakenedSoul = true,         -- a shield on the tank waits for Weakened Soul, which Renewed Hope's heals cut short;
                               -- Renewed Hope's crit only on its spells, on the tank, while Weakened Soul is up
}
E.SHEET_RULES = { table = "sheet", talents = "sheet", downrank = "learned", downrankFreeLevels = 16,
                  twinDiscOnShield = true, litany = "discount", fiveSecond = "sheet" }


-- The healing power a spell's TOOLTIP counts. Prayer of Mending's leaves out the part of
-- your healing power that Spiritual Guidance gives you from spirit: two dumps (20 Nov
-- 2026) - 259 at 175 healing (no Spiritual Guidance) and 287 at 224 = 175 + 49 from
-- Spiritual Guidance - only fit (172 + 0.429 x 175) with Twin Disciplines and Spiritual
-- Healing applied. st.healingFromSpirit is that part. The heal itself does get it: in raid
-- logs (19,084 Holy priests, Dec 2026) it is 5.7% more than the tooltip's number, what
-- Spiritual Guidance adds.
local function tipHealing(key, st, rules)
  if key == "POM" and (rules or E.RULES).pomTooltipWithoutSpiritHealing then
    return max(0, st.healing - (st.healingFromSpirit or 0))
  end
  return st.healing
end
E.TipHealing = tipHealing

-- Spell crit (percent) one point of intellect gives, by level 1-60: the game's table
-- (a priest's row of the client's spell-crit-per-intellect data, as Spell Coda carries it,
-- MIT licence, (c) jezzi23). It matches what the client showed exactly where it was
-- measured (E.CRIT_PER_INT_MEASURED: with no crit on gear, a priest's spell crit is 0.8% +
-- intellect x this; level 49: 204 int -> 5.1452%, level 50: 208 int -> 5.1264%, 20 Nov
-- 2026) and wowsims' level 60. Returns the value and where it comes from.
E.CRIT_PER_INT_BY_LEVEL = {
  0.1909, 0.1826, 0.1750, 0.1680, 0.1556, 0.1500, 0.1448, 0.1400, 0.1355, 0.1273,
  0.1167, 0.1050, 0.0977, 0.0875, 0.0808, 0.0764, 0.0700, 0.0667, 0.0627, 0.0583,
  0.0560, 0.0525, 0.0506, 0.0477, 0.0457, 0.0438, 0.0420, 0.0404, 0.0389, 0.0372,
  0.0359, 0.0347, 0.0336, 0.0323, 0.0313, 0.0304, 0.0294, 0.0286, 0.0278, 0.0269,
  0.0263, 0.0255, 0.0249, 0.0241, 0.0235, 0.0230, 0.0223, 0.0219, 0.0213, 0.0208,
  0.0204, 0.0199, 0.0195, 0.0191, 0.0186, 0.0183, 0.0179, 0.0176, 0.0171, 0.0168,
}
E.CRIT_PER_INT_MEASURED = { [49] = 0.0213, [50] = 0.0208 }
function E.CritPerInt(level)
  level = math.floor((level or 60) + 0.5)
  if level == 60 and DATA.critPerInt60 then return DATA.critPerInt60, "game data" end
  local v = E.CRIT_PER_INT_BY_LEVEL[min(max(level, 1), #E.CRIT_PER_INT_BY_LEVEL)]
  return v, "game data"
end

-- A priest's base mana by level 1-60 (the game's table, as Spell Coda carries it; level
-- 60's 1376 is wowsims' too). Spells that cost a share of base mana use it (Power Infusion).
E.BASE_MANA_BY_LEVEL = {
  110, 119, 129, 140, 137, 150, 164, 179, 195, 212,
  215, 234, 254, 260, 282, 305, 329, 339, 365, 377,
  405, 434, 449, 480, 497, 530, 549, 584, 605, 627,
  665, 689, 728, 752, 776, 800, 839, 863, 887, 911,
  950, 974, 998, 1022, 1046, 1070, 1094, 1118, 1142, 1166,
  1190, 1214, 1238, 1262, 1271, 1295, 1319, 1343, 1352, 1376,
}
function E.BaseMana(level)
  return E.BASE_MANA_BY_LEVEL[min(max(math.floor((level or 60) + 0.5), 1), #E.BASE_MANA_BY_LEVEL)]
end

---------------------------------------------------------------------------
-- Your own values (typed over on the Math tab). Any input the model uses can be
-- replaced; they are saved per class (db.overrides = { [id] = number }) and reach
-- every calculation through input.settings.overrides. The check against the
-- game's tooltips (E.ApplyClientData) always runs without them, on the game's
-- own numbers.
--   stat.<field>                 healing, healingFromSpirit, crit, critMulti, haste,
--                                manaPool, mp5, oocRegen, castingShare, critPerInt
--   talent.<field>               a value as E.Talents returns it (litanyRefund = 0.1)
-- (A spell rank's own data - base heal, coefficient, cost - is not typed over: it is
-- the game's, read from its tooltips; talents and stats cover every spell.)
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- Your starting overheal per spell (Power Word: Shield's: absorb left unused), as measured on
-- Warcraft Logs: 23,617 raid boss kills of 18-25 Dec 2026 with 32,340 Holy and Discipline Priests,
-- healing and overheal summed, every boss counting the same. The two specs are within 5 points on
-- every spell both cast. SELF is Holy Binding's heal on you; Binding Heal is set as Flash Heal.
E.RAID_OVERHEAL = { RENEW = 0.39, PWS = 0.12, GH = 0.21, POH = 0.27, PENANCE = 0.27, FLASH = 0.15, BH = 0.15, POM = 0.23,
                    LESSER = 0.29, HEAL = 0.22, NOVA = 0.44, SELF = 0.67 }
-- Until 24 Dec 2026 a Raid size setting filled overheal in from one of these (5: E.DEFAULTS'). A saved
-- number that is still its size's goes to the one above (Models/Engine.lua E.MigrateSettings).
E.OLD_RAID_OVERHEAL = {
  [10] = { RENEW = 0.22, PWS = 0.08, GH = 0.09, POH = 0.11, PENANCE = 0.16, FLASH = 0.07, BH = 0.07, POM = 0.12,
           LESSER = 0.16, HEAL = 0.11, NOVA = 0.45, SELF = 0.67 },
  [40] = { RENEW = 0.45, PWS = 0.25, GH = 0.17, POH = 0.22, PENANCE = 0.28, FLASH = 0.13, BH = 0.13, POM = 0.29,
           LESSER = 0.57, HEAL = 0.11, NOVA = 0.45, SELF = 0.83 },
}

-- Talents, buffs and settings (sheet "Profile" switches) -> multipliers.
---------------------------------------------------------------------------
E.DEFAULTS = {
  level = 60,
  gear = { healing = 641, int = 270, crit = 1, haste = 0, mp5 = 18, spirit = 352, spelldamage = 300 },
  buffs = { manaSpring = true, divineSpirit = true, wisdom = true, critAura = true, arcaneInt = true,
            kings = true, mark = true, ampMagic = false, dampMagic = false, shadowSpirit = true },
  -- talent ranks as on the sheet's Profile E19:F42
  talents = { twinDisciplines = 5, improvedPWS = 2, mentalAgility = 3, innerFocus = 1, meditation = 3,
              mentalStrength = 5, soulWarding = 0, penance = 0, divineAegis = 0,
              improvedRenew = 3, holySpecialization = 5, divineFury = 5, inspiration = 3,
              improvedHealing = 3, litanyOfLight = 2, spiritualGuidance = 5, spiritualHealing = 3,
              prayerOfMending = 1, bindingHeal = 1, renewedHope = 0 },
  consumables = { spiritFood = true, intFood = false, healingFood = false, distilledWisdom = true,
                  brilliantManaOil = true, blessedWizardOil = false, brilliantWizardOil = false,
                  darkRune = false, elixirOwl = true, elixirWhale = false, greaterClerics = false,
                  greaterMageblood = false, kreegsStout = true, spiritOfZanza = false,
                  naturalAggression = false },
  race = { human = true, dwarf = false, gnome = false, troll = false },
  settings = {
    fightLength = 300, pullEvery = 600, pomHits = 3, groupHits = 5, innervate = false, majorManaPotions = true, cheapManaPotions = false,
    manaTidesInGroup = 1, powerInfusionOut = false, includeInspiration = true,
    tankArmor = 6000, tankRawDTPS = 1200, inspirationIntoTank = 0.8,
    overheal = { RENEW = 0.25, PWS = 0.15, GH = 0.25, POH = 0.35, PENANCE = 0.25, BH = 0.25,
                 FLASH = 0.25, NOVA = 0.45, POM = 0.15, LESSER = 0.25, HEAL = 0.25,
                 -- Holy Binding's heal on you (Flash Heal on another target): you are rarely hurt
                 SELF = 0.85 },
    -- Litany of Light: share of a heal's casts that follow a DIFFERENT heal. Rotations work
    -- it out from their own spell mix; this is only used when a spell is looked at alone.
    litanyAlternation = 0.5,
    shieldWasteV2 = true, defaultsV3 = true,  -- see E.MigrateSettings (Models/Engine.lua)
    imperfectPlay = 0.8, -- the sheet's factor for downtime you actually use under the 5-second rule
  },
}

E.OLD_RAID_OVERHEAL[5] = copy(E.DEFAULTS.settings.overheal)

-- What the settings start at, measured like E.RAID_OVERHEAL above: heals from one Prayer of Mending
-- (every hit, overheal too; cut short by the next cast), people one Prayer of Healing and one Holy
-- Nova hit, and the share of heals Litany of Light gives mana back on.
E.RAID_DEFAULTS = { pomHits = 3.74, pohHits = 4.77, novaHits = 2.94, litanyAlternation = 0.62 }
-- What they started at before: a saved setting still at one of these moves on to the measured
-- number (Models/Engine.lua E.MigrateToLogs).
E.OLD_DEFAULTS = { pomHits = 3, litanyAlternation = 0.5,
  overheal = { RENEW = 0.26, PWS = 0.08, GH = 0.06, POH = 0.22, PENANCE = 0.21, FLASH = 0.09, BH = 0.09, POM = 0.13,
               LESSER = 0.16, HEAL = 0.11, NOVA = 0.45, SELF = 0.62 } }

local function curve(name, rank)
  local c = DATA.talents[name]
  if not c or not rank or rank <= 0 then return 0 end
  return c[math.min(rank, #c)]
end

local talentsFrom
-- o: your own values (talent.<field>); t.orig keeps what each replaced value was.
function E.Talents(tr, rules, o)
  local t = talentsFrom(tr, rules)
  if o and next(o) then
    for id, v in pairs(o) do
      local f = type(id) == "string" and id:match("^talent%.(%a+)$")
      if f and type(t[f]) == "number" and E.OverrideOK(id, v) then
        t.orig = t.orig or {}
        t.orig[f] = t[f]
        t[f] = v
      end
    end
  end
  return t
end

function talentsFrom(tr, rules)
  if (rules or E.RULES).talents == "game" then
    return {
      twinDisc = 1 + curve("twinDisciplines", tr.twinDisciplines) / 100,
      impPWS = 1 + curve("improvedPWS", tr.improvedPWS) / 100,
      mentalAgility = curve("mentalAgility", tr.mentalAgility) / 100,
      innerFocus = (tr.innerFocus or 0) > 0 and 1 or 0,
      meditation = curve("meditation", tr.meditation) / 100,
      mentalStrength = 1 + curve("mentalStrength", tr.mentalStrength) / 100,
      soulWarding = curve("soulWarding", tr.soulWarding) / 100,
      soulWardingCd = curve("soulWardingCd", tr.soulWarding),     -- seconds off PW:Shield's cooldown
      penance = (tr.penance or 0) > 0,
      daMulti = curve("divineAegis", tr.divineAegis) / 100,
      daCapPerLevel = curve("divineAegisCap", tr.divineAegis),    -- the most one target's Aegis holds, per level
      impRenew = 1 + curve("improvedRenew", tr.improvedRenew) / 100,
      holySpec = curve("holySpecialization", tr.holySpecialization) / 100,
      divineFury = curve("divineFury", tr.divineFury),            -- seconds
      inspiration = curve("inspiration", tr.inspiration) / 100,
      impHealing = curve("improvedHealing", tr.improvedHealing) / 100,
      litany = 0,                                                 -- not a discount in the game...
      litanyRefund = curve("litanyOfLight", tr.litanyOfLight) / 100, -- ...a refund (see E.LITANY_SPELLS)
      spiritualGuidance = curve("spiritualGuidance", tr.spiritualGuidance) / 100,
      spiritualHealing = 1 + curve("spiritualHealing", tr.spiritualHealing) / 100,
      pom = (tr.prayerOfMending or 0) > 0,
      bindingHeal = (tr.bindingHeal or 0) > 0,
      holyBinding = curve("holyBinding", tr.holyBinding) / 100,   -- Flash Heal also heals you this share
      renewedHope = tr.renewedHope or 0,
      renewedHopeCrit = curve("renewedHope", tr.renewedHope) / 100,
      renewedHopeCut = curve("renewedHopeCut", tr.renewedHope),   -- seconds each heal takes off Weakened Soul
      -- Power Infusion (16 Dec 2026): it also lands on you, so it is cast on cooldown and
      -- your healing (shields too) is 20% more for its 15 s (see E.Rotation)
      powerInfusion = (tr.powerInfusion or 0) > 0 and 0.2 or 0,
      costStack = "multiply",                                     -- PW:Shield's cost cuts (see costMult)
      penanceTalent = (tr.penance or 0) > 0 and 1 or 0,           -- for playstyles that need it (requires)
    }
  end
  return {   -- the sheet's values
    litanyRefund = 0, holyBinding = 0, soulWardingCd = 0, daCapPerLevel = 0, renewedHopeCut = 0,
    renewedHopeCrit = tr.renewedHope * 0.02,
    twinDisc = 1 + tr.twinDisciplines * 0.01,
    impPWS = 1 + (0.2 / 3) * tr.improvedPWS,
    mentalAgility = tr.mentalAgility * 0.03,
    innerFocus = tr.innerFocus > 0 and 1 or 0,
    meditation = tr.meditation * (0.5 / 3),
    mentalStrength = 1 + tr.mentalStrength * 0.02,
    soulWarding = tr.soulWarding > 0 and 0.15 or 0,
    penance = tr.penance > 0,
    daMulti = tr.divineAegis * 0.05,
    impRenew = 1 + tr.improvedRenew * 0.05,
    holySpec = tr.holySpecialization * 0.01,
    divineFury = tr.divineFury * 0.1,
    inspiration = tr.inspiration * (0.25 / 3),
    impHealing = tr.improvedHealing * 0.05,
    litany = tr.litanyOfLight * 0.05,
    spiritualGuidance = tr.spiritualGuidance * 0.05,
    spiritualHealing = 1 + tr.spiritualHealing * 0.03,
    pom = tr.prayerOfMending > 0,
    bindingHeal = tr.bindingHeal > 0,
    renewedHope = tr.renewedHope,
  }
end

---------------------------------------------------------------------------
-- Gear stats + buffs -> final stats (sheet Profile column C/E). In game, the
-- client gives the final stats directly and this is only used for tests and for
-- the marginal "what does +1 of a gear stat become" factors.
---------------------------------------------------------------------------
local function on(b, v) return b and v or 0 end

-- How one point of each stat ON GEAR turns into final stats, given buffs/talents.
function E.Multipliers(input)
  local b, c, r, t = input.buffs, input.consumables, input.race, E.Talents(input.talents, input.settings.rules, input.settings.overrides)
  local kings = b.kings and 1.1 or 1
  local spiritMult = kings * (r.human and 1.1 or 1) * (b.shadowSpirit and 1.15 or 1)
  local intMult = t.mentalStrength * kings
  return {
    spirit = spiritMult, int = intMult,
    healingPerSpirit = t.spiritualGuidance,         -- Spiritual Guidance
    spellDamagePerSpirit = input.talents.spiritualGuidance * 0.01,
    manaPerInt = 15 * (r.gnome and 1.05 or 1),
    critPctPerInt = override(input.settings, "stat.critPerInt")
      or ((input.settings.rules or E.RULES).critPerInt == "game" and E.CritPerInt(input.level) or 1 / 60),
    -- out-of-combat mp5 per spirit: sheet 0.64 (+40); the client fits the classic
    -- priest formula, 2.5 x (13 + spirit/4) = 32.5 + 0.625 x spirit, within 1%.
    regenPerSpirit = input.regenPerSpirit or 0.64,
  }
end

function E.Derive(input)
  local g, b, c, r, s = input.gear, input.buffs, input.consumables, input.race, input.settings
  local t = E.Talents(input.talents, input.settings.rules, input.settings.overrides)
  local m = E.Multipliers(input)

  local spirit = (g.spirit + on(b.divineSpirit, 40) + on(b.mark, 16) + on(c.spiritFood, 20)
                  + on(c.elixirWhale, 25) + on(c.kreegsStout, 25) + on(c.spiritOfZanza, 50)) * m.spirit
  local int = (on(b.mark, 16) + on(b.arcaneInt, 31) + g.int + on(c.intFood, 20) + on(c.elixirOwl, 25)
               - on(c.kreegsStout, 25) / 5) * m.int
  local healing = g.healing + on(b.ampMagic, 225) + on(b.dampMagic, -180) + spirit * m.healingPerSpirit
                  + on(c.brilliantManaOil, 30) + on(c.brilliantWizardOil, 36) + on(c.healingFood, 44)
                  + on(c.greaterClerics, 40)
  local crit = on(b.critAura, 0.03) + t.holySpec + (int * m.critPctPerInt + g.crit) / 100
               + on(c.blessedWizardOil, 0.01) + on(c.naturalAggression, 0.04) + on(c.elixirWhale, 0.02)
               + on(c.elixirOwl, 0.02) + on(r.human, 0.01)
  local haste = g.haste / 100 + on(r.troll, 0.0056)
  local mp5 = g.mp5 + on(b.manaSpring, 25) + on(b.wisdom, 40) + on(c.brilliantManaOil, 15)
              + on(c.darkRune, 50) + on(c.greaterMageblood, 20)
  local ooc = 40 + spirit * m.regenPerSpirit
  return {
    level = input.level,
    healing = healing, spelldamage = g.spelldamage + spirit * m.spellDamagePerSpirit,
    healingFromSpirit = spirit * m.healingPerSpirit,
    int = int, spirit = spirit, crit = crit, haste = haste, mp5 = mp5,
    oocRegen = ooc, combatRegen = ooc * t.meditation,
    manaPool = (int * 15 + on(c.distilledWisdom, 2000)) * (r.gnome and 1.05 or 1),
    critMulti = 1.5, -- the sheet's Dwarf crit-damage racial is set to 0 for healing
  }
end

-- +1 of a gear stat, expressed as a change in final stats (exact, because Derive is linear).
function E.StatDelta(input, stat)
  local m = E.Multipliers(input)
  local gnome = input.race.gnome and 1.05 or 1
  if stat == "healing" then return { healing = 1 } end
  if stat == "crit" then return { crit = 0.01 } end           -- +1% crit
  if stat == "haste" then return { haste = 0.01 } end         -- +1% haste
  if stat == "mp5" then return { mp5 = 1 } end
  if stat == "int" then
    local i = m.int
    return { int = i, crit = i * m.critPctPerInt / 100, manaPool = i * 15 * gnome }
  end
  if stat == "spirit" then
    -- insightShare: Insight on your weapon doubles your spirit that share of the fight (Core.lua)
    local sp = m.spirit * (1 + (input.insightShare or 0))
    -- regen while casting: Meditation's share, or the share you typed on the Math tab
    local med = override(input.settings, "stat.castingShare")
      or E.Talents(input.talents, input.settings.rules, input.settings.overrides).meditation
    return { spirit = sp, healing = sp * m.healingPerSpirit, healingFromSpirit = sp * m.healingPerSpirit,
             spelldamage = sp * m.spellDamagePerSpirit,
             oocRegen = sp * m.regenPerSpirit, combatRegen = sp * m.regenPerSpirit * med }
  end
  if stat == "spelldamage" then return { spelldamage = 1 } end
end

-- Divine Aegis per cast on one target, at crit chance c. In the game a crit leaves an
-- absorb of daMulti x the crit's amount, and one target's absorb holds at most
-- daCapPerLevel x your level: clamped per heal event (each Penance
-- bolt, Holy Binding's heal on you apart), as one crit rarely reaches it. Stacking
-- crits on the same target is not modelled: the damage it takes eats it.
local function aegisFor(heal, c, key, bodies, st, t, rules)
  if (t.daMulti or 0) <= 0 or c <= 0 then return 0 end
  if not rules.aegisFromCrit then return heal * c * t.daMulti end
  if key == "RENEW" then return 0 end     -- only direct heals leave one (its proc flags), not a HoT's ticks
  local cap = (t.daCapPerLevel or 0) * (st.level or 60)
  local n = (key == "BH") and 1 or (E.EVENTS_PER_CAST[key] or 1)
  local one = heal / (bodies or 1) / n * st.critMulti * t.daMulti   -- one event on the target
  local total = n * (cap > 0 and min(one, cap) or one)
  if (bodies or 1) > 1 then
    local more = one * (bodies - 1)
    total = total + n * (cap > 0 and min(more, cap) or more)
  end
  return total * c
end
E.AegisFor = aegisFor

-- The overheal of one cast as a whole. Flash Heal with Holy Binding also heals you
-- (its extra "body", a third of the cast): that part is wasted whenever you are at
-- full health, which is its own setting (overheal.SELF), not the spell's. The
-- sheet's rules count it at the spell's overheal.
function E.OverhealFor(key, sp, set)
  local oh = set.overheal[key] or 0
  local b = sp and sp.bodies or 1
  if b <= 1 or not (set.rules or E.RULES).selfOverheal then return oh end
  local mine = (b - 1) / b
  return oh * (1 - mine) + (set.overheal.SELF or oh) * mine
end

-- Power Word: Shield's absorb: Improved Power Word: Shield on its own amount only (E.RULES),
-- or on all of it, with Twin Disciplines on your healing power (the sheet).
local function shieldOf(base, coeff, healing, t, rules)
  if rules.impPWSOnBase then return base * t.impPWS + coeff * healing end
  return (base + coeff * (rules.twinDiscOnShield and t.twinDisc or 1) * healing) * t.impPWS
end

---------------------------------------------------------------------------
-- One spell rank at the given final stats (sheet Spells row: J..O, P, Q).
-- lean: without the working (parts), for the fight model's own sums.
---------------------------------------------------------------------------
function E.Spell(key, rankIdx, st, t, set, lean)
  local sp = tableFor(set)[key]
  local rk = sp.ranks[rankIdx]
  local gcd = 1.5 / (1 + st.haste)
  local cast
  local ct = rk.cast or sp.cast
  if ct == "gcd" then cast = gcd
  elseif ct == "gh" then cast = (3 - t.divineFury) / (1 + st.haste)
  elseif key == "GH" or key == "HEAL" then cast = (ct - t.divineFury) / (1 + st.haste)  -- Divine Fury
  else cast = ct / (1 + st.haste) end

  local rules = set.rules or E.RULES
  local full = rk.coeff or sp.coeff
  local coeff = rankCoeff(rk, sp.coeff, st.level, rules)
  local power = (full and full > 0) and coeff / full or 1
  local base = baseAt(rk, st.level)
  local rankCost = rk.cost
  local bodies = sp.bodies or ((key == "FLASH" and (t.holyBinding or 0) > 0) and (1 + t.holyBinding)) or 1
  local heal, crit = 0, st.crit
  if key == "POM" and rules.pomCrit then crit = max(0, min(1, 2 * crit - t.holySpec - rules.pomCrit)) end
  if sp.shield then heal = shieldOf(base, coeff, st.healing, t, rules)
  else
    local tm = talentMult(key, t)
    heal = (base * tm + coeff * tm * st.healing) * bodies
  end
  local expected = sp.shield and heal or heal * ((1 - crit) + crit * st.critMulti)
  local aegis = sp.shield and 0 or aegisFor(heal, crit, key, bodies, st, t, rules)
  local cm, set4 = costMult(key, t), (set.dungeon4set and 10 or 0)
  local cost = rankCost * cm - set4
  local refund, share = 0, 0
  if (t.litanyRefund or 0) > 0 and E.LITANY_SPELLS[key] then
    share = set.litanyShare and set.litanyShare[key] or set.litanyAlternation or 0.5
    refund = rankCost * t.litanyRefund * share
    cost = cost - refund
  end
  cost = max(cost, 1)        -- only your own values (Math tab) could take it lower
  local targets = sp.targets == "pomhits" and set.pomHits or sp.targets == "group" and (set[key == "POH" and "pohHits" or "novaHits"] or set.groupHits or 5) or (sp.targets or 1)
  -- Renewed Hope variants (crit chance with the talent's bonus, crits fixed at 1.5x)
  local rcrit = crit + t.renewedHopeCrit
  local expectedRH = sp.shield and heal or heal * ((1 - rcrit) + rcrit * st.critMulti)
  return {
    key = key, rank = rankIdx, name = sp.name, cast = cast, coeff = coeff, bodies = bodies,
    heal = heal,                 -- one cast, one target, non-crit
    expected = expected,         -- one target, crit-weighted
    aegis = aegis,               -- Divine Aegis absorb per target
    expectedRH = expectedRH, aegisRH = sp.shield and 0 or aegisFor(heal, rcrit, key, bodies, st, t, rules),
    cost = cost, targets = targets,
    hpm = targets * (expected + aegis) / cost,
    hpct = targets * (expected + aegis) / max(cast, gcd),
    -- the working, for the Math tab (each number is the one used above)
    parts = not lean and {
      base = base, baseCalc = rk.bp and (rk.bp + rk.ppl * max(0, ((rk.ml and rk.ml > 0) and min(st.level, rk.ml) or st.level) - rk.bl)),
      bp = rk.bp, ppl = rk.ppl, bl = rk.bl, ml = rk.ml,
      fullCoeff = full, power = power,
      healing = st.healing, talentMult = sp.shield and t.impPWS or talentMult(key, t),
      multOnBase = sp.shield and rules.impPWSOnBase and true or false,
      shield = sp.shield and true or false, crit = crit, critMulti = st.critMulti, daMulti = t.daMulti,
      aegisFromCrit = rules.aegisFromCrit and true or false, daCap = (t.daCapPerLevel or 0) * (st.level or 60),
      castBase = ct, haste = st.haste, divineFury = (key == "GH" or key == "HEAL") and t.divineFury or 0,
      rankCost = rankCost, costMult = cm, set4 = set4, refund = refund, litanyShare = share,
      litanyRefund = t.litanyRefund or 0, cast = cast,
    } or nil,
  }
end

-- Highest usable rank, or nil if the spell isn't available. If `known` is given
-- (in game: highest rank in the spellbook per spell key) it decides; otherwise
-- the level decides (tests, and the sheet).
function E.MaxRank(key, level, known, set)
  local def = tableFor(set)[key]
  if not def then return nil end              -- e.g. Binding Heal: not in Forever's game data
  if known then
    local k = known[key]
    if not k or k < 1 then return nil end
    return math.min(k, #def.ranks)
  end
  local best
  for i, rk in ipairs(def.ranks) do if rk.lvl <= level then best = i end end
  return best
end

---------------------------------------------------------------------------
-- The client's own spell tooltips. In Forever they already include your healing
-- power and talents (e.g. Renew rank 7 at 175 healing, Twin Disciplines 4/5:
-- (370 + 175) x 1.04 = 566, exactly what the tooltip says). So each tooltip is
-- an exact check of the model, and lets us correct the sheet's base heals.
---------------------------------------------------------------------------
local DESC = {
  RENEW = "of ([%d,]+) damage over",
  PWS = "absorbing ([%d,]+) damage",
  POM = "heals them for ([%d,]+)",
  PENANCE = "or ([%d,]+) healing to an ally",   -- per tick; 3 ticks
}
local function n(x) return tonumber((x:gsub(",", ""))) end

-- One target, one cast, no crit - as the tooltip states it (Penance: all ticks).
function E.ParseDesc(key, desc)
  if type(desc) ~= "string" then return nil end
  local p = DESC[key]
  if p then
    local v = desc:match(p)
    if not v then return nil end
    return n(v) * (key == "PENANCE" and 3 or 1)
  end
  local a, b = desc:match("for ([%d,]+) to ([%d,]+)")
  if a then return (n(a) + n(b)) / 2 end
  return nil
end

-- The model's number for the same thing.
function E.ModelTooltipHeal(key, rank, st, t, set)
  local tip = tipHealing(key, st, set.rules)
  if tip ~= st.healing then st = setmetatable({ healing = tip }, { __index = st }) end
  local sp = E.Spell(key, rank, st, t, set)
  return sp.heal / sp.bodies
end

-- Base heal that makes the model match the client at your current healing power.
local function baseFromClient(key, rank, h, st, t, set)
  local def = tableFor(set)[key]
  local rk = def.ranks[rank]
  local rules = set.rules or E.RULES
  local coeff = rankCoeff(rk, def.coeff, st.level, rules)
  if def.shield then
    if rules.impPWSOnBase then return (h - coeff * st.healing) / t.impPWS end
    return h / t.impPWS - coeff * (rules.twinDiscOnShield and t.twinDisc or 1) * st.healing
  end
  return h / talentMult(key, t) - coeff * tipHealing(key, st, rules)
end

-- spells = { { key=, rank=, cost=, desc=, castTime= (ms) }, ... } read from the game.
-- The game's own numbers win: every rank you know takes its cost, base heal and
-- cast time from the game, so a patch that changes a spell is picked up by itself.
-- The game data (Models/PriestData.lua) is the starting point, and what a rank
-- keeps when the game says nothing usable about it. Two guards, both quiet:
--   * a reading outside half to double the game data's is a misread (say, a
--     tooltip whose wording changed): the data stays;
--   * seen: a table kept for the session (Core.lua). A rank's first reading is
--     taken as it is. Later, a reading that jumps away from it is taken as a
--     temporary effect (a buff that cuts costs or raises heals) and the earlier
--     one stays - until the new reading has stayed the same for E.HOLD seconds
--     (longer than such buffs last), when it becomes the rank's own. So a first
--     reading taken under a buff, or a lasting change (a set bonus), still wins
--     in the end. now = the game's clock (GetTime). A new level starts over,
--     since base heals grow with level.
-- Returns one report row per spell rank (/hm check prints it).
E.SANE_LOW, E.SANE_HIGH = 0.5, 2
E.JUMP = { cost = 0.03, base = 0.05, cast = 0.03 }
E.HOLD = 120

local function sane(v, data)
  return type(v) == "number" and type(data) == "number" and data > 0
    and v / data >= E.SANE_LOW and v / data <= E.SANE_HIGH
end
local function near(a, b, tol) return math.abs(a / b - 1) <= tol end

-- v (a usable reading or nil) -> the value to use and where it came from:
-- "client" (this reading), "earlier" (held: an earlier reading), "misread", or
-- nil (the game data).
local function take(seen, id, field, v, data, level, now)
  local s = seen and seen[id]
  if seen and (not s or s.level ~= level) then s = { level = level }; seen[id] = s end
  if v ~= nil and sane(v, data) then
    if not s then return v, "client" end
    local was, tol = s[field], E.JUMP[field]
    if was == nil or near(v, was, tol) then
      s[field], s[field .. "New"], s[field .. "Since"] = v, nil, nil
      return v, "client"
    end
    local new = s[field .. "New"]
    if new and near(v, new, tol) then
      if now and s[field .. "Since"] and now - s[field .. "Since"] >= E.HOLD then
        s[field], s[field .. "New"], s[field .. "Since"] = v, nil, nil
        return v, "client"
      end
    else
      s[field .. "New"], s[field .. "Since"] = v, now
    end
    return was, "earlier"
  end
  if s and s[field] then return s[field], "earlier" end
  return nil, (v ~= nil) and "misread" or nil
end

-- Downranking: does this client's tooltip show a low rank with the penalty, or at
-- full power? Both have been seen: a level-50 Holy priest's (20 Nov 2026) showed
-- every rank at FULL power while the real heal still had the penalty (Renew rank 1:
-- tooltip 310, ticks of 17 = 85, the rule's number); level-49 dumps and a level-50
-- Shadow priest's (21 Nov 2026, Renew rank 1: 62) showed the penalty exactly. It is
-- how the client draws its tooltips, so it is decided once per reading, by the ranks
-- where the two differ a lot. nil: no such rank (then the two are close, and each
-- rank takes the nearer).
local function tooltipShowsFull(spells, st, t, set)
  local full, pen = 0, 0
  for _, c in ipairs(spells) do
    local rk = E.SPELLS[c.key] and E.SPELLS[c.key].ranks[c.rank]
    local h = rk and E.ParseDesc(c.key, c.desc)
    if h then
      local m0 = E.ModelTooltipHeal(c.key, c.rank, st, t, set)
      rk.power = 1
      local m1 = E.ModelTooltipHeal(c.key, c.rank, st, t, set)
      rk.power = nil
      if m0 > 0 and m1 / m0 > 1.1 then
        if math.abs(h - m1) < math.abs(h - m0) then full = full + 1 else pen = pen + 1 end
      end
    end
  end
  if full + pen == 0 then return nil end
  return full >= pen
end

function E.ApplyClientData(spells, st, t, set, seen, now)
  if E.ClearRunCache then E.ClearRunCache() end   -- (Models/Engine.lua: runs kept for item comparisons)
  E.SPELLS = E.copy(E.GAME_SPELLS)
  local rules = set.rules or E.RULES
  local showsFull = tooltipShowsFull(spells, st, t, set)
  local report = {}
  for _, c in ipairs(spells) do
    local def = E.SPELLS[c.key]
    local rk = def and def.ranks[c.rank]
    if rk then
      local id = c.key .. ":" .. c.rank
      local mult = costMult(c.key, t)
      local set4 = set.dungeon4set and 10 or 0
      local row = { key = c.key, rank = c.rank, dataCost = rk.cost * mult - set4, rawCost = rk.cost, clientCost = c.cost,
                    dataBase = baseAt(rk, st.level), dataCast = rk.cast }

      -- Cost. The game's already has your talents in it (Improved Healing: 15% off
      -- Lesser Heal, Heal, Greater Heal, Penance and Prayer of Mending), so they are
      -- taken back out and the model applies them again. 0 (Inner Focus) says nothing.
      local raw = (c.cost and c.cost > 0 and mult > 0) and (c.cost + set4) / mult or nil
      local cost, costFrom = take(seen, id, "cost", raw, rk.cost, st.level, now)
      if cost then rk.cost = cost end
      row.costFrom = costFrom

      -- Cast time. The game's has your haste and Divine Fury in it; both are taken
      -- back out. Instant and channelled spells say 0, and keep the data's.
      local ct
      if type(rk.cast) == "number" and c.castTime and c.castTime > 0 then
        local df = (c.key == "GH" or c.key == "HEAL") and t.divineFury or 0
        ct = c.castTime / 1000 * (1 + st.haste) + df
        -- the game gives whole milliseconds after haste: within 1% is the data's
        if math.abs(ct / rk.cast - 1) <= 0.01 then ct = rk.cast else ct = math.floor(ct * 100 + 0.5) / 100 end
        row.clientCast = ct
      end
      local cast, castFrom = take(seen, id, "cast", ct, type(rk.cast) == "number" and rk.cast or nil, st.level, now)
      if cast then rk.cast = cast end
      row.castFrom = castFrom

      -- Base heal: what makes the model heal exactly what the tooltip says, at
      -- your healing power and talents (the tooltip has both in it).
      local h = E.ParseDesc(c.key, c.desc)
      local base
      if h then
        row.client = h
        row.model = E.ModelTooltipHeal(c.key, c.rank, st, t, set)
        row.diff = row.client / row.model - 1
        local full = rk.coeff or def.coeff
        local rulePower = (full and full > 0) and E.Downrank(full, rk, st.level, rules) / full or 1
        local atFull = false
        if rulePower < 0.999 then
          if showsFull == nil then
            rk.power = 1
            local top = E.ModelTooltipHeal(c.key, c.rank, st, t, set)
            rk.power = nil
            atFull = math.abs(h - top) < math.abs(h - row.model)
          else
            atFull = showsFull
          end
        end
        if atFull then rk.power = 1 end
        base = baseFromClient(c.key, c.rank, h, st, t, set)
        rk.power = nil
        if atFull then row.tooltipFull, row.rulePower = true, rulePower end
      end
      local b, baseFrom = take(seen, id, "base", base, row.dataBase, st.level, now)
      if b then rk.base = b end
      row.baseFrom = baseFrom
      if h then
        if row.tooltipFull then rk.power = 1 end
        row.after = E.ModelTooltipHeal(c.key, c.rank, st, t, set)   -- as the tooltip shows it
        rk.power = nil
      end
      row.base = baseAt(rk, st.level)
      report[#report + 1] = row
    end
  end
  return report
end

---------------------------------------------------------------------------
-- Mana budget for the fight (sheet Sim F4:O6).
---------------------------------------------------------------------------
-- E.ManaParts: the same sum, part by part (for the Math tab): key, mana, and the
-- numbers it was made from.
function E.ManaParts(st, t, set)
  local fl = set.fightLength
  local ticks = fl / 5
  local pots = E.PotionPlan(st, set)
  local tideN = max(1, ceil((fl - 5) / 300))
  local innN = max(1, ceil((fl - 15) / 360))
  -- settings.smoothCounts (19 Dec 2026): a fight doesn't end on a fixed second, so a cooldown counts
  -- its expected uses (a 181 s fight isn't a whole second Mana Tide or Power Infusion more than 180 s);
  -- nil (the sheet, the tests): whole uses, the last one in the fight's last second
  if set.smoothCounts then tideN, innN = max(0.5, (fl - 5) / 300 + 0.5), max(0.5, (fl - 15) / 360 + 0.5) end
  local innEach = (set.innervate and 1 or 0) * (st.oocRegen * 5 - st.combatRegen) * 4
  local piN = max(1, fl / 180)
  -- Power Infusion costs 20% of base mana (the game data; 275 at 60); the sheet says 250
  local piCost = (set.rules or E.RULES).table == "sheet" and 250 or math.floor(0.2 * E.BaseMana(st.level) + 0.5)
  -- Mana Tide Totem: 290 a tick on the sheet, 363 since 16 Dec 2026 (25% more)
  local tideTick = (set.rules or E.RULES).table == "sheet" and 290 or 363
  -- with the talent you cast it on cooldown (it buffs you as well); without, only if you say you do
  local piOn = set.powerInfusionOut or (t and (t.powerInfusion or 0) > 0)
  local parts = {
    { key = "pool", mana = st.manaPool },
    { key = "mp5", mana = ticks * st.mp5, ticks = ticks, per = st.mp5 },
    { key = "casting", mana = ticks * st.combatRegen, ticks = ticks, per = st.combatRegen },
    { key = "potions", mana = pots.mana, n = pots.sheet and pots.sheet.n or pots.count,
      per = pots.sheet and pots.sheet.per or nil, plan = pots },
    { key = "manaTide", mana = tideN * set.manaTidesInGroup * tideTick * 4, n = tideN * set.manaTidesInGroup, per = tideTick * 4 },
    { key = "innervate", mana = innN * innEach, n = set.innervate and innN or 0, per = innEach },
    { key = "powerInfusion", mana = piOn and -piCost * piN or 0, n = piOn and piN or 0, per = -piCost },
  }
  for _, p in ipairs(E.RaidManaParts(set, tideN * set.manaTidesInGroup)) do parts[#parts + 1] = p end
  return parts
end

function E.ManaBudget(st, t, set)
  local sum = 0
  for _, p in ipairs(E.ManaParts(st, t, set)) do sum = sum + p.mana end
  return sum
end

---------------------------------------------------------------------------
-- Rotations (sheet Sim blocks). Each step casts a spell as many times as its cap,
-- the remaining mana and the remaining GCDs allow, in priority order; the last
-- step fills. Leftover GCDs become regen time under the 5-second rule, which buys
-- a few more filler casts (sheet "5sr estimation").
---------------------------------------------------------------------------
-- auto = this step's rank is chosen by the model (game rules): the rank that
-- makes the playstyle heal most. sheetOnly = kept for the sheet tests, not offered.
E.ROTATIONS = {
  renew = { name = "Renew filler",
    help = "Renew on whoever needs it; Greater Heal twice a minute for the tank.",
    steps = { { "POM", cap = 10, needs = "pom", tank = 1, auto = true },
              { "PENANCE", cap = 12, needs = "penance", tank = 3, auto = true },
              { "BH", cap = 30, needs = "bindingHeal", tank = 1, auto = true },
              { "GH", cap = 30, tank = 1, auto = true },
              { "RENEW", fill = true, auto = true } } },
  ghFill = { name = "Greater Heal filler",
    help = "Greater Heal most of the time, on the tank: big, slow, mana-efficient heals.",
    steps = { { "POM", cap = 10, needs = "pom", tank = 1, auto = true },
              { "PENANCE", cap = 12, needs = "penance", tank = 3, auto = true },
              { "BH", cap = 30, needs = "bindingHeal", tank = 1, auto = true },
              { "GH", fill = true, tank = 1, auto = true } } },
  flashFill = { name = "Flash Heal filler",
    help = "Flash Heal most of the time: fast heals, more healing per second, less per mana.",
    steps = { { "POM", cap = 10, needs = "pom", tank = 1, auto = true },
              { "PENANCE", cap = 12, needs = "penance", tank = 3, auto = true },
              { "FLASH", fill = true, tank = 1, auto = true } } },
  pohFill = { name = "Prayer of Healing filler",
    help = "Prayer of Healing most of the time, for group damage (dungeons, raid AoE). Counts 5 people " ..
      "healed per cast, minus your overheal setting.",
    steps = { { "POM", cap = 10, needs = "pom", tank = 1, auto = true },
              { "PENANCE", cap = 12, needs = "penance", tank = 3, auto = true },
              { "POH", fill = true, auto = true } } },
  -- From the sheet (Sim, third block): a rank 1 shield keeps Weakened Soul on the
  -- tank, so heals on it get Renewed Hope's extra crit. Only offered with the talent.
  rhTank = { name = "Renewed Hope tank", renewedHope = true, requires = "renewedHope",
    help = "For Discipline with Renewed Hope: a rank 1 PW:Shield keeps Weakened Soul on the tank, so " ..
      "Penance, Flash Heal and Greater Heal on it crit more often; Renew for everyone else.",
    steps = { { "POM", cap = 10, needs = "pom", tank = 1, auto = true },
              { "PENANCE", cap = 12, needs = "penance", tank = 3, auto = true },
              { "PWS", rank = 1, cap = 10, tank = 1 },
              { "BH", cap = 30, needs = "bindingHeal", tank = 1, auto = true },
              { "GH", cap = 30, tank = 1, auto = true },
              { "RENEW", fill = true, auto = true } } },
  renewDown = { name = "Renew filler (downranked)", sheetOnly = true,
    steps = { { "POM", cap = 10, needs = "pom", tank = 1 },
              { "PENANCE", cap = 12, needs = "penance", tank = 3 },
              { "BH", rank = 5, cap = 30, needs = "bindingHeal", tank = 1 },
              { "GH", rank = 3, cap = 30, tank = 1 },
              { "RENEW", rank = 7, fill = true } } },
  pwsTank = { name = "PW:Shield on tank, Renew filler", renewedHope = true,
    help = "A shield on the tank whenever Weakened Soul allows, Renew for everyone else.",
    steps = { { "POM", cap = 10, needs = "pom", tank = 1 },
              { "PENANCE", cap = 12, needs = "penance", tank = 3 },
              { "PWS", cap = 12, tank = 1 },
              { "BH", cap = 30, needs = "bindingHeal", tank = 1, auto = true },
              { "GH", cap = 30, auto = true },
              { "RENEW", fill = true, auto = true } } },
}

-- The playstyles as shipped; E.SetPlaystyles puts edited ones and yours next to them.
E.BUILTIN_ROTATIONS = {}
for k, r in pairs(E.ROTATIONS) do E.BUILTIN_ROTATIONS[k] = r end

local function gcdsFor(s, gcd) return max(s.cast, gcd) / gcd end
-- Renewed Hope's spells (the talent's own list; BH is Flash Heal)
local RH_SPELLS = { FLASH = true, LESSER = true, HEAL = true, GH = true, PENANCE = true, BH = true }   -- a cast takes at least a global cooldown

local rotationPass

-- In the game there is no Binding Heal spell: the sheet's Binding Heal step is a
-- Flash Heal with the Holy Binding talent (step "needs" bindingHeal = talent taken).
E.STEP_ALIAS = { BH = "FLASH" }

-- Litany of Light pays only when a heal follows a different heal, so its value
-- depends on the spell mix. Pass 1 finds the mix; if heals are interleaved, a
-- spell that is n of N eligible casts follows a different heal (1 - n/N) of the
-- time; pass 2 runs with those shares.
local rotationLitany

-- Playstyles pick their own ranks (game rules): for each step marked auto, try
-- every rank you know while the others stay put, keep the one that heals most;
-- two rounds. set.rankChoice (step index -> rank) skips the search, e.g. for stat
-- weights, which must compare the same playstyle with a stat raised.
-- One call's memo (set.memo): what every pass of it works out the same (the mana, the potions,
-- each spell rank's figures), kept for the call; and a pass whose result is thrown away (a rank
-- tried, Weakened Soul settling) run light: only what it heals and its Weakened Soul figures,
-- into one table used over (memo.light). 20 Dec 2026: an item's verdict ran the same sums some
-- 150 times over and left half a megabyte for the game to clear up.
-- (not with Litany of Light: its second run reads the first one's casts)
local function newMemo(t)
  return { spells = {}, canLight = (t.litanyRefund or 0) <= 0 }
end
-- What a run heals, out of a light pass's table (which the next pass uses again).
local function summary(out)
  return { eff = out.eff, raw = out.raw, hps = out.hps, ehps = out.ehps,
           ws = out.ws and { rate = out.ws.rate, uptime = out.ws.uptime, again = out.ws.again } or nil }
end

-- brief: only what the playstyle heals is wanted back (eff, raw, hps, ehps and the ranks it chose:
-- Models/Engine.lua's item comparisons), so every pass runs light. As a table it carries the memo
-- from one call to the next with the same stats, talents and settings but for the ranks (brief.memo).
function E.Rotation(rotKey, st, t, set, brief)
  local rules = set.rules or E.RULES
  if set.adaptive then return rotationLitany(rotKey, st, t, set) end
  local memo
  if type(brief) == "table" then
    memo = brief.memo
    if not memo then memo = newMemo(t); brief.memo = memo end
  else
    memo = newMemo(t)
  end
  brief = brief and memo.canLight
  if set.rankChoice or not rules.autoRanks then
    if set.memo then return rotationLitany(rotKey, st, t, set) end
    local s1 = {}
    for k, v in pairs(set) do s1[k] = v end
    s1.memo = memo
    if not brief then return rotationLitany(rotKey, st, t, s1) end
    memo.light = true
    local out = rotationLitany(rotKey, st, t, s1)
    memo.light = nil
    return out and summary(out)
  end
  local rot = E.ROTATIONS[rotKey]
  local cands = {}
  for i, step in ipairs(rot.steps) do
    if step.auto and (not step.needs or t[step.needs]) then
      local key = step[1]
      if not tableFor(set)[key] and E.STEP_ALIAS[key] then key = E.STEP_ALIAS[key] end
      local top = E.MaxRank(key, st.level, set.known, set)
      if top and top > 1 then cands[#cands + 1] = { i = i, top = top } end
    end
  end
  local s2 = {}
  for k, v in pairs(set) do s2[k] = v end
  s2.memo = memo
  s2.rankChoice = {}
  for _, c in ipairs(cands) do s2.rankChoice[c.i] = c.top end
  -- a run whose result is kept: in full, or (brief) what it heals
  local function run()
    if not brief then return rotationLitany(rotKey, st, t, s2) end
    memo.light = true
    local out = rotationLitany(rotKey, st, t, s2)
    memo.light = nil
    return out and summary(out)
  end
  local best = run()
  if not best then return nil end
  -- Weakened Soul: the search tries ranks with the last settled values (one pass
  -- each), and the ranks it keeps are run again until they settle
  local ws = best.ws and best.ws.again
  if ws then s2.wsRate, s2.wsUptime = best.ws.rate, best.ws.uptime end
  -- the same ranks with the same Weakened Soul figures give the same run: the second round
  -- mostly tries what the first did, so what each healed is kept
  -- (tried[ranks] = { { rate, uptime, eff, the run when it wasn't a light one } })
  local tried, parts = {}, {}
  local function try()
    for j, c in ipairs(cands) do parts[j] = s2.rankChoice[c.i] end
    local key = table.concat(parts, ",")
    local list = tried[key]
    if list then
      for _, h in ipairs(list) do
        if h[1] == s2.wsRate and h[2] == s2.wsUptime then return h[3] or nil, h[4] end
      end
    else
      list = {}
      tried[key] = list
    end
    local pause = E.breathe   -- (the bag arrows' work, a little each frame: Models/Engine.lua)
    if pause then pause() end
    memo.light = memo.canLight
    local res = rotationLitany(rotKey, st, t, s2)
    memo.light = nil
    local eff = res and res.eff
    if memo.canLight then res = nil end
    list[#list + 1] = { s2.wsRate, s2.wsUptime, eff or false, res }
    return eff, res
  end
  for _ = 1, 2 do
    for _, c in ipairs(cands) do
      local keep = s2.rankChoice[c.i]
      for r = 1, c.top do
        if r ~= keep then
          s2.rankChoice[c.i] = r
          local eff, res = try()
          if eff and eff > best.eff + 1e-9 then
            -- it heals more: the run again, to keep
            res = res or run()
            best, keep = res, r
            if ws and res.ws then s2.wsRate, s2.wsUptime = res.ws.rate, res.ws.uptime end
          end
        end
      end
      s2.rankChoice[c.i] = keep
    end
  end
  if ws then
    s2.wsRate, s2.wsUptime = nil, nil
    best = run() or best
  end
  best.rankChoice = s2.rankChoice
  return best
end

-- Weakened Soul on the tank (rules.weakenedSoul): how long it lasts depends on the
-- Renewed Hope heals that cut it, and how often the tank is shielded on how long it
-- lasts, so the pass runs again with what the last one counted (it settles fast).
local WS_PASSES = 3
E.SetWSPasses = function(n) WS_PASSES = n end   -- tests
local function rotationWS(rotKey, st, t, set)
  local out = rotationPass(rotKey, st, t, set)
  if not (out and out.ws and out.ws.again) or set.wsRate then return out end
  -- a fixed number of passes, so stat weights (two runs, a stat apart) see no
  -- jump from one stopping a pass earlier than the other
  local memo = set.memo
  if not memo then
    local s2 = {}
    for k, v in pairs(set) do s2[k] = v end
    for _ = 1, WS_PASSES do
      s2.wsRate, s2.wsUptime = out.ws.rate, out.ws.uptime
      out = rotationPass(rotKey, st, t, s2)
    end
    return out
  end
  -- (E.Rotation's memo: the last pass's figures go through it, not a copy of the settings, and
  -- only the last pass's result is kept, so the ones before it run light)
  local was = memo.light
  for i = 1, WS_PASSES do
    memo.wsRate, memo.wsUptime = out.ws.rate, out.ws.uptime
    if memo.canLight then memo.light = was or i < WS_PASSES end
    out = rotationPass(rotKey, st, t, set)
  end
  memo.wsRate, memo.wsUptime, memo.light = nil, nil, was
  return out
end

-- a run's casts of the spells Litany of Light refunds (its filler's pauses too)
local LITANY_PASSES = 2
local function litanyCounts(r)
  local counts, total = {}, 0
  for _, s in ipairs(r.steps) do
    if E.LITANY_SPELLS[s.key] then counts[s.key] = (counts[s.key] or 0) + s.casts; total = total + s.casts end
  end
  for i, n in pairs(r.pauseBy or {}) do
    local s
    for _, x in ipairs(r.steps) do if x.stepIndex == i then s = x; break end end
    if s and E.LITANY_SPELLS[s.key] then counts[s.key] = (counts[s.key] or 0) + n; total = total + n end
  end
  if not r.pauseBy then
    local last = r.steps[#r.steps]
    if last and E.LITANY_SPELLS[last.key] then counts[last.key] = (counts[last.key] or 0) + r.fiveSecondCasts; total = total + r.fiveSecondCasts end
  end
  return { counts = counts, total = total }
end

function rotationLitany(rotKey, st, t, set)
  if (t.litanyRefund or 0) <= 0 or set.litanyShare then return rotationWS(rotKey, st, t, set) end
  local first = rotationWS(rotKey, st, t, set)
  if not first then return nil end
  local counts, total = {}, 0
  for _, s in ipairs(first.steps) do
    if E.LITANY_SPELLS[s.key] then counts[s.key] = (counts[s.key] or 0) + s.casts; total = total + s.casts end
  end
  local last = first.steps[#first.steps]
  if last and E.LITANY_SPELLS[last.key] then
    counts[last.key] = counts[last.key] + first.fiveSecondCasts; total = total + first.fiveSecondCasts
  end
  local set2 = {}
  for k, v in pairs(set) do set2[k] = v end
  set2.litanyShare = {}
  for key, n in pairs(counts) do set2.litanyShare[key] = total > 0 and (1 - n / total) or 0 end
  if set.memo then
    -- the kept spell figures (E.Rotation's memo) are by these shares: a spell's refund is in its cost
    local ks = {}
    for key, v in pairs(set2.litanyShare) do ks[#ks + 1] = key .. "=" .. string.format("%.17g", v) end
    table.sort(ks)
    set2.litanyId = table.concat(ks, ",")
  end
  local out = rotationWS(rotKey, st, t, set2)
  -- the plan (settings.adaptive) picks its spells again with the refund the shares give, and can move
  -- to one the first run hardly cast, with all its refund (Fable's review of the plan, 19 Dec 2026:
  -- 0.25 earned, 1.00 used), then back: the shares are the average of what the runs so far cast, so
  -- two plans that take turns settle at the mix of the two, a fixed number of times
  if set.adaptive then
    local sum, n = {}, 1
    for key in pairs(E.LITANY_SPELLS) do sum[key] = set2.litanyShare[key] or 1 end
    for _ = 1, LITANY_PASSES do
      local seen = litanyCounts(out)
      n = n + 1
      local nxt = {}
      for key in pairs(E.LITANY_SPELLS) do
        sum[key] = sum[key] + (seen.total > 0 and (1 - (seen.counts[key] or 0) / seen.total) or 0)
        nxt[key] = sum[key] / n
      end
      set2.litanyShare = nxt
      out = rotationWS(rotKey, st, t, set2)
    end
  end
  out.litanyShare = set2.litanyShare
  return out
end

-- A spell rank's figures, from the call's kept ones (kept[key][rank]) when it has them.
local function spellOf(kept, key, rank, st, t, set)
  if not kept then return E.Spell(key, rank, st, t, set) end
  local by = kept[key]
  if not by then by = {}; kept[key] = by end
  local sp = by[rank]
  if not sp then sp = E.Spell(key, rank, st, t, set, true); by[rank] = sp end
  return sp
end
local NO_PLAN = { false }   -- a block without the plan: one line, its rank the list's

function rotationPass(rotKey, st, t, set)
  local rot = E.ROTATIONS[rotKey]
  local fl = set.fightLength
  -- Potions: a Mender's Potion's healing power, averaged over the fight (heals grow
  -- in a straight line with healing power, so the average is exact); time asleep
  -- (Dreamless Sleep) can't be used for casting. Their mana is in ManaBudget.
  -- memo: this call's kept figures (E.Rotation), the same in every pass of it
  local memo = set.memo
  local pots = memo and memo.pots
  if not pots then
    pots = E.PotionPlan(st, set)
    if memo then memo.pots = pots end
  end
  if pots.healing > 0 then
    local s2 = {}
    for k, v in pairs(st) do s2[k] = v end
    s2.healing, s2.potionHealing = st.healing + pots.healing, pots.healing
    st = s2
  end
  local gcd = 1.5 / (1 + st.haste)
  -- the global cooldowns there's something to heal in (Time with something to heal)
  local free = max(0, fl - pots.sleep) * E.ActiveShare(set) * (set.busyScale or 1) / gcd
  local mana = memo and memo.mana
  if not mana then
    mana = E.ManaBudget(st, t, set)
    if memo then memo.mana = mana end
  end
  -- a spell rank's figures: once a call for each share of Litany's refund
  local kept
  if memo then
    local id = set.litanyShare and set.litanyId or ""
    kept = memo.spells[id]
    if not kept then kept = {}; memo.spells[id] = kept end
  end
  -- light: this pass's result is thrown away but for what it heals (E.Rotation): no detail kept
  local light = memo and memo.light
  local pwsOH = set.overheal.PWS
  local out
  if light then
    out = memo.scratch
    if not out then out = { steps = {} }; memo.scratch = out end
    out.name, out.mana, out.raw, out.eff, out.potions = rot.name, mana, 0, 0, pots
  else
    out = { name = rot.name, steps = {}, mana = mana, raw = 0, eff = 0, potions = pots }
  end
  local tankCasts, tankCrits, last = 0, 0, nil
  local rules = set.rules or E.RULES
  -- Weakened Soul (game rules): a shield on the tank waits for it; it lasts its
  -- lockout less what Renewed Hope's heals on the tank take off (rate: such heals a
  -- second, from the last pass); Renewed Hope's crit counts for the share of the
  -- fight it is up (uptime, from the last pass; at first: up all the time)
  local ws
  if rules.weakenedSoul then
    if light then
      ws = memo.scratchWs
      if not ws then ws = {}; memo.scratchWs = ws end
      ws.rate, ws.shields, ws.uptime = 0, 0, 0
    else
      ws = { rate = 0, shields = 0, uptime = 0 }
    end
  end
  local wsTiming = (DATA.timing or {}).PWS or {}
  local wsLen = (wsTiming.lockout or 0) / (1 + (t.renewedHopeCut or 0) * (set.wsRate or (memo and memo.wsRate) or 0))
  local wsUp = set.wsUptime or (memo and memo.wsUptime) or 1
  local shieldCd = max(0, (wsTiming.cd or 0) - (t.soulWardingCd or 0))

  -- A rotation needs its filler; without it (too low level) there is no model.
  local fillKey
  for _, step in ipairs(rot.steps) do if step.fill then fillKey = step[1] end end
  if fillKey and not tableFor(set)[fillKey] and E.STEP_ALIAS[fillKey] then fillKey = E.STEP_ALIAS[fillKey] end
  if not E.MaxRank(fillKey, st.level, set.known, set) then return nil end

  -- settings.adaptive (19 Dec 2026): the blocks are what you cast and how often at most; how many of
  -- each, and which ranks of the blocks that pick their own, is what heals most with the fight's mana
  -- and time (an LP: one variable per block and rank, a row for mana, one for time, one per block's
  -- cap; a pause to regenerate is a cast that costs time and no mana). The answer moves smoothly with
  -- mana and time, so a stat's worth does too. nil (the sheet, the tests): the blocks in order.
  local plan
  if set.adaptive then
    local vars, c, A, b, capOf = {}, {}, { {}, {} }, { max(0, mana), max(0, free) }, {}
    -- what the plan's casts are worth beyond their own healing, so it counts what the fight model
    -- counts: Power Infusion's share on top of every cast, and Inspiration from crits on the tank
    -- (a curve that flattens: 1 - exp, as straight pieces, each a variable with its own worth)
    local piMul = 1
    if (t.powerInfusion or 0) > 0 then
      local casts = set.smoothCounts and max(1, fl / 180) or max(1, ceil(fl / 180))
      piMul = 1 + t.powerInfusion * min(1, 15 * casts / (fl * E.ActiveShare(set)))
    end
    local inspRow, inspSaved
    if set.includeInspiration and t.inspiration > 0 and (set.inspirationIntoTank or 0) > 0 then
      local a0 = set.tankArmor
      local a1 = a0 * (1 + t.inspiration)
      inspSaved = (set.tankRawDTPS * (1 - a0 / (a0 + 7285)) - set.tankRawDTPS * (1 - a1 / (a1 + 7285))) * fl
      inspRow = 3
      A[3], b[3] = {}, 0
    end
    local bestPause
    for i, step in ipairs(rot.steps) do
      local key = step[1]
      if not tableFor(set)[key] and E.STEP_ALIAS[key] then key = E.STEP_ALIAS[key] end
      local top = E.MaxRank(key, st.level, set.known, set)
      if top and (not step.needs or t[step.needs]) then
        local lo, hi = top, top
        if step.auto then lo = 1 elseif step.rank then lo = math.min(step.rank, top); hi = lo end
        local cap = step.cap
        if ws and key == "PWS" and not step.fill then
          local least = max(gcd, shieldCd, step.tank and wsLen or 0)
          cap = step.onCd and least or max(cap or 0, least)
        end
        local row
        if cap and not step.fill then
          row = #A + 1
          A[row], b[row] = {}, fl * E.ActiveShare(set) * E.CooldownUse(key, set) / cap
          capOf[i] = b[row]
        end
        local useRH
        if rot.custom then useRH = step.rh and true or false
        else useRH = rot.renewedHope and key ~= "POM" and key ~= "RENEW" and key ~= "PWS" end
        if ws then useRH = useRH and step.tank and RH_SPELLS[key] and true or false end
        local up = useRH and (ws and wsUp or 1) or 0
        -- each rank's cast: what it heals (e), costs, takes (g) and adds to the tank's crits
        local cands = {}
        for r = lo, hi do
          local sp = E.Spell(key, r, st, t, set)
          local g = (key == "PENANCE") and (2 / 1.5) or gcdsFor(sp, gcd)
          local oh = E.OverhealFor(key, sp, set)
          local e = ((sp.expected + (sp.expectedRH - sp.expected) * up) * (1 - oh)
                     + (sp.aegis + (sp.aegisRH - sp.aegis) * up) * (1 - pwsOH)) * sp.targets
          local crit = 0
          if inspRow and step.tank and not step.noCrit then
            crit = ws and (st.crit + up * t.renewedHopeCrit) or (rot.renewedHope and st.crit + t.renewedHopeCrit or st.crit)
            crit = step.tank * crit
          end
          cands[#cands + 1] = { r = r, sp = sp, g = g, oh = oh, e = e, cost = sp.cost, crit = crit }
        end
        -- a rank the plan never needs (a smaller problem, the same answer): of ranks that take the same
        -- time and give the tank the same crits, one that heals no more than another costing no more,
        -- or no more than a mix of a cheaper and a dearer one at its cost (under their line)
        local keepR = {}
        for a, x in ipairs(cands) do
          local need = true
          for b2, y in ipairs(cands) do
            if b2 ~= a and math.abs(y.g - x.g) < 1e-9 and math.abs(y.crit - x.crit) < 1e-12 and y.cost <= x.cost + 1e-9
               and y.e >= x.e - 1e-9 and (y.cost < x.cost - 1e-9 or y.e > x.e + 1e-9 or b2 < a) then need = false; break end
          end
          if need then
            for _, p1 in ipairs(cands) do
              if p1.cost < x.cost - 1e-9 and math.abs(p1.g - x.g) < 1e-9 and math.abs(p1.crit - x.crit) < 1e-12 then
                for _, p2 in ipairs(cands) do
                  if p2.cost > x.cost + 1e-9 and math.abs(p2.g - x.g) < 1e-9 and math.abs(p2.crit - x.crit) < 1e-12
                     and p1.e + (p2.e - p1.e) * (x.cost - p1.cost) / (p2.cost - p1.cost) >= x.e + 1e-9 then need = false; break end
                end
              end
              if not need then break end
            end
          end
          keepR[a] = need
        end
        for a, x in ipairs(cands) do
          local sp, g, oh, r = x.sp, x.g, x.oh, x.r
          if keepR[a] then
            local j = #vars + 1
            vars[j] = { i = i, rank = r, sp = sp, g = g }
            -- of two blocks worth the same, the one higher in the list (the tank's shield before the others')
            c[j], A[1][j], A[2][j] = x.e * piMul * (1 + 1e-7 * (#rot.steps - i)), sp.cost, g
            if row then A[row][j] = 1 end
            if x.crit ~= 0 then A[inspRow][j] = -x.crit end
          end
          -- the pauses to regenerate cast any spell without a limit (the filler; "Best for you"'s free
          -- blocks): only time, no mana, so only the one that heals most a second of them is kept
          if step.fill or not cap then
            local per = pauseCycle(sp.cost, max(sp.cast, gcd), st, set.rules)
            if per < math.huge and set.imperfectPlay > 0 then
              local val = (sp.expected * (1 - oh) + sp.aegis * (1 - pwsOH)) * sp.targets * piMul
              local tm = per / set.imperfectPlay / gcd
              if not bestPause or val / tm > bestPause.val / bestPause.tm + 1e-12 then
                bestPause = { i = i, rank = r, sp = sp, per = per, val = val, tm = tm }
              end
            end
          end
        end
      end
    end
    if bestPause then
      local j = #vars + 1
      vars[j] = { i = bestPause.i, rank = bestPause.rank, sp = bestPause.sp, pause = true, per = bestPause.per }
      c[j], A[1][j], A[2][j] = bestPause.val, 0, bestPause.tm
    end
    local nSpells = #vars
    if inspRow then
      -- crits on the tank, piece by piece: each piece's crits are worth its slope of the curve
      local k = 15 * set.inspirationIntoTank / fl
      local ups = { 0, 0.2, 0.4, 0.55, 0.7, 0.8, 0.9, 0.96, 0.99 }
      for q = 1, #ups - 1 do
        local c0, c1 = -math.log(1 - ups[q]) / k, -math.log(1 - ups[q + 1]) / k
        local j = #c + 1
        c[j] = inspSaved * (ups[q + 1] - ups[q]) / (c1 - c0)
        A[1][j], A[2][j], A[inspRow][j] = 0, 0, 1
        local row = #A + 1
        A[row], b[row] = { [j] = 1 }, c1 - c0
      end
    end
    local x, _, duals = E.LP(c, A, b)
    -- (no answer, which never happened in the model's own plans: the blocks in order, as without the plan)
    if x then plan = { byStep = {}, pause = {}, duals = duals, piMul = piMul, capOf = capOf } end
    for j, v in ipairs(x and vars or {}) do
      local nj = x and x[j] or 0
      if nj > 1e-7 then
        if v.pause then plan.pause[#plan.pause + 1] = { sp = v.sp, n = nj, per = v.per, eff = nj * c[j] / piMul, i = v.i }
        else
          local l = plan.byStep[v.i] or {}
          l[#l + 1] = { rank = v.rank, n = nj }
          plan.byStep[v.i] = l
        end
      end
    end
    -- most casts first: that rank is the block's line, another rank gets a line of its own
    for _, l in pairs(plan and plan.byStep or {}) do table.sort(l, function(p, q) return p.n > q.n end) end
  end

  local fillIdx
  for i, step in ipairs(rot.steps) do
   local picks = plan and (plan.byStep[i] or { { n = 0 } }) or NO_PLAN
   for pi, pick in ipairs(picks) do
    local key = step[1]
    if not tableFor(set)[key] and E.STEP_ALIAS[key] then key = E.STEP_ALIAS[key] end
    local top = E.MaxRank(key, st.level, set.known, set)
    local rank = top and (step.rank and math.min(step.rank, top) or top)
    if top and set.rankChoice and set.rankChoice[i] then rank = math.min(set.rankChoice[i], top) end
    if top and pick and pick.rank then rank = pick.rank end
    local enabled = rank and (not step.needs or t[step.needs])
    local sp = spellOf(kept, key, rank or 1, st, t, set)
    local perCastGcds = (key == "PENANCE") and (2 / 1.5) or gcdsFor(sp, gcd)
    local n, limit = 0, nil
    -- PW:Shield's real spacing (game rules): its cooldown (none with Soul Warding),
    -- on the tank also Weakened Soul; "on cooldown" asks for no more than that
    local cap = step.cap
    if ws and key == "PWS" and not step.fill then
      local least = max(gcd, shieldCd, step.tank and wsLen or 0)
      cap = step.onCd and least or max(cap or 0, least)
    end
    if pick then
      -- "cooldown": the block goes as often as it can (all its ranks together); "plan": as many as
      -- heal most with the fight's mana and time
      n, limit = enabled and pick.n or 0, "plan"
      local all = 0
      for _, p in ipairs(picks) do all = all + (p.n or 0) end
      if plan.capOf[i] and all >= plan.capOf[i] * (1 - 1e-6) then limit = "cooldown" end
    elseif enabled and (cap or step.fill) then   -- (a block without a cap is the plan's: the list leaves it out)
      -- a cooldown is used only when there's something to heal (Time with something to heal)
      local byCd, byMana, byTime = cap and not step.fill and fl * E.ActiveShare(set) * E.CooldownUse(key, set) / cap or math.huge,
        mana / sp.cost, free / perCastGcds
      n = min(byCd, byMana, byTime)
      limit = (n == byCd and "cooldown") or (n == byMana and "mana") or "time"
      n = max(0, n)
      -- settings.balanceFill (19 Dec 2026): shields on everyone every free global cooldown, with the
      -- filler after them: split the time left between the two so that mana and time run out together
      -- (the filler heals more a second and costs more a second), as a priest trades cheap shields for
      -- Greater Heals by the mana he has. All shields when the mana doesn't reach further, all filler
      -- when it covers that. Without it a fight ends either out of mana or out of time, and stat values
      -- jump between the two (Fable's review, /mnt/project-files/fable-review/swings.md). The maintainer's
      -- Hyjal kills: 59 shields and 8.7 Penances per 180 s; this gives about 62 shields, 8.4 Penances
      -- and 10 Greater Heals.
      local nx = rot.steps[i + 1]
      if set.balanceFill and key == "PWS" and step.onCd and not step.tank and nx and nx.fill then
        local fk = nx[1]
        if not tableFor(set)[fk] and E.STEP_ALIAS[fk] then fk = E.STEP_ALIAS[fk] end
        local ftop = E.MaxRank(fk, st.level, set.known, set)
        if ftop then
          local fr = (set.rankChoice and set.rankChoice[i + 1]) and math.min(set.rankChoice[i + 1], ftop) or ftop
          local f = spellOf(kept, fk, fr, st, t, set)
          local fg = gcdsFor(f, gcd)
          local fEff = f.expected * f.targets * (1 - E.OverhealFor(fk, f, set))
          local sEff = sp.expected * sp.targets * (1 - E.OverhealFor(key, sp, set))
          if fEff / fg > sEff / perCastGcds and f.cost / fg > sp.cost / perCastGcds then
            local nf = (mana - free / perCastGcds * sp.cost) / (f.cost - fg / perCastGcds * sp.cost)
            nf = max(0, min(free / fg, nf))
            local ns = max(0, (free - nf * fg) / perCastGcds)
            if ns < n then n, limit = ns, "balance" end
          end
        end
      end
    end
    -- Renewed Hope: the built-ins as the sheet has them (every heal but these three);
    -- a playstyle you built: only its blocks on the tank (the shielded target)
    -- (game rules: only Renewed Hope's own spells, on the tank, while Weakened Soul is up)
    local useRH
    if rot.custom then useRH = step.rh and true or false
    else useRH = rot.renewedHope and key ~= "POM" and key ~= "RENEW" and key ~= "PWS" end
    if ws then useRH = useRH and step.tank and RH_SPELLS[key] and true or false end
    local up = useRH and (ws and wsUp or 1) or 0
    local hpc = (sp.expected + (sp.expectedRH - sp.expected) * up) * sp.targets
    local da = (sp.aegis + (sp.aegisRH - sp.aegis) * up) * sp.targets
    local raw = n * hpc
    local oh = E.OverhealFor(key, sp, set)
    local eff = raw * (1 - oh) + n * da * (1 - pwsOH)
    free = free - n * perCastGcds
    mana = mana - n * sp.cost
    out.raw = out.raw + raw + n * da
    out.eff = out.eff + eff
    if not step.noCrit then
      tankCasts = tankCasts + n * (step.tank or 0)
      tankCrits = tankCrits + n * (step.tank or 0) * (st.crit + up * t.renewedHopeCrit)
    end
    if ws and useRH then ws.rate = ws.rate + n / fl end            -- Penance: the cast, not each bolt
    if ws and key == "PWS" and step.tank then ws.shields = ws.shields + n end
    if not light then
      out.steps[#out.steps + 1] = { key = key, rank = sp.rank, casts = n, raw = raw, eff = eff, enabled = enabled and true or false,
                                    cap = cap, fill = step.fill, tank = step.tank,
                                    id = tableFor(set)[key].ranks[sp.rank].id,
                                    limit = limit, perCast = hpc, aegis = da, overheal = oh,
                                    time = perCastGcds * gcd, cost = sp.cost, rh = useRH or nil, rhUp = useRH and up or nil,
                                    least = (key == "PWS" and ws) and max(gcd, shieldCd) or nil,
                                    manaBefore = mana + n * sp.cost, otherRank = pi > 1 or nil, stepIndex = i }
    end
    if step.fill and pi == 1 then last, fillIdx = sp, #out.steps end
   end
  end

  if ws then
    ws.len = wsLen
    local len = (wsTiming.lockout or 0) / (1 + (t.renewedHopeCut or 0) * ws.rate)
    ws.uptime = min(1, ws.shields * len / fl)
    -- another pass only matters with Renewed Hope heals (their crit, their cut)
    ws.again = ws.rate > 0 and ((t.renewedHopeCrit or 0) > 0 or (t.renewedHopeCut or 0) > 0)
    out.ws = ws
  end

  -- 5-second rule: unused GCDs -> pauses to regenerate -> extra filler casts
  out.freeGcds = max(0, free)
  out.pauseTime = out.freeGcds * gcd               -- time not spent casting: mana ran out first
  local per = pauseCycle(last.cost, max(last.cast, gcd), st, set.rules)
  local extra = set.imperfectPlay * out.pauseTime / per
  out.pauseCycle, out.gcd, out.manaLeft = per, gcd, mana
  -- every target the filler heals (Prayer of Healing: 5), as its own casts count them
  local pauseHeal, pauseAegis = last.expected * last.targets, last.aegis * last.targets
  local fillRaw = extra * pauseHeal
  local fillEff = fillRaw * (1 - E.OverhealFor(last.key, last, set)) + extra * pauseAegis * (1 - pwsOH)
  if plan then
    -- the plan's own pauses (it chose the rank they cast); out.pauseTime: the seconds spent on them
    extra, fillRaw, fillEff, pauseAegis, out.pauseTime = 0, 0, 0, 0, 0
    out.pauseBy, out.pauseEffBy = {}, {}   -- the pauses' casts and healing by block (step index)
    for _, p in ipairs(plan.pause) do
      out.pauseBy[p.i] = (out.pauseBy[p.i] or 0) + p.n
      out.pauseEffBy[p.i] = (out.pauseEffBy[p.i] or 0) + p.eff
      extra = extra + p.n
      fillRaw = fillRaw + p.n * p.sp.expected * p.sp.targets
      pauseAegis = pauseAegis + p.n * p.sp.aegis * p.sp.targets
      fillEff = fillEff + p.eff
      out.pauseTime = out.pauseTime + p.n * p.per / set.imperfectPlay
      last = p.sp
    end
    out.idle = out.freeGcds * gcd - out.pauseTime
    pauseHeal, pauseAegis = extra > 0 and fillRaw / extra or 0, extra > 0 and pauseAegis / extra or 0
    -- for the Math tab's line to multiply out: the pauses' own cycle and overheal (their spells and ranks)
    if extra > 0 then
      out.pauseCycleShown = out.pauseTime * set.imperfectPlay / extra
      out.pauseOverheal = fillRaw > 0 and 1 - (fillEff - extra * pauseAegis * (1 - pwsOH)) / fillRaw or 0
    end
    out.manaValue, out.timeValue = plan.duals and plan.duals[1], plan.duals and plan.duals[2] and plan.duals[2] / gcd
  end
  out.raw = out.raw + fillRaw + extra * pauseAegis
  out.pauseHeal, out.pauseAegis = pauseHeal, pauseAegis
  out.eff = out.eff + fillEff
  out.fiveSecondCasts = extra
  out.pauseEff = fillEff
  if not light then
    local fs = out.steps[fillIdx]
    fs.pauseCasts, fs.eff = extra, fs.eff + fillEff
  end

  -- Inner Focus on Prayer of Healing: free, +25% crit
  local pohRank = E.MaxRank("POH", st.level, set.known, set)
  local ifCasts = pohRank and (set.smoothCounts and max(1, fl / 180) or max(1, ceil(fl / 180))) * t.innerFocus or 0
  if ifCasts > 0 then
    local poh = spellOf(kept, "POH", pohRank, st, t, set)
    local c = st.crit + 0.25
    local h = poh.heal * ((1 - c) + c * st.critMulti) * poh.targets
    local da = aegisFor(poh.heal, c, "POH", 1, st, t, set.rules or E.RULES) * poh.targets
    local ifEff = ifCasts * (h * (1 - set.overheal.POH) + da * (1 - pwsOH))
    out.raw = out.raw + ifCasts * (h + da)
    out.eff = out.eff + ifEff
    if not light then out.innerFocus = { casts = ifCasts, rank = pohRank, eff = ifEff, perCast = h, aegis = da } end
  end

  -- Power Infusion (16 Dec 2026): it lands on you too, so with the talent it is cast on
  -- cooldown (3 min) and everything you heal or shield for its 15 s is 20% more.
  if (t.powerInfusion or 0) > 0 then
    local casts = set.smoothCounts and max(1, fl / 180) or max(1, ceil(fl / 180))
    local uptime = min(1, 15 * casts / (fl * E.ActiveShare(set)))   -- of the time you cast
    local piEff = out.eff * t.powerInfusion * uptime
    out.raw = out.raw * (1 + t.powerInfusion * uptime)
    out.eff = out.eff + piEff
    if not light then out.powerInfusion = { casts = casts, uptime = uptime, bonus = t.powerInfusion, eff = piEff } end
  end

  -- Inspiration: crits on the tank raise its armor by 25%; the damage it no
  -- longer takes counts as healing.
  out.inspiration = 0
  if set.includeInspiration and t.inspiration > 0 then
    local rate
    if ws then rate = set.inspirationIntoTank * tankCrits / fl
    else
      local crit = rot.renewedHope and (st.crit + t.renewedHopeCrit) or st.crit
      rate = set.inspirationIntoTank * tankCasts * crit / fl
    end
    local uptime = 1 - exp(-rate * 15)
    local a0 = set.tankArmor
    local a1 = a0 * (1 + t.inspiration)
    local saved = set.tankRawDTPS * (1 - a0 / (a0 + 7285)) - set.tankRawDTPS * (1 - a1 / (a1 + 7285))
    out.inspiration = saved * uptime            -- already per second (damage per second saved)
    if not light then
      out.inspirationParts = { rate = rate, uptime = uptime, armor = a0, armorUp = a1, saved = saved, dtps = set.tankRawDTPS }
    end
    out.raw = out.raw + out.inspiration * fl
    out.eff = out.eff + out.inspiration * fl
  end

  out.hps = out.raw / fl
  out.ehps = out.eff / fl
  return out
end

---------------------------------------------------------------------------
-- Stat weights: effective HPS gained per +1 of a gear stat, found by running the
-- model again with that one stat raised (the sheet's "Weight" column).
---------------------------------------------------------------------------
E.WEIGHT_STATS = { "healing", "int", "crit", "haste", "mp5", "spirit" }

---------------------------------------------------------------------------
-- Playstyles as blocks (the Playstyles tab): a playstyle you build or edit is a
-- list of blocks, top first, the last one filling the rest:
--   def = { name, rh = true (keep Weakened Soul on the tank: Renewed Hope),
--           steps = { { spell, rank, how, n, tank }, ... } }
--   spell  a key of E.SPELLS, or BH (Flash Heal, cast only with Holy Binding)
--   rank   nil = the best rank (the model tries them), "top" = your highest, or a number
--   how    "cd" on cooldown | "up" keep it up | "pm" n times a minute |
--          "sec" every n seconds | "fill" the rest (the last block only)
--   tank   cast on the tank: its crits count for Inspiration, and with rh it gets
--          Renewed Hope's crit; PW:Shield on cooldown on one target waits for Weakened Soul
-- E.RotationFromPlaystyle turns one into the steps rotationPass runs, so nothing in
-- the fight model changes. The built-ins (E.BUILTIN_ROTATIONS) never change: an
-- edited one is saved apart and put in their place by E.SetPlaystyles.
---------------------------------------------------------------------------
E.STEP_NEEDS = { POM = "pom", PENANCE = "penance", BH = "bindingHeal" }
E.MAX_STEPS = 8
E.MAX_PLAYSTYLE_NAME = 32
local NO_RH = { POM = true, RENEW = true, PWS = true }
-- Inspiration needs a direct heal that crits: Renew's ticks and a shield never do
local NO_CRIT = { RENEW = true, PWS = true }
local TIMING = DATA.timing or {}
local GCD_FLOOR = 1.5   -- no block more often than a global cooldown

function E.StepSpellName(key)
  if key == "BH" then return "Flash Heal (Holy Binding)" end
  local sp = E.SPELLS[key]
  return sp and sp.name or tostring(key)
end

-- The spell a block casts in the game data (Binding Heal is Flash Heal).
local function dataKey(key) return key == "BH" and "FLASH" or key end
function E.StepRankCount(key)
  local sp = E.SPELLS[dataKey(key)]
  return sp and #sp.ranks or 0
end

-- Which "how often" choices a spell has: cooldown only with one, keep up only Renew.
function E.WeakenedSoulLockout() return TIMING.PWS and TIMING.PWS.lockout or 15 end

function E.StepHasCooldown(key) return (TIMING[key] and TIMING[key].cd or 0) > 0 end
function E.StepCanKeepUp(key) return (TIMING[key] and TIMING[key].dur or 0) > 0 end

-- The shortest time a block can come round again: its own cooldown, at least a GCD.
function E.StepMinEvery(key) return max(GCD_FLOOR, TIMING[key] and TIMING[key].cd or 0) end

-- Seconds between a block's casts, or nil for the filler (or a choice that can't be).
function E.StepEvery(d)
  local tm = TIMING[d.spell] or {}
  if d.how == "cd" then
    if d.spell == "PWS" and d.tank and tm.lockout then return max(tm.cd or 0, tm.lockout) end
    return (tm.cd or 0) > 0 and tm.cd or nil
  elseif d.how == "up" then return (tm.dur or 0) > 0 and tm.dur or nil
  elseif d.how == "pm" then return (tonumber(d.n) or 0) > 0 and 60 / d.n or nil
  elseif d.how == "sec" then return (tonumber(d.n) or 0) > 0 and d.n or nil end
  return nil
end

-- A block's "how often" in words: "on cooldown", "at most twice a minute", "at most
-- every 12 s" (a ceiling: a block is cast less when the mana runs out first).
function E.Seconds(v)
  local s = string.format("%.1f", v):gsub("%.0$", "")
  return s
end
function E.HowText(d)
  if d.free then return "as the mana and the time allow"
  elseif d.how == "cd" then return "on cooldown"
  elseif d.how == "up" then return "keep it up"
  elseif d.how == "fill" then return "fill the rest"
  elseif d.how == "pm" then
    return "at most " .. (d.n == 1 and "once a minute" or d.n == 2 and "twice a minute" or (tostring(d.n) .. " times a minute"))
  elseif d.how == "sec" then return "at most every " .. E.Seconds(d.n) .. " s" end
  return "?"
end

-- group heals (the others go on the tank)
local GROUP_HEALS = { RENEW = true, POH = true, NOVA = true }

-- "Prayer of Mending on cooldown on the tank, ..., then Renew to fill the rest."
function E.PlaystyleSummary(def)
  local parts, fill = {}, nil
  for _, d in ipairs(def.steps or {}) do
    local name = E.StepSpellName(d.spell) .. (type(d.rank) == "number" and (" rank " .. d.rank) or "")
    if d.how == "fill" then fill = name
    else parts[#parts + 1] = name .. " " .. E.HowText(d) .. (d.tank and " on the tank" or "") end
  end
  local s = table.concat(parts, ", ")
  if fill then s = (s ~= "" and (s .. ", then ") or "") .. fill .. " the rest of the time" end
  return (s:gsub("^%l", string.upper)) .. "."
end

function E.CleanPlaystyleName(name)
  -- no | (colour codes), and none of the export line's separators (, and ;)
  name = type(name) == "string" and name:gsub("[|,;]", ""):gsub("^%s+", ""):gsub("%s+$", "") or ""
  if name == "" or #name > E.MAX_PLAYSTYLE_NAME then return nil end
  return name
end

-- nil when a playstyle can be used, else why not (for the editor and imports).
function E.PlaystyleProblem(def)
  if type(def) ~= "table" then return "Not a playstyle." end
  if not E.CleanPlaystyleName(def.name) then return "A playstyle needs a name of 1 to " .. E.MAX_PLAYSTYLE_NAME .. " letters." end
  local steps = type(def.steps) == "table" and def.steps or {}
  if #steps == 0 then return "A playstyle needs at least one spell." end
  if #steps > E.MAX_STEPS then return "At most " .. E.MAX_STEPS .. " blocks." end
  for i, d in ipairs(steps) do
    local at = "Block " .. i .. ": "
    if type(d) ~= "table" or (not E.SPELLS[d.spell] and d.spell ~= "BH") then return at .. "unknown spell." end
    local name, nr = E.StepSpellName(d.spell), E.StepRankCount(d.spell)
    if d.rank ~= nil and d.rank ~= "top" then
      if type(d.rank) ~= "number" or d.rank < 1 or d.rank > nr or d.rank % 1 ~= 0 then
        return at .. name .. " has ranks 1 to " .. nr .. "."
      end
    end
    local last = (i == #steps)
    if d.how == "fill" then
      if not last then return at .. "only the last block can fill the rest." end
      if d.spell == "BH" then
        return "Flash Heal (Holy Binding) is cast only with that talent, so it can't fill the rest: use Flash Heal."
      end
      if E.StepHasCooldown(d.spell) then
        return name .. " has a cooldown, so it can't fill the rest: the last block needs a spell without one."
      end
    elseif last then return "The last block fills the rest: " .. name .. " is set to " .. E.HowText(d) .. "."
    elseif d.how == "cd" and not E.StepHasCooldown(d.spell) then return at .. name .. " has no cooldown."
    elseif d.how == "up" and not E.StepCanKeepUp(d.spell) then return at .. "only Renew can be kept up."
    elseif d.how == "pm" or d.how == "sec" then
      local n = tonumber(d.n)
      if not n or n <= 0 or (d.how == "pm" and n % 1 ~= 0) then return at .. "how often is missing." end
      local every, least = E.StepEvery(d), E.StepMinEvery(d.spell)
      if every < least - 1e-9 then
        return at .. name .. " can't be cast more often than every " .. E.Seconds(least) .. " s."
      end
      if every > 600 then return at .. "at most every 600 s." end
    elseif d.how ~= "cd" and d.how ~= "up" then return at .. "how often is missing." end
  end
  return nil
end

-- A warning that doesn't stop a playstyle: PW:Shield on one target more often than
-- Weakened Soul allows (the built-ins ask for this, as the sheet does). The fight
-- model waits for Weakened Soul, so such a block is cast less often than it says.
function E.StepWarning(d)
  local tm = TIMING[d.spell]
  if d.spell == "PWS" and d.tank and tm and tm.lockout and d.how ~= "fill" then
    local every = E.StepEvery(d)
    if every and every < tm.lockout - 1e-9 then
      -- the whole warning, and a short one for under the spell's name
      return "Weakened Soul keeps you from shielding the same target again for " .. E.Seconds(tm.lockout) ..
        " s; this block asks for every " .. E.Seconds(every) .. " s. The fight counts a shield only when Weakened " ..
        "Soul is gone, which Renewed Hope's heals on the tank make sooner.",
        "waits for Weakened Soul (" .. E.Seconds(tm.lockout) .. " s)"
    end
  end
end

-- def -> the playstyle the fight model runs. base: the built-in it replaces.
function E.RotationFromPlaystyle(def, base)
  local rot = { name = def.name, custom = true, renewedHope = def.rh and true or nil, steps = {},
                requires = base and base.requires, help = E.PlaystyleSummary(def) }
  for _, d in ipairs(def.steps) do
    local s = { d.spell, needs = E.STEP_NEEDS[d.spell] }
    if d.rank == nil then s.auto = true elseif type(d.rank) == "number" then s.rank = d.rank end
    -- d.free ("Best for you" with the plan): no limit but the mana and the time
    if d.how == "fill" then s.fill = true elseif not d.free then s.cap = E.StepEvery(d) end
    if d.how == "cd" then s.onCd = true end      -- the fight model works out PW:Shield's real one
    if d.tank then s.tank = d.spell == "PENANCE" and 3 or 1 end    -- Penance: 3 bolts, 3 crits
    s.rh = (def.rh and d.tank and not NO_RH[d.spell]) and true or false
    s.noCrit = NO_CRIT[d.spell] or nil
    rot.steps[#rot.steps + 1] = s
  end
  return rot
end

-- A built-in (or any playstyle the model runs) as blocks, for the editor.
function E.PlaystyleFromRotation(rot)
  local def = { name = rot.name, rh = rot.renewedHope and true or nil, steps = {} }
  for _, s in ipairs(rot.steps) do
    local d = { spell = s[1], tank = (s.tank or 0) > 0 or nil }
    if s.auto then d.rank = nil elseif s.rank then d.rank = s.rank else d.rank = "top" end
    if s.fill then d.how = "fill"
    elseif not s.cap then d.how, d.n, d.free = "sec", GCD_FLOOR, true   -- ("Best for you"'s free blocks)
    else
      local function is(how) d.how = how; local e = E.StepEvery(d); return e and math.abs(e - s.cap) < 1e-9 end
      -- a shield on cooldown is the fight model's own (s.onCd); one every few seconds
      -- that happens to match it stays every few seconds
      if not ((is("cd") and (s.onCd or s[1] ~= "PWS")) or is("up")) then
        local per = 60 / s.cap
        if math.abs(per - math.floor(per + 0.5)) < 1e-9 then d.how, d.n = "pm", math.floor(per + 0.5)
        else d.how, d.n = "sec", s.cap end
      end
    end
    def.steps[#def.steps + 1] = d
  end
  return def
end

-- Put the built-ins (or your edits of them) and your own playstyles into E.ROTATIONS.
-- custom: id -> def; edits: built-in key -> def. A saved one that can't be used
-- (a broken save) is left out; its built-in stays as shipped. The table stays the
-- same table, so everything holding it sees the change.
-- The fight as a strip (Playstyles tab): the casts the model counts, placed in
-- time by priority - each block when it is due (and while its count lasts), the
-- filler in the gaps, then once its mana is spent a filler every pause cycle
-- (the 5-second rule) with waiting in between. An illustration of the counts,
-- not a simulation: the model itself never orders casts.
--   { casts = { { t, dur, block, key, rank, pause } ... }, waits = { { t0, t1 } ... } }
function E.FightTimeline(def, base, fl)
  if not (def and base and base.steps and fl and fl > 0) then return nil end
  local gcd = base.gcd or 1.5
  local blocks, fillIdx = {}, nil
  for i, s in ipairs(base.steps) do
    local d = def.steps[s.stepIndex or i]   -- (the plan: a block's second rank is a line of its own)
    -- due: when it may go next. A limit you set (at most 8 a minute) keeps its own
    -- rhythm, catching up after a cast pushed it back; a real cooldown can't
    blocks[i] = { left = (s.enabled and s.casts or 0), dur = max(s.time or gcd, gcd), every = (not s.fill) and s.cap or nil,
                  key = s.key, rank = s.rank, due = 0, least = s.least or E.StepMinEvery(s.key) }
    if (s.fill or (d and d.how == "fill")) and not (fillIdx and s.otherRank) then fillIdx = i end
  end
  local per = base.pauseCycle or math.huge
  local pauseLeft = base.fiveSecondCasts or 0
  local out = { casts = {}, waits = {} }
  local lastFill = -math.huge
  local t, guard = 0, 0
  while t < fl - 1e-6 and guard < 5000 do
    guard = guard + 1
    local chosen, pause
    for i, b in ipairs(blocks) do
      if b.left >= 0.5 then
        if i == fillIdx then chosen = i; break end
        if t >= b.due - 1e-6 then chosen = i; break end
      end
    end
    if not chosen and fillIdx and pauseLeft >= 0.5 and t - lastFill >= per - 1e-6 then chosen, pause = fillIdx, true end
    if chosen then
      local b = blocks[chosen]
      local c = { t = t, dur = min(b.dur, fl - t), block = chosen, key = b.key, rank = b.rank, pause = pause or nil }
      out.casts[#out.casts + 1] = c
      if b.every then b.due = max(b.due + b.every, t + b.least) end
      if chosen == fillIdx then lastFill = t end
      if pause then pauseLeft = pauseLeft - 1 else b.left = b.left - 1 end
      t = t + b.dur
    else
      local nxt = math.huge
      for i, b in ipairs(blocks) do
        if b.left >= 0.5 and i ~= fillIdx and b.every then nxt = min(nxt, b.due) end
      end
      if fillIdx and pauseLeft >= 0.5 then nxt = min(nxt, lastFill + per) end
      nxt = min(nxt, fl)
      if nxt <= t + 1e-6 then nxt = fl end
      out.waits[#out.waits + 1] = { t, nxt }
      t = nxt
    end
  end
  return out
end

-- A Holy Binding block that ended up last is plain Flash Heal (the same spell; the
-- filler can't wait for a talent). Fixes a saved playstyle in place; true if it did.
function E.FixPlaystyle(def)
  local steps = type(def) == "table" and type(def.steps) == "table" and def.steps
  local last = steps and steps[#steps]
  if type(last) == "table" and last.spell == "BH" and last.how == "fill" then last.spell = "FLASH"; return true end
  return false
end

function E.SetPlaystyles(custom, edits)
  if E.ClearRunCache then E.ClearRunCache() end   -- (Models/Engine.lua: runs kept for item comparisons)
  for k in pairs(E.ROTATIONS) do E.ROTATIONS[k] = nil end
  for k, r in pairs(E.BUILTIN_ROTATIONS) do
    local ed = type(edits) == "table" and edits[k]
    E.FixPlaystyle(ed)
    if ed and not r.sheetOnly and not E.PlaystyleProblem(ed) then
      local nr = E.RotationFromPlaystyle(ed, r)
      nr.name, nr.builtin, nr.edited = r.name, k, true
      E.ROTATIONS[k] = nr
    else
      E.ROTATIONS[k] = r
    end
  end
  for id, d in pairs(type(custom) == "table" and custom or {}) do
    E.FixPlaystyle(d)
    if not E.BUILTIN_ROTATIONS[id] and not E.PlaystyleProblem(d) then
      local nr = E.RotationFromPlaystyle(d)
      nr.mine = true
      E.ROTATIONS[id] = nr
    end
  end
end

-- The export line, readable on purpose:
--   HM1:Renew + Inspiration;POM,b,cd,t;LESSER,2,20pm,t;GH,b,2pm,t;RENEW,b,fill
-- name (",rh" after it: keep Weakened Soul on the tank), then per block: spell,
-- rank (b best, h highest, or a number), how often (cd, up, fill, <n>pm, or <n>
-- seconds), and t for on the tank.
E.EXPORT_PREFIX = "HM1:"
function E.PlaystyleExport(def)
  local parts = { (E.CleanPlaystyleName(def.name) or "Playstyle") .. (def.rh and ",rh" or "") }
  for _, d in ipairs(def.steps) do
    local rank = d.rank == nil and "b" or d.rank == "top" and "h" or tostring(d.rank)
    local how = d.how == "pm" and (tostring(d.n) .. "pm") or d.how == "sec" and E.Seconds(d.n) or d.how
    parts[#parts + 1] = d.spell .. "," .. rank .. "," .. how .. (d.tank and ",t" or "")
  end
  return E.EXPORT_PREFIX .. table.concat(parts, ";")
end

-- The line back into a playstyle: def, or nil and why. Only ever read as text.
function E.PlaystyleImport(text)
  text = type(text) == "string" and text:gsub("^%s+", ""):gsub("%s+$", "") or ""
  if text:sub(1, #E.EXPORT_PREFIX):upper() ~= E.EXPORT_PREFIX then
    return nil, "That isn't a Holy Math playstyle (it starts with " .. E.EXPORT_PREFIX .. ")."
  end
  local parts = {}
  for piece in (text:sub(#E.EXPORT_PREFIX + 1) .. ";"):gmatch("([^;]*);") do parts[#parts + 1] = piece end
  local head = table.remove(parts, 1) or ""
  local name, flag = head:match("^([^,]*),?(.*)$")
  local def = { name = E.CleanPlaystyleName(name), steps = {} }
  if not def.name then return nil, "The playstyle has no name." end
  flag = (flag or ""):gsub("%s", ""):lower()
  if flag == "rh" then def.rh = true elseif flag ~= "" then return nil, "Unknown option \"" .. flag .. "\" after the name." end
  for i, piece in ipairs(parts) do
    if piece:match("%S") then
      local f = {}
      for v in (piece .. ","):gmatch("([^,]*),") do f[#f + 1] = v:gsub("%s", "") end
      local at = "Block " .. (#def.steps + 1) .. ": "
      local spell = (f[1] or ""):upper()
      if not (E.SPELLS[spell] or spell == "BH") then return nil, at .. "unknown spell \"" .. (f[1] or "") .. "\"." end
      local d = { spell = spell }
      local r = (f[2] or ""):lower()
      if r == "b" or r == "" then d.rank = nil
      elseif r == "h" then d.rank = "top"
      elseif tonumber(r) then d.rank = tonumber(r)
      else return nil, at .. "unknown rank \"" .. f[2] .. "\"." end
      local h = (f[3] or ""):lower()
      if h == "cd" or h == "up" or h == "fill" then d.how = h
      elseif h:match("^%d+pm$") then d.how, d.n = "pm", tonumber(h:match("^(%d+)"))
      elseif tonumber(h) then d.how, d.n = "sec", tonumber(h)
      else return nil, at .. "unknown \"how often\" \"" .. (f[3] or "") .. "\"." end
      for j = 4, #f do
        if f[j]:lower() == "t" then d.tank = true
        elseif f[j] ~= "" then return nil, at .. "unknown option \"" .. f[j] .. "\"." end
      end
      def.steps[#def.steps + 1] = d
    end
  end
  local problem = E.PlaystyleProblem(def)
  if problem then return nil, problem end
  return def
end

-- 16 Dec 2026 (Penance's heal doubled, Soul Warding takes 60% off the shield): the two
-- playstyles the talent search found best for a Penance build, in raids and in dungeons.
-- Offered only with Penance. Written as export lines, so they are blocks like your own.
for key, p in pairs({
  penRaid = { "HM1:Penance + raid shields,rh;POM,b,cd,t;PENANCE,b,cd,t;PWS,h,cd,t;PWS,h,cd;GH,b,fill,t",
    "For a Penance build in raids: Penance on the tank on cooldown, a shield on the tank whenever Weakened Soul " ..
    "allows, then shields on whoever takes damage next and Greater Heals on the tank, split so your mana and the " ..
    "time there's something to heal run out together (more Greater Heals when you have mana to spare). Set your " ..
    "shield waste (Math tab) to what your shields really absorb." },
  penParty = { "HM1:Penance + party shields,rh;POM,b,cd,t;PENANCE,b,cd,t;PWS,h,cd,t;PWS,h,4;GH,b,fill,t",
    "For a Penance build in dungeons: Penance and a shield on the tank on cooldown, a shield on a party member " ..
    "every 4 s, Greater Heal on the tank as the filler." },
}) do
  local rot = E.RotationFromPlaystyle(assert(E.PlaystyleImport(p[1])))
  rot.custom, rot.requires, rot.help = nil, "penanceTalent", p[2]
  E.ROTATIONS[key], E.BUILTIN_ROTATIONS[key] = rot, rot
end

---------------------------------------------------------------------------
-- "Your spells": which plan suits you, how efficient each spell is, and the
-- best mix of spells for the fight.
---------------------------------------------------------------------------

-- What one cast of a rank is worth after overheal (all targets), what it costs,
-- and how much of the fight it takes (an instant still takes a global cooldown).
local function castValue(key, rank, st, t, set)
  local sp = E.Spell(key, rank, st, t, set)
  local oh = E.OverhealFor(key, sp, set)
  local heal = (sp.expected * (1 - oh) + sp.aegis * (1 - (set.overheal.PWS or 0))) * sp.targets
  local gcd = 1.5 / (1 + st.haste)
  return heal, sp.cost, max(sp.cast, gcd), sp
end
E.CastValue = castValue

-- Per spell you know: its most mana-efficient rank and its top rank.
function E.SpellTable(st, t, set)
  local out = {}
  for key, def in pairs(tableFor(set)) do
    local top = E.MaxRank(key, st.level, set.known, set)
    if top then
      local bestR, bestHPM
      for r = 1, top do
        local heal, cost = castValue(key, r, st, t, set)
        local hpm = cost > 0 and heal / cost or math.huge
        if not bestHPM or hpm > bestHPM + 1e-9 then bestR, bestHPM = r, hpm end
      end
      local heal, cost, time = castValue(key, top, st, t, set)
      out[#out + 1] = { key = key, name = def.name, top = top, bestRank = bestR, bestHPM = bestHPM,
                        topHPM = cost > 0 and heal / cost or math.huge, topHPS = heal / time, topHeal = heal,
                        topCost = cost, topTime = time, id = def.ranks[top].id }
    end
  end
  table.sort(out, function(a, b) return a.bestHPM > b.bestHPM end)
  return out
end

-- Every rank of one spell you know, highest first: heal per cast (after
-- overheal, all targets), mana, per mana, per second, and how much of your
-- healing power it still gets (low ranks get less: see E.Downrank).
function E.SpellRanks(key, st, t, set)
  local def = tableFor(set)[key]
  local top = def and E.MaxRank(key, st.level, set.known, set)
  if not top then return {} end
  local out, bestR, bestH, bestRawR, bestRawH = {}, nil, nil, nil, nil
  for r = 1, top do
    local heal, cost, time, sp = castValue(key, r, st, t, set)
    local full = def.ranks[r].coeff or def.coeff
    local hpm = cost > 0 and heal / cost or math.huge
    -- raw, as other addons show it: before overheal, on your target(s) only (Holy Binding's
    -- heal on you apart), at the spell's full cost (no Litany of Light refund)
    local b = sp.bodies or 1
    local raw = (sp.expected + sp.aegis) / b * sp.targets
    local fullCost = cost + (sp.parts.refund or 0)          -- the spell's cost, no Litany of Light refund
    out[#out + 1] = { rank = r, heal = heal, cost = cost, hpm = hpm, hps = heal / time, time = time, id = def.ranks[r].id,
                      power = (full and full > 0) and sp.coeff / full or 1, lvl = def.ranks[r].lvl,
                      overheal = E.OverhealFor(key, sp, set),
                      raw = { heal = sp.heal / b, expected = sp.expected / b, targets = sp.targets,
                              onYou = sp.expected * (b - 1) / b, refund = sp.parts.refund or 0,
                              hpm = fullCost > 0 and raw / fullCost or math.huge, hps = raw / time } }
    if not bestH or hpm > bestH + 1e-9 then bestR, bestH = r, hpm end
    local rh = out[#out].raw.hpm
    if not bestRawH or rh > bestRawH + 1e-9 then bestRawR, bestRawH = r, rh end
  end
  for _, row in ipairs(out) do row.best, row.bestRaw = (row.rank == bestR), (row.rank == bestRawR) end
  table.sort(out, function(a1, b1) return a1.rank > b1.rank end)
  return out
end

-- How often a spell can be cast at most, by its cooldown (one tank for PW:Shield,
-- as in the plans: Weakened Soul keeps it to one shield per target per 15 s).
E.MIX_CAPS = { POM = 10, PENANCE = 12, PWS = 12 }

-- How many of a cooldown's casts get used in the time there's something to heal (settings:
-- penanceUse; nil = all, the sheet and the tests). Penance waits for someone hurt enough for
-- it: Casper's 8 Hyjal kills (17 Dec 2026) and the top 78 Discipline priests in Hyjal on Warcraft
-- Logs (Dec 2026) cast it 8.7 times in 180 s, 0.54 to 0.58 of what its 12 s cooldown allows over
-- the fight, so about 0.75 of the time they were casting. Prayer of Mending is cast as often as
-- they cast at all (about 0.78 of its cooldowns), so it needs nothing more.
function E.CooldownUse(key, set)
  if key == "PENANCE" and type(set.penanceUse) == "number" then return max(0.05, min(1, set.penanceUse)) end
  return 1
end

-- The mix of spells (any rank you know) that heals the most in the fight, with
-- the mana you have (pool, regen, potions, Mana Tide) and the fight's length.
-- Assumes there is always someone to heal. Time left once the mana is spent
-- becomes pauses to regenerate, which buy a few more of the most mana-efficient
-- cast (as in the plans). Inner Focus adds free Prayers of Healing.
function E.BestMix(st, t, set)
  local fl = set.fightLength
  local mana = E.ManaBudget(st, t, set)
  local vars, capRow = {}, {}
  for key in pairs(tableFor(set)) do
    local top = E.MaxRank(key, st.level, set.known, set)
    local allowed = top and (key ~= "POM" or t.pom) and (key ~= "PENANCE" or t.penance)
    if allowed then
      for r = 1, top do
        local heal, cost, time = castValue(key, r, st, t, set)
        if heal > 0 then vars[#vars + 1] = { key = key, rank = r, heal = heal, cost = cost, time = time } end
      end
    end
  end
  if #vars == 0 then return nil end
  local c, A, b = {}, { {}, {} }, { mana, fl * E.ActiveShare(set) }
  for j, v in ipairs(vars) do
    c[j] = v.heal
    A[1][j] = v.cost
    A[2][j] = v.time
  end
  for key, every in pairs(E.MIX_CAPS) do
    -- game rules: Weakened Soul's own length (the sheet's 12 s otherwise)
    if key == "PWS" and (set.rules or E.RULES).weakenedSoul then every = E.WeakenedSoulLockout() end
    local row, any = {}, false
    for j, v in ipairs(vars) do
      if v.key == key then row[j] = 1; any = true else row[j] = 0 end
    end
    if any then A[#A + 1] = row; b[#b + 1] = fl * E.ActiveShare(set) * E.CooldownUse(key, set) / every; capRow[key] = true end
  end
  local x = E.LP(c, A, b)
  if not x then return nil end

  local out = { items = {}, mana = mana, fight = fl }
  local used, spent, total = 0, 0, 0
  local bestHPM
  for j, v in ipairs(vars) do
    local n = x[j]
    if n > 0.05 then
      out.items[#out.items + 1] = { key = v.key, rank = v.rank, name = tableFor(set)[v.key].name, casts = n,
                                    heal = n * v.heal, time = n * v.time, capped = capRow[v.key] or nil }
      used, spent, total = used + n * v.time, spent + n * v.cost, total + n * v.heal
    end
    if not E.MIX_CAPS[v.key] and v.cost > 0 then
      v.cycle = pauseCycle(v.cost, v.time, st, set.rules)
      if not bestHPM or v.heal / v.cycle > bestHPM.heal / bestHPM.cycle then bestHPM = v end
    end
  end
  -- leftover time -> pauses under the 5-second rule -> a few more casts of the
  -- spell that heals most per second of "wait, regenerate, cast"
  out.pause = max(0, fl * E.ActiveShare(set) - used)   -- spare time with something to heal
  if out.pause > 1 and bestHPM and bestHPM.cycle < math.huge then
    local per = bestHPM.cycle
    local extra = set.imperfectPlay * out.pause / per
    local item
    for _, it in ipairs(out.items) do if it.key == bestHPM.key and it.rank == bestHPM.rank then item = it end end
    if not item then
      item = { key = bestHPM.key, rank = bestHPM.rank, name = tableFor(set)[bestHPM.key].name, casts = 0, heal = 0, time = 0 }
      out.items[#out.items + 1] = item
    end
    item.casts, item.heal = item.casts + extra, item.heal + extra * bestHPM.heal
    item.fromPauses = extra
    total = total + extra * bestHPM.heal
    out.pauseCasts = extra
  end
  -- Inner Focus: free Prayers of Healing (as in the plans)
  local pohRank = E.MaxRank("POH", st.level, set.known, set)
  if pohRank and t.innerFocus > 0 then
    local n = max(1, ceil(fl / 180))
    local poh = E.Spell("POH", pohRank, st, t, set)
    local cr = st.crit + 0.25
    local h = poh.heal * ((1 - cr) + cr * st.critMulti) * poh.targets * (1 - (set.overheal.POH or 0))
    out.innerFocus = { casts = n, rank = pohRank, heal = n * h }
    total = total + n * h
  end
  local casts = 0
  for _, it in ipairs(out.items) do casts = casts + it.casts end
  for _, it in ipairs(out.items) do
    it.share = casts > 0 and it.casts / casts or 0
    it.healShare = total > 0 and it.heal / total or 0
  end
  table.sort(out.items, function(a1, b1)
    if (a1.capped and 1 or 0) ~= (b1.capped and 1 or 0) then return a1.capped ~= nil end
    return a1.casts > b1.casts
  end)
  out.ehps = total / fl
  out.manaUsed = spent
  return out
end

---------------------------------------------------------------------------
-- The playstyle Holy Math counts your healing with (Core.lua): the way of using the
-- spells you can cast that heals most in your fight. It is how the numbers are
-- worked out, not advice on playing. Every mix is tried: Prayer of Mending and
-- Penance on cooldown; PW:Shield on the tank or not; Renew kept up on the tank or not
-- (when it isn't the filler); Flash Heal (Holy Binding) and Greater Heal on the tank
-- 0, 2 or 4 times a minute; each filler. A direct heal goes on the tank, Renew and
-- the group heals on anyone. Every mix runs with fixed ranks (a run that picks its
-- own ranks is 50 times dearer), then the best few pick their own ranks.
---------------------------------------------------------------------------
-- this model has the plan (settings.adaptive, Core.lua ClassDefaults). OFF (19 Dec 2026): in a raid
-- its runs took long enough for the game to stop the script ("script ran too long"); until it is
-- light enough for live play, the lists as before (Core.lua clears a saved settings.adaptive)
E.ADAPTIVE = false
E.BUSY_SCALE = true        -- haste shrinks only the time to cast in (Engine.lua E.WithHaste)
E.BEST = "best"            -- the key the best playstyle for you runs under (Core.lua)
E.BUILD_SPELLS = { "POM", "PENANCE", "PWS", "RENEW", "LESSER", "HEAL", "FLASH", "GH", "POH", "NOVA" }
local BUILD_FILL = { "RENEW", "POH", "GH", "FLASH", "HEAL", "NOVA", "LESSER" }
local BUILD_KEY = "__build"

-- Can you cast it (learned at your level, and its talent where it needs one)?
function E.BuildKnows(key, st, t, set)
  local needs = E.STEP_NEEDS[key]
  if needs and not t[needs] then return false end
  return E.MaxRank(dataKey(key), st.level, set.known, set) ~= nil
end

-- Every mix to try, as playstyles (blocks). use: { [spell] = true } (Flash Heal also
-- allows Flash Heal with Holy Binding).
function E.BuildCandidates(use, st, t, set)
  local function ok(key) return use[key == "BH" and "FLASH" or key] and E.BuildKnows(key, st, t, set) end
  local out = {}
  for _, fill in ipairs(BUILD_FILL) do
    if ok(fill) then
      local always, opts = {}, {}
      if ok("POM") then always[#always + 1] = { spell = "POM", how = "cd", tank = true } end
      if ok("PENANCE") then always[#always + 1] = { spell = "PENANCE", how = "cd", tank = true } end
      if ok("PWS") then opts[#opts + 1] = { false, { spell = "PWS", how = "cd", tank = true } } end
      if fill ~= "RENEW" and ok("RENEW") then opts[#opts + 1] = { false, { spell = "RENEW", how = "up", tank = true } } end
      if fill ~= "FLASH" and ok("BH") then
        opts[#opts + 1] = { false, { spell = "BH", how = "pm", n = 2, tank = true }, { spell = "BH", how = "pm", n = 4, tank = true } }
      end
      if fill ~= "GH" and ok("GH") then
        opts[#opts + 1] = { false, { spell = "GH", how = "pm", n = 2, tank = true }, { spell = "GH", how = "pm", n = 4, tank = true } }
      end
      -- with the tank's shield: a shield on whoever takes damage next every free global
      -- cooldown, before the filler (raids; a party's one every 4 s is the built-in's).
      -- Only with Soul Warding: at full cost it never came near (17/32, 1 to 10 min, no waste)
      local more = ok("PWS") and (t.soulWarding or 0) > 0 and #opts + 1 or nil
      if more then opts[more] = { false, { spell = "PWS", how = "cd" } } end
      local function walk(i, picked)
        if i > #opts then
          if more and picked[more] and not picked[1] then return end
          local steps = {}
          for _, d in ipairs(always) do steps[#steps + 1] = E.copy(d) end
          for j = 1, #opts do if picked[j] then steps[#steps + 1] = E.copy(picked[j]) end end
          local shield = false
          for _, d in ipairs(steps) do if d.spell == "PWS" then shield = true end end
          steps[#steps + 1] = { spell = fill, how = "fill", tank = (not GROUP_HEALS[fill]) or nil }
          out[#out + 1] = { steps = steps, rh = (shield and (t.renewedHopeCrit or 0) > 0) or nil }
          return
        end
        for _, c in ipairs(opts[i]) do picked[i] = c; walk(i + 1, picked) end
        picked[i] = nil
      end
      walk(1, {})
    end
  end
  return out
end

-- "Greater Heal filler + Shield": the filler, then what it weaves in (Prayer of
-- Mending and Penance go without saying), as many as fit the name. With shields on
-- more than the tank, those first: "Raid shields + Greater Heal".
local BUILD_WORD = { PWS = "Shield", RENEW = "Renew", BH = "Flash Heal", GH = "Greater Heal" }
function E.BuildName(def)
  local steps = def.steps
  local fill = E.StepSpellName(steps[#steps].spell)
  local name = fill .. " filler"
  for _, d in ipairs(steps) do
    if d.spell == "PWS" and not d.tank then name = (d.how == "cd" and "Raid" or "Party") .. " shields + " .. fill end
  end
  for i = 1, #steps - 1 do
    local w = BUILD_WORD[steps[i].spell]
    if steps[i].spell == "PWS" and name:find("shields") then w = nil end
    if w and #name + 3 + #w <= E.MAX_PLAYSTYLE_NAME then name = name .. " + " .. w end
  end
  return name
end

-- One playstyle through the fight model: ranks (step index -> rank) fixed, or nil
-- for it to pick its own.
local function buildRun(def, st, t, set, ranks)
  local rot = E.RotationFromPlaystyle(def)
  rot.sheetOnly = true                       -- never listed while it is there
  local s2 = set
  if ranks then
    s2 = {}
    for k, v in pairs(set) do s2[k] = v end
    s2.rankChoice = ranks
  end
  E.ROTATIONS[BUILD_KEY] = rot
  local ok, res = pcall(E.Rotation, BUILD_KEY, st, t, s2)
  E.ROTATIONS[BUILD_KEY] = nil
  return ok and res or nil
end

-- settings.adaptive (19 Dec 2026): "Best for you" is one plan over every spell you can cast, each
-- at most as often as it can go (cooldowns, Weakened Soul, Renew kept up on the tank, the rest with
-- no limit but the mana and the time: d.free); the plan picks how many of each and their ranks, so
-- there is no list to search and nothing to hop between. The playstyle kept is the blocks the plan
-- uses in any of the fights the stat values average over (a block none of them uses changes
-- nothing; one only a shorter or a longer fight uses still counts there), the free one that heals
-- most in your fight as the filler. Shields on everyone only with Soul Warding, as in the search
-- (at full cost they never came near). Fable's reviews: /mnt/project-files/fable-review/method.md,
-- plan-review.md.
local WIDE_FILL = { "GH", "HEAL", "FLASH", "LESSER", "POH", "NOVA", "RENEW" }
function E.WidestPlaystyle(use, st, t, set)
  local function ok(key) return use[key == "BH" and "FLASH" or key] and E.BuildKnows(key, st, t, set) end
  local steps = {}
  if ok("POM") then steps[#steps + 1] = { spell = "POM", how = "cd", tank = true } end
  if ok("PENANCE") then steps[#steps + 1] = { spell = "PENANCE", how = "cd", tank = true } end
  local shield = ok("PWS")
  if shield then steps[#steps + 1] = { spell = "PWS", how = "cd", tank = true } end
  if shield and (t.soulWarding or 0) > 0 then steps[#steps + 1] = { spell = "PWS", how = "cd" } end
  if ok("RENEW") then steps[#steps + 1] = { spell = "RENEW", how = "up", tank = true } end
  if ok("BH") then steps[#steps + 1] = { spell = "BH", how = "sec", n = GCD_FLOOR, tank = true, free = true } end
  local fills = {}
  for _, k in ipairs(WIDE_FILL) do
    if ok(k) then
      fills[#fills + 1] = #steps + 1
      steps[#steps + 1] = { spell = k, how = "sec", n = GCD_FLOOR, tank = (not GROUP_HEALS[k]) or nil, free = true }
    end
  end
  if #fills == 0 then return nil, "tick a spell you can cast without a cooldown (Renew or a heal) to fill the fight" end
  -- the run needs a filler (the pauses to regenerate cast it): the first free one, for now
  local function asFill(d) d.how, d.n, d.free = "fill", nil, nil end
  local function asFree(d) d.how, d.n, d.free = "sec", GCD_FLOOR, true end
  asFill(steps[fills[1]])
  table.insert(steps, table.remove(steps, fills[1]))
  local rh = (shield and (t.renewedHopeCrit or 0) > 0) or nil
  local wide = { steps = steps, rh = rh }
  -- each block's healing in each fight of the mix (your own fight: mine)
  local fights, yours = E.FightMix(set)
  local used, mine, runs = {}, nil, 0
  for fi, fs in ipairs(fights) do
    local res = buildRun(wide, st, t, fs, nil)
    runs = runs + 1
    if res then
      local per = {}
      for _, s in ipairs(res.steps) do
        local i = s.stepIndex
        local e = s.eff - (s.pauseCasts and res.pauseEff or 0)   -- (the filler's line has every pause in it)
        if i and s.casts > 0.01 then used[i] = (used[i] or 0) + e; per[i] = (per[i] or 0) + e end
      end
      for i, n in pairs(res.pauseBy or {}) do
        if n > 0.01 then
          local e = res.pauseEffBy[i] or 0
          used[i] = (used[i] or 0) + e; per[i] = (per[i] or 0) + e
        end
      end
      if fi == yours then mine = { res = res, per = per } end
    end
  end
  if not mine then return nil, "no playstyle could be worked out" end
  -- the filler: of the free blocks, the one that heals most in your fight
  -- (none cast in your fight: the one that heals most over the fights, else the first choice, Greater Heal)
  local top, topEff = #steps, -1
  for i, d in ipairs(steps) do
    local e = (mine.per[i] or 0) + 1e-6 * (used[i] or 0) + (i == #steps and 1e-9 or 0)
    if (d.free or d.how == "fill") and d.spell ~= "BH" and e > topEff then top, topEff = i, e end
  end
  local keep = {}
  for i, d in ipairs(steps) do
    if i ~= top and used[i] then keep[#keep + 1] = { d = E.copy(d), eff = used[i] } end
  end
  -- at most 8 blocks: the ones that heal least go
  while #keep > E.MAX_STEPS - 1 do
    local low = 1
    for j, k in ipairs(keep) do if k.eff < keep[low].eff then low = j end end
    table.remove(keep, low)
  end
  local out = {}
  for _, k in ipairs(keep) do
    if k.d.how == "fill" then asFree(k.d) end
    out[#out + 1] = k.d
  end
  local fill = E.copy(steps[top])
  asFill(fill)
  out[#out + 1] = fill
  local def = { steps = out, rh = rh }
  local best = { def = def, res = buildRun(def, st, t, set, nil) or mine.res }
  best = E.BestOverBuiltins(best, E.BuiltinResults(st, t, set, function(rot)
    if not rot.requires then return false end
    for _, s in ipairs(rot.steps) do
      local k = s[1]
      if not use[k == "BH" and "FLASH" or k] and E.BuildKnows(k, st, t, set) then return false end
    end
    return true
  end), 0.002)
  def = E.copy(best.def)
  if not best.builtin then def.name = E.BuildName(def) end
  local spells, unused, inIt = {}, {}, {}
  for _, d in ipairs(def.steps) do inIt[d.spell == "BH" and "FLASH" or d.spell] = true end
  for _, k in ipairs(E.BUILD_SPELLS) do
    if use[k] and E.BuildKnows(k, st, t, set) then
      spells[#spells + 1] = k
      if not inIt[k] then unused[#unused + 1] = k end
    end
  end
  def.spells = spells
  return { def = def, result = best.res, runs = runs + 1, unused = unused }
end

-- use: { [spell] = true }; yield: called between model runs (the window spreads
-- the work over frames). Returns { def (named, with the spells it was built from),
-- result, runs } or nil, why.
function E.BuildPlaystyle(use, st, input, yield)
  yield = yield or function() end
  local set = input.settings
  local t = E.Talents(input.talents, set.rules, set.overrides)
  if set.adaptive then return E.WidestPlaystyle(use, st, t, set) end
  local cands = E.BuildCandidates(use, st, t, set)
  if #cands == 0 then return nil, "tick a spell you can cast without a cooldown (Renew or a heal) to fill the fight" end
  local runs, tried = 0, {}
  for _, def in ipairs(cands) do
    local ranks = {}
    for i, d in ipairs(def.steps) do ranks[i] = E.MaxRank(dataKey(d.spell), st.level, set.known, set) or 1 end
    local res = buildRun(def, st, t, set, ranks)
    runs = runs + 1
    if res then tried[#tried + 1] = { def = def, res = res } end
    if runs % 5 == 0 then yield() end   -- (a few runs at a time: Core.lua searches in the background)
  end
  if #tried == 0 then return nil, "no playstyle could be worked out" end
  table.sort(tried, function(a, b) return a.res.ehps > b.res.ehps end)
  -- the best five, and the best three with shields on everyone, pick their own ranks:
  -- those shields at top rank rank high, and would push out a mix that its own ranks
  -- make the best (a downranked Renew filler)
  local best, again, n = tried[1], {}, { tank = 0, raid = 0 }
  for _, tr in ipairs(tried) do
    local habit = "tank"
    for _, d in ipairs(tr.def.steps) do if d.spell == "PWS" and not d.tank then habit = "raid" end end
    n[habit] = n[habit] + 1
    if n[habit] <= (habit == "tank" and 5 or 3) then again[#again + 1] = tr end
  end
  for _, tr in ipairs(again) do
    local res = buildRun(tr.def, st, t, set, nil)
    runs = runs + 1
    yield()
    if res and res.ehps > best.res.ehps then best = { def = tr.def, res = res } end
  end
  -- never below a built-in made for a talent (Penance + party shields: a shield every 4 s
  -- isn't among the mixes; the others are), without a spell you know but didn't tick (one
  -- you can't cast is left out of it, as the fight model does). Core.lua checks them all
  -- again with your stats as they are now.
  best = E.BestOverBuiltins(best, E.BuiltinResults(st, t, set, function(rot)
    if not rot.requires then return false end
    for _, s in ipairs(rot.steps) do
      local k = s[1]
      if not use[k == "BH" and "FLASH" or k] and E.BuildKnows(k, st, t, set) then return false end
    end
    return true
  end, yield))
  local def = E.copy(best.def)
  if not best.builtin then def.name = E.BuildName(def) end
  -- the spells it was built from (those you can cast), and those ticked but not in it
  local spells, unused, inIt = {}, {}, {}
  for _, d in ipairs(def.steps) do inIt[d.spell == "BH" and "FLASH" or d.spell] = true end
  for _, k in ipairs(E.BUILD_SPELLS) do
    if use[k] and E.BuildKnows(k, st, t, set) then
      spells[#spells + 1] = k
      if not inIt[k] then unused[#unused + 1] = k end
    end
  end
  def.spells = spells
  return { def = def, result = best.res, runs = runs, unused = unused }
end

return E
