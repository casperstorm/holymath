#!/usr/bin/env python3
"""Generate Models/ConsumableData.lua (the Consumables tab's items) from a wowsims/forever checkout.

wowsims (https://github.com/wowsims/forever, MIT licence) carries the game's own consumable data
extracted from the Forever client: each consumable's stats, required level, category, the buff it
casts and the group of consumables it can't be used together with. This script reads it AS TEXT
(JSON and the spell rows) and runs nothing from wowsims.

It keeps every flask, elixir, food, drink and weapon oil a healing priest gets something from
(healing, intellect, spirit, MP5, spell crit, maximum mana), each in the row of the things that
don't stack with it, as Casper's raid list has them (Dec 2026): one flask; one healing, one MP5, one
crit and one health elixir; one food or drink; one beverage (wowsims' "Rum" group: Kreeg's Stout
Beatdown, Rumsey Rum); one Zanza buff; one weapon oil. In the health elixir, beverage and Zanza rows
a stamina or health one is kept too, and a flask with crit in some zones (Flask of Natural Aggression, Elixir of Greater Fortitude,
Rumsey Rum Black Label, Lung Juice Cocktail): it gives no healing (0 HPS) but the tab shows whether
you have it. Flask of Natural Aggression's +2% crit, only in Mount Hyjal, Hyjal Summit and The Barrow
Deeps (wowsims' NaturalFlaskZones), is kept apart (zone crit): the tab says what it would add there.
What another item of its row beats in every stat at a lower level, or at the same level with a lower
id where its stats aren't all the same, is kept only to see that you have it (hidden): the tab
doesn't list it. Potions and runes aren't here: the model has them (E.POTIONS in Models/Engine.lua).

Left out: holiday items, what a drink gives while you sit (you can't heal then), and the intellect and
spirit of scrolls and the old stat elixirs (Greater Intellect, the old Elixir of the Sages, Greater
Spirit): Arcane Intellect and Divine Spirit override them, and a priest always has Divine Spirit (Casper,
Dec 2026). A crit elixir's own stat (Owl's intellect, Sages' and Whale's spirit) is kept apart: it
counts only while the class buff that overrides it isn't on you (D.raidBuffs), and it orders the row's
equal 2% crits (Owl, Sages and Whale before Mongoose and Grizzly). None of the crit elixirs is hidden:
their crit doesn't stack, so in a raid any of them will do (the cheapest).

Usage (run from the HolyMath folder):
    python3 -I tools/gen_consumable_data.py /some/where/forever > Models/ConsumableData.lua
"""
import json
import os
import re
import subprocess
import sys

root = sys.argv[1]
d = json.load(open(os.path.join(root, "assets/database/db.json")))


def flat(x):
    """wowsims keeps stats and pseudoStats in a row's unitStats since Dec 2026 (before: on the row itself),
    and an enchant's formula in recipeItemIds (before: itemId)."""
    u = x.get("unitStats") or {}
    for k in ("stats", "pseudoStats"):
        if u.get(k) and not x.get(k):
            x[k] = u[k]
    if x.get("recipeItemIds") and not x.get("itemId"):
        x["itemId"] = x["recipeItemIds"][0]
    return x


for c in d["consumables"]:
    flat(c)
    if c.get("temporaryEnchant"):
        flat(c["temporaryEnchant"])
for e in d["enchants"]:
    flat(e)

PRIEST, PALADIN = 5, 2
# the classes Holy Math has a model for: a row's "cls" is a mask of those that can use it
CLASS_BITS = {PRIEST: 1, PALADIN: 2}


def class_mask(allow):
    if not allow:
        return 3
    m = 0
    for c in allow:
        m |= CLASS_BITS.get(c, 0)
    return m



# proto Stat: 3 intellect, 4 healing power, 13 spirit, 30 mana, 31 MP5; PseudoStat 15: spell crit %,
# 22: spell haste % (an enchant's: Enchant Gloves - Minor Haste, +1% melee, ranged and spell haste)
STAT = {3: "int", 4: "healing", 13: "spirit", 30: "mana", 31: "mp5"}
SPELL_CRIT_PSEUDO = 15
SPELL_HASTE_PSEUDO = 22

