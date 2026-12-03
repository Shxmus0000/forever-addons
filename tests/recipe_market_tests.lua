local savedTooltip, savedSpell, savedSubclass = C_TooltipInfo, C_Item.GetItemSpell, C_Item.GetItemSubClassInfo
local infos, schematics, roots, tooltips

function RecipeMarketFixture()
    PlanningFixture()
    FP.recipeItemQueue, FP.recipeInvestmentCache = {}, nil
    FP.db.settings.recipeAssessmentCrafts=10
    FP.db.settings.recipeMarketAvailableOnly=false
    if FP.plannerFrame then FP.plannerFrame.recipeMarketOnly=false end
    FACTS[900]={name='Pattern: Test Shoulders',class=9,subclass=1,sell=10}
    infos={[555]={recipeID=555,name='Test Shoulders',learned=false}}
    roots={[555]={professionID=165}}
    schematics={[555]={quantityMin=1,quantityMax=1,outputItemID=200,
        reagentSlotSchematics={{required=true,quantityRequired=3,reagents={{itemID=20}}}}}}
    tooltips={[900]={lines={{type=38,spellID=555},{type=19,tooltipType=0,tooltipID=200},
        {type=43,leftText='Requires Leatherworking (150)'}}}}
    C_TooltipInfo={GetItemByID=function(id) return tooltips[id] end}
    C_Item.GetItemSpell=function() return 'Use wrapper',999 end
    C_Item.GetItemSubClassInfo=function(_,subclass) return subclass==1 and 'Leatherworking' or 'Tailoring' end
    C_TradeSkillUI={
        GetRecipeInfo=function(id) return infos[id] end,
        GetRecipeSchematic=function(id) return schematics[id] end,
        GetProfessionInfoByRecipeID=function(id) return roots[id] end,
        GetRecipeOutputItemData=function(id) return schematics[id] and {itemID=schematics[id].outputItemID} end,
    }
    C_AuctionHouse.GetItemKeyInfo=function(k) return {isCommodity=k.itemID~=900 and k.itemID~=901 and k.itemID~=902} end
    C_AuctionHouse.SendSearchQuery=function() end
    FP.ReadRecipeItem(900)
    return FP.db.catalog[555], FP.RecipeMarketDB().items[900]
end

function SaveRecipeOffer(cost, quantity, itemID)
    itemID=itemID or 900;quantity=quantity or 1
    local o=FP.NewObservation(key(itemID));FP.AddListing(o,cost/quantity,quantity)
    o.nativeKey,o.commodity=true,false
    FP.AddPurchaseOption(o,cost,quantity,123,false);FP.SaveObservation(FP.FinishObservation(o))
    return FP.RecipePurchaseOffer(itemID)
end

local function itemSearch(rows, full)
    C_AuctionHouse.HasFullItemSearchResults=function() return full~=false end
    C_AuctionHouse.GetNumItemSearchResults=function() return #rows end
    C_AuctionHouse.GetItemSearchResultInfo=function(_,i) return rows[i] end
    FP.SearchEvent(key(900),false)
end

test('auction recipe mapping uses taught spell and exact output, never the item name',function()
    local r,item=RecipeMarketFixture();assert(r and not r.learned and item.recipeID==555)
    near(r.reagents[1].itemID,20);near(r.reagents[1].quantity,3);near(r.outputID,200)
    assert(not FP.db.recipes[555]);assert(item.requirements[1]=='Requires Leatherworking (150)')
    FACTS[900].name='Unrelated localized name';FP.ReadRecipeItem(900);near(item.recipeID,555)
end)

test('tooltip argument payloads and a zero parent profession ID are accepted',function()
    RecipeMarketFixture();roots[555].parentProfessionID=0
    tooltips[900].lines={{type=38,args={{field='spellID',intVal=555}}},
        {type=19,args={{field='tooltipType',intVal=0},{field='tooltipID',intVal=200}}}}
    local item,state=FP.ReadRecipeItem(900);assert(state=='ready');near(item.recipeID,555)
end)

test('item spell fallback requires a verified recipe, not a use wrapper or similar name',function()
    RecipeMarketFixture();FP.RecipeMarketDB().items={};tooltips[900]=nil
    local item=FP.ReadRecipeItem(900);assert(not item.recipeID)
    C_Item.GetItemSpell=function() return 'Craft',555 end
    item=FP.ReadRecipeItem(900);near(item.recipeID,555)
end)

