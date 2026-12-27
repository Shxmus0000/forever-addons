local _, FP = ...
FP.version = "0.65.0"
FP.scanMessage = "Detecting this character's professions and learned recipes."

function FP.Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f, g, h, i, j, k, l, m, n = pcall(fn, ...)
    if ok then return a, b, c, d, e, f, g, h, i, j, k, l, m, n end
    FP.lastError = tostring(a)
end

function FP.Positive(value)
    return type(value) == "number" and value == value and value > 0 and value < math.huge
end

function FP.Finite(value)
    return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

function FP.Init()
    FP.mailCapture = nil
    FP.itemDataPending = nil
    FP.recipeDisplayCache, FP.recipeCoverageCache = nil, nil
    FP.priceMaintenance = nil
    FP.lastBuySearch = nil
    FP.ahOpen = FP.ahOpen or false
    ForeverProfitDB = ForeverProfitDB or {}
    FP.db = ForeverProfitDB
    local db = FP.db
    local previousVersion = db.version or 0
    db.version = 13
    db.recipes = db.recipes or {}
    db.catalog = db.catalog or {}
    db.learningCosts = db.learningCosts or {}
    db.professions = db.professions or {}
    if previousVersion < 3 then
        -- Releases 0.1/0.2 only stored Leatherworking. Reverify migrated records this session.
        for _, recipe in pairs(db.recipes) do recipe.professionID = recipe.professionID or 165 end
    end
    FP.recipeSession = FP.recipeSession or {}
    FP.ownedProfessions = FP.ownedProfessions or {}
    db.plan = db.plan or {}
    db.browserMaterials = db.browserMaterials or {}
    db.browserRecipes = type(db.browserRecipes) == "table" and db.browserRecipes or {}
    db.skillPlans = type(db.skillPlans) == "table" and db.skillPlans or {}
    db.wishlist = type(db.wishlist) == "table" and db.wishlist or {}
    db.markets = db.markets or {}
    db.settings = db.settings or {}
    local defaults = { cut = 0.05, maxAge = 6 * 3600, batch = 1, overhead = 0,
        failedListings = 1, duration = 2 }
    for key, value in pairs(defaults) do
        if not FP.Finite(db.settings[key]) then db.settings[key] = value end
    end
    db.settings.cut = math.max(0, math.min(0.99, db.settings.cut))
    db.settings.batch = math.max(1, math.min(1000, math.floor(db.settings.batch)))
    db.settings.maxAge = math.max(60, db.settings.maxAge)
    db.settings.overhead = math.max(0, db.settings.overhead)
    db.settings.failedListings = math.max(0, math.min(20, math.floor(db.settings.failedListings)))
    db.settings.duration = math.max(1, math.min(3, math.floor(db.settings.duration)))
    if type(db.settings.autoRecipeScan) ~= "boolean" then db.settings.autoRecipeScan = true end
    if type(db.settings.professionProfitableOnly) ~= "boolean" then db.settings.professionProfitableOnly = false end
    if db.settings.recipeSort ~= "craft" and db.settings.recipeSort ~= "disenchant" then db.settings.recipeSort = "best" end
    if type(db.settings.auctionDisenchantProfit) ~= "boolean" then db.settings.auctionDisenchantProfit = false end
    if db.settings.auctionDisenchantSort ~= "desc" and db.settings.auctionDisenchantSort ~= "asc" then db.settings.auctionDisenchantSort = nil end
    for _, key in ipairs({"auctionSearchMinPrice", "auctionSearchMaxPrice"}) do
        local value = db.settings[key]
        db.settings[key] = FP.Finite(value) and value >= 0 and value <= 1000000000000 and math.floor(value + .5) or nil
    end
    if db.settings.auctionSearchMinPrice and db.settings.auctionSearchMaxPrice and db.settings.auctionSearchMinPrice > db.settings.auctionSearchMaxPrice then
        db.settings.auctionSearchMinPrice, db.settings.auctionSearchMaxPrice = nil, nil
    end
    if type(db.settings.useStoredInventory) ~= "boolean" then db.settings.useStoredInventory = true end
    if type(db.settings.buyOrCraft) ~= "boolean" then db.settings.buyOrCraft = true end
    if type(db.settings.useAltCrafting) ~= "boolean" then db.settings.useAltCrafting = true end
    if type(db.settings.bagTooltips) ~= "boolean" then db.settings.bagTooltips = true end
    if type(db.settings.automaticLayout) ~= "boolean" then db.settings.automaticLayout = true end
    if type(db.settings.recipeMarketAvailableOnly) ~= "boolean" then db.settings.recipeMarketAvailableOnly = false end
    if type(db.settings.vendorDealAffordable) ~= "boolean" then db.settings.vendorDealAffordable = false end
    -- Per-item deal filters are separate from the older all-listings minimums.
    if not FP.Finite(db.settings.vendorDealMinUnitProfit) or db.settings.vendorDealMinUnitProfit < 0 then db.settings.vendorDealMinUnitProfit = 0 end
    if db.settings.vendorDealSort ~= "cost" and db.settings.vendorDealSort ~= "name" then db.settings.vendorDealSort = "profit" end
    if not FP.Finite(db.settings.disenchantDealMinUnitProfit) or db.settings.disenchantDealMinUnitProfit < 0 then db.settings.disenchantDealMinUnitProfit = 0 end
    db.settings.disenchantDealMaxUnitPrice = FP.PriceCap(db.settings.disenchantDealMaxUnitPrice)
    db.settings.disenchantWheelBuy = db.settings.disenchantWheelBuy == true
    db.settings.disenchantPauseSingles = db.settings.disenchantPauseSingles ~= false
    db.settings.disenchantWheelMinReturn = FP.ParseDisenchantReturn(db.settings.disenchantWheelMinReturn) or 25
    if db.settings.disenchantDealSort ~= "cost" and db.settings.disenchantDealSort ~= "name" then db.settings.disenchantDealSort = "profit" end
    local assessment = tonumber(db.settings.recipeAssessmentCrafts)
    db.settings.recipeAssessmentCrafts = math.max(1, math.min(100, math.floor(FP.Finite(assessment) and assessment or 10)))
    FP.marketKey = tostring(FP.Call(GetCurrentRegion) or "unknown") .. ":" ..
        tostring(FP.Call(GetRealmName) or "unknown") .. ":" ..
        tostring(FP.Call(UnitFactionGroup, "player") or "unknown")
    db.markets[FP.marketKey] = db.markets[FP.marketKey] or { overrides = {}, vendors = {} }
    FP.market = db.markets[FP.marketKey]
    FP.market.quotes = FP.market.quotes or {}
    FP.market.overrides = FP.market.overrides or {}
    FP.market.vendors = FP.market.vendors or {}
    FP.market.itemKeys = FP.market.itemKeys or {}
    FP.market.deposits = FP.market.deposits or {}
    FP.market.depositOverrides = FP.market.depositOverrides or {}
    FP.market.itemDeposits = FP.market.itemDeposits or {}
    FP.market.depositItemKinds = FP.market.depositItemKinds or {}
    FP.market.saleHistory = FP.market.saleHistory or {}
    db.sellIgnored = db.sellIgnored or {}
    db.sellSettings = db.sellSettings or {}
    local sellDefaults = {noCompetitionMargin = 30, holdPercent = 70, skipCheapCount = 3, skipGapPercent = 20,
        itemWarn = 2, itemHigh = 3, commodityWarn = 2, commodityHigh = 5}
    for name, value in pairs(sellDefaults) do
        if not FP.Finite(db.sellSettings[name]) or db.sellSettings[name] < 0 then db.sellSettings[name] = value end
    end
    if db.sellSettings.autoPrice == nil then db.sellSettings.autoPrice = true end
    if db.sellSettings.autoListed == nil then db.sellSettings.autoListed = true end
    FP.InitAccountPlanning()
    FP.InitScanner()
