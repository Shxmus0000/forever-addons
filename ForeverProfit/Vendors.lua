local _, FP = ...
local catalogIndex, indexedCatalog, worldCache = {}, nil, {}

local function finite(n) return type(n) == "number" and n == n and math.abs(n) < math.huge end
local function positionValid(p)
    return p and FP.Positive(p.mapID) and finite(p.x) and finite(p.y) and
        p.x >= 0 and p.x <= 1 and p.y >= 0 and p.y <= 1 and (p.x ~= 0 or p.y ~= 0)
end

function FP.VendorLocations()
    local market = FP.AccountMarket()
    market.vendorLocations = market.vendorLocations or {}
    return market.vendorLocations
end

local function playerPosition()
    local mapID = FP.Call(C_Map and C_Map.GetBestMapForUnit, "player")
    local pos = mapID and FP.Call(C_Map and C_Map.GetPlayerMapPosition, mapID, "player")
    local p = pos and {mapID = mapID, x = pos.x, y = pos.y}
    return positionValid(p) and p or nil
end

local function npcID()
    -- The merchant unit is the actual interaction, not the player's target.
    local guid = FP.Call(UnitGUID, "npc")
    -- A successful API call can still return a secret string. It cannot be parsed.
    if (issecretvalue and issecretvalue(guid)) or type(guid) ~= "string" then return end
    return tonumber(guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-"))
end

function FP.ObserveVendorLocation(stock, complete)
    local id = npcID()
    if not id or not next(stock) then return end
    local pos = playerPosition()
    local db = FP.VendorLocations()
    local row = db[id] or {locations = {}, observers = {}}
    db[id] = row
    local name = FP.Call(UnitName, "npc")
    if issecretvalue and issecretvalue(name) then name = nil end
    row.name = type(name) == "string" and name or row.name or ("Vendor " .. id)
    if pos then
        -- Public map APIs expose player/party positions, not the merchant's.
        -- Record the interaction location and label it approximate.
        pos.at = time(); row.locations[pos.mapID] = pos
    end
    row.observers[FP.CharacterKey()] = {at = time(), items = stock, complete = complete}
    return id
end

local function fresh(at)
    return type(at) == "number" and time() >= at and time() - at <= FP.db.settings.maxAge
end

local function indexCatalog()
    if indexedCatalog == FP.vendorCatalog then return end
    indexedCatalog, catalogIndex, worldCache = FP.vendorCatalog, {}, {}
    for id, vendor in pairs(FP.vendorCatalog or {}) do
        for _, itemID in ipairs(vendor[4]) do
            catalogIndex[itemID] = catalogIndex[itemID] or {}
            catalogIndex[itemID][id] = true
        end
    end
end

local function worldPosition(p, cache)
    if not positionValid(p) then return end
    local key = p.mapID .. ":" .. p.x .. ":" .. p.y
    if cache and worldCache[key] then return unpack(worldCache[key]) end
    local vector = FP.Call(CreateVector2D, p.x, p.y)
    local world, point
    if vector then world, point = FP.Call(C_Map and C_Map.GetWorldPosFromMapPos, p.mapID, vector) end
    if world ~= nil and point and finite(point.x) and finite(point.y) then
        if cache then worldCache[key] = {world, point.x, point.y} end
        return world, point.x, point.y
    end
end

local function stockAt(id, itemID, observation)
    local current = observation and observation.observers[FP.CharacterKey()]
    local item = current and current.items[itemID]
    if current and fresh(current.at) then
        -- A complete current-character visit can disprove a reference entry.
        if item then
            if not item.gold or not item.purchasable or item.available == 0 then return false end
            return true, current.at, item.available, item.unit
        elseif current.complete then return false end
    end
    if item and item.gold and item.purchasable and item.available ~= 0 then
        return true, current.at, item.available, item.unit
    end
    if catalogIndex[itemID] and catalogIndex[itemID][id] then return true end
    -- An alt's visit supplies a stock reference, not this character's discount
    -- or reputation access. Never share its purchase quote into GetPrice.
    for _, seen in pairs(observation and observation.observers or {}) do
        local supply = seen.items[itemID]
        if supply and supply.gold and supply.purchasable and supply.available ~= 0 then return true end
    end
    return false
end

local function rank(a, b)
    if a.distanceRank ~= b.distanceRank then return a.distanceRank < b.distanceRank end
    -- Quantized distance has transitive ties; pairwise epsilon comparisons can
    -- make the chosen nearby vendor depend on table iteration order.
    local left, right = math.floor(a.distance or math.huge), math.floor(b.distance or math.huge)
    if left ~= right then return left < right end
    if #a.items ~= #b.items then return #a.items > #b.items end
    if a.approximate ~= b.approximate then return not a.approximate end
    if a.npcID ~= b.npcID then return a.npcID < b.npcID end
    return a.key < b.key
end

function FP.FindMaterialVendor(rows)
    indexCatalog()
    local needs, candidates, db = {}, {}, FP.VendorLocations()
    local faction = FP.Call(UnitFactionGroup, "player")
    local side = faction == "Alliance" and "A" or faction == "Horde" and "H" or nil
    for _, row in ipairs(rows or {}) do
        if row.missing > 0 and row.price and row.price.source == "Vendor" and not row.price.stale then
            needs[#needs + 1] = row
            for id in pairs(catalogIndex[row.itemID] or {}) do candidates[id] = true end
        end
    end
    if #needs == 0 then return end
    for id, vendor in pairs(db) do
        for _, need in ipairs(needs) do
            for _, seen in pairs(vendor.observers) do
                if seen.items[need.itemID] then candidates[id] = true; break end
            end
        end
    end
    local player, best = playerPosition()
    local playerWorld, px, py = worldPosition(player)
    for id in pairs(candidates) do
        local reference, observed = FP.vendorCatalog[id], db[id]
        local friendly = reference and side and reference[2]:find(side, 1, true)
        if friendly or (observed and (not reference or not side)) then
            local items = {}
            for _, need in ipairs(needs) do
                local has, at, available, unit = stockAt(id, need.itemID, observed)
                if has then items[#items + 1] = {itemID = need.itemID, quantity = need.missing,
                    at = at, available = available, unit = unit} end
            end
            if #items > 0 then
                local positions = {}
                for _, p in ipairs(reference and reference[3] or {}) do
                    positions[#positions + 1] = {mapID = p[1], x = p[2], y = p[3]}
                end
                for _, p in pairs(observed and observed.locations or {}) do
                    if fresh(p.at) or not reference then
                        positions[#positions + 1] = {mapID = p.mapID, x = p.x, y = p.y, at = p.at, approximate = true}
                    end
                end
                for _, p in ipairs(positions) do
                    local info = FP.Call(C_Map and C_Map.GetMapInfo, p.mapID)
                    -- Do not send players into instance floors from an outdoor
                    -- supply run, or compare unrelated normalized coordinates.
                    local dungeon = Enum and Enum.UIMapType and Enum.UIMapType.Dungeon or 4
                    if positionValid(p) and (not info or info.mapType ~= dungeon) then
                        local world, x, y = worldPosition(p, not p.approximate)
                        local distance = playerWorld ~= nil and playerWorld == world and math.sqrt((px-x)^2 + (py-y)^2) or nil
                        p.distance = distance
                        p.distanceRank = distance and 0 or (player and player.mapID == p.mapID and 1 or 2)
                        p.npcID, p.name, p.items = id, observed and observed.name or reference[1], items
                        p.zone = info and info.name or ("Map " .. p.mapID)
                        p.moving = reference and reference[5]
                        p.key = id .. ":" .. p.mapID .. ":" .. p.x .. ":" .. p.y
                        if not best or rank(p, best) then best = p end
                    end
                end
            end
        end
    end
    return best
end

function FP.VendorDirections(vendor)
    local distance = vendor.distance and (" / ~" .. math.floor(vendor.distance + 0.5) .. " yd straight line") or " / distance unavailable"
    local lines = {vendor.name, string.format("%s (%.1f, %.1f)%s", vendor.zone, vendor.x*100, vendor.y*100, distance)}
    local at, allObserved = nil, true
    for i, item in ipairs(vendor.items) do
        if item.at and item.at <= time() then at = math.min(at or item.at, item.at) else allObserved = false end
        if i <= 5 then
            local note = ""
            if item.available and item.available >= 0 then note = " (limited stock; recheck availability)" end
            lines[#lines + 1] = FP.ItemLabel(item.itemID, item.quantity .. "x " .. FP.ItemName(item.itemID)) .. note
        end
    end
    if #vendor.items > 5 then lines[#lines+1] = "+ " .. (#vendor.items-5) .. " more supplies in Shopping." end
    lines[#lines + 1] = allObserved and at and ("Stock seen " .. math.floor((time()-at)/60) .. " min ago; check current stock and price.") or
        "Catalog stock; check current availability and price."
    if vendor.approximate then lines[#lines+1] = "Approximate location from a merchant visit." end
    if vendor.moving then lines[#lines+1] = "This vendor can move; marker is a known location." end
    return table.concat(lines, "\n")
end

function FP.CanShowVendorMap(vendor)
    return (positionValid(vendor) and C_Map and type(C_Map.OpenWorldMap) == "function") == true
end

function FP.ShowVendorOnMap(vendor)
    if FP.Call(InCombatLockdown) then return false, "Open vendor directions after combat." end
    if not positionValid(vendor) then return false, "No reliable vendor location is available yet." end
    local point = FP.Call(UiMapPoint and UiMapPoint.CreateFromCoordinates, vendor.mapID, vendor.x, vendor.y)
    local marked = point and FP.Call(C_Map and C_Map.CanSetUserWaypointOnMap, vendor.mapID) and
        FP.Call(C_Map and C_Map.SetUserWaypoint, point)
    FP.Call(C_Map and C_Map.OpenWorldMap, vendor.mapID)
    if not marked then return false, "Map marker unavailable here. Use the vendor's displayed map coordinates." end
    FP.Call(C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint, true)
    local items = {}
    for _, item in ipairs(vendor.items) do items[item.itemID] = true end
    FP.db.vendorWaypoint = {mapID = vendor.mapID, x = vendor.x, y = vendor.y, items = items}
    return true, "Marked " .. vendor.name .. " on the map. Buy using the merchant's normal controls."
end

function FP.CleanupVendorWaypoint(list)
    local saved = FP.db.vendorWaypoint
    if not saved then return end
    local point = FP.Call(C_Map and C_Map.GetUserWaypoint)
    local same = point and point.position and point.uiMapID == saved.mapID and
        math.abs(point.position.x-saved.x) < 0.00001 and math.abs(point.position.y-saved.y) < 0.00001
    if not same then FP.db.vendorWaypoint = nil; return end
    for _, row in ipairs(list.rows) do
        if row.missing > 0 and saved.items[row.itemID] then return end
    end
    -- Clear only our exact marker, never a waypoint subsequently placed by the
    -- player or another addon. Opening the map does not complete shopping.
    FP.Call(C_Map and C_Map.ClearUserWaypoint)
    FP.db.vendorWaypoint = nil
end
