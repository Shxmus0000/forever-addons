local _, B = ...

local byID = {}
for _, item in ipairs(B.items) do byID[item.id] = item end
local function readable(...)
    return not canaccessallvalues or canaccessallvalues(...)
end

local function readableTable(value)
    return readable(value) and type(value)=="table" and (not canaccesstable or canaccesstable(value))
end

-- Client stat tokens are locale independent. The catalogue models additional equip/use effects.
local statKeys = {
    STRENGTH="str", AGILITY="agi", STAMINA="sta", INTELLECT="int", SPIRIT="spi",
    HEALTH="hp", MANA="mana", ATTACK_POWER="ap", RANGED_ATTACK_POWER="rangedAP",
    FERAL_ATTACK_POWER="feralAP", SPELL_POWER="power", SPELL_HEALING_DONE="heal",
    SPELL_DAMAGE_DONE="spell", MANA_REGENERATION="mp5", POWER_REGEN0="mp5", HEALTH_REGEN="hp5",
    BLOCK_VALUE="blockValue", SPELL_PENETRATION="pierce", DAMAGE_PER_SECOND="dps",
    ARMOR="armor", EXTRA_ARMOR="armor", RESISTANCE0_NAME="armor",
    DODGE_RATING="dodge", PARRY_RATING="parry", BLOCK_RATING="block",
    HASTE_RATING="haste", EXPERTISE_RATING="expertise",
}
local function clientStats(link)
    local raw=C_Item.GetItemStats and C_Item.GetItemStats(link)
    if not readableTable(raw) then return end
    local stats={}
    for token,amount in pairs(raw) do
        if readable(token,amount) and type(token)=="string" and type(amount)=="number" then
            local key=token:gsub("^ITEM_MOD_",""):gsub("_SHORT$","")
            local stat=statKeys[key]
            if stat then
                stats[stat]=(stats[stat] or 0)+amount
            elseif key:match("^RESISTANCE[1-6]_NAME$") then
                stats.schoolResist=(stats.schoolResist or 0)+amount
            elseif key:match("^CRIT.*_RATING$") or key:match("^HIT.*_RATING$") then
                local crit=key:sub(1,4)=="CRIT"
                local value=amount/(crit and 14 or 10)
                if not key:find("SPELL",1,true) then
                    stat=crit and "crit" or "hit"
                    stats[stat]=math.max(stats[stat] or 0,value)
                end
                if key:find("SPELL",1,true) or key=="CRIT_RATING" or key=="HIT_RATING" then
                    stat=crit and "spellCrit" or "spellHit"
                    stats[stat]=math.max(stats[stat] or 0,value)
                end
            elseif key=="DEFENSE_SKILL_RATING" then
                stats.defense=amount/1.5
            end
        end
    end
    return stats
end

