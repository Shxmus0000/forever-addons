local oldItem,oldTrade,oldProfessions=FP.Copy(C_Item),C_TradeSkillUI,FP.Copy(Professions or {})
local saved={}
for _,name in ipairs({'Item','ItemLocation','C_Container','InCombatLockdown','UnitCastingInfo','UnitChannelInfo','SpellIsTargeting',
    'StaticPopup_FindVisible','ContainsIf','UnitGUID','ROSTER','PROFESSION_ROWS'}) do saved[name]={value=_G[name]} end

function EnchantQueueFixture()
    if FP.enchantQueueFrame then FP.enchantQueueFrame:Hide() end
    InCombatLockdown=function() return false end
    resetMarket();FP.queueCraftRun=nil;FP.enchantQueue=nil;FP.AccountMarket().inventory=nil
    FP.db.settings.oneClickEnchants=false -- Existing manual-confirmation mode.
    local s={materials=30,calls={},bags={[0]={}},equipped={},reads=0,serial=0,clicks=0}
    UnitGUID=function() return 'EnchantTester' end
    Enum.TradeskillRecipeType={Enchant=2,Item=1};Enum.CraftingReagentType.Modifying=1
    ROSTER={1};PROFESSION_ROWS={[1]={id=333,name='Enchanting',rank=150,max=225}}
    local function location(bag,slot,equip)
        return {bag=bag,slot=slot,equip=equip,IsEquipmentSlot=function(self) return self.equip~=nil end,
            IsBagAndSlot=function(self) return self.bag~=nil end,GetEquipmentSlot=function(self) return self.equip end,
            GetBagAndSlot=function(self) return self.bag,self.slot end}
    end
    ItemLocation={CreateFromBagAndSlot=function(_,bag,slot) return location(bag,slot) end,
        CreateFromEquipmentSlot=function(_,slot) return location(nil,nil,slot) end}
    local function at(loc) return loc and (loc.equip and s.equipped[loc.equip] or s.bags[loc.bag] and s.bags[loc.bag][loc.slot]) end
    function s.item(guid,id,bag,slot,equip,valid,vellum)
        local item={guid=guid,itemID=id,stackCount=1,hyperlink='item:'..id,valid=valid~=false,vellum=vellum==true}
        if equip then s.equipped[equip]=item else s.bags[bag]=s.bags[bag] or {};s.bags[bag][slot]=item end
        FACTS[id]={name=id==90001 and 'Leather Bracers' or id==90002 and 'Linen Bracers' or 'Other item',class=4,quality=2,sell=30}
        return item
    end
    s.item('bag-bracers',90001,0,1);s.item('equipped-bracers',90002,nil,nil,9)
    C_Item.GetItemLocation=function(guid)
        for slot,item in pairs(s.equipped) do if item.guid==guid then return location(nil,nil,slot) end end
        for bag,items in pairs(s.bags) do for slot,item in pairs(items) do if item.guid==guid then return location(bag,slot) end end end
    end
    C_Item.GetItemGUID=function(loc) local item=at(loc);return item and item.guid end
    C_Item.GetItemID=function(loc) local item=at(loc);return item and item.itemID end
    C_Item.GetItemLink=function(loc) local item=at(loc);return item and not item.loading and item.hyperlink end
    C_Item.IsLocked=function(loc) local item=at(loc);return item and item.locked==true end
    C_Item.GetItemCount=function(id) return id==10940 and s.materials or 0 end
    C_Container={GetContainerNumSlots=function(bag) return s.bags[bag] and 10 or 0 end,
        GetContainerItemInfo=function(bag,slot) s.reads=s.reads+1;return s.bags[bag] and s.bags[bag][slot] end}
    Item={CreateFromItemGUID=function(_,guid) return {GetItemGUID=function() return guid end,GetItemLocation=function() return C_Item.GetItemLocation(guid) end} end}
    s.info={recipeID=10001,name='Enchant Bracer - Minor Health',learned=true,craftable=true,isEnchantingRecipe=true}
    C_TradeSkillUI={IsTradeSkillLinked=function() return s.foreign==true end,IsDataSourceChanging=function() return s.loading==true end,
        GetBaseProfessionInfo=function() return {professionID=333} end,GetRecipeInfo=function() return s.info end,
        IsRuneforging=function() return s.runeforging==true end,GetRecipeRequirements=function() return {{met=not s.requirement}} end,
        IsEnchantTargetValid=function(_,guid) local item=at(C_Item.GetItemLocation(guid));return item and item.valid end,
        CanStoreEnchantInItem=function(guid) local item=at(C_Item.GetItemLocation(guid));return item and item.vellum end}
    Professions=Professions or {};Professions.GetProfessionInfo=function() return {professionID=333,sourceCounter=1} end
    Professions.IsRecipeOnCooldown=function() return s.cooldown==true end
    ContainsIf=function(rows,fn) for _,row in ipairs(rows) do if fn(row) then return true end end return false end
    InCombatLockdown=function() return s.combat==true end
    UnitCastingInfo=function() return s.casting and 'Enchant' end;UnitChannelInfo=function() return s.channel end
    SpellIsTargeting=function() return s.targeting==true end
    TestRecipes({[10001]={id=10001,name=s.info.name,professionID=333,professionName='Enchanting',outputCount=1,
        unsupported='Enchant service: no AH item output',reagents={{itemID=10940,quantity=3}}}})
    FACTS[10940]={name='Strange Dust'};save(10940,50)
    local frame=NewProfessionUI({s.info});frame:SetPoint('TOPLEFT',UIParent,'TOPLEFT',60,-90)
    local page=frame.CraftingPage;s.page=page
    page.CreateButton=FP.Button(page,'Enchant',560,-510,150,function() end)
    page.fpProfessionSource='333:1:false:';FP.nativeProfessionPage=page;FP.professionOpen=true
    s.reagents={{dataSlotIndex=1,quantity=3,reagent={itemID=10940}}}
    local transaction={IsRecipeType=function(_,kind) return not s.otherType and kind==2 end,
        GetCraftingReagentInfos=function() return s.reagents end,GetEnchantAllocation=function() return s.allocation end,
        SetEnchantAllocation=function(_,item) s.allocation=item;if s.onAllocate then s.onAllocate() end end,
        IsApplyingConcentration=function() return s.concentration==true end,
        HasMissingDependentReagents=function() return s.dependent==true end,
        HasMetAllRequirements=function() return s.materials>=3 and not s.unallocated end,
        HasRecraftAllocation=function() return false end,CraftEnchant=REAL_CRAFT_ENCHANT}
    s.transaction=transaction
    page.SchematicForm.GetTransaction=function() return s.transaction end
    page.SchematicForm.GetSlotsByReagentType=function() return {} end
    page.GetCraftableCount=function() return math.min(1,math.floor(s.materials/3)) end
    page.ValidateCraftRequirements=REAL_ENCHANT_REQUIREMENTS
    StaticPopup_FindVisible=function(which) return s.popup and s.popup.which==which and s.popup:IsShown() and s.popup or nil end
    function s.tick(seconds) CLOCK=CLOCK+(seconds or .21);FP.EnchantQueueTick() end
    function s.event(...) FP.EnchantQueueEvent(...);s.tick() end
    function s.begin()
        s.serial=s.serial+1;s.castID='enchant-'..s.serial
        s.event('UNIT_SPELLCAST_SENT','player','Tester',s.castID,10001)
        if not s.instant then s.casting=true;s.event('UNIT_SPELLCAST_START','player',s.castID,10001) end
    end
    function s.showPrompt(kind, reuse)
        s.popup=reuse and s.popup or CreateFrame('Frame');s.popup.which=kind or 'REPLACE_TRADESKILL_ENCHANT'
        s.popup.data={guid=s.used};s.popup:Show()
    end
    C_TradeSkillUI.CraftEnchant=function(id,count,reagents,target,concentration)
        assert(s.hardware,'Enchant invoked outside its player click');near(id,10001);near(count,1)
        local guid=C_Item.GetItemGUID(target)
        assert(guid and C_TradeSkillUI.IsEnchantTargetValid(id,guid))
        s.calls[#s.calls+1]={guid=guid,count=count,reagents=reagents,concentration=concentration};s.used=guid
        if s.blocked then s.event('ADDON_ACTION_BLOCKED','ForeverProfit','C_TradeSkillUI.CraftEnchant()');return end
        if s.throw then error('client refused') end
        if s.noResponse then return end
        if s.confirmation then
            s.showPrompt(s.promptKind)
        else s.begin() end
        if s.onCraft then s.onCraft() end
    end
    local function acceptReplacement()
        assert(s.acceptClick or s.hardware,'Native replacement prompt accepted without a player click')
        s.acceptAttempts=(s.acceptAttempts or 0)+1
        if s.confirmBlocked then s.event('ADDON_ACTION_BLOCKED','ForeverProfit','C_Item.ReplaceTradeskillEnchant()');return end
        if s.confirmError then error('confirmation refused') end
        s.accepts=(s.accepts or 0)+1
        if s.onConfirm then s.onConfirm() elseif not s.delay then s.begin() end
    end
    C_Item.ReplaceTradeskillEnchant=acceptReplacement;C_Item.ReplaceEnchant=acceptReplacement
    C_Item.EndBoundTradeable=function()
        assert(s.acceptClick,'Binding prompt accepted without its separate player click')
        s.bindingAccepts=(s.bindingAccepts or 0)+1
        if s.onBinding then s.onBinding() elseif not s.delay then s.begin() end
    end
    function s.accept()
        assert(s.popup and s.popup:IsShown());s.acceptClick=true;s.clicks=s.clicks+1
        local prompt,kind,data=s.popup,s.popup.which,s.popup.data
        if kind=='REPLACE_TRADESKILL_ENCHANT' then REAL_REPLACE_ENCHANT_ACCEPT(prompt,data)
        elseif kind=='REPLACE_ENCHANT' then REAL_LEGACY_REPLACE_ENCHANT_ACCEPT(prompt,data)
        elseif kind=='END_BOUND_TRADEABLE' then C_Item.EndBoundTradeable(data) end
        s.acceptClick=false
        if s.popup==prompt and prompt.which==kind and prompt.data==data then prompt:Hide() end
    end
    function s.open(quantity) assert(FP.ShowEnchantQueue(page,quantity or 3));return FP.enchantQueue end
    function s.select(guid)
        for _,row in ipairs(FP.enchantQueue.rows) do if row.guid==guid then FP.SelectEnchantTarget(row);return end end
        error('No target '..guid)
    end
    function s.click() s.hardware=true;s.clicks=s.clicks+1;Click(FP.enchantQueueFrame.cast);s.hardware=false end
    function s.finish()
        assert(s.castID);s.casting=false;s.materials=s.materials-3
        local item=at(C_Item.GetItemLocation(s.used));if item then item.hyperlink='item:'..item.itemID..':41' end
        s.event('UNIT_SPELLCAST_SUCCEEDED','player',s.castID,10001)
    end
    return s
end

test('enchant quantity opens without choosing or enchanting an arbitrary item',function()
    local s=EnchantQueueFixture();local job=s.open();near(#job.rows,2);assert(not job.target)
    assert(not FP.enchantQueueFrame.cast.enabled);for _=1,10 do s.tick() end;near(#s.calls,0)
    s.select('bag-bracers');assert(FP.enchantQueueFrame.cast.enabled)
end)

test('enchant queue sends one native enchant per click and stops at the requested quantity',function()
    local s=EnchantQueueFixture();local job=s.open(3);s.select('bag-bracers')
    for i=1,3 do
        s.click();near(#s.calls,i);assert(job.pending);near(job.done,i-1)
        for _=1,4 do s.tick() end;near(#s.calls,i)
        s.finish();near(job.done,i);assert(not job.pending)
    end
    assert(not FP.enchantQueueFrame.cast.enabled);assert(not FP.EnchantQueueNext());near(#s.calls,3)
    near(s.materials,21);assert(s.calls[3].guid=='bag-bracers')
end)

test('queue reuses an explicitly selected equipped target and survives changed enchant hyperlinks',function()
    local s=EnchantQueueFixture();s.allocation=Item:CreateFromItemGUID('equipped-bracers')
    local job=s.open(2);assert(job.target.guid=='equipped-bracers');s.click();s.finish();s.click();s.finish()
    near(job.done,2);assert(s.calls[2].guid=='equipped-bracers')
end)

test('native enchant replacement confirmation stays manual and cannot double-submit',function()
    local s=EnchantQueueFixture();s.confirmation=true;local job=s.open(2);s.select('bag-bracers');s.click()
    assert(job.pending and not job.pending.cast);near(s.accepts or 0,0)
    for _=1,12 do s.tick(5) end;near(#s.calls,1);assert(job.pending)
    s.accept();s.finish();near(job.done,1);near(s.accepts,1);near(#s.calls,1)
    s.click();s.popup:Hide();s.tick();near(job.done,1);assert(not job.pending);near(#s.calls,2)
end)

test('a delayed cast after accepting the replacement is not mistaken for cancellation',function()
    local s=EnchantQueueFixture();s.confirmation,s.delay=true,true;local job=s.open(2);s.select('bag-bracers');s.click();s.accept()
    s.tick(1);assert(job.pending and job.pending.accepted);assert(not FP.enchantQueueFrame.cast.enabled)
    s.begin();s.finish();near(job.done,1);near(#s.calls,1)
end)

test('sent cast GUID supports an instant enchant and duplicate events cannot increment twice',function()
    local s=EnchantQueueFixture();s.instant=true;local job=s.open(2);s.select('bag-bracers');s.click();s.finish()
    near(job.done,1);s.event('UNIT_SPELLCAST_SUCCEEDED','player',s.castID,10001);near(job.done,1)
    s.click();s.event('UNIT_SPELLCAST_SUCCEEDED','player','other-cast',10001);near(job.done,1)
    s.event('UNIT_SPELLCAST_SUCCEEDED','party1',s.castID,10001);near(job.done,1);s.finish();near(job.done,2)
end)

test('enchant target follows its GUID after a bag move and never enchants a replacement',function()
    local s=EnchantQueueFixture();local job=s.open();s.select('bag-bracers')
    s.bags[0][5]=s.bags[0][1];s.item('replacement',90001,0,1);s.click();assert(s.used=='bag-bracers');s.finish()
    s.bags[0][5]=nil;s.tick();assert(not FP.EnchantQueueNext());near(#s.calls,1);near(job.done,1)
end)

test('enchant targets exclude bank trade vellum and incompatible items',function()
    local s=EnchantQueueFixture();s.item('bank',90001,7,1);s.item('vellum',90003,0,2,nil,true,true)
    s.item('invalid',90004,0,3,nil,false);local job=s.open();near(#job.rows,2)
    s.select('bag-bracers');s.bags[7][2]=s.bags[0][1];s.bags[0][1]=nil
    assert(not FP.EnchantQueueNext());near(#s.calls,0)
end)

test('quantity rejects invalid input and cannot change during a running queue',function()
    local s=EnchantQueueFixture();local job=s.open();s.select('bag-bracers');local f=FP.enchantQueueFrame
    for _,value in ipairs({'0','-1','1.5','1001','','nan','inf'}) do f.quantity:SetText(value);assert(not FP.EnchantQueueNext()) end
    f.quantity:SetText('2');s.tick();s.click();assert(not f.quantity.enabled);f.quantity:SetText('20');s.finish()
    s.click();s.finish();near(job.quantity,2);assert(not f.cast.enabled);near(#s.calls,2)
end)

test('insufficient materials stop repeated enchanting until replenished',function()
    local s=EnchantQueueFixture();s.materials=3;local job=s.open(3);s.select('bag-bracers');s.click();s.finish()
    assert(not FP.enchantQueueFrame.cast.enabled);near(job.done,1)
    s.materials=6;s.event('BAG_UPDATE_DELAYED');s.click();s.finish();near(job.done,2)
end)

test('native recipe requirements cooldowns locks and active casts block enchant attempts',function()
    for _,why in ipairs({'requirement','cooldown','dependent','unallocated','disabled','locked','casting','combat','targeting','channel'}) do
        local s=EnchantQueueFixture();s.open();s.select('bag-bracers')
        if why=='disabled' then s.info.disabled=true elseif why=='locked' then s.bags[0][1].locked=true else s[why]=true end
        assert(not FP.EnchantQueueNext());near(#s.calls,0);s.combat=false
    end
end)

test('foreign recipes source swaps hidden professions and recipe switches stop the queue',function()
    for _,why in ipairs({'foreign','loading','source','hidden','recipe','unlearned','runeforging'}) do
        local s=EnchantQueueFixture();local job=s.open();s.select('bag-bracers')
        if why=='source' then s.page.fpProfessionSource='other' elseif why=='hidden' then s.page:Hide()
        elseif why=='recipe' then s.info.recipeID=20002 elseif why=='unlearned' then s.info.learned=false else s[why]=true end
        s.tick();assert(not FP.EnchantQueueNext());near(#s.calls,0)
    end
end)

test('interrupted failed blocked and timed-out enchants never complete or retry themselves',function()
    for _,why in ipairs({'interrupt','fail','blocked','throw','timeout'}) do
        local s=EnchantQueueFixture();local job=s.open();s.select('bag-bracers')
        s.blocked=why=='blocked';s.throw=why=='throw';s.noResponse=why=='timeout';s.click()
        if why=='interrupt' or why=='fail' then s.casting=false;s.event(why=='interrupt' and 'UNIT_SPELLCAST_INTERRUPTED' or 'UNIT_SPELLCAST_FAILED','player',s.castID,10001) end
        s.tick(12);near(job.done,0);near(#s.calls,1);assert(not job.pending)
    end
end)

test('changing materials concentration or the native target requires explicit queue reset',function()
    for _,why in ipairs({'reagent','concentration','target'}) do
        local s=EnchantQueueFixture();local job=s.open();s.select('bag-bracers');s.click();s.finish()
        if why=='reagent' then s.reagents[1].quantity=4 elseif why=='concentration' then s.concentration=true
        else s.allocation=Item:CreateFromItemGUID('equipped-bracers') end
        assert(not FP.EnchantQueueNext());near(#s.calls,1);near(job.done,1)
        FP.ResetEnchantQueue();s.select('bag-bracers');s.tick();s.click();near(#s.calls,2)
    end
end)

test('reagent changes while allocating the target require review before spending',function()
    local s=EnchantQueueFixture();s.open();s.select('bag-bracers')
    s.onAllocate=function() s.reagents={{dataSlotIndex=1,quantity=4,reagent={itemID=10940}}} end
    assert(not FP.EnchantQueueNext());near(#s.calls,0)
end)

test('closing the helper closes only its pending native prompt and never repeats',function()
    local s=EnchantQueueFixture();s.confirmation=true;s.open();s.select('bag-bracers');s.click()
    FP.CloseEnchantQueue();assert(not s.popup:IsShown());assert(not FP.enchantQueue);s.tick();near(#s.calls,1)
    s.open();s.select('bag-bracers');s.click();s.popup.which='UNRELATED';FP.CloseEnchantQueue();assert(s.popup:IsShown())
end)

test('idle enchant helper does not rescan bags and unrelated item loads cannot wake it',function()
    local s=EnchantQueueFixture();s.open();s.select('bag-bracers');local reads=s.reads
    for i=1,100 do s.event('GET_ITEM_INFO_RECEIVED',20000+i,true) end;near(s.reads,reads);near(#s.calls,0)
    FP.CloseEnchantQueue();s.event('BAG_UPDATE_DELAYED');near(s.reads,reads)
end)

test('loading target data recovers through its item event without reopening the queue',function()
    local s=EnchantQueueFixture();s.bags[0][1].loading=true;local job=s.open();near(#job.rows,1)
    s.bags[0][1].loading=false;s.event('GET_ITEM_INFO_RECEIVED',90001,true);near(#job.rows,2)
end)

test('enchant helper displays estimated remaining costs and fits its controls',function()
    local s=EnchantQueueFixture();local job=s.open(3);s.select('bag-bracers');local f=FP.enchantQueueFrame
    assert(TextOnly(f.cost:GetText()):find('4s 50c',1,true))
    s.click();s.finish();assert(TextOnly(f.cost:GetText()):find('3s 0c',1,true))
    local last,nav,cast,window=FP.FrameBounds(f.rows[4]),FP.FrameBounds(f.previous),FP.FrameBounds(f.cast),FP.FrameBounds(f)
    assert(last.y+last.h<nav.y);assert(cast.y+cast.h<window.y+window.h-45)
end)

test('multiple native confirmations for one enchant each require their own acceptance',function()
    local s=EnchantQueueFixture();s.confirmation,s.delay=true,true;local job=s.open();s.select('bag-bracers');s.click();s.accept()
    s.popup.data={guid='bag-bracers',second=true};s.popup:Show();s.tick()
    assert(job.pending and not job.pending.accepted)
    for _=1,5 do s.tick(5) end;assert(job.pending);near(s.accepts,1);near(#s.calls,1)
    s.delay=false;s.accept();s.finish();near(job.done,1);near(s.accepts,2)
end)

test('old failure or start events cannot replace the next enchant request',function()
    local s=EnchantQueueFixture();local job=s.open();s.select('bag-bracers');s.click();s.finish();local old=s.castID
    s.noResponse=true;s.click();local pending=job.pending
    s.event('UNIT_SPELLCAST_FAILED','player',old,10001);assert(job.pending==pending)
    s.event('UNIT_SPELLCAST_START','player',old,10001);assert(not pending.cast)
    s.begin();s.finish();near(job.done,2)
end)

test('profession shortcut opens the selected enchant quantity and fits narrow native panels',function()
    local s=EnchantQueueFixture();FP.nativeProfessionPage=nil;assert(FP.AttachProfessionUI())
    local f=s.page.ForeverProfitInline;assert(f and f.enchant:IsVisible())
    f.quantity:SetText('4');Click(f.enchant);near(tonumber(FP.enchantQueueFrame.quantity:GetText()),4)
    for _,width in ipairs({300,360,500}) do
        s.page.SchematicForm:SetWidth(width);FP.UpdateInlineProfessionLayout(s.page,true);FP.RefreshInlineProfession(s.page,nil,s.info)
        local a,b,c=FP.FrameBounds(f.native),FP.FrameBounds(f.costs),FP.FrameBounds(f.enchant)
        assert(a.x+a.w<=b.x and b.x+b.w<=c.x and c.x+c.w<=FP.FrameBounds(f).x+f:GetWidth()+.1)
    end
    s.otherType=true;FP.RefreshInlineProfession(s.page,nil,s.info);assert(not f.enchant:IsShown())
end)

test('main event dispatcher forwards the cast GUID and fourth sent argument to the enchant queue',function()
    local s=EnchantQueueFixture();local job=s.open(1);s.select('bag-bracers');s.noResponse=true;s.click()
    events.dispatch(nil,'UNIT_SPELLCAST_SENT','player','Tester','dispatcher-cast',10001)
    events.dispatch(nil,'UNIT_SPELLCAST_SUCCEEDED','player','dispatcher-cast',10001)
    near(job.done,1);assert(not job.pending);near(#s.calls,1)
end)

test('one-click mode confirms exactly one matching enchant in the initiating hardware click',function()
    local manual=EnchantQueueFixture();manual.confirmation=true;manual.open(3);manual.select('bag-bracers')
    for _=1,3 do manual.click();manual.accept();manual.finish() end
    near(manual.clicks,6);near(manual.accepts,3)
    for _,kind in ipairs({'REPLACE_TRADESKILL_ENCHANT','REPLACE_ENCHANT'}) do
        local s=EnchantQueueFixture();FP.db.settings.oneClickEnchants=true;s.confirmation=true;s.promptKind=kind
        local job=s.open(3);s.select('bag-bracers')
        for i=1,3 do
            s.click();near(#s.calls,i);near(s.accepts,i);near(job.done,i-1)
            assert(job.pending and job.pending.started and not s.popup:IsShown())
            for _=1,5 do s.tick() end;near(s.accepts,i);near(#s.calls,i)
            s.finish();near(job.done,i)
        end
        near(s.clicks,3);near(s.materials,21);assert(not FP.enchantQueueFrame.cast.enabled)
        for _=1,5 do s.tick() end;near(#s.calls,3)
    end
end)

test('one-click enchant setting defaults on and its explicit opt-out is remembered',function()
    local s=EnchantQueueFixture();FP.db.settings.oneClickEnchants=nil;s.confirmation=true;s.open();s.select('bag-bracers')
    local f=FP.enchantQueueFrame;assert(f.replace:GetChecked());assert(f.cast:GetText()=='Enchant & replace')
    f.replace:SetChecked(false);Click(f.replace);assert(FP.db.settings.oneClickEnchants==false)
    FP.CloseEnchantQueue();s.open();s.select('bag-bracers');assert(not f.replace:GetChecked());assert(f.cast:GetText()=='Enchant next')
    s.click();near(s.accepts or 0,0);assert(not f.replace.enabled);s.accept();s.finish()
    assert(f.replace.enabled);f.replace:SetChecked(true);Click(f.replace);assert(FP.db.settings.oneClickEnchants==true)
    s.click();near(s.accepts,2);s.finish();near(s.clicks,3)
end)

test('one-click mode casts an unenchanted target once without calling a replacement API',function()
    local s=EnchantQueueFixture();FP.db.settings.oneClickEnchants=true;local job=s.open(2);s.select('bag-bracers')
    s.click();near(s.accepts or 0,0);s.finish();near(job.done,1)
    s.confirmation=true;s.click();near(s.accepts,1);s.finish();near(job.done,2);near(s.clicks,2)
end)

test('a delayed replacement prompt is never accepted by ticks or events',function()
    local s=EnchantQueueFixture();FP.db.settings.oneClickEnchants=true;s.noResponse=true
    local job=s.open();s.select('bag-bracers');s.click();s.showPrompt();s.tick()
    for _=1,5 do s.tick(2) end;near(s.accepts or 0,0);near(#s.calls,1);assert(s.popup:IsShown())
    s.accept();s.finish();near(job.done,1);near(s.clicks,2)
end)

test('turning on one-click mode never accepts an already waiting confirmation',function()
    local s=EnchantQueueFixture();s.confirmation=true;local job=s.open();s.select('bag-bracers');s.click()
    FP.db.settings.oneClickEnchants=true;for _=1,10 do s.tick() end
    near(s.accepts or 0,0);near(#s.calls,1);assert(s.popup:IsShown());s.accept();s.finish();near(job.done,1)
end)

test('one-click mode never confirms an existing unrelated replacement or binding prompt',function()
    for _,kind in ipairs({'REPLACE_TRADESKILL_ENCHANT','REPLACE_ENCHANT','END_BOUND_TRADEABLE'}) do
        local s=EnchantQueueFixture();FP.db.settings.oneClickEnchants=true;s.open();s.select('bag-bracers');s.showPrompt(kind)
        assert(not FP.EnchantQueueNext());near(#s.calls,0);near(s.accepts or 0,0);assert(s.popup:IsShown())
    end
end)

test('binding before enchanting remains a separate native confirmation',function()
    local s=EnchantQueueFixture();FP.db.settings.oneClickEnchants=true;s.confirmation=true;s.promptKind='END_BOUND_TRADEABLE'
    local job=s.open();s.select('bag-bracers');s.click();near(s.bindingAccepts or 0,0);assert(s.popup:IsShown())
    for _=1,5 do s.tick() end;near(s.accepts or 0,0);near(s.bindingAccepts or 0,0)
    s.accept();s.finish();near(job.done,1);near(s.bindingAccepts,1)
end)

test('a new native confirmation opened during replacement is neither hidden nor accepted',function()
    for _,kind in ipairs({'END_BOUND_TRADEABLE','REPLACE_TRADESKILL_ENCHANT'}) do
        for _,reuse in ipairs({false,true}) do
            local s=EnchantQueueFixture();FP.db.settings.oneClickEnchants=true;s.confirmation=true
            s.onConfirm=function() s.showPrompt(kind,reuse) end
            local job=s.open();s.select('bag-bracers');s.click()
            near(s.accepts,1);assert(s.popup:IsShown());assert(job.pending and not job.pending.accepted)
            for _=1,10 do s.tick(2) end;near(s.accepts,1);assert(job.pending)
            s.onConfirm=nil;s.accept();s.finish();near(job.done,1)
        end
    end
end)

test('delayed casts after same-click confirmation remain pending without resubmission',function()
    local s=EnchantQueueFixture();FP.db.settings.oneClickEnchants=true;s.confirmation,s.delay=true,true
    local job=s.open();s.select('bag-bracers');s.click();s.tick(2)
    assert(job.pending and job.pending.accepted and not job.pending.started);assert(not FP.enchantQueueFrame.cast.enabled)
    near(#s.calls,1);near(s.accepts,1);s.begin();s.finish();near(job.done,1)
    s.event('UNIT_SPELLCAST_SUCCEEDED','player',s.castID,10001);near(job.done,1)
end)

test('same-click confirmation follows moved equipment and tolerates its native pending lock',function()
    local s=EnchantQueueFixture();FP.db.settings.oneClickEnchants=true;s.confirmation=true
    local job=s.open();s.select('bag-bracers');s.bags[0][7]=s.bags[0][1];s.bags[0][1]=nil
    s.onCraft=function() s.bags[0][7].locked=true end
    s.click();near(s.accepts,1);assert(s.used=='bag-bracers');s.finish();near(job.done,1)
end)

test('context or selection changes during prompt creation prevent same-click confirmation',function()
    for _,why in ipairs({'target','removed','source','reagents','concentration','combat','closed'}) do
        local s=EnchantQueueFixture();FP.db.settings.oneClickEnchants=true;s.confirmation=true
        local job=s.open();s.select('bag-bracers')
        s.onCraft=function()
            if why=='target' then s.allocation=Item:CreateFromItemGUID('equipped-bracers')
            elseif why=='removed' then s.bags[0][1]=nil
            elseif why=='source' then s.page.fpProfessionSource='other'
            elseif why=='reagents' then s.reagents[1].quantity=4
            elseif why=='concentration' then s.concentration=true
            elseif why=='combat' then s.combat=true
            else FP.CloseEnchantQueue() end
        end
        s.click();near(s.accepts or 0,0);near(job.done,0);near(#s.calls,1);s.combat=false
        for _=1,5 do s.tick() end;near(s.accepts or 0,0)
    end
end)

test('blocked or rejected replacement calls never retry and leave completion uncounted',function()
    for _,why in ipairs({'blocked','error','missing'}) do
        local s=EnchantQueueFixture();FP.db.settings.oneClickEnchants=true;s.confirmation=true
        local job=s.open();s.select('bag-bracers');s.confirmBlocked=why=='blocked';s.confirmError=why=='error'
        if why=='missing' then C_Item.ReplaceTradeskillEnchant=nil end
        s.click();near(job.done,0);near(s.accepts or 0,0);local attempts=s.acceptAttempts or 0
        for _=1,10 do s.tick() end;near(s.acceptAttempts or 0,attempts);near(#s.calls,1)
        if why=='blocked' then assert(job.stopped) else assert(s.popup:IsShown()) end
    end
end)

test('a cancelled or failed one-click enchant cannot cause automatic retries',function()
    for _,kind in ipairs({'UNIT_SPELLCAST_FAILED','UNIT_SPELLCAST_INTERRUPTED'}) do
        local s=EnchantQueueFixture();FP.db.settings.oneClickEnchants=true;s.confirmation=true
        local job=s.open();s.select('bag-bracers');s.click();s.casting=false;s.event(kind,'player',s.castID,10001)
        for _=1,10 do s.tick() end;near(job.done,0);near(s.accepts,1);near(#s.calls,1)
        s.click();s.finish();near(job.done,1);near(s.accepts,2)
    end
end)

test('confirmation hooks cannot mistake a different native action for accepting this prompt',function()
    local s=EnchantQueueFixture();s.confirmation,s.delay=true,true;local job=s.open();s.select('bag-bracers');s.click()
    s.acceptClick=true;C_Item.EndBoundTradeable();C_Item.ReplaceEnchant();s.acceptClick=false
    assert(job.pending and not job.pending.accepted);s.popup:Hide();s.tick();assert(not job.pending);near(job.done,0)
end)

test('one-click controls fit between estimated cost status actions and footer',function()
    local s=EnchantQueueFixture();FP.db.settings.oneClickEnchants=true;s.open();s.select('bag-bracers')
    local f=FP.enchantQueueFrame
    local cost,option,message,button=FP.FrameBounds(f.cost),FP.FrameBounds(f.replace),FP.FrameBounds(f.message),FP.FrameBounds(f.cast)
    assert(cost.y+cost.h<=option.y and option.y+option.h<=message.y and message.y+message.h<button.y)
    assert(button.y+button.h<FP.FrameBounds(f).y+f:GetHeight()-45)
end)

FP.CloseEnchantQueue();C_Item,C_TradeSkillUI,Professions=oldItem,oldTrade,oldProfessions
for name,entry in pairs(saved) do _G[name]=entry.value end
