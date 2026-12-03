local previousCheck, previousMail, previousText = CheckInbox, C_Mail, GetInboxText

function MailReconcileFixture()
    ShoppingFlowFixture();FP.purchaseMailAudit=nil
    local state={checks=0,allowed=true}
    CheckInbox=function() state.checks=state.checks+1 end
    C_Mail={CanCheckInbox=function() return state.allowed,5 end}
    GetInboxText=function(i) return nil,nil,nil,nil,TEST_MAIL[i].invoice end
    return state,select(2,FP.InventoryDB())
end

local function advance(seconds) NOW=NOW+seconds;CLOCK=CLOCK+seconds end
local function auditTick()
    FP.PurchaseTick();DrainTestMailbox()
end
local function visit()
    TestMailEvent('MAIL_SHOW');advance(2);FP.PurchaseTick()
end
local function delivered(id,n)
    return {kind='buyer',invoice=true,name=FP.ItemName(id),subject='Auction won',count=n,
        expires=NOW+86400,items={{itemID=id,quantity=n}}}
end

test('a complete server mailbox refresh automatically clears legacy phantom reminders',function()
    local state,char=MailReconcileFixture();char.purchases={[20]={quantity=6,at=NOW-3600}}
    FP.RecordPurchase(20,6,600,'known cost');local ledger=FP.LedgerDB();local entries=#ledger.entries
    near(FP.BuildShoppingList().byID[20].missing,0);visit();near(state.checks,1)
    near(FP.IncomingPurchase(20),6);FP.CaptureMail();near(FP.IncomingPurchase(20),6)
    TestMailEvent('MAIL_INBOX_UPDATE');near(FP.IncomingPurchase(20),0)
    near(FP.BuildShoppingList().byID[20].missing,6);near(FP.db.plan[1001],2)
    near(#ledger.entries,entries);near(ledger.lots[20][1].unit,100);near(ledger.lots[20][1].quantity,6)
end)

test('automatic cleanup protects recent purchases and counts delivered attachments instead',function()
    local state,char=MailReconcileFixture();char.purchases={[30]={quantity=4,at=NOW-3600}}
    FP.ConfirmShoppingPurchase(20,6);visit();TestMailEvent('MAIL_INBOX_UPDATE')
    near(FP.IncomingPurchase(30),0);near(FP.IncomingPurchase(20),6)
    advance(31);FP.PurchaseTick();near(state.checks,1)
    TEST_MAIL={delivered(20,6)};TestMailEvent('MAIL_INBOX_UPDATE')
    near(FP.IncomingPurchase(20),0);near(FP.InventoryAvailability(20).total,6)
end)

test('a purchase made during an inbox check keeps its new reservation',function()
    local state,char=MailReconcileFixture();char.purchases={[20]={quantity=6,at=NOW-3600}}
    visit();FP.ConfirmShoppingPurchase(20,2);TestMailEvent('MAIL_INBOX_UPDATE')
    near(FP.IncomingPurchase(20),8);near(state.checks,1)
end)

test('partial inboxes and loading invoice identities cannot clear pending purchases',function()
    local state,char=MailReconcileFixture();char.purchases={[20]={quantity=6,at=NOW-3600}}
    TEST_MAIL={total=1};visit();near(state.checks,0)
    TEST_MAIL={};advance(1);auditTick();advance(1);auditTick();near(state.checks,1)
    TEST_MAIL={total=1};TestMailEvent('MAIL_INBOX_UPDATE');near(FP.IncomingPurchase(20),6)
    TEST_MAIL={{invoice=true,items={}}};advance(1);auditTick();near(FP.IncomingPurchase(20),6)
    TEST_MAIL[1].kind='seller_temp_invoice';advance(1);auditTick();near(FP.IncomingPurchase(20),0)
end)

test('partly loaded attachment slots do not become a complete mailbox',function()
    local state,char=MailReconcileFixture();char.purchases={[20]={quantity=6,at=NOW-3600}}
    visit();TEST_MAIL={{items={{itemID=30,quantity=1}}}}
    local header=GetInboxHeaderInfo
    GetInboxHeaderInfo=function(i)
        local a,b,c,d,e,f,g=header(i);return a,b,c,d,e,f,g,2
    end
    TestMailEvent('MAIL_INBOX_UPDATE');near(FP.IncomingPurchase(20),6)
    assert(not select(2,FP.InventoryDB()).sources.mail.complete)
    GetInboxHeaderInfo=header;advance(1);auditTick();near(FP.IncomingPurchase(20),0)
end)

test('old duplicated reservations reconcile to actual mail without erasing stored stock',function()
    local state,char=MailReconcileFixture();char.purchases={[20]={quantity=12,at=NOW-3600}}
    char.sources.bank={items={[20]=2},transferable={[20]=2},at=NOW,complete=true}
    local db=FP.InventoryDB();db.characters.Alt={name='Alt',sources={},purchases={[20]={quantity=7,at=NOW-3600}}}
    visit();TEST_MAIL={delivered(20,6)};TestMailEvent('MAIL_INBOX_UPDATE')
    near(FP.IncomingPurchase(20),0);near(FP.InventoryAvailability(20).mail,6)
    near(char.sources.bank.items[20],2);near(db.characters.Alt.purchases[20].quantity,7)
    near(#FP.LedgerDB().entries,0)
end)

test('mail refresh throttling, timeouts and leaving the mailbox preserve reservations',function()
    local state,char=MailReconcileFixture();char.purchases={[20]={quantity=6,at=NOW-3600}}
    state.allowed=false;visit();near(state.checks,0);near(FP.IncomingPurchase(20),6)
    state.allowed=true;advance(5);FP.PurchaseTick();near(state.checks,1)
    advance(16);FP.PurchaseTick();near(FP.IncomingPurchase(20),6)
    TestMailEvent('MAIL_INBOX_UPDATE');near(FP.IncomingPurchase(20),6)
    advance(30);FP.PurchaseTick();near(state.checks,2)
    TestMailEvent('MAIL_CLOSED');TestMailEvent('MAIL_INBOX_UPDATE')
    near(FP.IncomingPurchase(20),6);assert(not FP.purchaseMailAudit)
end)

test('bag gains, login and a missing inbox refresh API cannot guess delivery',function()
    local state,char=MailReconcileFixture();char.purchases={[20]={quantity=6,at=NOW-3600}}
    TEST_INV[0]={{itemID=20,stackCount=6}};events.dispatch(nil,'BAG_UPDATE_DELAYED')
    events.dispatch(nil,'PLAYER_LOGIN');near(FP.IncomingPurchase(20),6)
    CheckInbox=nil;visit();TestMailEvent('MAIL_INBOX_UPDATE');near(FP.IncomingPurchase(20),6)
end)

test('a missing inbox total is not proof that all mail has loaded',function()
    local state,char=MailReconcileFixture();char.purchases={[20]={quantity=6,at=NOW-3600}}
    local count=GetInboxNumItems;GetInboxNumItems=function() return 0,nil end
    visit();near(state.checks,0);near(FP.IncomingPurchase(20),6)
    GetInboxNumItems=count;advance(1);auditTick();advance(1);auditTick();near(state.checks,1)
    GetInboxNumItems=function() return 0,nil end
    TestMailEvent('MAIL_INBOX_UPDATE');near(FP.IncomingPurchase(20),6)
    GetInboxNumItems=count;advance(1);auditTick();near(FP.IncomingPurchase(20),0)
end)

test('recent reservations get a five minute grace and still require a new server refresh',function()
    local state=MailReconcileFixture();FP.ConfirmShoppingPurchase(20,6)
    visit();near(state.checks,0);advance(300);FP.PurchaseTick();near(state.checks,1)
    FP.CaptureMail();near(FP.IncomingPurchase(20),6)
    TestMailEvent('MAIL_INBOX_UPDATE');near(FP.IncomingPurchase(20),0)
end)

test('the mailbox audit belongs to the current character and does not survive a reload',function()
    local state,char=MailReconcileFixture();char.purchases={[20]={quantity=6,at=NOW-3600}}
    visit();ForeverProfitAccountDB=FP.Copy(ForeverProfitAccountDB);FP.Init()
    TestMailEvent('MAIL_INBOX_UPDATE');near(FP.IncomingPurchase(20),6)
    visit();TestMailEvent('MAIL_INBOX_UPDATE');near(FP.IncomingPurchase(20),0)
end)

test('Fine Leather Tunic returns to buying leather after automatic mailbox reconciliation',function()
    MailReconcileFixture();FineLeatherFixture();FP.purchaseMailAudit=nil
    local _,char=FP.InventoryDB();char.purchases={[2318]={quantity=6,at=NOW-3600}}
    TEST_INV[0]={{itemID=783,stackCount=3},{itemID=2320,stackCount=4},{itemID=4289,stackCount=3}}
    FP.CaptureBags();near(FP.BuildShoppingList().byID[2318].missing,0)
    visit();TestMailEvent('MAIL_INBOX_UPDATE')
    local state=FP.WorkflowState();assert(state.stage=='Buy');near(state.itemID,2318);near(state.quantity,6)
end)

CheckInbox,C_Mail,GetInboxText=previousCheck,previousMail,previousText
FP.purchaseMailAudit=nil;FP.mailOpen=false
