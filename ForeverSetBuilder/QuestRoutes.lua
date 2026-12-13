local _, B = ...

-- Map pins are on travel maps. Indoor landmarks are directions from the portal.
-- Coordinates are in Forever map percentages, as in GuideData.lua.
local entrances = {
    ["Scarlet Monastery Graveyard"] = {"Tirisfal Glades",1420,84.8,30.4},
    ["Scarlet Monastery Cathedral"] = {"Tirisfal Glades",1420,82.6,33.8,"Enter the monastery courtyard and take the Cathedral door."},
    ["Razorfen Kraul"] = {"The Barrens",1413,42.9,90.2},
    ["Razorfen Downs"] = {"The Barrens",1413,49.0,93.9},
    ["Blackfathom Deeps"] = {"Ashenvale",1440,14.5,14.2,"Dive beneath the ruins on the Zoram Strand and follow the tunnel to the portal."},
    ["Uldaman"] = {"Badlands",1418,44.6,12.1,"Take the main entrance through the northern excavation."},
    ["Gnomeregan"] = {"Dun Morogh",1426,24.3,39.8,"Take the elevator down to the main entrance."},
    ["Sunken Temple"] = {"Swamp of Sorrows",1435,69.9,53.5,"Swim into the temple in the Pool of Tears and descend to the portal."},
    ["Shaper's Terrace"] = {"Un'Goro Crater",1449,48.1,5.5,"Climb the path above Marshal's Refuge to the titan doorway."},
    ["Blackrock Depths"] = {"Searing Gorge",1427,34.8,85.3,"Inside Blackrock Mountain, descend the chain and follow the lower passage to the Depths."},
    ["Lower Blackrock Spire"] = {"Searing Gorge",1427,34.8,85.3,"Inside Blackrock Mountain, climb to the upper ledge and enter the Spire."},
    ["Stratholme service entrance"] = {"Eastern Plaguelands",1423,41.5,17.7},
    ["Ragefire Chasm"] = {"Orgrimmar",1454,52.6,49.0},
    ["Dire Maul East"] = {"Feralas",1444,64.8,30.2},
    ["Dire Maul West"] = {"Feralas",1444,60.3,30.2},
    ["Dire Maul North"] = {"Feralas",1444,62.5,24.9},
    ["Ruins of Lordaeron"] = {"Undercity",1458,72.4,11.4,"Approach from Tirisfal Glades. The portal is in the surface ruins above Undercity."},
    ["Alcaz Prison"] = {"Dustwallow Marsh",1445,75.3,14.1,"From the island dock, go uphill to the tower and down to its cellar."},
    ["Excavation Site: Wetlands"] = {"Wetlands",1437,47.8,56.2},
    ["Hall of Thanes"] = {"Ironforge",1455,27.6,47.8,"Turn left inside the High Seat at 43.5, 52.0. Descend through Old Ironforge and cross the bridge."},
    ["City of Dalaran"] = {"Alterac Mountains",1416,8.5,59.2,"Enter the city through the sewers."},
}

local function dungeon(quest, entrance, faction, inside)
    local e = entrances[entrance]
    B.questStarts[quest] = {{entrance,e[1],e[2],e[3],e[4],faction,
        kind="Entrance",approach=e[5],directions=inside}}
end

