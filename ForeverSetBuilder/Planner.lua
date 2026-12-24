local _, B = ...

-- A plan has one ammo bag, regardless of which of the four bag slots holds it.
B.ammoBagSlot = 20
B.slots = {1,2,3,15,5,9,10,6,7,8,11,12,13,14,16,17,18,B.ammoBagSlot}
B.slotName = {"Head","Neck","Shoulders","","Chest","Waist","Legs","Feet","Wrists","Hands",
    "Ring 1","Ring 2","Trinket 1","Trinket 2","Back","Main hand","Off hand","Ranged / relic", [B.ammoBagSlot]="Ammo bag"}
B.inventorySlots = {
    [1]={1},[2]={2},[3]={3},[5]={5},[20]={5},[6]={6},[7]={7},[8]={8},[9]={9},[10]={10},
    [11]={11,12},[12]={13,14},[13]={16,17},[14]={17},[15]={18},[16]={15},[17]={16},
    [21]={16},[22]={17},[23]={17},[18]={B.ammoBagSlot},[25]={18},[26]={18},[28]={18},
}

function B.ammoBagDetails(item)
    if item.capacity then
        return ("%d%% ranged attack speed • %d slots for %s"):format(
            item.stats.rangedHaste,item.capacity,item.sub==3 and "bullets" or "arrows")
    end
end

function B.rankBefore(a,b)
    local left,right=B.scoreOrder(a.score),B.scoreOrder(b.score)
    if left~=right then return left>right end
    local x,y = a.item,b.item
    if x.capacity and y.capacity and x.capacity~=y.capacity then return x.capacity>y.capacity end
    if x.ilvl ~= y.ilvl then return x.ilvl>y.ilvl end
    if x.quality ~= y.quality then return x.quality>y.quality end
    return x.id<y.id
end

function B.usableInSlot(item, slot, ctx, profile)
    if ctx.guide19 and B.twinkItem(ctx,slot,item) then return true end
    local role, style = profile[2],profile[4]
    if slot==16 then
        if style=="two" then return item.slot==17 end
        if item.slot==17 then return role~="shield" and style~="daggers" end
        if style=="daggers" then return item.sub==15 end
    elseif slot==17 then
        if role=="shield" then return item.slot==14 end
        if item.cls==2 then return ctx.dual and (style~="daggers" or item.sub==15) end
        if role=="agility" or role=="strength" or role=="bear" then return false end
    end
    return true
end

