local originalServerTime = GetServerTime

function PayoutFixture()
    SellingFixture();FP.nextPayoutDraw=nil
    GetServerTime=function() return NOW end
    FP.market.payouts={};FP.listed.ownedReady=true
    FP.market.soldPayments,FP.market.payoutMailReceipts={},{}
    NewAH();FP.ahAttached=nil;FP.AttachAuctionUI()
    AuctionHouseFrame.ItemSellFrame.GetItem=function() return {} end
    C_AuctionHouse.HasFullOwnedAuctionResults=function() return true end
    C_AuctionHouse.GetTimeLeftBandInfo=function(band)
        if band==0 then return 0,1800 elseif band==1 then return 1800,7200 end
    end
    C_AuctionHouse.CanCancelAuction=function() return true end
    C_AuctionHouse.GetCancelCost=function() return 0 end
    C_AuctionHouse.GetItemKeyInfo=function(k) return {isCommodity=k.itemID==101} end
    OWNED={
        {auctionID=701,itemKey=key(100,20),quantity=1,buyoutAmount=400,status=1,timeLeftSeconds=1500},
        {auctionID=702,itemKey=key(100,20),quantity=1,buyoutAmount=400,status=1,timeLeftSeconds=600},
        {auctionID=703,itemKey=key(101),quantity=12,buyoutAmount=480,status=0,timeLeftSeconds=3600},
    }
    events.dispatch(nil,'OWNED_AUCTIONS_UPDATED')
    FP.ShowSellingTools('listed')
    return AuctionHouseFrame.ForeverProfitSelling
end

local function advance(seconds) NOW=NOW+seconds;CLOCK=CLOCK+seconds end
local function countRecords() local n=0;for _ in pairs(FP.market.payouts) do n=n+1 end;return n end

test('each sold auction has its own timer even for identical items and prices',function()
    PayoutFixture();near(FP.AuctionPayout(OWNED[1]).remaining,1500);near(FP.AuctionPayout(OWNED[2]).remaining,600)
    assert(not FP.AuctionPayout(OWNED[3]));near(countRecords(),2)
    advance(61);near(FP.AuctionPayout(OWNED[1]).remaining,1439);near(FP.AuctionPayout(OWNED[2]).remaining,539)
end)

test('payout reads use the same seconds and band bounds as the native auction row',function()
    PayoutFixture()
    near(AuctionHouseTableCellTimeLeftMixin.GetTimeLeftSeconds({rowData=OWNED[1]}),1500)
    OWNED[1].timeLeftSeconds=nil;OWNED[1].timeLeft=1;FP.market.payouts={}
    near(AuctionHouseTableCellTimeLeftMixin.GetTimeLeftSeconds({rowData=OWNED[1]}),7200)
    local p=FP.AuctionPayout(OWNED[1]);near(p.minimum,1800);near(p.remaining,7200);assert(p.source=='band')
end)

test('redraws and duplicate auction events cannot restart a payout countdown',function()
    PayoutFixture();advance(120)
    for _=1,4 do FP.RefreshSellingUI();FP.ObserveAuctionPayouts() end
    near(FP.AuctionPayout(OWNED[1]).remaining,1380)
    events.dispatch(nil,'OWNED_AUCTIONS_UPDATED');near(FP.AuctionPayout(OWNED[1]).remaining,1380)
end)

test('new client timing corrects the countdown at the owned-auction update',function()
    PayoutFixture();advance(60);OWNED[1].timeLeftSeconds=1000
    events.dispatch(nil,'OWNED_AUCTIONS_UPDATED');near(FP.AuctionPayout(OWNED[1]).remaining,1000)
    advance(10);near(FP.AuctionPayout(OWNED[1]).remaining,990)
end)

test('payout timers survive reload and elapsed time offline without assuming a sale time',function()
    PayoutFixture();local due=FP.AuctionPayout(OWNED[1]).due
    ForeverProfitDB=FP.Copy(FP.db);advance(180);CLOCK=5;FP.Init()
    local p=FP.AuctionPayout(OWNED[1]);near(p.due,due);near(p.remaining,1320)
end)

