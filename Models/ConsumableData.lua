--[[ Holy Math - Models/ConsumableData.lua  (GENERATED - do not edit by hand)
     Made by tools/gen_consumable_data.py from wowsims/forever, commit 98b4a38efcd3cfe77dc5c8004c21ad26121eb413 2026-12-27.
     The flasks, elixirs, food, drinks, weapon oils and other buffs a healing priest or paladin gets
     something from in WoW: Forever, each in the row of what doesn't stack with it. What another item
     of its row beats in every stat at the same or a lower level is hidden (kept to see you have it).
     Potions and runes
     are the model's (E.POTIONS). The game's own data as wowsims extracted it from the Forever client.
     wowsims licence (MIT): Copyright (c) 2022 wowsims team. THE SOFTWARE IS PROVIDED "AS IS".
]]--

local _, ns = ...
local D = {
  source = "wowsims/forever 98b4a38efcd3cfe77dc5c8004c21ad26121eb413 2026-12-27",
  -- the rows, in order: one of each can be up at once
  rows = { "flask", "elixirHeal", "elixirMp5", "elixirCrit", "elixirHealth", "food", "rum", "zanza", "oil" },
  -- id, name, required level, row, then healing, intellect, spirit, MP5, spell crit %, maximum mana, the
  -- buff's spell id (an oil: its weapon enchant's id) for seeing which one you have, and for food and
  -- drink the buff's amount (many
  -- share one Well Fed buff), the profession it needs (wowsims' number, 0 for none), 1 when hidden, and
  -- who can use it (1 priests, 2 paladins, 3 both), then a crit elixir's own stat and its amount
  -- ("" and 0: none): it counts only while no class buff of that stat (raidBuffs) is on you; then the
  -- stamina and health it gives (no healing: shown to see you have it), and a Natural flask's crit % in
  -- Mount Hyjal, Hyjal Summit and The Barrow Deeps (not counted elsewhere)
  items = {
    {13511,"Flask of Distilled Wisdom",50,"flask",0,0,0,0,0,2000,17627,0,0,0,3,"",0,0,0,0},
    {274274,"Flask of Natural Aggression",55,"flask",0,0,0,0,0,0,1293741,0,0,0,3,"",0,30,0,2},
    {250330,"Minor Cleric's Elixir",5,"elixirHeal",10,0,0,0,0,0,1250922,0,0,0,3,"",0,0,0,0},
    {250331,"Lesser Cleric's Elixir",25,"elixirHeal",20,0,0,0,0,0,1250924,0,0,0,3,"",0,0,0,0},
    {250332,"Cleric's Elixir",45,"elixirHeal",30,0,0,0,0,0,1250925,0,0,0,3,"",0,0,0,0},
    {250333,"Greater Cleric's Elixir",55,"elixirHeal",40,0,0,0,0,0,1250926,0,0,0,3,"",0,0,0,0},
    {250339,"Minor Mageblood Elixir",5,"elixirMp5",0,0,0,3,0,0,1250942,0,0,0,3,"",0,0,0,0},
    {250340,"Lesser Mageblood Elixir",25,"elixirMp5",0,0,0,6,0,0,1250944,0,0,0,3,"",0,0,0,0},
    {250341,"Greater Mageblood Elixir",55,"elixirMp5",0,0,0,20,0,0,1250948,0,0,0,3,"",0,0,0,0},
    {13452,"Elixir of the Mongoose",46,"elixirCrit",0,0,0,0,2,0,17538,0,0,0,3,"",0,0,0,0},
    {250337,"Elixir of the Owl",55,"elixirCrit",0,0,0,0,2,0,1250940,0,0,0,3,"int",25,0,0,0},
    {250338,"Elixir of Sages",55,"elixirCrit",0,0,0,0,2,0,1250941,0,0,0,3,"spirit",25,0,0,0},
    {250348,"Elixir of the Whale",55,"elixirCrit",0,0,0,0,2,0,1250981,0,0,0,3,"spirit",25,0,0,0},
    {250351,"Elixir of the Grizzly",55,"elixirCrit",0,0,0,0,2,0,1250986,0,0,0,3,"",0,0,0,0},
    {2458,"Elixir of Minor Fortitude",2,"elixirHealth",0,0,0,0,0,0,2378,0,0,0,3,"",0,0,27,0},
    {3825,"Elixir of Lesser Fortitude",25,"elixirHealth",0,0,0,0,0,0,3593,0,0,0,3,"",0,0,120,0},
    {250334,"Elixir of Fortitude",45,"elixirHealth",0,0,0,0,0,0,1250928,0,0,0,3,"",0,0,200,0},
    {250329,"Elixir of the Phalanx",55,"elixirHealth",0,0,0,0,0,0,1250920,0,0,0,3,"",0,0,400,0},
    {250335,"Elixir of Greater Fortitude",55,"elixirHealth",0,0,0,0,0,0,1250931,0,0,0,3,"",0,0,400,0},
    {1082,"Redridge Goulash",5,"food",0,3,0,0,0,0,1248421,3,0,0,3,"",0,0,0,0},
    {2683,"Crab Cake",5,"food",0,3,0,0,0,0,1248421,3,0,0,3,"",0,0,0,0},
    {7806,"Lollipop",5,"food",0,0,2,0,0,0,19705,0,0,1,3,"",0,0,0,0},
    {7807,"Candy Bar",5,"food",0,0,2,0,0,0,19705,0,0,1,3,"",0,0,0,0},
    {7808,"Chocolate Square",5,"food",0,0,2,0,0,0,19705,0,0,1,3,"",0,0,0,0},
    {11584,"Cactus Apple Surprise",5,"food",0,0,2,0,0,0,19705,0,0,1,3,"",0,0,0,0},
    {249865,"Peace Tea",5,"food",2,0,0,0,0,0,1249927,2,0,1,3,"",0,0,0,0},
    {249866,"Royal Tea",5,"food",7,0,0,0,0,0,1249927,7,0,0,3,"",0,0,0,0},
    {249871,"Venomous Smoothie",5,"food",0,0,1,0,0,0,1249926,1,0,1,3,"",0,0,0,0},
    {249872,"Slimy Smoothie",5,"food",0,0,3,0,0,0,1249926,3,0,0,3,"",0,0,0,0},
    {250077,"Twice-Spiced Raptor Slice",5,"food",0,3,0,0,0,0,1248421,3,0,0,3,"",0,0,0,0},
    {263512,"Pincer Bites",5,"food",0,1,0,0,0,0,1248421,1,0,1,3,"",0,0,0,0},
    {2682,"Cooked Crab Claw",10,"food",0,1,0,0,0,0,1248421,1,0,1,3,"",0,0,0,0},
    {5477,"Strider Stew",10,"food",0,1,0,0,0,0,1248421,1,0,1,3,"",0,0,0,0},
    {12224,"Crispy Bat Wing",10,"food",0,1,0,0,0,0,1248421,1,0,1,3,"",0,0,0,0},
    {17197,"Gingerbread Cookie",10,"food",0,0,2,0,0,0,19705,0,0,1,3,"",0,0,0,0},
    {17198,"Egg Nog",10,"food",0,0,2,0,0,0,19705,0,0,1,3,"",0,0,0,0},
    {250079,"Tasty Raptor Bites",10,"food",0,1,0,0,0,0,1248421,1,0,1,3,"",0,0,0,0},
    {12210,"Roast Raptor",15,"food",0,5,0,0,0,0,1248421,5,0,0,3,"",0,0,0,0},
    {249867,"Root Tea",15,"food",11,0,0,0,0,0,1249927,11,0,0,3,"",0,0,0,0},
    {249873,"Mrrggl Smrrthle",15,"food",0,0,5,0,0,0,1249926,5,0,0,3,"",0,0,0,0},
    {5342,"Raptor Punch",18,"food",0,4,0,0,0,0,6114,0,0,1,3,"",0,0,0,0},
    {4457,"Barbecued Buzzard Wing",25,"food",0,10,0,0,0,0,1248421,10,0,0,3,"",0,0,0,0},
    {12216,"Spiced Chili Crab",25,"food",0,10,0,0,0,0,1248421,10,0,0,3,"",0,0,0,0},
    {249868,"Triage Tea",25,"food",22,0,0,0,0,0,1249927,22,0,0,3,"",0,0,0,0},
    {249874,"Calcified Smoothie",25,"food",0,0,10,0,0,0,1249926,10,0,0,3,"",0,0,0,0},
    {250073,"Raging Raptor Ribs",25,"food",0,10,0,0,0,0,1248421,10,0,0,3,"",0,0,0,0},
    {13928,"Grilled Squid",35,"food",0,0,0,0,1,0,1249523,1,0,0,3,"",0,0,0,0},
    {13929,"Hot Smoked Bass",35,"food",0,0,0,0,1,0,1249523,1,0,0,3,"",0,0,0,0},
    {18254,"Runn Tum Tuber Surprise",35,"food",0,15,0,0,0,0,1248421,15,0,0,3,"",0,0,0,0},
    {249869,"Sunny Tea",35,"food",33,0,0,0,0,0,1249927,33,0,0,3,"",0,0,0,0},
    {249875,"Spicy Smoothie",35,"food",0,0,15,0,0,0,1249926,15,0,0,3,"",0,0,0,0},
    {250076,"Raptor Rouladen",35,"food",0,15,0,0,0,0,1248421,15,0,0,3,"",0,0,0,0},
    {16971,"Clamlette Surprise",40,"food",0,0,12,0,0,0,19710,0,0,1,3,"",0,0,0,0},
    {13813,"Blessed Sunfruit Juice",45,"food",0,0,10,0,0,0,18140,0,0,1,3,"",0,0,0,0},
    {249870,"Sage's Tea",45,"food",44,0,0,0,0,0,1249927,44,0,0,3,"",0,0,0,0},
    {249876,"Wicked Smoothie",45,"food",0,0,20,0,0,0,1249926,20,0,0,3,"",0,0,0,0},
    {250066,"Soaring Pamplona",45,"food",0,20,0,0,0,0,1248421,20,0,0,3,"",0,0,0,0},
    {250067,"Bat Hachee",45,"food",0,20,0,0,0,0,1248421,20,0,0,3,"",0,0,0,0},
    {250075,"Prehistoric Pulled Raptor",45,"food",0,20,0,0,0,0,1248421,20,0,0,3,"",0,0,0,0},
    {19318,"Bottled Alterac Spring Water",55,"food",0,0,10,0,0,0,23698,0,0,1,3,"",0,0,0,0},
    {17048,"Rumsey Rum",1,"rum",0,0,0,0,0,0,20875,0,0,1,3,"",0,10,0,0},
    {18269,"Gordok Green Grog",1,"rum",0,0,0,0,0,0,22789,0,0,1,3,"",0,10,0,0},
    {18284,"Kreeg's Stout Beatdown",1,"rum",0,-5,25,0,0,0,22790,0,0,0,3,"",0,0,0,0},
    {20709,"Rumsey Rum Light",1,"rum",0,0,0,0,0,0,25037,0,0,1,3,"",0,5,0,0},
    {21114,"Rumsey Rum Dark",1,"rum",0,0,0,0,0,0,25722,0,0,1,3,"",0,10,0,0},
    {21151,"Rumsey Rum Black Label",1,"rum",0,0,0,0,0,0,25804,0,0,0,3,"",0,15,0,0},
    {8411,"Lung Juice Cocktail",1,"zanza",0,0,0,0,0,0,10668,0,0,0,3,"",0,25,0,0},
    {8423,"Cerebral Cortex Compound",1,"zanza",0,25,0,0,0,0,10692,0,0,0,3,"",0,0,0,0},
    {8424,"Gizzard Gum",1,"zanza",0,0,25,0,0,0,10693,0,0,0,3,"",0,0,0,0},
    {20744,"Minor Wizard Oil",5,"oil",8,0,0,0,0,0,2623,0,0,0,3,"",0,0,0,0},
    {20745,"Minor Mana Oil",20,"oil",10,0,0,5,0,0,2624,0,0,0,3,"",0,0,0,0},
    {20746,"Lesser Wizard Oil",30,"oil",16,0,0,0,0,0,2626,0,0,0,3,"",0,0,0,0},
    {20747,"Lesser Mana Oil",40,"oil",20,0,0,10,0,0,2625,0,0,0,3,"",0,0,0,0},
    {20750,"Wizard Oil",40,"oil",24,0,0,0,0,0,2627,0,0,0,3,"",0,0,0,0},
  },
  -- the class buffs that override a crit elixir's own stat (a raid's: in it, only the crit counts),
  -- by the stat, every rank's spell id
  raidBuffs = { int = { 1459, 1460, 1461, 10156, 10157, 23028 }, spirit = { 14752, 14818, 14819, 27681, 27841 } },
  -- enchants: the slot rows, in order, then each: enchant (effect) id, the item that teaches or puts it on
  -- (0: none), the spell that puts it on, name, row, healing, intellect, spirit, MP5, spell crit %, maximum mana, spell
  -- haste %, its proc
  -- ("insight", "revelation" or ""), 1 when another of its row beats it in every stat, and who can use it
  enchantRows = { "head", "neck", "shoulder", "back", "chest", "wrist", "hands", "legs", "feet", "weapon", "twohand", "offhand", "shield" },
  enchants = {
    {1483,11622,15340,"Lesser Arcane Amalgamation (+150 mana)","head",0,0,0,0,0,150,0,"",0,3},
    {1509,11648,15404,"Lesser Arcane Amalgamation (+8 intellect)","head",0,8,0,0,0,0,0,"",0,3},
    {1510,11649,15406,"Lesser Arcane Amalgamation (+8 spirit)","head",0,0,8,0,0,0,0,"",0,3},
    {2543,18329,22840,"Arcanum of Rapidity","head",0,0,0,0,0,0,1,"",0,3},
    {2544,18330,22844,"Arcanum of Focus","head",8,0,0,0,0,0,0,"",0,3},
    {8218,249502,1249057,"Enchant Necklace - Spell Power","neck",6,0,0,0,0,0,0,"",1,3},
    {8219,249503,1249058,"Enchant Necklace - Healing Power","neck",11,0,0,0,0,0,0,"",0,3},
    {24,6342,7443,"Enchant Chest - Minor Intellect","chest",0,2,0,0,0,0,0,"",1,3},
    {246,6346,7776,"Enchant Chest - Lesser Intellect","chest",0,3,0,0,0,0,0,"",1,3},
    {843,0,13607,"Enchant Chest - Intellect","chest",0,4,0,0,0,0,0,"",1,3},
    {847,0,13626,"Enchant Chest - Minor Stats","chest",0,1,1,0,0,0,0,"",1,3},
    {857,0,13663,"Enchant Chest - Greater Intellect","chest",0,6,0,0,0,0,0,"",1,3},
    {866,0,13700,"Enchant Chest - Lesser Stats","chest",0,2,2,0,0,0,0,"",1,3},
    {913,0,13917,"Enchant Chest - Superior Intellect","chest",0,8,0,0,0,0,0,"",1,3},
    {928,0,13941,"Enchant Chest - Stats","chest",0,3,3,0,0,0,0,"",1,3},
    {1891,16253,20025,"Enchant Chest - Greater Stats","chest",0,4,4,0,0,0,0,"",0,3},
    {1893,16242,20028,"Enchant Chest - Major Intellect","chest",0,10,0,0,0,0,0,"",0,3},
    {8482,252436,1254742,"Mystic Medium Armor Kit","chest",2,0,0,0,0,0,0,"",1,3},
    {8485,252452,1254750,"Mystic Heavy Armor Kit","chest",4,0,0,0,0,0,0,"",1,3},
    {8489,252462,1254767,"Mystic Thick Armor Kit","chest",5,0,0,0,0,0,0,"",1,3},
    {8492,252487,1254770,"Mystic Rugged Armor Kit","chest",6,0,0,0,0,0,0,"",0,3},
    {243,6344,7766,"Enchant Bracer - Minor Spirit","wrist",0,0,3,0,0,0,0,"",1,3},
    {246,249474,1248458,"Enchant Bracer - Minor Intellect","wrist",0,3,0,0,0,0,0,"",1,3},
    {851,0,13642,"Enchant Bracer - Spirit","wrist",0,0,5,0,0,0,0,"",1,3},
    {905,0,13822,"Enchant Bracer - Intellect","wrist",0,5,0,0,0,0,0,"",1,3},
    {907,11204,13846,"Enchant Bracer - Greater Spirit","wrist",0,0,7,0,0,0,0,"",1,3},
    {1883,16214,20008,"Enchant Bracer - Greater Intellect","wrist",0,7,0,0,0,0,0,"",1,3},
    {1884,16218,20009,"Enchant Bracer - Superior Spirit","wrist",0,0,9,0,0,0,0,"",0,3},
    {1901,249538,1248661,"Enchant Bracer - Superior Intellect","wrist",0,9,0,0,0,0,0,"",0,3},
    {2565,19446,23801,"Enchant Bracer - Mana Regeneration","wrist",0,0,0,4,0,0,0,"",0,3},
    {2566,19447,23802,"Enchant Bracer - Healing Power","wrist",24,0,0,0,0,0,0,"",0,3},
    {7665,274401,1220624,"Enchant Bracer - Greater Spellpower","wrist",16,0,0,0,0,0,0,"",1,3},
    {8203,6375,7859,"Enchant Bracer - Lesser Spirit","wrist",0,0,4,0,0,0,0,"",1,3},
    {8208,249475,1248459,"Enchant Bracer - Minor Healing Power","wrist",8,0,0,0,0,0,0,"",1,3},
    {8209,249489,1248498,"Enchant Bracer - Lesser Healing Power","wrist",16,0,0,0,0,0,0,"",1,3},
    {8734,0,13622,"Enchant Bracer - Lesser Intellect","wrist",0,3,0,0,0,0,0,"",1,3},
    {931,0,13948,"Enchant Gloves - Minor Haste","hands",0,0,0,0,0,0,1,"",0,3},
    {8482,252436,1254742,"Mystic Medium Armor Kit","hands",2,0,0,0,0,0,0,"",1,3},
    {8485,252452,1254750,"Mystic Heavy Armor Kit","hands",4,0,0,0,0,0,0,"",1,3},
    {8489,252462,1254767,"Mystic Thick Armor Kit","hands",5,0,0,0,0,0,0,"",1,3},
    {8492,252487,1254770,"Mystic Rugged Armor Kit","hands",6,0,0,0,0,0,0,"",0,3},
    {1483,11622,15340,"Lesser Arcane Amalgamation (+150 mana)","legs",0,0,0,0,0,150,0,"",0,3},
    {1509,11648,15404,"Lesser Arcane Amalgamation (+8 intellect)","legs",0,8,0,0,0,0,0,"",0,3},
    {1510,11649,15406,"Lesser Arcane Amalgamation (+8 spirit)","legs",0,0,8,0,0,0,0,"",0,3},
    {2543,18329,22840,"Arcanum of Rapidity","legs",0,0,0,0,0,0,1,"",0,3},
    {2544,18330,22844,"Arcanum of Focus","legs",8,0,0,0,0,0,0,"",0,3},
    {8482,252436,1254742,"Mystic Medium Armor Kit","legs",2,0,0,0,0,0,0,"",1,3},
    {8485,252452,1254750,"Mystic Heavy Armor Kit","legs",4,0,0,0,0,0,0,"",1,3},
    {8489,252462,1254767,"Mystic Thick Armor Kit","legs",5,0,0,0,0,0,0,"",1,3},
    {8492,252487,1254770,"Mystic Rugged Armor Kit","legs",6,0,0,0,0,0,0,"",1,3},
    {851,16220,20024,"Enchant Boots - Spirit","feet",0,0,5,0,0,0,0,"",0,3},
    {8203,11167,13687,"Enchant Boots - Lesser Spirit","feet",0,0,4,0,0,0,0,"",1,3},
    {8482,252436,1254742,"Mystic Medium Armor Kit","feet",2,0,0,0,0,0,0,"",1,3},
    {8485,252452,1254750,"Mystic Heavy Armor Kit","feet",4,0,0,0,0,0,0,"",1,3},
    {8489,252462,1254767,"Mystic Thick Armor Kit","feet",5,0,0,0,0,0,0,"",1,3},
    {8492,252487,1254770,"Mystic Rugged Armor Kit","feet",6,0,0,0,0,0,0,"",0,3},
    {2504,18259,22749,"Enchant Weapon - Spell Power","weapon",30,0,0,0,0,0,0,"",1,3},
    {2505,18260,22750,"Enchant Weapon - Healing Power","weapon",55,0,0,0,0,0,0,"",0,3},
    {2567,19448,23803,"Enchant Weapon - Mighty Spirit","weapon",0,0,22,0,0,0,0,"",0,3},
    {2568,19449,23804,"Enchant Weapon - Mighty Intellect","weapon",0,22,0,0,0,0,0,"",0,3},
    {8216,249479,1248757,"Enchant Weapon - Insight","weapon",0,0,0,0,0,0,0,"insight",0,3},
    {8217,249481,1248805,"Enchant Weapon - Revelation","weapon",0,0,0,0,0,0,0,"revelation",0,3},
    {723,6349,7793,"Enchant 2H Weapon - Lesser Intellect","twohand",0,5,0,0,0,0,0,"",1,3},
    {851,11038,13380,"Enchant 2H Weapon - Lesser Spirit","twohand",0,0,5,0,0,0,0,"",1,3},
    {1903,16255,20035,"Enchant 2H Weapon - Major Spirit","twohand",0,0,9,0,0,0,0,"",1,3},
    {1904,16249,20036,"Enchant 2H Weapon - Major Intellect","twohand",0,9,0,0,0,0,0,"",1,3},
    {2504,18259,22749,"Enchant Weapon - Spell Power","twohand",30,0,0,0,0,0,0,"",1,3},
    {2505,18260,22750,"Enchant Weapon - Healing Power","twohand",55,0,0,0,0,0,0,"",1,3},
    {2567,19448,23803,"Enchant Weapon - Mighty Spirit","twohand",0,0,22,0,0,0,0,"",0,3},
    {2568,19449,23804,"Enchant Weapon - Mighty Intellect","twohand",0,22,0,0,0,0,0,"",0,3},
    {7662,274394,1219580,"Enchant 2H Weapon - Spellblasting","twohand",65,0,0,0,0,0,0,"",1,3},
    {8211,249525,1248607,"Enchant 2H Weapon - Mighty Spell Power","twohand",55,0,0,0,0,0,0,"",1,3},
    {8212,249526,1248636,"Enchant 2H Weapon - Mighty Healing Power","twohand",100,0,0,0,0,0,0,"",0,3},
    {8216,249479,1248757,"Enchant Weapon - Insight","twohand",0,0,0,0,0,0,0,"insight",0,3},
    {8217,249481,1248805,"Enchant Weapon - Revelation","twohand",0,0,0,0,0,0,0,"revelation",0,3},
    {7659,274391,1219577,"Enchant Off-Hand - Superior Intellect","offhand",0,9,0,0,0,0,0,"",0,3},
    {7660,274392,1219578,"Enchant Off-Hand - Excellent Spirit","offhand",0,0,12,0,0,0,0,"",0,3},
    {7661,274393,1219579,"Enchant Off-Hand - Wisdom","offhand",0,6,5,0,0,0,0,"",0,3},
    {255,0,13485,"Enchant Shield - Lesser Spirit","shield",0,0,3,0,0,0,0,"",1,3},
    {851,0,13659,"Enchant Shield - Spirit","shield",0,0,5,0,0,0,0,"",1,3},
    {907,0,13905,"Enchant Shield - Greater Spirit","shield",0,0,7,0,0,0,0,"",1,3},
    {1890,16222,20016,"Enchant Shield - Superior Spirit","shield",0,0,9,0,0,0,0,"",0,3},
    {7664,274400,1220623,"Enchant Shield - Critical Strike","shield",0,0,0,0,1,0,0,"",0,3},
  },
}
-- Holy Math has models for priests and paladins: another class leaves the rows unread; each keeps its own
local class = UnitClass and select(2, UnitClass("player"))
local bit = ({ PRIEST = 1, PALADIN = 2 })[class or ""]
if ns and class and not bit then D.items, D.enchants = {}, {}; return D end
local function mine(m) return not (ns and bit) or m % (bit * 2) >= bit end
for _, list in ipairs({ "items", "enchants" }) do
  local kept, col = {}, 15                              -- who can use it: column 15 in both
  for _, r in ipairs(D[list]) do if mine(r[col]) then kept[#kept + 1] = r end end
  D[list] = kept
end
for i, r in ipairs(D.items) do
  local st = {}
  for j, k in ipairs({ "healing", "int", "spirit", "mp5", "crit", "mana" }) do
    if r[4 + j] ~= 0 then st[k] = r[4 + j] end
  end
  D.items[i] = { id = r[1], name = r[2], lvl = r[3], row = r[4], stats = st, aura = r[11], amount = r[12], prof = r[13],
    hidden = r[14] == 1, cls = r[15], own = r[16] ~= "" and { [r[16]] = r[17] } or nil,
    stamina = r[18] ~= 0 and r[18] or nil, health = r[19] ~= 0 and r[19] or nil, zoneCrit = r[20] ~= 0 and r[20] or nil }
end
D.byRow = {}
for _, it in ipairs(D.items) do
  D.byRow[it.row] = D.byRow[it.row] or {}
  if not it.hidden then table.insert(D.byRow[it.row], it) end
end
for i, r in ipairs(D.enchants) do
  local st = {}
  for j, k in ipairs({ "healing", "int", "spirit", "mp5", "crit", "mana", "haste" }) do
    if r[5 + j] ~= 0 then st[k] = r[5 + j] end
  end
  D.enchants[i] = { id = r[1], item = r[2], spell = r[3], name = r[4], row = r[5], stats = st,
    proc = r[13] ~= "" and r[13] or nil, hidden = r[14] == 1, enchant = true, cls = r[15] }
end
D.enchantByRow = {}
for _, e in ipairs(D.enchants) do
  D.enchantByRow[e.row] = D.enchantByRow[e.row] or {}
  if not e.hidden then table.insert(D.enchantByRow[e.row], e) end
end
if ns then ns.ConsumableData = D end
return D
