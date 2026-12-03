local originalAPI, originalInfo = FP.Copy(C_AuctionHouse), C_Item.GetDetailedItemLevelInfo
local function fixture()
    resetMarket();FP.db.settings.buyOrCraft=false
    FACTS[5764]={name='Green Silk Pack',class=1,level=25,sell=3000,equip='INVTYPE_BAG'}
    FACTS[2318]={name='Light Leather',class=7,level=10,sell=15}
    C_Item.GetDetailedItemLevelInfo=function(item) local id=type(item)=='number' and item or tonumber(item:match('item:(%d+)'));return FACTS[id] and FACTS[id].level end
    C_AuctionHouse.GetItemKeyInfo=function(k) return {isCommodity=k.itemID==2318} end
    C_AuctionHouse.HasFullItemSearchResults=function() return true end
    C_AuctionHouse.HasFullCommoditySearchResults=function() return true end
    C_AuctionHouse.SendSearchQuery=function(k) FP.scanner.lastSent=k end
    TestRecipes({[1]={name='Green Silk Pack',outputID=5764,outputLink='item:5764',outputCount=1,reagents={{itemID=2318,quantity=3}}}})
    FP.db.plan={};FP.professionFilter=nil;FP.search=nil;FP.onlyProfitable=false
end
local function items(k,rows,full)
    C_AuctionHouse.HasFullItemSearchResults=function() return full~=false end
    C_AuctionHouse.GetNumItemSearchResults=function() return #rows end
    C_AuctionHouse.GetItemSearchResultInfo=function(_,index) return rows[index] end
    FP.SearchEvent(k,false)
end
local function leather()
    C_AuctionHouse.GetNumCommoditySearchResults=function() return 2 end
    C_AuctionHouse.GetCommoditySearchResultInfo=function(_,index)
        return {unitPrice=index==1 and 39 or 40,quantity=10,containsOwnerItem=false,containsAccountItem=false}
    end
    FP.SearchEvent(2318,true)
end
local function auction(cost,qty)
    return {buyoutAmount=cost,quantity=qty or 1,containsOwnerItem=false,containsAccountItem=false,itemLink='item:5764'}
end

test('containers use noncommodity item levels while leather uses a commodity key',function()
    fixture();near(FP.ItemKey(5764).itemLevel,25);near(FP.ItemKey(2318).itemLevel,0)
    for _,class in ipairs({0,1,3,5,7,9,12,15}) do
        FACTS[60000+class]={class=class,level=30};near(FP.ItemKey(60000+class).itemLevel,30)
    end
end)

test('individual bag auctions and bulk leather prices are read through the same price service',function()
    fixture();items(key(5764,25),{auction(6075),auction(18249,3),auction(1,0),{minBid=1,quantity=1}});leather()
    local bag=FP.GetPrice(5764,'item:5764','output');local mat=FP.GetPrice(2318,nil,'reagent')
    near(bag.unit,6075);near(bag.quantity,4);near(mat.unit,39);near(mat.quantity,20)
    near(bag.levels[2].unit,6083);near(FP.QuoteCost(bag,2),12158)
end)

test('recipe profitability profession pricing shopping and bag tooltips receive individual auction prices',function()
    fixture();items(key(5764,25),{auction(6075)});leather()
    local data=FP.ProfessionPriceData({recipeID=1,name='Green Silk Pack',learned=true},2)
    near(data.output.unit,6075);near(data.cost,117);near(data.result.ahFirstProfit,6075*.95-117)
    local tooltip=FP.BagItemDetails(5764,'item:5764',1);near(tooltip.price.unit,6075)
    TestRecipes({[2]={name='Bag using recipe',outputID=99999,outputCount=1,reagents={{itemID=5764,quantity=2}}}})
    FP.db.plan={[2]=1};local shop=FP.BuildShoppingList();near(shop.rows[1].itemID,5764);near(shop.rows[1].price.unit,6075)
end)

test('bag target scans and Find use the correct key before owning or crafting the item',function()
    fixture();assert(FP.StartTargetScan('recipes',1));near(FP.scanner.lastSent.itemID,5764);near(FP.scanner.lastSent.itemLevel,25)
    items(key(5764,25),{auction(6075)});near(FP.scanner.job.done,1);FP.CancelScan()
    local select=AuctionHouseFrame.SelectBrowseResult;local selected
    AuctionHouseFrame.SelectBrowseResult=function(_,row) selected=row end
    assert(FP.FindOnAH(5764,3));near(selected.itemKey.itemLevel,25)
    AuctionHouseFrame.SelectBrowseResult=select
end)

