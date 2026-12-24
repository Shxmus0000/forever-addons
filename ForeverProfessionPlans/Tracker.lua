local _, P = ...
local pin

function P.NextCraft(name, target)
    local skill, cap = P.Skill(name)
    if not skill then return "Learn " .. name, "Ask a city guard for directions to a " .. name .. " trainer." end
    if skill == cap and skill <= target and skill < 300 then
        local training, directions, _, _, destination = P.Training(name, skill)
        if training then return training .. " · " .. destination, directions end
    end
    if skill >= target then return name .. " · target " .. target .. " reached", "Open the planner to choose a new target." end
    local stop = P.Milestone(skill, target, cap)
    local plan = P.Build(name, skill, stop, {cap = cap, useBags = true, choices = ForeverProfessionPlansDB.choices[name]})
    for _, row in ipairs(plan.steps) do
        if row.training then return row.title, row.detail end
        if row.toolSpell then return "Make " .. P.items[row.output] .. " · next stop " .. stop, row.detail, row.toolSpell, row.output end
        if row.recipe then
            local ready = P.BagCrafts(row.recipe.mats)
            for _, tool in ipairs(row.recipe.tools or P.toolsForSpell[row.spell] or {}) do
                if P.InBags(tool) == 0 then ready = 0 end
            end
            local known = P.Knows(row.spell, name)
            local action = known and (ready .. (ready == 1 and " craft ready" or " crafts ready")) or "learn recipe"
            return row.recipe.name .. " · " .. action .. " · next stop " .. stop,
                row.detail or "Click to open the recipe.", row.spell, row.output, row.recipe.name
        end
        if row.activity then return row.activity .. " · next stop " .. stop, row.detail end
    end
end

function P.UpdatePin(db, open)
    local saved = db and db.pin
    if not (type(saved) == "table" and P.routes[saved.profession] and type(saved.target) == "number"
        and saved.target >= 1 and saved.target <= 300) then
        if pin then pin:Hide() end
        return
    end
    if not pin then
        pin = CreateFrame("Button", "ForeverProfessionPlansPin", UIParent, "BackdropTemplate")
        pin:SetSize(345, 26)
        pin:SetClampedToScreen(true)
        P.SuiteUI.surface(pin)
        pin.label = pin:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        pin.label:SetPoint("CENTER")
        pin:SetScript("OnEnter", function(self)
            local tip = P.SuiteUI.beginTooltip(self)
            if tip then
                tip:SetText(self.label:GetText())
                tip:AddLine(self.detail, 1, 0.86, 0.64, true)
                tip:Show()
            end
        end)
        pin:SetScript("OnLeave", P.SuiteUI.hideTooltip)
        pin:SetScript("OnHide", P.SuiteUI.hideTooltip)
        pin:SetScript("OnClick", function(self, button)
            if P.ShiftSearch(button, self.itemID, self.recipeName) then return end
            if self.spell and not (InCombatLockdown and InCombatLockdown()) then
                if not ProfessionsUtil and ProfessionsFrame_LoadUI then ProfessionsFrame_LoadUI() end
                if ProfessionsUtil and ProfessionsUtil.OpenProfessionFrameToRecipe
                    and ProfessionsUtil.OpenProfessionFrameToRecipe(self.spell) then
                    if ProfessionsFrame and ProfessionsFrame.CraftingPage then
                        ProfessionsFrame.CraftingPage:Show()
                        ProfessionsFrame:RefreshRightTabs()
                    end
                    return
                end
            end
            local navigate = ForeverProfitPlansAPI and ForeverProfitPlansAPI.Open or open
            navigate({profession = self.profession, first = P.Skill(self.profession) or 1, target = self.target})
        end)
    end
    local tracker = ObjectiveTrackerFrame or WatchFrame
    pin:ClearAllPoints()
    if tracker then pin:SetPoint("BOTTOMRIGHT", tracker, "TOPLEFT", -4, 3)
    else pin:SetPoint("RIGHT", UIParent, "RIGHT", -28, 92) end
    local title, detail, spell, itemID, recipeName = P.NextCraft(saved.profession, saved.target)
    pin.itemID, pin.recipeName = itemID, recipeName
    pin.spell, pin.detail, pin.profession, pin.target = spell, detail, saved.profession, saved.target
    pin.label:SetText(title)
    pin:SetWidth(math.max(160, pin.label:GetStringWidth() + 20))
    pin:Show()
end
