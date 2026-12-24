local _, FP = ...
local A = {attempts = {}, requested = {}, nextCheck = 0, nextWarm = 0}
FP.autoScan = A

local function fresh(at)
    return type(at) == "number" and time() >= at and time() - at <= FP.db.settings.maxAge
end

function FP.ScanTargetState(target)
    local key = target.key or FP.ItemKey(target.itemID, target.link)
    if not key then return "loading" end
    local observation = FP.SharedObservation(FP.KeyString(key))
    if observation then FP.NotePriceDeadline(observation.at + FP.db.settings.maxAge + 1) end
    if observation and observation.complete and fresh(observation.at) then
        return FP.Positive(observation.unit) and "priced" or "empty"
    end
    local partialAt = FP.AccountPlanning().partialScanAt
    if not observation and fresh(FP.market.lastFullScan) and
        (not partialAt or FP.market.lastFullScan > partialAt) then
        FP.NotePriceDeadline(FP.market.lastFullScan + FP.db.settings.maxAge + 1)
        return "empty"
    end
    return "missing"
end

function FP.RecipeCoverage()
    local cached, now = FP.recipeCoverageCache, time()
    if FP.passiveRefresh and cached and now >= cached.at and now < cached.expires then return cached.coverage end
    local previous = FP.priceDeadline
    FP.priceDeadline = now + 30
    local coverage = {total = 0, priced = 0, empty = 0, missing = 0, loading = 0}
    for _, target in ipairs(FP.ScanTargets("recipes")) do
        coverage.total = coverage.total + 1
        local state = FP.ScanTargetState(target)
        coverage[state] = coverage[state] + 1
    end
    FP.recipeCoverageCache = {coverage = coverage, at = now, expires = FP.priceDeadline}
    FP.priceDeadline = previous
    return coverage
end

function FP.CoverageText()
    if not FP.professionsReady then return "Waiting for this character's profession data before collecting prices." end
    local c = FP.RecipeCoverage()
    if c.total == 0 and (FP.discoveryJob or FP.discoveryDue) then return "Discovering learned recipes before collecting their item prices." end
    return string.format("Known recipes: %d / %d AH prices fresh; %d no buyouts; %d need scans; %d loading data.",
        c.priced, c.total, c.empty, c.missing, c.loading)
end

function FP.QueueRecipeScan()
    A.nextCheck = GetTime() + 0.5
    A.nextWarm = 0
    A.dirty = true
end

-- Craft plans can be shopped by another character on the same market. Browser
-- requests and saved sets belong to this character. Keep the request through
-- reloads and AH closures until a complete pass has visited the current list.
function FP.QueueShoppingScan(shared)
    local owner = shared and FP.db.settings.useAltCrafting and FP.AccountPlanning() or FP.db
    owner.shoppingScanPending = true
    A.shoppingDue = GetTime() + 0.5
    local job = FP.scanner.job
    if job and job.scope == "shopping" then job.shoppingChanged = true end
end

function FP.ShoppingScanPending()
    return FP.db.shoppingScanPending or FP.db.settings.useAltCrafting and FP.AccountPlanning().shoppingScanPending
end

function FP.ClearShoppingScan()
    FP.db.shoppingScanPending = nil
    if FP.db.settings.useAltCrafting then FP.AccountPlanning().shoppingScanPending = nil end
    A.shoppingDue = nil
end

function FP.BeginScanVisit()
    A.attempts, A.paused = {}, false
    FP.QueueRecipeScan()
    if FP.ShoppingScanPending() then A.shoppingDue = A.nextCheck end
end

function FP.PauseRecipeScan()
    A.paused = true
end

function FP.ResumeRecipeScan()
    A.paused, A.attempts = false, {}
    FP.QueueRecipeScan()
end

function FP.ToggleRecipeScan()
    if not FP.db.settings.autoRecipeScan or A.paused then
        FP.db.settings.autoRecipeScan = true
        FP.ResumeRecipeScan()
    else
        FP.db.settings.autoRecipeScan = false
        if FP.scanner.job and FP.scanner.job.automatic then FP.CancelScan("Automatic scans turned off.", false) end
    end
    FP.Refresh()
end

function FP.AutoPanelVisible()
    if FP.frame and FP.frame:IsVisible() then
        return FP.ahOpen and (FP.frame.section == "recipes" and FP.frame.detail ~= "buy" or
            FP.frame.section == "shopping" and FP.frame.detail ~= "queue")
    end
    local ah = AuctionHouseFrame
    return FP.ahOpen and ah and ((ah.ForeverProfitRecipes and ah.ForeverProfitRecipes:IsVisible()) or
        (ah.ForeverProfitShopping and ah.ForeverProfitShopping:IsVisible()))
end

function FP.RecordScanAttempt(target, success)
    if not target then return end
    local identity = target.identity or FP.KeyString(target.key) or tostring(target.itemID)
    if success then A.attempts[identity] = nil
    else
        local attempt = A.attempts[identity] or {count = 0}
        attempt.count, attempt.retryAt = attempt.count + 1, GetTime() + 10
        A.attempts[identity] = attempt
    end