dungeon(1051,"Scarlet Monastery Graveyard","H","Find Vorrel Sengutz on the torture table in Interrogator Vishas's room, before the graveyard.")
dungeon(1142,"Razorfen Kraul","A","Look for Heralath Fallowbrook beside Willix at the tent below Charlga Razorflank.")
dungeon(1144,"Razorfen Kraul",nil,"Find Willix the Importer at the tent below Charlga Razorflank. Talk to him to begin the escort.")
local thaelrid = "At Ghamoo-ra's pool, swim into the side cave to find the wounded Argent Guard Thaelrid."
dungeon(1200,"Blackfathom Deeps","A",thaelrid)
dungeon(6561,"Blackfathom Deeps","H",thaelrid)
dungeon(2240,"Uldaman","A","Speak to Baelog in the Lost Dwarves' camp on the first floor, near the Map Chamber.")
dungeon(2904,"Gnomeregan",nil,"Go downstairs from the Clean Room into the Dormitory. Look for Kernobee in the first room on the right.")
dungeon(2945,"Gnomeregan",nil,"Loot and use a Grime-Encrusted Ring. Take it to the Sparklematic 5200 in the Clean Room.")
dungeon(2947,"Gnomeregan","A","After cleaning the ring, accept the follow-up at the Sparklematic 5200 in the Clean Room. Take it to Talvash del Kissel in Ironforge.")
dungeon(2949,"Gnomeregan","H","After cleaning the ring, accept the follow-up at the Sparklematic 5200 in the Clean Room. Take it to Nogg in Orgrimmar.")
dungeon(3373,"Sunken Temple",nil,"Defeat the Shade of Eranikus and use the Essence of Eranikus from your bags. Find the Essence Font in the lair.")
dungeon(3525,"Razorfen Downs",nil,"Find the captive Belnistrasz in the northeastern cells. Speak to him after Scourge of the Downs.")
dungeon(4201,"Blackrock Depths",nil,"Go upstairs to the Grim Guzzler and speak to Mistress Nagmara in the bar.")
local windsor = "Find Marshal Windsor in his locked cell in the Detention Block near the entrance."
dungeon(4242,"Blackrock Depths","A",windsor)
dungeon(4322,"Blackrock Depths","A",windsor)
dungeon(4743,"Lower Blackrock Spire",nil,"Climb the ramp to the ledge near the start of the lower wing. Approach the Scarshield Infiltrator there to reveal Vaelan.")
dungeon(4867,"Lower Blackrock Spire",nil,"Look for Warosh near the first bridge in the lower wing, close to the Roughshod Pikes.")
dungeon(4982,"Lower Blackrock Spire","H","Descend the ramp from Shadow Hunter Vosh'gajin's room. Look for Bijou among the troll alcoves.")
dungeon(5125,"Stratholme service entrance",nil,"Give the Medallion of Faith to Aurius in the chapel. After defeating Baron Rivendare, speak to the fallen Aurius in the Baron's room.")
dungeon(5724,"Ragefire Chasm","H","Take the side path into the trogg caves. Search Maur Grimtotem's body for the satchel.")
dungeon(6922,"Blackfathom Deeps","H","Dive beneath the walkway in the Moonshrine Ruins. Use the Fathom Stone to summon Baron Aquanis, then loot and use his Strange Water Globe.")
dungeon(7461,"Dire Maul West",nil,"Take the stairs to the upper level of the Court of the Highborne. Speak to the Shen'dralar Ancient on the bridge.")
local books = {
    [7498]="Garona: A Study on Stealth and Treachery",
    [7499]="Codex of Defense",
    [7500]="The Arcanist's Cookbook",
    [7501]="The Light and How to Swing It",
    [7502]="Harnessing Shadows",
    [7503]="The Greatest Race of Hunters",
    [7504]="Holy Bologna: What the Light Won't Tell You",
    [7505]="Frost Shock and You",
    [7506]="The Emerald Dream",
}
for quest, book in pairs(books) do
    dungeon(quest,"Dire Maul East",nil,"East is one farming entrance. Search Dusty Tomes and loot Dire Maul bosses. Use "..book.." from your bags.")
