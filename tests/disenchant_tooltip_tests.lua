local oldTooltip,oldRef,oldProcessor,oldInfo,oldShift = GameTooltip,ItemRefTooltip,TooltipDataProcessor,C_TooltipInfo,IsShiftKeyDown
local oldIcon = C_Item.GetItemIconByID

function DisenchantTooltipFixture()
    local recipe,tip=BagTooltipFixture()
    ItemRefTooltip=nil
    C_Item.GetItemIconByID=function(id) return 600000+id end
    C_TooltipInfo.GetHyperlink=function(link)
        local id=tonumber(link:match('item:(%d+)'))
        if id then return {type=0,id=id,hyperlink=link,lines={{leftText=FP.ItemName(id)}}} end
    end
    C_TooltipInfo.GetItemKey=function(id,level,suffix)
        return {type=0,id=id,lines={{leftText=FP.ItemName(id)}}}
    end
    C_TooltipInfo.GetItemByID=function(id)
        return {type=0,id=id,lines={{leftText=FP.ItemName(id)}}}
    end
    C_TooltipInfo.GetRecipeResultItem=function()
        return {type=0,id=200,hyperlink='item:200',lines={{leftText=FP.ItemName(200)}}}
    end
    AddTooltipDataAccessor(tip,'SetItemKey','GetItemKey')
    AddTooltipDataAccessor(tip,'SetItemByID','GetItemByID')
    AddTooltipDataAccessor(tip,'SetRecipeResultItem','GetRecipeResultItem')
    FP.BagTooltipHooks()
    return recipe,tip
end

local function value(rows,label)
    for _,line in ipairs(rows) do if TextOnly(line.label)==label then return TextOnly(line.value) end end
end
local function contains(rows,text)
    for _,line in ipairs(rows) do if TextOnly(line.label..' '..(line.value or '')):find(text,1,true) then return true end end
end
local function headers(tip)
    local n=0;for _,line in ipairs(tip.lines) do if TextOnly(line.label)=='Forever Profit / per item' then n=n+1 end end;return n
end

test('Shift reveals material icons chances ranges prices and profit together',function()
    local _,tip=DisenchantTooltipFixture();SHIFT=true;tip:SetBagItem(0,1)
    near(headers(tip),1)
    assert(value(tip.lines,'Strange Dust')=='75% / 4-6x')
    assert(value(tip.lines,'Lesser Astral Essence')=='15% / 1-2x')
    assert(value(tip.lines,'Small Glimmering Shard')=='10% / 1x')
    assert(contains(tip.lines,'AH 1s 0c / Vendor 0s 1c'))
    for _,name in ipairs({'Strange Dust','Lesser Astral Essence','Small Glimmering Shard'}) do
        local found=false
        for _,line in ipairs(tip.lines) do
            if TextOnly(line.label)==name and line.label:find('|T',1,true) then found=true end
        end
        assert(found,'Missing material icon: '..name)
    end
    assert(value(tip.lines,'Avg DE profit / item')=='+2s 58c (+86.0%)')
    assert(value(tip.lines,'Expected profit / 100 DE')=='+2g 58s 13c')
    assert(contains(tip.lines,'Craft estimate') and contains(tip.lines,'results vary'))
    assert(contains(tip.lines,'375 / 100 DE') and contains(tip.lines,'22.5 / 100 DE') and contains(tip.lines,'10 / 100 DE'))
end)

test('native AH item-key tooltips retain exact suffix prices and use scanned purchase cost',function()
    local _,tip=DisenchantTooltipFixture()
    local quote=FP.NewObservation(key(200,25,7));FP.AddListing(quote,400,50);FP.SaveObservation(FP.FinishObservation(quote))
    SHIFT=true;tip:SetItemKey(200,25,7,15)
    near(headers(tip),1);assert(value(tip.lines,'AH sale price')=='4s 0c')
    assert(value(tip.lines,'DE cost / item')=='4s 0c (Scanned AH)')
    assert(value(tip.lines,'Expected profit / 100 DE')=='+1g 58s 13c')
    tip:SetItemKey(200,25,8,15);assert(value(tip.lines,'AH sale price')=='--')
    assert(contains(tip.lines,'Strange Dust')) -- Yields remain visible without a quote for this variant.
end)