# The rows: one of each can be up at once, as a Forever raid consumables guide has it (Discord, Dec 2026):
# a flask; elixirs of different kinds stack (healing, MP5), but the crit of Owl, Sages, Whale, Grizzly
# and Mongoose doesn't stack between them (one crit elixir) and their stat is overridden by the class
# buffs while they're on you; one Well Fed buff, from a food or a drink (a tea or smoothie); one Zanza
# buff (the Blasted Lands' gum, compound and cocktail); a weapon oil; a rum or stout (wowsims' "Rum"
# group, a beverage); a health elixir (Fortitude).
ROW_ORDER = ["flask", "elixirHeal", "elixirMp5", "elixirCrit", "elixirHealth", "food", "rum", "zanza", "oil"]
# an elixir's row by its wowsims buff group
ELIXIR_ROW = {"135/126": "elixirHeal", "85/0": "elixirMp5", "34/0": "elixirHealth"}
# the rows that keep a stamina or health one (no healing: shown to see you have it)
TRACK_ROWS = ("elixirHealth", "rum", "zanza")      # a flask: only with crit in some zones (Natural Aggression)
TRACK = {2: "stamina", 29: "health"}
# a crit elixir's own stat that heals (Owl's intellect, Sages' and Whale's spirit; not Grizzly's
# strength or Mongoose's agility), and the class buffs that override it (all their ranks, by name)
OWN_STATS = ("int", "spirit")
RAID_BUFFS = {"int": ("Arcane Intellect", "Arcane Brilliance"), "spirit": ("Divine Spirit", "Prayer of Spirit")}

# --- the spell rows: an elixir's crit, a food's Well Fed buff (for seeing which one you have) ---
spell_src = open(os.path.join(root, "sim/core/spelldata/spells_auto_gen.go")).read()
spell_body = spell_src[spell_src.index("var generatedSpells"):spell_src.index("var generatedCurves")]
spells = {}
for chunk in re.split(r"\n\t\{ID: ", spell_body)[1:]:
    m = re.match(r"(\d+), Name: \"((?:[^\"\\]|\\.)*)\"", chunk)
    if not m:
        continue
    effs = []
    for e in re.finditer(r"\{ID: \d+, SpellID: \d+, (?:Index: \d+, )?Type: dbcenums\.(\w+)(?:, Aura: dbcenums\.(\w+))?([^\n]*)", chunk):
        b = e.group(3)

        def enum(key):
            mm = re.search(r"\b" + key + r": (-?[\d.]+)", b)
            return float(mm.group(1)) if mm else 0.0
        effs.append(dict(type=e.group(1), aura=e.group(2), bp=enum("BasePoints"), misc=int(enum("Misc")),
                         trigger=int(enum("TriggerID"))))
    spells[int(m.group(1))] = dict(name=m.group(2), effects=effs)

CRIT_AURAS = ("A_MOD_CRIT_PCT", "A_MOD_SPELL_CRIT_CHANCE")
MOD_STAT_MISC = {"int": 3, "spirit": 4}
raid_buffs = {k: sorted(i for i, sp in spells.items() if sp["name"] in names and any(
    e["aura"] == "A_MOD_STAT" and e["misc"] == MOD_STAT_MISC[k] for e in sp["effects"]))
    for k, names in RAID_BUFFS.items()}


def crit_of(buff):
    """The spell crit % a buff gives (aura 290 counts for spells and attacks alike; 57 for spells)."""
    return sum(e["bp"] for e in spells.get(buff, {}).get("effects", [])
               if e["type"] == "E_APPLY_AURA" and e["aura"] in CRIT_AURAS)


def well_fed(buff):
    """A food or drink's eating spell casts its Well Fed buff when you have eaten: (aura id, amount). Many
    foods share one Well Fed aura with different amounts (the value the eating spell passes on)."""
    for e in spells.get(buff, {}).get("effects", []):
        if e["aura"] == "A_PERIODIC_TRIGGER_SPELL_WITH_VALUE" and e["trigger"]:
            return e["trigger"], int(e["bp"])
        if e["aura"] == "A_PERIODIC_TRIGGER_SPELL" and e["trigger"]:
            return e["trigger"], 0
    return buff, 0


def zone_crit(buff):
    """A Natural flask's crit in its zones: its spell's A_DUMMY (the bonus in Mount Hyjal, Hyjal Summit and
    The Barrow Deeps) when a crit aura that states 0 itself names what the bonus is (wowsims'
    consumables_natural_flasks.go)."""
    effs = spells.get(buff, {}).get("effects", [])
    dummy = next((e["bp"] for e in effs if e["aura"] == "A_DUMMY"), 0)
    if dummy and any(e["aura"] in CRIT_AURAS and not e["bp"] for e in effs):
        return dummy
    return 0


