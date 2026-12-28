# Holy Math

## 2.14.1

- **A simpler Stats tab.** One table: what a point of each stat on your gear is worth. Intellect and Spirit show what their number is made of, for example "0.55 from a bigger mana pool + 0.18 from crit". No stat values changed.
- **The raid logs' own values** are on the Math tab only, under "What a stat is worth". What 1 healing a second from a proc or trinket is worth is there now too.

## 2.14.0

- **A new tab: Enchants & consumables.** What to put on each piece of gear and what to use in a raid, one pick a row, for your spec: Holy Priest, Discipline Priest or Holy Paladin. Each row shows only what to get and whether you have it: a tick, the healing power you'd gain, or that it's in your bags. Hover a row for what it's worth and what to take instead; shift-click links the item.
  - **The pick is what's worth the most**, by the raid logs' stat values. When two are about equal, it's the one more healers in 23,617 raid boss kills use.
  - **Shoulders and cloaks** have no enchant that heals, so any enchant there gets the tick.
  - **As in a raid:** a crit elixir's intellect and spirit don't count, because Arcane Intellect and Divine Spirit override them.
- **More enchants known:** Arcanum of Rapidity (1% haste), Enchant Weapon - Healing Power (+55), Enchant Shield - Critical Strike, and Excellent Spirit and Superior Intellect on an off hand. Item tooltips count them too.

## 2.13.0

- **Gear is valued with real raid kills.** What a stat on gear is worth now comes from raid boss kills on Warcraft Logs (December 2026): what it was worth to healers of your spec as they really played. There is a table each for Holy Priest, Discipline Priest and Holy Paladin, and your spec is read from your talents. Your own talents, race and buffs still decide what an item gives you. It's made for raids; dungeons aren't in it.
- **Everything about gear is in healing power.** Item tooltips no longer show HPS. Less than 1 healing power either way is **About equal**, with no bag arrow.
- **Nothing to set up for gear.** Playstyles, HPS, fight length, raid size, mana and potion settings are gone. The Stats tab shows your spec and what each stat is worth.
- **Spell settings are on the Math tab only**, and start at what 23,617 raid kills show: overheal for every spell, 3.74 heals per Prayer of Mending, 4.77 people per Prayer of Healing, 2.94 per Holy Nova, and Litany of Light on 62% of heals. Paladins: 38% of heals on your Oath's target and 4.57 people per Light's Vigil. A setting you never changed moves to the new number; one you set yourself stays.
- **The 16 December patch for Holy Paladins:** Holy Shock heals more, Oath of Light's bonus is bigger (all of it on ranks near your level, less on old ones), Light's Vigil costs less and Illumination gives 70% of the cost back.
- **Prayer of Mending** now gets healing from Spiritual Guidance, and your crit counts about twice in it, as in raid logs. **Improved Power Word: Shield** raises only the shield's base, not the part from healing power. Litany of Light also pays for Holy Nova.
- **Trinkets you click count as often as healers really use them**, about 57% of the times they could. Use yours every time it's ready and it's worth more than shown.
- **Robes of Insight** makes every spell cheaper for its 12 seconds, not just the next one, so it's worth more.
- **Lighter:** valuing an item is now a simple sum, so bag arrows fill in faster, and the addon keeps less item data in memory.

## 2.12.1

- **Clearer item tooltips when a set bonus changes.** An item that completes or breaks a set bonus now shows its own value (Item), a line for each set bonus, and a Total. The verdict (Upgrade or Downgrade) and the bag arrow follow Total. The number was right before, but a lone "Breaks ..." line under "Over what you wear" looked like it should be taken off it again.

## 2.12.0

- **A simpler window: Stats, Math and Options.** Holy Math does two things: your stats, and whether an item is better or worse (item tooltips and bag arrows).
  - **Stats** shows your playstyle (the old "Counts you as"), your HPS, what each stat is worth, where your healing comes from, and your fight: its length on the left, your mana (Mana Tide and other mana sources, potions) on the right.
  - **Options** is a new tab with the other settings: the item tooltips and bag arrows, the action bar numbers and the minimap button. Right-click the minimap button to open it.
  - **The Consumables and Enchants tabs are gone**, and so is **Try gear** on the Math tab. The item tooltips still split an enchanted item into Item, Enchant and Total.
