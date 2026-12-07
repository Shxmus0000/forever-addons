local _, B = ...

B.stockItems={}
for _,items in pairs(B.consumables) do
    for _,item in ipairs(items) do B.stockItems[item.id]=item end
end

local function validQuantity(n)
    return type(n)=="number" and n>=0 and n<=999999 and n==math.floor(n)
end

function B.copyStock(targets)
    local stock={}
    if type(targets)=="table" then
        for id,n in pairs(targets) do
            if B.stockItems[id] and validQuantity(n) and n>0 then stock[id]=n end
        end
    end
    return stock
end

function B.hasStockPurchases(targets)
    for id in pairs(B.copyStock(targets)) do
        if not B.stockItems[id].quest then return true end
    end
    return false
end

local sections={
    {"Health","Health potions",134829}, {"Mana","Mana potions",134850},
    {"Combat","Combat potions",134838}, {"Elixirs","Elixirs",134836}, {"Flasks","Flasks",134821},
    {"Food","Well Fed food",134021}, {"Scrolls","Scrolls",134938},
    {"Weapon","Weapon buffs",135251}, {"Other","Other buffs",134812}, {"Stock","Selected supplies",133633},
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

function B.createConsumables(parent,label,button,surface,read,openSave)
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
    f.save=button(f,"Save to set",18,333,151,"saved",function()
        local plan=read()
        if not plan then return end
        local set=B.stockSet(plan)
        if set then
            B.saveStock(plan)
            f.note:SetText("Saved quantities to "..set.name..".")
        else openSave() end
    end)
    for i=1,count do
        local row=CreateFrame("Button",nil,f,"BackdropTemplate")
        row:SetPoint("TOPLEFT",f,"TOPLEFT",181,-(5+(i-1)*42))
        row:SetSize(585,40)
        surface(row,"row")
        row.icon=B.SuiteUI.icon(row,nil,30,6,-5)
        row.name=label(row,"GameFontHighlight",45,4,318)
        row.name:SetWordWrap(false)
        row.detail=label(row,"GameFontHighlightSmall",45,22,381,B.SuiteUI.colors.muted)
        row.level=label(row,"GameFontNormalSmall",365,6,52)
        row.level:SetJustifyH("RIGHT")
        row.qty=CreateFrame("EditBox",nil,row,"InputBoxTemplate")
        row.qty:SetPoint("LEFT",row,"LEFT",435,0)
        row.qty:SetSize(55,24)
        row.qty:SetAutoFocus(false)
        local function apply()
            local plan=read()
            if not plan or not row.item or row.state~=plan.state then return end
            local text=row.qty:GetText()
            local n=text:match("^%d+$") and tonumber(text)
            if not validQuantity(n) then
                f.note:SetText("Enter a whole number from 0 to 999999. Zero removes the item.")
                return
            end
            plan.state.stock=plan.state.stock or {}
            plan.state.stock[row.item.id]=n>0 and n or nil
            row.qty:ClearFocus()
            f.render()
        end
        row.apply=button(row,"Set",506,8,70,"apply",apply)
        row.qty:SetScript("OnEnterPressed",apply)
        row.qty:SetScript("OnEscapePressed",function()
            row.qty:ClearFocus()
            f.render()
        end)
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
        local options
        if category=="Stock" then
            options={}
            for id in pairs(B.copyStock(plan.state.stock)) do options[#options+1]={item=B.stockItems[id]} end
            table.sort(options,function(a,b) return a.item.name<b.item.name end)
        else options=B.consumableOptions(category,plan) end
        local owner=B.stockSet(plan)
        f.save:SetText(owner and "Save to set" or "Save set…")
        local pages=math.max(1,math.ceil(#options/count))
        page=math.max(1,math.min(pages,page))
        f.page:SetText(("Page %d of %d"):format(page,pages))
        f.previous:SetEnabled(page>1)
        f.next:SetEnabled(page<pages)
        f.note:SetText(category=="Stock" and (owner and "Editing supplies for "..owner.name or "Save these quantities with the current set.")
            or (notes[category] or "Ordered by stat benefit while active."))
        f.empty:SetText("No eligible "..(category=="Weapon" and "weapon buff for the planned weapons." or "items for this build at this level."))
        if category=="Stock" then f.empty:SetText("Choose an item and set a stock quantity to add it here.") end
        f.empty:SetShown(#options==0)
        for i,row in ipairs(f.rows) do
            local option=options[(page-1)*count+i]
            local item=option and option.item
            if row.item~=item then B.SuiteUI.hideTooltip(row) end
            local rebound=row.item~=item or row.state~=plan.state
            if rebound then row.qty:ClearFocus() end
            row.item,row.state=item,plan.state
            row:SetShown(item~=nil)
            if item then
                if rebound or not row.qty:HasFocus() then row.qty:SetText(tostring((plan.state.stock or {})[item.id] or 0)) end
                row.icon:SetTexture(B.itemIcon(item.id,item.icon))
                row.name:SetText(item.name)
                row.detail:SetText(item.detail)
                row.level:SetText("Level "..item.level)
            end
        end
    end
    return f
end