def stats_of(arr):
    return {STAT[i]: v for i, v in enumerate(arr or []) if i in STAT and v}


items = []
for c in d["consumables"]:
    if c.get("holiday"):
        continue
    cls = class_mask(c.get("classAllowlist"))
    if not cls:
        continue
    t = c.get("type", 0)
    buffs = [e.get("buffId") for e in c.get("itemEffects") or [] if e.get("buffId")]
    buff = buffs[0] if buffs else 0
    own = {}
    if t == 6:                                        # a weapon oil: its temporary enchant's stats
        te = c.get("temporaryEnchant") or {}
        st = stats_of(te.get("stats"))
        ps = te.get("pseudoStats") or c.get("pseudoStats") or []
        if len(ps) > SPELL_CRIT_PSEUDO and ps[SPELL_CRIT_PSEUDO]:
            st["crit"] = ps[SPELL_CRIT_PSEUDO]
        row = "oil"
    else:
        st = stats_of(c.get("stats"))
        crit = crit_of(buff)
        if crit:
            st["crit"] = crit
        if t == 2:
            row = "flask"
        elif t == 4:
            # a scroll doesn't stack with the raid's own buff of its stat (Arcane Intellect, and Divine
            # Spirit, which you have as a priest), so in a group it adds nothing
            row = None
        elif t == 11:
            g = c.get("groupKey") or ""
            if g.startswith("29/") or c.get("groupName") == "Critical Strike":
                # a stat elixir (wowsims groups the crit ones as "Critical Strike", 290/0, since
                # 2026-11-23): the class buffs override its stat; its crit always counts, its
                # healer stat (own) only while that buff isn't on you
                own = {k: v for k, v in st.items() if k in OWN_STATS} if st.get("crit") else {}
                st = {"crit": st["crit"]} if st.get("crit") else {}
                row = "elixirCrit"
            else:
                row = ELIXIR_ROW.get(g)
        elif c.get("groupKey") == "Rum":
            row = "rum"
        elif t == 7 and c.get("groupKey") == "Zanza":
            row = c["groupKey"].lower()
        elif t == 3:
            ps = c.get("pseudoStats") or []             # a food's crit (Grilled Squid, Hot Smoked Bass)
            if len(ps) > SPELL_CRIT_PSEUDO and ps[SPELL_CRIT_PSEUDO]:
                st["crit"] = ps[SPELL_CRIT_PSEUDO]
            st.pop("mp5", None)                        # a drink's mana comes while you sit
            st.pop("mana", None)
            row = "food"
        else:
            row = None
    st.pop("mana", None) if row != "flask" else None
    zone = zone_crit(buff) if row == "flask" else 0
    track = {TRACK[i]: v for i, v in enumerate(c.get("stats") or []) if i in TRACK and v} if row in TRACK_ROWS or zone else {}
    if not row or not (any(st.get(k, 0) > 0 for k in ("healing", "int", "spirit", "mp5", "crit", "mana")) or track or zone):
        continue
    aura, amount = (well_fed(buff) if row in ("food", "drink") else (buff, 0))
    if row == "oil":                                  # an oil shows as its enchant on the weapon
        aura = (c.get("temporaryEnchant") or {}).get("effectId") or 0
    items.append(dict(id=c["id"], name=c["name"], lvl=c.get("lvl") or 1, row=row, stats=st, aura=aura or 0,
                      amount=amount, prof=c.get("requiredProfession") or 0, cls=cls, own=own, track=track, zone=zone))

# --- drop what something in its row beats in every stat at the same or a lower level ---
KEYS = ("healing", "int", "spirit", "mp5", "crit", "mana")
ENCHANT_KEYS = KEYS + ("haste",)               # an enchant can also give spell haste %


