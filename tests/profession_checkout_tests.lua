local api = ForeverProfitPlansAPI
local function findControl(root, kind, text)
    if root.kind == kind and root:GetText() == text then return root end
    for _, child in ipairs(root.children) do
        local found = findControl(child, kind, text)
        if found then return found end
    end
end

test('workspace navigation generates a plan from live skill and credits bags and inbound mail', function()
    resetMarket()
    ROSTER, PROFESSION_ROWS = {1}, {{id=165, name="Leatherworking", rank=215, max=225}}
    GetProfessions = function() return 1 end
    GetProfessionInfo = function() return "Leatherworking", 0, PROFESSION_ROWS[1].rank, 225, 0, 0, 165 end
    FP.AccountMarket().inventory = nil
    BAGS[4304] = 10
    C_Item.GetItemCount = function(id) return BAGS[id] or 0 end
    FP.ConfirmShoppingPurchase(4304, 5)
    near(api.CountStock(4304),15)
    FP.Navigate("professions", nil, true)
    Click(assert(findControl(FP.professionsFrame, "Button", "Skill plan")))
    local view = ForeverProfessionPlansFrame
    assert(FP.frame.activeView == view and view.fpDocked and view.fpTitleIcon and view.fpWoWWindow)
    for _, command in ipairs({"plans","planning"}) do
        FP.ShowProfessions()
        SlashCmdList.FOREVERPROFIT(command)
        assert(FP.frame.activeView == view and FP.frame.tabs.planning.selected)
    end
    FP.ShowProfessions()
    local tab = FP.frame.tabs.planning
    assert(tab:GetText() == "Skill plans")
    Click(tab)
    assert(FP.frame.activeView == view and view:IsVisible())
    local range = ForeverProfessionPlansDB.ranges.Leatherworking
    local target = assert(findControl(view, "EditBox", tostring(range.target)))
    target:SetText("225")
    Click(findControl(view, "Button", "Generate plan"))
    assert(findControl(view, "FontString", "Leatherworking   215 to 225"))
    Click(findControl(view, "Button", "Shopping list"))
    local function hasRow(pattern)
        for _, f in ipairs(FRAMES) do
            if f.kind == "FontString" and f:IsVisible() and f:GetText():find(pattern,1,true) then return true end
        end
    end
    assert(hasRow("125 x Thick Leather") and hasRow("40 x Silken Thread"))
    FP.ahOpen = false
    local buyButton = assert(findControl(view, "Button", "Buy entire plan"))
    assert(buyButton:IsVisible() and not buyButton.fpAccent)
    Click(buyButton)
    assert(api.Status("Leatherworking/current/225"):find("Open the auction house",1,true))
    PROFESSION_ROWS[1].rank = 220
    PLAN_EVENTS(nil,"SKILL_LINES_CHANGED"); CLOCK=CLOCK+2; view:GetScript("OnUpdate")(view)
    assert(hasRow("55 x Thick Leather") and hasRow("20 x Silken Thread"))
    target:SetText("221")
    Click(findControl(view, "Button", "Buy entire plan"))
    assert(ForeverProfessionPlansDB.ranges.Leatherworking.target==221 and api.Status("Leatherworking/current/221"))
    target:SetText("999")
    Click(findControl(view, "Button", "Buy entire plan"))
    assert(ForeverProfessionPlansDB.ranges.Leatherworking.target==221)
    SlashCmdList.FOREVERPROFESSIONPLANS("Leatherworking 225")
    PROFESSION_ROWS[1].rank = 230
    Click(findControl(view, "Button", "Generate plan"))
    assert(hasRow("Target reached.") and ForeverProfessionPlansDB.ranges.Leatherworking.target==225)
    FP.frame:Hide()
end)