- **Enchants without a formula item link to the enchanter's spell.** Enchant Gloves - Minor Haste and trainer enchants such as Enchant Chest - Superior Intellect pointed at the enchant's effect, not the spell an enchanter casts, so they had a placeholder icon, no tooltip and the wrong Wowhead link. Now they use the enchanter's spell.
- **Stat values for a real raid.** What each stat is worth used to assume you cast every global cooldown with nothing else going on. Now it follows raid logs (yours and the top priests' on Warcraft Logs):
  - **Your stats as in a raid.** Warchief's Blessing and Rallying Cry of the Dragonslayer end when you enter a raid, so they're taken out of stats read in town; Arcane Intellect, Mark of the Wild and Divine Spirit are added when they aren't on you.
  - **Time with something to heal** (Stats tab, 75% by default): a boss isn't damage every global cooldown.
  - **Raid size** (Stats tab) sets each spell's overheal to what top priests waste in raids that size.
  - **Blessing of Wisdom and Mana Spring Totem** count by default; the game's regen numbers leave their mana out.
  - **Penance** is counted at three casts in four of its cooldowns, as top Disc priests manage.
  - **Three fights, not one.** Stat values and item tooltips are the average over a shorter, your and a longer fight, so a value doesn't jump when your fight is just past a potion or a Mana Tide.
  - **Mana and time run out together.** Holy Math splits shields and heals so your mana lasts the whole fight and ends near empty at the kill, as a healer aims to play it.
- **Steadier values.** MP5, intellect and haste no longer swing when you move a setting a little, and haste is never worth less than nothing.
- **No more lag in raids.** Holy Math works things out only when something needs the numbers (an item tooltip, an open bag, the window), and never in combat or during a boss fight. Bag arrows fill in a few items each frame, so opening bags no longer stutters. A raid's buffs coming and going no longer make it work everything out again.
- **Fixed:** an active "Set:" line in an item's tooltip was counted as that item's own stats.

## 2.11.0

- **Arrows on bag and bank items.** A green arrow on an item that is an upgrade, a red one pointing down on a downgrade, by the same number as the item tooltip. Switch them off under **Tooltips and minimap...** on the Stats tab. `/hm bags` lists what it found.
- **Item values fixed.** A stat on an item (or a stat change you try) could be credited with a better spell rank that the search happened to find once that stat was added, for example a Greater Heal rank switch with a shield playstyle. That made +18 healing on bracers look worth about three times as much per point as a +24 healing enchant. Now the change is counted from your stats as they are, with the better ranks, so only the stat itself counts.
- **"Best for you" with raid shields.** With Soul Warding, the search now also tries a shield on whoever takes damage next on every free global cooldown, as *Penance + raid shields* does. It's never left below a built-in playstyle: if one heals more with your stats now, Best for you is that one.
- **HPS in the playstyle menu.** "Counts you as" shows what each playstyle heals per second with your stats now, beside its name and in its tooltip.
- **Revelation counted spell by spell** for a priest. It rolls 8% on each heal that doesn't crit (each Penance bolt rolls), and the next Lesser Heal, Heal, Flash Heal, Greater Heal, Prayer of Healing, Holy Nova or Penance crits. Power Word: Shield, Renew and Prayer of Mending don't roll it or use it, and on Penance it crits one bolt (a raid log of 60 procs: 28 of 28 shields left it, 30 of 30 Penance bolts used it). A paladin's is counted as before.
- **Enchant Gloves - Minor Haste** (+1% haste) is on the Enchants tab. Before, Holy Math didn't know it, so gloves with it counted as unenchanted.
- **Crit from "chance to get a critical strike"** (no "with spells", as on Sorrow's Reflection) now counts in item tooltips. Crit on Forever counts for spells too; the Stats tab already counted it.

## 2.10.0

- **The Consumables tab follows the raid consumables list.**
  - **Flask:** Flask of Natural Aggression is listed. Its +2% crit only works in Mount Hyjal, Hyjal Summit and The Barrow Deeps, so it counts as 0 HPS; its tooltip says what the crit would add there.
  - **Crit elixirs:** all five are listed, Grizzly too. Their crit doesn't stack, so in a raid any of them will do.
  - **Health elixir:** a new row for Elixir of Greater Fortitude. It gives no healing, so it shows 0 HPS, with a tick when you have it on.
  - **Food:** Bat Hachee and Prehistoric Pulled Raptor show beside Soaring Pamplona, and the crit foods (Grilled Squid, Hot Smoked Bass) are in.
  - **Beverage:** the row is back, with Kreeg's Stout Beatdown and Rumsey Rum Black Label.
  - **Zanza buff:** Lung Juice Cocktail joins Cerebral Cortex Compound and Gizzard Gum.
- **The 16 December priest patch.** Penance heals twice as much, Soul Warding takes 60% off Power Word: Shield, the lower shield ranks absorb more (11 December), and Mana Tide gives 25% more. Holy Math's priest data is updated to the game's (wowsims, 16 Dec).
  - **Soul Warding and Mental Agility multiply** on the shield's cost, as the game does with two cost cuts: rank 10 costs 500 x 0.4 x 0.9 = 180.
  - **Power Infusion now buffs you too**, so with the talent it's cast on cooldown: your healing and shields are 20% more for its 15 seconds, and its mana is counted. The Math tab shows it on a line of its own.
- **Two new playstyles for a Penance build:** *Penance + raid shields* (Penance and a shield on the tank on cooldown, then a shield on whoever takes damage next every free global cooldown, Greater Heal when no one is left to shield) and *Penance + party shields* (a shield on a party member every 4 seconds, Greater Heal on the tank). Only offered when you have Penance.
- **New defaults from real logs:** Prayer of Mending heals 3 people a cast, not 4 (top raid priests on Forever average 3.1), and 15% of a shield goes unused (11% in an Onyxia log, more when you shield everyone). If you never changed them, your settings move to the new values.
- **The 15 December raid item buff.** Item data updated to the game's latest (wowsims, 15 Dec): about 300 raid items from Hyjal Summit, The Barrow Deeps and Onyxia's Lair have a higher item level and new stats, so item tooltips, Try gear and set bonuses use the new numbers. The crafted Tailoring Conviction pieces are unchanged.
- **Only what's worth having.** Anything another item in its row beats on every stat is no longer listed (the lesser healing elixirs at 60), unless you have it on. Rows show up to seven items.

## 2.9.0

- **Enchants on item tooltips.** An enchanted item now shows three lines: the item, its enchant (for example "Enchant (+8 Int)"), and the total. Before, the enchant was left out of the number. The enchant's number is the one the Enchants tab gives, procs like Insight included. An item without an enchant keeps its one line.
  - An enchanted item from your bags shows its enchant in place of the one on yours, and Upgrade or Downgrade follows the total.
- **Hold Shift over an item** to see what each of its stats gives you, best first, under the item's line. Its use or proc effect and set bonuses get lines of their own, and the lines add up to the item's number. Stats that do nothing for healing, like stamina, show a dash. Over what you wear, it's what each stat's change gives.
- **Crit elixirs in the right order.** Owl, Sages and Whale give the same 2% crit as Grizzly, so the row picked among them at random and could put Grizzly's strength first. Now their own stat counts: Owl's +25 intellect and Sages' and Whale's +25 spirit add to their number when no Arcane Intellect or Divine Spirit is on you. With those buffs on, the buff overrides the elixir's stat, so they show the same number, and the one whose stat would help you most comes first. The tooltip says whether its stat counted. Grizzly is gone from the row, since the Owl always beats it for a healer.
- **Only consumables that are in the game.** Brilliant Mana Oil, Brilliant Wizard Oil, Mageblood Elixir and Spirit of Zanza come from Zul'Gurub and the Zandalar Tribe, which Forever doesn't have yet, so the rows no longer list them. Lesser Mana Oil now leads the weapon oil row.
- **No more rum or stout row** on the Consumables tab.

## 2.8.1

- **The new raids' items.** Holy Math now knows the items from Hyjal Summit, The Barrow Deeps and Onyxia's Lair: in item tooltips, Try gear on the Math tab, and set bonuses. That includes the raid Vestments of Conviction with its Halo and Robes, which count toward the same set as the Tailoring pieces.
- **Raiments of Conviction's 4-piece bonus counts** (+14 healing).
- Item data updated to the game's latest (wowsims, 11 Dec): the Silithus quest rewards are in, and Elemental Focus Band and Wavefront Necklace are out until a later phase.

## 2.8.0

- **Try gear on the Math tab.** At the top of the tab, search for an item by name or Shift-click any item link (bags, chat) while the tab is open. It goes on in place of what you wear, counted as the item tooltips count it: its stats and effects, and the set bonuses it completes or breaks.
  - Your HPS now and with the items you're trying. Try several at once: each gets its own line with its worth on its own and in order, and the "in order" numbers add up to the change.
  - Every number on the sheet gets a What if column and a Change column beside yours.
  - Nothing of yours changes. Clear takes them all off, and the cross on a line takes that item off.
- **Fixed:** macros with `#showtooltip` on your action bars now show Holy Math's lines for the spell they cast, following [help]/[harm] and the macro's other conditions.

## 2.7.0

- **Numbers on your action bars.** The buttons of the healing spells you know show the rank's numbers, each in its own colour and corner, clear of the keybind:
  - Top left: heal per mana. Green on your most efficient rank, orange on a downranked one.
  - Bottom left: expected heal (with crits).
  - Bottom right: casts until you run out of mana, with your mana now and what you regenerate while casting.
  - Right: heal per second (off by default).
- **Action bars...** on the Stats tab switches each number and each mark on or off. Works with Blizzard's bars, Bartender4, ElvUI and Dominos. A macro's name is hidden while its numbers show.

## 2.6.0

- **Spell tooltips show more, and Shift shows the math.**
  - On hover: the expected heal (with crits), heal per mana and per second, and the most efficient rank.
  - A downranked rank says what it really heals and its share of your healing power. The game's own tooltip can leave the penalty out.
  - Hold Shift: base heal + coefficient x healing power, talents, crits and your overheal, step by step. Then every rank as heal / mana = heal per mana: the most efficient in green, downranked ones with their share in orange.

## 2.5.0

- **Item tooltips say Upgrade or Downgrade** in the header, next to Holy Math.
- **Set bonuses count in item tooltips.** An item that completes or breaks a set bonus has it in its number, with a line of its own: "Completes Vestments of the Virtuous (3)" or "Breaks ...". On a piece you wear, "Part of ..." says what its bonus is worth.
- **A one-hander while you wear a staff** now gets a number: it's weighed against the staff with nothing in your off hand, and the tooltip says so. Off-hand items still show nothing next to a staff.
- **Alchemist's Stone counts.** Worn, your mana potions give more mana in your HPS and on the Math tab. In its tooltip, it's valued by the potions in your list.
- **Fixed:** a number missing from the tooltip of items that load late, such as ones with "<Random enchantment>".
- **Fixed:** shift-clicking a consumable or enchant into chat no longer gets Holy Math blocked by the game. Only the game's own links go to chat; an item the game hasn't loaded yet goes in once it has.

## 2.4.0

- **New Enchants tab**, beside Consumables (no more Show switch):
  - A row per slot with its three best enchants, and what the best adds over the enchant on your item.
  - The weapon rows follow what you hold: a two-hander shows Two-hand; a one-hander shows Weapon and your off hand. Priests no longer see a Shield row.
  - A graph of the slot you click, from 150 below your spirit up to 1000: each enchant's healing per second as your spirit changes, with where each one is the best. For example, when Insight overtakes Revelation or Mighty Healing Power. Hover it to see each enchant at that spirit.
- **Fixed the order when you already have something on.** An enchant or consumable you had on was listed first even when another was better. With Revelation on your weapon, it came before Insight although Insight adds more. Both tabs now rank by what each gives over none, and still show the gain over yours.

## 2.3.1

- **Crit written as "1.0%" is read again.** Since Forever's December patch, item tooltips can write crit with a decimal ("by 1.0%"). Holy Math only read whole numbers, so items such as Eye of the Beast counted their crit as nothing.
- **Game data updated to Forever's December patch** (wowsims, with hotfixes to 3 Dec). Priest spells and the stats of existing gear are unchanged; the gear list follows which items are out now.
- **The crit elixirs are back on the Consumables tab.** wowsims now puts Owl, Sages, Whale, Grizzly and Mongoose in their own crit group, which had dropped them from the "Crit elixir" row.
- Blessed Sunfruit Juice and Bottled Alterac Spring Water now count their +10 spirit.

## 2.3.0

- **Consumables tab, as a Forever raid consumables guide has it:**
  - Elixirs of different kinds stack, so healing (Cleric's), MP5 (Mageblood) and crit elixirs each get their own row.
  - The crit elixirs (Owl, Sages, Whale, Grizzly, Mongoose) count only their 2% crit, because class buffs override their intellect or spirit. Their crit doesn't stack, so they share one row; get the cheapest.
  - Intellect and spirit elixirs on their own add nothing over Arcane Intellect and Divine Spirit, so they're no longer listed.
  - New rows: rum or stout (Kreeg's Stout Beatdown) and Zanza buffs (Spirit of Zanza, Cerebral Cortex Compound, Gizzard Gum).

## 2.2.1

- Battlegrounds such as Alterac Valley: the game hides your stats there even out of combat. Holy Math now keeps your last read from outside, as it does in combat, instead of showing "Could not read". If it has no read yet, it says the game hides them and reads again when they show.

## 2.2.0

**Your gear's effects now count everywhere.** Trinket effects and weapon enchant procs were only counted in their own tooltips and the Consumables tab. Now your HPS and stat values include them too, on average over your fight.

- **Your trinkets:** Dormant Heart's healing, Serenity Field's spirit, Second Wind's mana and the rest.
- **Insight on your weapon:** the spirit it gives on average (it's up about a fifth of the fight), with the healing Spiritual Guidance makes of it. Each point of spirit is worth that much more with it.
- **Revelation on your weapon:** the crit it gives your direct heals on average.
- **Numbers no longer jump while a buff from your gear is up.** While Insight, Dormant Heart's Eternal Power or a trinket you used is active, the game shows your stats raised. Holy Math now takes that out, as it does a Mender's Potion's healing, since the effect is already counted on average. `/hm check` says when it did. This part isn't checked in game yet: if a number looks off while a buff is up, send `/hm check`.
- **Your stats say so:** `/hm show` and the Math tab note what your gear adds on average, since they no longer match the character sheet. A value you type on the Math tab still wins.

**Also**

- **Dormant Heart of the Mountain is valued lower, and more honestly.** It counted your Greater Heals as perfectly spaced, one every 15 s, which kept its buff up almost all fight. Now they come when someone needs healing, at random times, so with 4 a minute it's up about 60% of the fight instead of about 95%. Refreshing it on purpose does better than that.
- **Dormant Heart works for Holy Paladins:** Holy Light procs it, as the game's tooltip says. It counted for nothing on a paladin before.
- **Regen read right when the game's number is off.** In combat (seen with Second Wind up) the game can report the same regen while casting as out of combat, which made Holy Math think your spirit gave no regen and count it all as MP5. It now notices and works spirit's part out from the game's formula. `/hm check` says when it did.

## 2.1.0

**Holy Paladins are here.** Log in on a Holy Paladin and Holy Math works the same way it does for priests: your HPS and stat values, item and spell tooltips, the Consumables tab and the Math tab, all with paladin spells and talents.

- **Your fight** (Stats tab) has two paladin settings: the share of your heals on your Oath of Light target, and how many people Light's Vigil reaches. Also `/hm set oath <percent>` and `/hm set vigil <1-5>`.
- **Best for you** tries Light's Vigil, Holy Shock, Holy Light on Infusion of Light procs, and Flash of Light or Holy Light as your main heal.
- **Item tooltips** know paladin gear: mail, plate, shields, paladin weapons, and the Justice Armor set.
- The numbers follow wowsims' paladin code and DoubleZug's paladin spreadsheet. Players checked crits with Holy Power (175%) and Illumination on Light's Vigil (mana back once per Vigil), and a level 42 Holy Paladin's spells, talents and tooltips matched in game. Still unchecked: how much of Oath of Light's bonus a low rank gets.

**Also new**

- The Settings tab is now called **Stats**.
- A new icon: a page of figures, for both classes.