def beats(a, b):
    if a is b or a["row"] != b["row"] or a["lvl"] > b["lvl"] or a["prof"] not in (0, b["prof"]) \
            or (a["cls"] & b["cls"]) != b["cls"]:
        return False
    sa, sb = dict(a["stats"], **a["own"]), dict(b["stats"], **b["own"])   # with a crit elixir's own stat
    if any(sa.get(k, 0) < sb.get(k, 0) for k in KEYS):
        return False
    if a["row"] == "elixirCrit":
        return False                                  # the same crit that doesn't stack: all shown
    ta, tb = a.get("track") or {}, b.get("track") or {}
    if any(ta.get(k, 0) < tb.get(k, 0) for k in ("stamina", "health")) or a["zone"] < b["zone"]:
        return False
    same = all(sa.get(k, 0) == sb.get(k, 0) for k in KEYS) and ta == tb and a["zone"] == b["zone"]
    if same and a["lvl"] == b["lvl"]:
        return False                                  # the same at the same level (Bat Hachee, Soaring Pamplona): both
    return not same or a["lvl"] < b["lvl"]


for b in items:
    b["hidden"] = any(beats(a, b) for a in items)
keep = items
keep.sort(key=lambda x: (ROW_ORDER.index(x["row"]), x["lvl"], x["id"]))

# --- enchants: the best for each slot ---
# wowsims' enchant rows (the game's): the slot (proto ItemType, enchantType for a weapon: 1 two-hand
# only, 2 shield, 5 off-hand, none any weapon; extraTypes: other slots it goes on too), stats, phase,
# sources. Kept: out now (phase 1) with a healer stat or one of Forever's weapon procs, and with a known
# source or a plain trainer enchant (a common-quality scroll of an old spell). Left out: the ones
# without a source from other seasons (Law of Nature, Living Stats, Grand Sorcerer: Season of
# Discovery spells) and Ahn'Qiraj's gloves formula, which the data has but nothing gives.
ENCHANT_ROW = {1: "head", 2: "neck", 3: "shoulder", 4: "back", 5: "chest", 6: "wrist", 7: "hands", 9: "legs",
               10: "feet"}
WEAPON_ROW = {None: "weapon", 0: "weapon", 1: "twohand", 2: "shield", 5: "offhand"}
ENCHANT_ROWS = ["head", "neck", "shoulder", "back", "chest", "wrist", "hands", "legs", "feet", "weapon", "twohand",
                "offhand", "shield"]
# the weapon procs: Insight (35% on a heal, 45 s cooldown, +100% spirit for 10 s), Revelation (your next
# spell crits; 8% a cast, a rate wowsims observed), Grand Sorcerer (left out, no source)
PROCS = {8216: "insight", 8217: "revelation"}
enchants = []
for e in d["enchants"]:
    if (e.get("phase") or 1) > 1:
        continue
    cls = class_mask(e.get("classAllowlist"))
    if not cls:
        continue
    st = stats_of(e.get("stats"))
    ps = e.get("pseudoStats") or []
    if len(ps) > SPELL_CRIT_PSEUDO and ps[SPELL_CRIT_PSEUDO]:
        st["crit"] = ps[SPELL_CRIT_PSEUDO]
    if len(ps) > SPELL_HASTE_PSEUDO and ps[SPELL_HASTE_PSEUDO]:
        st["haste"] = ps[SPELL_HASTE_PSEUDO]
    proc = PROCS.get(e["effectId"], "")
    if not proc and not any(st.get(k, 0) > 0 for k in ENCHANT_KEYS):
        continue
    if not e.get("sources") and not (e.get("spellId", 0) < 100000 and (e.get("quality") or 0) <= 1):
        continue
    t = e.get("type")
    rows = []
    if t == 13:
        r = WEAPON_ROW.get(e.get("enchantType"))
        if r:
            rows.append(r)
            if r == "weapon":
                rows.append("twohand")          # an any-weapon enchant goes on a two-hander too
    elif t in ENCHANT_ROW:
        rows.append(ENCHANT_ROW[t])
        for x in e.get("extraTypes") or []:
            if x in ENCHANT_ROW:
                rows.append(ENCHANT_ROW[x])
    # its spell: the one an enchanter casts (applySpellIds, Enchant Gloves - Minor Haste 13948), whose icon
    # and enchant: link the game shows; spellId is the effect's own (13928: no icon, no tooltip)
    spell = (e.get("applySpellIds") or [0])[0] or e.get("spellId") or 0
    for r in rows:
        enchants.append(dict(id=e["effectId"], item=e.get("itemId") or 0, spell=spell, name=e["name"],
                             row=r, stats=dict(st), proc=proc, cls=cls))
