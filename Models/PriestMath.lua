--[[ Holy Math - Models/PriestMath.lua
     The Math tab's page: how every number the window shows is worked out, with
     your numbers in it, and where each input comes from. It only FORMATS what
     the model already computed (E.Spell's parts, the raid values of
     Models/RaidValues.lua), so the page always adds up to what the other tabs
     show; tests/run_tests.lua checks that it does.

     E.MathPage(S, key, rank) -> rows, check
       row: { head = text, sub = (a section inside the one before) } | { note = text }
            | { label, work, value, src }
       src: "game" (read from the game now), "data" (game data via wowsims),
            "measured" (measured in game), "setting" (your setting),
            "assumption", "logs" (from raid logs), "" (worked out)
       check: the page's totals, for the tests.
]]--

local _, ns = ...
local E = ns and ns.Models and ns.Models.PRIEST
if not E then return end

local max, min, abs, floor = math.max, math.min, math.abs, math.floor

E.MATH_SOURCES = {
  game = "from the game", data = "game data", measured = "measured in game",
  setting = "your setting", assumption = "assumption", rule = "game rule", you = "typed by you", logs = "raid logs",
}

local function n0(v) return string.format("%d", floor((v or 0) + 0.5)) end
local function n1(v) return string.format("%.1f", v or 0) end
local function n2(v) return string.format("%.2f", v or 0) end
local function trim(v, d)   -- up to d decimals, no trailing zeros
  local s = string.format("%." .. (d or 3) .. "f", v or 0)
  if s:find("%.") then s = s:gsub("0+$", ""):gsub("%.$", "") end
  return s
end
local function pct(v, d) return trim((v or 0) * 100, d or 1) .. "%" end

-- An editable cell's unit: how its number is shown, and how what you type is read.
-- scale/offset: shown = (value - offset) x scale (0.188 -> 18.8%, 1.15 -> +15%).
E.MATH_UNITS = {
  int   = { fmt = function(v) return n0(v) end },
  num1  = { fmt = n1 },
  num2  = { fmt = function(v) return trim(v, 2) end },   -- 3.74, 3
  coef  = { fmt = function(v) return trim(v, 4) end },
  mult  = { fmt = function(v) return "x" .. trim(v, 2) end },
  sec   = { fmt = function(v) return trim(v, 2) .. " s" end },
  regen = { fmt = function(v) return n1(v) .. " per 5 s" end },
  pct   = { fmt = function(v) return pct(v, 2) end, scale = 100 },
  pct0  = { fmt = function(v) return pct(v, 1) end, scale = 100 },
  bonus = { fmt = function(v) return "+" .. pct(v - 1, 1) end, scale = 100, offset = 1 },
  perInt = { fmt = function(v) return trim(v, 4) .. "%" end },   -- already in percent
}
function E.MathFormat(unit, v)
  local u = E.MATH_UNITS[unit]
  return u and u.fmt(v) or tostring(v)
end
-- The number to put in the edit box (no unit signs).
function E.MathEditText(unit, v)
  local u = E.MATH_UNITS[unit] or {}
  return trim(((v or 0) - (u.offset or 0)) * (u.scale or 1), 4)
end
-- What you typed -> the model's number, or nil. "18.8", "18.8%", "x1.5", "1,234", "2.5 s" all read.
function E.MathParse(unit, text)
  local u = E.MATH_UNITS[unit]
  if not (u and type(text) == "string") then return nil end
  local t = text:gsub("[%s,]", ""):gsub("^[xX*]", ""):gsub("per5s$", ""):gsub("s$", ""):gsub("%%$", "")
  local v = tonumber(t)
  if not v then return nil end
  return v / (u.scale or 1) + (u.offset or 0)
end

