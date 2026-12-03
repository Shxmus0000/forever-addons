local _, FP = ...

local function nonnegative(n)
    return type(n) == "number" and n == n and n >= 0 and n < math.huge
end

local function now()
    return FP.Call(GetServerTime) or time()
end

local function nextEvidence()
    FP.market.payoutEvidence = (FP.market.payoutEvidence or 0) + 1
    return FP.market.payoutEvidence
end

local function payouts()
    -- FP.market is character-specific and already scoped to region/realm/faction.
    FP.market.payouts = FP.market.payouts or {}
    return FP.market.payouts
end

local function key(auction)
    -- A partial commodity sale and the unsold remainder must not share a timer.
    return table.concat({auction.auctionID, FP.KeyString(auction.itemKey) or "", auction.quantity or 0,
        auction.bidAmount or "", auction.buyoutAmount or ""}, ":")
end

function FP.PayoutIdentity(auction) return "payout:" .. key(auction) end

local function timing(auction)
    if nonnegative(auction.timeLeftSeconds) then return auction.timeLeftSeconds, auction.timeLeftSeconds, "client" end
    if auction.timeLeft ~= nil then
        local low, high = FP.Call(C_AuctionHouse and C_AuctionHouse.GetTimeLeftBandInfo, auction.timeLeft)
        if nonnegative(low) and nonnegative(high) and high >= low then return low, high, "band" end
    end
end

local function observe(auction, refresh)
    if not FP.IsSoldAuction(auction) then return end
    local db, id, at = payouts(), key(auction), now()
    local record = db[id]
    local low, high, source = timing(auction)
    if high and (not record or refresh) then
        -- Duplicate events with the same duration must not keep restarting a
        -- countdown. Only a changed client duration replaces its anchor.
        if not record or record.low ~= low or record.high ~= high or record.source ~= source then
            record = {at = at, earliest = at + low, due = at + high, low = low, high = high, source = source}
            db[id] = record
        end
    end
    return record, source
end

function FP.ObserveAuctionPayouts()
    local present, db, at = {}, payouts(), now()
    FP.market.soldPayments = FP.market.soldPayments or {}
    for _, auction in ipairs(FP.OwnedAuctions()) do
        if FP.IsSoldAuction(auction) then
            local id = key(auction); present[id] = true
            local payment = FP.market.soldPayments[id] or {firstAt = time(), order = nextEvidence(), delivered = 0}
            payment.auction, payment.at = FP.Copy(auction), time(); FP.market.soldPayments[id] = payment
            observe(auction, true)
        end
    end
    local complete = FP.Call(C_AuctionHouse and C_AuctionHouse.HasFullOwnedAuctionResults) == true
    for id, record in pairs(db) do
        if (complete and not present[id]) or at - record.at > 7 * 86400 then db[id] = nil end
    end
    for id, record in pairs(FP.market.soldPayments) do
        if (complete and not present[id]) or time() - record.at > 30 * 86400 then FP.market.soldPayments[id] = nil end
    end
    FP.MatchDeliveredPayouts()
end

function FP.PayoutDuration(seconds)
    local n = math.max(0, math.ceil(seconds))
    if n >= 86400 then return string.format("%dd %dh", math.floor(n/86400), math.floor(n/3600)%24) end
    if n >= 3600 then return string.format("%dh %02dm", math.floor(n/3600), math.floor(n/60)%60) end
    return string.format("%dm %02ds", math.floor(n/60), n%60)
end

function FP.AuctionPayout(auction)
    if not FP.IsSoldAuction(auction) then return end
    local payment = FP.market.soldPayments and FP.market.soldPayments[key(auction)]
    if payment and payment.delivered >= auction.quantity then
        return {state = "delivered", short = "Delivered to mail", status = "Sold / delivered to mailbox"}
    end
    local record, source
    if FP.listed.ownedReady ~= false then record, source = observe(auction, false)
    else record = payouts()[key(auction)] end
    local result = {state = "unknown", short = "Time unavailable", status = "Sold / time unavailable"}
    if not record or now() < record.at then return result end
    result.due, result.at, result.source = record.due, record.at, record.source
    result.remaining = math.max(0, record.due-now())
    result.minimum = math.max(0, record.earliest-now())
    result.cached = FP.listed.ownedReady == false or source == nil
    if result.remaining == 0 then
        result.state, result.short, result.status = "due", "Check mailbox", "Sold / check mailbox"
    else
        result.state = "waiting"
        result.short = (record.source == "band" and "Within ~" or (result.cached and "~" or "")) .. FP.PayoutDuration(result.remaining)
        result.status = "Sold / money in " .. result.short
    end
    return result
