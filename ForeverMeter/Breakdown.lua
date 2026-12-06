local _, Meter = ...
local WIDTH, TOP, LINE = 404, 65, 21

local function rightColumn(frame, inset, y, width, font)
    local text = Meter.label(frame, font, "RIGHT")
    text:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -inset, y)
    text:SetWidth(width)
    return text
end

local function newTooltip()
    local tip = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    tip:Hide()
    tip:SetFrameStrata("TOOLTIP")
    tip:EnableMouse(false)
    tip:SetClampedToScreen(true)
    tip:SetWidth(WIDTH)
    Meter.SuiteUI.surface(tip)
    tip.title = Meter.label(tip, "GameFontNormal")
    Meter.accentText(tip.title)
    tip.title:SetPoint("TOPLEFT", 9, -8)
    tip.title:SetPoint("TOPRIGHT", tip, "TOPRIGHT", -9, -8)
    tip.context = Meter.label(tip)
    tip.context:SetPoint("TOPLEFT", 9, -28)
    tip.context:SetPoint("TOPRIGHT", tip, "TOPRIGHT", -9, -28)
    tip.context:SetTextColor(unpack(Meter.SuiteUI.colors.muted))
    tip.ability = Meter.label(tip, "GameFontNormalSmall")
    tip.ability:SetPoint("TOPLEFT", 9, -49)
    tip.amount = rightColumn(tip, 121, -49, 82, "GameFontNormalSmall")
    tip.rate = rightColumn(tip, 53, -49, 64, "GameFontNormalSmall")
    tip.share = rightColumn(tip, 8, -49, 42, "GameFontNormalSmall")
    tip.share:SetText("Share")
    tip.message = Meter.label(tip, "GameFontHighlightSmall")
    tip.message:SetPoint("TOPLEFT", 9, -TOP - 3)
    tip.hint = Meter.label(tip)
    tip.hint:SetPoint("BOTTOMLEFT", 9, 8)
    tip.hint:SetTextColor(unpack(Meter.SuiteUI.colors.muted))
    tip.rows = {}
    return tip
end

local function newLine(tip, i)
    local bar = CreateFrame("StatusBar", nil, tip)
    bar:SetPoint("TOPLEFT", tip, "TOPLEFT", 5, -TOP - (i - 1) * LINE)
    bar:SetSize(WIDTH - 10, LINE - 2)
    bar:EnableMouse(false)
    bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    Meter.colourBar(bar, 0.68)
    Meter.colourFill(bar, "BACKGROUND", "row")
    bar.icon = bar:CreateTexture(nil, "ARTWORK")
    bar.icon:SetSize(16, 16)
    bar.icon:SetPoint("LEFT", 4, 0)
    bar.nameText = Meter.label(bar, "GameFontHighlight")
    bar.nameText:SetPoint("LEFT", bar.icon, "RIGHT", 4, 0)
    bar.amountText = rightColumn(bar, 116, -3, 82, "GameFontHighlight")
    bar.nameText:SetPoint("RIGHT", bar.amountText, "LEFT", -4, 0)
    bar.rate = rightColumn(bar, 48, -3, 64, "GameFontHighlight")
    bar.share = rightColumn(bar, 3, -3, 42, "GameFontHighlightSmall")
    return bar
end

function Meter.dismissInspection(row)
    local tip = Meter.breakdown
    if tip and tip.owner == row then
        tip:Hide()
        tip:ClearAllPoints()
        tip.owner, tip.guid, tip.creature, tip.offset = nil, nil, nil, 0
        tip.fight, tip.metric = nil, nil
    end
    Meter.hideTooltip(row)
end

