local _, P = ...

-- The stop value is the skill at which to switch to the next activity.
P.routes.Herbalism = {id = 182, steps = {
    {stop = 50, name = "Gather Peacebloom and Silverleaf", area = "Circle the roads and clearings in Elwynn Forest, Tirisfal Glades or your starting zone."},
    {stop = 100, name = "Gather Mageroyal and Briarthorn", area = "Follow the hills in Loch Modan or the northern Barrens. Add Briarthorn at 70."},
    {stop = 150, name = "Gather Bruiseweed, Wild Steelbloom and Kingsblood", area = "Circle Stonetalon Mountains or the Wetlands. Add Kingsblood at 125."},
    {stop = 185, name = "Gather Kingsblood, Liferoot and Fadeleaf", area = "Follow the rivers and tree lines in Arathi Highlands or Stranglethorn Vale."},
    {stop = 230, name = "Gather Khadgar's Whisker and Sungrass", area = "Start in the Swamp of Sorrows, then circle Feralas. Add Sungrass at 230."},
    {stop = 270, name = "Gather Sungrass and Golden Sansam", area = "Work the open grass in Feralas and the Hinterlands. Add Golden Sansam at 260."},
    {stop = 300, name = "Gather Dreamfoil and Plaguebloom", area = "Circle the Plaguelands. Add Plaguebloom at 285 and pick lower herbs that still grant skill."},
}}
P.routes.Mining = {id = 186, steps = {
    {stop = 65, name = "Mine Copper Veins", area = "Follow cliff faces and cave mouths in Dun Morogh, Durotar or another starting zone."},
    {stop = 125, name = "Mine Tin and Silver", area = "Loop the ridges of Loch Modan, Hillsbrad Foothills or the Barrens. Add Silver at 75."},
    {stop = 175, name = "Mine Iron Deposits", area = "Circle the mountain edges in Arathi Highlands or the Badlands. Add Gold at 155."},
    {stop = 245, name = "Mine Mithril Deposits", area = "Loop the rock walls in Tanaris, the Hinterlands or the Badlands. Add Truesilver at 230."},
    {stop = 275, name = "Mine Small Thorium Veins", area = "Follow the walls of Un'Goro Crater and Silithus. Keep mining skill-granting Mithril on the way."},
    {stop = 300, name = "Mine Rich and Small Thorium Veins", area = "Circle Eastern Plaguelands, Winterspring or Silithus."},
}}
P.routes.Skinning = {id = 393, steps = {
    {stop = 75, name = "Skin low-level beasts", area = "Start with boars, wolves or other level 1-5 beasts near a starting town. Move towards levels 10-15 as skill allows."},
    {stop = 125, name = "Skin level 15-25 beasts", area = "Follow boars, bears and raptors in Loch Modan, the Wetlands or the Barrens."},
    {stop = 175, name = "Skin level 25-35 beasts", area = "Hunt raptors in Arathi or cats and crocolisks in northern Stranglethorn."},
    {stop = 225, name = "Skin level 35-45 beasts", area = "Move south through Stranglethorn, then into Tanaris or Feralas."},
    {stop = 275, name = "Skin level 45-55 beasts", area = "Work through Feralas and the Un'Goro Crater dinosaurs."},
    {stop = 300, name = "Skin level 55-60 beasts", area = "Hunt the yetis and cats of Winterspring. Loot each kill before skinning."},
}}
P.routes.Fishing = {id = 356, steps = {
    {stop = 75, name = "Fish in starting-zone water", area = "Equip a fishing pole and cast in Elwynn Forest or Mulgore. Each successful catch can advance the skill."},
    {stop = 150, name = "Fish in a low-level lake", area = "Use Loch Modan or the Barrens, or stay at an easier pool. A lure helps when fish escape."},
    {stop = 225, name = "Fish open water", area = "Fish off the coast of Dustwallow Marsh near Nat Pagle. Move to easier water if too many fish escape."},
    {stop = 300, name = "Keep landing fish", area = "After Nat Pagle's quest, fish in Feralas or stay at a reliable lower-level pool. Higher skill takes more catches per point."},
}}

P.order = {"Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Leatherworking", "Tailoring",
           "Herbalism", "Mining", "Skinning", "Cooking", "First Aid", "Fishing"}

