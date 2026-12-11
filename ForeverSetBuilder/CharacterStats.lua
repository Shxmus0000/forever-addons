local _, B = ...

local primary={"str","agi","sta","int","spi"}
local schools={"arcane","fire","frost","holy","nature","shadow"}
local apPerLevel={WARRIOR=3,PALADIN=3,HUNTER=2,ROGUE=2,SHAMAN=2}
local function whole(value)
    return math.floor(value+.000001)
end

local function add(total,stats)
    for key,value in pairs(stats or {}) do total[key]=(total[key] or 0)+value end
end

local function gearBonuses(info)
    local total,counts,seen={},{},{}
    local override=info.state.enchants or {}
    for slot,row in pairs(info.set) do
        local item=row.item
        add(total,item.stats)
        total.itemArmor=(total.itemArmor or 0)+(item.stats.armor or 0)
        add(total,row.roll and row.roll.stats)
        for _,effect in ipairs(item.effects or {}) do
            -- Scoring also values uptime averages. Only permanent equip stats belong here.
            if effect.text:match("^Equip:") then add(total,effect.stats) end
        end
        local selected=override[B.gearKey(slot,row)]
        local options=selected and B.enchantOptions(item,slot,info.ctx,info.profile,info.mode)
        local enchant=B.plannedEnchant(row,selected,options)
        add(total,enchant and enchant.stats)
        B.countSetPiece(counts,seen,item)
    end
    for id,count in pairs(counts) do
        for _,effect in ipairs(B.itemSets[id] and B.itemSets[id].bonuses or {}) do
            if count>=effect.count then add(total,effect.stats) end
        end
    end
    return total
end

local function druidForm(info)
    if info.ctx.class~="DRUID" then return end
    if info.profile[2]=="bear" and info.ctx.level>=10 then
        return info.ctx.level>=40 and "Dire Bear Form" or "Bear Form"
    elseif info.profile[4]=="feral" and info.profile[2]~="bear" and info.ctx.level>=20 then
        return "Cat Form"
    elseif ((info.ctx.statTalents or {})["Moonkin Form"] or 0)>0 and info.profile[2]=="caster" then
        return "Moonkin Form"
    end
    return "Caster Form"
end

local function resourceBonus(stat,perPoint)
    return math.min(20,stat)+math.max(0,stat-20)*perPoint
end

