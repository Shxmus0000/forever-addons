local _, O = ...
local UI, icon = O.SuiteUI, "Interface\\Icons\\INV_Letter_15"
local tabs = {"Browse orders", "My requests", "My crafting"}
local state = {open="Open", accepted="Confirmed", cancelled="Cancelled", mailed="Mailed",
    prepared="Prepared at mailbox", sending="Awaiting mail confirmation", review="Review delivery", crafting="Crafting"}
local panel, selected, page, tab, verify = nil, nil, 1, 1, nil

local function label(parent,x,y,w,font)
    local f = parent:CreateFontString(nil,"OVERLAY",font or "GameFontHighlight")
    f:SetPoint("TOPLEFT",x,y); f:SetWidth(w); f:SetJustifyH("LEFT")
    return f
end
local function button(parent,text,x,y,w,fn)
    local b = CreateFrame("Button",nil,parent,"UIPanelButtonTemplate")
    b:SetSize(w,24); b:SetPoint("TOPLEFT",x,y); b:SetText(text); b:SetScript("OnClick",fn)
    return b
end
local function edit(parent,title,x,w,default)
    label(parent,x,0,w,"GameFontNormalSmall"):SetText(title)
    local e = CreateFrame("EditBox",nil,parent,"InputBoxTemplate")
    e:SetPoint("TOPLEFT",x+4,-16); e:SetSize(w-8,24); e:SetAutoFocus(false); e:SetText(default)
    e:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
    return e
end
local function progress(j)
    if j.state == "accepted" and not j.confirmed then return "Waiting for crafter acknowledgement" end
    if j.state == "crafting" then
        return j.done == j.qty and "Ready for mailbox" or string.format("%d of %d crafted",j.done,j.qty)
    end
    if j.state == "accepted" and j.delivery then return state[j.delivery] or state.accepted end
    return state[j.state]
end
local function showResult(ok, err)
    O.notice = err
    O.Draw()
    return ok
end
local function run(fn,j)
    local ok, result, err = pcall(fn,j)
    if not ok then
        O.Interrupt("The client interrupted the mail action. Check the draft and delivery.")
        return showResult(nil,O.notice or "The client could not complete this action.")
    end
    return showResult(result,err)
end

