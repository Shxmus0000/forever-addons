local _, O = ...
local byItem, catalogue = {}, {}
for _, r in ipairs(O.orderRecipes) do
    local list = byItem[r[2]] or {}
    list[#list+1] = r
    byItem[r[2]] = list
end
for profession, rows in pairs(O.Catalog) do
    for _, row in ipairs(rows) do
        catalogue[row[1]] = catalogue[row[1]] or {}
        catalogue[row[1]][profession] = row
    end
end

function O.Entry(item, profession)
    local choices = catalogue[item]
    if choices then
        if profession and choices[profession] then return choices[profession],profession end
        local name,row = next(choices)
        return row,name
    end
    local learned = O.db and O.Known(item)
    if learned then
        for _,p in ipairs(O.professions) do
            if p[2] == learned.profession then return {item,O.ItemName(item),"L"},p[1] end
        end
    end
end

function O.GoldInput(copper)
    return (("%.4f"):format(copper / 10000):gsub("0+$",""):gsub("%.$",""))
end

function O.CoinValue(text,places)
    if text:match("^%d+$") then return tonumber(text)*10^places end
    local g,fraction = text:match("^(%d*)%.(%d+)$")
    if fraction and #fraction <= places then return (tonumber(g) or 0)*10^places + tonumber(fraction..string.rep("0",places-#fraction)) end
end

function O.GoldValue(text) return O.CoinValue(text,4) end

function O.DeliveryLabel(fee)
    if fee==nil then return "Delivery included in total" end
    if fee==0 then return "Free delivery" end
    return O.Money(fee).." delivery"
end

function O.OfferPrice(total,fee)
    if fee==nil then return O.Money(total).." total COD" end
    return O.Money(total-fee).." craft · "..O.DeliveryLabel(fee).." · "..O.Money(total).." total COD"
end

function O.OrderCost(item, qty, spell, profession)
    if not O.Integer(qty,1,100000) or not (ForeverProfitPlansAPI and ForeverProfitPlansAPI.MaterialCost) then return end
    qty = tonumber(qty)
    local best
    local function consider(mats,yield)
        if yield <= 0 or not next(mats) then return end
        local cost = O.Estimate(O.Materials({mats=mats,yield=yield},qty))
        if cost and (not best or cost<best) then best=cost end
    end
    local learned = O.Known(item)
    for _,r in ipairs(byItem[item] or {}) do
        if (not spell or r[6]==spell) and (not profession or r[1]==profession)
            and not (learned and learned.id==r[6] and learned.fixedYield~=nil) then consider(r[5],r[4]) end
    end
    if learned and learned.fixedYield and (not spell or learned.id==spell)
        and (not profession or learned.profession==profession) then consider(learned.mats,learned.yield) end
    return best
end

function O.MatchesNeed(item,profession,f)
    local info = O.needFacts[item] or {}
    if f.kind and info.kind~=f.kind or f.slot and info.slot~=f.slot then return false end
    if f.minBag and (info.bagSlots or 0)<f.minBag then return false end
    if f.maxLevel and (not info.requiredLevel or info.requiredLevel>f.maxLevel) then return false end
    if f.category then
        for _,r in ipairs(byItem[item] or {}) do
            if r[1]==profession and r[3]==f.category then return true end
        end
        return false
    end
    return true
end

function O.NeedOptions(profession)
    local sets = {category={},kind={},slot={},minBag={}}
    for _,e in ipairs(O.Catalog[profession[1]] or {}) do
        local info = O.needFacts[e[1]] or {}
        for _,key in ipairs({"kind","slot"}) do if info[key] then sets[key][info[key]]=true end end
        if info.bagSlots then sets.minBag[info.bagSlots]=true end
        for _,r in ipairs(byItem[e[1]] or {}) do
            if r[1]==profession[2] then sets.category[r[3]]=true end
        end
    end
    for key,set in pairs(sets) do
        local values={}
        for value in pairs(set) do values[#values+1]=value end
        table.sort(values); sets[key]=values
    end
    return sets
end

function O.MenuChoices(menu,title,values,selected,choose,format)
    if #values==0 then return end
    local group=menu:CreateButton(title)
    if #values>15 then group:SetScrollMode(320) end
    group:CreateRadio("Any",function() return selected==nil end,function() choose(nil) end)
    for _,v in ipairs(values) do
        group:CreateRadio(format and format(v) or tostring(v),function() return selected==v end,function() choose(v) end)
    end
end

function O.CheckWatches(order)
    if not next(O.db.watches) then return end
    if O.alerted[order.key] then O.alerted[order.key]=GetTime(); return end
    local choices = catalogue[order.item]
    for _,w in ipairs(O.db.watches) do
        if order.cod>=w.min and choices and choices[w.name] and O.MatchesNeed(order.item,w.profession,w) then
            O.alerted[order.key] = GetTime()
            local msg = ("Craft Orders · %s requests %d × %s for %s total COD"):format(
                order.owner,order.qty,choices[w.name][2],O.Money(order.cod))
            if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage(msg) end
            return
        end
    end
end
