local _, B = ...

function B.enchantAllowed(enchant,item,ctx)
    return (not enchant.cls or enchant.cls==item.cls)
        and B.maskAllows(enchant.inv,2^item.slot)
        and B.maskAllows(enchant.sub,2^(item.sub or 0))
        and (enchant.ilvl or 0)<=item.ilvl
        and (enchant.level or 0)<=ctx.level
        and (not enchant.skill or B.skillRank(ctx,enchant.skill)>=(enchant.rank or 1))
end

function B.enchantOptions(item,slot,ctx,profile,mode)
    local w=B.equipmentWeights(item,slot,profile,B.scoreWeights(profile,mode,ctx.level,ctx),ctx.level,ctx.class)
    local options={}
    for _,e in ipairs(B.enchants) do
        if B.enchantAllowed(e,item,ctx) then
            local score=0
            for stat,amount in pairs(e.stats) do score=score+(w[stat] or 0)*amount end
            if score>0 then options[#options+1]={enchant=e,score=score} end
        end
    end
    table.sort(options,function(a,b)
        if a.score~=b.score then return a.score>b.score end
        return a.enchant.spell<b.enchant.spell
    end)
    return options
end

function B.bestEnchant(item,slot,ctx,profile,mode,cache)
    local key=table.concat({item.cls,item.sub or 0,item.slot,item.ilvl,slot,B.itemSpeed[item.id] or 2.5},"/")
    if cache[key]==nil then cache[key]=B.enchantOptions(item,slot,ctx,profile,mode)[1] or false end
    local pick=cache[key]
    return pick and pick.enchant, pick and pick.score or 0
end
