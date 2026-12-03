local oldRefresh = FP.Refresh
local oldItemCount = C_Item.GetItemCount
FP.Refresh = function() FP.RefreshToolsUI() end

function EconomyFixture()
    resetMarket(); ForeverProfitAccountDB = nil
    if FP.nativeProfessionPage then FP.nativeProfessionPage:Hide() end
    if FP.toolsFrame then FP.toolsFrame:Hide() end
    FP.bankOpen, FP.mailOpen, FP.ledgerCraft, FP.pendingPost, FP.merchantSession = false, false, nil, nil, nil
    FP.ledgerDirtyAt, FP.ledgerHooks, FP.pendingCrafts = nil, {}, nil
    FP.db.settings.useStoredInventory, FP.db.settings.buyOrCraft = true, true
    UnitGUID = function() return 'EconomyPlayer' end; UnitName = function() return 'Shamus' end
    C_TradeSkillUI = {}; TestRecipes({}); FP.db.plan = {}
    TEST_INV, TEST_MAIL, TEST_MONEY = {[0]={}}, {}, 10000
    Enum.BankType = {Character=0, Account=2}
    C_Bank = {CanViewBank=function() return true end,
        FetchPurchasedBankTabIDs=function(kind) return kind==0 and {6} or {13} end}
    C_Container = {
        GetContainerNumSlots=function(bag) return #(TEST_INV[bag] or {}) end,
        GetContainerItemInfo=function(bag,slot) return (TEST_INV[bag] or {})[slot] end}
    ItemLocation = {CreateFromBagAndSlot=function(_,bag,slot) return {bag=bag,slot=slot} end}
    C_Item.IsBound = function(location) return (TEST_INV[location.bag][location.slot]).bound == true end
    C_Item.GetItemID = function(location) return TEST_INV[location.bag][location.slot].itemID end
    C_Item.GetItemCount = function(id)
        local count=0;for bag=0,4 do for _,item in ipairs(TEST_INV[bag] or {}) do if item.itemID==id then count=count+item.stackCount end end end
        return count
    end
    GetMoney = function() return TEST_MONEY end
    GetInboxNumItems = function() return #TEST_MAIL, TEST_MAIL.total or #TEST_MAIL end
    GetInboxHeaderInfo = function(i)
        local m=TEST_MAIL[i];return nil,1,m.sender or 'Auction House',m.subject or 'Auction receipt',m.money or 0,m.cod or 0,
            ((m.expires or (NOW+86400))-NOW)/86400,#(m.items or {}),false,false,false,true
    end
    GetInboxItem = function(i,slot)
        local item=(TEST_MAIL[i].items or {})[slot]
        if item then return FP.ItemName(item.itemID),item.itemID,nil,item.quantity end
    end
    GetInboxItemLink = function(i,slot)
        local item=(TEST_MAIL[i].items or {})[slot];if item then return 'item:'..item.itemID end
    end
    GetInboxInvoiceInfo = function(i)
        local m=TEST_MAIL[i];return m.kind,m.name,m.player,m.bid,m.buyout,m.deposit,m.cut,m.delay,nil,nil,m.count
    end
    local final={id=1001,name='Test shoulders',outputID=200,outputCount=1,professionID=165,reagents={{itemID=20,quantity=3}}}
    local intermediate={id=1002,name='Cured leather',outputID=20,outputCount=2,professionID=165,reagents={{itemID=30,quantity=2}}}
    TestRecipes({[1001]=final,[1002]=intermediate})
    save(200,1000,100);save(20,100,100);save(30,10,100)
    return final, intermediate
end

local function bag(id,count,bagID,bound)
    TEST_INV[bagID or 0]={{itemID=id,stackCount=count,bound=bound}}
end
local function cached(items,at,transferable)
    return {items=items,at=at or NOW,transferable=transferable or items,complete=true}
end
local function stockSnapshot() FP.CaptureBags(); FP.CaptureBank(); FP.CaptureMail() end
local function receipt(kind,id,quantity,price,deposit,cut)
    return {kind=kind,name=FP.ItemName(id),subject=kind..' '..id,player='Buyer',bid=price,deposit=deposit or 0,
        cut=cut or 0,count=quantity,cod=0,expires=NOW+86400,items=kind=='buyer' and {{itemID=id,quantity=quantity}} or {}}
