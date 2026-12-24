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

function P.InBags(id)
    local count = C_Item and C_Item.GetItemCount or GetItemCount
    return count and count(id, false) or 0
end

local function ownBook()
    local api = C_TradeSkillUI
    if api and api.GetRecipeInfo and not (api.IsTradeSkillLinked and api.IsTradeSkillLinked())
        and not (api.IsTradeSkillGuild and api.IsTradeSkillGuild())
        and not (api.IsTradeSkillGuildMember and api.IsTradeSkillGuildMember())
        and not (api.IsNPCCrafting and api.IsNPCCrafting()) and not (api.IsDataSourceChanging and api.IsDataSourceChanging()) then
        return api
    end
end

local function professionID(api)
    local book = api.GetBaseProfessionInfo and api.GetBaseProfessionInfo()
    if book then return (book.parentProfessionID or 0) > 0 and book.parentProfessionID or book.professionID end
end

function P.RememberRecipes()
    local api = ownBook()
    local root = api and professionID(api)
    if not root or not api.GetAllRecipeIDs or not P.learnedRecipes then return end
    for name, recipes in pairs(P.alternatives) do
        if P.routes[name].id == root and P.Skill(name) then
            for _, id in ipairs(api.GetAllRecipeIDs() or {}) do
                if recipes[id] then
                    local info = api.GetRecipeInfo(id)
                    if info and not info.isDummyRecipe and info.learned ~= nil and (not info.recipeID or info.recipeID == id) then
                        P.learnedRecipes[id] = info.learned
                    end
                end
            end
            return
        end
    end
end

function P.Knows(spell, profession)
    local db = ForeverProfitDB
    local recipe = db and db.recipes and db.recipes[spell]
    local api = ownBook()
    if api then
        local info = api.GetRecipeInfo(spell)
        if info and not info.isDummyRecipe and (not info.recipeID or info.recipeID == spell) then
            if info.learned or (info.learned == false and profession and professionID(api) == P.routes[profession].id) then
                if P.learnedRecipes then P.learnedRecipes[spell] = info.learned end
                return info.learned
            end
        end
    end
    if C_SpellBook and C_SpellBook.IsSpellKnown and C_SpellBook.IsSpellKnown(spell) then return true end
    local cached = P.learnedRecipes and P.learnedRecipes[spell]
    if cached == nil then cached = recipe and recipe.learned == true end
    return cached == true and (not profession or P.Skill(profession) ~= nil)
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

local function learnPattern(plan, spell, name, book)
    if not book or plan.books[book] or plan.knows(spell) then return end
    local vendor = P.vendorBooks[book]
    local row = append(plan, "Learn " .. name, vendor and vendor.seller or "Read " .. P.items[book] .. ".")
    row.itemID, row.learns = book, spell
    need(plan, row, book, 1, true)
    plan.books[book] = true
end

local function tool(plan, id)
    if plan.tools[id] then return end
    plan.tools[id] = true
    if plan.countItem(id) > 0 or (plan.stock[id] or 0) > 0 then return end
    if id == 6219 or id == 10498 then tool(plan, 5956) end
    local materials = P.toolRecipes[id]
    learnPattern(plan, P.toolSpells[id], P.items[id], P.toolBooks[id])
    local row = append(plan, (materials and "Make once: " or "Bring: ") .. P.items[id], "Keep this tool in your bags.")
    row.itemID = id
    row.materials = materials
    if materials then
        row.output = id
        row.toolSpell = P.toolSpells[id]
        for mat, amount in pairs(materials) do need(plan, row, mat, amount, plan.useBags) end
    else
        need(plan, row, id, 1, false)
    end
end

