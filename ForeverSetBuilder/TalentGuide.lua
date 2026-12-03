local _, Q = ...
local function label(parent, x, y, width, font)
    local text=parent:CreateFontString(nil,"OVERLAY",font or "GameFontHighlightSmall")
    text:SetPoint("TOPLEFT",x,y); text:SetWidth(width); text:SetJustifyH("LEFT"); return text
end
local function button(parent,text,x,width,fn)
    local b=CreateFrame("Button",nil,parent,"UIPanelButtonTemplate")
    b:SetPoint("TOPLEFT",x,0); b:SetSize(width,25); b:SetText(text); b:SetScript("OnClick",fn); return b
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

function Q.TalentIcon(plan,talent)
    return Q.talentIcons[plan.class..":"..talent[1]] or Q.SpellIcon(talent[2]) or classIcon(plan.class)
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
    return Q.TalentPlan(f.talentClass,f.talentBuild)
end

function Q.SelectTalentGuideSpec(f,spec)
    f.talentSpec,f.offset=spec,0
    local plan=Q.FollowedTalentPlan(spec)
    f.talentClass=Q.TalentClass() or "MAGE"
    f.talentBuild=plan and plan.build.id or nil
end

function Q.OpenTalents()
    if not Q.guideFrame then Q.CreateGuide() end
    local f=Q.guideFrame
    f.offset=0
    if not f.talentClass then f.talentClass=Q.TalentClass() or "MAGE" end
    f:Show(); Q.RefreshGuide()
end

function Q.CreateTalentControls(f)
    local controls=CreateFrame("Frame",nil,f)
    controls:SetPoint("TOPLEFT",18,-105); controls:SetSize(804,60); f.talentControls=controls
    button(controls,"Classes / builds",0,125,function() f.talentBuild=nil; f.talentClass=nil; f.offset=0; Q.RefreshGuide() end)
    controls.follow=button(controls,"Follow spec 1",133,125,function()
        local p=selection(f)
        if p and Q.FollowTalentBuild(p.class,p.build.id,f.talentSpec) then Q.RefreshGuide(); Q.RefreshTalentOverlay() end
    end)
    controls.stop=button(controls,"Unfollow spec 1",266,125,function() Q.StopFollowingTalentBuild(f.talentSpec); Q.RefreshGuide(); Q.RefreshTalentOverlay() end)
    controls.view=button(controls,"View: allocation",399,145,function(self)
        f.talentOrder=not f.talentOrder; f.offset=0
        self:SetText(f.talentOrder and "View: point order" or "View: allocation"); Q.RefreshGuide()
    end)
    controls.level=CreateFrame("EditBox",nil,controls,"InputBoxTemplate")
    controls.level:SetPoint("TOPLEFT",600,-1); controls.level:SetSize(45,24); controls.level:SetAutoFocus(false); controls.level:SetMaxLetters(2)
    controls.level:SetText(tostring(math.min(60,UnitLevel("player"))))
    label(controls,554,-7,42):SetText("Level:")
    local function levelChanged(self)
        f.talentLevel=math.max(1,math.min(60,math.floor(tonumber(self:GetText()) or UnitLevel("player"))))
        self:SetText(tostring(f.talentLevel)); self:ClearFocus(); f.offset=0; Q.RefreshGuide()
    end
    controls.level:SetScript("OnEnterPressed",levelChanged)
    controls.level:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
    button(controls,"Set",657,55,function() levelChanged(controls.level) end)
    controls.spec=button(controls,"Spec: 1",724,80,function()
        Q.SelectTalentGuideSpec(f,f.talentSpec==1 and 2 or 1); Q.RefreshGuide()
    end)
    controls.hint=label(controls,0,-36,804)
    controls.hint:SetText("Preview level: enter a number and click Set. Live advice always uses your actual talents.")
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
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Forever Set Builder - "..tip.build, .88,.73,.44, true)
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
    overlay.title:SetText("Forever Set Builder - Spec "..(Q.ActiveTalentSpec() or "?").." - "..advice.plan.build.name)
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
    overlay.title=label(overlay,10,-9,580,"GameFontNormal")
    overlay.text=label(overlay,10,-29,580); overlay.text:SetWordWrap(true); overlay.text:SetHeight(48)
    overlay:EnableMouse(true)
    overlay:SetScript("OnEnter",function(self) GameTooltip:SetOwner(self,"ANCHOR_RIGHT"); GameTooltip:SetText(self.tip or "",1,1,1,1,true); GameTooltip:Show() end)
    overlay:SetScript("OnLeave",function() GameTooltip:Hide() end)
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
    if not f or not f:IsShown() then return end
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

