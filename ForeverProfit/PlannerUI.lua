local _, FP = ...
local gold = FP.Palette.heading
local modes = {{"Gathering", "gather"}, {"Alt crafting", "alts"}, {"Gold budget", "budget"},
    {"Charts", "charts"}, {"Skill-up costs", "level"}, {"New recipes", "learn"}}

local function number(field, fallback)
    local value = tonumber(field:GetText())
    return FP.Finite(value) and value or fallback
end
local function field(parent, label, x, width, initial)
    local caption = FP.Label(parent, label, x, 0, width, "GameFontNormalSmall", gold)
    local input = FP.Entry(parent, x, -22, width); input:SetText(initial or ""); return input, caption
end
local function action(f, index, title, enabled, fn)
    local button = f.actions[index]; button:SetShown(title ~= nil)
    if title then button:SetText(title); button:SetEnabled(enabled); button:SetScript("OnClick", fn) end
end
local function selected(f) return f.data and f.data[f.selected or 0] end
local function nextProfession(f)
    local list = FP.ProfessionList(); local index = 0
    for i, profession in ipairs(list) do if profession.id == f.professionID then index = i end end
    f.professionID = list[index + 1] and list[index + 1].id or (list[1] and list[1].id)
    local profession = FP.ownedProfessions[f.professionID]
    if profession then f.controls.level.target:SetText(math.min(profession.maxSkill, profession.skill + 10)) end
    f.page, f.selected, f.selectedMarketItem = 1, nil, nil; FP.RefreshPlannerUI()
end
local function profitMoney(value)
    return FP.ProfitText(value)
end

