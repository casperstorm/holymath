#!/usr/bin/env python3
"""Generate Models/GearData.lua (the Gear tab's items) from a wowsims/forever checkout.

wowsims (https://github.com/wowsims/forever, MIT licence) carries the game's own
item data extracted from the Forever client: stats, slot, required level, phase,
sources, sets. This script reads it AS TEXT (JSON) and runs nothing from wowsims.

It keeps every item a priest or paladin can wear that is out now in WoW: Forever (phase 1)
and has a healing stat, at any level, for each faction, then drops the ones
five other items beat in every stat at the same or a lower level (items at least
as easy to get: both sides', no profession, not PvP-only), as a row on the Gear
tab shows five. Set pieces always stay. The Gear tab
picks the best for you in game (Models/GearSolve.lua).

Where to get an item is shipped only as the Gear tab's filters need it: the kinds of
source (a drop, a quest, crafted, a vendor, reputation, PvP, a world drop) and the zones
it drops in. The sources also decide which side can get it and what is PvP. An item is
dropped only for items that can be had wherever it can (every kind and zone it has),
so a filter never leaves out an item whose betters it filtered away.

Usage (run from the HolyMath folder):
    python3 -I tools/gen_gear_data.py /some/where/forever > Models/GearData.lua
"""
import json
import os
import re
import subprocess
import sys

# The content phase out now in WoW: Forever. Raise it when the next phase opens (items with
# a higher phase in wowsims' data aren't out yet), then regenerate.
PHASE = 1

root = sys.argv[1]
d = json.load(open(os.path.join(root, "assets/database/db.json")))
npcs = {n["id"]: n for n in d["npcs"]}
zones = {z["id"]: z["name"] for z in d["zones"]}
factions = {f["id"]: f["name"] for f in d["factions"]}
suffixes = {s["id"]: s for s in d["randomSuffixes"]}

PROF = {1: "Alchemy", 2: "Blacksmithing", 3: "Enchanting", 4: "Engineering", 5: "Herbalism", 6: "Inscription",
        7: "Jewelcrafting", 8: "Leatherworking", 9: "Mining", 10: "Skinning", 11: "Tailoring"}
REP = {4: "Neutral", 5: "Friendly", 6: "Honored", 7: "Revered", 8: "Exalted"}
SLOT = {1: "head", 2: "neck", 3: "shoulder", 4: "back", 5: "chest", 6: "wrist", 7: "hands", 8: "waist", 9: "legs",
        10: "feet", 11: "finger", 12: "trinket"}
STAT = {4: "healing", 3: "int", 13: "spirit", 31: "mp5", 18: "critR", 19: "hasteR"}   # proto Stat enum
PRIEST, PALADIN = 5, 2
# the classes Holy Math has a model for: an item's "cls" is a mask of those that can wear it
CLASS_BITS = {PRIEST: 1, PALADIN: 2}
BOTH, PRIEST_ONLY, PALADIN_ONLY = 3, 1, 2


SIDES = {"A": 1, "H": 2}   # proto Faction: 1 Alliance, 2 Horde (0: both)

