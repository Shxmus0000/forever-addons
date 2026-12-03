local originalMoneyText = GetInboxText

function MailboxGoldFixture()
    EconomyFixture();GetInboxText=function() return nil,nil,nil,nil,false end
    local inbox={count=GetInboxNumItems,header=GetInboxHeaderInfo,item=GetInboxItem,link=GetInboxItemLink,invoice=GetInboxInvoiceInfo}
    local f=PayoutFixture()
    GetInboxNumItems,GetInboxHeaderInfo,GetInboxItem,GetInboxItemLink,GetInboxInvoiceInfo=
        inbox.count,inbox.header,inbox.item,inbox.link,inbox.invoice
    FP.mailOpen=true;TEST_MAIL={}
    return f
end

local function sale(quantity,gross,cash)
    return {kind='seller',name='Crafted Belt',subject='Auction successful: Crafted Belt',count=quantity,
        bid=gross,cut=gross*.05,deposit=0,money=cash,expires=NOW+86400,items={}}
end

test('mailbox gold starts unknown and includes only collectible money, never delayed invoices or COD',function()
    local f=MailboxGoldFixture();assert(not FP.MailboxGold().known)
    assert(FP.MailboxGoldText():find('visit mailbox',1,true))
    TEST_MAIL={sale(1,400,380),{subject='Gift',money=500,items={}},
        {kind='seller_temp_invoice',money=9999,items={}},{money=900,cod=100,items={}}}
    TestMailEvent('MAIL_INBOX_UPDATE');local gold=FP.MailboxGold()
    near(gold.total,880);assert(not gold.partial);FP.RefreshSellingUI()
    assert(f.mailboxTotal.text:find(FP.Money(880),1,true))
end)

test('a delivered payment leaves the on-way total even if its old timer still runs',function()
    MailboxGoldFixture();near(FP.SoldPayoutTotal(true).total,760)
    TEST_MAIL={sale(1,400,380)};TestMailEvent('MAIL_INBOX_UPDATE')
    near(FP.MailboxGold().total,380);near(FP.SoldPayoutTotal(true).total,380)
    assert(FP.AuctionPayout(OWNED[2]).state=='delivered')
    FP.CaptureMail();FP.CaptureMail();near(FP.SoldPayoutTotal(true).total,380)
    TEST_MAIL={};TestMailEvent('MAIL_SUCCESS')
    near(FP.MailboxGold().total,0);near(FP.SoldPayoutTotal(true).total,380)
end)

test('elapsed or unknown timers require a mailbox check and do not invent collectible gold',function()
    MailboxGoldFixture();NOW=NOW+1501;CLOCK=CLOCK+1501
    local total=FP.SoldPayoutTotal(true);near(total.total,0);near(total.needCheck,2)
    assert(not FP.MailboxGold().known);assert(FP.PayoutTotalText(total):find('check mail',1,true))
    TEST_MAIL={};TestMailEvent('MAIL_INBOX_UPDATE');near(FP.MailboxGold().total,0)
end)

