local _, B = ...

B.slots = {1,2,3,15,5,9,10,6,7,8,11,12,13,14,16,17,18}
B.slotName = {"Head","Neck","Shoulders","","Chest","Waist","Legs","Feet","Wrists","Hands",
    "Ring 1","Ring 2","Trinket 1","Trinket 2","Back","Main hand","Off hand","Ranged / relic"}
local inventorySlots = {
    [1]={1},[2]={2},[3]={3},[5]={5},[20]={5},[6]={6},[7]={7},[8]={8},[9]={9},[10]={10},
    [11]={11,12},[12]={13,14},[13]={16,17},[14]={17},[15]={18},[16]={15},[17]={16},
    [21]={16},[22]={17},[23]={17},[25]={18},[26]={18},[28]={18},
}

local function rank(a,b)
    if a.score ~= b.score then return a.score>b.score end
    local x,y = a.item,b.item
    if x.ilvl ~= y.ilvl then return x.ilvl>y.ilvl end
    if x.quality ~= y.quality then return x.quality>y.quality end
    return x.id<y.id
end

local function usableInSlot(item, slot, ctx, profile)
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
            if s.quest and C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then
                if completed[s.quest]==nil then completed[s.quest]=C_QuestLog.IsQuestFlaggedCompleted(s.quest) or false end
                done=completed[s.quest]
            end
            if not done or (C_Item and C_Item.GetItemCount and (C_Item.GetItemCount(item.id,true) or 0)>0) then
                list[#list+1]=s
            end
        end
    end
    return list
end

-- A candidate keeps all eligible routes. A second copy of a one-time reward
-- is only possible if another nonexclusive source exists.
local function routeFor(row,slot,set)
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

function B.rankItems(ctx, profile, mode)
    local lists, completed, weights, rolls, enchants = {},{},B.scoreWeights(profile,mode,ctx.level,ctx),{},{}
    for _,slot in ipairs(B.slots) do lists[slot]={} end
    for _,item in ipairs(B.items) do
        if B.canWear(item,ctx) then
            local sources
            local roll
            if item.roll then
                roll=rolls[item.roll]
                if not roll then
                    roll={score=0}
                    for _,option in ipairs(B.rolls[item.roll]) do
                        local bonus=0
                        for stat,n in pairs(option[2]) do bonus=bonus+(weights[stat] or 0)*n end
                        if bonus>roll.score then roll={score=bonus,name=option[1],stats=option[2]} end
                    end
                    rolls[item.roll]=roll
                end
            end
            for _,slot in ipairs(inventorySlots[item.slot]) do
                if usableInSlot(item,slot,ctx,profile) then
                    local score,breakdown=B.itemScore(item,slot,profile,weights,ctx.level,mode,roll,ctx.class)
                    local enchant,bonus=B.bestEnchant(item,slot,ctx,profile,mode,enchants)
                    score=score+bonus
                    breakdown.enchant=bonus
                    if score>0 or item.effect or item.setID then
                        sources=sources or sourceList(item,ctx,completed)
                        if #sources>0 then
                            local list=lists[slot]
                            list[#list+1]={item=item,score=score,sources=sources,roll=roll,enchant=enchant,breakdown=breakdown}
                        end
                    end
                end
            end
        end
    end
    for _,list in pairs(lists) do table.sort(list,rank) end
    -- Keep the public slot arrays iterable without exposing metadata as a slot.
    setmetatable(lists,{__index={context={ctx=ctx,profile=profile,mode=mode,weights=weights}}})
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
        if row.score+ceiling<=best then break end
        local source=routeFor(row,16,set)
        if source and row.score>0 then
            set[16]=selection(row,source)
            local partner=fixedOff or (row.item.slot~=17 and first(lists[17],17,set))
            local total=row.score+(partner and partner.score or 0)
            if total>best then best,main,off=total,set[16],partner end
            set[16]=nil
        end
    end
    set[16],set[17]=main,off or fixedOff
end

function B.buildSet(lists,pins,individualOnly)
    local set,locked = {},{}
    for _,slot in ipairs(B.slots) do
        if pins[slot] then
            set[slot]=first(lists[slot],slot,set,pins[slot])
            locked[slot]=set[slot]
        end
    end
    weapons(lists,set)
    for _,slot in ipairs(B.slots) do
        if slot~=16 and slot~=17 and not set[slot] then set[slot]=first(lists[slot],slot,set) end
    end
    if not individualOnly and lists.context and B.optimizeSet then set=B.optimizeSet(lists,set,locked) end
    return set,locked
end

B.routeFor=routeFor
B.selection=selection

function B.options(lists,slot,locked)
    local result,others = {},{}
    for index,row in pairs(locked) do if index~=slot then others[index]=row end end
    local byPair=slot==16 and not others[17]
    local maxOff=byPair and lists[17][1] and lists[17][1].score or 0
    for _,row in ipairs(lists[slot]) do
        if byPair and #result==3 and row.score+maxOff<result[3].pairScore then break end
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
                    if a.pairScore~=b.pairScore then return a.pairScore>b.pairScore end
                    return rank(a,b)
                end)
                result[4]=nil
            elseif #result==3 then break end
        end
    end
    return result
end