# Phase 1's raids opened on 9 Dec 2026 (Hyjal Summit, The Barrow Deeps, Onyxia's Lair). wowsims has
# their items (from the client) but not yet where they drop, and holds the item level 75 ones back as
# a later phase for want of an open-raid source. Until it has the drops: which boss drops each, by
# item id, from wowtbc.gg's Forever loot tables (read 11 Dec 2026; their lists were still filling in:
# Barrow Deeps' last three bosses and some Hyjal items had none). An item here is out now, and
# wowsims' own sources win where it has any.
RAID_DROPS = {
    'Hyjal Summit': {
        'Bandalar': [18202, 278202, 278203, 278204, 278205, 278206, 278207, 278208, 278209, 278210, 278211, 278212, 278213, 278214, 278215, 278496, 278509, 278513, 278519],
        'Ancient of Decay': [278217, 278236, 278237, 278238, 278239, 278240, 278247, 278248, 278250, 278251, 278253, 278270, 278271, 278511, 279484, 279485, 279486],
        'Time-Lost Battalion': [278218, 278254, 278255, 278256, 278257, 278258, 278259, 278260, 278263, 278264, 278266, 278267, 278268, 278269, 278526, 279489],
        'Sylvestris Dusksong': [18203, 278219, 278220, 278272, 278273, 278274, 278275, 278277, 278278, 278280, 278294, 278295, 278296, 278297, 278546],
        'Old Gloomlurker': [278226, 278227, 278413, 278414, 278416, 278417, 278418, 278419, 278420, 278421, 278422, 278424, 278425, 278426, 278503, 278508, 278510, 278514],
        'Gharalis the Abyssal': [278228, 278428, 278430, 278431, 278432, 278433, 278434, 278435, 278436, 278438, 278439, 278440, 278441, 278442, 278504, 279491, 280206],
        'Kathris the Haunted': [278229, 278449, 278450, 278453, 278463],
        'Elder Minderel': [278312, 278314, 278315, 278316, 278317, 278318, 278319, 278320, 278480, 278542],
        'Anara Chillwind': [278221, 278299, 278300, 278301, 278302, 278303, 278304, 278305, 278306, 278307, 278308, 278309, 278310, 278311, 278500, 278524],
        'Tracker Stillwind': [278224, 278389, 278390, 278412, 278451],
        'Council of Thorns': [278455],
        'The Wild King': [280213],
        'Nythus the Dreambound': [278394, 278395, 278405, 278429, 278461, 278464, 278473, 278474, 278475],
    },
    'The Barrow Deeps': {
        'Chillhowl': [18204, 278555, 278607, 278611, 278615, 278616, 278656, 278657, 278666, 279493],
        'Khalith the Dreadspinner': [278659, 278660, 278664, 278934, 278935, 278936, 278938, 278939, 278942, 279496],
        'Elder Tangleclaw': [278668, 278669, 278947, 278958, 278959, 278960, 278961, 278962, 278963, 279497],
        'Well of Sorrow': [278661, 278928, 278929, 278930, 278931, 278932, 278933],
        'Amethrax': [278614, 278658, 278662, 278914, 278918, 278919, 278920, 278921],
        'Trash': [278992, 279511, 279512],
    },
    "Onyxia's Lair": {
        'Onyxia': [17064, 17068, 17075, 17078, 18205, 18813, 228162, 228165, 228166, 278548, 278549, 278550, 278551, 278552, 278553, 279047],
    },
}
# The raid tier sets' pieces come from tokens ("Corrupted Helm/Pauldrons/Chestguard/Boots of the
# Warden/Sentinel/Harbinger"): each slot's tokens drop from one boss, whichever class they are for.
# The gloves' and legs' tokens weren't in the loot tables yet.
TIER_TOKENS = {
    ('Hyjal Summit', 'The Wild King (tier token)'): [280912, 280919, 280928, 280934, 280941],
    ('Hyjal Summit', 'Tracker Stillwind (tier token)'): [280914, 280921, 280926, 280932, 280939],
    ('Hyjal Summit', 'Kathris the Haunted (tier token)'): [280917, 280923, 280929, 280935, 280942],
    ("Onyxia's Lair", 'Onyxia (tier token)'): [280918, 280924, 280930, 280936, 280937],
}

RAID_SOURCE = {}
for _zone, _bosses in RAID_DROPS.items():
    for _boss, _ids in _bosses.items():
        for _id in _ids:
            RAID_SOURCE[_id] = ((_boss + " (" + _zone + ")" if _boss != "Trash" else _zone + " (trash)"), _zone, "dungeon", 0)
for (_zone, _boss), _ids in TIER_TOKENS.items():
    for _id in _ids:
        RAID_SOURCE[_id] = (_boss.replace(" (tier token)", "") + " (" + _zone + ", tier token)", _zone, "dungeon", 0)


def source(s):
    """(text, group, kind, faction) for one source; faction 0 = both."""
    kind, v = list(s.items())[0]
    if kind == "drop":
        npc = npcs.get(v.get("npcId"), {})
        name = (npc.get("name") or v.get("otherName") or "").strip()
        zone = zones.get(v.get("zoneId")) or zones.get(npc.get("zoneId"))
        if not zone or name == "World Drop":
            return "World drop", "World drops", "world", 0
        return (name + " (" + zone + ")" if name and name != zone else zone), zone, "dungeon", 0
    if kind == "quest":
        return "Quest: " + v.get("name", "?"), "Quests", "quest", v.get("faction", 0)
    if kind == "crafted":
        p = PROF.get(v.get("profession"), "Crafted")
        return p, p, "crafted", 0
    if kind == "rep":
        f = factions.get(v.get("repFactionId"), "?")
        return f + ", " + REP.get(v.get("repLevel"), ""), f + " (reputation)", "rep", v.get("factionId", 0)
    if kind == "soldBy":
        n = v.get("npcName", "?")
        z = zones.get(v.get("zoneId"))
        return "Vendor: " + n + (" (" + z + ")" if z else ""), "Vendor: " + n, "vendor", v.get("faction", 0)
    if kind == "pvp":
        return "PvP", "PvP", "pvp", 0
    return None


# PvP rewards carry no faction in the data; their rank, battleground or set says which side
# can buy them (Sergeant is both sides' rank, so it says nothing)
PVP_SIDE = [("Grand Marshal", 1), ("Field Marshal", 1), ("Lieutenant Commander", 1), ("Knight-Champion", 1),
            ("Knight-Captain", 1), ("Knight-Lieutenant", 1), ("Master Sergeant", 1), ("Sergeant Major", 1),
            ("Marshal", 1), ("Stormpike", 1), ("Sentinel", 1), ("Highlander", 1),
            ("High Warlord", 2), ("Lieutenant General", 2), ("Warlord", 2), ("General", 2), ("Champion", 2),
            ("Centurion", 2), ("Legionnaire", 2), ("Blood Guard", 2), ("First Sergeant", 2), ("Senior Sergeant", 2),
            ("Frostwolf", 2), ("Outrider", 2), ("Defiler", 2), ("Scout", 2)]
