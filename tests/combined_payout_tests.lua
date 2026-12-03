local originalAPI,originalMoney,originalServerTime=FP.Copy(C_AuctionHouse),GetMoney,GetServerTime
local originalInboxText=GetInboxText

function CombinedPayoutFixture()
    local panel=MailboxGoldFixture()
    COMBINED_TEST_GOLD=10000;GetMoney=function() return COMBINED_TEST_GOLD end
    FP.LedgerDB().auctions[703]={itemID=101,itemKey=key(101),quantity=12,buyout=480,deposit=24,commodity=true}
    TEST_MAIL={{subject='Gift',money=2000,expires=NOW+86400,items={}}}
    TestMailEvent('MAIL_INBOX_UPDATE');FP.RefreshSellingUI()
    return panel
end

test('combined totals sum potential incoming and mailbox once and add only carried currency to the second total',function()
    local panel=CombinedPayoutFixture();local total=FP.CombinedPayoutTotal()
    near(total.potential.total,480);near(total.incoming.total,760);near(total.mailbox.total,2000)
    near(total.bags,10000);near(total.total,3240);near(total.withBags,13240)
    near(total.missingRefunds,2);assert(not total.partial)
    assert(panel.potentialTotal.text:find(FP.Money(480),1,true))
    assert(panel.payoutTotal.text:find(FP.Money(760),1,true))
    assert(panel.mailboxTotal.text:find(FP.Money(2000),1,true))
    assert(panel.bagTotal.text:find(FP.Money(10000),1,true))
    assert(panel.combinedTotal.text==FP.CombinedPayoutText(total))
    assert(panel.withBagsTotal.text==FP.CombinedPayoutText(total,true))
end)

test('delivered sale money moves from incoming to mailbox without changing the combined total',function()
    local panel=CombinedPayoutFixture();TEST_MAIL={};TestMailEvent('MAIL_INBOX_UPDATE')
    local before=FP.CombinedPayoutTotal()
    TEST_MAIL={{kind='seller',name='Crafted Belt',subject='Auction successful: Crafted Belt',count=1,
        bid=400,cut=20,deposit=0,money=380,expires=NOW+86400,items={}}}
    TestMailEvent('MAIL_INBOX_UPDATE')
    local after=FP.CombinedPayoutTotal()
    near(after.incoming.total,380);near(after.mailbox.total,380)
    near(after.total,before.total);near(after.withBags,before.withBags)
    assert(panel.combinedTotal.text==FP.CombinedPayoutText(after))
end)

test('collecting mailbox money transfers it into bags without double counting the combined-with-bags total',function()
    local panel=CombinedPayoutFixture();local before=FP.CombinedPayoutTotal()
    TEST_MAIL={};COMBINED_TEST_GOLD=12000;TestMailEvent('PLAYER_MONEY')
    local after=FP.CombinedPayoutTotal()
    near(after.total,before.total-2000);near(after.withBags,before.withBags)
    near(after.mailbox.total,0);near(after.bags,12000)
    assert(panel.withBagsTotal.text==FP.CombinedPayoutText(after,true))
    assert(panel.mailboxTotal.text==FP.MailboxGoldText())
end)

test('partial commodity delivery divides active incoming and mailbox quantities without duplicating their value',function()
    CombinedPayoutFixture();OWNED={OWNED[3]};OWNED[1].quantity=8
    OWNED[2]=FP.Copy(OWNED[1]);OWNED[2].quantity=4;OWNED[2].status=1;OWNED[2].timeLeftSeconds=900
    TEST_MAIL={};events.dispatch(nil,'OWNED_AUCTIONS_UPDATED');TestMailEvent('MAIL_INBOX_UPDATE')
    local before=FP.CombinedPayoutTotal();near(before.total,480)
    TEST_MAIL={{kind='seller',name='Light Leather',subject='Auction successful: Light Leather',count=2,
        bid=80,cut=4,deposit=4,money=80,expires=NOW+86400,items={}}}
    TestMailEvent('MAIL_INBOX_UPDATE');local delivered=FP.CombinedPayoutTotal()
    near(delivered.potential.total,320);near(delivered.incoming.total,80);near(delivered.mailbox.total,80)
    near(delivered.total,before.total)
    TEST_MAIL={};COMBINED_TEST_GOLD=10080;TestMailEvent('PLAYER_MONEY')
    near(FP.CombinedPayoutTotal().withBags,before.withBags)
end)

