local _, L = ...
local UI = L.SuiteUI

-- Keep the Meter palette available even when Lifeline is installed on its own.
L.presets = {
    {name = "Teal",    .43, .88, .80},
    {name = "Blue",    .44, .72, 1},
    {name = "Violet",  .76, .64, 1},
    {name = "Rose",    1, .59, .73},
    {name = "Amber",   unpack(UI.colors.heading)},
    {name = "Emerald", .44, .89, .57},
    {name = "Slate",   .76, .81, .87},
}
local byName, accents, setting = {}, {}
for _, preset in ipairs(L.presets) do
    byName[preset.name] = preset
end

local function paint(item)
    local rgb = L.colour
    if item.text then
        item.text:SetTextColor(unpack(rgb))
    else
        item.texture:SetColorTexture(rgb[1], rgb[2], rgb[3], item.alpha)
    end
end

function L.accent(text)
    local item = {text = text}
    accents[#accents + 1] = item
    paint(item)
end

local function accentFill(parent, layer, alpha, width)
    local texture = parent:CreateTexture(nil, layer)
    if width then
        texture:SetPoint("TOPLEFT")
        texture:SetPoint("BOTTOMLEFT")
        texture:SetWidth(width)
    else
        texture:SetAllPoints()
    end
    local item = {texture = texture, alpha = alpha}
    accents[#accents + 1] = item
    paint(item)
    return texture
end

local function apply(name)
    L.colour = byName[name] or byName.Amber
    L.db.colour = L.colour.name
    for _, item in ipairs(accents) do paint(item) end
    L.redrawSettings()
end

function L.selectColour(name)
    if setting then setting:SetValue(name) else apply(name) end
end

function L.initColours()
    apply(L.db.colour)
    if not (Settings and Settings.RegisterProxySetting and Settings.CreateDropdown) then return end
    local category = Settings.RegisterVerticalLayoutCategory("Forever Lifeline")
    setting = Settings.RegisterProxySetting(category, "ForeverLifelineUIColor", Settings.VarType.String,
        "UI colour", "Amber", function() return L.colour.name end, apply)
    Settings.CreateDropdown(category, setting, function()
        local options = Settings.CreateControlTextContainer()
        for _, c in ipairs(L.presets) do
            options:Add(c.name, ("|cff%02x%02x%02x■|r  %s"):format(c[1]*255, c[2]*255, c[3]*255, c.name))
        end
        return options:GetData()
    end, "Changes the accent on party frames, raid frames and spell bindings.")
    Settings.RegisterAddOnCategory(category)
end

function L.fill(parent, role)
    local texture = parent:CreateTexture(nil, "BACKGROUND")
    texture:SetAllPoints()
    texture:SetColorTexture(unpack(UI.colors[role]))
    return texture
end

function L.text(parent, font, align)
    local text = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    text:SetJustifyH(align or "LEFT")
    text:SetWordWrap(false)
    return text
end

function L.header(parent, title)
    local header = CreateFrame("Frame", nil, parent)
    header:SetPoint("TOPLEFT", 2, -2)
    header:SetPoint("TOPRIGHT", -2, -2)
    header:SetHeight(29)
    L.fill(header, "header")
    local logo = UI.icon(header, UI.logo, 18, 7, -5)
    logo:ClearAllPoints()
    logo:SetPoint("LEFT", 7, 0)
    header.title = L.text(header, "GameFontNormal")
    header.title:SetPoint("LEFT", 31, 0)
    header.title:SetText(title)
    L.accent(header.title)
    return header
end

-- A secure action keeps the template's OnClick. Styling only adds artwork.
function L.button(parent, title, click, template, list)
    local b = CreateFrame("Button", nil, parent, template)
    L.fill(b, list and "row" or "stripe")
    accentFill(b, "HIGHLIGHT", .26)
    b.caption = L.text(b, list and "GameFontHighlight" or nil, list and "LEFT" or "CENTER")
    b.caption:SetPoint("LEFT", list and 8 or 3, 0)
    b.caption:SetPoint("RIGHT", -4, 0)
    b.caption:SetText(title)
    if click then b:SetScript("OnClick", click) end
    b:HookScript("OnDisable", function() b.caption:SetAlpha(.45) end)
    b:HookScript("OnEnable", function() b.caption:SetAlpha(1) end)
    return b
end

function L.selectButton(button, selected)
    if not button.selection then
        button.selection = accentFill(button, "BORDER", .24)
        button.mark = accentFill(button, "ARTWORK", 1, 3)
    end
    button.selected = selected
    button.selection:SetShown(selected)
    button.mark:SetShown(selected)
    button.caption:SetTextColor(unpack(selected and L.colour or UI.colors.body))
end

function L.rowHighlight(bar)
    local hover = accentFill(bar, "ARTWORK", .16)
    hover:Hide()
    return hover
end