-- What a profile keeps besides overheal (the Profile menu's help).
E.SPELL_SUMMARY = "Prayer of Mending bounces, people reached by group heals"

local function clientRow(S, key, rank)
  for _, r in ipairs(S.info and S.info.client or {}) do
    if r.key == key and r.rank == rank then return r end
  end
end

-- Make a row's value an editable cell. orig: the value before you typed over it
-- (nil when it is still the game's / the model's own).
local function editable(row, id, unit, raw, orig)
  row[3] = E.MathFormat(unit, raw)
  row.edit = { id = id, unit = unit, raw = raw }
  if orig ~= nil then
    row.edit.orig, row.edit.origSrc = orig, row[4]
    row[4] = "you"
  end
  return row
end
-- A setting is typed here, on the Math tab; the window has no other place for it.
local function setting(row, path, unit, raw)
  row[3] = E.MathFormat(unit, raw)
  row.edit = { setting = path, unit = unit, raw = raw }
  return row
end

local function spellName(key, set) return E.tableFor(set)[key] and E.tableFor(set)[key].name or key end

local function statsSection(rows, S)
  local st, how = S.st, S.info and S.info.how or {}
  local was = st.orig or {}
  local add = function(r) rows[#rows + 1] = r; return r end
  local function stat(label, work, field, unit, src)
    return add(editable({ label, work, "", src }, "stat." .. field, unit, st[field], was[field]))
  end
  add({ head = "Your stats", anchor = "stats" })
  local worn = E.WornNote and E.WornNote(S)
  if worn then add({ note = worn }) end
  stat("Healing power", "read from the game", "healing", "int", "game")
  if (st.healingFromSpirit or 0) > 0 then
    add({ "  of it from spirit", pct(S.t.spiritualGuidance, 0) .. " of " .. n0(st.spirit) ..
          " spirit (Spiritual Guidance, game data); Prayer of Mending's tooltip leaves it out, its heals have it",
          n1(st.healingFromSpirit), "data" })
  end
  local cp = how.critParts
  local work = "read from the game"
  if cp then
    work = pct(cp.client, 2) .. " read from the game"
    if cp.talent > 0 then work = work .. " + " .. pct(cp.talent, 0) .. " Holy Specialization" end
    if cp.included then work = work .. " (Holy Specialization already in it)" end
  end
  stat("Crit on Holy spells", work, "crit", "pct", "game")
  if cp then
    local perInt = E.Multipliers(S.input).critPctPerInt
    local typed = E.OverrideFor(S.input.settings, "stat.critPerInt")
    local src = cp.perIntFrom == "game data" and "data" or (cp.perIntFrom == "measured in game" and "measured" or "assumption")
    add(editable({ "  intellect to crit", trim(1 / perInt, 1) .. " intellect per 1% crit at level " .. st.level ..
                   " (" .. (typed and "your value" or E.MATH_SOURCES[src]) .. "); used for intellect's worth",
                   "", src }, "stat.critPerInt", "perInt", perInt, typed and cp.perInt or nil))
  end
  stat("  a crit heals for", was.critMulti and "times a normal heal (your value)"
       or "times a normal heal (checked in raid logs)", "critMulti", "mult", "logs")
  if (st.haste or 0) > 0 or was.haste then stat("Haste", "read from the game", "haste", "pct0", "game") end
  stat("Mana", "read from the game", "manaPool", "int", "game")
  local formula = 5 * (E.DATA.regen.base + E.DATA.regen.perSpirit * st.spirit)
  stat("Regen from spirit", "the game says; its formula (game data): (" .. trim(E.DATA.regen.base, 2) .. " + " ..
       n0(st.spirit) .. " spirit / " .. trim(1 / E.DATA.regen.perSpirit, 2) .. ") x 5 = " .. n1(formula),
       "oocRegen", "regen", how.regenParts and "game" or "data")
  local share = (st.oocRegen or 0) > 0 and st.combatRegen / st.oocRegen or 0
  add(editable({ "  while casting", "share of it that keeps going while you cast (Meditation and the like; from the game): " ..
                 n1(st.combatRegen) .. " per 5 s", "", "game" }, "stat.castingShare", "pct0", share, was.castingShare))
  stat("MP5", "read from the game (gear, buffs)", "mp5", "num1", "game")
end

-- The talents the model uses, once (each spell's lines say which ones it takes).
-- field, name, unit, what it does, the talent's key in your talent ranks
local TALENT_ROWS = {
  { "spiritualHealing", "Spiritual Healing", "bonus", "every heal heals more", "spiritualHealing" },
  { "impRenew", "Improved Renew", "bonus", "Renew heals more", "improvedRenew" },
  { "twinDisc", "Twin Disciplines", "bonus", "Renew, Prayer of Mending, Penance and Holy Nova heal more", "twinDisciplines" },
  { "impPWS", "Improved Power Word: Shield", "bonus", "on the shield's own amount, not your healing power's share", "improvedPWS" },
  { "holyBinding", "Holy Binding", "pct0", "Flash Heal also heals you for this share", "holyBinding" },
  { "daMulti", "Divine Aegis", "pct0", "a crit also shields for this share of the crit, at most 20 x your level a heal", "divineAegis" },
  { "renewedHopeCrit", "Renewed Hope", "pct0", "more crit with heals on the tank while Weakened Soul is up; each also takes time off it", "renewedHope" },
  { "impHealing", "Improved Healing", "pct0", "Lesser Heal, Heal, Greater Heal, Penance, Prayer of Mending cost less", "improvedHealing" },
  { "mentalAgility", "Mental Agility", "pct0", "instant spells cost less", "mentalAgility" },
  { "soulWarding", "Soul Warding", "pct0", "Power Word: Shield costs less and has no cooldown", "soulWarding" },
  { "litanyRefund", "Litany of Light", "pct0", "mana back when a heal follows a different one", "litanyOfLight" },
  { "divineFury", "Divine Fury", "sec", "off Heal's and Greater Heal's cast time", "divineFury" },
}
local TALENT_NAME = {}
for _, r in ipairs(TALENT_ROWS) do TALENT_NAME[r[1]] = r[2] end
TALENT_NAME.litany = "Litany of Light (discount)"

local function talentsSection(rows, S)
  local t, tr = S.t, S.input.talents or {}
  local tWas = t.orig or {}
  local any = false
  for _, r in ipairs(TALENT_ROWS) do
    local v = t[r[1]]
    local base = r[3] == "bonus" and 1 or 0
    if type(v) == "number" and (math.abs(v - base) > 1e-9 or tWas[r[1]] ~= nil) then
      if not any then rows[#rows + 1] = { head = "Your talents", anchor = "talents" }; any = true end
      local rank = tr[r[5]]
      local work = r[4] .. ((tWas[r[1]] ~= nil) and " (your value)" or
        (" (game data" .. ((rank and rank > 0) and (", rank " .. rank) or "") .. ")"))
      local row = editable({ r[2], work, "", "data" }, "talent." .. r[1], r[3], v, tWas[r[1]])
      if r[1] == "litanyRefund" and tWas.litanyRefund == nil then
        row.help = "Mana back equal to this share of the heal's base cost, when your previous heal was a different spell: " ..
          "5% at 1/2, 10% at 2/2, as the talent's tooltip says in game."
      end
      rows[#rows + 1] = row
    end
  end
end

-- Which talents scale a spell's heal, and which cut its cost (Models/Priest.lua talentMult, costMult).
local HEAL_TALENTS = { RENEW = { "impRenew", "twinDisc", "spiritualHealing" }, PENANCE = { "twinDisc", "spiritualHealing" },
                       PWS = { "impPWS" } }
HEAL_TALENTS.POM, HEAL_TALENTS.NOVA = HEAL_TALENTS.PENANCE, HEAL_TALENTS.PENANCE
local COST_TALENTS = { PWS = { "soulWarding", "mentalAgility" }, RENEW = { "mentalAgility", "litany" },
                       GH = { "impHealing", "litany" }, POM = { "litany", "impHealing", "mentalAgility" },
                       NOVA = { "litany", "mentalAgility" } }
COST_TALENTS.HEAL, COST_TALENTS.LESSER, COST_TALENTS.PENANCE = COST_TALENTS.GH, COST_TALENTS.GH, COST_TALENTS.GH

-- One spell rank, worked out, as in Your spells.
local function spellSection(rows, S, key, rank)
  local st, t, set = S.st, S.t, S.input.settings
  local def = E.tableFor(set)[key]
  local top = def and E.MaxRank(key, st.level, set.known, set)
  if not (def and top) then return nil end
  rank = min(max(1, rank or top), top)
  local add = function(r) rows[#rows + 1] = r; return r end
  local heal, cost, time, sp = E.CastValue(key, rank, st, t, set)
  local p = sp.parts
  local cr = clientRow(S, key, rank)
  add({ head = def.name .. " rank " .. rank, sub = true, anchor = "spell:" .. key .. ":" .. rank })

  -- base heal and coefficient (read from the game's tooltip; the game data otherwise)
  local fromGame = function(f) return cr and (cr[f] == "client" or cr[f] == "earlier") end
  local bw
  if p.baseCalc and abs(p.baseCalc - p.base) > 0.05 then
    bw = "from the game's tooltip (game data: " .. n1(p.baseCalc) .. ")"
  elseif p.ppl and p.ppl > 0 then
    local lv = (p.ml and p.ml > 0) and min(st.level, p.ml) or st.level
    bw = "game data: " .. trim(p.bp, 1) .. " + " .. trim(p.ppl, 2) .. " per level x " .. (lv - p.bl) ..
         " levels (" .. p.bl .. " to " .. lv .. ")"
  else
    bw = "game data"
  end
  if cr and cr.client then
    local yours = next(set.overrides or {}) ~= nil and abs(sp.heal / sp.bodies - cr.client) > 1
    if yours then bw = bw .. "; the game's tooltip (" .. n0(cr.client) .. ") doesn't know your typed values"
    elseif abs(cr.client - cr.model) <= 1 or (cr.after and abs(cr.client - cr.after) <= 1) then
      bw = bw .. "; heal matches the game's tooltip (" .. n0(cr.client) .. ")"
    elseif cr.tooltipFull then bw = bw .. "; the game's tooltip shows this rank at full power"
    else bw = bw .. "; differs from the game's tooltip (" .. n0(cr.client) .. ")" end
  end
  add({ "Base heal", bw, n1(p.base), fromGame("baseFrom") and "game" or "data" })
  if p.power < 0.999 then
    local rk = def.ranks[rank]
    local cap = (rk.ml and rk.ml > 0) and rk.ml or (rk.lvl + 5)
    add({ "Coefficient", trim(p.fullCoeff, 4) .. " (game data) x " .. pct(p.power, 0) .. " downranking: -5% a level past " ..
          (cap + 12) .. " (max level " .. cap .. " + 12), at least 10%", trim(sp.coeff, 4), "rule" })
    if cr and cr.tooltipFull then
      add({ note = "The game's tooltip shows this rank at full power; its real heals have the penalty (Renew rank 1 ticks for it)." })
    end
  else
    add({ "Coefficient", "share of your healing power the rank gets (game data)", trim(sp.coeff, 4), "data" })
  end

  -- the heal
  local hp = n0(p.healing)
  local names, factors = {}, {}
  for _, f in ipairs(HEAL_TALENTS[key] or { "spiritualHealing" }) do
    local v = t[f] or 1
    if abs(v - 1) > 1e-9 then names[#names + 1] = TALENT_NAME[f]; factors[#factors + 1] = trim(v, 4) end
  end
  local tw = #names > 0 and (table.concat(names, " x ") .. ": " .. table.concat(factors, " x ")) or "none that change this heal"
  add({ "Talents", tw, "x" .. trim(p.talentMult, 4), "data" })
  local work = "(" .. n1(p.base) .. " + " .. trim(sp.coeff, 4) .. " x " .. hp .. " healing power) x " .. trim(p.talentMult, 4)
  if p.multOnBase then
    work = n1(p.base) .. " x " .. trim(p.talentMult, 4) .. " + " .. trim(sp.coeff, 4) .. " x " .. hp .. " healing power"
  end
  if not p.shield and sp.bodies ~= 1 then work = work .. " x " .. trim(sp.bodies, 2) .. " (Holy Binding: you too)" end
  add({ p.shield and "Absorb" or "Heal, no crit", work, n1(sp.heal), "" })
  local expected, aegis = sp.expected, sp.aegis
  local crit = p.crit
  if not p.shield then
    add({ "With crits", n1(sp.heal) .. " x (1 + " .. pct(p.crit, 2) .. " crit x " .. trim(p.critMulti - 1, 2) .. ")" ..
          (p.crit > st.crit + 1e-9 and "; your crit counts twice in its (raid logs)" or ""),
          n1(expected), "" })
    if (p.daMulti or 0) > 0 then
      if p.aegisFromCrit and key == "RENEW" then
        add({ "Divine Aegis", "none: only direct heals leave one, not a heal over time's ticks", "0", "rule" })
      elseif p.aegisFromCrit then
        local capNote = (p.daCap or 0) > 0 and (", at most " .. n0(p.daCap) .. " a heal (" .. trim(t.daCapPerLevel, 0) .. " x your level)") or ""
        add({ "Divine Aegis", n1(sp.heal) .. " x " .. trim(p.critMulti, 2) .. " (the crit) x " .. pct(p.daMulti, 0) ..
              " x " .. pct(crit, 2) .. " crit" .. capNote, n1(aegis), "" })
      else
        add({ "Divine Aegis", n1(sp.heal) .. " x " .. pct(crit, 2) .. " crit x " .. pct(p.daMulti, 0), n1(aegis), "" })
      end
    end
  end
  if type(def.targets) == "string" then   -- your setting, so shown at 1 too: this is where you set it
    if key == "POM" then
      add(setting({ "Targets", "Prayer of Mending bounces (your setting)", "", "setting",
                    help = "How many times one Prayer of Mending heals, 5 at most. It starts at 3.74, the average in raid logs: " ..
                      "the next cast often comes before it runs out." },
                  { "pomHits" }, "num2", sp.targets))
    else
      local which = key == "POH" and "pohHits" or "novaHits"
      add(setting({ "Targets", "people each cast reaches (your setting)", "", "setting",
                    help = "How many people one " .. def.name .. " reaches, 5 at most. It starts at " ..
                      trim(E.RAID_DEFAULTS[which], 2) .. ", the average in raid logs. Overheal is then for those of them " ..
                      "already at full health." },
                  { which }, "num2", sp.targets))
    end
  end
  local oh = set.overheal[key] or 0
  add(setting({ "Overheal", "healing wasted on players already at full health (your setting)", "", "setting",
                help = E.OverhealHelp(def.name) }, { "overheal", key }, "pct0", oh))
  local ohAll = E.OverhealFor(key, sp, set)
  if abs(ohAll - oh) > 1e-9 then
    -- Holy Binding: a share of the cast heals you, at its own overheal
    local mine = (sp.bodies - 1) / sp.bodies
    local ohSelf = set.overheal.SELF or oh
    add(setting({ "Overheal on you", "Holy Binding's heal on you, wasted when you are at full health (your setting)", "", "setting",
                  help = "How much of Holy Binding's heal on you is wasted because you are already at full health. " ..
                    "Healers are rarely hurt, so most of it usually is. The higher this is, the less Flash Heal is worth." },
                { "overheal", "SELF" }, "pct0", ohSelf))
    add({ "Overheal, whole cast", pct(oh, 0) .. " on your target x " .. pct(1 - mine, 0) .. " + " .. pct(ohSelf, 0) ..
          " on you x " .. pct(mine, 0), pct(ohAll, 1), "" })
    oh = ohAll
  end
  local perCast = (expected * (1 - oh) + aegis * (1 - (set.overheal.PWS or 0))) * sp.targets
  local w = n1(expected) .. " x (1 - " .. pct(oh, 0) .. ")"
  if aegis > 0 then w = w .. " + " .. n1(aegis) .. " Aegis x (1 - " .. pct(set.overheal.PWS or 0, 0) .. ")" end
  if sp.targets ~= 1 then w = "(" .. w .. ") x " .. trim(sp.targets, 2) end
  add({ "Heal per cast", w, n0(perCast), "" })

  -- mana: the rank's cost, the talents that cut it, Litany of Light
  local cut = {}
  for _, f in ipairs(COST_TALENTS[key] or { "litany" }) do
    if (t[f] or 0) > 1e-9 then cut[#cut + 1] = pct(t[f], 1) .. " " .. TALENT_NAME[f] end
  end
  local mw = trim(p.rankCost, 1) .. (fromGame("costFrom") and " (the game's cost)" or " (game data)")
  if #cut > 0 and key == "PWS" and t.costStack == "multiply" then
    mw = mw .. " x (1 - " .. table.concat(cut, ") x (1 - ") .. ")"   -- the game multiplies the shield's two cuts
  elseif #cut > 0 then mw = mw .. " x (1 - " .. table.concat(cut, " - ") .. ")" end
  if p.set4 > 0 then mw = mw .. " - " .. p.set4 .. " (dungeon set)" end
  local before = p.rankCost * p.costMult - p.set4
  add({ "Mana", mw, n1(before), fromGame("costFrom") and "game" or "data" })
  if p.refund > 0 then
    add({ "  Litany of Light", trim(p.rankCost, 1) .. " x " .. pct(p.litanyRefund, 1) .. " back x " .. pct(p.litanyShare, 0) ..
          " of casts after a different heal (your setting, below)",
          "-" .. n1(p.refund), "" })
    add({ "  mana per cast", n1(before) .. " - " .. n1(p.refund), n1(cost), "" })
  end

  -- time
  local gcd = 1.5 / (1 + st.haste)
  local cw
  if p.castBase == "gcd" then cw = "instant: one global cooldown, 1.5 s"
  elseif p.castBase == "gh" then cw = "(3 s - " .. trim(p.divineFury, 2) .. " s Divine Fury)"
  else
    cw = trim(p.castBase, 2) .. (fromGame("castFrom") and " s (the game's)" or " s (game data)")
    if p.divineFury > 0 then cw = "(" .. cw .. " - " .. trim(p.divineFury, 2) .. " s Divine Fury)" end
  end
  if (st.haste or 0) > 0 then cw = cw .. " / (1 + " .. pct(st.haste, 1) .. " haste)" end
  if sp.cast < gcd - 1e-9 then cw = cw .. "; at least a global cooldown" end
  add({ "Time per cast", cw, trim(time, 2) .. " s", fromGame("castFrom") and "game" or "data" })
  add({ "Per mana", n0(perCast) .. " / " .. n1(cost), cost > 0 and n2(perCast / cost) or "free", "" })
  add({ "Per second", n0(perCast) .. " / " .. trim(time, 2) .. " s", n0(perCast / time), "" })
  return { heal = perCast, cost = cost, time = time, key = key, rank = rank }
end

-- Overheal per spell, in this order.
E.OVERHEAL_ORDER = { "RENEW", "GH", "FLASH", "HEAL", "POH", "POM", "PWS", "PENANCE", "NOVA", "LESSER" }
function E.OverhealHelp(name)
  return "How much of " .. name .. "'s healing you expect to land on players who are already " ..
    "at full health, and so be wasted. The higher this is, the less " .. name .. " is worth."
end

local function settingsSection(rows, S)
  if (S.t.litanyRefund or 0) <= 0 then return end
  rows[#rows + 1] = { head = "Settings", anchor = "settings" }
  rows[#rows + 1] = setting({ "Litany of Light", "share of a spell's casts after a different heal", "", "logs",
      help = "Your spells looks at each spell on its own, so it can't know how often you switch spells. It starts at 62%, " ..
        "the share of heals Litany of Light gave mana back on in raid logs." },
    { "litanyAlternation" }, "pct0", S.input.settings.litanyAlternation or 0.5)
end

-- Your spells: every healing spell you know, one line each (its highest rank),
-- with its overheal - a setting for the whole spell, every rank - in the value
-- cell. A spell in `expanded` has all its ranks under it, highest first; the rank
-- that heals the most per point of mana is the most efficient. Rows:
--   { "Spell", "", "Overheal", "", tbl = "cols" }      the table's column titles
--   { name, "", overheal, "setting", tbl = "spell", spell = {...}, edit = ... }
--   { "Rank N", "", "", "", tbl = "rank", spell = {...}, rank = {...} }
local function spellsSection(rows, S, expanded)
  local set = S.input.settings
  rows[#rows + 1] = { head = "Your spells", anchor = "spells" }
  rows[#rows + 1] = { note = "Every healing spell you know, with your stats now. Click a spell for all its ranks. " ..
    "Overheal is set per spell, for all its ranks. Your highest rank of each is worked out below." }
  rows[#rows + 1] = { "Spell", "", "Overheal", "", tbl = "cols" }
  for _, sr in ipairs(S.spells or {}) do
    local row = setting({ sr.name, "healing wasted on players already at full health, for every rank", "", "setting",
                          help = E.OverhealHelp(sr.name) }, { "overheal", sr.key }, "pct0", set.overheal[sr.key] or 0)
    row.tbl, row.spell, row.open = "spell", sr, expanded and expanded[sr.key] and true or false
    row.tipTitle = "Overheal: " .. sr.name
    rows[#rows + 1] = row
    if row.open then
      local ok, ranks = pcall(E.SpellRanks, sr.key, S.st, S.t, set)
      for _, rk in ipairs(ok and ranks or {}) do
        rows[#rows + 1] = { "Rank " .. rk.rank, "", "", "", tbl = "rank", spell = sr, rank = rk }
      end
    end
  end
end

-- A setting typed on the sheet: its allowed range (and whole numbers only?).
E.MATH_SETTINGS = {
  pomHits = { 1, 5 }, pohHits = { 1, 5 }, novaHits = { 1, 5 }, overheal = { 0, 0.95 }, litanyAlternation = { 0, 1 },
}
-- The value to store for a setting, or nil if it can't be used.
function E.MathSettingValue(path, v)
  local r = type(path) == "table" and E.MATH_SETTINGS[path[1]]
  if not (r and type(v) == "number" and v == v) then return nil end
  if r[3] then v = floor(v + 0.5) end
  if v < r[1] or v > r[2] then return nil end
  return v
end

-- A readable name for one of your values (the window's list of them).
local STAT_NAMES = {
  healing = "Healing power", crit = "Crit on Holy spells",
  critMulti = "A crit heals for", haste = "Haste", manaPool = "Mana", mp5 = "MP5", oocRegen = "Regen from spirit",
  castingShare = "Regen while casting", critPerInt = "Intellect to crit",
}
local TALENT_NAMES = {
  impRenew = "Improved Renew", twinDisc = "Twin Disciplines", spiritualHealing = "Spiritual Healing",
  impPWS = "Improved Power Word: Shield", soulWarding = "Soul Warding", mentalAgility = "Mental Agility",
  impHealing = "Improved Healing", litany = "Litany of Light (discount)", litanyRefund = "Litany of Light",
  daMulti = "Divine Aegis", divineFury = "Divine Fury",
}
local SPELL_FIELDS = { base = "base heal", coeff = "coefficient", power = "downranking", cost = "cost", cast = "cast time" }
function E.OverrideLabel(id)
  local kind, rest = tostring(id):match("^(%a+)%.(.+)$")
  if kind == "stat" then return STAT_NAMES[rest] or rest end
  if kind == "talent" then return TALENT_NAME[rest] or TALENT_NAMES[rest] or rest end
  if kind == "spell" then
    local key, rank, f = rest:match("^(%u+)%.(%d+)%.(%a+)$")
    if key then return spellName(key) .. " rank " .. rank .. ": " .. (SPELL_FIELDS[f] or f) end
  end
  return tostring(id)
end
-- How to show one of your values: its unit.
local ID_UNITS = { healing = "int", crit = "pct", critMulti = "mult", haste = "pct0",
                   manaPool = "int", mp5 = "num1", oocRegen = "regen", castingShare = "pct0", critPerInt = "perInt",
                   base = "num1", coeff = "coef", power = "pct0", cost = "num1", cast = "sec",
                   divineFury = "sec", impRenew = "bonus", twinDisc = "bonus", spiritualHealing = "bonus", impPWS = "bonus" }
function E.OverrideUnit(id)
  local last = tostring(id):match("([%a]+)$")
  return ID_UNITS[last] or "pct0"
end

-- The whole sheet. key, rank (the tests only): work out that rank instead of the
-- spell's highest, so every rank's section can be checked against the model. expanded: spell key -> its ranks are open in Your spells.
-- check: the page's numbers, for the tests.
function E.MathPage(S, key, rank, expanded)
  local rows = {}
  if not (S and S.st and S.input) then return rows, {} end
  local check = { spells = {} }
  spellsSection(rows, S, expanded)
  statsSection(rows, S)
  talentsSection(rows, S)
  rows[#rows + 1] = { head = "One cast of each spell you know", anchor = "casts" }
  rows[#rows + 1] = { note = "Your highest rank of each: what one cast heals, costs and takes, with your stats." }
  for _, sr in ipairs(S.spells or {}) do
    local c = spellSection(rows, S, sr.key, key == sr.key and rank or nil)
    check.spells[#check.spells + 1] = c
    if c and key == sr.key then check.spell = c end
  end
  check.spell = check.spell or check.spells[1]
  if ns.RaidValues then ns.RaidValues.MathRows(rows, E, S) end
  settingsSection(rows, S)
  return rows, check
end

return E
