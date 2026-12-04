local _, B = ...

function B.createRunWindow(parent,label,button,surface,onProfession)
    local f=CreateFrame("Frame",nil,parent,"BackdropTemplate")
    f:SetPoint("TOPLEFT",parent,"TOPLEFT",12,-96)
    f:SetSize(786,474)
    f:SetFrameLevel(parent:GetFrameLevel()+5)
    f:EnableMouse(true)
    surface(f,"panel")
    f:Hide()
    f.page,f.tab=1,"runs"
    local rows={}
    local render
    local function selectTab(tab)
        f.tab,f.page=tab,1
        render()
    end
    f.runs=button(f,"Gear runs",8,8,100,function() selectTab("runs") end)
    f.enchants=button(f,"Enchants",110,8,100,function() selectTab("enchants") end)
    f.shopping=button(f,"Shopping",212,8,100,function() selectTab("shopping") end)
    f.crafting=button(f,"Use materials",388,8,155,function()
        f.info.state.buyFinished=not f.info.state.buyFinished
        render()
    end)
    f.owned=button(f,"Use bag materials",549,8,221,function()
        f.info.state.useOwned=not f.info.state.useOwned
        render()
    end)
    f.summary=label(f,"GameFontHighlight",12,43,755)
    f.summary:SetHeight(42)
    for i=1,4 do
        local r=CreateFrame("Button",nil,f,"BackdropTemplate")
        r:SetPoint("TOPLEFT",f,"TOPLEFT",8,-(95+(i-1)*78))
        r:SetSize(770,73)
        surface(r,"row")
        r.title=label(r,"GameFontNormal",9,7,642)
        r.title:SetWordWrap(false)
        r.detail=label(r,"GameFontHighlightSmall",9,27,548)
        r.detail:SetHeight(41)
        r.detail:SetJustifyV("TOP")
        r.action=button(r,"Acquired",650,5,112,function()
            local entry=r.entry
            if entry and entry.key then
                f.info.state.done[entry.key]=not f.info.state.done[entry.key]
                render()
            end
        end)
        r.nextEnchant=button(r,"Next enchant",566,42,196,function()
            local entry=r.entry
            if not entry or not entry.enchant then return end
            local index=1
            for n,option in ipairs(entry.options) do
                if option.enchant.spell==entry.enchant.spell then index=n%#entry.options+1 end
            end
            f.info.state.enchants[entry.gearKey]=entry.options[index].enchant.spell
            render()
        end)
        r.price=CreateFrame("EditBox",nil,r,"InputBoxTemplate")
        r.price:SetPoint("TOPLEFT",r,"TOPLEFT",577,-36)
        r.price:SetSize(110,24)
        r.price:SetAutoFocus(false)
        r.price:SetMaxLetters(16)
        r.priceLabel=label(r,"GameFontHighlightSmall",572,21,116)
        r.priceLabel:SetText("Gold per unit")
        local function save()
            if B.savePrice(r.entry.key,r.price:GetText()) then
                r.price:ClearFocus()
                render()
            else
                f.summary:SetText("Enter a non-negative price in gold. Decimals are accepted. Clear the field to use an available quote.")
            end
        end
        r.save=button(r,"Save",695,36,67,save)
        r.price:SetScript("OnEnterPressed",save)
        r.price:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
        r:SetScript("OnEnter",function()
            if not GameTooltip or not r.entry then return end
            GameTooltip:SetOwner(r,"ANCHOR_RIGHT")
            GameTooltip:SetText(r.entry.title)
            if r.entry.id then
                local planned=r.entry.slot and f.info.set[r.entry.slot]
                B.addItemScore(GameTooltip,r.entry.id,nil,r.entry.slot,planned)
            end
            GameTooltip:AddLine(r.fullDetail,1,1,1,true)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave",function() if GameTooltip then GameTooltip:Hide() end end)
        rows[i]=r
    end
    f.previous=button(f,"Previous",8,414,90,function() f.page=f.page-1; render() end)
    f.next=button(f,"Next",102,414,90,function() f.page=f.page+1; render() end)
    f.pageText=label(f,"GameFontHighlightSmall",207,421,120)
    f.profession=button(f,"Current professions",390,414,243,function() onProfession() end)
    f.close=button(f,"Back to gear",645,414,130,function() f:Hide() end)
    label(f,"GameFontHighlightSmall",12,449,760,B.SuiteUI.colors.muted):SetText(
        "Hover for full details. Target plans assume profession training and Fishing. Mark each piece and enchant as obtained.")
    f.rows=rows
    render=function()
        if not f.info then return end
        local info=f.info
        local plan=B.runPlan(info.set,info.ctx,info.profile,info.mode,info.state)
        f.plan=plan
        for _,tab in ipairs({"runs","enchants","shopping"}) do
            B.SuiteUI.selectButton(f[tab], f.tab == tab)
        end
        local entries=plan[f.tab]
        local pages=math.max(1,math.ceil(#entries/4))
        f.page=math.max(1,math.min(pages,f.page))
        f.summary:SetText(("Level %d • %s • %s\nPriced estimate %s • %d unpriced entries • %d Honor"):format(
            info.ctx.level,info.profile[1],info.mode,B.money(plan.subtotal),plan.unknown,plan.honor))
        f.crafting:SetText(info.state.buyFinished and "Buy finished crafts" or "Use craft materials")
        f.owned:SetText(info.state.useOwned and "Subtract bags + bank" or "Budget all materials")
        f.profession:SetEnabled(true)
        local prof=B.professions[(info.professionIndex or 1)]
        f.profession:SetText(prof[2])
        f.pageText:SetText(("%d / %d"):format(f.page,pages))
        f.previous:SetEnabled(f.page>1)
        f.next:SetEnabled(f.page<pages)
        for i,r in ipairs(rows) do
            local entry=entries[(f.page-1)*4+i]
            r.entry=entry
            if entry then
                r:Show()
                local text=entry.detail
                if f.tab=="runs" then text=entry.group.."\n"..text end
                if f.tab=="shopping" then
                    text=("%d needed (%d total, %d owned) • %s%s\n%s"):format(entry.need,entry.quantity,
                        entry.owned,entry.priceLabel,entry.total and " • "..B.money(entry.total) or "",text)
                end
                r.title:SetWidth(f.tab=="shopping" and 750 or 636)
                r.title:SetText((entry.done and "|cff80d990Done • |r" or "")..entry.title)
                r.detail:SetText(text)
                r.fullDetail=text
                r.action:SetShown(entry.key and f.tab~="shopping")
                r.action:SetText(entry.done and "Undo" or (f.tab=="enchants" and "Applied" or "Acquired"))
                r.nextEnchant:SetShown(f.tab=="enchants" and entry.enchant and #entry.options>1)
                local editable=f.tab=="shopping" and entry.editable
                r.price:SetShown(editable)
                r.priceLabel:SetShown(editable)
                r.save:SetShown(editable)
                if editable then
                    local manual=ForeverSetBuilderDB.prices and ForeverSetBuilderDB.prices[entry.key]
                    r.price:SetText(manual and ("%0.4f"):format(manual/10000) or "")
                end
            else r:Hide() end
        end
    end
    f.render=render
    f:SetScript("OnShow",render)
    return f
end
