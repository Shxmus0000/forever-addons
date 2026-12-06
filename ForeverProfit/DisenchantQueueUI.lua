local _, FP = ...
local PAGE_SIZE = 6

local function autoLoot()
    return FP.Call(C_CVar and C_CVar.GetCVarBool or GetCVarBool, "autoLootDefault") == true
end

function FP.ShowDisenchantQueue()
    if FP.Call(InCombatLockdown) then FP.Say("Open the disenchant window after combat.");return false end
    local f = FP.disenchantQueueFrame
    if not f then
        f = FP.Dialog("Disenchant bag items", 600, 630, true);FP.disenchantQueueFrame = f
        f.fpTitleIcon:SetTexture(FP.Icons.disenchant)
        FP.Label(f, "Select the items to destroy, then click once for each disenchant.\nThe game controls cast time and loot; no repeated casting is automated.", 20, -50, 560, nil, FP.Palette.muted)
        f.status = FP.Label(f, "", 20, -89, 398, nil, FP.Palette.heading)
        FP.Label(f, "ITEMS IN YOUR BAGS", 20, -121, 400, nil, FP.Palette.heading)
        f.selectAll = FP.Button(f, "Select all", 430, -87, 150, FP.SelectAllDisenchantItems)
        f.selectPage = FP.Button(f, "Select page", 430, -115, 150, FP.SelectDisenchantPage)
        f.rows = {}
        for i = 1, PAGE_SIZE do
            local row = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
            row:SetPoint("TOPLEFT", 18, -143 - (i - 1) * 38);row:SetSize(26, 26)
            row:SetHitRectInsets(0, -534, 0, -10)
            row.icon = FP.CreateItemIcon(row, 26, 32, 0)
            row.name = FP.Label(row, "", 68, -1, 405)
            row.name:SetWordWrap(false)
            row.location = FP.Label(row, "", 68, -18, 470, nil, FP.Palette.muted)
            row.count = FP.Label(row, "", 478, -1, 80, nil, FP.Palette.price)
            row:SetScript("OnClick", function(self) FP.SelectDisenchantItem(self.data) end)
            row:SetScript("OnEnter", function(self)
                if self.data and GameTooltip then
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT");GameTooltip:SetHyperlink(self.data.link);GameTooltip:Show()
                end
            end)
            row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
            f.rows[i] = row
        end
        f.empty = FP.Label(f, "", 20, -160, 560, nil, FP.Palette.muted)
        f.previous = FP.Button(f, "Previous", 20, -376, 110, function() f.page = f.page - 1;FP.RefreshDisenchantQueueUI() end)
        f.pageText = FP.Label(f, "", 145, -382, 300)
        f.nextPage = FP.Button(f, "Next", 470, -376, 110, function() f.page = f.page + 1;FP.RefreshDisenchantQueueUI() end)
        f.summary = FP.Label(f, "", 20, -413, 560, nil, FP.Palette.heading)
        f.nextIcon = FP.CreateItemIcon(f, 26, 20, -440)
        f.nextName = FP.Label(f, "", 54, -443, 526, "GameFontNormalLarge")
        f.nextName:SetWordWrap(false)
        f.values = FP.Label(f, "", 20, -478, 560)
        -- Keep the template's native secure OnClick intact. Only PreClick checks
        -- the chosen GUID and sets targeting attributes outside combat.
        f.cast = FP.Button(f, "Disenchant next", 20, -522, 355, nil, "UIPanelButtonTemplate,SecureActionButtonTemplate")
        f.cast:RegisterForClicks("LeftButtonUp");f.cast:SetAttribute("useOnKeyDown", false)
        f.cast:SetScript("PreClick", FP.DisenchantPreClick)
        f.cast:SetScript("PostClick", FP.DisenchantPostClick)
        RegisterStateDriver(f.cast, "visibility", "[combat] hide; show")
        f.clear = FP.Button(f, "Clear selection", 390, -522, 190, FP.ClearDisenchantQueue)
        f.autoLoot = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
        f.autoLoot:SetSize(26, 26);f.autoLoot:SetPoint("TOPLEFT", 17, -556)
        FP.Label(f, "Use WoW Auto Loot (game setting)", 48, -562, 530)
        f.autoLoot:SetScript("OnClick", function(self)
            FP.Call(C_CVar and C_CVar.SetCVar or SetCVar, "autoLootDefault", self:GetChecked() and "1" or "0")
            self:SetChecked(autoLoot())
        end)
        FP.Label(f, "Auto Loot collects the result without a separate loot click.\nOnly your selected bag items are queued. Equipped items are excluded.", 20, -593, 560, nil, FP.Palette.muted)
        f.close:SetScript("OnClick", FP.CloseDisenchantQueue)
        f:HookScript("OnHide", function()
            FP.DisarmDisenchantButton();FP.disenchantQueue = nil
        end)
    end
    if not FP.disenchantQueue then
        FP.disenchantQueue = {selected = {}, done = 0, sequence = 0, dirty = true}
        f.page = 1
    end
    f:Show();FP.disenchantQueue.dirty = true;FP.DisenchantQueueTick();return true
