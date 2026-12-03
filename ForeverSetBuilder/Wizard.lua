local _, B = ...

function B.createWizard(parent,label,button,surface,read,change)
    local f=CreateFrame("Frame",nil,parent,"BackdropTemplate")
    f:SetPoint("TOPLEFT",parent,"TOPLEFT",12,-40)
    f:SetSize(786,530)
    f:SetFrameLevel(parent:GetFrameLevel()+20)
    f:EnableMouse(true)
    surface(f,.052,.060,.073)
    f.step,f.page,f.order=1,1,true
    local render
    f.steps={}
    function f.setStep(step)
        f.step,f.page=step,1
        if step==4 then
            parent.runWindow:Hide()
            f:Hide()
        else f:Show(); render() end
    end
    for i,title in ipairs({"1  Activity","2  Level","3  Talents","4  Gear + enchants"}) do
        f.steps[i]=button(f,title,8+(i-1)*193,8,187,function() f.setStep(i) end)
    end
    f.heading=label(f,"GameFontNormalLarge",18,55,750)
    f.description=label(f,"GameFontHighlight",18,85,750)
    f.description:SetHeight(43)
    f.description:SetJustifyV("TOP")
    f.activity=CreateFrame("Frame",nil,f)
    f.activity:SetPoint("TOPLEFT",f,"TOPLEFT",0,0)
    f.activity:SetSize(786,530)
    f.activity.pve=button(f.activity,"PvE • Leveling and dungeons",82,162,300,function() change("mode","PvE") end)
    f.activity.pvp=button(f.activity,"PvP • Battlegrounds and world",398,162,300,function() change("mode","PvP") end)
    label(f.activity,"GameFontHighlight",85,216,600):SetText(
        "Your class is detected automatically. The next steps choose the target level and recommend a build for that activity.")
    f.level=CreateFrame("Frame",nil,f)
    f.level:SetPoint("TOPLEFT",f,"TOPLEFT",0,0)
    f.level:SetSize(786,530)
    f.level.buttons={}
    for n=1,60 do
        f.level.buttons[n]=button(f.level,tostring(n),83+((n-1)%10)*62,142+math.floor((n-1)/10)*42,56,function()
            change("target",n)
        end)
    end
    f.level.profession=button(f.level,"Current professions",83,391,302,function()
        change("professionIndex",(read().pref.professionIndex or 1)%#B.professions+1)
    end)
    f.level.current=button(f.level,"Use character level",399,391,302,function()
        change("target",UnitLevel("player"))
    end)
    f.level.professionNote=label(f.level,"GameFontHighlightSmall",83,430,620,{.68,.72,.76})
    f.level.professionNote:SetHeight(48)
    f.level.professionNote:SetJustifyV("TOP")
    f.talents=CreateFrame("Frame",nil,f)
    f.talents:SetPoint("TOPLEFT",f,"TOPLEFT",0,0)
    f.talents:SetSize(786,530)
    f.talents.spec=button(f.talents,"Recommended spec",18,133,304,function()
        local info=read()
        local nextID=(info.pref.override or info.recommendation.profileID)%#B.profiles[info.ctx.class]+1
        change("override",nextID)
    end)
    f.talents.auto=button(f.talents,"Use recommendation",328,133,196,function() change("override",nil) end)
    f.talents.legacy=button(f.talents,"Legacy Talented 0/5",530,133,238,function()
        change("legacy",((read().pref.legacy or 0)+1)%6)
    end)
    f.talents.pointSummary=label(f.talents,"GameFontHighlight",18,171,560)
    f.talents.view=button(f.talents,"View allocation",580,164,188,function()
        f.order=not f.order
        f.page=1
        render()
    end)
    f.talents.rows={}
    for i=1,7 do
        local r=CreateFrame("Frame",nil,f.talents,"BackdropTemplate")
        r:SetPoint("TOPLEFT",f.talents,"TOPLEFT",18,-(202+(i-1)*33))
        r:SetSize(750,30)
        surface(r,.10,.116,.132)
        r.title=label(r,"GameFontHighlight",8,7,477)
        r.title:SetWordWrap(false)
        r.tree=label(r,"GameFontHighlightSmall",490,9,195,{.68,.72,.76})
        r.rank=label(r,"GameFontNormal",692,7,50)
        f.talents.rows[i]=r
    end
    f.talents.previous=button(f.talents,"Previous",18,439,90,function() f.page=f.page-1; render() end)
    f.talents.next=button(f.talents,"Next",112,439,90,function() f.page=f.page+1; render() end)
    f.talents.page=label(f.talents,"GameFontHighlightSmall",217,446,90)
    f.talents.source=button(f.talents,"Role reference",580,439,188,function()
        f.source:SetShown(not f.source:IsShown())
    end)
    f.source=CreateFrame("EditBox",nil,f,"InputBoxTemplate")
    f.source:SetPoint("TOPLEFT",f,"TOPLEFT",25,-469)
    f.source:SetSize(738,23)
    f.source:SetAutoFocus(false)
    f.source:SetScript("OnEscapePressed",function(self) self:ClearFocus(); self:Hide() end)
    f.source:Hide()
    f.back=button(f,"Back",18,495,110,function() f.setStep(f.step-1) end)
    f.continue=button(f,"Choose level",570,495,198,function()
        if f.step==2 then
            local info=read()
            change("target",info.pref.target or info.ctx.level)
        end
        f.setStep(f.step+1)
    end)
    f.group=button(f,"Primary plan",250,495,280,function()
        change("group",read().group==1 and 2 or 1)
    end)
    render=function()
        local info=read()
        if not info then return end
        local pref,ctx,rec=info.pref,info.ctx,info.recommendation
        for i,b in ipairs(f.steps) do
            local title=({"1  Activity","2  Level","3  Talents","4  Gear + enchants"})[i]
            b:SetText(i==f.step and "|cffffcf66"..title.."|r" or title)
        end
        f.activity:SetShown(f.step==1)
        f.level:SetShown(f.step==2)
        f.talents:SetShown(f.step==3)
        f.source:Hide()
        f.back:SetEnabled(f.step>1)
        f.group:SetEnabled(B.groupCount()>1)
        f.group:SetText(info.group==1 and "Primary plan" or "Secondary plan")
        f.continue:SetText(({"Choose level","Review recommended talents","Show gear + enchants"})[f.step] or "Continue")
        if f.step==1 then
            f.heading:SetText("Choose your activity")
            f.description:SetText("Plan a "..UnitClass("player").." for "..pref.mode..". Each talent group keeps a separate plan.")
            f.activity.pve:SetText(pref.mode=="PvE" and "|cffffcf66PvE • Leveling and dungeons|r" or "PvE • Leveling and dungeons")
            f.activity.pvp:SetText(pref.mode=="PvP" and "|cffffcf66PvP • Battlegrounds and world|r" or "PvP • Battlegrounds and world")
        elseif f.step==2 then
            f.heading:SetText("Choose the target level")
            f.description:SetText(("Planning level %d • Character level %d • %s"):format(ctx.level,ctx.currentLevel or ctx.level,pref.mode))
            for n,b in ipairs(f.level.buttons) do b:SetText(n==ctx.level and "|cffffcf66"..n.."|r" or tostring(n)) end
            local profession=B.professions[pref.professionIndex or 1] or B.professions[1]
            f.level.profession:SetText("Plan: "..profession[2])
            f.level.professionNote:SetText(profession[1]>0 and
                ("Assumes %s trained to %d by level %d. Eligible profession gear is included before you train it. Click to change."):format(
                    profession[2],ctx.skillCap or B.skillRank(ctx,profession[1]),ctx.level) or
                "Choose a planned profession here, such as Engineering for goggles. Current professions uses your existing choices, trained to the target-level cap.")
        elseif rec then
            f.heading:SetText("Level-specific build • "..B.profiles[ctx.class][rec.profileID][1])
            f.description:SetText(rec.note)
            f.talents.spec:SetText(B.profiles[ctx.class][rec.profileID][1].." • Change role")
            f.talents.legacy:SetText("Legacy Talented "..(pref.legacy or 0).."/5")
            f.talents.pointSummary:SetText(("%d points at level %d • %s"):format(rec.points,ctx.level,table.concat(rec.totals," / ")))
            f.talents.view:SetText(f.order and "View allocation" or "View point order")
            f.source:SetText(rec.plan.build.source)
            local rows=B.talentRows(rec,f.order)
            local pages=math.max(1,math.ceil(#rows/7))
            f.page=math.max(1,math.min(f.page,pages))
            f.talents.page:SetText(f.page.." / "..pages)
            f.talents.previous:SetEnabled(f.page>1)
            f.talents.next:SetEnabled(f.page<pages)
            for i,row in ipairs(f.talents.rows) do
                local entry=rows[(f.page-1)*7+i]
                row:SetShown(entry~=nil)
                if entry then row.title:SetText(entry.title); row.tree:SetText(entry.detail); row.rank:SetText(entry.rank) end
            end
            if #rows==0 then
                local row=f.talents.rows[1]
                row:Show()
                row.title:SetText("Talent points unlock at level "..(10-(pref.legacy or 0)))
                row.tree:SetText(""); row.rank:SetText("")
            end
        end
    end
    f.render=render
    f:Hide()
    return f
end
