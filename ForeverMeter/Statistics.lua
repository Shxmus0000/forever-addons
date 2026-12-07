local _, Meter = ...

local ICON = "Interface\\Icons\\"
local BOOK = ICON .. "INV_Misc_Book_09"
local BATTLE = ICON .. "Ability_DualWield"
-- Children inherit the nearest category's artwork, including on localized clients.
local categoryIcons = {
    [21] = BATTLE,                               -- Player vs. Player
    [122] = ICON .. "Spell_Shadow_DeathScream",   -- Deaths
    [128] = ICON .. "INV_Misc_Bone_02",           -- Kills
    [130] = ICON .. "INV_Shirt_01",               -- Character
    [131] = ICON .. "INV_Misc_GroupLooking",      -- Social
    [132] = ICON .. "Trade_BlackSmithing",        -- Skills
    [133] = ICON .. "INV_Misc_Note_01",           -- Quests
    [134] = ICON .. "INV_Misc_Map_01",            -- Travel
    [140] = ICON .. "INV_Misc_Coin_01",           -- Wealth
    [141] = ICON .. "INV_Sword_04",               -- Combat
    [145] = ICON .. "INV_Potion_51",              -- Consumables
    [14807] = ICON .. "INV_Misc_Key_03",          -- Dungeons & Raids
}

-- Statistic IDs identify Blizzard's counters across client languages.
local maps = {
    {name = "All battlegrounds", played = 839, won = 840, kills = 1491, deaths = 14786},
    {name = "Alterac Valley", zone = 30, played = 53, won = 49, kills = 1495, deaths = 57, mark = 20560},
    {name = "Arathi Basin", zone = 529, played = 55, won = 51, kills = 1496, deaths = 59, mark = 20559},
    {name = "Darkspear Islands", played = 64179, won = 64176, kills = 64181, deaths = 64182, mark = 274895},
    {name = "Warsong Gulch", zone = 489, played = 52, won = 105, kills = 1497, deaths = 56, mark = 20558},
}
local mapCounters = {"played", "won", "kills", "deaths"}
local fields = {battles = "played", played = "played", victories = "won", won = "won",
    losses = "lost", lost = "lost", draws = "draws"}

local function counter(raw)
    if type(raw) == "string" and LARGE_NUMBER_SEPERATOR and LARGE_NUMBER_SEPERATOR ~= "" then
        raw = raw:gsub(LARGE_NUMBER_SEPERATOR:gsub("(%W)", "%%%1"), "")
    end
    local n = tonumber(raw)
    if n and n >= 0 and n == math.floor(n) then return n end
end

local function categoryInfo(id, categories)
    local parts, seen = {}, {}
    local icon
    while categories[id] and not seen[id] do
        seen[id] = true
        icon = icon or categoryIcons[id]
        table.insert(parts, 1, categories[id].name)
        id = categories[id].parent
    end
    return table.concat(parts, " / "), icon
end

local function sumCounter(rows, field, zeroWhenUnplayed)
    local total = 0
    for _, row in ipairs(rows) do
        local value = row[field]
        if value ~= nil then
            total = total + value
        elseif not (zeroWhenUnplayed and row.played == 0) then
            return nil
        end
    end
    return total
end

local function sumCombatCounter(rows, field)
    local total
    for _, row in ipairs(rows) do
        if row[field] ~= nil then
            total = (total or 0) + row[field]
        elseif math.max(row.played or 0, row.won or 0, row.lost or 0, row.draws or 0,
                        row.kills or 0, row.deaths or 0) > 0 then
            -- An active map is missing this counter, so the map sum would be incomplete.
            return nil
        end
    end
    return total
end

local function calculateLosses(row)
    if row.lost ~= nil or not row.played or not row.won then return end
    local losses = row.played - row.won - (row.draws or 0)
    if losses >= 0 then row.lost, row.derived = losses, true end
end

