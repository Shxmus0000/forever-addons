local originalAPI, originalServerTime = FP.Copy(C_AuctionHouse), GetServerTime

function PotentialPayoutFixture()
    local panel = PayoutFixture()
    FP.LedgerDB().auctions[703] = {itemID=101,itemKey=key(101),quantity=12,buyout=480,deposit=24,commodity=true}
    FP.RefreshSellingUI()
    return panel
end

test('potential totals contain only active auctions and remain separate from sold payouts and mailbox gold',function()
    PotentialPayoutFixture()
    local before=#FP.LedgerDB().entries
    local total=FP.PotentialPayoutTotal()
    near(total.total,480);near(total.count,1);near(total.unknown,0);near(total.missingRefunds,0)
    near(FP.SoldPayoutTotal(true).total,760);assert(not FP.MailboxGold().known)
    OWNED[4]={auctionID=704,itemKey=key(100,20),quantity=1,buyoutAmount=99000,status=99}
    OWNED[5]={auctionID=705,itemKey=key(100,20),quantity=1,buyoutAmount=99000}
    near(FP.PotentialPayoutTotal().total,480);near(#FP.LedgerDB().entries,before)
end)

test('unsold potential prefers buyout whereas sold proceeds use the winning bid',function()
    PotentialPayoutFixture()
    OWNED={{auctionID=900,itemKey=key(100,20),quantity=3,buyoutAmount=600,bidAmount=450,status=0}}
    local total=FP.PotentialPayoutTotal();near(total.total,570);near(total.missingRefunds,1)
    near(total.bidOnly,0);assert(FP.PotentialPayoutText(total):find('+ refunds',1,true))
    OWNED[1].status=1;near(FP.PotentialPayoutTotal().total,0)
    near(FP.AuctionPayoutAmount(OWNED[1]).gross,450);near(FP.AuctionPayoutAmount(OWNED[1]).total,428)
end)

test('remaining commodity quantities support unit current-total and original-total price fields',function()
    PotentialPayoutFixture();OWNED={OWNED[3]};OWNED[1].quantity=4
    for _,price in ipairs({40,160,480}) do
        OWNED[1].buyoutAmount=price
        local total=FP.PotentialPayoutTotal();near(total.total,160);near(total.unknown,0)
    end
    OWNED[1].buyoutAmount=999;near(FP.PotentialPayoutTotal().unknown,1)
end)

test('active and sold commodity portions sharing an ID are counted in their own totals',function()
    PotentialPayoutFixture();OWNED={OWNED[3]};OWNED[1].quantity=8
    OWNED[2]=FP.Copy(OWNED[1]);OWNED[2].status=1;OWNED[2].quantity=4;OWNED[2].timeLeftSeconds=900
    events.dispatch(nil,'OWNED_AUCTIONS_UPDATED')
    near(FP.PotentialPayoutTotal().total,320);near(FP.SoldPayoutTotal(true).total,160)
    OWNED[1].quantity=4;OWNED[2].quantity=8
    events.dispatch(nil,'OWNED_AUCTIONS_UPDATED')
    near(FP.PotentialPayoutTotal().total,160);near(FP.SoldPayoutTotal(true).total,320)
end)

test('bid-only potential uses the displayed bid and marks it as a projection',function()
    PotentialPayoutFixture();OWNED={{auctionID=900,itemKey=key(100,20),quantity=3,bidAmount=600,status=0}}
    local total=FP.PotentialPayoutTotal();near(total.total,570);near(total.bidOnly,1)
    assert(FP.PotentialPayoutText(total):find('1 bid-only',1,true))
    OWNED[1].buyoutAmount=0;near(FP.PotentialPayoutTotal().total,570)
    OWNED[1].bidAmount=0;total=FP.PotentialPayoutTotal();near(total.unknown,1);near(total.total,0)
    assert(FP.PotentialPayoutText(total):find('amount unavailable',1,true))
end)

test('ambiguous commodity prices remain unpriced until owned search evidence resolves the units',function()
    PotentialPayoutFixture();FP.LedgerDB().auctions={};OWNED={OWNED[3]};OWNED[1].buyoutAmount=40
    near(FP.PotentialPayoutTotal().unknown,1)
    FP.RecordCompetition(key(101),true,{{own=true,unit=40,quantity=12},{own=true,unit=40/12,quantity=12}})
    near(FP.PotentialPayoutTotal().unknown,1)
    FP.RecordCompetition(key(101),true,{{own=true,auctionID=703,unit=40,quantity=12}})
    near(FP.PotentialPayoutTotal().total,456);near(FP.PotentialPayoutTotal().unknown,0)
end)

test('a final commodity unit never inherits the original stack total after partial sales',function()
    PotentialPayoutFixture();OWNED={OWNED[3]};OWNED[1].quantity=1
    near(FP.PotentialPayoutTotal().total,40)
    OWNED[1].status=1;near(FP.AuctionPayoutAmount(OWNED[1]).total,40)
end)

test('a single commodity unit without posting evidence uses the matching owned quote',function()
    PotentialPayoutFixture();FP.LedgerDB().auctions={};OWNED={OWNED[3]};OWNED[1].quantity=1;OWNED[1].buyoutAmount=40
    near(FP.PotentialPayoutTotal().unknown,1)
    FP.RecordCompetition(key(101),true,{{own=true,auctionID=703,unit=40,quantity=1}})
    near(FP.PotentialPayoutTotal().total,38);near(FP.PotentialPayoutTotal().unknown,0)
    OWNED[1].status=1;near(FP.AuctionPayoutAmount(OWNED[1]).total,38)
end)

test('level-bearing commodity keys reuse confirmed posts for both potential and sold portions',function()
    PotentialPayoutFixture();OWNED={OWNED[3]};OWNED[1].itemKey=key(101,25);OWNED[1].quantity=4
    near(FP.PotentialPayoutTotal().total,160)
    OWNED[1].status=1;near(FP.AuctionPayoutAmount(OWNED[1]).total,160)
end)

test('level-bearing commodity keys reuse matching owned search quotes without a posting record',function()
    PotentialPayoutFixture();FP.LedgerDB().auctions={};OWNED={OWNED[3]};OWNED[1].itemKey=key(101,25)
    FP.RecordCompetition(key(101),true,{{own=true,auctionID=703,unit=40,quantity=12}})
    near(FP.PotentialPayoutTotal().total,456)
    OWNED[1].status=1;near(FP.AuctionPayoutAmount(OWNED[1]).total,456)
    FP.listed.snapshots[FP.KeyString(key(101))].context='another-market'
    assert(not FP.AuctionPayoutAmount(OWNED[1]).total)
end)

test('potential never borrows deposits from observed posts other items or different equipment variants',function()
    PotentialPayoutFixture();OWNED={{auctionID=900,itemKey=key(100,20,7),quantity=1,buyoutAmount=400,status=0}}
    local db=FP.LedgerDB()
    for _,record in ipairs({
        {itemID=100,itemKey=key(100,20),quantity=1,deposit=10000,commodity=false},
        {itemID=999,itemKey=key(999,20,7),quantity=1,deposit=10000,commodity=false},
        {itemID=100,itemKey=key(100,20,7),quantity=1,deposit=10000,commodity=false,observed=true},
    }) do
        db.auctions[900]=record;local total=FP.PotentialPayoutTotal();near(total.total,380);near(total.missingRefunds,1)
    end
end)

test('potential applies current fee settings and includes a known zero deposit without a missing-refund label',function()
    PotentialPayoutFixture();OWNED={OWNED[3]};FP.LedgerDB().auctions[703].deposit=0
    FP.db.settings.cut=.15;local total=FP.PotentialPayoutTotal();near(total.total,408);near(total.missingRefunds,0)
    assert(not FP.PotentialPayoutText(total):find('+ refunds',1,true))
    FP.db.settings.cut=0;near(FP.PotentialPayoutTotal().total,480)
end)

test('unknown prices and invalid quantities never disappear into a misleading complete total',function()
    PotentialPayoutFixture()
    OWNED[4]={auctionID=900,itemKey=key(100,20),quantity=1,status=0}
    OWNED[5]={auctionID=901,itemKey=key(100,20),quantity=0,buyoutAmount=9999,status=0}
    OWNED[6]={auctionID=902,quantity=1,buyoutAmount=9999,status=0}
    local total=FP.PotentialPayoutTotal();near(total.total,480);near(total.unknown,3);near(total.count,4)
    assert(FP.PotentialPayoutText(total):find('3 unpriced',1,true))
end)

test('potential totals label cached partial loading and empty owned results',function()
    PotentialPayoutFixture();C_AuctionHouse.HasFullOwnedAuctionResults=function() return false end
    assert(FP.PotentialPayoutText(FP.PotentialPayoutTotal()):find('(partial)',1,true))
    FP.listed.ownedReady=false
    assert(FP.PotentialPayoutText(FP.PotentialPayoutTotal()):find('(cached)',1,true))
    OWNED={};assert(FP.PotentialPayoutText(FP.PotentialPayoutTotal()):find('refresh needed',1,true))
    FP.listed.ownedReady=true
    assert(FP.PotentialPayoutText(FP.PotentialPayoutTotal()):find('loading listings',1,true))
    C_AuctionHouse.HasFullOwnedAuctionResults=function() return true end
    local total=FP.PotentialPayoutTotal();near(total.total,0);near(total.count,0)
    assert(FP.PotentialPayoutText(total):find(FP.Money(0),1,true))
end)

test('potential includes all pages despite sold-only filters ignored items or switching to bags',function()
    local f=PotentialPayoutFixture()
    for i=1,17 do OWNED[#OWNED+1]={auctionID=900+i,itemKey=key(100,20),quantity=1,buyoutAmount=400,status=0} end
    events.dispatch(nil,'OWNED_AUCTIONS_UPDATED');f.page=2;FP.RefreshSellingUI()
    near(FP.PotentialPayoutTotal().total,480+17*380);local label=f.potentialTotal.text
    f.showIgnored:SetChecked(true);Click(f.showIgnored);assert(f.potentialTotal.text==label)
    FP.db.sellSettings.showIgnored=true;FP.db.sellIgnored[FP.KeyString(key(100,20))]=true
    FP.ShowSellingTools('inventory');assert(f.potentialTotal.text==label)
end)

test('potential appears in native Sell and Auctions side panels and the standalone selling panel',function()
    PotentialPayoutFixture();local text=FP.PotentialPayoutText(FP.PotentialPayoutTotal(),true)
    for _,mode in ipairs({AuctionHouseFrameDisplayMode.ItemSell,AuctionHouseFrameDisplayMode.Auctions}) do
        AuctionHouseFrame:SetDisplayMode(mode);FP.RefreshSellingUI()
        local side=AuctionHouseFrame.ForeverProfitSellSide;assert(side:IsVisible());assert(side.potentialTotal.text==text)
        side.filter='sold';FP.FilterSellSide(side);assert(side.potentialTotal.text==text)
    end
    FP.ahOpen=false;AuctionHouseFrame:Hide();FP.ShowSellingTools('listed')
    assert(FP.frame.selling:IsVisible());assert(FP.frame.selling.potentialTotal.text==FP.PotentialPayoutText(FP.PotentialPayoutTotal()))
    FP.frame:Hide()
end)

test('sales and cancellations update potential without moving it into actual income',function()
    local panel=PotentialPayoutFixture();local before=#FP.LedgerDB().entries
    OWNED[3].status=1;OWNED[3].timeLeftSeconds=1200;events.dispatch(nil,'OWNED_AUCTIONS_UPDATED')
    near(FP.PotentialPayoutTotal().total,0);near(FP.SoldPayoutTotal(true).total,1240)
    assert(panel.potentialTotal.text==FP.PotentialPayoutText(FP.PotentialPayoutTotal()))
    OWNED[4]={auctionID=901,itemKey=key(100,20),quantity=1,buyoutAmount=400,status=0}
    events.dispatch(nil,'OWNED_AUCTIONS_UPDATED');near(FP.PotentialPayoutTotal().total,380)
    OWNED[4]=nil;events.dispatch(nil,'OWNED_AUCTIONS_UPDATED')
    near(FP.PotentialPayoutTotal().total,0);near(FP.SoldPayoutTotal(true).total,1240)
    near(#FP.LedgerDB().entries,before);assert(not FP.MailboxGold().known)
end)

test('collectible mail changes neither unsold quantities nor potential proceeds',function()
    local panel=MailboxGoldFixture()
    FP.LedgerDB().auctions[703]={itemID=101,itemKey=key(101),quantity=12,buyout=480,deposit=24,commodity=true}
    TEST_MAIL={{kind='seller',name='Crafted Belt',subject='Auction successful: Crafted Belt',count=1,
        bid=400,cut=20,deposit=0,money=380,expires=NOW+86400,items={}}}
    TestMailEvent('MAIL_INBOX_UPDATE');FP.RefreshSellingUI()
    near(FP.PotentialPayoutTotal().total,480);near(FP.SoldPayoutTotal(true).total,380);near(FP.MailboxGold().total,380)
    assert(panel.potentialTotal.text==FP.PotentialPayoutText(FP.PotentialPayoutTotal()))
    FP.mailOpen=false
end)

test('one-second payout redraws do not recalculate unsold prices rebuild inventory or send queries',function()
    PotentialPayoutFixture()
    local potential,inventory=FP.PotentialPayoutTotal,FP.SellingInventory
    local query,search=C_AuctionHouse.QueryOwnedAuctions,C_AuctionHouse.SendSearchQuery
    local function forbidden() error('countdown must not rebuild potential or query AH') end
    FP.PotentialPayoutTotal,FP.SellingInventory=forbidden,forbidden
    C_AuctionHouse.QueryOwnedAuctions,C_AuctionHouse.SendSearchQuery=forbidden,forbidden
    for i=1,5 do CLOCK=CLOCK+1;FP.PayoutTick() end
    FP.PotentialPayoutTotal,FP.SellingInventory=potential,inventory
    C_AuctionHouse.QueryOwnedAuctions,C_AuctionHouse.SendSearchQuery=query,search
    AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.ItemSell);FP.RefreshSellingUI()
    FP.PotentialPayoutTotal,FP.SellingInventory=forbidden,forbidden
    C_AuctionHouse.QueryOwnedAuctions,C_AuctionHouse.SendSearchQuery=forbidden,forbidden
    for i=1,5 do CLOCK=CLOCK+1;FP.PayoutTick() end
    FP.PotentialPayoutTotal,FP.SellingInventory=potential,inventory
    C_AuctionHouse.QueryOwnedAuctions,C_AuctionHouse.SendSearchQuery=query,search
end)

test('a compact selling side leaves room for potential on-way mailbox and action controls',function()
    PotentialPayoutFixture();AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.ItemSell);FP.RefreshSellingUI()
    local side=AuctionHouseFrame.ForeverProfitSellSide
    for _,height in ipairs({356,472,576}) do
        side.fpLayoutPanel.resize(height)
        local _,_,lastY=side.rows[side.visibleRows]:GetPoint(1)
        local _,_,totalY=side.total:GetPoint(1)
        local _,_,potentialY=side.potentialTotal:GetPoint(1)
        local _,_,statusY=side.status:GetPoint(1)
        local _,_,buttonY=side.open:GetPoint(1)
        assert(-lastY+side.rows[1]:GetHeight()<-totalY)
        assert(-totalY+16<-potentialY and -potentialY+16<-statusY)
        assert(-statusY+side.status:GetHeight()<-buttonY)
    end
end)

C_AuctionHouse,GetServerTime=originalAPI,originalServerTime
FP.nextPayoutDraw=nil;FP.mailOpen=false;FP.ahOpen=false
if AuctionHouseFrame then AuctionHouseFrame:Hide() end
if FP.frame then FP.frame:Hide() end
