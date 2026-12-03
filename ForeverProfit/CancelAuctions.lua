local _, FP = ...
local REQUEST_GAP, ACK_TIMEOUT = 0.8, 12

local function money(n) return type(n) == "number" and n == n and n >= 0 and n < math.huge end
local function active(row) return Enum and Enum.AuctionStatus and row.status == Enum.AuctionStatus.Active end
local function name(row) return row.itemKey and FP.ItemFacts(row.itemKey.itemID).name end
local function fullList()
    return FP.listed.ownedReady == true and FP.Call(C_AuctionHouse and C_AuctionHouse.HasFullOwnedAuctionResults) == true
end
local function owned(id)
    for _, row in ipairs(FP.OwnedAuctions()) do if row.auctionID == id and active(row) then return row end end
end

function FP.CancelBatchBusy() return FP.cancelBatch ~= nil end

local function cancelPlan(selected, allActive)
    if not FP.ahOpen then return nil, "Visit the auction house first." end
    if not allActive and (not selected or not active(selected)) then return nil, "Select an active auction." end
    if not fullList() then return nil, "Refresh the full auction list first." end
    local itemName = allActive and "All active auctions" or name(selected)
    if not itemName then return nil, "Item names are still loading." end
    local plan = {name = itemName, items = {}, units = 0, fees = 0, deposits = 0, unknownDeposits = 0, unavailable = 0,
        character = FP.CharacterKey(), market = FP.marketKey, visit = FP.cancelVisit, scope = allActive and "all" or "item"}
    local seen = {}
    for _, row in ipairs(FP.OwnedAuctions()) do
        if active(row) and FP.Positive(row.auctionID) and (allActive or name(row) == itemName) and not seen[row.auctionID] then
            seen[row.auctionID] = true
            local fee = FP.Call(C_AuctionHouse.GetCancelCost, row.auctionID)
            if FP.KeyString(row.itemKey) and FP.Positive(row.quantity) and money(fee) and FP.Call(C_AuctionHouse.CanCancelAuction, row.auctionID) == true then
                plan.items[#plan.items+1] = {id = row.auctionID, key = FP.KeyString(row.itemKey), quantity = row.quantity, fee = fee}
                plan.units, plan.fees = plan.units + row.quantity, plan.fees + fee
                local record = FP.LedgerDB().auctions[row.auctionID]
                if record and money(record.depositRemaining) and record.remaining == row.quantity then
                    plan.deposits = plan.deposits + record.depositRemaining
                else plan.unknownDeposits = plan.unknownDeposits + 1 end
            else plan.unavailable = plan.unavailable + 1 end
        end
    end
    table.sort(plan.items, function(a, b) return a.id < b.id end)
    if #plan.items == 0 then return nil, "No eligible active auctions currently have permission and a cancellation fee quote." end
    return plan
end

function FP.CancelAllPlan(selected) return cancelPlan(selected, false) end
function FP.CancelAllActivePlan() return cancelPlan(nil, true) end

function FP.CanReviewCancelAllActive()
    if not FP.ahOpen or FP.CancelBatchBusy() or FP.DealBuyBusy() or FP.Call(InCombatLockdown) or not fullList() then return false end
    for _, row in ipairs(FP.OwnedAuctions()) do if active(row) then return true end end
    return false
end

local function describe(job)
    return job.done .. " cancelled / " .. #job.plan.items .. " selected / " .. job.skipped .. " skipped" ..
        ((job.plan.unavailable or 0) > 0 and (" / " .. job.plan.unavailable .. " unavailable") or "") .. ": " .. job.plan.name
end

function FP.StopCancelBatch(reason)
    local job = FP.cancelBatch
    if not job then return end
    FP.cancelNotice = describe(job) .. ". " .. (reason or "Batch stopped; no more cancellations will be sent.")
    FP.cancelBatch = nil
    FP.listed.needOwned = true
    FP.Refresh()
end

local function pause(job, message)
    job.paused = true
    FP.cancelNotice = message .. " " .. describe(job)
    FP.Refresh()
end

function FP.StartCancelBatch(plan)
    if FP.DealBuyBusy() then return false end
    if FP.CancelBatchBusy() or not plan or #plan.items == 0 or not FP.ahOpen or FP.Call(InCombatLockdown) or
        plan.character ~= FP.CharacterKey() or plan.market ~= FP.marketKey or plan.visit ~= FP.cancelVisit then return false end
    if not fullList() then FP.cancelNotice = "Refresh the auction list, then review Cancel all again."; FP.Refresh(); return false end
    if FP.scanner.job then FP.CancelScan("Preparing auction cancellations.", false) end
    FP.cancelBatch = {plan = FP.Copy(plan), index = 1, done = 0, skipped = 0, nextAt = GetTime()}
    FP.cancelNotice = "Waiting for the server. " .. describe(FP.cancelBatch)
    FP.CancelBatchTick() -- The first request also runs directly from the review button's click.
    FP.Refresh()
    return true
end

function FP.ContinueCancelBatch()
    local job = FP.cancelBatch
    if not job or not job.paused or not fullList() or not FP.ahOpen or FP.Call(InCombatLockdown) then return false end
    if job.waiting then
        -- Recheck the exact auction after an uncertain request. No timer retries it.
        if not owned(job.waiting.id) then job.index, job.skipped = job.index + 1, job.skipped + 1 end
        job.waiting = nil
    end
    job.paused, job.ownedWait, job.refreshAsked, job.nextAt = nil, nil, nil, GetTime()
    FP.CancelBatchTick(); FP.Refresh(); return true
end

function FP.CancelBatchTick()
    local job = FP.cancelBatch
    if not job then return end
    if not FP.ahOpen or job.plan.character ~= FP.CharacterKey() or job.plan.market ~= FP.marketKey or
        job.plan.visit ~= FP.cancelVisit then FP.StopCancelBatch("Auction house closed or character changed."); return end
    if job.paused then return end
    if FP.Call(InCombatLockdown) then pause(job, "Paused in combat. Continue when ready."); return end
    if job.waiting then
        if GetTime() - job.waiting.at >= ACK_TIMEOUT then pause(job, "No server confirmation. Refresh list before continuing.") end
        return
    end
    if job.index > #job.plan.items then FP.StopCancelBatch("Batch finished. Cancelled items return by mail."); return end
    if GetTime() < job.nextAt then return end
    if not fullList() then
        job.ownedWait = job.ownedWait or GetTime()
        if GetTime() - job.ownedWait >= ACK_TIMEOUT then pause(job, "Auction list incomplete. Refresh list before continuing.")
        elseif not job.refreshAsked then job.refreshAsked = FP.RefreshOwnedAuctions() end
        return
    end
    job.ownedWait, job.refreshAsked = nil, nil
    if FP.Call(C_AuctionHouse and C_AuctionHouse.IsThrottledMessageSystemReady) ~= true then return end
    local expected = job.plan.items[job.index]
    local row = owned(expected.id)
    local fee = row and FP.Call(C_AuctionHouse.GetCancelCost, expected.id)
    if not row or (job.plan.scope ~= "all" and name(row) ~= job.plan.name) or FP.KeyString(row.itemKey) ~= expected.key or
        not FP.Positive(row.quantity) or row.quantity > expected.quantity or
        FP.Call(C_AuctionHouse.CanCancelAuction, expected.id) ~= true or not money(fee) or fee > expected.fee then
        job.index, job.skipped = job.index + 1, job.skipped + 1
        FP.cancelNotice = describe(job) .. ". Skipped a sold, changed or unavailable listing."
        return
    end
    if fee > 0 then
        local balance = FP.Call(GetMoney)
        if not money(balance) or balance < fee then pause(job, "Not enough available gold for the cancellation fee."); return end
    end
    -- Capture the quote before a synchronous acknowledgement removes the auction.
    FP.cancelFeeQuotes = FP.cancelFeeQuotes or {}
    FP.cancelFeeQuotes[expected.id] = {cost = fee, at = GetTime(), character = FP.CharacterKey(), market = FP.marketKey}
    job.waiting = {id = expected.id, at = GetTime()}
    FP.cancelNotice = describe(job) .. ". Waiting for cancellation confirmation."
    local ok, err = pcall(C_AuctionHouse.CancelAuction, expected.id)
    job.nextAt = GetTime() + REQUEST_GAP
    if not ok and FP.cancelBatch == job then
        FP.lastError = tostring(err)
        pause(job, "The client rejected automatic cancellation. Click Continue to retry the next auction.")
    end
end

function FP.CancelBatchEvent(event, a)
    if event == "AUCTION_HOUSE_SHOW" then
        if FP.cancelBatch then FP.StopCancelBatch("A new auction-house visit started.") end
        FP.cancelVisit = (FP.cancelVisit or 0) + 1
    elseif event == "AUCTION_HOUSE_CLOSED" or event == "PLAYER_LOGOUT" then
        FP.StopCancelBatch("Auction house closed. No more cancellation requests will be sent.")
        if FP.cancelReview then FP.cancelReview:Hide() end
    end
    local job = FP.cancelBatch
    if not job then return end
    if event == "AUCTION_CANCELED" and job.waiting and job.waiting.id == a then
        job.waiting = nil; job.done, job.index = job.done + 1, job.index + 1
        job.nextAt = GetTime() + REQUEST_GAP
        FP.cancelNotice = describe(job) .. ". Cancelling the next listing when the server is ready."
        FP.Refresh()
    elseif event == "AUCTION_HOUSE_SHOW_ERROR" or event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then
        if job.waiting then pause(job, "Server rejected the request. Refresh list before continuing.") end
    elseif event == "PLAYER_REGEN_DISABLED" then pause(job, "Paused in combat. Continue when ready.")
    elseif (event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN") and a == "ForeverProfit" then
        pause(job, "This client requires another click. Use Continue for the next auction.")
    end
end

function FP.ShowCancelAll(selected, allActive)
    if FP.CancelBatchBusy() then return end
    local plan, reason = cancelPlan(selected, allActive == true)
    if not plan then FP.cancelNotice = reason; FP.Refresh(); return false end
    local f = FP.cancelReview
    if not f then
        f = FP.Dialog("Cancel all matching auctions", 570, 310); FP.cancelReview = f
        f.details = FP.Label(f, "", 20, -55, 525); f.details:SetSpacing(3)
        f.start = FP.Button(f, "Cancel all", 20, -260, 250, function()
            if FP.StartCancelBatch(f.plan) then f:Hide() end
        end)
        FP.Button(f, "Keep auctions", 290, -260, 250, function() f:Hide() end)
    end
    f.plan = plan
    f.title:SetText(plan.scope == "all" and "Cancel all active auctions" or "Cancel all matching auctions")
    f.details:SetText(plan.name .. "\n" .. #plan.items .. " auctions / " .. plan.units .. " items, across all pages.\n" ..
        (plan.scope == "all" and "Every item type on this character. Sold listings are excluded.\n\n" or
            "All active listings with this displayed item name, including variants.\n\n") ..
        "Cancellation fees: " .. FP.CostText(plan.fees) .. "\nRecorded deposits lost: " .. FP.CostText(plan.deposits) ..
        (plan.unknownDeposits > 0 and (" / " .. plan.unknownDeposits .. " deposits unrecorded") or "") ..
        (plan.unavailable > 0 and ("\n" .. plan.unavailable .. " listings cannot currently be included.") or "") ..
        "\n\nThe queue cancels each selected auction automatically. Stop is available; closing the AH stops the batch.")
    f.start:SetText("Cancel all " .. #plan.items .. " auctions"); f:Show()
    return true
end
