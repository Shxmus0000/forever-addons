local addon, B = ...
local panel, launcher, picker, levelPicker, group, active, ctx, profileID, lists, pins, set, locked, planState
local slot = 1
local browsing,page=false,1
local buttons, cards = {},{}
local gold, white, muted = {1,.8,.38},{.93,.94,.95},{.68,.72,.76}
local unpack = unpack or table.unpack

local function saved()
    ForeverSetBuilderDB=ForeverSetBuilderDB or {}
    local db=ForeverSetBuilderDB
    db.groups=db.groups or {}
    db.groups[group]=db.groups[group] or {mode="PvE",sets={}}
    return db.groups[group]
end

local function surface(frame,r,g,b)
    frame:SetBackdrop({bgFile="Interface\\Buttons\\WHITE8X8",edgeFile="Interface\\Buttons\\WHITE8X8",edgeSize=1})
    frame:SetBackdropColor(r,g,b,.98)
    frame:SetBackdropBorderColor(.28,.29,.28,1)
end

local function label(parent,font,x,y,width,color)
    local t=parent:CreateFontString(nil,"OVERLAY",font)
    t:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y)
    t:SetWidth(width)
    t:SetJustifyH("LEFT")
    t:SetTextColor(unpack(color or white))
    return t
end

local function button(parent,title,x,y,width,fn)
    local b=CreateFrame("Button",nil,parent,"UIPanelButtonTemplate")
    b:SetSize(width,24)
    b:SetPoint("TOPLEFT",parent,"TOPLEFT",x,-y)
    b:SetText(title)
    b:SetScript("OnClick",fn)
    return b
end

local function singleLine(text)
    text:SetWordWrap(false)
    if text.SetMaxLines then text:SetMaxLines(1) end
end

local function qualityText(row)
    local item=row.item
    local name=item.name..(row.roll and row.roll.name and " "..row.roll.name or "")
    local color=ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[item.quality]
    return color and "|c"..color.hex:gsub("^|c","")..name.."|r" or name
end

local function hideTip()
    if GameTooltip then GameTooltip:Hide() end
end

local function showTip(owner,row,loaded)
    if not row or not GameTooltip then return end
    GameTooltip:SetOwner(owner,"ANCHOR_RIGHT")
    GameTooltip:SetHyperlink("item:"..row.item.id)
    if not GameTooltip:GetItem() then
        GameTooltip:SetText(row.item.name)
        if not loaded and Item and Item.CreateFromItemID then
            local item=Item:CreateFromItemID(row.item.id)
            if not item:IsItemDataCached() then
                item:ContinueOnItemLoad(function()
                    if owner.row==row and GameTooltip:IsOwned(owner) and owner:IsVisible() then showTip(owner,row,true) end
                end)
            end
        end
    end
    GameTooltip:AddLine(" ")
    if row.roll and row.roll.name then
        GameTooltip:AddLine("Target random suffix: "..row.roll.name,1,.8,.4,true)
    end
    GameTooltip:AddLine("Where to get it",unpack(gold))
    GameTooltip:AddLine(row.source.label,1,1,1,true)
    for _,s in ipairs(row.sources) do
        if s~=row.source then GameTooltip:AddLine(s.label,.78,.82,.85,true) end
    end
    if row.item.gate then GameTooltip:AddLine("Requires "..row.item.gate,1,.76,.4,true) end
    if row.enchant then
        GameTooltip:AddLine("Recommended enchant",unpack(gold))
        GameTooltip:AddLine(row.enchant.name,1,1,1,true)
        GameTooltip:AddLine(row.enchant.route,.78,.82,.85,true)
    end
    GameTooltip:AddLine("Why this score",unpack(gold))
    for _,line in ipairs(B.scoreExplanation(row,lists.context,set)) do GameTooltip:AddLine(line,.78,.82,.85,true) end
    GameTooltip:AddLine("Weighted planning estimate; unmodeled effects can change the best choice.",1,.76,.4,true)
    GameTooltip:Show()
end

