local _, P = ...

function P.Skill(profession)
    if not GetProfessions or not GetProfessionInfo then return end
    local slots = {GetProfessions()}
    for i = 1, 7 do
        if slots[i] then
            local name, _, rank, cap, _, _, id = GetProfessionInfo(slots[i])
            if id == P.routes[profession].id or name == profession then return rank, cap end
            local detail = id and C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoBySkillLineID
                and C_TradeSkillUI.GetProfessionInfoBySkillLineID(id)
            if detail and detail.parentProfessionID == P.routes[profession].id then return rank, cap end
        end
    end
end

local function inBags(id)
    local count = C_Item and C_Item.GetItemCount or GetItemCount
    return count and count(id, false) or 0
end

local function learned(spell)
    local db = ForeverProfitDB
    local recipe = db and db.recipes and db.recipes[spell]
    local api = C_TradeSkillUI
    if api and api.GetRecipeInfo and not (api.IsTradeSkillLinked and api.IsTradeSkillLinked())
        and not (api.IsTradeSkillGuild and api.IsTradeSkillGuild()) then
        local info = api.GetRecipeInfo(spell)
        if info and info.learned ~= nil then return info.learned end
    end
    return recipe and recipe.learned == true
end

function P.Crafts(step, first, last)
    local expected = 0
    for rank = first, last - 1 do
        local chance = rank < step.yellow and 1 or (step.grey - rank) / (step.grey - step.yellow)
        expected = expected + 1 / chance
    end
    return math.ceil(expected - 0.000001), last > step.yellow
end

