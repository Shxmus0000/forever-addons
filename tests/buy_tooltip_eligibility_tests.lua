local originalAPI, originalInfo = FP.Copy(C_AuctionHouse), C_Item.GetItemInfo
local originalMoney, originalCombat = GetMoney, InCombatLockdown
local originalFind, originalShow = StaticPopup_FindVisible, StaticPopup_Show
local originalTooltip, originalRef, originalProcessor, originalTipInfo = GameTooltip, ItemRefTooltip, TooltipDataProcessor, C_TooltipInfo
local originalShift, originalIcon, originalProhibition = IsShiftKeyDown, C_Item.GetItemIconByID, ITEM_DISENCHANT_NOT_DISENCHANTABLE
local originalDetailed, originalAccess = C_Item.GetDetailedItemLevelInfo, canaccessallvalues

local function line(tip, label)
    for _, row in ipairs(tip.lines) do if TextOnly(row.label) == label then return TextOnly(row.value) end end
end
local function headers(tip)
    local count=0;for _,row in ipairs(tip.lines) do if TextOnly(row.label)=='Forever Profit / per item' then count=count+1 end end
    return count
end
local function commodityQuote(id, unit)
    local quote=FP.NewObservation(key(id));quote.nativeKey,quote.commodity=true,true
    FP.AddListing(quote,unit,100);FP.SaveObservation(FP.FinishObservation(quote))
    return quote
end
local function materialTooltip()
    local _,tip=DisenchantTooltipFixture()
    FACTS[11082]={name='Greater Astral Essence',class=7,quality=2,level=25,sell=0}
    TEST_INV[0]={{itemID=11082,stackCount=7,hyperlink='item:11082',itemKey=key(11082,25)}}
    -- The client treats this level-bearing lookup differently from its actual
    -- commodity response. This reproduces the material identity discrepancy.
    C_AuctionHouse.GetItemKeyInfo=function(k) return {isCommodity=k.itemLevel==0} end
    commodityQuote(11082,2176)
    return tip
end

