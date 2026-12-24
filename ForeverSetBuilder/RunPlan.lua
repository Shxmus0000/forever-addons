local _, B = ...

function B.money(copper)
    copper=math.floor(copper+.5)
    return ("%dg %02ds %02dc"):format(math.floor(copper/10000),math.floor(copper/100)%100,copper%100)
end

function B.priceKey(id)
    return "item:"..id
end

function B.gearKey(slot,row)
    local suffix=row.roll and row.roll.name
    return slot.."/"..row.item.id..(suffix and " "..suffix or "")
end

function B.plannedEnchant(row,selected,options)
    if selected==0 then return end
    if selected then
        for _,option in ipairs(options) do
            if option.enchant.spell==selected then return option.enchant end
        end
    end
    return row.enchant
end

function B.savePrice(key,gold)
    local value=tonumber(gold)
    if gold~="" and (not value or value<0 or value~=value or value>100000000) then return false end
    ForeverSetBuilderDB=ForeverSetBuilderDB or {}
    ForeverSetBuilderDB.prices=ForeverSetBuilderDB.prices or {}
    ForeverSetBuilderDB.prices[key]=value and math.floor(value*10000+.5) or nil
    return true
end

function B.unitPrice(row)
    local db=ForeverSetBuilderDB or {}
    local manual=db.prices and db.prices[row.key]
    if manual~=nil then return manual,"Your estimate" end
    if row.fixed then return row.fixed,"Listed fee" end
    if not row.id or row.variant then return nil,"Enter an estimate" end
    local fp=ForeverProfitDB
    local key=tostring(GetCurrentRegion and GetCurrentRegion() or "unknown")..":"..
        tostring(GetRealmName and GetRealmName() or "unknown")..":"..tostring(UnitFactionGroup("player"))
    local market=fp and fp.markets and fp.markets[key]
    if market and row.kind~="vendor" then
        local override=market.overrides and market.overrides[row.id]
        if override and type(override.unit)=="number" and override.unit>=0 then return override.unit,"Forever Profit estimate" end
        if ForeverProfitPlansAPI and ForeverProfitPlansAPI.AuctionUnit then
            local unit,age=ForeverProfitPlansAPI.AuctionUnit(row.id)
            if unit and age<=21600 then return unit,"Recent AH estimate" end
        else
            -- Older Profit versions expose only the character's saved market.
            local itemKey=market.itemKeys and market.itemKeys[row.id]
            local lookup=itemKey and ("%d:%d:0:0"):format(row.id,itemKey.itemLevel or 0)
            local quote=lookup and market.quotes and market.quotes[lookup]
            local age=quote and time and time()-(quote.at or 0)
            if quote and quote.complete and not quote.invalidatedAt and quote.unit and quote.unit>0 and age and age>=0
                and age<=math.min(21600,fp.settings and fp.settings.maxAge or 21600) then
                return quote.unit,"Recent AH estimate"
            end
        end
    end
    if row.vendorUnit then return row.vendorUnit,"Base vendor estimate" end
    local base=row.kind=="vendor" and B.basePrices[row.id]
    if base then return base[1]/base[2],"Base vendor estimate" end
    return nil,"Price unknown"
end

local function itemName(id)
    return B.materialNames[id] or ("Item "..id)
end

local function reagentText(mats)
    local parts={}
    for i=1,#(mats or {}),2 do parts[#parts+1]=mats[i+1].." × "..itemName(mats[i]) end
    return table.concat(parts,", ")
end

local function runGroup(source)
    if source:sub(1,5)=="Drop:" then return source:match(" • (.+)") or source end
    if source:sub(1,6)=="Quest:" or source:sub(1,9)=="Exchange:" then
        local place=source:match("%(([^()]+)%)")
        if place and not place:match("^%d") then return place end
        return source:match(",%s*([^,()]+)%s*%([%d%.]+,") or "Quests"
    end
    if source:sub(1,6)=="Craft:" then return "Crafting" end
    return source:match("^(.-) • ") or source
end

