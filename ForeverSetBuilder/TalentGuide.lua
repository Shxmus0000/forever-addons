local _, Q = ...
local function label(parent, x, y, width, font)
    local text=parent:CreateFontString(nil,"OVERLAY",font or "GameFontHighlightSmall")
    text:SetPoint("TOPLEFT",x,y); text:SetWidth(width); text:SetJustifyH("LEFT"); return text
end
local function button(parent,text,x,width,icon,fn)
    return Q.menuButton(parent,text,x,0,width,icon,fn)
end
local root = "Interface\\Icons\\"
Q.talentIcons = {}
local function classIcon(class)
    return root .. "ClassIcon_" .. class
end
function Q.SpellIcon(spell)
    if C_Spell and C_Spell.GetSpellTexture and spell then
        local ok,icon=pcall(C_Spell.GetSpellTexture,spell)
        if ok and icon and icon~=0 then return icon end
    end
end

local treeIcons={
    DRUID={"Spell_Nature_StarFall","Ability_Racial_BearForm","Spell_Nature_HealingTouch"},
    HUNTER={"Ability_Hunter_BeastTaming","Ability_Marksmanship","Ability_Hunter_SwiftStrike"},
    MAGE={"Spell_Holy_MagicalSentry","Spell_Fire_FireBolt02","Spell_Frost_FrostBolt02"},
    PALADIN={"Spell_Holy_HolyBolt","Spell_Holy_DevotionAura","Spell_Holy_AuraOfLight"},
    PRIEST={"Spell_Holy_WordFortitude","Spell_Holy_HolyBolt","Spell_Shadow_ShadowWordPain"},
    ROGUE={"Ability_Rogue_Eviscerate","Ability_BackStab","Ability_Stealth"},
    SHAMAN={"Spell_Nature_Lightning","Spell_Nature_LightningShield","Spell_Nature_MagicImmunity"},
    WARLOCK={"Spell_Shadow_DeathCoil","Spell_Shadow_Metamorphosis","Spell_Shadow_RainOfFire"},
    WARRIOR={"Ability_Warrior_SavageBlow","Ability_Warrior_InnerRage","INV_Shield_06"},
}
function Q.profileIcon(class,index)
    if class=="DRUID" and index==2 then return root.."Ability_Druid_CatForm" end
    if class=="DRUID" and index==4 then return root.."Ability_Racial_BearForm" end
    if class=="SHAMAN" and index==4 then return root.."INV_Shield_06" end
    if class=="HUNTER" and index==4 then return Q.menuIcons.ranged end
    return index and root..treeIcons[class][index] or classIcon(class)
end
function Q.TalentIcon(plan,talent)
    local key=plan.class..":"..talent[1]
    return Q.talentIcons[key] or Q.SpellIcon(Q.talentSpells[key]) or Q.SpellIcon(talent[2]) or root..treeIcons[plan.class][talent[3]+1]
end

function Q.BuildIcon(plan)
    -- Use the deepest selected talent in the build's most-invested tree.
    local totals={0,0,0}
    for _,t in ipairs(plan.data.talents) do totals[t[3]+1]=totals[t[3]+1]+(plan.target[t[1]] or 0) end
    local tree=1
    for i=2,3 do if totals[i]>totals[tree] then tree=i end end
    local chosen
    for _,t in ipairs(plan.data.talents) do
        if t[3]+1==tree and (plan.target[t[1]] or 0)>0 and (not chosen or t[5]>chosen[5]) then chosen=t end
    end
    return chosen and Q.TalentIcon(plan,chosen) or classIcon(plan.class)
end


local function selection(f)
    if f.talentBuild=="recommendation" then return f.read().recommendation.plan end
    if f.talentBuild=="followed" then return Q.FollowedTalentPlan(f.talentSpec) end
    return Q.TalentPlan(f.talentClass,f.talentBuild)
end

