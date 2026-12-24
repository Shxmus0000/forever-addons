local saved = {}
for _,name in ipairs({'C_Container','ItemLocation','C_SpellBook','C_CVar','C_TooltipInfo','ITEM_DISENCHANT_NOT_DISENCHANTABLE',
    'InCombatLockdown','IsPlayerSpell','IsSpellKnown','UnitCastingInfo','UnitChannelInfo','SpellIsTargeting',
    'SpellCanTargetItem','SpellCanTargetItemID','CastSpellByID','CastSpellByName','RegisterStateDriver','GetCVarBool',
    'SecureButton_GetModifiedAttribute','SecureButton_GetModifiedUnit','SecureButton_GetAttribute',
    'UseAction','GetActionInfo'}) do saved[name]={value=_G[name]} end
local oldGUID,oldLink,oldLevel,oldCooldown,oldCurrent=C_Item.GetItemGUID,C_Item.GetItemLink,C_Item.GetDetailedItemLevelInfo,
    C_Spell.GetSpellCooldown,C_Spell.IsCurrentSpell

function DisenchantQueueFixture()
    InCombatLockdown=function() return false end
    if FP.disenchantQueueFrame then FP.disenchantQueueFrame:Hide() end
    resetMarket();NewAH();FP.disenchantQueue=nil
    C_TooltipInfo,ITEM_DISENCHANT_NOT_DISENCHANTABLE=nil,nil;FP.ClearDisenchantEligibility()
    local s={bags={[0]={}},casts=0,targets=0,reads=0,known=true,auto=false}
    for _,id in ipairs({90001,90002}) do FACTS[id]={name=id==90001 and 'Leather tunic' or 'Linen boots',quality=2,class=4,level=20,equip='INVTYPE_CHEST',sell=90} end
    FACTS[11288]={name='Greater Magic Wand',quality=2,class=2,level=23,equip='INVTYPE_RANGEDRIGHT'}
    FACTS[90003]={name='Common sword',quality=1,class=2,level=10,equip='INVTYPE_WEAPON'}
    function s.item(slot,id,guid,count,bag)
        bag=bag or 0;s.bags[bag]=s.bags[bag] or {}
        local item={itemID=id,guid=guid,stackCount=count or 1,hyperlink='item:'..id,isLocked=false}
        s.bags[bag][slot]=item;return item
    end
    s.item(1,90001,'tunic');s.item(2,90002,'boots')
    local function at(bag,slot) return s.bags[bag] and s.bags[bag][slot] end
    ItemLocation={CreateFromBagAndSlot=function(_,bag,slot) return {bag=bag,slot=slot} end}
    C_Item.GetItemGUID=function(loc) local item=at(loc.bag,loc.slot);return item and item.guid end
    C_Item.GetItemLink=function(loc) local item=at(loc.bag,loc.slot);return item and item.hyperlink end
    C_Item.GetDetailedItemLevelInfo=nil
    C_Container={GetContainerNumSlots=function(bag) return s.bags[bag] and 10 or 0 end,
        GetContainerItemInfo=function(bag,slot) s.reads=s.reads+1;return at(bag,slot) end}
    InCombatLockdown=function() return s.combat==true end
    IsPlayerSpell=function(id) return id==13262 and s.known end;IsSpellKnown=IsPlayerSpell
    C_SpellBook={ContainsAnyDisenchantSpell=function() return s.known end}
    UnitCastingInfo=function() return s.casting and 'Disenchant' end
    UnitChannelInfo=function() return s.channel and 'Channel' end
    C_Spell.GetSpellCooldown=function() return s.cooldown end
    C_Spell.IsCurrentSpell=function(id) return s.disenchantCursor==true and id==13262 end
    SpellIsTargeting=function() return s.cursor==true end
    SpellCanTargetItem=SpellIsTargeting;SpellCanTargetItemID=function() return false end
    C_CVar={GetCVarBool=function(name) return name=='autoLootDefault' and s.auto end,
        SetCVar=function(name,value) assert(name=='autoLootDefault');s.auto=value=='1';s.cvarChanges=(s.cvarChanges or 0)+1 end}
    GetCVarBool=function() return false end
    RegisterStateDriver=function(button,kind,condition) button.stateDriver={kind,condition} end
    SecureButton_GetModifiedAttribute=function(button,name) return button:GetAttribute(name) end
    SecureButton_GetAttribute=SecureButton_GetModifiedAttribute
    SecureButton_GetModifiedUnit=function() return nil end
    CastSpellByID=function(id)
        assert(s.hardware,'Casting outside a player click');near(id,13262)
        s.casts=s.casts+1;s.cursor=true
    end
    C_Container.UseContainerItem=function(bag,slot)
        assert(s.hardware and s.cursor,'Targeting outside the secure player click')
        s.targets=s.targets+1;s.used=at(bag,slot).guid;s.cursor=false;s.casting=true
        s.castID='cast-'..s.casts
        FP.DisenchantQueueEvent('UNIT_SPELLCAST_START','player',s.castID,13262)
    end
    function s.tick(seconds) CLOCK=CLOCK+(seconds or .1);FP.DisenchantQueueTick() end
    function s.event(...) FP.DisenchantQueueEvent(...);s.tick() end
    function s.select(guid)
        for _,row in ipairs(FP.disenchantQueue.rows) do if row.guid==guid then FP.SelectDisenchantItem(row);return end end
        error('Item not selectable: '..guid)
    end
    function s.click()
        local b=FP.disenchantQueueFrame.cast
        s.hardware=true
        b:GetScript('PreClick')(b,'LeftButton')
        b:GetScript('OnClick')(b,'LeftButton',false)
        b:GetScript('PostClick')(b,'LeftButton')
        s.hardware=false
    end
    function s.finish()
        local p=FP.disenchantQueue.pending;assert(p)
        s.casting=false;s.event('UNIT_SPELLCAST_SUCCEEDED','player',s.castID,13262)
        s.event('LOOT_READY');s.event('LOOT_OPENED')
        local item=at(p.target.bag,p.target.slot)
        item.stackCount=item.stackCount-1;if item.stackCount==0 then s.bags[p.target.bag][p.target.slot]=nil end
        s.event('BAG_UPDATE_DELAYED');s.event('LOOT_CLOSED')
    end
    FP.ShowDisenchantQueue();return s,FP.disenchantQueue,FP.disenchantQueueFrame