test('hyperlink item-ID and profession-result tooltip contexts display disenchant information',function()
    local _,tip=DisenchantTooltipFixture()
    SHIFT=true
    for _,show in ipairs({function() tip:SetHyperlink('item:200') end,function() tip:SetItemByID(200) end,
        function() tip:SetRecipeResultItem(1001) end}) do
        show();near(headers(tip),1);assert(contains(tip.lines,'75% / 4-6x'))
        assert(value(tip.lines,'Vendor sale')=='0s 50c')
        assert(value(tip.lines,'DE cost / item')=='10s 0c (Scanned AH)')
        assert(value(tip.lines,'Expected profit / 100 DE')=='-4g 41s 88c')
    end
end)

test('scanned tooltip item and material prices ignore manual overrides and merchant buy prices',function()
    local _,tip=DisenchantTooltipFixture()
    FP.market.overrides[200]={unit=1,at=NOW};FP.market.overrides[10940]={unit=50000,at=NOW}
    FP.market.vendors[10998]={unit=1,at=NOW}
    tip:SetItemKey(200,25,0)
    assert(value(tip.lines,'AH sale price')=='10s 0c')
    assert(value(tip.lines,'Disenchant value after AH cut')=='~5s 58c')
    SHIFT=true;tip:SetItemKey(200,25,0)
    assert(contains(tip.lines,'AH 5s 0c / Vendor 0s 1c'))
    near(FP.GetPrice(200).unit,1) -- Existing recipe override preferences are still available.
end)

test('100-disenchant projection preserves fractional expected values and does not pretend to quote 100 available items',function()
    DisenchantTooltipFixture()
    local d=FP.BagItemDetails(200,'item:200',20)
    near(d.disenchant.net,558.125);near(d.deProjection.average,-441.875);near(d.deProjection.profit,-44187.5)
    near(d.deProjection.returns,55812.5);near(d.deProjection.count,100)
    assert(contains(FP.BagTooltipLines(d,true),'100 at current unit prices'))
end)

test('owned item DE profit prefers recorded acquisition cost and stays per item for stacks',function()
    local r=DisenchantTooltipFixture();r.outputCount=2
    FP.RecordPurchase(200,2,200,'test');FP.RecordPurchase(200,1,100,'test')
    local loc=ItemLocation:CreateFromBagAndSlot(0,1)
    local d=FP.BagItemDetails(200,'item:200',5,loc)
    assert(d.deBasis=='Recorded cost');near(d.deCost,100);near(d.deProjection.profit,45812.5)
    near(FP.LedgerDB().lots[200][1].quantity,3)
end)

test('missing or stale DE materials preserve probabilities but cannot display a partial-value profit',function()
    local _,tip=DisenchantTooltipFixture()
    SHIFT=true
    FP.market.quotes[FP.KeyString(key(10978))]=nil;FP.AccountPlanning().quotes[FP.KeyString(key(10978))]=nil
    tip:SetItemKey(200,25,0)
    assert(value(tip.lines,'Small Glimmering Shard')=='10% / 1x')
    assert(value(tip.lines,'Disenchant value after AH cut')=='--')
    assert(value(tip.lines,'Expected profit / 100 DE')=='--')
    assert(contains(tip.lines,'AH Not scanned / Vendor 0s 1c'))
    save(10978,1000);NOW=NOW+FP.db.settings.maxAge+1;tip:SetItemKey(200,25,0)
    assert(contains(tip.lines,'(old)'));assert(value(tip.lines,'Expected profit / 100 DE')=='--')
end)