-- Bind-on-pickup patterns must be bought by the tailor/leatherworker.
P.vendorBooks = {
    [15725] = {cost = 12000, seller = "Leonard Porter, Western Plaguelands (Alliance); Werg Thickblade, Tirisfal (Horde)"},
    [15756] = {cost = 22000, seller = "Jase Farlane, Eastern Plaguelands"},
    [14481] = {cost = 16000, seller = "Qia, Everlook, Winterspring"},
}

P.fieldTool = {Fishing = 6256, Mining = 2901, Skinning = 7005}
P.toolSpells = {[6218]=7421, [6339]=7795, [11130]=13628, [11145]=13702, [6219]=7430,
    [16207]=20051, [10498]=12590, [9149]=11459}
P.toolBooks = {[16207]=16243, [9149]=9303}
-- Spell tool requirements, independent of the skill at which a range starts.
P.toolsForSpell = {}
local toolGroups = {
    {5956, {2668, 8768, 2672, 3501, 9928, 9964, 16644, 16653, 16662,
            3922, 3924, 3938, 3942, 3958, 3962, 12589, 12596, 12621, 19791, 19800}},
    {6219, {3977, 3942, 19791}},
    {6218, {7418, 7420, 7426, 7771}},
    {6339, {7863, 13501}},
    {11130, {13637, 13661}},
    {11145, {13746, 13815, 25127, 25128}},
}
for _, group in ipairs(toolGroups) do
    for _, spell in ipairs(group[2]) do
        local tools = P.toolsForSpell[spell] or {}
        tools[#tools + 1] = group[1]
        P.toolsForSpell[spell] = tools
    end
end
P.guidance = {
    Alchemy = "Keep oils you make. Later elixirs use them.",
    Blacksmithing = "Work beside an anvil. Keep grinding stones until their last use.",
    Enchanting = "Keep your runed rods. Reapply each enchant to an eligible piece of gear.",
    Engineering = "Keep your tools and any parts needed later. Work near an anvil.",
    Leatherworking = "Nightscape Pants are taught by Drakk Stonehand at Aerie Peak (Alliance) or Hahrana Ironhide at Camp Mojache (Horde).",
    Cooking = "Cook over a campfire. The fish on the shopping list are raw.",
    ["First Aid"] = "At 240, 260 and 290 return to your Triage doctor for the next bandage.",
}

P.rankBooks = {Cooking = 16072, Fishing = 16083, ["First Aid"] = 16084}
P.artisanDirections = {
    Leatherworking = {Alliance = "Drakk Stonehand, Aerie Peak", Horde = "Hahrana Ironhide, Camp Mojache",
        detail = "Alliance: Drakk Stonehand, Aerie Peak, The Hinterlands. Horde: Hahrana Ironhide, Camp Mojache, Feralas."},
    Engineering = {place = "Gadgetzan", detail = "Train with Buzzek Bracketswing in Gadgetzan, Tanaris."},
    Blacksmithing = {place = "Booty Bay", detail = "Train with Brikk Keencraft in Booty Bay, Stranglethorn Vale."},
    Alchemy = {place = "Emerald Sanctuary", detail = "Speak with Master Mycologist Shurome at Emerald Sanctuary, Felwood."},
    Enchanting = {place = "Uldaman", detail = "Train with Annora inside Uldaman."},
    Tailoring = {Alliance = "Theramore", Horde = "Tarren Mill",
        detail = "Alliance: Timothy Worthington, Theramore, Dustwallow Marsh. Horde: Daryl Stack, Tarren Mill, Hillsbrad Foothills."},
}
P.artisanQuests = {
    Cooking = "Complete Clamlette Surprise for Dirge Quikcleave in Gadgetzan. Bring 12 Giant Eggs, 10 Zesty Clam Meat and 20 Alterac Swiss.",
    Fishing = "Complete Nat Pagle, Angler Extreme in Dustwallow Marsh. Catch his four quest fish in Feralas, Desolace, Stranglethorn and Swamp of Sorrows.",
    ["First Aid"] = "Complete Triage at Theramore (Alliance) or Hammerfall (Horde). Use the doctor's quest bandages.",
}
