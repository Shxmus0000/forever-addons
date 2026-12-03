local _, Q = ...
local function label(parent, x, y, width, font)
    local text=parent:CreateFontString(nil,"OVERLAY",font or "GameFontHighlightSmall")
    text:SetPoint("TOPLEFT",x,y); text:SetWidth(width); text:SetJustifyH("LEFT"); return text
end
local function button(parent,text,x,width,fn)
    local b=CreateFrame("Button",nil,parent,"UIPanelButtonTemplate")
    b:SetPoint("TOPLEFT",x,0); b:SetSize(width,25); b:SetText(text); b:SetScript("OnClick",fn); return b
end
local function selection(f)
    return Q.TalentPlan(f.talentClass,f.talentBuild)
end

function Q.SelectTalentGuideSpec(f,spec)
    f.talentSpec,f.offset=spec,0
    local plan=Q.FollowedTalentPlan(spec)
    f.talentClass=Q.TalentClass() or "MAGE"
    f.talentBuild=plan and plan.build.id or nil
end

function Q.OpenTalents()
    if not Q.frame then Q.CreateUI() end
    local f=Q.frame
    f.tab,f.offset="talents",0
    if not f.talentClass then f.talentClass=Q.TalentClass() or "MAGE" end
    f:Show(); Q.RefreshUI()
end

function Q.CreateTalentControls(f)
    local controls=CreateFrame("Frame",nil,f)
    controls:SetPoint("TOPLEFT",18,-138); controls:SetSize(804,60); f.talentControls=controls
    button(controls,"Classes / builds",0,125,function() f.talentBuild=nil; f.talentClass=nil; f.offset=0; Q.RefreshUI() end)
    controls.follow=button(controls,"Follow spec 1",133,125,function()
        local p=selection(f)
        if p and Q.FollowTalentBuild(p.class,p.build.id,f.talentSpec) then Q.RefreshUI(); Q.RefreshTalentOverlay() end
    end)
    controls.stop=button(controls,"Unfollow spec 1",266,125,function() Q.StopFollowingTalentBuild(f.talentSpec); Q.RefreshUI(); Q.RefreshTalentOverlay() end)
    controls.view=button(controls,"View: allocation",399,145,function(self)
        f.talentOrder=not f.talentOrder; f.offset=0
        self:SetText(f.talentOrder and "View: point order" or "View: allocation"); Q.RefreshUI()
    end)
    controls.level=CreateFrame("EditBox",nil,controls,"InputBoxTemplate")
    controls.level:SetPoint("TOPLEFT",600,-1); controls.level:SetSize(45,24); controls.level:SetAutoFocus(false); controls.level:SetMaxLetters(2)
    controls.level:SetText(tostring(math.min(60,UnitLevel("player"))))
    label(controls,554,-7,42):SetText("Level:")
    local function levelChanged(self)
        f.talentLevel=math.max(1,math.min(60,math.floor(tonumber(self:GetText()) or UnitLevel("player"))))
        self:SetText(tostring(f.talentLevel)); self:ClearFocus(); f.offset=0; Q.RefreshUI()
    end
    controls.level:SetScript("OnEnterPressed",levelChanged)
    controls.level:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
    button(controls,"Set",657,55,function() levelChanged(controls.level) end)
    controls.spec=button(controls,"Spec: 1",724,80,function()
        Q.SelectTalentGuideSpec(f,f.talentSpec==1 and 2 or 1); Q.RefreshUI()
    end)
    controls.hint=label(controls,0,-36,804)
    controls.hint:SetText("Preview level: enter a number and click Set. Live advice always uses your actual talents.")
    controls:Hide()
end

