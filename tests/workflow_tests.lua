function WorkflowFixture()
    local final, ingredient, craft = ShoppingFlowFixture()
    FP.workflowNotice, FP.workflowNextUpdate = nil, nil
    FP.db.settings.workflowVisible = false
    FP.db.sellIgnored = {}
    FP.db.sellSettings.showIgnored = false
    FP.ahOpen, FP.ahAttached = true, nil; NewAH(); FP.AttachAuctionUI()
    C_AuctionHouse.IsThrottledMessageSystemReady = function() return true end
    C_AuctionHouse.GetItemKeyInfo = function() return {isCommodity=true} end
    C_AuctionHouse.GetItemKeyFromItem = function(location) return key(C_Item.GetItemID(location)) end
    C_AuctionHouse.IsSellItemValid = function() return true end
    C_AuctionHouse.CalculateCommodityDeposit = function(_,_,n) return n*5 end
    C_AuctionHouse.CalculateItemDeposit = function() return 5 end
    C_AuctionHouse.SupportsCopperValues = function() return true end
    C_Item.GetItemLink = function(location) return 'item:'..C_Item.GetItemID(location) end
    AuctionHouseFrame.ItemSellFrame.GetItem = function() return AuctionHouseFrame.prepared end
    AuctionHouseFrame.SetPostItem = function(self,location) self.prepared=location;self:SetDisplayMode(AuctionHouseFrameDisplayMode.ItemSell) end
    return final, ingredient, craft
end

local function stage(name)
    local s=FP.WorkflowState();assert(s.stage==name,'expected '..name..', got '..s.stage..': '..s.message);return s
end

