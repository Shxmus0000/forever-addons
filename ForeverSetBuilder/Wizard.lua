local _, B = ...

function B.createWizard(parent,label,button,surface,read,change)
    local f=CreateFrame("Frame",nil,parent,"BackdropTemplate")
    f:SetPoint("TOPLEFT",parent,"TOPLEFT",12,-40)
    f:SetSize(786,530)
    f:SetFrameLevel(parent:GetFrameLevel()+20)
    f:EnableMouse(true)
    surface(f,"panel")
    f.step=1
    local render
    f.steps={}
    function f.setStep(step)
        f.step=step
        if parent.savedSets then parent.savedSets:Hide() end
        if parent.preview then parent.preview:Hide() end
        if step==4 then
            parent.runWindow:Hide()
            f:Hide()
        else
            if step==3 and read() then
                B.SelectTalentGuideSpec(f.talents,read().group)
            end
            f:Show(); render()
        end
    end
    local stepIcons={"activity","level","talents","gear"}
    for i,title in ipairs({"1  Activity","2  Level","3  Talents","4  Gear + enchants"}) do
        f.steps[i]=button(f,title,8+(i-1)*193,8,187,stepIcons[i],function() f.setStep(i) end)
    end
    f.headingIcon=B.SuiteUI.icon(f,B.menuIcons.activity,24,18,-51)
    f.heading=label(f,"GameFontNormalLarge",49,55,719)
    f.description=label(f,"GameFontHighlight",18,85,750)
    f.description:SetHeight(43)
    f.description:SetJustifyV("TOP")
    f.activity=CreateFrame("Frame",nil,f)
    f.activity:SetPoint("TOPLEFT",f,"TOPLEFT",0,0)
    f.activity:SetSize(786,530)
    f.activity.pve=button(f.activity,"PvE • Leveling and dungeons",82,162,300,"pve",function() change("mode","PvE") end)
    f.activity.pvp=button(f.activity,"PvP • Battlegrounds and world",398,162,300,"pvp",function() change("mode","PvP") end)
    label(f.activity,"GameFontHighlight",85,216,600):SetText(
        "Your class is detected automatically. The next steps choose the target level and recommend a build for that activity.")
    f.level=CreateFrame("Frame",nil,f)
    f.level:SetPoint("TOPLEFT",f,"TOPLEFT",0,0)
    f.level:SetSize(786,530)
    f.level.buttons={}
    for n=1,60 do
        f.level.buttons[n]=button(f.level,tostring(n),83+((n-1)%10)*62,142+math.floor((n-1)/10)*42,56,nil,function()
            change("target",n)
        end)
    end
    f.level.profession=button(f.level,"Current professions",83,391,302,"profession",function()
        change("professionIndex",(read().pref.professionIndex or 1)%#B.professions+1)
    end)
    f.level.current=button(f.level,"Use character level",399,391,302,"level",function()
        change("target",UnitLevel("player"))
    end)
    f.level.professionNote=label(f.level,"GameFontHighlightSmall",83,430,620,B.SuiteUI.colors.muted)
    f.level.professionNote:SetHeight(48)
    f.level.professionNote:SetJustifyV("TOP")
    f.talents=B.CreateGuide(f,read,change)
    f.back=button(f,"Back",18,495,110,"previous",function() f.setStep(f.step-1) end)
    f.continue=button(f,"Choose level",570,495,198,"level",function()
        if f.step==2 then
            local info=read()
            change("target",info.pref.target or info.ctx.level)
        end
        f.setStep(f.step+1)
    end)
    f.group=button(f,"Primary plan",250,495,280,"primary",function()
        local group=read().group==1 and 2 or 1
        change("group",group)
        if f.step==3 then B.SelectTalentGuideSpec(f.talents,group); B.RefreshGuide() end
    end)
    render=function()
        local info=read()
        if not info then return end
        local pref,ctx=info.pref,info.ctx
        for i,b in ipairs(f.steps) do
            B.SuiteUI.selectButton(b, i == f.step)
        end
        f.activity:SetShown(f.step==1)
        f.level:SetShown(f.step==2)
        f.talents:SetShown(f.step==3)
        f.heading:SetShown(f.step~=3); f.description:SetShown(f.step~=3)
        f.headingIcon:SetShown(f.step~=3)
        f.headingIcon:SetTexture(B.menuIcons[stepIcons[f.step]])
        f.back:SetEnabled(f.step>1)
        f.group:SetEnabled(B.groupCount()>1)
        f.group:SetText(info.group==1 and "Primary plan" or "Secondary plan")
        f.group.menuIcon:SetTexture(info.group==1 and B.menuIcons.primary or B.menuIcons.secondary)
        f.continue:SetText(({"Choose level","Open talent guide","Show gear + enchants"})[f.step] or "Continue")
        f.continue.menuIcon:SetTexture(B.menuIcons[stepIcons[f.step+1]] or B.menuIcons.next)
        if f.step==1 then
            f.heading:SetText("Choose your activity")
            f.description:SetText("Plan a "..UnitClass("player").." for "..pref.mode..". Each talent group keeps a separate plan.")
            B.SuiteUI.selectButton(f.activity.pve, pref.mode == "PvE")
            B.SuiteUI.selectButton(f.activity.pvp, pref.mode == "PvP")
        elseif f.step==2 then
            f.heading:SetText("Choose the target level")
            f.description:SetText(("Planning level %d • Character level %d • %s"):format(ctx.level,ctx.currentLevel or ctx.level,pref.mode))
            for n,b in ipairs(f.level.buttons) do B.SuiteUI.selectButton(b, n == ctx.level) end
            local profession=B.professions[pref.professionIndex or 1] or B.professions[1]
            f.level.profession:SetText("Plan: "..profession[2])
            f.level.profession.menuIcon:SetTexture(B.professionIcon(profession[1]))
            f.level.professionNote:SetText(profession[1]>0 and
                ("Assumes %s trained to %d by level %d. Eligible profession gear is included before you train it. Click to change."):format(
                    profession[2],ctx.skillCap or B.skillRank(ctx,profession[1]),ctx.level) or
                "Choose a planned profession here, such as Engineering for goggles. Current professions uses your existing choices, trained to the target-level cap.")
        elseif f.step==3 then
            B.RefreshGuide()
        end
    end
    f.render=render
    f:Hide()
    return f
end
