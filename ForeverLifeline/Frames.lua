local addon,L=...
local UI,read,public=L.SuiteUI,L.read,L.public
local white="Interface\\Buttons\\WHITE8X8"
local ROW_TOP, GAP = 69, 2
local function label(parent,font,x,y,width)
    local text=L.text(parent,font)
    text:SetPoint("TOPLEFT",x,y)
    text:SetWidth(width)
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

local function alignName(row,offset)
    if row.nameOffset==offset then return end
    row.nameOffset=offset
    row.icon:ClearAllPoints()
    row.icon:SetPoint("LEFT",5,offset)
    row.hp:ClearAllPoints()
    row.hp:SetPoint("RIGHT",-5,offset)
    row.title:ClearAllPoints()
    row.title:SetPoint("LEFT",row.bar,"LEFT",row.icon:IsShown() and 24 or 6,offset)
    row.title:SetPoint("RIGHT",row.hp,"LEFT",-3,0)
end

local function rowArt(row)
    L.fill(row,"row")
    local bar=CreateFrame("StatusBar",nil,row)
    row.bar=bar
    bar:EnableMouse(false)
    bar:SetAllPoints(row)
    bar:SetStatusBarTexture(white)
    row.icon=bar:CreateTexture(nil,"ARTWORK")
    row.icon:SetTexture("Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES")
    row.icon:SetSize(16,16)
    row.icon:Hide()
    row.hp=L.text(bar,"GameFontHighlight","RIGHT")
    row.hp:SetWidth(45)
    row.title=L.text(bar,"GameFontHighlight")
    alignName(row,0)
    row.hot=L.text(bar)
    row.hot:SetPoint("LEFT",6,-8)
    row.hot:SetTextColor(.69,1,.73)
    row.cleanse=L.text(bar,nil,"RIGHT")
    row.cleanse:SetPoint("RIGHT",-5,-8)
    row.cleanse:SetWidth(80)
    row.cleanse:SetTextColor(1,.82,.36)
    row.line=bar:CreateTexture(nil,"OVERLAY")
    row.line:SetPoint("TOPLEFT")
    row.line:SetPoint("BOTTOMLEFT")
    row.line:SetWidth(3)
    row.line:SetColorTexture(1,.62,.13,1)
    row.line:Hide()
end

local function classArt(row,class)
    local coords=CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
    if row.class~=class then
        row.class=class
        if coords then row.icon:SetTexCoord(unpack(coords)) end
        row.icon:SetShown(coords~=nil)
        row.nameOffset=nil
    end
    local colour=RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if colour then row.bar:SetStatusBarColor(colour.r,colour.g,colour.b,.42)
    else row.bar:SetStatusBarColor(.065,.43,.34,1) end
end

local function makeRow(panel,token)
    local row=CreateFrame("Button",nil,panel,"SecureActionButtonTemplate")
    row.token=token
    row:SetAttribute("unit",token)
    row:SetAttribute("useOnKeyDown",false)
    row:RegisterForClicks("AnyUp")
    rowArt(row)
    local glow=L.rowHighlight(row.bar)
    row:SetScript("OnEnter",function(self) glow:Show(); tooltip(self) end)
    local function leave(self) glow:Hide(); UI.hideTooltip(self) end
    row:SetScript("OnLeave",leave)
    row:SetScript("OnHide",leave)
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
    local restricted=issecretvalue and (issecretvalue(hp) or issecretvalue(cap))
    if restricted then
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
    -- Leave room for the curve-driven prompt without reading its alpha.
    local prompt=row.status or row.dispel or (row.hotSpell and (restricted or row.injured))
    alignName(row,prompt and 7 or 0)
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
    local class
    if UnitClass then
        local ok,_,file=pcall(UnitClass,unit)
        if ok then class=public(file) end
    end
    classArt(row,class)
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

local function headerArt(panel)
    local top=CreateFrame("Frame",nil,panel,"BackdropTemplate")
    top:SetPoint("TOPLEFT")
    top:SetPoint("TOPRIGHT")
    top:SetHeight(67)
    UI.surface(top)
    local header=L.header(top,"Forever Lifeline")
    panel.mode=L.text(header,nil,"RIGHT")
    panel.mode:SetPoint("RIGHT",-66,0)
    panel.mode:SetTextColor(unpack(UI.colors.muted))
    panel.mode:SetText(panel.raid and "Raid" or "Party")
    return top,header
end

