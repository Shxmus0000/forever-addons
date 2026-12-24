local _,L=...
local UI=L.SuiteUI
local frame,draw
local mod,mouse,page=1,1,1
local perPage=10
local roleTitles={hot="HoT",buff="Buff",blessing="Blessing",cleanse="Dispel",heal="Heal",shield="Protect",off="Clicks only"}
local function button(parent,title,x,y,w,click)
    local b=CreateFrame("Button",nil,parent,"UIPanelButtonTemplate")
    b:SetPoint("TOPLEFT",x,y)
    b:SetSize(w,24)
    b:SetText(title)
    b:SetScript("OnClick",click)
    return b
end

local function title(x,y,w,text)
    local t=L.label(frame,"GameFontNormalSmall",x,y,w)
    t:SetText(text)
    return t
end

local function change(fn)
    if L.locked() then draw(); return end
    fn()
    L.rebuild()
    L.bindAll()
    L.visibility()
    L.invalidate()
    draw()
end

local function key()
    return L.modifiers[mod][1]..mouse
end

local function selectRole(owner,spell)
    if L.locked() then return end
    local options={{false,"Automatic"},{"off","Clicks only"},{"buff","Group buff"},{"hot","Heal over time"},
        {"Magic","Dispel magic"},{"Poison","Cure poison"},{"Curse","Remove curse"},{"Disease","Cure disease"}}
    local function selectEntry(k)
        change(function()
            L.db.roles[spell.name]=k or nil
            if spell.kind=="blessing" then
                if k=="buff" then L.db.blessing=spell.name
                elseif not k and spell.family[L.db.blessing] then L.db.blessing=nil end
            end
        end)
    end
    if MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(owner,function(_,root)
            for _,entry in ipairs(options) do
                local k=entry[1]
                root:CreateButton(entry[2],function() selectEntry(k) end)
            end
        end)
    elseif EasyMenu then
        frame.menu=frame.menu or CreateFrame("Frame","ForeverLifelineOptions",UIParent,"UIDropDownMenuTemplate")
        local list={}
        for _,entry in ipairs(options) do
            local k=entry[1]
            list[#list+1]={text=entry[2],notCheckable=true,func=function() selectEntry(k) end}
        end
        EasyMenu(list,frame.menu,owner,0,0,"MENU")
    end
end

local function spellTip(owner)
    if not owner.spell then return end
    local tip=UI.beginTooltip(owner)
    if tip and tip.SetSpellByID then tip:SetSpellByID(owner.spell.id); tip:Show() end
end

draw=function()
    local locked=L.locked()
    local query=frame.search:GetText():lower()
    local list={}
    for _,spell in ipairs(L.list) do
        if spell.name:lower():find(query,1,true) or tostring(spell.id)==query then list[#list+1]=spell end
    end
    local pages=math.max(1,math.ceil(#list/perPage))
    page=math.min(pages,math.max(1,page))
    for i,b in ipairs(frame.modifiers) do UI.selectButton(b,i==mod) end
    for i,b in ipairs(frame.binds) do
        local k=L.modifiers[mod][1]..i
        local spell,name=L.binding(k)
        b:SetText(spell and UI.iconText(spell.icon,spell.name,15) or (name and (name.." (unlearned)") or "Unbound"))
        UI.selectButton(b,i==mouse)
    end
    frame.assign:SetText(locked and "Bindings locked during combat" or
        ("Choose a spell for "..(mod==1 and "" or L.modifiers[mod][2].." + ")..L.buttons[mouse][1]))
    for i,row in ipairs(frame.rows) do
        local spell=list[(page-1)*perPage+i]
        row.pick.spell=spell
        row.pick:SetShown(spell~=nil)
        row.role:SetShown(spell~=nil)
        if spell then
            row.pick:SetText(UI.iconText(spell.icon,spell.name,17))
            row.role:SetText(roleTitles[spell.role] or spell.removes or "Clicks only")
            row.pick:SetEnabled(not locked)
            row.role:SetEnabled(not locked)
            UI.selectButton(row.pick,L.binding(key())==spell)
        end
    end
    frame.empty:SetShown(#list==0)
    frame.page:SetText(page.." / "..pages)
    frame.prev:SetEnabled(page>1)
    frame.next:SetEnabled(page<pages)
    for _,b in ipairs(frame.actions) do b:SetEnabled(not locked) end
    for _,entry in ipairs(frame.toggles) do
        local enabled=L.db[entry.key]==true
        if entry.key=="dispel" or entry.key=="hot" then enabled=L.db[entry.key]~=false end
        if entry.key=="hidden" then enabled=not enabled end
        entry.button:SetText(entry.title.."   "..(enabled and "On" or "Off"))
        UI.selectButton(entry.button,enabled)
    end
end

local function create()
    frame=CreateFrame("Frame","ForeverLifelineSettings",UIParent,"BackdropTemplate")
    frame:SetSize(704,484)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart",frame.StartMoving)
    frame:SetScript("OnDragStop",frame.StopMovingOrSizing)
    frame:Hide()
    UISpecialFrames[#UISpecialFrames+1]="ForeverLifelineSettings"
    UI.surface(frame)
    UI.heading(frame,"Forever Lifeline",UI.logo,32)
    local close=CreateFrame("Button",nil,frame,"UIPanelCloseButton")
    close:SetPoint("TOPRIGHT",-4,-3)
    close:SetScript("OnClick",function() frame:Hide() end)
    UI.region(frame,12,-46,302,374,"panel")
    UI.region(frame,320,-46,372,374,"panel")
    title(23,-57,275,"1   Choose a mouse binding")
    frame.assign=title(331,-57,350,"")
    frame.modifiers,frame.binds,frame.actions,frame.toggles,frame.rows={},{},{},{},{}
    for i,m in ipairs(L.modifiers) do
        frame.modifiers[i]=button(frame,m[2],21+(i-1)*71,-79,69,function() mod=i; draw() end)
    end
    for i,mb in ipairs(L.buttons) do
        local y=-113-(i-1)*29
        title(24,y-6,62,mb[1])
        frame.binds[i]=button(frame,"",87,y,217,function() mouse=i; draw() end)
    end
    frame.actions[1]=button(frame,"Unbind",21,-262,137,function()
        change(function() L.db.bindings[key()]=false end)
    end)
    frame.actions[2]=button(frame,"Use default",162,-262,142,function()
        change(function() L.db.bindings[key()]=nil end)
    end)
    title(23,-303,273,"Group frames and prompts")
    local function toggle(k,t,x,y)
        local b=button(frame,"",x,y,139,function()
            change(function()
                if k=="hot" or k=="dispel" then L.db[k]=L.db[k]==false else L.db[k]=not L.db[k] end
            end)
        end)
        table.insert(frame.actions,b)
        table.insert(frame.toggles,{key=k,title=t,button=b})
    end
    toggle("hidden","Frames",21,-326)
    toggle("solo","Show solo",165,-326)
    toggle("hot","HoT first",21,-356)
    toggle("dispel","Dispels",165,-356)
    title(23,-392,275,"S = Shift    C = Ctrl    A = Alt    M = Middle")
    title(332,-86,52,"Search")
    local search=CreateFrame("EditBox",nil,frame,"InputBoxTemplate")
    frame.search=search
    search:SetSize(292,24)
    search:SetPoint("TOPLEFT",386,-79)
    search:SetMaxLetters(80)
    search:SetAutoFocus(false)
    search:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
    search:SetScript("OnTextChanged",function() page=1; draw() end)
    for i=1,perPage do
        local row={}
        local y=-112-(i-1)*27
        row.pick=button(frame,"",329,y,241,function(self)
            change(function() L.db.bindings[key()]=self.spell.name end)
        end)
        row.pick:SetScript("OnEnter",spellTip)
        row.pick:SetScript("OnLeave",UI.hideTooltip)
        row.role=button(frame,"",573,y,110,function(self) selectRole(self,row.pick.spell) end)
        frame.rows[i]=row
    end
    frame.empty=title(335,-155,310,"No matching learned spells.")
    frame.prev=button(frame,"Previous",329,-386,95,function() page=page-1; draw() end)
    frame.next=button(frame,"Next",588,-386,95,function() page=page+1; draw() end)
    frame.page=title(481,-393,82,"")
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel",function(_,delta) page=page+(delta>0 and -1 or 1); draw() end)
    title(17,-432,675,"Choose a spell to bind it. Use its right-hand menu to change its prompt role or exclude it from buffs.")
    title(17,-453,675,"Move and resize both layouts in WoW Edit Mode. Buff next takes one click per cast outside combat.")
end

function L.settings()
    if not frame then create() end
    if frame:IsShown() then frame:Hide() else draw(); frame:Show() end
end

function L.redrawSettings()
    if frame and frame:IsShown() then draw() end
end
