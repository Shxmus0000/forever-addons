local _, B = ...

-- Forever projectile subclasses match the quiver/pouch subclasses. Each list is
-- ordered by added ranged DPS. All sourced projectiles stack to 200.
B.ammoStack=200
local firstRaidUnlock=1796857200 -- 9 December 2026, 23:00 UTC on every realm.
local rounds={
    [2]={
        {id=274387, name="Swiftfeather Arrow", raid=true, level=60, dps=24.5, icon=249173, kind="craft", source="Engineering 300 with the Swiftfeather Arrow schematic"},
        {id=12654, name="Doomshot", level=54, dps=20, icon=132169, kind="drop", source="Shadow Hunter Vosh’gajin in Lower Blackrock Spire", pickup=true},
        {id=18042, name="Thorium Headed Arrow", level=52, dps=17.5, icon=132382, kind="quest"},
        {id=19316, name="Ice Threaded Arrow", level=51, dps=16.5, icon=135855, kind="pvp", stackPrice=6000},
        {id=10579, name="Explosive Arrow", level=37, dps=14.5, icon=132382, kind="craft"},
        {id=11285, name="Jagged Arrow", level=40, dps=13, icon=135661, kind="vendor", stackPrice=1000},
        {id=9399, name="Precision Arrow", level=35, dps=11.5, icon=132381, kind="drop", source="Baelog in Uldaman (Horde kill)"},
        {id=3464, name="Feathered Arrow", level=1, dps=9.5, icon=132382, kind="quest"},
        {id=3030, name="Razor Arrow", level=25, dps=7.5, icon=132382, kind="vendor", stackPrice=300},
        {id=2515, name="Sharp Arrow", level=10, dps=3.5, icon=132382, kind="vendor", stackPrice=50},
        {id=2512, name="Rough Arrow", level=1, dps=1.5, icon=132382, kind="vendor", stackPrice=10},
    },
    [3]={
        {id=274388, name="Swiftstrike Shot", raid=true, level=60, dps=24.5, icon=249176, kind="craft", source="Engineering 300 with the Swiftstrike Shot schematic"},
        {id=13377, name="Miniature Cannon Balls", level=56, dps=20.5, icon=132384, kind="drop", source="Cannon Master Willey in Stratholme", pickup=true},
        {id=11630, name="Rockshard Pellets", level=47, dps=18, icon=132384, kind="drop", source="Lord Roccor in Blackrock Depths"},
        {id=15997, name="Thorium Shells", level=52, dps=17.5, icon=132385, kind="craft"},
        {id=19317, name="Ice Threaded Bullet", level=51, dps=16.5, icon=135844, kind="pvp", stackPrice=6000},
        {id=10513, name="Mithril Gyro-Shot", level=44, dps=15, icon=132383, kind="craft"},
        {id=11284, name="Accurate Slugs", level=40, dps=13, icon=132383, kind="vendor", stackPrice=1000},
        {id=10512, name="Hi-Impact Mithril Slugs", level=37, dps=12.5, icon=132383, kind="craft"},
        {id=3465, name="Exploding Shot", level=1, dps=9.5, icon=132384, kind="quest"},
        {id=8069, name="Crafted Solid Shot", level=30, dps=8.5, icon=132384, kind="craft"},
        {id=3033, name="Solid Shot", level=25, dps=7.5, icon=132384, kind="vendor", stackPrice=300},
        {id=8068, name="Crafted Heavy Shot", level=15, dps=4.5, icon=132384, kind="craft"},
        {id=5568, name="Smooth Pebble", level=13, dps=4, icon=132384, kind="drop", source="Cracked Golems in Darkshore"},
        {id=2519, name="Heavy Shot", level=10, dps=3.5, icon=132384, kind="vendor", stackPrice=50},
        {id=4960, name="Flash Pellet", level=1, dps=2, icon=132384, kind="quest"},
        {id=8067, name="Crafted Light Shot", level=5, dps=2, icon=132384, kind="craft"},
        {id=2516, name="Light Shot", level=1, dps=1.5, icon=132384, kind="vendor", stackPrice=10},
    },
}

function B.ammoOptions(ctx,set,preferred)
    local weapon=set[18] and set[18].item
    local sub=B.ammoSubclass(weapon)
    if ctx.class~="HUNTER" or not sub then return {},1 end
    local options,index={},1
    for _,item in ipairs(rounds[sub]) do
        if item.level<=ctx.level and (not item.raid or (GetServerTime and GetServerTime()>=firstRaidUnlock)) then
            options[#options+1]=item
            if item.id==preferred then index=#options end
        end
    end
    return options,index
end

B.ammoQuests={79980,1370,745}
B.questStarts[79980]={{"Pocket Litter","Stonetalon Mountains",1442,40.8,52.6,nil,
    directions="After Stepping Stones, take Scramble at the campsite. Turn it in at the Mound of Dirt (39.6, 49.9)."}}
B.questStarts[745]={{"Baine Bloodhoof","Mulgore",1412,46.7,63.4,"H"}}

local function questAvailable(ctx,id)
    if ctx.foreign then return not (ctx.completedQuests and ctx.completedQuests[id]) end
    return not (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(id))
end

function B.ammoSource(item,ctx,set)
    local horde=ctx.faction=="H"
    if item.kind=="vendor" then
        return "Vendor • "..(horde and "Trak'gen in Orgrimmar" or "Thurman Mullby in Stormwind City")
    elseif item.kind=="pvp" then
        return "Alterac Mountains • "..(horde and "Jekyll Flandring (Frostwolf Clan)" or "Thanthaldis Snowgleam (Stormpike Guard)").." • Honored"
    end
    local trade="Auction House or player trade"
    if item.kind=="craft" then
        return (item.source or "Crafted by an engineer").." • "..trade
    elseif item.kind=="drop" then
        return "Drop • "..item.source..(item.pickup and " • Binds on pickup" or " • "..trade)
    elseif item.id==18042 then
        return "Exchange Thorium Shells with "..(horde and "Bounty Hunter Kolark in Orgrimmar" or "Artilleryman Sheldonore in Ironforge").." • "..trade
    end

    local quest
    if item.id==4960 then
        if horde and questAvailable(ctx,745) then quest={quest=745,label="Sharing the Land • Baine Bloodhoof (Mulgore)"} end
    elseif ctx.level>=14 then
        if questAvailable(ctx,79980) then
            quest={quest=79980,label="Scramble • Pocket Litter (Stonetalon Mountains), after Stepping Stones"}
        elseif ctx.level>=30 and questAvailable(ctx,1370) then
            local available=true
            for _,row in pairs(set) do
                if row.source and row.source.choice==1370 then available=false end
            end
            if available then quest={quest=1370,label="Stealing Supplies • Uthek the Wise (Desolace)"} end
        end
    end
    return quest and (quest.label.." • "..trade) or trade,quest
end