end

local function proceeds(auction, potential)
    local result = {estimated = true}
    local quantity = auction.quantity
    if not FP.Positive(quantity) or not FP.KeyString(auction.itemKey) then
        result.reason = "Auction item or quantity unavailable."; return result
    end
    local info = FP.Call(C_AuctionHouse and C_AuctionHouse.GetItemKeyInfo, auction.itemKey)
    local commodity = info and info.isCommodity
    local snapshot = commodity ~= false and FP.CompetitionSnapshot(auction.itemKey) or nil
    if commodity == nil and snapshot and snapshot.context == FP.DepositScope() then commodity = snapshot.commodity end
    local recorded = FP.LedgerDB().auctions[auction.auctionID]
    local recordedCommodity = commodity
    if recorded and not recorded.observed and recorded.commodity ~= nil then recordedCommodity = recorded.commodity end
    if recorded and (recorded.itemID ~= auction.itemKey.itemID or (recorded.itemKey and
        FP.KeyString(FP.AuctionKey(recorded.itemKey, recordedCommodity)) ~=
        FP.KeyString(FP.AuctionKey(auction.itemKey, recordedCommodity)))) then recorded = nil end
    if recorded and not recorded.observed and recorded.commodity ~= nil then commodity = recorded.commodity end
    local buyout = FP.Positive(auction.buyoutAmount) and auction.buyoutAmount or nil
    local bid = FP.Positive(auction.bidAmount) and auction.bidAmount or nil
    -- Unsold listings project a sale at the buyout; sold listings use the
    -- winning bid first. Bid-only projections use the currently displayed bid.
    local price = potential and (buyout or bid) or (bid or buyout)
    result.bidOnly = potential and not buyout and bid ~= nil or nil
    local gross
    if commodity == false or (commodity == nil and quantity == 1) then
        gross = price -- An item auction's winning bid/buyout is for the whole stack.
    elseif commodity == true then
        -- Commodity price units differ between clients. A recorded post or
        -- matching owned search result supplies the actual unit price.
        local unit
        if recorded and not recorded.observed and recorded.commodity and FP.Positive(recorded.buyout) and
            FP.Positive(recorded.quantity) and quantity <= recorded.quantity then
            local postedUnit = recorded.buyout / recorded.quantity
            if not price or price == postedUnit or price == postedUnit * quantity or price == recorded.buyout then unit = postedUnit end
        end
        if not unit and snapshot and snapshot.commodity and snapshot.context == FP.DepositScope() then
            unit = FP.OwnAuctionUnitPrice(auction, snapshot)
        end
        gross = unit and unit * quantity
    end
    if not FP.Positive(gross) then result.reason = "Sale price or commodity price units unavailable."; return result end
    result.gross = math.floor(gross + 0.5)
    result.cutRate = FP.db.settings.cut
    result.cut = math.floor(result.gross * result.cutRate)
    if recorded and not recorded.observed and nonnegative(recorded.deposit) and FP.Positive(recorded.quantity) and
        quantity <= recorded.quantity then
        result.refund = math.floor(recorded.deposit * quantity / recorded.quantity + 0.5)
    end
    result.total = result.gross - result.cut + (result.refund or 0)
    return result
end

function FP.AuctionPayoutAmount(auction)
    if not FP.IsSoldAuction(auction) then return end
    return proceeds(auction, false)
end

function FP.PotentialPayoutTotal()
    local result = {total = 0, count = 0, unknown = 0, missingRefunds = 0, bidOnly = 0}
    -- Read the complete owned list, independent of page, filter or selection.
    -- A commodity's active and sold portions may share an auction ID.
    for _, auction in ipairs(FP.OwnedAuctions()) do
        if Enum and Enum.AuctionStatus and auction.status == Enum.AuctionStatus.Active then
            local amount = proceeds(auction, true)
            result.count = result.count + 1
            if amount.total then
                result.total = result.total + amount.total
                if amount.refund == nil then result.missingRefunds = result.missingRefunds + 1 end
                if amount.bidOnly then result.bidOnly = result.bidOnly + 1 end
            else result.unknown = result.unknown + 1 end
        end
    end
    result.cached = FP.listed.ownedReady ~= true
    result.partial = not result.cached and FP.Call(C_AuctionHouse and C_AuctionHouse.HasFullOwnedAuctionResults) ~= true
    return result
