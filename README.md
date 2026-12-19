# Holy Math

The maths behind a healing **priest** or **Holy Paladin** in **World of Warcraft: Forever**, worked out on your own stats and the game's own spell data. Log in on either and Holy Math works out that class's spells, talents and gear. Get it on [CurseForge](https://www.curseforge.com/wow/addons/holy-math/).

![The Stats tab](media/settings.webp)

## What it does

- **Item tooltips:** whether an item is an upgrade and how much it would raise or lower your healing per second, e.g. `Over what you wear  +16.2 HPS (+1.8%)`. Set bonuses the item completes or breaks are in the number, each with a line of its own. For rings and trinkets you get a line for each of the two you wear. An enchanted item splits its number into the item, the enchant and the total. Hold Shift for what each of the item's stats gives you.
- **Bag arrows:** a green arrow on items in your bags and bank that are an upgrade, a red one pointing down on a downgrade, by the same number as the item tooltip. Switch them off under **Tooltips and minimap...** on the Stats tab.
- **Spell tooltips:** the expected heal, heal per mana and per second for every rank you know, and which rank is the most efficient. A downranked rank says what it really heals. Hold Shift for the math (base heal, healing power, talents, crits, overheal) and every rank side by side.
- **Action bars:** numbers on the buttons of your healing spells, for the rank on the button: expected heal, heal per mana, heal per second and casts until you run out of mana, each in its own colour and corner (clear of the keybind) and each switched on or off with **Action bars...** on the Stats tab. The heal per mana turns green on your most efficient rank and orange on a downranked one. Works with Blizzard's bars, Bartender4, ElvUI and Dominos.
- **Your HPS and stat values:** what you heal per second in a fight, and what intellect, MP5, spirit, crit and haste are worth to you right now.
- **Consumables and enchants:** the best flask, healing, MP5, crit and health elixirs, weapon oil, food or drink, beverage, Zanza buff, potion and rune for you, and the best enchant for each slot, ranked by what each adds to your healing.
- **Math tab:** every number worked out step by step, with your own stats in it. Click a value to type your own. At the top, **Try gear**: search for an item or Shift-click one, and see your HPS with it on (several at once too), with every number on the sheet beside yours. Nothing of yours changes.

Everything updates by itself when your gear, buffs, talents or settings change. Holy Math counts you with the best way to use the spells you know, or a playstyle you pick on the Stats tab (the menu shows what each heals per second with your stats).

![The Consumables tab](media/consumables.webp)

![The Math tab](media/math.webp)

## Install

Download it from [CurseForge](https://www.curseforge.com/wow/addons/holy-math/), or copy the `HolyMath` folder into `World of Warcraft/_forever_/Interface/AddOns/` and restart the game. It turns on for priests and paladins.

## Use

Click the minimap button (or type `/hm`) to open the window. Right-click the button for the Consumables tab.

| Command | |
|---|---|
| `/hm` | open or close the window |
| `/hm show` | a summary in chat |
| `/hm check` | where every number comes from |
| `/hm dump` | save what Holy Math reads, for bug reports (then `/reload`) |
| `/hm set fight <seconds>` | the fight length; `/hm set` lists the other settings |
| `/hm profile [name]` | list your profiles, or load one |
| `/hm minimap` | hide or show the minimap button |
| `/hm reset` | undo every value you typed on the Math tab |

**Stats tab:** the playstyle Holy Math counts you as, your HPS, what each stat is worth, and your fight: its length, Mana Tide and the potions you drink. A priest also sets Prayer of Mending bounces and group size; a paladin, the share of heals on their Oath of Light target and how many people Light's Vigil reaches.

**Paladins** are new. The numbers follow wowsims' paladin code and reproduce DoubleZug's paladin sheet, and a level 42 Holy Paladin's spells, talents and tooltips matched in game. Where the sheet and wowsims differ, Holy Math takes the sheet. Players checked two of those: Holy Power makes a crit heal 175% (wowsims: 225%), and Illumination gives mana back once per Light's Vigil. Oath of Light's bonus is scaled by each rank's coefficient, as DoubleZug's sheet has it (wowsims gives every rank the full bonus); that one isn't checked in game yet: Holy Light rank 1 on the Oath's target against someone else settles it.

**Consumables tab:** one row for each thing you can have at once, best first. Your active buffs are already in your stats, so each item is counted in place of the one you have on. A gold tick marks what you have on (or the potion in your list), a white tick what's in your bags. Right-click any icon for its Wowhead link.

**Enchants tab:** a row per slot with its three best enchants, counted over the enchant on your item; the weapon rows follow what you hold. Beside it, a graph of the slot you click as your spirit changes (up to 1000), with where each enchant is the best. Hover it for each enchant at that spirit.

**Profiles** (top right): keep several sets of settings, such as a short and a long fight, and switch between them.

## Where the numbers come from

- **Your stats and spells** are read from the game, so a patch that changes a spell is picked up without an update.
- **Spell, item, consumable and enchant data** is the game's own, as extracted by [wowsims/forever](https://github.com/wowsims/forever).
- **The fight model** started as a port of [doublezug's healer-priest spreadsheet](https://docs.google.com/spreadsheets/d/19SaCaDQJzhMFL-nIW4ryzFwI53FmsnDvaxRfLbvM-CE/edit?gid=1807392634#gid=1807392634); the paladin model follows wowsims' paladin code and [doublezug's paladin spreadsheet](https://docs.google.com/spreadsheets/d/1T92Cz_SWl8l2vLxPktBGeNRRRQ5G-b-LfTVnzBEn0mA/edit?gid=1807392634#gid=1807392634). Where the game shows something different, the game wins.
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
- The Consumables tab's layout is inspired by [KeystoneLoot](https://www.curseforge.com/wow/addons/keystoneloot).

## Licence

[GNU General Public License v3.0](LICENSE). The data in `Models/PriestData.lua`, `Models/PaladinData.lua`, `Models/GearData.lua` and `Models/ConsumableData.lua` comes from wowsims under the MIT licence; its notice is kept in those files.