local function characterStats(info,gear,form)
    local ctx=info.ctx
    local class,level=ctx.class,ctx.level
    local base=B.characterBases[class][level]
    local race=B.raceStats[ctx.race]
    local rules=B.statRules.classes[class]
    local talents=ctx.statTalents or {}
    local function rank(name) return talents[name] or 0 end
    local s={}
    for i,key in ipairs(primary) do
        s[key]=base[i]+(race and race[i+1] or 0)+(gear[key] or 0)
    end
    local hpPct,manaPct=1,1
    local armorPct,formHP,formAP=1,0,0
    local apFromInt,spellFromInt,healFromInt=0,0,0
    local bear=form=="Bear Form" or form=="Dire Bear Form"
    local cat=form=="Cat Form"
    if class=="HUNTER" then
        s.agi=s.agi*(1+.03*rank("Lightning Reflexes"))
        hpPct=1+.02*rank("Survivalist")
        apFromInt=.2*rank("Careful Aim")
    elseif class=="WARLOCK" then
        s.sta=s.sta*(1+.03*rank("Demonic Embrace"))
        manaPct=1+.05*rank("Fel Vitality")
    elseif class=="MAGE" then
        s.int=s.int*(1+.02*rank("Arcane Mind"))
    elseif class=="PRIEST" then
        s.int=s.int*(1+.02*rank("Mental Strength"))
    elseif class=="PALADIN" then
        s.str=s.str*(1+.02*rank("Divine Strength"))
        s.int=s.int*(1+.02*rank("Divine Intellect"))
        spellFromInt=.12*rank("Champion of the Light")
        armorPct=1+.02*rank("Toughness")
    elseif class=="SHAMAN" then
        s.int=s.int*(1+.02*rank("Ancestral Knowledge"))
        s.sta=s.sta*(1+.02*rank("Toughness"))
        hpPct=1+.02*rank("Improved Reincarnation")
        apFromInt=({0,.33,.66,1})[rank("Mental Dexterity")+1]
        spellFromInt=.15*rank("Mental Quickness")
        healFromInt=spellFromInt
    elseif class=="DRUID" then
        local heart=rank("Heart of the Wild")
        s.int=s.int*(1+.02*heart)
        s.spi=s.spi*(1+.05*rank("Living Spirit"))
        healFromInt=({0,.12,.25})[rank("Natural Instinct")+1]
        if cat then
            s.str=s.str*(1+.02*heart)
            formAP=2*level
        elseif bear then
            s.sta=s.sta*(1+.04*heart)
            formAP=3*level
            formHP=level>=40 and 600+32*(level-40) or 20+18*(level-10)
        end
        if bear or cat then formAP=formAP+.5*level*rank("Predatory Strikes")+(gear.feralAP or 0) end
        if form=="Bear Form" then armorPct=2.8
        elseif form=="Dire Bear Form" or form=="Moonkin Form" then armorPct=4.6 end
    elseif class=="WARRIOR" then
        armorPct=1+.02*rank("Toughness")
    end
    if ctx.race==1 then s.spi=s.spi*1.1
    elseif ctx.race==32 then hpPct=hpPct*1.05
    elseif ctx.race==64 then manaPct=manaPct*1.05 end
    for _,key in ipairs(primary) do s[key]=whole(s[key]) end
    s.hp=whole((base[6]+resourceBonus(s.sta,B.statRules.healthPerStamina)+(gear.hp or 0)+formHP)*hpPct)
    if base[7]>0 then
        s.mana=whole((base[7]+resourceBonus(s.int,B.statRules.manaPerIntellect)+(gear.mana or 0))*manaPct)
    elseif class=="ROGUE" then
        s.energy=whole((100+5*rank("Vigor"))*(ctx.race==64 and 1.05 or 1))
    elseif class=="WARRIOR" then
        s.rage=ctx.race==64 and 105 or 100
    end
    local perLevel=apPerLevel[class] or 0
    local offset=(perLevel>0 or class=="DRUID") and -20 or -10
    local genericAP=(gear.ap or 0)+whole(apFromInt*s.int)
    s.meleeAP=whole(math.max(0,level*perLevel+offset+rules.strengthAP*s.str+
        (cat and 1 or rules.agilityAP)*s.agi+genericAP+(gear.meleeAP or 0)+formAP))
    if rules.agilityRAP>0 then
        s.rangedAP=whole(math.max(0,(class=="HUNTER" and 2 or 1)*level-10+
            rules.agilityRAP*s.agi+genericAP+(gear.rangedAP or 0)))
    end
    local itemArmor=gear.itemArmor or 0
    if class=="DRUID" and form~="Caster Form" then
        local hide=rank("Thick Hide")
        local defensePct=({0,.67,1.33,2})[math.min(hide,3)+1]
        itemArmor=itemArmor+level*hide+(gear.defense or 0)*defensePct
    end
    s.armor=whole(itemArmor*armorPct+(gear.armor or 0)-(gear.itemArmor or 0)+B.statRules.armorPerAgility*s.agi+
        (class=="MAGE" and .25*rank("Arcane Resilience")*s.int or 0))
    s.spell=whole((gear.spell or 0)+(gear.power or 0)+spellFromInt*s.int)
    s.heal=whole((gear.heal or 0)+(gear.power or 0)+healFromInt*s.int)
    if class=="PRIEST" then
        local guidance=rank("Spiritual Guidance")
        s.spell=s.spell+whole(s.spi*({0,.01,.03,.05,.06,.08})[guidance+1])
        s.heal=s.heal+whole(s.spi*.05*guidance)
    end
    s.mp5=gear.mp5 or 0
    return s
end

function B.projectedStats(info,formOverride)
    local gear=gearBonuses(info)
    local form=druidForm(info)
    if info.ctx.class=="DRUID" then
        if formOverride=="Caster Form" then form=formOverride
        elseif formOverride=="Bear Form" and info.ctx.level>=10 then form=formOverride end
    end
    return characterStats(info,gear,form),characterStats(info,{},form),form,gear
end

local function statText(value)
    if value==math.floor(value) then return tostring(value) end
    return ("%.1f"):format(value)
end