local function details(r)
    local lines = {r.qty .. " × " .. O.ItemName(r.item) .. "  ·  " .. O.Money(r.cod) .. " total COD  ·  Crafter supplies materials",
        "Requester: " .. r.owner .. (r.crafter and ("    Crafter: " .. r.crafter) or "")}
    local recipe = r.recipe or O.Known(r.item)
    if recipe then
        local mats, amounts = O.Materials(recipe,r.qty), {}
        for id,n in pairs(mats) do amounts[#amounts+1] = n .. " × " .. O.ItemName(id) end
        table.sort(amounts)
        lines[#lines+1] = "Recipe: " .. recipe.name .. "    Materials: " .. table.concat(amounts,", ")
        local cost = O.Estimate(mats)
        if cost then
            lines[#lines+1] = O.Money(r.cod) .. " payment  ·  " .. O.Money(cost) .. " estimated materials  ·  "
                .. O.Money(r.cod-cost) .. " left before postage"
        elseif ForeverProfitPlansAPI then lines[#lines+1] = "Material estimate unavailable for this quantity." end
    elseif tab == 1 then lines[#lines+1] = "Open your profession to record learned recipes and materials." end
    if r.reason then lines[#lines+1] = r.reason end
    return table.concat(lines,"\n")
end

local function action()
    local r = selected
    if not r then return end
    if tab == 1 then
        local ok, err = O.Claim(r)
        return showResult(ok,err or "Waiting for the requester's confirmation.")
    elseif tab == 2 then O.Cancel(r); O.Draw()
    elseif r.state == "prepared" then run(O.Send,r)
    elseif r.state == "review" then
        if verify ~= r then
            verify = r
            return showResult(true,"Check with the requester first. Confirm only if the previous parcel was never sent.")
        end
        verify = nil
        run(O.Reopen,r)
    else run(O.Prepare,r) end
end

function O.Draw()
    if not panel or not panel:IsShown() then return end
    local rows = {}
    local collection = tab == 1 and O.board or tab == 2 and O.db.requests or O.db.jobs
    for k,r in pairs(collection) do
        if tab == 1 and GetTime() - r.seen > 180 then collection[k] = nil
        elseif tab ~= 1 or not O.db.knownOnly or O.Known(r.item) then rows[#rows+1] = r end
    end
    table.sort(rows,function(a,b)
        if a.id == b.id then return a.owner < b.owner end
        return a.id > b.id
    end)
    local pages = math.max(1,math.ceil(#rows/4))
    page = math.max(1,math.min(page,pages))
    if O.focusJob then
        for index,r in ipairs(rows) do
            if r == O.focusJob then selected,page = r,math.ceil(index/4); break end
        end
        O.focusJob = nil
    end
    local seen
    for i,row in ipairs(panel.rows) do
        local r = rows[(page-1)*4+i]
        row.order = r; row:SetShown(r ~= nil)
        if r then
            if selected == r then seen = true end
            row:SetText(r.qty .. " × " .. O.ItemName(r.item) .. "   ·   " .. O.Money(r.cod) .. " total COD   ·   "
                .. r.owner .. "   ·   " .. (tab == 1 and (O.db.pending[r.key] and "Claim pending" or "Open") or progress(r)))
        end
    end
    if not seen then selected,verify = rows[(page-1)*4+1],nil end
    for _,row in ipairs(panel.rows) do if row.order then UI.selectButton(row,selected == row.order) end end
    panel.page:SetText(page.." / "..pages)
    panel.prev:SetEnabled(page>1); panel.next:SetEnabled(page<pages)
    panel.empty:SetText(#rows == 0 and ({"No open orders. Refresh to ask online requesters.",
        "Your posted requests will appear here.","Confirmed crafting jobs will appear here."})[tab] or "")
    panel.post:SetShown(tab==2); panel.refresh:SetShown(tab~=3); panel.filter:SetShown(tab==1)
    panel.refresh:SetText(tab==2 and "Sync status" or "Refresh orders")
    panel.filter:SetText("Recipes I know: " .. (O.db.knownOnly and "on" or "off"))
    panel.details:SetText(selected and details(selected) or "")
    panel.notice:SetText(O.notice or "")
    local r, text = selected
    if r then
        if tab == 1 then text = O.db.pending[r.key] and "Retry claim" or "Take order"
        elseif tab == 2 and r.state == "open" then text = "Cancel request"
        elseif tab == 3 then
            if r.state == "crafting" and r.done == r.qty then text = "Prepare parcel"
            elseif r.state == "prepared" then text = "Send for " .. O.Money(r.cod) .. " total COD"
            elseif r.state == "review" then text = verify == r and "I verified it was never sent" or "Review before retry" end
        end
    end
    panel.action:SetShown(text ~= nil); if text then panel.action:SetText(text) end
    for i,b in ipairs(panel.tabs) do UI.selectButton(b,i==tab) end
end

local function go(i)
    tab,page,selected,verify,O.notice = i,1,nil,nil,nil
    O.Draw()
end

local function build()
    panel = CreateFrame("Frame","ForeverCraftOrdersFrame",UIParent,"BackdropTemplate")
    panel:SetSize(688,500); panel:SetPoint("CENTER"); panel:SetFrameStrata("DIALOG")
    panel:SetClampedToScreen(true); panel:SetMovable(true); panel:EnableMouse(true); panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart",panel.StartMoving); panel:SetScript("OnDragStop",panel.StopMovingOrSizing)
    UI.surface(panel); UI.heading(panel,"Forever Craft Orders",icon)
    local close = CreateFrame("Button",nil,panel,"UIPanelCloseButton")
    close:SetPoint("TOPRIGHT",-2,-2); close:SetScript("OnClick",function() panel:Hide() end)
    panel.tabs, panel.rows = {},{}
    for i,name in ipairs(tabs) do panel.tabs[i] = button(panel,name,12+(i-1)*146,-40,140,function() go(i) end) end
    panel.filter = button(panel,"",12,-77,166,function() O.db.knownOnly = not O.db.knownOnly; page=1; O.Draw() end)
    panel.refresh = button(panel,"",538,-77,136,function()
        O.Sync()
        if tab == 1 then showResult(O.Announce(O.refreshText)) else O.Draw() end
    end)
    panel.post = CreateFrame("Frame",nil,panel)
    panel.post:SetPoint("TOPLEFT",16,-68); panel.post:SetSize(502,51)
    local item = edit(panel.post,"Item ID or item link",0,191,"")
    local qty = edit(panel.post,"Quantity",202,68,"1")
    local gold = edit(panel.post,"Total COD (gold)",282,103,"0")
    button(panel.post,"Post request",393,-16,112,function()
        local input, price = item:GetText(),gold:GetText()
        local id = tonumber(input:match("item:(%d+)") or input:match("^%s*(%d+)%s*$"))
        local whole, frac = price:match("^(%d+)%.(%d+)$")
        local copper = price:match("^%d+$") and tonumber(price)*10000
        if whole and #frac <= 4 then copper = tonumber(whole)*10000 + tonumber(frac .. string.rep("0",4-#frac)) end
        local r, err = O.Post(id,qty:GetText(),copper)
        if r then selected,page = r,1; item:ClearFocus(); qty:ClearFocus(); gold:ClearFocus() end
        showResult(r,err)
    end)
    UI.region(panel,12,-126,664,129,"inset")
    for i=1,4 do
        panel.rows[i] = button(panel,"",16,-129-(i-1)*31,656,function(self)
            selected,verify,O.notice = self.order,nil,nil; O.Draw()
        end)
    end
    panel.empty = label(panel,24,-146,625)
    panel.prev = button(panel,"Previous",12,-261,90,function() page=page-1; O.Draw() end)
    panel.page = label(panel,114,-267,74)
    panel.next = button(panel,"Next",180,-261,90,function() page=page+1; O.Draw() end)
    panel.details = label(panel,17,-303,650)
    panel.action = button(panel,"",14,-431,230,action)
    panel.notice = label(panel,16,-461,651,"GameFontNormalSmall")
    if UISpecialFrames then table.insert(UISpecialFrames,"ForeverCraftOrdersFrame") end
end

function O.Open(i)
    if not panel then build() end
    panel:Show(); go(i or 1)
end

function O.MailboxReady()
    local ready
    for _,j in pairs(O.db.jobs) do
        if j.state == "crafting" and j.done == j.qty then
            if ready then O.Open(3); return end
            ready = j
        end
    end
    if ready then
        O.focusJob = ready
        O.Open(3)
        run(O.Prepare,ready)
    end
end

function O.Launcher()
    O.launcher = O.launcher or UI.launcher({title="Forever Craft Orders",icon=icon,x=1,y=1,
        settings=function() return O.db end, target="Noticeboard",rightTarget="My crafting",
        click=function() if panel and panel:IsShown() then panel:Hide() else O.Open(1) end end,
        rightClick=function() O.Open(3) end})
end
SLASH_FOREVERCRAFTORDERS1="/fco"
SLASH_FOREVERCRAFTORDERS2="/craftorders"
SlashCmdList.FOREVERCRAFTORDERS = function() O.Open(1) end