test('identical sale mails and repeated captures allocate deliveries once each',function()
    MailboxGoldFixture();TEST_MAIL={sale(1,400,380),sale(1,400,380)}
    TestMailEvent('MAIL_INBOX_UPDATE');near(FP.MailboxGold().total,760);near(FP.SoldPayoutTotal(true).total,0)
    FP.CaptureMail();near(#FP.market.payoutMailReceipts,2)
    TEST_MAIL[1].money=0;TestMailEvent('PLAYER_MONEY');near(FP.MailboxGold().total,380)
    near(#FP.market.payoutMailReceipts,2)
end)

test('merged and partial commodity invoices reduce only their delivered quantity',function()
    MailboxGoldFixture();FP.RecordAuction(800,{itemID=101,itemKey=key(101),quantity=12,buyout=480,deposit=24,commodity=true})
    OWNED={{auctionID=800,itemKey=key(101),quantity=8,buyoutAmount=40,status=1,timeLeftSeconds=900}}
    events.dispatch(nil,'OWNED_AUCTIONS_UPDATED');near(FP.SoldPayoutTotal(true).total,320)
    TEST_MAIL={{kind='seller',name='Light Leather',subject='Auction successful',count=4,bid=160,cut=8,
        deposit=8,money=160,expires=NOW+86400,items={}}}
    TestMailEvent('MAIL_INBOX_UPDATE');near(FP.MailboxGold().total,160);near(FP.SoldPayoutTotal(true).total,160)
    TEST_MAIL[2]=FP.Copy(TEST_MAIL[1]);TestMailEvent('MAIL_INBOX_UPDATE')
    near(FP.MailboxGold().total,320);near(FP.SoldPayoutTotal(true).total,0)
end)

test('cash cache survives reload, expires with mail and stays separate for each character',function()
    MailboxGoldFixture();TEST_MAIL={{money=500,expires=NOW+30,items={}}};FP.CaptureMail()
    ForeverProfitAccountDB=FP.Copy(ForeverProfitAccountDB);FP.Init();FP.mailOpen=false
    near(FP.MailboxGold().total,500);assert(FP.MailboxGoldText():find('checked',1,true))
    local oldGuid=UnitGUID;UnitGUID=function() return 'DifferentAlt' end;assert(not FP.MailboxGold().known);UnitGUID=oldGuid
    NOW=NOW+31;near(FP.MailboxGold().total,0)
end)

test('partial inboxes show a lower bound and loading invoice prices do not consume another sale',function()
    MailboxGoldFixture();TEST_MAIL={sale(1,400,380),total=2};FP.CaptureMail()
    near(FP.MailboxGold().total,380);assert(FP.MailboxGold().partial)
    TEST_MAIL.total=1;TEST_MAIL[1].bid=nil;TestMailEvent('MAIL_INBOX_UPDATE')
    TEST_MAIL[1].bid=400;TestMailEvent('MAIL_INBOX_UPDATE')
    near(#FP.market.payoutMailReceipts,1);near(FP.SoldPayoutTotal(true).total,380)
end)

test('delivered quantities and collectible gold survive reload without resurrecting a pending payout',function()
    MailboxGoldFixture();TEST_MAIL={sale(1,400,380)};TestMailEvent('MAIL_INBOX_UPDATE')
    ForeverProfitDB=FP.Copy(FP.db);ForeverProfitAccountDB=FP.Copy(ForeverProfitAccountDB);FP.Init()
    near(FP.MailboxGold().total,380);near(FP.SoldPayoutTotal(true).total,380)
    TEST_MAIL={};TestMailEvent('MAIL_SUCCESS')
    ForeverProfitDB=FP.Copy(FP.db);ForeverProfitAccountDB=FP.Copy(ForeverProfitAccountDB);FP.Init()
    near(FP.MailboxGold().total,0);near(FP.SoldPayoutTotal(true).total,380)
end)

test('loading old invoices cannot consume a newer sale even within the same clock second',function()
    MailboxGoldFixture();OWNED={};events.dispatch(nil,'OWNED_AUCTIONS_UPDATED')
    TEST_MAIL={sale(1,400,380)};TEST_MAIL[1].bid=nil;FP.CaptureMail()
    OWNED={{auctionID=999,itemKey=key(100,20),quantity=1,buyoutAmount=400,status=1,timeLeftSeconds=300}}
    events.dispatch(nil,'OWNED_AUCTIONS_UPDATED')
    TEST_MAIL[1].bid=400;TestMailEvent('MAIL_INBOX_UPDATE')
    near(FP.MailboxGold().total,380);near(FP.SoldPayoutTotal(true).total,380)
end)

test('old invoices cannot mark a newly observed sale as already delivered',function()
    MailboxGoldFixture();OWNED={};events.dispatch(nil,'OWNED_AUCTIONS_UPDATED')
    TEST_MAIL={sale(1,400,380)};TestMailEvent('MAIL_INBOX_UPDATE')
    NOW=NOW+60;CLOCK=CLOCK+60
    OWNED={{auctionID=999,itemKey=key(100,20),quantity=1,buyoutAmount=400,status=1,timeLeftSeconds=300}}
    events.dispatch(nil,'OWNED_AUCTIONS_UPDATED');near(FP.SoldPayoutTotal(true).total,380)
end)

GetInboxText=originalMoneyText;FP.mailOpen=false