end

function FP.RefreshDisenchantQueueUI()
    local f, job = FP.disenchantQueueFrame, FP.disenchantQueue
    if not f or not job or not f:IsVisible() or FP.Call(InCombatLockdown) then return end
    local rows, pages = job.rows or {}, math.max(1, math.ceil(#(job.rows or {}) / PAGE_SIZE))
    f.page = math.max(1, math.min(f.page or 1, pages))
    for i, button in ipairs(f.rows) do
        local row = rows[(f.page - 1) * PAGE_SIZE + i];button.data = row;button:SetShown(row ~= nil)
        if row then
            local selected = job.selected[row.guid]
            button:SetChecked(selected ~= nil);button:SetEnabled(not job.pending)
            button.icon:SetTexture(FP.ItemIcon(row.itemID, row.link))
            button.name:SetText(FP.ColorText(row.name, selected and "positive" or "body"))
            button.location:SetText("Bag " .. row.bag .. ", slot " .. row.slot .. (row.locked and " / locked" or ""))
            button.count:SetText("x" .. (selected and selected.remaining or row.count))
        end
    end
    f.empty:SetText(#rows == 0 and (job.complete and "No eligible disenchantable items in your bags." or "Loading bag item data...") or "")
    f.previous:SetEnabled(f.page > 1);f.nextPage:SetEnabled(f.page < pages)
    f.selectAll:SetEnabled(not job.pending and #rows > 0)
    f.selectPage:SetEnabled(not job.pending and #rows > 0)
    f.pageText:SetText(#rows .. " bag stacks / page " .. f.page .. " of " .. pages)
    f.summary:SetText("Selected: " .. (job.remaining or 0) .. " remaining / completed: " .. job.done)
    local nextItem = job.pending and job.pending.target or job.nextItem
    f.nextIcon:SetShown(nextItem ~= nil)
    if nextItem then
        f.nextIcon:SetTexture(FP.ItemIcon(nextItem.itemID, nextItem.link))
        f.nextName:SetText((job.pending and "Current: " or "Next: ") .. FP.ItemName(nextItem.itemID))
        local estimate = FP.DisenchantEstimate(nextItem.key, nextItem.link, FP.DisenchantMarketPrice)
        local facts = FP.ItemFacts(nextItem.link)
        f.values:SetText("Expected materials after AH cut: " .. FP.MoneyText(estimate and estimate.complete and estimate.net or nil, "estimate") ..
            "\nVendor value: " .. FP.MoneyText(facts.sellPrice, "vendor"))
    else f.nextName:SetText("Select an item above");f.values:SetText("") end
    local ready, reason = FP.DisenchantQueueReadiness()
    job.displayReady, job.displayReason = ready, reason
    f.cast:SetEnabled(ready);f.cast:SetText(ready and "Disenchant next" or reason or "Disenchant next")
    f.clear:SetEnabled(not job.pending and next(job.selected) ~= nil)
    f.autoLoot:SetChecked(autoLoot())
    f.status:SetText(FP.CanDisenchantNow() and (job.message or "Selected items will be destroyed. Choose carefully.") or
        FP.ColorText("This character must learn Disenchant to use the queue.", "warning"))
end
