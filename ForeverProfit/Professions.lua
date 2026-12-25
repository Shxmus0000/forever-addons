local _, FP = ...

function FP.ForeignProfessionOpen()
    local api = C_TradeSkillUI or {}
    for _, method in ipairs({"IsTradeSkillLinked", "IsTradeSkillGuild", "IsTradeSkillGuildMember", "IsNPCCrafting"}) do
        if type(api[method]) == "function" then
            local ok, result = pcall(api[method])
            if not ok or result then return true end
        end
    end
    return false
end

function FP.ProfessionDataChanging()
    local method = C_TradeSkillUI and C_TradeSkillUI.IsDataSourceChanging
    if type(method) ~= "function" then return false end
    local ok, changing = pcall(method)
    return not ok or changing == true
end

function FP.IsRecordedRecipe(recipe)
    return recipe and FP.professionsReady and recipe.learned == true and
        FP.ownedProfessions[recipe.professionID] ~= nil
end

function FP.IsRecipeAvailable(recipe)
    return FP.IsRecordedRecipe(recipe) and FP.recipeSession[recipe.id] == true
end

-- Shopping only needs the recorded ingredients. Crafting, ledger entries and
-- automatic prerequisite choices still require this session's learned flag.
local function hasIngredients(recipe)
    return not recipe.loading and not recipe.costUnsupported and type(recipe.reagents) == "table" and #recipe.reagents > 0
end

function FP.CanShop(recipe)
    return FP.IsRecordedRecipe(recipe) and hasIngredients(recipe)
end

function FP.CanPlan(recipe)
    return FP.IsRecipeAvailable(recipe) and hasIngredients(recipe)
end

function FP.MatchesProfession(recipe)
    return not FP.professionFilter or recipe.professionID == FP.professionFilter
end