-- Strip applied enchants and gems. The planner always values its recommended permanent enchant once.
local function itemVariant(id,link)
    local payload=link and link:match("item:([%d:%-]+)")
    local fields={}
    if payload then for value in (payload..":"):gmatch("([^:]*):") do fields[#fields+1]=value end end
    if tonumber(fields[1])~=id then return "item:"..id,false end
    local enchant=tonumber(fields[2]) or 0
    local gems=false
    for i=3,math.min(6,#fields) do gems=gems or (tonumber(fields[i]) or 0)~=0 end
    if fields[2] then fields[2]="" end
    local gemLink=gems and ("item:"..table.concat(fields,":"))
    for i=3,math.min(6,#fields) do fields[i]="" end
    local variant=(tonumber(fields[7]) or 0)~=0 or (tonumber(fields[13]) or 0)>0
    return "item:"..table.concat(fields,":"),variant,enchant,gemLink
end

local function itemFromClient(id,link)
    local inv=C_Item.GetItemInventoryTypeByID(id)
    if not readable(inv) or inv==nil then return nil,true end
    if inv==18 or not B.inventorySlots[inv] then return nil end
    local _,_,_,ilvl,level,_,_,_,_,_,_,cls,sub=C_Item.GetItemInfo(link)
    if not readable(ilvl,level,cls,sub) or not ilvl or not level or not cls or not sub then
        return nil,true
    end
    local stats=clientStats(link)
    if not stats then return nil,true end
    return {id=id,slot=inv,cls=cls,sub=sub,ilvl=ilvl,level=level,stats=stats}
end

local function tooltipRoll(item,context,link,variant,name,equipped)
    local exact=B.linkRoll(item,link)
    if exact then return {stats=exact[2],name=exact[1]} end
    if item.roll and name then
        local match
        for _,option in ipairs(B.rolls[item.roll]) do
            if name==item.name.." "..option[1] then
                if match then match=nil; variant=true; break end
                match=option
            end
        end
        if match then return {stats=match[2],name=match[1]} end
    end
    if variant then
        local actual,base=clientStats(link),clientStats("item:"..item.id)
        if actual and base then
            for key,amount in pairs(base) do actual[key]=(actual[key] or 0)-amount end
            return {stats=actual}
        end
        return nil,true
    end
    if item.roll and not equipped then
        return B.bestRoll(item,context.weights,context.rolls)
    end
end

local installedEnchant={}
for _,enchant in ipairs(B.enchants) do installedEnchant[enchant.enchant]=enchant end

function B.equippedItemRow(id,link,slot,context)
    local clean,variant,enchantID,gemLink=itemVariant(id,link)
    local item,roll,waiting=byID[id]
    if item then
        roll,waiting=tooltipRoll(item,context,clean,variant,link:match("%[(.-)%]"),true)
    else
        item,waiting=itemFromClient(id,clean)
    end
    if waiting or not item then return nil,waiting end
    local score,detail=B.itemScore(item,slot,context.profile,context.weights,context.level,context.mode,roll,context.class)
    local enchant=installedEnchant[enchantID]
    if enchant then score=score+B.scoreStats(enchant.stats,detail.weights) end
    -- For gems or an uncatalogued enchant use only the additional stats the client exposes.
    local extras=(enchantID and enchantID~=0 and not enchant) and link or gemLink
    if extras then
        local actual,base=clientStats(extras),clientStats(clean)
        if not actual or not base then return nil,true end
        score=score+B.scoreStats(actual,detail.weights)-B.scoreStats(base,detail.weights)
    end
    return {item=item,score=score}
end

local function formatScore(value,context)
    return ("BIS Score: %.1f - %s - %s - %d"):format(value,context.profile[1],context.mode,context.ctx.level)
end

local function scoreText(id,link,slot,row,name)
    local context=B.tooltipPlan()
    if not context then return end
    if row then return formatScore(row.score,context) end
    local item=byID[id]
    local clean,variant=itemVariant(id,link)
    local roll,needsData
    context.enchants=context.enchants or {}
    context.rolls=context.rolls or {}
    if item then
        roll,needsData=tooltipRoll(item,context,clean,variant,name)
    else
        item,needsData=itemFromClient(id,clean)
        if not item then return nil,needsData end
    end
    local best
    local slots=B.inventorySlots[item.slot]
    local ctx,profile=context.ctx,context.profile
    if item.cls==11 then
        if ctx.class~="HUNTER" then return end
        slot=B.ammoBagSlot
    end
    -- An equipped weapon has a known hand. Loose one-handers use their best legal hand.
    for _,candidate in ipairs(slots) do
        if (not slot or slot==candidate) and B.usableInSlot(item,candidate,ctx,profile) then
            local score=B.planItemScore(item,candidate,ctx,profile,context.weights,context.mode,roll,context.enchants)
            if not best or score>best then best=score end
        end
    end
    if best==nil then
        best=B.planItemScore(item,slot or slots[1],ctx,profile,context.weights,context.mode,roll,context.enchants)
    end
    return formatScore(best,context),needsData
end

function B.addItemScore(tooltip,id,link,slot,row,name)
    local text,needsData=scoreText(id,link,slot,row,name)
    if text then tooltip:AddLine(text,0.4,0.75,1,true) end
    return needsData
end

local pending=setmetatable({},{__mode="k"})
local function refreshWhenLoaded(tooltip,data,id)
    if not Item or not tooltip.RebuildFromTooltipInfo or pending[tooltip]==data then return end
    local item=Item:CreateFromItemID(id)
    if item:IsItemDataCached() then return end
    pending[tooltip]=data
    item:ContinueOnItemLoad(function()
        if pending[tooltip]~=data then return end
        pending[tooltip]=nil
        if tooltip:IsForbidden() or not tooltip:IsShown() then return end
        local instance=data.dataInstanceID
        if tooltip:GetPrimaryTooltipData()~=data and not (readable(instance) and instance and tooltip:HasDataInstanceID(instance)) then return end
        local manager=TooltipComparisonManager
        local shopping=manager and manager.tooltip and manager.tooltip.shoppingTooltips
        if shopping and (shopping[1]==tooltip or shopping[2]==tooltip) then
            manager:RefreshItems()
        else
            tooltip:RebuildFromTooltipInfo()
        end
    end)
end

local function onItemTooltip(tooltip,data)
    if tooltip:IsForbidden() or not readableTable(data) then return end
    local id,link,guid=data.id,data.hyperlink,data.guid
    if not readable(id,link,guid) then return end
    local info=tooltip:GetProcessingTooltipInfo()
    local args=readableTable(info) and info.getterArgs
    local slot
    if readableTable(args) and readable(info.getterName) then
        if info.getterName=="GetInventoryItem" and readable(args[2]) then slot=args[2] end
        if info.getterName=="GetHyperlink" and readable(args[1]) then link=args[1] end
        if not id and (info.getterName=="GetItemByID" or info.getterName=="GetItemKey" or info.getterName=="GetToyByItemID" or
            info.getterName=="GetInventoryItemByID") and readable(args[1]) then id=args[1] end
        if info.getterName=="GetItemKey" and readable(args[1],args[3]) and type(args[1])=="number"
            and type(args[3])=="number" and args[3]~=0 then
            if not link or not select(2,itemVariant(args[1],link)) then
                link=("item:%d::::::%d"):format(args[1],args[3])
            end
        end
    end
    if guid and C_Item.GetItemLinkByGUID and not link then link=C_Item.GetItemLinkByGUID(guid) end
    if readable(link) and not link and tooltip.GetItem and tooltip:GetPrimaryTooltipData()==data then
        local _,displayed=tooltip:GetItem()
        if readable(displayed) then link=displayed end
    end
    if not readable(link) then return end
    local linkedID=type(link)=="string" and tonumber(link:match("item:(%d+)"))
    id=id or linkedID
    if type(id)~="number" or id<=0 or (linkedID and linkedID~=id) then return end
    if not slot and guid and C_Item.GetItemLocation then
        local loc=C_Item.GetItemLocation(guid)
        if readableTable(loc) and loc:IsEquipmentSlot() then slot=loc:GetEquipmentSlot() end
    end
    if not readable(slot) then return end
    local name=type(link)=="string" and link:match("|h%[(.-)%]|h")
    local line=readableTable(data.lines) and data.lines[1]
    if not name and readableTable(line) and readable(line.leftText) then name=line.leftText end
    local appended=readableTable(info) and readable(info.append) and info.append
    local row=not appended and B.tooltipPlanRow(tooltip,id)
    local prices=ForeverProfitPlansAPI and ForeverProfitPlansAPI.AppendPrimaryItemPrices
    if prices and readable(data.type) and data.type==Enum.TooltipDataType.Item then prices(tooltip,data) end
    if B.addItemScore(tooltip,id,link,slot,row,name) then refreshWhenLoaded(tooltip,data,id) end
    if row then B.addPlanDetails(tooltip,row,name or (tooltip.GetItem and tooltip:GetItem())) end
end

if TooltipDataProcessor and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item,onItemTooltip)
    if Enum.TooltipDataType.Toy then TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Toy,onItemTooltip) end
end