function Q.TalentRows(f)
    local active=Q.ActiveTalentSpec()
    if not f.talentSpec or (active and f.talentLastActive and active~=f.talentLastActive) then
        Q.SelectTalentGuideSpec(f,active or 1)
    end
    if active then f.talentLastActive=active end
    local rows, p={},selection(f)
    local followed=Q.FollowedTalentPlan(f.talentSpec)
    local advice=Q.TalentAdvice()
    if p and p.class==Q.TalentClass() and advice.plan~=p then pcall(Q.ReadTalentAllocation,p) end
    f.status:SetText("Active spec: "..(active or "loading").." | Editing spec "..f.talentSpec.." | "..(followed and followed.build.name or "No build followed"))
    f.next:SetText(f.talentSpec==active and advice.message or "Editing the other spec's guide. Switch specs in game to use its live guidance.")
    -- The full advice is also available on hover (long mismatch lists can exceed the header).
    f.talentControls.follow:SetEnabled(p~=nil and p.class==Q.TalentClass())
    f.talentControls.view:SetText(f.talentOrder and "View: point order" or "View: allocation")
    f.talentControls.follow:SetText((p and followed and p.class==followed.class and p.build.id==followed.build.id and "Following " or "Follow spec ")..f.talentSpec)
    f.talentControls.stop:SetText("Unfollow spec "..f.talentSpec); f.talentControls.stop:SetEnabled(followed~=nil)
    f.talentControls.spec:SetText("Spec: "..f.talentSpec)
    if not f.talentClass then
        for _, class in ipairs(Q.Keys(Q.TalentData.classes)) do
            local key=class; local c=Q.TalentData.classes[class]
            rows[#rows+1]={title=c.name,icon=Q.ClassIcon(class),status=#c.builds.." builds",detail="Click to browse",action=function() f.talentClass=key; f.offset=0 end}
        end
    elseif not p then
        local c=Q.TalentData.classes[f.talentClass]
        for _, build in ipairs(c and c.builds or {}) do
            local id=build.id
            rows[#rows+1]={title=build.name,icon=Q.BuildIcon(Q.TalentPlan(f.talentClass,id)),status=build.spec,detail="Click for allocation and spending order; Follow spec "..f.talentSpec.." saves this guide.",
                tip=build.name.."\nSource: "..build.source,action=function() f.talentBuild=id; f.offset=0 end}
        end
    else
        local level=f.talentLevel or math.min(60,UnitLevel("player"))
        local ranks,totals=Q.TalentAllocation(p,level)
        rows[#rows+1]={title=p.build.name,icon=Q.BuildIcon(p),status="Level "..level,
            detail=table.concat(totals," / ").." points | Legal build route; leveling order is not independently optimized.",
            tip=p.build.name.."\n"..p.build.source.."\nCompendium: "..Q.TalentData.url}
        if followed and followed.class==p.class and followed.build.id==p.build.id and f.talentSpec==active then
            rows[#rows+1]={title=advice.state=="respec" and "|cffff8877Respec needed|r" or advice.state=="undo" and "|cffffd46dUndo pending changes|r" or "Live guidance",
                icon=advice.next and Q.TalentIcon(p,advice.next) or Q.BuildIcon(p),status=advice.state,detail=advice.message,tip=advice.message}
        end
        if f.talentOrder then
            local counts={}
            for i,t in ipairs(p.sequence) do
                counts[t[1]]=(counts[t[1]] or 0)+1
                rows[#rows+1]={title="Level "..(i+9)..": "..t[2],icon=Q.TalentIcon(p,t),status=counts[t[1]].."/"..t[4],
                    tip=t[2].."\nFinal build: "..p.target[t[1]].."/"..t[4].."\n"..p.build.name,
                    detail=p.data.trees[t[3]+1]..(i<=math.max(0,level-9) and " | Included in preview" or " | Later point")}
            end
        else
            for _, t in ipairs(p.data.talents) do
                if p.target[t[1]]>0 then
                    rows[#rows+1]={title=t[2],icon=Q.TalentIcon(p,t),status=(ranks[t[1]] or 0).."/"..t[4],
                        tip=t[2].."\nFinal build: "..p.target[t[1]].."/"..t[4].."\n"..p.build.name,
                        detail=p.data.trees[t[3]+1].." | Final build: "..p.target[t[1]].."/"..t[4]}
                end
            end
        end
    end
    f.talentControls.hint:SetText(p and p.class~=Q.TalentClass() and "Browsing another class. Choose your character's class to follow a build." or
        "Spec selector edits either guide. Follow saves to that spec; live advice always follows your active spec.")
    return rows
end

local function clearTalentMarks()
    for target,border in pairs(Q.talentBorders or {}) do
        border:Hide(); target.fpqTalentTip=nil
    end
    if Q.talentHighlight then Q.talentHighlight:Hide() end
end

local function refreshHoveredTalent()
    if not GameTooltip or not GameTooltip.IsOwned then return end
    for target in pairs(Q.talentBorders or {}) do
        if target:IsVisible() and GameTooltip:IsOwned(target) and target.SetTooltipInternal then
            target:SetTooltipInternal(); return
        end
    end
end

local function appendTalentTip(target)
    local tip=target.fpqTalentTip
    if not tip or not GameTooltip or not GameTooltip:IsOwned(target) then return end
    -- Talent buttons are pooled; reject metadata for a recycled node.
    if target.GetNodeID and target:GetNodeID()~=tip.nodeID then return end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Forever Party Quest - "..tip.build, .88,.73,.44, true)
    GameTooltip:AddLine("Final build: "..tip.rank.."/"..tip.maximum,1,1,1)
    GameTooltip:Show()
end

function Q.RefreshTalentOverlay()
    local native=PlayerSpellsFrame and PlayerSpellsFrame.TalentsFrame
    local overlay=Q.talentOverlay
    clearTalentMarks()
    if not overlay or not native or not native:IsVisible() or not Q.FollowedTalentPlan() then
        if overlay then overlay:Hide() end; refreshHoveredTalent(); return
    end
    if (native.IsInspecting and native:IsInspecting()) or (native.IsActiveTabSelected and not native:IsActiveTabSelected()) then overlay:Hide(); refreshHoveredTalent(); return end
    local advice=Q.TalentAdvice()
    if not advice.plan then overlay:Hide(); refreshHoveredTalent(); return end
    if advice.live and native.GetConfigID and native:GetConfigID()~=advice.live.configID then overlay:Hide(); refreshHoveredTalent(); return end
    overlay:Show()
    overlay.title:SetText("FOREVER PARTY QUEST - Spec "..(Q.ActiveTalentSpec() or "?").." - "..advice.plan.build.name)
    overlay.text:SetText(advice.message)
    overlay.text:SetTextColor(advice.state=="respec" and 1 or .85,advice.state=="respec" and .45 or .95,.75)
    overlay.tip=advice.message.."\nBlue: next point. Red: remaining build talents. Hover for final rank."
    if advice.live and native.GetTalentButtonByNodeID then
        Q.talentBorders=Q.talentBorders or {}
        for code,rank in pairs(advice.plan.target) do
            local node=advice.live.nodes[code]
            local target=rank>0 and node and native:GetTalentButtonByNodeID(node.ID)
            if target and target:IsVisible() then
                local border=Q.talentBorders[target]
                if not border then
                    border=CreateFrame("Frame",nil,target,"BackdropTemplate"); Q.talentBorders[target]=border
                    border:SetBackdrop({edgeFile="Interface\\Buttons\\WHITE8X8",edgeSize=2}); border:EnableMouse(false)
                    border:SetPoint("TOPLEFT",target,"TOPLEFT",-3,3); border:SetPoint("BOTTOMRIGHT",target,"BOTTOMRIGHT",3,-3)
                end
                target.fpqTalentTip={nodeID=node.ID,build=advice.plan.build.name,rank=rank,maximum=advice.plan.byCode[code][4]}
                -- Runs after every native rebuild, including asynchronous spell loading.
                if not target.fpqTooltipHooked and target.SetTooltipInternal then
                    hooksecurefunc(target,"SetTooltipInternal",appendTalentTip); target.fpqTooltipHooked=true
                end
                border:Hide()
                if (advice.live.ranks[code] or 0)<rank then
                    local isNext=advice.state=="next" and advice.node and advice.node.ID==node.ID
                    if isNext then border:SetBackdropBorderColor(.2,.6,1,1); Q.talentHighlight=border
                    else border:SetBackdropBorderColor(1,.2,.2,1) end
                    border:SetFrameLevel(target:GetFrameLevel()+5); border:Show()
                end
            end
        end
    end
    refreshHoveredTalent()
end

function Q.HookTalentWindow()
    local native=PlayerSpellsFrame and PlayerSpellsFrame.TalentsFrame
    if not native or Q.talentOverlay then return end
    local overlay=CreateFrame("Frame",nil,native,"BackdropTemplate"); Q.talentOverlay=overlay
    overlay:SetPoint("TOPLEFT",native,"BOTTOMLEFT",0,-5); overlay:SetSize(600,86); overlay:SetClampedToScreen(true)
    overlay:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8",edgeFile="Interface\\Buttons\\WHITE8X8",edgeSize=1})
    overlay:SetBackdropColor(.035,.055,.08,.98); overlay:SetBackdropBorderColor(.4,.8,.65,1)
    overlay.title=label(overlay,10,-9,580,"GameFontNormal")
    overlay.text=label(overlay,10,-29,580); overlay.text:SetWordWrap(true); overlay.text:SetHeight(48)
    overlay:EnableMouse(true)
    overlay:SetScript("OnEnter",function(self) GameTooltip:SetOwner(self,"ANCHOR_RIGHT"); GameTooltip:SetText(self.tip or "",1,1,1,1,true); GameTooltip:Show() end)
    overlay:SetScript("OnLeave",function() GameTooltip:Hide() end)
    native:HookScript("OnShow",Q.RefreshTalentOverlay)
    native:HookScript("OnHide",function() overlay:Hide(); clearTalentMarks() end)
    overlay:Hide()
end

local timer=0
function Q.TalentTick(dt)
    timer=timer+dt
    if timer<.5 then return end; timer=0
    Q.FollowedTalentPlan() -- Retry migration if the active group was not ready at login.
    Q.HookTalentWindow()
    Q.RefreshTalentOverlay()
    if Q.frame and Q.frame:IsShown() and Q.frame.tab=="talents" then Q.RefreshUI() end
end
