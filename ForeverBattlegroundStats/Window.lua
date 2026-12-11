local _, S = ...
local UI = S.SuiteUI
local frame, db, launcher, redraw
local tabs = {"Overview","Trends","Battlegrounds","History","Teams","Players","Player detail"}
local page, tab, scope, field, map = 1,"Overview",1,"damageDone",nil
local match, playerKey, sideFilter
local selected, relation = {},"team"
local ROWS, W, H = 10, 760, 495
local cols = {16,242,374,501,626}
local widths = {220,128,123,122,118}
local dash = "—"

local function fmt(n)
    if n == nil then return dash end
    if n ~= math.floor(n) then return ("%.1f"):format(n) end
    return BreakUpLargeNumbers and tostring(BreakUpLargeNumbers(n)) or tostring(n)
end

local function duration(s)
    if not s then return dash end
    return ("%dm %02ds"):format(math.floor(s/60),math.floor(s%60))
end

local function stamp(m)
    return date and date("%d %b %H:%M",m.ended) or tostring(m.ended)
end

local function teamName(side)
    if side == 0 then return FACTION_HORDE or "Horde" end
    if side == 1 then return FACTION_ALLIANCE or "Alliance" end
    return dash
end

local function label(parent,font,x,y,width)
    local t = parent:CreateFontString(nil,"OVERLAY",font)
    t:SetPoint("TOPLEFT",x,y); t:SetWidth(width); t:SetJustifyH("LEFT"); t:SetWordWrap(false)
    return t
end

local function button(parent,text,x,y,width,click)
    local b = CreateFrame("Button",nil,parent,"UIPanelButtonTemplate")
    b:SetSize(width,24); b:SetPoint("TOPLEFT",x,y); b:SetText(text); b:SetScript("OnClick",click)
    return b
end

local function pick(t)
    tab,page = t,1
    if frame and frame.people then frame.people:Hide() end
    redraw()
end

local function selectMatch(m,t)
    match,playerKey,sideFilter = m,m.selfKey,4
    pick(t or "Players")
end

