local _, FP = ...

function FP.SetBuyWheelAction(button, action)
    button:EnableMouseWheel(action ~= nil)
    button:SetScript("OnMouseWheel", action and function(self, delta)
        if delta < 0 and self:IsVisible() and self:IsEnabled() then action() end
    end or nil)
end

function FP.ShowDealBuyUI()
    local f = FP.dealBuyFrame
    if not f then
        f = FP.Dialog("Buy deals", 570, 375);FP.dealBuyFrame = f
        FP.Surface(f, 14, -76, 542, 89)
        f.icon = FP.CreateItemIcon(f, 26, 20, -50)
        f.item = FP.Label(f, "", 54, -52, 496, "GameFontNormalLarge", FP.Palette.heading)
        f.progress = FP.Label(f, "", 20, -82, 530)
        f.totals = FP.Label(f, "", 20, -112, 530);f.totals:SetSpacing(4)
        f.message = FP.Label(f, "", 20, -178, 530, nil, FP.Palette.muted);f.message:SetSpacing(3)
        f.buy = FP.Button(f, "Buy next", 20, -235, 250, FP.BuyNextDealAuction)
        f.refresh = FP.Button(f, "Refresh prices", 280, -235, 140, function() FP.RefreshDealBuy(true) end)
        f.stop = FP.Button(f, "Close", 430, -235, 120, function() f:Hide() end)
        FP.Emphasize(f.buy)
        f.chain = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
        f.chain:SetSize(26, 26);f.chain:SetPoint("TOPLEFT", 17, -269)
        f.chainLabel = FP.Label(f, "Prepare next confirmation", 48, -275, 490)
        f.chain:SetScript("OnClick", function(self)
            FP.db.settings.chainBuyConfirmations = self:GetChecked() == true
            if FP.dealBuy and not self:GetChecked() then FP.dealBuy.nextConfirmation = nil end
        end)
        f.chain:SetScript("OnEnter", function(self)
            FP.ShowHelpTooltip(self, "Prepare next confirmation", "After a successful individual buyout, show the next WoW confirmation. You still click Accept for every purchase. Changed prices, errors or old quotes require review. Bulk commodities already use one quantity confirmation.")
        end)
        f.chain:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        f.footer = FP.Label(f, "", 20, -313, 530, nil, FP.Palette.muted)
        f.skipMaterial = FP.Button(f, "Skip material", 402, -340, 148, function() FP.SkipCurrentPlanMaterial() end)
        f:HookScript("OnHide", function() if not f.suspended then FP.StopDealBuy() end end)
    end
    local job = FP.dealBuy
    FP.SetBuyWheelAction(f.buy, job.mode == "item" and job.maxUnitPrice and FP.BuyNextDealAuction or nil)
    f:Show();FP.RefreshDealBuyUI()
end

function FP.RefreshDealBuyUI()
    local f, job = FP.dealBuyFrame, FP.dealBuy
    if not f or not job then return end
    if f.suspended and (not job.pending or job.phase == "paused" or job.phase == "stopped") then
        f.suspended = nil;f:Show()
        if job.resumeDeals and FP.frame then FP.frame:Show() end
        job.resumeDeals = nil
    end
    if not f:IsVisible() then return end
    f.chain:SetChecked(FP.db.settings.chainBuyConfirmations == true)
    f.chain:SetEnabled(not job.commodity)
    f.chain:SetShown(not job.maxUnitPrice or job.mode == "disenchant")
    f.chainLabel:SetShown(not job.maxUnitPrice or job.mode == "disenchant")
    f.skipMaterial:SetShown(job.checkout ~= nil)
    f.skipMaterial:SetEnabled(not job.pending and job.phase ~= "complete" and job.phase ~= "stopped")
    f.title:SetText(job.checkout and "Buy profession plan" or
        job.mode == "item" and (job.maxUnitPrice and "Buy wishlist deal" or "Buy quantity") or job.mode == "vendor" and "Buy for vendoring" or "Buy for disenchanting")
    f.fpTitleIcon:SetTexture(FP.ThemeIcon(job.mode == "item" and "shopping" or job.mode == "vendor" and "vendor" or "disenchant"))
    f.footer:SetText(job.maxUnitPrice and ("Maximum " .. FP.CostText(job.maxUnitPrice) .. " per item\n" ..
            (job.mode == "disenchant" and "Confirm the shown quantity and total in WoW." or "Click Buy or scroll down over it. Confirm the total in WoW.")) or
        job.checkout and "Confirm the shown cost in WoW. Your next material opens after the purchase receipt." or
        job.mode == "item" and "Cheapest whole auctions first. Confirm each buyout in WoW; collect purchases from mail." or
        job.mode == "vendor" and "Confirm each purchase in WoW. Collect the items from mail, then sell to a vendor." or
        "Confirm each buyout in WoW. Purchases arrive by mail. DE values are estimates.")
    -- Keep the native buyout popup above this helper without modifying its frame.
    f:SetFrameStrata(job.pending and "HIGH" or "FULLSCREEN_DIALOG")
    f.item:SetText(job.name or FP.ItemName(job.key.itemID))
    f.icon:SetTexture(FP.ItemIcon(job.key.itemID, job.link))
    f.progress:SetText("Bought " .. job.done .. " / " .. job.requested .. " / spent " .. FP.CostText(job.spent))
    local plan, offer = job.plan, job.plan and job.plan.items[1]
    if plan then
        f.totals:SetText("Available for this batch: " .. plan.quantity .. " / remaining cost " .. FP.CostText(plan.cost) ..
            (job.mode == "disenchant" and plan.quantity > 0 and " / avg " .. FP.CostText(plan.cost / plan.quantity) .. " each" or "") ..
            (job.mode == "item" and "" or ((job.mode == "vendor" and "\nProfit at vendor: " or "\nExpected profit after AH cut: ") .. FP.ProfitText(plan.profit))) ..
            "\nNext purchase: " .. (offer and (offer.quantity .. "x for " .. FP.CostText(offer.buyoutAmount)) or "--"))
    else
        f.totals:SetText(job.phase == "complete" and FP.ColorText("Purchase quantity completed.", "positive") or
            job.phase == "scanning" and (job.mode == "item" and "Checking current buyouts for the selected item." or
                job.mode == "vendor" and "Checking current buyouts and vendor value." or "Checking current buyouts and material prices.") or
            ("Quantity still requested: " .. (job.requested - job.done)))
    end
    local ready, wait = FP.DealBuyReadiness(job)
    job.displayBuyReady, job.displayBuyWait = ready, wait
    local message = wait == "Waiting for AH..." and "Waiting for the auction house. Buy will enable automatically when ready." or
        job.phase == "scanning" and job.scan and job.scan.message or job.message or ""
    local scan = FP.scanner.job or FP.scanner.lateFull
    if scan and scan ~= job.scan then
        message = message .. (scan.purchaseHold and "\nBackground scan resumes automatically after buying." or
            "\nAH scan continues in the background.")
    end
    f.message:SetText(message)
    f.buy:SetText(job.phase == "confirming" and "Confirm in WoW popup" or
        job.pending and (job.phase == "waiting" and "Waiting..." or "Not confirmed") or
        wait or
        offer and ("Buy " .. offer.quantity .. " for " .. FP.Money(offer.buyoutAmount)) or "Buy next")
    f.buy:SetEnabled(ready)
    f.refresh:SetEnabled(FP.ahOpen and not job.pending and job.phase ~= "scanning" and job.phase ~= "complete" and job.phase ~= "stopped")
end