function Q.SelectTalentGuideSpec(f,spec)
    f.talentSpec,f.offset=spec,0
    local info=f.read()
    local plan=not (info and info.ctx.foreign) and Q.FollowedTalentPlan(spec)
    if plan and plan.level and info then
        local selected=info.recommendation.plan
        if (info.pref.target and selected.level~=plan.level) or plan.mode~=selected.mode
            or plan.profileID~=selected.profileID or plan.guide19~=selected.guide19
            or (info.pref.legacy~=nil and plan.legacy~=selected.legacy) then
            plan=nil
        end
    end
    f.talentClass=info and info.ctx.class or Q.TalentClass() or "MAGE"
    f.talentBuild=plan and (plan.level and "followed" or plan.build.id) or "recommendation"
end

function Q.OpenTalents()
    Q.openTalentStep()
end

function Q.CreateTalentControls(f)
    local controls=CreateFrame("Frame",nil,f)
    controls:SetPoint("TOPLEFT",12,-58); controls:SetSize(762,58); f.talentControls=controls
    button(controls,"Browse builds",0,116,"talents",function() f.talentBuild=nil; f.talentClass=nil; f.offset=0; Q.RefreshGuide() end)
    controls.follow=button(controls,"Follow spec 1",120,113,"apply",function()
        local p=selection(f)
        if p and f.talentBuild~="followed" and Q.FollowTalentBuild(p.class,p.build.id,f.talentSpec,
            p.level and f.read().pref.legacy==nil) then
            if p.level and p.level>=Q.playerLevel() then f.talentBuild="followed" end
            Q.RefreshGuide(); Q.RefreshTalentOverlay()
        end
    end)
    controls.stop=button(controls,"Unfollow spec 1",237,120,"remove",function()
        Q.StopFollowingTalentBuild(f.talentSpec)
        if f.talentBuild=="followed" then f.talentBuild="recommendation" end
        Q.RefreshGuide(); Q.RefreshTalentOverlay()
    end)
    controls.view=button(controls,"View: allocation",361,141,"talents",function(self)
        f.talentOrder=not f.talentOrder; f.offset=0
        self:SetText(f.talentOrder and "View: point order" or "View: allocation"); Q.RefreshGuide()
    end)
    controls.level=CreateFrame("EditBox",nil,controls,"InputBoxTemplate")
    controls.level:SetPoint("TOPLEFT",549,-1); controls.level:SetSize(45,24); controls.level:SetAutoFocus(false); controls.level:SetMaxLetters(2)
    controls.level:SetText(tostring(math.min(60,UnitLevel("player"))))
    label(controls,506,-7,42):SetText("Level:")
    local function levelChanged(self)
        f.talentLevel=math.max(1,math.min(60,math.floor(tonumber(self:GetText()) or Q.playerLevel())))
        self:SetText(tostring(f.talentLevel)); self:ClearFocus(); f.offset=0
        local p=selection(f)
        if p and p.level then
            f.talentBuild="recommendation"
            local level=f.talentLevel
            if level==Q.playerLevel() and not f.read().ctx.foreign then level=nil end
            f.change("target",level)
        end
        if f.talentLevel==Q.playerLevel() then f.talentLevel=nil end
        Q.RefreshGuide()
    end
    controls.level:SetScript("OnEnterPressed",levelChanged)
    controls.level:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
    button(controls,"Set",602,52,"apply",function() levelChanged(controls.level) end)
    controls.spec=button(controls,"Spec: 1",663,99,"primary",function()
        local spec=f.talentSpec==1 and 2 or 1
        if f.read().ctx.foreign or spec<=Q.groupCount() then f.change("group",spec) end
        Q.SelectTalentGuideSpec(f,spec); Q.RefreshGuide()
    end)
    local planning=CreateFrame("Frame",nil,f)
    planning:SetPoint("TOPLEFT",12,-89); planning:SetSize(762,26)
    local function recommend()
        f.talentClass,f.talentBuild,f.offset=f.read().ctx.class,"recommendation",0
        Q.RefreshGuide()
    end
    f.recommended=button(planning,"Level plan",0,108,"talents",recommend)
    f.role=button(planning,"Role",114,230,"talents",function()
        local info=f.read()
        f.change("override",info.recommendation.profileID%#Q.profiles[info.ctx.class]+1)
        recommend()
    end)
    f.auto=button(planning,"Auto role",350,92,"talents",function() f.change("override",nil); recommend() end)
    f.legacy=button(planning,"Legacy Talented",448,158,"legacy",function(_,mouseButton)
        local info=f.read()
        local rank
        if mouseButton~="RightButton" then
            local p=selection(f)
            rank=((p and p.legacy or info.recommendation.legacy)+1)%6
            if rank==((not info.ctx.foreign and Q.characterTalentedRank()) or 0) then rank=nil end
        end
        if f.talentBuild=="followed" then f.talentBuild="recommendation" end
        f.offset=0
        f.change("legacy",rank)
    end)
    f.legacy:RegisterForClicks("LeftButtonUp","RightButtonUp")
    f.legacy.menuIcon:SetTexture(Q.SpellIcon(1225474) or 132222)
    f.legacy:SetScript("OnEnter",function(self)
        local tip=Q.SuiteUI.beginTooltip(self)
        if not tip then return end
        Q.SuiteUI.tooltipTitle(tip,"Legacy Talented")
        Q.SuiteUI.tooltipRow(tip,"Left click","Preview another rank")
        Q.SuiteUI.tooltipRow(tip,"Right click","Use learned rank")
        tip:Show()
    end)
    f.legacy:SetScript("OnLeave",Q.SuiteUI.hideTooltip)
    f.reference=button(planning,"Role reference",612,150,"reference",function()
        local p=selection(f)
        if p then f.source:SetText(p.build.source); f.source:Show(); f.source:SetFocus(); f.source:HighlightText() end
    end)
    f.source=CreateFrame("EditBox",nil,f,"InputBoxTemplate")
    f.source:SetPoint("TOPLEFT",16,-119); f.source:SetSize(750,22); f.source:SetAutoFocus(false); f.source:Hide()
    f.source:SetScript("OnEscapePressed",function(self) self:ClearFocus(); self:Hide() end)
    controls.hint=label(controls,0,-64,762)
    controls.hint:SetText("Preview level: enter a number and click Set. Live advice always uses your actual talents.")
end

function Q.TalentRows(f)
    local active=Q.ActiveTalentSpec()
    if not f.talentSpec or (active and f.talentLastActive and active~=f.talentLastActive) then
        Q.SelectTalentGuideSpec(f,active or 1)
    end
    if active then f.talentLastActive=active end
    local info=f.read()
    if not info then return {} end
    f.role:SetText(Q.profiles[info.ctx.class][info.recommendation.profileID][1].." • Change role")
    f.role.menuIcon:SetTexture(Q.profileIcon(info.ctx.class,info.recommendation.profileID))
    local rows, p={},selection(f)
    local legacy=p and p.legacy or info.recommendation.legacy
    local manual=info.pref.legacy~=nil
    if f.talentBuild=="followed" and p then manual=not Q.db.talentBuilds[f.talentSpec].autoLegacy end
    f.legacy:SetText(("Talented %d/5 • %s"):format(legacy,manual and "Manual" or "Auto"))
    f.reference:SetEnabled(p~=nil)
    f.source:Hide()
    local followed=Q.FollowedTalentPlan(f.talentSpec)
    local following=p and followed and (p==followed or f.talentBuild=="followed" or
        (p.guide19 and p.class==followed.class and p.build.id==followed.build.id))
    local advice=Q.TalentAdvice()
    if p and p.class==Q.TalentClass() and advice.plan~=p then pcall(Q.ReadTalentAllocation,p) end
    f.status:SetText("Active spec: "..(active or "loading").." | Editing spec "..f.talentSpec.." | "..(followed and followed.build.name or "No build followed"))
    if info.ctx.foreign then f.status:SetText("Planning "..Q.TalentData.classes[info.ctx.class].name.." • Spec "..f.talentSpec) end
    f.next:SetText(info.ctx.foreign and "Previewing another character’s plan." or
        (p and followed and not following and "Preview only. Click Follow to replace this spec's live guide.") or
        f.talentSpec==active and advice.message or "Editing the other spec's guide. Switch specs in game to use its live guidance.")
    -- The full advice is also available on hover (long mismatch lists can exceed the header).
    f.talentControls.follow:SetEnabled(not info.ctx.foreign and p~=nil and p.class==Q.TalentClass())
    f.talentControls.view:SetText(f.talentOrder and "View: point order" or "View: allocation")
    f.talentControls.follow:SetText((following and "Following " or "Follow spec ")..f.talentSpec)
    f.talentControls.stop:SetText("Unfollow spec "..f.talentSpec); f.talentControls.stop:SetEnabled(not info.ctx.foreign and followed~=nil)
    f.talentControls.spec:SetText("Spec: "..f.talentSpec)
    f.talentControls.spec.menuIcon:SetTexture(f.talentSpec==1 and Q.menuIcons.primary or Q.menuIcons.secondary)
    if not f.talentClass then
        local classes = {}
        for class in pairs(Q.TalentData.classes) do classes[#classes + 1] = class end
        table.sort(classes)
        for _, class in ipairs(classes) do
            local key=class; local c=Q.TalentData.classes[class]
            rows[#rows+1]={title=c.name,icon=classIcon(class),status=#c.builds.." builds",detail="Click to browse",action=function() f.talentClass=key; f.offset=0 end}
        end
    elseif not p then
        local c=Q.TalentData.classes[f.talentClass]
        for _, build in ipairs(c and c.builds or {}) do
            local id=build.id
            rows[#rows+1]={title=build.name,icon=Q.BuildIcon(Q.TalentPlan(f.talentClass,id)),status=build.spec,detail="Click for allocation and spending order; Follow spec "..f.talentSpec.." saves this guide.",
                tip="Source: "..build.source,action=function() f.talentBuild=id; f.offset=0 end}
        end
    else
        local level=p.level or f.talentLevel or info.ctx.level or math.min(60,Q.playerLevel())
        local ranks,totals=Q.TalentAllocation(p,level,legacy)
        local points=totals[1]+totals[2]+totals[3]
        if not f.talentControls.level:HasFocus() then f.talentControls.level:SetText(tostring(level)) end
        rows[#rows+1]={title=p.build.name,icon=Q.BuildIcon(p),status="Level "..level,
            detail=("%d %s • %s"):format(points,points==1 and "point" or "points",table.concat(totals," / ")),
            tip=p.build.source}
        if not info.ctx.foreign and following and f.talentSpec==active then
            rows[#rows+1]={title=advice.state=="respec" and "|cffff8877Respec needed|r" or advice.state=="undo" and "|cffffd46dUndo pending changes|r" or "Live guidance",
                icon=advice.next and Q.TalentIcon(p,advice.next) or Q.BuildIcon(p),status=advice.state,detail=advice.message,tip=advice.message}
        end
        if f.talentOrder then
            local counts={}
            for i,t in ipairs(p.sequence) do
                counts[t[1]]=(counts[t[1]] or 0)+1
                rows[#rows+1]={title=(p.level and "Point "..i or "Level "..(i+9-legacy)).." • "..t[2],icon=Q.TalentIcon(p,t),status=counts[t[1]].."/"..t[4],
                    tip="Final build: "..p.target[t[1]].."/"..t[4].."\n"..p.build.name,
                    detail=p.data.trees[t[3]+1]..(i<=points and " | Included in preview" or " | Later point")}
            end
        else
            for _, t in ipairs(p.data.talents) do
                if (p.target[t[1]] or 0)>0 then
                    rows[#rows+1]={title=t[2],icon=Q.TalentIcon(p,t),status=(ranks[t[1]] or 0).."/"..t[4],
                        tip="Final build: "..p.target[t[1]].."/"..t[4].."\n"..p.build.name,
                        detail=p.data.trees[t[3]+1].." | Final build: "..p.target[t[1]].."/"..t[4]}
                end
            end
        end
    end
    f.talentControls.hint:SetText(p and p.class~=Q.TalentClass() and "Browsing another class. Choose your character's class to follow a build." or
        "Follow at your character level to advance on level-up. Set another level to follow a fixed target.")
    return rows
end

local function clearTalentMarks()
    for target,border in pairs(Q.talentBorders or {}) do
        border:Hide(); target.fsbTalentTip=nil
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
    local tip=target.fsbTalentTip
    if not tip or not GameTooltip or not GameTooltip:IsOwned(target) then return end
    -- Talent buttons are pooled; reject metadata for a recycled node.
    if target.GetNodeID and target:GetNodeID()~=tip.nodeID then return end
    Q.SuiteUI.tooltipRow(GameTooltip, tip.build, "Final rank  "..tip.rank.."/"..tip.maximum)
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
    overlay.icon:SetTexture(advice.next and Q.TalentIcon(advice.plan,advice.next) or Q.BuildIcon(advice.plan))
    overlay.title:SetText("Forever Set Builder - Spec "..(Q.ActiveTalentSpec() or "?").." - "..advice.plan.build.name)
    overlay.text:SetText(advice.message)
    overlay.text:SetTextColor(advice.state=="respec" and 1 or .85,advice.state=="respec" and .45 or .95,.75)
    overlay.tip=advice.plan.build.name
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
                target.fsbTalentTip={nodeID=node.ID,build=advice.plan.build.name,rank=rank,maximum=advice.plan.byCode[code][4]}
                -- Runs after every native rebuild, including asynchronous spell loading.
                if not target.fsbTooltipHooked and target.SetTooltipInternal then
                    hooksecurefunc(target,"SetTooltipInternal",appendTalentTip); target.fsbTooltipHooked=true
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
    Q.SuiteUI.surface(overlay)
    overlay.icon=Q.SuiteUI.icon(overlay,nil,24,10,-7)
    overlay.title=label(overlay,41,-9,549,"GameFontNormal")
    overlay.text=label(overlay,10,-35,580); overlay.text:SetWordWrap(true); overlay.text:SetHeight(48)
    overlay:EnableMouse(true)
    overlay:SetScript("OnEnter",function(self)
        local tip=Q.SuiteUI.beginTooltip(self)
        if not tip then return end
        Q.SuiteUI.tooltipTitle(tip,self.tip)
        Q.SuiteUI.tooltipRow(tip,"Blue outline","Next talent point")
        Q.SuiteUI.tooltipRow(tip,"Red outline","Remaining planned ranks")
        tip:Show()
    end)
    overlay:SetScript("OnLeave",Q.SuiteUI.hideTooltip)
    local elapsed = 0
    native:HookScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < .5 then return end
        elapsed = 0
        if overlay:IsShown() or Q.FollowedTalentPlan() then Q.RefreshTalentOverlay() end
    end)
    native:HookScript("OnShow",Q.RefreshTalentOverlay)
    native:HookScript("OnHide",function() overlay:Hide(); clearTalentMarks() end)
    overlay:Hide()
end

function Q.RefreshGuide()
    local f = Q.guideFrame
    if not f or not f:IsVisible() then return end
    local entries = Q.TalentRows(f)
    local count = #f.rows
    local pages = math.max(1, math.ceil(#entries / count))
    f.offset = math.max(0, math.min(f.offset, (pages - 1) * count))
    for i, row in ipairs(f.rows) do
        local entry = entries[f.offset + i]
        row.entry = entry
        row:SetShown(entry ~= nil)
        if entry then
            row.icon:SetTexture(entry.icon)
            row.name:SetText(entry.title)
            row.rank:SetText(entry.status)
            row.detail:SetText(entry.detail)
        end
    end
    f.previous:SetEnabled(f.offset > 0)
    f.nextPage:SetEnabled(f.offset + count < #entries)
    f.page:SetText(("Page %d of %d"):format(math.floor(f.offset / count) + 1, pages))
end

function Q.CreateGuide(parent,read,change)
    local f=CreateFrame("Frame",nil,parent)
    Q.guideFrame=f
    f.read,f.change=read,change
    f:SetSize(786,444); f:SetPoint("TOPLEFT",parent,"TOPLEFT",0,-47)
    f:Hide()
    f.status=label(f,12,-2,762,"GameFontNormal")
    f.next=label(f,12,-25,762)
    f.next:SetHeight(30); f.next:SetWordWrap(true)
    Q.CreateTalentControls(f)
    label(f, 54, -147, 262, "GameFontNormal"):SetText("Build / talent")
    label(f, 322, -147, 114, "GameFontNormal"):SetText("Rank / status")
    label(f, 444, -147, 319, "GameFontNormal"):SetText("Details")
    f.rows, f.offset = {}, 0
    for i = 1, 7 do
        local row = CreateFrame("Button", nil, f, "BackdropTemplate")
        row:SetSize(762, 33); row:SetPoint("TOPLEFT", 12, -168 - (i - 1) * 35)
        Q.SuiteUI.surface(row, i % 2 == 0 and "stripe" or "row")
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetPoint("LEFT", 6, 0); row.icon:SetSize(26, 26); row.icon:SetTexCoord(.07, .93, .07, .93)
        row.name = label(row, 42, -3, 262); row.rank = label(row, 310, -3, 114)
        row.detail = label(row, 432, -3, 321)
        row.name:SetHeight(29); row.detail:SetHeight(29)
        row:SetScript("OnClick", function()
            if row.entry and row.entry.action then row.entry.action(); Q.RefreshGuide() end
        end)
        row:SetScript("OnEnter", function(self)
            if not self.entry then return end
            local tip=Q.SuiteUI.beginTooltip(self)
            if not tip then return end
            Q.SuiteUI.tooltipTitle(tip,self.entry.title,self.entry.icon)
            Q.SuiteUI.tooltipBody(tip,self.entry.tip or self.entry.detail)
            tip:Show()
        end)
        row:SetScript("OnLeave", Q.SuiteUI.hideTooltip)
        f.rows[i] = row
    end
    local footer = CreateFrame("Frame", nil, f)
    footer:SetPoint("TOPLEFT", 12, -419); footer:SetSize(762, 25)
    local function turn(delta) f.offset = f.offset + delta * #f.rows; Q.RefreshGuide() end
    f.previous = button(footer, "Previous", 0, 100,"previous", function() turn(-1) end)
    f.nextPage = button(footer, "Next page", 108, 100,"next", function() turn(1) end)
    f.page = label(footer, 225, -7, 225)
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta) turn(delta > 0 and -1 or 1) end)
    return f
end

-- Both addons' saved variables are available by PLAYER_LOGIN. Keep the old
-- data intact and never import it twice after a player unfollows a guide.
function Q.InitTalentGuide(db, old)
    Q.db = db
    if type(old) == "table" and not db.questGuidesImported then
        db.talentBuilds = type(db.talentBuilds) == "table" and db.talentBuilds or {}
        for spec = 1, 2 do
            local entry = type(old.talentBuilds) == "table" and old.talentBuilds[spec]
            if type(entry) == "table" and not db.talentBuilds[spec] and Q.TalentPlan(entry.class, entry.id) then
                db.talentBuilds[spec] = {class = entry.class, id = entry.id}
            end
        end
        local legacy = old.talentBuild
        if type(legacy) == "table" and not db.talentBuild and Q.TalentPlan(legacy.class, legacy.id) then
            db.talentBuild = {class = legacy.class, id = legacy.id}
        end
        db.questGuidesImported = true
    end
    Q.FollowedTalentPlan()
    Q.HookTalentWindow()
end

local events = CreateFrame("Frame", "ForeverSetBuilderTalentEvents")
for _, event in ipairs({"ADDON_LOADED", "PLAYER_LEVEL_UP", "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED",
    "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_SPECIALIZATION_CHANGED"}) do events:RegisterEvent(event) end
events:SetScript("OnEvent", function(_, event, value)
    if event=="PLAYER_LEVEL_UP" then Q.lastLevelUp=tonumber(value) end
    if not Q.db then return end
    if event == "ADDON_LOADED" then Q.HookTalentWindow() end
    Q.RefreshTalentOverlay()
    Q.RefreshGuide()
end)

ForeverSetBuilder_OpenTalentGuide = Q.OpenTalents
