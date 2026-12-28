# Holy Math

The maths behind a healing **priest** or **Holy Paladin** in **World of Warcraft: Forever**, worked out on your own stats and the game's own spell data. Log in on either and Holy Math works out that class's spells, talents and gear. Get it on [CurseForge](https://www.curseforge.com/wow/addons/holy-math/).

## What it does

- **Item tooltips:** whether an item is better than what you wear, and by how much in healing power, e.g. `Over what you wear  +16.2 healing power`. What a stat is worth to your spec comes from raid logs, and what the item gives you from your own talents and buffs. Less than 1 healing power either way is "About equal". When the item completes or breaks a set bonus, the tooltip splits into Item, a line for each set bonus and Total; the verdict (Upgrade, Downgrade, About equal) and the bag arrow follow Total. For rings and trinkets you get a line for each of the two you wear. An enchanted item splits its number into the item, the enchant and the total. Hold Shift for what each of the item's stats gives you.
- **Bag arrows:** a green arrow on items in your bags and bank that are an upgrade, a red one pointing down on a downgrade, by the same number as the item tooltip. Switch them off on the Options tab.
- **Spell tooltips:** the expected heal, heal per mana and per second for every rank you know, and which rank is the most efficient. A downranked rank says what it really heals. Hold Shift for the math (base heal, healing power, talents, crits, overheal) and every rank side by side.
- **Action bars:** numbers on the buttons of your healing spells, for the rank on the button: expected heal, heal per mana, heal per second and casts until you run out of mana, each in its own colour and corner (clear of the keybind) and each switched on or off on the Options tab. The heal per mana turns green on your most efficient rank and orange on a downranked one. Works with Blizzard's bars, Bartender4, ElvUI and Dominos.
- **Stat values:** what intellect, spirit, MP5, crit and haste on gear are worth to you in a raid, in healing power.
- **Enchants & consumables:** what to put on your gear and use in raids for your spec, one pick a row. Hover for what it is worth in healing power and what to take instead.
- **Math tab:** every number worked out step by step, with your own stats in it. Click a value to type your own.

Everything follows your gear, buffs, talents and settings, worked out only when something needs it and never in a fight, so it stays out of the way in raids. For gear there is nothing to set up: your spec (Holy Priest, Discipline Priest or Holy Paladin) is read from your talents. It is made for raids; dungeons are not in it.

## Install

Download it from [CurseForge](https://www.curseforge.com/wow/addons/holy-math/), or copy the `HolyMath` folder into `World of Warcraft/_forever_/Interface/AddOns/` and restart the game. It turns on for priests and paladins.

## Use

Click the minimap button (or type `/hm`) to open the window. Right-click the button for the Options tab.

| Command | |
|---|---|
| `/hm` | open or close the window |
| `/hm show` | a summary in chat |
| `/hm check` | where every number comes from |
| `/hm dump` | save what Holy Math reads, for bug reports (then `/reload`) |
| `/hm set` | lists the settings your spell numbers use (overheal, bounces, people reached) and how to set them |
| `/hm profile [name]` | list your profiles, or load one |
| `/hm minimap` | hide or show the minimap button |
| `/hm reset` | undo every value you typed on the Math tab |

**Stats tab:** your spec, what each stat on gear is worth to you, and what that is made of (intellect: mana and crit). It is only about gear: what your spell numbers count with (overheal per spell, Prayer of Mending bounces, people reached by group heals; for a paladin the share of heals on their Oath of Light target and how many people Light's Vigil reaches) is set on the Math tab.

**Enchants & consumables tab:** one pick a slot and one a kind of consumable, best by worth (the more used one when two are about equal), with a tick when you have it on. Hover a row for its worth and the alternatives.

**Math tab:** every number step by step (see above).

**Options tab:** the other settings: the item tooltips and bag arrows, the action bar numbers and the minimap button.

**Paladins** are new. The numbers follow wowsims' paladin code with the patch of 16 December 2026 in it, and were checked against raid logs after that patch: what each heal does, Holy Power (a crit heals 175%), Oath of Light (its whole bonus on a rank near your level, less on older ranks) and Illumination (70% back; once per Light's Vigil). The model also reproduces DoubleZug's paladin sheet, made before the patch, and a level 42 Holy Paladin's spells, talents and tooltips matched in game.

**Profiles** (top right): keep several sets of settings, such as one for your 20-man raid and one for a 40-man with more overheal, and switch between them.

## Where the numbers come from

- **Your stats and spells** are read from the game, so a patch that changes a spell is picked up without an update.
- **Spell, item, consumable and enchant data** is the game's own, as extracted by [wowsims/forever](https://github.com/wowsims/forever).
- **What a stat is worth** is what a point was worth to healers of your spec as they really played in 5,534 raid boss kills on [Warcraft Logs](https://forever.warcraftlogs.com) (December 2026). Healers who cast as those in the logs did were simulated with a little more of each stat, and checked against kills they weren't tuned on.
- **The spell model** started as a port of [doublezug's healer-priest spreadsheet](https://docs.google.com/spreadsheets/d/19SaCaDQJzhMFL-nIW4ryzFwI53FmsnDvaxRfLbvM-CE/edit?gid=1807392634#gid=1807392634); the paladin model follows wowsims' paladin code and [doublezug's paladin spreadsheet](https://docs.google.com/spreadsheets/d/1T92Cz_SWl8l2vLxPktBGeNRRRQ5G-b-LfTVnzBEn0mA/edit?gid=1807392634#gid=1807392634). Where the game shows something different, the game wins.
- **Checked in game:** for priests, spell costs, heals, coefficients, downranking, talents, intellect to crit and spirit regen; for paladins, spell costs, heals, talents and spirit regen.

## Development

```bash
lua5.1 tests/run_tests.lua    # the model
lua5.1 tests/smoke_wow.lua    # the whole addon against a fake game client
```

The data files are generated from a wowsims checkout:

```bash
git clone --depth 1 https://github.com/wowsims/forever ~/Source/wowsims-forever
python3 -I tools/gen_priest_data.py ~/Source/wowsims-forever > Models/PriestData.lua
python3 -I tools/gen_paladin_data.py ~/Source/wowsims-forever > Models/PaladinData.lua
python3 -I tools/gen_gear_data.py ~/Source/wowsims-forever > Models/GearData.lua
python3 -I tools/gen_consumable_data.py ~/Source/wowsims-forever > Models/ConsumableData.lua
```

`AGENTS.md` has the details for maintainers.

## Credits

- Game data: [wowsims](https://github.com/wowsims/forever), MIT licence.
- The original healing model: [the healer-priest spreadsheet](https://docs.google.com/spreadsheets/d/19SaCaDQJzhMFL-nIW4ryzFwI53FmsnDvaxRfLbvM-CE/edit?gid=1807392634#gid=1807392634) and [the paladin spreadsheet](https://docs.google.com/spreadsheets/d/1T92Cz_SWl8l2vLxPktBGeNRRRQ5G-b-LfTVnzBEn0mA/edit?gid=1807392634#gid=1807392634) by **doublezug**.

## Licence

[GNU General Public License v3.0](LICENSE). The data in `Models/PriestData.lua`, `Models/PaladinData.lua`, `Models/GearData.lua` and `Models/ConsumableData.lua` comes from wowsims under the MIT licence; its notice is kept in those files.