end

test('stored stock combines live bags, bank, mail, transferable alts and shared bank once',function()
    EconomyFixture();bag(30,2);local db,char=FP.InventoryDB()
    char.sources.bank=cached({[30]=4},NOW-500);char.sources.mail=cached({[30]=3},NOW-200)
    db.characters.Alt={name='Alt',sources={bags=cached({[30]=9},NOW-900,{[30]=5})}}
    db.shared=cached({[30]=7});local s=FP.InventoryAvailability(30)
    near(s.total,21);near(s.alts,5);near(s.bags,2);near(s.stored,19)
    assert(FP.StockDescription(30):find('Alt / bags: 5',1,true));assert(FP.StockDescription(30):find('ago',1,true))
end)

test('bank cache persists when closed and refreshes only while accessed',function()
    EconomyFixture();bag(30,7,6);FP.InventoryEvent('BANKFRAME_OPENED');near(FP.StockCount(30),7)
    FP.InventoryEvent('BANKFRAME_CLOSED');TEST_INV[6]={};FP.InventoryEvent('BAG_UPDATE_DELAYED');near(FP.StockCount(30),7)
    FP.InventoryEvent('BANKFRAME_OPENED');near(FP.StockCount(30),0)
end)

test('current bag to bank moves are counted once and retain FIFO cost',function()
    EconomyFixture();FP.bankOpen=true;bag(30,5);stockSnapshot();FP.RecordPurchase(30,5,50,'test')
    TEST_INV[0]={};bag(30,5,6);FP.InventoryEvent('BAG_UPDATE_DELAYED');FP.LedgerReconcile()
    near(FP.StockCount(30),5);near(FP.LedgerTake(30,5).cost,50)
end)

test('bound and unknown-binding alt bag items are excluded',function()
    EconomyFixture();bag(30,5,0,true);FP.CaptureBags();UnitGUID=function() return 'Second' end
    TEST_INV[0]={};near(FP.StockCount(30),0)
end)

test('bags-only setting ignores stored counts without deleting timestamps',function()
    EconomyFixture();bag(30,2);local _,char=FP.InventoryDB();char.sources.bank=cached({[30]=8},NOW-400)
    FP.db.settings.useStoredInventory=false;near(FP.StockCount(30),2);near(FP.InventoryAvailability(30).stored,8)
end)

test('mail cache excludes COD attachments and labels partial inboxes',function()
    EconomyFixture();FP.mailOpen=true
    TEST_MAIL={{items={{itemID=30,quantity=5}}},{cod=100,items={{itemID=30,quantity=50}}},total=4}
    FP.CaptureMail();near(FP.StockCount(30),5);local _,char=FP.InventoryDB();assert(not char.sources.mail.complete)
    assert(FP.StockDescription(30):find('partial',1,true))
end)

test('recipe plan reserves shared stored ingredients once and keeps bag readiness separate',function()
    local final=EconomyFixture();FP.db.settings.buyOrCraft=false;FP.db.plan={[1001]=2}
    bag(20,1);local _,char=FP.InventoryDB();char.sources.bank=cached({[20]=3})
    local list=FP.BuildShoppingList();near(list.rows[1].missing,2);near(list.rows[1].owned,4);near(list.total,200)
    near(FP.Calculate(final,FP.GetPrice,FP.db.settings,FP.BagCount).ownedCrafts,0)
end)

