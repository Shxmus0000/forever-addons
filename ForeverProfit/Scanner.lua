local _, FP = ...
local S = { message = "Visit the auction house to scan prices.", nextRequest = 0 }
FP.scanner = S
-- Keep sustained searches below the API's 100/minute limit, even with fast replies.
local REQUEST_GAP, SEARCH_TIMEOUT, FULL_COOLDOWN = 0.65, 20, 900
local COOLDOWN_MARGIN, BACKGROUND_AFTER = 5, 120
local OPEN_SETTLE, READY_SETTLE, READY_TIMEOUT, RESPONSE_NOTICE = 15, 1, 30, 30
local READ_BUDGET_MS, READ_LIMIT, EQUIPMENT_READ_LIMIT = 2, 500, 1500
local EARLY_EQUIPMENT_LIMIT = 25
local METADATA_STALL, METADATA_TIMEOUT = 15, 120
local function clock() return GetTime() end

local function notify(message)
    S.message = message
    FP.Refresh()
end

local function invoke(fn, ...)
    if type(fn) ~= "function" then return false, "API unavailable" end
    S.issuing = true
    local ok, err = pcall(fn, ...)
    S.issuing = false
    S.nextRequest = math.max(S.nextRequest, clock() + REQUEST_GAP)
    if not ok then FP.lastError = tostring(err) end
    return ok, err
end
FP.ScannerRequest, FP.ScannerStatus = invoke, notify

-- Replication has its own buffer. A purchase can own the search channel while
-- the original full scan keeps reading and retains its progress/late reply.
local function searchJob() return S.purchaseJob or S.job end
FP.ActiveSearchScan = searchJob
function FP.IsScanActive(job) return job ~= nil and (S.job == job or S.purchaseJob == job) end

function FP.ScanAllowsDealBuy()
    return not S.purchaseJob and (not S.job or S.job.purpose ~= "dealBuy")
end

function FP.QuickDisenchantScanActive()
    local job = S.job
    return job and (job.kind == "disenchantBrowse" or job.quickGear)
end

function FP.PrioritizeQuickDisenchantBuy()
    if FP.QuickDisenchantScanActive() then
        -- In-flight replies still arrive. Give player input a brief chance to
        -- use the next available AH slot before issuing another browse request.
        S.job.wheelPriorityUntil = clock() + 1
    end
end

function FP.HoldScanForPurchase()
    S.singlePause = nil
    local job = S.job
    if job and job.purpose ~= "dealBuy" and (job.kind ~= "full" or job.phase == "request") then
        job.purchaseHold = job.purchaseHold or job.external and job.external.started or clock()
        job.external = {kind = "purchase", started = job.purchaseHold, expires = clock() + SEARCH_TIMEOUT}
    end
end

function FP.ReleasePurchaseScanHold()
    local job = S.job
    if job and job.purchaseHold then
        job.external = {kind = "purchase", started = job.purchaseHold, readyAt = clock() + REQUEST_GAP,
            expires = clock() + SEARCH_TIMEOUT}
        job.purchaseHold = nil
    end
end

function FP.CancelDealBuyScan(job)
    if not job or job.purpose ~= "dealBuy" then return end
    if S.purchaseJob == job then S.purchaseJob = nil
    elseif S.job == job then S.job = nil end
end

function FP.NoteScanPurchase(itemID, intent)
    if FP.lastBuySearch and FP.lastBuySearch.key.itemID == itemID then FP.lastBuySearch = nil end
    for identity, quote in pairs(FP.recentDisenchantQuotes or {}) do
        if quote.key.itemID == itemID then FP.recentDisenchantQuotes[identity] = nil end
    end
    local job = S.job and S.job.kind == "full" and S.job or S.lateFull
    if not job or job.phase == "request" then return end
    job.purchasedItems = job.purchasedItems or {}
    job.purchasedItems[itemID] = true
    if job.liveDeals then job.liveDeals.purchasedItems = job.purchasedItems; job.liveDeals.changed = true end
    for _, scan in ipairs({job.vendorDeals or {}, job.disenchantDeals or {}}) do
        for _, row in pairs(scan.rows or scan.groups or {}) do
            if (row.itemID or row.key.itemID) == itemID then row.needsRecheck = true end
        end
    end
    local shared = FP.AccountPlanning()
    local keys = {}
    for id, quote in pairs(FP.market.quotes) do if quote.itemKey.itemID == itemID then keys[id] = true end end
    for id, quote in pairs(shared.quotes) do if quote.itemKey.itemID == itemID then keys[id] = true end end
    for id in pairs(keys) do
        local previous = FP.SharedObservation(id)
        local quote = FP.Copy(previous)
        quote.complete, quote.invalidatedAt = false, time()
        FP.market.quotes[id], shared.quotes[id] = quote, quote
        shared.priceRevision = shared.priceRevision + 1
        if intent then FP.NoteWheelQuoteInvalidation(intent, previous, quote) end
        FP.NotifyDisenchantPrice(quote)
    end
end

local function searchStatus(job, message)
    job.message = message
    if job ~= S.purchaseJob then S.message = message end
end

local function resetTargetRequest(job)
    job.sent, job.more, job.waitingPage, job.receivedCount = nil, nil, nil, nil
    job.readRetry, job.readState, job.readCommodity, job.keyRetry = nil, nil, nil, nil
    job.commodityResponse, job.coldCommodity = nil, nil
    job.refreshPending, job.requestKind = nil, nil
end

local function dealRecheck(job)
    return job.purpose == "vendorDeals" or job.purpose == "disenchantDeals" or job.purpose == "gearRecovery"
end

local function fullState()
    if not ForeverProfitAccountDB then FP.AccountMarket() end
    ForeverProfitAccountDB.auctionScan = ForeverProfitAccountDB.auctionScan or {}
    return ForeverProfitAccountDB.auctionScan
end

function FP.InitScanner()
    local state = fullState()
    -- Older versions kept the request time per character/market.
    for _, market in pairs(FP.db.markets or {}) do
        if FP.Finite(market.lastFullRequest) then
            state.lastFullRequest = math.max(state.lastFullRequest or 0, market.lastFullRequest)
        end
    end
end

function FP.BeginFullScanVisit()
    S.singlePause = nil
    FP.lastBuySearch = nil
    FP.recentDisenchantQuotes = {}
    S.openedAt, S.lateFull, S.fullFailure = clock(), nil, nil
    S.lastAuctionActivity = nil
    S.recoverGear = nil
    S.autoGearVisit = true
    S.quickGearUsed, S.stopAutoGear, S.nextBrowseLeadCheck = nil, nil, nil
    S.nativeBrowseUsed, S.nativeBrowseOwner, S.addonBrowseRequest = nil, nil, nil
end

function FP.FullScanActive()
    return FP.ahOpen and ((S.job and S.job.kind == "full") or
        (S.lateFull and clock() < S.lateFull.sentAt + BACKGROUND_AFTER)) and true or false
end

-- Waiting for a very late reply must not freeze profession work for the entire
-- account cooldown. Keep the request cancellable and its progress visible.
function FP.FullScanPending()
    return FP.ahOpen and ((S.job and S.job.kind == "full") or
        (S.lateFull and clock() <= S.lateFull.expires)) and true or false
end

function FP.ReplaceLateFullScan()
    local job = S.lateFull
    if job and job.attempt then
        job.attempt.status = "superseded"
        job.attempt.reason = "Late full-scan recovery replaced by a requested scan."
    end
    S.lateFull, S.fullFailure = nil, nil
end

local trafficFields = {AUCTION_HOUSE_THROTTLED_MESSAGE_SENT = "messagesSent",
    AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED = "messagesQueued",
    AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED = "messageResponses",
    AUCTION_HOUSE_THROTTLED_SYSTEM_READY = "readyEvents"}

function FP.ScanTrafficEvent(event)
    local field = trafficFields[event]
    if not field then return false end
    -- Readiness can turn false and true between ticks. Observe actual traffic
    -- too, so that a brief ready gap in another request stream cannot send ours.
    S.lastAuctionActivity = clock()
    local job = S.job and S.job.kind == "full" and S.job or S.lateFull
    if job then
        if job.phase == "request" then job.readySince = nil end
        job.attempt[field] = (job.attempt[field] or 0) + 1
    end
    return true
end

local progressTitles = {listed = "Undercut scan", selling = "Bag price scan", vendorDeals = "Vendor recheck",
    disenchantDeals = "Disenchant recheck", disenchantBrowse = "Quick scan", gearRecovery = "Missing gear", recipeMarket = "Recipe prices", dealBuy = "Purchase price check",
    manualItem = "Item scan", shopping = "Shopping scan", recipe = "Recipe scan", recipes = "Recipe scan"}