local function menu(owner,entries,choose)
    if MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(owner,function(_,root)
            if root.SetScrollMode then root:SetScrollMode(300) end
            for _,entry in ipairs(entries) do
                local key = entry[1]
                root:CreateButton(entry[2],function() choose(key) end)
            end
        end)
    elseif EasyMenu and UIDropDownMenu_CreateInfo then
        frame.menu = frame.menu or CreateFrame("Frame","ForeverBattlegroundStatsChoices",UIParent,"UIDropDownMenuTemplate")
        local options = {}
        for _,entry in ipairs(entries) do
            local key = entry[1]
            options[#options+1] = {text=entry[2],notCheckable=true,func=function() choose(key) end}
        end
        EasyMenu(options,frame.menu,owner,0,0,"MENU")
    end
end

local function tip(owner,title,lines)
    local t = UI.beginTooltip(owner,"ANCHOR_RIGHT")
    if not t then return end
    UI.tooltipTitle(t,title,UI.logo)
    for _,line in ipairs(lines) do UI.tooltipBody(t,line) end
    t:Show()
end

local function record(cells,click,lines)
    return {cells=cells,click=click,lines=lines}
end

local function queueText(m)
    local group = m.queuedGroup
    if not group then return "Queue group unknown" end
    if #group.members == 0 and group.complete then return "Queued solo" end
    local names = {}
    for _,person in ipairs(group.members) do names[#names+1] = person.name or person.guid end
    table.sort(names)
    return "Queued with "..table.concat(names,", ")..(group.complete and "" or " (partial roster)")
end

local function filtered(mapName)
    return S.history(db.matches,mapName,selected,relation)
end

local function coverage(avg)
    if avg.count == 0 then return dash end
    return fmt(avg.mean)..(avg.count < avg.games and ("  (%d/%d)"):format(avg.count,avg.games) or "")
end

local function summaryText(matches)
    local w,l,d,u = S.outcomes(matches)
    local known=w+l+d
    local pct=known>0 and ("%.1f%% wins"):format(100*w/known) or "Win rate unavailable"
    return ("%d games    %dW   %dL   %d draws    %s"):format(#matches,w,l,d,pct)..(u>0 and ("    %d unknown"):format(u) or "")
end

local function outcomeRate(matches,n)
    local w,l,d = S.outcomes(matches,n)
    if w+l+d == 0 then return dash end
    return ("%.1f%%"):format(100*w/(w+l+d))
end

local function overview(matches,metrics)
    local rows = {record({"Win rate",outcomeRate(matches),outcomeRate(matches,5),outcomeRate(matches,10),dash})}
    for _,f in ipairs(metrics) do
        local all = S.summary(matches,scope,f[1],nil,selected)
        local five = S.summary(matches,scope,f[1],5,selected)
        local ten = S.summary(matches,scope,f[1],10,selected)
        local isRate = f[1]=="damagePerMin" or f[1]=="healingPerMin" or f[1]=="killDeathRatio"
        local key = f[1]
        rows[#rows+1] = record({f[2],fmt(isRate and all.mean or all.total),coverage(five),coverage(ten),fmt(all.best)},
            function() field=key; pick("Trends") end,
            {("%d of %d saved games reported a complete value."):format(all.count,all.games),
             isRate and "All saved shows the mean per game." or "All saved sums recorded games.",
             "Click to see this trend."})
    end
    return {"Statistic","All saved","Last 5 avg","Last 10 avg","Game high"},rows
end

local function history(matches)
    local rows = {}
    local view = scope
    for _,m in ipairs(matches) do
        local game = m
        rows[#rows+1] = record({m.name,S.result(m),duration(m.seconds),fmt(S.value(m,view,"damageDone",selected)),fmt(S.value(m,view,"healingDone",selected))},
            function() selectMatch(game) end,{stamp(m),queueText(m),"Click to inspect the scoreboard."})
    end
    return {"Battleground","Result","Duration",view==1 and "Your damage" or "Group damage",view==1 and "Your healing" or "Group healing"}, rows
end

local function battlegrounds(matches)
    local groups,names,rows={},{},{}
    for _,m in ipairs(matches) do
        if not groups[m.name] then groups[m.name]={}; names[#names+1]=m.name end
        table.insert(groups[m.name],m)
    end
    table.sort(names)
    for _,name in ipairs(names) do
        local zone=name
        local games=groups[name]
        rows[#rows+1]=record({name,tostring(#games),outcomeRate(games),coverage(S.summary(games,scope,"damageDone",nil,selected)),
            coverage(S.summary(games,scope,"healingDone",nil,selected))},function() map=zone; match=nil; pick("Overview") end,
            {summaryText(games),"Click for this battleground's rolling averages."})
    end
    return {"Battleground","Games","Win rate","Avg damage","Avg healing"},rows
end

local function observed(m,s,k)
    local total,sub,n = S.value(m,s,k)
    if total then return fmt(total) end
    return sub and (fmt(sub).."*") or dash
end

local function teams(m)
    local rows = {}
    for _,f in ipairs(S.metrics({m})) do
        rows[#rows+1] = record({f[2],fmt(S.value(m,1,f[1])),observed(m,2,f[1]),observed(m,3,f[1]),observed(m,4,f[1])})
    end
    if m.rated then
        for _,f in ipairs({{"rating","Team rating"},{"ratingNew","Final rating"},{"ratingMMR","Team MMR"}}) do
            local mine,other = m.teams[m.team],m.team and m.teams[1-m.team]
            rows[#rows+1] = record({f[2],dash,fmt(mine and mine[f[1]]),fmt(other and other[f[1]]),dash})
        end
    end
    return {"Statistic","You","Your team","Opponents","Both teams"},rows
end

local function players(m,metric)
    local rows = {}
    for _,entry in ipairs(S.rankRows(m,sideFilter or 4,field)) do
        local key,r = entry.key,entry.row
        rows[#rows+1] = record({r.name or "Unknown player",fmt(entry.value),teamName(r.faction),r.className or r.classToken or dash,r.talentSpec or dash},
            function() playerKey=key; pick("Player detail") end,{"Click for this player's full match statistics."})
    end
    return {"Player",metric,"Faction","Class","Spec"},rows
end

local function detail(m)
    local r = m.players[playerKey] or S.personal(m)
    local rows = {}
    if r then
        local fields = S.metrics({m})
        if m.rated then for _,f in ipairs(S.ratings) do fields[#fields+1]=f end end
        for _,f in ipairs(fields) do
            local v = S.rowValue(m,r,f[1])
            local rank,known,above = nil,0,0
            for _,other in pairs(m.players) do
                local value = S.rowValue(m,other,f[1])
                if value and v then
                    known = known+1
                    if value>v then above=above+1 end
                end
            end
            if known>0 then rank=("#%d / %d"):format(above+1,known) end
            local ownScope = r.faction ~= nil and m.team ~= nil and (r.faction == m.team and 2 or 3)
            local total = ownScope and f[1]~="killDeathRatio" and S.value(m,ownScope,f[1])
            rows[#rows+1]=record({f[2],fmt(v),rank or dash,total and total>0 and v and ("%.1f%%"):format(100*v/total) or dash,""})
        end
        rows[#rows+1]=record({"Honour level",fmt(r.honorLevel),"","",""})
        rows[#rows+1]=record({"Race",r.raceName or dash,"","",""})
        local assigned = ({[1]="Tank",[2]="Healer",[4]="Damage"})[r.roleAssigned]
        if r.roleAssigned ~= nil then rows[#rows+1]=record({"Assigned role",assigned or fmt(r.roleAssigned),"","",""}) end
    end
    return {"Statistic","Value","Visible rank","Team share",""},rows
end

local function graph(matches,metric)
    local bars,n,maxVal = frame.bars,math.min(10,#matches),nil
    local values = {}
    for i=1,n do
        local v = S.value(matches[n-i+1],scope,field,selected)
        values[i]=v
        if v~=nil then maxVal=math.max(maxVal or v,v) end
    end
    for i,b in ipairs(bars) do
        b:SetShown(i<=n)
        if i<=n then
            local m,v=matches[n-i+1],values[i]
            local h=v and math.max(2,math.floor(160*v/math.max(1,maxVal))) or 0
            b.fill:SetShown(v~=nil); b.fill:SetHeight(math.max(1,h))
            b.value:SetText(fmt(v)); b.value:ClearAllPoints(); b.value:SetPoint("BOTTOM",b,"BOTTOM",0,h+4)
            b.caption:SetText("#"..(n-i+1))
            b:SetScript("OnEnter",function(self) tip(self,m.name,{stamp(m).."   "..S.result(m),metric.."   "..fmt(v)}) end)
            b:SetScript("OnClick",function() selectMatch(m) end)
        end
    end
    frame.graphTitle:SetText(metric.."   ·   "..S.scopes[scope])
    frame.graphNote:SetText(n>0 and ("Oldest to newest    ·    #1 is the latest    ·    Peak "..fmt(maxVal)) or "")
end

redraw = function()
    if not frame then return end
    local agg = tab=="Overview" or tab=="Trends" or tab=="History" or tab=="Battlegrounds"
    local matches=filtered(tab~="Battlegrounds" and map or nil)
    if not match then match=matches[1] end
    local metrics=S.metrics(agg and matches or (match and {match} or {}))
    local metric
    for _,f in ipairs(metrics) do if f[1]==field then metric=f[2] end end
    if not metric then field,metric="damageDone","Damage" end
    for name,b in pairs(frame.tabs) do
        UI.selectButton(b,name==tab)
        b:SetEnabled(name~="Player detail" or (match and (match.players[playerKey] or S.personal(match))) ~= nil)
    end
    frame.map:SetShown(agg and tab~="Battlegrounds"); frame.map:SetText(map or "All battlegrounds")
    frame.scope:SetShown(agg or tab=="Players")
    frame.scope:SetText(tab=="Players" and S.scopes[sideFilter or 4] or S.scopes[scope])
    frame.metric:SetShown(tab=="Trends" or tab=="Players"); frame.metric:SetText(metric)
    frame.reselect:SetShown(not agg); frame.reselect:SetText("Choose match")
    frame.playedWith:SetShown(agg)
    frame.playedWith:SetText(#selected>0 and ("Played with ("..#selected..")") or "Played with — anyone")
    frame.relation:SetShown(agg); frame.relation:SetText(relation=="queued" and "Queued together" or "Same team")
    local names={}
    for _,person in ipairs(selected) do names[#names+1]=person.name or person.guid end
    local selectionText = #selected>0 and table.concat(names,", ") or "Select players to filter matches."
    frame.selection:SetShown(agg); frame.selection:SetText(selectionText)
    frame.queueInfo:SetShown(not agg); frame.queueInfo:SetText(match and queueText(match) or "")
    frame.subtitle:SetText(agg and summaryText(matches) or (match and (match.name.."   ·   "..stamp(match).."   ·   "..S.result(match).."   ·   "..duration(match.seconds)) or "No match selected"))
    local headers, rows = {},{}
    if tab=="Overview" then headers,rows=overview(matches,metrics)
    elseif tab=="History" then headers,rows=history(matches)
    elseif tab=="Battlegrounds" then headers,rows=battlegrounds(matches)
    elseif tab=="Teams" and match then headers,rows=teams(match)
    elseif tab=="Players" and match then headers,rows=players(match,metric)
    elseif tab=="Player detail" and match then
        headers,rows=detail(match)
        local r=match.players[playerKey] or S.personal(match)
        if r then frame.subtitle:SetText((r.name or "Player").."   ·   "..match.name.."   ·   "..stamp(match)) end
    end
    frame.plot:SetShown(tab=="Trends" and #matches>0)
    if tab=="Trends" and #matches>0 then graph(matches,metric) end
    local pages=math.max(1,math.ceil(#rows/ROWS))
    page=math.max(1,math.min(pages,page))
    for i,h in ipairs(frame.headers) do h:SetText(headers[i] or "") end
    for i,row in ipairs(frame.rows) do
        local item=rows[(page-1)*ROWS+i]
        row:SetShown(item~=nil and #db.matches>0 and (not agg or #matches>0))
        if item then
            for j,c in ipairs(row.cells) do c:SetText(item.cells[j] or "") end
            row:SetScript("OnClick",item.click)
            row:SetScript("OnEnter",item.lines and function(self) tip(self,item.cells[1],item.lines) end or nil)
        end
    end
    frame.prev:SetShown(page>1); frame.next:SetShown(page<pages)
    frame.page:SetText(pages>1 and ("%d / %d"):format(page,pages) or "")
    local empty=#db.matches==0 and "Finish a battleground on this character to record your first match."
        or (agg and #matches==0 and "No saved matches match these filters.")
        or (tab=="Players" and #rows==0 and "No player rows were available for this selection.")
    frame.empty:SetText(empty or "")
    local notes={Overview="Click a statistic for its trend. Fractions show games with a complete value.",
        Trends="Hover a bar for the exact value. Click it to open that match.",
        History="Newest first. Click a match to see its players and objectives.",
        Battlegrounds="Click a battleground to see its totals and rolling averages.",
        Teams="* Partial subtotal from visible players. A dash means the value is unavailable.",
        Players="Sorted highest first. Click a player for objectives, ranks and team shares.",
        ["Player detail"]="Ranks compare players with a recorded value. Team shares require complete team totals."}
    frame.note:SetText(agg and relation=="queued" and #selected>0 and
        "Uses recorded queue groups. Matches with unknown queue membership are excluded." or notes[tab])
end

local function selectPeople()
    local panel=frame.people
    if panel then panel:SetShown(not panel:IsShown()); if panel:IsShown() then panel.refresh() end; return end
    panel=CreateFrame("Frame",nil,frame,"BackdropTemplate")
    frame.people=panel
    panel:SetSize(440,324); panel:SetPoint("TOPLEFT",frame,"TOPLEFT",12,-160)
    panel:SetFrameLevel(frame:GetFrameLevel()+20); panel:EnableMouse(true); UI.surface(panel)
    label(panel,"GameFontNormal",12,-12,416):SetText("Search players and select everyone to include")
    panel.search=CreateFrame("EditBox",nil,panel,"InputBoxTemplate")
    panel.search:SetSize(410,24); panel.search:SetPoint("TOPLEFT",16,-36); panel.search:SetAutoFocus(false)
    panel.search:SetScript("OnEscapePressed",function(self) self:ClearFocus(); panel:Hide() end)
    panel.rows={}
    local offset=0
    local function changed()
        page,match=1,nil
        if #selected==0 and scope==5 then scope=1 end
        redraw(); panel.refresh()
    end
    local function selectionIndex(person)
        for i,entry in ipairs(selected) do if S.identityKey(entry)==S.identityKey(person) then return i end end
    end
    panel.refresh=function()
        local people=S.companions(db.matches,relation)
        local known={}
        for _,person in ipairs(people) do known[S.identityKey(person)]=true end
        for _,person in ipairs(selected) do if not known[S.identityKey(person)] then people[#people+1]=person end end
        local visible={}
        local query=(panel.search:GetText() or ""):lower()
        for _,person in ipairs(people) do
            if (person.name or person.guid):lower():find(query,1,true) then visible[#visible+1]=person end
        end
        offset=math.min(offset,math.max(0,math.ceil(#visible/8)-1))
        for i,row in ipairs(panel.rows) do
            local person=visible[offset*8+i]
            row:SetShown(person~=nil)
            if person then
                row:SetText((selectionIndex(person) and "[x] " or "[ ] ")..(person.name or person.guid))
                row:SetScript("OnClick",function()
                    local index=selectionIndex(person)
                    if index then table.remove(selected,index)
                    else
                        if #selected==0 then scope=5 end
                        selected[#selected+1]=person
                    end
                    changed()
                end)
                row:SetScript("OnEnter",function(self) tip(self,person.name or person.guid,{person.guid or "Recorded by name", "All selected players must match."}) end)
            end
        end
        panel.empty:SetText(#visible==0 and (relation=="queued" and "No recorded queue companions match your search." or "No recorded teammates match your search.") or "")
        panel.prev:SetEnabled(offset>0); panel.next:SetEnabled((offset+1)*8<#visible)
    end
    for i=1,8 do
        panel.rows[i]=button(panel,"",12,-68-(i-1)*25,416,function() end)
        panel.rows[i]:SetScript("OnLeave",UI.hideTooltip)
    end
    panel.empty=label(panel,"GameFontHighlightSmall",12,-80,416)
    panel.prev=button(panel,"Previous",12,-284,83,function() offset=offset-1; panel.refresh() end)
    panel.next=button(panel,"Next",101,-284,70,function() offset=offset+1; panel.refresh() end)
    button(panel,"Clear",246,-284,83,function() selected={}; changed() end)
    button(panel,"Done",335,-284,93,function() panel.search:ClearFocus(); panel:Hide() end)
    panel.search:SetScript("OnTextChanged",function() offset=0; panel.refresh() end)
    panel.search:SetText(""); panel.refresh()
end

local function create()
    frame=CreateFrame("Frame","ForeverBattlegroundStatsFrame",UIParent,"BackdropTemplate")
    frame:SetSize(W,H); frame:SetPoint("CENTER"); frame:SetClampedToScreen(true)
    frame:SetFrameStrata("DIALOG"); frame:EnableMouse(true); frame:SetMovable(true); frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart",frame.StartMoving); frame:SetScript("OnDragStop",frame.StopMovingOrSizing)
    frame:SetScale(math.min(1,UIParent:GetWidth()/W,UIParent:GetHeight()/H))
    table.insert(UISpecialFrames,"ForeverBattlegroundStatsFrame")
    UI.surface(frame); UI.heading(frame,"Forever Battleground Stats",UI.logo,34)
    local close=CreateFrame("Button",nil,frame,"UIPanelCloseButton"); close:SetPoint("TOPRIGHT",-4,-3)
    close:SetScript("OnClick",function() frame:Hide() end)
    frame.tabs,frame.rows,frame.headers,frame.bars={},{},{},{}
    for i,t in ipairs(tabs) do
        local name=t
        frame.tabs[name]=button(frame,name,12+(i-1)*105,-40,103,function() pick(name) end)
    end
    frame.subtitle=label(frame,"GameFontNormalLarge",16,-77,730)
    frame.map=button(frame,"",12,-101,221,function(owner)
        local entries,seen={{false,"All battlegrounds"}},{}
        for _,m in ipairs(db.matches) do if not seen[m.name] then
            seen[m.name]=true; entries[#entries+1]={m.name,m.name}
        end end
        menu(owner,entries,function(k) map=k or nil; page=1; match=nil; redraw() end)
    end)
    frame.reselect=button(frame,"",12,-101,221,function() pick("History") end)
    frame.scope=button(frame,"",240,-101,146,function(owner)
        local entries={}
        for i,labelText in ipairs(S.scopes) do
            if i<5 or (tab~="Players" and #selected>0) then entries[#entries+1]={i,labelText} end
        end
        menu(owner,entries,function(k) if tab=="Players" then sideFilter=k else scope=k end; page=1; redraw() end)
    end)
    frame.metric=button(frame,"",391,-101,219,function(owner)
        menu(owner,S.metrics(tab=="Players" and match and {match} or filtered(map)),function(k) field=k; page=1; redraw() end)
    end)
    frame.playedWith=button(frame,"",12,-135,221,selectPeople)
    frame.playedWith:SetScript("OnEnter",function(self)
        local names={}
        for _,person in ipairs(selected) do names[#names+1]=person.name or person.guid end
        if #names==0 then names[1]="Select one or more recorded players." end
        tip(self,"Played with",names)
    end)
    frame.playedWith:SetScript("OnLeave",UI.hideTooltip)
    frame.relation=button(frame,"",240,-135,146,function(owner)
        menu(owner,{{"team","Same team"},{"queued","Queued together"}},function(k)
            relation=k; page=1; match=nil
            if frame.people then frame.people:Hide() end
            redraw()
        end)
    end)
    frame.selection=label(frame,"GameFontHighlightSmall",397,-141,347)
    frame.queueInfo=button(frame,"",12,-135,732,function(self)
        if match then tip(self,"Queue group",{queueText(match)}) end
    end)
    frame.queueInfo:SetScript("OnLeave",UI.hideTooltip)
    for i,x in ipairs(cols) do frame.headers[i]=label(frame,"GameFontNormalSmall",x,-176,widths[i]) end
    for i=1,ROWS do
        local row=CreateFrame("Button",nil,frame)
        row:SetSize(W-24,23); row:SetPoint("TOPLEFT",12,-194-(i-1)*24)
        local bg=row:CreateTexture(nil,"BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(.36,.31,.22,i%2==1 and .19 or .07)
        row.cells={}
        for j,x in ipairs(cols) do row.cells[j]=label(row,"GameFontHighlightSmall",x-12,-5,widths[j]) end
        row:SetScript("OnLeave",UI.hideTooltip); frame.rows[i]=row
    end
    frame.plot=CreateFrame("Frame",nil,frame); frame.plot:SetSize(W-24,250); frame.plot:SetPoint("TOPLEFT",12,-174)
    frame.graphTitle=label(frame.plot,"GameFontNormal",4,-4,710)
    frame.graphNote=label(frame.plot,"GameFontHighlightSmall",4,-234,710)
    local axis=frame.plot:CreateTexture(nil,"BACKGROUND"); axis:SetSize(720,1); axis:SetPoint("TOPLEFT",4,-210); axis:SetColorTexture(.55,.50,.38,1)
    for i=1,10 do
        local b=CreateFrame("Button",nil,frame.plot); b:SetSize(69,186); b:SetPoint("BOTTOMLEFT",frame.plot,"TOPLEFT",5+(i-1)*72,-210)
        b.fill=b:CreateTexture(nil,"ARTWORK"); b.fill:SetWidth(49); b.fill:SetPoint("BOTTOM"); b.fill:SetColorTexture(.23,.65,.76,1)
        b.value=b:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
        b.caption=b:CreateFontString(nil,"OVERLAY","GameFontNormalSmall"); b.caption:SetPoint("TOP",b,"BOTTOM",0,-4)
        b:SetScript("OnLeave",UI.hideTooltip); frame.bars[i]=b
    end
    frame.empty=label(frame,"GameFontHighlight",16,-229,725)
    frame.note=label(frame,"GameFontHighlightSmall",16,-467,730)
    frame.prev=button(frame,"Previous",12,-435,83,function() page=page-1; redraw() end)
    frame.next=button(frame,"Next",665,-435,83,function() page=page+1; redraw() end)
    frame.page=label(frame,"GameFontNormalSmall",351,-440,70)
    frame:EnableMouseWheel(true); frame:SetScript("OnMouseWheel",function(_,d) page=page+(d>0 and -1 or 1); redraw() end)
end

function S.refresh()
    if frame and frame:IsShown() then redraw() end
end

local function open(latest)
    if not db then return end
    if not frame then create() end
    if latest then
        if db.matches[1] then selectMatch(db.matches[1],"Teams") else match=nil; pick("History") end
    end
    redraw(); frame:Show()
end

function S.initWindow(saved)
    db=saved
    local function toggle()
        if frame and frame:IsShown() then frame:Hide() else open() end
    end
    launcher=launcher or UI.launcher({title="Forever Battleground Stats",icon=UI.logo,x=.342,y=-.940,
        settings=function() return db end,target="Battleground statistics",click=toggle,
        rightTarget="Latest match",rightClick=function() open(true) end})
    SLASH_FOREVERBATTLEGROUNDSTATS1="/fbgstats"
    SlashCmdList.FOREVERBATTLEGROUNDSTATS=toggle
    ForeverBattlegroundStatsAPI={OpenLatest=function() open(true) end}
end
