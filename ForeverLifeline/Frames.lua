local addon,L=...
local UI,read,public=L.SuiteUI,L.read,L.public
local white="Interface\\Buttons\\WHITE8X8"
local function label(parent,font,x,y,width)
    local text=parent:CreateFontString(nil,"OVERLAY",font)
    text:SetPoint("TOPLEFT",x,y)
    text:SetWidth(width)
    text:SetJustifyH("LEFT")
    text:SetWordWrap(false)
    return text
end
L.label=label

local function bind(row)
    for _,modifier in ipairs(L.modifiers) do
        local prefix=modifier[1]
        for i=1,5 do
            local spell=L.binding(prefix..i)
            row:SetAttribute(prefix.."type"..i,spell and "spell" or "")
            row:SetAttribute(prefix.."spell"..i,spell and spell.id or nil)
        end
    end
end

function L.bindAll()
    if L.locked() then return end
    for _,panel in ipairs(L.panels) do
        for _,row in ipairs(panel.rows) do bind(row) end
    end
end

local function hint(spell)
    local key=L.shortcut(spell)
    return spell.name..(key and ("  ["..key.."]") or "  (unbound)")
end

local function tooltip(row)
    local t=UI.beginTooltip(row)
    if not t then return end
    UI.tooltipTitle(t,row.fullName or row.token,UI.logo)
    if row.status then UI.tooltipBody(t,row.status) end
    if row.dispel then
        UI.tooltipBody(t,"Remove "..(row.dispel.debuff.name or row.dispel.debuff.school or "harmful effect"),"heading")
        if row.dispel.spell then UI.tooltipBody(t,hint(row.dispel.spell)) end
    end
    if row.hotSpell and row.injured then UI.tooltipBody(t,"First heal: "..hint(row.hotSpell),"heading") end
    if row.auras and not row.auras.complete then UI.tooltipBody(t,"Some helpful auras are unavailable.","muted") end
    for _,mod in ipairs(L.modifiers) do
        for i,button in ipairs(L.buttons) do
            local spell=L.binding(mod[1]..i)
            if spell then UI.tooltipRow(t,(mod[1]=="" and "" or mod[2].." + ")..button[1],spell.name) end
        end
    end
    UI.tooltipBody(t,"/flife for bindings and prompts","muted")
    t:Show()
end

