local _, B = ...
local UI=B.SuiteUI
local frame,launcher,redraw
local filters={sort="name"}
local tab,page="Items",1
local ROWS=12
local xs={48,330,397,524,700}
local widths={275,60,120,169,181}

local function label(parent,font,x,y,width)
    local t=parent:CreateFontString(nil,"OVERLAY",font)
    t:SetPoint("TOPLEFT",x,y); t:SetWidth(width); t:SetJustifyH("LEFT"); t:SetWordWrap(false)
    return t
end

local function button(parent,title,x,y,width,click)
    local b=CreateFrame("Button",nil,parent,"UIPanelButtonTemplate")
    b:SetSize(width,24); b:SetPoint("TOPLEFT",x,y); b:SetText(title); b:SetScript("OnClick",click)
    return b
end

local function tip(owner,title,lines)
    local t=UI.beginTooltip(owner,"ANCHOR_RIGHT")
    if not t then return end
    UI.tooltipTitle(t,title,UI.logo)
    for _,line in ipairs(lines) do UI.tooltipBody(t,line) end
    t:Show()
end

local function menu(owner,entries,choose)
    if MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(owner,function(_,root)
            if root.SetScrollMode then root:SetScrollMode(320) end
            for _,entry in ipairs(entries) do
                local key=entry[1]
                root:CreateButton(entry[2],function() choose(key) end)
            end
        end)
    elseif EasyMenu then
        frame.menu=frame.menu or CreateFrame("Frame","ForeverBankAltChoices",UIParent,"UIDropDownMenuTemplate")
        local options={}
        for _,entry in ipairs(entries) do
            local key=entry[1]
            options[#options+1]={text=entry[2],notCheckable=true,func=function() choose(key) end}
        end
        EasyMenu(options,frame.menu,owner,0,0,"MENU")
    end
end

local function characters(all)
    local entries={}
    for key,c in pairs(B.db.characters) do
        if type(c)=="table" then entries[#entries+1]={key,B.ownerName(c)..(B.db.bankAlt==key and " (bank alt)" or "")} end
    end
    table.sort(entries,function(a,b) return a[2]<b[2] end)
    if all then table.insert(entries,1,{false,"All recorded characters"}) end
    return entries
end

local function categories(sub)
    local seen,entries={},{{false,sub and "All subcategories" or "All categories"}}
    for _,source in ipairs(B.sources(filters.character)) do
        for _,item in ipairs(source.snapshot.items) do
            local _,category=B.info(item)
            local name=sub and item.subcategory or category
            if name and name~="" and (not sub or not filters.category or filters.category==category) and not seen[name] then
                seen[name]=true; entries[#entries+1]={name,name}
            end
        end
    end
    table.sort(entries,function(a,b) if not a[1] then return true end; if not b[1] then return false end; return a[2]<b[2] end)
    return entries
end

local function selectFilter(key,value)
    filters[key]=value or nil
    if key=="category" then filters.subcategory=nil end
    page=1; redraw()
end

local function itemTip(owner,row)
    local t=UI.beginTooltip(owner,"ANCHOR_RIGHT")
    if not t then return end
    if row.item.link and t.SetHyperlink then pcall(t.SetHyperlink,t,row.item.link) end
    local s=row.source.snapshot
    UI.tooltipBody(t," ")
    UI.tooltipTitle(t,row.count.." saved · "..s.label,UI.logo)
    UI.tooltipBody(t,row.source.owner.." · "..B.age(s.at))
    if s.warning then UI.tooltipBody(t,s.warning) end
    if s.kind=="guild" then UI.tooltipBody(t,"Guild property; withdrawals depend on your permissions.") end
    if s.kind=="auctions" then UI.tooltipBody(t,"Listed items; this is a saved auction snapshot.") end
    if row.expired then UI.tooltipBody(t,"Expected expiry has passed. Open this storage to check its current state.") end
    for i,item in ipairs(row.details) do
        if i<=10 then
            UI.tooltipBody(t,item.count.." × "..(item.place or s.label))
            if item.cod then UI.tooltipBody(t,"COD "..B.money(item.cod).." for the entire mail message") end
        end
    end
    if #row.details>10 then UI.tooltipBody(t,(#row.details-10).." more stacks in this location") end
    UI.tooltipBody(t,"Shift-click to link this item. Saved data changes when that character visits the storage.")
    t:Show()
end

redraw=function()
    if not frame then return end
    local selected=filters.character and B.db.characters[filters.character]
    frame.character:SetText(selected and B.ownerName(selected) or "All recorded characters")
    local alt=B.db.bankAlt and B.db.characters[B.db.bankAlt]
    frame.bankAlt:SetText(alt and ("Bank alt: "..(alt.name or "Unknown")) or "Choose bank alt")
    local personal,known,unknown=0,0,0
    for key,c in pairs(B.db.characters) do
        if type(c)=="table" and (not filters.character or key==filters.character) then
            if c.money~=nil then personal=personal+c.money; known=known+1 else unknown=unknown+1 end
        end
    end
    frame.summary:SetText("Saved personal gold: "..B.money(personal).."  ·  "..known.." recorded"..(unknown>0 and (", "..unknown.." unknown") or "").."  ·  Shared and guild funds shown separately")
    UI.selectButton(frame.items,tab=="Items"); UI.selectButton(frame.storage,tab~="Items")
    local items=tab=="Items"
    for _,control in ipairs({frame.location,frame.category,frame.quality,frame.search,frame.searchLabel,frame.subcategory,frame.available,frame.reset}) do control:SetShown(items) end
    local kind="All storage"
    for _,entry in ipairs(B.kinds) do if entry[1]==filters.kind then kind=entry[2] end end
    frame.location:SetText(kind); frame.category:SetText(filters.category or "All categories")
    frame.subcategory:SetText(filters.subcategory or "All subcategories")
    frame.quality:SetText(filters.quality~=nil and (_G["ITEM_QUALITY"..filters.quality.."_DESC"] or ("Quality "..filters.quality)) or "All qualities")
    UI.selectButton(frame.available,filters.available)
    local data=items and B.rows(filters) or B.storageRows(filters.character)
    local pages=math.max(1,math.ceil(#data/ROWS)); page=math.max(1,math.min(page,pages))
    local titles=items and {"Item","Quantity","Category","Storage","Character / guild"} or {"Character / guild","","Storage","Saved amount","Updated"}
    for i,title in ipairs(titles) do frame.headers[i]:SetText(title) end
    for i,row in ipairs(frame.rows) do
        local record=data[(page-1)*ROWS+i]
        row:SetShown(record~=nil)
        if record then
            if items then
                local color=ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[record.item.quality or 1]
                local name=record.name
                if color and color.hex then name=color.hex..name.."|r" end
                local s=record.source.snapshot
                local state=record.expired and " (expired?)" or record.item.cod and " (COD)" or ""
                local cells={name,tostring(record.count),record.category,s.label..state..(s.warning and " *" or ""),record.source.owner}
                for j,t in ipairs(cells) do row.cells[j]:SetText(t) end
                row.icon:SetTexture(record.item.icon or 134400); row.icon:Show()
                row:SetScript("OnEnter",function(self) itemTip(self,record) end)
                row:SetScript("OnClick",function()
                    if IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then ChatEdit_InsertLink(record.item.link) end
                end)
            else
                local cells={record[1],"",record[2],record[3],record[4]}
                for j,t in ipairs(cells) do row.cells[j]:SetText(t) end
                row.icon:Hide()
                row:SetScript("OnEnter",function(self) tip(self,record[1],{record[2],record[3],record[4],record[5]}) end)
                row:SetScript("OnClick",nil)
            end
        end
    end
    frame.empty:SetShown(#data==0)
    frame.empty:SetText("No saved items match these filters. Log into your bank alt and open its storage to record it.")
    frame.prev:SetEnabled(page>1); frame.next:SetEnabled(page<pages)
    frame.page:SetText(page.." / "..pages.." · "..#data..(items and " item rows" or " storage records"))
    frame.note:SetText(items and "Hover for exact locations and last seen. Guild tabs are recorded as you select them. Shared account storage is included." or
        "Snapshots update on this PC when you visit storage. Select each guild tab and open My Auctions to record them.")
end

local function create()
    frame=CreateFrame("Frame","ForeverBankAltFrame",UIParent,"BackdropTemplate")
    frame:SetSize(900,570); frame:SetPoint("CENTER"); frame:SetFrameStrata("DIALOG"); frame:SetClampedToScreen(true)
    frame:SetMovable(true); frame:EnableMouse(true); frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart",frame.StartMoving); frame:SetScript("OnDragStop",frame.StopMovingOrSizing)
    frame:Hide(); table.insert(UISpecialFrames,"ForeverBankAltFrame")
    UI.surface(frame); UI.heading(frame,"Forever Bank Alt",UI.logo,34)
    local close=CreateFrame("Button",nil,frame,"UIPanelCloseButton"); close:SetPoint("TOPRIGHT",-4,-3)
    close:SetScript("OnClick",function() frame:Hide() end)
    frame.items=button(frame,"Items",12,-42,100,function() tab="Items"; page=1; redraw() end)
    frame.storage=button(frame,"Gold & storage",117,-42,140,function() tab="Storage"; page=1; redraw() end)
    frame.bankAlt=button(frame,"Choose bank alt",520,-42,205,function(owner)
        menu(owner,characters(false),function(key) B.designate(key); selectFilter("character",key) end)
    end)
    frame.current=button(frame,"Use this character",730,-42,158,function() B.designate(B.currentKey); selectFilter("character",B.currentKey) end)
    frame.summary=label(frame,"GameFontHighlightSmall",16,-79,868)
    frame.character=button(frame,"",12,-103,250,function(owner) menu(owner,characters(true),function(k) selectFilter("character",k) end) end)
    frame.location=button(frame,"",267,-103,190,function(owner) menu(owner,B.kinds,function(k) selectFilter("kind",k) end) end)
    frame.category=button(frame,"",462,-103,233,function(owner) menu(owner,categories(),function(k) selectFilter("category",k) end) end)
    frame.quality=button(frame,"",700,-103,188,function(owner)
        local entries={{false,"All qualities"}}
        for i=0,7 do entries[#entries+1]={i,_G["ITEM_QUALITY"..i.."_DESC"] or ("Quality "..i)} end
        menu(owner,entries,function(k) selectFilter("quality",k) end)
    end)
    frame.searchLabel=label(frame,"GameFontNormalSmall",16,-143,50); frame.searchLabel:SetText("Search")
    frame.search=CreateFrame("EditBox",nil,frame,"InputBoxTemplate"); frame.search:SetAutoFocus(false)
    frame.search:SetSize(192,24); frame.search:SetPoint("TOPLEFT",66,-137); frame.search:SetMaxLetters(100)
    frame.search:SetScript("OnTextChanged",function(self) filters.search=self:GetText(); page=1; redraw() end)
    frame.search:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
    frame.subcategory=button(frame,"",267,-137,190,function(owner) menu(owner,categories(true),function(k) selectFilter("subcategory",k) end) end)
    frame.available=button(frame,"Hide COD / auctions / expired",462,-137,233,function() filters.available=not filters.available; page=1; redraw() end)
    frame.reset=button(frame,"Reset filters",700,-137,90,function()
        filters={character=filters.character,sort="name"}; frame.search:SetText(""); page=1; redraw()
    end)
    frame.refresh=button(frame,"Refresh",795,-137,93,function() B.refreshAccessible(); redraw() end)
    frame.refresh:SetScript("OnEnter",function(self) tip(self,"Refresh accessible storage",{"Reads this character's accessible storage.","Other characters keep their last saved snapshots.","Open My Auctions in the Auction House to refresh owned listings."}) end)
    frame.refresh:SetScript("OnLeave",UI.hideTooltip)
    frame.rows,frame.headers={},{}
    for i,x in ipairs(xs) do
        local sort=({"name","count",false,"location","owner"})[i]
        frame.headers[i]=button(frame,"",x,-174,widths[i],function()
            if tab=="Items" and sort then filters.desc=filters.sort==sort and not filters.desc or false; filters.sort=sort; redraw() end
        end)
    end
    for i=1,ROWS do
        local row=CreateFrame("Button",nil,frame); row:SetSize(876,25); row:SetPoint("TOPLEFT",12,-203-(i-1)*25)
        local bg=row:CreateTexture(nil,"BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(.36,.31,.22,i%2==1 and .19 or .07)
        row.icon=row:CreateTexture(nil,"ARTWORK"); row.icon:SetSize(20,20); row.icon:SetPoint("LEFT",3,0)
        row.cells={}
        for j,x in ipairs(xs) do row.cells[j]=label(row,"GameFontHighlightSmall",x-12,-6,widths[j]-5) end
        row:SetScript("OnLeave",UI.hideTooltip); frame.rows[i]=row
    end
    frame.empty=label(frame,"GameFontHighlight",24,-242,850)
    frame.prev=button(frame,"Previous",12,-512,95,function() page=page-1; redraw() end)
    frame.next=button(frame,"Next",793,-512,95,function() page=page+1; redraw() end)
    frame.page=label(frame,"GameFontNormalSmall",365,-518,220)
    frame.note=label(frame,"GameFontHighlightSmall",16,-547,868)
    frame:EnableMouseWheel(true); frame:SetScript("OnMouseWheel",function(_,d) page=page+(d>0 and -1 or 1); redraw() end)
end

function B.refresh()
    if frame and frame:IsShown() then redraw() end
end

function B.open(all)
    if not B.db then return end
    if not frame then filters.character=B.db.bankAlt; create() end
    if all then filters.character=nil end
    redraw(); frame:Show()
end

function B.initWindow()
    local function toggle() if frame and frame:IsShown() then frame:Hide() else B.open() end end
    launcher=launcher or UI.launcher({title="Forever Bank Alt",icon=UI.logo,x=.9063,y=.4226,
        settings=function() return B.settings end,target="Saved inventory",click=toggle,
        rightTarget="All recorded characters",rightClick=function() B.open(true) end})
    SLASH_FOREVERBANKALT1="/fbankalt"
    SlashCmdList.FOREVERBANKALT=toggle
end
