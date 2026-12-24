local api = ForeverProfitPlansAPI
local function findControl(root, kind, text)
    if root.kind == kind and root:GetText() == text then return root end
    for _, child in ipairs(root.children) do
        local found = findControl(child, kind, text)
        if found then return found end
    end
end

test('the open AH shopping tab follows plan edits while the workspace and a scan stay open', function()
    resetMarket()
    FP.db.plan, FP.db.browserRecipes, FP.db.browserMaterials, FP.db.skillPlans = {}, {}, {}, {}
    C_AuctionHouse.SendSearchQuery = function() end
    local ah = NewAH()
    FP.ahAttached, FP.ahOpen = nil, true
    assert(FP.ShowWindow("shopping"))
    local panel = ah.ForeverProfitShopping
    assert(panel:IsVisible() and panel.empty:IsShown())
    local previousRange = ForeverProfessionPlansDB.ranges.Leatherworking
    SlashCmdList.FOREVERPROFESSIONPLANS("Leatherworking 215 225")
    local scan = assert(FP.scanner.job)
    local view = ForeverProfessionPlansFrame
    local add = assert(findControl(view, "Button", "Add to shopping"))
    assert(view:IsVisible() and panel:IsVisible() and add:IsVisible())
    Click(add)
    assert(not panel.empty:IsShown() and #panel.planRows == 1, "the new plan should appear without switching tabs")
    local row = panel.planRows[1]
    assert(row.name:GetText() == "Nightscape Pants" and panel.list.byID[4304].needed == 140)
    Click(row)
    Click(row.plus)
    near(panel.list.byID[4304].needed, 154)
    assert(panel.detailText:GetText():find("154x", 1, true))
    Click(row.remove)
    assert(panel.empty:IsShown() and not panel.selection and not row:IsShown() and #panel.rows == 0)
    Click(add)
    assert(FP.Navigate("shopping", nil, true))
    local workspace = FP.frame.shopping
    assert(workspace:IsVisible() and panel:IsVisible())
    Click(workspace.rows[1])
    Click(workspace.planRows[1].minus)
    near(panel.list.byID[4304].needed, 126)
    assert(workspace.list == panel.list and not workspace.selection.data.browserKey)
    Click(panel.planRows[1])
    assert(panel.selection.data.browserKey and not workspace.selection.data.browserKey)
    Click(panel.find)
    for _, list in ipairs({panel, workspace}) do
        assert(list.empty:IsShown() and #list.planRows == 0 and not list.selection and not list.searchNext:IsEnabled())
    end
    assert(ah:GetDisplayMode() == FP.shoppingMode and FP.scanner.job == scan)
    FP.frame:Hide()
    ah:Hide()
    ForeverProfessionPlansDB.ranges.Leatherworking = previousRange
end)

test('workspace navigation generates a plan from live skill and credits bags and inbound mail', function()
    resetMarket()
    FP.ahOpen = false
    FP.db.plan, FP.db.browserRecipes, FP.db.browserMaterials, FP.db.skillPlans = {}, {}, {}, {}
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
    assert(not FP.scanner.job and not FP.pendingPlanScan)
    assert(not findControl(view, "Button", "Buy entire plan") and not findControl(view, "Button", "Buy to milestone (225)"))
    local add = assert(findControl(view, "Button", "Add to shopping"))
    assert(add:IsVisible() and not add.fpAccent)
    FP.ClearShoppingScan()
    Click(add); Click(add)
    assert(FP.ShoppingScanPending())
    local targets = FP.ScanTargets("shopping")
    local ids = {}
    for _, item in ipairs(targets) do ids[item.itemID] = true end
    assert(ids[8193] and ids[4291] and ids[4304])
    local list = FP.BuildShoppingList()
    local pants = list.shoppingRecipes[1]
    assert(#list.shoppingRecipes == 1 and pants.crafts == 10 and pants.recipe.outputID == 8193)
    assert(pants.recipe.name == "Nightscape Pants" and pants.profession == "Leatherworking")
    local missing = {}
    for _, row in ipairs(list.rows) do missing[row.itemID] = row.missing end
    assert(missing[4304] == 125 and missing[4291] == 40)
    assert(not api.Status("Leatherworking/current/225") and not FP.dealBuy and not FP.scanner.job)
    PROFESSION_ROWS[1].rank = 220
    PLAN_EVENTS(nil,"SKILL_LINES_CHANGED"); CLOCK=CLOCK+2; view:GetScript("OnUpdate")(view)
    assert(hasRow("55 x Thick Leather") and hasRow("20 x Silken Thread"))
    target:SetText("221")
    Click(add)
    FP.ChangeShoppingRecipe(pants, 1) -- stale row from the previous range
    assert(ForeverProfessionPlansDB.ranges.Leatherworking.target==221 and FP.BuildShoppingList().shoppingRecipes[1].crafts==1)
    target:SetText("999")
    Click(add)
    assert(ForeverProfessionPlansDB.ranges.Leatherworking.target==221 and FP.BuildShoppingList().shoppingRecipes[1].crafts==1)
    SlashCmdList.FOREVERPROFESSIONPLANS("Leatherworking 225")
    PROFESSION_ROWS[1].rank = 230
    Click(findControl(view, "Button", "Generate plan"))
    assert(hasRow("Target reached.") and ForeverProfessionPlansDB.ranges.Leatherworking.target==225)
    FP.ChangeShoppingRecipe(FP.BuildShoppingList().shoppingRecipes[1])
    FP.frame:Hide()
end)

test('generating a plan scans outputs and covered materials once without a checkout', function()
    local s = VendorBuyFixture(true)
    s.materialPrices[4304], s.materialPrices[4291] = 100, 40
    FACTS[8193] = {name="Nightscape Pants", quality=2, class=4, level=47, equip="INVTYPE_LEGS", gear=true}
    local function responses()
        for _=1,32 do
            local scan = FP.scanner.job
            if not scan then return end
            if scan.current and scan.sent then
                local item = scan.current.key
                if item.itemID == 8193 then FP.SearchEvent(item, false) else FP.SearchEvent(item.itemID, true) end
            end
            s.tick()
        end
        error(FP.scanner.message)
    end
    PROFESSION_ROWS[1].rank = 215
    BAGS[4304], BAGS[4291] = 140, 40
    SlashCmdList.FOREVERPROFESSIONPLANS("Leatherworking 225")
    local view = ForeverProfessionPlansFrame
    local job = assert(FP.scanner.job)
    assert(job.purpose == "professionPlans" and #job.targets == 3)
    for i, id in ipairs({4291,4304,8193}) do near(job.targets[i].itemID, id) end
    Click(findControl(view, "Button", "Generate plan"))
    Click(findControl(view, "Button", "Refresh prices"))
    assert(job == FP.scanner.job and not FP.pendingPlanScan and not next(FP.db.skillPlans))
    assert(not FP.ShoppingScanPending())
    responses()
    assert(not FP.scanner.job and not FP.dealBuy and #s.buys == 0 and job.done == 3, FP.scanner.message)
    Click(findControl(view, "Button", "Generate plan"))
    assert(FP.scanner.job and FP.scanner.job ~= job)
    SlashCmdList.FOREVERPROFESSIONPLANS("Tailoring 1 60")
    assert(FP.pendingPlanScan)
    SlashCmdList.FOREVERPROFESSIONPLANS("Mining 1 10")
    assert(#FP.pendingPlanScan == 1 and FP.pendingPlanScan[1].itemID == 2901)
    responses(); FP.PlanScanTick()
    assert(FP.scanner.job.targets[1].itemID == 2901 and not FP.pendingPlanScan)
    SlashCmdList.FOREVERPROFESSIONPLANS("Tailoring 1 60")
    events.dispatch(nil, "AUCTION_HOUSE_CLOSED")
    assert(not FP.pendingPlanScan and not FP.scanner.job)
    Click(findControl(view, "Button", "Generate plan"))
    assert(not FP.pendingPlanScan and not FP.scanner.job)
    FP.frame:Hide()
end)

test('older companions can still complete a previously supported direct checkout', function()
    local s=VendorBuyFixture(true)
    PROFESSION_ROWS[1].rank=215
    BAGS[4304]=10; FP.ConfirmShoppingPurchase(4304,5)
    C_AuctionHouse.GetNumCommoditySearchResults=function() return 1 end
    C_AuctionHouse.GetCommoditySearchResultInfo=function(id)
        return {unitPrice=id==4291 and 2 or 10,quantity=500,containsOwnerItem=false,containsAccountItem=false}
    end
    local view=ForeverProfessionPlansFrame
    api.Buy("Leatherworking/current/225", function(bagsOnly)
        local result = {}
        for id, count in pairs({[4304]=140,[4291]=40}) do
            local owned = bagsOnly and (BAGS[id] or 0) or api.CountStock(id)
            if count > owned then result[id] = count - owned end
        end
        return result
    end, {profession="Leatherworking",first=215,target=225,planTarget=225})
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
    FP.ahOpen = false
    SlashCmdList.FOREVERPROFESSIONPLANS("Cooking 1 20")
    FP.RefreshWorkflowUI()
    assert(guide.state.stage == "Craft")
    Click(guide.primary)
    assert(ForeverProfessionPlansDB.selected == "Leatherworking" and not FP.WorkflowState().checkout)
    assert(findControl(view, "FontString", "Leatherworking   215 to 225"))
    FP.frame:Hide()
end)

test('shopping preserves plan items, counts earlier crafts, and keeps Browser requests independent', function()
    resetMarket()
    FP.ahOpen = false
    local view = ForeverProfessionPlansFrame
    local function add(range)
        SlashCmdList.FOREVERPROFESSIONPLANS(range)
        Click(findControl(view, "Button", "Craft order"))
        Click(findControl(view, "Button", "Add to shopping"))
    end
    local function amount(id)
        for _, row in ipairs(FP.BuildShoppingList().rows) do
            if row.itemID == id then return row.browserQuantity end
        end
        return 0
    end
    add("Tailoring 1 60")
    local list = FP.BuildShoppingList()
    local bolts = list.shoppingRecipes[1]
    assert(#list.shoppingRecipes >= 2 and bolts.recipe.outputID == 2996 and amount(2996) == 0)
    assert(api.AddShoppingRecipe(bolts.recipe, 2, {[2589]=4}))
    local linen = amount(2589)
    FP.ChangeShoppingRecipe(bolts, 1)
    near(amount(2589), linen + 2)
    FP.ChangeShoppingRecipe(bolts)
    assert(amount(2996) > 0 and amount(2589) == 4)
    add("Tailoring 1 60")
    near(amount(2589), linen)
    assert(amount(2996) == 0 and next(FP.db.browserRecipes))
    local saved = FP.db.skillPlans.Tailoring
    FP.ClearShoppingScan()
    assert(not api.AddShoppingPlan("Tailoring", {{recipe=bolts.recipe,crafts=2,totals={[2589]=4}},
        {recipe=bolts.recipe,crafts=2,totals={[2589]=1}}}, {}))
    assert(FP.db.skillPlans.Tailoring == saved and not FP.ShoppingScanPending())
    add("Blacksmithing 210 245")
    near(amount(7989), 1)
    add("Mining 1 15")
    near(amount(2901), 1)
    add("Cooking 225 226")
    assert(amount(7974) >= 10)
    add("Enchanting 1 2")
    local rod, enchant
    for _, plan in ipairs(FP.BuildShoppingList().shoppingRecipes) do
        if plan.recipe.outputID == 6218 then rod = plan end
        if plan.recipe.id == 7418 then enchant = plan end
    end
    assert(rod and enchant and not enchant.recipe.outputID)
    assert(FP.db.skillPlans.Tailoring == saved and not FP.dealBuy and not FP.scanner.job)
    Click(findControl(view, "Button", "Open shopping"))
    assert(FP.frame.shopping:IsVisible())
    local panel = FP.frame.shopping
    local oldShift, oldAH, oldName = IsShiftKeyDown, AuctionHouseFrame, C_Item.GetItemNameByID
    local search
    IsShiftKeyDown = function() return true end
    C_Item.GetItemNameByID = function(id) return "Item " .. id end
    AuctionHouseFrame = CreateFrame("Frame")
    AuctionHouseFrame.SetSearchText = function(_, text) search = text; return true end
    local row = assert(panel.planRows[1])
    Click(row)
    assert(search == "Item " .. row.entry.data.recipe.outputID)
    IsShiftKeyDown, AuctionHouseFrame, C_Item.GetItemNameByID = oldShift, oldAH, oldName
    FP.db.skillPlans, FP.db.browserRecipes = {}, {}
    FP.frame:Hide()
end)

local P = ...
test("all twelve full routes import the same shopping totals as their generated plans", function()
    resetMarket()
    FP.ahOpen = false
    FP.db.plan, FP.db.browserRecipes, FP.db.browserMaterials = {}, {}, {}
    for _, profession in ipairs(P.order) do
        FP.db.skillPlans = {}
        local plan = P.Build(profession, 1, 300, {countItem=function() return 0 end, knows=function() return false end})
        local requests, supplies = P.ShoppingRequests(plan)
        local ok = api.AddShoppingPlan(profession, requests, supplies)
        if next(plan.shopping) then
            assert(ok, profession)
            local list = FP.BuildShoppingList()
            for id, count in pairs(plan.shopping) do
                local row = list.byID[id]
                assert(row and row.browserQuantity == count, profession .. " missing " .. id .. " x " .. count)
                if P.vendorBooks[id] then assert(row.price.seller and FP.ShoppingVendorPurchase(row)) end
            end
            for _, row in ipairs(list.rows) do
                assert(row.browserQuantity == plan.shopping[row.itemID], profession .. " extra " .. row.itemID)
            end
        else
            assert(not ok and not next(FP.db.skillPlans))
        end
    end
    FP.db.skillPlans = {}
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