PVP_SET_SIDE = {344: 1, 389: 1, 2074: 1, 2075: 1, 390: 2, 549: 2, 2072: 2, 2073: 2}


def pvp_side(it):
    if it.get("setId") in PVP_SET_SIDE:
        return PVP_SET_SIDE[it["setId"]]
    name = it["name"][len("Premier "):] if it["name"].startswith("Premier ") else it["name"]
    if "Alliance" in name:
        return 1
    if "Horde" in name:
        return 2
    for prefix, side in PVP_SIDE:
        if name.startswith(prefix):
            return side
    return 0


# --- item effects (trinkets above all): what a healer can use of them -------------
# The effects name a spell; its numbers are in wowsims' spell data (the game's own).
spell_src = open(os.path.join(root, "sim/core/spelldata/spells_auto_gen.go")).read()
spell_body = spell_src[spell_src.index("var generatedSpells"):spell_src.index("var generatedCurves")]
spells, triggered_by = {}, {}
for chunk in re.split(r"\n\t\{ID: ", spell_body)[1:]:
    m = re.match(r"(\d+), Name: ", chunk)
    if not m:
        continue
    head = chunk.split("\n")[0]

    def hnum(key):
        mm = re.search(r"\b" + key + r": (-?[\d.]+)", head)
        return float(mm.group(1)) if mm else None
    flags = re.search(r"ProcFlags: \[2\]uint32\{0: (0x[0-9a-f]+)", head)
    interrupt = re.search(r"AuraInterrupt: \[2\]uint32\{0: (0x[0-9a-f]+)", head)
    effs = []
    for e in re.finditer(r"\{ID: \d+, SpellID: \d+, (?:Index: \d+, )?Type: dbcenums\.(\w+)(?:, Aura: dbcenums\.(\w+))?([^\n]*)", chunk):
        b = e.group(3)

        def enum(key):
            mm = re.search(r"\b" + key + r": (-?[\d.]+)", b)
            return float(mm.group(1)) if mm else 0.0
        effs.append(dict(type=e.group(1), aura=e.group(2), bp=enum("BasePoints"), misc=int(enum("Misc")),
                         period=enum("PeriodMs"), trigger=int(enum("TriggerID")),
                         target=int((re.search(r"ImplicitTarget\{(\d+)", b) or [0, 0])[1])))
        if e.group(2) == "A_PROC_TRIGGER_SPELL" and enum("TriggerID"):
            triggered_by[int(enum("TriggerID"))] = int(m.group(1))
    spells[int(m.group(1))] = dict(dur=hnum("DurationMs"), chance=hnum("ProcChance"),
                                   flags=int(flags.group(1), 16) if flags else 0, effects=effs,
                                   channel="ChannelInterrupt" in head,
                                   seated=bool(interrupt and int(interrupt.group(1), 16) & 0x40000))

# proc flags for "when you cast a beneficial spell" (a heal): with or without a damage class.
# A harmful-spell proc (Draconic Infused Emblem) never fires for a healer.
HEAL_FLAGS = 0x400 | 0x4000
# procs on one named spell, which the row doesn't say (wowsims, sim/common/forever/items_trinkets.go):
# Dormant Heart of the Mountain's Eternal Power, on the wearer's big heal: Greater Heal or Holy Light
# (wowsims' eternalPowerHeals; Healing Touch and Healing Wave are other classes'). Several are the
# model's spell keys with spaces between; a class casts only its own.
PROC_ON = {1249118: "GH HL"}
# always-on effects that raise what your potions give, which the row doesn't say (an A_DUMMY aura):
# Alchemist's Stone (13503)'s 17619, "Increases the effects that healing and mana potions have on the
# wearer by 20%" (wowsims, sim/common/shared/consumable_potion.go: alchemistsStoneSpellID). The share
# is the aura's BasePoints, as a fraction. Valued in GS.Effects from the fight's mana potions.
POTION_BONUS = {17619}


# a heal counts only on your target (Blessed Prayer Beads, Ankh of Life: implicit target 21, a
# friendly target), not one on yourself (Lifestone, Behemoth Bones: 1, the caster): your HPS is the
# healing you do for others
TARGET_ALLY = 21