local function makePanel(raid)
    local panel=CreateFrame("Frame",addon..(raid and "Raid" or "Party"),UIParent,"SecureHandlerStateTemplate")
    panel.raid,panel.rows,panel.byToken=raid,{},{}
    panel:SetClampedToScreen(true)
    local top,header=headerArt(panel)
    local settings=L.button(header,"Binds",function() L.settings() end)
    settings:SetSize(54,20)
    settings:SetPoint("RIGHT",-4,0)
    panel.combat=L.text(top)
    panel.combat:SetPoint("BOTTOMLEFT",9,13)
    panel.combat:SetText("Combat  ·  Use bound clicks")
    panel.combat:SetTextColor(unpack(UI.colors.muted))
    local actions=CreateFrame("Frame",nil,top,"SecureHandlerStateTemplate")
    panel.actions=actions
    actions:SetPoint("TOPLEFT",top,"TOPLEFT",6,-33)
    actions:SetPoint("BOTTOMRIGHT",top,"BOTTOMRIGHT",-6,3)
    L.fill(actions,"window")
    local b=L.button(actions,"Buff next",nil,"SecureActionButtonTemplate")
    b:SetSize(99,27)
    b:SetPoint("LEFT")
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
    panel.skipButton=L.button(actions,"Skip")
    panel.skipButton:SetPoint("RIGHT")
    panel.skipButton:SetSize(43,27)
    panel.nextName=L.text(actions,nil,"CENTER")
    panel.nextText=L.text(actions,nil,"CENTER")
    panel.idleText=L.text(actions,nil,"CENTER")
    L.accent(panel.nextName)
    panel.idleText:SetTextColor(unpack(UI.colors.muted))
    local function betweenButtons(text,y)
        text:SetPoint("LEFT",b,"RIGHT",4,y)
        text:SetPoint("RIGHT",panel.skipButton,"LEFT",-4,y)
    end
    betweenButtons(panel.nextName,7)
    betweenButtons(panel.nextText,-7)
    betweenButtons(panel.idleText,0)
    L.setupBuff(panel)
    if not raid then makeRow(panel,"player") end
    for i=1,(raid and 40 or 4) do makeRow(panel,(raid and "raid" or "party")..i) end
    return panel
end

-- Preview rows share the live geometry and art but never have unit watches,
-- spell attributes or click handlers.
function L.layoutRows(panel,w,h)
    local lines,columns=panel.raid and 10 or 5,panel.raid and 4 or 1
    local cellW,cellH=(w+GAP)/columns,(h-ROW_TOP+GAP)/lines
    for i,row in ipairs(panel.rows) do
        if panel.preview then row:SetShown(i<=lines*columns) end
        if i<=lines*columns then
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT",panel,"TOPLEFT",math.floor((i-1)/lines)*cellW,-ROW_TOP-((i-1)%lines)*cellH)
            row:SetSize(math.max(1,cellW-GAP),math.max(1,cellH-GAP))
            row.hot:SetWidth(math.max(1,cellW-GAP-92))
        end
    end
end

function L.previewArt(panel)
    panel.rows,panel.preview={},true
    local top,header=headerArt(panel)
    panel.mode:ClearAllPoints()
    panel.mode:SetPoint("RIGHT",header,"RIGHT",-8,0)
    local note=L.text(top)
    note:SetPoint("BOTTOMLEFT",9,13)
    note:SetTextColor(unpack(UI.colors.muted))
    note:SetText("Preview  ·  Select to move or resize")
    local classes={"PRIEST","MAGE","DRUID","WARRIOR","ROGUE","HUNTER","PALADIN","WARLOCK","SHAMAN"}
    for i=1,40 do
        local row=CreateFrame("Frame",nil,panel)
        rowArt(row)
        classArt(row,classes[(i-1)%#classes+1])
        alignName(row,0)
        local hp=100-(i-1)*17%53
        row.bar:SetMinMaxValues(0,100)
        row.bar:SetValue(hp)
        row.hp:SetText(hp.."%")
        row.title:SetText("Player "..i)
        panel.rows[i]=row
    end
end

function L.place(panel,g)
    if L.locked() then return end
    panel.geometry=g
    local sw,sh=UIParent:GetWidth(),UIParent:GetHeight()
    if sw<=0 or sh<=0 then return end
    local w,h=math.min(g.width,sw),math.min(g.height,sh)
    panel:ClearAllPoints()
    panel:SetSize(w,h)
    panel:SetPoint("BOTTOMLEFT",UIParent,"BOTTOMLEFT",(sw-w)*g.x,(sh-h)*g.y)
    L.layoutRows(panel,w,h)
end

function L.visibility()
    if L.locked() then return end
    for i,panel in ipairs(L.panels) do
        local driver=i==2 and "[group:raid] show; hide" or "[group:raid] hide; [group:party] show; hide"
        if i==1 and L.db.solo then driver="[group:raid] hide; show" end
        -- An edit can end as lockdown starts. The secure driver must be
        -- able to restore the real unit buttons without any Lua writes.
        if L.editDraft then driver="[nocombat] hide; "..driver end
        if L.db.hidden then driver="hide" end
        if RegisterStateDriver then RegisterStateDriver(panel,"visibility",driver)
        else panel:SetShown(not L.editDraft and i==1 and not L.db.hidden and L.db.solo==true) end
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