local function sourceList(item,ctx,completed)
    local list = {}
    for _,id in ipairs(item.sources) do
        local s = B.sources[id]
        local pvp=s.label:sub(1,4)=="PvP:"
        local included=not ctx.filter or ctx.filter=="All" or ((ctx.filter=="PvP")==pvp)
        if included and s.level<=ctx.level and (not s.faction or s.faction==ctx.faction)
            and B.maskAllows(s.classes,ctx.bit) and B.maskAllows(s.races,ctx.race) then
            local done = false
            if s.quest and ctx.foreign then done=ctx.completedQuests and ctx.completedQuests[s.quest]
            elseif s.quest and C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
                if completed[s.quest]==nil then completed[s.quest]=C_QuestLog.IsQuestFlaggedCompleted(s.quest) or false end
                done=completed[s.quest]
            end
            if not done or (ctx.foreign and ctx.ownedRewards and ctx.ownedRewards[item.id]) or
                (not ctx.foreign and C_Item and C_Item.GetItemCount and (C_Item.GetItemCount(item.id,true) or 0)>0) then
                list[#list+1]=s
            end
        end
    end
    return list
end

-- A candidate keeps all eligible routes. A second copy of a one-time reward
-- is only possible if another nonexclusive source exists.
local ammoSubclass={[2]=2,[18]=2,[3]=3} -- Bow and crossbow use arrows, gun uses bullets.
function B.ammoSubclass(weapon)
    return weapon and weapon.cls==2 and ammoSubclass[weapon.sub]
end

local function routeFor(row,slot,set)
    if slot==B.ammoBagSlot then
        local weapon=set[18] and set[18].item
        if row.item.sub~=B.ammoSubclass(weapon) then return end
    end
    if slot==17 and set[16] and set[16].item.slot==17 then return end
    if slot==16 and row.item.slot==17 and set[17] then return end
    for _,other in pairs(set) do
        if row.item.limit and row.item.limit==other.item.limit then return end
    end
    for _,s in ipairs(row.sources) do
        local free = true
        for _,other in pairs(set) do
            if s.quest and other.source.quest==s.quest and
                (row.item.id==other.item.id or (s.choice and other.source.choice==s.choice)) then
                free=false
                break
            end
        end
        if free then return s end
    end
end

local function selection(row,source)
    return {item=row.item,score=row.score,source=source,sources=row.sources,roll=row.roll,enchant=row.enchant,breakdown=row.breakdown}
end

local function first(rows,slot,set,id)
    for _,row in ipairs(rows) do
        if (id and row.item.id==id) or (not id and row.score>0) then
            local source=routeFor(row,slot,set)
            if source then return selection(row,source) end
        end
    end
end

function B.bestRoll(item, weights, rolls)
    if not item.roll then return end
    if not rolls[item.roll] then
        local best={score=0}
        for _,option in ipairs(B.rolls[item.roll]) do
            local score=B.scoreStats(option[2],weights)
            if B.scoreOrder(score)>B.scoreOrder(best.score) then best={score=score,name=option[1],stats=option[2],bonusID=option[3]} end
        end
        rolls[item.roll]=best
    end
    return rolls[item.roll]
end

-- Forever encodes a random roll as an item bonus, alongside any other bonuses.
local bonusList = "^item:%d+"..string.rep(":[^:|]*",11)..":(%d+):([%d:%-]+)"
function B.linkRoll(item,link)
    if not item.roll or not link then return end
    local payload=link:match("(item:[%d:%-]+)")
    local count,ids
    if payload then count,ids=payload:match(bonusList) end
    if not count then return end
    local index=0
    for id in (ids..":"):gmatch("([^:]*):") do
        index=index+1
        if index>tonumber(count) then break end
        for _,option in ipairs(B.rolls[item.roll]) do
            if option[3]==tonumber(id) then return option end
        end
    end
end

function B.planItemScore(item,slot,ctx,profile,weights,mode,roll,enchants)
    -- Non-weapon pieces in the same slot use identical derived weights in this plan.
    local shared=item.cls~=2 and enchants[slot]
    local score,breakdown=B.itemScore(item,slot,profile,weights,ctx.level,mode,roll,ctx.class,shared)
    if item.cls~=2 then enchants[slot]=breakdown.weights end
    local enchant,bonus=B.bestEnchant(item,slot,ctx,profile,mode,enchants,breakdown.weights)
    breakdown.enchant=bonus
    return score+bonus,breakdown,enchant
end

function B.rankItems(ctx, profile, mode, weights, custom)
    weights=weights or B.scoreWeights(profile,mode,ctx.level,ctx)
    local lists, completed, rolls, enchants = {},{},{},{}
    local browseOnly={}
    for _,slot in ipairs(B.slots) do lists[slot]={}; browseOnly[slot]={} end
    for _,item in ipairs(B.items) do
        local sources=B.canWear(item,ctx) and sourceList(item,ctx,completed)
        if sources and #sources>0 then
            local roll=B.bestRoll(item,weights,rolls)
            for _,slot in ipairs(B.inventorySlots[item.slot]) do
                local preferred=B.usableInSlot(item,slot,ctx,profile)
                -- A role's preferred weapon style is not an equipment restriction.
                -- Keep other legal choices in custom search, respecting dual wield.
                if preferred or (custom and (slot~=17 or item.cls~=2 or ctx.dual)) then
                    local selectedRoll=roll
                    if ctx.guide19 then selectedRoll=B.twinkRoll(ctx,slot,item,roll) end
                    local score,breakdown,enchant=B.planItemScore(item,slot,ctx,profile,weights,mode,selectedRoll,enchants)
                    if ctx.guide19 and B.twinkItem(ctx,slot,item) then
                        enchant=B.twinkEnchant(ctx,slot,item,enchant)
                        local bonus=B.scoreStats(enchant and enchant.stats or {},breakdown.weights)
                        score=score-breakdown.enchant+bonus
                        breakdown.enchant=bonus
                    end
                    -- Keep uncertain acquisitions out of automatic picks and set-bonus searches.
                    local manual=not preferred or item.review or (score<=0 and not item.effect and not item.setID)
                    local list=manual and browseOnly[slot] or lists[slot]
                    list[#list+1]={item=item,score=score,sources=sources,roll=selectedRoll,enchant=enchant,breakdown=breakdown}
                end
            end
        end
    end
    for _,list in pairs(lists) do table.sort(list,B.rankBefore) end
    -- Keep the public slot arrays iterable without exposing metadata as a slot.
    setmetatable(lists,{__index={browseOnly=browseOnly,context={ctx=ctx,profile=profile,mode=mode,weights=weights}}})
    return lists
end

-- For flexible weapon users compare both hands together. Check main-hand
-- alternatives until even the best off-hand could no longer improve the pair.
local function weapons(lists,set)
    if set[16] then
        set[17]=set[17] or first(lists[17],17,set)
        return
    end
    local best, main, off = -1,nil,nil
    local ceiling = set[17] and set[17].score or (lists[17][1] and lists[17][1].score or 0)
    local fixedOff = set[17]
    for _,row in ipairs(lists[16]) do
        if B.scoreOrder(row.score+ceiling)<=B.scoreOrder(best) then break end
        local source=routeFor(row,16,set)
        if source and row.score>0 then
            set[16]=selection(row,source)
            local partner=fixedOff or (row.item.slot~=17 and first(lists[17],17,set))
            local total=row.score+(partner and partner.score or 0)
            if B.scoreOrder(total)>B.scoreOrder(best) then best,main,off=total,set[16],partner end
            set[16]=nil
        end
    end
    set[16],set[17]=main,off or fixedOff
end

local function pinnedRow(lists,slot,set,id)
    return first(lists[slot],slot,set,id) or
        (lists.browseOnly and first(lists.browseOnly[slot],slot,set,id))
end

function B.buildSet(lists,pins,individualOnly)
    local set,locked = {},{}
    for _,slot in ipairs(B.slots) do
        if slot~=B.ammoBagSlot and pins[slot] then
            set[slot]=pinnedRow(lists,slot,set,pins[slot])
            locked[slot]=set[slot]
        end
    end
    if B.applyTwinkChoices then B.applyTwinkChoices(lists,set,locked,pins) end
    weapons(lists,set)
    for _,slot in ipairs(B.slots) do
        if slot~=16 and slot~=17 and slot~=B.ammoBagSlot and not set[slot] then set[slot]=first(lists[slot],slot,set) end
    end
    if not individualOnly and lists.context and B.optimizeSet then set=B.optimizeSet(lists,set,locked) end
    local bag=B.ammoBagSlot
    if pins[bag] then locked[bag]=pinnedRow(lists,bag,set,pins[bag]) end
    set[bag]=locked[bag] or first(lists[bag],bag,set)
    return set,locked
end

function B.pieceEnchants(row,slot,context)
    return B.enchantOptions(row.item,slot,context.ctx,context.profile,context.mode,row.breakdown.weights,true)
end

function B.changePiece(set,pins,state,slot,row,spell)
    state.enchants=state.enchants or {}
    if set[slot] then state.enchants[B.gearKey(slot,set[slot])]=nil end
    pins[slot]=row and row.item.id
    if row then state.enchants[B.gearKey(slot,row)]=spell end
    local bag=set[B.ammoBagSlot]
    if slot==18 and bag and (not row or B.ammoSubclass(row.item)~=bag.item.sub) then
        pins[B.ammoBagSlot]=nil
        state.enchants[B.gearKey(B.ammoBagSlot,bag)]=nil
    end
end

-- Apply enchant overrides to the selected copies, never to the ranking rows.
-- Two copies of an item may have different enchants, including explicit zero.
function B.selectedOutfit(lists,pins,state)
    local set,locked
    if state.custom then
        set={}
        for _,slot in ipairs(B.slots) do
            if pins[slot] then set[slot]=pinnedRow(lists,slot,set,pins[slot]) end
        end
        locked=set
    else
        set,locked=B.buildSet(lists,pins)
        if not next(state.enchants or {}) then return set,locked end
    end
    local context=lists.context
    for _,slot in ipairs(B.slots) do
        local row=set[slot]
        local spell=row and state.enchants and state.enchants[B.gearKey(slot,row)]
        if row and (state.custom or spell~=nil) then
            local bonus=0
            local chosen
            if spell and spell~=0 then
                local options=B.pieceEnchants(row,slot,context)
                for _,option in ipairs(options) do
                    if option.enchant.spell==spell then chosen,bonus=option.enchant,option.score; break end
                end
            end
            if chosen~=row.enchant and (chosen or state.custom or spell==0) then
                local detail={}
                for k,v in pairs(row.breakdown) do detail[k]=v end
                row.enchant=chosen
                row.score=row.score-(detail.enchant or 0)+bonus
                detail.enchant=bonus
                row.breakdown=detail
            end
        end
    end
    return set,locked
end

B.routeFor=routeFor
B.selection=selection

function B.optionConstraints(lists,slot,locked,set)
    local others={}
    for index,row in pairs(locked) do
        if index~=slot and (slot~=18 or index~=B.ammoBagSlot) then others[index]=row end
    end
    if slot==B.ammoBagSlot then
        if not set then
            local pins={}
            for index,row in pairs(locked) do pins[index]=row.item.id end
            set=B.buildSet(lists,pins)
        end
        others[18]=set[18]
    end
    return others
end

function B.options(lists,slot,locked,set)
    local result,others = {},B.optionConstraints(lists,slot,locked,set)
    local byPair=slot==16 and not others[17]
    local maxOff=byPair and lists[17][1] and lists[17][1].score or 0
    for _,row in ipairs(lists[slot]) do
        if byPair and #result==3 and B.scoreOrder(row.score+maxOff)<B.scoreOrder(result[3].pairScore) then break end
        local source=routeFor(row,slot,others)
        if source and row.score>0 then
            local candidate=selection(row,source)
            result[#result+1]=candidate
            if byPair then
                others[16]=candidate
                local off=row.item.slot~=17 and first(lists[17],17,others)
                others[16]=nil
                candidate.pairScore=row.score+(off and off.score or 0)
                table.sort(result,function(a,b)
                    local left,right=B.scoreOrder(a.pairScore),B.scoreOrder(b.pairScore)
                    if left~=right then return left>right end
                    return B.rankBefore(a,b)
                end)
                result[4]=nil
            elseif #result==3 then break end
        end
    end
    return result
end