test('unknown item cost remains unknown even when every disenchant material has a price',function()
    local _,tip=DisenchantTooltipFixture();FP.db.recipes={}
    FP.market.quotes[FP.KeyString(key(200,25))]=nil;FP.AccountPlanning().quotes[FP.KeyString(key(200,25))]=nil
    tip:SetItemKey(200,25,0)
    assert(value(tip.lines,'Disenchant value after AH cut')=='~5s 58c')
    assert(not value(tip.lines,'DE cost / item'))
    SHIFT=true;tip:SetItemKey(200,25,0)
    assert(value(tip.lines,'DE cost / item')=='Unknown');assert(value(tip.lines,'Expected profit / 100 DE')=='--')
    assert(not FP.DisenchantProjection({net=100,complete=true},nil))
end)

test('vendor zero is a known value while loading material vendor prices remain unknown',function()
    local _,tip=DisenchantTooltipFixture();FACTS[10940].sell=0;FACTS[10998].loading=true
    SHIFT=true;tip:SetItemByID(200)
    assert(contains(tip.lines,'AH 1s 0c / Vendor 0s 0c'))
    assert(contains(tip.lines,'AH 5s 0c / Vendor --'))
end)

test('observed-only yields do not invent drop probabilities and epic floors do not claim an average',function()
    DisenchantTooltipFixture();FACTS[200].quality=3;FACTS[200].level=10
    local account=ForeverProfitAccountDB.markets[FP.marketKey];account.outcomes=account.outcomes or {}
    account.outcomes[FP.KeyString(key(200,10))]={count=2,materials={[10978]=3}}
    local d=FP.BagItemDetails(200,'item:200',1,nil,key(200,10))
    assert(contains(FP.BagTooltipLines(d,true),'Chance unknown'));assert(contains(FP.BagTooltipLines(d,true),'2 samples'))
    FACTS[200].quality=4;FACTS[200].level=45;FACTS[11177]={name='Small Radiant Shard',sell=0};save(11177,1000);save(200,200,50,45)
    d=FP.BagItemDetails(200,'item:200',1,nil,key(200,45))
    assert(d.disenchant.floor);assert(value(FP.BagTooltipLines(d,true),'Conservative profit / 100 DE'))
    assert(not value(FP.BagTooltipLines(d),'Avg DE profit / item'))
    assert(FP.DisenchantYieldText({chance=.005,minimum=1,maximum=1})=='0.5% / 1x')
end)

test('AH tooltip refresh responds to material scans and Shift without duplicating sections',function()
    local _,tip=DisenchantTooltipFixture();tip:SetItemKey(200,25,0)
    save(10940,200);FP.RefreshBagTooltip();CLOCK=CLOCK+.3;FP.BagTooltipTick()
    near(headers(tip),1);assert(value(tip.lines,'Disenchant value after AH cut')=='~9s 14c')
    SHIFT=true;FP.RefreshBagTooltip();CLOCK=CLOCK+.3;FP.BagTooltipTick()
    near(headers(tip),1);assert(contains(tip.lines,'Materials / craft'))
    ProcessTooltipPostCalls(0,tip,tip:GetTooltipData());near(headers(tip),1)
end)

test('setter fallback adds item prices when a client or bag addon omits modern post-calls',function()
    local _,tip=DisenchantTooltipFixture();TIP_CALLBACKS={}
    tip:SetBagItem(0,1);near(headers(tip),1)
    tip:SetHyperlink('item:200');near(headers(tip),1)
    tip:SetItemKey(200,25,0);near(headers(tip),1)
    tip:AppendInfo('GetHyperlink','item:20');near(headers(tip),1)
    tip:SetHyperlink('spell:13262');assert(not tip:IsShown())
end)

