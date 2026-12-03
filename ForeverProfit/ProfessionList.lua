local _, FP = ...
local CATEGORY_ID, LIMIT = -840212, 3

local function own()
    return not FP.ProfessionDataChanging() and not FP.ForeignProfessionOpen()
end

local function infoFor(node)
    local data = node:GetData()
    local info = data.recipeInfo
    return info and (FP.Call(Professions and Professions.GetHighestLearnedRecipe, info) or info)
end

function FP.ResetProfessionRowCosts()
    FP.professionRowCosts = {}
end

-- Rows and recommendations need material costs only. Sale routes, deposits and
-- disenchant comparisons are calculated for the selected recipe page instead.
function FP.ProfessionRowCost(info)
    if not info or not own() then return end
    local recipe = info.learned and FP.db.recipes[info.recipeID] or FP.db.catalog[info.recipeID]
    if not recipe or (info.learned and not FP.IsRecipeAvailable(recipe)) then return end
    local cache = FP.professionRowCosts
    local cached = cache and cache[info.recipeID]
    if cached and cached.recipe == recipe then return cached end
    local settings = FP.Copy(FP.db.settings); settings.batch = 1
    local result = FP.CalculateMaterials(recipe, FP.GetPrice, settings)
    local data = {recipe = recipe, cost = result.materialsComplete and result.cost or nil,
        old = result.stale, manual = result.manual, limited = result.thin or result.unknownDepth}
    if cache then cache[info.recipeID] = data end
    return data
end

function FP.ProfessionRowCostText(data)
    if not data or data.cost == nil then return FP.ColorText("--", "warning") end
    local money = FP.Call(GetMoneyString, math.floor(data.cost + .5)) or FP.Money(data.cost):gsub(" 0c$", ""):gsub(" 0s$", "")
    if money == "" then money = "0c" end
    local marker = data.old and "*" or data.limited and "!" or data.manual and "~" or ""
    return FP.ColorText(money .. marker, data.old and "warning" or "cost")
end

function FP.ProfessionSkillRecommendations(provider, professionID)
    local rows, seen = {}, {}
    if not own() or not provider or not provider.EnumerateEntireRange then return rows end
    local page = FP.nativeProfessionPage
    if not page or not page:IsVisible() then return rows end
    local context = page and page.professionInfo
    local rootID = context and FP.Positive(context.parentProfessionID) and context.parentProfessionID or professionID
    local profession = FP.ownedProfessions[rootID]
    if not profession or profession.skill >= profession.maxSkill then return rows end
    for _, node in provider:EnumerateEntireRange() do
        local data, info = node:GetData(), infoFor(node)
        if info and not data.fpSkillRecommendation and not seen[info.recipeID] then
            seen[info.recipeID] = true
            if info.learned and info.canSkillUp == true and not info.disabled and not info.isDummyRecipe then
                local cost = FP.ProfessionRowCost(info)
                local ups = info.numSkillUps == nil and 1 or info.numSkillUps
                local chance = FP.SkillChance({skillUp = true, difficulty = info.relativeDifficulty,
                    maxTrivialLevel = info.maxTrivialLevel}, profession.skill, profession.skill)
                if cost and cost.recipe.professionID == rootID and FP.CanPlan(cost.recipe) and not cost.recipe.craftWarning and
                    cost.cost ~= nil and not cost.old and not cost.limited and chance and FP.Positive(ups) then
                    rows[#rows + 1] = {info = info, cost = cost.cost, chance = chance, ups = ups,
                        perPoint = cost.cost / (chance * ups)}
                end
            end
        end
    end
    table.sort(rows, function(a, b)
        if a.perPoint ~= b.perPoint then return a.perPoint < b.perPoint end
        if a.chance ~= b.chance then return a.chance > b.chance end
        if a.cost ~= b.cost then return a.cost < b.cost end
        return a.info.recipeID < b.info.recipeID
    end)
    while #rows > LIMIT do table.remove(rows) end
    return rows
end

local function remember(page, rows)
    local ids = {}; page.fpSkillRecommendations = {}
    for _, row in ipairs(rows) do
        ids[#ids + 1] = row.info.recipeID
        page.fpSkillRecommendations[row.info.recipeID] = row
    end
    return table.concat(ids, ",")
end

function FP.AddProfessionRecommendations(page, provider, professionID, collapses)
    local rows = FP.ProfessionSkillRecommendations(provider, professionID)
    page.fpSkillSignature = remember(page, rows)
    if #rows == 0 then return end
    local root, group = provider:GetRootNode(), 0
    for _, node in ipairs(root:GetNodes()) do group = math.min(group, (node:GetData().group or 1) - 1) end
    local category = root:Insert({categoryInfo = {name = "Skill recommendations", categoryID = CATEGORY_ID,
        uiOrder = 0, group = group}, group = group, fpSkillRecommendations = true})
    for _, row in ipairs(rows) do
        local info = FP.Copy(row.info); info.favoritesInstance = nil
        category:Insert({recipeInfo = info, order = 0, fpSkillRecommendation = true})
    end
    if collapses and collapses[CATEGORY_ID] then category:SetCollapsed(true) end
end

function FP.RefreshProfessionRecommendations(page)
    local scroll = page.RecipeList.ScrollBox
    if not page.Init or not page.professionInfo or not scroll.GetDataProvider then return end
    local provider = scroll:GetDataProvider()
    local rows = FP.ProfessionSkillRecommendations(provider, page.professionInfo.professionID)
    local signature = remember(page, rows)
    if signature ~= (page.fpSkillSignature or "") then
        page.fpSkillSignature = signature
        page.fpProfitRebuilding = true
        local ok, err = pcall(page.Init, page, page.professionInfo)
        page.fpProfitRebuilding = nil
        if not ok then page.fpSkillSignature = nil; error(err, 0) end
    end
end

function FP.ProfessionRecommendationDetails(info)
    local page = FP.nativeProfessionPage
    local row = info and page and page.fpSkillRecommendations and page.fpSkillRecommendations[info.recipeID]
    if not row or not own() then return end
    return "|cffdfb66bSkill recommendation|r\nEstimated material cost / skill point: " .. FP.CostText(row.perPoint) ..
        "\n" .. FP.ColorText("Ranked by material cost before resale. Skill-up assumptions: orange 100%, yellow 75%, green 25%; " ..
        tostring(row.ups) .. " point(s) on a skill-up. Actual chances can vary.", "muted")
end
