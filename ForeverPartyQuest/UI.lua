local _, Q = ...
local colors = {pickup = "|cff78baff", objective = "|cffffd46d", turnin = "|cff65d9bc", share = "|cffd5a2ff"}
local labels = {pickup = "PICK UP", objective = "COMPLETE", turnin = "TURN IN", share = "SHARE"}
local function safe(text) return (tostring(text or ""):gsub("|", "||")) end
local function label(parent, text, x, y, width, font)
    local f = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    f:SetPoint("TOPLEFT", x, y); f:SetWidth(width); f:SetJustifyH("LEFT"); f:SetWordWrap(false); f:SetText(text)
    return f
end
local function button(parent, text, x, y, width, callback)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 25); b:SetPoint("TOPLEFT", x, y); b:SetText(text); b:SetScript("OnClick", callback)
    return b
end

local function tabButton(parent,text,x,width,callback,icon)
    local b=CreateFrame("Button",nil,parent,"BackdropTemplate")
    b:SetPoint("TOPLEFT",x,-38); b:SetSize(width,26)
    b.icon=b:CreateTexture(nil,"ARTWORK"); b.icon:SetSize(16,16); b.icon:SetPoint("LEFT",5,0); b.icon:SetTexture(icon)
    b.caption=label(b,text,25,-7,width-29,"GameFontHighlightSmall"); b.caption:SetJustifyH("CENTER")
    b:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8",edgeFile="Interface\\Buttons\\WHITE8X8",edgeSize=1})
    b.SetSelected=function(self,selected)
        self.selected=selected
        self:SetBackdropColor(selected and .19 or .07,selected and .16 or .08,selected and .10 or .09,1)
        self:SetBackdropBorderColor(selected and .88 or .25,selected and .73 or .25,selected and .44 or .25,1)
        self.caption:SetTextColor(selected and .88 or .67,selected and .73 or .71,selected and .44 or .75)
    end
    b:SetScript("OnClick",callback); b:SetSelected(false); return b
end

local function instanceTab(f) return f and (f.tab=="dungeons" or f.tab=="raids") end

function Q.BackToInstances()
    local f=Q.frame
    Q.selectedDungeon,Q.selectedDungeonQuest=nil,nil
    Q.instanceMessage=nil
    Q.publish=true
    if f then f.offset=f.catalogOffsets and f.catalogOffsets[f.tab] or 0; Q.RefreshUI() end
end

function Q.Navigate(task)
    if Q.NextShare() then Q.Say("Finish or defer the share queue before travelling."); return end
    if not task or not task.point then Q.Say("Select a route stop with a known location."); return end
    if task.kind == "pickup" then
        local members, needed = Q.Members(), false
        for _,name in ipairs(task.members) do
            if Q.MemberCanTake(task.id,name,members[name]) then needed = true; break end
        end
        if not needed then
            Q.publish,Q.dirty,Q.scanDirty = true,true,true
            Q.Say("This pickup is no longer available to a synced party member. Refreshing the route.")
            return false
        end
    end
    local p = task.point
    local title = labels[task.kind] .. ": " .. task.title
    if TomTom and TomTom.AddWaypoint then
        if Q.waypoint and TomTom.RemoveWaypoint then TomTom:RemoveWaypoint(Q.waypoint) end
        Q.waypoint = TomTom:AddWaypoint(p.map, p.x, p.y, {title = title, persistent = false,
            minimap = true, world = true, crazy = true, arrivaldistance = 15})
    elseif C_Map.SetUserWaypoint and UiMapPoint then
        C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(p.map, p.x, p.y))
        if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
    else Q.Say(title .. string.format(" at %.1f, %.1f", p.x * 100, p.y * 100)) end
    Q.navigatedKey = task.key
    Q.dungeonNavigation = task.dungeon and task or nil
    return true
end

local function selected()
    if Q.frame and Q.frame.tab == "talents" then return end
    if instanceTab(Q.frame) then
        return Q.selectedDungeonQuest and Q.DungeonTask(Q.selectedDungeonQuest)
    end
    for _, task in ipairs(Q.route) do if task.key == Q.selected then return task end end
    return Q.route[1]
end

