local _, FP = ...
local root = "Interface\\Icons\\"
FP.Icons = {
    logo = "Interface\\AddOns\\ForeverProfit\\Media\\Logo",
    recipes = root .. "INV_Misc_Book_09", shopping = root .. "INV_Misc_Bag_08",
    selling = root .. "INV_Misc_Coin_01", vendor = root .. "INV_Misc_Coin_02",
    disenchant = root .. "Spell_Holy_DispelMagic", planning = root .. "INV_Misc_Map_01",
    history = root .. "INV_Misc_PocketWatch_01", professions = root .. "Trade_BlackSmithing",
    settings = root .. "INV_Gizmo_02", wishlist = root .. "INV_Misc_Note_01",
    queue = root .. "Trade_Engineering", stock = root .. "INV_Misc_Bag_10",
    scan = root .. "INV_Misc_Spyglass_03", learning = root .. "INV_Scroll_03",
    budget = root .. "INV_Misc_Coin_01", gather = root .. "INV_Misc_Herb_01",
    alts = root .. "INV_Misc_GroupNeedMore", charts = root .. "INV_Misc_Note_02",
}
FP.Theme = {
    window = {.035, .044, .052, 1}, panel = {.055, .066, .075, 1},
    inset = {.035, .045, .052, 1}, header = {.095, .105, .112, 1},
    stripe = {.078, .091, .101, 1}, row = {.058, .070, .080, 1},
    selected = {.16, .155, .105, 1}, border = {.36, .31, .21, 1},
}
local tabIcons = {Recipes = "recipes", Planning = "planning", Wishlist = "wishlist", History = "history",
    Professions = "professions", Settings = "settings", Materials = "shopping", ["Craft queue"] = "queue",
    General = "settings", Selling = "selling", ["Items in bags"] = "stock", ["Listed auctions"] = "selling",
    ["Vendor deals"] = "vendor", Disenchanting = "disenchant", Gathering = "gather", ["Alt crafting"] = "alts",
    Budget = "budget", ["Gold budget"] = "budget", Charts = "charts", Levelling = "learning",
    ["Learn recipes"] = "recipes", ["New recipes"] = "recipes", ["Costs & profit"] = "selling", Crafting = "queue"}

function FP.ThemeIcon(key) return FP.Icons[key] or FP.Icons[tabIcons[key]] or FP.Icons.logo end

-- Decoration uses fixed textures on existing frames, not per-frame animations
-- or another event/update loop. None of these regions intercept mouse input.
function FP.Surface(parent, x, y, width, height, role)
    -- BackdropTemplate's opaque center occupies BACKGROUND. Place decoration
    -- above it, below icons/text and below the native border's edge artwork.
    local texture = parent:CreateTexture(nil, "BORDER", nil, -6)
    texture:SetPoint("TOPLEFT", x, y); texture:SetSize(width, height)
    texture:SetColorTexture(unpack(FP.Theme[role or "inset"]))
    return texture
end

function FP.HeaderArt(frame, height)
    if frame.fpHeaderArt then return frame.fpHeaderArt end
    local art = frame:CreateTexture(nil, "BORDER", nil, -5)
    art:SetPoint("TOPLEFT", 4, -4); art:SetPoint("TOPRIGHT", -4, -4); art:SetHeight(height or 30)
    art:SetColorTexture(unpack(FP.Theme.header)); frame.fpHeaderArt = art
    local line = frame:CreateTexture(nil, "BORDER", nil, -4)
    line:SetPoint("TOPLEFT", art, "BOTTOMLEFT", 0, 0); line:SetPoint("TOPRIGHT", art, "BOTTOMRIGHT", 0, 0)
    line:SetHeight(1); line:SetColorTexture(.40, .33, .19, 1)
    return art
end

function FP.PageTitle(frame, text, key, width)
    FP.HeaderArt(frame, 26)
    local icon = FP.CreateItemIcon(frame, 22, 12, -5); icon:SetTexture(FP.ThemeIcon(key))
    local title = FP.Label(frame, text, 43, -9, width or 365, "GameFontNormalLarge", FP.Palette.heading)
    title:SetWordWrap(false); frame.fpTitleIcon = icon
    return title
end

function FP.DialogHeading(frame, title, key)
    FP.HeaderArt(frame, 34)
    local icon = FP.CreateItemIcon(frame, 25, 15, -9); icon:SetTexture(FP.ThemeIcon(key or title))
    frame.fpTitleIcon = icon
    return FP.Label(frame, title, 49, -16, frame:GetWidth() - 93, "GameFontNormalLarge", FP.Palette.heading)
end

function FP.LayoutTab(button)
    local visible = button.fpTabIcon and button:GetWidth() >= 118
    if button.fpTabIcon then button.fpTabIcon:SetShown(visible) end
    button.caption:ClearAllPoints(); button.caption:SetPoint("CENTER", button, "CENTER", visible and 10 or 0, 0)
    button.caption:SetWidth(math.max(20, button:GetWidth() - (visible and 35 or 16)))
end

function FP.DecorateTab(button, text)
    local key = tabIcons[text]
    if not key then return end
    local icon = button:CreateTexture(nil, "ARTWORK"); icon:SetSize(16, 16); icon:SetPoint("LEFT", 8, 0)
    icon:SetTexture(FP.Icons[key]); icon:SetTexCoord(.07, .93, .07, .93); button.fpTabIcon = icon
    button:HookScript("OnSizeChanged", FP.LayoutTab); FP.LayoutTab(button)
end

function FP.StyleRow(row, index)
    if row.fpRowStyled then return end
    row.fpRowStyled = true
    row.bg = row.bg or row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints(); row.bg:SetColorTexture(unpack(index and index % 2 == 0 and FP.Theme.stripe or FP.Theme.row))
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    row.fpSelection = row:CreateTexture(nil, "OVERLAY")
    row.fpSelection:SetPoint("TOPLEFT", 0, -1); row.fpSelection:SetPoint("BOTTOMLEFT", 0, 1); row.fpSelection:SetWidth(2)
    row.fpSelection:SetColorTexture(unpack(FP.Palette.heading)); row.fpSelection:Hide()
end

function FP.PaintRow(row, selected, index)
    FP.StyleRow(row, index)
    local state = selected and "selected" or index and index % 2 == 0 and "stripe" or "row"
    if row.fpRowState == state then return end
    row.fpRowState = state; row.bg:SetColorTexture(unpack(FP.Theme[state])); row.fpSelection:SetShown(selected == true)
end

function FP.Emphasize(button, role)
    local accent = button:CreateTexture(nil, "OVERLAY")
    accent:SetPoint("TOPLEFT", 4, -3); accent:SetPoint("BOTTOMLEFT", 4, 3); accent:SetWidth(2)
    accent:SetColorTexture(unpack(FP.Palette[role or "positive"]))
    button.fpAccent = accent
    button:HookScript("OnEnable", function() accent:SetAlpha(1) end)
    button:HookScript("OnDisable", function() accent:SetAlpha(.25) end)
end
