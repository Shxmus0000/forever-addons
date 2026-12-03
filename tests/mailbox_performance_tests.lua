local originalInfo, originalText, originalProfile = C_Item.GetItemInfo, GetInboxText, debugprofilestop
local originalLoot, originalTake, originalMoney = AutoLootMailItem, TakeInboxItem, TakeInboxMoney

local function sale()
    return {kind='seller',name='Test shoulders',subject='Auction successful: Test shoulders',count=1,
        bid=1000,cut=50,deposit=0,money=950,expires=NOW+86400,items={}}
end

local function fixture(count)
    C_Item.GetItemInfo=originalInfo;debugprofilestop=nil
    EconomyFixture();FP.purchaseMailAudit=nil;FP.market.soldPayments={};FP.market.payoutMailReceipts={}
    FP.market.itemKeys={};FP.ahOpen=false;FP.professionOpen=false;FP.pendingCrafts=nil
    FACTS[200]={name='Test shoulders',sell=50};FACTS[20]={name='Cured leather',bind=2}
    for i=1,count or 0 do TEST_MAIL[i]=sale() end
    local calls={header=0,slot=0,link=0,text=0,facts=0,bags=0}
    local header,item,link,bag=GetInboxHeaderInfo,GetInboxItem,GetInboxItemLink,C_Container.GetContainerNumSlots
    GetInboxHeaderInfo=function(...) calls.header=calls.header+1;return header(...) end
    GetInboxItem=function(...) calls.slot=calls.slot+1;return item(...) end
    GetInboxItemLink=function(...) calls.link=calls.link+1;return link(...) end
    GetInboxText=function(i) calls.text=calls.text+1;return nil,nil,nil,nil,TEST_MAIL[i].invoice or false end
    C_Item.GetItemInfo=function(...) calls.facts=calls.facts+1;return originalInfo(...) end
    C_Container.GetContainerNumSlots=function(...) calls.bags=calls.bags+1;return bag(...) end
    return calls,select(2,FP.InventoryDB())
end

local function frame() CLOCK=CLOCK+.11;FP.MailboxTick() end

