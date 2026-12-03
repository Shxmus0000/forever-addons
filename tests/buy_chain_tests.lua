local function enable()
    FP.db.settings.chainBuyConfirmations = true
end

test('opt-in buying prepares the next native popup after a receipt without submitting it',function()
    local s=DealBuyFixture();enable();local job=s.start(3)
    s.buy();near(#s.buys,1);assert(job.phase=='waiting')
    s.tick(.1);near(#s.buys,1);near(s.popup.data.auctionID,101)
    s.ack(101);s.tick(.1);near(s.popup.data.auctionID,102);assert(job.phase=='confirming');near(#s.buys,1)
    s.accept();near(#s.buys,2);s.ack(102);s.tick(.1);near(s.popup.data.auctionID,103)
    s.accept();s.ack(103);s.tick(.1);near(job.done,3);assert(job.phase=='complete');near(#s.buys,3)
end)

test('prepared confirmations work for vendor and ordinary item buying',function()
    for _,fixture in ipairs({function() return VendorBuyFixture(false) end,AuctionBuyFixture}) do
        local s=fixture();enable();local job=s.start(2)
        s.buy();s.ack(101);s.tick(.1);assert(job.phase=='confirming');near(#s.buys,1)
        s.accept();s.ack(102);near(job.done,2);near(#s.buys,2)
    end
end)

test('turning the option off before or after a receipt stops popup chaining',function()
    for _,after in ipairs({false,true}) do
        local s=DealBuyFixture();enable();s.start(2);s.buy()
        if after then s.ack(101) end
        FP.db.settings.chainBuyConfirmations=false
        if not after then s.ack(101) end
        s.tick(.1);assert(not s.popup:IsShown());near(#s.buys,1)
    end
end)

test('enabling the option while reviewing a native confirmation applies to its next receipt',function()
    local s=DealBuyFixture();local job=s.start(2);Click(FP.dealBuyFrame.buy)
    FP.dealBuyFrame.chain:SetChecked(true);Click(FP.dealBuyFrame.chain)
    s.accept();s.ack(101);s.tick(.1);assert(job.phase=='confirming');near(s.popup.data.auctionID,102);near(#s.buys,1)
end)

test('cancelling the next confirmation does not reopen it or buy its auction',function()
    local s=DealBuyFixture();enable();local job=s.start(3)
    s.buy();s.ack(101);s.tick(.1);s.popup:Hide();s.tick(.1)
    for _=1,5 do s.tick(.1) end
    near(#s.buys,1);assert(not job.pending and not job.nextConfirmation);near(job.done,1)
end)

test('chained confirmation waits for throttling and the previous native dialog to close',function()
    local s=DealBuyFixture();enable();local job=s.start(2);s.buy()
    events.dispatch(nil,'AUCTION_HOUSE_PURCHASE_COMPLETED',101);s.tick(.1)
    near(s.popup.data.auctionID,101);near(#s.buys,1)
    s.popup:Hide();s.ready=false;s.tick(.1);assert(not job.pending)
    s.ready=true;s.tick(.1);assert(job.pending);near(s.popup.data.auctionID,102);near(#s.buys,1)
end)

test('a changed next price or vanished auction requires manual review',function()
    for _,change in ipairs({'price','id','partial'}) do
        local s=DealBuyFixture();enable();local job=s.start(3);s.buy();s.ack(101)
        if change=='price' then s.listings[1].buyoutAmount=280
        elseif change=='id' then table.remove(s.listings,1)
        else s.full=false end
        s.tick(.1);assert(not job.pending);assert(not s.popup:IsShown());near(#s.buys,1)
    end
end)

test('errors timeout stale quotes and closing cannot advance purchase confirmations',function()
    for _,change in ipairs({'error','timeout','stale','close','combat','market'}) do
        local s=DealBuyFixture();enable();local job=s.start(2);s.buy()
        if change=='error' then events.dispatch(nil,'AUCTION_HOUSE_SHOW_ERROR',1)
        elseif change=='timeout' then s.tick(13)
        elseif change=='close' then FP.dealBuyFrame:Hide()
        elseif change=='combat' then events.dispatch(nil,'PLAYER_REGEN_DISABLED')
        elseif change=='market' then FP.marketKey='changed-market' end
        s.ack(101)
        if change=='stale' then s.tick(31) else s.tick(.1) end
        assert(not s.popup:IsShown());near(#s.buys,1);assert(not job.nextConfirmation)
    end
end)

test('a synchronous receipt still prepares no more than one future confirmation',function()
    local s=DealBuyFixture();enable();local job=s.start(3);s.sync=true
    s.buy();near(job.done,1);near(#s.buys,1);s.tick(.1)
    near(s.popup.data.auctionID,102);near(#s.buys,1)
    for _=1,5 do s.tick(.1) end;near(#s.buys,1)
end)

test('grouped auctions recheck before offering a new ID within the reviewed price',function()
    for _,price in ipairs({200,250}) do
        local s=DealBuyFixture();enable();FACTS[90001].stackSize=1
        s.listings={ {auctionID=101,buyoutAmount=200,quantity=8,itemKey=s.key,itemLink='item:90001',containsOwnerItem=false,containsAccountItem=false} }
        local job=s.start(2);s.buy();s.ack(101)
        s.listings={{auctionID=201,buyoutAmount=price,quantity=7,itemKey=s.key,itemLink='item:90001',containsOwnerItem=false,containsAccountItem=false}}
        s.tick(.1);s.responses();near(#s.buys,1)
        if price==200 then assert(job.pending);near(s.popup.data.auctionID,201);s.accept();s.ack(201);near(job.done,2)
        else assert(not job.pending and not job.nextConfirmation) end
    end
end)

test('commodity quantities keep one native confirmation and never chain a second transaction',function()
    local s=VendorBuyFixture(true);enable();local job=s.start(3)
    Click(FP.dealBuyFrame.buy);near(#s.buys,0);s.acceptCommodity();s.ackCommodity();s.tick(.1)
    near(#s.buys,1);near(job.done,3);assert(not job.nextConfirmation);near(s.quoteRequests,1)
end)

test('a blocked follow-up popup returns to manual review without retrying from ticks',function()
    local s=DealBuyFixture();enable();local job=s.start(2);s.buy();s.ack(101);s.noPopup=true;s.tick(.1)
    assert(job.phase=='paused' and not job.nextConfirmation);near(#s.buys,1)
    s.noPopup=false;for _=1,5 do s.tick(.1) end
    assert(not s.popup:IsShown());near(#s.buys,1)
end)

FP.db.settings.chainBuyConfirmations=false
