local _, B = ...

function B.twinkPreset(class,key)
    for _,p in ipairs(B.TwinkGuide.classes[class] or {}) do if p.key==key then return p end end
end

function B.twinkChoice(ctx,mode,pref)
    if ctx.level~=19 or mode~="PvP" then return end
    local p=B.twinkPreset(ctx.class,pref.guide19)
    return p
end

-- Published 10- and 15-point targets are independent allocations (Rogue respecs).
-- For intermediate Legacy ranks use a prerequisite-valid prefix of the 15-point target.
function B.twinkRecommendation(class,key,legacy)
    local preset=B.twinkPreset(class,key)
    if not preset then return end
    legacy=math.max(0,math.min(5,math.floor(tonumber(legacy) or 0)))
    local data=B.TalentData.classes[class]
    local byName,byCode={},{}
    for _,t in ipairs(data.talents) do byName[t[2]]=t; byCode[t[1]]=t end
    local pending={}
    for _,entry in ipairs(preset.talents[legacy==0 and 10 or 15]) do
        local t=byName[entry[1]]
        if not t or entry[2]>t[4] then return nil,"Guide talent is unavailable: "..entry[1] end
        for n=1,entry[2] do pending[#pending+1]=t end
    end
    local ranks,totals,sequence={},{0,0,0},{}
    while #sequence<10+legacy do
        local found
        for i,t in ipairs(pending) do
            if totals[t[3]+1]>=t[5] and (not t[6] or (ranks[t[6]] or 0)>=(t[7] or 0)) then found=i; break end
        end
        if not found then return nil,"Guide talents do not meet the current prerequisites." end
        local t=table.remove(pending,found)
        sequence[#sequence+1]=t
        ranks[t[1]]=(ranks[t[1]] or 0)+1; totals[t[3]+1]=totals[t[3]+1]+1
    end
    local plan={class=class,data=data,level=19,legacy=legacy,guide19=key,profileID=preset.profile,mode="PvP",
        byCode=byCode,sequence=sequence,target=ranks,
        build={id="twink19/"..key.."/"..legacy,name="Mocha 19 • "..preset.name,source=B.TwinkGuide.source}}
    return {profileID=preset.profile,plan=plan,points=10+legacy,ranks=ranks,totals=totals,legacy=legacy,
        objective="guide selection",note="Mocha's level-19 PvP guide • "..B.TwinkGuide.updated..
        (legacy>0 and legacy<5 and " • Partial 15-point allocation; may require a respec." or " • Published talent allocation.")}
end

function B.twinkOptions(ctx,slot)
    local preset=B.twinkPreset(ctx.class,ctx.guide19)
    return preset and preset.gear[slot] or {}
end

function B.twinkItem(ctx,slot,item)
    for _,o in ipairs(B.twinkOptions(ctx,slot)) do
        if o.id==item.id and (not o.faction or o.faction==ctx.faction) then return o end
    end
end

function B.twinkRoll(ctx,slot,item,roll)
    local choice=B.twinkItem(ctx,slot,item)
    if choice and choice.suffix then
        for _,o in ipairs(B.rolls[item.roll] or {}) do
            if o[1]==choice.suffix then return {name=o[1],stats=o[2],bonusID=o[3]} end
        end
        return nil -- Never label an unavailable random suffix as the guide's choice.
    end
    return roll
end

function B.twinkEnchant(ctx,slot,item,rankedEnchant)
    local preset=B.twinkPreset(ctx.class,ctx.guide19)
    if not preset then return end
    -- The imported guide omits necklace enchants. Use the current scored choice for that slot.
    if slot==2 and not preset.enchants[slot] then return rankedEnchant end
    for _,o in ipairs(preset.enchants[slot] or {}) do
        -- The source makes boot stamina conditional on the movement talent.
        local speedOK=o.id~=20020 or ((ctx.statTalents or {})["Pursuit of Justice"] or 0)>=2
        -- Use the guide's confirmed fallback until low-level Obsidian Scope application is verified.
        local id=o.id==1217206 and 3976 or o.id
        for _,e in ipairs(B.enchants) do
            if e.spell==id and speedOK and B.enchantAllowed(e,item,ctx) then return e end
        end
    end
end

-- User pins win. Guide choices remain subject to the ordinary source and quest
-- exclusivity checks. Missing choices are disclosed instead of invented.
function B.applyTwinkChoices(lists,set,locked,pins)
    local ctx=lists.context and lists.context.ctx
    if not ctx or not ctx.guide19 then return end
    for _,slot in ipairs(B.slots) do
        if not pins[slot] then
            local choices=B.twinkOptions(ctx,slot)
            for _,choice in ipairs(choices) do
                if not choice.faction or choice.faction==ctx.faction then
                    for _,row in ipairs(lists[slot]) do
                        if row.item.id==choice.id and (not choice.suffix or (row.roll and row.roll.name==choice.suffix)) then
                            local source=B.routeFor(row,slot,set)
                            if source then set[slot]=B.selection(row,source); locked[slot]=set[slot]; break end
                        end
                    end
                    if set[slot] then break end
                end
            end
        end
    end
    -- The source pairs the fishing-boot alternative with a different Fang belt.
    local boots=set[8] and set[8].item.id
    local belt
    if ctx.class=="HUNTER" and ctx.guide19=="marks" and boots==10411 then belt=6468
    elseif ctx.class=="ROGUE" and (ctx.guide19=="swords" or ctx.guide19=="dagger") and boots==19969 then belt=10412 end
    if belt and not pins[6] then
        local previous=set[6]; set[6]=nil
        for _,row in ipairs(lists[6]) do
            if row.item.id==belt then
                local source=B.routeFor(row,6,set)
                if source then set[6]=B.selection(row,source); locked[6]=set[6]; break end
            end
        end
        set[6]=set[6] or previous
    end
end

function B.twinkMissing(ctx,set,pins)
    local missing={}
    if not ctx.guide19 then return missing end
    for _,slot in ipairs(B.slots) do
        local choices=B.twinkOptions(ctx,slot)
        if #choices>0 and not (pins and pins[slot]) then
            local row=set[slot]
            local choice=row and B.twinkItem(ctx,slot,row.item)
            if not choice or (choice.suffix and (not row.roll or row.roll.name~=choice.suffix)) then
                missing[#missing+1]=B.slotName[slot]
            end
        end
    end
    return missing
end

-- This is an armour/health scenario, not a combat-rotation or win-rate simulation.
-- Classic armour formula is an explicit estimate for Forever; bleeds bypass armour.
function B.survivalEstimate(info,form,physicalShare)
    local stats=B.projectedStats(info,form)
    local armor=math.max(0,stats.armor)
    local reduction=math.min(.75,armor/(armor+400+85*info.ctx.level))
    local share=math.max(0,math.min(1,physicalShare or 1))
    return {hp=stats.hp,armor=armor,reduction=reduction,
        effectiveHealth=stats.hp/(1-share*reduction),physicalShare=share}
end
