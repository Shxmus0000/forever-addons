local originalAPI,originalInfo=FP.Copy(C_AuctionHouse),C_Item.GetItemInfo
local originalMoney,originalFullName,originalRequest=GetMoney,UnitFullName,C_Item.RequestLoadItemDataByID
local S=FP.scanner

function CommodityUndercutFixture(itemID)
    local s=ScanDurabilityFixture();s.itemID=itemID or 10940;s.complete=true;s.cached=false
    FACTS[s.itemID]={name='Enchanting material',class=7,level=10,sell=25}
    Enum.AuctionStatus={Active=0,Sold=1}
    s.owned={{auctionID=91,itemKey=key(s.itemID),buyoutAmount=400,quantity=20,status=0},
        {auctionID=92,itemKey=key(s.itemID),buyoutAmount=20,quantity=20,status=0}}
    FP.LedgerDB().auctions={}
    C_AuctionHouse.GetOwnedAuctions=function() return s.owned end
    C_AuctionHouse.SendSearchQuery=function(k,sorts,separate)
        s.sent[#s.sent+1]=k.itemID;s.separate=separate
    end
    C_AuctionHouse.HasSearchResults=function(k) return k.itemID==s.itemID and s.cached end
    C_AuctionHouse.HasFullCommoditySearchResults=function() return s.complete end
    C_AuctionHouse.GetNumCommoditySearchResults=function() return 3 end
    C_AuctionHouse.GetCommoditySearchResultInfo=function(_,i)
        if i==1 then return {unitPrice=20,quantity=20,numOwnerItems=20,
            containsOwnerItem=true,containsAccountItem=false,auctionID=s.separate and 92 or 502} end
        if i==2 then return {unitPrice=350,quantity=30,numOwnerItems=0,
            containsOwnerItem=false,containsAccountItem=false,auctionID=900} end
        return {unitPrice=400,quantity=20,numOwnerItems=20,
            containsOwnerItem=true,containsAccountItem=false,auctionID=s.separate and 91 or 501}
    end
    S.hooked=nil;FP.ScannerHooks()
    function s.start() assert(FP.StartListedScan(false));return S.job end
    function s.updated() s.cached=true;events.dispatch(nil,'COMMODITY_SEARCH_RESULTS_UPDATED',s.itemID) end
    function s.received() s.cached=true;events.dispatch(nil,'COMMODITY_SEARCH_RESULTS_RECEIVED') end
    function s.finishCompanion()
        local other = FP.EssenceCounterpart(s.itemID)
        if not other then return end
        local job=S.job;assert(job and job.current.itemID==other);near(job.done,1)
        local has,num,info=C_AuctionHouse.HasSearchResults,C_AuctionHouse.GetNumCommoditySearchResults,C_AuctionHouse.GetCommoditySearchResultInfo
        C_AuctionHouse.HasSearchResults=function(k) return k.itemID==other or has(k) end
        C_AuctionHouse.GetNumCommoditySearchResults=function(id) if id==other then return 1 end;return num(id) end
        C_AuctionHouse.GetCommoditySearchResultInfo=function(id,i)
            if id==other then return {itemID=other,unitPrice=100,quantity=20,numOwnerItems=0,containsOwnerItem=false,containsAccountItem=false} end
            return info(id,i)
        end
        events.dispatch(nil,'COMMODITY_SEARCH_RESULTS_UPDATED',other);s.tick()
        near(job.done,2);assert(job.completed);near(FP.GetAuctionPrice(other).unit,100)
    end
    return s
end

test('undercut scans separate owned dust essence and shard listings from aggregated price bands',function()
    for _,id in ipairs({10940,11083,11137,11176,10938,10978}) do
        local s=CommodityUndercutFixture(id);local job=s.start();assert(s.separate==true);near(#job.targets,FP.EssenceCounterpart(id) and 2 or 1)
        s.updated();s.tick();s.finishCompanion();assert(job.completed);near(job.failures,0)
        local expensive=FP.AuctionCompetition(s.owned[1]);near(expensive.unit,400);near(expensive.cheaper,30);near(expensive.lowest,350)
        local cheap=FP.AuctionCompetition(s.owned[2]);near(cheap.unit,20);near(cheap.cheaper,0)
        near(FP.GetAuctionPrice(id).unit,350);near(FP.GetAuctionPrice(id).quantity,30)
    end
end)

test('commodity readiness after an initial partial response completes undercut prices without another query',function()
    local s=CommodityUndercutFixture();s.complete=false;local job=s.start()
    s.updated();near(job.done,0);assert(job.more=='commodity')
    s.complete=true;s.received();s.tick();assert(job.completed);near(job.done,1);near(job.failures,0);near(#s.sent,1)
    near(FP.AuctionCompetition(s.owned[1]).cheaper,30);near(FP.GetAuctionPrice(s.itemID).unit,350)
end)

test('first commodity receipt can finish an initially empty cache without a keyed update',function()
    local s=CommodityUndercutFixture();local job=s.start();assert(job.coldCommodity)
    s.received();s.tick();assert(job.completed);near(job.done,1);near(FP.GetAuctionPrice(s.itemID).unit,350)
end)

test('an unkeyed receipt cannot refresh a previously cached commodity or an unrelated target',function()
    local s=CommodityUndercutFixture();s.cached=true;save(s.itemID,999);local job=s.start()
    assert(not job.coldCommodity);s.received();near(job.done,0);near(FP.GetAuctionPrice(s.itemID).unit,999)
    events.dispatch(nil,'COMMODITY_SEARCH_RESULTS_UPDATED',99999);s.received();near(job.done,0)
    s.updated();near(job.done,1);FP.CancelScan()
end)

test('a commodity receipt while another search owns the channel cannot complete the paused target',function()
    local s=CommodityUndercutFixture();s.complete=false;local job=s.start();s.updated()
    C_AuctionHouse.SendSearchQuery(key(99999),{},false);assert(job.external)
    s.complete=true;s.received();near(job.done,0)
    FP.ScanForegroundEvent('item',99999,true);s.tick();assert(job.external)
    AuctionHouseFrame:SetDisplayMode(FP.sellingMode);s.tick();assert(not job.external and not job.commodityResponse)
    s.received();near(job.done,0);s.updated();near(job.done,1);FP.CancelScan()
end)

test('commodity pages still require every page before replacing prices or competition',function()
    local s=CommodityUndercutFixture();save(s.itemID,999);s.complete=false;local job=s.start()
    s.updated();s.received();near(job.done,0);near(FP.GetAuctionPrice(s.itemID).unit,999)
    assert(not FP.listed.snapshots[FP.KeyString(key(s.itemID))])
    local pages=0;C_AuctionHouse.RequestMoreCommoditySearchResults=function(id) near(id,s.itemID);pages=pages+1 end
    s.tick();near(pages,1);s.received();near(job.done,0)
    s.complete=true;s.received();s.tick();near(job.done,1);near(job.failures,0);near(pages,1)
end)

test('missing own quantities retain earlier prices until the commodity data is complete',function()
    local s=CommodityUndercutFixture();save(s.itemID,999)
    local get=C_AuctionHouse.GetCommoditySearchResultInfo
    C_AuctionHouse.GetCommoditySearchResultInfo=function(id,i)
        local row=get(id,i);if i==1 then row.numOwnerItems=nil end;return row
    end
    local job=s.start();s.updated();assert(job.readRetry);near(job.done,0);near(FP.GetAuctionPrice(s.itemID).unit,999)
    C_AuctionHouse.GetCommoditySearchResultInfo=get;s.received();s.tick()
    assert(job.completed);near(FP.GetAuctionPrice(s.itemID).quantity,30);near(FP.AuctionCompetition(s.owned[1]).cheaper,30)
end)

test('confirmed commodity posts resolve ambiguous grouped prices without guessing from observed auctions',function()
    local s=CommodityUndercutFixture();s.updated();local own=s.owned[1]
    assert(FP.AuctionCompetition(own).status=='Own price unresolved / rescan')
    local posted={itemID=s.itemID,itemKey=key(s.itemID),commodity=true,quantity=20,buyout=8000}
    FP.LedgerDB().auctions[91]=posted
    local state=FP.AuctionCompetition(own);near(state.unit,400);near(state.cheaper,30)
    own.quantity=15;near(FP.AuctionCompetition(own).unit,400)
    own.buyoutAmount=6000;near(FP.AuctionCompetition(own).unit,400)
    own.quantity,own.buyoutAmount=20,400
    posted.observed=true;assert(FP.AuctionCompetition(own).unit==nil)
    posted.observed=nil;posted.itemID=1;assert(FP.AuctionCompetition(own).unit==nil)
    posted.itemID=s.itemID;posted.itemKey=key(s.itemID,20,3);assert(FP.AuctionCompetition(own).unit==nil)
    posted.itemKey=key(s.itemID);own.buyoutAmount=7000;assert(FP.AuctionCompetition(own).unit==nil)
end)

test('a matched live owned auction takes precedence over an old posting price',function()
    local s=CommodityUndercutFixture();s.start();s.updated()
    FP.LedgerDB().auctions[91]={itemID=s.itemID,commodity=true,quantity=20,buyout=400}
    near(FP.AuctionCompetition(s.owned[1]).unit,400);FP.CancelScan()
end)

test('late commodity receipts cannot complete the next target or revive a cancelled scan',function()
    local s=CommodityUndercutFixture();s.owned[#s.owned+1]={auctionID=93,itemKey=key(11083),buyoutAmount=100,quantity=1,status=0}
    local job=s.start();s.updated();s.tick();near(job.done,1);near(job.current.itemID,11083)
    s.received();near(job.done,1);FP.CancelScan();s.received();assert(not S.job)
end)

C_AuctionHouse=originalAPI;C_Item.GetItemInfo=originalInfo
GetMoney,UnitFullName,C_Item.RequestLoadItemDataByID=originalMoney,originalFullName,originalRequest
S.job,S.lateFull,S.hooked=nil,nil,nil;FP.ScannerHooks()
if AuctionHouseFrame then AuctionHouseFrame:Hide() end