-- Read counters only: rendering progress must never walk listings, fetch item
-- metadata or request auction data. Unknown totals do not imply a percentage.
function FP.ScanProgress(job, ended)
    local title = job.kind == "full" and (job.equipmentOnly and "Disenchant scan" or "Full AH scan") or job.kind == "recipeBrowse" and "Recipe scan" or
        progressTitles[job.purpose] or progressTitles[job.scope] or "Price scan"
    local done, total, unit, suffix = 0, 0, "items", ""
    if job.kind == "targets" then
        total, done = #(job.targets or {}), (job.done or 0) + (job.failures or 0)
        if (job.failures or 0) > 0 then suffix = " - " .. job.failures .. " unavailable" end
    elseif job.kind == "full" then
        total, unit = job.count or 0, "listings"
        local pending = #(job.pending or {})
        if job.nextPending then pending = math.max(0, pending - ((job.retryCursor or 1) - 1)) + #job.nextPending end
        done = math.max(0, (job.cursor or 0) - pending)
        if job.equipmentRows then done = math.max(0, done - #job.equipmentRows) end
        if job.phase == "loading" then suffix = " - loading item data" end
        if job.phase == "finalizing" then suffix = " - finalizing prices" end
        if job.phase == "materials" then suffix = " - pricing disenchant materials"
        elseif job.equipmentOnly and job.phase == "reading" then suffix = " - scanning weapons and armour" end
    elseif job.kind == "recipeBrowse" and job.phase == "resolve" then
        total, done, unit = #(job.items or {}), (job.cursor or 1) - 1, "recipes checked"
        suffix = " - checking recipe data"
    end
    done = math.min(total, done)
    local value = total > 0 and done / total or nil
    local counts = total > 0 and string.format(": %d / %d %s (%d%%)", done, total, unit, math.floor(value * 100)) or ""
    if ended then
        if job.completed then
            if job.kind == "full" then
                local unresolved = job.attempt and job.attempt.unresolved or 0
                if unresolved > 0 then
                    return title .. " saved - " .. unresolved .. " listings unresolved", value, "warning"
                end
                return title .. " complete - " .. total .. " listings checked", 1, "positive"
            end
            return title .. " complete" .. counts .. suffix:gsub(" %- checking recipe data", ""), 1,
                (job.failures or 0) > 0 and "warning" or "positive"
        end
        if job.kind == "full" and job.attempt and job.attempt.status == "no server response" then
            return title .. " ended - no server response", nil, "warning"
        end
        return title .. " stopped" .. counts, value, "warning"
    end
    if S.singlePause and job == S.job and job.kind == "targets" then
        return title .. counts .. " - paused for one buyout", value, "warning"
    end
    if job.purchaseHold then return title .. counts .. " - buying; resumes automatically", value, "warning" end
    if job.external and (job.kind ~= "full" or job.phase == "request") then
        return title .. counts .. " - paused for auction controls", value, "warning"
    end
    if job.kind == "full" and (job.phase == "request" or job.phase == "waiting") then
        if job.phase == "request" then return title .. " - preparing", nil, "warning" end
        local late = job.passive and "late reply in background" or S.lateFull == job and "late server reply" or "server response"
        return title .. " - waiting for " .. late .. " (" .. math.floor(clock() - (job.sentAt or clock())) .. "s)", nil, "warning"
    end
    if job.kind == "recipeBrowse" and job.phase ~= "resolve" then
        return title .. " - discovering listings (" .. #(job.items or {}) .. " found)", nil, "price"
    end
    if job.kind == "recipeBrowse" and done == total and job.pending and next(job.pending) then
        return title .. " - loading recipe data (" .. total .. " checked)", nil, "warning"
    end
    return title .. counts .. suffix, value, "price"
end

function FP.NoteDeferredScanWork(kind)
    local job = S.job and S.job.kind == "full" and S.job or S.lateFull
    if not job or not job.attempt then return end
    local field = kind == "item" and "itemEventsDeferred" or "professionEventsDeferred"
    job.attempt[field] = (job.attempt[field] or 0) + 1
end

function FP.FullScanDiagnostic()
    local attempt = fullState().attempt
    if not attempt then return end
    return "Last full scan: " .. attempt.status .. "; request " .. (attempt.sent and "sent" or "not sent") ..
        (attempt.delay and (" after " .. string.format("%.1f", attempt.delay) .. "s") or "") ..
        (attempt.count and ("; " .. attempt.count .. " listings received") or "") ..
        (attempt.priced and ("; " .. attempt.priced .. " prices saved") or "") ..
        (attempt.optionalDetails and ("; " .. attempt.optionalDetails .. " rows usable without optional details") or "") ..
        (attempt.unresolved and ("; unresolved " .. attempt.unresolved .. " rows / " .. attempt.incompleteItems ..
            " items / " .. attempt.unknownRows .. " unidentified") or "") ..
        (attempt.details and ("; " .. attempt.details) or "") ..
        "; response events " .. (attempt.responseEvents or 0) ..
        (attempt.responseDelay and ("; reply after " .. math.floor(attempt.responseDelay) .. "s") or "") ..
        (attempt.otherRequestErrors and ("; AH request errors after snapshot " .. attempt.otherRequestErrors) or "") ..
        "; AH traffic sent/queued/replies " .. (attempt.messagesSent or 0) .. "/" ..
            (attempt.messagesQueued or 0) .. "/" .. (attempt.messageResponses or 0) ..
        (attempt.bufferBefore and ("; buffered rows before request " .. attempt.bufferBefore) or "") ..
        (attempt.bufferAfter and (" / after wait " .. attempt.bufferAfter) or "") ..
        "; deferred profession/item updates " .. (attempt.professionEventsDeferred or 0) .. "/" .. (attempt.itemEventsDeferred or 0) ..
        (attempt.reason and (". " .. attempt.reason) or "")
end

function FP.CancelScan(reason, pauseAutomatic)
    S.singlePause = nil
    if pauseAutomatic ~= false or not FP.ahOpen then FP.pendingPlanScan = nil end
    local full = S.job and S.job.kind == "full" and S.job or S.lateFull
    if full then
        S.fullFailure = reason or "Full scan cancelled. Previous prices kept."
        if full.attempt then full.attempt.status, full.attempt.reason = "stopped", S.fullFailure end
    end
    local job = S.job
    if job and job.scope == "shopping" and not reason then FP.ClearShoppingScan() end
    if job and job.purpose == "listed" then
        for _, target in ipairs(job.targets) do
            if FP.listed.checks[FP.KeyString(target.key)] then
                FP.CompetitionCheck(target.key, "failed", reason or "Check cancelled; previous prices kept.")
            end
        end
    end
    S.job = nil -- Late events cannot resume or commit this job.
    S.purchaseJob = nil
    S.lateFull = nil
    S.recoverGear = nil
    if pauseAutomatic ~= false and FP.PauseRecipeScan then FP.PauseRecipeScan() end
    if pauseAutomatic ~= false and FP.listed then FP.listed.paused = true end
    notify(reason or "Scan cancelled. Previously completed prices were kept.")
end

-- Merely changing tabs never abandons a scan. A native item/browse request
-- owns the search channel until the player leaves the native results; completed targets
-- remain queued. Replication uses a separate result buffer and can keep reading.
function FP.YieldScanToSearch(request, key)
    S.singlePause = nil
    local job = searchJob() or S.lateFull
    if not job then return end
    local previous = job.external
    local item = request == "SendSearchQuery" or request == "SendSellSearchQuery" or
        request == "RequestMoreItemSearchResults" or request == "RequestMoreCommoditySearchResults" or
        request == "RefreshItemSearchResults" or request == "RefreshCommoditySearchResults"
    if not item and S.job then
        local browse = S.job.resumeDisenchantBrowse or (S.job.earlyRows and S.job)
        if browse then browse.pagesReplaced = true end
    end
    if request == "RequestMoreCommoditySearchResults" or request == "RefreshCommoditySearchResults" then key = {itemID = key} end
    job.external = {kind = item and "item" or "browse", identity = item and FP.KeyString(key),
        itemID = item and key and key.itemID, started = previous and previous.started or clock(),
        expires = clock() + SEARCH_TIMEOUT}
    S.nextRequest = math.max(S.nextRequest, clock() + REQUEST_GAP)
    if job.kind ~= "full" then
        notify("Scan paused for auction controls; progress kept. Return to an addon tab to resume.")
    end
end

function FP.ScanForegroundEvent(kind, key, commodity)
    local job = searchJob() or S.lateFull
    local external = job and job.external
    if not external then return false end
    local matches = kind == "error" or (kind == external.kind and (kind == "browse" or
        (commodity and key == external.itemID) or (not commodity and FP.KeyString(key) == external.identity)))
    if not matches then return false end
    external.readyAt = clock() + REQUEST_GAP
    return true
end

local function resumeAfterSearch(job, now, api)
    local external = job.external
    local ah, modes = AuctionHouseFrame, AuctionHouseFrameDisplayMode
    if ah and ah:IsVisible() and job.purpose ~= "dealBuy" then
        local search = ah.SearchBar and ah.SearchBar.SearchBox
        local popup = ah.BuyDialog and ah.BuyDialog:IsShown() or FP.Call(StaticPopup_FindVisible, "BUYOUT_AUCTION") or
            FP.Call(StaticPopup_FindVisible, "BID_AUCTION")
        local mode = ah.GetDisplayMode and ah:GetDisplayMode()
        local shopping = job.automatic and job.scope == "shopping"
        local browsing = external
        if shopping then browsing = S.nativeBrowseUsed or (external and external.kind == "item") end
        local nativeResults = (external or shopping) and modes and mode and
            (mode == modes.Buy and browsing or mode == modes.ItemBuy or
            mode == modes.CommoditiesBuy or mode == modes.ItemSell or mode == modes.CommoditiesSell or
            mode == modes.WoWTokenBuy or mode == modes.WoWTokenSell)
        if (search and search.HasFocus and search:HasFocus()) or popup or nativeResults or FP.CancelBatchBusy() then
            -- Native pages share the search cache. A result event is not the end
            -- of the interaction: the player may still select a row or buy it.
            external = external or {kind = "interaction", started = now}
            job.external = external
            external.expires, external.readyAt = now + SEARCH_TIMEOUT, now + REQUEST_GAP
            return false
        end
    end
    if not external then return true end
    local readyAt = external.readyAt or external.expires
    if now < readyAt or now < S.nextRequest then return false end
    if FP.Call(api.IsThrottledMessageSystemReady) ~= true then
        if now > external.expires + READY_TIMEOUT then
            if S.purchaseJob == job then
                job.failures, job.message = job.failures + 1, "The foreground AH search did not release the purchase price check."
                S.purchaseJob = nil
            else
                FP.CancelScan("The foreground AH search did not release the server. Scan stopped; previous prices kept. Recheck when the AH is ready.")
            end
        end
        return false
    end
    job.external = nil
    if job.kind == "targets" then
        -- Its partial cache may have been replaced by the native query. Retry
        -- only the unfinished item, with a fresh timeout and page sequence.
        resetTargetRequest(job)
        job.deadline = nil
        job.prepareDeadline = job.current and now + READY_TIMEOUT or nil
        job.targetStarted = job.current and now or nil
        if dealRecheck(job) then job.lastProgress = (job.lastProgress or external.started) + now - external.started end
    elseif job.kind == "full" and job.phase == "request" then
        -- Foreground activity does not spend the full scan's readiness timeout.
        job.started, job.readySince = job.started + now - external.started, nil
    elseif job.kind == "disenchantBrowse" and job.phase ~= "rank" then
        -- Another search can replace or interrupt the browse pages. Restart
        -- discovery from a clean query when the foreground releases the AH.
        FP.ResetDisenchantBrowse(job, now)
    elseif job.kind == "recipeBrowse" then
        if job.phase == "resolve" then
            local elapsed = now - external.started
            job.started, job.resolveDeadline = job.started + elapsed, job.resolveDeadline + elapsed
        else
            -- The browse cache is shared. Discover again rather than mixing
            -- the player's browse results into recipe availability.
            job.phase, job.started, job.at = "request", now, time()
            job.items, job.seen, job.pending, job.pages = {}, {}, {}, 0
            job.deadline, job.cursor, job.resolveDeadline, job.retryAt = nil, nil, nil, nil
        end
    end
    S.message = "Resuming scan; completed prices kept."
    return true
end

function FP.FullScanWait()
    local at = math.max(fullState().lastFullRequest or 0, FP.market.lastFullRequest or 0)
    -- Saved time() has whole-second precision; do not send on the exact server
    -- cooldown boundary, where an early request can be silently ignored.
    return at > 0 and math.max(0, at + FULL_COOLDOWN + COOLDOWN_MARGIN - time()) or 0
end

function FP.StartFullScan(options)
    if FP.DealBuyBusy() then notify("Close the purchase helper before starting another scan.");return false end
    if FP.CancelBatchBusy and FP.CancelBatchBusy() then return false end
    if not FP.ahOpen then notify("Open the auction house before scanning."); return false end
    if S.job then notify("A scan is already running. Cancel it first."); return false end
    if FP.FullScanWait() > 0 then
        notify("Full scan cooldown: " .. math.ceil(FP.FullScanWait() / 60) .. " minutes. Use a targeted scan to recheck existing items.")
        return false
    end
    local api = C_AuctionHouse or {}
    if type(api.ReplicateItems) ~= "function" or type(api.GetNumReplicateItems) ~= "function" or
        type(api.GetReplicateItemInfo) ~= "function" then
        S.fullFailure = "This client does not provide full AH scans. Use Scan all recipes for item prices."
        notify(S.fullFailure); return false
    end
    FP.ResumeRecipeScan()
    S.lateFull, S.fullFailure = nil, nil
    local attempt = {started = time(), status = "preparing", responseEvents = 0}
    fullState().attempt = attempt
    S.job = {kind = "full", phase = "request", started = clock(), attempt = attempt,
        notBefore = (S.openedAt or clock()) + OPEN_SETTLE, snapshot = {}, pending = {}, unresolved = {},
        keys = {}, keyPending = {}, itemRequested = {}}
    if type(options) == "table" and options.equipmentOnly then
        S.job.equipmentOnly, S.job.materials, S.job.itemKinds = true, FP.DisenchantScanMaterials(), {}
        S.job.equipmentRows, S.job.equipmentRead = {}, 0
        -- Without any recent material quotes the first pass is better spent
        -- finishing the material snapshot than repricing gear on partial data.
        for id in pairs(S.job.materials) do
            if not FP.DisenchantMaterialNeedsCheck(id) then S.job.hasRecentMaterials = true; break end
        end
    end
    notify("Full AH scan: preparing the auction house...")
    FP.ScanTick()
    return true
end

function FP.ScanTargets(scope, recipeID, planItems)
    local targets, seen, variantTargets = {}, {}, {}
    local itemList = scope == "shopping" or planItems ~= nil
    local books = FP.professionPlans and FP.professionPlans.vendorBooks
    local function add(id, link, allVariants)
        if not FP.Positive(id) then return end
        if itemList and books and books[id] then return end
        local facts = itemList and FP.ItemFacts(id) or nil
        if facts and (facts.bindType == 1 or facts.bindType == 4) then return end
        local key = allVariants and {itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0} or FP.ItemKey(id, link, facts)
        local identity = FP.KeyString(key) or (tostring(id) .. ":" .. (link or ""))
        if allVariants then identity = identity .. ":variants" end
        if not seen[identity] then
            seen[identity] = true
            local target = {itemID = id, link = link, key = key, identity = identity}
            if allVariants then
                target.variants = {}
                variantTargets[id] = target.variants
            end
            targets[#targets + 1] = target
        end
    end
    if planItems then
        for id in pairs(planItems) do add(id) end
    elseif scope == "shopping" then
        FP.ShoppingScanItems(add)
        -- A complete sell search also retires old buyouts for rolls that
        -- disappeared. Index the shared quotes once for all requested rolls.
        if next(variantTargets) then
            for identity, quote in pairs(FP.AccountPlanning().quotes) do
                local key = quote.itemKey
                local variants = key and variantTargets[key.itemID]
                if variants and FP.Positive(key.itemLevel) and (key.battlePetSpeciesID or 0) == 0 then
                    variants[identity] = key
                end
            end
        end
    else
        local entries = {}
        for id, recipe in pairs(FP.db.recipes) do
            if FP.IsRecordedRecipe(recipe) and (not recipeID or id == recipeID) then
                entries[#entries + 1] = {recipe = recipe, owner = FP.CharacterKey()}
            end
        end
        if scope == "recipes" and not recipeID then
            for _, candidate in ipairs(FP.KnownCrafters()) do
                if candidate.owner ~= FP.CharacterKey() then entries[#entries + 1] = candidate end
            end
        end
        -- Keep each high-level recipe's output and inputs together. The first use
        -- of a shared ingredient wins, so lower recipes never demote its priority.
        for _, entry in ipairs(FP.SortRecipeEntries(entries)) do
            local recipe = entry.recipe
            local facts = recipe.outputID and FP.ItemFacts(recipe.outputID) or {}
            if not recipe.cannotAuction and facts.bindType ~= 1 and facts.bindType ~= 4 then add(recipe.outputID, recipe.outputLink) end
            for _, reagent in ipairs(recipe.reagents or {}) do add(reagent.itemID, reagent.link) end
            for _, itemID in ipairs(recipe.scanItems or {}) do add(itemID) end
            if recipe.outputID then
                local key = FP.ItemKey(recipe.outputID, recipe.outputLink)
                for _, itemID in ipairs(FP.DisenchantMaterials(key, recipe.outputLink)) do add(itemID) end
            end
        end
    end
    if recipeID and FP.db.settings.buyOrCraft ~= false then for id in pairs(FP.SourceScanIDs(recipeID)) do add(id) end end
    if itemList then
        -- Use the normal target builder even while counterpart item data loads.
        for i = 1, #targets do
            local other = FP.EssenceCounterpart(targets[i].itemID)
            if other then add(other) end
        end
        table.sort(targets, function(a, b)
            if a.itemID ~= b.itemID then return a.itemID < b.itemID end
            return a.identity < b.identity
        end)
    end
    return targets
end

function FP.StartTargetScan(scope, recipeID, options)
    if FP.DealBuyBusy() and (not options or options.purpose ~= "dealBuy") then return false end
    if FP.CancelBatchBusy and FP.CancelBatchBusy() then return false end
    if not FP.ahOpen then notify("Open the auction house before scanning."); return false end
    options = options or {}
    local alongside = (options.purpose == "dealBuy" or options.wheelCheck) and (S.job or S.lateFull)
    if S.purchaseJob or S.job and not alongside or S.job and S.job.purpose == "dealBuy" then
        notify("A scan is already running. Cancel it first."); return false
    end
    if options.automatic and FP.FullScanPending() then return false end
    local targets = options.targets or FP.ScanTargets(scope, recipeID)
    if #targets == 0 then notify("Nothing to scan. Read your recipes or add a recipe to the shopping list."); return false end
    if options.purpose == "gearRecovery" then S.recoverGear = nil end
    if not alongside then FP.ReplaceLateFullScan() end
    if not options.automatic and not alongside then FP.ResumeRecipeScan() end
    local job = { kind = "targets", targets = targets, index = 0, failures = 0, done = 0,
        automatic = options.automatic, purpose = options.purpose, scope = scope, lastProgress = clock(),
        wheelCheck = options.wheelCheck, quickGear = options.quickGear, autoGear = options.autoGear, market = options.market,
        resumeDisenchantBrowse = options.resumeDisenchantBrowse, wheelPreparation = options.wheelPreparation }
    if alongside then
        S.purchaseJob = job
        FP.HoldScanForPurchase()
    else S.job = job end
    if options.purpose == "listed" then
        for _, target in ipairs(targets) do FP.CompetitionCheck(target.key, "pending") end
    end
    searchStatus(job, (options.automatic and "Automatic scan: " or "Preparing ") .. #targets .. " item searches...")
    if options.quickGear then FP.RefreshVendorDealsUI() else FP.Refresh() end
    FP.ScanTick()
    return true, job
end

local function stopTargetRecheck(job, message)
    if job == S.purchaseJob and job.wheelCheck then
        job.message, S.purchaseJob = message, nil
        FP.ReleasePurchaseScanHold()
        FP.RefreshVendorDealsUI()
    else FP.CancelScan(message) end
end

local function advance(success, reason)
    local job = searchJob()
    if not job or job.kind ~= "targets" then return end
    FP.RecordScanAttempt(job.current, success)
    if job.current and job.current.browseLead then
        FP.MarkDisenchantBrowseChecked(job.current.identity, job.current.browseLead, success)
    end
    if FP.DealScanAttempt then FP.DealScanAttempt(job.current, success, reason, job.purpose) end
    if not success and job.purpose == "listed" and job.current then
        FP.CompetitionCheck(job.current.key, "failed", reason or "No complete auction response; previous prices kept.")
    end
    if success then job.done = job.done + 1 else job.failures = job.failures + 1 end
    job.consecutiveFailures = success and 0 or (job.consecutiveFailures or 0) + 1
    job.lastProgress = clock()
    resetTargetRequest(job)
    job.current, job.deadline, job.prepareDeadline, job.targetStarted, job.retries = nil, nil, nil, nil, nil
    -- Progress text is cheap; the normal UI refresh updates prices in batches.
    searchStatus(job, string.format("Scanning: %d / %d finished, %d unavailable.", job.index, #job.targets, job.failures))
    if dealRecheck(job) and job.consecutiveFailures >= 3 then
        stopTargetRecheck(job, "Recheck stopped after 3 failed items. Previous prices kept; you can retry without a full scan.")
    end
end

local function targetFailed(job, reason)
    if (job.purpose == "listed" or dealRecheck(job)) and (job.retries or 0) < 1 and job.current and
        clock() - (job.targetStarted or clock()) < 270 then
        job.retries = (job.retries or 0) + 1
        resetTargetRequest(job)
        job.deadline, job.prepareDeadline = nil, clock() + READY_TIMEOUT
        S.nextRequest = math.max(S.nextRequest, clock() + 1.5)
        if job.purpose == "listed" then FP.CompetitionCheck(job.current.key, "pending", "Retrying: " .. reason) end
        searchStatus(job, "Retrying an item check; completed items kept.")
    else advance(false, reason) end
end

function FP.ScanRequestError()
    FP.lastBuySearch = nil
    if S.purchaseJob then
        if FP.ScanForegroundEvent("error") then return end
        local job = S.purchaseJob
        if job.sent then targetFailed(job, "The server rejected the purchase price check.")
        else S.nextRequest = math.max(S.nextRequest, clock() + 1.5) end
        return
    end
    if FP.DealBuyBusy() and FP.dealBuy.pending then return end
    if FP.ScanForegroundEvent("error") then return end
    local job = S.job
    if not job then return end
    if job.kind == "full" and (job.phase == "reading" or job.phase == "materials" or job.phase == "loading" or job.phase == "finalizing") then
        -- A search/metadata request error cannot revoke an already received
        -- replicate buffer. The reader still checks that the snapshot is stable.
        job.attempt.otherRequestErrors = (job.attempt.otherRequestErrors or 0) + 1
    elseif job.kind == "targets" then
        if job.sent then targetFailed(job, "The server rejected the item request.")
        else S.nextRequest = math.max(S.nextRequest, clock() + 1.5) end
    else FP.CancelScan("The server rejected an auction request. Completed prices were kept; retry shortly.") end
end

function FP.ReadSearchResults(itemKey, commodity)
    local api = C_AuctionHouse
    if not api then return nil, "unavailable" end
    itemKey = FP.AuctionKey(itemKey, commodity)
    if not itemKey then return nil, "unavailable" end
    local identity = commodity and itemKey.itemID or itemKey
    local count = FP.Call(commodity and api.GetNumCommoditySearchResults or api.GetNumItemSearchResults, identity)
    local full = FP.Call(commodity and api.HasFullCommoditySearchResults or api.HasFullItemSearchResults, identity)
    if full ~= true then return nil, "partial", count end
    if not FP.Finite(count) or count < 0 or count ~= math.floor(count) then return nil, "unavailable" end
    local observation = FP.NewObservation(itemKey, time(), "AH search")
    observation.nativeKey, observation.commodity = true, commodity == true
    local competition, seen, matchedRows, mismatched = {}, {}, 0, false
    local facts = not commodity and FP.ItemFacts(itemKey.itemID)
    local buyRows = FP.WantsDealBuyResults(itemKey, commodity) and {}
    local vendorDeals = FP.BeginVendorSearch(itemKey)
    local disenchantDeals = not commodity and FP.BeginDisenchantSearch(itemKey)
    local ownershipMissing = false
    for index = 1, count do
        local row = FP.Call(commodity and api.GetCommoditySearchResultInfo or api.GetItemSearchResultInfo, identity, index)
        if not row or not FP.Finite(row.quantity) or row.quantity < 0 or row.quantity ~= math.floor(row.quantity) then return nil, "incomplete" end
        if buyRows then buyRows[#buyRows + 1] = row end
        if commodity then
            if row.itemID and row.itemID ~= itemKey.itemID then return nil, "incomplete" end
            if row.quantity > 0 and (not FP.Positive(row.unitPrice) or row.unitPrice ~= math.floor(row.unitPrice)) then return nil, "incomplete" end
            if vendorDeals and row.quantity > 0 and (type(row.containsAccountItem) ~= "boolean" or type(row.containsOwnerItem) ~= "boolean") then
                ownershipMissing = true
            end
            local owned = row.numOwnerItems
            if row.containsOwnerItem and (owned == nil or owned == 0) and row.totalNumberOfOwners == 1 then owned = row.quantity end
            if row.containsOwnerItem and owned == nil then return nil, "incomplete" end
            owned = owned or 0
            if not FP.Finite(owned) or owned < 0 or owned > row.quantity or owned ~= math.floor(owned) then return nil, "incomplete" end
            local available = row.quantity - owned
            FP.AddListing(observation, row.unitPrice, available)
            if row.containsAccountItem == false and available > 0 then
                FP.AddPurchaseOption(observation, row.unitPrice, 1, row.auctionID, true)
            end
            if vendorDeals and row.containsAccountItem == false and row.containsOwnerItem == false and FP.Positive(row.quantity) then
                FP.CollectVendorDeal(vendorDeals, itemKey, nil, row.quantity, (row.unitPrice or 0) * row.quantity, true)
            end
            if FP.Positive(row.unitPrice) and FP.Positive(row.quantity) then
                competition[#competition + 1] = {unit = row.unitPrice, quantity = row.quantity,
                    competitorQuantity = row.containsAccountItem and 0 or available,
                    ownershipUncertain = row.containsAccountItem and available > 0 and (row.containsOwnerItem or (row.totalNumberOfOwners or 2) > 1),
                    own = row.containsOwnerItem or owned > 0, auctionID = row.auctionID}
            end
        elseif row.itemKey and FP.KeyString(row.itemKey) ~= FP.KeyString(itemKey) then
            mismatched = true
        elseif FP.Positive(row.quantity) then
            matchedRows = matchedRows + 1
            if row.buyoutAmount ~= nil and (not FP.Finite(row.buyoutAmount) or row.buyoutAmount < 0 or row.buyoutAmount ~= math.floor(row.buyoutAmount)) then return nil, "incomplete" end
            if FP.Positive(row.buyoutAmount) then
                if disenchantDeals and (not row.itemKey or not FP.ItemLinkMatchesAuctionKey(row.itemLink, itemKey)) then
                    return nil, "incomplete"
                end
                if (vendorDeals or disenchantDeals) and (type(row.containsAccountItem) ~= "boolean" or type(row.containsOwnerItem) ~= "boolean") then
                    ownershipMissing = true
                end
                local unit, purchaseQuantity = FP.ItemAuctionAmounts(row, itemKey, facts)
                if not unit then return nil, "incomplete" end
                local prior = row.auctionID and seen[row.auctionID]
                if prior and (prior.quantity ~= row.quantity or prior.buyoutAmount ~= row.buyoutAmount or
                    prior.containsOwnerItem ~= row.containsOwnerItem or prior.containsAccountItem ~= row.containsAccountItem or
                    prior.itemLink ~= row.itemLink) then return nil, "incomplete" end
                if not prior then
                    if row.auctionID then seen[row.auctionID] = row end
                    if FP.RememberPurchaseListing then FP.RememberPurchaseListing(row) end
                    local own = row.containsOwnerItem or row.containsAccountItem
                    competition[#competition + 1] = {unit = unit, quantity = row.quantity,
                        competitorQuantity = own and 0 or row.quantity, own = own, auctionID = row.auctionID,
                        ownershipUncertain = own and (row.totalNumberOfOwners or 1) > 1}
                    if not own then
                        FP.AddListing(observation, unit, row.quantity)
                        if row.containsOwnerItem == false and row.containsAccountItem == false then
                            FP.AddPurchaseOption(observation, row.buyoutAmount, purchaseQuantity, row.auctionID, false)
                            FP.CollectVendorDeal(vendorDeals, itemKey, row.itemLink, row.quantity, unit * row.quantity, false, false, purchaseQuantity)
                            FP.CollectDisenchantDeal(disenchantDeals, itemKey, row.itemLink, row.quantity, unit * row.quantity, false, purchaseQuantity)
                        end
                    end
                end
            end
        end
    end
    if mismatched and matchedRows == 0 then return nil, "incomplete" end -- Replaced cache, not an empty AH.
    if FP.RecordCompetition then FP.RecordCompetition(itemKey, commodity, competition) end
    local unverified = {}
    if vendorDeals then
        if ownershipMissing and not next(vendorDeals.rows) and not next(vendorDeals.missing) then unverified.vendorDeals = true
        else FP.CommitVendorDeals(vendorDeals, FP.KeyString(itemKey)) end
    end
    if disenchantDeals then
        if ownershipMissing and not next(disenchantDeals.groups) then unverified.disenchantDeals = true
        else FP.CommitDisenchantDeals(disenchantDeals, FP.KeyString(itemKey)) end
    end
    for purpose in pairs(unverified) do
        local db, id = FP.market[purpose], FP.KeyString(itemKey)
        if db and db.rows[id] then db.rows[id].ownershipUnverified = true end
        if db and db.groups and db.groups[id] then db.groups[id].ownershipUnverified = true end
    end
    if buyRows then FP.CaptureDealBuyResults(itemKey, buyRows, commodity) end
    return FP.FinishObservation(observation), nil, count, unverified
end

local function recoveredGearKey(row, itemID, facts)
    local exact, link = row.itemKey, row.itemLink
    if link and (type(link) ~= "string" or tonumber(link:match("item:(%d+)")) ~= itemID) then return end
    if (exact.itemLevel or 0) == 0 and link then
        local getLevel = C_Item and C_Item.GetDetailedItemLevelInfo
        if type(getLevel) == "function" and not FP.Positive(FP.Call(getLevel, link)) then return end
        exact = FP.ItemKey(itemID, link, facts)
    end
    if exact and FP.Positive(exact.itemLevel) and exact.itemLevel == math.floor(exact.itemLevel) and
        FP.Finite(exact.itemSuffix or 0) and (exact.itemSuffix or 0) == math.floor(exact.itemSuffix or 0) and
        (exact.battlePetSpeciesID or 0) == 0 then return exact end
end

-- A sell search uses a base ID as its query key. Each result supplies its
-- own exact key. Keep those variants separate and leave the purchase quote
-- to the buyer's normal exact-item search.
local function readGearVariants(key, job)
    local api = C_AuctionHouse
    local count = FP.Call(api.GetNumItemSearchResults, key)
    if FP.Call(api.HasFullItemSearchResults, key) ~= true then return false, "partial", count end
    if not FP.Finite(count) or count < 0 or count ~= math.floor(count) then return false, "unavailable" end
    local scan = FP.NewDisenchantDealScan()
    scan.source, scan.recovered = "Recovered gear", true
    local seen, observations, lowestUnit = {}, {}, nil
    local facts = FP.ItemFacts(key.itemID)
    for index = 1, count do
        local row = FP.Call(api.GetItemSearchResultInfo, key, index)
        local exact = type(row) == "table" and row.itemKey
        if type(exact) ~= "table" or exact.itemID ~= key.itemID or not FP.Finite(row.quantity) or row.quantity < 0 or
            row.quantity ~= math.floor(row.quantity) then return false, "incomplete" end
        local price = row.buyoutAmount
        if price ~= nil and (not FP.Finite(price) or price < 0 or price ~= math.floor(price)) then return false, "incomplete" end
        if row.quantity > 0 and FP.Positive(price) then
            exact = recoveredGearKey(row, key.itemID, facts)
            if not exact or type(row.containsOwnerItem) ~= "boolean" or type(row.containsAccountItem) ~= "boolean" or
                not FP.Positive(row.auctionID) or row.auctionID ~= math.floor(row.auctionID) then return false, "incomplete" end
            local identity, old = FP.KeyString(exact), seen[row.auctionID]
            if old and (old.identity ~= identity or old.quantity ~= row.quantity or old.price ~= price or
                old.owner ~= row.containsOwnerItem or old.account ~= row.containsAccountItem) then return false, "incomplete" end
            if not old then
                seen[row.auctionID] = {identity = identity, quantity = row.quantity, price = price,
                    owner = row.containsOwnerItem, account = row.containsAccountItem}
                local observation = observations[identity] or FP.NewObservation(FP.Copy(exact), scan.at, scan.source)
                observations[identity] = observation
                observation.nativeKey, observation.commodity = true, false
                local unit, purchaseQuantity = FP.ItemAuctionAmounts(row, exact, facts)
                if not unit then return false, "incomplete" end
                lowestUnit = math.min(lowestUnit or unit, unit)
                if not row.containsOwnerItem and not row.containsAccountItem then
                    FP.AddListing(observation, unit, row.quantity)
                    FP.CollectDisenchantDeal(scan, observation.itemKey, row.itemLink, row.quantity, unit * row.quantity, false, purchaseQuantity)
                end
            end
        end
    end
    for identity, previous in pairs(job.current.variants or {}) do
        if not observations[identity] then
            local empty = FP.NewObservation(FP.Copy(previous), scan.at, "AH search")
            empty.nativeKey, empty.commodity = true, false
            observations[identity] = empty
        end
    end
    for identity, observation in pairs(observations) do
        FP.SaveObservation(FP.FinishObservation(observation))
        FP.CommitDisenchantDeals(scan, identity)
        if scan.groups[identity] then job.recoveredVariants = (job.recoveredVariants or 0) + 1 end
    end
    if job.current.recovery then FP.RecordDisenchantGearRecovery(key.itemID, job.current.recovery, scan.at, lowestUnit) end
    return true
end

function FP.SearchEvent(itemKey, commodity)
    if not FP.ahOpen or not itemKey then return end
    if commodity and not FP.Positive(itemKey) then return end
    if not commodity and not FP.KeyString(itemKey) then return end
    FP.ScanForegroundEvent("item", itemKey, commodity)
    local key = commodity and { itemID = itemKey, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } or itemKey
    FP.lastBuySearch = nil
    local job = searchJob()
    local matches = job and not job.external and job.kind == "targets" and job.sent and job.current and
        ((commodity and job.current.key.itemID == key.itemID) or FP.KeyString(job.current.key) == FP.KeyString(key))
    -- A cached SendSearchQuery can dispatch its old rows synchronously. Establish
    -- the owner-separated query first, then wait for the explicit refresh.
    if matches and job.refreshPending then
        if job.refreshPending == "unknown" then job.refreshPending = commodity and "commodity" or "item" end
        return
    end
    if matches and commodity then job.commodityResponse = key.itemID end
    local observation, state, count, unverified
    if matches and (job.current.recovery or job.current.variants) then
        if commodity then targetFailed(job, "Missing gear lookup did not return equipment."); return end
        local recovered
        recovered, state, count = readGearVariants(key, job)
        if recovered then advance(true); return end
    else observation, state, count, unverified = FP.ReadSearchResults(key, commodity) end
    if observation then
        FP.SaveObservation(observation)
        -- This is a complete live search response, not a saved full-scan price.
        -- Reuse it briefly for the first Buy click, within this AH visit only.
        FP.lastBuySearch = {key = FP.Copy(observation.itemKey), identity = FP.KeyString(observation.itemKey),
            commodity = commodity == true, observation = observation, at = clock(), market = FP.market, visit = FP.cancelVisit}
        local nativeGear = not matches and not commodity and FP.NativeDisenchantDetail(key)
        if (nativeGear or matches and not commodity and job.purpose == "disenchantDeals" and job.current.dealEquipment) and
            not (unverified and unverified.disenchantDeals) then
            local deals = FP.market.disenchantDeals
            FP.lastBuySearch.dealGroup = deals and deals.groups[FP.lastBuySearch.identity]
            FP.recentDisenchantQuotes = FP.recentDisenchantQuotes or {}
            FP.recentDisenchantQuotes[FP.lastBuySearch.identity] = FP.lastBuySearch
            if nativeGear then
                local identity = FP.lastBuySearch.identity
                local group = FP.lastBuySearch.dealGroup
                local needsMaterials = false
                if group then
                    for _, id in ipairs(FP.DisenchantMaterials(key, group.link, "metadata")) do
                        if FP.DisenchantMaterialNeedsCheck(id) then needsMaterials = true; break end
                    end
                end
                if not needsMaterials then FP.MarkDisenchantBrowseChecked(identity, nil, true) end
                FP.RefreshCheckedDisenchantDeal(identity)
            end
        end
        if commodity and FP.ApplyCompetitionQuantity then FP.ApplyCompetitionQuantity(key.itemID) end
        if matches then
            if unverified and unverified[job.purpose] then targetFailed(job, "Seller ownership data was incomplete; previous deals kept.")
            else
                if job.purpose == "disenchantDeals" and job.current.dealEquipment and not commodity then
                    local identity = FP.KeyString(observation.itemKey)
                    FP.RefreshCheckedDisenchantDeal(identity, job)
                    if not S.singlePause and job.quickGear and FP.db.settings.disenchantWheelBuy then
                        local top = FP.VisibleDisenchantWheelTop()
                        if top and top.identity == identity and FP.DisenchantWheelRowReady(top) then
                            FP.PrioritizeQuickDisenchantBuy()
                        end
                    end
                end
                advance(true)
            end
        else FP.Refresh() end
    elseif matches and state == "partial" then
        job.more = commodity and "commodity" or "item"
        if type(count) == "number" and (not job.receivedCount or count > job.receivedCount) then
            job.deadline, job.waitingPage = clock() + SEARCH_TIMEOUT, false
        elseif job.receivedCount == nil then job.waitingPage = false end
        job.receivedCount = count or job.receivedCount
        job.readRetry = nil
    elseif matches and (state == "incomplete" or state == "unavailable") then
        -- Item metadata can finish loading without another auction-result event.
        job.readRetry = clock() + 0.25
        job.readCommodity = commodity
        if job.readState ~= state then job.deadline = clock() + SEARCH_TIMEOUT end
        job.more, job.waitingPage = nil, nil
    end
    if matches and job.current then job.readState = state end
end

function FP.CommodityResultsReceived()
    local job = searchJob()
    if not job or job.kind ~= "targets" or job.external or not job.sent or not job.current then return end
    -- This event has no item ID. A keyed reply, a cold cache transition or the
    -- completion of our explicit commodity refresh identifies the active item.
    -- External refresh/query hooks revoke that ownership before accepting data.
    local arrived = job.commodityResponse == job.current.itemID or (job.coldCommodity and
        FP.Call(C_AuctionHouse.HasSearchResults, job.current.key) == true) or
        (job.requestKind == "commodityRefresh" and FP.Call(C_AuctionHouse.HasSearchResults, job.current.key) == true)
    if arrived then FP.SearchEvent(job.current.itemID, true) end
end

local function requestFullItem(job, itemID)
    local now = clock()
    if not job.itemRequested[itemID] or now - job.itemRequested[itemID] >= 5 then
        job.itemRequested[itemID] = now
        FP.Call(C_Item and C_Item.RequestLoadItemDataByID, itemID)
    end
end

local function equipmentKind(job, itemID)
    local kind = job.itemKinds[itemID]
    if not kind then
        if job.materials[itemID] then kind = "material"
        elseif FP.IsDisenchantExcluded(itemID) then kind = "skip"
        else
            local facts = FP.ItemFacts(itemID)
            if facts.classID then
                kind = (facts.classID == 2 or facts.classID == 4) and
                    FP.DisenchantEligibility({itemID = itemID}, nil, facts, "metadata") ~= false and "equipment" or "skip"
            end
        end
        job.itemKinds[itemID] = kind
    end
    return kind
end

-- Keep buffered equipment ordered by price per item. The reader can take
-- matching listings first under any cap without sorting again on an edit.
local function queueEquipment(rows, row)
    local slot = #rows + 1
    while slot > 1 do
        local parent = math.floor(slot / 2)
        if rows[parent].unit <= row.unit then break end
        rows[slot], slot = rows[parent], parent
    end
    rows[slot] = row
end

local function takeEquipment(rows)
    local first, last = rows[1], table.remove(rows)
    local slot, size = 1, #rows
    if size == 0 then return first end
    while slot * 2 <= size do
        local child = slot * 2
        if child < size and rows[child + 1].unit < rows[child].unit then child = child + 1 end
        if last.unit <= rows[child].unit then break end
        rows[slot], slot = rows[child], child
    end
    rows[slot] = last
    return first
end

local function replicateRow(job, index, buffered)
    local api = C_AuctionHouse
    local quantity, buyout, owner, fullName, itemID, hasAllInfo, link
    if buffered then
        if equipmentKind(job, buffered.itemID) == "skip" then return true end
        quantity, buyout, owner, fullName, itemID, hasAllInfo, link = buffered.quantity, buffered.buyout,
            buffered.owner, buffered.fullName, buffered.itemID, buffered.hasAllInfo, buffered.link
    else
        local ok, status, _
        ok, _, _, quantity, _, _, _, _, _, _, buyout, _, _, _, owner, fullName, status, itemID, hasAllInfo =
            pcall(api.GetReplicateItemInfo, index)
        if not ok then return false, nil, "row unavailable" end
        if buyout == 0 or (status and status ~= 0) or (job.player and (owner == job.player or fullName == job.fullPlayer)) then return true end
        -- Only a missing server ID needs an auction link during classification.
        if not FP.Positive(itemID) then
            link = FP.Call(api.GetReplicateItemLink, index)
            itemID = tonumber((link or ""):match("item:(%d+)"))
            if not itemID then return false, nil, "item ID unavailable" end
        end
        if job.equipmentOnly and itemID == math.floor(itemID) then
            local kind = equipmentKind(job, itemID)
            if kind == "skip" then return true end
            if job.phase == "materials" and kind ~= "material" then
                -- Keep only potentially eligible rows. Resolve their exact
                -- links after the material pass without reading row info again.
                local unit = FP.Positive(buyout) and FP.Positive(quantity) and buyout / quantity or math.huge
                queueEquipment(job.equipmentRows, {index = index, itemID = itemID, link = link, unit = unit,
                    buyout = buyout, quantity = quantity, owner = owner, fullName = fullName, hasAllInfo = hasAllInfo})
                return true
            end
        end
    end
    link = link or FP.Call(api.GetReplicateItemLink, index)
    local linkID = tonumber((link or ""):match("item:(%d+)"))
    if not FP.Positive(itemID) or itemID ~= math.floor(itemID) then return false, nil, "item ID unavailable" end
    if linkID and linkID ~= itemID then return false, nil, "item identity mismatch" end
    if not FP.Positive(quantity) or quantity ~= math.floor(quantity) or not FP.Positive(buyout) then
        return false, itemID, "price or quantity unavailable"
    end
    -- Repeated identical links share metadata work; different gear links keep
    -- their own level/suffix. Unresolved keys are never cached.
    local cacheKey = link or itemID
    if job.keyPending[cacheKey] and clock() < job.keyPending[cacheKey].at then
        return false, itemID, job.keyPending[cacheKey].reason, buyout / quantity
    end
    local key, reason = job.keys[cacheKey], "item key unavailable"
    if not key then
        local facts = FP.ItemFacts(itemID)
        -- Never substitute the base item link for an auction's equipment variant.
        if not linkID and (facts.classID == 2 or facts.classID == 4) then reason = "equipment link unavailable"
        elseif (facts.classID == 2 or facts.classID == 4) and C_Item and type(C_Item.GetDetailedItemLevelInfo) == "function" and
            not FP.Positive(FP.Call(C_Item.GetDetailedItemLevelInfo, link)) then reason = "equipment level unavailable"
        elseif itemID == 82800 or (link and link:find("battlepet:", 1, true)) then
            local species = tonumber((link or ""):match("battlepet:(%d+)"))
            if FP.Positive(species) then key = {itemID = itemID, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = species}
            else reason = "pet identity unavailable" end
        else key = FP.ItemKey(itemID, link, facts) end
    end
    if not key then
        requestFullItem(job, itemID); job.keyPending[cacheKey] = {at = clock() + .25, reason = reason}
        return false, itemID, reason, buyout / quantity
    end
    job.keys[cacheKey] = key
    local identity = FP.KeyString(key)
    local observation = job.snapshot[identity] or FP.NewObservation(key, job.at, "Full AH scan")
    job.snapshot[identity] = observation
    local previousUnit = observation.unit
    FP.AddListing(observation, buyout / quantity, quantity)
    if observation.unit ~= previousUnit then FP.NotifyLiveDealPrice(job, key.itemID) end
    FP.CollectVendorReplicate(job.vendorDeals, key, link, quantity, buyout, owner, fullName)
    FP.CollectDisenchantReplicate(job.disenchantDeals, key, link, quantity, buyout, owner, fullName)
    if hasAllInfo == false then job.attempt.optionalDetails = (job.attempt.optionalDetails or 0) + 1 end
    return true
end

local function readFullRow(job, index, buffered)
    local ok, itemID, reason, unit = replicateRow(job, index, buffered)
    if ok then
        if job.unresolved[index] then job.lastProgress = clock() end
        job.unresolved[index] = nil
    else
        local row = job.unresolved[index] or {}
        row.itemID, row.reason, row.unit = itemID, reason, unit
        job.unresolved[index] = row
    end
    return ok
end

local function incompleteSnapshot(job)
    local items, causes, samples, rows, unknown, count = {}, {}, {}, 0, 0, 0
    local missingEquipment = {}
    for _, row in pairs(job.unresolved) do
        rows = rows + 1
        causes[row.reason] = (causes[row.reason] or 0) + 1
        if row.itemID then
            if FP.Positive(row.unit) and (row.reason == "equipment link unavailable" or row.reason == "equipment level unavailable") then
                local entry = missingEquipment[row.itemID] or {unit = row.unit, rows = 0}
                entry.unit, entry.rows = math.min(entry.unit, row.unit), entry.rows + 1
                missingEquipment[row.itemID] = entry
            end
            if not items[row.itemID] then
                items[row.itemID], count = true, count + 1
                if #samples < 8 then samples[#samples + 1] = row.itemID end
            end
        else unknown = unknown + 1 end
    end
    local details = {}
    for reason, number in pairs(causes) do details[#details + 1] = reason .. ": " .. number end
    table.sort(details); table.sort(samples)
    if #samples > 0 then details[#details + 1] = "item IDs " .. table.concat(samples, ", ") end
    job.attempt.unresolved, job.attempt.incompleteItems, job.attempt.unknownRows = rows, count, unknown
    job.attempt.details = #details > 0 and table.concat(details, "; ") or nil
    return items, rows, unknown, count, missingEquipment
end

local function publishSnapshot(job)
    if S.job ~= job then return end
    local incomplete, unresolved, unknown, itemCount, missingEquipment = incompleteSnapshot(job)
    local partial, shared = unresolved > 0, FP.AccountPlanning()
    job.disenchantDeals.missingEquipment = missingEquipment
    local function newer(observation, identity)
        return FP.ObservationTime(observation) > job.at or
            (observation and job.concurrentPrices and job.concurrentPrices[identity] == observation)
    end
    local function blocked(observation)
        local id = observation.itemKey.itemID
        return unknown > 0 or incomplete[id] or job.purchasedItems and job.purchasedItems[id]
    end
    if job.equipmentOnly then
        -- This snapshot deliberately omits unrelated markets. Never erase their
        -- prices/vendor deals or claim that they were fully scanned.
        local count = 0
        local previous = {}
        for key in pairs(shared.quotes) do previous[key] = FP.SharedObservation(key) end
        for key in pairs(FP.market.quotes) do previous[key] = FP.SharedObservation(key) end
        for key, observation in pairs(previous) do
            local relevant = job.materials[observation.itemKey.itemID] or job.snapshot[key] ~= nil or incomplete[observation.itemKey.itemID]
            if relevant and not newer(observation, key) then
                if blocked(observation) then
                    local retained = FP.Copy(observation)
                    retained.complete, retained.invalidatedAt = false, job.at
                    FP.market.quotes[key], shared.quotes[key] = retained, retained
                    shared.priceRevision = shared.priceRevision + 1
                elseif job.materials[observation.itemKey.itemID] and not job.snapshot[key] then
                    FP.SaveObservation(FP.FinishObservation(FP.NewObservation(observation.itemKey, job.at, "Equipment scan")), nil, true)
                end
            end
        end
        for _, observation in pairs(job.snapshot) do
            if not blocked(observation) then
                if observation.tiers then FP.FinishObservation(observation) end
                local identity = FP.KeyString(observation.itemKey)
                if not newer(FP.SharedObservation(identity), identity) then
                    FP.SaveObservation(observation, job.prepared[FP.KeyString(observation.itemKey)], true); count = count + 1
                end
            end
        end
        local scan = job.disenchantDeals
        scan.equipmentOnly = true
        scan.partial = partial and {rows = unresolved, items = itemCount, unknown = unknown} or nil
        scan.incompleteItems = partial and incomplete or nil
        for _, group in pairs(scan.groups) do
            if unknown > 0 or incomplete[group.key.itemID] then group.needsRecheck = true end
        end
        FP.CommitDisenchantDeals(scan, nil, job.count)
        job.attempt.status, job.attempt.finished = partial and "partial" or "complete", time()
        job.attempt.reason, job.attempt.priced, job.completed = nil, count, true
        S.job, S.fullFailure, S.lateFull = nil, nil, nil
        S.recoverGear = next(missingEquipment) and FP.market.disenchantDeals or nil
        notify(string.format("Equipment scan saved: %d equipment/material prices; %d listings unresolved.", count, unresolved))
        return
    end
    -- An incomplete item must not publish a price/depth from just some of its
    -- auctions. Other items remain usable. Unidentified rows prevent any claim
    -- of complete price coverage, but confirmed deal listings can still be saved.
    for key, observation in pairs(job.snapshot) do if blocked(observation) then job.snapshot[key] = nil end end
    local previous = {}
    for key in pairs(shared.quotes) do previous[key] = FP.SharedObservation(key) end
    for key in pairs(FP.market.quotes) do previous[key] = FP.SharedObservation(key) end
    for key, observation in pairs(previous) do
        if newer(observation, key) then job.snapshot[key] = observation
        elseif blocked(observation) then
            local retained = FP.Copy(observation)
            retained.complete, retained.invalidatedAt = false, job.at
            job.snapshot[key], shared.quotes[key] = retained, retained
            shared.priceRevision = shared.priceRevision + 1
        elseif not job.snapshot[key] then
            FP.ShareObservation(FP.FinishObservation(FP.NewObservation(observation.itemKey, job.at, "AH full scan")), nil, true)
        end
    end
    local count = 0
    for _, observation in pairs(job.snapshot) do
        if observation.tiers then FP.FinishObservation(observation) end
        if observation.complete then
            local prepared = job.prepared[FP.KeyString(observation.itemKey)]
            if prepared and prepared.observation ~= observation then prepared = nil end
            FP.ShareObservation(observation, prepared, true)
            if FP.RecordSaleHistory then FP.RecordSaleHistory(observation, prepared and prepared.history) end
            if observation.at == job.at and FP.Positive(observation.unit) then count = count + 1 end
        end
        FP.market.itemKeys[observation.itemKey.itemID] = observation.itemKey
    end
    FP.market.quotes = job.snapshot
    FP.market.lastFullScan = not partial and job.at or nil
    FP.market.lastPartialScan = partial and job.at or nil
    shared.partialScanAt = partial and job.at or nil
    local coverage = partial and {rows = unresolved, items = itemCount, unknown = unknown} or nil
    job.vendorDeals.partial, job.disenchantDeals.partial = coverage, coverage
    job.vendorDeals.incompleteItems = partial and incomplete or nil
    job.disenchantDeals.incompleteItems = partial and incomplete or nil
    for _, row in pairs(job.vendorDeals.rows) do
        if unknown > 0 or incomplete[row.itemID] then row.needsRecheck = true end
    end
    for _, group in pairs(job.disenchantDeals.groups) do
        if unknown > 0 or incomplete[group.key.itemID] then group.needsRecheck = true end
    end
    FP.CommitVendorDeals(job.vendorDeals, nil, job.count)
    FP.CommitDisenchantDeals(job.disenchantDeals, nil, job.count)
    job.attempt.status, job.attempt.finished, job.attempt.reason = partial and "partial" or "complete", time(), nil
    job.attempt.priced = count
    job.completed = true
    S.fullFailure, S.lateFull = nil, nil
    S.job = nil
    if partial then
        notify(string.format("Full scan saved: %d prices; %d listings unresolved. Details: /fprofit status.", count, unresolved))
    else notify(string.format("Full scan complete: %d auctions, %d priced variants.", job.count, count)) end
end

-- Prepare metadata and history over several frames, then publish the prices
-- together. Cancellation during preparation still leaves previous prices intact.
local function commitSnapshot(job)
    if S.job ~= job then return end
    if not job.prepared then job.prepared, job.preparedCount, job.phase = {}, 0, "finalizing" end
    job.attempt.status = "finalizing prices"
    local started = type(debugprofilestop) == "function" and debugprofilestop()
    for count = 1, 100 do
        local identity, observation = next(job.snapshot, job.prepareCursor)
        if not identity then publishSnapshot(job); return end
        job.prepareCursor = identity
        if observation.tiers then FP.FinishObservation(observation) end
        job.prepared[identity] = FP.PreparePriceObservation(observation)
        job.preparedCount = job.preparedCount + 1
        if started and count % 8 == 0 and debugprofilestop() - started >= READ_BUDGET_MS then break end
    end
    S.message = "Finalizing full AH scan: " .. job.preparedCount .. " item prices prepared."
end

function FP.ReplicateEvent()
    local job = S.job
    if not job and S.lateFull and FP.ahOpen and clock() <= S.lateFull.expires then
        job, S.lateFull = S.lateFull, nil
        S.job, S.fullFailure = job, nil
    end
    if not job or job.kind ~= "full" then return end
    job.attempt.responseEvents = (job.attempt.responseEvents or 0) + 1
    if job.phase ~= "waiting" then return end
    local count = FP.Call(C_AuctionHouse.GetNumReplicateItems)
    if not FP.Finite(count) or count < 0 or count ~= math.floor(count) then FP.CancelScan("No snapshot returned. Previous prices kept."); return end
    job.count, job.cursor, job.phase = count, 0, job.equipmentOnly and "materials" or "reading"
    FP.BeginLiveDealScan(job)
    -- Reading is finite and frame-budgeted. A wall-clock limit discards useful
    -- progress on large markets, low FPS or after the client was minimized.
    job.deadline, job.passive = nil, nil
    job.attempt.status, job.attempt.count, job.attempt.received = job.phase, count, time()
    job.attempt.responseDelay = clock() - job.sentAt
    job.attempt.reason = nil
    notify((job.equipmentOnly and "Pricing disenchant materials from " or "Reading ") .. count .. " auction listings...")
end

local function budgetStart()
    return type(debugprofilestop) == "function" and debugprofilestop() or nil
end

local function budgetUsed(start, processed)
    return start and processed % 25 == 0 and debugprofilestop() - start >= READ_BUDGET_MS
end

local function readEquipment(job, start, limit, cap)
    local rows, processed = job.equipmentRows, 0
    while rows[1] and rows[1].unit <= cap and processed < limit do
        local row = takeEquipment(rows)
        if not readFullRow(job, row.index, row) then job.pending[#job.pending + 1] = row.index end
        processed = processed + 1
        if budgetUsed(start, processed) then break end
    end
    job.equipmentRead = job.equipmentRead + processed
    return processed
end

local function requestFull(job, now, api)
    if now - job.started >= READY_TIMEOUT then
        FP.CancelScan("AH stayed busy: full scan was not sent. No scan cooldown used; try again when searches finish.")
        return
    end
    if job.pollAt and now < job.pollAt then return end
    job.pollAt = now + 0.1
    if now < job.notBefore then
        S.message = "Preparing full AH scan: letting the auction house load (" .. math.ceil(job.notBefore - now) .. "s)."
        return
    end
    if now < S.nextRequest or FP.Call(api.IsThrottledMessageSystemReady) ~= true or
        (S.lastAuctionActivity and now - S.lastAuctionActivity < READY_SETTLE) then
        job.readySince = nil
        S.message = "Preparing full AH scan: auction house busy (" .. math.floor(now - job.started) .. "s)."
        return
    end
    job.readySince = job.readySince or now
    if now - job.readySince < READY_SETTLE then
        S.message = "Preparing full AH scan: checking that the auction house is ready..."
        return
    end
    job.phase, job.sentAt, job.deadline, job.at = "waiting", now, now + RESPONSE_NOTICE, time()
    job.vendorDeals = not job.equipmentOnly and FP.NewVendorDealScan() or nil
    job.disenchantDeals = FP.NewDisenchantDealScan()
    if job.equipmentOnly then job.disenchantDeals.source = "Equipment scan" end
    local realm
    job.player, realm = FP.Call(UnitFullName, "player")
    if job.player then job.fullPlayer = job.player .. "-" .. (realm or GetRealmName()) end
    job.attempt.status, job.attempt.sent, job.attempt.delay = "waiting for response", time(), now - job.started
    job.attempt.openFor = S.openedAt and now - S.openedAt or nil
    job.attempt.bufferBefore = FP.Call(api.GetNumReplicateItems)
    -- Mark before invoking: this API can dispatch its event synchronously.
    local previous, localPrevious = fullState().lastFullRequest, FP.market.lastFullRequest
    fullState().lastFullRequest, FP.market.lastFullRequest = time(), time()
    local ok = invoke(api.ReplicateItems)
    if not ok then
        fullState().lastFullRequest, FP.market.lastFullRequest = previous, localPrevious
        job.attempt.sent = nil
        FP.CancelScan("The client could not send a full AH scan. Previous prices kept; see /fprofit status.")
    elseif S.job == job and job.phase == "waiting" then
        notify("Full AH request sent: waiting for server (0s).")
    end
end

local function lateFullTick(job, now, api)
    if not FP.ahOpen or now > job.expires then
        S.lateFull = nil
        if FP.ahOpen then
            job.attempt.status = "no server response"
            job.attempt.bufferAfter = FP.Call(api.GetNumReplicateItems)
            S.fullFailure = "No full AH response received. Previous prices kept; use a targeted scan or retry when the full-scan cooldown clears."
            job.attempt.reason = S.fullFailure
            notify(S.fullFailure)
        end
    elseif now >= job.sentAt + BACKGROUND_AFTER and not job.passive then
        job.passive, job.attempt.status = true, "waiting in background"
        job.attempt.bufferAfter = FP.Call(api.GetNumReplicateItems)
        S.fullFailure = "Full AH response delayed; still listening in the background. Profession updates resumed. You can use a targeted scan or Stop."
        job.attempt.reason = S.fullFailure
        notify(S.fullFailure)
    end
end

local function fullTick(job, now, api)
    if job.phase == "request" then requestFull(job, now, api); return end
    if job.phase == "waiting" then
        if now >= job.deadline then
            job.expires, job.attempt.status = job.sentAt + FULL_COOLDOWN, "waiting for late response"
            -- A slow reply is not a failed scan. Listen throughout this request's
            -- cooldown, without resending or reading an unconfirmed old buffer.
            S.job, S.lateFull = nil, job
            FP.PauseRecipeScan()
            if FP.listed then FP.listed.paused = true end
            S.fullFailure = "Full AH response delayed. Still listening for a late reply; previous prices kept. Stop remains available."
            job.attempt.reason = S.fullFailure
            notify(S.fullFailure)
            lateFullTick(job, now, api)
        elseif not job.statusAt or now >= job.statusAt then
            job.statusAt = now + 1
            S.message = "Full AH request sent: waiting for server (" .. math.floor(now - job.sentAt) .. "s)."
        end
        return
    end
    -- A changed buffer is never safe to commit, even at the metadata deadline.
    if FP.Call(api.GetNumReplicateItems) ~= job.count then
        FP.CancelScan("Snapshot changed while reading. Previous prices kept."); return
    end
    if job.phase == "finalizing" then commitSnapshot(job); return end
    if job.phase == "loading" and (now > job.deadline or now - job.lastProgress >= METADATA_STALL) then
        commitSnapshot(job); return
    end
    if job.phase == "loading" and now < job.retryAt then return end
    if job.phase == "reading" or job.phase == "materials" then
        local start, processed = budgetStart(), 0
        local limit = start and (job.equipmentOnly and EQUIPMENT_READ_LIMIT or READ_LIMIT) or 200
        if job.phase == "reading" and job.equipmentOnly then
            local rows = job.equipmentRows
            readEquipment(job, start, limit, math.huge)
            S.message = "Scanning weapons and armour: " .. job.equipmentRead .. " / " .. (job.equipmentRead + #rows) .. " listings."
            if #rows > 0 then return end
            job.equipmentRows = nil
        else
            local settings = FP.db.settings
            local cap = job.equipmentOnly and settings.disenchantDealMaxUnitPrice
            if job.equipmentOnly and (settings.disenchantWheelBuy or
                settings.disenchantPauseSingles and job.hasRecentMaterials and FP.DisenchantDealsVisible()) then
                cap = math.min(cap or math.huge, FP.Call(GetMoney) or 0)
            end
            if cap then
                local checked = readEquipment(job, start, EARLY_EQUIPMENT_LIMIT, cap)
                if checked > 0 and start and debugprofilestop() - start >= READ_BUDGET_MS then return end
            end
            while job.cursor < job.count and processed < limit do
                if not readFullRow(job, job.cursor) then job.pending[#job.pending + 1] = job.cursor end
                job.cursor, processed = job.cursor + 1, processed + 1
                if budgetUsed(start, processed) then break end
            end
            local label = job.equipmentOnly and "Pricing disenchant materials: " or "Reading full AH scan: "
            S.message = label .. job.cursor .. " / " .. job.count .. " listings."
            if job.cursor < job.count then return end
            if job.phase == "materials" then
                job.phase, job.attempt.status = "reading", "reading equipment"
                for itemID in pairs(job.materials) do FP.NotifyLiveDealPrice(job, itemID) end
                return
            end
        end
        if #job.pending == 0 then commitSnapshot(job)
        else
            job.phase, job.retryAt, job.deadline, job.lastProgress = "loading", now + 1, now + METADATA_TIMEOUT, now
            job.attempt.status = "loading item data"
            notify("Full AH received: loading item data for " .. #job.pending .. " listings...")
        end
    elseif job.phase == "loading" and now >= job.retryAt then
        job.retryCursor, job.nextPending = job.retryCursor or 1, job.nextPending or {}
        local start, processed = budgetStart(), 0
        local limit = start and READ_LIMIT or 200
        while job.retryCursor <= #job.pending and processed < limit do
            if not readFullRow(job, job.pending[job.retryCursor]) then
                job.nextPending[#job.nextPending + 1] = job.pending[job.retryCursor]
            end
            job.retryCursor, processed = job.retryCursor + 1, processed + 1
            if budgetUsed(start, processed) then break end
        end
        if job.retryCursor > #job.pending then
            job.pending, job.retryAt = job.nextPending, now + 1
            job.nextPending, job.retryCursor = nil, nil
            S.message = "Full AH received: " .. #job.pending .. " listings still need item data."
            if #job.pending == 0 then commitSnapshot(job) end
        end
    end
end

local function targetTick(job, now, api)
    if dealRecheck(job) and now - (job.lastProgress or now) > 90 then
        stopTargetRecheck(job, "Recheck stopped because the AH made no progress for 90 seconds. Previous prices kept; retry without a full scan.")
        return
    end
    if job.deadline and now > job.deadline then targetFailed(job, "The item response was incomplete or timed out."); return end
    if job.prepareDeadline and not job.sent and now > job.prepareDeadline then targetFailed(job, "The AH stayed busy before the request could be sent."); return end
    if job.targetStarted and now - job.targetStarted > 300 then advance(false, "The item did not finish within the scan limit."); return end
    if job.readRetry then
        if now >= job.readRetry then
            local key = job.current.key
            FP.SearchEvent(job.readCommodity and key.itemID or key, job.readCommodity)
        end
        return
    end
    if job.sent and not job.more and not job.refreshPending then return end
    if not job.current then
        -- Yield only between background recipe requests. The next coverage
        -- pass resumes with whatever still needs a quote after shopping.
        if job.automatic and job.scope == "recipes" and job.index < #job.targets
            and (FP.pendingPlanScan or FP.ShoppingScanPending()) then
            S.job = nil
            FP.QueueRecipeScan()
            return
        end
        job.index = job.index + 1
        if job.index > #job.targets then
            job.completed = true
            if job.scope == "shopping" and not job.shoppingChanged then FP.ClearShoppingScan() end
            if S.purchaseJob == job then S.purchaseJob = nil else S.job = job.resumeDisenchantBrowse end
            if job.resumeDisenchantBrowse then
                S.message = job.resumeDisenchantBrowse.phase == "more" and "Quick scan: checking the next equipment page." or
                    "Quick scan: ranking remaining equipment."
                FP.RefreshVendorDealsUI()
                return
            end
            if job.purpose == "listed" and FP.listed then FP.listed.nextCheck = clock() + 60 end
            if job.purpose == "gearRecovery" then
                job.message = string.format("Gear recovery: %d item types checked, %d gear variants priced, %d checks failed.",
                    job.done, job.recoveredVariants or 0, job.failures)
            else
                job.message = string.format("Scan complete: %d items updated, %d unavailable. Earlier prices for failures were kept.", job.done, job.failures)
            end
            if not S.job and not S.lateFull then notify(job.message)
            elseif job.wheelCheck then FP.RefreshVendorDealsUI() end
            return
        end
        job.current = job.targets[job.index]
        job.prepareDeadline = now + READY_TIMEOUT
        job.targetStarted = now
    end
    if not job.current.key then
        if job.keyRetry and now < job.keyRetry then return end
        job.current.key = FP.ItemKey(job.current.itemID, job.current.link)
        if not job.current.key then
            job.keyRetry = now + .5
            FP.Call(C_Item and C_Item.RequestLoadItemDataByID, job.current.itemID); return
        end
    end
    if now < S.nextRequest or FP.Call(api.IsThrottledMessageSystemReady) ~= true then return end
    job.current.key = FP.AuctionKey(job.current.key) or job.current.key
    if job.refreshPending then
        local kind = job.refreshPending
        if kind == "unknown" then
            local info = FP.Call(api.GetItemKeyInfo, job.current.key)
            kind = info and (info.isCommodity == true and "commodity" or info.isCommodity == false and "item")
            if not kind then return end
        end
        job.refreshPending, job.requestKind = nil, kind .. "Refresh"
        job.commodityResponse, job.coldCommodity = nil, nil
        job.deadline = now + SEARCH_TIMEOUT
        local ok = invoke(kind == "commodity" and api.RefreshCommoditySearchResults or api.RefreshItemSearchResults,
            kind == "commodity" and job.current.key.itemID or job.current.key)
        if not ok and FP.IsScanActive(job) and job.current then targetFailed(job, "The client could not refresh this item.") end
    elseif job.more then
        if job.waitingPage then return end
        job.waitingPage = true
        job.deadline = now + SEARCH_TIMEOUT
        local commodity = job.more == "commodity"
        local ok, complete = invoke(commodity and api.RequestMoreCommoditySearchResults or api.RequestMoreItemSearchResults,
            commodity and job.current.key.itemID or job.current.key)
        if not ok then targetFailed(job, "The next results page could not be requested.")
        elseif complete == true and FP.IsScanActive(job) and job.current then
            FP.SearchEvent(commodity and job.current.key.itemID or job.current.key, commodity)
        end
    else
        job.sent = true
        job.deadline, job.prepareDeadline = now + SEARCH_TIMEOUT, nil
        local cached = FP.Call(api.HasSearchResults, job.current.key)
        local info = FP.Call(api.GetItemKeyInfo, job.current.key)
        job.coldCommodity = cached == false and info and info.isCommodity == true or nil
        local variants = job.current.recovery or job.current.variants
        local kind = variants and "item" or info and (info.isCommodity == true and "commodity" or info.isCommodity == false and "item")
        local refresh = kind and (kind == "commodity" and api.RefreshCommoditySearchResults or api.RefreshItemSearchResults)
        job.refreshPending = cached == true and ((kind and type(refresh) == "function" and kind) or
            ((dealRecheck(job) or job.purpose == "dealBuy" or job.scope == "shopping") and (kind or "unknown"))) or nil
        -- Read every page and sort price bands locally; no client-specific sort mode needed.
        -- Like the native Auctions tab, undercut checks need each owned auction
        -- separated from combined price bands so its ID/unit price are reliable.
        if job.current.recovery then job.current.recovery.lastAttempt = time() end
        local query = api.SendSearchQuery
        if variants then query = api.SendSellSearchQuery end
        local separate = job.purpose == "listed" or dealRecheck(job) or job.purpose == "dealBuy" or variants ~= nil
        local ok = invoke(query, job.current.key, {}, separate)
        if not ok and FP.IsScanActive(job) and job.current then targetFailed(job, "The client could not send the item request.") end
    end
end

function FP.ScanTick()
    if not FP.ahOpen then
        if S.job or S.purchaseJob or S.lateFull then FP.CancelScan("Auction house closed. Scan stopped.") end
        return
    end
    local now, api = clock(), C_AuctionHouse
    if S.purchaseJob and resumeAfterSearch(S.purchaseJob, now, api) then targetTick(S.purchaseJob, now, api) end
    if S.lateFull then lateFullTick(S.lateFull, now, api or {}) end
    local job = S.job
    if job and job.autoGear and (job.market and job.market ~= FP.market or
        not FP.DealBuyBusy() and not S.purchaseJob and not FP.AutomaticDisenchantVisible()) then
        -- Dropping this job leaves completed deals and unchecked browse leads intact.
        S.job, job, S.singlePause = nil, nil, nil
    end
    -- A snapshot can keep reading its separate local buffer. Hold the next
    -- server search, including completion of the last target, until review ends.
    if S.singlePause and FP.CheckDisenchantPause(now) and (not job or job.kind ~= "full") then return end
    if not job then
        if S.recoverGear and S.recoverGear ~= FP.market.disenchantDeals then S.recoverGear = nil end
        FP.RunAutomaticDisenchantChecks()
        if not S.job and S.recoverGear and not S.purchaseJob and not S.lateFull and not FP.DealBuyBusy() and not FP.CancelBatchBusy() and
            FP.AutomaticDisenchantVisible() then
            S.recoverGear = nil
            FP.RecoverMissingDisenchantGear(true)
        end
        return
    end
    if job.purchaseHold then
        if FP.DealBuyBusy() then return end
        FP.ReleasePurchaseScanHold()
    end
    if FP.db.settings.disenchantWheelBuy and job.wheelPriorityUntil and now < job.wheelPriorityUntil then return end
    if job.kind == "full" then
        if job.phase == "request" then
            if not resumeAfterSearch(job, now, api) then return end
        elseif job.external and now >= (job.external.readyAt or job.external.expires) then job.external = nil end
        fullTick(job, now, api); return
    end
    if not resumeAfterSearch(job, now, api) then return end
    if job.kind == "disenchantBrowse" then
        if not S.purchaseJob then FP.DisenchantBrowseTick(job) end
        return
    end
    if job.kind == "recipeBrowse" then FP.RecipeBrowseTick(job); return end
    -- A secondary purchase search owns all result callbacks until it finishes.
    if not S.purchaseJob then targetTick(job, now, api) end
end

function FP.ScannerHooks()
    if S.hooked or not C_AuctionHouse or not hooksecurefunc then return end
    S.hooked = true
    for _, name in ipairs({ "SendSearchQuery", "SendSellSearchQuery", "SendBrowseQuery", "SearchForItemKeys", "SearchForFavorites", "ReplicateItems",
        "RequestMoreItemSearchResults", "RequestMoreCommoditySearchResults", "RequestMoreBrowseResults",
        "RefreshCommoditySearchResults", "RefreshItemSearchResults" }) do
        if type(C_AuctionHouse[name]) == "function" then
            local requestName = name
            local paging = requestName:find("^RequestMore") ~= nil
            hooksecurefunc(C_AuctionHouse, name, function(key)
                if requestName ~= "ReplicateItems" then FP.lastBuySearch = nil end
                if requestName == "SendBrowseQuery" or requestName == "SearchForItemKeys" or requestName == "SearchForFavorites" then
                    S.nativeBrowseOwner, S.addonBrowseRequest = nil, S.issuing
                    -- WoW can open a Favorites results page before the player searches.
                    if FP.ahOpen and not S.issuing and requestName ~= "SearchForFavorites" then S.nativeBrowseUsed = true end
                end
                if not S.issuing then
                    if not paging and FP.DealBuyBusy() and not FP.IsDealBuyRefresh(requestName, key) then
                        FP.StopDealBuy("Buying stopped because another auction search started.")
                    end
                    if requestName == "ReplicateItems" then
                        fullState().lastFullRequest, FP.market.lastFullRequest = time(), time()
                        if S.job or S.purchaseJob or S.lateFull then FP.CancelScan("Scan stopped because another full AH scan replaced its snapshot.") end
                        fullState().attempt = {status = "another auction addon requested a full scan", sent = time()}
                    end
                    if not paging and FP.listed then FP.listed.nextCheck = math.max(FP.listed.nextCheck, clock() + 30) end
                    if S.job or S.purchaseJob or S.lateFull then FP.YieldScanToSearch(requestName, key)
                    elseif not paging and FP.AutoPanelVisible() then FP.PauseRecipeScan() end
                end
            end)
        end
    end
end