def buff_value(sid):
    """What a buff spell gives a healer: stats, mana (instant or over time), a heal, mana off each cast."""
    sp = spells.get(sid)
    # a drink (you sit) or a channel (you can't heal meanwhile) is no use in a fight
    if not sp or sp["seated"] or sp["channel"]:
        return {}
    v = {}
    dur = (sp["dur"] or 0) / 1000
    for e in sp["effects"]:
        a, t, bp = e["aura"], e["type"], e["bp"]
        if a == "A_MOD_STAT" and e["misc"] in (3, 4, -1):
            if e["misc"] in (3, -1):
                v["int"] = v.get("int", 0) + bp
            if e["misc"] in (4, -1):
                v["spirit"] = v.get("spirit", 0) + bp
        elif a == "A_MOD_HEALING_DONE":
            v["healing"] = v.get("healing", 0) + bp
        elif a == "A_MOD_SPELL_CRIT_CHANCE":
            v["crit"] = v.get("crit", 0) + bp
        elif a == "A_MOD_POWER_REGEN" and e["misc"] == 0:
            v["mp5"] = v.get("mp5", 0) + bp
        elif a == "A_PERIODIC_ENERGIZE" and e["misc"] == 0 and e["period"] > 0:
            # mana over time: MP5 while it lasts (only the part inside the fight counts)
            v["mp5"] = v.get("mp5", 0) + bp * 5000 / e["period"]
            v["tick"] = 1    # mana ticks: not in the client's regen, so never taken out of it (Core.lua)
        elif t == "E_ENERGIZE" and e["misc"] == 0:
            v["mana"] = v.get("mana", 0) + bp
        elif t == "E_HEAL" and e["target"] == TARGET_ALLY:
            v["heal"] = v.get("heal", 0) + bp
        elif a == "A_MOD_POWER_COST_SCHOOL" and bp < 0:
            # every cast while it's up, Robes of Insight's too: raid logs show each cast of its 12 s
            # about 185 mana cheaper, though its row reads as if the next spell used it up
            v["cost"] = v.get("cost", 0) - bp
    if "heal" in v and "mana" in v:
        del v["heal"]    # one target for both (Major Recombobulator): on yourself, for the mana
    return v


def item_effects(it):
    """The item's use and on-cast proc effects a healer gets something from, as small tables, and
    whether it has another effect that isn't counted (the tooltip says so)."""
    out, uncounted = [], False
    for e in it.get("itemEffects") or []:
        if e.get("effectDurationMs") == -1 and not e.get("onUse") and not e.get("proc"):
            if e["buffId"] in POTION_BONUS:
                dummy = [x for x in spells[e["buffId"]]["effects"] if x["aura"] == "A_DUMMY"]
                out.append(dict(potion=dummy[0]["bp"] / 100, aura=e["buffId"]))
                continue
            if not ((e.get("scalingOptions") or {}).get("0") or {}).get("stats"):
                uncounted = True
            continue                                    # always on: counted as the item's stats
        v = buff_value(e["buffId"])
        if not v:
            uncounted = True
            continue
        dur = max(0, (e.get("effectDurationMs") or 0)) / 1000
        if e.get("onUse"):
            fx = dict(use=1, d=dur, cd=e["onUse"].get("cooldownMs", 0) / 1000)
        else:
            # a proc: only one that fires when you cast (the equip spell's proc flags say)
            equip_id = triggered_by.get(e["buffId"])
            equip = spells.get(equip_id, {})
            if not (equip.get("flags", 0) & HEAL_FLAGS):
                uncounted = True
                continue
            p = e.get("proc") or {}
            chance = p.get("procChance") or ((equip.get("chance") or 0) / 100)
            if not chance and not p.get("ppm"):
                uncounted = True
                continue
            fx = dict(p=chance, ppm=p.get("ppm", 0), icd=(p.get("icdMs") or 0) / 1000, d=dur)
            if equip_id in PROC_ON:
                fx["on"] = PROC_ON[equip_id]
        fx.update(v)
        # the buff it puts on you, by spell id: while it's up, Holy Math takes what it gives out of
        # the stats the client reads, since the fight counts the effect on average (Core.lua)
        fx["aura"] = e["buffId"]
        out.append(fx)
        # a spell the buff casts on you as well, with its own duration: Mindtap Talisman's
        # Tapped Mind (-60 intellect for 2 minutes after the mana)
        for te in spells.get(e["buffId"], {}).get("effects", []):
            if te["type"] == "E_TRIGGER_SPELL" and te["trigger"]:
                tv = buff_value(te["trigger"])
                if tv:
                    extra = {k: fx[k] for k in ("use", "cd", "p", "ppm", "icd", "on") if k in fx}
                    extra["d"] = max(0, (spells[te["trigger"]]["dur"] or 0)) / 1000
                    extra.update(tv)
                    extra["aura"] = te["trigger"]
                    out.append(extra)
    return out, uncounted


