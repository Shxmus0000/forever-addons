local _, FP = ...

function FP.AccountMarket()
    ForeverProfitAccountDB = ForeverProfitAccountDB or {}
    local db = ForeverProfitAccountDB
    db.markets = db.markets or {}
    db.markets[FP.marketKey] = db.markets[FP.marketKey] or {}
    return db.markets[FP.marketKey]
end

function FP.CharacterKey()
    return FP.Call(UnitGUID, "player") or ((FP.Call(UnitName, "player") or "Player") .. "-" ..
        (FP.Call(GetRealmName) or "Realm"))
end

function FP.InventoryDB()
    local market = FP.AccountMarket()
    market.inventory = market.inventory or {characters = {}}
    local db, key = market.inventory, FP.CharacterKey()
    db.characters[key] = db.characters[key] or {sources = {}}
    db.characters[key].name = FP.Call(UnitName, "player") or key
    return db, db.characters[key]
end

function FP.CarriedBagIDs()
    local ids = {}
    local last = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
    for bag = 0, last do ids[#ids + 1] = bag end
    local reagent = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
    if reagent and reagent > last then ids[#ids + 1] = reagent end
    local keyring = Enum and Enum.BagIndex and Enum.BagIndex.Keyring or KEYRING_CONTAINER
    if keyring and FP.Call(C_ActionBar and C_ActionBar.ShouldShowKeyring) then ids[#ids + 1] = keyring end
    return ids
end

function FP.ReadContainers(ids)
    if not C_Container or not C_Container.GetContainerNumSlots or not C_Container.GetContainerItemInfo then return nil end
    local snapshot = {items = {}, transferable = {}, at = time(), complete = true}
    for _, bag in ipairs(ids) do
        local slots = FP.Call(C_Container.GetContainerNumSlots, bag)
        if type(slots) ~= "number" then snapshot.complete = false else
            for slot = 1, slots do
                local info = FP.Call(C_Container.GetContainerItemInfo, bag, slot)
                if info and FP.Positive(info.itemID) and FP.Positive(info.stackCount) then
                    local id, count = info.itemID, info.stackCount
                    snapshot.items[id] = (snapshot.items[id] or 0) + count
                    local location = ItemLocation and FP.Call(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
                    local bound = location and FP.Call(C_Item and C_Item.IsBound, location)
                    if bound == false then
                        snapshot.transferable[id] = (snapshot.transferable[id] or 0) + count
                    end
                elseif info then snapshot.complete = false end
            end
        end
    end
    return snapshot
end

function FP.CaptureBags()
    local snapshot = FP.ReadContainers(FP.CarriedBagIDs())
    if snapshot and snapshot.complete then
        local _, character = FP.InventoryDB()
        character.sources.bags = snapshot
    end
    return snapshot
end

function FP.CaptureBank()
    if not FP.bankOpen then return end
    local db, character = FP.InventoryDB()
    local types = Enum and Enum.BankType
    if types and C_Bank and C_Bank.FetchPurchasedBankTabIDs then
        for _, kind in ipairs({"Character", "Account"}) do
            local bankType = types[kind]
            if bankType and FP.Call(C_Bank.CanViewBank, bankType) then
                local ids = FP.Call(C_Bank.FetchPurchasedBankTabIDs, bankType)
                if type(ids) == "table" then
                    local snapshot = FP.ReadContainers(ids)
                    if snapshot and snapshot.complete then
                        if kind == "Account" then db.shared = snapshot else character.sources.bank = snapshot end
                    end
                end
            end
        end
    else
        local ids = {BANK_CONTAINER or -1}
        for bag = (NUM_BAG_SLOTS or 4) + 1, (NUM_BAG_SLOTS or 4) + (NUM_BANKBAGSLOTS or 7) do ids[#ids + 1] = bag end
        local snapshot = FP.ReadContainers(ids)
        if snapshot and snapshot.complete then character.sources.bank = snapshot end
    end
end

-- Index receipt signatures/expiry seconds once per snapshot. Matching duplicate
-- invoices consumes distinct prior receipts without rescanning the whole history.
function FP.PruneMailReceipts(records)
    if not records then return end
    local kept, now = 0, time()
    for _, receipt in ipairs(records) do
        if not FP.Finite(receipt.expires) or receipt.expires > now then kept = kept + 1; records[kept] = receipt end
    end
    for index = #records, kept + 1, -1 do records[index] = nil end
end

function FP.MailReceiptMatcher(records)
    local signatures, used = {}, {}
    for index, receipt in ipairs(records) do
        if not receipt.removed and receipt.signature and FP.Finite(receipt.expires) and receipt.expires > time() then
            local byTime = signatures[receipt.signature] or {}; signatures[receipt.signature] = byTime
            local second = math.floor(receipt.expires)
            local bucket = byTime[second] or {next = 1}; byTime[second] = bucket
            bucket[#bucket + 1] = index
        end
    end
    local function match(signature, expires)
        local byTime = signatures[signature]
        if not byTime or not FP.Finite(expires) then return end
        local chosen, chosenBucket
        for second = math.floor(expires) - 3, math.floor(expires) + 3 do
            local bucket = byTime[second]
            if bucket then
                for offset = bucket.next, #bucket do
                    local index = bucket[offset]
                    if not used[index] and math.abs(records[index].expires - expires) <= 3 then
                        if not chosen or index < chosen then chosen, chosenBucket = index, bucket end
                        break
                    end
                end
            end
        end
        if chosen then
            used[chosen] = true
            while chosenBucket.next <= #chosenBucket and used[chosenBucket[chosenBucket.next]] do chosenBucket.next = chosenBucket.next + 1 end
            return records[chosen]
        end
    end
    return match, used
end

local function mailboxState()
    local _, character = FP.InventoryDB()
    local state = FP.mailCapture
    if not state or state.character ~= character then
        state = {character = character, revision = 0, texts = {}}
        FP.mailCapture = state
    end
    return state
end

local function inboxSnapshot()
    local loaded, total = FP.Call(GetInboxNumItems)
    if type(loaded) ~= "number" then return nil end
    return {items = {}, transferable = {}, at = time(), complete = loaded == (total or loaded),
        totalKnown = type(total) == "number", invoicesReady = true, mails = {}, expirations = {}, loaded = loaded, total = total}
end

local function readMail(index, snapshot, facts, texts)
    local _, stationery, sender, subject, money, cod, days, attachments, _, _, _, canReply = FP.Call(GetInboxHeaderInfo, index)
    local kind, name, player, bid, buyout, deposit, cut, delay, _, _, count = FP.Call(GetInboxInvoiceInfo, index)
    local mail = {index = index, sender = sender, stationery = stationery, subject = subject, money = money,
        cod = cod or 0, expires = days and math.floor(time() + days * 86400 + 0.5),
        kind = kind, name = name, player = player, bid = bid, buyout = buyout, deposit = deposit,
        cut = cut, delay = delay, count = count, items = {}, canReply = canReply}
    if not subject or not days then snapshot.complete = false end
    if not kind then
        -- Ready invoices need no body read. Reuse unchanged ordinary-mail
        -- metadata rather than repeatedly requesting its text on every update.
        local previous = texts[index]
        local isInvoice
        if previous and previous.getter == GetInboxText and previous.sender == sender and previous.subject == subject and
            previous.money == money and previous.cod == cod and previous.attachments == attachments and previous.expires and mail.expires and
            math.abs(previous.expires - mail.expires) <= 3 then isInvoice = previous.invoice
        else
            isInvoice = select(5, FP.Call(GetInboxText, index))
            if isInvoice ~= nil then texts[index] = {getter = GetInboxText, sender = sender, subject = subject, money = money,
                cod = cod, attachments = attachments, expires = mail.expires, invoice = isInvoice} end
        end
        if isInvoice then snapshot.invoicesReady = false end
    end
    local slots = (attachments == 0 or attachments == false) and 0 or (ATTACHMENTS_MAX_RECEIVE or 16)
    for slot = 1, slots do
        local itemName, id, _, quantity = FP.Call(GetInboxItem, index, slot)
        local link = (itemName or id) and FP.Call(GetInboxItemLink, index, slot)
        id = tonumber(id) or (link and tonumber(link:match("item:(%d+)")))
        if FP.Positive(id) and FP.Positive(quantity) then
            mail.items[#mail.items + 1] = {itemID = id, quantity = quantity, link = link}
            if mail.cod == 0 then
                snapshot.items[id] = (snapshot.items[id] or 0) + quantity
                if not facts[id] then facts[id] = FP.ItemFacts(link or id) end
                local bind = facts[id].bindType
                if bind == 0 or bind == 2 or bind == 3 then
                    snapshot.transferable[id] = (snapshot.transferable[id] or 0) + quantity
                end
                snapshot.expirations[#snapshot.expirations + 1] = {itemID = id, quantity = quantity,
                    at = mail.expires, transferable = bind == 0 or bind == 2 or bind == 3}
            end
        elseif itemName then snapshot.complete = false end
        -- Attachments can have holes after collection; stop by count, not slot.
        if type(attachments) == "number" and #mail.items >= attachments then break end
    end
    if (type(attachments) == "number" and #mail.items < attachments) or
        (attachments == true and #mail.items == 0) then snapshot.complete = false end
    snapshot.mails[#snapshot.mails + 1] = mail
end

function FP.ReadInbox(force)
    if (not FP.mailOpen and not force) or type(GetInboxNumItems) ~= "function" then return nil end
    local snapshot = inboxSnapshot()
    if not snapshot then return end
    local facts, texts = {}, mailboxState().texts
    for index = 1, snapshot.loaded do readMail(index, snapshot, facts, texts) end
    return snapshot
end

local function applyMail(snapshot, reconcileMissing)
    local state = mailboxState()
    state.last, state.job, state.due, state.confirmed = snapshot, nil, nil, nil
    state.cleanRevision = state.revision
    if FP.ObserveInvoices then FP.ObserveInvoices(snapshot.mails, reconcileMissing and snapshot.complete) end
    if FP.ObserveMailboxGold then FP.ObserveMailboxGold(snapshot, reconcileMissing) end
    local stock = {}
    for _, field in ipairs({"items", "transferable", "at", "complete", "totalKnown", "invoicesReady", "expirations"}) do
        stock[field] = snapshot[field]
    end
    -- Keep session invoice data out of SavedVariables; preserve partial stock as a lower bound.
    state.character.sources.mail = stock
    if FP.ReconcileIncomingMail then FP.ReconcileIncomingMail(snapshot) end
    FP.refreshPending = true
end

function FP.CaptureMail(force, reconcileMissing)
    local snapshot = FP.ReadInbox(force)
    if not snapshot then return end
    applyMail(snapshot, reconcileMissing)
    return snapshot
end

function FP.MailboxPending()
    local state = FP.mailCapture
    return FP.mailOpen and state ~= nil and (state.job ~= nil or state.due ~= nil)
end

function FP.QueueMailCapture(reconcileMissing)
    if not FP.mailOpen then return end
    local state = mailboxState()
    state.revision = state.revision + 1
    state.confirmed = state.confirmed or reconcileMissing == true
    state.job = nil -- Inbox indices may have shifted. Never commit a mixed snapshot.
    state.due = state.due or GetTime() + 0.1
end

function FP.MailboxTick()
    local state = FP.mailCapture
    if not FP.mailOpen or not state or (not state.job and not state.due) then return end
    if state ~= mailboxState() then return end
    if not state.job then
        if GetTime() < state.due then return end
        local snapshot = inboxSnapshot()
        if not snapshot then state.due = GetTime() + 1; return end
        state.job, state.due = {snapshot = snapshot, index = 1, facts = {}}, nil
    end
    local job, read = state.job, 0
    local started = debugprofilestop and debugprofilestop()
    while job.index <= job.snapshot.loaded and read < 4 do
        readMail(job.index, job.snapshot, job.facts, state.texts)
        if state.job ~= job then return end -- An API read can dispatch an inbox update.
        job.index, read = job.index + 1, read + 1
        if started and debugprofilestop() - started >= 2 then break end
    end
    if job.index <= job.snapshot.loaded then return end
    local loaded, total = FP.Call(GetInboxNumItems)
    if loaded ~= job.snapshot.loaded or total ~= job.snapshot.total then FP.QueueMailCapture(state.confirmed); return end
    job.snapshot.at = time()
    applyMail(job.snapshot, state.confirmed)
end

function FP.MailboxHooks()
    FP.mailCollectionHooks = FP.mailCollectionHooks or {}
    for _, name in ipairs({"TakeInboxItem", "TakeInboxMoney", "AutoLootMailItem"}) do
        if type(_G[name]) == "function" and FP.mailCollectionHooks[name] ~= _G[name] then
            hooksecurefunc(_G, name, function()
                local state = mailboxState()
                local loaded, total = FP.Call(GetInboxNumItems)
                -- Collection is asynchronous. Preserve any not-yet-read receipts
                -- before the server removes them, even before our MAIL_SHOW handler.
                if not FP.mailOpen or not state.last or state.cleanRevision ~= state.revision or
                    state.last.loaded ~= loaded or state.last.total ~= total then FP.CaptureMail(true) end
                FP.QueueMailCapture()
            end)
            FP.mailCollectionHooks[name] = _G[name]
        end
    end
end

function FP.InventoryAvailability(id, includeCached)
    if includeCached == nil then includeCached = FP.db.settings.useStoredInventory ~= false end
    local result = {bags = FP.BagCount(id), bank = 0, mail = 0, alts = 0, shared = 0, incoming = 0, sources = {}}
    local db, character = FP.InventoryDB()
    local function add(name, location, snapshot, transferable, bucket)
        if not snapshot then return end
        local quantity = (transferable and snapshot.transferable or snapshot.items)[id] or 0
        for _, expiry in ipairs(snapshot.expirations or {}) do
            if expiry.itemID == id and expiry.at and expiry.at <= time() and (not transferable or expiry.transferable) then
                quantity = math.max(0, quantity - expiry.quantity)
            end
        end
        if quantity > 0 then
            result.sources[#result.sources + 1] = {name = name, location = location, quantity = quantity,
                at = snapshot.at, complete = snapshot.complete}
            result[bucket] = result[bucket] + quantity
        end
    end
    for _, location in ipairs({"bank", "mail"}) do add(character.name, location, character.sources[location], false, location) end
    if FP.IncomingPurchase then
        local quantity, at = FP.IncomingPurchase(id, character)
        result.incoming = quantity
        if quantity > 0 then result.sources[#result.sources + 1] = {name = character.name,
            location = "AH purchase / collect mail", quantity = quantity, at = at, complete = true} end
    end
    add("Shared", "bank", db.shared, false, "shared")
    for key, alt in pairs(db.characters) do
        if key ~= FP.CharacterKey() then
            for location, snapshot in pairs(alt.sources) do add(alt.name, location, snapshot, true, "alts") end
            local bind = FP.ItemFacts(id).bindType
            if FP.IncomingPurchase and (bind == 0 or bind == 2 or bind == 3) then
                local quantity, at = FP.IncomingPurchase(id, alt)
                if quantity > 0 then
                    result.alts = result.alts + quantity
                    result.sources[#result.sources + 1] = {name = alt.name, location = "AH purchase / collect mail",
                        quantity = quantity, at = at, complete = true}
                end
            end
        end
    end
    result.stored = result.bank + result.mail + result.alts + result.shared
    result.total = result.bags + result.incoming + (includeCached and result.stored or 0)
    return result
end

function FP.StockCount(id) return FP.InventoryAvailability(id).total end

function FP.PersonalStock()
    local _, character = FP.InventoryDB()
    local totals = {}
    for _, source in pairs(character.sources) do
        for id, count in pairs(source.items) do totals[id] = (totals[id] or 0) + count end
        for _, expiry in ipairs(source.expirations or {}) do
            if expiry.at and expiry.at <= time() then totals[expiry.itemID] = math.max(0, (totals[expiry.itemID] or 0) - expiry.quantity) end
        end
    end
    return totals
end

function FP.StockTimestamp(at)
    if not at then return "not checked" end
    local age = math.max(0, time() - at)
    return (FP.Call(date or os.date, "%d %b %H:%M", at) or tostring(at)) ..
        string.format(" (%.1fh ago)", age / 3600)
end

function FP.StockDescription(id)
    local stock, lines = FP.InventoryAvailability(id), {}
    lines[1] = "Bags: " .. stock.bags .. "; stored: " .. stock.stored .. " (last seen); incoming purchases: " .. stock.incoming
    for _, source in ipairs(stock.sources) do
        lines[#lines + 1] = source.name .. " / " .. source.location .. ": " .. source.quantity .. " / " ..
            FP.StockTimestamp(source.at) .. (source.complete and "" or " / partial")
    end
    return table.concat(lines, "\n")
end

function FP.InventoryEvent(event)
    if event == "BANKFRAME_OPENED" then FP.bankOpen = true
    elseif event == "BANKFRAME_CLOSED" then FP.bankOpen = false
    elseif event == "MAIL_SHOW" then
        FP.mailOpen = true
        mailboxState().texts = {} -- A new visit can contain different mail at the same indices.
    elseif event == "MAIL_CLOSED" then
        local state = FP.mailCapture
        if FP.MailboxPending() and state then
            local mail = state.character.sources.mail
            if mail then mail.stale = true end
            if state.character.mailGold then state.character.mailGold.stale = true end
        end
        if state then state.job, state.due, state.confirmed = nil, nil, nil end
        FP.mailOpen = false
    end
    if event == "MAIL_SHOW" or event == "MAIL_INBOX_UPDATE" or event == "MAIL_SUCCESS" or
        (event == "PLAYER_MONEY" and FP.mailOpen) or (event == "BAG_UPDATE_DELAYED" and FP.mailOpen) then
        FP.QueueMailCapture(event == "MAIL_INBOX_UPDATE" or event == "MAIL_SUCCESS")
    end
    if event == "PLAYER_LOGIN" or event == "BAG_UPDATE_DELAYED" or event == "PLAYER_LOGOUT" or
        event == "BANKFRAME_OPENED" or event == "PLAYERBANKSLOTS_CHANGED" or event == "BANK_TABS_CHANGED" then
        FP.CaptureBank(); FP.CaptureBags()
        if event == "PLAYER_LOGOUT" and FP.mailOpen then FP.CaptureMail() end
    end
end
