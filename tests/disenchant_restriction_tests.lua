local oldAPI,oldInfo=C_AuctionHouse,C_Item.GetItemInfo
local oldTip,oldRef,oldProcessor,oldTipInfo=GameTooltip,ItemRefTooltip,TooltipDataProcessor,C_TooltipInfo
local oldCosmetic,oldText,oldConjured,oldQuest=C_Item.IsCosmeticItem,ITEM_DISENCHANT_NOT_DISENCHANTABLE,ITEM_CONJURED,ITEM_BIND_QUEST
local oldMoney,oldCombat,oldFind,oldShow=GetMoney,InCombatLockdown,StaticPopup_FindVisible,StaticPopup_Show
local oldShift,oldIcon,oldDetailed,oldAccess=IsShiftKeyDown,C_Item.GetItemIconByID,C_Item.GetDetailedItemLevelInfo,canaccessallvalues

local function fixture()
    SellingFixture();C_TooltipInfo=nil;C_Item.IsCosmeticItem=nil;canaccessallvalues=nil
    ITEM_DISENCHANT_NOT_DISENCHANTABLE='Cannot be disenchanted'
    ITEM_CONJURED='Conjured Item';ITEM_BIND_QUEST='Quest Item';FP.ClearDisenchantEligibility()
    FACTS[90001]={name='Eligible armor',quality=2,class=4,level=20,equip='INVTYPE_CHEST',sell=90,gear=true}
    return key(90001,20)
end

local function label(tip,text)
    for _,line in ipairs(tip.lines) do if TextOnly(line.label)==text then return TextOnly(line.value) end end
end

