local Q=PQ
local oldAPI,oldLevel,oldConnected=C_LFGList,UnitLevel,UnitIsConnected
local info={
    [1]={fullName='Zulu early dungeon',categoryID=2,minLevel=1,minLevelSuggestion=10,maxLevelSuggestion=15},
    [2]={fullName='Alpha late dungeon',categoryID=2,minLevel=2,minLevelSuggestion=40,maxLevelSuggestion=45},
    [3]={fullName='Zulu early raid',categoryID=3,minLevelSuggestion=50,maxLevelSuggestion=55},
    [4]={fullName='Alpha late raid',categoryID=3,minLevelSuggestion=60,maxLevelSuggestion=60},
    [5]={fullName='Zulu early dungeon',categoryID=2,minLevelSuggestion=60,maxLevelSuggestion=60,isHeroicActivity=true},
}
C_LFGList={GetAvailableActivities=function(category) return category==2 and {1,2,5} or {3,4} end,
    GetActivityInfoTable=function(id) return info[id] end}
Q.RefreshInstanceLevels(true)
pqtest('instance levels use suggestions rather than entry requirements or heroic variants',function()
    local low,high=Q.InstanceLevelRange({id=80001,name='Zulu early dungeon'})
    eq(low,10); eq(high,15)
    eq(Q.InstanceLevelLabel({id=80004,name='Alpha late raid'}),'Lv. 60')
    eq(Q.InstanceLevelLabel({id=2437,name='Ragefire Chasm'}),'Lv. 13-18')
end)
pqtest('both catalogs sort by suggested level with unknown instances last',function()
    resetPQ(); Q.providerReady=true; Q.dungeonIndexReady=true
    Q.dungeons={}
    for id,i in ipairs({1,2,3,4}) do
        Q.dungeons[80000+id]={id=80000+id,name=info[i].fullName,kind=id<3 and 'dungeons' or 'raids',quests={}}
    end
    Q.dungeons[80009]={id=80009,name='A missing range',kind='dungeons',quests={}}
    Q.OpenDungeons(); Q.frame.showUnavailable=true; Q.RefreshUI()
    eq(Q.frame.rows[1].title:GetText(),'Zulu early dungeon')
    eq(Q.frame.rows[1].state:GetText(),'|cff888888Lv. 10-15|r')
    eq(Q.frame.rows[2].title:GetText(),'Alpha late dungeon')
    eq(Q.frame.rows[3].state:GetText(),'Unknown')
    Q.OpenDungeons('raids')
    eq(Q.frame.rows[1].title:GetText(),'Zulu early raid')
    eq(Q.frame.rows[2].state:GetText(),'|cffff5555Lv. 60|r')
end)
pqtest('party level comparison includes members without addon sync and unknown levels',function()
    resetPQ(); Q.peers={}
    UnitLevel=function(unit) return unit=='player' and 9 or 18 end
    local dungeon={id=80001,name='Zulu early dungeon'}
    local summary,tip,color=Q.InstancePartyLevels(dungeon)
    eq(summary,'1 below / 1 above range'); assert(tip:find('Bob%-Realm: 18'))
    eq(color,'|cffff5555')
    UnitLevel=function(unit) return unit=='player' and 10 or 15 end
    eq(Q.InstancePartyLevels(dungeon),'Party within range')
    eq(select(3,Q.InstancePartyLevels(dungeon)),'|cff55dd77')
    UnitLevel=function() return 16 end
    eq(select(3,Q.InstancePartyLevels(dungeon)),'|cff888888')
    UnitLevel=function(unit) return unit=='player' and 12 or 16 end
    eq(select(3,Q.InstancePartyLevels(dungeon)),'|cffffd46d')
    UnitIsConnected=function() return false end
    eq(Q.InstancePartyLevels(dungeon),'Party levels unknown | 2 unknown')
    eq(select(3,Q.InstancePartyLevels(dungeon)),nil)
    UnitLevel,UnitIsConnected=oldLevel,oldConnected
end)
pqtest('empty level APIs retain prior data and invalid suggestions stay unknown',function()
    C_LFGList.GetAvailableActivities=function() return {} end; Q.RefreshInstanceLevels(true)
    eq(Q.InstanceLevelLabel({id=80001,name='Zulu early dungeon'}),'Lv. 10-15')
    C_LFGList.GetAvailableActivities=function() return {6} end
    info[6]={fullName='Invalid range',categoryID=2,minLevelSuggestion=40,maxLevelSuggestion=20}
    Q.RefreshInstanceLevels(true)
    eq(Q.InstanceLevelLabel({id=80006,name='Invalid range'}),'Unknown')
end)
pqtest('grouped wing ranges combine and localized names can use live data',function()
    info[7]={fullName='Wing one',categoryID=2,groupFinderActivityGroupID=10,minLevelSuggestion=30,maxLevelSuggestion=38}
    info[8]={fullName='Wing two',categoryID=2,groupFinderActivityGroupID=10,minLevelSuggestion=38,maxLevelSuggestion=46}
    C_LFGList.GetAvailableActivities=function(category,group) return category==2 and group==10 and {7,8} or {} end
    C_LFGList.GetAvailableActivityGroups=function() return {10} end
    C_LFGList.GetActivityGroupInfo=function() return 'Localized monastery' end
    Q.RefreshInstanceLevels(true)
    eq(Q.InstanceLevelLabel({id=80007,name='Localized monastery'}),'Lv. 30-46')
end)
C_LFGList,UnitLevel,UnitIsConnected=oldAPI,oldLevel,oldConnected
Q.dungeons=nil; Q.dungeonIndexReady=nil; Q.selectedDungeon=nil
