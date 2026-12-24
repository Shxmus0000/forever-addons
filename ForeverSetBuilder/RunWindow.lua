local _, B = ...

function B.itemString(id,bonusID)
    return "item:"..id..(bonusID and "::::::::::::1:"..bonusID or "")
end

function B.modifiedItemClick(link,name)
    if not link or not IsModifiedClick then return end
    local shift=IsModifiedClick("CHATLINK")
    if not shift and not IsModifiedClick("DRESSUP") then return end
    local get=C_Item and C_Item.GetItemInfo or GetItemInfo
    name=name or link:match("%[(.-)%]") or (get and get(link))
    if shift and AuctionHouseFrame and AuctionHouseFrame:IsShown() and AuctionHouseFrame.SetSearchText and name then
        if not AuctionHouseFrame:SetSearchText(name) and AuctionHouseFrameDisplayMode then
            AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
            AuctionHouseFrame:SetSearchText(name)
        end
    elseif HandleModifiedItemClick then
        if not link:find("|H",1,true) and name then
            local fullLink=not link:find("::::::::::::1:",1,true) and get and select(2,get(link))
            link=fullLink and fullLink:find("|H",1,true) and fullLink or ("|cffffffff|H"..link.."|h["..name.."]|h|r")
        end
        HandleModifiedItemClick(link)
    end
    return true
end

function B.gearItemName(row)
    return row.item.name..(row.roll and row.roll.name and " "..row.roll.name or "")
end

function B.modifiedGearClick(row)
    return row and B.modifiedItemClick(B.itemString(row.item.id,row.roll and row.roll.bonusID),B.gearItemName(row))
end

function B.itemIcon(id,texture)
    if texture and texture~=0 then return texture end
    local get=C_Item and C_Item.GetItemIconByID or GetItemIcon
    local icon=id and get and get(id)
    if icon and icon~=0 then return icon end
    return id and 134400 or "Interface\\Icons\\INV_Misc_Coin_01"
end

function B.questPickup(source,faction)
    if source.turnIn==279537 and faction=="A" then
        return {"Rethiel the Greenwarden","Wetlands",1437,56.2,40.4,"A",kind="Turn-in",
            directions="Bring one Rotheap Innards and choose the dialogue about what you found. One ring per character."}
    end
    local best,priority
    for _,p in ipairs(B.questStarts[source.quest] or {}) do
        if p[6]~="A" and p[6]~="H" or p[6]==faction then
            local score=(source.label:find(p[1],1,true) and 2 or 0)+(source.label:find(p[2],1,true) and 1 or 0)
            if not priority or score>priority then best,priority=p,score end
        end
    end
    return best
end

function B.pickupLabel(p)
    return ("%s • %s (%.1f, %.1f)"):format(p[1],p[2],p[4],p[5])
end

local function routeText(p)
    local title=(p.kind or "Questgiver").." • "..B.pickupLabel(p)
    if p.event then return table.concat({p.event,p.directions,title},"\n"),title end
    local lines={title}
    if p.approach then lines[#lines+1]=p.approach end
    if p.directions then
        lines[#lines+1]=(p.kind=="Entrance" and "Inside • " or "")..p.directions
    end
    return table.concat(lines,"\n"),title
end

local waypoint
local function pin(mapID,x,y,directions,title)
    if TomTom and TomTom.AddWaypoint then
        if waypoint and TomTom.RemoveWaypoint then TomTom:RemoveWaypoint(waypoint) end
        waypoint=TomTom:AddWaypoint(mapID,x/100,y/100,{title=title,persistent=false,
            minimap=true,world=true,crazy=true,arrivaldistance=15})
        if waypoint then return "TomTom • "..directions end
    end
    if C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates
        and (not C_Map.CanSetUserWaypointOnMap or C_Map.CanSetUserWaypointOnMap(mapID)) then
        C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(mapID,x/100,y/100))
        if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
    end
    return directions
end

function B.navigateQuest(source,faction)
    local p=B.questPickup(source,faction)
    if not p then return source.label.."\nNo mapped questgiver location is recorded." end
    local directions,title=routeText(p)
    return pin(p[3],p[4],p[5],directions,title)
end

local function nearestPool(route)
    local map=C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local pos=map and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map,"player")
    if not pos or (pos.x==0 and pos.y==0) then return end
    local world,origin
    if map~=route[3] then
        if not C_Map.GetWorldPosFromMapPos or not CreateVector2D then return end
        world,origin=C_Map.GetWorldPosFromMapPos(map,pos)
        if not origin then return end
    end
    local best,shortest
    for _,pool in ipairs(route.pools) do
        local dx,dy
        if origin then
            local poolWorld,point=C_Map.GetWorldPosFromMapPos(route[3],CreateVector2D(pool[1]/100,pool[2]/100))
            if poolWorld~=world or not point then return end
            dx,dy=point.x-origin.x,point.y-origin.y
        else
            -- Stranglethorn's zone map is 3:2 in world yards.
            dx,dy=(pool[1]-pos.x*100)*1.5,pool[2]-pos.y*100
        end
        local distance=dx*dx+dy*dy
        if not shortest or distance<shortest then best,shortest=pool,distance end
    end
    return best
