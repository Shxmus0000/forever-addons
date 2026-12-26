local _, FP = ...
local MAX_RECEIPT_AGE = 30 * 86400
local DELIVERY_GRACE = 5 * 60
local completeIntent
local deliveryCharacter, recentDeliveries
local evidenceOrder = 0
local function nextEvidence() evidenceOrder = evidenceOrder + 1; return evidenceOrder end

local function deliveries(character)
    if deliveryCharacter ~= character then deliveryCharacter, recentDeliveries = character, {} end
    return recentDeliveries
end

-- Delivery reservations are separate from inventory lots and actual-cost accounting.
function FP.IncomingPurchase(id, character)
    if not character then local _, own = FP.InventoryDB(); character = own end
    local receipt = character.purchases and character.purchases[id]
    if receipt and time() >= receipt.at and time() - receipt.at < MAX_RECEIPT_AGE then return receipt.quantity, receipt.at end
    return 0
end

function FP.ConfirmShoppingPurchase(id, quantity, intent)
    if not FP.Positive(id) or not FP.Positive(quantity) then return false end
    local _, character = FP.InventoryDB()
    local remaining = math.floor(quantity)
    -- A mail update can precede the purchase event. Match only deliveries seen
    -- during this intent, so an older invoice cannot swallow a new purchase.
    if intent and intent.order then
        for _, delivery in ipairs(deliveries(character)) do
            local receipt = delivery.receipt
            if receipt.itemID == id and delivery.order > intent.order then
                local take = math.min(remaining, receipt.quantity - receipt.matched)
                receipt.matched, remaining = receipt.matched + take, remaining - take
                if remaining == 0 then break end
            end
        end
    end
    character.purchases = character.purchases or {}
    if remaining > 0 then character.purchases[id] = {quantity = FP.IncomingPurchase(id, character) + remaining, at = time()} end
    FP.shoppingMessage = "Purchase confirmed: " .. quantity .. "x " .. FP.ItemName(id) .. "."
    FP.NoteEssencePurchase(id, quantity)
    FP.NoteScanPurchase(id, intent)
    FP.InvalidateVendorDeals(id)
    FP.InvalidateDisenchantDeals(id)
    return true
end

