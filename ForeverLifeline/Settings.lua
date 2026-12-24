local _,L=...
local UI=L.SuiteUI
local frame,draw
local mod,mouse,page=1,1,1
local perPage=10
local roleTitles={hot="HoT",buff="Buff",blessing="Blessing",cleanse="Dispel",heal="Heal",shield="Protect",off="Clicks only"}
local function button(parent,title,x,y,w,click,list)
    local b=L.button(parent,title,click,nil,list)
    b:SetPoint("TOPLEFT",x,y)
    b:SetSize(w,24)
    return b
end

local function title(x,y,w,text,muted)
    local t=L.label(frame,muted and "GameFontHighlightSmall" or "GameFontNormal",x,y,w)
    t:SetText(text)
    if muted then t:SetTextColor(unpack(UI.colors.muted)) else L.accent(t) end
    return t
end

local function swatch(colour,i)
    local b=CreateFrame("Button",nil,frame)
    b:SetPoint("TOPLEFT",102+(i-1)*28,-380)
    b:SetSize(24,22)
    local outer=L.fill(b,"stripe")
    local inner=b:CreateTexture(nil,"ARTWORK")
    inner:SetPoint("TOPLEFT",4,-4)
    inner:SetPoint("BOTTOMRIGHT",-4,4)
    inner:SetColorTexture(unpack(colour))
    b.outline=outer
    b:SetScript("OnClick",function() L.selectColour(colour.name) end)
    b:SetScript("OnEnter",function(self)
        local tip=UI.beginTooltip(self,"ANCHOR_BOTTOM")
        if tip then UI.tooltipTitle(tip,colour.name); tip:Show() end
    end)
    b:SetScript("OnLeave",UI.hideTooltip)
    return b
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
    for i,b in ipairs(frame.modifiers) do L.selectButton(b,i==mod) end
    for i,b in ipairs(frame.binds) do
        local k=L.modifiers[mod][1]..i
        local spell,name=L.binding(k)
        b.caption:SetText(spell and UI.iconText(spell.icon,spell.name,17) or (name and (name.." (unlearned)") or "Unbound"))
        L.selectButton(b,i==mouse)
    end
    for i,swatchButton in ipairs(frame.colours) do
        local selected=L.colour==L.presets[i]
        swatchButton.outline:SetColorTexture(unpack(selected and UI.colors.body or UI.colors.stripe))
    end
    frame.assign:SetText(locked and "Bindings locked during combat" or
        ("Choose a spell for "..(mod==1 and "" or L.modifiers[mod][2].." + ")..L.buttons[mouse][1]))
    for i,row in ipairs(frame.rows) do
        local spell=list[(page-1)*perPage+i]
        row.pick.spell=spell
        row.pick:SetShown(spell~=nil)
        row.role:SetShown(spell~=nil)
        if spell then
            row.pick.caption:SetText(UI.iconText(spell.icon,spell.name,17))
            row.role.caption:SetText(roleTitles[spell.role] or spell.removes or "Clicks only")
            row.pick:SetEnabled(not locked)
            row.role:SetEnabled(not locked)
            L.selectButton(row.pick,L.binding(key())==spell)
        end
    end
    frame.empty:SetShown(#list==0)
    frame.page:SetText(#list>0 and ("%d–%d of %d"):format((page-1)*perPage+1,math.min(page*perPage,#list),#list) or "")
    frame.prev:SetEnabled(page>1)
    frame.next:SetEnabled(page<pages)
    for _,b in ipairs(frame.actions) do b:SetEnabled(not locked) end
    for _,entry in ipairs(frame.toggles) do
        local enabled=L.db[entry.key]==true
        if entry.key=="dispel" or entry.key=="hot" then enabled=L.db[entry.key]~=false end
        if entry.key=="hidden" then enabled=not enabled end
        entry.status:SetText(enabled and "On" or "Off")
        entry.status:SetTextColor(unpack(enabled and L.colour or UI.colors.muted))
        L.selectButton(entry.button,enabled)
    end
end

local function create()
    frame=CreateFrame("Frame","ForeverLifelineSettings",UIParent,"BackdropTemplate")
    frame:SetSize(704,462)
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
    local header=L.header(frame,"Forever Lifeline")
    local subtitle=L.text(header)
    subtitle:SetPoint("LEFT",header.title,"RIGHT",12,0)
    subtitle:SetTextColor(unpack(UI.colors.muted))
    subtitle:SetText("Spell bindings")
    local close=L.button(header,"×",function() frame:Hide() end)
    close:SetSize(24,20)
    close:SetPoint("RIGHT",-4,0)
    UI.region(frame,8,-38,299,27,"header")
    UI.region(frame,314,-38,382,27,"header")
    title(16,-45,275,"Mouse bindings")
    frame.assign=title(322,-45,364,"")
    frame.modifiers,frame.binds,frame.actions,frame.toggles,frame.rows,frame.colours={},{},{},{},{},{}
    for i,m in ipairs(L.modifiers) do
        frame.modifiers[i]=button(frame,m[2],8+(i-1)*75,-70,73,function() mod=i; draw() end)
    end
    for i,mb in ipairs(L.buttons) do
        local y=-100-(i-1)*29
        local b=button(frame,"",8,y,299,function() mouse=i; draw() end,true)
        b:SetHeight(27)
        b.caption:ClearAllPoints()
        b.caption:SetPoint("LEFT",77,0)
        b.caption:SetPoint("RIGHT",-6,0)
        local name=L.text(b)
        name:SetPoint("LEFT",9,0)
        name:SetTextColor(unpack(UI.colors.muted))
        name:SetText(mb[1])
        frame.binds[i]=b
    end
    frame.actions[1]=button(frame,"Unbind",8,-249,148,function()
        change(function() L.db.bindings[key()]=false end)
    end)
    frame.actions[2]=button(frame,"Use default",159,-249,148,function()
        change(function() L.db.bindings[key()]=nil end)
    end)
    UI.region(frame,8,-283,299,27,"header")
    title(16,-290,275,"Group frames and prompts")
    local function toggle(k,t,x,y)
        local b=button(frame,t,x,y,148,function()
            change(function()
                if k=="hot" or k=="dispel" then L.db[k]=L.db[k]==false else L.db[k]=not L.db[k] end
            end)
        end)
        b.caption:SetJustifyH("LEFT")
        b.caption:ClearAllPoints()
        b.caption:SetPoint("LEFT",9,0)
        local status=L.text(b,nil,"RIGHT")
        status:SetPoint("RIGHT",-9,0)
        table.insert(frame.actions,b)
        table.insert(frame.toggles,{key=k,button=b,status=status})
    end
    toggle("hidden","Frames",8,-315)
    toggle("solo","Show solo",159,-315)
    toggle("hot","HoT first",8,-342)
    toggle("dispel","Dispels",159,-342)
    title(16,-385,83,"UI colour")
    for i,colour in ipairs(L.presets) do frame.colours[i]=swatch(colour,i) end
    title(322,-76,57,"Search",true)
    local search=CreateFrame("EditBox",nil,frame,"InputBoxTemplate")
    frame.search=search
    search:SetSize(308,24)
    search:SetPoint("TOPLEFT",382,-70)
    search:SetMaxLetters(80)
    search:SetAutoFocus(false)
    search:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
    search:SetScript("OnTextChanged",function() page=1; draw() end)
    for i=1,perPage do
        local row={}
        local y=-100-(i-1)*27
        row.pick=button(frame,"",314,y,263,function(self)
            change(function() L.db.bindings[key()]=self.spell.name end)
        end,true)
        row.pick:SetScript("OnEnter",spellTip)
        row.pick:SetScript("OnLeave",UI.hideTooltip)
        row.role=button(frame,"",580,y,116,function(self) selectRole(self,row.pick.spell) end)
        row.role.caption:ClearAllPoints()
        row.role.caption:SetPoint("LEFT",4,0)
        row.role.caption:SetPoint("RIGHT",-20,0)
        local arrow=row.role:CreateTexture(nil,"ARTWORK")
        arrow:SetTexture("Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Up")
        arrow:SetSize(18,18)
        arrow:SetPoint("RIGHT",-2,0)
        frame.rows[i]=row
    end
    frame.empty=title(322,-133,350,"No matching learned spells.",true)
    frame.prev=button(frame,"<",642,-378,25,function() page=page-1; draw() end)
    frame.next=button(frame,">",670,-378,25,function() page=page+1; draw() end)
    frame.page=title(322,-384,305,"",true)
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel",function(_,delta) page=page+(delta>0 and -1 or 1); draw() end)
    UI.region(frame,8,-410,688,1,"border")
    title(12,-419,680,"Select a mouse button, then a spell. Use the menu beside a spell to change its role.",true)
    title(12,-438,680,"Move and resize frames in Edit Mode.   S = Shift    C = Ctrl    A = Alt    M = Middle",true)
end

function L.settings()
    if not frame then create() end
    if frame:IsShown() then frame:Hide() else draw(); frame:Show() end
end

function L.redrawSettings()
    if frame and frame:IsShown() then draw() end
end