end

local function navigateFishing(route)
    local nearest=nearestPool(route)
    local pool=nearest or route.pools[1]
    local title=("School of Tastyfish • Stranglethorn Vale (%.2f, %.2f)"):format(pool[1],pool[2])
    local hint=nearest and "Nearest recorded pool site" or "Starting site near Booty Bay (player distance unavailable)"
    return pin(route[3],pool[1],pool[2],hint.."\n"..title.."\n"..route.event,title)
end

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
        f.tab,f.page,f.route=tab,1,nil
        render()
    end
    f.showAmmo=function()
        f:Show()
        selectTab("runs")
    end
    f.runs=button(f,"Gear runs",8,8,94,"route",function() selectTab("runs") end)
    f.enchants=button(f,"Enchants",105,8,88,"enchant",function() selectTab("enchants") end)
    f.shopping=button(f,"Shopping",196,8,93,"shopping",function() selectTab("shopping") end)
    f.stock=button(f,"Consumables",292,8,118,"consumables",function() selectTab("stock") end)
    f.editStock=button(f,"Choose quantities",416,8,155,"consumables",function()
        parent.wizard.setStep(5)
    end)
    f.queueStock=button(f,"Add supplies to list",575,8,195,"shopping",function()
        B.saveStock(f.info,true)
        render()
        f.summary:SetText("Updated the shopping list for "..B.stockOrder(f.info).name..".")
    end)
    f.crafting=button(f,"Use materials",416,8,155,"materials",function()
        f.info.state.buyFinished=not f.info.state.buyFinished
        render()
    end)
    f.owned=button(f,"Use bag materials",575,8,195,"bags",function()
        f.info.state.useOwned=not f.info.state.useOwned
        render()
    end)
    f.summary=label(f,"GameFontHighlightSmall",12,38,755)
    f.summary:SetHeight(55)
    f.summary:SetJustifyV("TOP")
    for i=1,4 do
        local r=CreateFrame("Button",nil,f,"BackdropTemplate")
        r:SetPoint("TOPLEFT",f,"TOPLEFT",8,-(95+(i-1)*78))
        r:SetSize(770,73)
        surface(r,"row")
        r.icon=B.SuiteUI.icon(r,nil,32,8,-13)
        r.title=label(r,"GameFontNormal",48,7,597)
        r.title:SetWordWrap(false)
        r.detail=label(r,"GameFontHighlightSmall",48,27,507)
        r.detail:SetHeight(41)
        r.detail:SetJustifyV("TOP")
        r.action=button(r,"Acquired",650,5,112,"apply",function()
            local entry=r.entry
            if entry and entry.key then
                f.info.state.done[entry.key]=not f.info.state.done[entry.key]
                if f.tab=="runs" then B.refreshAcquiredGear() else render() end
            end
        end)
        local function showRoute(text)
            f.route={quest=r.entry.questSource.quest,key=r.entry.key,text=text}
            f.summary:SetText(f.route.text)
        end
        local function navigate()
            local s=r.entry and r.entry.questSource
            if s then showRoute(B.navigateQuest(s,f.info.ctx.faction)) end
        end
        r:SetScript("OnClick",function()
            local entry=r.entry
            if entry and entry.id then
                local planned=entry.slot and f.info.set[entry.slot]
                if planned then
                    if B.modifiedGearClick(planned) then return end
                elseif B.modifiedItemClick(B.itemString(entry.id,entry.bonusID),entry.itemName or entry.title) then return end
            end
            navigate()
        end)
        r.addAmmo=button(r,"Add to list",630,5,132,"shopping",function()
            if r.entry and r.entry.purchase then B.toggleAmmoPurchase(r.entry.purchase); render() end
        end)
        r.chooseAmmo=button(r,"Change ammo",494,42,140,"ranged",function(self)
            local entry=r.entry
            if not entry or not entry.ammo then return end
            local function choose(i)
                f.info.state.ammoID=i~=1 and entry.options[i].id or nil
                B.refreshAcquiredGear()
            end
            if MenuUtil and MenuUtil.CreateContextMenu then
                MenuUtil.CreateContextMenu(self,function(_,menu)
                    for i,item in ipairs(entry.options) do
                        menu:CreateButton(("%s • +%g DPS%s"):format(item.name,item.dps,i==1 and " (best)" or ""),function() choose(i) end)
                    end
                end)
            else choose(entry.index%#entry.options+1) end
        end)
        r.fishing=button(r,"Find pool",526,40,110,"fishing",function()
            if r.pickup and r.pickup.pools then showRoute(navigateFishing(r.pickup)) end
        end)
        r.waypoint=button(r,"Questgiver",640,40,122,"quest",navigate)
        r.waypoint:SetScript("OnEnter",function(self)
            if not GameTooltip or not r.pickup then return end
            local tip=B.SuiteUI.beginTooltip(self)
            if not tip then return end
            B.SuiteUI.tooltipTitle(tip,r.pickup.event and r.entry.title or r.entry.questSource.label,B.menuIcons.quest)
            local directions=routeText(r.pickup)
            B.SuiteUI.tooltipBody(tip,directions)
            tip:Show()
        end)
        r.waypoint:SetScript("OnLeave",B.SuiteUI.hideTooltip)
        r.nextEnchant=button(r,"Next enchant",566,42,196,"enchant",function()
            local entry=r.entry
            if not entry or not entry.enchant then return end
            local index=1
            for n,option in ipairs(entry.options) do
                if option.enchant.spell==entry.enchant.spell then index=n%#entry.options+1 end
            end
            f.info.state.enchants[entry.gearKey]=entry.options[index].enchant.spell
            if f.info.state.custom then B.refreshAcquiredGear() else render() end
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
        r.save=button(r,"Save",695,36,67,"apply",save)
        r.price:SetScript("OnEnterPressed",save)
        r.price:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
        r:SetScript("OnEnter",function()
            if not GameTooltip or not r.entry then return end
            local tip=B.SuiteUI.beginTooltip(r)
            if not tip then return end
            B.SuiteUI.tooltipTitle(tip,r.entry.title,r.tooltipIcon)
            if r.entry.id then
                local planned=r.entry.slot and f.info.set[r.entry.slot]
                if planned and planned.roll then B.addGearStats(GameTooltip,planned.roll.stats) end
                B.addItemScore(GameTooltip,r.entry.id,nil,r.entry.slot,planned)
            end
            B.SuiteUI.tooltipBody(tip,r.fullDetail)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave",B.SuiteUI.hideTooltip)
        rows[i]=r
    end
    f.previous=button(f,"Previous",8,414,90,"previous",function() f.page=f.page-1; render() end)
    f.next=button(f,"Next",102,414,90,"next",function() f.page=f.page+1; render() end)
    f.pageText=label(f,"GameFontHighlightSmall",207,421,120)
    f.profession=button(f,"Current professions",390,414,243,"profession",function() onProfession() end)
    f.unlistStock=button(f,"Remove supplies from list",390,414,243,"remove",function()
        B.removeStockOrder(f.info)
        render()
    end)
    f.savedSets=button(f,"Saved sets",278,414,107,"saved",function() parent.savedSets:Show() end)
    f.close=button(f,"Back to gear",645,414,130,"gear",function() f:Hide() end)
    label(f,"GameFontHighlightSmall",12,449,760,B.SuiteUI.colors.muted):SetText(
        "Hover for full details. Target plans assume profession training and Fishing. Mark each piece and enchant as obtained.")
    f.rows=rows
    render=function(pricesOnly)
        if not f.info then return end
        local info=f.info
        local plan=B.runPlan(info.set,info.ctx,info.profile,info.mode,info.state)
        f.plan=plan
        for _,tab in ipairs({"runs","enchants","shopping","stock"}) do
            B.SuiteUI.selectButton(f[tab], f.tab == tab)
        end
        local supplies=f.tab=="stock"
        f.crafting:SetShown(not supplies)
        f.owned:SetShown(not supplies)
        f.editStock:SetShown(supplies)
        f.queueStock:SetShown(supplies)
        f.profession:SetShown(not supplies)
        f.unlistStock:SetShown(supplies)
        local entries=plan[f.tab]
        local pages=math.max(1,math.ceil(#entries/4))
        f.page=math.max(1,math.min(pages,f.page))
        local summary=("Level %d • %s • %s\nPriced estimate %s • %d unpriced entries • %d Honor"):format(
            info.ctx.level,info.profile[1],info.mode,B.money(plan.subtotal),plan.unknown,plan.honor)
        if supplies then
            local order=B.stockOrder(info)
            local queued=order and (order.listed or order.stockListed)
            f.queueStock:SetEnabled(B.hasStockPurchases(info.state.stock) or (queued and B.hasStockPurchases(order.stock)) or false)
            f.queueStock:SetText(queued and "Update shopping list" or "Add supplies to list")
            f.unlistStock:SetEnabled(order and order.stockListed and not order.listed or false)
            local owner=B.stockSet(info)
            summary=(owner and ("Set • "..owner.name) or "Current plan").."\n"..
                (#entries==0 and "Choose quantities to start a supply list." or
                (info.ctx.foreign and "Preview • stock targets use the full quantity for this character." or
                    "Stock targets subtract items already in your bags and bank."))
        end
        local activeRoute
        f.crafting:SetText(info.state.buyFinished and "Buy finished crafts" or "Use craft materials")
        f.crafting.menuIcon:SetTexture(info.state.buyFinished and B.menuIcons.shopping or B.menuIcons.materials)
        f.owned:SetEnabled(not info.ctx.foreign)
        f.owned:SetText(not info.ctx.foreign and info.state.useOwned and "Subtract bags + bank" or "Budget all materials")
        f.profession:SetEnabled(true)
        local prof=B.professions[(info.professionIndex or 1)]
        f.profession:SetText(info.ctx.foreign and prof[1]==0 and "No planned profession" or prof[2])
        f.profession.menuIcon:SetTexture(B.professionIcon(prof[1]))
        f.pageText:SetText(("%d / %d"):format(f.page,pages))
        f.previous:SetEnabled(f.page>1)
        f.next:SetEnabled(f.page<pages)
        for i,r in ipairs(rows) do
            local entry=entries[(f.page-1)*4+i]
            local keepInput=pricesOnly==true and entry and r.entry and r.entry.key==entry.key
            r.entry,r.pickup=entry,nil
            if entry then
                r:Show()
                local text=entry.detail
                if f.tab=="runs" then text=entry.group.."\n"..text end
                if entry.ammo then
                    text=("One stack • %d rounds\n%s"):format(B.ammoStack,entry.detail)
                end
                if supplies then
                    local item=B.stockItems[entry.id]
                    text=("%d target • %d %s%s\n%s"):format(entry.stockTarget,entry.stockNeed,
                        item.quest and "to collect" or "to buy",info.ctx.foreign and "" or (" • "..entry.stockOwned.." owned"),
                        item.quest and ("Quest reward • "..item.quest) or item.detail)
                end
                if f.tab=="shopping" then
                    text=("%d needed (%d total, %d owned) • %s%s\n%s"):format(entry.need,entry.quantity,
                        entry.owned,entry.priceLabel,entry.total and " • "..B.money(entry.total) or "",text)
                end
                local texture=entry.icon
                if entry.enchant then
                    texture=B.SpellIcon(entry.enchant.spell) or (entry.enchant.kit and B.itemIcon(entry.enchant.kit)) or texture
                end
                r.tooltipIcon=B.itemIcon(entry.id,texture)
                r.icon:SetTexture(r.tooltipIcon)
                r.waypoint:SetShown(f.tab=="runs" and entry.questSource~=nil)
                if entry.questSource then
                    local p=B.questPickup(entry.questSource,info.ctx.faction)
                    r.pickup=p
                    r.waypoint:SetText(p and p.kind or "Questgiver")
                    r.waypoint.menuIcon:SetTexture(p and p.kind and ((p.kind=="Patrol" or p.kind=="Turn-in") and B.menuIcons.route or B.menuIcons.entrance) or B.menuIcons.quest)
                    if p and p.event and entry.source==entry.questSource then
                        text=routeText(p)
                    else
                        if entry.source~=entry.questSource then text=text.."\n"..entry.questSource.label end
                        text=text.."\n"..(p and routeText(p) or "No mapped pickup • "..entry.questSource.label)
                    end
                    if f.route and f.route.quest==entry.questSource.quest and f.route.key==entry.key then activeRoute=f.route end
                end
                local fishing=f.tab=="runs" and r.pickup and r.pickup.pools~=nil
                r.fishing:SetShown(fishing)
                r.detail:SetWidth((fishing or entry.ammo) and 438 or 507)
                r.title:SetWidth(f.tab=="shopping" and 714 or 596)
                r.title:SetText((entry.done and "|cff80d990Done • |r" or "")..entry.title)
                r.detail:SetText(text)
                r.fullDetail=text
                r.addAmmo:SetShown(entry.purchase~=nil)
                if entry.purchase then
                    local queued=ForeverSetBuilderDB.ammoShopping and ForeverSetBuilderDB.ammoShopping[entry.key]
                    local listed=queued and not queued.bought
                    r.addAmmo:SetText(listed and "Remove ammo" or "Add to list")
                    r.addAmmo.menuIcon:SetTexture(listed and B.menuIcons.remove or B.menuIcons.shopping)
                    r.addAmmo:SetEnabled(listed or entry.purchase.need>0)
                end
                r.chooseAmmo:SetShown(entry.ammo and #entry.options>1)
                r.action:SetShown(entry.key and not entry.ammo and (f.tab=="runs" or f.tab=="enchants"))
                r.action:SetText(entry.done and "Undo" or (f.tab=="enchants" and "Applied" or "Acquired"))
                r.action.menuIcon:SetTexture(entry.done and B.menuIcons.reset or B.menuIcons.apply)
                r.nextEnchant:SetShown(f.tab=="enchants" and entry.enchant and #entry.options>1)
                local editable=f.tab=="shopping" and entry.editable
                r.price:SetShown(editable)
                r.priceLabel:SetShown(editable)
                r.save:SetShown(editable)
                if editable and not keepInput then
                    local manual=ForeverSetBuilderDB.prices and ForeverSetBuilderDB.prices[entry.key]
                    r.price:SetText(manual and ("%0.4f"):format(manual/10000) or "")
                end
            else r:Hide() end
        end
        f.route=activeRoute
        f.summary:SetText(activeRoute and activeRoute.text or summary)
    end
    f.render=render
    if ForeverProfitPlansAPI and ForeverProfitPlansAPI.RegisterPriceListener then
        ForeverProfitPlansAPI.RegisterPriceListener(function()
            if f:IsVisible() and f.tab~="stock" then render(true) end
        end)
    end
    f:SetScript("OnShow",render)
    f:SetScript("OnHide",function() f.route=nil end)
    return f
end
