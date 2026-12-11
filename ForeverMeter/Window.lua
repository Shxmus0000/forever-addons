local _, Meter = ...
local ROW, TOP, FOOT = 24, 63, 26
local MIN_W, MAX_W, MIN_H, MAX_H = 280, 620, 184, 570

local function clamp(value, low, high)
    return math.max(low, math.min(high, value))
end

local function bounded(value, fallback, low, high)
    if type(value) ~= "number" or value ~= value then return fallback end
    return clamp(value, low, high)
end

function Meter.geometry(saved, index)
    if type(saved) ~= "table" then saved = {} end
    return {
        width = bounded(saved.width, 340, MIN_W, MAX_W),
        height = bounded(saved.height, 264, MIN_H, MAX_H),
        x = bounded(saved.x, 0.98, 0, 1), y = bounded(saved.y, index == 1 and 0.09 or 0.49, 0, 1),
    }
end

function Meter.settings(saved, index)
    if type(saved) ~= "table" then saved = {} end
    local settings = Meter.geometry(saved, index)
    settings.shown = saved.shown == true or (index == 1 and saved.shown ~= false)
    settings.locked = saved.locked == true
    settings.fight = saved.fight == "Overall" and "Overall" or "Current"
    settings.metric = saved.metric
    if not Meter.labels[settings.metric] or not Meter.metricValue(settings.metric) then
        settings.metric = index == 1 and "DamageDone" or "HealingDone"
    end
    return settings
end

local function label(frame, font, align)
    local text = frame:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    text:SetJustifyH(align or "LEFT")
    text:SetWordWrap(false)
    return text
end

local function button(frame, title, action)
    local b = CreateFrame("Button", nil, frame)
    Meter.colourFill(b, "BACKGROUND", "button")
    Meter.colourFill(b, "HIGHLIGHT", "highlight", 0.5)
    b.caption = label(b, nil, "CENTER")
    b.caption:SetPoint("LEFT", b, "LEFT", 3, 0)
    b.caption:SetPoint("RIGHT", b, "RIGHT", -3, 0)
    b.caption:SetText(title)
    b:SetScript("OnClick", action)
    return b
end

Meter.label, Meter.button = label, button

Meter.hideTooltip = Meter.SuiteUI.hideTooltip

local function position(view)
    local f, s = view.frame, view.geometry
    local sw, sh = UIParent:GetSize()
    if sw <= 0 or sh <= 0 then return end
    local w, h = math.min(s.width, sw), math.min(s.height, sh)
    f:SetResizeBounds(math.min(MIN_W, sw), math.min(MIN_H, sh), math.min(MAX_W, sw), math.min(MAX_H, sh))
    f:SetSize(w, h)
    f:ClearAllPoints()
    f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", (sw - w) * s.x, (sh - h) * s.y)
end

local function finishMove(view)
    if not view.moving then return end
    view.moving = nil
    local f, s = view.frame, view.geometry
    f:StopMovingOrSizing()
    local left, bottom, w, h = f:GetRect()
    local sw, sh = UIParent:GetSize()
    if left and bottom and w > 0 and h > 0 then
        s.width, s.height = w, h
        if sw > w then s.x = clamp(left / (sw - w), 0, 1) end
        if sh > h then s.y = clamp(bottom / (sh - h), 0, 1) end
    end
    f:SetUserPlaced(false)
    position(view)
    if view.editing then Meter.markLayoutChanged() end
end

local function enter(view, page)
    view.page, view.offset, view.message = page, 0, nil
    Meter.render(view)
end

local function notice(view, message)
    view.page, view.message, view.offset = "notice", message, 0
    Meter.render(view)
end

local function leave(view)
    if view.page == "colours" then enter(view, "options"); return end
    if view.page == "data" then
        view.actor = nil
        view.offset = view.rankingOffset or 0
    else
        view.offset = view.dataOffset or 0
    end
    view.page, view.message = "data", nil
    Meter.render(view)
end

local function openPage(view, page)
    if view.page == page then leave(view); return end
    if view.page == "data" then view.dataOffset = view.offset end
    enter(view, page)
end