local function draw()
    set,locked=B.buildSet(lists,pins)
    local pref=saved()
    local profile=B.profiles[ctx.class][profileID]
    local detection=pref.override and "Selected role" or "Recommended build"
    panel.context:SetText(("Level %d  •  %s  •  %s"):format(ctx.level,UnitClass("player"),detection))
    if ctx.planning then
        panel.context:SetText(("Target level %d • Character level %d • %s • %s"):format(
            ctx.level,ctx.currentLevel,UnitClass("player"),detection))
    end
    panel.target:SetText(ctx.planning and ("Level "..ctx.level.." v") or "Current v")
    panel.spec:SetText(profile[1].."  v")
    panel.primary:SetText((group==1 and "|cffffcf66" or "").."Primary"..(group==1 and "|r" or ""))
    panel.secondary:SetText((group==2 and "|cffffcf66" or "").."Secondary"..(group==2 and "|r" or ""))
    panel.secondary:SetEnabled(B.groupCount()>1)
    panel.pve:SetText(pref.mode=="PvE" and "|cffffcf66PvE|r" or "PvE")
    panel.pvp:SetText(pref.mode=="PvP" and "|cffffcf66PvP|r" or "PvP")
    panel.filter:SetText(ctx.filter=="All" and "All sources" or ctx.filter.." sources")
    for _,index in ipairs(B.slots) do
        local b,row=buttons[index],set[index]
        b.row=row
        b.bg:SetColorTexture(index==slot and .22 or .10,index==slot and .20 or .11,index==slot and .14 or .12,.96)
        local name=row and qualityText(row) or "—"
        if index==17 and set[16] and set[16].item.slot==17 then name="Two-handed weapon" end
        b.item:SetText((locked[index] and "|cffffcf66* |r" or "")..name)
    end
    panel.slot:SetText(B.slotName[slot])
    panel.release:SetEnabled(pins[slot]~=nil)
    panel.reset:SetEnabled(next(pins)~=nil)
    local opts,pages
    if browsing then opts,page,pages=B.browseOptions(lists,slot,locked,page)
    else opts=B.planOptions(lists,slot,locked,set) end
    panel.browse:SetText(browsing and "Recommended picks" or "Browse all items")
    panel.previous:SetShown(browsing); panel.next:SetShown(browsing)
    panel.previous:SetEnabled(page>1)
    panel.next:SetEnabled(browsing and page<(pages or 1))
    local total,bonus=B.setScore(set,lists.context)
    panel.explanation:SetText(browsing and ("All eligible items • Page %d/%d. Hover for score details and unmodeled effects."):format(page,pages) or
        ("Plan %.1f pts (%.1f from set bonuses). Alternatives compare complete plans. Hover for score details and assumptions."):format(total,bonus))
    panel.empty:SetText("")
    if #opts==0 then
        panel.empty:SetText(slot==17 and locked[16] and locked[16].item.slot==17
            and "Your pinned two-handed weapon uses both hands. Unpin it to browse off-hands."
            or (browsing and "No sourced item qualifies for this slot at your level with the current plan."
                or "No scored recommendation for this slot. Browse all items to review eligible effects."))
    end
    for i,card in ipairs(cards) do
        local row=opts[i]
        card.row=row
        if row then
            local item=row.item
            card.icon:SetTexture(item.icon or 134400)
            card.name:SetText(qualityText(row))
            local status=locked[slot] and locked[slot].item.id==item.id and "Pinned" or
                (set[slot] and set[slot].item.id==item.id and "In set" or "")
            card.score:SetText(row.planDelta and ("%+.1f set"):format(row.planDelta) or ("%.1f pts"):format(row.score))
            card.detail:SetText(("Level %d • %.1f item pts%s%s%s"):format(math.max(item.level,row.source.level),row.score,
                row.breakdown and row.breakdown.uncertain and " • Effect estimate/review" or "",
                status~="" and "   •   " or "",status))
            card.source:SetText(row.source.label..(item.gate and "   •   Requires "..item.gate or ""))
            card.enchant:SetText(row.enchant and row.enchant.name or "No scored permanent enchant")
            card:Show()
        else card:Hide() end
    end
    local equipped=GetInventoryItemLink and GetInventoryItemLink("player",slot)
    panel.equipped:SetText("Equipped   "..(equipped or "Empty"))
    panel.runWindow.info={set=set,ctx=ctx,profile=profile,mode=pref.mode,state=planState,
        professionIndex=pref.professionIndex or 1}
    panel.planInfo={ctx=ctx,pref=pref,group=group,
        recommendation=B.recommendation(ctx.class,ctx.level,pref.mode,pref.override,pref.legacy)}
    if panel.wizard:IsShown() then panel.wizard.render() end
    if panel.runWindow:IsShown() then panel.runWindow.render() end
end