end

local function beginWarm()
    local ids, recipes, seen, entries = {}, {}, {}, {}
    local function add(id)
        if FP.Positive(id) and not seen[id] then seen[id] = true; ids[#ids + 1] = id end
    end
    for _, target in ipairs(FP.ScanTargets("recipes")) do add(target.itemID) end
    for id, recipe in pairs(FP.db.recipes) do
        if FP.IsRecordedRecipe(recipe) then entries[#entries + 1] = {recipe = recipe} end
    end
    for _, entry in ipairs(FP.SortRecipeEntries(entries)) do add(entry.recipe.outputID); recipes[#recipes + 1] = entry.recipe.id end
    A.warm = {ids = ids, recipes = recipes, index = 1, recipeIndex = 1, missing = false}
    A.dirty = false
end

local function warmTick()
    if not A.warm and GetTime() >= A.nextWarm then beginWarm() end
    local job = A.warm
    if not job then return end
    -- Request metadata even away from the AH; vendor sale values do not require ownership.
    for _ = 1, 20 do
        local id = job.ids[job.index]
        if id then
            local facts = FP.ItemFacts(id)
            if facts.classID == nil or facts.sellPrice == nil then job.missing = true end
            if (facts.classID == nil or facts.sellPrice == nil) and
                (not A.requested[id] or GetTime() - A.requested[id] >= 20) then
                A.requested[id] = GetTime()
                FP.Call(C_Item and C_Item.RequestLoadItemDataByID, id)
            end
            job.index = job.index + 1
        else
            local recipeID = job.recipes[job.recipeIndex]
            if not recipeID then
                A.warm = nil
                -- Fully loaded metadata does not need a repeated background sweep.
                -- Recheck unresolved items, and AH deposit quotes while visiting.
                A.nextWarm = A.dirty and 0 or GetTime() + ((job.missing or FP.ahOpen) and 30 or 300)
                return
            end
            local recipe = FP.db.recipes[recipeID]
            if FP.ahOpen and FP.IsRecordedRecipe(recipe) then
                -- Capture quotes for every recipe, including professions hidden by a UI filter.
                for duration = 1, 3 do
                    FP.GetSaleInfo(recipe, {batch = FP.db.settings.batch, duration = duration,
                        maxAge = FP.db.settings.maxAge})
                end
            end
            job.recipeIndex = job.recipeIndex + 1
        end
    end
end

function FP.AutoScanTick()
    if not FP.db then return end
    -- Full scans already load this metadata. Avoid competing background sweeps
    -- while their response is being read or the AH is preparing the request.
    if FP.FullScanActive() or FP.DealBuyBusy() then return end
    FP.DepositCalibrationTick()
    warmTick()
    -- Additions request a fresh quote even for a covered item or a recent
    -- empty search. A browser or saved set needs no learned recipe or open tab.
    if FP.ahOpen and FP.db.settings.autoRecipeScan and not A.paused and FP.ShoppingScanPending() then
        if GetTime() < (A.shoppingDue or 0) or FP.scanner.job or FP.scanner.purchaseJob or
            FP.FullScanPending() or FP.CancelBatchBusy() or FP.Call(InCombatLockdown) then return end
        if next(FP.db.plan) and (not FP.professionsReady or FP.discoveryJob or FP.discoveryDue or FP.visibleRecipeScan) then return end
        local targets = FP.ScanTargets("shopping")
        if #targets == 0 then FP.ClearShoppingScan()
        else FP.StartTargetScan("shopping", nil, {targets = targets, automatic = true}) end
        return
    end
    if GetTime() < A.nextCheck then return end
    A.nextCheck = GetTime() + 2
    if not FP.db.settings.autoRecipeScan or A.paused or not FP.AutoPanelVisible() or FP.scanner.job or
        not FP.professionsReady or FP.visibleRecipeScan or FP.discoveryJob or FP.discoveryDue or FP.ForeignProfessionOpen() then return end
    local targets = {}
    for _, target in ipairs(FP.ScanTargets("recipes")) do
        local state = FP.ScanTargetState(target)
        local attempt = A.attempts[target.identity]
        if (state == "missing" or state == "loading") and
            (not attempt or (attempt.count < 2 and GetTime() >= attempt.retryAt)) then
            targets[#targets + 1] = target
        end
    end
    if #targets > 0 then FP.StartTargetScan("recipes", nil, {targets = targets, automatic = true})
    else
        -- New recipes/quotes and tab changes queue an immediate check. Fresh
        -- books need only a slow expiry check, not a complete walk every 2s.
        A.nextCheck = GetTime() + 30
        for _, attempt in pairs(A.attempts) do
            if attempt.count < 2 and attempt.retryAt > GetTime() then A.nextCheck = math.min(A.nextCheck, attempt.retryAt) end
        end
    end
end