local function inventory(items)
    TEST_INV[0]={}
    for id,n in pairs(items) do TEST_INV[0][#TEST_INV[0]+1]={itemID=id,stackCount=n} end
    FP.CaptureBags()
end

local function finish(id,guid)
    local r=FP.db.recipes[id];local items={}
    for _,item in ipairs(TEST_INV[0]) do items[item.itemID]=item.stackCount end
    events.dispatch(nil,'TRADE_SKILL_CRAFT_BEGIN',id)
    events.dispatch(nil,'UNIT_SPELLCAST_START','player',guid,id)
    for _,input in ipairs(r.reagents) do items[input.itemID]=(items[input.itemID] or 0)-input.quantity end
    items[r.outputID]=(items[r.outputID] or 0)+r.outputCount;inventory(items)
    events.dispatch(nil,'TRADE_SKILL_ITEM_CRAFTED_RESULT',{itemID=r.outputID,quantity=r.outputCount})
    events.dispatch(nil,'UNIT_SPELLCAST_SUCCEEDED','player',guid,id)
    events.dispatch(nil,'BAG_UPDATE_DELAYED')
    CLOCK=CLOCK+1.1;FP.LedgerTick();FP.CraftQueueTick()
end

local function collected(n)
    FP.mailOpen=true
    TEST_MAIL={{kind='buyer',name=FP.ItemName(20),subject='Auction won',player='Seller',bid=n*100,count=n,
        expires=NOW+30*86400,items={{itemID=20,quantity=n}}}}
    FP.CaptureMail();TEST_MAIL={};inventory({[20]=n})
    TestMailEvent('MAIL_SUCCESS');events.dispatch(nil,'BAG_UPDATE_DELAYED')
end

test('guide follows confirmed buy, collection, crafts and AH posts through one plan',function()
    local _,_,craft=WorkflowFixture();local s=stage('Buy');near(s.quantity,6)
    assert(FP.WorkflowAction(s));near(AuctionHouseFrame.CommoditiesBuyFrame.ItemList.quantitySelected,6)
    stage('Buy');near(FP.IncomingPurchase(20),0)
    C_AuctionHouse.ConfirmCommoditiesPurchase(20,2);events.dispatch(nil,'COMMODITY_PURCHASED',20,2)
    near(stage('Buy').quantity,4)
    C_AuctionHouse.ConfirmCommoditiesPurchase(20,4);events.dispatch(nil,'COMMODITY_PURCHASED',20,4)
    stage('Collect');collected(6);s=stage('Craft');assert(FP.WorkflowAction(s));near(#craft.casts,1)
    near(FP.db.plan[1001],2);stage('Craft');finish(1001,'first');near(FP.db.plan[1001],1)
    finish(1001,'second');s=stage('Sell');near(s.output.pending,2);assert(s.action=='prepare')
    assert(FP.WorkflowAction(s));assert(AuctionHouseFrame.prepared);near(stage('Sell').output.pending,2)
    FP.pendingPost={itemID=200,itemKey=key(200),quantity=1,postsRemaining=2,deposit=5,buyout=1000,at=NOW}
    events.dispatch(nil,'AUCTION_HOUSE_AUCTION_CREATED',901);near(stage('Sell').output.pending,1)
    events.dispatch(nil,'AUCTION_HOUSE_AUCTION_CREATED',902);s=stage('Done');near(s.totals.listed,2)
    local sales=0;for _,e in ipairs(FP.LedgerDB().entries) do if e.kind=='sale' then sales=sales+1 end end
    near(sales,0);assert(s.progress:find('sale mail',1,true))
end)

test('guide scans stale inputs and outputs, then accepts confirmed empty results',function()
    WorkflowFixture();NOW=NOW+22000;local s=stage('Scan');near(#s.targets,2)
    assert(FP.WorkflowAction(s));assert(FP.scanner.job.purpose=='workflow');stage('Scan')
    FP.CancelScan();stage('Scan')
    save(200,1000,10);save(20,nil)
    stage('Buy')
end)

test('guide scan waits away from AH and respects fresh manual or vendor prices',function()
    WorkflowFixture();NOW=NOW+22000;FP.ahOpen=false;assert(not stage('Scan').enabled)
    FP.market.overrides[200]={unit=1000,at=NOW};FP.market.vendors[20]={unit=30,at=NOW}
    local s=stage('Buy');assert(s.action=='vendor' and not s.enabled)
    inventory({[20]=6});stage('Craft')
end)

test('guide completes every AH shortage before vendor supplies, including partial buys and reload',function()
    local r=WorkflowFixture();FP.db.plan={[1001]=1}
    r.reagents={{itemID=10,quantity=2},{itemID=20,quantity=1},{itemID=30,quantity=3}}
    FACTS[10]={name='First AH material',sell=1};save(10,100,50)
    FP.market.vendors[20]={unit=1,at=NOW}
    local s=stage('Buy');near(s.itemID,10);assert(s.action=='find')
    FP.ConfirmShoppingPurchase(10,1);near(stage('Buy').itemID,10);near(stage('Buy').quantity,1)
    FP.ConfirmShoppingPurchase(10,1);s=stage('Buy');near(s.itemID,30);assert(s.action=='find')
    ForeverProfitDB=FP.Copy(FP.db);ForeverProfitAccountDB=FP.Copy(ForeverProfitAccountDB);FP.Init()
    near(stage('Buy').itemID,30)
    FP.ConfirmShoppingPurchase(30,3);s=stage('Buy');near(s.itemID,20);assert(s.action=='vendor')
    assert(s.message:find('AH shopping is covered',1,true))
    inventory({[20]=1});stage('Collect')
end)

test('guide rejects stale Find and Craft actions after quantity changes',function()
    WorkflowFixture();local old=stage('Buy');FP.ConfirmShoppingPurchase(20,2)
    assert(not FP.WorkflowAction(old));assert(not AuctionHouseFrame.query)
    collected(6);FP.MatchShoppingPurchase(20,2);inventory({[20]=6})
    old=stage('Craft');FP.ChangePlan(1001,-1);assert(not FP.WorkflowAction(old));assert(not FP.queueCraftRun)
end)

test('prerequisite crafts stay out of the guide selling progress',function()
    local _,_,craft=WorkflowFixture();FP.db.settings.buyOrCraft=true;FP.db.plan={[1001]=1};inventory({[30]=4})
    local s=stage('Craft');assert(s.title:find('ingredient',1,true));assert(FP.WorkflowAction(s))
    finish(1002,'prereq1');finish(1002,'prereq2');near(select(2,FP.WorkflowOutputs()).made,0)
    s=stage('Craft');near(s.recipeID,1001);assert(FP.WorkflowAction(s));finish(1001,'final')
    near(stage('Sell').output.pending,1);near(#craft.casts,2)
end)

test('failed and interrupted craft batches leave unfinished work in the guide',function()
    WorkflowFixture();inventory({[20]=6});assert(FP.WorkflowAction(stage('Craft')))
    finish(1001,'one');events.dispatch(nil,'UNIT_SPELLCAST_INTERRUPTED','player','interrupted',1001)
    local s=stage('Craft');near(s.quantity,1);near(s.totals.pending,1)
    events.dispatch(nil,'UNIT_SPELLCAST_FAILED','player','failed',1001);near(stage('Craft').totals.pending,1)
end)

test('reload resumes purchases in mail, plan quantities and finished outputs',function()
    local r=WorkflowFixture();FP.ConfirmShoppingPurchase(20,6);stage('Collect')
    -- SavedVariables round trip, with transient UI and cast state discarded.
    ForeverProfitDB=FP.Copy(FP.db);ForeverProfitAccountDB=FP.Copy(ForeverProfitAccountDB)
    FP.workflowFrame=nil;FP.Init();stage('Collect');collected(6)
    FP.RecordCraft(r,1);inventory({[20]=3,[200]=1});stage('Craft')
    ForeverProfitDB=FP.Copy(FP.db);ForeverProfitAccountDB=FP.Copy(ForeverProfitAccountDB);FP.Init()
    near(stage('Craft').totals.pending,1);near(FP.db.plan[1001],1)
    FP.RecordCraft(FP.db.recipes[1001],1);inventory({[200]=2})
    ForeverProfitDB=FP.Copy(FP.db);ForeverProfitAccountDB=FP.Copy(ForeverProfitAccountDB);FP.Init()
    near(stage('Sell').output.pending,2)
end)

test('unrelated, extra and prerequisite crafts do not become planned sale outputs',function()
    local r,ingredient=WorkflowFixture();FP.RecordCraft(ingredient,1)
    near(select(2,FP.WorkflowOutputs()).made,0)
    FP.RecordCraft(r,1,nil,true);near(select(2,FP.WorkflowOutputs()).made,0)
    FP.RecordCraft(r,3);near(select(2,FP.WorkflowOutputs()).made,2)
    FP.RecordCraft(r,1);near(select(2,FP.WorkflowOutputs()).made,2)
end)

test('unrelated sales, failed posts and duplicate auction events cannot finish the guide',function()
    local r=WorkflowFixture();FP.RecordCraft(r,2);inventory({[200]=2});stage('Sell')
    FP.pendingPost={itemID=200,quantity=1,deposit=5,at=NOW};events.dispatch(nil,'AUCTION_HOUSE_SHOW_ERROR')
    events.dispatch(nil,'AUCTION_HOUSE_AUCTION_CREATED',10);near(stage('Sell').output.pending,2)
    FP.RecordSale(200,2,100,5,nil,'AH sale invoice');FP.RecordSale(30,2,100,0,nil,'Verified vendor sale')
    FP.RecordAuction(50,{itemID=200,itemKey=key(200,99),quantity=1,deposit=5});near(stage('Sell').output.pending,2)
    FP.RecordAuction(51,{itemID=200,itemKey=key(200),quantity=1,deposit=5});near(stage('Sell').output.pending,1)
    FP.RecordAuction(51,{itemID=200,itemKey=key(200),quantity=1,deposit=5});near(stage('Sell').output.pending,1)
end)

test('verified vendor sales advance the guide only after bags and money confirm',function()
    local r=WorkflowFixture();FP.RecordCraft(r,2);inventory({[200]=2});FP.ahOpen=false
    events.dispatch(nil,'MERCHANT_SHOW');inventory({[200]=1})
    FP.CheckMerchantTransactions();near(stage('Sell').output.pending,2)
    -- Start a fresh transaction after the unverified inventory-only change.
    TEST_MONEY=100000;events.dispatch(nil,'MERCHANT_SHOW');inventory({});TEST_MONEY=100050
    FP.CheckMerchantTransactions();near(stage('Sell').output.pending,1)
    FP.CheckMerchantTransactions();near(stage('Sell').output.pending,1)
end)

test('guide can explicitly keep outputs, remembers the choice, and starts a new plan cleanly',function()
    local r=WorkflowFixture();FP.RecordCraft(r,2);inventory({[200]=2});local s=stage('Sell')
    assert(FP.WorkflowAction(s,true));near(stage('Done').totals.kept,2)
    FP.Init();near(stage('Done').totals.kept,2)
    FP.AddToPlan(1001,1);s=stage('Buy');near(s.totals.kept,0);near(s.planned,1)
end)

test('stale Keep buttons cannot discard another item or an updated quantity',function()
    local r=WorkflowFixture();FP.RecordCraft(r,2);inventory({[200]=2});local old=stage('Sell')
    FP.RecordAuction(4,{itemID=200,quantity=1,deposit=5})
    assert(not FP.WorkflowAction(old,true));near(stage('Sell').output.pending,1)
end)

test('collecting cached bank and alt ingredients never skips to crafting early',function()
    WorkflowFixture();local db,char=FP.InventoryDB()
    char.sources.bank={items={[20]=3},transferable={[20]=3},at=NOW-600,complete=true}
    db.characters.Alt={name='Banker',sources={bags={items={[20]=3},transferable={[20]=3},at=NOW-900,complete=true}}}
    local s=stage('Collect');assert(FP.WorkflowAction(s));assert(FP.toolsFrame.mode=='stock')
    char.sources.bank.items={};db.characters.Alt.sources.bags.items={};inventory({[20]=6});stage('Craft')
end)

test('guide shares assigned progress and directs the player to the correct alt',function()
    local r=WorkflowFixture();FP.db.plan={};local db=FP.AccountPlanning()
    db.characters.Alt={name='Hideworker',at=NOW,professions={[165]={active=true}},recipes={[1001]=FP.Copy(r)}}
    db.plans.Alt={[1001]=1}
    local inv=FP.InventoryDB();inv.characters.Alt={name='Hideworker',sources={bags={items={[20]=3},transferable={[20]=3},at=NOW,complete=true}}}
    local s=stage('Craft');assert(s.title:find('Hideworker',1,true));assert(s.action=='queue')
    UnitGUID=function() return 'Alt' end;FP.db.plan=db.plans.Alt;inventory({[20]=3});FP.RecordCraft(r,1)
    inventory({[200]=1});near(stage('Sell').output.pending,1)
    UnitGUID=function() return 'EconomyPlayer' end;FP.db.plan={};inventory({});s=stage('Sell')
    assert(s.owner=='Alt' and not s.canKeep);near(s.output.pending,1)
end)

test('saved recipes guide shopping first and require live verification only at the craft step',function()
    local recipe,_,craft=WorkflowFixture()
    FP.recipeSession[1001]=nil
    near(stage('Buy').quantity,6);near(FP.db.plan[1001],2)
    inventory({[20]=6})
    assert(stage('Craft').action=='professions')
    assert(not FP.CraftShoppingNext(FP.ShoppingCraftState()));near(#craft.casts,0)
    assert(not FP.RecordCraft(recipe,1));near(FP.db.plan[1001],2)
    FP.recipeSession[1001]=true
    assert(stage('Craft').action=='craft')
end)

test('guide can be reopened from AH profession and its command and stays visible on native Buy',function()
    WorkflowFixture();FP.ShowWindow('shopping');Click(AuctionHouseFrame.ForeverProfitShopping.guide)
    local f=FP.workflowFrame;assert(f:IsShown());Click(f.primary);assert(f:IsShown())
    assert(AuctionHouseFrame.displayMode==AuctionHouseFrameDisplayMode.CommoditiesBuy)
    Click(f.close);assert(not f:IsShown() and FP.db.settings.workflowVisible==false)
    FP.WorkflowTick();assert(not f:IsShown())
    FP.ShowTools('queue');assert(not FP.frame.guide);SlashCmdList.FOREVERPROFIT('next');assert(f:IsShown())
    NewProfessionUI({{recipeID=1001,name='Test shoulders',learned=true}});FP.AttachProfessionUI()
    Click(f.close);Click(FP.nativeProfessionPage.ForeverProfitDetails.guide);assert(f:IsShown())
end)

test('guide shows incoming-only purchases in the exact material location view',function()
    WorkflowFixture();FP.ConfirmShoppingPurchase(20,6);assert(FP.WorkflowAction(stage('Collect')))
    local f=FP.toolsFrame;near(#f.data,1);near(f.data[1].itemID,20);near(f.data[1].stock.incoming,6)
    assert(f.details.text:find('incoming',1,true) or f.details.text:find('purchase',1,true))
    assert(f.search.text==FP.ItemName(20));near(tonumber(f.rows[1].b.text),6);near(tonumber(f.rows[1].c.text),6)
end)

test('guide can keep outputs away from AH even when their selling prices have expired',function()
    local r=WorkflowFixture();FP.RecordCraft(r,2);inventory({[200]=2});NOW=NOW+22000;FP.ahOpen=false
    local s=stage('Scan');assert(s.canKeep and not s.enabled);assert(FP.WorkflowAction(s,true));stage('Done')
end)

test('bound outputs and unknown deposit advice never bypass a selling comparison',function()
    local r=WorkflowFixture();FP.RecordCraft(r,2);inventory({[200]=2});FACTS[200].bind=1;FACTS[200].sell=0
    local s=stage('Sell');assert(s.title=='Keep or use this output' and s.canKeep)
    FACTS[200].bind=0;FACTS[200].sell=50;C_AuctionHouse.CalculateCommodityDeposit=nil;C_AuctionHouse.CalculateItemDeposit=nil
    s=stage('Sell');assert(s.action=='selling' and s.title:find('Check fees',1,true))
    assert(FP.WorkflowAction(s));assert(AuctionHouseFrame.displayMode==FP.sellingMode);assert(not AuctionHouseFrame.prepared)
    near(stage('Sell').output.pending,2)
end)

test('guide opens native shopping search while busy without counting an unconfirmed purchase',function()
    WorkflowFixture();C_AuctionHouse.IsThrottledMessageSystemReady=function() return false end
    assert(FP.WorkflowAction(stage('Buy')));assert(AuctionHouseFrame.selection);stage('Buy')
end)

test('guide persists visibility and dragged position and blocks actions in combat',function()
    WorkflowFixture();FP.ShowWorkflow();local f=FP.workflowFrame
    f:ClearAllPoints();f:SetPoint('BOTTOMLEFT',UIParent,'BOTTOMLEFT',120,70);f:GetScript('OnDragStop')(f)
    near(FP.db.workflowPosition.x,120);near(FP.db.workflowPosition.y,70)
    FP.workflowFrame=nil;FP.Init();FP.RefreshWorkflowUI();f=FP.workflowFrame
    local point,_,relative,x,y=f:GetPoint(1);assert(point=='BOTTOMLEFT' and relative=='BOTTOMLEFT');near(x,120);near(y,70)
    local old=InCombatLockdown;InCombatLockdown=function() return true end
    FP.RefreshWorkflowUI();assert(not f.primary.enabled);assert(not FP.WorkflowAction(f.state));assert(not AuctionHouseFrame.query)
    InCombatLockdown=old;Click(f.close);FP.Init();FP.RefreshWorkflowUI();assert(not f:IsShown())
end)

function FineLeatherFixture()
    WorkflowFixture();FP.db.settings.buyOrCraft=true
    TestRecipes({
        [3761]={id=3761,name='Fine Leather Tunic',professionID=165,outputID=4243,outputCount=1,
            reagents={{itemID=2318,quantity=6},{itemID=2320,quantity=4},{itemID=4231,quantity=3}}},
        [3816]={id=3816,name='Cured Light Hide',professionID=165,outputID=4231,outputCount=1,
            reagents={{itemID=783,quantity=1},{itemID=4289,quantity=1}}},
        [2881]={id=2881,name='Light Leather',professionID=165,outputID=2318,outputCount=1,
            reagents={{itemID=2934,quantity=3}}},
    })
    FP.db.plan={[3761]=1};FP.sourceIndex=nil
    for id,name in pairs({[2318]='Light Leather',[2320]='Coarse Thread',[4231]='Cured Light Hide',
        [783]='Light Hide',[4289]='Salt',[2934]='Ruined Leather Scraps',[4243]='Fine Leather Tunic'}) do FACTS[id]={name=name,sell=1} end
    save(2318,100,100);save(2934,50,100);save(783,150,100);save(4231,1000,100);save(4243,5000,100)
    FP.market.vendors[2320]={unit=10,at=NOW};FP.market.vendors[4289]={unit=10,at=NOW}
end

test('Fine Leather Tunic buys both AH ingredients before vendors and repeats cleanly after collection and crafts',function()
    FineLeatherFixture();near(stage('Buy').itemID,783)
    C_AuctionHouse.StartCommoditiesPurchase(783,3);C_AuctionHouse.ConfirmCommoditiesPurchase(783,3)
    events.dispatch(nil,'COMMODITY_PURCHASED',783,3)
    near(stage('Buy').itemID,2318);near(stage('Buy').quantity,6)
    C_AuctionHouse.StartCommoditiesPurchase(2318,6);C_AuctionHouse.ConfirmCommoditiesPurchase(2318,6)
    events.dispatch(nil,'COMMODITY_PURCHASED',2318,6);assert(stage('Buy').action~='find')
    inventory({[2320]=4,[4289]=3});stage('Collect');FP.mailOpen=true
    TEST_MAIL={{kind='buyer',subject='Auction won',items={{itemID=783,quantity=3}},bid=450},
        {kind='buyer',subject='Auction won',items={{itemID=2318,quantity=6}}}}
    FP.CaptureMail();near(FP.IncomingPurchase(2318),0)
    TEST_MAIL={};inventory({[783]=3,[2318]=6,[2320]=4,[4289]=3});TestMailEvent('MAIL_SUCCESS')
    near(stage('Craft').recipeID,3816)
    finish(3816,'hide1');finish(3816,'hide2');finish(3816,'hide3');near(stage('Craft').recipeID,3761)
    finish(3761,'tunic');stage('Sell')
    FP.AddToPlan(3761,1);near(stage('Buy').itemID,783)
    FP.ConfirmShoppingPurchase(783,3);near(stage('Buy').itemID,2318);near(stage('Buy').quantity,6)
end)

test('Stock recovery removes an old leather reminder and returns Next step to buying the missing leather',function()
    FineLeatherFixture();FP.ConfirmShoppingPurchase(783,3);FP.ConfirmShoppingPurchase(2318,6)
    inventory({[2320]=4,[4289]=3});stage('Collect')
    FP.ShowTools('stock');local f=FP.toolsFrame;f.search:SetText('Light Leather');Click(f.rows[1])
    near(f.data[f.selected].itemID,2318);assert(f.clearIncoming:IsVisible())
    Click(f.clearIncoming);near(FP.IncomingPurchase(2318),0);near(FP.IncomingPurchase(783),3)
    near(stage('Buy').itemID,2318);near(stage('Buy').quantity,6);assert(not f.clearIncoming:IsVisible())
end)

FP.queueCraftRun,FP.queueCraftOpen,FP.workflowNotice=nil,nil,nil
FP.db.settings.workflowVisible=false;FP.db.workflowPosition=nil
if FP.workflowFrame then FP.workflowFrame:Hide() end
