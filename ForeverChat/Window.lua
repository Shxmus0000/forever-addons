local _,C=...
local UI=C.SuiteUI
local rowsPerPage=8
local draw

local function at(widget,x,y)
    widget:SetPoint("TOPLEFT",x,y)
    return widget
end
local function btn(parent,title,x,y,w,fn)
    return at(C.button(parent,title,w,24,fn),x,y)
end
local function label(parent,title,x,y,w)
    local s=at(C.label(parent,nil,w),x,y)
    s:SetText(title)
    return s
end

local function createSheet()
    local f=C.window("ForeverChatCopy",528,202,"Copy message")
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f.hint=label(f,"Press Ctrl+C to copy the full line. Esc closes this window.",14,-46,500)
    UI.region(f,12,-67,504,96,"inset")
    local scroll=at(CreateFrame("ScrollFrame",nil,f),18,-73)
    scroll:SetSize(492,84)
    local box=CreateFrame("EditBox",nil,scroll)
    box:SetWidth(492)
    box:SetMultiLine(true)
    box:SetFontObject(ChatFontNormal or GameFontHighlight)
    box:SetAutoFocus(false)
    box:SetScript("OnEscapePressed",function() f:Hide() end)
    box:SetScript("OnEnterPressed",function() f:Hide() end)
    scroll:SetScrollChild(box)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel",function(self,d)
        local limit=math.max(0,box:GetHeight()-self:GetHeight())
        self:SetVerticalScroll(math.max(0,math.min(limit,self:GetVerticalScroll()-d*30)))
    end)
    f.box,f.scroll=box,scroll
    f.done=btn(f,"Done",432,-170,84,function() f:Hide() end)
    f.previous=btn(f,"<",12,-170,28,function() f.index=f.index-1; f.update() end)
    f.next=btn(f,">",42,-170,28,function() f.index=f.index+1; f.update() end)
    f.pin=btn(f,"Pin",75,-170,350,function()
        local item=f.links[f.index]
        if not item then return end
        C.pin(item)
        C.updateControls()
        f:Hide()
        C.show("pins")
    end)
    function f.update()
        local item=f.links[f.index]
        f.pin:SetShown(item~=nil)
        f.previous:SetShown(#f.links>1)
        f.next:SetShown(#f.links>1)
        f.previous:SetEnabled(f.index>1)
        f.next:SetEnabled(f.index<#f.links)
        if item then
            local old=C.pins[item.key]
            local action="Pin "..item.profession.."  ·  "..item.author
            if old then
                if old.author==item.author then action="Update "..item.profession.."  ·  "..item.author
                else action="Replace "..old.author.." with "..item.author.."  ·  "..item.profession end
            end
            f.pin.caption:SetText(action)
            f.pin.mark:Show()
            f.title:SetText("Copy message  /  Profession "..f.index.." of "..#f.links)
        else f.title:SetText("Copy message") end
    end
    f:SetScript("OnHide",function()
        f.links=nil
        box:ClearFocus()
        box:SetText("")
    end)
    return f
end

function C.copy(entry)
    C.sheet=C.sheet or createSheet()
    local f=C.sheet
    f.index,f.links=1,entry.links
    f.update()
    f:Show()
    f.box:SetHeight(math.max(84,math.ceil(#entry.line/45)*19))
    f.box:SetText(entry.line)
    f.box:SetFocus()
    f.box:HighlightText()
    f.scroll:SetVerticalScroll(0)
end

local function open(row)
    local entry=row.entry
    if not entry then return end
    if entry.data then
        if not C.openPin(entry) then
            C.main.status:SetText("Use a plain left click to open the saved link. If it expired, pin a newer one.")
        end
    else C.copy(entry) end
end

local function rowTooltip(row)
    local item=row.entry
    if not item then return end
    local tip=UI.beginTooltip(row)
    if not tip then return end
    UI.tooltipTitle(tip,item.author or "Forever Chat",UI.logo)
    UI.tooltipBody(tip,item.line or item.profession)
    UI.tooltipBody(tip,item.data and "Click to open the original profession link." or
        (#item.links>0 and "Click to copy or pin a profession." or "Click to copy the full line."),"muted")
    tip:Show()
end

local function makeRow(f,i)
    local y=-117-(i-1)*35
    local row=at(C.button(f,"",588,33,open),12,y)
    row.base:SetColorTexture(unpack(i%2==0 and UI.colors.row or UI.colors.stripe))
    row.caption:ClearAllPoints()
    row.caption:SetPoint("LEFT",8,0)
    row.caption:SetJustifyH("LEFT")
    row:SetScript("OnEnter",rowTooltip)
    row:SetScript("OnLeave",UI.hideTooltip)
    row.action=btn(f,"",516,y-4,84,function()
        if not row.entry then return end
        if row.entry.data then
            local key=row.entry.key
            if C.pins[key]==row.entry then C.pins[key]=nil end
            C.updateControls()
            draw()
        else open(row) end
    end)
    return row
end

local hints={
    history="Click a line to copy it. Refresh reads the latest 500 messages in this chat tab.",
    mentions="Messages that mention your character by name. Your own posts are excluded.",
    links="Click a profession message to pin it. Use the arrows for multiple links.",
    pins="Click a profession to open it. Each pin lasts until replaced, removed or logout.",
}
local empty={
    history="No readable messages in this tab.",
    mentions="No mentions of your character in this tab.",
    links="No profession links in this tab. Try opening Find from Trade.",
    pins="Ctrl-click a profession message in chat, then choose Pin.",
}
draw=function()
    local f=C.main
    local query=f.search:GetText()
    local pins=f.mode=="pins"
    local list=pins and C.pinList(query) or C.filtered(f.history,f.mode,query)
    local pages=math.max(1,math.ceil(#list/rowsPerPage))
    f.page=math.max(1,math.min(f.page,pages))
    f.status:SetText(hints[f.mode])
    f.counter:SetText(#list.."   ·   Page "..f.page.." / "..pages)
    f.previous:SetEnabled(f.page>1)
    f.next:SetEnabled(f.page<pages)
    for k,tab in pairs(f.tabs) do tab.mark:SetShown(k==f.mode) end
    f.refresh:SetShown(not pins)
    f.empty:SetShown(#list==0)
    f.empty:SetText(query~="" and "No matches. Try a different search." or empty[f.mode])
    for i,row in ipairs(f.rows) do
        local item=list[(f.page-1)*rowsPerPage+i]
        row.entry=item
        row:SetShown(item~=nil)
        local action=item and (pins or #item.links>0)
        row.action:SetShown(action==true)
        row:SetWidth(action and 500 or 588)
        row.caption:SetWidth(action and 484 or 572)
        if item then
            if pins then
                row.caption:SetText("["..item.profession.."]   "..item.author)
                row.action.caption:SetText("Remove")
            else
                row.caption:SetText((item.line:gsub("[\r\n]"," ")))
                row.action.caption:SetText("Copy / Pin")
            end
            row.mark:SetShown(pins or item.mention==true)
        end
    end
    f.tint.caption:SetText(C.colours[C.db.accent][1])
    f.skin.caption:SetText(C.db.skin==false and "Classic" or "Forever")
    f.opacity.caption:SetText("Shade "..math.floor(C.db.opacity*100+.5).."%")
    f.tools.caption:SetText(C.db.tools==false and "Tools off" or "Tools on")
end

local function window()
    local f=C.window("ForeverChatWindow",612,508,"Forever Chat")
    C.main=f
    f.mode,f.page,f.history="history",1,{}
    f.tabs,f.rows={},{}
    for i,entry in ipairs({{"history","History"},{"mentions","Mentions"},{"links","Trade links"},{"pins","Profession pins"}}) do
        local key=entry[1]
        f.tabs[key]=btn(f,entry[2],12+(i-1)*148,-44,144,function() C.show(key,f.chat) end)
    end
    label(f,"Search",16,-87,51)
    f.search=at(CreateFrame("EditBox",nil,f,"InputBoxTemplate"),73,-80)
    f.search:SetSize(416,24)
    f.search:SetAutoFocus(false)
    f.search:SetMaxLetters(100)
    f.search:SetScript("OnEscapePressed",function(self) self:ClearFocus(); self:SetText("") end)
    f.search:SetScript("OnTextChanged",function() f.page=1; draw() end)
    f.refresh=btn(f,"Refresh",505,-80,95,function()
        f.history=C.history(f.chat)
        f.page=1
        draw()
    end)
    for i=1,rowsPerPage do f.rows[i]=makeRow(f,i) end
    f.empty=label(f,"",30,-177,548)
    f.empty:SetJustifyH("CENTER")
    f.previous=btn(f,"Previous",12,-405,83,function() f.page=f.page-1; draw() end)
    f.next=btn(f,"Next",99,-405,66,function() f.page=f.page+1; draw() end)
    f.counter=label(f,"",176,-411,156)
    f.status=label(f,"",14,-443,582)
    C.tint(f.status)
    f.skin=btn(f,"",12,-471,98,function() C.db.skin=C.db.skin==false; C.restyle(); draw() end)
    f.tint=btn(f,"",114,-471,96,function() C.cycle(); draw() end)
    f.opacity=btn(f,"",214,-471,103,function()
        C.db.opacity=C.db.opacity==.42 and .7 or C.db.opacity==.7 and .94 or .42
        C.restyle()
        draw()
    end)
    f.tools=btn(f,"",321,-471,95,function() C.db.tools=C.db.tools==false; C.updateControls(); draw() end)
    label(f,"Ctrl-click a chat line to copy",432,-477,165)
    f:SetScript("OnHide",function()
        f.search:ClearFocus()
        f.chat,f.history=nil,{}
        for _,row in ipairs(f.rows) do row.entry=nil; row.caption:SetText("") end
    end)
    return f
end

function C.show(mode,chat)
    local f=C.main or window()
    f.page,f.mode,f.chat=1,mode,chat or C.activeChat()
    f.history=mode=="pins" and {} or C.history(f.chat)
    f.search:ClearFocus()
    f.search:SetText("")
    draw()
    f:Show()
end

function C.toggle(mode)
    if C.main and C.main:IsShown() and C.main.mode==mode then C.main:Hide() else C.show(mode) end
end