def slot_of(it):
    """(slot, who can wear it): 1 priests, 2 paladins, 3 both; (None, 0) for neither."""
    t = it.get("type")
    if t in SLOT:
        if t in (1, 3, 5, 6, 7, 8, 9, 10):            # armor: priests cloth, paladins up to plate
            a = it.get("armorType", 1)
            return (SLOT[t], BOTH) if a in (0, 1) else ((SLOT[t], PALADIN_ONLY) if a in (2, 3, 4) else (None, 0))
        if t == 4 and it.get("armorType", 1) not in (0, 1):
            return None, 0
        return SLOT[t], BOTH
    if t == 13:
        # proto WeaponType: 1 axe, 2 dagger, 4 mace, 5 held in the off-hand, 6 polearm, 7 shield, 8 staff,
        # 9 sword; HandType: 1 main hand, 2 one hand, 3 off hand, 4 two-hand
        wt, ht = it.get("weaponType"), it.get("handType")
        if ht == 4:
            if wt == 8:
                return "twohand", PRIEST_ONLY
            if wt in (1, 4, 6, 9):
                return "twohand", PALADIN_ONLY
            return None, 0
        if wt == 5:
            return "offhand", BOTH
        if wt == 7:
            return "offhand", PALADIN_ONLY
        if ht in (1, 2):
            if wt == 4:
                return "mainhand", BOTH
            if wt == 2:
                return "mainhand", PRIEST_ONLY
            if wt in (1, 9):
                return "mainhand", PALADIN_ONLY
        return None, 0
    if t == 14 and it.get("rangedWeaponType") == 5:
        return "wand", PRIEST_ONLY
    return None, 0


def lua(s):
    return '"' + str(s).replace("\\", "\\\\").replace('"', '\\"') + '"'


# items that need a profession wowsims' item data leaves out: Alchemist's Stone needs Alchemy
# (Wowhead: "Requires Alchemy (275)"; wowsims' HasAlchStone, sim/core/consumes_potions.go)
PROF_REQ = {13503: "Alchemy"}


def prof_of(it):
    """The profession the item needs. wowsims leaves it out for every Engineering item (the game's
    tooltip says "Requires Engineering": Major Recombobulator, Rose Colored Goggles, Green Lens,
    Floppy Goggles), so an item crafted by Engineering needs Engineering."""
    if it["id"] in PROF_REQ:
        return PROF_REQ[it["id"]]
    if it.get("requiredProfession"):
        return PROF.get(it["requiredProfession"], "")
    if any((s.get("crafted") or {}).get("profession") == 4 for s in it.get("sources") or []):
        return "Engineering"
    return ""


items = []
for it in d["items"]:
    if not (1 <= (it.get("phase") or 0) <= PHASE or it["id"] in RAID_SOURCE) or it.get("reqLvl", 0) > 60:
        continue
    slot, cls = slot_of(it)
    allow = it.get("classAllowlist")
    if allow:
        m = 0
        for c in allow:
            m |= CLASS_BITS.get(c, 0)
        cls &= m
    if not slot or not cls:
        continue
    so = it["scalingOptions"]["0"]
    stats = {STAT[int(k)]: v for k, v in so.get("stats", {}).items() if int(k) in STAT}
    # an effect that is always on (no duration) with stats is the item's own stats too, unless
    # the item works in one kind of zone: then the effect is that zone's (Royal Seal of
    # Eldre'Thalas for priests: +16 spirit in caves and underground zones only) and isn't
    # counted, like the extra stats some items give in a kind of zone (Jewel of the Guard
    # Captain: twice the healing in forest and grassland zones, wowsims' areaStats). Which
    # zones a fight is in isn't known; the game's tooltip shows these.
    areas = it.get("areaTypes") or []
    for e in it.get("itemEffects") or []:
        if e.get("effectDurationMs") == -1 and not e.get("onUse") and not e.get("proc"):
            for k, v in ((e.get("scalingOptions") or {}).get("0") or {}).get("stats", {}).items():
                if int(k) in STAT:
                    if not areas:
                        stats[STAT[int(k)]] = stats.get(STAT[int(k)], 0) + v
    variants = [("", "", stats)]
    for sid in it.get("randomSuffixOptions") or []:
        s = suffixes.get(sid)
        if not s:
            continue
        add = {}
        for i, c in enumerate(s["stats"]):
            if c and i in STAT:
                add[STAT[i]] = add.get(STAT[i], 0) + round(c * so.get("randPropPoints", 0) / 10000)
        if add:
            v = dict(stats)
            for k, x in add.items():
                v[k] = v.get(k, 0) + x
            variants.append((" " + s["name"], ":" + str(sid), v))
    fx, uncounted = item_effects(it)
    if not fx and not any(any(k in v for k in ("healing", "int", "spirit", "mp5")) for _, _, v in variants):
        continue
    srcs = [x for x in (source(s) for s in it.get("sources", [])) if x]
    if not srcs and it["id"] in RAID_SOURCE:
        srcs = [RAID_SOURCE[it["id"]]]
    per_side = {}
    restricted = it.get("factionRestriction") or 0
    if not restricted and any(x[2] == "pvp" for x in srcs):
        restricted = pvp_side(it)
    for side, fid in SIDES.items():
        if restricted not in (0, fid):
            continue
        mine = [x for x in srcs if x[3] in (0, fid)]
        if srcs and not mine:
            continue     # only the other side can get it
        text = "; ".join(dict.fromkeys(x[0] for x in mine)) or "No source"
        group = mine[0][1] if mine else "No source"
        kinds = sorted(set(x[2] for x in mine)) or ["unknown"]
        per_side[side] = (text, group, kinds)
    if not per_side:
        continue
    # the Gear tab's filters: the kinds of source and the zones it drops in (a world drop,
    # or no source at all, is "world")
    cats = set()
    for x in srcs:
        if x[2] == "dungeon":
            cats.add(("zone", x[1]))
        else:
            cats.add((x[2] if x[2] != "unknown" else "world",))
    if not cats:
        cats.add(("world",))
    # when you can get it: the required level, or the item level less 5 when that is higher (as almost
    # every item states it: 5169 of 5416 in phase 1). Quest rewards often state no level, and some
    # Forever items "level 1" though they come from level-45 content (Stick No Rock, Eye of Mugg).
    level = max(it.get("reqLvl") or 1, min(60, so.get("ilvl", 1) - 5), 1)
    for suffix, key, v in variants:
        if not fx and not any(k in v for k in ("healing", "int", "spirit", "mp5")):
            continue
        items.append(dict(key=str(it["id"]) + key, sid=int(key[1:]) if key else 0, id=it["id"], name=it["name"] + suffix, suffix=suffix.strip(),
                          slot=slot, lvl=level, q=it.get("quality", 0), unique=bool(it.get("unique")),
                          limit=it.get("limitCategory", 0) or 0, use=uncounted,
                          prof=prof_of(it),
                          fx=fx, set=it.get("setId", 0) or 0, setName=it.get("setName", ""), sides=per_side, stats=v,
                          cats=cats, cls=cls))