test('Buy enables after the matching receipt and server readiness without an extra artificial delay',function()
    local s=AuctionBuyFixture();local job=s.start(2)
    s.buy();s.ready=false;s.ack(101);near(job.done,1)
    assert(not FP.dealBuyFrame.buy.enabled);assert(FP.dealBuyFrame.buy:GetText()=='Waiting for AH...')
    s.tick(.05);assert(not FP.dealBuyFrame.buy.enabled);near(#s.buys,1)
    s.ready=true;s.tick(.05);assert(FP.dealBuyFrame.buy.enabled)
    Click(FP.dealBuyFrame.buy);assert(s.popup:IsShown() and s.popup.data.auctionID==102)
    near(#s.buys,1);s.accept();near(#s.buys,2);FP.StopDealBuy()
end)

test('server throttling disables Buy and readiness enables it without a probing click',function()
    local s=AuctionBuyFixture();s.start(2);s.ready=false;FP.DealBuyTick()
    assert(not FP.dealBuyFrame.buy.enabled and FP.dealBuyFrame.message:GetText():find('enable automatically',1,true))
    for _=1,3 do s.tick(.1) end;assert(not s.popup);near(#s.buys,0)
    s.ready=true;s.tick(.1);assert(FP.dealBuyFrame.buy.enabled)
    Click(FP.dealBuyFrame.buy);assert(s.popup:IsShown());near(#s.buys,0);FP.StopDealBuy()
end)

test('a readiness race changes to waiting without queuing an automatic buyout',function()
    local s=AuctionBuyFixture();s.start(2);assert(FP.dealBuyFrame.buy.enabled)
    s.ready=false;Click(FP.dealBuyFrame.buy)
    assert(not FP.dealBuyFrame.buy.enabled and not s.popup)
    s.ready=true;s.tick(.1);assert(FP.dealBuyFrame.buy.enabled and not s.popup)
    Click(FP.dealBuyFrame.buy);assert(s.popup:IsShown());near(#s.buys,0);FP.StopDealBuy()
end)

test('readiness checks do not repeatedly rebuild the purchase panel or enumerate auction rows',function()
    local s=AuctionBuyFixture();s.start(2)
    local text,read=FP.dealBuyFrame.buy.SetText,C_AuctionHouse.GetItemSearchResultInfo
    local writes,reads=0,0
    FP.dealBuyFrame.buy.SetText=function(self,...) writes=writes+1;return text(self,...) end
    C_AuctionHouse.GetItemSearchResultInfo=function(...) reads=reads+1;return read(...) end
    for _=1,20 do s.tick(.1) end;near(writes,0);near(reads,0)
    s.ready=false;s.tick(.1);near(writes,1)
    for _=1,20 do s.tick(.1) end;near(writes,1);near(reads,0)
    s.ready=true;s.tick(.1);near(writes,2);near(reads,0)
    FP.dealBuyFrame.buy.SetText=text;C_AuctionHouse.GetItemSearchResultInfo=read;FP.StopDealBuy()
end)

test('a quote that expires during a server wait cannot reenable Buy with stale prices',function()
    local s=AuctionBuyFixture();s.start(2);s.ready=false;s.tick(31)
    s.ready=true;s.tick();assert(FP.dealBuy.phase=='paused' and not FP.dealBuyFrame.buy.enabled)
    assert(not s.popup);near(#s.buys,0);FP.StopDealBuy()
end)

test('DE and vendor helpers share the same readiness gate as ordinary quantity buying',function()
    for _,mode in ipairs({'disenchant','vendor'}) do
        local s=DealBuyFixture()
        if mode=='vendor' then
            FACTS[90001].sell=1000
            FP.market.vendorDeals.rows[s.identity]={key=s.key,link='item:90001',name='Vendor item'}
            assert(FP.StartDealBuy(s.identity,2,'vendor'));s.responses()
        else s.start(2) end
        s.ready=false;FP.DealBuyTick();assert(not FP.dealBuyFrame.buy.enabled)
        s.ready=true;s.tick(.1);assert(FP.dealBuyFrame.buy.enabled)
        Click(FP.dealBuyFrame.buy);assert(s.popup:IsShown());near(#s.buys,0);FP.StopDealBuy()
    end
end)

test('bulk vendor purchases wait for readiness before one click opens the native commodity confirmation',function()
    local s=VendorBuyFixture(true);s.start(3);s.ready=false;FP.DealBuyTick()
    assert(not FP.dealBuyFrame.buy.enabled and not s.commodityPopup:IsShown())
    s.ready=true;s.tick(.1);Click(FP.dealBuyFrame.buy)
    assert(s.commodityPopup:IsShown());near(s.quoteRequests,1);near(#s.buys,0);FP.StopDealBuy()
end)

test('a bag hover cannot erase Greater Astral Essence commodity classification or its price',function()
    local tip=materialTooltip();local known=FP.AccountPlanning().auctionKeys[11082]
    tip:SetBagItem(0,1);near(headers(tip),1);assert(line(tip,'AH sale price')=='21s 76c')
    assert(FP.AccountPlanning().auctionKeys[11082]==known and known.commodity==true)
    near(FP.ItemKey(11082).itemLevel,0);near(FP.GetPrice(11082).unit,2176)
end)

test('repeated bag AH hyperlink and item-ID tooltips retain the same material quote',function()
    local tip=materialTooltip()
    for _=1,3 do
        for _,show in ipairs({function() tip:SetBagItem(0,1) end,function() tip:SetItemKey(11082,25,0) end,
            function() tip:SetHyperlink('item:11082') end,function() tip:SetItemByID(11082) end}) do
            show();near(headers(tip),1);assert(line(tip,'AH sale price')=='21s 76c')
            assert(FP.AccountPlanning().auctionKeys[11082].commodity==true)
        end
    end
end)

test('saved native commodity quotes repair previously erased identity hints without changing price age',function()
    local tip=materialTooltip();local at=FP.GetAuctionPrice(11082).age
    FP.AccountPlanning().auctionKeys[11082]={key=key(11082,25),at=NOW,commodity=nil}
    FP.market.itemKeys[11082]=key(11082,25)
    NOW=NOW+60;tip:SetBagItem(0,1)
    near(FP.GetAuctionPrice(11082).age,at+60);near(FP.ItemKey(11082).itemLevel,0)
    near(FP.GetPrice(11082,nil,'reagent').unit,2176);assert(line(tip,'AH sale price')=='21s 76c')
end)

test('saved commodity hints work away from the AH even when auction metadata is unavailable',function()
    local tip=materialTooltip();FP.ahOpen=false
    local api=C_AuctionHouse;C_AuctionHouse=nil
    tip:SetItemKey(11082,25,0);assert(line(tip,'AH sale price')=='21s 76c')
    near(FP.ItemKey(11082).itemLevel,0);C_AuctionHouse=api
end)

test('unknown native reads preserve confirmed noncommodity identities and do not adopt zero-level gear quotes',function()
    materialTooltip();FACTS[5764]={name='Green Silk Pack',class=1,level=25,sell=100}
    FP.RememberAuctionKey(key(5764,42),false)
    FP.RememberAuctionKey(key(5764,25),nil,true);near(FP.ItemKey(5764).itemLevel,42)
    local quote=FP.NewObservation(key(200));quote.nativeKey=true;quote.commodity=false
    FP.AddListing(quote,1,10);FP.SaveObservation(FP.FinishObservation(quote))
    assert(not FP.GetAuctionPrice(200,nil,key(200,25,7)))
    assert(FP.AuctionKey(key(11082,25,7)).itemSuffix==7)
end)

test('untyped observations preserve a previously confirmed commodity response',function()
    materialTooltip();FP.RememberAuctionKey(key(11082,25))
    assert(FP.AccountPlanning().auctionKeys[11082].commodity==true)
    near(FP.AccountPlanning().auctionKeys[11082].key.itemLevel,0)
    near(FP.GetAuctionPrice(11082,nil,key(11082,25)).unit,2176)
end)

test('material hovers cannot remove prices from disenchant returns',function()
    local _,tip=DisenchantTooltipFixture()
    C_AuctionHouse.GetItemKeyInfo=function(k) return {isCommodity=k.itemLevel==0} end
    commodityQuote(10998,500)
    TEST_INV[0][2]={itemID=10998,stackCount=3,hyperlink='item:10998',itemKey=key(10998,20)}
    tip:SetBagItem(0,2);assert(line(tip,'AH sale price')=='5s 0c')
    tip:SetItemKey(200,25,0);assert(line(tip,'Disenchant value after AH cut')=='~5s 58c')
    near(FP.GetPrice(10998).unit,500)
end)

test('a material scan updates the open tooltip once without losing its identity or duplicating content',function()
    local tip=materialTooltip();tip:SetBagItem(0,1);commodityQuote(11082,2100)
    FP.RefreshBagTooltip();CLOCK=CLOCK+.3;FP.BagTooltipTick()
    near(headers(tip),1);assert(line(tip,'AH sale price')=='21s 0c')
    assert(FP.AccountPlanning().auctionKeys[11082].commodity==true)
end)

test('selling bag reads keep the same canonical commodity identity as tooltips and scans',function()
    SellingFixture();FACTS[11082]={class=7,level=25,sell=0}
    SALE_BAGS={{id=11082,level=25,count=7}};commodityQuote(11082,2176)
    local rows=FP.CarriedSaleItems();near(#rows,1);near(rows[1].key.itemLevel,0)
    local assessed=FP.AssessSaleItem(rows[1],{});near(assessed.price,2176)
    assert(FP.AccountPlanning().auctionKeys[11082].commodity==true)
end)

test('crafted Magic and Mystic wand exceptions have no disenchant outputs even without tooltip data',function()
    SellingFixture();C_TooltipInfo=nil;ITEM_DISENCHANT_NOT_DISENCHANTABLE=nil
    for _,id in ipairs({11287,11288,11289,11290}) do
        FACTS[id]={name='Crafted wand',class=2,subclass=19,quality=2,level=23,equip='INVTYPE_RANGEDRIGHT'}
        local estimate,reason=FP.DisenchantEstimate(key(id,23))
        assert(not estimate and reason=='This item cannot be disenchanted.')
        near(#FP.DisenchantMaterials(key(id,23)),0)
    end
end)

test('other eligible wands still receive disenchant estimates',function()
    SellingFixture();FACTS[5207]={name='Opaque Wand',class=2,subclass=19,quality=2,level=20,equip='INVTYPE_RANGEDRIGHT'}
    local model=FP.DisenchantOutcomes(key(5207,20));assert(model and #model.outcomes==3)
    assert(not FP.IsDisenchantExcluded(5207))
end)

test('Greater Magic Wand tooltips retain AH and vendor prices without DE outputs or profit',function()
    local _,tip=DisenchantTooltipFixture()
    FACTS[11288]={name='Greater Magic Wand',class=2,quality=2,level=23,sell=1,equip='INVTYPE_RANGEDRIGHT'}
    C_AuctionHouse.GetItemKeyInfo=function() return {isCommodity=false} end
    save(11288,214,5,23);SHIFT=true;tip:SetItemKey(11288,23,0)
    near(headers(tip),1);assert(line(tip,'AH sale price')=='2s 14c');assert(line(tip,'Vendor sale')=='0s 1c')
    assert(not line(tip,'Avg DE profit / item') and not line(tip,'Expected profit / 100 DE'))
    assert(not line(tip,'Strange Dust'))
end)

test('new DE scans skip crafted wand exceptions before requiring item metadata',function()
    SellingFixture();local scan=FP.NewDisenchantDealScan()
    for _,id in ipairs({11287,11288,11289,11290}) do
        FACTS[id]={loading=true};FP.CollectDisenchantDeal(scan,key(id,23),nil,3,100,false)
    end
    assert(next(scan.groups)==nil)
end)

test('cached excluded wand deals cannot be displayed rechecked or offered for DE buying',function()
    local s=DisenchantDealsFixture();s.finish();local db=FP.market.disenchantDeals
    local id=FP.KeyString(key(11288,23));local row=FP.Copy(next(db.rows) and select(2,next(db.rows)))
    assert(row);row.identity,row.itemID,row.key=id,11288,key(11288,23)
    db.rows[id]=row;db.groups[id]={key=row.key,link='item:11288',name='Greater Magic Wand',materialIDs={10940}}
    for _,r in ipairs(FP.DisenchantDealRows('',0,false)) do assert(r.itemID~=11288) end
    assert(not FP.FindDisenchantDeal(id));assert(not FP.RecheckDisenchantDeals(id))
    local previous=FP.dealBuy;assert(not FP.StartDealBuy(id,1,'disenchant'));assert(FP.dealBuy==previous)
    assert(not FP.scanner.job)
end)

test('wand exclusions do not prevent ordinary AH buying or vendor buying',function()
    local s=AuctionBuyFixture();FACTS[11288]={name='Greater Magic Wand',class=2,quality=2,level=23,sell=1,gear=true}
    assert(FP.StartAuctionItemBuy(key(11288,23),1));FP.StopDealBuy()
    local id=FP.KeyString(key(11288,23));FP.market.vendorDeals.rows[id]={key=key(11288,23),name='Greater Magic Wand'}
    assert(FP.StartDealBuy(id,1,'vendor'));FP.StopDealBuy()
end)

test('malformed optional tooltip text cannot suppress all item information',function()
    local _,tip=DisenchantTooltipFixture()
    ITEM_DISENCHANT_NOT_DISENCHANTABLE='Cannot be disenchanted'
    C_TooltipInfo.GetHyperlink=function() return {lines={{leftText=17},{rightText='Ordinary line'}}} end
    local model=FP.DisenchantOutcomes(key(200,25),'item:200');assert(model)
    tip:SetBagItem(0,1);near(headers(tip),1)
end)

C_AuctionHouse=originalAPI;C_Item.GetItemInfo=originalInfo
GetMoney,InCombatLockdown,StaticPopup_FindVisible,StaticPopup_Show=originalMoney,originalCombat,originalFind,originalShow
GameTooltip,ItemRefTooltip,TooltipDataProcessor,C_TooltipInfo=originalTooltip,originalRef,originalProcessor,originalTipInfo
IsShiftKeyDown,C_Item.GetItemIconByID,ITEM_DISENCHANT_NOT_DISENCHANTABLE=originalShift,originalIcon,originalProhibition
C_Item.GetDetailedItemLevelInfo,canaccessallvalues=originalDetailed,originalAccess
FP.bagTooltipProcessor,FP.tooltipRefreshDue,FP.scanner.job,FP.scanner.hooked=nil,nil,nil,nil;FP.ScannerHooks()
if AuctionHouseFrame then AuctionHouseFrame:Hide() end
