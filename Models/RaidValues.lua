--[[ Holy Math - Models/RaidValues.lua
     What gear is worth to a healer in a raid, from raid logs: one table per spec, in healing
     power. Item tooltips, the bag arrows and the Stats tab use it; there is no playstyle to pick
     and no fight to set up. Plain Lua with no game calls.

     Source: 5,534 raid boss kills on Warcraft Logs (raids only, 18-25 Dec 2026, after the patch of
     16 Dec), up to 100 healers per boss and spec, simulated on 2026-12-25 with a little more of
     each stat: healers who choose their casts as the logs' did, tuned on half of the reports and
     tested on the other half (healing within 4% and mana at the end within 100 of the logs', for
     the middle healer). The values are what a point was worth to healers of the spec as they
     really played, not a rule of how one should play. Every boss counts the same; one where the
     simulated healing was more than 10% off is left out for that spec. Dungeons are not in it.
     What is only counted (casts, uses, overheal...) comes from all 23,617 kills saved.

     The table is per point of a FINAL stat (what your character sheet moves by). What a point on
     gear moves is yours: your talents, race and buffs, through the class model's E.StatDelta. So
       intellect = its mana x mana + its crit x crit
       spirit    = the healing your talents make of it + its regen x mp5
     Regen counts in full while you cast (Meditation, Reverence), and the rest of it for the share
     of the fight those healers spent out of the five-second rule (rested).
]]--

local _, ns = ...
local RV = {}