function Q.CreateGuide()
    local f = CreateFrame("Frame", "ForeverSetBuilderTalentGuide", UIParent, "BackdropTemplate")
    Q.guideFrame = f
    f:Hide(); f:SetSize(840, 540); f:SetPoint("CENTER"); f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true); f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetScript("OnShow", function()
        f:SetScale(math.min(1, UIParent:GetWidth() / 860, UIParent:GetHeight() / 560))
    end)
    Q.SuiteUI.surface(f)
    Q.SuiteUI.heading(f, "Forever Set Builder / Live talent guide", root .. "INV_Chest_Plate04")
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -3, -3); close:SetScript("OnClick", function() f:Hide() end)
    table.insert(UISpecialFrames, "ForeverSetBuilderTalentGuide")
    f.status = label(f, 18, -48, 804, "GameFontNormal")
    f.next = label(f, 18, -70, 804)
    f.next:SetHeight(30); f.next:SetWordWrap(true)
    Q.CreateTalentControls(f)
    label(f, 62, -173, 280, "GameFontNormal"):SetText("Build / talent")
    label(f, 350, -173, 130, "GameFontNormal"):SetText("Rank / status")
    label(f, 487, -173, 320, "GameFontNormal"):SetText("Details")
    f.rows, f.offset = {}, 0
    for i = 1, 7 do
        local row = CreateFrame("Button", nil, f, "BackdropTemplate")
        row:SetSize(804, 41); row:SetPoint("TOPLEFT", 18, -194 - (i - 1) * 43)
        Q.SuiteUI.surface(row, i % 2 == 0 and "stripe" or "row")
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetPoint("LEFT", 6, 0); row.icon:SetSize(26, 26); row.icon:SetTexCoord(.07, .93, .07, .93)
        row.name = label(row, 42, -5, 278); row.rank = label(row, 332, -5, 130)
        row.detail = label(row, 469, -5, 325)
        row.name:SetHeight(33); row.detail:SetHeight(33)
        row:SetScript("OnClick", function()
            if row.entry and row.entry.action then row.entry.action(); Q.RefreshGuide() end
        end)
        row:SetScript("OnEnter", function(self)
            if not self.entry then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self.entry.tip or self.entry.detail or self.entry.title, 1, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        f.rows[i] = row
    end
    local footer = CreateFrame("Frame", nil, f)
    footer:SetPoint("TOPLEFT", 18, -502); footer:SetSize(804, 25)
    local function turn(delta) f.offset = f.offset + delta * #f.rows; Q.RefreshGuide() end
    f.previous = button(footer, "Previous", 0, 100, function() turn(-1) end)
    f.nextPage = button(footer, "Next page", 108, 100, function() turn(1) end)
    f.page = label(footer, 225, -7, 225)
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta) turn(delta > 0 and -1 or 1) end)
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
events:SetScript("OnEvent", function(_, event)
    if not Q.db then return end
    if event == "ADDON_LOADED" then Q.HookTalentWindow() end
    Q.RefreshTalentOverlay()
    Q.RefreshGuide()
end)

ForeverSetBuilder_OpenTalentGuide = Q.OpenTalents
