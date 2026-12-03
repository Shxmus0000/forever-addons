local Q=PQ
local oldClass,oldRace,oldLevel,oldEnum=UnitClass,UnitRace,UnitLevel,LibQuestieDB.Enum
UnitClass=function(unit) return unit=="party1" and "Warrior" or "Mage",unit=="party1" and "WARRIOR" or "MAGE",unit=="party1" and 1 or 8 end
UnitRace=function() return "Custom race","CUSTOM",99 end
LibQuestieDB.Enum={raceMaskById={[99]=2^40}}

pqtest("class and custom high-bit race restrictions override a positive availability result",function()
    resetPQ(); ELIGIBLE[3]=true
    DATA[3].requiredClasses=1; eq(Q.CanTake(3),false)
    DATA[3].requiredClasses=128; eq(Q.CanTake(3),true)
    DATA[3].requiredRaces=1; eq(Q.CanTake(3),false)
    DATA[3].requiredRaces=2^40+1; eq(Q.CanTake(3),true)
    LibQuestieDB.Enum.raceMaskById[99]=nil; eq(Q.CanTake(3),false)
    LibQuestieDB.Enum.raceMaskById[99]=2^40
    DATA[3].requiredClasses=nil; DATA[3].requiredRaces=nil
end)

pqtest("current level bounds and unknown quest data suppress false pickups",function()
    resetPQ(); ELIGIBLE[3]=true; ELIGIBLE[99999]=true
    DATA[3].requiredLevel=21; eq(Q.CanTake(3),false)
    DATA[3].requiredLevel=1; DATA[3].requiredMaxLevel=19; eq(Q.CanTake(3),false)
    DATA[3].requiredMaxLevel=nil; eq(Q.CanTake(3),true); eq(Q.CanTake(99999),false)
end)

pqtest("current eligibility removes stale local pickups and share recipients",function()
    resetPQ(); ELIGIBLE[3]=false
    local members={[Q.me]=member({}, {[3]=true}),["Bob-Realm"]=member({[3]=quest(3)})}
    local route,shares=Q.BuildPlan(members,100,{x=.1,y=.1},true)
    for _,task in ipairs(route) do assert(task.kind~="pickup") end
    eq(#shares,0)
end)

pqtest("party class checks filter old clients while retaining eligible friend pickups",function()
    resetPQ(); DATA[3].requiredClasses=128
    local bob=member({}, {[3]=true})
    local route=Q.BuildPlan({["Bob-Realm"]=bob},100,{x=.1,y=.1},true)
    eq(#route,0)
    DATA[3].requiredClasses=1
    route=Q.BuildPlan({["Bob-Realm"]=bob},100,{x=.1,y=.1},true)
    eq(#route,1); eq(route[1].members[1],"Bob-Realm")
    DATA[3].requiredClasses=nil
end)

pqtest("friend class-only active objectives are still included for helping",function()
    resetPQ(); DATA[1].requiredClasses=1
    local route=Q.BuildPlan({["Bob-Realm"]=member({[1]=quest(1)})},100,{x=.1,y=.1},true)
    eq(#route,1); eq(route[1].kind,"objective")
    DATA[1].requiredClasses=nil
end)

pqtest("clicking an obsolete pickup never creates a waypoint",function()
    resetPQ(); Q.waypoint=nil; ELIGIBLE[3]=false
    local task={kind="pickup",id=3,key="pickup:3",title="Old pickup",point={map=100,x=.1,y=.1},members={Q.me}}
    eq(Q.Navigate(task),false); eq(Q.waypoint,nil); eq(Q.scanDirty,true)
end)

pqtest("Questie prerequisite failures and exceptions remain unavailable",function()
    resetPQ(); local original=QDB.IsDoableVerbose
    for _,state in ipairs({7,9,15,20}) do
        QDB.IsDoableVerbose=function() return "Requirement unmet",false,state end
        eq(Q.CanTake(3),false)
    end
    QDB.IsDoableVerbose=function() error("Data not ready") end; eq(Q.CanTake(3),false)
    QDB.IsDoableVerbose=original
end)

UnitClass,UnitRace,UnitLevel,LibQuestieDB.Enum=oldClass,oldRace,oldLevel,oldEnum