# the same effect under two names in one row (Enchant Bracer - Spirit and Enchant Boots - Spirit are
# one effect, 851): once; names alike for different effects (the three Lesser Arcane Amalgamations) say
# what they give
seen, uniq = set(), []
for x in enchants:
    if (x["row"], x["id"]) in seen:
        continue
    seen.add((x["row"], x["id"]))
    uniq.append(x)
enchants = uniq
WORD = {"healing": "healing", "int": "intellect", "spirit": "spirit", "mp5": "MP5", "crit": "% crit", "mana": "mana",
        "haste": "% haste"}
names = {}
for x in enchants:
    names.setdefault((x["row"], x["name"]), []).append(x)
for lst in names.values():
    if len(lst) > 1:
        for x in lst:
            x["name"] += " (" + ", ".join("+%g %s" % (v, WORD[k]) if k not in ("crit", "haste") else "+%g%% %s" % (v, k)
                                         for k, v in sorted(x["stats"].items())) + ")"
# what another enchant of its row beats in every stat (no proc) is hidden, as for consumables
for b in enchants:
    b["hidden"] = (not b["proc"]) and any(
        a is not b and a["row"] == b["row"] and not a["proc"] and (a["cls"] & b["cls"]) == b["cls"] and all(a["stats"].get(k, 0) >= b["stats"].get(k, 0) for k in ENCHANT_KEYS)
        and (any(a["stats"].get(k, 0) > b["stats"].get(k, 0) for k in ENCHANT_KEYS) or a["id"] < b["id"])
        for a in enchants)
enchants.sort(key=lambda x: (ENCHANT_ROWS.index(x["row"]), x["id"]))

try:
    commit = subprocess.run(["git", "-C", root, "log", "-1", "--format=%H %cs"], capture_output=True, text=True).stdout.strip()
except Exception:
    commit = "unknown"


def lua(s):
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"') + '"'


out = []
w = out.append
w("--[[ Holy Math - Models/ConsumableData.lua  (GENERATED - do not edit by hand)")
w("     Made by tools/gen_consumable_data.py from wowsims/forever, commit " + commit + ".")
w("     The flasks, elixirs, food, drinks, weapon oils and other buffs a healing priest or paladin gets")
w("     something from in WoW: Forever, each in the row of what doesn't stack with it. What another item")
w("     of its row beats in every stat at the same or a lower level is hidden (kept to see you have it).")
w("     Potions and runes")
w("     are the model's (E.POTIONS). The game's own data as wowsims extracted it from the Forever client.")
w("     wowsims licence (MIT): Copyright (c) 2022 wowsims team. THE SOFTWARE IS PROVIDED \"AS IS\".")
w("]]--")
w("")
w("local _, ns = ...")
w("local D = {")
w("  source = %s," % lua("wowsims/forever " + commit))
w("  -- the rows, in order: one of each can be up at once")
w("  rows = { %s }," % ", ".join(lua(r) for r in ROW_ORDER))
w("  -- id, name, required level, row, then healing, intellect, spirit, MP5, spell crit %, maximum mana, the")
w("  -- buff's spell id (an oil: its weapon enchant's id) for seeing which one you have, and for food and")
w("  -- drink the buff's amount (many")
w("  -- share one Well Fed buff), the profession it needs (wowsims' number, 0 for none), 1 when hidden, and")
w("  -- who can use it (1 priests, 2 paladins, 3 both), then a crit elixir's own stat and its amount")
w("  -- (\"\" and 0: none): it counts only while no class buff of that stat (raidBuffs) is on you; then the")
w("  -- stamina and health it gives (no healing: shown to see you have it), and a Natural flask's crit % in")
w("  -- Mount Hyjal, Hyjal Summit and The Barrow Deeps (not counted elsewhere)")
w("  items = {")
for it in keep:
    s = it["stats"]
    ok, ov = next(iter(it["own"].items()), ("", 0))
    w("    {%d,%s,%d,%s,%g,%g,%g,%g,%g,%g,%d,%d,%d,%d,%d,%s,%g,%g,%g,%g}," % (
        it["id"], lua(it["name"]), it["lvl"], lua(it["row"]), s.get("healing", 0), s.get("int", 0),
        s.get("spirit", 0), s.get("mp5", 0), s.get("crit", 0), s.get("mana", 0), it["aura"], it["amount"], it["prof"],
        1 if it["hidden"] else 0, it["cls"], lua(ok), ov, it["track"].get("stamina", 0), it["track"].get("health", 0),
        it["zone"]))