function Q.OpenDungeons(kind)
    if not Q.frame then Q.CreateUI() end
    Q.frame.tab = kind=="raids" and "raids" or "dungeons"
    if Q.frame.showUnavailable==nil then Q.frame.showUnavailable=false end
    Q.BackToInstances()
    Q.frame:Show(); Q.StartDungeonIndex(); Q.RefreshUI()
end

function Q.Toggle()
    if not Q.frame then Q.CreateUI() end
    Q.frame:SetShown(not Q.frame:IsShown())
    if Q.frame:IsShown() then Q.RefreshUI() end
end

function Q.PositionMinimapButton()
    local b=Q.minimapButton
    if not b then return end
    local x,y=Q.db.minimapX,Q.db.minimapY
    if type(x)~="number" or type(y)~="number" or x~=x or y~=y or math.abs(x)>1 or math.abs(y)>1 then x,y=-1,-1 end
    local length=math.sqrt(x*x+y*y)
    if length<.001 then x,y,length=-1,-1,math.sqrt(2) end
    x,y=x/length,y/length
    b:ClearAllPoints()
    b:SetPoint("CENTER",Minimap,"CENTER",x*(Minimap:GetWidth()/2+6),y*(Minimap:GetHeight()/2+6))
end

function Q.CreateMinimapButton()
    if Q.minimapButton or not Minimap then return end
    local b=CreateFrame("Button","ForeverPartyQuestMinimapButton",Minimap)
    Q.minimapButton=b
    b:SetSize(31,31); b:SetFrameLevel(Minimap:GetFrameLevel()+8)
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    -- Match Forever Profit and the standard circular addon launcher artwork.
    b.background=b:CreateTexture(nil,"BACKGROUND")
    b.background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    b.background:SetSize(20,20); b.background:SetPoint("TOPLEFT",7,-5)
    b.icon=b:CreateTexture(nil,"ARTWORK")
    b.icon:SetTexture("Interface\\Icons\\INV_Misc_Map_01")
    b.icon:SetTexCoord(.05,.95,.05,.95)
    b.icon:SetSize(17,17); b.icon:SetPoint("TOPLEFT",7,-6)
    b.border=b:CreateTexture(nil,"OVERLAY")
    b.border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    b.border:SetSize(53,53); b.border:SetPoint("TOPLEFT",0,0)
    b:RegisterForClicks("LeftButtonUp","RightButtonUp"); b:RegisterForDrag("LeftButton")
    b:SetScript("OnClick",function(_,mouse)
        if GetTime()<(b.ignoreClickUntil or 0) then return end
        if mouse=="RightButton" then Q.OpenDungeons() else Q.Toggle() end
    end)
    local function drag()
        local cx,cy=Minimap:GetCenter()
        if not cx or not cy then return end
        local x,y=GetCursorPosition(); local scale=Minimap:GetEffectiveScale()
        x,y=x/scale-cx,y/scale-cy
        local length=math.sqrt(x*x+y*y)
        if length<1 then return end
        Q.db.minimapX,Q.db.minimapY=x/length,y/length
        Q.PositionMinimapButton()
    end
    b:SetScript("OnDragStart",function(self) GameTooltip:Hide(); self:SetScript("OnUpdate",drag) end)
    b:SetScript("OnDragStop",function(self)
        drag(); self:SetScript("OnUpdate",nil); self.ignoreClickUntil=GetTime()+.15
    end)
    b:SetScript("OnHide",function(self) self:SetScript("OnUpdate",nil) end)
    b:SetScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_LEFT")
        GameTooltip:SetText("Forever Party Quest\nLeft click: open / close addon\nRight click: dungeon quests\nDrag: move around minimap\nUse the Talents tab for your build guide.",1,1,1,1,true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave",function() GameTooltip:Hide() end)
    Minimap:HookScript("OnSizeChanged",Q.PositionMinimapButton)
    Q.PositionMinimapButton()
end

function Q.CreateUI()
    local f = CreateFrame("Frame", "ForeverPartyQuestFrame", UIParent, "BackdropTemplate")
    Q.frame = f
    f:SetSize(840, 620); f:SetPoint("CENTER"); f:SetClampedToScreen(true); f:SetFrameStrata("DIALOG")
    f:SetScale(math.min(1, UIParent:GetWidth() / 880, UIParent:GetHeight() / 660))
    f:SetBackdrop({bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1})
    f:SetBackdropColor(.045,.055,.065,1); f:SetBackdropBorderColor(.30,.27,.20,1)
    f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f.logo=f:CreateTexture(nil,"ARTWORK"); f.logo:SetSize(20,20); f.logo:SetPoint("TOPLEFT",18,-8); f.logo:SetTexture(Q.icons.route)
    label(f, "|cffe0ba70FOREVER PARTY QUEST|r", 45, -13, 573, "GameFontNormal")
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", -4, -4)
    f.status = label(f, "Connecting to quest data...", 18, -81, 804)
    f.next = label(f, "", 18, -105, 804, "GameFontNormal")
    f.share = button(f, "Share next", 18, -138, 110, function()
        local task = Q.NextShare()
        if task and task.owner ~= Q.me then Q.Say("Waiting for " .. task.owner .. " to share; they can use /fpq share.")
        elseif task then Q.Share(task, true)
        else Q.Say("No unoffered eligible shares. /fpq retry resets your share attempts.") end
    end)
    f.navigate = button(f, "Navigate", 136, -138, 140, function() Q.Navigate(selected()) end)
    f.defer = button(f, "Defer 10 min", 284, -138, 120, function()
        local task = Q.NextShare() or selected()
        if task then Q.Defer(task.key); Q.Replan() end
    end)
    f.sync = button(f, "Sync / rescan", 668, -138, 150, function()
        Q.RefreshRoster()
        Q.publish, Q.scanDirty, Q.dirty = true, true, true
        if instanceTab(f) then Q.RebuildDungeonIndex() end
    end)
    f.restore = button(f, "Restore stops", 412, -138, 130, function() Q.deferred = {}; Q.dirty = true end)
    f.shareAll = button(f,"Share all",550,-138,110,function()
        if Q.shareAllQueue then Q.StopShareAll(); Q.Say("Share all stopped.") else Q.StartShareAll() end
        Q.RefreshUI()
    end)
    f.shareAll:SetScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_RIGHT")
        GameTooltip:SetText("Share all your shareable quests with the party, one at a time. Works with auto-share off. The game checks recipients' eligibility and range.",1,1,1,1,true)
        GameTooltip:Show()
    end)
    f.shareAll:SetScript("OnLeave",function() GameTooltip:Hide() end)
    f.dungeonBack = button(f, "Back to dungeons", 18, -138, 135, Q.BackToInstances)
    f.dungeonFilter = button(f, "Show unavailable", 161, -138, 145, function()
        f.showUnavailable=not f.showUnavailable; f.offset=0; Q.RefreshUI()
    end)
    f.auto = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    f.auto:SetPoint("TOPLEFT", 14, -168); f.auto:SetSize(26, 26)
    f.autoLabel = label(f, "Auto-share eligible quests", 44, -175, 245)
    f.auto:SetScript("OnClick", function(self) Q.db.autoShare = self:GetChecked() == true; Q.publish = true end)
    f.batch = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    f.batch:SetPoint("TOPLEFT", 310, -168); f.batch:SetSize(26, 26)
    f.batchLabel = label(f, "Finish objectives before turn-ins (leader)", 340, -175, 440)
    f.batch:SetScript("OnClick", function(self) Q.db.batch = self:GetChecked() == true; Q.publish, Q.dirty = true, true end)
    f.browserNote=label(f,"",18,-175,804,"GameFontHighlightSmall")
    f.tab, f.offset, f.showUnavailable = "route", 0, false
    f.tabs={}
    for i, tab in ipairs({{"route", "Group route"}, {"group", "Party status"}, {"warnings", "Needs attention"}, {"dungeons","Dungeons"}, {"raids","Raids"}, {"talents","Talents"}}) do
        f.tabs[tab[1]]=tabButton(f, tab[2], 18 + (i - 1) * 134, 130, function()
            if tab[1]=="dungeons" or tab[1]=="raids" then Q.OpenDungeons(tab[1])
            elseif tab[1]=="talents" then Q.OpenTalents()
            else f.tab, f.offset = tab[1], 0; Q.RefreshUI() end
        end,Q.icons[tab[1]])
    end
    f.columnName=label(f,"QUEST / STOP",62,-210,282,"GameFontNormal")
    f.columnState=label(f,"STATUS",358,-210,120,"GameFontNormal")
    f.columnDetail=label(f,"DETAILS",492,-210,326,"GameFontNormal")
    f.rows = {}
    for i = 1, 7 do
        local row = CreateFrame("Button", nil, f,"BackdropTemplate")
        row:SetPoint("TOPLEFT", 18, -233 - (i - 1) * 47); row:SetSize(804, 45)
        row:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8"})
        row:SetBackdropColor(i%2==0 and .065 or .085,.075,.085,1)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        row.icon=row:CreateTexture(nil,"ARTWORK"); row.icon:SetSize(28,28); row.icon:SetPoint("TOPLEFT",6,-8)
        row.icon:SetTexCoord(.07,.93,.07,.93)
        row.title = label(row, "", 44, -6, 282,"GameFontHighlightSmall")
        row.state = label(row,"",340,-6,122,"GameFontHighlightSmall")
        row.detail = label(row, "", 474, -6, 324, "GameFontHighlightSmall")
        row.title:SetWordWrap(true); row.title:SetHeight(34)
        row.detail:SetWordWrap(true); row.detail:SetHeight(34)
        row:SetScript("OnClick", function(self)
            if self.action then self.action(); Q.RefreshUI()
            elseif self.task then Q.selected = self.task.key; Q.RefreshUI() end
        end)
        row:SetScript("OnEnter", function(self)
            if self.tip then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText(self.tip, 1, 1, 1, 1, true); GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function() GameTooltip:Hide() end)
        f.rows[i] = row
    end
    f.previous=button(f, "Previous", 18, -577, 100, function()
        if f.offset==0 and instanceTab(f) and Q.selectedDungeon then Q.BackToInstances()
        else f.offset = math.max(0, f.offset - 7); Q.RefreshUI() end
    end)
    f.nextPage=button(f, "Next page", 126, -577, 100, function() f.offset=f.offset+7; Q.RefreshUI() end)
    f.footer = label(f, "", 242, -584, 576, "GameFontHighlightSmall")
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
        f.offset = math.max(0, math.min(math.max(0, (f.total or 1) - 1), f.offset - delta * 3)); Q.RefreshUI()
    end)
    table.insert(UISpecialFrames, "ForeverPartyQuestFrame")
    Q.CreateTalentControls(f)
    f:Hide()
