local _, Meter = ...

Meter.presets = {
    {name = "Teal",    0.43, 0.88, 0.80},
    {name = "Blue",    0.44, 0.72, 1.00},
    {name = "Violet",  0.76, 0.64, 1.00},
    {name = "Rose",    1.00, 0.59, 0.73},
    {name = "Amber",   1.00, 0.78, 0.39},
    {name = "Emerald", 0.44, 0.89, 0.57},
    {name = "Slate",   0.76, 0.81, 0.87},
}
local byName, regions = {}, {}
local setting
local function tint(rgb, base, amount)
    return {base + rgb[1] * amount, base + rgb[2] * amount, base + rgb[3] * amount}
end

for _, preset in ipairs(Meter.presets) do
    byName[preset.name] = preset
    preset.panel = tint(preset, 0.016, 0.06)
    preset.header = tint(preset, 0.010, 0.20)
    preset.button = tint(preset, 0.044, 0.13)
    preset.row = tint(preset, 0.05, 0.085)
    preset.highlight = tint(preset, 0.025, 0.62)
    preset.bar = tint(preset, 0, 0.68)
end

local function paint(binding)
    local rgb = binding.role and Meter.colour[binding.role] or Meter.colour
    binding.setter(binding.region, rgb[1], rgb[2], rgb[3], binding.alpha)
end

local function bind(region, setter, role, alpha)
    local binding = {region = region, setter = setter, role = role, alpha = alpha or 1}
    regions[#regions + 1] = binding
    paint(binding)
end

function Meter.colourFill(frame, layer, role, alpha)
    local texture = frame:CreateTexture(nil, layer)
    texture:SetAllPoints(frame)
    bind(texture, texture.SetColorTexture, role, alpha)
    return texture
end

function Meter.accentText(text)
    bind(text, text.SetTextColor)
end

function Meter.colourBar(bar, alpha)
    bind(bar, bar.SetStatusBarColor, "bar", alpha)
end

local function apply(name)
    local preset = byName[name] or Meter.presets[1]
    ForeverMeterDB.colour = preset.name
    if Meter.colour == preset then return end
    Meter.colour = preset
    for _, binding in ipairs(regions) do paint(binding) end
    for _, view in ipairs(Meter.windows) do Meter.render(view) end
    if Meter.statistics then Meter.colourStatisticsTabs(Meter.statistics) end
end

function Meter.selectColour(name)
    if setting then setting:SetValue(name) else apply(name) end
end

function Meter.initColours(saved)
    apply(saved)
    if not (Settings and Settings.RegisterProxySetting and Settings.CreateDropdown) then return end
    local category = Settings.RegisterVerticalLayoutCategory("Forever Meter")
    setting = Settings.RegisterProxySetting(category, "ForeverMeterUIColor", Settings.VarType.String,
        "UI colour", Meter.presets[1].name, function() return Meter.colour.name end, apply)
    local function options()
        local list = Settings.CreateControlTextContainer()
        for _, preset in ipairs(Meter.presets) do
            local swatch = ("|cff%02x%02x%02x■|r  "):format(preset[1] * 255, preset[2] * 255, preset[3] * 255)
            list:Add(preset.name, swatch .. preset.name)
        end
        return list:GetData()
    end
    Settings.CreateDropdown(category, setting, options, "Applies to both meters, spell breakdowns and character statistics.")
    Settings.RegisterAddOnCategory(category)
end