function Meter.selectFight(view, key, name)
    view.fight, view.fightLabel = key, name
    view.saved.fight = key == "Overall" and "Overall" or "Current"
    view.actor, view.rankingOffset = nil, nil
    enter(view, "data")
end

local function copyReport(view)
    local report, message = Meter.report(view)
    if not report then
        notice(view, message)
        return
    end
    enter(view, "report")
    view.copyBox:SetText(report)
    view.copyBox:SetFocus()
    view.copyBox:HighlightText()
end

local function menuItems(view)
    if view.page == "colours" then
        local list = {}
        for _, preset in ipairs(Meter.presets) do
            list[#list + 1] = {key = preset.name, label = preset.name, swatch = preset, selected = Meter.colour == preset}
        end
        return list
    end
    if view.page == "metrics" then
        local list = {}
        for _, metric in ipairs(Meter.metrics) do
            if Meter.metricValue(metric[1]) then
                list[#list + 1] = {key = metric[1], label = metric[2], selected = view.metric == metric[1]}
            end
        end
        return list
    end
    if view.page == "fights" then
        local list = Meter.fights()
        for _, fight in ipairs(list) do fight.selected = fight.key == view.fight end
        return list
    end
    local other = Meter.windows[3 - view.index]
    return {
        {key = "report", label = "Copy top 5"},
        {key = "colours", label = "UI colour", note = Meter.colour.name, swatch = Meter.colour},
        {key = "pvp", label = "Battleground statistics"},
        {key = "stats", label = "All character statistics"},
        {key = "recap", label = "Last activity recap"},
        {key = "lock", label = view.saved.locked and "Unlock window" or "Lock window"},
        {key = "other", label = (other and other.saved.shown and "Hide " or "Show ") ..
            (view.index == 1 and "second meter" or "first meter")},
        {key = "restore", label = "Restore this window's position and size"},
    }
end

local function choose(view, item)
    if view.page == "colours" then
        Meter.selectColour(item.key)
    elseif item.key == "colours" then
        enter(view, "colours")
    elseif view.page == "metrics" then
        view.metric, view.saved.metric, view.actor, view.rankingOffset = item.key, item.key, nil, nil
        enter(view, "data")
    elseif view.page == "fights" then
        Meter.selectFight(view, item.key, item.label)
    elseif item.key == "pvp" or item.key == "stats" then
        leave(view)
        Meter.openStatistics(item.key)
    elseif item.key == "recap" then
        leave(view)
        Meter.openRecap()
    elseif item.key == "report" then
        copyReport(view)
    elseif item.key == "lock" then
        view.saved.locked = not view.saved.locked
        leave(view)
    elseif item.key == "other" then
        local other = Meter.windows[3 - view.index]
        Meter.setShown(other, not other.saved.shown)
        leave(view)
    elseif item.key == "restore" then
        Meter.restore(view)
    end
end

local function clickEntry(view, row)
    if row.item then choose(view, row.item); return end
    local entry = row.entry
    if not entry or view.actor then return end
    view.dataOffset = view.offset
    if view.metric == "Deaths" then
        if entry.deathRecapID and entry.deathRecapID ~= 0 and OpenDeathRecapUI then
            OpenDeathRecapUI(entry.deathRecapID)
            return
        end
        notice(view, "No death recap available for this entry.")
    else
        local actor = Meter.actor(entry)
        if actor then
            view.rankingOffset, view.actor = view.offset, actor
            enter(view, "data")
            return
        end
        notice(view, "WoW is restricting this source's identity. Try the breakdown again after combat.")
    end
end

local function newRow(view, index)
    local f = view.frame
    local row = CreateFrame("Button", nil, f)
    row:SetHeight(ROW - 2)
    row:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -TOP - (index - 1) * ROW)
    row:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -TOP - (index - 1) * ROW)
    Meter.colourFill(row, "BACKGROUND", "row", 0.96)
    local bar = CreateFrame("StatusBar", nil, row)
    bar:SetAllPoints(row)
    bar:EnableMouse(false)
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    local hover = Meter.colourFill(bar, "ARTWORK", "highlight", 0.24)
    hover:Hide()
    row:SetScript("OnEnter", function()
        view.hoveredRow = row
        hover:Show()
        Meter.inspect(view, row)
    end)
    local function leaveRow()
        if view.hoveredRow == row then view.hoveredRow = nil end
        hover:Hide()
        Meter.dismissInspection(row)
    end
    row:SetScript("OnLeave", leaveRow)
    row:SetScript("OnHide", leaveRow)
    row.bar = bar
    row.rank = label(bar, nil, "CENTER")
    row.rank:SetWidth(18)
    row.rank:SetPoint("LEFT", bar, "LEFT", 1, 0)
    row.rank:SetTextColor(0.83, 0.88, 0.89)
    row.icon = bar:CreateTexture(nil, "ARTWORK")
    row.icon:SetPoint("LEFT", row.rank, "RIGHT", 1, 0)
    row.icon:SetSize(16, 16)
    row.value = label(bar, "GameFontHighlight", "RIGHT")
    row.value:SetPoint("RIGHT", bar, "RIGHT", -4, 0)
    row.label = label(bar, "GameFontHighlight")
    row.label:SetPoint("LEFT", row.icon, "RIGHT", 3, 0)
    row.label:SetPoint("RIGHT", row.value, "LEFT", -4, 0)
    row:SetScript("OnClick", function() clickEntry(view, row) end)
    return row
