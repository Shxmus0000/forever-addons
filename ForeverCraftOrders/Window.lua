local _, O = ...
local UI, icon = O.SuiteUI, O.SuiteUI.logo
local button,art = O.OrderButton,O.OrderIcons
local tabs = {"Browse orders", "My requests", "My crafting","Offering crafts"}
local state = {open="Open", accepted="Confirmed", cancelled="Cancelled", mailed="Mailed",
    prepared="Prepared at mailbox", sending="Awaiting mail confirmation", review="Review delivery", crafting="Crafting"}
local panel, selected, page, tab, verify = nil, nil, 1, 1, nil
local composing,watching = false,false

local function label(parent,x,y,w,font)
    local f = parent:CreateFontString(nil,"OVERLAY",font or "GameFontHighlight")
    f:SetPoint("TOPLEFT",x,y); f:SetWidth(w); f:SetJustifyH("LEFT")
    return f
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

local function itemLink(id, quantity)
    return "|Hitem:" .. id .. "|h" .. UI.iconText(O.ItemIcon(id),quantity .. " × " .. O.ItemName(id)) .. "|h"
end

local function details(r)
    local lines = {itemLink(r.item,r.qty) .. "  ·  " .. O.OfferPrice(r.cod,r.deliveryFee) .. "  ·  Crafter supplies materials",
        (tab==4 and "Offered by: " or "Requester: ") .. r.owner .. (r.crafter and ("    Crafter: " .. r.crafter)
            or r.seller and ("    Requested from: "..r.seller) or r.offerID and "    Requested from your offer" or "")}
    local recipe = r.recipe or O.Known(r.item)
    if recipe then
        local mats, amounts = O.Materials(recipe,r.qty), {}
        for id in pairs(mats) do amounts[#amounts+1] = id end
        table.sort(amounts,function(a,b) return O.ItemName(a) < O.ItemName(b) end)
        for i,id in ipairs(amounts) do amounts[i] = itemLink(id,mats[id]) end
        if #amounts > 0 then lines[#lines+1] = "Materials: " .. table.concat(amounts,", ") end
        local cost = O.Estimate(mats)
        if cost then
            lines[#lines+1] = O.Money(cost) .. " estimated materials  ·  "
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
    elseif tab == 2 then
        if r.state=="mailed" then O.StartDraft(r.item,r.qty,r.cod) else O.Cancel(r); O.Draw() end
    elseif tab==4 then
        if r.owner==O.me then O.Withdraw(r); O.Draw()
        else O.StartDraft(r.item,r.qty,r.cod,r) end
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
    O.DrawPins()
    if not panel or not panel:IsShown() then return end
    for i,b in ipairs(panel.tabs) do UI.selectButton(b,i==tab) end
    panel.picker:SetShown(composing); panel.watchEditor:SetShown(watching); panel.board:SetShown(not composing and not watching)
    if composing or watching then return end
    local rows = {}
    local collection = tab == 1 and O.board or tab == 2 and O.db.requests or tab==3 and O.db.jobs or O.offers
    if tab==4 then for _,offer in pairs(O.db.offers) do rows[#rows+1]=offer end end
    for k,r in pairs(collection) do
        if (tab == 1 or tab==4) and GetTime() - r.seen > 180 then collection[k] = nil
        elseif tab ~= 1 or not O.db.knownOnly or O.Known(r.item) then rows[#rows+1] = r end
    end
    table.sort(rows,function(a,b)
        if a.id == b.id then return a.owner < b.owner end
        local timeA,seqA = a.id:match("^(%d+)%-(%d+)$")
        local timeB,seqB = b.id:match("^(%d+)%-(%d+)$")
        if timeA ~= timeB then return tonumber(timeA) > tonumber(timeB) end
        return tonumber(seqA) > tonumber(seqB)
    end)
    local pages = math.max(1,math.ceil(#rows/4))
    page = math.max(1,math.min(page,pages))
    if O.focusOrder then
        for index,r in ipairs(rows) do
            if r == O.focusOrder then selected,page = r,math.ceil(index/4); break end
        end
        O.focusOrder = nil
    end
    local seen
    for i,row in ipairs(panel.rows) do
        local r = rows[(page-1)*4+i]
        row.order = r
        O.SetHoverItem(row,r and r.item)
        row:SetShown(r ~= nil)
        if r then
            if selected == r then seen = true end
            row:SetText(UI.iconText(O.ItemIcon(r.item),r.qty .. " × " .. O.ItemName(r.item)) .. "   ·   " .. O.Money(r.cod) .. " total COD   ·   "
                .. r.owner .. "   ·   " .. (tab==4 and O.DeliveryLabel(r.deliveryFee) or tab == 1 and (O.db.pending[r.key] and "Claim pending" or "Open") or progress(r)))
        end
    end
    if not seen then selected,verify = rows[(page-1)*4+1],nil end
    for _,row in ipairs(panel.rows) do if row.order then UI.selectButton(row,selected == row.order) end end
    panel.page:SetText(page.." / "..pages)
    panel.prev:SetEnabled(page>1); panel.next:SetEnabled(page<pages)
    panel.empty:SetText(#rows == 0 and ({"No open orders. Refresh to ask online requesters.",
        "Your posted requests will appear here.","Confirmed crafting jobs will appear here.","Refresh to find offers from online crafters."})[tab] or "")
    panel.post:SetShown(tab==2 or tab==4); panel.refresh:SetShown(tab~=3); panel.filter:SetShown(tab==1)
    panel.post:SetText(tab==4 and "New offer" or "New request")
    panel.refresh:SetText(tab==2 and "Sync status" or tab==4 and "Refresh offers" or "Refresh orders")
    panel.watch:SetShown(tab==1)
    panel.pin:SetShown(tab==3 and selected~=nil and selected.state~="mailed")
    panel.pin:SetText(selected and selected.pinned and "Unpin job" or "Pin job")
    panel.filter:SetText("Recipes I know: " .. (O.db.knownOnly and "on" or "off"))
    if panel.detailOwner.order ~= selected then UI.hideTooltip(panel.detailOwner) end
    panel.detailOwner.order = selected
    panel.details:SetText(selected and details(selected) or "")
    panel.notice:SetText(O.notice or "")
    local r, text = selected
    if r then
        if tab == 1 then text = O.db.pending[r.key] and "Retry claim" or "Take order"
        elseif tab == 2 and r.state == "open" then text = "Cancel request"
        elseif tab == 2 and r.state == "mailed" then text = "Order again"
        elseif tab==4 then text=r.owner==O.me and "Withdraw offer" or "Request this offer"
        elseif tab == 3 then
            if r.state == "crafting" and r.done == r.qty then text = "Prepare parcel"
            elseif r.state == "prepared" then text = "Send for " .. O.Money(r.cod) .. " total COD"
            elseif r.state == "review" then text = verify == r and "I verified it was never sent" or "Review before retry" end
        end
    end
    panel.action:SetShown(text ~= nil)
    if text then
        panel.action:SetText(text)
        panel.action.menuIcon:SetTexture(tab == 1 and art.claim or tab == 2 and (r.state=="mailed" and art.new or art.remove)
            or tab==4 and (r.owner==O.me and art.remove or art.new)
            or r.state == "review" and art.review or r.state == "prepared" and art.mail or art.parcel)
    end
end

local function go(i)
    composing,watching = false,false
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
    local tabIcons = {art.browse,art.requests,art.crafting,art.vendor}
    for i,name in ipairs(tabs) do
        panel.tabs[i] = button(panel,name,12+(i-1)*150,-40,146,function() go(i) end,tabIcons[i])
    end
    local board = CreateFrame("Frame",nil,panel)
    board:SetPoint("TOPLEFT",panel,"TOPLEFT",0,-70); board:SetSize(688,430)
    panel.board = board
    panel.filter = button(board,"",12,-7,180,function() O.db.knownOnly = not O.db.knownOnly; page=1; O.Draw() end,art.filter)
    panel.watch = button(board,"Watch for work",201,-7,171,function() watching=true; O.Draw() end,art.browse)
    panel.watchEditor=O.CreateWatchEditor(panel,function() go(1) end)
    panel.refresh = button(board,"",532,-7,142,function()
        O.Sync()
        if tab == 1 or tab==4 then showResult(O.Announce(tab==4 and O.findOffersText or O.refreshText)) else O.Draw() end
    end,art.refresh)
    panel.post = button(board,"New request",12,-7,152,function() panel.picker:SetMode(tab==4); composing=true; O.Draw() end,art.new)
    panel.picker = O.CreateRequestPicker(panel,function() go(tab) end,function(orders,offering)
        composing,O.focusOrder = false,orders[#orders]
        local message=offering and "Craft offer posted." or #orders == 1 and "Request posted." or (#orders .. " requests posted, each with its own total COD.")
        if #orders==1 and orders[1].seller then message="Requested from "..orders[1].seller..". Stay online for confirmation." end
        showResult(true,message)
    end)
    UI.region(board,12,-56,664,129,"inset")
    for i=1,4 do
        panel.rows[i] = button(board,"",16,-59-(i-1)*31,656,function(self)
            selected,verify,O.notice = self.order,nil,nil; O.Draw()
        end)
        O.BindItemHover(panel.rows[i])
    end
    panel.empty = label(board,24,-76,625)
    panel.prev = button(board,"Previous",12,-191,96,function() page=page-1; O.Draw() end,art.previous)
    panel.page = label(board,119,-197,68)
    panel.next = button(board,"Next",180,-191,90,function() page=page+1; O.Draw() end,art.next)
    local detailOwner = CreateFrame("Frame",nil,board)
    detailOwner:SetPoint("TOPLEFT",17,-233); detailOwner:SetSize(650,126)
    detailOwner:EnableMouse(true)
    detailOwner:SetHyperlinksEnabled(true)
    detailOwner:SetScript("OnHyperlinkEnter",function(self,link)
        O.ShowItem(self,tonumber(link:match("^item:(%d+)$")))
    end)
    detailOwner:SetScript("OnHyperlinkLeave",UI.hideTooltip)
    detailOwner:SetScript("OnHide",UI.hideTooltip)
    panel.detailOwner = detailOwner
    panel.details = label(detailOwner,0,0,650)
    if ForeverProfitPlansAPI and ForeverProfitPlansAPI.RegisterPriceListener then
        ForeverProfitPlansAPI.RegisterPriceListener(function()
            if selected and board:IsVisible() then panel.details:SetText(details(selected)) end
        end)
    end
    panel.action = button(board,"",14,-361,246,action,art.claim)
    panel.pin = button(board,"Pin job",273,-361,156,function() if selected then showResult(O.TogglePin(selected)) end end,art.requests)
    panel.notice = label(board,16,-391,651,"GameFontNormalSmall")
    if UISpecialFrames then table.insert(UISpecialFrames,"ForeverCraftOrdersFrame") end
end

function O.StartDraft(item,qty,cod,offer,spell,profession)
    O.Open(2)
    panel.picker:SetMode(false); composing=true; O.Draw()
    return panel.picker:AddItem(item,qty or 1,cod or 0,offer,spell,profession)
end
ForeverCraftOrdersAPI = {
    CanRequest=function(item) return O.db and O.Entry(item)~=nil end,
    Request=function(item,spell,profession)
        if O.db and O.Entry(item) then return O.StartDraft(item,1,0,nil,spell,profession) end
    end,
}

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
        O.focusOrder = ready
        O.Open(3)
        run(O.Prepare,ready)
    end
end

function O.Launcher()
    O.launcher = O.launcher or UI.launcher({title="Forever Craft Orders",icon=icon,x=.6293,y=.7771,
        settings=function() return O.db end, target="Noticeboard",rightTarget="My crafting",
        click=function() if panel and panel:IsShown() then panel:Hide() else O.Open(1) end end,
        rightClick=function() O.Open(3) end})
end
SLASH_FOREVERCRAFTORDERS1="/fco"
SLASH_FOREVERCRAFTORDERS2="/craftorders"
SlashCmdList.FOREVERCRAFTORDERS = function() O.Open(1) end