RV.KILLS = "5,534"
RV.FIGHT = 226    -- s: a boss kill (each boss's middle one, averaged); only effects with a cooldown or a duration need it
-- What a cast reaches, by setting name: gear counts with these, never with yours (those are for the
-- spell numbers). Measured, as the settings' own starting values (E.RAID_DEFAULTS of each class).
RV.REACH = { pomHits = 3.74, pohHits = 4.77, novaHits = 2.94, oathShare = 0.38, vigilHits = 4.57 }
-- Effects you click, by their buff or spell (the item data's aura): { uses in a boss kill, share of
-- the fight it was up }, by healers who wore the item. They use it about once in two kills, not each time
-- it is ready.
RV.USES = {
  [1291103] = { 0.69, 0.047 },   -- Serenity Field (28,058 healers)
  [15604] = { 0.51, 0.022 },     -- Second Wind (11,673)
  [15646] = { 0.71, 0.032 },     -- Burst of Knowledge (7,179)
  [24354] = { 0.37, 0 },         -- Blessed Prayer Beads (4,709)
  [1302205] = { 0.69, 0.032 },   -- Mindtap Talisman (3,141)
  [1302206] = { 0.69, 0.243 },   --   its intellect loss
  [24865] = { 0.82, 0 },         -- Sanctified Orb (2,410)
  [18820] = { 0.61, 0.034 },     -- Robes of Insight (1,188)
  [1317424] = { 0.31, 0 },       -- Ankh of Life (180)
  [18264] = { 0.80, 0.80 },      -- Headmaster's Charge (59): used before the pull, on at 80% of pulls
  [17252] = { 0.30, 0.204 },     -- Mark of the Dragon Lord (26)
  [1249119] = { 0, 0.389 },      -- Dormant Heart of the Mountain (561), a proc: those who wear it cast more Greater Heals
}
-- Any other: this share of the uses there was time for (those above with a cooldown up to 15 minutes
-- and 200 healers or more, every item the same), a boss pull every RV.PULL seconds. The pull is a
-- guess: the logs saved don't have every kill of a raid night.
RV.USE_RATE = 0.57
RV.PULL = 600
RV.EVEN = 1       -- less than this much healing power either way: about equal

-- mana: 1 mana in your pool; mp5: 1 mana every 5 s; crit, haste: 1%; hps: the healing a second
-- that 1 healing power gives (a proc's heal over it: healing power); rested: the share of the
-- fight out of the five-second rule; casts: a minute, by spell; potionMana: mana from potions and
-- runes in a fight; overheal: the share of the healing wasted (shields aside); insight: the share of
-- the fight Insight was up, on a weapon with it. From rested on they are counted straight from the
-- logged fights: 24,620 Holy Priests, 7,570 Discipline Priests and 14,793 Holy Paladins, every boss
-- counting the same.
RV.TABLE = {
  HOLY = { name = "Holy Priest", mana = 0.0336, mp5 = 1.45, crit = 9.64, haste = 6.97, hps = 0.157, rested = 0.127,
    potionMana = 2613, overheal = 0.30, insight = 0.220,
    casts = { RENEW = 8.02, PWS = 3.78, FLASH = 3.71, POM = 3.60, GH = 1.22, POH = 0.89, HEAL = 0.64, LESSER = 0.34, PENANCE = 0.03,
      NOVA = 0.02 } },
  DISC = { name = "Discipline Priest", mana = 0.0546, mp5 = 2.33, crit = 12.6, haste = 19.2, hps = 0.0824, rested = 0.101,
    potionMana = 2356, overheal = 0.30, insight = 0.212,
    casts = { PWS = 13.27, RENEW = 3.63, PENANCE = 2.62, FLASH = 2.34, GH = 0.68, POH = 0.52, HEAL = 0.37, LESSER = 0.19, NOVA = 0.01 } },
  PALADIN = { name = "Holy Paladin", mana = 0.0569, mp5 = 2.28, crit = 22.5, haste = 11.6, hps = 0.109, rested = 0.090,
    potionMana = 2262, overheal = 0.23, insight = 0.211,
    casts = { FLASH = 14.91, HL = 3.84, SHOCK = 3.42, VIGIL = 1.49 } },
}

-- The priest's talents by tree (wowsims' talent trees): the game gives them by name only.
RV.TREES = {
  DISC = { "Power in Light", "Wand Specialization", "Twin Disciplines", "Silent Resolve", "Holy Precision",
    "Mental Strength", "Martyrdom", "Mental Agility", "Inner Focus", "Improved Power Word: Shield", "Meditation",
    "Improved Inner Fire", "Improved Mana Burn", "Soul Warding", "Penance", "Renewed Hope", "Divine Aegis",
    "Power Infusion" },
  HOLY = { "Twilight Focus", "Improved Renew", "Holy Specialization", "Spell Warding", "Divine Fury", "Holy Nova",
    "Blessed Recovery", "Inspiration", "Holy Reach", "Improved Healing", "Searing Light", "Holy Binding",
    "Litany of Light", "Spirit of Redemption", "Spiritual Guidance", "Spiritual Healing", "Prayer of Mending" },
}

local function points(tree, byName)
  local n = 0
  for _, name in ipairs(tree) do
    local r = byName[name]
    n = n + (type(r) == "table" and tonumber(r.rank) or 0)
  end
  return n
end

-- Your spec's table: Discipline with more points in Discipline than in Holy, else Holy.
-- byName: every talent as the game gives it ({ [name] = { rank } }); without it, the talents the
-- model knows (input.talents).
function RV.For(E, input, byName)
  if E.SPELLS and E.SPELLS.VIGIL then return RV.TABLE.PALADIN end
  if not (byName and next(byName)) then
    byName = {}
    for key, name in pairs(E.TALENT_NAMES or {}) do byName[name] = { rank = input.talents and input.talents[key] or 0 } end
  end
  return points(RV.TREES.DISC, byName) > points(RV.TREES.HOLY, byName) and RV.TABLE.DISC or RV.TABLE.HOLY
end

-- A change in final stats (E.StatDelta's: crit and haste as shares) in healing power.
function RV.Final(raid, d)
  local casting = d.combatRegen or 0
  local regen = (d.mp5 or 0) + casting + raid.rested * ((d.oocRegen or 0) - casting)
  return (d.healing or 0) + (d.manaPool or 0) * raid.mana + regen * raid.mp5
    + 100 * (d.crit or 0) * raid.crit + 100 * (d.haste or 0) * raid.haste
end

-- What 1 of each stat on gear is worth to you, in healing power (crit and haste: 1%).
RV.STATS = { "healing", "int", "spirit", "mp5", "crit", "haste" }
function RV.Values(E, input, raid)
  local out = {}
  for _, stat in ipairs(RV.STATS) do out[stat] = RV.Final(raid, E.StatDelta(input, stat) or {}) end
  out.mana = raid.mana * (input.race and input.race.gnome and 1.05 or 1)   -- an enchant's +mana
  return out
end

-- What a point of intellect or spirit on gear is worth, by what it gives you: { { worth, what } },
-- adding up to RV.Values' number.
function RV.Parts(E, input, raid, stat)
  local d = E.StatDelta(input, stat) or {}
  local function part(only) return RV.Final(raid, only) end
  if stat == "int" then
    return { { part({ manaPool = d.manaPool }), "a bigger mana pool" }, { part({ crit = d.crit }), "crit" } }
  end
  return { { part({ combatRegen = d.combatRegen, oocRegen = d.oocRegen }), "mana regen" },
           { part({ healing = d.healing }), "Spiritual Guidance" } }
end

-- The same in words: "0.55 from a bigger mana pool + 0.18 from crit". What is shown adds up to the
-- worth as shown (rounded, the hundredth left over goes to the part that lost the most). nil when it
-- is all from one thing.
function RV.PartsText(E, input, raid, stat)
  local list, sum = {}, 0
  for _, p in ipairs(RV.Parts(E, input, raid, stat)) do
    sum = sum + p[1]
    if p[1] >= 0.005 then list[#list + 1] = { p[1], p[2], math.floor(p[1] * 100) } end
  end
  if #list < 2 then return nil end
  local left = math.floor(sum * 100 + 0.5)
  for _, p in ipairs(list) do left = left - p[3] end
  table.sort(list, function(a, b) return a[1] * 100 - a[3] > b[1] * 100 - b[3] end)
  for i = 1, math.min(left, #list) do list[i][3] = list[i][3] + 1 end
  table.sort(list, function(a, b) return a[1] > b[1] end)
  local out = {}
  for i, p in ipairs(list) do out[i] = string.format("%.2f from %s", p[3] / 100, p[2]) end
  return table.concat(out, " + ")
end

-- Gear stats { healing, int, spirit, mp5, crit (%), haste (%), mana } in healing power.
function RV.Worth(values, diff)
  local sum = 0
  for stat, n in pairs(diff) do sum = sum + n * (values[stat] or 0) end
  return sum
end

-- The Math tab's section: how each stat's worth comes from the table and what a point of it on
-- gear does for you. rows: the page's (Models/PriestMath.lua, Models/PaladinMath.lua).
local function num(v, d)
  local s = string.format("%." .. d .. "f", v or 0)
  if s:find("%.") then s = s:gsub("0+$", ""):gsub("%.$", "") end
  return s
end
function RV.MathRows(rows, E, S)
  local raid, v = S.raid, S.values
  if not (raid and v) then return end
  local function add(name, work, value, src) rows[#rows + 1] = { name, work, value, src or "" } end
  rows[#rows + 1] = { head = "What a stat is worth: " .. raid.name, anchor = "worth" }
  rows[#rows + 1] = { note = "In healing power: what a point was worth to healers of your spec as they really played in " .. RV.KILLS ..
    " raid boss kills on Warcraft Logs. The item tooltips use these. Your part is what a point on gear " ..
    "gives you, with your talents, race and buffs." }
  add("1 mana", "in your mana pool", num(raid.mana, 4), "logs")
  add("1 MP5", "or 1 mana every 5 s from any regen", string.format("%.2f", raid.mp5), "logs")
  add("1% crit", "", num(raid.crit, 1), "logs")
  add("1% haste", "", num(raid.haste, 1), "logs")
  add("1 healing a second", "from a proc or trinket, averaged over the fight", string.format("%.2f", 1 / raid.hps), "logs")
  local int, spi = E.StatDelta(S.input, "int"), E.StatDelta(S.input, "spirit")
  add("Healing power", "what the others are counted in", "1.00")
  add("Intellect", string.format("%s intellect: %s mana x %s + %s%% crit x %s", num(int.int, 2), num(int.manaPool, 1),
    num(raid.mana, 4), num(100 * int.crit, 4), num(raid.crit, 1)), string.format("%.2f", v.int))
  local casting = spi.combatRegen or 0
  local regen = string.format("(%s regen while casting + %d%% x %s more when not) x %s", num(casting, 3), raid.rested * 100 + 0.5,
    num((spi.oocRegen or 0) - casting, 3), num(raid.mp5, 2))
  add("Spirit", string.format("%s spirit: %s%s", num(spi.spirit, 2),
    (spi.healing or 0) > 0 and (num(spi.healing, 3) .. " healing power + ") or "", regen), string.format("%.2f", v.spirit))
  rows[#rows + 1] = { note = string.format("Regen is per 5 s. Healers in the logs spent %d%% of a fight out of the five-second rule, " ..
    "when all of your spirit regen counts.", raid.rested * 100 + 0.5) }
end

-- The raid's casts with the spells you know, shaped as a fight's result for what rolls on casts
-- (GearSolve's effects, ConsumableRank's proc enchants): steps = { { key, rank, casts, perCast } }.
-- The casts of a spell you don't know go to those you do. perCast (what Revelation's crits land on,
-- before overheal) is at RV.REACH, so no setting of yours moves what gear is worth.
function RV.Casts(E, st, t, settings, raid)
  local set = {}
  for k, v in pairs(settings) do set[k] = v end
  for k, v in pairs(RV.REACH) do set[k] = v end
  local out = { fl = RV.FIGHT, pull = RV.PULL, uses = RV.USES, useRate = RV.USE_RATE, insight = raid.insight,
                overheal = raid.overheal, steps = {},
                potions = { potionMana = raid.potionMana } }
  local all, have = 0, 0
  for key, n in pairs(raid.casts) do
    all = all + n
    local top = E.MaxRank(key, st.level, set.known, set)
    if top then
      have = have + n
      local ok, _, _, _, sp = pcall(E.CastValue, key, top, st, t, set)
      out.steps[#out.steps + 1] = { key = key, rank = top, casts = n * RV.FIGHT / 60,
        perCast = ok and sp and (sp.expected or 0) * (sp.targets or 1) or 0 }
    end
  end
  table.sort(out.steps, function(a, b) return a.key < b.key end)
  for _, s in ipairs(out.steps) do s.casts = s.casts * all / have end
  return out
end

if ns then ns.RaidValues = RV end
return RV