end

function FP.Say(message)
    print("|cffdfb66bForever Profit:|r " .. message)
end

function FP.Money(copper)
    if not FP.Finite(copper) then return "--" end
    local sign = copper < 0 and "-" or ""
    copper = math.floor(math.abs(copper) + 0.5)
    local gold, silver = math.floor(copper / 10000), math.floor(copper / 100) % 100
    return sign .. (gold > 0 and (gold .. "g ") or "") .. silver .. "s " .. (copper % 100) .. "c"
end

function FP.ItemName(itemID)
    return FP.Call(C_Item and C_Item.GetItemNameByID, itemID) or
        FP.Call(C_Item and C_Item.GetItemInfo or GetItemInfo, itemID) or ("Item " .. itemID)
end

function FP.BagCount(itemID)
    return FP.Call(C_Item and C_Item.GetItemCount or GetItemCount, itemID, false, false, false, false) or 0
end

function FP.ItemFacts(itemID)
    local cache = FP.refreshFacts
    if cache and cache[itemID] then return cache[itemID] end
    local name, link, quality, level, requiredLevel, _, _, stackSize, equipLoc, icon, sellPrice, classID, subclassID, bindType =
        FP.Call(C_Item and C_Item.GetItemInfo or GetItemInfo, itemID)
    if classID == nil then
        local _, _, _, instantEquip, instantIcon, instantClass, instantSubclass =
            FP.Call(C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant, itemID)
        classID, subclassID = instantClass, instantSubclass
        equipLoc, icon = equipLoc or instantEquip, icon or instantIcon
    end
    local facts = { name = name, link = link, sellPrice = sellPrice, bindType = bindType,
        level = level, requiredLevel = requiredLevel, quality = quality, stackSize = stackSize,
        equipLoc = equipLoc, icon = icon, classID = classID, subclassID = subclassID }
    if cache and itemID then cache[itemID] = facts end
    return facts