test('buy-or-craft rounds whole output batches and queues prerequisite before target',function()
    EconomyFixture();FP.db.plan={[1001]=1};local list=FP.BuildShoppingList()
    near(list.total,40);near(#list.steps,2);near(list.steps[1].recipe.id,1002);near(list.steps[1].crafts,2)
    near(list.steps[2].recipe.id,1001);near(list.byID[30].missing,4);near(list.byID[20].make,4);near(list.byID[20].missing,0)
end)

test('buy-or-craft buys intermediate when its actual whole craft batch costs more',function()
    EconomyFixture();save(20,5,100);FP.db.plan={[1001]=1};local list=FP.BuildShoppingList()
    near(#list.steps,1);near(list.total,15);near(list.byID[20].missing,3)
end)

test('unlearned, variable and cooldown recipes are not used for prerequisites',function()
    local final,inter=EconomyFixture();FP.db.plan={[1001]=1};FP.recipeSession[1002]=nil
    near(#FP.BuildShoppingList().steps,1);FP.recipeSession[1002]=true;inter.unsupported='Variable output needs review'
    near(#FP.BuildShoppingList().steps,1);inter.unsupported=nil;C_TradeSkillUI.GetRecipeCooldown=function() return 3600 end
    near(#FP.BuildShoppingList().steps,1)
end)

test('cycles terminate and fall back to a real purchase',function()
    local final,inter=EconomyFixture();inter.reagents={{itemID=20,quantity=1}};FP.db.plan={[1001]=1}
    local list=FP.BuildShoppingList();near(#list.steps,1);near(list.total,300)
end)

test('stale ingredient prices do not trigger an automatic prerequisite',function()
    EconomyFixture();FP.market.quotes[FP.KeyString(key(30))].at=NOW-99999;FP.db.plan={[1001]=1}
    local list=FP.BuildShoppingList();near(#list.steps,1);near(list.total,300)
end)

test('prerequisites work when intermediate has no AH buyout but raw ingredients are priced',function()
    EconomyFixture();save(20,nil);FP.db.plan={[1001]=1};local list=FP.BuildShoppingList()
    near(#list.steps,2);near(list.total,40);assert(list.complete)
end)

test('cached intermediate stock is reserved before adding prerequisite crafts',function()
    EconomyFixture();local _,char=FP.InventoryDB();char.sources.bank=cached({[20]=2});FP.db.plan={[1001]=1}
    local list=FP.BuildShoppingList();near(list.steps[1].crafts,1);near(list.total,20)
end)

test('shared raw-material price depth is not reused across prerequisite recipes',function()
    local final,inter=EconomyFixture();local other={id=1003,name='Other',outputID=201,outputCount=1,reagents={{itemID=20,quantity=3}}}
    TestRecipes({[1001]=final,[1002]=inter,[1003]=other});FP.db.plan={[1001]=1,[1003]=1}
    local obs=FP.NewObservation(key(30));FP.AddListing(obs,10,4);FP.AddListing(obs,50,100);FP.SaveObservation(FP.FinishObservation(obs))
    local list=FP.BuildShoppingList();near(list.byID[30].missing,6);near(list.total,140)
end)

test('profit comparison uses the same prerequisite cost and keeps output AH price separate',function()
    local final=EconomyFixture();local settings={batch=1,cut=.05,failedListings=0,duration=2}
    local r=FP.Calculate(final,FP.GetPrice,settings,FP.BagCount)
    near(r.cost,40);near(r.outputPrice.unit,1000);assert(r.lines[1].price.source=='Craft')
    save(20,nil);r=FP.Calculate(final,FP.GetPrice,settings,FP.BagCount);near(r.cost,40);assert(r.craftVsRaw==nil)
end)

test('craft completion decrements requested recipes and derives remaining prerequisites anew',function()
    local final=EconomyFixture();FP.db.plan={[1001]=2};FP.PlanCraftCompleted(1002,1);near(FP.db.plan[1001],2)
    FP.PlanCraftCompleted(1001,1);near(FP.db.plan[1001],1);FP.PlanCraftCompleted(1001,1);assert(not next(FP.db.plan))
end)

test('FIFO purchases carry actual ingredient cost into craft and completed sale',function()
    local final=EconomyFixture();FP.RecordPurchase(20,2,40,'test');FP.RecordPurchase(20,2,80,'test')
    local craft=FP.RecordCraft(final,1);near(craft.cost,80)
    local sale=FP.RecordSale(200,1,200,10,FP.LedgerTake(200,1),'test')
    near(sale.profit,110);near(sale.cost,80);near(FP.LedgerTake(20,1).cost,40)
    local rows,totals=FP.ProfitReport('item');near(totals.profit,110);near(totals.spend,120);near(totals.sales,190)
end)

test('opening and gathered stock have unknown cost and never become free profit',function()
    local final=EconomyFixture();bag(20,3);stockSnapshot();FP.LedgerReconcile()
    local craft=FP.RecordCraft(final,1);assert(craft.cost==nil)
    local sale=FP.RecordSale(200,1,200,10,FP.LedgerTake(200,1),'test');assert(sale.profit==nil)
    local _,totals=FP.ProfitReport('item');near(totals.profit,0);near(totals.unknown,1);near(totals.sales,190)
end)

test('invoice scanning is idempotent including duplicate identical mails and reload',function()
    EconomyFixture();FP.mailOpen=true
    TEST_MAIL={receipt('buyer',30,3,30),receipt('buyer',30,3,30)}
    FP.CaptureMail();FP.CaptureMail();near(#FP.LedgerDB().entries,2);near(FP.LedgerTake(30,6).cost,60)
    FP.Init();FP.CaptureMail();near(#FP.LedgerDB().entries,2)
end)

test('a later identical invoice is recorded as a separate transaction',function()
    EconomyFixture();local first=receipt('buyer',30,3,30);FP.ObserveInvoices({first})
    local later=receipt('buyer',30,3,30);later.expires=later.expires+60;FP.ObserveInvoices({later})
    near(#FP.LedgerDB().entries,2)
end)

test('pending sale invoices and a disappearing auction never create income',function()
    EconomyFixture();FP.RecordPurchase(200,1,100,'test');FP.RecordAuction(99,{itemID=200,quantity=1,buyout=200,deposit=5})
    local mail=receipt('seller_temp_invoice',200,1,200,5,10);FP.ObserveInvoices({mail})
    FP.LedgerEvent('OWNED_AUCTIONS_UPDATED');local _,total=FP.ProfitReport('item');near(total.sales,0);near(total.profit,0)
end)

test('AH sale deducts actual cut and excludes returned deposit from income',function()
    EconomyFixture();FP.RecordPurchase(200,1,100,'test');FP.RecordAuction(99,{itemID=200,quantity=1,buyout=200,deposit=5})
    FP.ObserveInvoices({receipt('seller',200,1,200,5,10)})
    local db=FP.LedgerDB();local sale=db.entries[#db.entries]
    near(sale.net,190);near(sale.profit,90);near(sale.depositReturned,5);assert(db.auctions[99].status=='sold')
end)

test('cancellation and expiration charge a deposit once and never infer a sale',function()
    EconomyFixture();FP.RecordPurchase(200,1,100,'test');FP.RecordAuction(99,{itemID=200,quantity=1,buyout=200,deposit=5})
    FP.RecordAuctionFailure(99,'Cancelled');FP.RecordAuctionFailure(99,'Expired')
    local _,total=FP.ProfitReport('day');near(total.profit,-5);near(total.deposits,5);near(total.sales,0)
end)

test('missing deposit remains an unresolved fee rather than zero',function()
    EconomyFixture();FP.RecordAuction(99,{itemID=200,quantity=1,buyout=200})
    FP.RecordAuctionFailure(99,'Expired');local _,total=FP.ProfitReport('item');near(total.unknown,1)
end)

test('old sale invoices have visible proceeds and unknown historical cost',function()
    EconomyFixture();FP.RecordPurchase(200,1,100,'test')
    FP.ObserveInvoices({receipt('seller',200,1,200,5,10)})
    local _,total=FP.ProfitReport('item');near(total.sales,190);near(total.unknown,1)
    near(FP.LedgerTake(200,1).cost,100) -- A historical sale must not consume today's bags.
end)

test('confirmed craft result and spell success cannot record the same craft twice',function()
    EconomyFixture();FP.RecordPurchase(20,3,30,'test');FP.db.plan={[1001]=2}
    FP.LedgerEvent('UNIT_SPELLCAST_START','player','cast-1',1001)
    FP.LedgerEvent('TRADE_SKILL_ITEM_CRAFTED_RESULT',{itemID=200,quantity=1})
    FP.LedgerEvent('UNIT_SPELLCAST_SUCCEEDED','player','cast-1',1001)
    near(#FP.LedgerDB().entries,2);near(FP.db.plan[1001],1);near(FP.LedgerTake(200,1).cost,30)
end)

test('failed and unrelated casts never consume materials or advance the queue',function()
    EconomyFixture();FP.RecordPurchase(20,3,30,'test');FP.db.plan={[1001]=1}
    FP.LedgerEvent('UNIT_SPELLCAST_START','player','cast-1',1001)
    FP.LedgerEvent('UNIT_SPELLCAST_FAILED','player','cast-1',1001)
    FP.LedgerEvent('UNIT_SPELLCAST_SUCCEEDED','player','other',1001)
    near(FP.db.plan[1001],1);near(FP.LedgerTake(20,3).cost,30)
end)

test('vendor purchases require matching item and money changes',function()
    EconomyFixture();GetMerchantNumItems=function() return 1 end;GetMerchantItemLink=function() return 'item:30' end
    C_MerchantFrame={GetItemInfo=function() return {price=20,stackCount=2} end}
    FP.LedgerEvent('MERCHANT_SHOW');bag(30,4);TEST_MONEY=9960;FP.CheckMerchantTransactions()
    near(FP.LedgerTake(30,4).cost,40);near(#FP.LedgerDB().entries,1)
    bag(30,6);TEST_MONEY=9900;FP.CheckMerchantTransactions();near(#FP.LedgerDB().entries,1)
end)

test('vendor sales use actual proceeds and known FIFO cost',function()
    EconomyFixture();FACTS[200]={sell=100};bag(200,1);FP.RecordPurchase(200,1,40,'test')
    FP.LedgerEvent('MERCHANT_SHOW');TEST_INV[0]={};TEST_MONEY=10100;FP.CheckMerchantTransactions()
    local sale=FP.LedgerDB().entries[2];assert(sale and sale.kind=='sale');near(sale.profit,60)
end)

test('profit grouping preserves item profession and daily totals across characters',function()
    local final=EconomyFixture();FP.RecordPurchase(20,3,30,'test');FP.RecordCraft(final,1)
    FP.RecordSale(200,1,200,10,FP.LedgerTake(200,1),'test')
    local byProf,total=FP.ProfitReport('profession');near(total.profit,160);near(byProf[1].key,165)
    UnitGUID=function() return 'OtherChar' end;UnitName=function() return 'Alt' end
    FP.RecordPurchase(20,1,10,'test');FP.RecordSale(20,1,30,0,FP.LedgerTake(20,1),'test')
    local _,own=FP.ProfitReport('day');near(own.profit,20)
    local _,all=FP.ProfitReport('day',true);near(all.profit,180);near(all.spend,40)
end)

test('stock history and queue UI render empty and populated states with working controls',function()
    EconomyFixture();FP.ShowTools('stock');assert(FP.toolsFrame.details:GetText():find('not checked',1,true))
    bag(30,4);stockSnapshot();FP.ShowTools('stock');Click(FP.toolsFrame.rows[1]);assert(FP.toolsFrame.details:GetText():find('Bags: 4',1,true))
    FP.RecordPurchase(30,4,40,'test');FP.ShowTools('profit');Click(FP.toolsFrame.rows[1]);assert(FP.toolsFrame.details:GetText():find('Paid',1,true))
    TEST_INV[0]={};FP.db.plan={[1001]=1};FP.ShowTools('queue');near(#FP.toolsFrame.data,2)
    Click(FP.toolsFrame.rows[1]);assert(FP.toolsFrame.details:GetText():find('Prerequisite',1,true))
    Click(FP.toolsFrame.source);near(#FP.toolsFrame.data,1);Click(FP.toolsFrame.source);near(#FP.toolsFrame.data,2)
end)

test('owned expensive raw materials do not make a costly prerequisite look free',function()
    EconomyFixture();bag(30,20);save(30,1000,100);save(20,10,100);FP.db.plan={[1001]=1}
    local list=FP.BuildShoppingList();near(#list.steps,1);near(list.total,30);near(list.byID[20].missing,3)
end)

test('partial commodity invoices allocate only the sold quantity of recorded cost',function()
    EconomyFixture();FP.RecordPurchase(30,10,100,'test')
    FP.RecordAuction(1,{itemID=30,quantity=10,buyout=200,deposit=10,commodity=true})
    FP.ObserveInvoices({receipt('seller',30,3,60,3,3)})
    local db=FP.LedgerDB();local sale=db.entries[#db.entries];near(sale.cost,30);near(sale.profit,27)
    near(db.auctions[1].remaining,7);near(db.auctions[1].depositRemaining,7)
    local second=receipt('seller',30,7,140,7,7);second.expires=second.expires+10;FP.ObserveInvoices({second})
    near(db.entries[#db.entries].cost,70);assert(db.auctions[1].status=='sold')
    local _,total=FP.ProfitReport('item');near(total.profit,90)
end)

test('one commodity invoice can cover multiple recorded postings without duplicating cost',function()
    EconomyFixture();FP.RecordPurchase(30,10,100,'test')
    FP.RecordAuction(1,{itemID=30,quantity=5,buyout=100,deposit=5,commodity=true})
    FP.RecordAuction(2,{itemID=30,quantity=5,buyout=100,deposit=5,commodity=true})
    FP.ObserveInvoices({receipt('seller',30,10,200,10,10)})
    local db=FP.LedgerDB();near(db.entries[#db.entries].cost,100);assert(db.auctions[1].status=='sold' and db.auctions[2].status=='sold')
end)

test('returned auction mail preserves reserved cost and detects offline expiration',function()
    EconomyFixture();AUCTION_EXPIRED_MAIL_SUBJECT='Auction expired: %s'
    FP.RecordPurchase(200,1,70,'test');FP.RecordAuction(1,{itemID=200,quantity=1,buyout=200,deposit=5})
    local m={subject=string.format(AUCTION_EXPIRED_MAIL_SUBJECT,FP.ItemName(200)),canReply=false,cod=0,
        expires=NOW+86400,items={{itemID=200,quantity=1}}}
    FP.ObserveInvoices({m});FP.ObserveInvoices({m});near(FP.LedgerTake(200,1).cost,70)
    local _,total=FP.ProfitReport('item');near(total.deposits,5)
end)

test('player-written auction-return subjects cannot forge a returned auction',function()
    EconomyFixture();AUCTION_EXPIRED_MAIL_SUBJECT='Auction expired: %s'
    FP.RecordPurchase(200,1,70,'test');FP.RecordAuction(1,{itemID=200,quantity=1,buyout=200,deposit=5})
    FP.ObserveInvoices({{subject=string.format(AUCTION_EXPIRED_MAIL_SUBJECT,FP.ItemName(200)),canReply=true,cod=0,
        expires=NOW+86400,items={{itemID=200,quantity=1}}}})
    assert(FP.LedgerDB().auctions[1].status=='active')
end)

test('expired cached mail no longer offsets a future shopping requirement',function()
    EconomyFixture();FP.mailOpen=true;TEST_MAIL={{expires=NOW-1,items={{itemID=30,quantity=5}}}}
    FP.CaptureMail();near(FP.StockCount(30),0);near(FP.PersonalStock()[30],0)
end)

test('one craft can be both a prerequisite and an explicit goal without removing the goal early',function()
    local final,inter=EconomyFixture();FP.db.plan={[1001]=1,[1002]=1};FP.RecordPurchase(30,4,40,'test')
    FP.LedgerEvent('UNIT_SPELLCAST_START','player','inter-1',1002)
    FP.LedgerEvent('TRADE_SKILL_ITEM_CRAFTED_RESULT',{itemID=20,quantity=2})
    FP.LedgerEvent('UNIT_SPELLCAST_SUCCEEDED','player','inter-1',1002)
    near(FP.db.plan[1002],1)
end)

test('delayed craft result is associated with completed cast before a new cast starts',function()
    EconomyFixture();FP.RecordPurchase(20,6,60,'test');FP.db.plan={[1001]=2}
    FP.LedgerEvent('UNIT_SPELLCAST_START','player','first',1001)
    FP.LedgerEvent('UNIT_SPELLCAST_SUCCEEDED','player','first',1001)
    FP.LedgerEvent('UNIT_SPELLCAST_START','player','second',1001)
    FP.LedgerEvent('TRADE_SKILL_ITEM_CRAFTED_RESULT',{itemID=200,quantity=1})
    FP.LedgerEvent('UNIT_SPELLCAST_FAILED','player','second',1001)
    near(FP.db.plan[1001],1);near(FP.LedgerTake(20,3).cost,30);near(FP.LedgerTake(200,1).cost,30)
end)

test('legacy craft success without a result event is recorded after the result grace period',function()
    EconomyFixture();FP.RecordPurchase(20,3,30,'test');FP.db.plan={[1001]=1}
    FP.LedgerEvent('UNIT_SPELLCAST_START','player','legacy',1001)
    FP.LedgerEvent('UNIT_SPELLCAST_SUCCEEDED','player','legacy',1001)
    FP.LedgerTick();near(FP.db.plan[1001],1)
    CLOCK=CLOCK+0.9;FP.LedgerTick();assert(FP.db.plan[1001]==nil);near(FP.LedgerTake(200,1).cost,30)
end)

test('profit costs reserve raw price depth used by both a prerequisite and a direct ingredient',function()
    local final=EconomyFixture();final.reagents={{itemID=20,quantity=3},{itemID=30,quantity=2}}
    local o=FP.NewObservation(key(30));FP.AddListing(o,10,4);FP.AddListing(o,50,100);FP.SaveObservation(FP.FinishObservation(o))
    local r=FP.Calculate(final,FP.GetPrice,{batch=1,cut=.05,failedListings=0},FP.BagCount)
    near(r.cost,140);near(r.alternativeCost,304)
end)

test('shopping scan discovers raw prerequisite prices before choosing a sourcing route',function()
    EconomyFixture();save(30,nil);FP.db.plan={[1001]=1};local ids={}
    for _,target in ipairs(FP.ScanTargets('shopping')) do ids[target.itemID]=true end
    assert(ids[20] and ids[30]);near(#FP.BuildShoppingList().steps,1)
end)

test('native posting hooks wait for a confirmed auction and preserve cancelled bids fees',function()
    EconomyFixture();bag(30,10);FP.RecordPurchase(30,10,100,'test')
    C_AuctionHouse.PostCommodity=function() return false end
    C_AuctionHouse.CalculateCommodityDeposit=function(_,_,quantity) return quantity end
    C_AuctionHouse.CancelAuction=function() end;C_AuctionHouse.GetCancelCost=function() return 4 end
    FP.LedgerHooks();C_AuctionHouse.PostCommodity(ItemLocation:CreateFromBagAndSlot(0,1),2,10,20)
    assert(not next(FP.LedgerDB().auctions));FP.LedgerEvent('AUCTION_HOUSE_AUCTION_CREATED',9)
    near(FP.LedgerDB().auctions[9].basis.cost,100)
    C_AuctionHouse.CancelAuction(9);FP.LedgerEvent('AUCTION_CANCELED',9)
    local _,total=FP.ProfitReport('item');near(total.deposits,10);near(total.fees,4);near(total.profit,-14);near(total.unknown,0)
end)

test('native item multi-sell reserves one item and deposit per confirmed auction ID',function()
    EconomyFixture();bag(200,3);FP.RecordPurchase(200,3,90,'test')
    C_AuctionHouse.PostItem=function() return false end
    C_AuctionHouse.CalculateItemDeposit=function(_,_,quantity) return quantity*5 end
    FP.LedgerHooks();C_AuctionHouse.PostItem(ItemLocation:CreateFromBagAndSlot(0,1),2,3,nil,100)
    FP.LedgerEvent('AUCTION_HOUSE_AUCTION_CREATED',1);FP.LedgerEvent('AUCTION_HOUSE_AUCTION_CREATED',1)
    local db=FP.LedgerDB();near(db.auctions[1].quantity,1);near(db.auctions[1].deposit,5)
    near(db.auctions[1].basis.cost,30);near(FP.pendingPost.postsRemaining,2)
    FP.LedgerEvent('AUCTION_HOUSE_CLOSED');FP.LedgerEvent('AUCTION_HOUSE_AUCTION_CREATED',2)
    FP.LedgerEvent('AUCTION_MULTISELL_FAILURE');assert(FP.pendingPost==nil)
    near(db.auctions[2].basis.cost,30);near(FP.LedgerTake(200,1).cost,30)
end)

FP.Refresh = oldRefresh
C_Item.GetItemCount = oldItemCount
if FP.toolsFrame then FP.toolsFrame:Hide() end
