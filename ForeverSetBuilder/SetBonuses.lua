local _, B = ...

local function copy(t)
    local r={}
    for k,v in pairs(t) do r[k]=v end
    return r
end

-- A second copy of the same ring contributes its stats but counts as one set piece.
function B.countSetPiece(counts,seen,item)
    if item.setID and not seen[item.id] then
        counts[item.setID]=(counts[item.setID] or 0)+1
        seen[item.id]=true
    end
end

function B.setScore(set,context)
    local total,bonus,counts,seen=0,0,{},{}
    for _,row in pairs(set) do
        total=total+row.score
        B.countSetPiece(counts,seen,row.item)
    end
    if context then
        for id,count in pairs(counts) do
            for _,effect in ipairs(B.itemSets[id] and B.itemSets[id].bonuses or {}) do
                if count>=effect.count then bonus=bonus+B.scoreEffect(effect,context.weights,context.mode) end
            end
        end
    end
    return total+bonus,bonus
end

-- Search whole set-piece bundles, rather than requiring each piece to win alone.
-- This is an improving bundle search, not an exhaustive search of every outfit.
function B.optimizeSet(lists,set,locked)
    local context=lists.context
    if not lists.bundles then
        local bundles,ids={},{}
        for _,slot in ipairs(B.slots) do
            for _,row in ipairs(lists[slot]) do
                local id=row.item.setID
                if id and B.itemSets[id] then
                    local bonus=0
                    for _,e in ipairs(B.itemSets[id].bonuses) do bonus=bonus+B.scoreEffect(e,context.weights,context.mode) end
                    if bonus>0 then
                        if not bundles[id] then bundles[id]={}; ids[#ids+1]=id end
                        bundles[id][slot]=bundles[id][slot] or {}
                        table.insert(bundles[id][slot],row)
                    end
                end
            end
        end
        table.sort(ids)
        local metadata=getmetatable(lists).__index
        metadata.bundles,metadata.bundleIDs=bundles,ids
    end
    local score=B.setScore(set,context)
    local improved=true
    while improved do
        improved=false
        for _,id in ipairs(lists.bundleIDs) do
            local slots,choices={},{}
            local trial=copy(set)
            for _,slot in ipairs(B.slots) do
                if lists.bundles[id][slot] and not locked[slot] then
                    slots[#slots+1]=slot
                    choices[slot]={}
                    local seen={}
                    local function add(row)
                        if row and not seen[row.item.id] then
                            seen[row.item.id]=true
                            choices[slot][#choices[slot]+1]=row
                        end
                    end
                    add(set[slot]); add(lists[slot][1])
                    for _,row in ipairs(lists.bundles[id][slot]) do add(row) end
                    trial[slot]=nil
                end
            end
            local best=set
            local remaining,raw,possible={ [#slots+1]=0 },0,{}
            for _,row in pairs(trial) do
                raw=raw+row.score
                if row.item.setID then possible[row.item.setID]=(possible[row.item.setID] or 0)+1 end
            end
            for index=#slots,1,-1 do
                local maximum,seen=0,{}
                for _,row in ipairs(choices[slots[index]]) do
                    maximum=math.max(maximum,row.score)
                    if row.item.setID then seen[row.item.setID]=true end
                end
                remaining[index]=remaining[index+1]+maximum
                for setID in pairs(seen) do possible[setID]=(possible[setID] or 0)+1 end
            end
            -- Optimistic ceiling includes every attainable bonus, even mutually
            -- exclusive ones. Pruning cannot discard an improving bundle.
            local bonusCeiling=0
            for setID,count in pairs(possible) do
                for _,e in ipairs(B.itemSets[setID] and B.itemSets[setID].bonuses or {}) do
                    if count>=e.count then bonusCeiling=bonusCeiling+math.max(0,B.scoreEffect(e,context.weights,context.mode)) end
                end
            end
            local function search(index,rawScore)
                if rawScore+remaining[index]+bonusCeiling<=score+.00001 then return end
                if index>#slots then
                    local value=B.setScore(trial,context)
                    if value>score+.00001 then best,score,improved=copy(trial),value,true end
                    return
                end
                local slot=slots[index]
                for _,row in ipairs(choices[slot]) do
                    local route=B.routeFor(row,slot,trial)
                    if route then
                        trial[slot]=B.selection(row,route)
                        search(index+1,rawScore+row.score)
                        trial[slot]=nil
                    end
                end
                -- An empty off-hand remains legitimate for a two-handed plan.
                if slot==17 and trial[16] and trial[16].item.slot==17 then search(index+1,rawScore) end
            end
            if #slots>0 then search(1,raw) end
            set=best
        end
    end
    return set
end

-- Compare the usual individual alternatives plus available set pieces and the
-- selected bundle piece. Each alternative gets a fresh complete-plan comparison.
function B.planOptions(lists,slot,locked,set,state)
    local pool,seen={},{}
    local function add(row)
        if row and not seen[row.item.id] then seen[row.item.id]=true; pool[#pool+1]=row end
    end
    for _,row in ipairs(B.options(lists,slot,locked,set)) do add(row) end
    add(set[slot])
    for _,row in ipairs(lists[slot]) do if row.item.setID and lists.bundles[row.item.setID] then add(row) end end
    local baseline=B.setScore(set,lists.context)
    local pins={}
    for index,row in pairs(B.optionConstraints(lists,slot,locked,set)) do pins[index]=row.item.id end
    -- A ranged alternative retains a pinned bag whenever the new weapon can use it.
    if slot==18 and locked[B.ammoBagSlot] then pins[B.ammoBagSlot]=locked[B.ammoBagSlot].item.id end
    local options={}
    for _,row in ipairs(pool) do
        pins[slot]=row.item.id
        local alternative,locks=B.selectedOutfit(lists,pins,state or {})
        local valid=locks[slot] and locks[slot].item.id==row.item.id
        for index,id in pairs(pins) do
            if not (slot==18 and index==B.ammoBagSlot) and (not locks[index] or locks[index].item.id~=id) then valid=false end
        end
        if valid then
            local candidate=alternative[slot]
            candidate.planDelta=B.setScore(alternative,lists.context)-baseline
            options[#options+1]=candidate
        end
    end
    table.sort(options,function(a,b)
        local left,right=B.scoreOrder(a.planDelta),B.scoreOrder(b.planDelta)
        if left~=right then return left>right end
        return B.rankBefore(a,b)
    end)
    return {options[1],options[2],options[3]}
end

function B.browseOptions(lists,slot,locked,page,set,query)
    local others,all=B.optionConstraints(lists,slot,locked,set),{}
    query=(query or ""):lower():match("^%s*(.-)%s*$")
    for _,rows in ipairs({lists[slot],lists.browseOnly and lists.browseOnly[slot]}) do
        for _,row in ipairs(rows) do
            local name=(row.item.name or "").." "..(row.roll and row.roll.name or "")
            if query=="" or tostring(row.item.id)==query or name:lower():find(query,1,true) then
                local route=B.routeFor(row,slot,others)
                if route then all[#all+1]=B.selection(row,route) end
            end
        end
    end
    table.sort(all,B.rankBefore)
    local pages=math.max(1,math.ceil(#all/3))
    page=math.max(1,math.min(page,pages))
    return {all[(page-1)*3+1],all[(page-1)*3+2],all[(page-1)*3+3]},page,pages
end