function B.runPlan(set,ctx,profile,mode,state)
    state.done=state.done or {}
    state.enchants=state.enchants or {}
    local plan={runs={},enchants={},shopping={},stock={},subtotal=0,unknown=0,honor=0}
    local demands={}
    local function add(key,id,name,quantity,detail,kind,fixed,variant,bonusID)
        local r=demands[key]
        if not r then
            r={key=key,id=id,title=name,quantity=0,detail=detail or "",kind=kind,fixed=fixed,variant=variant,bonusID=bonusID}
            demands[key]=r
        end
        r.quantity=r.quantity+quantity
        return r
    end
    local function materials(mats,count)
        for i=1,#(mats or {}),2 do
            local id=mats[i]
            local bound=B.binding[id]==1 or B.binding[id]==4
            add(B.priceKey(id),id,itemName(id),mats[i+1]*count,B.materialRoutes[id] or "Auction House or gather",
                bound and "collect" or "material")
        end
    end
    local products,acquired={},{}
    local function product(id,quantity,variant,name,bonusID)
        if B.recipes[id] and (not state.buyFinished or B.binding[id]==1 or B.binding[id]==4) then
            products[id]=(products[id] or 0)+quantity
            if variant then
                add("attempts:"..id..variant,nil,"Extra attempts • "..itemName(id)..variant,1,
                    "Materials cover the minimum crafts. Estimate additional attempts needed for the random suffix.","service")
            end
        else
            add(B.priceKey(id)..(variant or ""),id,(name or itemName(id))..(variant or ""),quantity,
                "Buy the finished item from a crafter or the Auction House","purchase",nil,variant,bonusID)
        end
    end
    local function honorCost(id)
        local cost=B.honorCosts[id]
        if not cost then return false end
        plan.honor=plan.honor+cost[1]
        if cost[2] and cost[2]>0 then
            add("currency:"..cost[2],cost[2],itemName(cost[2]),cost[3],"Earn battleground marks","currency")
        end
        if cost[4] then
            honorCost(cost[4])
            add("upgrade:"..cost[4],cost[4],itemName(cost[4]),1,"Acquire the base piece, then buy the rank seal and upgrade","prerequisite")
        end
        return true
    end
    for _,slot in ipairs(B.slots) do
        local row=set[slot]
        if row then
            local item=row.item
            local suffix=row.roll and row.roll.name and " "..row.roll.name or ""
            local gearKey=B.gearKey(slot,row)
            local done=state.done[gearKey]
            if done and suffix=="" then acquired[item.id]=(acquired[item.id] or 0)+1 end
            local detail=row.source.label
            if item.capacity then detail=detail.."\n"..B.ammoBagDetails(item) end
            if item.gate then detail=detail.."\nRequires "..item.gate end
            if row.source.quest then detail=detail.."\nQuest #"..row.source.quest end
            for _,effect in ipairs(item.effects or {}) do
                if effect.charges then detail=detail.."\n"..effect.charges.." charges per item; budget covers one item, replacements cost extra." end
            end
            local group=runGroup(row.source.label)
            local questSource=(row.source.quest or row.source.turnIn) and row.source
            if not questSource then
                for _,s in ipairs(row.sources or {}) do
                    if s.quest then questSource=s; break end
                end
            end
            plan.runs[#plan.runs+1]={key=gearKey,id=item.id,title=B.slotName[slot].." • "..item.name..suffix,
                detail=detail,group=group,done=done,slot=slot,source=row.source,questSource=questSource,icon=item.icon}
            if not done then
                if row.source.turnIn then materials({row.source.turnIn,1},1)
                elseif row.source.label:sub(1,6)=="Craft:" then product(item.id,1,suffix~="" and suffix or nil,item.name,row.roll and row.roll.bonusID)
                elseif row.source.label:sub(1,4)=="PvP:" then
                    if not honorCost(item.id) then
                        add("vendor:"..item.id,item.id,item.name,1,"Check this PvP vendor for gold, honor and token costs","unverified")
                    end
                elseif row.source.label:sub(1,7)=="Vendor:" then
                    add(B.priceKey(item.id),item.id,item.name,1,row.source.label.." • confirm discounts and tokens at the vendor","vendor")
                elseif row.source.label:sub(1,4)=="Buy:" then
                    product(item.id,1,suffix~="" and suffix or nil,item.name,row.roll and row.roll.bonusID)
                end
            end
            local options=B.enchantOptions(item,slot,ctx,profile,mode,nil,state.custom or state.enchants[gearKey]~=nil)
            local enchant=B.plannedEnchant(row,state.enchants[gearKey],options)
            local entry={gearKey=gearKey,icon=item.icon,id=item.id,slot=slot,title=B.slotName[slot].." • "..item.name..suffix,options=options}
            if enchant then
                local enchantKey=gearKey.."/"..enchant.spell
                entry.key,entry.enchant,entry.done=enchantKey,enchant,state.done[enchantKey]
                local recipe=enchant.kit and B.recipes[enchant.kit]
                local label=B.enchantLabel(enchant)
                entry.detail=label.."\n"..enchant.route
                local mats=enchant.mats or (recipe and recipe.mats)
                entry.detail=entry.detail.."\n"..reagentText(mats)
                if enchant.fee then entry.detail=entry.detail.."\nListed turn-in fee "..B.money(enchant.fee).."; helper level 50+" end
                if not entry.done then
                    if enchant.mats then materials(enchant.mats,1)
                    elseif enchant.kit then product(enchant.kit,1) end
                    if enchant.fee then add("fee:"..enchant.spell,nil,"Libram turn-in fee",1,enchant.route,"fee",enchant.fee) end
                    if not enchant.skill then
                        add("service:"..enchant.spell,nil,"Application • "..label,1,
                            "Crafter's fee / tip per application. Enter 0 for a free service.","service")
                    end
                end
            else entry.detail=(state.custom or state.enchants[gearKey]==0) and "No enchant selected." or "No scored permanent enchant in the catalogue qualifies for this item." end
            plan.enchants[#plan.enchants+1]=entry
        end
    end
    for id,count in pairs(products) do
        local recipe=B.recipes[id]
        local crafts=math.ceil(count/recipe.yieldCount)
        materials(recipe.mats,crafts)
        add("craft:"..id,nil,"Craft • "..itemName(id),crafts,
            recipe.prof.." • spell #"..recipe.spell.." • "..recipe.yieldCount.." per craft\n"..reagentText(recipe.mats)..
            "\nEnter the crafter's fee per craft, or 0 if crafting yourself.","service")
    end
    table.sort(plan.runs,function(a,b)
        if a.group~=b.group then return a.group<b.group end
        return a.slot<b.slot
    end)
    local options,index=B.ammoOptions(ctx,set,state.ammoID)
    local ammo=options[index]
    if ammo then
        local detail,quest=B.ammoSource(ammo,ctx,set)
        local key=B.priceKey(ammo.id)
        local purchase
        if not ammo.pickup then
            purchase=add(key,ammo.id,ammo.name,B.ammoStack,detail,ammo.stackPrice and "vendor" or "purchase")
            purchase.icon=ammo.icon
            if ammo.stackPrice then
                purchase.vendorUnit=ammo.stackPrice/B.ammoStack
                purchase.packSize=B.ammoStack
                purchase.detail=detail..(" • Sold in packs of %d"):format(B.ammoStack)
            end
        end
        local entry={ammo=ammo,options=options,index=index,id=ammo.id,icon=ammo.icon,itemName=ammo.name,
            title=("%s • +%g ranged DPS"):format(ammo.name,ammo.dps),group="Ammunition",
            detail=detail,questSource=quest,source=quest,purchase=purchase,key=key}
        table.insert(plan.runs,1,entry)
        plan.ammo=entry
    end
    for id,target in pairs(B.copyStock(state.stock)) do
        local item=B.stockItems[id]
        local detail=item.quest and ("Quest reward • "..item.quest) or "Buy the finished consumable"
        local r=add(B.priceKey(id),id,item.name,target,detail,item.quest and "collect" or "purchase")
        r.title,r.icon,r.stockTarget=item.name,item.icon,target
        plan.stock[#plan.stock+1]=r
    end
    table.sort(plan.stock,function(a,b) return a.title<b.title end)
    for _,r in pairs(demands) do
        local owned=0
        if (state.useOwned or r.stockTarget) and not ctx.foreign and r.id and (r.stockTarget or r.kind=="material" or r.kind=="purchase" or r.kind=="vendor") and not r.variant then
            owned=C_Item and C_Item.GetItemCount and C_Item.GetItemCount(r.id,true) or 0
            if r.kind~="material" then owned=math.max(0,owned-(acquired[r.id] or 0)) end
        end
        if r.stockTarget then
            r.stockOwned=math.min(r.stockTarget,owned)
            r.stockNeed=r.stockTarget-r.stockOwned
        end
        local stockOwned=r.stockOwned or 0
        r.owned=stockOwned+(state.useOwned and math.min(owned-stockOwned,r.quantity-(r.stockTarget or 0)) or 0)
        r.need=r.quantity-r.owned
        if r.packSize then r.buyQuantity=math.ceil(r.need/r.packSize)*r.packSize end
        if r.kind=="currency" or r.kind=="collect" or r.kind=="prerequisite" then
            r.priceLabel=r.kind=="currency" and "Earn in game" or "Collect in game"
        else
            r.unit,r.priceLabel=B.unitPrice(r)
            r.editable=true
            if r.unit then
                r.total=r.unit*(r.buyQuantity or r.need)
                plan.subtotal=plan.subtotal+r.total
            elseif r.need>0 then plan.unknown=plan.unknown+1 end
        end
        plan.shopping[#plan.shopping+1]=r
    end
    table.sort(plan.shopping,function(a,b)
        if a.kind~=b.kind then return a.kind<b.kind end
        return a.title<b.title
    end)
    return plan
end