end

local function scroll(view, delta)
    local target = clamp(view.offset + delta, 0, math.max(0, view.count - view.capacity))
    if view.offset ~= target then
        view.offset = target
        Meter.render(view)
    end
end

local function damageSummary(footer, total, elapsed, status)
    local text = total
    for _, part in ipairs({elapsed or "", status or ""}) do
        if part ~= "" then
            local candidate = text .. "   ·   " .. part
            footer:SetText(candidate)
            if footer:GetUnboundedStringWidth() <= footer:GetWidth() then text = candidate end
        end
    end
    return text
end

function Meter.render(view)
    local f = view.frame
    if not f:IsVisible() then return end
    local list, data, emptyText
    local page = view.page
    if page == "data" then list, data, emptyText = Meter.read(view)
    elseif page == "report" then list = {}
    elseif page == "notice" then list, emptyText = {}, view.message
    else list = menuItems(view) end
    view.total, view.duration = nil, nil
    if data then view.total, view.duration = data.totalAmount, data.durationSeconds end
    view.compact = f:GetWidth() < 335
    view.capacity = math.max(1, math.floor((f:GetHeight() - TOP - FOOT) / ROW))
    view.count = #list
    view.offset = clamp(view.offset, 0, math.max(0, #list - view.capacity))
    local hasBack = page ~= "data" or view.actor ~= nil
    view.back:SetShown(hasBack)
    view.clear:SetShown(page == "data")
    view.title:ClearAllPoints()
    local showLogo = not hasBack and not view.compact
    view.logo:SetShown(showLogo)
    view.title:SetPoint("LEFT", view.header, "LEFT", hasBack and 54 or showLogo and 31 or 8, 0)
    view.title:SetPoint("RIGHT", page == "data" and view.clear or view.menu, "LEFT", -4, 0)
    if page == "data" and view.actor then view.title:SetText(view.actor.name)
    else view.title:SetText(({metrics = "Choose metric", fights = "Choose fight", options = "Window options",
        colours = "UI colour", report = "Copy report", notice = "Meter info"})[page] or "Forever Meter") end
    view.metricButton.caption:SetText(Meter.labels[view.metric])
    view.metricButton:SetWidth(math.floor((f:GetWidth() - 17) * 0.53))
    view.fightButton.caption:SetText(view.fightLabel)
    view.grip:SetShown(not view.saved.locked)
    view.copyBox:SetShown(page == "report")
    if page ~= "report" then view.copyBox:ClearFocus() end

    for i = 1, math.max(#view.rows, math.min(#list, view.capacity)) do
        local row = view.rows[i] or newRow(view, i)
        view.rows[i] = row
        row.entry, row.item = nil, nil
        local index = view.offset + i
        local entry = i <= view.capacity and list[index]
        if Meter.readableTable(entry) then
            if page == "data" then
                row.entry = entry
                row.rank:SetText(index)
                Meter.setEntryIcon(row.icon, view, entry)
                Meter.paintEntry(view, row, entry, data)
            else
                row.item = entry
                if entry.swatch then
                    row.icon:SetWidth(12)
                    row.icon:SetTexCoord(0, 1, 0, 1)
                    row.icon:SetColorTexture(entry.swatch[1], entry.swatch[2], entry.swatch[3], 1)
                else
                    row.icon:SetWidth(1)
                    row.icon:SetTexture(nil)
                end
                row.bar:SetMinMaxValues(0, 1)
                local rgb = Meter.colour.bar
                row.bar:SetStatusBarColor(rgb[1], rgb[2], rgb[3], 0.75)
                row.bar:SetValue(entry.selected and 1 or 0)
                row.rank:SetText(entry.selected and "•" or "")
                row.value:SetText(entry.note or "")
                row.label:SetText(entry.label)
            end
            row:Show()
            if view.hoveredRow == row then Meter.inspect(view, row) end
        else row:Hide() end
    end
    view.empty:SetText(emptyText or "")
    view.empty:SetShown(emptyText ~= nil and page ~= "report")
    local hasPages = #list > view.capacity
    view.prev:SetShown(hasPages)
    view.next:SetShown(hasPages)
    view.prev:SetEnabled(view.offset > 0)
    view.next:SetEnabled(view.offset + view.capacity < #list)
    local status
    if view.message and page ~= "notice" then status = view.message
    elseif page == "report" then status = "Ctrl+C to copy"
    elseif hasPages then status = ("%d–%d of %d"):format(view.offset + 1, view.offset + view.capacity, #list)
    elseif page == "data" and #list > 0 then
        status = view.actor and "Breakdown" or (#list .. (#list == 1 and " entry" or " entries"))
    end
    view.footer:SetWidth(math.max(1, f:GetWidth() - (hasPages and 90 or 30)))
    if page == "data" and #list > 0 and data and not view.message then
        local elapsed = Meter.duration(data.durationSeconds)
        if #list > 0 and view.metric ~= "Deaths" then
            local total = Meter.totalLabel(data.totalAmount, view.metric == "DamageDone" and data.durationSeconds)
            if total then
                if view.metric == "DamageDone" then
                    view.footer:SetText(damageSummary(view.footer, total, elapsed, status))
                    return
                else status = (status and status .. "   ·   " or "") .. total end
            end
        end
        if elapsed then status = (status and status .. "   ·   " or "") .. elapsed end
    end
    view.footer:SetText(status or "")
end

function Meter.restore(view)
    finishMove(view)
    for key, value in pairs(Meter.geometry(nil, view.index)) do view.geometry[key] = value end
    position(view)
    if view.editing then Meter.markLayoutChanged() end
    enter(view, "data")
end

function Meter.reposition(view, geometry)
    finishMove(view)
    if geometry then view.geometry = geometry end
    position(view)
    Meter.render(view)
end

function Meter.setShown(view, visible)
    view.saved.shown = visible
    view.frame:SetShown(view.editing or visible)
end

function Meter.createWindow(index, saved)
    local f = CreateFrame("Frame", "ForeverMeterWindow" .. index, UIParent, "BackdropTemplate")
    f:Hide()
    local v = {index = index, saved = saved, geometry = saved, frame = f, rows = {}, metric = saved.metric,
        fight = saved.fight, fightLabel = saved.fight == "Current" and "Current fight" or "Overall",
        page = "data", offset = 0, count = 0, capacity = 1}
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:SetResizable(true)
    f:EnableMouse(true)
    f:EnableMouseWheel(true)
    Meter.SuiteUI.surface(f)
    local header = CreateFrame("Frame", nil, f)
    v.header = header
    header:SetPoint("TOPLEFT", f, "TOPLEFT", 2, -2)
    header:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
    header:SetHeight(29)
    Meter.colourFill(header, "BACKGROUND", "header")
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function()
        if v.editing or not saved.locked then v.moving = true; f:StartMoving() end
    end)
    header:SetScript("OnDragStop", function() finishMove(v) end)
    v.logo = Meter.SuiteUI.icon(header, Meter.SuiteUI.logo, 18, 7, -5)
    v.title = label(header, "GameFontNormal")
    Meter.accentText(v.title)
    v.back = button(header, "Back", function() leave(v) end)
    v.back:SetPoint("LEFT", header, "LEFT", 4, 0)
    v.back:SetSize(44, 20)
    local close = button(header, "×", function() Meter.setShown(v, false) end)
    close:SetSize(24, 20)
    close:SetPoint("RIGHT", header, "RIGHT", -4, 0)
    v.menu = button(header, "Menu", function() openPage(v, "options") end)
    v.menu:SetSize(46, 20)
    v.menu:SetPoint("RIGHT", close, "LEFT", -3, 0)
    v.clear = button(header, "Clear", function() Meter.clearData(v) end)
    v.clear:SetScript("OnEnter", function(b)
        local tip = Meter.SuiteUI.beginTooltip(b, "ANCHOR_TOP")
        if not tip then return end
        Meter.SuiteUI.tooltipTitle(tip, "Clear combat history")
        Meter.SuiteUI.tooltipBody(tip, "Resets Current, Overall and saved fights in WoW’s shared meter.")
        tip:Show()
    end)
    v.clear:SetScript("OnLeave", Meter.hideTooltip)
    v.clear:SetSize(49, 22)
    v.clear:SetPoint("RIGHT", v.menu, "LEFT", -3, 0)
    v.metricButton = button(f, "", function() openPage(v, "metrics") end)
    v.metricButton:SetHeight(23)
    v.metricButton:SetPoint("TOPLEFT", f, "TOPLEFT", 7, -35)
    v.fightButton = button(f, "", function() openPage(v, "fights") end)
    v.fightButton:SetHeight(23)
    v.fightButton:SetPoint("TOPLEFT", v.metricButton, "TOPRIGHT", 3, 0)
    v.fightButton:SetPoint("TOPRIGHT", f, "TOPRIGHT", -7, -35)
    v.empty = label(f, "GameFontHighlight", "CENTER")
    v.empty:SetPoint("LEFT", f, "LEFT", 16, -17)
    v.empty:SetPoint("RIGHT", f, "RIGHT", -16, -17)
    v.empty:SetWordWrap(true)
    v.footer = label(f, "GameFontHighlightSmall")
    v.footer:SetTextColor(0.83, 0.88, 0.89)
    v.footer:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 9, 8)
    v.prev = button(f, "<", function() scroll(v, -v.capacity) end)
    v.next = button(f, ">", function() scroll(v, v.capacity) end)
    v.next:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -23, 4)
    v.next:SetSize(23, 19)
    v.prev:SetPoint("RIGHT", v.next, "LEFT", -2, 0)
    v.prev:SetSize(23, 19)
    v.grip = CreateFrame("Button", nil, f)
    v.grip:SetSize(18, 18)
    v.grip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
    v.grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    v.grip:SetScript("OnMouseDown", function(_, which)
        if which == "LeftButton" and (v.editing or not saved.locked) then v.moving = true; f:StartSizing("BOTTOMRIGHT") end
    end)
    v.grip:SetScript("OnMouseUp", function() finishMove(v) end)
    v.copyBox = CreateFrame("EditBox", nil, f)
    v.copyBox:SetMultiLine(true)
    v.copyBox:SetAutoFocus(false)
    v.copyBox:SetFontObject(GameFontHighlightSmall)
    v.copyBox:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -TOP)
    v.copyBox:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, FOOT)
    v.copyBox:SetScript("OnEscapePressed", function() leave(v) end)
    v.copyBox:Hide()
    f:SetScript("OnMouseWheel", function(_, delta)
        if IsShiftKeyDown and IsShiftKeyDown() and Meter.pageInspection(v, delta) then return end
        scroll(v, -delta * 3)
    end)
    f:SetScript("OnShow", function() Meter.render(v) end)
    f:SetScript("OnSizeChanged", function() Meter.queueRefresh(v) end)
    f:SetScript("OnHide", function()
        if v.hoveredRow then Meter.dismissInspection(v.hoveredRow); v.hoveredRow = nil end
        finishMove(v)
        v.total, v.duration = nil, nil
        if not v.saved.shown then
            v.actor, v.page, v.offset, v.message, v.rankingOffset = nil, "data", 0, nil, nil
        end
        v.copyBox:ClearFocus()
        if v.page ~= "report" then v.copyBox:SetText("") end
    end)
    position(v)
    return v
end
