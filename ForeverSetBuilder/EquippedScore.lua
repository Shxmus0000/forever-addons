local _, B = ...

-- Inspect exposes the paper-doll slots, but not the contents of the bag slots.
local player={pending={}}
local inspect={pending={}}
local spellNames={}
for class,data in pairs(B.TalentData.classes) do
    for _,talent in ipairs(data.talents) do
        local spell=B.talentSpells[class..":"..talent[1]]
        if spell then spellNames[spell]=talent[2] end
    end
end

local function readable(...)
    return not canaccessallvalues or canaccessallvalues(...)
end

local function activeRanks(id)
    local config=id and C_Traits and C_Traits.GetConfigInfo(id)
    if not config or not config.treeIDs or #config.treeIDs==0 then return end
    local ranks={}
    for _,tree in ipairs(config.treeIDs) do
        local nodes=C_Traits.GetTreeNodes(tree)
        if not nodes then return end
        for _,nodeID in ipairs(nodes) do
            local node=C_Traits.GetNodeInfo(id,nodeID)
            if not node then return end
            local rank=node.activeRank or node.ranksPurchased or 0
            if rank>0 and node.activeEntry then
                local entry=C_Traits.GetEntryInfo(id,node.activeEntry.entryID)
                local def=entry and entry.definitionID and C_Traits.GetDefinitionInfo(entry.definitionID)
                if not def then return end
                local name=spellNames[def.spellID] or def.overrideName
                if (not name or name=="") and def.spellID then name=C_Spell.GetSpellName(def.spellID) end
                if name then ranks[name]=rank end
            end
        end
    end
    return ranks
end

local function talents(class,id)
    local profile,reason=B.profileForConfig(class,id)
    local ok,ranks=pcall(activeRanks,id)
    return {class=class,profile=profile,reason=reason,ranks=ok and ranks or nil}
end

local function preferences()
    local groups=ForeverSetBuilderDB and ForeverSetBuilderDB.groups
    return groups and groups[B.activeGroup()] or {}
end

local sharedTree={DRUID=2,HUNTER=3,SHAMAN=2}
local function contextFor(unit,state)
    local _,class=UnitClass(unit)
    local level=UnitLevel(unit)
    if not readable(class,level) or not B.profiles[class] or not level or level<1 or level>60 then return end
    if state==player and not state.talents then
        state.talents=talents(class,B.groupConfigID(B.activeGroup()))
    end
    local build=state.talents
    if not build or build.class~=class then return end
    local pref=preferences()
    local index=build.profile
    if state==player and pref.override==4 and sharedTree[class]==index then index=4 end
    local mode=pref.mode=="PvP" and "PvP" or "PvE"
    local ctx={class=class,level=level,profile=B.profiles[class][index],mode=mode,statTalents=build.ranks}
    ctx.weights=B.scoreWeights(ctx.profile,mode,level,ctx)
    return ctx
end

local function equippedTotal(unit,state,ctx)
    local rows,pending={},{}
    local waiting,unavailable=false,false
    for _,slot in ipairs(B.slots) do
        if slot~=B.ammoBagSlot then
            local id=GetInventoryItemID(unit,slot)
            local link=GetInventoryItemLink(unit,slot)
            local texture=GetInventoryItemTexture(unit,slot)
            if not readable(id,link,texture) then
                unavailable=true
            elseif link or (id and id>0) or (texture and texture~=0) then
                local linkedID=link and tonumber(link:match("item:(%d+)"))
                id=(id and id>0) and id or linkedID
                local row,needsData
                if id and id==linkedID then row,needsData=B.equippedItemRow(id,link,slot,ctx) else needsData=true end
                if row then
                    rows[slot]=row
                elseif needsData then
                    waiting=true
                    if id then
                        pending[id]=state.pending[id] or true
                        if pending[id]=="failed" then unavailable=true end
                        if not state.pending[id] and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
                    end
                else
                    unavailable=true
                end
            end
        end
    end
    state.pending=pending
    if unavailable then return "Unavailable" end
    if waiting then return "…" end
    return ("%.1f"):format(B.setScore(rows,ctx))
end

local function writeHeader(state,value)
    local label=state.label
    local current=label:GetText()
    if not readable(current) then return end
    local base=current==state.written and state.base or current
    if not base or base=="" then return end
    state.base=base
    local score="|cff66bfffBiS Score: "..value.."|r"
    local combined=base.."   "..score
    local width=math.max(220,state.pane:GetWidth()-30)
    if state==inspect then label:SetWidth(width) end
    label:SetText(combined)
    if label:GetUnboundedStringWidth()>width then
        combined=base.."\n"..score
        label:SetText(combined)
        if state==player then label:SetHeight(32) end
    elseif state==player then
        label:SetHeight(20)
    end
    if state==player then state.parent:SetWidth(math.min(width,math.max(220,label:GetUnboundedStringWidth()))) end
    state.written=combined
end

