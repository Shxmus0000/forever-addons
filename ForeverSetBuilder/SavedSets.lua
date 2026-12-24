local _, B = ...

local enchantsBySpell={}
for _,enchant in ipairs(B.enchants) do enchantsBySpell[enchant.spell]=enchant end

local function savedSets()
    ForeverSetBuilderDB=ForeverSetBuilderDB or {}
    ForeverSetBuilderDB.savedSets=ForeverSetBuilderDB.savedSets or {}
    return ForeverSetBuilderDB.savedSets
end

-- The account file makes snapshots available after their owner logs out.
-- Character-owned plans and shopping lists remain in the per-character file.
local function ownerKey()
    local name,realm
    if UnitFullName then name,realm=UnitFullName("player") end
    name=name or (UnitName and UnitName("player"))
    realm=realm or (GetRealmName and GetRealmName())
    if not name then return end
    local label=realm and realm~="" and name.."-"..realm or name
    return (UnitGUID and UnitGUID("player")) or label,label
end

local function copyTree(value)
    if type(value)~="table" then return value end
    local result={}
    for k,v in pairs(value) do result[k]=copyTree(v) end
    return result
end

-- Store only settings that can change a recommendation. Per-character loot and
-- shopping state belongs to its owner even while another character is browsing.
local function plannerGroups(groups)
    local result={}
    for group,pref in pairs(groups or {}) do
        result[group]={mode=pref.mode,target=pref.target,override=pref.override,legacy=pref.legacy,guide19=pref.guide19,
            custom=pref.custom,professionIndex=pref.professionIndex,filters=copyTree(pref.filters),sets=copyTree(pref.sets or {})}
        for key,state in pairs(pref.plans or {}) do
            if state.custom or state.ammoID or (type(state.stock)=="table" and next(state.stock)) then
                result[group].plans=result[group].plans or {}
                result[group].plans[key]={ammoID=state.ammoID,stock=B.copyStock(state.stock),custom=state.custom,
                    enchants=state.custom and copyTree(state.enchants) or nil}
            end
        end
    end
    return result
end