end

function FP.SoldPayoutTotal(onlyOnWay)
    local result = {total = 0, count = 0, unknown = 0, missingRefunds = 0, needCheck = 0}
    for _, auction in ipairs(FP.OwnedAuctions()) do
        local amount = FP.AuctionPayoutAmount(auction)
        local fraction = 1
        if amount and onlyOnWay then
            local payout = FP.AuctionPayout(auction)
            local payment = FP.market.soldPayments and FP.market.soldPayments[key(auction)]
            fraction = math.max(0, auction.quantity - (payment and payment.delivered or 0)) / auction.quantity
            if payout.state ~= "waiting" then
                if payout.state ~= "delivered" then result.needCheck = result.needCheck + 1 end
                amount = nil
            end
        end
        if amount then
            result.count = result.count + 1
            if amount.total then
                result.total = result.total + math.floor(amount.total * fraction + 0.5)
                if amount.refund == nil then result.missingRefunds = result.missingRefunds + 1 end
            else result.unknown = result.unknown + 1 end
        end
    end
    result.cached = FP.listed.ownedReady ~= true
    result.partial = not result.cached and FP.Call(C_AuctionHouse and C_AuctionHouse.HasFullOwnedAuctionResults) ~= true
    return result
end

local function totalText(total, prefix, role)
    if total.cached and total.count == 0 then return prefix .. "refresh needed" end
    if total.partial and total.count == 0 then return prefix .. "loading listings" end
    local value = total.count > 0 and total.count == total.unknown and "amount unavailable" or
        ((total.count > total.unknown and "~" or "") .. FP.MoneyText(total.total, role))
    if total.missingRefunds > 0 then value = value .. " + refunds" end
    if total.unknown > 0 then value = value .. " / " .. total.unknown .. " unpriced" end
    if (total.needCheck or 0) > 0 then value = value .. " / " .. total.needCheck .. " check mail" end
    if (total.bidOnly or 0) > 0 then value = value .. " / " .. total.bidOnly .. " bid-only" end
    return prefix .. value .. (total.cached and " (cached)" or (total.partial and " (partial)" or ""))
end

function FP.PayoutTotalText(total, compact)
    return totalText(total, compact and "On way: " or "On its way: ")
end

function FP.PotentialPayoutText(total, compact)
    return totalText(total, compact and "Potential: " or "Potential on way: ", "estimate")
end