test('authoritative browse and search keys override guessed levels for non-equipment',function()
    fixture();C_AuctionHouse.GetBrowseResults=function() return {{itemKey=key(5764,42)}} end
    FP.ObserveAuctionBrowse();near(FP.ItemKey(5764).itemLevel,42)
    items(key(5764,42),{auction(6000)});near(FP.GetPrice(5764,nil,'output').unit,6000)
    C_AuctionHouse.GetItemKeyInfo=function() return nil end
    near(FP.ItemKey(5764).itemLevel,42);near(FP.GetPrice(5764,nil,'output').unit,6000)
    local own=FP.market;FP.market={quotes={},itemKeys={},overrides={},vendors={}}
    near(FP.ItemKey(5764).itemLevel,42);near(FP.GetPrice(5764,nil,'output').unit,6000);FP.market=own
end)

test('remembered auction identities never substitute another equipment suffix or pet',function()
    fixture();FACTS[90001]={name='Random boots',class=4,level=20}
    FP.RememberAuctionKey(key(90001,30,99),false)
    local resolved=FP.ItemKey(90001,'item:90001:0:0:0:0:0:123');near(resolved.itemLevel,20);near(resolved.itemSuffix,123)
    local pet=key(5764,25);pet.battlePetSpeciesID=99;FP.RememberAuctionKey(pet,false)
    near(FP.ItemKey(5764).battlePetSpeciesID,0)
end)

test('new full scans correct old zero-level bag keys and price all listing classes',function()
    fixture();save(5764,1,5);FP.market.itemKeys[5764]=key(5764)
    local rows={{id=5764,quantity=2,buyout=12150},{id=2318,quantity=10,buyout=390}}
    C_AuctionHouse.ReplicateItems=function() end
    C_AuctionHouse.GetNumReplicateItems=function() return #rows end
    C_AuctionHouse.GetReplicateItemLink=function(index) return 'item:'..rows[index+1].id end
    C_AuctionHouse.GetReplicateItemInfo=function(index)
        local r=rows[index+1];return 'Item',0,r.quantity,1,true,1,'',0,0,r.buyout,0,nil,nil,'Seller','Seller-TestRealm',0,r.id,true
    end
    assert(TestSendFullScan());FP.ReplicateEvent();CLOCK=CLOCK+1;FP.ScanTick()
    assert(not FP.scanner.job);near(FP.GetPrice(5764,nil,'output').unit,6075);near(FP.GetPrice(2318,nil,'reagent').unit,39)
    C_AuctionHouse.GetItemKeyInfo=function() return nil end;FP.ahOpen=false
    near(FP.GetPrice(5764,nil,'output').unit,6075);near(FP.GetPrice(2318,nil,'reagent').unit,39)
end)

test('multi-page individual auctions commit only after every page is available',function()
    fixture();items(key(5764,25),{auction(6100)});assert(FP.StartTargetScan('recipes',1))
    items(key(5764,25),{auction(1)},false);near(FP.GetPrice(5764,nil,'output').unit,6100)
    C_AuctionHouse.RequestMoreItemSearchResults=function(k) near(k.itemLevel,25);return false end
    CLOCK=CLOCK+1;FP.ScanTick();assert(FP.scanner.job.waitingPage)
    items(key(5764,25),{auction(6075),auction(6200)});near(FP.GetPrice(5764,nil,'output').unit,6075)
    near(FP.scanner.job.done,1);FP.CancelScan()
end)

test('completed empty individual results clear bag prices but incomplete rows preserve them',function()
    fixture();items(key(5764,25),{auction(6075)});C_AuctionHouse.GetNumItemSearchResults=function() return 2 end
    C_AuctionHouse.GetItemSearchResultInfo=function(_,index) return index==1 and auction(1) or nil end
    FP.SearchEvent(key(5764,25),false);near(FP.GetPrice(5764,nil,'output').unit,6075)
    items(key(5764,25),{});assert(not FP.GetPrice(5764,nil,'output'))
end)

for k in pairs(C_AuctionHouse) do C_AuctionHouse[k]=nil end
for k,v in pairs(originalAPI) do C_AuctionHouse[k]=v end
C_Item.GetDetailedItemLevelInfo=originalInfo
FP.scanner.job=nil