# Set bonuses that matter for healing (wowsims/forever's set rows, sim/common/forever/items_sets.go
# and sim/priest/item_sets.go). proc: 5% a cast for this much mana.
SETS = {
    1675: {3: ({"mp5": 8}, "8 MP5"), 4: ({"proc": 200}, "5% a cast: 200 mana"), 6: ({"healing": 23}, "+23 healing")},
    182: {3: ({"healing": 18}, "+18 healing"), 5: ({"proc": 200}, "5% a cast: 200 mana"), 6: ({"mp5": 8}, "8 MP5")},
    2104: {2: ({"spirit": 10}, "+10 spirit"), 4: ({"healing": 26}, "+26 healing")},
    2105: {4: ({"healing": 14}, "+14 healing")},     # Raiments of Conviction (Shadow T1, 1335846); its 2 hit, 21 vs Undead skipped
    2072: {2: ({"healing": 44}, "+44 healing")}, 2073: {6: ({"healing": 44}, "+44 healing")},
    2074: {6: ({"healing": 44}, "+44 healing")}, 2075: {2: ({"healing": 44}, "+44 healing")},
    549: {2: ({"healing": 23}, "+23 healing")}, 390: {6: ({"healing": 23}, "+23 healing")},
    344: {2: ({"healing": 23}, "+23 healing")}, 389: {6: ({"healing": 23}, "+23 healing")},
    2134: {3: ({"spirit": 10}, "+10 spirit")}, 2133: {3: ({"int": 10}, "+10 intellect")},
    # from Spell Coda's review (23 Nov 2026), each checked in wowsims' spell rows and item sets:
    81: {3: ({"healing": 23}, "+23 healing")},                          # The Postmaster (14047)
    122: {5: ({"healing": 23}, "+23 healing")},                         # Necropile Raiment (14047)
    181: {3: ({"healing": 18}, "+18 healing"), 5: ({"proc": 200}, "5% a cast: 200 mana"),
          6: ({"mp5": 8}, "8 MP5")},                                    # Magister's Regalia (9346, 450527, 18378)
    183: {3: ({"healing": 18}, "+18 healing"), 6: ({"mp5": 8}, "8 MP5")},  # Dreadmist Raiment (9346, 18378)
    473: {3: ({"crit": 1}, "+1% spell crit")}, 485: {3: ({"crit": 1}, "+1% spell crit")},  # Highlander's/Defiler's (18384)
    1972: {3: ({"spirit": 10}, "+10 spirit"), 6: ({"healing": 22}, "+22 healing")},  # Stormcloth Regalia (1258496, 1258494)
    # paladins (sim/paladin/item_sets.go); its 5 pieces' Holy Shock cooldown isn't counted
    2107: {2: ({"spirit": 10}, "+10 spirit"), 4: ({"healing": 26}, "+26 healing")},  # Justice Armor
}

# --- drop what something else beats ---------------------------------------------
STATS = ("healing", "int", "spirit", "mp5", "critR", "hasteR")


def pvp_only(it, side):
    return set(it["sides"][side][2]) == {"pvp"}