test('contradictory output or multiple taught recipes revoke the mapping',function()
    RecipeMarketFixture();schematics[555].outputItemID=201
    local item,state=FP.ReadRecipeItem(900);assert(state=='unresolved' and not item.recipeID)
    schematics[555].outputItemID=200;infos[556]={recipeID=556,learned=false};roots[556]=roots[555];schematics[556]=schematics[555]
    tooltips[900].lines={{type=38,spellID=555},{type=38,spellID=556}}
    item,state=FP.ReadRecipeItem(900);assert(state=='unresolved' and not item.recipeID)
end)

test('foreign and changing profession sources cannot supply acquisition mappings',function()
    RecipeMarketFixture();FP.RecipeMarketDB().items={}
    C_TradeSkillUI.IsTradeSkillLinked=function() return true end
    local item,state=FP.ReadRecipeItem(900);assert(state=='loading' and not item.recipeID)
    C_TradeSkillUI.IsTradeSkillLinked=nil;C_TradeSkillUI.IsDataSourceChanging=function() return true end
    item,state=FP.ReadRecipeItem(900);assert(state=='loading' and not item.recipeID)
end)

test('matching supports any owned profession and attaches child skill lines to their parent',function()
    for _,p in ipairs({{171,'Alchemy'},{164,'Blacksmithing'},{333,'Enchanting'},{202,'Engineering'},
        {165,'Leatherworking'},{197,'Tailoring'},{185,'Cooking'},{129,'First Aid'},{9999,'Custom profession'}}) do
        RecipeMarketFixture();ROSTER={1};PROFESSION_ROWS={[1]={id=p[1],name=p[2],rank=140,max=225}};FP.RefreshProfessions()
        roots[555]={professionID=10000+p[1],parentProfessionID=p[1]};FP.ReadRecipeItem(900)
        near(FP.db.catalog[555].professionID,p[1]);SaveRecipeOffer(500)
        near(#FP.AuctionRecipeOpportunities(p[1],3),1)
    end
end)

test('known recipes and other professions are excluded; unresolved own patterns remain visible',function()
    RecipeMarketFixture();SaveRecipeOffer(500);near(#FP.AuctionRecipeOpportunities(165,3),1)
    infos[555].learned=true;FP.ReadRecipeItem(900);near(#FP.AuctionRecipeOpportunities(165,3),0)
    infos[555].learned=false;roots[555]={professionID=197};FP.ReadRecipeItem(900)
    near(#FP.AuctionRecipeOpportunities(165,3),0)
    FP.RecipeMarketDB().items={};tooltips[900]=nil;FP.ReadRecipeItem(900)
    local row=FP.AuctionRecipeOpportunities(165,3)[1];assert(row and not row.recipe and not row.investment)
    FACTS[901]={class=9,subclass=2};FP.ReadRecipeItem(901);near(#FP.AuctionRecipeOpportunities(165,3),1)
end)

test('delayed output data retries without declaring an incomplete recipe profitable',function()
    RecipeMarketFixture();FACTS[200].loading=true
    local item,state=FP.ReadRecipeItem(900);assert(state=='loading' and FP.db.catalog[555].pendingItemData)
    SaveRecipeOffer(500);assert(not FP.AuctionRecipeOpportunities(165,3)[1].investment.complete)
    FACTS[200].loading=nil;FP.RefreshRecipeItemData(200);FP.RecipeItemTick()
    assert(not FP.db.catalog[555].pendingItemData)
end)

test('recipe acquisition uses cheapest whole auction outlay, not cheapest unit price',function()
    RecipeMarketFixture()
    itemSearch({{buyoutAmount=1000,quantity=5,containsOwnerItem=false,containsAccountItem=false,auctionID=1},
        {buyoutAmount=300,quantity=1,containsOwnerItem=false,containsAccountItem=false,auctionID=2}})
    local offer=FP.RecipePurchaseOffer(900);near(offer.cost,300);near(offer.quantity,1);near(offer.auctionID,2)
    near(FP.GetPrice(900,nil,'output').unit,200)
    itemSearch({{buyoutAmount=1000,quantity=5,containsOwnerItem=false,containsAccountItem=false}})
    offer=FP.RecipePurchaseOffer(900);near(offer.cost,1000);near(offer.quantity,5)
end)

test('own, alt, unknown-ownership and bid-only recipe listings are not purchase offers',function()
    RecipeMarketFixture()
    itemSearch({{buyoutAmount=1,quantity=1,containsOwnerItem=true,containsAccountItem=true},
        {buyoutAmount=2,quantity=1,containsOwnerItem=false,containsAccountItem=true},
        {buyoutAmount=3,quantity=1},{minBid=5,quantity=1,containsOwnerItem=false,containsAccountItem=false}})
    assert(not FP.RecipePurchaseOffer(900))
end)

test('partial recipe prices preserve complete purchases; completed empty results remove them',function()
    RecipeMarketFixture();SaveRecipeOffer(500)
    itemSearch({{buyoutAmount=1,quantity=1,containsOwnerItem=false,containsAccountItem=false}},false)
    near(FP.RecipePurchaseOffer(900).cost,500)
    itemSearch({});assert(not FP.RecipePurchaseOffer(900))
end)

test('commodity acquisition is one unit and excludes account-owned bands',function()
    RecipeMarketFixture();C_AuctionHouse.HasFullCommoditySearchResults=function() return true end
    local rows={{unitPrice=5,quantity=10,numOwnerItems=0,containsAccountItem=true},
        {unitPrice=50,quantity=4,numOwnerItems=0,containsAccountItem=false}}
    C_AuctionHouse.GetNumCommoditySearchResults=function() return #rows end
    C_AuctionHouse.GetCommoditySearchResultInfo=function(_,i) return rows[i] end
    FP.SearchEvent(900,true);local offer=FP.RecipePurchaseOffer(900)
    near(offer.cost,50);near(offer.quantity,1);assert(offer.commodity)
end)

test('investment subtracts recipe outlay once and calculates non-linear craft payback',function()
    local r=RecipeMarketFixture();FP.db.settings.buyOrCraft=false;FP.db.settings.failedListings=0
    local o=FP.NewObservation(key(20));FP.AddListing(o,100,3);FP.AddListing(o,250,100);FP.SaveObservation(FP.FinishObservation(o))
    local offer=SaveRecipeOffer(1000)
    local inv=FP.RecipeInvestment(r,offer,3,true)
    near(inv.materials,1800);near(inv.returns,2850);near(inv.afterPurchase,50);near(inv.paybackCrafts,3)
    near(FP.RecipeOpportunity(r).recoveryCrafts,3)
    near(FP.RecipeInvestment(r,offer,2,true).afterPurchase,-150)
    TEST_INV[0]={{itemID=20,stackCount=100}};FP.CaptureBags()
    near(FP.RecipeInvestment(r,offer,3,true).afterPurchase,50)
end)

test('insufficient material depth, missing inputs and stale purchase quotes block investment totals',function()
    local r=RecipeMarketFixture();FP.db.settings.buyOrCraft=false;local offer=SaveRecipeOffer(1000)
    save(20,100,3);assert(not FP.RecipeInvestment(r,offer,2,true).complete)
    save(20,nil);assert(not FP.RecipeInvestment(r,offer,1,true).complete)
    save(20,100);offer.at=NOW-21601;offer.stale=true;assert(not FP.RecipeInvestment(r,offer,1,true).complete)
    SaveRecipeOffer(1000);NOW=NOW+21601;assert(FP.RecipePurchaseOffer(900).stale)
end)

test('negative-margin crafts never repay acquisition and vendor sales can be the better route',function()
    local r=RecipeMarketFixture();FP.db.settings.buyOrCraft=false;FP.db.settings.failedListings=0
    save(200,100);local offer=SaveRecipeOffer(1000);local inv=FP.RecipeInvestment(r,offer,3,true)
    assert(inv.afterPurchase<0 and not inv.paybackCrafts)
    FACTS[200].sell=500;FP.InvalidateDeposits();inv=FP.RecipeInvestment(r,offer,5,true)
    assert(inv.complete and inv.quote.route=='Vendor');near(inv.afterPurchase,0);near(inv.paybackCrafts,5)
end)

test('multi-output recipes recover by crafts and account for every output sold',function()
    local r=RecipeMarketFixture();r.outputCount=2;FP.db.settings.buyOrCraft=false;FP.db.settings.failedListings=0
    local offer=SaveRecipeOffer(3000);local inv=FP.RecipeInvestment(r,offer,2,true)
    near(inv.returns,3800);near(inv.materials,600);near(inv.afterPurchase,200);near(inv.paybackCrafts,2)
    local row=FP.AuctionRecipeOpportunities(165,2)[1]
    assert(FP.AuctionRecipeDetails(row,2):find('2 crafts / 4 output items',1,true))
end)

test('unlearned roots can price learned prerequisites but cannot enter the craft queue',function()
    local r,item=RecipeMarketFixture();local inv=FP.RecipeInvestment(r,SaveRecipeOffer(1000),1,true)
    near(inv.materials,40);assert(not FP.CanPlan(r))
    local seen={};for _,t in ipairs(FP.RecipeMarketTargets({item})) do seen[t.itemID]=true end
    assert(seen[900] and seen[200] and seen[20] and seen[30])
    FP.db.settings.buyOrCraft=false;seen={};for _,t in ipairs(FP.RecipeMarketTargets({item})) do seen[t.itemID]=true end
    assert(not seen[30])
end)

test('recipe costs in all-sources use fresh auctions while respecting entered learning costs',function()
    local r=RecipeMarketFixture();SaveRecipeOffer(500);near(FP.RecipeOpportunity(r).learning.cost,500)
    FP.db.learningCosts[555]={cost=100,source='Trainer: Test',at=NOW};near(FP.RecipeOpportunity(r).learning.cost,100)
    FP.SetLearningCost(555,900);near(FP.RecipeOpportunity(r).learning.cost,900)
end)

local function browseFixture()
    RecipeMarketFixture();local data={rows={{itemKey=key(900)}},full=false,sends=0,more=0}
    C_AuctionHouse.SendBrowseQuery=function(q) data.query=q;data.sends=data.sends+1 end
    C_AuctionHouse.GetBrowseResults=function() return data.rows end
    C_AuctionHouse.HasFullBrowseResults=function() return data.full end
    C_AuctionHouse.RequestMoreBrowseResults=function() data.more=data.more+1 end
    return data
end

test('recipe discovery uses the recipe class, waits for throttle and consumes added pages',function()
    local data=browseFixture();C_AuctionHouse.IsThrottledMessageSystemReady=function() return false end
    assert(FP.StartRecipeMarketScan());near(data.sends,0)
    C_AuctionHouse.IsThrottledMessageSystemReady=function() return true end;FP.ScanTick()
    near(data.sends,1);near(data.query.itemClassFilters[1].classID,9);assert(data.query.searchString=='')
    events.dispatch(nil,'AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');FP.ScanTick();near(data.more,0)
    CLOCK=CLOCK+1;FP.ScanTick();near(data.more,1);FP.ScanTick();near(data.more,1)
    FACTS[901]={name='Unresolved own pattern',class=9,subclass=1};data.full=true
    events.dispatch(nil,'AUCTION_HOUSE_BROWSE_RESULTS_ADDED',{{itemKey=key(901)},{itemKey=key(900)}})
    near(#FP.scanner.job.items,2);FP.ScanTick();CLOCK=CLOCK+26;FP.ScanTick()
    assert(FP.scanner.job.kind=='targets' and FP.scanner.job.purpose=='recipeMarket')
    local seen={};for _,t in ipairs(FP.scanner.job.targets) do seen[t.itemID]=true end
    assert(seen[900] and seen[901] and seen[200] and seen[20] and seen[30])
    assert(FP.RecipeMarketDB().lastBrowse==NOW);near(FP.RecipeMarketDB().unresolved,1)
end)

test('cancelled and failed recipe discovery cannot invalidate complete listing prices',function()
    local data=browseFixture();SaveRecipeOffer(500);FP.StartRecipeMarketScan()
    FP.CancelScan();data.full=true;data.rows={};events.dispatch(nil,'AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');FP.ScanTick()
    assert(not FP.RecipeMarketDB().lastBrowse);near(FP.RecipePurchaseOffer(900).cost,500)
    CLOCK=CLOCK+1;FP.StartRecipeMarketScan();events.dispatch(nil,'AUCTION_HOUSE_BROWSE_FAILURE')
    assert(not FP.scanner.job);near(FP.RecipePurchaseOffer(900).cost,500)
end)

test('only a completed empty recipe browse marks previously seen items absent',function()
    local data=browseFixture();SaveRecipeOffer(500);FP.StartRecipeMarketScan()
    data.full=true;data.rows={};events.dispatch(nil,'AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');FP.ScanTick()
    assert(not FP.scanner.job);assert(not FP.RecipePurchaseOffer(900));near(FP.AuctionRecipeOpportunities(165,3)[1].availability,2)
    NOW=NOW+1;SaveRecipeOffer(600);near(FP.RecipePurchaseOffer(900).cost,600)
    near(#FP.AuctionRecipeOpportunities(165,3),1)
end)

test('recipe browse timeout and leaving the AH preserve prices and never start target searches',function()
    browseFixture();SaveRecipeOffer(500);FP.StartRecipeMarketScan();CLOCK=CLOCK+21;FP.ScanTick()
    assert(not FP.scanner.job);near(FP.RecipePurchaseOffer(900).cost,500)
    FP.StartRecipeMarketScan();FP.ahOpen=false;FP.ScanTick();assert(not FP.scanner.job)
    assert(not FP.StartRecipeMarketScan())
end)

test('recipe buying UI exposes profit after learning, requirements and material breakdown',function()
    RecipeMarketFixture();SaveRecipeOffer(1000);FP.ShowRecipeMarket(165);local f=AuctionHouseFrame.ForeverProfitRecipeMarket.panel
    assert(f.mode=='learn' and f.recipeMarketOnly);assert(f.controls.learn.scan:IsShown() and not f.controls.learn.cost)
    Click(f.rows[1]);assert(f.details.text:find('After 10 crafts and buying the recipe',1,true))
    assert(f.details.text:find('Ingredients for 10 crafts',1,true));assert(f.details.text:find('Requires Leatherworking (150)',1,true))
    assert(f.actions[1].enabled and f.actions[2].enabled and f.actions[3].enabled)
    f.controls.learn.crafts:SetText('3');f.controls.learn.crafts:GetScript('OnEnterPressed')(f.controls.learn.crafts)
    near(FP.db.settings.recipeAssessmentCrafts,3);assert(f.headers[4].text=='AFTER 3 CRAFTS')
    FP.ShowPlanner('learn');assert(FP.plannerFrame.controls.learn.cost:IsShown() and not FP.plannerFrame.recipeMarketOnly)
end)

test('unresolved recipe UI offers a price scan without inventing profit or enabling the native craft',function()
    RecipeMarketFixture();FP.RecipeMarketDB().items={};tooltips[900]=nil;FP.ReadRecipeItem(900);SaveRecipeOffer(1000)
    FP.ShowRecipeMarket(165);Click(AuctionHouseFrame.ForeverProfitRecipeMarket.panel.rows[1]);local f=AuctionHouseFrame.ForeverProfitRecipeMarket.panel
    assert(f.rows[1].labels[3].text=='Data needed');assert(f.details.text:find('Recipe data needed',1,true))
    assert(f.actions[1].enabled and f.actions[2].enabled and not f.actions[3].enabled)
end)

test('selected auction recipe stays selected when changing prices reorder opportunities',function()
    RecipeMarketFixture();SaveRecipeOffer(1000)
    FACTS[901]={name='Second pattern',class=9,subclass=1};infos[556]={recipeID=556,name='Second craft',learned=false}
    roots[556]=roots[555];schematics[556]=schematics[555];tooltips[901]={lines={{type=38,spellID=556}}}
    FP.ReadRecipeItem(901);SaveRecipeOffer(2000,1,901);FP.ShowRecipeMarket(165)
    Click(AuctionHouseFrame.ForeverProfitRecipeMarket.panel.rows[1]);near(AuctionHouseFrame.ForeverProfitRecipeMarket.panel.selectedMarketItem,900)
    SaveRecipeOffer(1,1,901);FP.RefreshRecipeMarketUI();near(AuctionHouseFrame.ForeverProfitRecipeMarket.panel.data[AuctionHouseFrame.ForeverProfitRecipeMarket.panel.selected].itemID,900)
end)

test('reopening the recipe market synchronizes the displayed assessment quantity',function()
    RecipeMarketFixture();FP.ShowRecipeMarket(165);AuctionHouseFrame.ForeverProfitRecipeMarket.panel.controls.learn.crafts:SetText('3')
    AuctionHouseFrame.ForeverProfitRecipeMarket.panel:Hide();FP.db.settings.recipeAssessmentCrafts=10;FP.ShowRecipeMarket(165)
    assert(tostring(AuctionHouseFrame.ForeverProfitRecipeMarket.panel.controls.learn.crafts:GetText())=='10')
end)

test('recipe investment includes the auction cut and configured lost deposits',function()
    local r=RecipeMarketFixture();FP.db.settings.buyOrCraft=false;FP.db.settings.cut=.10;FP.db.settings.failedListings=2
    C_AuctionHouse.CalculateCommodityDeposit=function(_,_,quantity) return quantity*20 end;FP.InvalidateDeposits()
    local inv=FP.RecipeInvestment(r,SaveRecipeOffer(1000),2,true)
    near(inv.returns,1720);near(inv.materials,600);near(inv.afterPurchase,120);near(inv.paybackCrafts,2)
    FP.db.settings.failedListings=0;FP.Refresh();inv=FP.RecipeInvestment(r,FP.RecipePurchaseOffer(900),2,true)
    near(inv.returns,1800);near(inv.afterPurchase,200)
end)

test('Find recipe on AH opens the exact native item listing for manual purchase',function()
    RecipeMarketFixture();SaveRecipeOffer(500);local ah=NewAH();FP.ahAttached=nil;FP.AttachAuctionUI()
    C_AuctionHouse.PlaceBid=function() error('Buying must remain manual') end
    C_AuctionHouse.StartCommoditiesPurchase=function() error('Buying must remain manual') end
    FP.ShowRecipeMarket(165);Click(AuctionHouseFrame.ForeverProfitRecipeMarket.panel.rows[1]);Click(AuctionHouseFrame.ForeverProfitRecipeMarket.panel.actions[2])
    near(ah.query.key.itemID,900);assert(ah.displayMode==AuctionHouseFrameDisplayMode.ItemBuy)
    assert(not AuctionHouseFrame.ForeverProfitRecipeMarket.panel:IsVisible())
end)

test('Find uses exactly one native search and restarts its lifecycle between item listings',function()
    RecipeMarketFixture();local ah=NewAH();FP.ahAttached=nil;FP.AttachAuctionUI()
    FP.FindOnAH(900);near(ah.searchRequests,1)
    FP.FindOnAH(901);near(ah.searchRequests,2);near(ah.query.key.itemID,901)
    FP.FindOnAH(900);near(ah.searchRequests,3);near(ah.query.key.itemID,900)
end)

test('recipe discovery retains server item keys through scans, purchase offers and the buy screen',function()
    local data=browseFixture();data.rows={{itemKey=key(900,25)}};data.full=true
    FP.StartRecipeMarketScan();FP.RecipeBrowseEvent('AUCTION_HOUSE_BROWSE_RESULTS_UPDATED');FP.ScanTick()
    local item=FP.RecipeMarketDB().items[900];near(item.itemKey.itemLevel,25)
    for _,target in ipairs(FP.RecipeMarketTargets({item})) do if target.itemID==900 then near(target.key.itemLevel,25) end end
    local o=FP.NewObservation(item.itemKey);FP.AddListing(o,500,1);FP.AddPurchaseOption(o,500,1,17,false);FP.SaveObservation(FP.FinishObservation(o))
    near(FP.RecipePurchaseOffer(900).cost,500);near(FP.GetPrice(900,nil,'output').unit,500)
    FP.CancelScan();local ah=NewAH();FP.ahAttached=nil;FP.AttachAuctionUI();FP.FindOnAH(900)
    near(ah.query.key.itemLevel,25);near(ah.selection.itemKey.itemLevel,25)
end)

test('available recipes stay contiguous, ranked by profit after recipe cost, ahead of absent or stale listings',function()
    RecipeMarketFixture();local db=FP.RecipeMarketDB()
    for _,id in ipairs({901,902,903,904}) do
        FACTS[id]={class=9};db.items[id]={itemID=id,recipeID=555,professionID=165}
    end
    SaveRecipeOffer(100,1,900);SaveRecipeOffer(1,1,901);SaveRecipeOffer(500,1,902);SaveRecipeOffer(50,1,903)
    db.items[901].absentAt=NOW;db.items[904].listedAt=NOW
    local o=FP.SharedObservation(FP.KeyString(FP.ItemKey(903)));o.at=NOW-FP.db.settings.maxAge-1
    local rows=FP.AuctionRecipeOpportunities(165,3)
    near(rows[1].itemID,900);near(rows[2].itemID,902);near(rows[3].itemID,904)
    assert(rows[4].availability==2 and rows[5].availability==2)
end)

test('Available on AH filters buyable listings without hiding missing-profit recipes and remembers its choice',function()
    RecipeMarketFixture();local db=FP.RecipeMarketDB()
    for id=901,906 do
        FACTS[id]={class=9};db.items[id]={itemID=id,recipeID=555,professionID=165}
    end
    db.items[902].recipeID=nil;db.items[902].professionHint=165
    SaveRecipeOffer(500);SaveRecipeOffer(1,1,901);db.items[901].absentAt=NOW
    SaveRecipeOffer(300,1,902);SaveRecipeOffer(100,1,903)
    FP.SharedObservation(FP.KeyString(key(903))).at=NOW-FP.db.settings.maxAge-1
    save(904,nil);db.items[906].listedAt=NOW
    FP.ShowRecipeMarket(165);local f=AuctionHouseFrame.ForeverProfitRecipeMarket.panel;near(#f.data,7)
    f.page=2;FP.RefreshRecipeMarketUI();Click(f.rows[1]);assert(f.selectedMarketItem)
    f.controls.learn.available:SetChecked(true);Click(f.controls.learn.available)
    near(#f.data,2);near(f.data[1].itemID,900);near(f.data[2].itemID,902)
    assert(f.rows[2].labels[3].text=='Data needed');near(f.page,1)
    assert(not f.selectedMarketItem and not f.actions[2].enabled)
    assert(f.summary.text:find('Showing 2 available / 7',1,true))
    f:Hide();FP.Init();FP.ShowRecipeMarket(165)
    assert(f.controls.learn.available:GetChecked());near(#f.data,2)
    FP.ShowPlanner('learn');assert(FP.plannerFrame.controls.learn.cost:IsVisible())
    assert(FP.db.settings.recipeMarketAvailableOnly)
    FP.ShowRecipeMarket(165);assert(f.controls.learn.available:IsVisible());near(#f.data,2)
    f.controls.learn.available:SetChecked(false);Click(f.controls.learn.available);near(#f.data,7)
end)

test('expiring or removed recipe offers clear filtered selection and actions without blocking a rescan',function()
    RecipeMarketFixture();SaveRecipeOffer(500);FP.db.settings.recipeMarketAvailableOnly=true
    FP.ShowRecipeMarket(165);local f=AuctionHouseFrame.ForeverProfitRecipeMarket.panel;Click(f.rows[1]);assert(f.actions[2].enabled)
    NOW=NOW+FP.db.settings.maxAge+1;FP.RefreshRecipeMarketUI()
    near(#f.data,0);near(f.page,1);assert(not f.previous.enabled and not f.next.enabled)
    for _,button in ipairs(f.rows) do assert(not button:IsVisible()) end
    for _,button in ipairs(f.actions) do assert(not button.enabled) end
    assert(f.details.text:find('No fresh recipe buyouts found',1,true));assert(f.controls.learn.scan.enabled)
    SaveRecipeOffer(600);FP.RefreshRecipeMarketUI();near(#f.data,1)
    itemSearch({});FP.RefreshRecipeMarketUI();near(#f.data,0);assert(not f.actions[2].enabled)
    f.controls.learn.available:SetChecked(false);Click(f.controls.learn.available)
    near(#f.data,1);assert(f.data[1].offerState=='No buyout available')
end)

FP.db.settings.recipeMarketAvailableOnly=false
if AuctionHouseFrame.ForeverProfitRecipeMarket and AuctionHouseFrame.ForeverProfitRecipeMarket.panel then
    AuctionHouseFrame.ForeverProfitRecipeMarket.panel:Hide()
end
FP.recipeItemQueue={};FP.recipeInvestmentCache=nil
C_TooltipInfo,C_Item.GetItemSpell,C_Item.GetItemSubClassInfo=savedTooltip,savedSpell,savedSubclass
