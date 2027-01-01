local addon,L=...
local events=CreateFrame("Frame")
local elapsed,refresh,force,spellUpdate=0,false,false,false
local function say(text)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage("|cffdfb66bForever Lifeline|r  "..text)
    end
end

function L.invalidate()
    refresh,force=true,true
end

local function enable()
    if L.panels or L.locked() then return end
    if type(ForeverLifelineDB)~="table" then ForeverLifelineDB={} end
    if type(ForeverLifelineLayouts)~="table" then ForeverLifelineLayouts={} end
    L.db=ForeverLifelineDB
    for _,name in ipairs({"bindings","roles","layouts"}) do
        if type(L.db[name])~="table" then L.db[name]={} end
    end
    L.rebuild()
    L.initColours()
    L.createFrames()
    L.applyLayout()
    L.bindEditMode()
    local function toggleSolo()
        if L.locked() then say("Change solo visibility after combat."); return end
        L.db.solo=not L.db.solo
        L.db.hidden=false
        L.visibility()
        L.redrawSettings()
        L.invalidate()
    end
    L.launcher=L.SuiteUI.launcher({title="Forever Lifeline",icon=L.SuiteUI.logo,x=-.3256,y=.9455,
        settings=function() return L.db end,target="Spell bindings",click=L.settings,
        rightTarget="Toggle solo frames",rightClick=toggleSolo})
    SLASH_FOREVERLIFELINE1="/flife"
    SLASH_FOREVERLIFELINE2="/flifeline"
    SlashCmdList.FOREVERLIFELINE=L.settings
    L.invalidate()
end

local function tick(_,dt)
    if not L.panels then return end
    elapsed=elapsed+dt
    if elapsed < (refresh and .06 or .45) then return end
    elapsed=0
    if spellUpdate and not L.locked() then
        spellUpdate=false
        L.rebuild()
        L.bindAll()
        L.redrawSettings()
        force=true
    end
    if not L.db.hidden and (L.db.solo or L.read(IsInGroup) or L.read(IsInRaid)) then L.update(force) end
    refresh,force=false,false
end

local function onEvent(_,event,unit)
    if event=="PLAYER_LOGIN" or event=="PLAYER_REGEN_ENABLED" then enable() end
    if not L.panels then return end
    if event=="ADDON_LOADED" then
        if unit=="Blizzard_EditMode" then L.bindEditMode() end
    elseif event=="UNIT_HEALTH" or event=="UNIT_MAXHEALTH" then
        unit=L.public(unit)
        if unit then L.updateHealth(unit) end
    elseif event=="UNIT_AURA" or event=="UNIT_CONNECTION" or event=="UNIT_FLAGS" or event=="UNIT_IN_RANGE_UPDATE" then
        local panel=L.panels[L.read(IsInRaid) and 2 or 1]
        unit=L.public(unit)
        local row=panel.byToken[unit]
        if panel.raid and not row and type(unit)=="string" and (unit=="player" or unit:match("^party%d+$")) then
            local index=L.read(UnitInRaid,unit)
            if type(index)=="number" then row=panel.rows[index] end
        end
        if row then row.dirty=true; refresh=true end
    elseif event=="SPELLS_CHANGED" or event=="PLAYER_TALENT_UPDATE" then
        spellUpdate,refresh=true,true
    elseif event=="SPELL_UPDATE_COOLDOWN" or event=="SPELL_UPDATE_USABLE" then
        refresh=true
    elseif event=="PLAYER_REGEN_DISABLED" then
        L.panels[2].reviewed=nil
        L.endEdit()
        L.redrawSettings()
        L.invalidate()
    else
        if event=="PLAYER_REGEN_ENABLED" or event=="UI_SCALE_CHANGED" or event=="DISPLAY_SIZE_CHANGED" then
            if event=="PLAYER_REGEN_ENABLED" then L.visibility() end
            L.applyLayout()
            L.refreshEditPreview()
            L.redrawSettings()
        end
        if event=="GROUP_ROSTER_UPDATE" or event=="PLAYER_ENTERING_WORLD" then
            -- Duplicate roster events need not restart a pending cast or manual pass.
            -- The active queue revalidates the recipient when the rows refresh.
            local current=L.read(IsInRaid) and 2 or 1
            for i,panel in ipairs(L.panels) do
                if event=="PLAYER_ENTERING_WORLD" or i~=current then
                    panel.skip,panel.pending,panel.reviewed=0,nil,nil
                end
            end
        end
        L.invalidate()
    end
end

for _,event in ipairs({"PLAYER_LOGIN","PLAYER_ENTERING_WORLD","ADDON_LOADED","PLAYER_REGEN_ENABLED","PLAYER_REGEN_DISABLED",
    "GROUP_ROSTER_UPDATE","SPELLS_CHANGED","PLAYER_TALENT_UPDATE","UNIT_HEALTH","UNIT_MAXHEALTH","UNIT_CONNECTION",
    "UNIT_FLAGS","UNIT_IN_RANGE_UPDATE","UNIT_AURA","SPELL_UPDATE_COOLDOWN","SPELL_UPDATE_USABLE",
    "DISPLAY_SIZE_CHANGED","UI_SCALE_CHANGED"}) do
    events:RegisterEvent(event)
end
events:SetScript("OnEvent",onEvent)
events:SetScript("OnUpdate",tick)
L.events=events
