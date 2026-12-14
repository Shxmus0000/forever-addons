local _, B = ...

function B.enchantAllowed(enchant,item,ctx)
    return (not enchant.cls or enchant.cls==item.cls)
        and B.maskAllows(enchant.inv,2^item.slot)
        and B.maskAllows(enchant.sub,2^(item.sub or 0))
        and (enchant.ilvl or 0)<=item.ilvl
        and (enchant.level or 0)<=ctx.level
        and (not enchant.skill or B.skillRank(ctx,enchant.skill)>=(enchant.rank or 1))
end

function B.enchantOptions(item,slot,ctx,profile,mode,equipmentWeights,includeUnscored)
    if item.cls==11 then return {} end
    local w=equipmentWeights or B.equipmentWeights(item,slot,profile,B.scoreWeights(profile,mode,ctx.level,ctx),ctx.level,ctx.class)
    local options={}
    for _,e in ipairs(B.enchants) do
        if B.enchantAllowed(e,item,ctx) then
            local score=B.scoreStats(e.stats,w)
            if score>0 or includeUnscored then options[#options+1]={enchant=e,score=score} end
        end
    end
    table.sort(options,function(a,b)
        local left,right=B.scoreOrder(a.score),B.scoreOrder(b.score)
        if left~=right then return left>right end
        return a.enchant.spell<b.enchant.spell
    end)
    return options
end

function B.bestEnchant(item,slot,ctx,profile,mode,cache,equipmentWeights)
    if item.cls==11 then return nil,0 end
    -- A ranking pass shares level, skills, role and activity. Group by equipment
    -- restrictions and hand speed, then check each piece's own item-level gate.
    local key=table.concat({item.cls,item.sub or 0,item.slot,slot,B.itemSpeed[item.id] or 2.5},"/")
    local options=cache[key]
    if not options then
        local template={cls=item.cls,sub=item.sub,slot=item.slot,id=item.id,ilvl=math.huge}
        options=B.enchantOptions(template,slot,ctx,profile,mode,equipmentWeights)
        cache[key]=options
    end
    for _,pick in ipairs(options) do
        if (pick.enchant.ilvl or 0)<=item.ilvl then return pick.enchant,pick.score end
    end
    return nil,0
end