local function rebuild()
    if not panel or not panel:IsShown() then return end
    ctx=B.character()
    if not ctx or ctx.level<1 then
        panel.context:SetText("Waiting for character data…")
        return
    end
    group=math.min(group or B.activeGroup(),B.groupCount())
    local pref=saved()
    local profession=B.professions[pref.professionIndex or 1] or B.professions[1]
    ctx=B.targetContext(ctx,pref.target,profession[1])
    ctx.filter=pref.filters and pref.filters[pref.mode] or "All"
    if pref.override and not B.profiles[ctx.class][pref.override] then pref.override=nil end
    profileID=pref.override or B.recommendedProfile(ctx.class,ctx.level,pref.mode,pref.legacy)
    ctx.statTalents=B.statTalentRanks(B.recommendation(ctx.class,ctx.level,pref.mode,profileID,pref.legacy))
    local key=ctx.class.."/"..profileID.."/"..pref.mode
    if pref.target then key=key.."/"..ctx.level end
    pref.plans=pref.plans or {}
    pref.plans[key]=pref.plans[key] or {}
    planState=pref.plans[key]
    pref.sets[key]=pref.sets[key] or {}
    pins=pref.sets[key]
    lists=B.rankItems(ctx,B.profiles[ctx.class][profileID],pref.mode)
    draw()
end

local function selectGroup(n)
    group=n
    picker:Hide()
    rebuild()
end

local function chooseMode(mode)
    saved().mode=mode
    picker:Hide()
    rebuild()
end

