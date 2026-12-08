local _, F = ...
local UI = F.SuiteUI
local events = CreateFrame("Frame")
local timer = CreateFrame("Frame", "ForeverFlightbookTimer", UIParent, "BackdropTemplate")
timer:SetPoint("TOP", UIParent, "TOP", 0, -115)
timer:SetSize(292, 58)
UI.surface(timer, "panel")
UI.icon(timer, UI.logo, 30, 12, -14)
local destination = timer:CreateFontString(nil, "OVERLAY", "GameFontNormal")
destination:SetPoint("TOPLEFT", 52, -10)
destination:SetPoint("RIGHT", timer, "RIGHT", -8, 0)
destination:SetJustifyH("LEFT")
local countdown = timer:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
countdown:SetPoint("BOTTOMLEFT", 52, 11)
timer:Hide()

local routes, trip, unconfirmed, mapOpen
local function public(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function number(v)
    v = public(v)
    if type(v) == "number" and v == v and math.abs(v) < math.huge then return v end
end

local function duration(seconds)
    return ("%dm %02ds"):format(math.floor(seconds / 60), seconds % 60)
end

local function learned(key)
    local n = number(ForeverFlightbookDB[key])
    if n and n >= 1 and n <= 7200 then return n end
end

local function currentMap()
    if FlightMapFrame and FlightMapFrame:IsShown() then return number(FlightMapFrame:GetMapID()) end
    return GetTaxiMapID and number(GetTaxiMapID())
end

local function snapshot()
    local bySlot, options = {}, {}
    local map = currentMap()
    if map and map > 0 and C_TaxiMap and C_TaxiMap.GetAllTaxiNodes then
        for _, node in ipairs(C_TaxiMap.GetAllTaxiNodes(map) or {}) do
            if not node.isMapLayerTransition and number(node.slotIndex) and number(node.nodeID) then
                bySlot[node.slotIndex] = {id=tostring(node.nodeID), position=node.position, map=map}
            end
        end
    end
    local count = NumTaxiNodes and number(NumTaxiNodes()) or 0
    local origin
    for i = 1, count do
        local name = public(TaxiNodeName(i))
        if type(name) == "string" and name ~= "" then
            local node = bySlot[i]
            if not node then
                -- Legacy maps expose stable names and map coordinates, but their slot numbers can change.
                local x, y = TaxiNodePosition(i)
                if number(x) and number(y) then
                    node = {id=("%s@%.5f,%.5f"):format(name, x, y)}
                    bySlot[i] = node
                end
            end
            if node then
                node.name, node.state = name, public(TaxiNodeGetType(i))
                if node.state == "CURRENT" then origin = node end
            end
        end
    end
    if origin then
        for slot, last in pairs(bySlot) do
            if last.state == "REACHABLE" then
                local path, previous = {origin.id}, origin
                local hops = number(GetNumRoutes(slot)) or 0
                for hop = 1, hops do
                    local start = bySlot[TaxiGetNodeSlot(slot, hop, true)]
                    local finish = bySlot[TaxiGetNodeSlot(slot, hop, false)]
                    if not finish or start ~= previous then break end
                    path[#path + 1], previous = finish.id, finish
                end
                if hops == 0 and TaxiIsDirectFlight and TaxiIsDirectFlight(slot) then
                    path[2], previous = last.id, last
                end
                if previous == last and #path == math.max(1, hops) + 1 then
                    options[slot] = {key=table.concat(path, ">"), target=last}
                end
            end
        end
    end
    routes = options
    if unconfirmed and origin then
        if origin.id == unconfirmed.id and GetTime() <= unconfirmed.expires then
            ForeverFlightbookDB[unconfirmed.key] = unconfirmed.seconds
        end
        unconfirmed = nil
    end
end

local function nearPosition(map, position)
    local player = C_Map.GetPlayerMapPosition(map, "player")
    if not player then return nil end
    local map1, a = C_Map.GetWorldPosFromMapPos(map, position)
    local map2, b = C_Map.GetWorldPosFromMapPos(map, player)
    if not a or not b or not number(map1) or not number(map2) then return nil end
    local x, y = a:GetXY()
    local px, py = b:GetXY()
    if not number(x) or not number(y) or not number(px) or not number(py) then return nil end
    return map1 == map2 and (x - px)^2 + (y - py)^2 <= 100^2
end

local function atDestination(node)
    if not C_Map or not C_Map.GetWorldPosFromMapPos then return nil end
    if node.position then
        local close = nearPosition(node.map, node.position)
        if close ~= nil then return close end
    end
    -- A classic taxi map may have no geographical coordinates. The landing zone's
    -- world map can still locate its flight master without reopening the taxi map.
    local map = C_Map.GetBestMapForUnit and public(C_Map.GetBestMapForUnit("player"))
    if map and C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap then
        for _, stop in ipairs(C_TaxiMap.GetTaxiNodesForMap(map) or {}) do
            if stop.position and (tostring(stop.nodeID) == node.id or public(stop.name) == node.name) then
                return nearPosition(map, stop.position)
            end
        end
    end
end

local function stop()
    events:SetScript("OnUpdate", nil)
    timer:Hide()
    trip = nil
end

local function tick()
    local now = GetTime()
    local flying = UnitOnTaxi("player")
    if issecretvalue and issecretvalue(flying) then stop(); return end
    if not trip.started then
        if not flying then
            if now >= trip.expires then stop() end
            return
        end
        trip.started = now
        destination:SetText(trip.target.name)
        timer:Show()
    end
    local elapsed = math.floor(now - trip.started + .5)
    if elapsed > 7200 then stop(); return end
    if not flying then
        if elapsed > 0 then
            local arrived = atDestination(trip.target)
            if arrived then
                ForeverFlightbookDB[trip.key] = elapsed
            elseif arrived == nil then
                -- When the map can't place the player, the destination master can confirm the landing.
                unconfirmed = {id=trip.target.id, key=trip.key, seconds=elapsed, expires=now+120}
            end
        end
        stop()
    elseif elapsed ~= trip.displayed then
        trip.displayed = elapsed
        local estimate = learned(trip.key)
        if not estimate then countdown:SetText("Timing this trip")
        elseif elapsed >= estimate then countdown:SetText("Arriving soon")
        else countdown:SetText("About " .. duration(estimate - elapsed) .. " remaining") end
    end
end

local function selected(slot)
    local route = routes and routes[slot]
    if trip or not route then return end
    trip = {key=route.key, target=route.target, expires=GetTime()+12}
    unconfirmed = nil
    local since = 0
    events:SetScript("OnUpdate", function(_, dt)
        since = since + dt
        if since >= .2 then since = 0; tick() end
    end)
    tick()
end

local tooltipBusy, lastOwner, lastLines
local function tooltip(tip)
    if not mapOpen or tooltipBusy or not routes or (tip.IsForbidden and tip:IsForbidden()) then return end
    local owner = tip:GetOwner()
    if not owner or (owner.IsForbidden and owner:IsForbidden()) then return end
    local pin = owner.taxiNodeData
    local slot
    if pin and not pin.isMapLayerTransition then
        slot = pin.slotIndex
        if not routes[slot] or routes[slot].target.id ~= tostring(pin.nodeID) then snapshot() end
    elseif owner.GetID then
        local id = number(owner:GetID())
        if id and owner == _G["TaxiButton"..id] then slot = id end
    end
    local route = routes[slot]
    if not route or (owner == lastOwner and tip:NumLines() == lastLines) then return end
    local n = learned(route.key)
    UI.tooltipBody(tip, n and ("Last ride took "..duration(n)..".") or "No completed ride yet.", "heading")
    lastOwner, lastLines = owner, tip:NumLines()
    tooltipBusy = true
    tip:Show()
    tooltipBusy = false
end

for _, event in ipairs({"PLAYER_LOGIN","TAXIMAP_OPENED","TAXIMAP_CLOSED","PLAYER_LEAVING_WORLD","PLAYER_DEAD"}) do
    events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        if type(ForeverFlightbookDB) ~= "table" then ForeverFlightbookDB = {} end
        if TakeTaxiNode then hooksecurefunc("TakeTaxiNode", selected) end
        if TaxiRequestEarlyLanding then hooksecurefunc("TaxiRequestEarlyLanding", stop) end
        if GameTooltip and GameTooltip.HookScript and GameTooltip.NumLines then
            hooksecurefunc(GameTooltip, "Show", tooltip)
            local function clear() lastOwner, lastLines = nil, nil end
            GameTooltip:HookScript("OnHide", clear)
            GameTooltip:HookScript("OnTooltipCleared", clear)
        end
    elseif event == "TAXIMAP_OPENED" then
        if trip and not trip.started then stop() end
        mapOpen = true
        snapshot()
    elseif event == "TAXIMAP_CLOSED" then
        mapOpen = false
        -- TakeTaxiNode can close the map before its secure post-hook runs.
        C_Timer.After(0, function() if not mapOpen then routes = nil end end)
    else
        stop()
        routes, unconfirmed, mapOpen = nil, nil, false
    end
end)