test('215 to 225 Leatherworking scans and buys the missing thread and leather from one plan', function()
    local s=VendorBuyFixture(true)
    PROFESSION_ROWS[1].rank=215
    BAGS[4304]=10; FP.ConfirmShoppingPurchase(4304,5)
    C_AuctionHouse.GetNumCommoditySearchResults=function() return 1 end
    C_AuctionHouse.GetCommoditySearchResultInfo=function(id)
        return {unitPrice=id==4291 and 2 or 10,quantity=500,containsOwnerItem=false,containsAccountItem=false}
    end
    SlashCmdList.FOREVERPROFESSIONPLANS("Leatherworking 225")
    local view=ForeverProfessionPlansFrame
    Click(findControl(view,"Button","Refresh prices"))
    assert(FP.scanner.job and FP.scanner.job.purpose=="professionPlans" and #FP.scanner.job.targets==2)
    s.responses()
    Click(findControl(view,"Button","Buy entire plan"))
    FP.ShowWorkflow()
    local guide = FP.workflowFrame
    local previousOffer
    for i, line in ipairs({{4291,40},{4304,125}}) do
        s.responses()
        local job=FP.dealBuy
        near(job.key.itemID,line[1]); near(job.requested,line[2]); near(#s.buys,i-1)
        local offer = guide.state
        assert(offer.stage == "Buy" and offer.action == "planOffer" and guide.primary:IsEnabled())
        near(offer.itemID, line[1]); near(offer.quantity, line[2])
        if previousOffer then assert(not FP.WorkflowAction(previousOffer)) end
        Click(guide.primary)
        assert(s.commodityPopup:IsShown() and not guide.primary:IsEnabled())
        assert(not guide.shopping:IsEnabled() and not guide.queue:IsEnabled())
        api.Buy("Leatherworking/current/225", function() error("Duplicate checkout") end)
        assert(not FP.dealBuyFrame:IsShown() and not FP.WorkflowAction(offer))
        s.acceptCommodity()
        FP.PlanCheckoutTick(); assert(job.pending)
        events.dispatch(nil,"COMMODITY_PURCHASED",line[1],line[2])
        FP.PlanCheckoutTick() -- The receipt can arrive before the native dialog closes.
        events.dispatch(nil,"COMMODITY_PURCHASE_SUCCEEDED")
        s.commodityPopup:Hide(); s.tick(); FP.PlanCheckoutTick()
        near(job.done,line[2])
        previousOffer = offer
    end
    near(api.CountStock(4304),140); near(api.CountStock(4291),40)
    assert(api.Status("Leatherworking/current/225"):find("All materials covered",1,true))
    assert(not FP.dealBuyFrame:IsShown())
    assert(guide.state.stage == "Collect" and guide.primary:GetText() == "View craft order")
    BAGS[4304], BAGS[4291] = 140, 40
    SlashCmdList.FOREVERPROFESSIONPLANS("Cooking 1 20")
    FP.RefreshWorkflowUI()
    assert(guide.state.stage == "Craft")
    Click(guide.primary)
    assert(ForeverProfessionPlansDB.selected == "Leatherworking" and not FP.WorkflowState().checkout)
    assert(findControl(view, "FontString", "Leatherworking   215 to 225"))
    FP.frame:Hide()
end)

test('milestone checkout stops at the training cap and Next step returns to the full target', function()
    local s = VendorBuyFixture(true)
    PROFESSION_ROWS[1].rank = 215
    BAGS[4304], BAGS[4291] = 140, 36
    C_AuctionHouse.GetNumCommoditySearchResults = function() return 1 end
    C_AuctionHouse.GetCommoditySearchResultInfo = function()
        return {unitPrice=100, quantity=50, containsOwnerItem=false, containsAccountItem=false}
    end
    SlashCmdList.FOREVERPROFESSIONPLANS("Leatherworking 250")
    local view = ForeverProfessionPlansFrame
    local button = assert(findControl(view, "Button", "Buy to milestone (225)"))
    assert(button:IsVisible())
    FP.ahOpen = false
    Click(button)
    assert(api.Status("Leatherworking/current/250/milestone/225"):find("click Buy to milestone (225)", 1, true))
    FP.ahOpen = true
    Click(button)
    s.responses()
    local step = FP.WorkflowState()
    near(step.itemID, 4291); near(step.quantity, 4)
    assert(step.progress:find("target 225", 1, true))
    assert(FP.WorkflowAction(step))
    s.acceptCommodity()
    events.dispatch(nil, "COMMODITY_PURCHASED", 4291, 4)
    events.dispatch(nil, "COMMODITY_PURCHASE_SUCCEEDED")
    s.commodityPopup:Hide(); s.tick(); FP.PlanCheckoutTick()
    assert(#s.buys == 1)
    local done = FP.WorkflowState()
    assert(done.action == "planReturn" and api.Status("Leatherworking/current/250/milestone/225"):find("covered"))
    PROFESSION_ROWS[1].rank = 225
    assert(not FP.WorkflowAction(done), "a skill gain changed the collection step")
    assert(FP.WorkflowAction(FP.WorkflowState()))
    assert(ForeverProfessionPlansDB.ranges.Leatherworking.target == 250)
    assert(findControl(view, "FontString", "Leatherworking   225 to 250"))
    assert(findControl(view, "Button", "Buy to milestone (250)"):IsVisible())
    FP.frame:Hide()
end)

test('the guide retries a rejected material without crediting it or accepting a changed quote', function()
    local s = VendorBuyFixture(true)
    api.Buy("retry", function() return {[90001] = 2} end)
    s.responses()
    local first = FP.WorkflowState()
    assert(FP.WorkflowAction(first)); s.acceptCommodity()
    events.dispatch(nil, "COMMODITY_PURCHASE_FAILED")
    local retry = FP.WorkflowState()
    assert(retry.enabled and retry.action == "planRefresh" and not FP.dealBuy.pending)
    near(FP.dealBuy.done, 0); near(#s.buys, 1)
    s.bands[1].unitPrice = 120
    assert(FP.WorkflowAction(retry)); s.responses()
    assert(not FP.WorkflowAction(first) and not s.commodityPopup:IsShown())
    local revised = FP.WorkflowState()
    near(revised.cost, 240)
    assert(FP.WorkflowAction(revised)); s.acceptCommodity(); s.ackCommodity()
    s.tick(); FP.PlanCheckoutTick(); near(FP.dealBuy.done, 2)
end)

test('plan checkout buys non-profitable commodities at reviewed prices and advances only on a receipt', function()
    local s = VendorBuyFixture(true, {{unitPrice=500,quantity=10,containsOwnerItem=false,containsAccountItem=false}})
    -- Simulate an inventory snapshot that still lists the purchased quantity when Skip is retried.
    local needs = function() return {[90001]=3, [90002]=2} end
    api.Buy("materials", needs)
    s.responses()
    local first = FP.dealBuy
    assert(first.commodity and first.mode=="item" and first.phase=="ready"); near(first.plan.cost,1500)
    Click(FP.dealBuyFrame.buy); s.commodityPopup:Hide(); s.tick()
    assert(first.phase=="ready"); near(#s.buys,0)
    Click(FP.dealBuyFrame.buy); s.acceptCommodity()
    FP.PlanCheckoutTick(); assert(FP.dealBuy==first and first.pending); near(#s.buys,1)
    s.ackCommodity(); s.tick(); FP.PlanCheckoutTick()
    near(first.done,3); near(api.CountStock(90001),3); near(FP.dealBuy.key.itemID,90002)
    near(FP.dealBuy.requested,2); near(#s.buys,1)
    FP.ShowWorkflow()
    Click(FP.workflowFrame.queue)
    assert(api.Status("materials"):find("1 material skipped",1,true))
    assert(FP.workflowFrame.primary:GetText() == "Retry remaining materials")
    Click(FP.workflowFrame.primary); s.responses()
    near(FP.dealBuy.key.itemID, 90002); near(FP.dealBuy.requested, 2)
    Click(FP.workflowFrame.shopping)
    assert(FP.dealBuy.phase == "stopped" and not FP.WorkflowState().checkout)
    api.Buy("materials", needs); s.responses()
    near(FP.dealBuy.key.itemID, 90002); near(FP.dealBuy.requested, 2); near(#s.buys, 1)
end)

test('changing the target replaces an unsubmitted basket and respects a pending receipt', function()
    local s=VendorBuyFixture(true)
    api.Buy("target225",function() return {[90001]=8} end); s.responses()
    local old=FP.dealBuy
    api.Buy("target220",function() return {[90001]=3} end); s.responses()
    assert(old.phase=="stopped" and old~=FP.dealBuy); near(FP.dealBuy.requested,3)
    Click(FP.dealBuyFrame.buy); s.acceptCommodity()
    api.Buy("target226",function() return {[90001]=12} end)
    near(FP.dealBuy.requested,3); near(#s.buys,1)
    s.ackCommodity(); s.tick(); FP.PlanCheckoutTick()
end)

test('individual plan auctions retain native buyout, receipt and quantity checks', function()
    local s=AuctionBuyFixture()
    local remaining=2
    api.Buy("equipment",function() return {[90001]=remaining} end)
    s.responses()
    assert(FP.dealBuy.mode=="item" and not FP.dealBuy.commodity and FP.dealBuy.phase=="ready")
    s.buy(); s.ack(101); FP.PlanCheckoutTick(); near(FP.dealBuy.done,1)
    remaining=0
    assert(not FP.BuyNextDealAuction() and FP.dealBuy.phase=="stopped"); near(#s.buys,1)
    api.Buy("equipment",function() return {} end)
    near(#s.buys,1)
end)

test('one checkout moves from a commodity dialog to an individual buyout on its own receipt', function()
    local s = VendorBuyFixture(false)
    s.materialPrices[4291] = 2
    api.Buy("mixed", function()
        return {[4291] = math.max(0, 3 - api.CountStock(4291)), [90001] = math.max(0, 1 - api.CountStock(90001))}
    end)
    for _ = 1, 12 do
        local scan = FP.scanner.job
        if not scan then break end
        if scan.current and scan.sent then events.dispatch(nil, "COMMODITY_SEARCH_RESULTS_UPDATED", 4291) end
        s.tick()
    end
    local commodity = FP.WorkflowState()
    assert(commodity.itemID == 4291 and FP.WorkflowAction(commodity))
    s.acceptCommodity()
    events.dispatch(nil, "COMMODITY_PURCHASED", 4291, 3)
    FP.PlanCheckoutTick()
    assert(not s.commodityPopup:IsShown())
    events.dispatch(nil, "COMMODITY_PURCHASE_SUCCEEDED")
    s.responses()
    local item = FP.WorkflowState()
    assert(item.itemID == 90001 and item.auctionID == 101 and not FP.dealBuy.commodity)
    assert(not FP.WorkflowAction(commodity) and FP.WorkflowAction(item))
    assert(s.popup:IsShown() and not s.commodityPopup:IsShown()); near(#s.buys, 1)
    s.accept(); s.ack(101); FP.PlanCheckoutTick()
    near(#s.buys, 2); near(api.CountStock(4291), 3); near(api.CountStock(90001), 1)
    assert(api.Status("mixed"):find("All materials covered", 1, true))
end)

test('plan checkout splits large materials and preserves incomplete commodity demand', function()
    local s=VendorBuyFixture(true, {{unitPrice=1,quantity=203,containsOwnerItem=false,containsAccountItem=false}})
    api.Buy("large",function() return {[90001]=203} end); s.responses()
    near(FP.dealBuy.requested,200)
    Click(FP.dealBuyFrame.buy); s.acceptCommodity(); s.ackCommodity(); s.tick(); FP.PlanCheckoutTick()
    near(FP.dealBuy.requested,3); s.bands[1].quantity=1; s.responses()
    Click(FP.dealBuyFrame.buy); s.acceptCommodity(); s.ackCommodity(); s.tick(); FP.PlanCheckoutTick()
    near(FP.dealBuy.done,1); assert(FP.dealBuy.phase=="paused"); near(#s.buys,2)
    Click(FP.dealBuyFrame.skipMaterial)
end)

test('vendor-only patterns are bought at the matching merchant and await bag delivery', function()
    resetMarket(); FP.AccountMarket().inventory=nil
    local id, bought = 15725, 0
    MerchantFrame=CreateFrame("Frame"); GetMerchantNumItems=function() return 1 end
    GetMerchantItemLink=function() return "item:111" end
    C_MerchantFrame={GetItemInfo=function() return {price=10000,stackCount=1,numAvailable=1,isPurchasable=true} end}
    BuyMerchantItem=function(slot, qty) near(slot,1); near(qty,1); bought=bought+1 end
    GetMoney=function() return 20000 end
    local function needs() return BAGS[id] and {} or {[id]=1} end
    api.Buy("pattern",needs); near(bought,0); assert(not FP.dealBuy)
    GetMerchantItemLink=function() return "item:"..id end
    local purchase = FP.WorkflowState()
    assert(purchase.action == "planContinue" and FP.WorkflowAction(purchase))
    assert(not FP.WorkflowAction(purchase)); api.Buy("pattern",needs); near(bought,1)
    BAGS[id]=1; FP.PlanCheckoutTick(); assert(api.Status("pattern"):find("All materials covered",1,true))
end)

test('the native profession shortcut opens the companion on the current profession',function()
    local page=InlineProfessionFixture()
    FP.OpenProfessionPlans("Cooking")
    assert(ForeverProfessionPlansDB.selected=="Cooking")
    Click(page.ForeverProfitInline.tools)
    local button=page.ForeverProfitDetails.skillPlan
    assert(button:IsVisible())
    Click(button)
    assert(FP.frame.activeView==ForeverProfessionPlansFrame and ForeverProfessionPlansDB.selected=="Leatherworking")
end)