test('item reference tooltips refresh while private frames and secret-value contexts stay untouched',function()
    local _,tip=DisenchantTooltipFixture();ItemRefTooltip=tip;GameTooltip=CreateFrame('GameTooltip',nil,UIParent)
    FP.BagTooltipHooks();tip:SetHyperlink('item:200');near(headers(tip),1)
    save(10940,200);FP.RefreshBagTooltip();CLOCK=CLOCK+.3;FP.BagTooltipTick();near(headers(tip),1)
    assert(value(tip.lines,'Disenchant value after AH cut')=='~9s 14c')
    local other=CreateFrame('GameTooltip',nil,UIParent)
    FP.AddItemTooltip(other,{id=200},{getterName='GetItemByID',getterArgs={200}});assert(not other.fpBagAdded)
    canaccessallvalues=function() return false end;tip:SetItemKey(200,25,0);near(headers(tip),0)
    canaccessallvalues=nil;ItemRefTooltip=nil
end)

test('equipped bind-on-equip items use their owned location rather than advertising an AH sale',function()
    local _,tip=DisenchantTooltipFixture()
    local make,bound,native=ItemLocation.CreateFromEquipmentSlot,C_Item.IsBound,C_AuctionHouse.GetItemKeyFromItem
    ItemLocation.CreateFromEquipmentSlot=function(_,slot) return {equipmentSlot=slot} end
    C_Item.IsBound=function(loc) return loc.equipmentSlot==3 end
    C_AuctionHouse.GetItemKeyFromItem=function(loc) assert(loc.equipmentSlot==3);return key(200,25) end
    C_TooltipInfo.GetInventoryItem=function() return {type=0,id=200,hyperlink='item:200',lines={{leftText='Equipped shoulders'}}} end
    AddTooltipDataAccessor(tip,'SetInventoryItem','GetInventoryItem');tip:SetInventoryItem('player',3)
    near(headers(tip),1);assert(not value(tip.lines,'AH sale price'))
    SHIFT=true;tip:SetInventoryItem('player',3)
    assert(value(tip.lines,'AH sale price'):find('bound: cannot list',1,true))
    assert(contains(tip.lines,'Bound items require an enchanter on this character.'))
    assert(contains(tip.lines,'75% / 4-6x'))
    ItemLocation.CreateFromEquipmentSlot,C_Item.IsBound,C_AuctionHouse.GetItemKeyFromItem=make,bound,native
end)

test('a soulbound chest with no recipe shows a market reference on hover and updates without moving',function()
    local _,tip=DisenchantTooltipFixture()
    local oldLink,make,bound,native=GetInventoryItemLink,ItemLocation.CreateFromEquipmentSlot,C_Item.IsBound,C_AuctionHouse.GetItemKeyFromItem
    FP.db.recipes={};FP.db.catalog={};FP.tooltipRecipeIndex=nil
    local slotLink='item:200::::::7'
    GetInventoryItemLink=function(unit,slot) assert(unit=='player' and slot==5);return slotLink end
    ItemLocation.CreateFromEquipmentSlot=function(_,slot) return {equipmentSlot=slot} end
    C_Item.IsBound=function(loc) return loc.equipmentSlot==5 end
    C_AuctionHouse.GetItemKeyFromItem=function() return key(200,25,7) end
    C_TooltipInfo.GetInventoryItem=function() return {type=0,hyperlink='',lines={{leftText='Footman Tunic'}}} end
    AddTooltipDataAccessor(tip,'SetInventoryItem','GetInventoryItem');FP.BagTooltipHooks()
    tip:SetInventoryItem('player',5)
    near(headers(tip),1);assert(value(tip.lines,'Auction house')=='Bound · cannot list')
    assert(not value(tip.lines,'AH sale price') and contains(tip.lines,'Hold Shift'))
    local quote=FP.NewObservation(key(200,25,7));FP.AddListing(quote,4321,1);FP.SaveObservation(FP.FinishObservation(quote))
    FP.RefreshBagTooltip();CLOCK=CLOCK+.3;FP.BagTooltipTick()
    near(headers(tip),1);assert(value(tip.lines,'AH market value (bound)')=='43s 21c')
    SHIFT=true;FP.RefreshBagTooltip();CLOCK=CLOCK+.3;FP.BagTooltipTick()
    near(headers(tip),1);assert(not value(tip.lines,'Estimated profit / AH first sale') and contains(tip.lines,'Vendor sale'))
    -- A legacy setter can lack both a data post-call and a primary tooltip record.
    TIP_CALLBACKS={};tip.GetPrimaryTooltipInfo=function() end;SHIFT=false
    tip:SetInventoryItem('player',5);near(headers(tip),1);assert(value(tip.lines,'AH market value (bound)')=='43s 21c')
    slotLink=nil;tip:SetInventoryItem('player',5);near(headers(tip),0)
    GetInventoryItemLink,ItemLocation.CreateFromEquipmentSlot,C_Item.IsBound,C_AuctionHouse.GetItemKeyFromItem=oldLink,make,bound,native
end)