test('opening mail defers inbox work and coalesces a burst of inbox and money events',function()
    local calls,char=fixture(12)
    FP.InventoryEvent('MAIL_SHOW')
    for i=1,20 do FP.InventoryEvent('MAIL_INBOX_UPDATE');FP.InventoryEvent('PLAYER_MONEY') end
    near(calls.header,0);near(calls.bags,0);assert(FP.MailboxPending());assert(not char.sources.mail)
    near(#FP.LedgerDB().entries,0);frame();near(calls.header,4);assert(not char.sources.mail)
    frame();near(calls.header,8);assert(not char.sources.mail)
    frame();near(calls.header,12);assert(not FP.MailboxPending());near(#FP.LedgerDB().entries,12)
    near(FP.MailboxGold().total,11400);near(calls.slot,0);near(calls.link,0);near(calls.text,0)
end)

test('mailbox reads respect a short frame budget and resume on the next frame',function()
    local calls=fixture(10);FP.InventoryEvent('MAIL_SHOW')
    debugprofilestop=function() return calls.header*2.1 end
    frame();near(calls.header,1);frame();near(calls.header,2);assert(FP.MailboxPending())
    debugprofilestop=nil;DrainTestMailbox();near(calls.header,10);near(FP.MailboxGold().total,9500)
end)

test('the real update handler advances mail between the slower background ticks',function()
    local calls=fixture(9);FP.InventoryEvent('MAIL_SHOW');CLOCK=CLOCK+.11
    local driver
    for _,frame in ipairs(FRAMES) do if frame:GetScript('OnEvent')==events.dispatch then driver=frame end end
    assert(driver);local update=driver:GetScript('OnUpdate')
    update(driver,.001);near(calls.header,4)
    update(driver,.001);near(calls.header,8)
    update(driver,.001);near(calls.header,9);assert(not FP.MailboxPending())
end)

test('changing inbox indices discards unfinished snapshots instead of duplicating invoices',function()
    local calls,char=fixture(10);FP.InventoryEvent('MAIL_SHOW');frame();near(calls.header,4)
    TEST_MAIL={sale(),sale()};FP.InventoryEvent('MAIL_INBOX_UPDATE');assert(not char.sources.mail)
    frame();near(calls.header,6);near(#FP.LedgerDB().entries,2);near(FP.MailboxGold().total,1900)
end)

test('an inbox count change without an event restarts the read before committing',function()
    local calls,char=fixture(6);FP.InventoryEvent('MAIL_SHOW');frame()
    TEST_MAIL[7]=sale();frame();assert(FP.MailboxPending());assert(not char.sources.mail)
    near(#FP.LedgerDB().entries,0);DrainTestMailbox();near(#FP.LedgerDB().entries,7)
    near(FP.MailboxGold().total,6650)
end)

test('a synchronous inbox event during an API read cannot commit mixed data',function()
    local calls,char=fixture(6);local header=GetInboxHeaderInfo;local changed=false
    GetInboxHeaderInfo=function(i)
        local values={header(i)}
        if not changed then changed=true;FP.InventoryEvent('MAIL_INBOX_UPDATE') end
        return unpack(values,1,12)
    end
    FP.InventoryEvent('MAIL_SHOW');frame();assert(FP.MailboxPending());assert(not char.sources.mail)
    DrainTestMailbox();near(#FP.LedgerDB().entries,6);near(calls.header,7)
end)

test('closing during a read retains labelled cached gold and reopening replaces it',function()
    fixture(1);TestMailEvent('MAIL_SHOW');near(FP.MailboxGold().total,950)
    TEST_MAIL={};for i=1,10 do TEST_MAIL[i]=sale() end
    FP.InventoryEvent('MAIL_INBOX_UPDATE');frame();assert(FP.MailboxGold().updating)
    assert(FP.MailboxGoldText():find('updating;',1,true))
    FP.InventoryEvent('MAIL_CLOSED');assert(not FP.MailboxPending())
    assert(FP.MailboxGold().stale and FP.MailboxGold().cached)
    assert(FP.MailboxGoldText():find('last seen;',1,true));near(FP.MailboxGold().total,950)
    frame();near(#FP.LedgerDB().entries,1)
    TEST_MAIL={};TestMailEvent('MAIL_SHOW');near(FP.MailboxGold().total,0);assert(not FP.MailboxGold().stale)
end)

test('a character change cannot receive the previous characters in-progress inbox',function()
    local calls,char=fixture(10);FP.InventoryEvent('MAIL_SHOW');frame()
    UnitGUID=function() return 'OtherMailboxPlayer' end
    frame();assert(not char.sources.mail);assert(not select(2,FP.InventoryDB()).sources.mail)
    TEST_MAIL={};FP.InventoryEvent('MAIL_SHOW');frame()
    near(FP.MailboxGold().total,0);near(#FP.LedgerDB().entries,0);near(calls.header,4)
end)

test('sale receipt matching never requests the full auction cache for each receipt',function()
    local calls=fixture(50)
    for id=2000,11999 do FP.market.itemKeys[id]={[tostring(id)]=key(id)} end
    FP.mailOpen=true;FP.CaptureMail()
    near(calls.header,50);assert(calls.facts<=2,tostring(calls.facts)..' item lookups')
    near(calls.text,0);near(calls.slot,0);near(calls.link,0)
    near(#FP.LedgerDB().entries,50);near(FP.MailboxGold().total,47500)
    for _,entry in ipairs(FP.LedgerDB().entries) do near(entry.itemID,200);near(entry.net,950) end
    FP.CaptureMail();near(#FP.LedgerDB().entries,50);assert(calls.facts<=2)
end)

test('untracked sale receipts preserve proceeds and names without inventing item costs',function()
    local calls=fixture(1);TEST_MAIL[1].name='Untracked treasure';FP.mailOpen=true;FP.CaptureMail()
    local entry=FP.LedgerDB().entries[1]
    assert(entry.itemName=='Untracked treasure' and entry.itemID==nil and entry.cost==nil and entry.profit==nil)
    near(entry.net,950);near(FP.MailboxGold().total,950);assert(calls.facts<=2)
end)

test('ambiguous tracked names cannot assign a sale to the wrong item',function()
    fixture(1);FACTS[20].name='Test shoulders';FP.mailOpen=true;FP.CaptureMail()
    assert(FP.LedgerDB().entries[1].itemID==nil);near(FP.LedgerDB().entries[1].net,950)
end)

test('attachment scanning handles sparse slots and requests links only for occupied slots',function()
    local calls=fixture();TEST_MAIL={{subject='Gift',items={[9]={itemID=20,quantity=3},[16]={itemID=20,quantity=2}}}}
    local header=GetInboxHeaderInfo
    GetInboxHeaderInfo=function(i)
        local a,b,c,d,e,f,g=header(i);return a,b,c,d,e,f,g,2,false,false,false,true
    end
    FP.mailOpen=true;local snapshot=FP.CaptureMail()
    assert(snapshot.complete);near(snapshot.items[20],5);near(snapshot.transferable[20],5)
    near(calls.slot,16);near(calls.link,2)
    -- GetInboxItem itself obtains two mock item names; binding needs just one additional lookup.
    near(calls.facts,3)
end)

test('ordinary mail text is reused only while the header and mailbox visit match',function()
    local calls=fixture();TEST_MAIL={{subject='Gift',money=100,items={}}}
    TestMailEvent('MAIL_SHOW');near(calls.text,1)
    TestMailEvent('MAIL_INBOX_UPDATE');near(calls.text,1)
    TEST_MAIL[1].money=0;TestMailEvent('PLAYER_MONEY');near(calls.text,2)
    TestMailEvent('MAIL_CLOSED');TestMailEvent('MAIL_SHOW');near(calls.text,3)
end)

test('receipt matching preserves duplicate FIFO order across expiry tolerance buckets',function()
    fixture()
    local records={
        {signature='a',expires=NOW+102},{signature='a',expires=NOW+98},
        {signature='a',expires=NOW+100,removed=true},{signature='a',expires=NOW-1},
        {signature='b',expires=NOW+100},{signature='a',expires=NOW+104},
    }
    local match,used=FP.MailReceiptMatcher(records)
    assert(match('a',NOW+100)==records[1]);assert(match('a',NOW+100)==records[2])
    assert(match('a',NOW+100)==nil);assert(used[1] and used[2] and not used[3])
    assert(match('a',NOW+101)==records[6]);assert(match('b',NOW+100)==records[5])
    records[7]={signature='a',expires=NOW+100};assert(not match('a',NOW+100))
end)

test('receipt lookup reads indexed expiry times instead of walking history per invoice',function()
    fixture();local reads,records=0,{}
    for i=1,10000 do
        local expiry=NOW+100+i
        records[i]=setmetatable({signature='identical'}, {__index=function(_,field)
            if field=='expires' then reads=reads+1;return expiry end
        end})
    end
    local match=FP.MailReceiptMatcher(records);local before=reads
    for i=1,50 do assert(match('identical',NOW+100+i*100)) end
    assert(reads-before<=350,tostring(reads-before)..' indexed expiry reads')
end)

test('ledger and purchase hooks share one capture and reuse a clean completed snapshot',function()
    local calls=fixture(1);FP.mailOpen=true
    AutoLootMailItem=function() end;FP.LedgerHooks();FP.PurchaseHooks();FP.LedgerHooks();FP.PurchaseHooks()
    AutoLootMailItem(1);near(calls.header,1);near(#FP.LedgerDB().entries,1);assert(FP.MailboxPending())
    DrainTestMailbox();local before=calls.header
    AutoLootMailItem(1);near(calls.header,before);near(#FP.LedgerDB().entries,1)
    TEST_MAIL={};TestMailEvent('MAIL_SUCCESS');near(FP.MailboxGold().total,0)
    AutoLootMailItem=originalLoot
end)

test('fast collection on another visit captures new invoices before MAIL_SHOW',function()
    local calls=fixture(1);TestMailEvent('MAIL_SHOW');TestMailEvent('MAIL_CLOSED')
    TEST_MAIL={sale()};TEST_MAIL[1].subject='New sale';TEST_MAIL[1].bid=2000;TEST_MAIL[1].cut=100;TEST_MAIL[1].money=1900
    TakeInboxMoney=function() end;FP.LedgerHooks();FP.PurchaseHooks()
    TakeInboxMoney(1);near(#FP.LedgerDB().entries,2);near(FP.LedgerDB().entries[2].net,1900)
    near(FP.MailboxGold().total,1900);TakeInboxMoney=originalMoney
end)

test('collection detects newly loaded mail before our inbox event handler runs',function()
    fixture(1);TestMailEvent('MAIL_SHOW');TEST_MAIL[2]=sale()
    TakeInboxItem=function() end;FP.LedgerHooks();FP.PurchaseHooks()
    TakeInboxItem(2,1);near(#FP.LedgerDB().entries,2);near(FP.MailboxGold().total,1900)
    TakeInboxItem=originalTake
end)

test('stock reconciliation waits for mailbox movements and never rereads a settled inbox',function()
    local calls=fixture();FP.RecordPurchase(20,3,300,'Test purchase')
    TEST_MAIL={{kind='buyer',subject='Invoice',name='Cured leather',items={{itemID=20,quantity=3}}}}
    FP.InventoryEvent('MAIL_SHOW');FP.ledgerDirtyAt=CLOCK-1;FP.LedgerTick()
    near(calls.header,0);near(FP.LedgerDB().lots[20][1].quantity,3)
    DrainTestMailbox();local before=calls.header
    FP.LedgerTick();near(calls.header,before);near(FP.LedgerDB().lots[20][1].unit,100)
    TEST_INV[0]={{itemID=20,stackCount=3}};TEST_MAIL={}
    FP.InventoryEvent('BAG_UPDATE_DELAYED');FP.ledgerDirtyAt=CLOCK-1;FP.LedgerTick()
    near(FP.LedgerDB().lots[20][1].quantity,3);DrainTestMailbox();FP.LedgerTick()
    near(FP.StockCount(20),3);near(FP.LedgerDB().lots[20][1].quantity,3);near(FP.LedgerDB().lots[20][1].unit,100)
end)

test('mail audit checks cached completeness and queues metadata retries without blocking',function()
    local state,char=MailReconcileFixture();char.purchases={[20]={quantity=6,at=NOW-3600}}
    TEST_MAIL={total=1};TestMailEvent('MAIL_SHOW');CLOCK=CLOCK+2
    local reads,header=0,GetInboxHeaderInfo
    GetInboxHeaderInfo=function(...) reads=reads+1;return header(...) end
    FP.PurchaseTick();near(reads,0);near(state.checks,0);assert(FP.MailboxPending())
    TEST_MAIL={};DrainTestMailbox();CLOCK=CLOCK+1.1;FP.PurchaseTick();near(state.checks,1)
    near(FP.IncomingPurchase(20),6);TestMailEvent('MAIL_INBOX_UPDATE');near(FP.IncomingPurchase(20),0)
    FP.purchaseMailAudit=nil
end)

test('payout matching shares names for repeated auctions and ignores settled receipt history',function()
    fixture();FP.market.soldPayments={};FP.market.payoutMailReceipts={}
    C_AuctionHouse.GetItemKeyInfo=function() return {isCommodity=false} end
    for i=1,50 do
        FP.market.soldPayments[tostring(i)]={order=i,delivered=0,
            auction={auctionID=i,itemKey=key(200,20),quantity=1,buyoutAmount=1000,status=1}}
        FP.market.payoutMailReceipts[i]={name='Test shoulders',order=100+i,remaining=1,quantity=1,gross=1000}
    end
    local count,info=0,C_Item.GetItemInfo
    C_Item.GetItemInfo=function(...) count=count+1;return info(...) end
    FP.MatchDeliveredPayouts();near(count,1)
    for _,payment in pairs(FP.market.soldPayments) do near(payment.delivered,1) end
    count=0;FP.MatchDeliveredPayouts();near(count,0)
end)

test('partial owned-auction data cannot break mailbox payout matching',function()
    local calls=fixture()
    FP.market.payoutMailReceipts={{name='Test shoulders',order=10,remaining=1,quantity=1,gross=1000}}
    FP.market.soldPayments={
        noQuantity={order=1,delivered=0,auction={itemKey=key(200),buyoutAmount=1000,status=1}},
        noItem={order=2,delivered=0,auction={quantity=1,buyoutAmount=1000,status=1}},
        noDelivery={order=3,auction={itemKey=key(200),quantity=1,buyoutAmount=1000,status=1}},
    }
    FP.MatchDeliveredPayouts();near(FP.market.payoutMailReceipts[1].remaining,1);near(calls.facts,0)
end)

C_Item.GetItemInfo,GetInboxText,debugprofilestop=originalInfo,originalText,originalProfile
AutoLootMailItem,TakeInboxItem,TakeInboxMoney=originalLoot,originalTake,originalMoney
FP.mailOpen=false;FP.mailCapture=nil;FP.purchaseMailAudit=nil