local function refresh(state)
    if not state.parent or not state.parent:IsVisible() then return end
    local unit=state==player and "player" or InspectFrame.unit
    local guid=unit and UnitGUID(unit)
    state.context=nil
    if not readable(guid) or not guid or (state==inspect and state.guid~=guid) then
        writeHeader(state,"…")
        return
    end
    local ctx=contextFor(unit,state)
    state.context=ctx
    writeHeader(state,ctx and equippedTotal(unit,state,ctx) or "Unavailable")
end

local function queue(state)
    if state.queued or not state.parent or not state.parent:IsVisible() then return end
    state.queued=true
    C_Timer.After(0,function()
        state.queued=false
        refresh(state)
    end)
end

local function bind(state,parent,label,pane)
    if state.parent or not parent or not label or not pane then return end
    state.parent,state.label,state.pane=parent,label,pane
    parent:HookScript("OnShow",function() queue(state) end)
    parent:SetMouseMotionEnabled(true)
    parent:HookScript("OnEnter",function()
        local ctx=state.context
        if not ctx or GameTooltip:IsForbidden() then return end
        if not GameTooltip:IsShown() or (GameTooltip:GetOwner()~=parent and GameTooltip:GetOwner()~=label) then
            GameTooltip:SetOwner(parent,"ANCHOR_RIGHT")
        end
        GameTooltip:AddLine(("%s • %s • Level %d"):format(ctx.profile[1],ctx.mode,ctx.level),.4,.75,1)
        if state.talents.reason~="From talents" then GameTooltip:AddLine(state.talents.reason,1,.82,0) end
        if not ctx.statTalents then GameTooltip:AddLine("Talent stat modifiers unavailable",1,.82,0) end
        GameTooltip:AddLine("Equipped gear, applied enhancements and active set bonuses.",1,1,1,true)
        GameTooltip:Show()
    end)
    parent:HookScript("OnLeave",function() if GameTooltip:GetOwner()==parent then GameTooltip:Hide() end end)
    queue(state)
end

local function bindHeaders()
    if not player.parent and PaperDollFrame_SetLevel then
        bind(player,PaperDollLevelInfo,CharacterLevelText,CharacterFrameLeftPaneHost)
        if player.parent then hooksecurefunc(_G,"PaperDollFrame_SetLevel",function() queue(player) end) end
    end
    if not inspect.parent and InspectPaperDollFrame then
        bind(inspect,InspectPaperDollFrame.LevelTextWrapper,InspectLevelText,InspectPaperDollFrame)
        if inspect.parent then
            hooksecurefunc(InspectPaperDollFrame,"SetLevel",function() queue(inspect) end)
            InspectFrame:HookScript("OnHide",function()
                inspect.guid,inspect.talents,inspect.context,inspect.pending=nil,nil,nil,{}
            end)
        end
    end
end

function B.refreshEquippedScores()
    queue(player)
    queue(inspect)
end

local events=CreateFrame("Frame")
for _,event in ipairs({"ADDON_LOADED","PLAYER_LOGIN","PLAYER_ENTERING_WORLD","INSPECT_READY","UNIT_INVENTORY_CHANGED",
    "PLAYER_EQUIPMENT_CHANGED","PLAYER_LEVEL_UP","PLAYER_TALENT_UPDATE","ACTIVE_TALENT_GROUP_CHANGED",
    "TRAIT_CONFIG_UPDATED","GET_ITEM_INFO_RECEIVED"}) do events:RegisterEvent(event) end
events:SetScript("OnEvent",function(_,event,arg,success)
    if event=="PLAYER_LOGIN" or event=="ADDON_LOADED" then
        if event=="PLAYER_LOGIN" or arg=="Blizzard_InspectUI" or arg=="Blizzard_UIPanels_Game" then bindHeaders() end
    elseif event=="INSPECT_READY" then
        local unit=InspectFrame and InspectFrame.unit
        local guid=unit and UnitGUID(unit)
        if readable(guid,arg) and guid and guid==arg then
            local _,class=UnitClass(unit)
            if readable(class) and B.profiles[class] then
                local id=C_Traits and C_Traits.HasValidInspectData and C_Traits.HasValidInspectData()
                    and Constants and Constants.TraitConsts and Constants.TraitConsts.INSPECT_TRAIT_CONFIG_ID
                inspect.guid,inspect.talents,inspect.pending=guid,talents(class,id),{}
                queue(inspect)
            end
        end
    elseif event=="GET_ITEM_INFO_RECEIVED" then
        for _,state in ipairs({player,inspect}) do
            if state.pending[arg] then
                state.pending[arg]=success==false and "failed" or true
                queue(state)
            end
        end
    elseif event=="UNIT_INVENTORY_CHANGED" then
        if not readable(arg) then return end
        if arg=="player" then queue(player) end
        if InspectFrame and InspectFrame.unit==arg then queue(inspect) end
    elseif event=="PLAYER_EQUIPMENT_CHANGED" then
        queue(player)
    else
        player.talents=nil
        B.refreshEquippedScores()
    end
end)