-- Delivery evidence does not depend on auction cost/invoice data being loaded.
-- Keep its identities separate from the accounting ledger, which still needs
-- the actual price. Re-reading an attachment must not match another purchase.
function FP.ObservePurchaseMail(mails, complete)
    local _, character = FP.InventoryDB()
    character.purchaseMailSeen = character.purchaseMailSeen or {}
    local seen, recent = character.purchaseMailSeen, deliveries(character)
    local match, used = FP.MailReceiptMatcher(seen)
    for _, mail in ipairs(mails) do
        if mail.expires and mail.subject and mail.cod == 0 then
            for _, item in ipairs(mail.items or {}) do
                if FP.Positive(item.itemID) and FP.Positive(item.quantity) then
                    local signature = table.concat({mail.sender or "", mail.subject, item.itemID, item.quantity}, "\031")
                    local receipt = match(signature, mail.expires)
                    if not receipt and mail.kind == "buyer" then
                        local matched = math.min(item.quantity, FP.IncomingPurchase(item.itemID, character))
                        FP.MatchShoppingPurchase(item.itemID, matched)
                        receipt = {signature = signature, expires = mail.expires, itemID = item.itemID,
                            quantity = item.quantity, matched = matched, at = time()}
                        seen[#seen + 1] = receipt; used[#seen] = true
                        recent[#recent + 1] = {receipt = receipt, at = GetTime(), order = nextEvidence()}
                    end
                    -- An attachment whose invoice kind is still loading retains
                    -- a prior identity, but is not newly classified as a purchase.
                end
            end
        end
    end
    if complete then
        for i, receipt in ipairs(seen) do if not used[i] then receipt.removed = true end end
    end
end

function FP.ClearIncomingPurchase(id, expectedQuantity, expectedAt)
    local quantity, at = FP.IncomingPurchase(id)
    if quantity <= 0 or quantity ~= expectedQuantity or at ~= expectedAt then return false end
    local _, character = FP.InventoryDB()
    character.purchases[id] = nil
    local intent = FP.commodityPurchaseIntent
    if intent and intent.itemID == id then intent.dismissed = true end
    for _, item in pairs(FP.itemPurchaseIntents or {}) do if item.itemID == id then item.dismissed = true end end
    FP.shoppingMessage = "Cleared the mail reminder for " .. FP.ItemName(id) .. ". Shopping has been recalculated."
    return true
end

-- A refreshed, fully loaded mailbox replaces old delivery reservations. Never
-- infer delivery from an unrelated bag gain, a cached inbox or an alt's stock.
function FP.ReconcileIncomingMail(snapshot)
    local audit = FP.purchaseMailAudit
    local _, character = FP.InventoryDB()
    if not FP.mailOpen or not audit or audit.character ~= character or not audit.responded or
        not snapshot.complete or not snapshot.totalKnown or snapshot.invoicesReady == false then return false end
    local changed = false
    for id, expected in pairs(audit.candidates or {}) do
        local current = character.purchases and character.purchases[id]
        -- A new purchase replaces the record, even within the same second.
        if current == expected and time() - current.at >= DELIVERY_GRACE then
            changed = FP.ClearIncomingPurchase(id, current.quantity, current.at) or changed
        end
    end
    audit.waiting, audit.responded, audit.candidates = nil, nil, nil
    audit.next = GetTime() + 30
    if changed then FP.shoppingMessage = "Mail reminders updated from your refreshed mailbox. Shopping recalculated." end
    return changed
end

local function auditMail()
    local audit = FP.purchaseMailAudit
    if not FP.mailOpen or not audit or GetTime() < audit.next then return end
    local _, character = FP.InventoryDB()
    if audit.character ~= character then FP.purchaseMailAudit = nil; return end
    audit.next = GetTime() + 1
    if audit.waiting then
        if audit.responded and not FP.MailboxPending() then FP.QueueMailCapture() end -- Metadata can finish loading after the event.
        if audit.waiting and GetTime() - audit.waiting > 15 then
            audit.waiting, audit.responded, audit.candidates = nil, nil, nil
            audit.next = GetTime() + 30
        end
        return
    end
    local candidates = {}
    for id, receipt in pairs(character.purchases or {}) do
        if FP.IncomingPurchase(id, character) > 0 and time() - receipt.at >= DELIVERY_GRACE then candidates[id] = receipt end
    end
    if not next(candidates) then audit.next = GetTime() + 30; return end
    local inbox = FP.mailCapture and FP.mailCapture.last
    if FP.MailboxPending() then return end
    if not inbox or not inbox.complete or not inbox.totalKnown or inbox.invoicesReady == false then FP.QueueMailCapture(); return end
    if type(CheckInbox) ~= "function" then return end
    local allowed, delay = FP.Call(C_Mail and C_Mail.CanCheckInbox)
    if allowed ~= true then audit.next = GetTime() + math.max(1, tonumber(delay) or 30); return end
    audit.candidates, audit.waiting, audit.responded = candidates, GetTime(), nil
    -- Use the client's throttle; only a subsequent server inbox update can
    -- authorize reconciliation. Repeated local reads cannot clear reminders.
    FP.Call(CheckInbox)
end

function FP.MatchShoppingPurchase(id, quantity)
    local _, character = FP.InventoryDB()
    local receipt = character.purchases and character.purchases[id]
    if receipt then
        receipt.quantity = math.max(0, receipt.quantity - quantity)
        if receipt.quantity == 0 then character.purchases[id] = nil end
    end
end

function FP.RememberPurchaseListing(row)
    if not row.auctionID or not row.itemKey or not FP.Positive(row.quantity) or not FP.Positive(row.buyoutAmount) or
        row.containsOwnerItem or row.containsAccountItem then return end
    FP.purchaseListings = FP.purchaseListings or {}
    local unit, quantity = FP.ItemAuctionAmounts(row, row.itemKey)
    if not unit then return end
    FP.purchaseListings[row.auctionID] = {itemID = row.itemKey.itemID, quantity = quantity,
        buyout = row.buyoutAmount, at = GetTime()}
end

local function itemIntent(auctionID, bid)
    local api = C_AuctionHouse
    local info = FP.Call(api.GetAuctionInfoByID, auctionID)
    local key = info and info.itemKey
    if key then
        for index = 1, FP.Call(api.GetNumItemSearchResults, key) or 0 do
            local row = FP.Call(api.GetItemSearchResultInfo, key, index)
            if row and row.auctionID == auctionID then FP.RememberPurchaseListing(row); break end
        end
    end
    local listing = FP.purchaseListings and FP.purchaseListings[auctionID]
    FP.itemPurchaseIntents = FP.itemPurchaseIntents or {}
    if listing and GetTime() - listing.at <= 120 and bid == listing.buyout then
        local prepared = FP.preparedBuyoutReceipts and FP.preparedBuyoutReceipts[auctionID]
        if prepared and GetTime() - prepared.at <= 120 and prepared.itemID == listing.itemID and prepared.quantity == listing.quantity then
            if prepared.dismissed then return end -- A blocked call is not a purchase intent.
            prepared.submitted, prepared.at = true, GetTime()
            FP.itemPurchaseIntents[auctionID] = prepared.errorAt ~= GetTime() and prepared or nil
        else FP.itemPurchaseIntents[auctionID] = {itemID = listing.itemID, quantity = listing.quantity, at = GetTime(), order = nextEvidence()} end
        if FP.DealBuySubmitted then FP.DealBuySubmitted(auctionID, bid) end
    else FP.itemPurchaseIntents[auctionID] = nil end -- A bid or unknown stack is not a bought quantity.
end

function FP.ItemBuyoutPopup(row)
    local popup = FP.Call(StaticPopup_FindVisible, "BUYOUT_AUCTION")
    local data = popup and popup.data
    if data and data.auctionID == row.auctionID and data.buyout == row.buyoutAmount then return popup end
end

function FP.OpenItemBuyoutConfirmation(row)
    if not row or not row.itemKey or not FP.Positive(row.auctionID) or not FP.Positive(row.quantity) or
        not FP.Positive(row.buyoutAmount) or row.containsOwnerItem ~= false or row.containsAccountItem ~= false or
        not FP.ahOpen or FP.Call(InCombatLockdown) then return false, "Buying is unavailable right now." end
    local ah = AuctionHouseFrame
    if not ah or type(ah.StartItemBuyout) ~= "function" or type(StaticPopup_FindVisible) ~= "function" then
        return false, "The buyout confirmation is unavailable. Use Find on AH."
    end
    if FP.Call(StaticPopup_FindVisible, "BUYOUT_AUCTION") then return false, "Finish the open buyout confirmation first." end
    if ah.BuyDialog and ah.BuyDialog:IsShown() then return false, "Finish the open commodity purchase first." end
    if FP.Call(AuctionHouseUtil and AuctionHouseUtil.IsAuctionIDUniqueShadowlandsCrafted, row.auctionID) then
        return false, "This item needs an additional purchase check. Use Find on AH."
    end
    FP.PurchaseHooks();FP.RememberPurchaseListing(row)
    local intent = {auctionID = row.auctionID, itemID = row.itemKey.itemID, quantity = row.quantity,
        at = GetTime(), order = nextEvidence()}
    -- Prepare exact auction-ID evidence for a synchronous receipt. Opening a
    -- popup is not a submitted purchase, so the item-only fallback cannot use it.
    FP.preparedBuyoutReceipts = FP.preparedBuyoutReceipts or {}
    FP.preparedBuyoutReceipts[row.auctionID] = intent
    -- Let Blizzard's own Accept button submit the protected buyout. Do not call
    -- PlaceBid here, click its button, or replace any native popup handlers.
    local ok, reason = pcall(ah.StartItemBuyout, ah, row.auctionID, row.buyoutAmount)
    local popup = ok and FP.ItemBuyoutPopup(row)
    if not popup then
        intent.dismissed = true
        return false, reason or "The buyout confirmation did not open. Try again or use Find on AH."
    end
    return true, popup, intent
end

function FP.PurchaseHooks()
    FP.MailboxHooks()
    local api = C_AuctionHouse
    if not api then return end
    if FP.purchaseHookAPI ~= api then FP.purchaseHookAPI, FP.purchaseHooks = api, {} end
    local function hook(name, fn)
        if type(api[name]) == "function" and not FP.purchaseHooks[name] then
            hooksecurefunc(api, name, fn); FP.purchaseHooks[name] = true
        end
    end
    hook("PlaceBid", itemIntent)
    hook("StartCommoditiesPurchase", function(id, quantity)
        FP.commodityPurchaseIntent = {itemID = id, quantity = quantity, at = GetTime(), order = nextEvidence()}
    end)
    hook("ConfirmCommoditiesPurchase", function(id, quantity)
        local intent = FP.commodityPurchaseIntent
        if intent and intent.dismissed then return end
        -- Secure hooks run after the API call. A synchronous completion may
        -- already have recorded this intent; preserve that proof instead of
        -- creating a second, unrecorded purchase for the generic success event.
        if not intent or intent.itemID ~= id or intent.confirmed or GetTime() - intent.at > 120 then
            intent = {itemID = id, quantity = quantity, at = GetTime(), order = nextEvidence()}
            FP.commodityPurchaseIntent = intent
        end
        intent.quantity, intent.confirmed = quantity, true
        if intent.succeeded and completeIntent(intent) then FP.Refresh() end
        if FP.CommodityDealBuySubmitted then FP.CommodityDealBuySubmitted(id, quantity, intent) end
    end)
    hook("CancelCommoditiesPurchase", function()
        local intent = FP.commodityPurchaseIntent
        -- The native dialog can hide after a synchronous success, before the
        -- Confirm post-hook runs. Do not discard that already received proof.
        if intent and not intent.confirmed and not intent.recorded and not intent.succeeded then FP.commodityPurchaseIntent = nil end
    end)
end

completeIntent = function(intent, quantity)
    if not intent or intent.dismissed or GetTime() - intent.at > 120 then return false end
    if intent.recorded and quantity == nil then return false end
    quantity = quantity or intent.quantity
    if intent.recorded then
        -- The quantity-bearing event is authoritative if it follows a success signal.
        if quantity ~= intent.recorded then
            local delta = quantity - intent.recorded
            if delta > 0 then FP.ConfirmShoppingPurchase(intent.itemID, delta, intent) else FP.MatchShoppingPurchase(intent.itemID, -delta) end
            intent.recorded = quantity
        end
        return false
    end
    if FP.ConfirmShoppingPurchase(intent.itemID, quantity, intent) then intent.recorded = quantity; return true end
    return false
end

function FP.PurchaseEvent(event, a, b)
    if event == "MAIL_SHOW" then
        local _, character = FP.InventoryDB()
        FP.purchaseMailAudit = {character = character, next = GetTime() + 2}
    elseif event == "MAIL_CLOSED" then FP.purchaseMailAudit = nil
    elseif event == "MAIL_INBOX_UPDATE" then
        local audit = FP.purchaseMailAudit
        if audit and audit.waiting then audit.responded = true end
    elseif event == "PLAYER_LOGIN" or event == "AUCTION_HOUSE_SHOW" then
        if event == "PLAYER_LOGIN" then FP.purchaseMailAudit = nil end
        FP.PurchaseHooks()
    elseif event == "COMMODITY_PURCHASED" then
        local intent = FP.commodityPurchaseIntent
        if not intent or intent.itemID ~= a or GetTime() - intent.at > 120 then
            intent = {itemID = a, quantity = b, at = GetTime(), order = nextEvidence()}; FP.commodityPurchaseIntent = intent
        end
        completeIntent(intent, b)
        FP.Refresh()
    elseif event == "COMMODITY_PURCHASE_SUCCEEDED" then
        local intent = FP.commodityPurchaseIntent
        if intent and GetTime() - intent.at <= 120 then
            intent.succeeded = true
            if intent.confirmed and completeIntent(intent) then FP.Refresh() end
        end
    elseif event == "AUCTION_HOUSE_PURCHASE_COMPLETED" then
        local intent = (FP.itemPurchaseIntents and FP.itemPurchaseIntents[a]) or
            (FP.preparedBuyoutReceipts and FP.preparedBuyoutReceipts[a])
        if completeIntent(intent) then FP.Refresh() end
    elseif event == "ITEM_PURCHASED" then
        -- This fallback has an item ID but no stack size or auction ID: require one unique intent.
        local match
        for _, intent in pairs(FP.itemPurchaseIntents or {}) do
            if intent.itemID == a and GetTime() - intent.at <= 120 then
                if match then return end; match = intent
            end
        end
        if completeIntent(match) then FP.Refresh() end
    elseif event == "COMMODITY_PURCHASE_FAILED" or event == "COMMODITY_PRICE_UNAVAILABLE" then
        FP.commodityPurchaseIntent = nil
    elseif event == "AUCTION_HOUSE_SHOW_ERROR" then
        FP.commodityPurchaseIntent, FP.itemPurchaseIntents = nil, {}
    end
end

function FP.PurchaseTick()
    auditMail()
    if FP.purchaseCleanupAt and GetTime() < FP.purchaseCleanupAt then return end
    FP.purchaseCleanupAt = GetTime() + 30
    for _, records in ipairs({FP.purchaseListings or {}, FP.itemPurchaseIntents or {}, FP.preparedBuyoutReceipts or {}}) do
        for id, entry in pairs(records) do if GetTime() - entry.at > 120 then records[id] = nil end end
    end
    local _, character = FP.InventoryDB()
    for id, entry in pairs(character.purchases or {}) do
        if time() - entry.at >= MAX_RECEIPT_AGE then character.purchases[id] = nil end
    end
    FP.PruneMailReceipts(character.purchaseMailSeen)
    FP.PruneMailReceipts(FP.LedgerDB().mailSeen)
    local recent = deliveries(character)
    for i = #recent, 1, -1 do if GetTime() - recent[i].at > 120 then table.remove(recent, i) end end
end