function P.Training(name, skill)
    local rank = ({[75] = "Journeyman", [150] = "Expert", [225] = "Artisan"})[skill]
    if not rank then return end
    local book = skill == 150 and P.rankBooks[name]
    local quest = skill == 225 and P.artisanQuests[name]
    local destination = "city profession trainer"
    local detail = "Ask a city guard for directions to the " .. name .. " trainer."
    if book then
        detail, destination = "Read " .. P.items[book] .. " to raise your skill cap.", P.items[book]
    elseif quest then
        detail, destination = quest, "rank quest"
    elseif skill == 225 and P.artisanDirections[name] then
        local trainer = P.artisanDirections[name]
        detail, destination = trainer.detail, trainer.place or trainer[UnitFactionGroup("player")] or "trainer directions"
    end
    return "Learn " .. rank .. " " .. name, detail, book, quest, destination
end

local function rankGate(plan, name, skill, cap)
    if cap and cap > skill then return end
    local title, detail, book, quest = P.Training(name, skill)
    if not title then return end
    local row = append(plan, skill .. "  " .. title, detail)
    row.training = true
    row.itemID = book or nil
    if book then need(plan, row, book, 1, true) end
    if quest and name == "Cooking" then
        row.materials = {[7974] = 10, [12207] = 12, [8932] = 20}
        for id, count in pairs(row.materials) do need(plan, row, id, count, plan.useBags) end
    end
end

local function craft(plan, step, first, last)
    for _, id in ipairs(step.tools or P.toolsForSpell[step.spell] or {}) do tool(plan, id) end
    learnPattern(plan, step.spell, step.name, step.book)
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
    row.recipe, row.first, row.last = step, first, last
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
        countItem = opts.countItem or P.InBags, knows = opts.knows or function(id) return P.Knows(id, name) end, useBags = opts.useBags}
    local boundaries = {75, 150, 225}
    local at = first
    for _, step in ipairs(P.routes[name].steps) do
        while at < target and at < step.stop do
            local stop = math.min(target, step.stop)
            for _, boundary in ipairs(boundaries) do
                if boundary > at and boundary < stop then stop = boundary; break end
            end
            rankGate(plan, name, at, opts.cap)
            if step.spell then
                local recipe
                recipe, stop = P.SelectedRecipe(name, step, at, stop, opts.choices, plan.knows)
                craft(plan, recipe, at, stop)
                plan.steps[#plan.steps].suggested = step
            else
                if P.fieldTool[name] then tool(plan, P.fieldTool[name]) end
                local row = append(plan, string.format("%d-%d   %s", at, stop, step.name), step.area)
                row.activity, row.last = step.name, stop
            end
            at = stop
        end
        if at == target then break end
    end
    return plan
end

-- Include owned reagents and intermediate products even when their shopping
-- deficit is zero. Spell-only enchants have no auctionable output.
function P.PlanItems(plan)
    local ids = {}
    for id in pairs(plan.tools) do ids[id] = true end
    for _, step in ipairs(plan.steps) do
        if step.output then ids[step.output] = true end
        if step.itemID then ids[step.itemID] = true end
        for id in pairs(step.materials or {}) do ids[id] = true end
        for id in pairs(step.buy) do ids[id] = true end
    end
    return ids
end

-- Send whole crafts. Shopping reserves stock once across all its requests
-- and can recalculate component demand when a recipe is edited or removed.
function P.ShoppingRequests(plan)
    local requests, supplies, books = {}, {}, {}
    for _, step in ipairs(plan.steps) do
        local spell = step.spell or step.toolSpell
        if spell then
            local texture = C_Spell and C_Spell.GetSpellTexture or GetSpellTexture
            local recipe = step.recipe
            requests[#requests + 1] = {
                recipe = {id = spell, name = recipe and recipe.name or P.items[step.output],
                    outputID = step.output, outputCount = recipe and recipe.yield or 1,
                    icon = texture and texture(spell)},
                crafts = step.crafts or 1, totals = step.materials, book = books[spell],
            }
        elseif step.learns then
            if step.buy[step.itemID] then books[step.learns] = step.itemID end
        else
            for id, quantity in pairs(step.materials or step.buy) do
                supplies[id] = (supplies[id] or 0) + quantity
            end
        end
    end
    return requests, supplies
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