test('unknown mailbox gold yields a labelled subtotal rather than claiming a complete zero balance',function()
    CombinedPayoutFixture();local _,character=FP.InventoryDB();character.mailGold=nil
    local total=FP.CombinedPayoutTotal();near(total.total,1240);near(total.withBags,11240)
    assert(total.partial and FP.CombinedPayoutText(total):find('(partial)',1,true))
    assert(FP.CombinedPayoutText(total,true):find('(partial)',1,true))
end)

test('unpriced auctions incomplete inboxes and elapsed unconfirmed payments mark combined totals partial',function()
    CombinedPayoutFixture();FP.LedgerDB().auctions={}
    local total=FP.CombinedPayoutTotal();near(total.total,2760);assert(total.partial)
    FP.RecordCompetition(key(101),true,{{own=true,auctionID=703,unit=40,quantity=12}})
    assert(not FP.CombinedPayoutTotal().partial)
    FP.ObserveMailboxGold({mails={{money=2000,cod=0,expires=NOW+86400}},at=NOW,
        complete=false,totalKnown=true,invoicesReady=true})
    assert(FP.CombinedPayoutTotal().partial)
    TestMailEvent('MAIL_INBOX_UPDATE');NOW=NOW+1600;CLOCK=CLOCK+1600
    total=FP.CombinedPayoutTotal();near(total.incoming.total,0);near(total.incoming.needCheck,2);assert(total.partial)
end)

test('combined totals preserve cached and partial owned-list labels and missing-refund qualifications',function()
    CombinedPayoutFixture();FP.listed.ownedReady=false
    local total=FP.CombinedPayoutTotal();assert(total.cached and not total.partial)
    assert(FP.CombinedPayoutText(total):find('(cached)',1,true));assert(FP.CombinedPayoutText(total):find('+ refunds',1,true))
    FP.listed.ownedReady=true;C_AuctionHouse.HasFullOwnedAuctionResults=function() return false end
    assert(FP.CombinedPayoutTotal().partial)
    C_AuctionHouse.HasFullOwnedAuctionResults=function() return true end
    FP.mailOpen=false;assert(FP.CombinedPayoutTotal().cached)
    FP.listed.ownedReady=false;OWNED={};assert(FP.CombinedPayoutTotal().partial)
end)

test('empty verified sources and zero carried gold remain known zero amounts',function()
    CombinedPayoutFixture();OWNED={};TEST_MAIL={};COMBINED_TEST_GOLD=0
    events.dispatch(nil,'OWNED_AUCTIONS_UPDATED');TestMailEvent('MAIL_INBOX_UPDATE')
    local total=FP.CombinedPayoutTotal();near(total.total,0);near(total.withBags,0);near(total.bags,0)
    assert(not total.partial and not total.cached)
    assert(not FP.CombinedPayoutText(total,true):find('partial',1,true))
    assert(FP.BagGoldText(total):find(FP.Money(0),1,true))
end)

test('unavailable invalid or failing carried-money APIs cannot turn a partial total into a full balance',function()
    CombinedPayoutFixture()
    for _,read in ipairs({function() return nil end,function() return -1 end,function() return 0/0 end,
        function() return math.huge end,function() error('money loading') end}) do
        GetMoney=read;local total=FP.CombinedPayoutTotal()
        near(total.total,3240);near(total.withBags,3240);assert(total.bags==nil)
        assert(not FP.CombinedPayoutText(total):find('partial',1,true))
        assert(FP.CombinedPayoutText(total,true):find('(partial)',1,true))
        assert(FP.BagGoldText(total):find('unavailable',1,true))
    end
end)