function FP.AuctionRecipeDetails(row, crafts)
    local item, offer, recipe = row.marketItem, row.offer, row.recipe
    local lines = {FP.ItemLabel(item.itemID, "|cffdfb66b" .. (item.name or FP.ItemName(item.itemID)) .. "|r")}
    if offer then
        lines[#lines + 1] = "Buy recipe: " .. FP.CostText(offer.cost) .. " for " .. offer.quantity .. " / " ..
            FP.StockTimestamp(offer.at) .. (offer.stale and " / OLD PRICE: rescan" or "")
        if offer.quantity > 1 then lines[#lines + 1] = "Includes the entire auction stack. Spare recipes are not credited as income." end
    else lines[#lines + 1] = row.offerState or "Scan the recipe purchase price." end
    if not recipe then
        lines[#lines + 1] = "Recipe data needed. Open your profession, then scan again to load the ingredients and output."
    else
        local investment = FP.RecipeInvestment(recipe, offer, crafts, true)
        local quote = investment.quote
        lines[#lines + 1] = "Crafts " .. FP.RecipeLabel(recipe) .. " / " .. (recipe.outputCount or "--") .. " output items per craft"
        lines[#lines + 1] = "Materials / craft: " .. FP.CostText(quote.materialsComplete and quote.cost) ..
            "; operating profit: " .. profitMoney(quote.actionable and quote.profit or nil) .. " / " .. (quote.route or "sale data needed")
        lines[#lines + 1] = "Sell each output: AH " .. FP.MoneyText(quote.outputPrice and quote.outputPrice.unit) ..
            " / vendor " .. FP.MoneyText(quote.sales and quote.sales.vendorUnit)
        lines[#lines + 1] = "AH profit / craft: " .. profitMoney(quote.ahRiskProfit) .. " / vendor profit: " .. profitMoney(quote.vendorProfit)
        if investment.complete then
            lines[#lines + 1] = "After " .. investment.crafts .. " crafts and buying the recipe: " .. profitMoney(investment.afterPurchase)
            lines[#lines + 1] = "Materials total: " .. FP.CostText(investment.materials) .. "; net sale returns: " .. FP.MoneyText(investment.returns)
            lines[#lines + 1] = investment.paybackCrafts and ("Recipe cost recovered after " .. investment.paybackCrafts .. " crafts / " ..
                investment.paybackCrafts * recipe.outputCount .. " output items sold at these estimates.") or
                ("Recipe cost is not recovered within the checked " .. investment.crafts .. " crafts.")
        else lines[#lines + 1] = "Investment comparison needs fresh purchase and crafting prices with sufficient material supply." end
        lines[#lines + 1] = FP.Status(quote) .. ". " .. (quote.saleReason or "")
        lines[#lines + 1] = "\n|cffdfb66bIngredients for " .. investment.crafts .. " crafts|r"
        for _, line in ipairs(quote.lines) do
            lines[#lines + 1] = FP.ItemLabel(line.itemID, line.needed .. "x " .. FP.ItemName(line.itemID)) .. ": " ..
                FP.CostText(line.cost and line.cost * investment.crafts) .. " / " .. (line.price and line.price.source or "price needed")
        end
        local evidence = recipe.outputID and FP.SalesEvidence(recipe.outputID)
        if evidence then lines[#lines + 1] = "\nYour AH sales in the last 14 days: " .. evidence.sold ..
            " items" .. (evidence.unproven and " / unproven seller" or "") .. ". Listings do not guarantee demand." end
        local trainer = FP.db.learningCosts[recipe.id]
        if trainer and offer and trainer.source:match("^Trainer:") and trainer.cost < offer.cost then
            lines[#lines + 1] = "A cheaper trainer cost was seen: " .. FP.CostText(trainer.cost) .. " / " .. FP.StockTimestamp(trainer.at) .. ". Check before buying."
        end
        if recipe.sourceText then lines[#lines + 1] = recipe.sourceText end
        if recipe.craftWarning then lines[#lines + 1] = recipe.craftWarning end
    end
    for _, requirement in ipairs(item.requirements or {}) do lines[#lines + 1] = requirement end
    lines[#lines + 1] = "Check the recipe item's current skill, level and other requirements before buying."
    return table.concat(lines, "\n")
end
local function transfersText(plan)
    local rows, lines = {}, {"|cffdfb66bMaterial transfers and retrievals|r"}
    for _, row in pairs(plan.transfers) do rows[#rows + 1] = row end
    table.sort(rows, function(a, b) return a.itemID < b.itemID or (a.itemID == b.itemID and a.from < b.from) end)
    for _, row in ipairs(rows) do
        lines[#lines + 1] = FP.ItemLabel(row.itemID, row.quantity .. "x " .. FP.ItemName(row.itemID)) .. ": " ..
            (row.from == "shared" and "Shared bank" or FP.CrafterName(row.from)) .. " / " .. row.location .. " -> " .. FP.CrafterName(row.to)
        lines[#lines + 1] = row.generated and "After buying or crafting the prerequisite." or
            ("Last seen " .. FP.StockTimestamp(row.at) .. (row.partial and " / partial snapshot" or ""))
    end
    if #rows == 0 then lines[#lines + 1] = "No material transfers required by the current plan." end
    return table.concat(lines, "\n")
end

local function drawChart(f)
    local points = FP.ChartPoints(f.chartRecipe, f.chartItem, f.chartDays)
    local chart = f.chart; chart.lines, chart.dots = chart.lines or {}, chart.dots or {}
    for _, line in ipairs(chart.lines) do line:Hide() end
    for _, dot in ipairs(chart.dots) do dot:Hide() end
    local series = f.chartRecipe and {{"gross", {0.95, .76, .27}}, {"cost", {.9, .42, .32}}, {"profit", {.35, .85, .5}}} or {{"unit", {.95, .76, .27}}}
    local low, high, oldest, newest = 0, 0, time(), 0
    for _, point in ipairs(points) do
        oldest, newest = math.min(oldest, point.at), math.max(newest, point.at)
        for _, spec in ipairs(series) do if point[spec[1]] then low, high = math.min(low, point[spec[1]]), math.max(high, point[spec[1]]) end end
    end
    if low == high then high = low + 1 end
    f.chartHigh:SetText(FP.MoneyText(high)); f.chartLow:SetText(FP.MoneyText(low))
    f.chartFrom:SetText(#points > 0 and FP.StockTimestamp(oldest) or "No recorded history yet")
    f.chartTo:SetText(#points > 0 and FP.StockTimestamp(newest) or "")
    local lineIndex, dotIndex = 0, 0
    local function position(point, name)
        return (#points == 1 and 300 or (point.at - oldest) / math.max(1, newest - oldest) * 650),
            -155 + (point[name] - low) / (high - low) * 155
    end
    for _, spec in ipairs(series) do
        local previous
        for _, point in ipairs(points) do
            local value = point[spec[1]]
            if value ~= nil then
                local x, y = position(point, spec[1])
                if previous and previous.basis == point.basis and chart.CreateLine then
                    local px, py = position(previous, spec[1]); lineIndex = lineIndex + 1
                    local line = chart.lines[lineIndex] or chart:CreateLine(nil, "ARTWORK"); chart.lines[lineIndex] = line
                    line:SetColorTexture(unpack(spec[2])); line:SetThickness(2)
                    line:SetStartPoint("TOPLEFT", chart, px, py); line:SetEndPoint("TOPLEFT", chart, x, y); line:Show()
                end
                dotIndex = dotIndex + 1
                local dot = chart.dots[dotIndex]
                if not dot then
                    dot = CreateFrame("Button", nil, chart); dot:SetSize(7, 7)
                    dot.texture = dot:CreateTexture(nil, "OVERLAY"); dot.texture:SetAllPoints(); chart.dots[dotIndex] = dot
                end
                dot.texture:SetColorTexture(unpack(spec[2])); dot:ClearAllPoints(); dot:SetPoint("TOPLEFT", x - 3, y + 3); dot:Show()
                dot:SetScript("OnEnter", function()
                    if GameTooltip then
                        local amount = spec[1] == "profit" and FP.ProfitText(value) or spec[1] == "cost" and FP.CostText(value) or FP.MoneyText(value)
                        local lines = {}; FP.TooltipSection(lines, FP.StockTimestamp(point.at))
                        FP.TooltipRow(lines, spec[1], amount)
                        if point.route then FP.TooltipRow(lines, "Profit route", point.route, "heading") end
                        FP.ShowTooltip(dot, lines)
                    end
                end)
                dot:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
            end
            previous = value ~= nil and point or nil
        end
    end
    return points
end

local function makeControls(f)
    f.controls = {}
    for _, spec in ipairs(modes) do
        local control = CreateFrame("Frame", nil, f); control:SetPoint("TOPLEFT", 20, -90); control:SetSize(780, 90)
        f.controls[spec[2]] = control
    end
    local g = f.controls.gather
    g.start = FP.Button(g, "Start session", 0, 0, 145, function()
        local session = FP.StartGathering(); if session then f.gatherID = session.id end; FP.RefreshPlannerUI()
    end)
    g.pause = FP.Button(g, "Pause", 158, 0, 130, function() FP.PauseGathering() end)
    g.stop = FP.Button(g, "Finish", 301, 0, 120, function() FP.StopGathering() end)
    FP.Button(g, "Previous session", 434, 0, 165, function()
        local list, index = FP.GatheringSessions(), 0
        for i, row in ipairs(list) do if row.id == f.gatherID then index = i end end
        f.gatherID = list[index + 1] and list[index + 1].id or (list[1] and list[1].id); f.selected = nil; FP.RefreshPlannerUI()
    end)
    FP.Label(g, "Tracks looted items while running, including drops during gathering. Pauses on logout or reload.", 0, -45, 760)

    local a = f.controls.alts
    a.search = field(a, "Find learned recipe", 0, 220, "")
    a.search:SetScript("OnTextChanged", function() f.page, f.selected = 1, nil; FP.RefreshPlannerUI() end)
    a.quantity = field(a, "Crafts", 430, 65, "1")
    a.toggle = FP.Button(a, "Alt crafting: on", 235, -22, 178, function()
        FP.db.settings.useAltCrafting = FP.db.settings.useAltCrafting == false; FP.Refresh()
    end)
    a.add = FP.Button(a, "Add selected craft", 510, -22, 190, function()
        local row = selected(f); if row then FP.AddAssignedPlan(row.recipe, row.owner, number(a.quantity, 1)) end
    end)
    FP.Label(a, "Log in on each alt and open its professions to refresh knowledge. Plans share stock once per market.", 0, -64, 760)

    local b = f.controls.budget
    b.gold = field(b, "Budget (gold)", 0, 120, "1"); b.keep = field(b, "Keep (gold)", 135, 120, "0")
    b.maximum = field(b, "Max crafts / item", 270, 130, "3"); b.slow = field(b, "Unproven share %", 415, 135, "25")
    b.generate = FP.Button(b, "Generate plan", 575, -22, 180, function()
        local opts = {budget = number(b.gold, 0) * 10000, keep = number(b.keep, 0) * 10000,
            maxCrafts = number(b.maximum, 3), slowPercent = number(b.slow, 25)}
        FP.StartPlannerJob("budget", function(progress) return FP.GenerateBudgetPlan(opts, progress) end)
    end)
    FP.Label(b, "Includes queued commitments, price depth and deposits. Unproven sellers are limited to one craft each.", 0, -64, 760)

    local c = f.controls.charts
    c.item = field(c, "Item ID", 0, 95, "")
    FP.Button(c, "Item chart", 110, -22, 125, function()
        local id = number(c.item, nil)
        if FP.Positive(id) then f.chartRecipe, f.chartItem = nil, math.floor(id); FP.WatchChartItem(f.chartItem); FP.RefreshPlannerUI() end
    end)
    FP.Button(c, "Next learned recipe", 250, -22, 210, function()
        local list, index = FP.KnownCrafters(false), 0
        for i, row in ipairs(list) do if f.chartRecipe and row.recipe.id == f.chartRecipe.id then index = i end end
        local row = list[index + 1] or list[1]
        if row then f.chartRecipe, f.chartItem = row.recipe, row.recipe.outputID; FP.RecordRecipeChart(row.recipe) end
        FP.RefreshPlannerUI()
    end)
    c.range = FP.Button(c, "7 days", 475, -22, 125, function() f.chartDays = f.chartDays == 7 and 30 or 7; FP.RefreshPlannerUI() end)
    FP.Label(c, "Gold: AH asking price    Red: material cost    Green: estimated profit using the chosen sale route", 0, -64, 760)

    local l = f.controls.level
    l.profession = FP.Button(l, "Profession", 0, -22, 205, function() nextProfession(f) end)
    l.target = field(l, "Target skill", 220, 90, "150")
    l.medium = field(l, "Yellow chance %", 325, 120, "75"); l.easy = field(l, "Green chance %", 460, 120, "25")
    l.generate = FP.Button(l, "Compare costs", 595, -22, 160, function()
        local opts = {professionID = f.professionID, target = number(l.target, 0), useAH = f.levelAH,
            medium = math.max(.01, math.min(1, number(l.medium, 75) / 100)), easy = math.max(.01, math.min(1, number(l.easy, 25) / 100))}
        FP.StartPlannerJob("level", function(progress) return FP.GenerateLevelPlan(opts, progress) end)
    end)
    l.resale = FP.Button(l, "Returns: vendor", 0, -61, 205, function() f.levelAH = not f.levelAH; FP.RefreshPlannerUI() end)
    FP.Label(l, "Chance inputs are assumptions. Projected chances decline toward the known grey limit.", 220, -69, 530)

    local u = f.controls.learn
    u.profession = FP.Button(u, "Profession", 0, -22, 205, function() nextProfession(f) end)
    u.cost, u.costLabel = field(u, "Learning cost (gold)", 225, 165, "")
    u.save = FP.Button(u, "Save learning cost", 410, -22, 185, function()
        local row, cost = selected(f), number(u.cost, nil)
        if row and cost then FP.SetLearningCost(row.recipe.id, cost * 10000) end
    end)
    u.source = FP.Button(u, "Buy recipes on AH", 610, -22, 145, function()
        FP.ShowRecipeMarket(f.professionID)
    end)
    u.help = FP.Label(u, "", 0, -64, 760)
end

function FP.RefreshPlannerUI()
    local f = FP.plannerFrame
    if not f or not f:IsVisible() or not FP.db then return end
    for mode, control in pairs(f.controls) do control:SetShown(mode == f.mode) end
    for i = 1, 3 do action(f, i) end
    local rows, summary, details, footer, headers = {}, "", "Select a row for details.", "", {"ITEM", "QUANTITY", "ESTIMATE", "RECORDED"}
    local result = FP.plannerResults and FP.plannerResults[f.mode]
    local profession = FP.ownedProfessions[f.professionID]
    if not profession then profession = FP.ProfessionList()[1]; f.professionID = profession and profession.id end
    f.controls.level.profession:SetText(profession and (profession.name .. " " .. profession.skill) or "Open profession")
    f.controls.learn.profession:SetText(profession and profession.name or "Open profession")
    f.controls.budget.generate:SetEnabled(not FP.plannerJob); f.controls.level.generate:SetEnabled(not FP.plannerJob)
    f.controls.level.resale:SetText(f.levelAH and "Returns: best sale" or "Returns: vendor")
    local u = f.controls.learn
    u.source:SetText("Buy recipes on AH")
    u.help:SetText("Unlearned recipes exposed by the client. Visit trainers for costs; enter any purchase or travel cost yourself.")
    if f.mode == "gather" then
        local active = FP.GatheringSession(); local db = FP.GatheringDB()
        local session = db.sessions[f.gatherID] or active or FP.GatheringSessions()[1]
        f.gatherID = session and session.id
        local estimate = FP.GatheringValue(session)
        f.controls.gather.start:SetEnabled(not active); f.controls.gather.pause:SetEnabled(active ~= nil); f.controls.gather.stop:SetEnabled(active ~= nil)
        f.controls.gather.pause:SetText(active and active.running and "Pause" or "Resume")
        if session then
            summary = session.name .. " / " .. FP.CrafterName(session.owner) .. " / " .. string.format("%d:%02d", math.floor(session.elapsed / 60), math.floor(session.elapsed % 60)) ..
                (session.running and " running" or session.ended and " finished" or " paused") .. "\nEstimated collected value " .. FP.MoneyText(estimate.value, "estimate") ..
                "; per hour " .. FP.MoneyText(estimate.perHour, "estimate") .. "\nConfirmed net sales " .. FP.MoneyText(session.netSales) .. "; lost fees " .. FP.CostText(session.fees) ..
                "; unresolved fees " .. session.unknownFees
            for _, row in ipairs(estimate.rows) do
                row.columns = {FP.ItemName(row.itemID), tostring(row.quantity), FP.MoneyText(row.value, "estimate"), FP.MoneyText(row.netSales)}; rows[#rows + 1] = row
            end
            details = "Started " .. FP.StockTimestamp(session.started) .. ".\nEstimated value uses current AH prices after the cut, or vendor value if higher; failed listings are not deducted here." ..
                "\nEquipment and bound items use vendor value. Unpriced items: " .. estimate.unknown .. "; old AH quotes: " .. estimate.old .. ".\nConfirmed proceeds follow recorded gathered lots sold directly on this character. Crafts, untracked transfers and older inventory are not attributed as gathering sales."
        else summary = "Start a gathering session before skinning, mining, fishing or collecting herbs." end
        action(f, 1, "Scan collected items", session ~= nil and FP.ahOpen and not FP.scanner.job, function() FP.ScanPlanningItems(nil, session.items) end)
        action(f, 2, "Actual profit history", true, function() FP.ShowTools("profit") end)
        footer = "Estimated item value is not money earned. Only confirmed item receipts count; money drops are excluded."
    elseif f.mode == "alts" then
        local query = string.lower(f.controls.alts.search:GetText() or "")
        for _, row in ipairs(FP.KnownCrafters()) do
            if query == "" or string.find(string.lower(row.recipe.name), query, 1, true) then
                row.columns = {row.recipe.name, FP.CrafterName(row.owner), row.recipe.professionName, row.cached and "Cached" or "Verified"}; rows[#rows + 1] = row
            end
        end
        headers = {"LEARNED RECIPE", "CRAFTER", "PROFESSION", "KNOWLEDGE"}
        f.controls.alts.toggle:SetText("Alt crafting: " .. (FP.db.settings.useAltCrafting == false and "off" or "on"))
        local plan = FP.BuildShoppingList()
        summary = #rows .. " recipes / " .. #plan.steps .. " queued steps / purchases " .. FP.CostText(plan.total) ..
            "\nPrices are shared within " .. FP.marketKey .. ". Vendor discounts and manual prices stay on this character."
        details = transfersText(plan)
        footer = "Cached recipes and stock need a login to refresh. Bound materials and outputs stay with their owner."
        action(f, 1, "Craft queue", true, function() FP.ShowTools("queue") end)
        action(f, 2, "Scan queue", FP.ahOpen and not FP.scanner.job, function() FP.StartTargetScan("shopping") end)
        action(f, 3, "Transfer list", true, function() f.selected = nil; FP.RefreshPlannerUI() end)
    elseif f.mode == "budget" then
        headers = {"SUGGESTED RECIPE", "CRAFTS", "SALE EVIDENCE", "CRAFTER"}
        if result then
            for _, row in ipairs(result.additions) do
                local evidence = FP.SalesEvidence(row.recipe.outputID)
                row.columns = {row.recipe.name, tostring(row.crafts), evidence.unproven and "Unproven" or (evidence.sold .. " sold / 14d"), FP.CrafterName(row.owner)}
                rows[#rows + 1] = row
            end
            local e = result.economics
            summary = "Spend limit " .. FP.CostText(result.limit) .. (e and (" / purchases " .. FP.CostText(e.cash) .. " / deposit reserve " .. FP.CostText(e.reserve) ..
                "\nCombined queue estimated profit " .. FP.ProfitText(e.profit) .. "; unproven exposure " .. FP.CostText(result.slowSpend)) or "")
            details = result.message .. "\nExcludes " .. result.excluded .. " recipes with missing data or no estimated profit.\nGreedy allocation compares up to 80 candidates and 30 additional crafts. Sale prices are asking prices, not guaranteed buyers."
            if e and e.sources.manual then details = details .. "\nThis plan uses entered manual prices; confirm their available supply before buying." end
            if e then details = details .. "\n\n" .. transfersText(e.sources) end
        else summary = "Enter the amount you can invest, then generate a suggested plan." end
        action(f, 1, "Add suggested plan", result ~= nil and result.economics ~= nil and #result.additions > 0 and not result.accepted,
            function() FP.AcceptBudgetPlan(result); FP.RefreshPlannerUI() end)
        action(f, 2, "Scan learned recipes", FP.ahOpen and not FP.scanner.job, function() FP.StartTargetScan("recipes") end)
        action(f, 3, "Review queue", true, function() FP.ShowTools("queue") end)
        footer = "Owned materials retain their replacement value. Deposit reserve covers the initial listing and configured retries."
    elseif f.mode == "charts" then
        f.controls.charts.range:SetText(f.chartDays .. " days")
        local points = drawChart(f)
        summary = (f.chartRecipe and FP.RecipeLabel(f.chartRecipe) .. " / per craft" or f.chartItem and FP.ItemLabel(f.chartItem) .. " / per item" or "Choose an item ID or learned recipe") ..
            "\n" .. #points .. " recorded observations in range. Missing prices and changed sale assumptions break the line."
        details = "History is recorded as scans arrive; older material costs and profits are never reconstructed from today's prices.\nUp to 192 half-hour samples are retained per series. Hover a point for its timestamp and exact value."
        local last = points[#points]
        if last then details = details .. "\nLatest: " .. FP.StockTimestamp(last.at) .. "\nAH " .. FP.MoneyText(last.unit or last.gross) ..
            " / materials " .. FP.CostText(last.cost) .. " / estimated profit " .. FP.ProfitText(last.profit) .. (last.route and (" / " .. last.route) or "") end
        action(f, 1, "Scan chart prices", f.chartItem ~= nil and FP.ahOpen and not FP.scanner.job, function()
            FP.ScanPlanningItems(f.chartRecipe and {f.chartRecipe}, f.chartItem and {[f.chartItem] = true})
        end)
        footer = "AH prices are observed listings. A spike does not establish demand. Profit follows the fee settings used at each sample."
    elseif f.mode == "level" then
        headers = {"RECIPE", "SKILL", "CRAFTS / CHANCE", "NET COST"}
        if result then
            for _, row in ipairs(result.steps) do
                row.columns = {row.recipe.name, row.from .. " -> " .. row.to, row.crafts .. " / ~" .. math.floor(row.chance * 100) .. "%", FP.CostText(row.netCost)}
                rows[#rows + 1] = row
            end
            summary = "Projected skill " .. (result.start or "--") .. " -> " .. (result.reached or "--") .. " / target " .. (result.target or "--") ..
                "\nEstimated net cost " .. FP.CostText(result.netCost) .. " after " .. (result.options.useAH and "estimated sales" or "vendor returns")
            details = result.message .. "\nCurrent orange chance starts at 100%; yellow/green use your assumptions. Future chance declines toward the client-reported grey limit. Unknown limits allow only the current step.\nQueue the first step, craft it and replan when your skill changes."
        else summary = "Choose a profession and target skill. Compare projected costs after selling the outputs." end
        action(f, 1, "Queue first step", result ~= nil and #result.steps > 0 and not result.accepted, function() FP.AcceptLevelPlan(result, false); FP.RefreshPlannerUI() end)
        action(f, 2, "Queue entire projection", result ~= nil and #result.steps > 0 and not result.accepted, function() FP.AcceptLevelPlan(result, true); FP.RefreshPlannerUI() end)
        action(f, 3, "Find recipes to learn", true, function() FP.ShowPlanner("learn") end)
        footer = "Projected skill-ups are uncertain. A route is an estimate, not a guarantee of reaching the target in that many crafts."
    else
        rows = FP.RecipeOpportunities(f.professionID)
        headers = {"UNLEARNED RECIPE", "PROFIT / CRAFT", "LEARNING COST", "RECOVER / ITEMS"}
        for _, row in ipairs(rows) do row.columns = {row.recipe.name, row.quote.actionable and FP.ProfitText(row.quote.profit) or "Price data needed",
            row.learning and FP.CostText(row.learning.cost) or "Unknown", row.recoveryItems and tostring(row.recoveryItems) or "--"} end
        summary = #rows .. " unlearned recipes exposed for this profession. Best estimated opportunities appear first.\nOpen the profession's unlearned recipes and visit a trainer to refresh requirements and costs."
        footer = "Learning cost must be known and fresh before recovery is estimated. Selling every output at the estimate is not guaranteed."
    end
    f.data = rows
    local pages = math.max(1, math.ceil(#rows / 5)); f.page = math.max(1, math.min(f.page, pages))
    f.previous:SetEnabled(f.page > 1); f.next:SetEnabled(f.page < pages); f.pages:SetText(f.page .. " / " .. pages)
    for i, header in ipairs(f.headers) do header:SetText(headers[i]); header:SetShown(f.mode ~= "charts") end
    for i, button in ipairs(f.rows) do
        local index = (f.page - 1) * 5 + i; local row = rows[index]
        button.index = index; button:SetShown(row ~= nil and f.mode ~= "charts")
        FP.PaintRow(button, f.selected == index, i)
        if row then
            for col, label in ipairs(button.labels) do label:SetText(row.columns[col] or "") end
            -- Market rows represent recipe books; other recipe rows represent
            -- their output. Gathering rows have an item ID without a recipe.
            local item = row.itemID or row.recipe
            button.icon:SetShown(item ~= nil)
            if item then button.icon:SetTexture(row.itemID and FP.ItemIcon(row.itemID) or FP.RecipeIcon(row.recipe)) end
            button.labels[1]:ClearAllPoints(); button.labels[1]:SetPoint("TOPLEFT", item and 27 or 0, 0)
            button.labels[1]:SetWidth(item and 253 or 280)
        end
    end
    local row = selected(f)
    f.controls.alts.add:SetEnabled(f.mode == "alts" and row ~= nil)
    f.controls.learn.save:SetEnabled(f.mode == "learn" and row ~= nil)
    if row then
        if f.mode == "alts" then details = FP.RecipeLabel(row.recipe) .. " / " .. FP.CrafterName(row.owner) .. "\nRecipe last seen " ..
            FP.StockTimestamp(row.at) .. "." .. (row.cached and " Log in on that character to verify and craft." or " Verified this login.") .. "\n\n" .. details
        elseif f.mode == "level" then
            if row.resaleUnknown then details = details .. "\nNo resale estimate for this step; it uses the full material cost." end
            details = details .. "\n\nAlternatives evaluated at skill " .. row.from .. ":"
            for _, alternative in ipairs(row.alternatives) do details = details .. "\n" ..
                (alternative.recipe and FP.RecipeLabel(alternative.recipe) or alternative.name) .. ": " .. alternative.crafts .. " crafts / " .. FP.CostText(alternative.netCost) end
        elseif f.mode == "learn" then
            local cost = row.learning
            details = "|cffdfb66b" .. FP.RecipeLabel(row.recipe) .. "|r\n" .. (row.recipe.sourceText or "Acquisition source not supplied by the client.") ..
                "\n" .. (row.recipe.craftWarning or "Check the native recipe for current requirements.") ..
                "\nMaterials / craft " .. FP.CostText(row.quote.materialsComplete and row.quote.cost or nil) .. "; estimated profit " .. FP.ProfitText(row.quote.profit) ..
                "\n" .. FP.Status(row.quote) .. ". " .. (row.quote.saleReason or "")
            if cost then
                details = details .. "\nLearning: " .. FP.CostText(cost.cost) .. " / " .. cost.source .. " / " .. FP.StockTimestamp(cost.at) ..
                    (cost.requiredRank and ("\nRequired skill: " .. (cost.requiredSkill or row.recipe.professionName) .. " " .. cost.requiredRank) or "") ..
                    (cost.requiredLevel and (" / character level " .. cost.requiredLevel) or "")
            end
            details = details .. (row.recoveryCrafts and ("\nRecover learning cost after ~" .. row.recoveryCrafts .. " crafts / " .. row.recoveryItems .. " output items sold.") or
                (row.recoveryHorizon and ("\nPayback not established within " .. row.recoveryHorizon .. " crafts. Use AH recipes for the detailed comparison.") or
                "\nRecovery needs a fresh learning cost and positive profit with complete sale data."))
        elseif f.mode == "gather" then details = FP.ItemLabel(row.itemID) .. ": collected " .. row.quantity .. ", directly sold " .. row.sold ..
            ", confirmed net sales " .. FP.MoneyText(row.netSales) .. ".\n\n" .. details end
    end
    if f.mode == "learn" then
        action(f, 1, "Scan selected recipe", row ~= nil and FP.ahOpen and not FP.scanner.job, function() FP.ScanPlanningItems({row.recipe}) end)
        action(f, 2, "Open native recipe", row ~= nil and not FP.Call(InCombatLockdown), function()
            FP.Call(C_TradeSkillUI and C_TradeSkillUI.OpenRecipe, row.recipe.id)
            f:Hide()
        end)
        action(f, 3, "Chart output price", row ~= nil and row.recipe.outputID ~= nil, function() FP.ShowPlanner("charts", nil, row.recipe.outputID) end)
    end
    local chartMode = f.mode == "charts"
    for _, object in ipairs({f.previous, f.pages, f.next}) do object:SetShown(not chartMode) end
    for _, object in ipairs({f.chart, f.chartHigh, f.chartLow, f.chartFrom, f.chartTo}) do object:SetShown(chartMode) end
    f.summary:SetText(summary); f.details:SetText(details); f.content:SetHeight(math.max(145, f.details:GetStringHeight() + 12))
    f.footer:SetText(footer)
    local job = FP.plannerJob
    f.status:SetText(f.mode ~= "charts" and (job and job.progress or FP.plannerMessage or "") or "")
    f.status:SetWidth(job and 460 or 550)
    f.cancel:SetShown(job ~= nil)
end

function FP.OpenPlannerView(mode, recipe, itemID)
    local f = FP.plannerFrame
    if not f then
        f = FP.Dialog("Forever Profit / Planning tools", 820, 720); FP.plannerFrame = f
        f.fpTitleIcon:SetTexture(FP.Icons.planning)
        f.skillPlans = FP.Button(f, "Profession plans", 616, -10, 153, function() FP.OpenProfessionPlans(f.professionID) end)
        FP.Surface(f, 15, -184, 790, 69)
        FP.Surface(f, 15, -257, 790, 24, "header")
        FP.Surface(f, 15, -462, 790, 156)
        f.page, f.rows, f.headers, f.actions, f.chartDays = 1, {}, {}, {}, 7
        f.tabs = {}
        for i, spec in ipairs(modes) do
            local target = spec[2]; f.tabs[target] = FP.TabButton(f, spec[1], 20 + (i - 1) * 130, -48, 122, function() FP.ShowPlanner(target) end)
        end
        makeControls(f)
        f.summary = FP.Label(f, "", 20, -190, 780); f.summary:SetHeight(60)
        local xs, widths = {0, 290, 435, 610}, {280, 135, 165, 160}
        for i = 1, 4 do f.headers[i] = FP.Label(f, "", 20 + xs[i], -262, widths[i], "GameFontNormalSmall", gold) end
        for i = 1, 5 do
            local row = CreateFrame("Button", nil, f); row:SetPoint("TOPLEFT", 20, -288 - (i - 1) * 27); row:SetSize(780, 25); row.labels = {}
            row.bg = row:CreateTexture(nil, "BACKGROUND"); row.bg:SetAllPoints()
            FP.StyleRow(row, i)
            row.icon = row:CreateTexture(nil, "ARTWORK"); row.icon:SetSize(21, 21); row.icon:SetPoint("TOPLEFT", 0, -1)
            row.icon:SetTexCoord(.07, .93, .07, .93)
            for col = 1, 4 do row.labels[col] = FP.Label(row, "", xs[col], 0, widths[col]); row.labels[col]:SetWordWrap(false) end
            row:SetScript("OnClick", function()
                f.selected = row.index
                f.scroll:SetVerticalScroll(0); FP.RefreshPlannerUI()
            end)
            row:SetScript("OnEnter", function()
                local entry = f.data and f.data[row.index]
                if entry and entry.recipe and entry.recipe.outputID and GameTooltip then
                    GameTooltip:SetOwner(row, "ANCHOR_RIGHT"); GameTooltip:SetItemByID(entry.recipe.outputID); GameTooltip:Show()
                end
            end)
            row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end); f.rows[i] = row
        end
        f.previous = FP.Button(f, "<", 20, -427, 35, function() f.page = f.page - 1; FP.RefreshPlannerUI() end)
        f.pages = FP.Label(f, "", 70, -434, 85)
        f.next = FP.Button(f, ">", 165, -427, 35, function() f.page = f.page + 1; FP.RefreshPlannerUI() end)
        f.chart = CreateFrame("Frame", nil, f); f.chart:SetPoint("TOPLEFT", 120, -270); f.chart:SetSize(650, 155)
        f.chartHigh = FP.Label(f, "", 20, -270, 95); f.chartLow = FP.Label(f, "", 20, -412, 95)
        f.chartFrom = FP.Label(f, "", 120, -435, 300); f.chartTo = FP.Label(f, "", 500, -435, 290)
        f.scroll = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate"); f.scroll:SetPoint("TOPLEFT", 20, -468); f.scroll:SetSize(748, 145)
        f.content = CreateFrame("Frame", nil, f.scroll); f.content:SetSize(748, 145); f.scroll:SetScrollChild(f.content)
        f.details = FP.Label(f.content, "", 0, 0, 735); f.details:SetSpacing(3)
        for i = 1, 3 do f.actions[i] = FP.Button(f, "", 20 + (i - 1) * 260, -625, 245, function() end) end
        f.footer = FP.Label(f, "", 20, -665, 780); f.footer:SetHeight(33)
        f.status = FP.Label(f, "", 220, -434, 550, "GameFontNormalSmall", gold)
        f.cancel = FP.Button(f, "Cancel", 695, -427, 95, function() FP.plannerJob = nil; FP.plannerMessage = "Planning cancelled."; FP.RefreshPlannerUI() end)
    end
    f.skillPlans:SetShown(FP.professionPlans ~= nil)
    f.mode, f.page, f.selected, f.selectedMarketItem = mode or "gather", 1, nil, nil
    f.title:SetText("Planning tools")
    f.recipeMarketOnly = false
    for key, tab in pairs(f.tabs) do tab:Show(); tab:SetSelected(key == f.mode) end
    FP.plannerMessage = nil
    if recipe then f.contextRecipe, f.professionID = recipe, recipe.professionID end
    if mode == "charts" then
        if recipe then f.chartRecipe, f.chartItem = recipe, recipe.outputID
        elseif itemID then f.chartRecipe, f.chartItem = nil, itemID
        elseif f.contextRecipe then f.chartRecipe, f.chartItem = f.contextRecipe, f.contextRecipe.outputID
        elseif not f.chartRecipe and not f.chartItem then f.chartRecipe = FP.db.recipes[FP.selectedID]; f.chartItem = f.chartRecipe and f.chartRecipe.outputID end
        if f.chartItem then FP.WatchChartItem(f.chartItem) end
        if f.chartRecipe then FP.RecordRecipeChart(f.chartRecipe) end
    end
    f.scroll:SetVerticalScroll(0); f:Show(); FP.RefreshPlannerUI()
end

function FP.OpenRecipeMarketView(professionID)
    return FP.OpenAuctionRecipeMarket(professionID)
end