def easier(a, b):
    """a is at least as easy to get as b: every side b has, no profession b doesn't need, not PvP-only where b isn't,
    every kind of source and zone b has (whatever the Gear tab's filters keep b for, they keep a for), and no random
    suffix where b has none."""
    for side in b["sides"]:
        if side not in a["sides"]:
            return False
        if pvp_only(a, side) and not pvp_only(b, side):
            return False
    if not b["cats"] <= a["cats"]:
        return False
    if a["suffix"] and not b["suffix"]:
        return False
    return a["prof"] in ("", b["prof"])


def beats(a, b):
    if a is b or a["lvl"] > b["lvl"] or not easier(a, b) or (a["cls"] & b["cls"]) != b["cls"]:
        return False
    if a["fx"] or any(a["stats"].get(k, 0) < b["stats"].get(k, 0) for k in STATS):
        return False
    same = all(a["stats"].get(k, 0) == b["stats"].get(k, 0) for k in STATS)
    return not same or (a["lvl"], a["key"]) < (b["lvl"], b["key"])


by_slot = {}
for it in items:
    by_slot.setdefault(it["slot"], []).append(it)
keep = []
for slot, lst in by_slot.items():
    # dropped only when as many items beat it as a row on the Gear tab has boxes (the best and
    # the next best): a slot's runners-up stay, even behind a rare world drop
    need = 5
    for b in lst:
        if b["set"] in SETS or b["fx"]:
            keep.append(b)
            continue
        # counted as the row shows them: one of each item (not each random suffix of it), one of
        # each equip limit (Warden's Signets can't be worn together)
        seen = set()
        for a in lst:
            if beats(a, b):
                seen.add(("limit", a["limit"]) if a["limit"] else ("name", a["id"]))
                if len(seen) >= need:
                    break
        if len(seen) < need:
            keep.append(b)
keep.sort(key=lambda x: (x["slot"], x["lvl"], x["key"]))

try:
    commit = subprocess.run(["git", "-C", root, "log", "-1", "--format=%H %cs"], capture_output=True, text=True).stdout.strip()
except Exception:
    commit = "unknown"

out = []
w = out.append
w("--[[ Holy Math - Models/GearData.lua  (GENERATED - do not edit by hand)")
w("     Made by tools/gen_gear_data.py from wowsims/forever, commit " + commit + ".")
w("     Every item a priest or paladin can wear that is out now in WoW: Forever (phase %d) and has a healing stat," % PHASE)
w("     at any level, less those five other items beat in every stat at the same or a lower level.")
w("     The game's own item data as wowsims extracted it from the Forever client.")
w("     wowsims licence (MIT): Copyright (c) 2022 wowsims team. THE SOFTWARE IS PROVIDED \"AS IS\".")
w("]]--")
w("")
w("local _, ns = ...")
w("local D = {")
w("  source = %s," % lua("wowsims/forever " + commit))
w("  -- set bonuses: [set id] = { [pieces] = { stats, text } }")
w("  sets = {")
for sid in sorted(SETS):
    parts = []
    for k in sorted(SETS[sid]):
        st, text = SETS[sid][k]
        parts.append("[%d] = { %s, text = %s }" % (k, ", ".join("%s = %s" % (a, b) for a, b in st.items()), lua(text)))
    w("    [%d] = { %s }," % (sid, ", ".join(parts)))
w("  },")
set_names = {}
for it in keep:
    if it["set"]:
        set_names[it["set"]] = it["setName"]
w("  setNames = { %s }," % ", ".join("[%d] = %s" % (k, lua(v)) for k, v in sorted(set_names.items())))
SLOT_CODE = ["head", "neck", "shoulder", "back", "chest", "wrist", "hands", "waist", "legs", "feet", "finger", "trinket",
             "twohand", "mainhand", "offhand", "wand"]
PROF_CODE = ["", "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Herbalism", "Inscription", "Jewelcrafting",
             "Leatherworking", "Mining", "Skinning", "Tailoring"]