end
dungeon(7703,"Dire Maul North",nil,"Complete a tribute run with Captain Kromcrush alive. After becoming king, return to the captain near the throne room.")
dungeon(8949,"Dire Maul West",nil,"Reach the Athenaeum, the library beyond Immol'thar's prison. Speak to Falrin Treeshaper among the bookshelves.")
dungeon(79970,"Scarlet Monastery Cathedral","A","Go through Whitemane's door at the rear of the cathedral. Speak to Aeonas after completing By The Light's Grace.")
dungeon(92415,"Ruins of Lordaeron","A","In Rath'mael's graveyard, examine the Crumpled Paper beside Edward Heartweaver's body for the Blood-Stained Letter.")
dungeon(95195,"Ruins of Lordaeron","A","Loot skeletons and other undead as you clear the ruins. Use the quest-starting Bloodied Insignia from your bags.")
dungeon(95250,"Ruins of Lordaeron","A","Turn left just past the portal and speak to Captain Truman.")
dungeon(95483,"Alcaz Prison","H","Find Commander Folkar behind Katerina the Cleaner. Return to him with Bad News for Folkar to pick up this follow-up.")
dungeon(95790,"Shaper's Terrace","A","Look for the Partially Digested Journal by the entry pond. Take the research to Curator Thorius in Ironforge.")
dungeon(95795,"Excavation Site: Wetlands","A","Look inside the tent at the Lost Dig Site. Interact with Daewyn Songblade's body after Songblade Search.")
dungeon(96395,"Hall of Thanes",nil,"Clear the first room, then speak to the Ghostly Attendant just beyond it.")
dungeon(96987,"City of Dalaran","H","Look for Rexxie Copperclutch just inside the sewer entrance.")
dungeon(97288,"Ruins of Lordaeron","H","Defeat The Baron inside the ruins. Loot the Abominable Head and use it from your bags.")

B.questStarts[84124] = {{"Altar of Reverence","Burning Steppes",1428,39.5,27.8,nil,kind="Turn-in",
    directions="Warriors receive this quest after defeating the champion. Return to the altar for the reward."}}
B.questStarts[87451] = {{"Dispatch Commander Ruag","Swamp of Sorrows",1435,47.8,54.9,"H",kind="Turn-in",
    directions="Bring the Carved Stone Trinket to Dispatch Commander Ruag in Stonard."}}
B.questStarts[93609] = {{"Mithera","Shen'dralas",2652,53,76,nil,kind="Turn-in",
    directions="Use the Forlorn Necklace from Not on Squealing Terms. Return to Mithera at the temple."}}
B.questStarts[7704] = {{"Slag Pit cave","Searing Gorge",1427,49.6,45.7,nil,kind="Cave entrance",
    directions="Classic pickup route: cross the bridge and keep right to the sleeping quarters. During Kill 'Em With Sleep Deprivation, defeat Chambermaid Pillaclencher and loot her ornate pillow."}}
B.questStarts[8221] = {{"Fishbot 5000","Booty Bay, Stranglethorn Vale",1434,27.3,76.9,nil,kind="Turn-in",
    event="Stranglethorn Fishing Extravaganza • Sundays 14:00–16:00 realm time",
    directions="Catch Keefer's Angelfish from a School of Tastyfish on the Savage Coast or the Wild Shore."}}
-- School of Tastyfish (object 180248), map 1434. The first site is closest to Fishbot.
B.questStarts[8221][1].pools = {
    {26.16,82.46}, {19.29,13.81}, {21.10,16.30}, {21.77,18.55}, {23.09,18.74}, {24.81,19.69},
    {26.55,20.23}, {28.01,21.65}, {28.79,22.15}, {29.30,26.70}, {30.10,27.38}, {30.01,27.54},
    {30.03,28.16}, {29.60,28.54}, {34.64,32.20}, {33.57,32.97}, {35.00,35.39}, {32.39,35.56},
    {35.14,36.26}, {31.97,36.40}, {31.67,36.54}, {28.93,37.71}, {27.26,38.81}, {27.23,39.97},
    {27.17,42.26}, {27.00,44.32}, {27.28,45.82}, {26.00,48.76}, {25.70,49.25}, {24.49,49.89},
    {24.92,50.17}, {22.59,52.78}, {22.18,55.89}, {24.92,56.26}, {22.88,56.41}, {25.09,58.10},
    {26.16,58.28}, {24.75,58.29}, {24.41,59.06}, {41.03,60.63}, {23.75,62.53}, {24.88,66.17},
    {25.56,67.08}, {36.41,69.96}, {36.12,71.46}, {35.51,72.59}, {34.48,73.33}, {33.96,74.66},
    {33.87,77.87}, {31.68,82.03}, {30.43,83.60}, {25.90,84.15}, {27.74,84.21}, {26.92,84.89},
}
B.questStarts[93971] = {{"Cavalry Scout Alturin","Riverglades",2548,55.2,63.7,"H",kind="Patrol",
    directions="Search the road south from the central crossroads toward Farholde Keep. Loot the scouting report from Alturin and use it from your bags."}}