function FP.MatchDeliveredPayouts()
    local receipts = FP.market.payoutMailReceipts or {}
    local needed = {}
    for _, receipt in ipairs(receipts) do
        if FP.Positive(receipt.remaining) and FP.Positive(receipt.quantity) and FP.Positive(receipt.gross) and receipt.name then
            needed[receipt.name] = true
        end
    end
    if not next(needed) then return end
    local candidates, names = {}, {}
    for id, payment in pairs(FP.market.soldPayments or {}) do
        local auction = payment.auction
        if auction and FP.Positive(auction.quantity) and FP.KeyString(auction.itemKey) and
            nonnegative(payment.delivered) and auction.quantity > payment.delivered then
            local itemID = auction.itemKey.itemID
            if names[itemID] == nil then names[itemID] = FP.ItemFacts(itemID).name or false end
            local name = names[itemID]
            if needed[name] then
                local amount = FP.AuctionPayoutAmount(auction)
                if amount and amount.gross then candidates[#candidates+1] = {id = id, name = name, payment = payment, gross = amount.gross} end
            end
        end
    end
    local times = payouts()
    table.sort(candidates, function(a, b)
        local aTime, bTime = times[a.id], times[b.id]
        aTime, bTime = aTime and aTime.due or math.huge, bTime and bTime.due or math.huge
        if aTime ~= bTime then return aTime < bTime end
        return a.id < b.id
    end)
    local byName = {}
    for _, candidate in ipairs(candidates) do
        local group = byName[candidate.name] or {}; byName[candidate.name] = group
        group[#group+1] = candidate
    end
    for _, receipt in ipairs(receipts) do
        for _, candidate in ipairs(FP.Positive(receipt.remaining) and FP.Positive(receipt.quantity) and
            FP.Positive(receipt.gross) and byName[receipt.name] or {}) do
            if receipt.remaining <= 0 then break end
            local payment, auction = candidate.payment, candidate.payment.auction
            local available = math.max(0, auction.quantity - payment.delivered)
            -- Older receipts cannot pay for a newly observed, unrelated sale.
            local observedBefore = payment.order and receipt.order and payment.order < receipt.order
            if available > 0 and observedBefore and
                math.abs(candidate.gross / auction.quantity - receipt.gross / receipt.quantity) < 0.0001 then
                local take = math.min(available, receipt.remaining)
                payment.delivered, receipt.remaining = payment.delivered + take, receipt.remaining - take
            end
        end
    end
end

function FP.ObserveMailboxGold(snapshot, reconcileMissing)
    local _, character = FP.InventoryDB()
    local gold = {at = snapshot.at, complete = snapshot.complete and snapshot.totalKnown and snapshot.invoicesReady,
        amounts = {}}
    FP.market.payoutMailReceipts = FP.market.payoutMailReceipts or {}
    local receipts = FP.market.payoutMailReceipts
    local match, used = FP.MailReceiptMatcher(receipts)
    for _, mail in ipairs(snapshot.mails) do
        if not nonnegative(mail.money) then gold.complete = false end
        if mail.cod == 0 and mail.kind ~= "seller_temp_invoice" and FP.Positive(mail.money) and
            mail.expires and mail.expires > time() then
            gold.amounts[#gold.amounts+1] = {money = mail.money, expires = mail.expires}
        end
        if mail.cod == 0 and mail.subject and mail.expires then
            -- The cash attachment is evidence before invoice metadata loads.
            -- Keep its identity/order stable when prices or counts arrive later.
            local signature = table.concat({mail.sender or "", mail.subject}, "\031")
            local matched = match(signature, mail.expires)
            if not matched and FP.Positive(mail.money) and mail.kind ~= "seller_temp_invoice" then
                matched = {signature = signature, expires = mail.expires, at = time(), order = nextEvidence()}
                receipts[#receipts+1] = matched
                used[#receipts] = true
            end
            if matched and not matched.quantity and mail.kind == "seller" and mail.name and
                FP.Positive(mail.bid) and FP.Positive(mail.count) then
                matched.name, matched.gross, matched.quantity, matched.remaining = mail.name, mail.bid, mail.count, mail.count
            end
        end
    end
    if reconcileMissing and gold.complete then
        for i, receipt in ipairs(receipts) do if not used[i] then receipt.removed = true end end
    end
    FP.PruneMailReceipts(receipts)
    character.mailGold = gold
    FP.MatchDeliveredPayouts()
end

function FP.MailboxGold()
    local _, character = FP.InventoryDB()
    local source = character.mailGold
    if not source then return {known = false} end
    local updating = FP.MailboxPending()
    local result = {known = true, total = 0, at = source.at, partial = not source.complete,
        cached = not FP.mailOpen or updating or source.stale == true, updating = updating, stale = source.stale}
    for _, amount in ipairs(source.amounts) do
        if amount.expires > time() then result.total = result.total + amount.money end
    end
    return result
end

function FP.MailboxGoldText(compact, gold)
    gold = gold or FP.MailboxGold()
    local prefix = compact and "Mailbox: " or "Ready in mailbox: "
    if not gold.known then return prefix .. (FP.MailboxPending() and "checking mail..." or "visit mailbox to check") end
    local age = math.max(0, time() - gold.at)
    local stamp = age < 60 and "just checked" or (FP.PayoutDuration(age) .. " ago")
    return prefix .. (gold.partial and not gold.stale and not gold.updating and "at least " or "") .. FP.MoneyText(gold.total) ..
        " (" .. (gold.updating and "updating; " or gold.stale and "last seen; " or gold.partial and "partial; " or "") .. stamp .. ")"
end

function FP.CombinedPayoutTotal(potential, incoming, mailbox)
    potential = potential or FP.PotentialPayoutTotal()
    incoming = incoming or FP.SoldPayoutTotal(true)
    mailbox = mailbox or FP.MailboxGold()
    local bags = FP.Call(GetMoney)
    if not nonnegative(bags) then bags = nil end
    local result = {potential = potential, incoming = incoming, mailbox = mailbox, bags = bags,
        total = potential.total + incoming.total + (mailbox.known and mailbox.total or 0),
        missingRefunds = potential.missingRefunds + incoming.missingRefunds,
        cached = potential.cached or incoming.cached or (mailbox.known and mailbox.cached),
        partial = potential.partial or incoming.partial or potential.unknown > 0 or incoming.unknown > 0 or
            (incoming.needCheck or 0) > 0 or not mailbox.known or mailbox.partial or
            (potential.cached and potential.count == 0) or (incoming.cached and incoming.count == 0)}
    result.withBags = result.total + (bags or 0)
    return result
end

function FP.BagGoldText(total)
    return "Gold in bags: " .. (total.bags ~= nil and FP.MoneyText(total.bags) or "unavailable")
end

function FP.CombinedPayoutText(total, withBags)
    local prefix = withBags and "Total incl. bags: " or "Combined: "
    local partial = total.partial or (withBags and total.bags == nil)
    return prefix .. "~" .. FP.MoneyText(withBags and total.withBags or total.total, "estimate") ..
        (total.missingRefunds > 0 and " + refunds" or "") ..
        (partial and " (partial)" or (total.cached and " (cached)" or ""))
end

function FP.PayoutDetails(auction, payout)
    payout = payout or FP.AuctionPayout(auction)
    local lines = {"|cffdfb66b" .. FP.ItemName(auction.itemKey.itemID) .. "|r",
        "Auction " .. auction.auctionID .. " / sold quantity " .. auction.quantity, "Sold - payment by mail", ""}
    local amount = FP.AuctionPayoutAmount(auction)
    if amount.total then
        lines[#lines+1] = "Sale amount: " .. FP.MoneyText(amount.gross)
        lines[#lines+1] = "AH cut (estimate): " .. FP.CostText(amount.cut)
        lines[#lines+1] = "Deposit refund: " .. (amount.refund and FP.MoneyText(amount.refund) or "not recorded / extra")
        lines[#lines+1] = "Expected payout: ~" .. FP.MoneyText(amount.total) .. (amount.refund == nil and " + deposit refund" or "")
        lines[#lines+1] = "Estimate uses your AH cut setting and any recorded deposit, shared by sold quantity."
    else lines[#lines+1] = amount.reason .. " Not included in the known incoming total." end
    lines[#lines+1] = ""
    if payout.state == "waiting" then
        if payout.source == "band" then
            lines[#lines+1] = "Delivery window: " .. FP.PayoutDuration(payout.minimum) .. " to " .. FP.PayoutDuration(payout.remaining)
            lines[#lines+1] = "Approximate window from the client's time band."
        else
            lines[#lines+1] = "Money arrives in: " .. FP.PayoutDuration(payout.remaining)
            lines[#lines+1] = "Countdown from the client's sold-auction timer."
        end
        local expected = FP.Call(date or os.date, "%H:%M:%S", payout.due)
        if expected then lines[#lines+1] = "Expected " .. (payout.source == "band" and "by about: " or "around: ") .. expected .. " (local time)" end
    elseif payout.state == "delivered" then
        lines[#lines+1] = "Payment was observed in your mailbox. It is excluded from On its way."
        lines[#lines+1] = "Ready in mailbox shows the gold still present at your last mailbox check."
    elseif payout.state == "due" then
        lines[#lines+1] = "Delivery timer elapsed - check your mailbox."
        lines[#lines+1] = "Mail arrival and gold collection are not confirmed by this timer."
    else
        lines[#lines+1] = "The client has not supplied a usable delivery time. Refresh the list to check again."
    end
    if payout.at then lines[#lines+1] = "Timer captured " .. FP.PayoutDuration(math.max(0, now()-payout.at)) .. " ago." end
    if payout.cached then lines[#lines+1] = "Cached timing; refresh your listed auctions to verify." end
    lines[#lines+1] = ""
    lines[#lines+1] = "Collect the money using the normal mailbox controls. This countdown does not record income or collect gold."
    return table.concat(lines, "\n")
end

function FP.PayoutTick()
    local main = FP.frame and FP.frame.selling
    if ((not FP.ahOpen or not FP.SellingViewVisible()) and not (main and main:IsVisible())) or GetTime() < (FP.nextPayoutDraw or 0) then return end
    FP.nextPayoutDraw = GetTime() + 1
    -- A local redraw only: do not spend AH queries on one-second timer updates.
    FP.RefreshPayoutClocks()
end
