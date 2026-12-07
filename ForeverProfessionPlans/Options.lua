local _, P = ...

function P.Milestone(first, target, cap)
    if cap and cap > first then return math.min(target, cap) end
    return math.min(target, (math.floor(first / 75) + 1) * 75)
end

-- Choices are half-open skill intervals. Editing a preview preserves both
-- sides of an earlier selection and never changes the bundled route.
function P.WithChoice(choices, first, last, spell)
    local result = {}
    local function add(a, b, id)
        if a < b then result[#result + 1] = {first = a, last = b, spell = id} end
    end
    for _, old in ipairs(choices or {}) do
        add(old.first, math.min(first, old.last), old.spell)
        add(math.max(last, old.first), old.last, old.spell)
    end
    if spell then add(first, last, spell) end
    table.sort(result, function(a, b) return a.first < b.first end)
    return result
end

function P.SelectedRecipe(name, suggested, first, last, choices, knows)
    for _, choice in ipairs(choices or {}) do
        if choice.first >= last then break end
        if choice.last > first then
            local recipe = P.alternatives[name][choice.spell]
            if recipe and recipe.min <= choice.first and choice.last <= recipe.grey and knows(choice.spell) then
                if choice.first > first then return suggested, choice.first end
                return recipe, math.min(last, choice.last)
            end
        end
    end
    return suggested, last
end

function P.BagCrafts(materials, count)
    count = count or P.InBags
    local ready
    for id, qty in pairs(materials) do
        local crafts = math.floor(count(id) / qty)
        ready = math.min(ready or crafts, crafts)
    end
    return ready or 0
end

function P.Compare(name, row, market, knows, count)
    knows = knows or function(id) return P.Knows(id, name) end
    count = count or P.InBags
    local options = {}
    local function add(recipe, known)
        local crafts = P.Crafts(recipe, row.first, row.last)
        local total, missing = 0
        for id, qty in pairs(recipe.mats) do
            local price = P.Price(market, id, crafts * qty)
            if price then total = total + price else missing = true end
        end
        local book = not known and recipe.book
        options[#options + 1] = {recipe = recipe, ready = P.BagCrafts(recipe.mats, count),
            perPoint = not missing and math.floor(total / (row.last - row.first) + 0.5) or nil,
            learning = known and "Already learned" or book and ((count(book) > 0 and "Read owned " or "Needs ") .. P.items[book])
                or "Learn from a trainer"}
    end
    add(row.suggested, knows(row.suggested.spell))
    for spell, recipe in pairs(P.alternatives[name]) do
        if spell ~= row.suggested.spell and recipe.min <= row.first and recipe.grey >= row.last and knows(spell) then
            add(recipe, true)
        end
    end
    table.sort(options, function(a, b)
        if (a.recipe == row.suggested) ~= (b.recipe == row.suggested) then return a.recipe == row.suggested end
        if a.perPoint ~= b.perPoint then return (a.perPoint or math.huge) < (b.perPoint or math.huge) end
        if a.recipe.name ~= b.recipe.name then return a.recipe.name < b.recipe.name end
        return a.recipe.spell < b.recipe.spell
    end)
    return options
end

function P.ParseGold(text)
    local whole, fraction = tostring(text or ""):lower():match("^%s*(%d+)%.?(%d*)%s*g?%s*$")
    if not whole or #fraction > 4 or tonumber(whole) > 100000000 then return end
    return tonumber(whole) * 10000 + tonumber((fraction .. "0000"):sub(1, 4))
end

local function memoize(read)
    local cache = {}
    return function(id)
        if cache[id] == nil then cache[id] = read(id) or false end
        return cache[id]
    end
end

function P.Budget(name, first, target, budget, market, opts)
    -- Each longer prefix only adds purchases. Components made earlier, bag
    -- stock and price tiers all come from the same planner used for checkout.
    local snapshot = {cap = opts.cap, useBags = opts.useBags, choices = opts.choices,
        countItem = memoize(opts.countItem or P.InBags),
        knows = memoize(opts.knows or function(id) return P.Knows(id, name) end)}
    local function cost(stop)
        return P.CostPlan(P.Build(name, first, stop, snapshot), market)
    end
    local low, high = first, target
    while low < high do
        local mid = math.ceil((low + high) / 2)
        local quote = cost(mid)
        if quote.missing == 0 and quote.total <= budget then low = mid else high = mid - 1 end
    end
    return low, cost(low), low < target and cost(low + 1) or nil
end