function B.createStatOverview(parent,label,button,surface)
    local f=CreateFrame("Frame",nil,parent,"BackdropTemplate")
    f:SetPoint("TOPLEFT",parent,"TOPLEFT",12,-96)
    f:SetSize(786,474)
    f:SetFrameLevel(parent:GetFrameLevel()+10)
    f:EnableMouse(true)
    surface(f,"panel")
    f:Hide()
    f.title=label(f,"GameFontNormalLarge",18,14,744)
    f.context=label(f,"GameFontHighlight",18,45,748)
    local muted=B.SuiteUI.colors.muted
    local left={{"hp","Max health"},{"mana","Max mana"},{"str","Strength"},{"agi","Agility"},
        {"sta","Stamina"},{"int","Intellect"},{"spi","Spirit"}}
    local right={{"armor","Armor"},{"meleeAP","Melee attack power"},{"rangedAP","Ranged attack power"},
        {"spell","Spell damage"},{"heal","Bonus healing"},{"mp5","Mana per 5 sec from gear"}}
    f.rows={}
    for column,entries in ipairs({left,right}) do
        local x=18+(column-1)*380
        label(f,"GameFontNormal",x,86,172):SetText(column==1 and "Character" or "Combat")
        label(f,"GameFontNormalSmall",x+176,88,80):SetText("Planned")
        label(f,"GameFontNormalSmall",x+263,88,94):SetText("From set")
        for i,entry in ipairs(entries) do
            local y=119+(i-1)*30
            local row={key=entry[1],name=entry[2],label=label(f,"GameFontHighlight",x,y,173),
                value=label(f,"GameFontHighlight",x+176,y,80),delta=label(f,"GameFontHighlight",x+263,y,95,muted)}
            f.rows[#f.rows+1]=row
        end
    end
    f.school=label(f,"GameFontHighlightSmall",18,338,750)
    f.school:SetHeight(32)
    f.survival=label(f,"GameFontHighlightSmall",18,369,750)
    f.note=label(f,"GameFontHighlightSmall",18,396,735,muted)
    f.note:SetHeight(34)
    f.note:SetText("Estimates: base stats and Classic armour formula vs. your level. EHP excludes healing, avoidance, cooldowns and buffs; armour does not reduce magic or bleeds.")
    f.form=button(f,"Compare caster form",18,436,200,"talents",function()
        f.formOverride=f.currentForm=="Caster Form" and "Bear Form" or "Caster Form"
        f.render()
    end)
    f.back=button(f,"Back to gear",626,436,142,"gear",function() f:Hide() end)
    function f.render()
        local info=parent.planInfo
        if not info then return end
        local ctx=info.ctx
        local formKey=ctx.class.."/"..ctx.level.."/"..info.profile[1]
        if f.formKey~=formKey then f.formOverride=nil; f.formKey=formKey end
        local stats,base,form,gear=B.projectedStats(info,f.formOverride)
        f.currentForm=form
        f.form:SetShown(ctx.class=="DRUID" and ctx.level>=10 and ctx.level<40)
        f.form:SetText(form=="Caster Form" and "Compare Bear Form" or "Compare caster form")
        local survival=B.survivalEstimate(info,f.formOverride)
        local mixed=B.survivalEstimate(info,f.formOverride,.5)
        f.survival:SetText(("Armour reduction ~%.1f%% • Physical EHP ~%.0f • 50/50 physical/magic EHP ~%.0f"):format(
            survival.reduction*100,survival.effectiveHealth,mixed.effectiveHealth))
        local race=B.raceStats[ctx.race]
        local saved=B.stockSet(info)
        local name=saved and saved.name or info.state.stockOrigin
        f.title:SetText(name and "Set stats • "..name or "Set stats")
        local allocation=info.recommendation
        local trees=allocation and table.concat(allocation.totals,"/") or "0/0/0"
        f.context:SetText(("Level %d • %s • %s • %s • %d points (%s)%s"):format(ctx.level,
            race and race[1].." "..B.TalentData.classes[ctx.class].name or B.TalentData.classes[ctx.class].name.." (race unspecified)",
            info.profile[1],info.mode,allocation and allocation.points or 0,trees,form and " • "..form or ""))
        for _,row in ipairs(f.rows) do
            local key,name=row.key,row.name
            if key=="mana" and stats.energy then key,name="energy","Max energy"
            elseif key=="mana" and stats.rage then key,name="rage","Max rage" end
            local value=stats[key]
            row.label:SetText(name)
            row.value:SetText(value and statText(value) or "—")
            local delta=value and value-base[key]
            row.delta:SetText(delta and (delta>0 and "+" or "")..statText(delta) or "—")
        end
        local specific={}
        for _,school in ipairs(schools) do
            if gear[school] then specific[#specific+1]=school:gsub("^%l",string.upper).." "..statText(stats.spell+gear[school]) end
        end
        f.school:SetText(#specific>0 and "Spell damage by school  •  "..table.concat(specific,"   •   ") or "")
    end
    f:SetScript("OnShow",f.render)
    return f
end