function B.recordedCharacters(class)
    local records={}
    for _,record in pairs(ForeverSetBuilderAccountDB or {}) do
        if record.class==class and record.character then records[#records+1]=record end
    end
    table.sort(records,function(a,b)
        if a.updated~=b.updated then return a.updated>b.updated end
        return a.label<b.label
    end)
    return records
end

function B.characterPreview(record)
    if record then
        return {label=record.label,character=record.character,group=record.group,groups=plannerGroups(record.groups),
            groupCount=record.groupCount}
    end
end

local function snapshotCharacter(ctx)
    local skills={}
    for _,entry in ipairs(B.professions) do
        if entry[1]>0 then skills[entry[1]]=B.skillRank(ctx,entry[1]) end
    end
    skills[356]=B.skillRank(ctx,356)
    return {race=ctx.race,faction=ctx.faction,level=ctx.level,dual=ctx.dual,profession=ctx.plannedProfession,
        skills=skills,legacy=ctx.legacy or B.characterTalentedRank()}
end

function B.shareSavedSets()
    local key,label=ownerKey()
    if not key then return end
    local sets=savedSets()
    local character=B.character()
    if not character then return end
    for _,set in ipairs(sets) do
        set.class=set.class or character.class
        if set.class==character.class and not set.character then
            set.character=snapshotCharacter(character)
            for _,piece in ipairs(set.pieces) do
                local base=piece.slot.."/"..piece.id
                for key,done in pairs(set.done or {}) do
                    if done and (key==base or (key:sub(1,#base+1)==base.." " and not key:find("/",#base+1,true))) then
                        piece.acquired=true
                    end
                end
            end
        end
    end
    ForeverSetBuilderAccountDB=ForeverSetBuilderAccountDB or {}
    local facts=snapshotCharacter(character)
    facts.completedQuests,facts.ownedRewards,facts.abilities={},{},{}
    local checked={}
    for _,item in ipairs(B.items) do
        if item.skill and facts.skills[item.skill]==nil then facts.skills[item.skill]=B.skillRank(character,item.skill) end
        if item.ability and C_SpellBook and C_SpellBook.IsSpellKnown then
            facts.abilities[item.ability]=C_SpellBook.IsSpellKnown(item.ability) or nil
        end
        for _,source in ipairs(item.sources) do
            local quest=B.sources[source].quest
            if quest then
                if not checked[quest] then
                    checked[quest]=true
                    facts.completedQuests[quest]=C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and
                        C_QuestLog.IsQuestFlaggedCompleted(quest) or nil
                end
                if facts.completedQuests[quest] and C_Item and C_Item.GetItemCount and (C_Item.GetItemCount(item.id,true) or 0)>0 then
                    facts.ownedRewards[item.id]=true
                end
            end
        end
    end
    for _,quest in ipairs(B.ammoQuests) do
        facts.completedQuests[quest]=C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(quest) or nil
    end
    local db=ForeverSetBuilderDB
    ForeverSetBuilderAccountDB[key]={label=label,class=character.class,sets=sets,character=facts,
        updated=time and time() or 0,groups=plannerGroups(db.groups),group=db.lootGroup or B.activeGroup(),groupCount=B.groupCount()}
end

local function visibleSets(class)
    local entries={}
    local function append(sets,owner,defaultClass)
        for i,set in ipairs(sets) do
            if (set.class or defaultClass)==class then
                entries[#entries+1]={set=set,owner=owner,localIndex=not owner and i or nil}
            end
        end
    end
    append(savedSets(),nil,B.TalentClass())
    local ownKey=ownerKey()
    local accounts=ForeverSetBuilderAccountDB or {}
    local keys={}
    for key in pairs(accounts) do if key~=ownKey then keys[#keys+1]=key end end
    table.sort(keys)
    for _,key in ipairs(keys) do
        local owner=accounts[key]
        append(owner.sets,owner.label,owner.class)
    end
    return entries
end

local function tradable(id)
    local binding=B.binding[id]
    return binding==0 or binding==2 or binding==3
end

function B.snapshotSet(info,name)
    local snap={name=name,owner=info.ctx.owner,class=info.ctx.class,character=snapshotCharacter(info.ctx),level=info.ctx.level,role=info.profile[1],mode=info.mode,pieces={},purchases={}}
    snap.profileID,snap.group,snap.professionIndex,snap.legacy=info.profileID,info.group,info.professionIndex,info.legacy
    snap.guide19=info.guide19
    snap.custom=info.state.custom
    snap.filter,snap.buyFinished,snap.useOwned=info.ctx.filter,info.state.buyFinished,info.state.useOwned
    snap.ammoID=info.state.ammoID
    snap.stock,snap.stockForeign,snap.stockReserved=B.copyStock(info.state.stock),info.ctx.foreign,{}
    snap.enchants,snap.done={},{}
    for key,done in pairs(info.state.done or {}) do if done then snap.done[key]=true end end
    local plan=B.runPlan(info.set,info.ctx,info.profile,info.mode,info.state)
    for _,r in ipairs(plan.shopping) do
        if r.kind=="vendor" or r.kind=="purchase" or r.kind=="material" then
            local need=r.need-(r.stockNeed or 0)
            if B.stockItems[r.id] and r.owned>(r.stockOwned or 0) then
                snap.stockReserved[r.id]=r.owned-(r.stockOwned or 0)
            end
            if need>0 then
                snap.purchases[r.key]={id=r.id,title=r.title,icon=r.icon,variant=r.variant,bonusID=r.bonusID,detail=r.detail,quantity=r.buyQuantity or need,
                    vendor=r.kind=="vendor"}
            end
        end
    end
    -- A bind-on-equip dungeon or quest piece can also be bought from another player.
    -- The run budget keeps its chosen farming route; the saved shopping list offers the trade route.
    local extraCounts,acquired={},{}
    for _,entry in ipairs(plan.enchants) do
        local row=info.set[entry.slot]
        local suffix=row.roll and row.roll.name and " "..row.roll.name or ""
        local id=row.item.id
        if info.state.done[entry.gearKey] then acquired[id]=(acquired[id] or 0)+1 end
        if entry.enchant then snap.enchants[entry.gearKey]=entry.enchant.spell
        elseif snap.custom or info.state.enchants[entry.gearKey]==0 then snap.enchants[entry.gearKey]=0 end
        snap.pieces[#snap.pieces+1]={slot=entry.slot,id=id,title=entry.title,icon=row.item.icon,
            itemName=B.gearItemName(row),bonusID=row.roll and row.roll.bonusID,acquired=info.state.done[entry.gearKey],
            detail=(entry.enchant and entry.enchant.name.." • " or "")..row.source.label}
        local route=row.source.label:match("^(%w+):")
        local vendor=route=="PvP"
        local traded=tradable(id) and (route=="Drop" or route=="Quest")
        if not info.state.done[entry.gearKey] and (vendor or traded) then
            local key=B.priceKey(id)..suffix
            local detail=row.source.label
            if vendor then
                local cost=B.honorCosts[id]
                if cost then
                    detail=detail.." • "..cost[1].." Honor"
                    if cost[2] and cost[2]>0 then
                        detail=detail.." + "..cost[3].." × "..(B.materialNames[cost[2]] or ("Item "..cost[2]))
                    end
                else detail=detail.." • confirm currencies at the vendor" end
            else detail="Auction House or player trade • "..detail end
            local r=snap.purchases[key] or {id=id,title=row.item.name..suffix,icon=row.item.icon,quantity=0,
                variant=suffix~="" and suffix or nil,bonusID=row.roll and row.roll.bonusID,vendor=vendor,detail=detail}
            snap.purchases[key]=r
            r.quantity=r.quantity+1
            extraCounts[key]=(extraCounts[key] or 0)+1
        end
    end
    if info.state.useOwned and not info.ctx.foreign and C_Item and C_Item.GetItemCount then
        for key,count in pairs(extraCounts) do
            local r=snap.purchases[key]
            if not r.variant then
                local spare=math.max(0,(C_Item.GetItemCount(r.id,true) or 0)-(acquired[r.id] or 0))
                r.quantity=r.quantity-math.min(count,spare)
                if r.quantity==0 then snap.purchases[key]=nil end
            end
        end
    end
    return snap
end

function B.stockSetID(set)
    if not set.stockID then
        local db=ForeverSetBuilderDB
        local last=db.nextStockID or 0
        for _,s in ipairs(savedSets()) do last=math.max(last,s.stockID or 0) end
        db.nextStockID=last+1
        set.stockID=db.nextStockID
    end
    return set.stockID
end

function B.stockSet(info)
    local id=info.state.stockSet
    if id then
        for _,set in ipairs(savedSets()) do if set.stockID==id then return set end end
    end
end

-- Loading or naming a set already establishes a per-character ID for supplies.
-- Reuse that binding, never the name or the currently browsed book entry.
function B.activeGearSet(info)
    local s=info and B.stockSet(info)
    if s and s.class==info.ctx.class and s.level==info.ctx.level and s.group==info.group
        and s.mode==info.mode and s.profileID==info.profileID and s.guide19==info.guide19
        and (not s.custom)==(not info.state.custom) and (s.filter or "All")==info.ctx.filter
        and (s.professionIndex or 1)==info.professionIndex then return s end
end

-- Draft orders survive re-opening a class preview. A named set owns its order after saving.
local function draftKey(info)
    local key=table.concat({info.ctx.class,info.group,info.profile[1],info.mode,
        info.ctx.planning and info.ctx.level or "current",info.ctx.owner or "",info.state.stockOrigin or ""},"/")
    return info.state.custom and key.."/custom" or key
end

local function draftOrders()
    local db=ForeverSetBuilderDB
    db.stockDrafts=db.stockDrafts or {}
    return db.stockDrafts
end

function B.stockOrder(info)
    return B.stockSet(info) or draftOrders()[draftKey(info)]
end

local function combined(selected,otherOwner)
    local byKey,rows={},{}
    local inventoryCredit,reserved={},{}
    local function include(key,purchase,owner,restock)
        local r=byKey[key]
        if not r then
            r={key=key,id=purchase.id,title=purchase.title,icon=purchase.icon,detail=purchase.detail,
                variant=purchase.variant,bonusID=purchase.bonusID,vendor=purchase.vendor,quantity=0,remaining=0,sets={}}
            byKey[key]=r
            rows[#rows+1]=r
        end
        local need=purchase.bought and 0 or purchase.quantity
        if restock then
            -- A direct restock targets one stack, including any already on listed sets.
            r.quantity=math.max(r.quantity,purchase.quantity)
            r.remaining=math.max(r.remaining,need)
        else
            r.quantity=r.quantity+purchase.quantity
            r.remaining=r.remaining+need
        end
        if r.sets[#r.sets]~=owner then r.sets[#r.sets+1]=owner end
    end
    local function includeStock(order,owner)
        for id,target in pairs(B.copyStock(order.stock)) do
            local item=B.stockItems[id]
            if not item.quest then
                local key=B.priceKey(id)
                local bought=order.stockBought and order.stockBought[id]
                include(key,{id=id,title=item.name,icon=item.icon,detail=item.detail,quantity=target,bought=bought},owner)
                byKey[key].stock=true
                if not otherOwner and not order.stockForeign then
                    if bought then reserved[id]=(reserved[id] or 0)+target
                    else inventoryCredit[id]=(inventoryCredit[id] or 0)+target end
                end
            end
        end
    end
    for _,set in ipairs(selected and {selected} or savedSets()) do
        if selected or set.listed then
            for key,purchase in pairs(set.purchases) do include(key,purchase,set.name) end
            for id,count in pairs(set.stockReserved or {}) do reserved[id]=(reserved[id] or 0)+count end
        end
        if selected or set.listed or set.stockListed then includeStock(set,set.name) end
    end
    if not selected then
        for _,order in pairs(ForeverSetBuilderDB.stockDrafts or {}) do includeStock(order,order.name) end
        for key,purchase in pairs(ForeverSetBuilderDB.ammoShopping or {}) do
            include(key,purchase,"Ammunition",true)
        end
    end
    -- Allocate stock in bags and bank once across all locally queued sets. Gear
    -- materials already credited by the saved budget have first claim on it.
    for id,n in pairs(inventoryCredit) do
        local owned=C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id,true) or 0
        local credit=math.min(n,math.max(0,owned-(reserved[id] or 0)))
        local row=byKey[B.priceKey(id)]
        row.remaining=row.remaining-credit
        row.covered=credit==row.quantity
    end
    for i=#rows,1,-1 do if rows[i].covered then table.remove(rows,i) end end
    table.sort(rows,function(a,b)
        if (a.remaining>0)~=(b.remaining>0) then return a.remaining>0 end
        if a.title~=b.title then return a.title<b.title end
        return a.key<b.key
    end)
    return rows
end

local function changed(added)
    if B.savedWindow and B.savedWindow:IsVisible() then B.savedWindow.render() end
    if ForeverProfitSetShopping then ForeverProfitSetShopping.Refresh(added==true) end
end

-- Only explicit gear edits reach this path. Redraws, inventory events and
-- browsing another entry in Saved sets must never rewrite an outfit.
function B.saveGearEdit(info)
    local s=B.activeGearSet(info)
    if not s then return end
    local update=B.snapshotSet(info,s.name)
    local added=false
    for key,purchase in pairs(update.purchases) do
        local old=s.purchases[key]
        if old and old.bonusID==purchase.bonusID and old.quantity>=purchase.quantity then
            purchase.bought=old.bought
        else added=true end
    end
    -- Preserve the set identity, list membership and independently edited supplies.
    s.pieces,s.enchants,s.done=update.pieces,update.enchants,update.done
    s.purchases,s.stockReserved=update.purchases,update.stockReserved
    s.ammoID,s.buyFinished,s.useOwned=update.ammoID,update.buyFinished,update.useOwned
    if s.listed or s.stockListed then changed(s.listed and added) end
    return s
end

local function stockAdded(order,targets)
    local listed=order.listed or order.stockListed
    for id,count in pairs(targets) do
        local previous=listed and order.stock and order.stock[id] or 0
        if not B.stockItems[id].quest and (count>previous or
            (count~=previous and order.stockBought and order.stockBought[id])) then return true end
    end
end

function B.saveStock(info,queue)
    local order=B.stockSet(info)
    if not order then
        if not queue then return end
        local key=draftKey(info)
        order=draftOrders()[key] or {name=("Level %d %s %s supplies"):format(info.ctx.level,info.profile[1],info.mode)}
        draftOrders()[key]=order
    end
    local targets=B.copyStock(info.state.stock)
    local added=(queue or order.listed or order.stockListed) and stockAdded(order,targets)
    order.stockBought=order.stockBought or {}
    for id in pairs(order.stockBought) do
        if targets[id]~=(order.stock or {})[id] then order.stockBought[id]=nil end
    end
    order.stock,order.stockForeign=targets,info.ctx.foreign
    if queue and not order.listed then order.stockListed=true end
    changed(added)
end

function B.removeStockOrder(info)
    local set=B.stockSet(info)
    if set then set.stockListed,set.stockBought=nil,nil else draftOrders()[draftKey(info)]=nil end
    changed()
end

function B.toggleAmmoPurchase(purchase)
    local orders=ForeverSetBuilderDB.ammoShopping or {}
    ForeverSetBuilderDB.ammoShopping=orders
    local key=purchase.key
    if orders[key] and not orders[key].bought then
        orders[key]=nil
    elseif purchase.need>0 then
        orders[key]={id=purchase.id,title=purchase.title,icon=purchase.icon,detail=purchase.detail,
            quantity=purchase.buyQuantity or purchase.need,vendor=purchase.kind=="vendor"}
    end
    changed(orders[key]~=nil and not orders[key].bought)
end

local function mark(key,bought,selected)
    for _,set in ipairs(savedSets()) do
        if ((selected and set==selected) or (not selected and set.listed)) and set.purchases[key] then
            set.purchases[key].bought=bought
        end
    end
    local id=tonumber(key:match("^item:(%d+)$"))
    if id and B.stockItems[id] then
        local function markStock(order)
            if order.stock and order.stock[id] then
                order.stockBought=order.stockBought or {}
                order.stockBought[id]=bought or nil
            end
        end
        if selected then markStock(selected)
        else
            for _,s in ipairs(savedSets()) do if s.listed or s.stockListed then markStock(s) end end
            for _,draft in pairs(ForeverSetBuilderDB.stockDrafts or {}) do markStock(draft) end
        end
    end
    local direct=not selected and ForeverSetBuilderDB.ammoShopping and ForeverSetBuilderDB.ammoShopping[key]
    if direct then direct.bought=bought end
    changed(not bought and (not selected or selected.listed or selected.stockListed))
end

ForeverSetBuilderShopping={Rows=function() return combined() end,Mark=mark}

function B.createSavedSets(parent,label,button,surface,restore)
    local f=CreateFrame("Frame",nil,parent,"BackdropTemplate")
    B.savedWindow=f
    f:SetSize(786,474); f:SetPoint("TOPLEFT",parent,"TOPLEFT",12,-96)
    f:SetFrameLevel(parent:GetFrameLevel()+18); f:EnableMouse(true); surface(f,"panel"); f:Hide()
    local page,index,shopping,confirmDelete=1,1,false,false
    local entries={}
    local function selected()
        local record=entries[index]
        return record and record.set
    end
    label(f,"GameFontNormal",12,14,85):SetText("Set name")
    f.name=CreateFrame("EditBox",nil,f,"InputBoxTemplate")
    f.name:SetPoint("TOPLEFT",92,-9); f.name:SetSize(235,24); f.name:SetMaxLetters(48); f.name:SetAutoFocus(false)
    f.message=label(f,"GameFontHighlightSmall",12,444,758,B.SuiteUI.colors.muted)
    function f.checkName(value,level,role,mode)
        local name=value:match("^%s*(.-)%s*$")
        if name=="" then name=("Level %d %s %s"):format(level,role,mode) end
        for _,set in ipairs(savedSets()) do
            if set.name==name then return nil,"Name already in use. Choose another name." end
        end
        return name
    end
    function f.saveNew(name)
        local info=parent.runWindow.info
        if not info or (not next(info.set) and not next(B.copyStock(info.state.stock))) then
            f.message:SetText("Choose gear or supplies before saving a set."); return
        end
        local sets=savedSets()
        local message
        name,message=f.checkName(name,info.ctx.level,info.profile[1],info.mode)
        if not name then f.message:SetText(message); return end
        local snapshot=B.snapshotSet(info,name)
        local added
        if not B.stockSet(info) then
            local drafts,key=draftOrders(),draftKey(info)
            local draft=drafts[key]
            if draft then
                added=draft.stockListed and stockAdded(draft,snapshot.stock)
                snapshot.stockListed,snapshot.stockBought=draft.stockListed,{}
                for id,bought in pairs(draft.stockBought or {}) do
                    if draft.stock[id]==snapshot.stock[id] then snapshot.stockBought[id]=bought end
                end
                drafts[key]=nil
            end
        end
        info.state.stockSet=B.stockSetID(snapshot)
        info.state.stockOrigin=nil
        sets[#sets+1]=snapshot
        entries=visibleSets(info.ctx.class)
        for i,record in ipairs(entries) do if record.set==sets[#sets] then index=i; break end end
        page,shopping,confirmDelete=1,false,false
        f.name:ClearFocus(); f.name:SetText(""); changed(added)
        parent.refreshGear()
        f.message:SetText("Saved "..name..(snapshot.stockListed and " with its queued supplies." or ". Choose Add to shopping list to queue its purchases."))
    end
    local function save() f.saveNew(f.name:GetText()) end
    f.save=button(f,"Save current set",338,8,148,"saved",save)
    f.name:SetScript("OnEnterPressed",save)
    f.name:SetScript("OnEscapePressed",function(self) self:ClearFocus() end)
    f.profit=button(f,"Open Profit list",495,8,142,"profit",function()
        if ForeverProfitSetShopping and ForeverProfitSetShopping.Open() then parent:Hide() end
    end)
    f.close=button(f,"Back to gear",643,8,131,"gear",function() f:Hide(); parent.runWindow:Hide() end)
    local function choose(delta)
        index=index+delta; page,confirmDelete=1,false; f.message:SetText(""); f.render()
    end
    f.prevSet=button(f,"< Set",12,50,62,"previous",function() choose(-1) end)
    f.nextSet=button(f,"Set >",79,50,62,"next",function() choose(1) end)
    f.title=label(f,"GameFontNormal",151,55,402)
    f.title:SetWordWrap(false)
    f.list=button(f,"Add to shopping list",560,50,214,"shopping",function()
        local s=selected()
        if s and entries[index].localIndex then
            s.listed=not s.listed
            s.stockListed=nil
            shopping,page=true,1
            changed(s.listed)
        end
    end)
    f.gear=button(f,"Saved gear",12,85,125,"gear",function() shopping,page=false,1; f.render() end)
    f.shop=button(f,"Purchases",143,85,125,"shopping",function() shopping,page=true,1; f.render() end)
    f.all=button(f,"Shopping list",274,85,135,"shopping",function() shopping,page="all",1; f.render() end)
    f.subtitle=label(f,"GameFontHighlightSmall",415,92,345)
    local function loadSelected(slot)
        local s=selected()
        if s then f:Hide(); parent.runWindow:Hide(); restore(s,entries[index].owner,slot) end
    end
    f.rows={}
    for i=1,6 do
        local r=CreateFrame("Button",nil,f,"BackdropTemplate")
        r:SetSize(762,44); r:SetPoint("TOPLEFT",12,-(119+(i-1)*46)); surface(r,"row")
        r.icon=B.SuiteUI.icon(r,nil,32,5,-5)
        r.title=label(r,"GameFontHighlight",46,5,575)
        r.detail=label(r,"GameFontHighlightSmall",46,24,588,B.SuiteUI.colors.muted)
        r.title:SetWordWrap(false); r.detail:SetWordWrap(false)
        r:SetScript("OnClick",function()
            local e=r.entry
            if e and e.id then
                local name=e.itemName or (e.slot and e.title:match(" • (.+)")) or e.title
                if not B.modifiedItemClick(B.itemString(e.id,e.bonusID),name) and e.slot then loadSelected(e.slot) end
            end
        end)
        r.edit=button(r,"Edit slot",643,9,110,"gear",function() if r.entry then loadSelected(r.entry.slot) end end)
        r.mark=button(r,"Bought",643,3,110,"apply",function()
            local entry=r.entry
            if not entry then return end
            if shopping=="all" then mark(entry.key,entry.remaining>0)
            elseif entries[index] and entries[index].localIndex then mark(entry.key,entry.remaining>0,selected()) end
        end)
        f.rows[i]=r
    end
    f.prev=button(f,"Previous",12,405,96,"previous",function() page=page-1; f.render() end)
    f.next=button(f,"Next",114,405,80,"next",function() page=page+1; f.render() end)
    f.page=label(f,"GameFontHighlightSmall",209,411,120)
    f.load=button(f,"Load saved gear",450,405,157,"saved",function() loadSelected() end)
    f.delete=button(f,"Delete set",615,405,159,"remove",function()
        if not entries[index] or not entries[index].localIndex then return end
        if not confirmDelete then confirmDelete=true; f.render(); return end
        table.remove(savedSets(),entries[index].localIndex)
        index=math.max(1,math.min(index,#savedSets())); page,confirmDelete=1,false
        f.message:SetText(""); changed(); parent.refreshGear()
    end)
    function f.render()
        local info=parent.runWindow.info
        if not info then return end
        entries=visibleSets(info.ctx.class)
        index=math.max(1,math.min(index,#entries))
        local s=selected()
        local record=entries[index]
        local own=record and record.localIndex~=nil
        local active=B.activeGearSet(info)
        f.save:SetText((active or info.state.stockOrigin) and "Save a copy" or "Save current set")
        f.title:SetText(s and (s.name..(record.owner and " • "..record.owner or "")) or "No saved sets for this class")
        f.subtitle:SetText(s and ("%sLevel %d • %s • %s"):format(s.custom and "Custom • " or "",s.level,s.role,s.mode) or "Save the currently planned gear and enchants above.")
        f.prevSet:SetEnabled(index>1); f.nextSet:SetEnabled(index<#entries)
        f.list:SetEnabled(own and (s.listed or next(s.purchases) or B.hasStockPurchases(s.stock)) and true or false)
        f.list:SetText(s and s.listed and "Remove from shopping list" or "Add to shopping list")
        f.list.menuIcon:SetTexture(s and s.listed and B.menuIcons.remove or B.menuIcons.shopping)
        f.profit:SetShown(ForeverProfitSetShopping~=nil)
        f.load:SetEnabled(s~=nil)
        f.delete:SetEnabled(own or false); f.delete:SetText(confirmDelete and "Confirm delete" or "Delete set")
        B.SuiteUI.selectButton(f.gear,not shopping); B.SuiteUI.selectButton(f.shop,shopping==true)
        B.SuiteUI.selectButton(f.all,shopping=="all")
        local rows=shopping=="all" and combined() or (s and (shopping and combined(s,record.owner~=nil) or s.pieces) or {})
        if shopping=="all" then
            f.title:SetText("Shopping list")
            f.subtitle:SetText(#rows>0 and "Queued purchases for this character" or "No queued purchases")
        end
        local enchants={}
        if s and not shopping then
            -- Saved snapshots include the spell ID even when the detail stores only its name.
            for key,spell in pairs(s.enchants or {}) do
                local slot=tonumber(key:match("^(%d+)/"))
                if slot then enchants[slot]=enchantsBySpell[spell] end
            end
        end
        local pages=math.max(1,math.ceil(#rows/6))
        page=math.max(1,math.min(page,pages)); f.page:SetText(page.." / "..pages)
        f.prev:SetEnabled(page>1); f.next:SetEnabled(page<pages)
        if shopping==true and s and #rows==0 then f.subtitle:SetText("This set has no outstanding purchasable items.") end
        for i,r in ipairs(f.rows) do
            local e=rows[(page-1)*6+i]
            r.entry=e; r:SetShown(e~=nil)
            if e then
                r.icon:SetTexture(B.itemIcon(e.id,e.icon))
                r.title:SetText((e.acquired and "|TInterface\\RaidFrame\\ReadyCheck-Ready:14|t " or "")..(shopping and e.quantity.." × " or "")..e.title)
                local enchant=enchants[e.slot]
                local detail=e.detail
                if enchant and detail:sub(1,#enchant.name)==enchant.name then
                    detail=B.enchantLabel(enchant)..detail:sub(#enchant.name+1)
                end
                if e.stock then detail=("%d to buy • %s"):format(e.remaining,detail) end
                r.detail:SetText(detail)
                r.edit:SetShown(not shopping and e.slot~=nil)
                r.edit:SetText(own and "Edit slot" or "View slot")
                r.mark:SetShown(shopping=="all" or (shopping and own)); r.mark:SetText(e.remaining==0 and "Undo bought" or "Bought")
                r.mark.menuIcon:SetTexture(e.remaining==0 and B.menuIcons.reset or B.menuIcons.apply)
            end
        end
    end
    f:SetScript("OnShow",function()
        index,page,shopping,confirmDelete=1,1,false,false
        local info=parent.runWindow.info
        local active=B.activeGearSet(info)
        if active then
            for i,record in ipairs(visibleSets(info.ctx.class)) do
                if record.set==active then index=i; break end
            end
        end
        f.message:SetText(active and ("Gear edits save to "..active.name..". Enter a new name to make a copy.") or "")
        f.render()
    end)
    return f
end