end

function Q.RefreshUI()
    local f = Q.frame
    if not f or not f:IsShown() then return end
    local map = Q.Position()
    local info = map > 0 and C_Map.GetMapInfo(map)
    f.status:SetText(safe(info and info.name or "Unknown zone") .. "  |  " .. #Q.route .. " stops  |  " ..
        (Q.batch and "Turn-ins last" or "Turn-ins mixed") .. (Q.scanning and "  |  Scanning quests..." or ""))
    local share = Q.NextShare()
    local task = selected()
    if Q.shareAllQueue then
        f.next:SetText("SHARE ALL: "..Q.shareAllSent.." / "..Q.shareAllTotal.." offered"..
            (InCombatLockdown() and " | Paused during combat" or " | Waiting between offers; Stop all cancels the queue."))
    elseif share then
        f.next:SetText("SHARE FIRST: " .. safe(share.title) .. " - " .. safe(share.owner) .. " (" .. Q.ShareState(share) .. ")")
    elseif task then f.next:SetText(labels[task.kind] .. ": " .. safe(task.title))
    else f.next:SetText("No mapped stops here. Check Party status and Needs attention.") end
    f.auto:SetChecked(Q.db.autoShare); f.batch:SetChecked(Q.batch)
    f.batch:SetEnabled(Q.leader == Q.me)
    f.navigate:SetEnabled(not share and task ~= nil)
    f.share:SetEnabled(not Q.shareAllQueue and share ~= nil and Q.ShareState(share) == "ready")
    f.defer:SetEnabled(not Q.shareAllQueue)
    f.shareAll:SetText(Q.shareAllQueue and "Stop all" or "Share all")
    f.shareAll:SetEnabled(Q.shareAllQueue~=nil or (not Q.raid and GetNumSubgroupMembers()>0))
    local rows = {}
    local dungeonTab = instanceTab(f)
    local talentTab = f.tab=="talents"
    for key,tab in pairs(f.tabs) do tab:SetSelected(key==f.tab) end
    f.columnName:SetText(dungeonTab and (Q.selectedDungeon and "QUEST" or "INSTANCE") or f.tab=="group" and "PARTY MEMBER" or talentTab and "BUILD / TALENT" or "QUEST / STOP")
    f.columnState:SetText(dungeonTab and (Q.selectedDungeon and "AVAILABILITY" or "REC. LEVEL") or talentTab and "RANK / STATUS" or "STATUS")
    f.columnDetail:SetText(dungeonTab and "REQUIREMENTS / PARTY" or "DETAILS")
    for _,control in ipairs({f.auto,f.batch,f.autoLabel,f.batchLabel}) do control:SetShown(f.tab=="route") end
    f.sync:SetShown(not talentTab)
    f.share:SetShown(f.tab=="route" or dungeonTab); f.navigate:SetShown(f.tab=="route" or dungeonTab)
    f.shareAll:SetShown(f.tab=="route" or dungeonTab)
    f.shareAll:ClearAllPoints(); f.shareAll:SetPoint("TOPLEFT",dungeonTab and 589 or 550,-138); f.shareAll:SetWidth(dungeonTab and 71 or 110)
    f.share:ClearAllPoints(); f.share:SetPoint("TOPLEFT",dungeonTab and 471 or 18,-138)
    f.navigate:ClearAllPoints(); f.navigate:SetPoint("TOPLEFT",dungeonTab and 318 or 136,-138)
    f.browserNote:SetShown(dungeonTab)
    f.browserNote:SetText(Q.selectedDungeon and (f.showUnavailable and "All known quests shown, including prerequisites. Hover a row for full details." or "Showing party pickups and in-log quests only. Use Show unavailable to see other quests and requirements.") or
        (f.showUnavailable and "All instances shown. Hide unavailable to show only instances with party pickups or in-log quests." or
        "Only instances with party pickups or in-log quests are shown. Show unavailable reveals the full catalog."))
    if dungeonTab and Q.raid then f.browserNote:SetText("Raid group: showing your character's eligibility. Party quest syncing is paused while in a raid.") end
    f.talentControls:SetShown(talentTab)
    f.defer:SetShown(f.tab=="route"); f.restore:SetShown(f.tab=="route")
    f.dungeonBack:SetShown(dungeonTab); f.dungeonFilter:SetShown(dungeonTab)
    f.dungeonBack:SetText(f.tab=="raids" and "Back to raids" or "Back to dungeons")
    f.dungeonBack:SetEnabled(Q.selectedDungeon~=nil)
    f.dungeonFilter:SetEnabled(true)
    f.dungeonFilter:SetText(f.showUnavailable and "Hide unavailable" or "Show unavailable")
    if talentTab then
        rows=Q.TalentRows(f)
    elseif dungeonTab then
        if not Q.dungeonError then Q.StartDungeonIndex() else Q.LoadDungeonCatalog() end
        local dungeon=Q.dungeons and Q.dungeons[Q.selectedDungeon]
        f.status:SetText((f.tab=="raids" and "Raids" or "Dungeons") .. (dungeon and (" / "..safe(dungeon.name)) or " / Select an instance"))
        if not share then
            local progress=Q.dungeonScanProgress
            f.next:SetText(Q.instanceMessage and safe(Q.instanceMessage) or task and safe(task.text) or Q.dungeonScan and
                ("Indexing quests"..(progress and (": "..progress.done.." / "..progress.total) or "...") ) or
                dungeon and (Q.DungeonQuestCount(dungeon.id).." quests and prerequisites recorded | Click an attainable quest for pickup directions.") or "Choose an instance to view quests and pickup requirements.")
        end
        if Q.dungeonError then
            rows[#rows+1]={title="Dungeon data error - click Sync / rescan to retry.",detail=safe(Q.dungeonError),tip=safe(Q.dungeonError)}
        end
        if Q.dungeonIssues and #Q.dungeonIssues>0 then
            rows[#rows+1]={title="Some quest records could not be indexed",status="DATA WARNING",detail=#Q.dungeonIssues.." records need attention. Hover for details.",tip=table.concat(Q.dungeonIssues,"\n")}
        end
        if not dungeon then
            Q.RefreshInstanceLevels()
            Q.RefreshInstanceIcons()
            local catalog={}
            for _, d in pairs(Q.dungeons or {}) do if d.kind==f.tab then catalog[#catalog+1]=d end end
            table.sort(catalog,Q.InstanceLevelLess)
            local shown=0
            for _, d in ipairs(catalog) do
                local id=d.id
                local count=f.showUnavailable and Q.DungeonQuestCount(id) or #Q.DungeonQuestGroups(id,false)
                if f.showUnavailable or (Q.dungeonIndexReady and count>0) then
                    shown=shown+1
                    local fit,tip,color=Q.InstancePartyLevels(d)
                    local levelLabel=Q.InstanceLevelLabel(d)
                    rows[#rows+1]={title=safe(d.name),icon=Q.InstanceIcon(d),status=color and (color..levelLabel.."|r") or levelLabel,
                        detail=(Q.dungeonIndexReady and (count.." quests | ") or "Indexing | ")..fit,tip=safe(tip),
                        action=function() Q.SelectDungeon(id) end}
                end
            end
            if not Q.dungeons then
                rows[#rows+1]={title="Waiting for the instance catalog.",detail="Enable Questie and QuestieDB; use Sync / rescan after they finish loading."}
            elseif not Q.dungeonIndexReady and not f.showUnavailable then
                rows[#rows+1]={title="Checking instance quests...",detail="The list will update when indexing and party eligibility checks finish."}
            elseif shown==0 then
                rows[#rows+1]={title=f.showUnavailable and "No instances recorded in this catalog" or "No instances with available or in-log party quests",
                    detail="Use Show unavailable to browse all instances. Waiting for party sync may reveal more quests."}
            end
        elseif not Q.dungeonIndexReady then
            rows[#rows+1]={title="Finding dungeon quests and their pickup sources...",detail="The scan runs in small batches outside combat."}
        else
            local entries=Q.DungeonQuestGroups(dungeon.id,f.showUnavailable)
            for _, group in ipairs(entries) do
                local e=group.entry
                local id=e.id
                local ready=#e.ready>0 and ("Can pick up: "..table.concat(e.ready,", ")) or ""
                local owned=#e.owned>0 and ("In log: "..table.concat(e.owned,", ")) or ""
                local unknown=#e.unknown>0 and ("Waiting for eligibility from: "..table.concat(e.unknown,", ")) or ""
                local status=({pickup="|cff78baffPick up|r",owned="|cff65d9bcIn log|r",locked="|cffaaaaaaUnavailable|r",completed="|cffaaaaaaCompleted|r"})[e.state]
                local note=(e.level and ("Level "..e.level.." | ") or "")..e.relation.." | "..(ready~="" and ready or owned~="" and owned or e.reason or "")
                local variants=""
                if #group.variants>1 then
                    variants="\nVersions grouped under this quest:"
                    for _,variant in ipairs(group.variants) do
                        local info=#variant.ready>0 and ("Can pick up: "..table.concat(variant.ready,", ")) or
                            #variant.owned>0 and ("In log: "..table.concat(variant.owned,", ")) or variant.reason or variant.state
                        variants=variants.."\n#"..variant.id..": "..info
                    end
                end
                rows[#rows+1]={title=safe(e.title),icon=Q.icons[e.state=="owned" and "objective" or "pickup"],status=status,detail=safe(note),
                    tip=safe(e.title.." (#"..id..")\n"..note.."\n"..ready.."\n"..owned.."\n"..unknown.."\n"..(e.reason or "")..variants),
                    action=function() Q.NavigateDungeonQuest(id) end}
            end
            if #entries==0 then
                local count=Q.DungeonQuestCount(dungeon.id)
                rows[#rows+1]={title=count>0 and "No quests match the attainable filter" or "No quest records found for this instance",
                    status=count>0 and "Filtered" or "No data",
                    detail=count>0 and ("Click to show all "..count.." quests and their requirements.") or "Use Back to return. Sync / rescan rebuilds the index; missing provider data cannot be inferred.",
                    action=count>0 and function() f.showUnavailable=true; f.offset=0 end or Q.BackToInstances}
            end
        end
    elseif f.tab == "route" then
        for _, s in ipairs(Q.shares) do
            rows[#rows + 1] = {title = safe(s.title),icon=Q.icons.share,status=colors.share.."Share first|r",
                detail = safe(s.owner) .. " -> " .. safe(table.concat(s.members, ", ")) .. " (" .. Q.ShareState(s) .. ")"}
        end
        for i, t in ipairs(Q.route) do
            local prefix = t.key == (task and task.key) and "> " or ""
            local p = t.point
            rows[#rows + 1] = {title = prefix .. i .. ". " .. safe(t.title),status=colors[t.kind]..labels[t.kind].."|r",
                detail = string.format("%.1f, %.1f  |  ", p.x * 100, p.y * 100) .. safe(table.concat(#t.progress > 0 and t.progress or t.members, ", ")),
                task = t, tip = safe(t.title .. "\n" .. t.text .. "\n" .. table.concat(t.progress, "\n"))}
        end
    elseif f.tab == "group" then
        f.status:SetText("Party connection status | Forever Party Quest " .. Q.version)
        f.next:SetText(Q.networkError or (not Q.providerReady and "Waiting for Questie / QuestieDB on this client.") or
            "Use Sync / rescan on both players if quest data is missing.")
        for _, name in ipairs(Q.Keys(Q.roster)) do
            local s = Q.peers[name]
            local packet = Q.inbox[name]
            local detail = packet and ("Receiving quest data: " .. packet.count .. "/" .. packet.total .. " packets") or
                "In party; no quest data yet. Both players: update the addon, then Sync / rescan."
            if s then detail = #Q.Keys(s.quests) .. " quests | " .. #Q.Keys(s.available) .. " pickups | " ..
                math.floor(GetTime() - s.time) .. "s since sync | " .. (s.map == map and "this zone" or "another zone") end
            rows[#rows + 1] = {title = safe(name) .. (name == Q.leader and " (leader)" or ""),icon=Q.MemberIcon(name),status=s and (GetTime()-s.time<=100 and "Synced" or "Stale") or "Waiting", detail = detail}
        end
    else
        for _, warning in ipairs(Q.warnings) do rows[#rows + 1] = {title = safe(warning), detail = "", tip = safe(warning)} end
        if #rows == 0 then rows[1] = {title = "No outstanding data warnings.", detail = "Quest availability still depends on the server and current quest data."} end
    end
    f.total = #rows
    f.offset = math.max(0,math.min(f.offset,math.max(0,math.floor((#rows-1)/7)*7)))
    for i, row in ipairs(f.rows) do
        local data = rows[f.offset + i]
        row:SetShown(data ~= nil)
        row.task, row.tip, row.action = data and data.task, data and (data.tip or (data.title.."\n"..(data.detail or ""))), data and data.action
        row.icon:SetTexture(data and Q.RowIcon(data,f.tab) or nil)
        if data then row.title:SetText(data.title); row.state:SetText(data.status or ""); row.detail:SetText(data.detail or "") end
    end
    f.previous:SetText(f.offset==0 and dungeonTab and Q.selectedDungeon and "Back to list" or "Previous page")
    f.previous:SetEnabled(f.offset>0 or (dungeonTab and Q.selectedDungeon~=nil))
    f.nextPage:SetEnabled(f.offset+7<#rows)
    f.footer:SetText(talentTab and (#rows.." entries | Guide snapshot: "..Q.TalentData.date.." | /fpq talents") or
        (#rows .. " entries | Page "..(math.floor(f.offset/7)+1).." of "..math.max(1,math.ceil(#rows/7)).." | Forever Party Quest "..Q.version))
end
