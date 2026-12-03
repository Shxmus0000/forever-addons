local _, FP = ...
local PAGE_SIZE = 4

function FP.ShowEnchantQueue(page, quantity)
    page = page or FP.nativeProfessionPage
    local valid, info = FP.IsRepeatEnchantRecipe(page)
    if not valid or not page:IsVisible() or FP.ForeignProfessionOpen() or FP.ProfessionDataChanging() then
        FP.Say("Select a learned enchant in your own Enchanting profession first.");return false
    end
    if FP.Call(InCombatLockdown) then FP.Say("Open the enchant queue after combat.");return false end
    local f, job = FP.enchantQueueFrame, FP.enchantQueue
    if job and job.pending then if f then f:Show() end;return false end
    if not f then
        f = FP.Dialog("Enchant quantity", 620, 605);FP.enchantQueueFrame = f
        f.fpTitleIcon:SetTexture(FP.Icons.disenchant)
        FP.Surface(f, 14, -329, 592, 87)
        f.recipe = FP.Label(f, "", 20, -52, 580, "GameFontNormalLarge", FP.Palette.heading)
        FP.Label(f, "Applications", 20, -89, 100)
        f.quantity = FP.Entry(f, 127, -81, 65, "1")
        f.quantity:SetScript("OnTextChanged", function() if not f.syncing then FP.RefreshEnchantQueueUI() end end)
        FP.Label(f, "Same item for every application.", 212, -89, 388, nil, FP.Palette.muted)
        FP.Label(f, "CHOOSE YOUR ITEM", 20, -122, 580, nil, FP.Palette.heading)
        f.rows = {}
        for i = 1, PAGE_SIZE do
            local row = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
            row:SetPoint("TOPLEFT", 18, -147 - (i - 1) * 36);row:SetSize(26, 26)
            row:SetHitRectInsets(0, -554, 0, -8)
            row.icon = FP.CreateItemIcon(row, 26, 32, 0)
            row.name = FP.Label(row, "", 68, -1, 510);row.name:SetWordWrap(false)
            row.where = FP.Label(row, "", 68, -17, 510, nil, FP.Palette.muted)
            row:SetScript("OnClick", function(self) FP.SelectEnchantTarget(self.data) end)
            row:SetScript("OnEnter", function(self)
                if self.data and GameTooltip then GameTooltip:SetOwner(self, "ANCHOR_RIGHT");GameTooltip:SetHyperlink(self.data.link);GameTooltip:Show() end
            end)
            row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
            f.rows[i] = row
        end
        f.empty = FP.Label(f, "", 20, -159, 580, nil, FP.Palette.muted)
        f.previous = FP.Button(f, "Previous", 20, -292, 110, function() f.page = f.page - 1;FP.RefreshEnchantQueueUI() end)
        f.pageText = FP.Label(f, "", 145, -298, 300)
        f.nextPage = FP.Button(f, "Next", 490, -292, 110, function() f.page = f.page + 1;FP.RefreshEnchantQueueUI() end)
        f.icon = FP.CreateItemIcon(f, 26, 20, -334)
        f.target = FP.Label(f, "", 54, -337, 546, "GameFontNormalLarge");f.target:SetWordWrap(false)
        f.progress = FP.Label(f, "", 20, -375, 580, nil, FP.Palette.heading)
        f.cost = FP.Label(f, "", 20, -399, 580)
        f.replace = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
        f.replace:SetSize(26, 26);f.replace:SetPoint("TOPLEFT", 17, -426)
        f.replaceLabel = FP.Label(f, "Replace existing enchant in the same click", 48, -432, 552)
        f.replace:SetScript("OnClick", function(self)
            FP.db.settings.oneClickEnchants = self:GetChecked() == true;FP.RefreshEnchantQueueUI()
        end)
        f.replace:SetScript("OnEnter", function(self)
            FP.ShowHelpTooltip(self, "One click per enchant", "Enchant & replace applies the selected recipe and confirms its replacement prompt in that same click. Each application consumes materials and replaces the old enchant. Binding prompts or later confirmations still need your click. No casts or confirmations run from timers.")
        end)
        f.replace:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        f.message = FP.Label(f, "", 20, -466, 580, nil, FP.Palette.muted)
        f.cast = FP.Button(f, "Enchant next", 20, -518, 280, FP.EnchantQueueNext)
        FP.Emphasize(f.cast)
        f.reset = FP.Button(f, "Reset queue", 310, -518, 130, FP.ResetEnchantQueue)
        FP.Button(f, "Close", 450, -518, 150, FP.CloseEnchantQueue)
        FP.Label(f, "Each application consumes materials and replaces the item's existing enchant.\nBinding or delayed prompts stay manual. The queue never repeats casts automatically.", 20, -558, 580, nil, FP.Palette.muted)
        f:HookScript("OnHide", function()
            local pending = FP.enchantQueue and FP.enchantQueue.pending
            local prompt = FP.EnchantQueuePopup(pending)
            if prompt and not pending.started then prompt:Hide() end
            FP.enchantQueue = nil
        end)
    end
    if not job or job.page ~= page or job.recipeID ~= info.recipeID or job.stopped then
        job = {page = page, recipeID = info.recipeID, name = info.name, source = page.fpProfessionSource,
            character = FP.CharacterKey(), done = 0, dirty = true, rows = {}, seenCasts = {}}
        FP.enchantQueue = job
        f.page, f.syncing = 1, true;f.quantity:SetText(tostring(FP.EnchantQueueQuantity(quantity) or 1));f.syncing = nil
    end
    FP.EnchantQueueHooks();f:Show();job.dirty = true;FP.EnchantQueueTick();return true