end

test('manual disenchant queue uses the native secure template and requires selecting bag items',function()
    local s,job,f=DisenchantQueueFixture()
    near(#job.rows,2);near(job.remaining,0);assert(not f.cast.enabled)
    assert(f.cast:GetScript('OnClick')==SecureActionButton_OnClick)
    assert(f.cast.stateDriver[2]=='[combat] hide; show')
    for _=1,20 do s.tick() end;near(s.casts,0);near(s.targets,0);assert(not s.auto)
    s.select('tunic');assert(f.cast.enabled);s.click();near(s.casts,1);near(s.targets,1);assert(s.used=='tunic')
    assert(f.cast:GetAttribute('type')==nil and f.cast:GetAttribute('target-slot')==nil)
end)

test('each disenchant requires a player click after the previous cast and loot complete',function()
    local s,job,f=DisenchantQueueFixture();s.select('tunic');s.select('boots');s.click()
    for _=1,10 do s.tick() end;near(s.casts,1);assert(not f.cast.enabled)
    s.finish();near(job.done,1);near(job.remaining,1);assert(job.nextItem.guid=='boots');assert(f.cast.enabled)
    for _=1,10 do s.tick() end;near(s.casts,1)
    s.click();s.finish();near(job.done,2);near(job.remaining,0);near(s.targets,2);assert(not f.cast.enabled)
end)

test('disenchant queue waits for both loot closure and the exact bag decrease',function()
    local s,job,f=DisenchantQueueFixture();s.select('tunic');s.click();s.casting=false
    s.event('UNIT_SPELLCAST_SUCCEEDED','player',s.castID,13262);s.event('LOOT_READY');s.event('LOOT_CLOSED')
    near(job.done,0);assert(job.pending and not f.cast.enabled)
    s.bags[0][1]=nil;s.event('BAG_UPDATE_DELAYED');near(job.done,1);assert(not job.pending)
end)

test('one disenchant of a selected stack does not consume the remaining stack selection twice',function()
    local s,job=DisenchantQueueFixture();s.item(1,90001,'tunic',3);s.event('BAG_UPDATE_DELAYED');s.select('tunic')
    s.click();s.finish();near(job.remaining,2);near(job.done,1)
    s.click();s.finish();near(job.remaining,1);s.click();s.finish();near(job.done,3);near(job.remaining,0)
end)

test('a bag slot replacement between rendering and clicking never casts or targets',function()
    local s,job=DisenchantQueueFixture();s.select('tunic');s.item(1,90001,'replacement');s.click()
    near(s.casts,0);near(s.targets,0);assert(not job.selected.replacement);near(job.remaining,0)
end)

test('selected GUIDs follow bag moves and new copies are never automatically selected',function()
    local s,job=DisenchantQueueFixture();s.select('tunic')
    s.bags[0][5]=s.bags[0][1];s.bags[0][1]=nil;s.item(1,90001,'new-copy');s.event('BAG_UPDATE_DELAYED')
    near(job.nextItem.slot,5);near(job.remaining,1);s.click();assert(s.used=='tunic');s.finish()
    near(job.remaining,0);assert(not job.selected['new-copy']);near(job.done,1)
end)

test('disenchant queue excludes wands white items and all equipment outside bags',function()
    local s,job=DisenchantQueueFixture()
    s.item(3,11288,'wand');s.item(4,90003,'white');s.item(1,90001,'bank',1,7);s.event('BAG_UPDATE_DELAYED')
    near(#job.rows,2);for _,row in ipairs(job.rows) do assert(row.guid~='wand' and row.guid~='white' and row.guid~='bank') end
end)

test('changed eligibility and locked targets block a disenchant at the click boundary',function()
    for _,reason in ipairs({'locked','link','count','ineligible','GUID','emptyGUID'}) do
        local s=DisenchantQueueFixture();s.select('tunic')
        if reason=='locked' then s.bags[0][1].isLocked=true
        elseif reason=='link' then s.bags[0][1].hyperlink='item:90002'
        elseif reason=='count' then s.bags[0][1].stackCount=2
        elseif reason=='ineligible' then FACTS[90001].quality=1
        elseif reason=='emptyGUID' then s.bags[0][1].guid=''
        else s.bags[0][1].guid=nil end
        s.click();near(s.casts,0);near(s.targets,0)
    end
end)

test('combat unknown spell active casts cooldowns and other targeting cursors cannot destroy an item',function()
    for _,reason in ipairs({'combat','known','casting','channel','cursor','cooldown','loot'}) do
        local s,job=DisenchantQueueFixture();s.select('tunic')
        if reason=='known' then s.known=false elseif reason=='cooldown' then s.cooldown={startTime=CLOCK,duration=5}
        elseif reason=='loot' then job.lootOpen=true else s[reason]=true end
        s.click();near(s.casts,0);near(s.targets,0)
        s.combat=false
    end
end)

test('interruptions failed casts and unknown outcomes never advance or retry a disenchant automatically',function()
    for _,reason in ipairs({'UNIT_SPELLCAST_INTERRUPTED','UNIT_SPELLCAST_FAILED','timeout','blocked'}) do
        local s,job=DisenchantQueueFixture();s.select('tunic');s.click();s.casting=false
        if reason=='timeout' then s.tick(21)
        elseif reason=='blocked' then s.event('ADDON_ACTION_BLOCKED','ForeverProfit','CastSpellByID()')
        else s.event(reason,'player',s.castID,13262) end
        assert(not job.pending);near(job.done,0);near(job.remaining,1)
        for _=1,3 do s.tick() end;near(s.casts,1);s.click();near(s.casts,2)
    end
end)

test('unrelated spell completions and bag updates cannot acknowledge a disenchant',function()
    local s,job=DisenchantQueueFixture();s.select('tunic');s.click()
    s.event('UNIT_SPELLCAST_SUCCEEDED','party1',s.castID,13262)
    s.event('UNIT_SPELLCAST_SUCCEEDED','player','different-cast',13262)
    s.event('UNIT_SPELLCAST_SUCCEEDED','player',s.castID,12345)
    s.event('BAG_UPDATE_DELAYED');near(job.done,0);assert(job.pending and not job.pending.success)
end)

test('closing or clearing discards selections and cannot start another disenchant',function()
    local s,job=DisenchantQueueFixture();s.select('tunic');FP.ClearDisenchantQueue();near(job.remaining,0)
    s.select('tunic');s.click();FP.CloseDisenchantQueue();assert(not FP.disenchantQueue)
    for _=1,20 do s.tick() end;near(s.casts,1)
    FP.ShowDisenchantQueue();near(FP.disenchantQueue.remaining,0)
end)

test('queue window closing in combat is deferred and layout leaves protected frames alone',function()
    local s,job,f=DisenchantQueueFixture();s.select('tunic');s.combat=true
    FP.CloseDisenchantQueue();assert(f:IsShown() and f.closeAfterCombat)
    local other=FP.Dialog('Another window',300,200);assert(f:IsShown());other:Hide()
    s.combat=false;s.event('PLAYER_REGEN_ENABLED');assert(not f:IsShown() and not FP.disenchantQueue)
end)

test('idle disenchant UI does not repeatedly enumerate bags or change Auto Loot',function()
    local s,job,f=DisenchantQueueFixture();s.select('tunic');local reads=s.reads
    for _=1,100 do s.tick() end;near(s.reads,reads);assert(not s.cvarChanges)
    f.autoLoot:SetChecked(true);Click(f.autoLoot);assert(s.auto);near(s.cvarChanges,1)
    f.autoLoot:SetChecked(false);Click(f.autoLoot);assert(not s.auto);near(s.cvarChanges,2)
    FP.CloseDisenchantQueue();s.event('BAG_UPDATE_DELAYED');near(s.reads,reads)
end)

test('queued stack quotas do not grow when extra items arrive in the same stack',function()
    local s,job=DisenchantQueueFixture();s.select('tunic');s.bags[0][1].stackCount=4;s.event('BAG_UPDATE_DELAYED')
    near(job.remaining,1);s.click();s.finish();near(job.done,1);near(job.remaining,0)
end)

test('disenchant window paginates item rows without overlapping controls',function()
    local s,job,f=DisenchantQueueFixture()
    for i=3,10 do s.item(i,90001,'copy-'..i) end;s.event('BAG_UPDATE_DELAYED')
    near(#job.rows,10);assert(f.nextPage.enabled);Click(f.nextPage);near(f.page,2);assert(f.previous.enabled)
    near(#f.rows,6);assert(not f.rows[5]:IsShown())
    local last,previous,cast,auto,window=FP.FrameBounds(f.rows[6]),FP.FrameBounds(f.previous),FP.FrameBounds(f.cast),FP.FrameBounds(f.autoLoot),FP.FrameBounds(f)
    assert(last.y+last.h<previous.y);assert(cast.y+cast.h<auto.y);assert(auto.y+auto.h<window.y+window.h)
end)

test('unrelated AH item loads do not repeatedly rescan disenchant bags',function()
    local s,job=DisenchantQueueFixture();s.select('tunic');local reads=s.reads
    for i=1,100 do s.event('GET_ITEM_INFO_RECEIVED',10000+i,true) end
    near(s.reads,reads);near(s.casts,0)
end)

test('select page chooses only the reviewed visible GUIDs once and never starts casting',function()
    local s,job,f=DisenchantQueueFixture()
    for i=3,10 do s.item(i,90001,'copy-'..i) end;s.event('BAG_UPDATE_DELAYED')
    Click(f.selectPage);near(job.remaining,6);near(s.casts,0)
    Click(f.selectPage);near(job.remaining,6)
    for _,button in ipairs(f.rows) do assert(job.selected[button.data.guid]) end
    assert(not job.selected.boots)
    Click(f.nextPage);Click(f.selectPage);near(job.remaining,10);near(s.casts,0)
    s.click();assert(not f.selectPage.enabled);near(s.casts,1)
end)

test('select page rejects replaced slots and reads bags once for the whole selection',function()
    local s,job,f=DisenchantQueueFixture();s.item(1,90001,'replacement')
    local reads=s.reads;Click(f.selectPage)
    near(job.remaining,1);assert(not job.selected.replacement and job.selected.boots)
    assert(s.reads-reads<=12);near(s.casts,0)
    FP.ClearDisenchantQueue();s.bags[0][2].stackCount=5;Click(f.selectPage)
    near(job.selected.boots.remaining,1)
end)

test('select all queues eligible reviewed items across pages without casting',function()
    local s,job,f=DisenchantQueueFixture()
    for i=3,9 do s.item(i,90001,'copy-'..i) end
    s.item(10,90003,'ineligible');s.event('BAG_UPDATE_DELAYED')
    Click(f.nextPage);near(f.page,2);near(#job.rows,9)
    local all,page=FP.FrameBounds(f.selectAll),FP.FrameBounds(f.selectPage)
    assert(all.y+all.h<page.y)
    s.item(3,90001,'replacement')
    Click(f.selectAll)
    near(job.remaining,8);near(s.casts,0)
    assert(job.selected.tunic and job.selected.boots and not job.selected.replacement and not job.selected.ineligible)
    s.click();assert(not f.selectAll.enabled and not f.selectPage.enabled)
end)

test('Hearthstone and unrelated actions stay native and never open the Disenchant queue',function()
    local s,_,f=DisenchantQueueFixture()
    FP.CloseDisenchantQueue()
    local used = 0
    local function hearthstone()
        used=used+1
        events.dispatch(nil,'CURRENT_SPELL_CAST_CHANGED')
    end
    UseAction, C_Container.UseContainerItem = hearthstone, hearthstone
    GetActionInfo=function() error('should not inspect action buttons') end
    events.dispatch(nil,'PLAYER_LOGIN')
    assert(UseAction==hearthstone and C_Container.UseContainerItem==hearthstone)
    local reads=s.reads
    UseAction(4);s.tick()
    C_Container.UseContainerItem(0,3);s.tick()
    assert(not f:IsShown());near(used,2);near(s.reads,reads)
    s.cursor=true
    events.dispatch(nil,'CURRENT_SPELL_CAST_CHANGED');s.tick()
    assert(not f:IsShown())
    s.combat,s.disenchantCursor=true,true
    events.dispatch(nil,'CURRENT_SPELL_CAST_CHANGED');s.combat=false;s.tick()
    assert(not f:IsShown())
end)

test('only a live Disenchant cursor opens the queue once and its secure click uses that cursor',function()
    local s,_,f=DisenchantQueueFixture()
    FP.CloseDisenchantQueue()
    local oldTarget, target=C_Spell.GetTargetSpellID,8690
    C_Spell.GetTargetSpellID=function() return target end
    s.cursor,s.disenchantCursor=true,true
    events.dispatch(nil,'CURRENT_SPELL_CAST_CHANGED');s.tick();assert(not f:IsShown())
    target=13262
    events.dispatch(nil,'CURRENT_SPELL_CAST_CHANGED')
    s.cursor=false;s.tick();assert(not f:IsShown())
    s.cursor=true
    events.dispatch(nil,'CURRENT_SPELL_CAST_CHANGED');assert(not f:IsShown())
    s.tick();assert(f:IsShown())
    FP.CloseDisenchantQueue()
    events.dispatch(nil,'CURRENT_SPELL_CAST_CHANGED');s.tick();assert(not f:IsShown())
    s.cursor=false;events.dispatch(nil,'CURRENT_SPELL_CAST_CHANGED');s.tick()
    C_Spell.GetTargetSpellID=oldTarget
    s.cursor=true;events.dispatch(nil,'CURRENT_SPELL_CAST_CHANGED');s.tick();assert(f:IsShown())
    near(s.casts,0);near(s.targets,0)
    s.select('tunic');assert(f.cast.enabled)
    s.disenchantCursor=false;s.tick();assert(not f.cast.enabled)
    s.disenchantCursor=true;s.tick();assert(f.cast.enabled)
    s.click();near(s.casts,0);near(s.targets,1);assert(s.used=='tunic')
end)

test('status remembers only the latest readable protected action reported against Forever Profit',function()
    local s=DisenchantQueueFixture()
    FP.CloseDisenchantQueue()
    local old, say, access=FP.db.lastBlockedAction,FP.Say,canaccessallvalues
    events.dispatch(nil,'ADDON_ACTION_BLOCKED','ForeverProfit','C_Container.UseContainerItem()')
    local diagnostic=FP.db.lastBlockedAction
    assert(diagnostic:find('C_Container.UseContainerItem()',1,true) and diagnostic:find(FP.version,1,true))
    events.dispatch(nil,'ADDON_ACTION_FORBIDDEN','OtherAddon','OtherAction()')
    canaccessallvalues=function() return false end
    events.dispatch(nil,'ADDON_ACTION_BLOCKED','ForeverProfit','unreadable')
    canaccessallvalues=access
    assert(FP.db.lastBlockedAction==diagnostic)
    local lines={}
    FP.Say=function(line) lines[#lines+1]=line end
    SlashCmdList.FOREVERPROFIT('status')
    FP.Say=say
    assert(table.concat(lines,' '):find(diagnostic,1,true))
    s.combat=true
    events.dispatch(nil,'ADDON_ACTION_FORBIDDEN','ForeverProfit','UseAction()')
    assert(FP.db.lastBlockedAction:find('ADDON_ACTION_FORBIDDEN / UseAction() / in combat',1,true))
    FP.db.lastBlockedAction=old;s.combat=false
end)

FP.CloseDisenchantQueue()
for name,entry in pairs(saved) do _G[name]=entry.value end
C_Item.GetItemGUID,C_Item.GetItemLink,C_Item.GetDetailedItemLevelInfo,C_Spell.GetSpellCooldown,C_Spell.IsCurrentSpell=
    oldGUID,oldLink,oldLevel,oldCooldown,oldCurrent