-- These are independently selected real records from the installed build's
-- ItemSparse, covering armor, jewelry, weapons, cosmetics and conjured items.
for _,example in ipairs({{4614,'Pendant of Myzrael'},{12584,"Grand Marshal's Longsword"},
    {19972,'Lucky Fishing Hat'},{20406,'Twilight Cultist Mantle'},{20407,'Twilight Cultist Robe'},
    {20408,'Twilight Cultist Cowl'},{12185,"Bloodsail Admiral's Hat"},{1254,'Lesser Firestone'},
    {276203,'Primitive Fishing Pole'}}) do
    test('client data excludes '..example[2]..' before item metadata loads',function()
        fixture();local id=example[1];FACTS[id]={loading=true}
        assert(FP.IsDisenchantExcluded(id))
        local eligible,reason=FP.DisenchantEligibility(key(id,20))
        assert(eligible==false and reason=='This item cannot be disenchanted.')
        assert(not FP.DisenchantOutcomes(key(id,20)));near(#FP.DisenchantMaterials(key(id,20)),0)
        local scan=FP.NewDisenchantDealScan();FP.CollectDisenchantDeal(scan,key(id,20),nil,1,1,false)
        assert(next(scan.groups)==nil)
    end)
end

test('restriction data does not blanket-exclude valid wands engineering gear fishing poles or BoP equipment',function()
    fixture()
    for _,id in ipairs({5207,4385,10504,19022,19970}) do
        assert(not FP.IsDisenchantExcluded(id))
        FACTS[id]={quality=2,class=2,level=20,equip='INVTYPE_2HWEAPON',bind=1}
        assert(FP.DisenchantOutcomes(key(id,20)))
    end
end)

test('quest-bound and cosmetic armor are rejected without excluding ordinary soulbound gear',function()
    local k=fixture()
    FACTS[90001].bind=4;assert(FP.DisenchantEligibility(k)==false)
    FACTS[90001].bind=1;assert(FP.DisenchantEligibility(k)==true)
    FACTS[90001].subclass=5;assert(FP.DisenchantEligibility(k)==false)
    FACTS[90001].subclass=1;FACTS[90001].equip='INVTYPE_NON_EQUIP_IGNORE';assert(FP.DisenchantEligibility(k)==false)
end)

test('live cosmetic API excludes new items absent from the bundled client data',function()
    local k=fixture();local checked
    C_Item.IsCosmeticItem=function(ref) checked=ref;return true end
    assert(not FP.DisenchantEstimate(k,'item:90001'));assert(checked=='item:90001')
    C_Item.IsCosmeticItem=function() return false end;assert(FP.DisenchantOutcomes(k))
    C_Item.IsCosmeticItem=nil
end)

test('localized conjured and quest markers reject new client items without matching flavor text',function()
    local k=fixture();ITEM_CONJURED='Objet invoque';ITEM_BIND_QUEST='Objet de quete'
    local message
    C_TooltipInfo={GetItemByID=function() return {lines={{leftText='Armor'},{rightText=message}}} end}
    for _,text in ipairs({ITEM_CONJURED,ITEM_BIND_QUEST}) do
        message='|cffff0000'..text..'|r';assert(FP.DisenchantEligibility(k)==false)
    end
    message='A story about '..ITEM_CONJURED;assert(FP.DisenchantEligibility(k)==true)
end)

test('item-key eligibility reads the exact AH variant and keeps cached variants separate',function()
    fixture();local calls=0
    C_TooltipInfo={GetItemKey=function(id,level,suffix)
        near(id,90001);near(level,20);calls=calls+1
        return {lines={{leftText=suffix==7 and ITEM_DISENCHANT_NOT_DISENCHANTABLE or 'Armor'}}}
    end,GetItemByID=function() error('A base-item tooltip must not replace an AH variant') end}
    assert(FP.DisenchantEligibility(key(90001,20,7),nil,nil,'cached')==false)
    assert(FP.DisenchantEligibility(key(90001,20,8),nil,nil,'cached')==true)
    for _=1,20 do assert(FP.DisenchantEligibility(key(90001,20,7),nil,nil,'cached')==false) end
    near(calls,2)
end)

test('unavailable tooltip data remains unknown and recovers without a permanent exclusion',function()
    local k=fixture();local loaded=false
    C_TooltipInfo={GetItemByID=function() if loaded then return {lines={{leftText='Armor'}}} end end}
    local model,reason=FP.DisenchantOutcomes(k);assert(not model and reason=='Item data is loading.')
    loaded=true;assert(FP.DisenchantOutcomes(k));assert(not FP.IsDisenchantExcluded(k.itemID))
end)

test('an unreadable tooltip never becomes a positive eligibility result or breaks other prices',function()
    local k=fixture()
    for _,data in ipairs({false,{}, {lines={}}, {lines={false,17,{leftText=17}}}}) do
        C_TooltipInfo={GetItemByID=function() return data end}
        local ok,eligible=pcall(FP.DisenchantEligibility,k);assert(ok and eligible==nil)
    end
end)

test('client eligibility checks are reused on redraw and invalidated when item data arrives',function()
    local k=fixture();local calls,blocked=0,false
    C_TooltipInfo={GetItemByID=function()
        calls=calls+1;return {lines={{leftText=blocked and ITEM_DISENCHANT_NOT_DISENCHANTABLE or 'Armor'}}}
    end}
    for _=1,30 do assert(FP.DisenchantEligibility(k,nil,nil,'cached')==true) end
    near(calls,1);blocked=true
    events.dispatch(nil,'GET_ITEM_INFO_RECEIVED',90001,true)
    assert(FP.DisenchantEligibility(k,nil,nil,'cached')==false);near(calls,2)
    blocked=false;CLOCK=CLOCK+11;assert(FP.DisenchantEligibility(k,nil,nil,'cached')==true);near(calls,3)
end)

test('a readable item name cannot turn a protected restriction line into positive eligibility',function()
    local k=fixture();local secret={}
    canaccessallvalues=function(value) return value~=secret end
    C_TooltipInfo={GetItemByID=function() return {lines={{leftText='Armor'},{leftText=secret}}} end}
    assert(FP.DisenchantEligibility(k)==nil)
    C_TooltipInfo.GetItemByID=function() return {lines={{leftText='Armor'},secret}} end
    assert(FP.DisenchantEligibility(k)==nil)
    canaccessallvalues=nil
end)

test('an explicit readable prohibition still blocks when another tooltip line is protected',function()
    local k=fixture();local secret={}
    canaccessallvalues=function(value) return value~=secret end
    C_TooltipInfo={GetItemByID=function() return {lines={{leftText=ITEM_DISENCHANT_NOT_DISENCHANTABLE},{leftText=secret}}} end}
    assert(FP.DisenchantEligibility(k)==false)
    canaccessallvalues=nil
end)

test('fresh unknown tooltip data discards a previously eligible cached result',function()
    local k=fixture();local loaded=true
    C_TooltipInfo={GetItemByID=function() if loaded then return {lines={{leftText='Armor'}}} end end}
    assert(FP.DisenchantEligibility(k,nil,nil,'cached')==true)
    loaded=false;assert(FP.DisenchantEligibility(k)==nil)
    assert(FP.DisenchantEligibility(k,nil,nil,'cached')==nil)
end)

test('recorded disenchant samples cannot override an item prohibition',function()
    fixture();local k=key(20406,60)
    local market=ForeverProfitAccountDB.markets[FP.marketKey];market.outcomes=market.outcomes or {}
    market.outcomes[FP.KeyString(k)]={count=100,materials={[16204]=1000}}
    assert(not FP.DisenchantOutcomes(k));near(#FP.DisenchantMaterials(k),0)
    near(market.outcomes[FP.KeyString(k)].count,100)
end)

test('full scans exclude restricted non-wand equipment while retaining a legitimate DE deal',function()
    local s=DisenchantDealsFixture({{id=90001,buyout=100},{id=20406,buyout=1},{id=19972,buyout=1}})
    for _,id in ipairs({20406,19972}) do FACTS[id]={name='Restricted armor',quality=2,class=4,level=20,equip='INVTYPE_HEAD',gear=true} end
    s.finish();local rows=FP.DisenchantDealRows();near(#rows,1);near(rows[1].itemID,90001)
    assert(not FP.market.disenchantDeals.groups[FP.KeyString(key(20406,20))])
    assert(not FP.market.disenchantDeals.groups[FP.KeyString(key(19972,20))])
end)

test('cached non-wand deal rows cannot be displayed opened rechecked or bought for DE',function()
    local s=DisenchantDealsFixture();s.finish();local db=FP.market.disenchantDeals
    local base=FP.Copy(FP.DisenchantDealRows()[1])
    for _,id in ipairs({20406,19972,4614}) do
        local row=FP.Copy(base);row.key=key(id,20);row.itemID=id;row.link='item:'..id;row.identity=FP.KeyString(row.key)
        db.rows[row.identity]=row;db.groups[row.identity]={key=row.key,link=row.link,name='Restricted',materialIDs={10940}}
        near(#FP.DisenchantDealRows(),1)
        assert(not FP.FindDisenchantDeal(row.identity));assert(not FP.RecheckDisenchantDeals(row.identity))
        assert(not FP.StartDealBuy(row.identity,1));assert(not FP.scanner.job)
    end
end)

test('new client prohibitions invalidate cached profit when a fresh estimate is read',function()
    local s=DisenchantDealsFixture();s.finish();local id=FP.DisenchantDealRows()[1].identity
    local blocked=false
    C_TooltipInfo={GetHyperlink=function() return {lines={{leftText=blocked and 'Cannot be disenchanted' or 'Armor'}}} end}
    ITEM_DISENCHANT_NOT_DISENCHANTABLE='Cannot be disenchanted'
    near(#FP.DisenchantDealRows(),1);blocked=true
    assert(not FP.DisenchantEstimate(key(90001,20),'item:90001'))
    near(#FP.DisenchantDealRows(),0)
    assert(not FP.FindDisenchantDeal(id));assert(not FP.RecheckDisenchantDeals(id));assert(not FP.StartDealBuy(id,1))
end)

test('a late client prohibition stops the purchase helper before opening a confirmation',function()
    local s=DealBuyFixture();local job=s.start(1);assert(job.phase=='ready')
    ITEM_DISENCHANT_NOT_DISENCHANTABLE='Cannot be disenchanted'
    C_TooltipInfo={GetHyperlink=function() return {lines={{leftText=ITEM_DISENCHANT_NOT_DISENCHANTABLE}}} end}
    assert(not FP.BuyNextDealAuction());assert(job.phase=='paused' and not job.plan)
    assert(not s.popup or not s.popup:IsShown());near(#s.buys,0)
end)

test('non-wand restricted item tooltips keep AH and vendor values but omit all DE projections',function()
    local _,tip=DisenchantTooltipFixture()
    FACTS[20406]={name='Twilight Cultist Mantle',quality=2,class=4,level=20,equip='INVTYPE_SHOULDER',sell=80}
    save(20406,100,5,20);SHIFT=true;tip:SetItemKey(20406,20,0)
    assert(label(tip,'AH sale price')=='1s 0c');assert(label(tip,'Vendor sale')=='0s 80c')
    assert(not label(tip,'Avg DE profit / item') and not label(tip,'Expected profit / 100 DE'))
    assert(not label(tip,'Disenchant value after AH cut') and not label(tip,'Strange Dust'))
end)

test('item restrictions leave ordinary quantity buying and vendor deals available',function()
    local s=AuctionBuyFixture();FACTS[20406]={name='Twilight Cultist Mantle',class=4,quality=2,level=20,sell=80,gear=true}
    assert(FP.StartAuctionItemBuy(key(20406,20),1));FP.StopDealBuy()
    local id=FP.KeyString(key(20406,20));FP.market.vendorDeals.rows[id]={key=key(20406,20),name='Twilight Cultist Mantle'}
    assert(FP.StartDealBuy(id,1,'vendor'));FP.StopDealBuy()
end)

C_AuctionHouse,C_Item.GetItemInfo=oldAPI,oldInfo
GameTooltip,ItemRefTooltip,TooltipDataProcessor,C_TooltipInfo=oldTip,oldRef,oldProcessor,oldTipInfo
C_Item.IsCosmeticItem,ITEM_DISENCHANT_NOT_DISENCHANTABLE,ITEM_CONJURED,ITEM_BIND_QUEST=oldCosmetic,oldText,oldConjured,oldQuest
GetMoney,InCombatLockdown,StaticPopup_FindVisible,StaticPopup_Show=oldMoney,oldCombat,oldFind,oldShow
IsShiftKeyDown,C_Item.GetItemIconByID,C_Item.GetDetailedItemLevelInfo,canaccessallvalues=oldShift,oldIcon,oldDetailed,oldAccess
FP.bagTooltipProcessor,FP.tooltipRefreshDue,FP.scanner.job,FP.scanner.hooked=nil,nil,nil,nil
FP.ClearDisenchantEligibility();FP.ScannerHooks()
if AuctionHouseFrame then AuctionHouseFrame:Hide() end
