local Q=B
local tests=0
local function test(name,fn) fn(); tests=tests+1; print("PASS talents: "..name) end
function TalentFixture()
    Q.db = {}
    UnitLevel = function() return 20 end
    C_SpecializationInfo=nil
    UnitClass=function() return "Mage","MAGE" end
    local c=Q.TalentData.classes.MAGE
    local p=Q.TalentPlan("MAGE",c.builds[3].id)
    TALENT_NODES={}; TALENT_STAGED=false
    for i,t in ipairs(c.talents) do
        TALENT_NODES[i]={ID=i,isVisible=true,ranksPurchased=0,activeRank=0,maxRanks=t[4],canPurchaseRank=true,
            activeEntry={entryID=i},entryIDs={i}}
    end
    C_ClassTalents={GetActiveConfigID=function() return 101 end}
    C_Traits={GetConfigInfo=function() return {treeIDs={201}} end,
        GetTreeNodes=function() local ids={}; for i in ipairs(TALENT_NODES) do ids[#ids+1]=i end; return ids end,
        GetNodeInfo=function(_,id) return TALENT_NODES[id] end,
        GetEntryInfo=function(_,id) return {definitionID=id} end,
        GetDefinitionInfo=function(id) return {overrideName=c.talents[id][2]} end,
        ConfigHasStagedChanges=function() return TALENT_STAGED end}
    assert(Q.FollowTalentBuild("MAGE",p.build.id))
    return p
end
local function spend(p,code,rank)
    for i,t in ipairs(p.data.talents) do if t[1]==code then TALENT_NODES[i].ranksPurchased=rank; return end end
    error("Unknown talent")
end

test("all 44 routes and 2640 level states meet independent target ranks and prerequisite gates",function()
    local builds,states=0,0
    for class,c in pairs(Q.TalentData.classes) do
        local ids={}
        for _,b in ipairs(c.builds) do
            assert(not ids[b.id]); ids[b.id]=true
            local p=assert(Q.TalentPlan(class,b.id)); assert(#p.sequence==51)
            local ranks,totals={}, {0,0,0}
            for _,t in ipairs(p.sequence) do
                assert(totals[t[3]+1]>=t[5]); assert(not t[6] or (ranks[t[6]] or 0)>=t[7])
                ranks[t[1]]=(ranks[t[1]] or 0)+1; assert(ranks[t[1]]<=t[4]); totals[t[3]+1]=totals[t[3]+1]+1
            end
            for i,t in ipairs(c.talents) do assert((ranks[t[1]] or 0)==tonumber(b.target:sub(i,i))) end
            for level=1,60 do
                local _,counts=Q.TalentAllocation(p,level)
                assert(counts[1]+counts[2]+counts[3]==math.max(0,level-9)); states=states+1
            end
            builds=builds+1
        end
    end
    assert(builds==44 and states==2640)
end)
test("empty allocation recommends first point even with banked points",function()
    local p=TalentFixture(); local a=Q.TalentAdvice(); assert(a.state=="next" and a.next==p.sequence[1] and a.spent==0)
end)
test("out of order but compatible ranks never require respec",function()
    local p=TalentFixture(); spend(p,"k",5)
    local a=Q.TalentAdvice(); assert(a.state=="next" and a.next[1]=="2")
end)
test("extra rank in a selected talent requires respec",function()
    local p=TalentFixture(); spend(p,"d",2)
    local a=Q.TalentAdvice(); assert(a.state=="respec" and a.message:find("Arcane Meditation"))
end)
test("committed talent outside the final build requires respec",function()
    local p=TalentFixture(); spend(p,"0",1)
    local a=Q.TalentAdvice(); assert(a.state=="respec" and a.message:find("Wand Specialization") and not a.next)
end)
test("wrong staged points ask to undo instead of respec",function()
    local p=TalentFixture(); spend(p,"0",1); TALENT_STAGED=true
    assert(Q.TalentAdvice().state=="undo")
end)
test("valid staged points advance advice and are labelled pending",function()
    local p=TalentFixture(); spend(p,"2",2); TALENT_STAGED=true
    local a=Q.TalentAdvice(); assert(a.state=="next" and a.message:find("rank 3/5") and a.message:find("pending"))
end)
test("bonus active ranks are not spent points",function()
    TalentFixture(); TALENT_NODES[1].activeRank=2
    assert(Q.TalentAdvice().state=="next" and Q.TalentAdvice().spent==0)
end)
test("unmapped spent talent suspends advice instead of warning respec",function()
    TalentFixture(); TALENT_NODES[1].ranksPurchased=1
    local original=C_Traits.GetDefinitionInfo
    C_Traits.GetDefinitionInfo=function(id) if id==1 then return {overrideName="Different language"} end; return original(id) end
    assert(Q.TalentAdvice().state=="unknown")
end)
test("missing target node or changed max ranks suspends advice",function()
    TalentFixture(); TALENT_NODES[2].isVisible=false; assert(Q.TalentAdvice().state=="unknown")
    TalentFixture(); TALENT_NODES[2].maxRanks=3; assert(Q.TalentAdvice().state=="unknown")
end)
test("fully allocated target is complete",function()
    local p=TalentFixture(); for code,rank in pairs(p.target) do spend(p,code,rank) end
    assert(Q.TalentAdvice().state=="complete")
end)
test("recommendation stays legal across every partial route",function()
    local p=TalentFixture()
    for i=0,50 do
        local a=Q.TalentAdvice(); assert(a.state=="next" and a.next==p.sequence[i+1])
        local next=a.next; spend(p,next[1],(a.live.ranks[next[1]] or 0)+1)
    end
end)
test("unavailable APIs and other-class selection fail safely",function()
    TalentFixture(); C_ClassTalents=nil; assert(Q.TalentAdvice().state=="unknown")
    local c=Q.TalentData.classes.WARRIOR; assert(not Q.FollowTalentBuild("WARRIOR",c.builds[1].id))
end)
test("native talent window shows advice and highlights next talent",function()
    TalentFixture()
    PlayerSpellsFrame=CreateFrame("Frame",nil,UIParent)
    local native=CreateFrame("Frame",nil,PlayerSpellsFrame); PlayerSpellsFrame.TalentsFrame=native
    native.IsInspecting=function(self) return self.inspect end
    native.IsActiveTabSelected=function(self) return not self.otherTab end
    native.GetConfigID=function(self) return self.config or 101 end
    native.buttons={}
    for i in ipairs(TALENT_NODES) do native.buttons[i]=CreateFrame("Button",nil,native) end
    native.GetTalentButtonByNodeID=function(self,id) return self.buttons[id] end
    Q.talentOverlay=nil; Q.HookTalentWindow(); Q.RefreshTalentOverlay()
    assert(Q.talentOverlay:IsVisible() and Q.talentHighlight:IsVisible())
    assert(Q.talentHighlight:GetParent()==native.buttons[2])
    native.inspect=true; Q.RefreshTalentOverlay(); assert(not Q.talentOverlay:IsShown() and not Q.talentHighlight:IsShown())
    native.inspect=nil; native.otherTab=true; Q.RefreshTalentOverlay(); assert(not Q.talentOverlay:IsShown())
    native.otherTab=nil; native.config=102; Q.RefreshTalentOverlay(); assert(not Q.talentOverlay:IsShown())
    native.config=nil; Q.RefreshTalentOverlay(); assert(Q.talentOverlay:IsShown())
    native:Hide(); assert(not Q.talentOverlay:IsShown() and not Q.talentHighlight:IsShown())
    native:Show(); assert(Q.talentOverlay:IsShown())
    spend(Q.FollowedTalentPlan(),"0",1); Q.RefreshTalentOverlay()
    assert(Q.talentOverlay.text:GetText():find("Respec needed"))
    Q.StopFollowingTalentBuild(); Q.RefreshTalentOverlay(); assert(not Q.talentOverlay:IsShown())
end)
test("live guide supports paging, switching views and clamping the preview level",function()
    local p=TalentFixture(); Q.OpenTalents(); local f=Q.guideFrame
    f.talentClass="MAGE"; f.talentBuild=p.build.id; Q.RefreshGuide()
    assert(f.talentControls:IsVisible() and f.rows[2].name:GetText()=="Live guidance")
    Click(FindButton(f.talentControls,"View: allocation")); assert(f.talentOrder and f.page:GetText()=="Page 1 of 8")
    Click(f.nextPage); assert(f.offset==7 and f.previous:IsEnabled())
    Click(f.previous); assert(f.offset==0)
    f.talentControls.level:SetText("99"); Click(FindButton(f.talentControls,"Set")); assert(f.talentLevel==60)
    f.talentControls.level:SetText("0"); Click(FindButton(f.talentControls,"Set")); assert(f.talentLevel==1)
end)
test("future talents are red, next is blue, and completed ranks retain final-rank tooltips",function()
    local p=TalentFixture()
    local native=PlayerSpellsFrame.TalentsFrame
    getmetatable(UIParent).__index.SetBackdropBorderColor=function(self,...) self.borderColor={...} end
    GameTooltip={owner=nil,lines={},IsOwned=function(self,b) return self.owner==b end,
        AddDoubleLine=function(self,label,value) self.lines[#self.lines+1]=value; self.build=label end,Show=function() end}
    for i,b in ipairs(native.buttons) do
        b.GetNodeID=function() return i end
        b.SetTooltipInternal=function(self) GameTooltip.owner=self; GameTooltip.lines={"Native description"} end
    end
    Q.RefreshTalentOverlay()
    local nextButton=native.buttons[2]
    assert(Q.talentBorders[nextButton].borderColor[3]==1)
    local later, laterTalent
    for i,t in ipairs(p.data.talents) do
        local b=native.buttons[i]
        if p.target[t[1]]>0 and b~=nextButton then
            assert(Q.talentBorders[b]:IsShown() and Q.talentBorders[b].borderColor[1]==1)
            later,laterTalent=b,t
        end
    end
    later:SetTooltipInternal()
    assert(GameTooltip.lines[1]=="Native description" and GameTooltip.build and GameTooltip.lines[2]=="Final rank  "..p.target[laterTalent[1]].."/"..laterTalent[4])
    Q.RefreshTalentOverlay(); Q.RefreshTalentOverlay(); assert(#GameTooltip.lines==2)
    spend(p,laterTalent[1],p.target[laterTalent[1]]); Q.RefreshTalentOverlay()
    assert(not Q.talentBorders[later]:IsShown() and #GameTooltip.lines==2)
    native.inspect=true; Q.RefreshTalentOverlay(); assert(#GameTooltip.lines==1)
    native.inspect=nil; Q.RefreshTalentOverlay(); assert(#GameTooltip.lines==2)
    Q.StopFollowingTalentBuild(); Q.RefreshTalentOverlay(); assert(#GameTooltip.lines==1)
    for _,b in pairs(Q.talentBorders) do assert(not b:IsShown()) end
    GameTooltip=nil
end)

test("build browser tooltips report final rank independent of preview level",function()
    local p=TalentFixture(); Q.OpenTalents(); local f=Q.guideFrame
    f.talentClass="MAGE"; f.talentBuild=p.build.id; f.talentLevel=10
    for _,order in ipairs({false,true}) do
        f.talentOrder=order
        local rows=Q.TalentRows(f)
        assert(rows[3].tip:find("Final build: ",1,true))
    end
end)
local function dualFixture()
    local first=TalentFixture()
    local second=assert(Q.TalentPlan("MAGE",Q.TalentData.classes.MAGE.builds[1].id))
    assert(first.build.id~=second.build.id)
    ACTIVE_SPEC=1
    C_SpecializationInfo={GetActiveSpecGroup=function() return ACTIVE_SPEC end,
        GetCombatConfigIDForSpecGroup=function(spec) return spec==1 and 101 or 202 end}
    local nodes={[101]={},[202]={}}
    for i,node in ipairs(TALENT_NODES) do
        for config,values in pairs(nodes) do
            local copy={}; for k,v in pairs(node) do copy[k]=v end
            copy.ranksPurchased=config==202 and second.target[first.data.talents[i][1]] or 0
            values[i]=copy
        end
    end
    C_Traits.GetNodeInfo=function(config,id) return nodes[config][id] end
    assert(Q.FollowTalentBuild("MAGE",second.build.id,2))
    return first,second,nodes
end

test("dual specs use independent guides and their own talent allocations",function()
    local first,second=dualFixture()
    assert(Q.TalentAdvice().state=="next" and Q.FollowedTalentPlan()==first)
    ACTIVE_SPEC=2
    local advice=Q.TalentAdvice()
    assert(advice.plan==second and advice.state=="complete" and advice.live.configID==202)
    -- Generic active-config API still reports 101; the spec-group API wins.
    assert(C_ClassTalents.GetActiveConfigID()==101)
    ACTIVE_SPEC=1
    assert(Q.FollowedTalentPlan()==first and Q.TalentAdvice().state=="next")
end)

test("legacy guide migrates once to the active spec without overwriting another guide",function()
    local first,second=dualFixture()
    Q.db.talentBuilds=nil; Q.db.talentBuild={class="MAGE",id=first.build.id}; ACTIVE_SPEC=2
    assert(Q.FollowedTalentPlan()==first and Q.db.talentBuild==nil)
    ACTIVE_SPEC=1; assert(Q.FollowedTalentPlan()==nil)
    assert(Q.FollowTalentBuild("MAGE",second.build.id))
    Q.db.talentBuild={class="MAGE",id=first.build.id}
    assert(Q.FollowedTalentPlan()==second and Q.db.talentBuild==nil)
    assert(Q.FollowedTalentPlan(2)==first)
end)

test("clearing one spec preserves the other and empty slots never borrow a guide",function()
    local first,second=dualFixture()
    assert(Q.StopFollowingTalentBuild(2))
    assert(Q.FollowedTalentPlan(1)==first and Q.FollowedTalentPlan(2)==nil)
    ACTIVE_SPEC=2; assert(Q.TalentAdvice().state=="none")
    assert(Q.FollowTalentBuild("MAGE",second.build.id))
    assert(not Q.FollowTalentBuild("MAGE",first.build.id,3))
    assert(Q.FollowedTalentPlan()==second)
end)

test("unknown spec and unavailable target configuration suspend advice safely",function()
    local first=dualFixture()
    Q.db.talentBuild={class="MAGE",id=first.build.id}; ACTIVE_SPEC=nil
    assert(Q.FollowedTalentPlan()==nil and Q.db.talentBuild~=nil)
    assert(Q.TalentAdvice().state=="none" and not Q.FollowTalentBuild("MAGE",first.build.id))
    ACTIVE_SPEC=2
    C_SpecializationInfo.GetCombatConfigIDForSpecGroup=function() return nil end
    assert(Q.TalentAdvice().state=="unknown")
    -- Never compare spec 2's guide to the generic stale spec 1 configuration.
    assert(Q.TalentAdvice().state~="respec")
end)

test("spec selector edits and clears an inactive guide without altering live guidance",function()
    local first,second=dualFixture(); Q.OpenTalents(); local f=Q.guideFrame
    Q.SelectTalentGuideSpec(f,1); Q.RefreshGuide()
    Click(f.talentControls.spec); assert(f.talentSpec==2 and f.talentBuild==second.build.id)
    f.talentBuild=first.build.id; Click(f.talentControls.follow)
    assert(Q.FollowedTalentPlan(2)==first and Q.TalentAdvice().plan==first)
    Click(f.talentControls.stop)
    assert(Q.FollowedTalentPlan(2)==nil and Q.FollowedTalentPlan(1)==first)
    assert(f.next:GetText():find("other spec",1,true))
end)

test("spec change event switches browser and native highlights to the active guide",function()
    local first,second,nodes=dualFixture()
    Q.OpenTalents(); Q.SelectTalentGuideSpec(Q.guideFrame,1); Q.RefreshGuide()
    local native=PlayerSpellsFrame.TalentsFrame
    native.GetConfigID=function() return ACTIVE_SPEC==1 and 101 or 202 end
    -- Reuse pooled buttons, but no open tooltip in this test.
    GameTooltip=nil
    native:Show(); Q.RefreshTalentOverlay(); assert(Q.talentOverlay:IsShown())
    local frame = ForeverSetBuilderTalentEvents
    assert(events.ACTIVE_TALENT_GROUP_CHANGED)
    ACTIVE_SPEC=2
    frame.scripts.OnEvent(frame,"ACTIVE_TALENT_GROUP_CHANGED",2,1)
    assert(Q.guideFrame.talentSpec==2 and Q.guideFrame.talentBuild==second.build.id)
    assert(Q.talentOverlay.title:GetText():find("Spec 2",1,true))
    assert(Q.talentOverlay.text:GetText():find("Build complete",1,true))
    for _,border in pairs(Q.talentBorders) do assert(not border:IsShown()) end
    -- Unspend one point on spec 2; its next point and hover metadata now update.
    local code=second.sequence[1][1]
    for i,t in ipairs(second.data.talents) do if t[1]==code then nodes[202][i].ranksPurchased=nodes[202][i].ranksPurchased-1 end end
    Q.RefreshTalentOverlay()
    assert(Q.talentHighlight:IsShown())
    assert(Q.talentHighlight:GetParent().fsbTalentTip.build==second.build.name)
    ACTIVE_SPEC=1; frame.scripts.OnEvent(frame,"ACTIVE_TALENT_GROUP_CHANGED",1,2)
    assert(Q.guideFrame.talentSpec==1 and Q.guideFrame.talentBuild==first.build.id)
    assert(Q.talentHighlight:GetParent().fsbTalentTip.build==first.build.name)
end)
test("main talent rows use native definition icons in both allocation and point order",function()
    local plan=TalentFixture(); local get=C_Traits.GetDefinitionInfo
    C_Traits.GetDefinitionInfo=function(id) local def=get(id); def.overrideIcon=10000+id; return def end
    Q.OpenTalents(); local f=Q.guideFrame; f.talentClass=plan.class; f.talentBuild=plan.build.id
    for _,order in ipairs({false,true}) do
        f.talentOrder=order; Q.RefreshGuide()
        assert(f.rows[3].icon.texture == 10002)
    end
end)
test("imports Party Quest guides once and preserves the player's subsequent choices",function()
    local first,second=dualFixture()
    local old={talentBuilds={[1]={class="MAGE",id=first.build.id}},talentBuild={class="MAGE",id=second.build.id}}
    local db={talentBuilds={[2]={class="MAGE",id=second.build.id}}}
    Q.InitTalentGuide(db,old)
    assert(Q.FollowedTalentPlan(1)==first and Q.FollowedTalentPlan(2)==second)
    assert(Q.StopFollowingTalentBuild(1))
    Q.InitTalentGuide(db,old)
    assert(not Q.FollowedTalentPlan(1) and Q.FollowedTalentPlan(2)==second)
    assert(old.talentBuilds[1].id==first.build.id)
end)
test("the unified guide follows the exact target-level allocation across reloads",function()
    TalentFixture(); Q.OpenTalents()
    local f=Q.guideFrame
    Click(f.recommended)
    f.talentControls.level:SetText("19"); Click(FindButton(f.talentControls,"Set"))
    Click(f.legacy); Click(f.talentControls.follow)
    local p=Q.FollowedTalentPlan(f.talentSpec)
    assert(p==f.read().recommendation.plan and #p.sequence==11 and p.level==19)
    local saved=Q.db.talentBuilds[f.talentSpec]
    assert(Q.TalentPlan(saved.class,saved.id)==p and Q.TalentAdvice().plan==p)
    Click(f.auto); assert(Q.FollowedTalentPlan(f.talentSpec)==p)
end)
test("learned Talented controls recommendations, published previews and followed guides",function()
    local published=TalentFixture()
    local previousDB=ForeverSetBuilderDB
    ForeverSetBuilderDB=Q.db
    UnitLevel=function() return 10 end
    local rank,ready,pending=5,true,false
    local classNode=C_Traits.GetNodeInfo
    C_Traits.GetConfigIDByTreeID=function(tree) assert(tree==1188); if ready then return 77 end end
    C_Traits.ConfigHasStagedChanges=function(config) return config==77 and pending end
    C_Traits.GetNodeInfo=function(config,id)
        if config~=77 then return classNode(config,id) end
        assert(id==110298)
        return {ID=id,maxRanks=5,currentRank=rank}
    end
    Q.OpenTalents()
    local f=Q.guideFrame
    Click(f.recommended)
    local function applyLevel(level)
        f.talentControls.level:SetText(tostring(level))
        Click(FindButton(f.talentControls,"Set"))
    end
    applyLevel(10)
    assert(f.legacy:GetText():find("5/5 • Auto",1,true) and f.read().recommendation.points==6)
    assert(f.rows[1].detail:GetText():find("6 points",1,true))
    Click(f.talentControls.follow)
    assert(#Q.FollowedTalentPlan().sequence==6 and Q.db.talentBuilds[1].autoLegacy)
    Q.SelectTalentGuideSpec(f,1)
    rank=3
    events.dispatch(nil,"TRAIT_CONFIG_UPDATED",77)
    assert(#Q.TalentAdvice().plan.sequence==4 and Q.TalentRows(f)[1].detail:find("4 points",1,true))
    rank=5; pending=true
    assert(Q.characterTalentedRank()==3) -- staged changes cannot grant points
    pending=false; ready=false
    assert(Q.characterTalentedRank()==3) -- retain the last learned rank while loading
    ready=true
    events.dispatch(nil,"TRAIT_CONFIG_UPDATED",77)
    f.talentClass,f.talentBuild,f.talentOrder=published.class,published.build.id,true
    for _,case in ipairs({{4,0},{5,1},{10,6},{54,50},{55,51},{60,51}}) do
        applyLevel(case[1])
        local rows=Q.TalentRows(f)
        assert(rows[1].detail:find(case[2].." point",1,true))
        assert(rows[2].title:find("Level 5 •",1,true))
        for i=1,51 do assert((rows[i+1].detail:find("Included",1,true)~=nil)==(i<=case[2])) end
    end
    Click(f.legacy) -- explicit rank zero
    applyLevel(10)
    assert(f.talentBuild==published.build.id and Q.TalentRows(f)[1].detail:find("1 point •",1,true))
    f.legacy:GetScript("OnClick")(f.legacy,"RightButton")
    assert(Q.TalentRows(f)[1].detail:find("6 points",1,true))
    local rec=f.read().recommendation
    local oldID=rec.plan.build.id:gsub("/%d+$","/0")
    Q.db.talentBuilds[1]={class="MAGE",id=oldID}
    assert(#Q.FollowedTalentPlan().sequence==6) -- upgrade a followed pre-fix default plan
    Q.db.talentBuilds[1]={class="MAGE",id=oldID,autoLegacy=false}
    assert(#Q.FollowedTalentPlan().sequence==1)
    Q.SelectTalentGuideSpec(f,1); Q.RefreshGuide()
    assert(f.legacy:GetText():find("0/5 • Manual",1,true) and f.rows[1].detail:GetText():find("1 point •",1,true))
    rank=0
    assert(Q.characterTalentedRank()==0) -- a committed refund replaces the cached rank
    ForeverSetBuilderDB=previousDB
end)
test("a followed current-level guide keeps six spent points and recommends the seventh on level-up",function()
    TalentFixture()
    local prior=ForeverSetBuilderDB
    ForeverSetBuilderDB=Q.db
    Q.db.talentedRank=5
    UnitLevel=function() return 10 end
    Q.OpenTalents()
    local f=Q.guideFrame
    Click(f.recommended)
    f.talentControls.level:SetText("10"); Click(FindButton(f.talentControls,"Set"))
    Click(f.talentControls.follow)
    local six=Q.FollowedTalentPlan()
    assert(six.level==10 and #six.sequence==6)
    for code,rank in pairs(six.target) do spend(six,code,rank) end
    assert(Q.TalentAdvice().state=="complete")
    local handler=ForeverSetBuilderTalentEvents:GetScript("OnEvent")
    handler(ForeverSetBuilderTalentEvents,"PLAYER_LEVEL_UP",11) -- UnitLevel still returns 10
    local a=Q.TalentAdvice()
    assert(a.plan.level==11 and #a.plan.sequence==7 and a.spent==6 and a.state=="next")
    assert(a.next==a.plan.sequence[7] and f.rows[1].detail:GetText():find("7 points",1,true))
    assert(f.talentControls.level:GetText()=="11")
    for i,t in ipairs(six.sequence) do assert(a.plan.sequence[i]==t) end
    local saved=Q.db.talentBuilds[1]
    Q.db.talentBuilds[1]={class=saved.class,id=saved.id,route=saved.route,followLevel=true,autoLegacy=true}
    Q.lastLevelUp=nil; UnitLevel=function() return 11 end
    assert(Q.TalentAdvice().next==a.next)
    handler(ForeverSetBuilderTalentEvents,"PLAYER_LEVEL_UP",60)
    assert(#Q.FollowedTalentPlan().sequence==51)
    Q.lastLevelUp=nil
    ForeverSetBuilderDB=prior
end)
print(tests.." talent guide tests passed.")
