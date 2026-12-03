local _, FP = ...

function FP.GatheringDB()
    local market = FP.AccountMarket()
    market.gathering = market.gathering or {sessions = {}, active = {}, nextID = 1}
    return market.gathering
end

function FP.GatheringSession()
    local db = FP.GatheringDB()
    return db.sessions[db.active[FP.CharacterKey()]]
end

function FP.GatheringSessions()
    local rows = {}
    for _, session in pairs(FP.GatheringDB().sessions) do rows[#rows + 1] = session end
    table.sort(rows, function(a, b) return a.started > b.started or (a.started == b.started and a.id > b.id) end)
    return rows
end

function FP.GatheringClock()
    local session, now = FP.GatheringSession(), GetTime()
    if session and session.running and FP.gatherClock then session.elapsed = session.elapsed + math.max(0, now - FP.gatherClock) end
    FP.gatherClock = now
end

function FP.StartGathering()
    if FP.GatheringSession() then return false end
    FP.CaptureBags(); FP.LedgerReconcile()
    local db = FP.GatheringDB()
    local id = FP.CharacterKey() .. ":" .. db.nextID; db.nextID = db.nextID + 1
    local session = {id = id, owner = FP.CharacterKey(), name = FP.Call(GetRealZoneText) or "Gathering",
        started = time(), elapsed = 0, running = true, items = {}, netSales = 0, fees = 0, unknownFees = 0}
    db.sessions[id], db.active[session.owner] = session, id
    FP.gatherClock = GetTime(); FP.Refresh()
    return session
end

function FP.PauseGathering()
    FP.GatheringClock()
    FP.ConfirmGatheredLoot()
    local session = FP.GatheringSession()
    if session then session.running = not session.running end
    FP.gatherLoot = nil; FP.Refresh()
end

function FP.StopGathering()
    FP.GatheringClock(); FP.ConfirmGatheredLoot()
    local session = FP.GatheringSession()
    if session then session.running, session.ended = false, time() end
    FP.GatheringDB().active[FP.CharacterKey()] = nil; FP.gatherLoot = nil; FP.Refresh()
end

function FP.RecordGathered(id, quantity, session)
    session = session or FP.GatheringSession()
    if not session or not session.running or not FP.Positive(quantity) then return end
    local row = session.items[id] or {quantity = 0, sold = 0, netSales = 0}
    row.quantity = row.quantity + quantity; session.items[id] = row
    FP.LedgerAddGathered(id, quantity, session.id)
end

function FP.RecordGatheringSale(id, quantity, net, parts, fee)
    if not FP.Positive(quantity) then return end
    for _, part in ipairs(parts or {}) do
        local session = part.gatherSession and FP.GatheringDB().sessions[part.gatherSession]
        local row = session and session.items[id]
        if row then
            if fee then
                if net == nil then session.unknownFees = session.unknownFees + 1
                else session.fees = session.fees + net * part.quantity / quantity end
            else
                local proceeds = net * part.quantity / quantity
                row.sold, row.netSales = row.sold + part.quantity, row.netSales + proceeds
                session.netSales = session.netSales + proceeds
            end
        end
    end
end

function FP.GatheringValue(session)
    local result = {value = 0, unknown = 0, old = 0, rows = {}}
    for id, collected in pairs(session and session.items or {}) do
        local price, facts = FP.GetPrice(id, nil, "output"), FP.ItemFacts(id)
        local vendor = facts.sellPrice
        -- Loot is counted by item ID; equipment suffixes cannot safely share one quote.
        local auctionable = (facts.bindType == 0 or facts.bindType == 2 or facts.bindType == 3) and facts.classID ~= 2 and facts.classID ~= 4
        local ah = auctionable and price and not price.stale and price.unit * (1 - FP.db.settings.cut)
        local value = ah and math.max(ah, vendor or 0) or vendor
        if price and price.stale then result.old = result.old + 1 end
        if value then result.value = result.value + collected.quantity * value else result.unknown = result.unknown + 1 end
        result.rows[#result.rows + 1] = {itemID = id, quantity = collected.quantity, sold = collected.sold,
            value = value and value * collected.quantity, netSales = collected.netSales, age = price and price.age}
    end
    table.sort(result.rows, function(a, b) return a.itemID < b.itemID end)
    if session and session.elapsed > 0 then result.perHour = result.value * 3600 / session.elapsed end
    return result
end

function FP.ConfirmGatheredLoot()
    local pending, session = FP.gatherLoot, FP.GatheringSession()
    if not pending or not session or not session.running then return end
    for id, row in pairs(pending.items) do
        local received = math.min(row.cleared, math.max(0, FP.BagCount(id) - row.before))
        local quantity = received - row.recorded
        if quantity > 0 then FP.RecordGathered(id, quantity, session); row.recorded = received end
    end
    if pending.closed and GetTime() >= pending.closed + 2 then FP.gatherLoot = nil end
end

function FP.GatheringEvent(event, slot)
    if event == "PLAYER_LOGIN" then
        local session = FP.GatheringSession(); if session then session.running = false end
        FP.gatherClock, FP.gatherLoot = GetTime(), nil
    elseif event == "PLAYER_LOGOUT" then
        FP.GatheringClock(); FP.ConfirmGatheredLoot()
        local session = FP.GatheringSession(); if session then session.running = false end
    elseif event == "LOOT_READY" or event == "LOOT_OPENED" then
        local session = FP.GatheringSession()
        if not session or not session.running or (FP.gatherLoot and not FP.gatherLoot.closed) then return end
        FP.ConfirmGatheredLoot()
        local pending = {items = {}, slots = {}, at = GetTime()}
        for i = 1, FP.Call(GetNumLootItems) or 0 do
            local id = tonumber((FP.Call(GetLootSlotLink, i) or ""):match("item:(%d+)"))
            local _, _, quantity = FP.Call(GetLootSlotInfo, i)
            if id and FP.Positive(quantity) then
                pending.items[id] = pending.items[id] or {before = FP.BagCount(id), cleared = 0, recorded = 0}
                pending.slots[i] = {itemID = id, quantity = quantity}
            end
        end
        FP.gatherLoot = next(pending.slots) and pending or nil
    elseif event == "LOOT_SLOT_CLEARED" then
        local pending = FP.gatherLoot
        local item = pending and pending.slots[slot]
        if item then
            pending.items[item.itemID].cleared = pending.items[item.itemID].cleared + item.quantity
            pending.slots[slot] = nil; FP.ConfirmGatheredLoot()
        end
    elseif event == "LOOT_CLOSED" then
        if FP.gatherLoot then FP.gatherLoot.closed = GetTime(); FP.ConfirmGatheredLoot() end
    elseif event == "BAG_UPDATE_DELAYED" then FP.ConfirmGatheredLoot()
    elseif event == "MAIL_SHOW" or event == "MERCHANT_SHOW" or event == "TRADE_SHOW" or event == "TRADE_SKILL_CRAFT_BEGIN" then
        -- Simultaneous stock changes cannot safely be attributed to gathering.
        FP.ConfirmGatheredLoot(); FP.gatherLoot = nil
    end
end

function FP.GatheringTick()
    FP.GatheringClock(); FP.ConfirmGatheredLoot()
    if FP.gatherLoot and GetTime() - FP.gatherLoot.at > 300 then FP.gatherLoot = nil end
end
