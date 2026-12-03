local _, FP = ...

function FP.LedgerDB()
    local market, key = FP.AccountMarket(), FP.CharacterKey()
    market.ledger = market.ledger or {characters = {}}
    market.ledger.characters[key] = market.ledger.characters[key] or {
        name = FP.Call(UnitName, "player") or key, entries = {}, lots = {}, auctions = {}, mailSeen = {}, nextID = 1}
    return market.ledger.characters[key]
end

local function entry(kind, data)
    local db = FP.LedgerDB()
    data.kind, data.at, data.id = kind, data.at or time(), db.nextID
    db.nextID = db.nextID + 1
    db.entries[#db.entries + 1] = data
    FP.profitReportCache = nil
    return data
end

local function addLot(id, quantity, cost, professionID, gatherSession)
    if not FP.Positive(quantity) then return end
    local db = FP.LedgerDB(); db.lots[id] = db.lots[id] or {}
    local lots = db.lots[id]
    local last = lots[#lots]
    local unit = cost and cost / quantity
    if last and last.unit == unit and last.professionID == professionID and last.gatherSession == gatherSession then last.quantity = last.quantity + quantity
    else lots[#lots + 1] = {quantity = quantity, unit = unit, professionID = professionID, gatherSession = gatherSession} end
end

function FP.LedgerAddGathered(id, quantity, sessionID)
    addLot(id, quantity, nil, nil, sessionID)
end

function FP.LedgerTake(id, quantity)
    local lots, remaining = FP.LedgerDB().lots[id] or {}, quantity
    local result = {quantity = quantity, knownCost = 0, unknown = 0, parts = {}}
    while remaining > 0 and #lots > 0 do
        local lot = lots[1]; local take = math.min(remaining, lot.quantity)
        local cost = lot.unit and lot.unit * take
        result.parts[#result.parts + 1] = {quantity = take, cost = cost, professionID = lot.professionID, gatherSession = lot.gatherSession}
        if cost then result.knownCost = result.knownCost + cost else result.unknown = result.unknown + take end
        lot.quantity, remaining = lot.quantity - take, remaining - take
        if lot.quantity == 0 then table.remove(lots, 1) end
    end
    if remaining > 0 then
        result.unknown = result.unknown + remaining
        result.parts[#result.parts + 1] = {quantity = remaining}
    end
    if result.unknown == 0 then result.cost = result.knownCost end
    local profession
    for _, part in ipairs(result.parts) do
        if profession == nil then profession = part.professionID or 0
        elseif profession ~= (part.professionID or 0) then profession = 0 end
    end
    result.professionID = profession
    return result
end

function FP.RecordPurchase(id, quantity, cost, source, receipt)
    if not FP.Positive(id) or not FP.Positive(quantity) or not FP.Finite(cost) or cost < 0 then return end
    addLot(id, quantity, cost)
    return entry("purchase", {itemID = id, quantity = quantity, spend = cost, source = source, receipt = receipt})
end

function FP.RecordCraft(recipe, crafts, outputQuantity, prerequisite)
    if not FP.Positive(crafts) or crafts ~= math.floor(crafts) or (outputQuantity ~= nil and not FP.Positive(outputQuantity)) then return end
    if not FP.CanPlan(recipe) or (recipe.unsupported and not recipe.vendorEligible) or
        not recipe.outputID or not FP.Positive(recipe.outputCount) then return end
    local cost, known, inputs = 0, true, {}
    for _, reagent in ipairs(recipe.reagents) do
        local used = FP.LedgerTake(reagent.itemID, reagent.quantity * crafts)
        inputs[#inputs + 1] = {itemID = reagent.itemID, quantity = used.quantity, cost = used.cost}
        cost, known = cost + used.knownCost, known and used.cost ~= nil
    end
    local quantity = outputQuantity or recipe.outputCount * crafts
    addLot(recipe.outputID, quantity, known and cost or nil, recipe.professionID)
    FP.WorkflowCraftConfirmed(recipe, crafts, quantity, prerequisite)
    FP.PlanCraftCompleted(recipe.id, crafts, prerequisite)
    if FP.QueueCraftConfirmed then FP.QueueCraftConfirmed(recipe.id, crafts) end
    return entry("craft", {itemID = recipe.outputID, quantity = quantity, recipeID = recipe.id,
        professionID = recipe.professionID, cost = known and cost or nil, inputs = inputs,
        source = "Confirmed craft"})
end

function FP.RecordSale(id, quantity, gross, cut, basis, source, receipt)
    if not FP.Positive(quantity) or not FP.Finite(gross) or not FP.Finite(cut) or gross < 0 or cut < 0 or cut > gross then return end
    basis = basis or {unknown = quantity}
    local net = gross - cut
    FP.RecordGatheringSale(id, quantity, net, basis.parts)
    if source == "Verified vendor sale" then FP.WorkflowOutputConfirmed(id, quantity, "vendor") end
    return entry("sale", {itemID = id, quantity = quantity, gross = gross, cut = cut, net = net,
        cost = basis.cost, profit = basis.cost and net - basis.cost or nil, professionID = basis.professionID,
        source = source, receipt = receipt})
end

function FP.RecordAuction(id, intent)
    if not id or not intent or not FP.Positive(intent.itemID) or not FP.Positive(intent.quantity) then return end
    local db = FP.LedgerDB()
    if db.auctions[id] and not db.auctions[id].observed then return end
    intent.basis, intent.status, intent.at = FP.LedgerTake(intent.itemID, intent.quantity), "active", time()
    intent.remaining, intent.depositRemaining = intent.quantity, intent.deposit
    db.auctions[id] = intent
    FP.WorkflowOutputConfirmed(intent.itemID, intent.quantity, "listed", intent.itemKey)
    entry("listing", {auctionID = id, itemID = intent.itemID, quantity = intent.quantity,
        heldDeposit = intent.deposit, professionID = intent.basis.professionID, source = "Confirmed auction post"})
    return true
end

function FP.RecordAuctionFailure(id, reason)
    local auction = FP.LedgerDB().auctions[id]
    if not auction or auction.status ~= "active" then return end
    auction.status = reason
    FP.RecordGatheringSale(auction.itemID, auction.remaining or auction.quantity, auction.depositRemaining, auction.basis.parts, true)
    entry("deposit", {auctionID = id, itemID = auction.itemID, quantity = auction.remaining or auction.quantity,
        lostDeposit = auction.depositRemaining, profit = auction.depositRemaining and -auction.depositRemaining or nil,
        professionID = auction.basis.professionID, source = reason})
    if reason == "Cancelled" then
        FP.RecordGatheringSale(auction.itemID, auction.remaining or auction.quantity, auction.cancelFee, auction.basis.parts, true)
        entry("cancel_fee", {auctionID = id, itemID = auction.itemID, quantity = auction.remaining or auction.quantity,
            cancelFee = auction.cancelFee, profit = auction.cancelFee and -auction.cancelFee or nil,
            professionID = auction.basis.professionID, source = "Cancellation fee"})
    end
    -- Keep the basis with the returned auction until a matching return mail is observed.
end

function FP.LedgerReconcile()
    if FP.MailboxPending() then return end
    if FP.gatherLoot then return end
    if FP.pendingPost and time() - FP.pendingPost.at <= 60 then return end
    local db, stock = FP.LedgerDB(), FP.PersonalStock()
    local _, character = FP.InventoryDB()
    for _, source in pairs(character.sources) do if not source.complete or source.stale then return end end
    for id in pairs(db.lots) do if stock[id] == nil then stock[id] = 0 end end
    for id, count in pairs(stock) do
        local tracked = 0
        for _, lot in ipairs(db.lots[id] or {}) do tracked = tracked + lot.quantity end
        if count > tracked then addLot(id, count - tracked, nil)
        elseif count < tracked then
            FP.LedgerTake(id, tracked - count)
            entry("adjustment", {itemID = id, quantity = tracked - count,
                source = "Untracked stock change; cost removed, no sale inferred"})
        end
    end
    db.initialized = true
end

local function mailSignature(mail)
    return table.concat({mail.kind or "return", mail.sender or "", mail.subject or "", mail.name or "",
        mail.player or "", tostring(mail.bid or 0), tostring(mail.deposit or 0), tostring(mail.cut or 0),
        tostring(mail.count or 1)}, "\031")
end

local function resolveItem(mail, context)
    if mail.items[1] then return mail.items[1].itemID end
    if not context.names then
        local ids, names, db = {}, {}, FP.LedgerDB()
        for _, auction in pairs(db.auctions) do ids[auction.itemID] = true end
        for id in pairs(db.lots) do ids[id] = true end
        for _, recipe in pairs(FP.db.recipes) do if recipe.outputID then ids[recipe.outputID] = true end end
        for _, payment in pairs(FP.market.soldPayments or {}) do
            local key = payment.auction and payment.auction.itemKey
            if key and key.itemID then ids[key.itemID] = true end
        end
        -- A full AH scan can contain tens of thousands of unrelated item IDs.
        -- Invoice names must never trigger metadata requests for that entire cache.
        -- Untracked sales still retain their invoice name, money and unknown cost.
        for id in pairs(ids) do
            local name = FP.ItemFacts(id).name
            if name then names[name] = names[name] == nil and id or names[name] == id and id or false end
        end
        context.names = names
    end
    return context.names[mail.name] or nil
end

local function matchingAuction(mail, itemID)
    local matches = {}
    for id, auction in pairs(FP.LedgerDB().auctions) do
        if auction.status == "active" and not auction.commodity and auction.itemID == itemID and auction.quantity == (mail.count or 1) and
            (auction.buyout == mail.bid or (auction.bid and mail.bid >= auction.bid and
                (not auction.buyout or auction.buyout == 0 or mail.bid <= auction.buyout))) and
            (auction.deposit == nil or auction.deposit == mail.deposit) then
            matches[#matches + 1] = {id = id, auction = auction}
        end
    end
    table.sort(matches, function(a, b) return a.auction.at < b.auction.at or
        (a.auction.at == b.auction.at and a.id < b.id) end)
    -- A commodity invoice can merge several auctions. Do not assign a single lot to it.
    if #matches > 0 then return matches[1].auction end
end

local function commodityBasis(mail, itemID)
    local quantity = mail.count or 1
    if not FP.Positive(quantity) or not FP.Positive(mail.bid) then return end
    local unit, matches, available = mail.bid / quantity, {}, 0
    for id, auction in pairs(FP.LedgerDB().auctions) do
        if auction.status == "active" and auction.commodity and auction.itemID == itemID and
            auction.buyout / auction.quantity == unit then
            matches[#matches + 1] = {id = id, auction = auction}
            available = available + auction.remaining
        end
    end
    if available < quantity then return end
    table.sort(matches, function(a, b) return a.auction.at < b.auction.at or
        (a.auction.at == b.auction.at and a.id < b.id) end)
    local basis = {knownCost = 0, unknown = 0, quantity = quantity, parts = {}}
    local remaining, touched = quantity, {}
    for _, match in ipairs(matches) do
        if remaining <= 0 then break end
        local auction = match.auction
        local take = math.min(remaining, auction.remaining)
        local left = take
        while left > 0 do
            local part = auction.basis.parts[1]
            if not part then basis.unknown = basis.unknown + left; break end
            local used = math.min(left, part.quantity)
            local cost = part.cost and part.cost * used / part.quantity
            basis.parts[#basis.parts + 1] = {quantity = used, cost = cost, professionID = part.professionID, gatherSession = part.gatherSession}
            if cost then basis.knownCost = basis.knownCost + cost else basis.unknown = basis.unknown + used end
            if basis.professionID == nil then basis.professionID = part.professionID or 0
            elseif basis.professionID ~= (part.professionID or 0) then basis.professionID = 0 end
            part.quantity, left = part.quantity - used, left - used
            if cost then part.cost = part.cost - cost end
            if part.quantity == 0 then table.remove(auction.basis.parts, 1) end
        end
        auction.remaining, remaining = auction.remaining - take, remaining - take
        if auction.remaining == 0 then auction.status = "sold" end
        touched[#touched + 1] = auction
    end
    if basis.unknown == 0 then basis.cost = basis.knownCost end
    if #touched == 1 then
        local auction = touched[1]
        if auction.depositRemaining then auction.depositRemaining = math.max(0, auction.depositRemaining - mail.deposit) end
    else
        -- A combined receipt cannot identify which partial auction got each refunded copper.
        for _, auction in ipairs(touched) do auction.depositRemaining = nil end
    end
    return basis
end

local function returnedAuction(mail)
    if mail.kind or mail.canReply ~= false or #mail.items ~= 1 then return end
    local item, name = mail.items[1], FP.ItemName(mail.items[1].itemID)
    local reason
    for _, key in ipairs({"AUCTION_EXPIRED_MAIL_SUBJECT", "AUCTION_REMOVED_MAIL_SUBJECT"}) do
        local pattern = _G[key]
        if type(pattern) == "string" then
            if mail.subject == string.format(pattern, name) then reason = key end
            if type(AUCTION_MAIL_ITEM_STACK) == "string" and
                mail.subject == string.format(pattern, string.format(AUCTION_MAIL_ITEM_STACK, name, item.quantity)) then reason = key end
        end
    end
    if not reason then return end
    local candidates = {}
    for id, auction in pairs(FP.LedgerDB().auctions) do
        if not auction.returned and auction.status ~= "sold" and auction.itemID == item.itemID and
            (auction.remaining or auction.quantity) == item.quantity then candidates[#candidates + 1] = {id = id, auction = auction} end
    end
    -- An ambiguous return retains unknown cost rather than attaching the wrong investment.
    if #candidates ~= 1 then return end
    local candidate = candidates[1]
    FP.RecordAuctionFailure(candidate.id, reason == "AUCTION_EXPIRED_MAIL_SUBJECT" and "Expired" or "Cancelled")
    candidate.auction.returned = true
    for _, part in ipairs(candidate.auction.basis.parts) do
        addLot(item.itemID, part.quantity, part.cost, part.professionID, part.gatherSession)
    end
    return true
end

function FP.ObserveInvoices(mails, complete)
    if FP.ObservePurchaseMail then FP.ObservePurchaseMail(mails, complete) end
    local db, identitiesReady, context = FP.LedgerDB(), true, {}
    local match, used = FP.MailReceiptMatcher(db.mailSeen)
    for _, mail in ipairs(mails) do
        if not mail.kind then identitiesReady = false end
        if not FP.Positive(mail.count) then mail.count = 1 end
        if mail.expires and mail.subject and mail.cod == 0 then
            local signature = mailSignature(mail)
            local seen = match(signature, mail.expires)
            if not seen then
                local recorded
                if mail.kind == "buyer" and FP.Positive(mail.bid) and #mail.items == 1 then
                    local item = mail.items[1]
                    recorded = FP.RecordPurchase(item.itemID, item.quantity, mail.bid, "AH purchase invoice", signature)
                elseif mail.kind == "seller" and FP.Finite(mail.bid) and mail.bid >= 0 and
                    FP.Finite(mail.cut) and mail.cut >= 0 and mail.cut <= mail.bid and FP.Finite(mail.deposit) and mail.deposit >= 0 then
                    local itemID = resolveItem(mail, context)
                    local basis = itemID and commodityBasis(mail, itemID)
                    local auction = not basis and itemID and matchingAuction(mail, itemID)
                    recorded = FP.RecordSale(itemID, mail.count or 1, mail.bid, mail.cut,
                        basis or (auction and auction.basis), "AH sale invoice", signature)
                    if recorded then
                        recorded.itemName, recorded.depositReturned = mail.name, mail.deposit
                        if auction then auction.status = "sold" end
                    end
                elseif not mail.kind then recorded = returnedAuction(mail) end
                if recorded then
                    db.mailSeen[#db.mailSeen + 1] = {signature = signature, expires = mail.expires}
                    used[#db.mailSeen] = true
                end
            end
        end
    end
    -- A confirmed full inbox update distinguishes a newly arrived identical invoice
    -- from one already collected. Initial/partial loading must not retire identities.
    if complete and identitiesReady then
        for index, receipt in ipairs(db.mailSeen) do if not used[index] then receipt.removed = true end end
    end
end

function FP.ProfitReport(group, allCharacters)
    local market, groups = FP.AccountMarket(), {}
    local cached = FP.profitReportCache
    if cached and cached.ledger == market.ledger and cached.group == group and cached.all == allCharacters and
        cached.character == FP.CharacterKey() and GetTime() - cached.at < 30 then return cached.rows, cached.totals end
    local totals = {profit = 0, sales = 0, spend = 0, cuts = 0, deposits = 0, fees = 0, unknown = 0}
    for guid, db in pairs(market.ledger and market.ledger.characters or {}) do
        if allCharacters or guid == FP.CharacterKey() then
            for _, e in ipairs(db.entries) do
                local key = group == "day" and (FP.Call(date or os.date, "%Y-%m-%d", e.at) or tostring(e.at)) or
                    group == "profession" and (e.professionID or 0) or (e.itemID or e.itemName or "Unknown item")
                local row = groups[key]
                if not row then
                    local profession = FP.db.professions[key]
                    row = {key = key, name = group == "item" and (type(key) == "number" and FP.ItemName(key) or key) or
                        group == "profession" and (profession and profession.name or (key == 0 and "Unassigned / purchases" or "Profession " .. key)) or key,
                        profit = 0, sales = 0, spend = 0, cuts = 0, deposits = 0, fees = 0, unknown = 0, crafts = 0, entries = {}}
                    groups[key] = row
                end
                row.entries[#row.entries + 1] = {record = e, character = db.name}
                row.profit = row.profit + (e.profit or 0)
                row.sales, row.spend = row.sales + (e.net or 0), row.spend + (e.spend or 0)
                row.cuts, row.deposits = row.cuts + (e.cut or 0), row.deposits + (e.lostDeposit or 0)
                row.fees = row.fees + (e.cancelFee or 0)
                row.crafts = row.crafts + (e.kind == "craft" and e.quantity or 0)
                if (e.kind == "sale" or e.kind == "deposit" or e.kind == "cancel_fee") and e.profit == nil then row.unknown = row.unknown + 1 end
            end
        end
    end
    local rows = {}
    for _, row in pairs(groups) do
        rows[#rows + 1] = row
        for key in pairs(totals) do totals[key] = totals[key] + row[key] end
        table.sort(row.entries, function(a, b) return a.record.at < b.record.at or
            (a.record.at == b.record.at and a.record.id < b.record.id) end)
    end
    table.sort(rows, function(a, b)
        if group == "day" then return a.name > b.name end
        if a.profit ~= b.profit then return a.profit > b.profit end
        return tostring(a.name) < tostring(b.name)
    end)
    FP.profitReportCache = {ledger = market.ledger, group = group, all = allCharacters, character = FP.CharacterKey(),
        at = GetTime(), rows = rows, totals = totals}
    return rows, totals
end

function FP.LedgerHooks()
    if not hooksecurefunc then return end
    FP.ledgerHooks = FP.ledgerHooks or {}
    for _, name in ipairs({"PostItem", "PostCommodity", "ConfirmPostItem", "ConfirmPostCommodity"}) do
        if C_AuctionHouse and type(C_AuctionHouse[name]) == "function" and not FP.ledgerHooks[name] then
            FP.ledgerHooks[name] = true
            hooksecurefunc(C_AuctionHouse, name, function(location, duration, quantity, bid, buyout)
                local id = FP.Call(C_Item and C_Item.GetItemID, location)
                if not id then return end
                local commodity = name == "PostCommodity" or name == "ConfirmPostCommodity"
                -- Native item multi-sell posts separate auctions at the per-item price.
                local auctionQuantity = commodity and quantity or 1
                FP.pendingPost = {itemID = id, quantity = auctionQuantity, postsRemaining = commodity and 1 or quantity,
                    itemKey = FP.Call(C_AuctionHouse.GetItemKeyFromItem, location),
                    bid = not commodity and bid or nil,
                    buyout = commodity and bid * quantity or buyout,
                    commodity = commodity,
                    deposit = commodity and FP.Call(C_AuctionHouse.CalculateCommodityDeposit, id, duration, quantity) or
                        FP.Call(C_AuctionHouse.CalculateItemDeposit, location, duration, 1), at = time()}
            end)
        end
    end
    if C_AuctionHouse and type(C_AuctionHouse.CancelAuction) == "function" and not FP.ledgerHooks.CancelAuction then
        FP.ledgerHooks.CancelAuction = true
        hooksecurefunc(C_AuctionHouse, "CancelAuction", function(id)
            local auction = FP.LedgerDB().auctions[id]
            if auction then auction.cancelFee = FP.Call(C_AuctionHouse.GetCancelCost, id) end
        end)
    end
    FP.MailboxHooks()
end

local function merchantBaseline()
    local snapshot = FP.ReadContainers((function() local ids = {}; for i = 0, NUM_BAG_SLOTS or 4 do ids[#ids + 1] = i end; return ids end)())
    return snapshot and snapshot.items, FP.Call(GetMoney)
end

function FP.CheckMerchantTransactions()
    local session = FP.merchantSession
    if not session then return end
    local stock, balance = merchantBaseline()
    if not stock or not balance or not session.balance or not session.stock then return end
    local changes, expected = {}, 0
    local ids = {}; for id in pairs(stock) do ids[id] = true end; for id in pairs(session.stock) do ids[id] = true end
    for id in pairs(ids) do
        local delta = (stock[id] or 0) - (session.stock[id] or 0)
        if delta ~= 0 then
            local unit = delta > 0 and session.prices[id] or FP.ItemFacts(id).sellPrice
            if type(unit) ~= "number" then expected = nil; break end
            expected = expected - delta * unit
            changes[#changes + 1] = {id = id, delta = delta, cost = math.abs(delta) * unit}
        end
    end
    if #changes > 0 and expected and math.abs(balance - session.balance - expected) < 0.01 then
        for _, change in ipairs(changes) do
            if change.delta > 0 then FP.RecordPurchase(change.id, change.delta, change.cost, "Verified vendor purchase")
            else FP.RecordSale(change.id, -change.delta, change.cost, 0,
                FP.LedgerTake(change.id, -change.delta), "Verified vendor sale") end
        end
    end
    session.stock, session.balance = stock, balance
end

local function beginCraft(recipeID, guid)
    local run = FP.queueCraftRun
    local prerequisite = run and run.recipeID == recipeID and run.prerequisite or false
    if not run or run.recipeID ~= recipeID then
        for _, step in ipairs(FP.BuildShoppingList().steps) do
            if step.recipe.id == recipeID and step.owner == FP.CharacterKey() then prerequisite = step.prerequisite; break end
        end
    end
    FP.ledgerCraft = {recipeID = recipeID, guid = guid, at = time(), prerequisite = prerequisite}
end

function FP.LedgerEvent(event, a, b, c)
    if event == "PLAYER_LOGIN" then FP.LedgerHooks(); FP.ledgerDirtyAt = GetTime() + 0.5
    elseif event == "AUCTION_HOUSE_SHOW" then FP.LedgerHooks()
    elseif event == "OWNED_AUCTIONS_UPDATED" and not FP.pendingPost then
        local db = FP.LedgerDB()
        for i = 1, FP.Call(C_AuctionHouse and C_AuctionHouse.GetNumOwnedAuctions) or 0 do
            local auction = FP.Call(C_AuctionHouse.GetOwnedAuctionInfo, i)
            local active = Enum and Enum.AuctionStatus and Enum.AuctionStatus.Active or 0
            if auction and auction.status == active and not db.auctions[auction.auctionID] and auction.itemKey then
                local quantity = auction.quantity
                db.auctions[auction.auctionID] = {itemID = auction.itemKey.itemID, quantity = quantity, remaining = quantity,
                    bid = auction.bidAmount, buyout = auction.buyoutAmount, status = "active", observed = true, at = time(),
                    basis = {unknown = quantity, parts = {{quantity = quantity}}}}
            end
        end
    elseif event == "AUCTION_HOUSE_SHOW_ERROR" or event == "AUCTION_MULTISELL_FAILURE" then FP.pendingPost = nil
    elseif event == "AUCTION_HOUSE_AUCTION_CREATED" then
        local pending = FP.pendingPost
        if pending and time() - pending.at <= 60 then
            local posted = {}; for key, value in pairs(pending) do posted[key] = value end
            if FP.RecordAuction(a, posted) then
                pending.postsRemaining = (pending.postsRemaining or 1) - 1
                pending.at = time()
            end
            if pending.postsRemaining <= 0 then FP.pendingPost = nil end
        else FP.pendingPost = nil end
    elseif event == "AUCTION_CANCELED" or event == "AUCTION_HOUSE_AUCTIONS_EXPIRED" then
        local record = FP.LedgerDB().auctions[a]
        local quote = FP.cancelFeeQuotes and FP.cancelFeeQuotes[a]
        if event == "AUCTION_CANCELED" and quote then
            local age = GetTime() - quote.at
            if record and age >= 0 and age <= 120 and quote.character == FP.CharacterKey() and quote.market == FP.marketKey then
                record.cancelFee = quote.cost
            end
            FP.cancelFeeQuotes[a] = nil
        end
        FP.RecordAuctionFailure(a, event == "AUCTION_CANCELED" and "Cancelled" or "Expired")
    elseif event == "TRADE_SKILL_CRAFT_BEGIN" then
        if FP.IsRecipeAvailable(FP.db.recipes[a]) then beginCraft(a) end
    elseif event == "UNIT_SPELLCAST_START" and a == "player" then
        if FP.IsRecipeAvailable(FP.db.recipes[c]) then beginCraft(c, b) end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" and a == "player" then
        local craft = FP.ledgerCraft
        if craft and not craft.done and craft.recipeID == c and (not craft.guid or craft.guid == b) and time() - craft.at < 120 then
            craft.done = true
            craft.deadline = GetTime() + 0.8
            FP.pendingCrafts = FP.pendingCrafts or {}
            FP.pendingCrafts[#FP.pendingCrafts + 1] = craft
            if craft.quantity then craft.recorded = FP.RecordCraft(FP.db.recipes[c], 1, craft.quantity, craft.prerequisite) ~= nil end
            FP.ledgerDirtyAt = GetTime() + 1
        end
    elseif event == "TRADE_SKILL_ITEM_CRAFTED_RESULT" and type(a) == "table" then
        if not a.bonusCraft and FP.Positive(a.quantity) then
            local target
            for _, craft in ipairs(FP.pendingCrafts or {}) do
                local recipe = FP.db.recipes[craft.recipeID]
                if not craft.recorded and not craft.quantity and recipe and recipe.outputID == a.itemID then target = craft; break end
            end
            local current = FP.ledgerCraft
            if not target and current and not current.done then
                local recipe = FP.db.recipes[current.recipeID]
                if recipe and recipe.outputID == a.itemID and time() - current.at < 120 then target = current end
            end
            if target then
                target.quantity = a.quantity
                if target.done then target.recorded = FP.RecordCraft(FP.db.recipes[target.recipeID], 1, a.quantity, target.prerequisite) ~= nil end
            end
        end
    elseif (event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_INTERRUPTED") and a == "player" then
        if FP.ledgerCraft and FP.ledgerCraft.guid == b then FP.ledgerCraft = nil end
    elseif event == "MERCHANT_SHOW" then
        local stock, balance = merchantBaseline()
        FP.merchantSession = {stock = stock, balance = balance, prices = {}}
        for i = 1, FP.Call(GetMerchantNumItems) or 0 do
            local id = tonumber((FP.Call(GetMerchantItemLink, i) or ""):match("item:(%d+)"))
            local info = FP.Call(C_MerchantFrame and C_MerchantFrame.GetItemInfo, i)
            if id and info and not info.hasExtendedCost and not info.currencyID and FP.Positive(info.stackCount) then
                FP.merchantSession.prices[id] = info.price and info.price / info.stackCount
            end
        end
    elseif event == "MERCHANT_CLOSED" then FP.CheckMerchantTransactions(); FP.merchantSession = nil end
    if event == "PLAYER_MONEY" or event == "BAG_UPDATE_DELAYED" or event == "MAIL_INBOX_UPDATE" or
        event == "BANKFRAME_OPENED" or event == "PLAYERBANKSLOTS_CHANGED" or event == "MAIL_SHOW" then
        FP.ledgerDirtyAt = GetTime() + 0.5
    end
end

function FP.LedgerTick()
    local pending = FP.pendingCrafts
    if pending and #pending > 0 then
        pending = {}
        for _, craft in ipairs(FP.pendingCrafts) do
            if not craft.recorded then
                if GetTime() >= craft.deadline then FP.RecordCraft(FP.db.recipes[craft.recipeID], 1, craft.quantity, craft.prerequisite)
                else pending[#pending + 1] = craft end
            end
        end
        FP.pendingCrafts = pending
    end
    if FP.ledgerDirtyAt and GetTime() >= FP.ledgerDirtyAt then
        if (pending and #pending > 0) or FP.MailboxPending() then return end
        FP.ledgerDirtyAt = nil
        FP.CheckMerchantTransactions()
        FP.CaptureBags(); FP.CaptureBank()
        FP.LedgerReconcile()
        if FP.RefreshToolsUI then FP.RefreshToolsUI() end
    end
end
