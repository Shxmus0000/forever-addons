local _, FP = ...

-- Shared display roles. Amounts remain numeric until they reach the UI.
local colors = {
    body = "dce1e5", heading = "dfb66b", muted = "abb5bf",
    cost = "f0cc80", price = "8dccf0", vendor = "82d4bd", estimate = "c6acef",
    positive = "8cdaa0", negative = "f09589", warning = "f0bd70",
}
FP.Palette = {}
for role, hex in pairs(colors) do
    FP.Palette[role] = {tonumber(hex:sub(1, 2), 16) / 255,
        tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255}
end

function FP.ColorText(text, role)
    return "|cff" .. (colors[role] or colors.body) .. tostring(text or "") .. "|r"
end

-- Inline icons for wrapped material lists; item names used for searches stay plain.
function FP.IconText(icon, text, size)
    size = size or 16
    return "|T" .. icon .. ":" .. size .. ":" .. size .. ":0:0:64:64:4:60:4:60|t " .. (text or "")
end

function FP.ItemLabel(itemID, text, link)
    return FP.IconText(FP.ItemIcon(itemID, link), text or (itemID and FP.ItemName(itemID)) or "Unknown item")
end

function FP.RecipeLabel(recipe)
    return FP.IconText(FP.RecipeIcon(recipe), recipe.name)
end

function FP.MoneyText(value, role)
    return FP.ColorText(FP.Money(value), FP.Finite(value) and (role or "price") or "warning")
end

function FP.CostText(value) return FP.MoneyText(value, "cost") end

local function profitRole(value)
    return value > 0 and "positive" or value < 0 and "negative" or "body"
end

function FP.ProfitText(value, cost)
    if not FP.Finite(value) then return FP.ColorText("--", "warning") end
    local text = (value > 0 and "+" or "") .. FP.Money(value)
    if FP.Positive(cost) then
        text = text .. string.format(value == 0 and " (%.1f%%)" or " (%+.1f%%)", value / cost * 100)
    end
    return FP.ColorText(text, profitRole(value))
end

function FP.ProfitPercent(value)
    if not FP.Finite(value) then return FP.ColorText("--", "warning") end
    return FP.ColorText(string.format(value == 0 and "%.1f%%" or "%+.1f%%", value), profitRole(value))
end

-- Shared tooltip layout. Keep native item information intact and style only
-- our appended rows; custom hovers use the same spacing and semantic colours.
function FP.TooltipRow(lines, label, value, role, labelRole)
    lines[#lines + 1] = {label = label or "", value = value,
        color = FP.Palette[role or "body"], labelColor = FP.Palette[labelRole or "muted"]}
end

function FP.TooltipSection(lines, title, role)
    if FP.Icons and type(title) == "string" and title:find("^Forever Profit") then
        title = "|T" .. FP.Icons.logo .. ":18:18:0:0|t " .. title
    end
    lines[#lines + 1] = {label = title, color = FP.Palette[role or "heading"], section = true, gap = #lines > 0}
end

function FP.TooltipNote(lines, text, role)
    if text and text ~= "" then lines[#lines + 1] = {label = text, color = FP.Palette[role or "muted"], note = true} end
end

function FP.AppendTooltipLines(tooltip, lines)
    for _, line in ipairs(lines) do
        if line.gap then tooltip:AddLine(" ") end
        local color, labelColor = line.color or FP.Palette.body, line.labelColor or FP.Palette.muted
        if line.value ~= nil then
            tooltip:AddDoubleLine(line.label, line.value, labelColor[1], labelColor[2], labelColor[3], unpack(color))
        else tooltip:AddLine(line.label, color[1], color[2], color[3], true) end
    end
end

function FP.ShowTooltip(owner, lines, anchor)
    local tooltip = GameTooltip
    if not tooltip or FP.Call(tooltip.IsForbidden, tooltip) then return end
    tooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    if tooltip.ClearHandlerInfo then tooltip:ClearHandlerInfo() end
    if tooltip.ClearLines then tooltip:ClearLines() end
    FP.AppendTooltipLines(tooltip, lines); tooltip:Show()
end

function FP.ShowHelpTooltip(owner, title, text, anchor)
    local lines = {}; FP.TooltipSection(lines, title)
    for paragraph in (text or ""):gmatch("[^\n]+") do FP.TooltipNote(lines, paragraph, "body") end
    if lines[2] then lines[2].gap = true end
    FP.ShowTooltip(owner, lines, anchor)
end

function FP.TooltipFromText(text)
    local lines, gap = {}, false
    for line in ((text or "") .. "\n"):gmatch("(.-)\n") do
        if line == "" then gap = true
        else
            local label, value = line:match("^(.-):%s+(.+)$")
            if #lines == 0 then FP.TooltipSection(lines, line)
            elseif label then FP.TooltipRow(lines, label, value)
            else FP.TooltipNote(lines, line, "body") end
            lines[#lines].gap = gap and #lines > 1; gap = false
        end
    end
    return lines
end