test('carried money changes redraw combined summaries without a scan potential repricing or bag valuation',function()
    local panel=CombinedPayoutFixture();FP.mailOpen=false
    local potential,inventory=FP.PotentialPayoutTotal,FP.SellingInventory
    local query,search=C_AuctionHouse.QueryOwnedAuctions,C_AuctionHouse.SendSearchQuery
    local function forbidden() error('money-only redraw must not price unsold items or scan') end
    FP.PotentialPayoutTotal,FP.SellingInventory=forbidden,forbidden
    C_AuctionHouse.QueryOwnedAuctions,C_AuctionHouse.SendSearchQuery=forbidden,forbidden
    COMBINED_TEST_GOLD=9800;TestMailEvent('PLAYER_MONEY')
    near(panel.payoutTotals.withBags,13040);near(panel.payoutTotals.total,3240)
    CLOCK=CLOCK+1;FP.PayoutTick();near(panel.payoutTotals.bags,9800)
    FP.PotentialPayoutTotal,FP.SellingInventory=potential,inventory
    C_AuctionHouse.QueryOwnedAuctions,C_AuctionHouse.SendSearchQuery=query,search
end)

test('new owned-list revisions replace cached unsold amounts before a deferred full redraw can double count a sale',function()
    local panel=CombinedPayoutFixture();local before=panel.payoutTotals.total
    local after,queued=C_Timer.After,{}
    C_Timer.After=function(_,callback) queued[#queued+1]=callback end
    OWNED[3].status=1;OWNED[3].timeLeftSeconds=900;events.dispatch(nil,'OWNED_AUCTIONS_UPDATED')
    FP.RefreshPayoutClocks()
    near(panel.payoutTotals.potential.total,0);near(panel.payoutTotals.incoming.total,1240)
    near(panel.payoutTotals.total,before)
    C_Timer.After=after;for _,callback in ipairs(queued) do callback() end
end)

test('combined totals stay consistent across filters native sidebars and the standalone selling panel',function()
    local panel=CombinedPayoutFixture();local expected=panel.payoutTotals.withBags
    panel.showIgnored:SetChecked(true);Click(panel.showIgnored);near(panel.payoutTotals.withBags,expected)
    FP.ShowSellingTools('inventory');near(panel.payoutTotals.withBags,expected)
    for _,mode in ipairs({AuctionHouseFrameDisplayMode.ItemSell,AuctionHouseFrameDisplayMode.Auctions}) do
        AuctionHouseFrame:SetDisplayMode(mode);FP.RefreshSellingUI()
        local side=AuctionHouseFrame.ForeverProfitSellSide
        near(side.payoutTotals.withBags,expected);assert(side.bagTotal.text:find(FP.Money(10000),1,true))
        assert(side.combinedTotal.text==FP.CombinedPayoutText(side.payoutTotals))
        assert(side.withBagsTotal.text==FP.CombinedPayoutText(side.payoutTotals,true))
    end
    FP.ahOpen=false;AuctionHouseFrame:Hide();FP.ShowSellingTools('listed')
    near(FP.frame.selling.payoutTotals.withBags,expected);FP.frame:Hide()
end)

test('compact sidebar scrolling preserves room for the four component balances and both combined totals',function()
    CombinedPayoutFixture();AuctionHouseFrame:SetDisplayMode(AuctionHouseFrameDisplayMode.Auctions);FP.RefreshSellingUI()
    local side=AuctionHouseFrame.ForeverProfitSellSide
    for _,height in ipairs({356,472,576}) do
        side.fpLayoutPanel.resize(height)
        local sequence={side.rows[side.visibleRows],side.total,side.potentialTotal,side.status,
            side.bagTotal,side.combinedTotal,side.withBagsTotal,side.open}
        for i=1,#sequence-1 do
            local _,_,y=sequence[i]:GetPoint(1);local _,_,nextY=sequence[i+1]:GetPoint(1)
            local h=(i==1 or sequence[i]==side.status) and sequence[i]:GetHeight() or 14
            assert(-y+h<-nextY,'money summary overlaps the following control')
        end
    end
end)

C_AuctionHouse,GetMoney,GetServerTime,GetInboxText=originalAPI,originalMoney,originalServerTime,originalInboxText
FP.nextPayoutDraw=nil;FP.mailOpen=false;FP.ahOpen=false
if AuctionHouseFrame then AuctionHouseFrame:Hide() end
if FP.frame then FP.frame:Hide() end
