local originalCancelMoney = GetMoney

function CancelBatchFixture()
    FP.cancelBatch,FP.cancelNotice=nil,nil
    local f=PayoutFixture();FP.db.sellSettings.payoutsOnly=false;FP.scanner.job=nil
    local state={calls={},ready=true,fees={},allowed={},balance=10000}
    GetMoney=function() return state.balance end
    C_AuctionHouse.IsThrottledMessageSystemReady=function() return state.ready end
    C_AuctionHouse.GetCancelCost=function(id) return state.fees[id] or 0 end
    C_AuctionHouse.CanCancelAuction=function(id) return state.allowed[id]~=false end
    C_AuctionHouse.CancelAuction=function(id) state.calls[#state.calls+1]=id end
    OWNED={}
    for i=1,9 do OWNED[i]={auctionID=1000+i,itemKey=key(100,20,i==2 and 7 or 0),quantity=1,buyoutAmount=400,status=0} end
    OWNED[10]={auctionID=2000,itemKey=key(101),quantity=12,buyoutAmount=480,status=0}
    OWNED[11]={auctionID=2001,itemKey=key(100,20),quantity=1,buyoutAmount=400,status=1,timeLeftSeconds=500}
    FP.listed.needOwned,FP.listed.awaitOwned=nil,nil;FP.listed.ownedReady=true
    FP.RefreshSellingUI()
    return state,f
end

local function advance(n) CLOCK=CLOCK+(n or 1);NOW=NOW+(n or 1);FP.CancelBatchTick() end
local function ack(id)
    for i=#OWNED,1,-1 do if OWNED[i].auctionID==id and OWNED[i].status==0 then table.remove(OWNED,i) end end
    events.dispatch(nil,'AUCTION_CANCELED',id)
end

test('Cancel all reviews every page of the exact displayed name including variants, excluding sold and other names',function()
    local state,f=CancelBatchFixture();assert(FP.ShowCancelAll(OWNED[1]))
    local plan=FP.cancelReview.plan;near(#plan.items,9);near(plan.units,9);near(#state.calls,0)
    assert(FP.cancelReview.details.text:find('including variants',1,true))
    Click(FP.cancelReview.start);near(#state.calls,1);near(state.calls[1],1001)
    for id=1001,1009 do ack(id);advance() end
    near(#state.calls,9);assert(not FP.CancelBatchBusy());near(#OWNED,2)
end)

test('cancellations wait for matching acknowledgements and respect server throttling',function()
    local state=CancelBatchFixture();local plan=FP.CancelAllPlan(OWNED[1]);FP.StartCancelBatch(plan)
    advance(1);near(#state.calls,1);events.dispatch(nil,'AUCTION_CANCELED',9999);advance(1);near(#state.calls,1)
    ack(1001);state.ready=false;advance(1);near(#state.calls,1)
    state.ready=true;advance(1);near(#state.calls,2)
end)

test('synchronous cancellation acknowledgements cannot repeat or skip requests',function()
    local state=CancelBatchFixture()
    C_AuctionHouse.CancelAuction=function(id) state.calls[#state.calls+1]=id;ack(id) end
    FP.StartCancelBatch(FP.CancelAllPlan(OWNED[1]));near(#state.calls,1)
    for i=1,9 do advance(1) end
    near(#state.calls,9);assert(not FP.CancelBatchBusy())
end)

test('new matching auctions are not added after a batch has been reviewed',function()
    local state=CancelBatchFixture();local plan=FP.CancelAllPlan(OWNED[1])
    OWNED[#OWNED+1]={auctionID=4000,itemKey=key(100,20),quantity=1,buyoutAmount=400,status=0}
    FP.StartCancelBatch(plan);for id=1001,1009 do ack(id);advance() end
    near(#state.calls,9);assert(OWNED[#OWNED].auctionID==4000)
end)

test('sold listings, changed variants and increased cancellation fees are skipped',function()
    local state=CancelBatchFixture();local plan=FP.CancelAllPlan(OWNED[1])
    OWNED[1].status=1;OWNED[2].itemKey=key(100,20,9);state.fees[1003]=100
    FP.StartCancelBatch(plan);advance();advance();advance()
    near(#state.calls,1);near(state.calls[1],1004);near(FP.cancelBatch.skipped,3)
end)

test('fees and missing permission are explicit and cancellation costs are recorded only on confirmation',function()
    local state=CancelBatchFixture();state.allowed[1002]=false;state.fees[1001]=50
    FP.RecordAuction(1001,{itemID=100,itemKey=key(100,20),quantity=1,buyout=400,deposit=20,commodity=false})
    local plan=FP.CancelAllPlan(OWNED[1]);near(#plan.items,8);near(plan.unavailable,1);near(plan.fees,50);near(plan.deposits,20)
    local count=#FP.LedgerDB().entries;FP.StartCancelBatch(plan);near(#FP.LedgerDB().entries,count)
    FP.LedgerDB().auctions[1001].cancelFee=0 -- Simulate a late secure hook after the quote vanished.
    ack(1001);local entries=FP.LedgerDB().entries
    near(entries[#entries].cancelFee,50);near(entries[#entries-1].lostDeposit,20)
    events.dispatch(nil,'AUCTION_CANCELED',1001);near(#entries,count+2)
end)

test('Stop, AH close and combat prevent subsequent automatic cancellations',function()
    local state=CancelBatchFixture();FP.StartCancelBatch(FP.CancelAllPlan(OWNED[1]));FP.StopCancelBatch()
    ack(1001);advance();near(#state.calls,1)
    state=CancelBatchFixture();FP.StartCancelBatch(FP.CancelAllPlan(OWNED[1]));events.dispatch(nil,'AUCTION_HOUSE_CLOSED')
    advance();near(#state.calls,1);assert(not FP.CancelBatchBusy())
    state=CancelBatchFixture();FP.StartCancelBatch(FP.CancelAllPlan(OWNED[1]));ack(1001)
    events.dispatch(nil,'PLAYER_REGEN_DISABLED');advance();near(#state.calls,1);assert(FP.cancelBatch.paused)
end)

test('client restrictions pause automatically and only a user Continue click retries',function()
    local state,f=CancelBatchFixture();local blocked=true
    C_AuctionHouse.CancelAuction=function(id)
        if blocked then error('hardware event required') end
        state.calls[#state.calls+1]=id
    end
    FP.StartCancelBatch(FP.CancelAllPlan(OWNED[1]));assert(FP.cancelBatch.paused);advance(30);near(#state.calls,0)
    blocked=false;FP.RefreshSellingUI();assert(f.cancelContinue:IsShown());Click(f.cancelContinue)
    near(#state.calls,1);near(state.calls[1],1001)
end)

test('timeouts never retry unattended and an unconfirmed missing auction is not counted as cancelled',function()
    local state=CancelBatchFixture();FP.StartCancelBatch(FP.CancelAllPlan(OWNED[1]));advance(13)
    assert(FP.cancelBatch.paused);advance(60);near(#state.calls,1)
    table.remove(OWNED,1);assert(FP.ContinueCancelBatch());near(FP.cancelBatch.done,0);near(FP.cancelBatch.skipped,1)
    near(state.calls[2],1002)
end)

test('incomplete lists, stale reviews and insufficient fee funds cannot start unintended cancellations',function()
    local state=CancelBatchFixture();local plan=FP.CancelAllPlan(OWNED[1])
    C_AuctionHouse.HasFullOwnedAuctionResults=function() return false end
    assert(not FP.StartCancelBatch(plan));assert(not FP.CancelAllPlan(OWNED[1]));near(#state.calls,0)
    C_AuctionHouse.HasFullOwnedAuctionResults=function() return true end
    FP.cancelVisit=(FP.cancelVisit or 0)+1;assert(not FP.StartCancelBatch(plan))
    state.fees[1001]=100;state.balance=50;plan=FP.CancelAllPlan(OWNED[1]);FP.StartCancelBatch(plan)
    assert(FP.cancelBatch.paused);near(#state.calls,0)
end)

test('batch cancellation pauses background scans and keeps other action buttons disabled',function()
    local state,f=CancelBatchFixture();FP.StartCancelBatch(FP.CancelAllPlan(OWNED[1]));FP.RefreshSellingUI()
    assert(not f.primary.enabled and not f.secondary.enabled and not f.scan.enabled and f.stop.enabled)
    assert(not FP.StartFullScan());assert(not FP.StartTargetScan('recipes'))
    Click(f.stop);assert(not FP.CancelBatchBusy());advance();near(#state.calls,1)
end)

test('Cancel all active reviews every item type and processes commodities variants and bid-only listings',function()
    local state,f=CancelBatchFixture();OWNED[1].buyoutAmount=0;OWNED[#OWNED+1]=OWNED[2]
    FP.RefreshSellingUI();assert(f.cancelActive:IsShown() and f.cancelActive.enabled)
    Click(f.cancelActive);local plan=FP.cancelReview.plan
    assert(plan.scope=='all');near(#plan.items,10);near(plan.units,21);near(#state.calls,0)
    assert(FP.cancelReview.title:GetText()=='Cancel all active auctions')
    Click(FP.cancelReview.start)
    for id=1001,1009 do ack(id);advance() end
    near(state.calls[10],2000);ack(2000);advance();near(#state.calls,10)
    assert(not FP.CancelBatchBusy());near(#OWNED,1);assert(OWNED[1].status==Enum.AuctionStatus.Sold)
end)

test('Cancel all active is independent of the selected row page and sold-payout filter',function()
    local state,f=CancelBatchFixture();FP.db.sellSettings.payoutsOnly=true;FP.RefreshSellingUI()
    assert(f.current.payout and f.cancelActive.enabled);Click(f.cancelActive);near(#FP.cancelReview.plan.items,10)
    assert(FP.cancelReview.details:GetText():find('Every item type',1,true))
    FP.db.sellSettings.payoutsOnly=false;f.page=2;FP.RefreshSellingUI();Click(f.cancelActive);near(#FP.cancelReview.plan.items,10)
    assert(f.cancelAll:GetText()=='Cancel this item')
    FP.ShowSellingTools('inventory');assert(not f.cancelActive:IsShown());near(#state.calls,0)
end)

test('all-active cancellation needs no cached item names and deduplicates exact auction IDs',function()
    local state=CancelBatchFixture();local facts=FP.ItemFacts
    FP.ItemFacts=function() return {} end
    local plan=FP.CancelAllActivePlan();near(#plan.items,10);assert(not FP.CancelAllPlan(OWNED[1]))
    FP.StartCancelBatch(plan);near(state.calls[1],1001);FP.ItemFacts=facts;FP.StopCancelBatch()
end)

test('all-active plans still skip sold changed unavailable and more expensive listings and never include new posts',function()
    local state=CancelBatchFixture();local plan=FP.CancelAllActivePlan()
    OWNED[1].status=1;OWNED[2].itemKey=key(101);state.allowed[1003]=false;state.fees[1004]=99
    OWNED[#OWNED+1]={auctionID=5000,itemKey=key(333),quantity=1,status=0}
    FP.StartCancelBatch(plan);for i=1,4 do advance() end
    near(state.calls[1],1005);near(FP.cancelBatch.skipped,4)
    for id=1005,1009 do ack(id);advance() end
    ack(2000);advance();near(#state.calls,6);assert(not FP.CancelBatchBusy())
    assert(OWNED[#OWNED].auctionID==5000)
end)

test('all-active review sums fees and known deposits for every item and reports unavailable listings',function()
    local state=CancelBatchFixture();state.fees[1001]=50;state.fees[2000]=100;state.allowed[1002]=false
    FP.RecordAuction(1001,{itemID=100,itemKey=key(100,20),quantity=1,buyout=400,deposit=20,commodity=false})
    FP.RecordAuction(2000,{itemID=101,itemKey=key(101),quantity=12,buyout=480,deposit=30,commodity=true})
    local plan=FP.CancelAllActivePlan();near(plan.fees,150);near(plan.deposits,50);near(plan.unavailable,1)
    FP.StartCancelBatch(plan);assert(FP.cancelNotice:find('1 unavailable',1,true));FP.StopCancelBatch()
end)

test('all-active button disables for an incomplete list combat buying or an existing batch',function()
    local state,f=CancelBatchFixture();FP.listed.ownedReady=false;FP.RefreshSellingUI();assert(not f.cancelActive.enabled)
    assert(not FP.CancelAllActivePlan());FP.listed.ownedReady=true
    local combat=InCombatLockdown;InCombatLockdown=function()return true end;assert(not FP.CanReviewCancelAllActive());InCombatLockdown=combat
    local busy=FP.DealBuyBusy;FP.DealBuyBusy=function()return true end;assert(not FP.CanReviewCancelAllActive());FP.DealBuyBusy=busy
    FP.StartCancelBatch(FP.CancelAllActivePlan());FP.RefreshSellingUI();assert(not f.cancelActive.enabled and f.stop.enabled)
    Click(f.stop);advance();near(#state.calls,1)
    OWNED={};FP.RefreshSellingUI();assert(not f.cancelActive.enabled and not FP.CancelAllActivePlan())
end)

test('all-active and item review reuse the dialog without leaking scope or overlapping selling controls',function()
    local state,f=CancelBatchFixture();FP.ShowCancelAll(nil,true);assert(FP.cancelReview.plan.scope=='all')
    FP.ShowCancelAll(OWNED[1]);assert(FP.cancelReview.plan.scope=='item');near(#FP.cancelReview.plan.items,9)
    assert(FP.cancelReview.title:GetText()=='Cancel all matching auctions')
    local _,x,y=f.cancelActive:GetPoint(1);assert(x>412 and x+f.cancelActive:GetWidth()<=784 and -y+f.cancelActive:GetHeight()<39)
    near(#state.calls,0)
end)

FP.cancelBatch,FP.cancelNotice=nil,nil
if FP.cancelReview then FP.cancelReview:Hide() end
GetMoney=originalCancelMoney
