local _, B = ...

local sections={
    {"Health","Health potions",134829}, {"Mana","Mana potions",134850},
    {"Combat","Combat potions",134838}, {"Elixirs","Elixirs",134836}, {"Flasks","Flasks",134821},
    {"Food","Well Fed food",134021}, {"Scrolls","Scrolls",134938},
    {"Weapon","Weapon buffs",135251}, {"Other","Other buffs",134812},
}

-- SpellEquippedItems restrictions for temporary imbues in the Forever client.
local weaponMasks={sharp={sub=33219},blunt={sub=9264},stone={sub=42483},oil={inv=6430720}}
local function weaponScore(item,plan)
    local mask=weaponMasks[item.weapon]
    local best=0
    for slot=16,17 do
        local row=plan.set[slot]
        local weapon=row and row.item
        if weapon and weapon.cls==2 and B.maskAllows(mask.sub,2^(weapon.sub or 0)) and B.maskAllows(mask.inv,2^weapon.slot) then
            local weights=B.equipmentWeights(weapon,slot,plan.profile,plan.weights,plan.ctx.level,plan.ctx.class)
            if item.weapon~="stone" or weights.dps>0 then
                best=math.max(best,B.scoreStats(item.stats,weights))
            end
        end
    end
    return best
end

local function usesMana(ctx)
    return ctx.class~="WARRIOR" and ctx.class~="ROGUE"
end

function B.consumableOptions(section,plan)
    local ctx=plan.ctx
    local options={}
    if section=="Mana" and not usesMana(ctx) then return options end
    local function add(items)
        for _,item in ipairs(items) do
            if item.level<=ctx.level and B.maskAllows(item.classes,ctx.bit) then
                local score
                if item.weapon then score=weaponScore(item,plan)
                elseif section=="Health" then score=item.restore or item.health
                elseif section=="Mana" then score=item.restore or item.mana
                else score=B.scoreStats(item.stats,plan.weights) end
                if score>0 then options[#options+1]={item=item,score=score} end
            end
        end
    end
    add(B.consumables[section])
    if section=="Health" or section=="Mana" then add(B.consumables.Recovery) end
    table.sort(options,function(a,b)
        if a.score~=b.score then return a.score>b.score end
        if a.item.level~=b.item.level then return a.item.level<b.item.level end
        if a.item.name~=b.item.name then return a.item.name<b.item.name end
        return a.item.id<b.item.id
    end)
    return options
end

local notes={
    Health="Ordered by health restored per potion.",
    Mana="Ordered by mana restored per potion.",
    Food="Eat for the time shown in the item tooltip to gain Well Fed.",
    Weapon="Fits a weapon in the planned set. Compare one temporary effect per weapon.",
    Flasks="Choose one flask. Its effect lasts through death.",
}
local function hover(row)
    local item=row.item
    if not item then return end
    local tip=B.SuiteUI.beginTooltip(row)
    if not tip then return end
    tip:SetHyperlink(B.itemString(item.id))
    tip:Show()
end

function B.createConsumables(parent,label,button,surface,read)
    local f=CreateFrame("Frame",nil,parent)
    f:SetPoint("TOPLEFT",parent,"TOPLEFT",0,-112)
    f:SetSize(786,366)
    local category,page="Health",1
    local previousPlan
    local count=7
    f.categories={}
    f.rows={}
    for i,section in ipairs(sections) do
        local key=section[1]
        local b=button(f,section[2],18,5+(i-1)*31,151,"consumables",function()
            category,page=key,1
            f.render()
        end)
        b.menuIcon:SetTexture(section[3])
        f.categories[key]=b
    end
    for i=1,count do
        local row=CreateFrame("Button",nil,f,"BackdropTemplate")
        row:SetPoint("TOPLEFT",f,"TOPLEFT",181,-(5+(i-1)*42))
        row:SetSize(585,40)
        surface(row,"row")
        row.icon=B.SuiteUI.icon(row,nil,30,6,-5)
        row.name=label(row,"GameFontHighlight",45,4,449)
        row.detail=label(row,"GameFontHighlightSmall",45,22,520,B.SuiteUI.colors.muted)
        row.level=label(row,"GameFontNormalSmall",500,6,76)
        row.level:SetJustifyH("RIGHT")
        row:SetScript("OnEnter",hover)
        row:SetScript("OnLeave",B.SuiteUI.hideTooltip)
        row:SetScript("OnClick",function()
            local item=row.item
            if item then B.modifiedItemClick(B.itemString(item.id),item.name) end
        end)
        f.rows[i]=row
    end
    f.empty=label(f,"GameFontHighlight",196,35,548,B.SuiteUI.colors.muted)
    f.note=label(f,"GameFontHighlightSmall",182,307,584,B.SuiteUI.colors.muted)
    f.previous=button(f,"Previous",182,333,112,"previous",function() page=page-1; f.render() end)
    f.page=label(f,"GameFontHighlightSmall",328,339,245)
    f.page:SetJustifyH("CENTER")
    f.next=button(f,"Next",654,333,112,"next",function() page=page+1; f.render() end)
    f.render=function()
        local plan=read()
        if not plan then return end
        local key=table.concat({plan.ctx.class,plan.ctx.level,plan.profile[1],plan.pref.mode,plan.group},"/")
        if previousPlan~=key then page=1; previousPlan=key end
        local mana=usesMana(plan.ctx)
        f.categories.Mana:SetEnabled(mana)
        if category=="Mana" and not mana then category="Health" end
        for key,b in pairs(f.categories) do B.SuiteUI.selectButton(b,key==category) end
        local options=B.consumableOptions(category,plan)
        local pages=math.max(1,math.ceil(#options/count))
        page=math.max(1,math.min(pages,page))
        f.page:SetText(("Page %d of %d"):format(page,pages))
        f.previous:SetEnabled(page>1)
        f.next:SetEnabled(page<pages)
        f.note:SetText(notes[category] or "Ordered by stat benefit for this build while the effect is active.")
        f.empty:SetText("No eligible "..(category=="Weapon" and "weapon buff for the planned weapons." or "items for this build at this level."))
        f.empty:SetShown(#options==0)
        for i,row in ipairs(f.rows) do
            local option=options[(page-1)*count+i]
            local item=option and option.item
            if row.item~=item then B.SuiteUI.hideTooltip(row) end
            row.item=item
            row:SetShown(item~=nil)
            if item then
                row.icon:SetTexture(B.itemIcon(item.id,item.icon))
                row.name:SetText(item.name)
                row.detail:SetText(item.detail)
                row.level:SetText("Level "..item.level)
            end
        end
    end
    return f
end