local function append(plan, title, detail)
    local row = {title = title, detail = detail, buy = {}}
    plan.steps[#plan.steps + 1] = row
    return row
end

local function need(plan, row, id, amount, useBags)
    if plan.stock[id] == nil then
        plan.stock[id] = useBags and plan.countItem(id) or 0
    end
    local use = math.min(amount, plan.stock[id])
    plan.stock[id] = plan.stock[id] - use
    local retained = use
    for _, lot in ipairs(plan.produced[id] or {}) do
        if retained == 0 then break end
        local take = math.min(retained, lot.left)
        lot.left, retained = lot.left - take, retained - take
        lot.step.keep = (lot.step.keep or 0) + take
    end
    local buy = amount - use
    if buy > 0 then
        plan.shopping[id] = (plan.shopping[id] or 0) + buy
        row.buy[id] = (row.buy[id] or 0) + buy
    end
end

local function tool(plan, id)
    if plan.tools[id] then return end
    plan.tools[id] = true
    if plan.countItem(id) > 0 then return end
    if id == 6219 then tool(plan, 5956) end -- Making the spanner requires a hammer.
    local materials = P.toolRecipes[id]
    local row = append(plan, (materials and "Make once: " or "Bring: ") .. P.items[id], "Keep this tool in your bags.")
    row.materials = materials
    if materials then
        row.output = id
        for mat, amount in pairs(materials) do need(plan, row, mat, amount, plan.useBags) end
    else
        need(plan, row, id, 1, false)
    end
end

local function rankGate(plan, name, skill, cap)
    if (skill ~= 75 and skill ~= 150 and skill ~= 225) or (cap and cap > skill) then return end
    local rank = ({[75] = "Journeyman", [150] = "Expert", [225] = "Artisan"})[skill]
    local book = skill == 150 and P.rankBooks[name]
    local quest = skill == 225 and P.artisanQuests[name]
    local detail = "Visit a " .. name .. " trainer before gaining more skill."
    if book then detail = "Read " .. P.items[book] .. " to raise your skill cap."
    elseif quest then detail = quest
    elseif skill == 225 and name == "Enchanting" then detail = "Train with Annora inside Uldaman." end
    local row = append(plan, skill .. "  Learn " .. rank .. " " .. name, detail)
    if book then need(plan, row, book, 1, true) end
    if quest and name == "Cooking" then
        row.materials = {[7974] = 10, [12207] = 12, [8932] = 20}
        for id, count in pairs(row.materials) do need(plan, row, id, count, plan.useBags) end
    end
end

local function craft(plan, step, first, last)
    for _, id in ipairs(P.toolsForSpell[step.spell] or {}) do tool(plan, id) end
    if step.book and not plan.books[step.book] and not plan.knows(step.spell) then
        local vendor = P.vendorBooks[step.book]
        local row = append(plan, "Learn " .. step.name, vendor and vendor.seller or "Read " .. P.items[step.book] .. ".")
        need(plan, row, step.book, 1, true)
        plan.books[step.book] = true
    end
    local crafts, estimate = P.Crafts(step, first, last)
    local title = string.format("%d-%d   %s%d x %s", first, last, estimate and "~" or "", crafts, step.name)
    local detail
    if not step.book and not plan.seen[step.spell] and not plan.knows(step.spell) then
        local fee = ForeverProfitDB and ForeverProfitDB.learningCosts and ForeverProfitDB.learningCosts[step.spell]
        if fee and type(fee.cost) == "number" then
            detail = string.format("Learn from a trainer. Recorded fee %s (%s).", P.Money(fee.cost), fee.source or "Forever Profit")
        elseif step.spell == 10548 then
            detail = "Learn from Drakk Stonehand or Hahrana Ironhide. Base trainer fee 40s."
        elseif first > 1 then
            detail = "Learn this recipe from a profession trainer if needed."
        end
    end
    plan.seen[step.spell] = true
    local row = append(plan, title, detail)
    row.crafts, row.spell, row.materials = crafts, step.spell, {}
    for id, count in pairs(step.mats) do
        row.materials[id] = count * crafts
        need(plan, row, id, count * crafts, plan.useBags)
    end
    if step.output then
        -- A later step can only spend components already produced in this range.
        if plan.stock[step.output] == nil then
            plan.stock[step.output] = plan.useBags and plan.countItem(step.output) or 0
        end
        plan.stock[step.output] = plan.stock[step.output] + crafts * step.yield
        row.output = step.output
        local lots = plan.produced[step.output] or {}
        lots[#lots + 1] = {step = row, left = crafts * step.yield}
        plan.produced[step.output] = lots
    end
end

function P.Build(name, first, target, opts)
    assert(P.routes[name] and first >= 1 and first <= target and target <= 300)
    opts = opts or {}
    local plan = {steps = {}, shopping = {}, stock = {}, produced = {}, tools = {}, books = {}, seen = {},
        countItem = opts.countItem or inBags, knows = opts.knows or learned, useBags = opts.useBags}
    local boundaries = {75, 150, 225}
    local at = first
    for _, step in ipairs(P.routes[name].steps) do
        while at < target and at < step.stop do
            local stop = math.min(target, step.stop)
            for _, boundary in ipairs(boundaries) do
                if boundary > at and boundary < stop then stop = boundary; break end
            end
            rankGate(plan, name, at, opts.cap)
            if step.spell then craft(plan, step, at, stop)
            else
                if P.fieldTool[name] then tool(plan, P.fieldTool[name]) end
                append(plan, string.format("%d-%d   %s", at, stop, step.name), step.area)
            end
            at = stop
        end
        if at == target then break end
    end
    return plan
end

function P.CostPlan(plan, market)
    local result = {lines = {}, costs = {}, total = 0, missing = 0}
    local cumulative = {}
    for id, amount in pairs(plan.shopping) do
        local cost, source = P.Price(market, id, amount)
        result.lines[#result.lines + 1] = {id = id, amount = amount, cost = cost, source = source}
        if cost then result.total = result.total + cost else result.missing = result.missing + 1 end
    end
    for i, step in ipairs(plan.steps) do
        local price, complete = 0, true
        for id, amount in pairs(step.buy) do
            local previous = cumulative[id] or 0
            local before = P.Price(market, id, previous)
            local after = P.Price(market, id, previous + amount)
            if before and after then price = price + after - before else complete = false end
            cumulative[id] = previous + amount
        end
        if complete then result.costs[i] = price end
    end
    table.sort(result.lines, function(a, b) return P.items[a.id] < P.items[b.id] end)
    return result
end
