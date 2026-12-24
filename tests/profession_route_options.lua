local function control(text)
    for _, f in ipairs(FRAMES) do
        if f.kind == "Button" and f:GetText() == text and f:IsVisible() then return f end
    end
    error("Missing button " .. text)
end
local function row(text)
    for _, f in ipairs(ForeverProfessionPlansScroll.scrollChild.children) do
        if f.kind == "FontString" and f:IsVisible() and f:GetText():find(text, 1, true) then return f end
    end
    error("Missing row " .. text)
end
local function contains(text, part) return text:find(part, 1, true) end
local name, pants, shoulders, leather, thread, cloth = "Leatherworking", 10548, 10516, 4304, 4291, 4338
local market = {now = NOW, maxAge = 60, own = {quotes = {}}}
local function price(id, unit, quantity)
    market.own.quotes[id .. ":0:0:0"] = {complete = true, at = NOW, levels = {{unit = unit, quantity = quantity}}}
end
price(leather, 1000, 10000)
price(thread, 1500, 10000)
price(cloth, 200, 10000)
local known = {[pants] = true, [shoulders] = true, [10507] = true}
local function knows(id) return known[id] or false end
local plan = P.Build(name, 215, 225, {knows = knows})
local band = plan.steps[1]
local opts = P.Compare(name, band, market, knows, function(id) return ({[leather]=42,[thread]=12,[cloth]=30})[id] or 0 end)
assert(#opts == 2 and opts[1].recipe.spell == pants and opts[2].recipe.spell == shoulders)
assert(opts[1].ready == 3 and opts[1].perPoint == 20000 and opts[2].ready == 4)
assert(opts[1].learning == "Already learned" and opts[2].learning == "Already learned")
local bookRange = P.Build(name, 235, 238, {knows = function() return false end})
local bookOptions = P.Compare(name, bookRange.steps[#bookRange.steps], market, function() return false end,
    function(id) return id == 15725 and 1 or 0 end)
assert(#bookOptions == 1 and contains(bookOptions[1].learning, "Read owned Pattern:"))

local choices = P.WithChoice(nil, 215, 225, shoulders)
local partial = P.WithChoice(choices, 217, 220, nil)
local switched = P.Build(name, 216, 223, {knows = knows, choices = partial})
assert(#switched.steps == 3 and switched.steps[1].spell == shoulders and switched.steps[1].last == 217)
assert(switched.steps[2].spell == pants and switched.steps[2].last == 220 and switched.steps[3].spell == shoulders)
assert(P.Build(name, 215, 225, {choices = choices, knows = function() return false end}).steps[1].spell == pants)
assert(P.Milestone(215, 250, 225) == 225 and P.Milestone(215, 220, 225) == 220)
assert(P.Milestone(225, 250, 225) == 250 and P.Milestone(215, 250, 300) == 250)

assert(P.ParseGold("20g") == 200000 and P.ParseGold(" 0.0025 G ") == 25 and P.ParseGold("0") == 0)
for _, invalid in ipairs({"", "-4", "12foo", "2.00001g", "1.2.3", "1e5"}) do assert(not P.ParseGold(invalid)) end
local function budget(limit, options)
    return P.Budget(name, 215, 225, limit, market, options or {knows = knows})
end
local highest, quote, after = budget(200000)
assert(highest == 225 and quote.total == 200000 and not after)
local alternateQuote = P.CostPlan(P.Build(name, 215, 225, {choices=choices, knows=knows}), market)
assert(alternateQuote.total > quote.total)
assert(budget(200000, {choices=choices, knows=knows}) < 225, "budget must price the selected alternate")
highest, quote, after = budget(199999)
assert(highest == 224 and quote.total == 180000 and after.total == 200000)
highest, quote, after = budget(0, {useBags=true,knows=knows,countItem=function(id) return id == leather and 42 or 12 end})
assert(highest == 218 and quote.total == 0 and after.total == 20000)
price(leather, 1000, 43)
highest, quote, after = budget(200000)
assert(highest == 218 and quote.total == 60000 and after.missing == 1)
market.own.quotes["4304:0:0:0"].at = NOW - 90
highest, quote, after = budget(200000)
assert(highest == 215 and quote.total == 0 and after.missing == 1)
price(leather, 1000, 1400)
assert(not P.Compare(name, band, {now=NOW,maxAge=60}, knows)[1].perPoint)
for profession, recipes in pairs(P.alternatives) do
    for spell, recipe in pairs(recipes) do
        assert(spell == recipe.spell and recipe.min < recipe.grey and recipe.yellow <= recipe.grey)
        for id, amount in pairs(recipe.mats) do assert(P.items[id] and amount > 0) end
        for _, id in ipairs(recipe.tools or {}) do assert(P.items[id]) end
        if recipe.output then assert(P.items[recipe.output] and recipe.yield >= 1) end
    end
end

PROFESSION_ROWS[1].rank, PROFESSION_ROWS[1].max = 215, 225
BAGS[leather], BAGS[thread], BAGS[cloth] = 42, 12, 30
local linked = true
C_TradeSkillUI = {
    IsTradeSkillLinked = function() return linked end,
    GetBaseProfessionInfo = function() return {professionID=165} end,
    GetAllRecipeIDs = function() return {pants, shoulders} end,
    GetRecipeInfo = function(id) return {recipeID = id, learned = knows(id)} end,
}
events.dispatch(nil, "TRADE_SKILL_LIST_UPDATE")
assert(not P.Knows(shoulders, name), "a linked profession cannot supply an alternate recipe")
linked = false
events.dispatch(nil, "TRADE_SKILL_LIST_UPDATE")
C_TradeSkillUI = {}
assert(P.Knows(shoulders, name), "own learned recipes survive closing the book")
ROSTER = {}
assert(not P.Knows(shoulders, name), "cached recipes from a dropped profession are unavailable")
ROSTER = {1}
P.Market = function() return market end
SlashCmdList.FOREVERPROFESSIONPLANS("Leatherworking 250")
Click(control("Craft order"))
Click(control("Pin next craft"))
local pin = ForeverProfessionPlansPin
assert(pin:IsShown() and contains(pin.label:GetText(), "Nightscape Pants · 3 crafts ready · next stop 225"))
local opened
ProfessionsUtil = {OpenProfessionFrameToRecipe = function(id) opened = id; return true end}
local shift, search, mode = true
IsShiftKeyDown = function() return shift end
AuctionHouseFrame = CreateFrame("Frame")
AuctionHouseFrameDisplayMode = {Buy = 1}
AuctionHouseFrame.SetSearchText = function(_, value)
    if not mode then return false end
    search = value
    return true
end
AuctionHouseFrame.SetDisplayMode = function(_, value) mode = value end
C_Item.GetItemNameByID = function() return nil end
Click(pin)
assert(not opened and mode == 1 and search == "Nightscape Pants")
Click(row("Thick Leather x").hover)
assert(search == "Thick Leather")
Click(row("x Nightscape Pants").hover)
assert(search == "Nightscape Pants")
row("Silken Thread x").hover:GetScript("OnClick")(row("Silken Thread x").hover, "RightButton")
assert(search == "Nightscape Pants")
AuctionHouseFrame:Hide()
Click(row("Silken Thread x").hover)
assert(search == "Nightscape Pants")
AuctionHouseFrame:Show()
shift = false
Click(pin)
assert(opened == pants)
Click(control("Compare recipes"))
shift = true
Click(row("Nightscape Shoulders").hover)
assert(search == "Nightscape Shoulders" and pin.spell == pants)
shift = false
Click(row("Nightscape Shoulders").hover)
assert(pin.spell == shoulders and contains(pin.label:GetText(), "4 crafts ready"))
Click(control("Next stretch"))
row("Nightscape Pants")
Click(control("Previous stretch"))
Click(control("Shopping list"))
shift = true
Click(row("Mageweave Cloth").hover)
assert(search == "Mageweave Cloth")
shift = false
Click(control("Budget"))
local box
for _, f in ipairs(FRAMES) do if f.kind == "EditBox" and f:IsVisible() and f:GetText() == "20" then box = f end end
assert(box):SetText("0g")
Click(control("Calculate"))
row("of 0c")
assert(ForeverProfessionPlansDB.budget == 0)
Click(control("Compare recipes"))
Click(row("Nightscape Pants").hover)
assert(pin.spell == pants and not next(ForeverProfessionPlansDB.choices[name]))
Click(control("Budget"))
box:SetText("20g")
Click(control("Calculate"))
row("Largest purchase"); row("Thick Leather")
market.own.quotes["4304:0:0:0"] = nil
Click(control("Calculate"))
row("uncertain cost"); row("Thick Leather · Needs AH scan")

ForeverProfessionPlansFrame:Hide()
BAGS[thread] = 4
events.dispatch(nil, "BAG_UPDATE_DELAYED")
assert(contains(pin.label:GetText(), "1 craft ready"))
PROFESSION_ROWS[1].rank = 225
events.dispatch(nil, "SKILL_LINES_CHANGED")
assert(not pin.spell and contains(pin.label:GetText(), "Artisan Leatherworking") and contains(pin.detail, "Aerie Peak"))
assert(contains(P.NextCraft(name, 225), "Artisan"), "show directions even when the pinned target equals the training cap")
PROFESSION_ROWS[1].max = 300
events.dispatch(nil, "SKILL_LINES_CHANGED")
assert(pin.spell == pants and contains(pin.label:GetText(), "next stop 250"))
PROFESSION_ROWS[1].rank = 250
events.dispatch(nil, "SKILL_LINES_CHANGED")
assert(contains(pin.label:GetText(), "target 250 reached"))
SlashCmdList.FOREVERPROFESSIONPLANS("Leatherworking 250")
Click(control("Unpin craft"))
assert(not pin:IsShown() and not ForeverProfessionPlansDB.pin)