function Meter.inspect(view, row)
    local entry = row.entry
    if not entry or view.page ~= "data" then Meter.dismissInspection(row); return end
    if view.actor or view.metric == "Deaths" then
        Meter.dismissInspection(row)
        Meter.inspectDetail(view, row)
        return
    end

    Meter.hideTooltip(row)
    local tip = Meter.breakdown or newTooltip()
    Meter.breakdown = tip
    local actor = Meter.actor(entry)
    local guid, creature = actor and actor.guid, actor and actor.creature
    if tip.owner ~= row or tip.guid ~= guid or tip.creature ~= creature or tip.metric ~= view.metric or tip.fight ~= view.fight then
        tip.offset = 0
    end
    tip.owner, tip.guid, tip.creature, tip.metric, tip.fight = row, guid, creature, view.metric, view.fight
    local selected = {fight = view.fight, metric = view.metric, actor = actor}
    local list, data, message
    if actor then list, data, message = Meter.read(selected)
    else list, message = {}, "WoW is restricting this player's spell breakdown." end

    tip.title:SetText(entry.name)
    local share = Meter.shareText(entry.totalAmount, view.total)
    tip.context:SetText(Meter.labels[view.metric] .. "   ·   " .. view.fightLabel .. (share and "   ·   " .. share .. " of group" or ""))
    local amountLabel, rateLabel = Meter.columns(view.metric)
    tip.ability:SetText(view.metric == "EnemyDamageTaken" and "Contributor" or "Ability")
    tip.amount:SetText(amountLabel)
    tip.rate:SetText(rateLabel or "")
    local scale = math.min(1, UIParent:GetWidth() / (WIDTH + 2), UIParent:GetHeight() / (TOP + LINE + 32))
    tip:SetScale(scale)
    tip.capacity = math.max(1, math.min(12, math.floor((UIParent:GetHeight() / scale - TOP - 32) / LINE)))
    tip.count = #list
    tip.offset = math.min(tip.offset, math.floor(math.max(0, #list - 1) / tip.capacity) * tip.capacity)
    local visible = math.min(tip.capacity, #list - tip.offset)
    for i = 1, math.max(visible, #tip.rows) do
        local line = tip.rows[i] or newLine(tip, i)
        tip.rows[i] = line
        line:SetShown(i <= visible)
        if i <= visible then
            local spell = list[tip.offset + i]
            if Meter.readableTable(spell) then
                Meter.setEntryIcon(line.icon, selected, spell)
                line.nameText:SetText(Meter.entryName(selected, spell))
                Meter.paintNumber(line.amountText, spell.totalAmount)
                if rateLabel then Meter.paintSpellRate(line.rate, spell, view.duration) else line.rate:SetText("") end
                line.share:SetText(Meter.shareText(spell.totalAmount, data.totalAmount) or "—")
                line:SetMinMaxValues(0, data.totalAmount)
                line:SetValue(spell.totalAmount)
            else
                line.icon:SetTexture(nil)
                line.nameText:SetText("Restricted ability")
                line.amountText:SetText("—")
                line.rate:SetText("")
                line.share:SetText("")
                line:SetMinMaxValues(0, 1)
                line:SetValue(0)
            end
        end
    end
    tip.message:SetText(message or "")
    tip.message:SetShown(#list == 0)
    local pages = #list > tip.capacity
    if pages then tip.hint:SetText(("%d–%d of %d   ·   Shift + wheel for more"):format(tip.offset + 1, tip.offset + visible, #list)) end
    tip.hint:SetShown(pages)
    tip:SetHeight(TOP + math.max(1, visible) * LINE + (pages and 25 or 5))
    local x = view.frame:GetCenter()
    tip:ClearAllPoints()
    if x and x >= UIParent:GetWidth() / 2 then tip:SetPoint("TOPRIGHT", row, "TOPLEFT", -4, 0)
    else tip:SetPoint("TOPLEFT", row, "TOPRIGHT", 4, 0) end
    tip:Show()
end

function Meter.pageInspection(view, delta)
    local tip = Meter.breakdown
    if not tip or not tip.owner or tip.owner ~= view.hoveredRow or tip.count <= tip.capacity then return false end
    tip.offset = math.max(0, tip.offset + (delta > 0 and -tip.capacity or tip.capacity))
    Meter.inspect(view, tip.owner)
    return true
end