# source kinds as bits, and the drop zones by index into zoneNames (the Gear tab's filters)
KIND_BIT = {"dungeon": 1, "quest": 2, "crafted": 4, "vendor": 8, "rep": 16, "pvp": 32, "world": 64}
zone_names = sorted({c[1] for it in keep for c in it["cats"] if c[0] == "zone"})
ZONE_INDEX = {z: i + 1 for i, z in enumerate(zone_names)}
w("  -- the zones items drop in (the Gear tab's zone filter)")
w("  zoneNames = { %s }," % ", ".join(lua(z) for z in zone_names))
rows = []
for it in keep:
    # which side can get it: 1 Alliance, 2 Horde, 3 both
    side = (1 if "A" in it["sides"] else 0) + (2 if "H" in it["sides"] else 0)
    pvp = (1 if "A" in it["sides"] and pvp_only(it, "A") else 0) + (2 if "H" in it["sides"] and pvp_only(it, "H") else 0)
    st = it["stats"]
    fxs = ""
    if it["fx"]:
        fxs = ",{" + ",".join("{" + ",".join("%s=%s" % (k, lua(v) if isinstance(v, str) else ("%d" % v if isinstance(v, int) else "%g" % v))
                                            for k, v in sorted(f.items()) if v) + "}" for f in it["fx"]) + "}"
    kinds = 0
    for c in it["cats"]:
        kinds |= KIND_BIT["dungeon" if c[0] == "zone" else c[0]]
    zs = sorted(ZONE_INDEX[c[1]] for c in it["cats"] if c[0] == "zone")
    zonesLua = ("{" + ",".join(str(z) for z in zs) + "}") if zs else "0"
    rows.append(("{%d,%s,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d,%d," + zonesLua + fxs.replace("%", "%%") + "}") % (
        it["id"], lua(it["name"]), it["sid"], SLOT_CODE.index(it["slot"]) + 1, it["lvl"], it["q"],
        1 if it["unique"] else 0, 1 if it["use"] else 0, it["limit"], it["set"], PROF_CODE.index(it["prof"]),
        side, pvp, st.get("healing", 0), st.get("int", 0), st.get("spirit", 0), st.get("mp5", 0),
        st.get("critR", 0), st.get("hasteR", 0), kinds, it["cls"]))
w("  -- id, name (with its random suffix), suffix id, slot, level, quality, unique, use/proc, equip limit,")
w("  -- set, profession, who can get it (1 Alliance, 2 Horde, 3 both), PvP only (1 Alliance, 2 Horde, 3 both),")
w("  -- healing, intellect, spirit, MP5, crit rating, haste rating, where it comes from (bits: 1 a drop, 2 a quest,")
w("  -- 4 crafted, 8 a vendor, 16 reputation, 32 PvP, 64 a world drop or no source), who can wear it (1 priests,")
w("  -- 2 paladins, 3 both), the zones it drops in (indexes")
w("  -- into zoneNames, or 0), and its effects a healer gets something from:")
w("  --   use=1, d (lasts, s), cd (cooldown, s); or p (chance a heal procs it), on (only that spell), icd, d;")
w("  --   with stats it gives (healing, int, spirit, mp5, crit in %), mana (a use), heal (a use), cost (mana off each cast);")
w("  --   or potion (always on: your potions give this share more mana)")
w("  rows = {")
for i in range(0, len(rows), 2):
    w("    " + ", ".join(rows[i:i + 2]) + ",")
w("  },")
w("}")
w("-- Holy Math has models for priests and paladins: another class leaves the rows unread (and lets them go);")
w("-- in the game each keeps the items it can wear that belong to a set or have an effect: all the addon")
w("-- reads since the Gear tab went. Outside it (tests, tools) every item is there")
w("local class = UnitClass and select(2, UnitClass(\"player\"))")
w("local bit = ({ PRIEST = 1, PALADIN = 2 })[class or \"\"]")
w("if ns and class and not bit then D.rows = nil; return D end")
w("local SLOTS = { %s }" % ", ".join(lua(x) for x in SLOT_CODE))
w("local PROFS = { %s }" % ", ".join(lua(x) for x in PROF_CODE))
w("-- the rows as tables, once at load")
w("D.items = {}")
w("for _, r in ipairs(D.rows) do if not (ns and bit) or (r[21] % (bit * 2) >= bit and (r[10] ~= 0 or r[23])) then")
w("  local stats = {}")
w("  for j, k in ipairs({ \"healing\", \"int\", \"spirit\", \"mp5\", \"critR\", \"hasteR\" }) do")
w("    if r[13 + j] ~= 0 then stats[k] = r[13 + j] end")
w("  end")
w("  local it = { id = r[1], name = r[2], key = r[3] ~= 0 and (r[1] .. \":\" .. r[3]) or tostring(r[1]),")
w("    suffix = r[3] ~= 0 and (r[2]:match(\" (of [%a' ]+)$\") or \"\") or \"\", slot = SLOTS[r[4]], lvl = r[5], q = r[6],")
w("    unique = r[7] == 1, use = r[8] == 1, limit = r[9], set = r[10], setName = D.setNames[r[10]] or \"\",")
w("    prof = PROFS[r[11] + 1], pvp = { A = r[13] % 2 == 1, H = r[13] >= 2 }, stats = stats, kinds = r[20],")
w("    zones = r[22] ~= 0 and r[22] or nil, fx = r[23], cls = r[21] }")
w("  if r[12] % 2 == 1 then it.A = true end")
w("  if r[12] >= 2 then it.H = true end")
w("  D.items[#D.items + 1] = it")
w("end end")
w("D.rows = nil")
w("D.byKey = {}")
w("for _, it in ipairs(D.items) do D.byKey[it.key] = it end")
w("if ns then ns.GearData = D end")
w("return D")
print("\n".join(out))
sys.stderr.write("%d items kept of %d\n" % (len(keep), len(items)))