local function makeRow(panel,token)
    local row=CreateFrame("Button",nil,panel,"SecureActionButtonTemplate")
    row.token=token
    row:SetAttribute("unit",token)
    row:SetAttribute("useOnKeyDown",false)
    row:RegisterForClicks("AnyUp")
    row:SetScript("OnEnter",tooltip)
    row:SetScript("OnLeave",UI.hideTooltip)
    local background=row:CreateTexture(nil,"BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(.055,.076,.086,.96)
    local bar=CreateFrame("StatusBar",nil,row)
    row.bar=bar
    bar:EnableMouse(false)
    bar:SetPoint("TOPLEFT",1,-1)
    bar:SetPoint("BOTTOMRIGHT",-1,1)
    bar:SetStatusBarTexture(white)
    bar:SetStatusBarColor(.065,.43,.34,1)
    row.title=label(bar,"GameFontHighlightSmall",5,-3,110)
    row.hp=label(bar,"GameFontHighlightSmall",0,0,47)
    row.hp:ClearAllPoints()
    row.hp:SetPoint("TOPRIGHT",bar,"TOPRIGHT",-5,-3)
    row.hp:SetJustifyH("RIGHT")
    row.hot=label(bar,"GameFontNormalSmall",5,-19,100)
    row.hot:SetTextColor(.69,1,.73)
    row.cleanse=label(bar,"GameFontNormalSmall",0,0,82)
    row.cleanse:ClearAllPoints()
    row.cleanse:SetPoint("TOPRIGHT",bar,"TOPRIGHT",-5,-19)
    row.cleanse:SetJustifyH("RIGHT")
    row.cleanse:SetTextColor(1,.82,.36)
    row.line=bar:CreateTexture(nil,"OVERLAY")
    row.line:SetPoint("TOPLEFT")
    row.line:SetPoint("BOTTOMLEFT")
    row.line:SetWidth(3)
    row.line:SetColorTexture(1,.62,.13,1)
    row.line:Hide()
    local glow=bar:CreateTexture(nil,"OVERLAY")
    glow:SetAllPoints()
    glow:SetColorTexture(1,1,1,.14)
    glow:Hide()
    row:HookScript("OnEnter",function() glow:Show() end)
    row:HookScript("OnLeave",function() glow:Hide() end)
    if RegisterUnitWatch then RegisterUnitWatch(row) end
    panel.rows[#panel.rows+1]=row
    panel.byToken[token]=row
end

-- Never compare a restricted health value in Lua. Native status bars and
-- curves can still display it, including a missing-HoT hint while injured.
local missingCurve
local function health(row)
    local unit=row.token
    local hp=UnitHealth(unit)
    local cap=UnitHealthMax(unit)
    row.injured=false
    if (issecretvalue and (issecretvalue(hp) or issecretvalue(cap))) then
        row.bar:SetMinMaxValues(0,cap)
        row.bar:SetValue(hp)
        row.hp:SetText(hp)
        if row.hotSpell and missingCurve then
            row.hot:SetAlpha(UnitHealthPercent(unit,true,missingCurve))
        else row.hot:SetAlpha(0) end
    elseif type(hp)=="number" and type(cap)=="number" and cap>0 then
        row.bar:SetMinMaxValues(0,cap)
        row.bar:SetValue(hp)
        row.hp:SetText(math.ceil(100*hp/cap).."%")
        row.injured=hp>0 and hp<cap
        row.hot:SetAlpha(row.injured and 1 or 0)
    else
        row.bar:SetMinMaxValues(0,1)
        row.bar:SetValue(0)
        row.hp:SetText("—")
        row.hot:SetAlpha(0)
    end
end

local function prompt(spell,kind)
    local bindText=spell and L.shortcut(spell)
    return UI.iconText(spell and spell.icon,kind..(bindText and (" "..bindText) or ""),13)
end

local function updateRow(row,force)
    local unit=row.token
    local guid,name=L.identity(unit)
    local status=L.unavailable(unit)
    row.fullName=name or unit
    row.title:SetText(row.fullName)
    row.active=not status
    if status then
        row.auras,row.dispel,row.hotSpell=nil,nil,nil
        row.hot:SetText("")
        row.cleanse:SetText(status)
        row.line:Hide()
        row.bar:SetStatusBarColor(.22,.24,.27,1)
    else
        if force or not row.auras or guid~=row.guid or row.dirty or GetTime()>=row.rescan then
            row.auras=L.auras(unit)
            -- Unit events can arrive under an alias such as player for raid7.
            -- Periodically reconcile missed events and retry partial responses.
            row.rescan=GetTime()+((row.auras.complete and row.auras.dispelsKnown) and 8 or 1)
        end
        row.hotSpell,row.dispel=L.advice(unit,row.auras)
        row.line:SetShown(row.dispel~=nil)
        if row.dispel then
            row.bar:SetStatusBarColor(.49,.27,.09,1)
            row.cleanse:SetText(prompt(row.dispel.spell,"Dispel"))
        else
            row.bar:SetStatusBarColor(.065,.43,.34,1)
            row.cleanse:SetText("")
        end
        row.hot:SetText(row.hotSpell and prompt(row.hotSpell,"HoT") or "")
    end
    row.status,row.guid,row.dirty=status,guid,nil
    health(row)
end

function L.update(force)
    local panel=L.panels[read(IsInRaid) and 2 or 1]
    for _,row in ipairs(panel.rows) do
        if read(UnitExists,row.token) then updateRow(row,force)
        else row.active=false; row.auras=nil end
    end
    L.buffQueue(panel)
end

function L.updateHealth(unit)
    local row=L.panels[read(IsInRaid) and 2 or 1].byToken[unit]
    if row and row.active and read(UnitExists,unit) then health(row) end
end

local function makePanel(raid)
    local panel=CreateFrame("Frame",addon..(raid and "Raid" or "Party"),UIParent,"SecureHandlerStateTemplate")
    panel.raid,panel.rows,panel.byToken=raid,{},{}
    panel:SetClampedToScreen(true)
    local header=CreateFrame("Frame",nil,panel,"BackdropTemplate")
    header:SetPoint("TOPLEFT")
    header:SetPoint("TOPRIGHT")
    header:SetHeight(53)
    UI.surface(header,"panel")
    UI.icon(header,UI.logo,18,5,-5,true)
    panel.title=label(header,"GameFontNormalSmall",27,-8,120)
    panel.title:SetText(raid and "Lifeline  ·  Raid" or "Lifeline")
    local settings=CreateFrame("Button",nil,header,"UIPanelButtonTemplate")
    settings:SetSize(58,21)
    settings:SetPoint("TOPRIGHT",-4,-4)
    settings:SetText("Binds")
    settings:SetScript("OnClick",function() L.settings() end)
    panel.combat=label(header,"GameFontHighlightSmall",7,-32,220)
    panel.combat:SetText("Combat  ·  Use bound clicks")
    local actions=CreateFrame("Frame",nil,header,"SecureHandlerStateTemplate,BackdropTemplate")
    panel.actions=actions
    actions:SetPoint("TOPLEFT",header,"TOPLEFT",2,-25)
    actions:SetPoint("BOTTOMRIGHT",header,"BOTTOMRIGHT",-2,2)
    UI.surface(actions,"panel")
    local b=CreateFrame("Button",nil,actions,"UIPanelButtonTemplate,SecureActionButtonTemplate")
    b:SetSize(103,23)
    b:SetPoint("TOPLEFT",1,-1)
    panel.buff=b
    panel.buffTip=function(self)
        local tip=UI.beginTooltip(self)
        if not tip then return end
        UI.tooltipTitle(tip,"Buff next",UI.logo)
        if self.job then UI.tooltipRow(tip,self.job.name,self.job.spell.name) end
        UI.tooltipBody(tip,"Click once per cast outside combat. Skip moves to another missing buff.")
        tip:Show()
    end
    b:SetScript("OnEnter",panel.buffTip)
    b:SetScript("OnLeave",UI.hideTooltip)
    panel.skipButton=CreateFrame("Button",nil,actions,"UIPanelButtonTemplate")
    panel.skipButton:SetPoint("TOPRIGHT",-1,-1)
    panel.skipButton:SetSize(48,23)
    panel.skipButton:SetText("Skip")
    panel.nextName=label(actions,"GameFontNormalSmall",raid and 130 or 97,17,140)
    panel.nextText=label(actions,"GameFontHighlightSmall",109,-6,140)
    L.setupBuff(panel)
    if not raid then makeRow(panel,"player") end
    for i=1,(raid and 40 or 4) do makeRow(panel,(raid and "raid" or "party")..i) end
    return panel
end

function L.place(panel,g)
    if L.locked() then return end
    local sw,sh=UIParent:GetWidth(),UIParent:GetHeight()
    local w,h=math.min(g.width,sw),math.min(g.height,sh)
    panel:ClearAllPoints()
    panel:SetSize(w,h)
    panel:SetPoint("BOTTOMLEFT",UIParent,"BOTTOMLEFT",(sw-w)*g.x,(sh-h)*g.y)
    local columns,lines=panel.raid and 4 or 1,panel.raid and 10 or 5
    local cellW,cellH=(w+3)/columns,(h-52)/lines
    for i,row in ipairs(panel.rows) do
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT",panel,"TOPLEFT",math.floor((i-1)/lines)*cellW,-55-((i-1)%lines)*cellH)
        row:SetSize(cellW-3,cellH-3)
        row.title:SetWidth(cellW-57)
        row.hot:SetWidth(cellW-93)
    end
    panel.nextName:SetWidth(w-(panel.raid and 200 or 167))
    panel.nextText:SetWidth(w-166)
    panel.geometry=g
end

function L.visibility()
    if L.locked() then return end
    for i,panel in ipairs(L.panels) do
        local driver=i==2 and "[group:raid] show; hide" or "[group:raid] hide; [group:party] show; hide"
        if i==1 and L.db.solo then driver="[group:raid] hide; show" end
        if L.db.hidden then driver="hide" end
        if RegisterStateDriver then RegisterStateDriver(panel,"visibility",driver)
        else panel:SetShown(i==1 and not L.db.hidden and L.db.solo==true) end
    end
end

function L.createFrames()
    if C_CurveUtil and C_CurveUtil.CreateCurve and UnitHealthPercent then
        missingCurve=C_CurveUtil.CreateCurve()
        missingCurve:AddPoint(0,0)
        missingCurve:AddPoint(.00001,1)
        missingCurve:AddPoint(.99999,1)
        missingCurve:AddPoint(1,0)
    end
    L.panels={makePanel(false),makePanel(true)}
    L.bindAll()
    L.visibility()
end
