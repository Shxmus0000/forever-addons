local _, P = ...

-- Forever Profit 0.38 stores the private and shared observations under this
-- same market key. Read the tables in place so new scans appear while playing.
function P.Market()
    local db = ForeverProfitDB
    local key = table.concat({tostring(GetCurrentRegion() or "unknown"),
        tostring(GetRealmName() or "unknown"), tostring(UnitFactionGroup("player") or "unknown")}, ":")
    local account = ForeverProfitAccountDB and ForeverProfitAccountDB.markets
    local shared = account and account[key] and account[key].planning
    return {key = key, own = db and db.markets and db.markets[key], shared = shared,
        maxAge = db and db.settings and db.settings.maxAge or 21600, now = time()}
end

local function timestamp(quote)
    return quote and math.max(quote.at or 0, quote.invalidatedAt or 0) or 0
end

local function observation(market, identity)
    local own = market.own and market.own.quotes and market.own.quotes[identity]
    local shared = market.shared and market.shared.quotes and market.shared.quotes[identity]
    if shared and (shared.complete or shared.invalidatedAt) and
        (not own or timestamp(shared) > timestamp(own) or
            (shared.invalidatedAt and timestamp(shared) == timestamp(own))) then
        return shared
    end
    return own
end

local function lookup(market, id)
    local base = observation(market, id .. ":0:0:0")
    local entry = market.shared and market.shared.auctionKeys and market.shared.auctionKeys[id]
    local key = entry and not entry.inferred and entry.key
    if not key then key = market.own and market.own.itemKeys and market.own.itemKeys[id] end
    if not key or key.itemID ~= id or (key.itemSuffix or 0) ~= 0 or
        (key.battlePetSpeciesID or 0) ~= 0 or (key.itemLevel or 0) == 0 then return base end
    local exact = observation(market, id .. ":" .. key.itemLevel .. ":0:0")
    if base and base.commodity and (not exact or timestamp(base) >= timestamp(exact)) then return base end
    return exact
end

function P.Price(market, id, amount)
    if amount == 0 then return 0 end
    local book = P.vendorBooks[id]
    if book then return book.cost * amount, "Vendor base price" end
    if not market.own and not market.shared then return nil, "No Forever Profit market" end
    local quote = lookup(market, id)
    if not quote then return nil, "Needs AH scan" end
    if quote.invalidatedAt or not quote.complete then return nil, "Incomplete scan" end
    if not quote.at or market.now < quote.at or market.now - quote.at > market.maxAge then
        return nil, "Expired AH scan"
    end
    local cost, left = 0, amount
    for _, level in ipairs(quote.levels or {}) do
        if type(level.unit) ~= "number" or level.unit <= 0 or type(level.quantity) ~= "number" or level.quantity <= 0 then
            return nil, "Incomplete scan"
        end
        local take = math.min(left, level.quantity)
        cost, left = cost + take * level.unit, left - take
        if left == 0 then return math.ceil(cost), "Forever Profit AH" end
    end
    return nil, string.format("Only %d/%d priced", amount - left, amount)
end

function P.Money(copper)
    local g = math.floor(copper / 10000)
    local s, c = math.floor(copper / 100) % 100, copper % 100
    if g > 0 then return string.format("%dg %02ds %02dc", g, s, c) end
    if s > 0 then return string.format("%ds %02dc", s, c) end
    return c .. "c"
end