end

local function validTexture(icon) return FP.Positive(icon) or (type(icon) == "string" and icon ~= "") end

function FP.ItemIcon(itemID, link, fallback)
    local icon = itemID and FP.Call(C_Item and C_Item.GetItemIconByID, itemID)
    if not validTexture(icon) then icon = (link or itemID) and FP.ItemFacts(link or itemID).icon end
    if not validTexture(icon) then icon = fallback end
    return validTexture(icon) and icon or 134400
end

function FP.RecipeIcon(recipe, info)
    return FP.ItemIcon(recipe and recipe.outputID, recipe and recipe.outputLink, (info and info.icon) or (recipe and recipe.icon))
end

local function renderViews()
    if FP.RefreshAuctionScanProgress then FP.RefreshAuctionScanProgress() end
    FP.recipeInvestmentCache = nil
    if FP.Render then FP.Render() end
    if FP.RefreshProfessionPrices then FP.RefreshProfessionPrices() end
    if FP.RefreshSellingUI then FP.RefreshSellingUI() end
    if FP.RefreshToolsUI then FP.RefreshToolsUI() end
    if FP.RefreshRecipeMarketUI then FP.RefreshRecipeMarketUI() end
    if FP.RefreshWorkflowUI then FP.RefreshWorkflowUI() end
    if FP.RefreshBagTooltip then FP.RefreshBagTooltip() end
    FP.RefreshBagValues()
    if FP.RefreshVendorDealsUI then FP.RefreshVendorDealsUI() end
    if FP.RefreshAuctionBuyControls then FP.RefreshAuctionBuyControls() end
    if FP.RefreshWishlistUI then FP.RefreshWishlistUI() end
    FP.RefreshPriceListeners()
end

-- Display-only caches must expire before any price or cooldown used to build
-- them changes freshness. Click handlers still calculate from current data.
function FP.NotePriceDeadline(deadline)
    if FP.priceDeadline and FP.Finite(deadline) and deadline > time() then
        FP.priceDeadline = math.min(FP.priceDeadline, deadline)
    end
end

function FP.Refresh(passive)
    -- One item-data snapshot per redraw, discarded even if a renderer fails.
    -- Re-entrant changes are serviced by the next event-loop tick.
    if FP.refreshFacts then FP.refreshPending = true; return end
    FP.passiveRefresh = passive == true and not FP.refreshPending
    if not FP.passiveRefresh then FP.recipeDisplayCache, FP.recipeCoverageCache = nil, nil end
    FP.refreshPending, FP.refreshFacts = nil, {}
    local ok, err = pcall(renderViews)
    FP.refreshFacts, FP.passiveRefresh, FP.priceDeadline = nil, nil, nil
    if not ok then error(err, 0) end
end