end

function FP.RefreshEnchantQueueUI()
    local f, job = FP.enchantQueueFrame, FP.enchantQueue
    if not f or not job or not f:IsVisible() then return end
    local rows = job.rows or {}
    local pages = math.max(1, math.ceil(#rows / PAGE_SIZE));f.page = math.max(1, math.min(f.page or 1, pages))
    f.recipe:SetText(job.name or "Enchant")
    for i, button in ipairs(f.rows) do
        local row = rows[(f.page - 1) * PAGE_SIZE + i];button.data = row;button:SetShown(row ~= nil)
        if row then
            local selected = job.target and job.target.guid == row.guid
            button:SetChecked(selected == true);button:SetEnabled(not job.started and not job.pending)
            button.icon:SetTexture(FP.ItemIcon(row.itemID, row.link));button.name:SetText(FP.ColorText(row.name, selected and "positive" or "body"))
            button.where:SetText(row.where .. (row.locked and " / locked" or ""))
        end
    end
    f.empty:SetText(#rows == 0 and "No eligible equipment found in your bags or equipped slots.\nSelect your own learned enchant and wait for item data to load.\nUse the normal profession controls for vellums or other players' items." or "")
    f.previous:SetEnabled(f.page > 1);f.nextPage:SetEnabled(f.page < pages)
    f.pageText:SetText(#rows .. " items / page " .. f.page .. " of " .. pages)
    local target = job.liveTarget or job.target
    f.icon:SetShown(target ~= nil)
    f.target:SetText(target and ("Target: " .. target.name) or "Select the item above")
    if target then f.icon:SetTexture(FP.ItemIcon(target.itemID, target.link)) end
    local quantity = job.quantity or FP.EnchantQueueQuantity(f.quantity:GetText())
    f.quantity:SetEnabled(not job.started and not job.pending)
    f.progress:SetText("Completed: " .. job.done .. " / " .. (quantity or "--") .. " applications")
    local remaining = quantity and math.max(0, quantity - job.done)
    local info = FP.Call(job.page.SchematicForm.GetRecipeInfo, job.page.SchematicForm)
    local data = info and info.recipeID == job.recipeID and FP.ProfessionPriceData(info, remaining or 1)
    local cost = data and data.cost
    f.cost:SetText("Estimated base materials / remaining: " .. FP.CostText(remaining == 0 and 0 or cost and remaining and cost * remaining) ..
        (data and data.costOld and FP.ColorText(" / old prices", "warning") or ""))
    local ready, reason = FP.EnchantQueueReadiness()
    job.displayReady, job.displayReason, job.displayMessage = ready, reason, job.message
    f.message:SetText(reason or job.message or "Select your item and quantity. Click Enchant next when ready.")
    local replaceInClick = FP.db.settings.oneClickEnchants ~= false
    f.replace:SetChecked(replaceInClick);f.replace:SetEnabled(not job.pending)
    f.cast:SetEnabled(ready);f.cast:SetText(job.pending and "Enchanting / confirming..." or
        job.started and job.done >= job.quantity and "Quantity completed" or replaceInClick and "Enchant & replace" or "Enchant next")
    f.reset:SetEnabled(not job.pending and (job.started or job.stopped) == true)
    -- The native replacement confirmation must remain above the helper.
    f:SetFrameStrata(job.pending and "HIGH" or "FULLSCREEN_DIALOG")
end