local function totalMatchResults(rows, summary)
    local matchRows, anyDerived = {}, false
    for _, row in ipairs(rows) do
        if row.played or row.won or row.lost or row.draws then
            calculateLosses(row)
            matchRows[#matchRows + 1] = row
            anyDerived = anyDerived or row.derived
        end
    end
    if #matchRows == 0 then
        calculateLosses(summary)
        return
    end
    -- Sum the same results the player sees for each map, including reported losses and draws.
    summary.played = sumCounter(matchRows, "played")
    summary.won = sumCounter(matchRows, "won", true)
    summary.lost = sumCounter(matchRows, "lost", true)
    summary.derived = summary.lost ~= nil and anyDerived
end

local function battlegroundRows(stats, byID)
    local rows, byName, knownIDs, bgCategories = {}, {}, {}, {}
    local summary, summaryReported
    for index, map in ipairs(maps) do
        local row, reported = {}, false
        for _, field in ipairs(mapCounters) do
            local stat = byID[map[field]]
            if stat then
                reported, knownIDs[stat.id] = true, true
                row[field] = counter(stat.value)
                if field == "played" or field == "won" then bgCategories[stat.category] = true end
            end
        end
        if reported or index == 1 then
            local name = map.zone and GetRealZoneText and GetRealZoneText(map.zone)
            if not name or name == "" then name = map.name end
            row.name = name
            row.icon = map.mark and C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(map.mark) or BATTLE
            if index == 1 then
                summary, summaryReported = row, reported
                byName.battlegrounds = row
            else
                rows[#rows + 1] = row
            end
            byName[map.name:lower()] = row
            byName[name:lower()] = row
        end
    end
    -- Pick up additional named counters and new maps published in the BG category.
    for _, stat in ipairs(stats) do
        if not knownIDs[stat.id] and (bgCategories[stat.category] or stat.path:lower():find("battleground", 1, true)) then
            local name, suffix = stat.name:match("^(.-)%s+(%S+)$")
            local field = suffix and fields[suffix:lower()]
            if field then
                local row = byName[name:lower()]
                if not row then
                    row = {name = name, icon = BATTLE}
                    byName[name:lower()] = row
                    rows[#rows + 1] = row
                end
                row[field] = counter(stat.value)
                if row == summary then summaryReported = true end
            end
        end
    end
    summary.kills = sumCombatCounter(rows, "kills") or summary.kills
    summary.deaths = sumCombatCounter(rows, "deaths") or summary.deaths
    totalMatchResults(rows, summary)
    if summaryReported or #rows > 0 then table.insert(rows, 1, summary) end
    for _, row in ipairs(rows) do
        if row.kills and row.deaths and row.deaths > 0 then row.kd = row.kills / row.deaths end
        if row.played and row.played > 0 and row.won and row.won <= row.played then
            row.rate = 100 * row.won / row.played
        end
    end
    return rows
end

local function readStatistics()
    local stats, byID, categories = {}, {}, {}
    if not (GetStatisticsCategoryList and GetCategoryInfo and GetCategoryNumAchievements and
        GetStatistic and GetAchievementInfo) then return stats, {}, "Character statistics are unavailable on this client." end
    for key, id in pairs(GetStatisticsCategoryList() or {}) do
        if type(key) == "number" and type(id) == "number" then
            local name, parent = GetCategoryInfo(id)
            categories[id] = {name = name or ("Category " .. id), parent = parent}
        end
    end
    for id in pairs(categories) do
        local path, categoryIcon = categoryInfo(id, categories)
        for index = 1, GetCategoryNumAchievements(id) or 0 do
            local value, skip, statID = GetStatistic(id, index)
            if statID and not skip then
                local _, name, _, _, _, _, _, _, _, icon = GetAchievementInfo(statID)
                if not icon or icon == 0 or icon == "" or icon == 134400 then icon = BOOK end -- Unknown icon
                local stat = {id = statID, category = id, name = name or ("Statistic " .. statID), path = path,
                    value = value, icon = categoryIcon or icon}
                stats[#stats + 1], byID[statID] = stat, stat
            end
        end
    end
    table.sort(stats, function(a, b)
        if a.path ~= b.path then return a.path < b.path end
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end)
    return stats, battlegroundRows(stats, byID)
end

local columns = {
    {key = "played", label = "Played"}, {key = "won", label = "Won"}, {key = "lost", label = "Lost"},
    {key = "rate", label = "Win %", format = "%.1f%%"}, {key = "kills", label = "Kills"},
    {key = "deaths", label = "Deaths"}, {key = "kd", label = "K/D", format = "%.2f"},
}
local PAGE, WIDTH, HEIGHT = 9, 710, 430
local function display(value)
    if value == nil or value == "" then return "—" end
    return tostring(value)
end

function Meter.colourStatisticsTabs(p)
    local active, inactive = p.bgButton, p.statsButton
    if p.tab ~= "pvp" then active, inactive = inactive, active end
    active.caption:SetTextColor(unpack(Meter.colour, 1, 3))
    inactive.caption:SetTextColor(1, 1, 1)
end

local function draw(p)
    local bg = p.tab == "pvp"
    local query = p.search:GetText():lower():match("^%s*(.-)%s*$")
    local matches = {}
    for _, entry in ipairs(bg and p.battlegrounds or p.stats) do
        if query == "" or entry.name:lower():find(query, 1, true) or
            (entry.path and entry.path:lower():find(query, 1, true)) then matches[#matches + 1] = entry end
    end
    p.offset = math.min(p.offset, math.max(0, math.floor((#matches - 1) / PAGE) * PAGE))
    p.prev:SetEnabled(p.offset > 0)
    p.next:SetEnabled(p.offset + PAGE < #matches)
    Meter.colourStatisticsTabs(p)
    p.heading:SetText(bg and "Battleground" or "Statistic")
    for i, header in ipairs(p.headers) do
        header:SetText(bg and columns[i].label or (i == #columns and "Value" or ""))
    end
    for i, row in ipairs(p.rows) do
        local entry = matches[p.offset + i]
        row.entry = entry
        row:SetShown(entry ~= nil)
        if entry then
            row.icon:SetTexture(entry.icon)
            row.name:SetWidth(bg and 205 or 462)
            row.name:ClearAllPoints()
            row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, bg and 0 or 6)
            row.name:SetText(entry.name)
            row.path:SetText(entry.path or "")
            row.path:SetShown(not bg)
            row.rateBar:SetShown(bg and entry.rate ~= nil)
            if bg and entry.rate then row.rateBar:SetValue(entry.rate) end
            for col, cell in ipairs(row.cells) do
                if bg then
                    local column = columns[col]
                    local value = entry[column.key]
                    if column.format and value then value = column.format:format(value) end
                    cell:SetText(display(value) .. (column.key == "lost" and entry.derived and "*" or ""))
                else cell:SetText(col == #columns and display(entry.value) or "") end
                cell:SetWidth(not bg and col == #columns and 166 or 57)
            end
        end
        Meter.hideTooltip(row)
    end
    p.note:SetText(bg and "Kills count killing blows.   * Calculated losses include unreported draws." or "")
    p.status:SetText(#matches > 0 and ("%d–%d of %d"):format(p.offset + 1, math.min(#matches, p.offset + PAGE), #matches) or "")
    p.empty:SetText(p.reason or (query ~= "" and "No matching statistics." or "No statistics available yet."))
    p.empty:SetShown(#matches == 0)
end

local function refresh(p)
    p.stats, p.battlegrounds, p.reason = readStatistics()
    draw(p)
end

local function createPanel()
    local p = CreateFrame("Frame", "ForeverMeterStatistics", UIParent, "BackdropTemplate")
    p:Hide()
    p:SetSize(WIDTH, HEIGHT)
    p:SetPoint("CENTER")
    p:SetFrameStrata("DIALOG")
    p:SetClampedToScreen(true)
    p:EnableMouse(true)
    p:EnableMouseWheel(true)
    p:SetMovable(true)
    p:RegisterForDrag("LeftButton")
    p:SetScript("OnDragStart", function(self) self:StartMoving() end)
    p:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    table.insert(UISpecialFrames, "ForeverMeterStatistics")
    Meter.SuiteUI.surface(p)
    Meter.SuiteUI.header(p, 34)
    local portrait = p:CreateTexture(nil, "ARTWORK")
    portrait:SetSize(30, 30)
    portrait:SetPoint("TOPLEFT", 12, -6)
    local title = Meter.label(p, "GameFontNormalLarge")
    Meter.accentText(title)
    title:SetPoint("LEFT", portrait, "RIGHT", 8, 0)
    title:SetText("Character statistics")
    local close = Meter.button(p, "Close", function() p:Hide() end)
    close:SetPoint("TOPRIGHT", -12, -10)
    close:SetSize(52, 23)
    p.bgButton = Meter.button(p, "Battlegrounds", function() Meter.openStatistics("pvp") end)
    p.bgButton:SetSize(116, 24)
    p.bgButton:SetPoint("TOPLEFT", 12, -43)
    p.statsButton = Meter.button(p, "All statistics", function() Meter.openStatistics("stats") end)
    p.statsButton:SetSize(108, 24)
    p.statsButton:SetPoint("LEFT", p.bgButton, "RIGHT", 4, 0)
    local searchLabel = Meter.label(p)
    searchLabel:SetPoint("LEFT", p.statsButton, "RIGHT", 15, 0)
    searchLabel:SetText("Search")
    p.search = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
    p.search:SetAutoFocus(false)
    p.search:SetHeight(24)
    p.search:SetPoint("LEFT", searchLabel, "RIGHT", 10, 0)
    p.search:SetPoint("RIGHT", p, "RIGHT", -17, 0)
    p.search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    p.search:SetScript("OnTextChanged", function() p.offset = 0; if p.stats then draw(p) end end)
    p.heading = Meter.label(p, "GameFontNormal")
    p.heading:SetPoint("TOPLEFT", 49, -78)
    p.headers, p.rows = {}, {}
    for col = 1, #columns do
        local header = Meter.label(p, "GameFontNormal", "RIGHT")
        header:SetPoint("TOPRIGHT", p, "TOPRIGHT", -16 - (#columns - col) * 60, -78)
        p.headers[col] = header
    end
    for i = 1, PAGE do
        local row = CreateFrame("Frame", nil, p)
        row:SetPoint("TOPLEFT", 10, -98 - (i - 1) * 31)
        row:SetSize(WIDTH - 20, 30)
        row:EnableMouse(true)
        Meter.colourFill(row, "BACKGROUND", "row", i % 2 == 1 and 1 or 0.5)
        row.icon = Meter.SuiteUI.icon(row, nil, 24, 7, -3)
        row.name = Meter.label(row, "GameFontHighlight")
        row.path = Meter.label(row)
        row.path:SetTextColor(0.64, 0.8, 0.8)
        row.path:SetPoint("BOTTOMLEFT", 39, 1)
        row.path:SetWidth(462)
        row.cells = {}
        for col = 1, #columns do
            local cell = Meter.label(row, "GameFontHighlight", "RIGHT")
            cell:SetPoint("RIGHT", row, "RIGHT", -6 - (#columns - col) * 60, 0)
            row.cells[col] = cell
        end
        row.rateBar = CreateFrame("StatusBar", nil, row)
        row.rateBar:SetPoint("RIGHT", row.cells[4], "RIGHT", 0, -10)
        row.rateBar:SetSize(55, 3)
        row.rateBar:SetMinMaxValues(0, 100)
        row.rateBar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
        Meter.colourFill(row.rateBar, "BACKGROUND", "header")
        Meter.colourBar(row.rateBar)
        row:SetScript("OnEnter", function(self)
            local e = self.entry
            if not e then return end
            if not e.path and not e.derived then return end
            local tip = Meter.SuiteUI.beginTooltip(self)
            if not tip then return end
            Meter.SuiteUI.tooltipTitle(tip, e.name)
            if e.path then
                Meter.SuiteUI.tooltipBody(tip, e.path, "muted")
                Meter.SuiteUI.tooltipBody(tip, display(e.value))
            else Meter.SuiteUI.tooltipBody(tip, "Losses are calculated from games played, wins and recorded draws.") end
            tip:Show()
        end)
        row:SetScript("OnLeave", Meter.hideTooltip)
        row:SetScript("OnHide", Meter.hideTooltip)
        p.rows[i] = row
    end
    p.empty = Meter.label(p, "GameFontHighlight", "CENTER")
    p.empty:SetPoint("CENTER")
    p.note = Meter.label(p)
    p.note:SetPoint("BOTTOMLEFT", 14, 36)
    p.status = Meter.label(p)
    p.status:SetPoint("BOTTOMLEFT", 14, 12)
    local function page(delta) p.offset = math.max(0, p.offset + delta * PAGE); draw(p) end
    p.next = Meter.button(p, "Next", function() page(1) end)
    p.next:SetPoint("BOTTOMRIGHT", -12, 7)
    p.next:SetSize(55, 23)
    p.prev = Meter.button(p, "Previous", function() page(-1) end)
    p.prev:SetPoint("RIGHT", p.next, "LEFT", -4, 0)
    p.prev:SetSize(70, 23)
    p:SetScript("OnMouseWheel", function(_, delta) page(delta > 0 and -1 or 1) end)
    local function fit() p:SetScale(math.min(1, UIParent:GetWidth() / WIDTH, UIParent:GetHeight() / HEIGHT)) end
    p:SetScript("OnShow", function()
        fit()
        SetPortraitTexture(portrait, "player")
        p:RegisterEvent("CRITERIA_UPDATE")
        p:RegisterEvent("DISPLAY_SIZE_CHANGED")
        p:RegisterEvent("UI_SCALE_CHANGED")
        refresh(p)
    end)
    p:SetScript("OnEvent", function(_, event)
        if event ~= "CRITERIA_UPDATE" then fit(); return end
        if p:IsShown() then p:SetScript("OnUpdate", function()
            p:SetScript("OnUpdate", nil)
            refresh(p)
        end) end
    end)
    p:SetScript("OnHide", function()
        p:UnregisterEvent("CRITERIA_UPDATE")
        p:UnregisterEvent("DISPLAY_SIZE_CHANGED")
        p:UnregisterEvent("UI_SCALE_CHANGED")
        p:SetScript("OnUpdate", nil)
        p.search:ClearFocus()
    end)
    return p
end

function Meter.openStatistics(tab)
    local p = Meter.statistics or createPanel()
    Meter.statistics = p
    p.tab, p.offset = tab, 0
    p.search:SetText("")
    if p:IsShown() then draw(p) else p:Show() end
end