function FP.ProfessionList()
    local list = {}
    for _, profession in pairs(FP.ownedProfessions or {}) do list[#list + 1] = profession end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

function FP.RefreshProfessions()
    if type(GetProfessions) ~= "function" or type(GetProfessionInfo) ~= "function" then
        FP.professionsReady = false
        FP.scanMessage = "Profession list is unavailable. Open your profession window and try Refresh recipes."
        return false
    end
    local result = { pcall(GetProfessions) }
    if not result[1] then FP.professionsReady = false; return false end
    local owned, signature = {}, {}
    -- Seven return slots may contain holes (e.g. no second primary profession).
    for index = 2, 8 do
        local skillIndex = result[index]
        if skillIndex then
            local name, icon, rank, maxRank, _, offset, skillID = FP.Call(GetProfessionInfo, skillIndex)
            if not name or not FP.Positive(skillID) then FP.professionsReady = false; return false end
            local entry = FP.db.professions[skillID] or { id = skillID }
            entry.name, entry.icon, entry.skill, entry.maxSkill = name, icon, rank or 0, maxRank or 0
            entry.active, entry.seen = true, time()
            local details = FP.Call(C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoBySkillLineID, skillID)
            entry.professionEnum = details and details.profession
            local spell = offset and FP.Call(C_SpellBook and C_SpellBook.GetSpellBookItemInfo,
                offset + 1, Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0)
            if spell and spell.spellID then
                entry.openSpell = spell.spellID
                entry.canOpen = FP.Call(C_TradeSkillUI and C_TradeSkillUI.CanTradeSkillShowCraftingUI, spell.spellID)
            end
            FP.db.professions[skillID], owned[skillID] = entry, entry
            signature[#signature + 1] = skillID
        end
    end
    table.sort(signature)
    local key = table.concat(signature, ":")
    local now = GetTime()
    local stable = key == FP.rosterSignature and now - (FP.rosterSeenAt or now) >= 0.75
    if key ~= FP.rosterSignature then
        FP.rosterSignature, FP.rosterSeenAt = key, now
        FP.discoveryDue = now + 0.3
    end
    FP.ownedProfessions, FP.professionsReady = owned, true
    for id, entry in pairs(FP.db.professions) do if not owned[id] then entry.active = false end end
    -- Hide absent professions immediately; delete old recipes only after a stable nonempty roster.
    -- An empty/unloaded login list never destroys the saved recipe cache.
    if stable and #signature > 0 then
        for id, recipe in pairs(FP.db.recipes) do
            if not owned[recipe.professionID] then
                FP.db.recipes[id], FP.db.plan[id], FP.recipeSession[id] = nil, nil, nil
            end
        end
    end
    if FP.professionFilter and not owned[FP.professionFilter] then FP.professionFilter = nil end
    if not stable then FP.rosterCheckDue = now + 1 end
    FP.ArchiveProfessions()
    return true
end

function FP.RecipeProfession(recipeID, hint)
    local info = FP.Call(C_TradeSkillUI and C_TradeSkillUI.GetProfessionInfoByRecipeID, recipeID)
    if info then
        local id = FP.Positive(info.parentProfessionID) and info.parentProfessionID or info.professionID
        if FP.ownedProfessions[id] then return id, info.professionID end
        -- A returned foreign profession must never be replaced by a guessed owner.
        return nil
    end
    local recorded = FP.db.recipes[recipeID]
    if recorded then
        if FP.ownedProfessions[recorded.professionID] then
            return recorded.professionID, recorded.skillLineID or recorded.professionID
        end
        return nil
    end
    if hint and FP.ownedProfessions[hint] then return hint, hint end
end

function FP.ScheduleDiscovery(recipeID, itemDataOnly)
    -- Item-cache notifications must not reset the bounded retry allowance, or
    -- unrelated AH item data can keep an incomplete profession scanning forever.
    if itemDataOnly and (FP.discoveryRetries or 0) >= 4 then return end
    if not itemDataOnly then FP.discoveryRetries = 0 end
    if recipeID then
        FP.newRecipeIDs = FP.newRecipeIDs or {}
        FP.newRecipeIDs[recipeID] = true
    end
    FP.discoveryDue = math.min(FP.discoveryDue or math.huge, GetTime() + 0.3)
end

function FP.SortRecipeEntries(entries, queryClient)
    -- maxTrivialLevel is the profession skill threshold used by the native list.
    -- Do not confuse it with the character level needed to equip the output.
    for _, entry in ipairs(entries) do
        local recipe = entry.recipe or FP.db.recipes[entry.id] or {}
        local info = queryClient and FP.Call(C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo, entry.id) or nil
        local level = info and info.maxTrivialLevel or recipe.maxTrivialLevel
        local itemLevel = info and info.itemLevel or recipe.itemLevel
        entry.scanLevel = type(level) == "number" and level >= 0 and level or -1
        entry.scanItemLevel = type(itemLevel) == "number" and itemLevel >= 0 and itemLevel or -1
        entry.scanID = entry.id or recipe.id
    end
    table.sort(entries, function(a, b)
        if a.scanLevel ~= b.scanLevel then return a.scanLevel > b.scanLevel end
        if a.scanItemLevel ~= b.scanItemLevel then return a.scanItemLevel > b.scanItemLevel end
        if a.scanID ~= b.scanID then return a.scanID < b.scanID end
        return (a.owner or "") < (b.owner or "")
    end)
    return entries
end

function FP.BeginDiscovery()
    if FP.FullScanActive() then return false end
    if not FP.RefreshProfessions() then return false end
    if FP.ForeignProfessionOpen() or FP.ProfessionDataChanging() then return false end
    local api, entries, seen = C_TradeSkillUI or {}, {}, {}
    local function add(id, hint)
        if FP.Positive(id) and not seen[id] then
            seen[id] = true
            entries[#entries + 1] = {id = id, hint = hint}
        end
    end
    for _, profession in ipairs(FP.ProfessionList()) do
        local ids = FP.Call(api.GetProfessionSpells, profession.id)
        if (type(ids) ~= "table" or #ids == 0) and profession.professionEnum ~= nil then
            ids = FP.Call(api.GetProfessionSpells, profession.professionEnum, profession.id)
        end
        if type(ids) == "table" then
            for _, id in ipairs(ids) do add(id, profession.id) end
            profession.discoverySource = "known spells"
        end
    end
    -- Recheck saved recipes for crafting. AH price scans can already use the recorded schematics.
    for id, recipe in pairs(FP.db.recipes) do
        if FP.ownedProfessions[recipe.professionID] then add(id, recipe.professionID) end
    end
    for id in pairs(FP.newRecipeIDs or {}) do add(id) end
    FP.SortRecipeEntries(entries, true)
    FP.discoveryJob = { entries = entries, index = 1, read = 0, pending = 0 }
    return true
end

function FP.DiscoverySummary()
    local count, professions = 0, 0
    for _ in pairs(FP.ownedProfessions or {}) do professions = professions + 1 end
    for _, recipe in pairs(FP.db.recipes) do if FP.IsRecordedRecipe(recipe) then count = count + 1 end end
    return string.format("%d professions detected; %d learned recipes recorded. Professions shows any data still needed.", professions, count)
end

function FP.ProfessionTick()
    if FP.FullScanActive() then
        if FP.visibleRecipeScan then FP.visibleRecipeScan.pausedAt = FP.visibleRecipeScan.pausedAt or GetTime() end
        return
    end
    if FP.visibleRecipeScan then FP.VisibleRecipeScanTick(); return end
    local now = GetTime()
    if FP.rosterCheckDue and now >= FP.rosterCheckDue then
        FP.rosterCheckDue = nil
        FP.RefreshProfessions()
        FP.Refresh()
    end
    if FP.discoveryDue and now >= FP.discoveryDue and not FP.discoveryJob then
        FP.discoveryDue = nil
        if not FP.BeginDiscovery() then
            if (FP.discoveryRetries or 0) < 4 then
                FP.discoveryRetries = (FP.discoveryRetries or 0) + 1
                FP.discoveryDue = now + 2
            end
            return
        end
    end
    local job = FP.discoveryJob
    if not job then return end
    if FP.ForeignProfessionOpen() then FP.discoveryJob = nil; return end
    if FP.ProfessionDataChanging() then return end
    for _ = 1, 20 do
        local entry = job.entries[job.index]
        if not entry then
            FP.discoveryJob = nil
            FP.QueueRecipeScan()
            FP.scanMessage = FP.DiscoverySummary()
            if FP.scanner and not FP.scanner.job and not FP.scanner.fullFailure and not FP.FullScanActive() then FP.scanner.message = FP.scanMessage end
            FP.Refresh()
            if (job.pending > 0 or FP.HasPendingRecipeData()) and (FP.discoveryRetries or 0) < 4 then
                FP.discoveryRetries = (FP.discoveryRetries or 0) + 1
                FP.discoveryDue = now + 2
            end
            return
        end
        local ready, reason = FP.ReadRecipe(entry.id, entry.hint)
        if ready then
            job.read = job.read + 1
            if FP.newRecipeIDs then FP.newRecipeIDs[entry.id] = nil end
        elseif reason == "loading" then job.pending = job.pending + 1 end
        job.index = job.index + 1
    end
end

function FP.OpenProfession(id)
    if FP.Call(InCombatLockdown) then FP.Say("Open professions after combat."); return false end
    if not FP.ownedProfessions[id] then return false end
    local opened = FP.Call(C_TradeSkillUI and C_TradeSkillUI.OpenTradeSkill, id)
    if opened then
        FP.professionOpen = true
        FP.ownedProfessions[id].canOpen = true
        FP.ScheduleDiscovery()
        return true
    end
    FP.scanMessage = "This skill has no available crafting window, or its data is not ready yet."
    if not FP.scanner.job and not FP.scanner.fullFailure and not FP.FullScanActive() then FP.scanner.message = FP.scanMessage end
    FP.Refresh()
    return false
end