local function selectProfile()
    if not ctx then return end
    if picker:IsShown() then picker:Hide(); return end
    local profiles=B.profiles[ctx.class]
    for i,b in ipairs(picker.buttons) do
        local entry=profiles[i-1]
        if i==1 or entry then
            b:SetText(entry and entry[1] or "Recommended build")
            b:Show()
        else b:Hide() end
    end
    picker:SetHeight((#profiles+1)*25+8)
    picker:Show()
end

local function createPanel()
    panel=CreateFrame("Frame","ForeverSetBuilderFrame",UIParent,"BackdropTemplate")
    panel:Hide()
    panel:SetSize(810,582)
    panel:SetPoint("CENTER")
    panel:SetFrameStrata("DIALOG")
    panel:SetClampedToScreen(true)
    panel:SetMovable(true)
    panel:EnableMouse(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart",panel.StartMoving)
    panel:SetScript("OnDragStop",panel.StopMovingOrSizing)
    surface(panel,.052,.060,.073)
    table.insert(UISpecialFrames,"ForeverSetBuilderFrame")
    local close=CreateFrame("Button",nil,panel,"UIPanelCloseButton")
    close:SetPoint("TOPRIGHT",-3,-3)
    close:SetScript("OnClick",function() panel:Hide() end)
    label(panel,"GameFontNormalLarge",18,16,350,gold):SetText("Forever Set Builder")
    panel.context=label(panel,"GameFontHighlightSmall",18,43,765,muted)
    panel.primary=button(panel,"Primary",16,66,90,function() selectGroup(1) end)
    panel.secondary=button(panel,"Secondary",106,66,95,function() selectGroup(2) end)
    panel.spec=button(panel,"Specialization",213,66,200,selectProfile)
    panel.filter=button(panel,"All sources",421,66,136,function()
        if not ctx then return end
        local pref=saved()
        pref.filters=pref.filters or {}
        pref.filters[pref.mode]=({All="PvE",PvE="PvP",PvP="All"})[ctx.filter]
        picker:Hide()
        rebuild()
    end)
    panel.target=button(panel,"Current v",562,66,96,function()
        picker:Hide()
        levelPicker:SetShown(not levelPicker:IsShown())
    end)
    panel.pve=button(panel,"PvE",664,66,60,function() chooseMode("PvE") end)
    panel.pvp=button(panel,"PvP",725,66,60,function() chooseMode("PvP") end)
    label(panel,"GameFontNormal",18,103,300,gold):SetText("Planned set")
    for i,index in ipairs(B.slots) do
        local b=CreateFrame("Button",nil,panel)
        b:SetPoint("TOPLEFT",panel,"TOPLEFT",16,-(126+(i-1)*25))
        b:SetSize(314,24)
        b.bg=b:CreateTexture(nil,"BACKGROUND")
        b.bg:SetAllPoints()
        b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        label(b,"GameFontHighlightSmall",6,6,79,muted):SetText(B.slotName[index])
        b.item=label(b,"GameFontHighlightSmall",89,6,219)
        singleLine(b.item)
        b:SetScript("OnClick",function() slot=index; page=1; picker:Hide(); if lists then draw() end end)
        b:SetScript("OnEnter",function(self) showTip(self,self.row) end)
        b:SetScript("OnLeave",hideTip)
        buttons[index]=b
    end
    panel.slot=label(panel,"GameFontNormalLarge",350,103,270,gold)
    panel.release=button(panel,"Unpin slot",682,98,105,function()
        if pins then pins[slot]=nil; draw() end
    end)
    panel.reset=button(panel,"Reset picks",218,98,110,function()
        if pins then for index in pairs(pins) do pins[index]=nil end; draw() end
    end)
    panel.equipped=label(panel,"GameFontHighlightSmall",351,133,434,muted)
    singleLine(panel.equipped)
    panel.empty=label(panel,"GameFontHighlight",352,188,423,muted)
    for i=1,3 do
        local card=CreateFrame("Button",nil,panel,"BackdropTemplate")
        card:SetPoint("TOPLEFT",panel,"TOPLEFT",347,-(158+(i-1)*107))
        card:SetSize(444,100)
        surface(card,.10,.116,.132)
        card:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        card.icon=card:CreateTexture(nil,"ARTWORK")
        card.icon:SetSize(33,33)
        card.icon:SetPoint("TOPLEFT",9,-10)
        card.name=label(card,"GameFontHighlight",52,10,302)
        singleLine(card.name)
        card.score=label(card,"GameFontNormalSmall",353,12,80,gold)
        card.score:SetJustifyH("RIGHT")
        card.detail=label(card,"GameFontHighlightSmall",53,30,366,muted)
        card.source=label(card,"GameFontHighlightSmall",12,49,420)
        card.source:SetHeight(28)
        if card.source.SetMaxLines then card.source:SetMaxLines(2) end
        card.enchant=label(card,"GameFontHighlightSmall",12,81,420,gold)
        singleLine(card.enchant)
        card:SetScript("OnClick",function(self)
            pins[slot]=self.row.item.id
            picker:Hide()
            draw()
        end)
        card:SetScript("OnEnter",function(self) showTip(self,self.row) end)
        card:SetScript("OnLeave",hideTip)
        cards[i]=card
    end
    panel.browse=button(panel,"Browse all items",350,483,222,function() browsing=not browsing; page=1; draw() end)
    panel.previous=button(panel,"Previous",578,483,98,function() page=page-1; draw() end)
    panel.next=button(panel,"Next",682,483,105,function() page=page+1; draw() end)
    panel.explanation=label(panel,"GameFontHighlightSmall",351,521,427,muted)
    panel.explanation:SetHeight(48)
    panel.explanation:SetJustifyV("TOP")
    picker=CreateFrame("Frame",nil,panel,"BackdropTemplate")
    surface(picker,.08,.09,.11)
    picker:SetWidth(201)
    picker:SetPoint("TOPLEFT",panel.spec,"BOTTOMLEFT",0,-1)
    picker:SetFrameLevel(panel:GetFrameLevel()+12)
    picker:EnableMouse(true)
    picker.buttons={}
    for i=1,5 do
        picker.buttons[i]=button(picker,"",3,4+(i-1)*25,195,function()
            saved().override=i>1 and i-1 or nil
            picker:Hide()
            rebuild()
        end)
    end
    picker:Hide()
    levelPicker=CreateFrame("Frame",nil,panel,"BackdropTemplate")
    surface(levelPicker,.08,.09,.11)
    levelPicker:SetSize(298,211)
    levelPicker:SetPoint("TOPRIGHT",panel.target,"BOTTOMRIGHT",0,-1)
    levelPicker:SetFrameLevel(panel:GetFrameLevel()+15)
    levelPicker:EnableMouse(true)
    levelPicker.levels={}
    levelPicker.current=button(levelPicker,"Follow current level",7,7,284,function()
        saved().target=nil
        levelPicker:Hide()
        rebuild()
    end)
    for n=1,60 do
        levelPicker.levels[n]=button(levelPicker,tostring(n),7+((n-1)%10)*28,38+math.floor((n-1)/10)*28,28,function()
            saved().target=n
            levelPicker:Hide()
            rebuild()
        end)
    end
    levelPicker:Hide()
    panel.levelPicker=levelPicker
    panel.runWindow=B.createRunWindow(panel,label,button,surface,function()
        local pref=saved()
        pref.professionIndex=(pref.professionIndex or 1)%#B.professions+1
        rebuild()
    end)
    panel.runButton=button(panel,"Gear runs + costs",571,12,185,function()
        picker:Hide()
        levelPicker:Hide()
        local show=not panel.runWindow:IsShown()
        panel.wizard.setStep(4)
        panel.runWindow:SetShown(show)
    end)
    panel.wizard=B.createWizard(panel,label,button,surface,function() return panel.planInfo end,function(key,value)
        if key=="group" then
            group=math.min(value,B.groupCount())
        else saved()[key]=value end
        rebuild()
    end)
    panel.setup=button(panel,"Setup",480,12,85,function()
        panel.runWindow:Hide()
        picker:Hide()
        levelPicker:Hide()
        panel.wizard.setStep(1)
    end)
    panel:SetScript("OnShow",function()
        local scale=math.min(1,(UIParent:GetWidth()-12)/810,(UIParent:GetHeight()-12)/582)
        panel:SetScale(math.max(.3,scale))
        rebuild()
        panel.runWindow:Hide()
        panel.wizard.setStep(1)
    end)
    panel:SetScript("OnHide",function() hideTip(); picker:Hide(); levelPicker:Hide(); lists=nil end)
end

function B.toggle()
    if not panel then createPanel() end
    if panel:IsShown() then panel:Hide() else active=B.activeGroup(); group=active; panel:Show() end
end

local function makeLauncher()
    if launcher or not Minimap then return end
    launcher=CreateFrame("Button","ForeverSetBuilderMinimapButton",Minimap)
    launcher:SetSize(31,31)
    launcher:SetFrameLevel(Minimap:GetFrameLevel()+8)
    local icon=launcher:CreateTexture(nil,"ARTWORK")
    icon:SetTexture("Interface\\Icons\\INV_Chest_Plate04")
    icon:SetSize(21,21)
    icon:SetPoint("CENTER")
    local border=launcher:CreateTexture(nil,"OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53,53)
    border:SetPoint("TOPLEFT",-1,1)
    local function position(angle)
        launcher:ClearAllPoints()
        launcher:SetPoint("CENTER",Minimap,"CENTER",math.cos(angle)*Minimap:GetWidth()/2,math.sin(angle)*Minimap:GetHeight()/2)
    end
    position(ForeverSetBuilderDB.angle or 2.42)
    launcher:RegisterForDrag("LeftButton")
    launcher:SetScript("OnClick",B.toggle)
    launcher:SetScript("OnDragStart",function(self)
        hideTip()
        self:SetScript("OnUpdate",function()
            local x,y=GetCursorPosition()
            local mx,my=Minimap:GetCenter()
            local scale=Minimap:GetEffectiveScale()
            local angle=math.atan2(y/scale-my,x/scale-mx)
            ForeverSetBuilderDB.angle=angle
            position(angle)
        end)
    end)
    launcher:SetScript("OnDragStop",function(self) self:SetScript("OnUpdate",nil) end)
    launcher:SetScript("OnEnter",function(self)
        GameTooltip:SetOwner(self,"ANCHOR_LEFT")
        GameTooltip:SetText("Forever Set Builder")
        GameTooltip:AddLine("Click to open. Drag to move.",1,1,1)
        GameTooltip:Show()
    end)
    launcher:SetScript("OnLeave",hideTip)
end

SLASH_FOREVERSETBUILDER1="/fsb"
SLASH_FOREVERSETBUILDER2="/foreverset"
SlashCmdList.FOREVERSETBUILDER=function(message)
    local level=tonumber(message)
    if level and level>=1 and level<=60 and level==math.floor(level) then
        if not panel then createPanel() end
        group=group or B.activeGroup()
        saved().target=level
        panel:Show()
        rebuild()
    else B.toggle() end
end
local events=CreateFrame("Frame")
local pending=false
events:RegisterEvent("PLAYER_LOGIN")
for _,ev in ipairs({"PLAYER_LEVEL_UP","PLAYER_EQUIPMENT_CHANGED","PLAYER_TALENT_UPDATE","ACTIVE_TALENT_GROUP_CHANGED",
    "TRAIT_CONFIG_LIST_UPDATED","TRAIT_CONFIG_UPDATED","QUEST_TURNED_IN","SKILL_LINES_CHANGED","PLAYER_ENTERING_WORLD",
    "BAG_UPDATE_DELAYED","BANKFRAME_CLOSED"}) do
    events:RegisterEvent(ev)
end
events:SetScript("OnEvent",function(_,event)
    if event=="PLAYER_LOGIN" then
        ForeverSetBuilderDB=ForeverSetBuilderDB or {}
        makeLauncher()
    end
    if pending or not panel or not panel:IsShown() then return end
    pending=true
    C_Timer.After(.15,function()
        pending=false
        local now=B.activeGroup()
        if active and active~=now then group=now end
        active=now
        rebuild()
    end)
end)