test('a sold item first seen after login uses client remaining time, not a fixed hour',function()
    PayoutFixture();FP.market.payouts={};OWNED[1].timeLeftSeconds=73
    near(FP.AuctionPayout(OWNED[1]).remaining,73);assert(FP.AuctionPayout(OWNED[1]).short=='1m 13s')
end)

test('zero and elapsed timers say check mailbox without recording income',function()
    PayoutFixture();local ledger=FP.LedgerDB();local before=#ledger.entries
    OWNED[1].timeLeftSeconds=0;events.dispatch(nil,'OWNED_AUCTIONS_UPDATED')
    local p=FP.AuctionPayout(OWNED[1]);assert(p.state=='due' and p.short=='Check mailbox')
    advance(601);p=FP.AuctionPayout(OWNED[2]);near(p.remaining,0);assert(p.state=='due')
    assert(FP.PayoutDetails(OWNED[2],p):find('not confirmed',1,true));near(#ledger.entries,before)
end)

test('unknown, negative, NaN and infinite timing never become an invented delivery deadline',function()
    PayoutFixture();FP.market.payouts={}
    for _,v in ipairs({-1,0/0,math.huge}) do
        OWNED[1].timeLeftSeconds=v;assert(FP.AuctionPayout(OWNED[1]).state=='unknown')
    end
    OWNED[1].timeLeftSeconds=nil;OWNED[1].timeLeft=99
    assert(FP.AuctionPayout(OWNED[1]).short=='Time unavailable')
    near(countRecords(),0)
end)

test('coarse timing displays an approximate window and is never presented as exact seconds',function()
    PayoutFixture();FP.market.payouts={};OWNED[1].timeLeftSeconds=nil;OWNED[1].timeLeft=0
    local p=FP.AuctionPayout(OWNED[1]);assert(p.source=='band' and p.short:find('Within ~',1,true))
    assert(FP.PayoutDetails(OWNED[1],p):find('Approximate window',1,true))
    advance(120);p=FP.AuctionPayout(OWNED[1]);near(p.minimum,0);near(p.remaining,1680)
    OWNED[1].timeLeftSeconds=100;events.dispatch(nil,'OWNED_AUCTIONS_UPDATED')
    p=FP.AuctionPayout(OWNED[1]);assert(p.source=='client');near(p.remaining,100)
end)

test('a refreshing or incomplete client record keeps prior timing labelled cached',function()
    PayoutFixture();advance(90);FP.listed.ownedReady=false
    local p=FP.AuctionPayout(OWNED[1]);assert(p.cached);near(p.remaining,1410)
    assert(FP.PayoutDetails(OWNED[1],p):find('Cached timing',1,true))
    FP.listed.ownedReady=true;OWNED[1].timeLeftSeconds=nil
    p=FP.AuctionPayout(OWNED[1]);assert(p.cached);near(p.remaining,1410)
    FP.market.payouts={};FP.listed.ownedReady=false
    assert(FP.AuctionPayout(OWNED[2]).state=='unknown')
end)

test('server time anchors countdowns and a backwards clock never claims a delivery',function()
    PayoutFixture();local server=NOW;GetServerTime=function() return server end
    NOW=NOW+600;near(FP.AuctionPayout(OWNED[1]).remaining,1500)
    server=server-1;assert(FP.AuctionPayout(OWNED[1]).state=='unknown')
    GetServerTime=nil;FP.market.payouts={};near(FP.AuctionPayout(OWNED[1]).remaining,1500)
end)

test('partial commodity sales and the remaining active auction have separate displays',function()
    local f=PayoutFixture()
    OWNED={
        {auctionID=800,itemKey=key(101),quantity=8,buyoutAmount=40,status=0,timeLeftSeconds=43200},
        {auctionID=800,itemKey=key(101),quantity=4,buyoutAmount=40,status=1,timeLeftSeconds=300},
    }
    events.dispatch(nil,'OWNED_AUCTIONS_UPDATED');FP.RefreshSellingUI()
    assert(f.rows[1].identity~=f.rows[2].identity)
    Click(f.rows[2]);assert(f.current.payout);near(f.current.auction.quantity,4)
    assert(not f.primary.enabled and not f.secondary.enabled)
    Click(f.rows[1]);assert(not f.current.payout);near(f.current.auction.quantity,8)
    assert(f.primary.enabled)
end)

test('same auction ID with different sold quantities or item variants cannot reuse a timer',function()
    PayoutFixture();local auction=FP.Copy(OWNED[1]);auction.quantity=2;auction.timeLeftSeconds=400
    near(FP.AuctionPayout(auction).remaining,400);near(FP.AuctionPayout(OWNED[1]).remaining,1500)
    auction.itemKey=key(100,20,7);auction.timeLeftSeconds=200
    near(FP.AuctionPayout(auction).remaining,200);near(countRecords(),4)
end)

test('sold-only filter displays soonest payouts first and preserves separate bag preferences',function()
    local f=PayoutFixture();FP.db.sellSettings.showIgnored=true
    f.showIgnored:SetChecked(true);Click(f.showIgnored)
    assert(FP.db.sellSettings.payoutsOnly and FP.db.sellSettings.showIgnored)
    assert(f.ignoredLabel.text=='Sold payouts only');near(f.current.auction.auctionID,702)
    assert(f.rows[1].value.text=='10m 00s' and f.rows[2].value.text=='25m 00s')
    assert(not f.rows[3]:IsShown());assert(f.column.text=='PRICE / PAYOUT')
    FP.ShowSellingTools('inventory');assert(f.ignoredLabel.text=='Show ignored items');assert(f.showIgnored:GetChecked())
    FP.ShowSellingTools('listed');assert(f.showIgnored:GetChecked());near(f.current.auction.auctionID,702)
end)

test('payout details replace cancellation and competition advice on a sold listing',function()
    local f=PayoutFixture();f.selected=FP.PayoutIdentity(OWNED[1]);FP.RefreshSellingUI()
    assert(f.details.text:find('Money arrives in: 25m 00s',1,true))
    assert(f.details.text:find('Expected around:',1,true));assert(f.details.text:find('local time',1,true))
    assert(not f.details.text:find('Cancellation',1,true));assert(not f.details.text:find('competitor',1,true))
    assert(f.primary.text=='Sold' and not f.primary.enabled)
    assert(f.secondary.text=='Collect at mailbox' and not f.secondary.enabled)
end)

test('empty sold-only results stay empty and correctly clamp pagination',function()
    local f=PayoutFixture();FP.db.sellSettings.payoutsOnly=true;f.page=20
    OWNED={OWNED[3]};events.dispatch(nil,'OWNED_AUCTIONS_UPDATED');FP.RefreshSellingUI()
    near(f.page,1);assert(not f.current);assert(not f.rows[1]:IsShown())
    assert(not f.primary.enabled and not f.secondary.enabled);near(countRecords(),0)
end)

test('partial owned lists do not erase cached payout timing but complete lists retire absent rows',function()
    PayoutFixture();OWNED={OWNED[1]};C_AuctionHouse.HasFullOwnedAuctionResults=function() return false end
    events.dispatch(nil,'OWNED_AUCTIONS_UPDATED');near(countRecords(),2)
    C_AuctionHouse.HasFullOwnedAuctionResults=function() return true end
    events.dispatch(nil,'OWNED_AUCTIONS_UPDATED');near(countRecords(),1)
end)

test('one-second payout redraws do not query, post, cancel or collect gold',function()
    local f=PayoutFixture();FP.db.sellSettings.payoutsOnly=true;FP.RefreshSellingUI()
    local draws=0;local refresh=FP.RefreshPayoutClocks
    FP.RefreshPayoutClocks=function() draws=draws+1;refresh() end
    local function forbidden() error('countdown must only redraw') end
    C_AuctionHouse.QueryOwnedAuctions=forbidden;C_AuctionHouse.SendSearchQuery=forbidden
    C_AuctionHouse.CancelAuction=forbidden;C_AuctionHouse.PostCommodity=forbidden
    local oldTake=TakeInboxMoney;TakeInboxMoney=forbidden
    FP.PayoutTick();near(draws,1);advance(0.5);FP.PayoutTick();near(draws,1)
    advance(0.5);FP.PayoutTick();near(draws,2);assert(f.rows[1].value.text=='9m 59s')
    FP.ahOpen=false;advance(1);FP.PayoutTick();near(draws,2)
    TakeInboxMoney=oldTake;FP.RefreshPayoutClocks=refresh
end)

test('payout deadlines are isolated from another character market cache',function()
    PayoutFixture();local originalMarket=FP.market
    FP.market={};OWNED[1].timeLeftSeconds=nil;assert(FP.AuctionPayout(OWNED[1]).state=='unknown')
    FP.market=originalMarket;near(FP.AuctionPayout(OWNED[1]).remaining,1500)
end)

test('obsolete payout cache entries are bounded without inventing completed sales',function()
    PayoutFixture();local ledger=FP.LedgerDB();local count=#ledger.entries
    OWNED={};C_AuctionHouse.HasFullOwnedAuctionResults=function() return false end
    advance(8*86400);FP.ObserveAuctionPayouts();near(countRecords(),0);near(#ledger.entries,count)
end)

test('incoming total includes every sold auction after cut and recorded deposit refunds',function()
    PayoutFixture()
    for _,id in ipairs({701,702}) do
        FP.RecordAuction(id,{itemID=100,itemKey=key(100,20),quantity=1,buyout=400,deposit=20,commodity=false})
    end
    local before=#FP.LedgerDB().entries;local total=FP.SoldPayoutTotal()
    near(total.count,2);near(total.total,800);near(total.unknown,0);near(total.missingRefunds,0)
    local amount=FP.AuctionPayoutAmount(OWNED[1]);near(amount.gross,400);near(amount.cut,20);near(amount.refund,20)
    FP.RefreshSellingUI();near(#FP.LedgerDB().entries,before)
    assert(FP.PayoutDetails(OWNED[1]):find('Expected payout: ~',1,true))
end)

test('unrecorded refunds and unknown sale prices remain explicit in the incoming total',function()
    PayoutFixture();local total=FP.SoldPayoutTotal();near(total.total,760);near(total.missingRefunds,2)
    assert(FP.PayoutTotalText(total):find('+ refunds',1,true))
    OWNED[1].buyoutAmount=nil;total=FP.SoldPayoutTotal();near(total.total,380);near(total.unknown,1)
    assert(FP.PayoutTotalText(total):find('1 unpriced',1,true))
    assert(FP.PayoutDetails(OWNED[1]):find('Not included',1,true))
end)

test('winning bids and whole item stacks are not replaced by buyout or multiplied twice',function()
    PayoutFixture();OWNED[1].bidAmount=200
    near(FP.AuctionPayoutAmount(OWNED[1]).total,190)
    OWNED[1].quantity=3;OWNED[1].bidAmount=nil;OWNED[1].buyoutAmount=600
    near(FP.AuctionPayoutAmount(OWNED[1]).gross,600);near(FP.AuctionPayoutAmount(OWNED[1]).total,570)
end)

test('partial commodity payouts use recorded units and only their share of the deposit',function()
    PayoutFixture();FP.RecordAuction(800,{itemID=101,itemKey=key(101),quantity=12,buyout=480,deposit=24,commodity=true})
    OWNED={{auctionID=800,itemKey=key(101),quantity=4,buyoutAmount=40,status=1},
        {auctionID=800,itemKey=key(101),quantity=8,buyoutAmount=40,status=0}}
    for _,price in ipairs({40,160,480}) do
        OWNED[1].buyoutAmount=price;local amount=FP.AuctionPayoutAmount(OWNED[1])
        near(amount.gross,160);near(amount.refund,8);near(amount.total,160);near(FP.SoldPayoutTotal().total,160)
    end
    OWNED[1].quantity=1;local amount=FP.AuctionPayoutAmount(OWNED[1]);near(amount.gross,40);near(amount.refund,2)
    OWNED[1].buyoutAmount=999;assert(not FP.AuctionPayoutAmount(OWNED[1]).total)
end)

test('commodity price units require posting or owned search evidence',function()
    PayoutFixture();OWNED={{auctionID=800,itemKey=key(101),quantity=4,buyoutAmount=40,status=1}}
    near(FP.SoldPayoutTotal().unknown,1)
    FP.RecordCompetition(key(101),true,{{own=true,auctionID=800,unit=40,quantity=12}})
    near(FP.AuctionPayoutAmount(OWNED[1]).gross,160);near(FP.SoldPayoutTotal().total,152)
    near(FP.SoldPayoutTotal().missingRefunds,1)
end)

test('payouts never borrow deposits from a different item variant or an observed-only listing',function()
    PayoutFixture();local db=FP.LedgerDB()
    db.auctions[701]={itemID=100,itemKey=key(100,20,7),quantity=1,deposit=20,commodity=false}
    assert(FP.AuctionPayoutAmount(OWNED[1]).refund==nil)
    db.auctions[701].itemKey=key(100,20);db.auctions[701].observed=true
    assert(FP.AuctionPayoutAmount(OWNED[1]).refund==nil)
end)

test('incoming total is independent of pagination, sold-only filters and ignored bag items',function()
    local f=PayoutFixture();OWNED={}
    for i=1,17 do OWNED[i]={auctionID=700+i,itemKey=key(100,20),quantity=1,buyoutAmount=400,status=1,timeLeftSeconds=60*i} end
    OWNED[18]={auctionID=900,itemKey=key(100,20),quantity=1,buyoutAmount=50000,status=0}
    events.dispatch(nil,'OWNED_AUCTIONS_UPDATED');f.page=2;FP.RefreshSellingUI()
    near(FP.SoldPayoutTotal().total,17*380);local label=f.payoutTotal.text
    f.showIgnored:SetChecked(true);Click(f.showIgnored);assert(f.payoutTotal.text==label)
    FP.db.sellSettings.showIgnored=true;FP.ShowSellingTools('inventory');assert(f.payoutTotal.text==label)
end)

test('refreshed sold lists reduce the total and partial or cached totals are labelled',function()
    PayoutFixture();local before=#FP.LedgerDB().entries
    OWNED={OWNED[2]};events.dispatch(nil,'OWNED_AUCTIONS_UPDATED');near(FP.SoldPayoutTotal().total,380)
    C_AuctionHouse.HasFullOwnedAuctionResults=function() return false end
    assert(FP.PayoutTotalText(FP.SoldPayoutTotal()):find('(partial)',1,true))
    FP.listed.ownedReady=false;assert(FP.PayoutTotalText(FP.SoldPayoutTotal()):find('(cached)',1,true))
    OWNED={};assert(FP.PayoutTotalText(FP.SoldPayoutTotal()):find('refresh needed',1,true))
    C_AuctionHouse.HasFullOwnedAuctionResults=function() return true end
    events.dispatch(nil,'OWNED_AUCTIONS_UPDATED');near(FP.SoldPayoutTotal().total,0);near(FP.SoldPayoutTotal().count,0)
    near(#FP.LedgerDB().entries,before)
end)

test('native selling and auction side panels show the same incoming amount',function()
    local f=PayoutFixture();local total=FP.PayoutTotalText(FP.SoldPayoutTotal(),true)
    AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.ItemSell);FP.RefreshSellingUI()
    assert(AuctionHouseFrame.ForeverProfitSellSide.status.text:find(total,1,true))
    AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Auctions);FP.RefreshSellingUI()
    assert(AuctionHouseFrame.ForeverProfitSellSide.status.text:find(total,1,true))
end)

test('selling inventory refreshes sold totals without starting an undercut search',function()
    PayoutFixture();FP.ShowSellingTools('inventory');FP.scanner.job=nil
    FP.listed.needOwned=nil;FP.listed.awaitOwned=nil;FP.listed.ownedReady=true;FP.listed.ownedAt=NOW
    FP.listed.nextOwned=0;local queries=0
    local query,search=C_AuctionHouse.QueryOwnedAuctions,C_AuctionHouse.SendSearchQuery
    C_AuctionHouse.QueryOwnedAuctions=function() queries=queries+1 end
    C_AuctionHouse.SendSearchQuery=function() error('inventory view must not scan competitors') end
    C_AuctionHouse.IsThrottledMessageSystemReady=function() return true end
    advance(61);FP.ListedTick();near(queries,1);FP.ListedTick();near(queries,1)
    C_AuctionHouse.QueryOwnedAuctions,C_AuctionHouse.SendSearchQuery=query,search
end)

GetServerTime=originalServerTime
FP.nextPayoutDraw=nil
SellingFixture();FP.ahOpen=false;AuctionHouseFrame:Hide()