test('native item hovers resolve link-only, GUID-only and inspected items without using another slot',function()
    local _,tip=DisenchantTooltipFixture()
    local oldLink,byGuid,loc=GetInventoryItemLink,C_Item.GetItemLinkByGUID,C_Item.GetItemLocation
    GetInventoryItemLink=function(unit,slot) assert(unit=='target' and slot==5);return 'item:200' end
    C_Item.GetItemLinkByGUID=function(guid) assert(guid=='hovered');return 'item:200' end
    C_Item.GetItemLocation=function() return nil end
    for _,getter in ipairs({'GetMerchantItem','GetLootItem','GetTradeTargetItem','GetInboxItem','GetQuestItem','GetGuildBankItem','GetRecipeReagentItem'}) do
        tip:ProcessInfo({getterName=getter,tooltipData={type=0,hyperlink='item:200',lines={}}})
        near(headers(tip),1);assert(value(tip.lines,'AH sale price')=='10s 0c')
    end
    tip:ProcessInfo({tooltipData={type=0,guid='hovered',lines={}}})
    near(headers(tip),1);assert(value(tip.lines,'AH sale price')=='10s 0c')
    tip:ProcessInfo({getterName='GetInventoryItem',getterArgs={'target',5},tooltipData={type=0,lines={}}})
    near(headers(tip),1)
    local oldSoulbound=ITEM_SOULBOUND;ITEM_SOULBOUND='Seelengebunden'
    tip:ProcessInfo({tooltipData={type=0,hyperlink='item:200',lines={{leftText=ITEM_SOULBOUND}}}})
    assert(value(tip.lines,'AH market value (bound)')=='10s 0c' and not value(tip.lines,'AH sale price'))
    ITEM_SOULBOUND=oldSoulbound
    tip:ProcessInfo({getterName='GetInventoryItem',getterArgs={'target',5},tooltipData={type=0,id=999,lines={}}})
    near(headers(tip),0)
    GetInventoryItemLink,C_Item.GetItemLinkByGUID,C_Item.GetItemLocation=oldLink,byGuid,loc
end)

test('tooltip probabilities and projections never start scans or purchases',function()
    local _,tip=DisenchantTooltipFixture()
    local search,bid=C_AuctionHouse.SendSearchQuery,C_AuctionHouse.PlaceBid
    local function denied() error('Tooltip initiated an auction action') end
    C_AuctionHouse.SendSearchQuery=denied;C_AuctionHouse.PlaceBid=denied
    tip:SetItemKey(200,25,0);tip:SetHyperlink('item:200');tip:SetBagItem(0,1);near(headers(tip),1)
    C_AuctionHouse.SendSearchQuery,C_AuctionHouse.PlaceBid=search,bid
end)

GameTooltip,ItemRefTooltip,TooltipDataProcessor,C_TooltipInfo,IsShiftKeyDown=oldTooltip,oldRef,oldProcessor,oldInfo,oldShift
C_Item.GetItemIconByID=oldIcon;FP.bagTooltipProcessor,FP.tooltipRefreshDue=nil,nil