w("  },")
w("  -- the class buffs that override a crit elixir's own stat (a raid's: in it, only the crit counts),")
w("  -- by the stat, every rank's spell id")
w("  raidBuffs = { %s }," % ", ".join("%s = { %s }" % (k, ", ".join(str(i) for i in raid_buffs[k]))
                                     for k in sorted(raid_buffs)))
w("  -- enchants: the slot rows, in order, then each: enchant (effect) id, the item that teaches or puts it on")
w("  -- (0: none), the spell that puts it on, name, row, healing, intellect, spirit, MP5, spell crit %, maximum mana, spell")
w("  -- haste %, its proc")
w("  -- (\"insight\", \"revelation\" or \"\"), 1 when another of its row beats it in every stat, and who can use it")
w("  enchantRows = { %s }," % ", ".join(lua(r) for r in ENCHANT_ROWS))
w("  enchants = {")
for x in enchants:
    st = x["stats"]
    w("    {%d,%d,%d,%s,%s,%g,%g,%g,%g,%g,%g,%g,%s,%d,%d}," % (x["id"], x["item"], x["spell"], lua(x["name"]), lua(x["row"]),
      st.get("healing", 0), st.get("int", 0), st.get("spirit", 0), st.get("mp5", 0), st.get("crit", 0), st.get("mana", 0),
      st.get("haste", 0), lua(x["proc"]), 1 if x["hidden"] else 0, x["cls"]))
w("  },")
w("}")
w("-- Holy Math has models for priests and paladins: another class leaves the rows unread; each keeps its own")
w("local class = UnitClass and select(2, UnitClass(\"player\"))")
w("local bit = ({ PRIEST = 1, PALADIN = 2 })[class or \"\"]")
w("if ns and class and not bit then D.items, D.enchants = {}, {}; return D end")
w("local function mine(m) return not (ns and bit) or m % (bit * 2) >= bit end")
w("for _, list in ipairs({ \"items\", \"enchants\" }) do")
w("  local kept, col = {}, 15                              -- who can use it: column 15 in both")
w("  for _, r in ipairs(D[list]) do if mine(r[col]) then kept[#kept + 1] = r end end")
w("  D[list] = kept")
w("end")
w("for i, r in ipairs(D.items) do")
w("  local st = {}")
w("  for j, k in ipairs({ \"healing\", \"int\", \"spirit\", \"mp5\", \"crit\", \"mana\" }) do")
w("    if r[4 + j] ~= 0 then st[k] = r[4 + j] end")
w("  end")
w("  D.items[i] = { id = r[1], name = r[2], lvl = r[3], row = r[4], stats = st, aura = r[11], amount = r[12], prof = r[13],")
w("    hidden = r[14] == 1, cls = r[15], own = r[16] ~= \"\" and { [r[16]] = r[17] } or nil,")
w("    stamina = r[18] ~= 0 and r[18] or nil, health = r[19] ~= 0 and r[19] or nil, zoneCrit = r[20] ~= 0 and r[20] or nil }")
w("end")
w("D.byRow = {}")
w("for _, it in ipairs(D.items) do")
w("  D.byRow[it.row] = D.byRow[it.row] or {}")
w("  if not it.hidden then table.insert(D.byRow[it.row], it) end")
w("end")
w("for i, r in ipairs(D.enchants) do")
w("  local st = {}")
w("  for j, k in ipairs({ \"healing\", \"int\", \"spirit\", \"mp5\", \"crit\", \"mana\", \"haste\" }) do")
w("    if r[5 + j] ~= 0 then st[k] = r[5 + j] end")
w("  end")
w("  D.enchants[i] = { id = r[1], item = r[2], spell = r[3], name = r[4], row = r[5], stats = st,")
w("    proc = r[13] ~= \"\" and r[13] or nil, hidden = r[14] == 1, enchant = true, cls = r[15] }")
w("end")
w("D.enchantByRow = {}")
w("for _, e in ipairs(D.enchants) do")
w("  D.enchantByRow[e.row] = D.enchantByRow[e.row] or {}")
w("  if not e.hidden then table.insert(D.enchantByRow[e.row], e) end")
w("end")
w("if ns then ns.ConsumableData = D end")
w("return D")
print("\n".join(out))
print("%d consumables, %d shown" % (len(items), sum(1 for x in items if not x["hidden"])), file=sys.stderr)
