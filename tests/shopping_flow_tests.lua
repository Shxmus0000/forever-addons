function ShoppingFlowFixture()
    local final, intermediate=PlanningFixture()
    FP.db.settings.buyOrCraft=false;FP.db.plan={[1001]=2}
    FP.queueCraftRun,FP.queueCraftOpen,FP.shoppingMessage,FP.commodityPurchaseIntent=nil,nil,nil,nil
    FP.itemPurchaseIntents,FP.purchaseListings={},{};FP.purchaseCleanupAt=nil
    FP.professionOpen=true
    local state={open=true,casts={},requirements={},cooldown=0,craftable=true}
    C_TradeSkillUI={
        GetBaseProfessionInfo=function() return state.open and {professionID=165} end,
        GetRecipeInfo=function(id)
            local r=FP.db.recipes[id];if r then return {recipeID=id,name=r.name,learned=true,craftable=state.craftable} end
        end,
        GetRecipeSchematic=function(id)
            local r=FP.db.recipes[id];if not r then return end
            local slots={};for _,input in ipairs(r.reagents) do slots[#slots+1]={required=true,quantityRequired=input.quantity,reagents={{itemID=input.itemID}}} end
            return {quantityMin=r.outputCount,quantityMax=r.outputCount,outputItemID=r.outputID,reagentSlotSchematics=slots}
        end,
        GetRecipeOutputItemData=function(id) local r=FP.db.recipes[id];return r and {itemID=r.outputID} end,
        GetRecipeRequirements=function() return state.requirements end,
        GetRecipeCooldown=function() return state.cooldown end,
        OpenTradeSkill=function() if not state.delayOpen then state.open=true end;return true end,
        CraftRecipe=function(id,n) state.casts[#state.casts+1]={id=id,quantity=n} end,
    }
    C_AuctionHouse.StartCommoditiesPurchase=function() end
    C_AuctionHouse.ConfirmCommoditiesPurchase=function() end
    C_AuctionHouse.CancelCommoditiesPurchase=function() end
    C_AuctionHouse.PlaceBid=function() end
    FP.PurchaseHooks();FP.CaptureBags()
    return final,intermediate,state
end

local function commodityBuy(id,n,kind)
    C_AuctionHouse.StartCommoditiesPurchase(id,n);C_AuctionHouse.ConfirmCommoditiesPurchase(id,n)
    if kind=='success' then events.dispatch(nil,'COMMODITY_PURCHASE_SUCCEEDED')
    else events.dispatch(nil,'COMMODITY_PURCHASED',id,n) end
end

local function invoice(id,n,cost,expires)
    return {kind='buyer',name=FP.ItemName(id),subject='Auction won',player='Seller',bid=cost,count=n,
        expires=expires or NOW+30*86400,items={{itemID=id,quantity=n}}}
end

local function put(id,n)
    for _,item in ipairs(TEST_INV[0]) do if item.itemID==id then item.stackCount=n;return end end
    TEST_INV[0][#TEST_INV[0]+1]={itemID=id,stackCount=n}
end

local function completeCraft(id,guid)
    local r=FP.db.recipes[id]
    events.dispatch(nil,'TRADE_SKILL_CRAFT_BEGIN',id)
    events.dispatch(nil,'UNIT_SPELLCAST_START','player',guid,id)
    for _,reagent in ipairs(r.reagents) do put(reagent.itemID,FP.BagCount(reagent.itemID)-reagent.quantity) end
    put(r.outputID,FP.BagCount(r.outputID)+r.outputCount)
    events.dispatch(nil,'TRADE_SKILL_ITEM_CRAFTED_RESULT',{itemID=r.outputID,quantity=r.outputCount})
    events.dispatch(nil,'UNIT_SPELLCAST_SUCCEEDED','player',guid,id)
    TestMailEvent('BAG_UPDATE_DELAYED')
    CLOCK=CLOCK+1.1;FP.LedgerTick();FP.CraftQueueTick()
end

test('confirmed commodity purchases immediately reduce shopping and partial buys leave a remainder',function()
    ShoppingFlowFixture();near(FP.BuildShoppingList().byID[20].missing,6)
    C_AuctionHouse.StartCommoditiesPurchase(20,2);near(FP.BuildShoppingList().byID[20].missing,6)
    C_AuctionHouse.ConfirmCommoditiesPurchase(20,2);near(FP.BuildShoppingList().byID[20].missing,6)
    events.dispatch(nil,'COMMODITY_PURCHASED',20,2);near(FP.BuildShoppingList().byID[20].missing,4)
    commodityBuy(20,4);local row=FP.BuildShoppingList().byID[20]
    near(row.missing,0);near(row.incoming,6);local label,done=FP.ShoppingRowStatus(row)
    assert(done and label:find('collect from mail',1,true));assert(not FP.ShoppingCraftState().enabled)
end)

test('commodity success and detailed events count the same purchase once in either order',function()
    ShoppingFlowFixture();commodityBuy(20,2,'success');events.dispatch(nil,'COMMODITY_PURCHASED',20,2)
    events.dispatch(nil,'COMMODITY_PURCHASE_SUCCEEDED');near(FP.IncomingPurchase(20),2)
    commodityBuy(20,2);events.dispatch(nil,'COMMODITY_PURCHASE_SUCCEEDED');near(FP.IncomingPurchase(20),4)
end)

test('failed, cancelled and unconfirmed commodity attempts never tick ingredients',function()
    ShoppingFlowFixture();C_AuctionHouse.StartCommoditiesPurchase(20,6);C_AuctionHouse.CancelCommoditiesPurchase()
    events.dispatch(nil,'COMMODITY_PURCHASE_SUCCEEDED');near(FP.IncomingPurchase(20),0)
    C_AuctionHouse.ConfirmCommoditiesPurchase(20,6);events.dispatch(nil,'COMMODITY_PURCHASE_FAILED')
    events.dispatch(nil,'COMMODITY_PURCHASE_SUCCEEDED');near(FP.BuildShoppingList().byID[20].missing,6)
end)

test('confirmed quantities override a generic success amount without being counted twice',function()
    ShoppingFlowFixture();commodityBuy(20,6,'success');events.dispatch(nil,'COMMODITY_PURCHASED',20,4)
    near(FP.IncomingPurchase(20),4);near(FP.BuildShoppingList().byID[20].missing,2)
end)

test('individual auction buyouts reserve the full stack and paired events do not double it',function()
    ShoppingFlowFixture();FP.RememberPurchaseListing({auctionID=17,itemKey=key(20),quantity=5,buyoutAmount=900,
        containsOwnerItem=false,containsAccountItem=false})
    C_AuctionHouse.PlaceBid(17,900);near(FP.IncomingPurchase(20),0)
    events.dispatch(nil,'AUCTION_HOUSE_PURCHASE_COMPLETED',17);events.dispatch(nil,'ITEM_PURCHASED',20)
    events.dispatch(nil,'AUCTION_HOUSE_PURCHASE_COMPLETED',17);near(FP.IncomingPurchase(20),5)
    near(FP.BuildShoppingList().byID[20].missing,1)
end)

test('bids, unknown stacks, failed buyouts and unrelated auction confirmations do not reserve stock',function()
    ShoppingFlowFixture();FP.RememberPurchaseListing({auctionID=17,itemKey=key(20),quantity=5,buyoutAmount=900})
    C_AuctionHouse.PlaceBid(17,100);events.dispatch(nil,'AUCTION_HOUSE_PURCHASE_COMPLETED',17);near(FP.IncomingPurchase(20),0)
    C_AuctionHouse.PlaceBid(18,900);events.dispatch(nil,'ITEM_PURCHASED',20);near(FP.IncomingPurchase(20),0)
    C_AuctionHouse.PlaceBid(17,900);events.dispatch(nil,'AUCTION_HOUSE_PURCHASE_COMPLETED',999);near(FP.IncomingPurchase(20),0)
    events.dispatch(nil,'AUCTION_HOUSE_SHOW_ERROR');events.dispatch(nil,'AUCTION_HOUSE_PURCHASE_COMPLETED',17)
    near(FP.IncomingPurchase(20),0)
end)

test('item-only completion cannot guess between multiple recent auctions of the same item',function()
    ShoppingFlowFixture()
    for id=1,2 do
        FP.RememberPurchaseListing({auctionID=id,itemKey=key(20),quantity=id,buyoutAmount=100})
        C_AuctionHouse.PlaceBid(id,100)
    end
    events.dispatch(nil,'AUCTION_HOUSE_PURCHASE_COMPLETED',1);events.dispatch(nil,'ITEM_PURCHASED',20)
    near(FP.IncomingPurchase(20),1)
    events.dispatch(nil,'AUCTION_HOUSE_PURCHASE_COMPLETED',2);near(FP.IncomingPurchase(20),3)
end)

test('mail delivery replaces incoming reservations and collecting mail enables crafting without double stock',function()
    ShoppingFlowFixture();commodityBuy(20,6);FP.mailOpen=true;TEST_MAIL={invoice(20,6,600)}
    FP.CaptureMail();near(FP.IncomingPurchase(20),0);near(FP.InventoryAvailability(20).total,6)
    FP.CaptureMail();near(FP.InventoryAvailability(20).total,6);near(#FP.LedgerDB().entries,1)
    assert(not FP.ShoppingCraftState().enabled)
    TEST_MAIL={};put(20,6);TestMailEvent('BAG_UPDATE_DELAYED');FP.CaptureMail()
    near(FP.InventoryAvailability(20).total,6);assert(FP.ShoppingCraftState().enabled)
end)

test('collecting one purchase does not consume a second purchase still waiting for mail',function()
    ShoppingFlowFixture();commodityBuy(20,3);commodityBuy(20,3)
    FP.mailOpen=true;TEST_MAIL={invoice(20,3,300)};FP.CaptureMail();near(FP.IncomingPurchase(20),3)
    TEST_MAIL={};put(20,3);TestMailEvent('BAG_UPDATE_DELAYED');near(FP.IncomingPurchase(20),3)
    near(FP.InventoryAvailability(20).total,6);assert(not FP.ShoppingCraftState().enabled)
    TEST_MAIL={invoice(20,3,300,NOW+30*86400+10)};FP.CaptureMail()
    near(FP.IncomingPurchase(20),0);near(FP.InventoryAvailability(20).total,6)
end)

test('mail collection helpers capture purchase invoices even before our mail-show handler runs',function()
    ShoppingFlowFixture();commodityBuy(20,6);TEST_MAIL={invoice(20,6,600)};FP.mailOpen=false
    local old=AutoLootMailItem;AutoLootMailItem=function() end;FP.purchaseMailHooks={};FP.PurchaseHooks()
    AutoLootMailItem(1);near(FP.IncomingPurchase(20),0);near(FP.InventoryAvailability(20).total,6)
    FP.mailOpen=true;TEST_MAIL={};put(20,6);TestMailEvent('MAIL_SUCCESS');TestMailEvent('BAG_UPDATE_DELAYED')
    near(FP.InventoryAvailability(20).total,6);near(#FP.LedgerDB().entries,1)
    AutoLootMailItem=old;FP.purchaseMailHooks={}
end)

test('a new identical purchase invoice after collection does not double incoming and mail stock',function()
    ShoppingFlowFixture();commodityBuy(20,3);FP.mailOpen=true;TEST_MAIL={invoice(20,3,300)}
    TestMailEvent('MAIL_INBOX_UPDATE');TEST_MAIL={};put(20,3);TestMailEvent('MAIL_INBOX_UPDATE')
    commodityBuy(20,3);TEST_MAIL={invoice(20,3,300,NOW+30*86400+1)};TestMailEvent('MAIL_INBOX_UPDATE')
    near(FP.IncomingPurchase(20),0);near(FP.InventoryAvailability(20).total,6);near(#FP.LedgerDB().entries,2)
    TestMailEvent('MAIL_INBOX_UPDATE');near(#FP.LedgerDB().entries,2)
end)

test('partial inbox updates do not retire unseen invoice identities',function()
    ShoppingFlowFixture();FP.mailOpen=true;local mail=invoice(20,3,300)
    TEST_MAIL={mail};TestMailEvent('MAIL_INBOX_UPDATE');near(#FP.LedgerDB().entries,1)
    TEST_MAIL={total=1};TestMailEvent('MAIL_INBOX_UPDATE')
    TEST_MAIL={mail};TestMailEvent('MAIL_INBOX_UPDATE');near(#FP.LedgerDB().entries,1)
end)

test('temporarily unavailable invoice identity cannot make an old purchase count twice',function()
    ShoppingFlowFixture();FP.mailOpen=true;local mail=invoice(20,3,300)
    TEST_MAIL={mail};TestMailEvent('MAIL_INBOX_UPDATE');near(#FP.LedgerDB().entries,1)
    mail.kind=nil;TestMailEvent('MAIL_INBOX_UPDATE')
    mail.kind='buyer';TestMailEvent('MAIL_INBOX_UPDATE');near(#FP.LedgerDB().entries,1)
end)

test('purchase reservations survive reload state and remain separate from actual-cost inventory lots',function()
    ShoppingFlowFixture();commodityBuy(20,6);FP.commodityPurchaseIntent=nil;FP.itemPurchaseIntents={}
    near(FP.BuildShoppingList().byID[20].missing,0);near(#FP.LedgerDB().entries,0)
    assert(not FP.PersonalStock()[20]);assert(not FP.LedgerDB().lots[20])
    FP.db.plan={};near(FP.IncomingPurchase(20),6);FP.AddToPlan(1001,2);near(FP.BuildShoppingList().byID[20].missing,0)
end)

test('one incoming purchase is reserved once across recipes and assigned characters',function()
    ShoppingFlowFixture();local r=FP.Copy(FP.db.recipes[1001]);r.id=1003;r.reagents={{itemID=20,quantity=4}}
    FP.db.recipes[1003]=r;FP.recipeSession[1003]=true;FP.db.plan[1003]=1
    commodityBuy(20,6);near(FP.BuildShoppingList().byID[20].missing,4)
    local db=FP.InventoryDB();db.characters.Alt={name='Alt',sources={},purchases={[20]={quantity=4,at=NOW}}}
    near(FP.BuildShoppingList().byID[20].missing,0);assert(not FP.ShoppingCraftState().enabled)
    FP.db.settings.useStoredInventory=false;near(FP.BuildShoppingList().byID[20].missing,4)
end)

test('vendor or gathered ingredients already in bags tick the same shopping rows',function()
    ShoppingFlowFixture();put(20,6);TestMailEvent('BAG_UPDATE_DELAYED')
    local text,done=FP.ShoppingRowStatus(FP.BuildShoppingList().byID[20]);assert(done and text=='Ready in bags')
    assert(FP.ShoppingCraftState().enabled)
end)

test('stale Find buttons recalculate purchases before opening the native buy view',function()
    ShoppingFlowFixture();commodityBuy(20,6);assert(not FP.FindShoppingItem(20))
end)

test('Find prefills only the remainder after a partial confirmed purchase',function()
    ShoppingFlowFixture();NewAH();FP.ahAttached=nil;FP.AttachAuctionUI()
    commodityBuy(20,2);FP.ShowWindow('shopping');assert(FP.FindShoppingItem(20))
    ReceiveCommodityResults({{unitPrice=100,quantity=20,numOwnerItems=0}})
    near(AuctionHouseFrame.CommoditiesBuyFrame.BuyDisplay:GetQuantitySelected(),4)
end)

test('bank and alt stock can finish shopping but never enable crafting without bag materials',function()
    ShoppingFlowFixture();local db,char=FP.InventoryDB()
    char.sources.bank={items={[20]=6},transferable={[20]=6},at=NOW,complete=true}
    assert(FP.ShoppingComplete(FP.BuildShoppingList()));assert(not FP.ShoppingCraftState().enabled)
    char.sources.bank=nil;db.characters.Alt={name='Alt',sources={bags={items={[20]=6},transferable={[20]=6},at=NOW,complete=true}}}
    assert(FP.ShoppingComplete(FP.BuildShoppingList()));assert(not FP.ShoppingCraftState().enabled)
end)

test('a queued alt recipe directs the user to its owner instead of crafting on the current character',function()
    local final,_,s=ShoppingFlowFixture();put(20,6);FP.db.plan={}
    local db=FP.AccountPlanning();db.characters.Alt={name='Hideworker',recipes={[1001]=FP.Copy(final)},professions={[165]={active=true}}}
    assert(FP.AddAssignedPlan(final,'Alt',2));local state=FP.ShoppingCraftState()
    assert(not state.enabled and state.message:find('Hideworker',1,true));assert(not FP.CraftShoppingNext(state));near(#s.casts,0)
end)

test('Craft issues one requested batch and never consumes the plan on a click',function()
    local _,_,s=ShoppingFlowFixture();put(20,6);local expected=FP.ShoppingCraftState()
    assert(FP.CraftShoppingNext(expected));near(#s.casts,1);near(s.casts[1].id,1001);near(s.casts[1].quantity,2)
    near(FP.db.plan[1001],2);assert(not FP.CraftShoppingNext(expected));near(#s.casts,1)
    FP.CraftQueueTick();near(#s.casts,1)
    completeCraft(1001,'cast-one');near(FP.db.plan[1001],1)
    completeCraft(1001,'cast-two');assert(not FP.db.plan[1001]);assert(not FP.queueCraftRun);near(#s.casts,1)
end)

test('a manual craft awaiting its result cannot be counted again by the queue button',function()
    local _,_,s=ShoppingFlowFixture();put(20,9)
    events.dispatch(nil,'UNIT_SPELLCAST_START','player','manual',1001)
    events.dispatch(nil,'UNIT_SPELLCAST_SUCCEEDED','player','manual',1001)
    assert(not FP.ShoppingCraftState().enabled);assert(not FP.CraftShoppingNext(FP.ShoppingCraftState()));near(#s.casts,0)
    put(20,6);CLOCK=CLOCK+1;FP.LedgerTick();near(FP.ShoppingCraftState().crafts,1)
end)

test('prerequisite batches run first and only completed output enables the final craft',function()
    local _,_,s=ShoppingFlowFixture();FP.db.settings.buyOrCraft=true;FP.db.plan={[1001]=1};put(30,4)
    local state=FP.ShoppingCraftState();near(state.recipeID,1002);near(state.crafts,2);assert(state.enabled)
    assert(FP.CraftShoppingNext(state));completeCraft(1002,'hide-one');near(FP.db.plan[1001],1)
    completeCraft(1002,'hide-two');near(FP.db.plan[1001],1);near(#s.casts,1)
    state=FP.ShoppingCraftState();near(state.recipeID,1001);assert(state.enabled)
    assert(FP.CraftShoppingNext(state));completeCraft(1001,'shoulders');assert(not next(FP.db.plan));near(#s.casts,2)
end)

test('an AH-cached schematic cannot start a craft while the live schematic is missing',function()
    local final,_,s=ShoppingFlowFixture();put(20,6)
    local state=FP.ShoppingCraftState();assert(state.enabled)
    C_TradeSkillUI.GetRecipeSchematic=function() return nil end
    assert(not FP.CraftShoppingNext(state));near(#s.casts,0)
    assert(FP.db.recipes[final.id]==final and FP.db.plan[final.id]==2)
end)

test('interrupted batches keep only the unfinished crafts in the shopping plan',function()
    local _,_,s=ShoppingFlowFixture();put(20,6);assert(FP.CraftShoppingNext(FP.ShoppingCraftState()))
    completeCraft(1001,'first');events.dispatch(nil,'UNIT_SPELLCAST_START','player','second',1001)
    events.dispatch(nil,'UNIT_SPELLCAST_INTERRUPTED','player','second',1001)
    near(FP.db.plan[1001],1);assert(not FP.queueCraftRun);near(#s.casts,1)
    near(FP.ShoppingCraftState().crafts,1)
end)

test('Craft rechecks changed quantities, consumed materials, cooldown and requirements',function()
    local _,_,s=ShoppingFlowFixture();put(20,9);local state=FP.ShoppingCraftState()
    FP.db.plan[1001]=3;assert(not FP.CraftShoppingNext(state));near(#s.casts,0)
    state=FP.ShoppingCraftState();put(20,2);assert(not FP.CraftShoppingNext(state));near(#s.casts,0)
    put(20,9);s.cooldown=100;assert(not FP.ShoppingCraftState().enabled)
    s.cooldown=0;s.requirements={{met=false}};assert(not FP.ShoppingCraftState().enabled)
    s.requirements={};s.craftable=false;assert(not FP.ShoppingCraftState().enabled)
end)

test('opening another profession never schedules a craft from a timer or event',function()
    local _,_,s=ShoppingFlowFixture();put(20,6);s.open=false;s.delayOpen=true
    local state=FP.ShoppingCraftState();assert(state.enabled and state.open)
    assert(not FP.CraftShoppingNext(state));near(#s.casts,0)
    s.open=true;FP.CraftQueueTick();near(#s.casts,0)
    assert(FP.CraftShoppingNext(FP.ShoppingCraftState()));near(#s.casts,1)
end)

test('combat, foreign professions, service crafts and alt assignments cannot trigger queued crafting',function()
    local _,_,s=ShoppingFlowFixture();put(20,6)
    InCombatLockdown=function() return true end;assert(not FP.ShoppingCraftState().enabled);InCombatLockdown=function() return false end
    C_TradeSkillUI.IsTradeSkillLinked=function() return true end
    -- Opening one's own profession is allowed, but the linked source itself must never craft.
    assert(not FP.CraftShoppingNext(FP.ShoppingCraftState()));near(#s.casts,0);C_TradeSkillUI.IsTradeSkillLinked=nil
    FP.db.recipes[1001].outputID=nil;assert(not FP.ShoppingCraftState().enabled)
end)

test('craft API failure or no confirmation leaves the queue intact and can be retried',function()
    local _,_,s=ShoppingFlowFixture();put(20,6)
    C_TradeSkillUI.CraftRecipe=function() error('blocked') end
    assert(not FP.CraftShoppingNext(FP.ShoppingCraftState()));near(FP.db.plan[1001],2);assert(not FP.queueCraftRun)
    C_TradeSkillUI.CraftRecipe=function(id,n) s.casts[#s.casts+1]={id=id,quantity=n} end
    assert(FP.CraftShoppingNext(FP.ShoppingCraftState()));CLOCK=CLOCK+9;FP.CraftQueueTick()
    assert(not FP.queueCraftRun);near(FP.db.plan[1001],2);near(#s.casts,1)
end)

test('shopping UI shows automatic checkmarks and activates Craft after collecting purchases',function()
    ShoppingFlowFixture();FP.ShowWindow('shopping');local f=AuctionHouseFrame.ForeverProfitShopping
    assert(not f.rows[1].check:GetChecked());assert(not f.craft.enabled)
    commodityBuy(20,6);assert(f.rows[1].check:GetChecked());assert(not f.craft.enabled)
    assert(f.rows[1].state.text:find('collect from mail',1,true));assert(not f.find.enabled)
    FP.mailOpen=true;TEST_MAIL={invoice(20,6,600)};FP.CaptureMail();TEST_MAIL={};put(20,6)
    TestMailEvent('BAG_UPDATE_DELAYED');assert(f.craft.enabled);Click(f.craft);assert(FP.queueCraftRun)
end)

test('opening the profession selects its shopping view and leaves the next craft on a button click',function()
    local _,_,s=ShoppingFlowFixture();put(20,6)
    NewProfessionUI({{recipeID=1001,name='Test shoulders',learned=true}});FP.AttachProfessionUI()
    local panel=FP.nativeProfessionPage.ForeverProfitDetails;panel.mode='profit'
    s.open=false;s.delayOpen=true;assert(not FP.CraftShoppingNext(FP.ShoppingCraftState()));near(#s.casts,0)
    s.open=true;FP.CraftQueueTick();assert(panel.mode=='shopping');near(#s.casts,0)
    local button=FindButton(panel.content,'Craft 2');assert(button and button.enabled);Click(button);near(#s.casts,1)
end)

test('mail delivery clears incoming stock before price data loads and cannot clear a later purchase twice',function()
    ShoppingFlowFixture();commodityBuy(20,6);FP.mailOpen=true
    local mail=invoice(20,6,nil);TEST_MAIL={mail};FP.CaptureMail()
    near(FP.IncomingPurchase(20),0);near(FP.InventoryAvailability(20).total,6);near(#FP.LedgerDB().entries,0)
    commodityBuy(20,3);mail.bid=600;FP.CaptureMail();FP.CaptureMail()
    near(FP.IncomingPurchase(20),3);near(FP.InventoryAvailability(20).total,9);near(#FP.LedgerDB().entries,1)
    TEST_MAIL={};put(20,6);TestMailEvent('MAIL_SUCCESS')
    put(20,0);FP.CaptureBags();near(FP.BuildShoppingList().byID[20].missing,3)
end)

test('invoices collected while the price is missing do not leave phantom purchases for the next plan',function()
    ShoppingFlowFixture();commodityBuy(20,6);FP.mailOpen=true;TEST_MAIL={invoice(20,6,nil)}
    FP.CaptureMail();TEST_MAIL={};put(20,6);TestMailEvent('MAIL_SUCCESS')
    put(20,0);FP.CaptureBags();near(FP.IncomingPurchase(20),0);near(FP.BuildShoppingList().byID[20].missing,6)
    near(#FP.LedgerDB().entries,0) -- No purchase cost is invented from delivery evidence.
end)

test('delivery before the purchase event is matched to its intent without consuming older mail',function()
    ShoppingFlowFixture();FP.mailOpen=true;TEST_MAIL={invoice(20,3,nil)};FP.CaptureMail()
    -- Same-frame timestamps cannot distinguish the older mail from this intent.
    C_AuctionHouse.StartCommoditiesPurchase(20,6);C_AuctionHouse.ConfirmCommoditiesPurchase(20,6)
    TEST_MAIL[2]=invoice(20,6,nil,NOW+30*86400+20);FP.CaptureMail()
    events.dispatch(nil,'COMMODITY_PURCHASED',20,6);events.dispatch(nil,'COMMODITY_PURCHASE_SUCCEEDED')
    near(FP.IncomingPurchase(20),0);near(FP.InventoryAvailability(20).total,9)
    CLOCK=CLOCK+1;commodityBuy(20,2);near(FP.IncomingPurchase(20),2)
end)

test('synchronous commodity completion and delayed paired signals reserve only the actual quantity',function()
    for _,early in ipairs({'quantity','success','both'}) do
        ShoppingFlowFixture()
        C_AuctionHouse.ConfirmCommoditiesPurchase=function(id,n)
            if early~='quantity' then events.dispatch(nil,'COMMODITY_PURCHASE_SUCCEEDED') end
            if early~='success' then events.dispatch(nil,'COMMODITY_PURCHASED',id,n) end
        end
        FP.purchaseHooks.ConfirmCommoditiesPurchase=nil;FP.PurchaseHooks()
        C_AuctionHouse.StartCommoditiesPurchase(20,6);C_AuctionHouse.ConfirmCommoditiesPurchase(20,6)
        events.dispatch(nil,'COMMODITY_PURCHASED',20,6);events.dispatch(nil,'COMMODITY_PURCHASE_SUCCEEDED')
        near(FP.IncomingPurchase(20),6)
        C_AuctionHouse.StartCommoditiesPurchase(20,2);C_AuctionHouse.ConfirmCommoditiesPurchase(20,2)
        events.dispatch(nil,'COMMODITY_PURCHASE_SUCCEEDED');near(FP.IncomingPurchase(20),8)
    end
end)

test('delivery identities survive reload, partial inboxes, missing invoice kinds and identical new mail',function()
    ShoppingFlowFixture();commodityBuy(20,3);FP.mailOpen=true;local mail=invoice(20,3,nil)
    TEST_MAIL={mail};TestMailEvent('MAIL_INBOX_UPDATE');near(FP.IncomingPurchase(20),0)
    ForeverProfitAccountDB=FP.Copy(ForeverProfitAccountDB);FP.Init();commodityBuy(20,3)
    TEST_MAIL={total=1};TestMailEvent('MAIL_INBOX_UPDATE');mail.kind=nil;TEST_MAIL={mail}
    TestMailEvent('MAIL_INBOX_UPDATE');mail.kind='buyer';mail.bid=300;FP.CaptureMail()
    near(FP.IncomingPurchase(20),3)
    TEST_MAIL={};TestMailEvent('MAIL_SUCCESS');TEST_MAIL={invoice(20,3,nil,NOW+30*86400+1)}
    TestMailEvent('MAIL_INBOX_UPDATE');near(FP.IncomingPurchase(20),0)
end)

test('gifts, COD and unverified mail never become proof of an AH delivery',function()
    ShoppingFlowFixture();commodityBuy(20,6);FP.mailOpen=true
    TEST_MAIL={{subject='A gift',items={{itemID=20,quantity=6}}},invoice(20,6,nil)}
    TEST_MAIL[2].cod=100;FP.CaptureMail();near(FP.IncomingPurchase(20),6)
    TEST_MAIL={invoice(20,6,nil),invoice(20,6,nil)};FP.CaptureMail()
    near(FP.IncomingPurchase(20),0);near(FP.InventoryAvailability(20).mail,12)
    near(#select(2,FP.InventoryDB()).purchaseMailSeen,2)
end)

test('clearing an outdated reminder rejects changed quantities and does not erase inventory or costs',function()
    ShoppingFlowFixture();commodityBuy(20,6);FP.RecordPurchase(20,6,600,'test purchase')
    local quantity,at=FP.IncomingPurchase(20);commodityBuy(20,2)
    assert(not FP.ClearIncomingPurchase(20,quantity,at));near(FP.IncomingPurchase(20),8)
    quantity,at=FP.IncomingPurchase(20);assert(FP.ClearIncomingPurchase(20,quantity,at))
    events.dispatch(nil,'COMMODITY_PURCHASE_SUCCEEDED');events.dispatch(nil,'COMMODITY_PURCHASED',20,2)
    near(FP.IncomingPurchase(20),0);near(#FP.LedgerDB().entries,1);near(FP.LedgerDB().lots[20][1].quantity,6)
    near(FP.db.plan[1001],2);near(FP.BuildShoppingList().byID[20].missing,6)
    commodityBuy(20,2);near(FP.IncomingPurchase(20),2)
end)

FP.queueCraftRun,FP.queueCraftOpen,FP.shoppingMessage,FP.commodityPurchaseIntent=nil,nil,nil,nil
FP.itemPurchaseIntents,FP.purchaseListings={},{}
