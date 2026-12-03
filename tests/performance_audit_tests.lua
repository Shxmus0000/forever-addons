local originalProfile = debugprofilestop

local function fixture()
    EconomyFixture();FP.professionOpen=false;FP.ahOpen=false;FP.nativeProfessionPage=nil
    FP.discoveryDue,FP.discoveryJob,FP.recipeItemQueue=nil,nil,{}
    FP.itemDataRefreshDeferred,FP.recipeRefreshDeferred,FP.professionRefreshDeferred,FP.professionRosterDeferred=nil,nil,nil,nil
    FP.db.settings.workflowVisible=false;FP.db.settings.buyOrCraft=false
    FP.db.settings.batch=1;FP.db.settings.maxAge=21600
    FP.search,FP.professionFilter,FP.onlyProfitable=nil,nil,false
    FP.market.soldPayments={};FP.market.payoutMailReceipts={};debugprofilestop=nil
    for _,frame in ipairs(FRAMES) do if frame:GetParent()==UIParent then frame:Hide() end end
    FACTS[200]={name='Test shoulders',sell=500};FACTS[20]={name='Leather',sell=5}
    return FP.db.recipes[1001]
end

local function flush() CLOCK=CLOCK+.11;FP.FlushDeferredScanWork() end
local function passive() FP.passiveRefresh=true;local rows=FP.DisplayRecipeResults();FP.passiveRefresh=nil;return rows end

test('metadata storms coalesce book payout and deposit work without warming unrelated recipes',function()
    fixture();local saved,calls={},{}
    for _,name in ipairs({'RefreshRecipeItemData','MatchDeliveredPayouts','InvalidateDeposits','QueueRecipeScan'}) do
        local fn=FP[name];saved[name]=fn;calls[name]=0
        FP[name]=function(...) calls[name]=calls[name]+1;return fn(...) end
    end
    for i=1,500 do events.dispatch(nil,'GET_ITEM_INFO_RECEIVED',40000+i,true) end
    near(calls.RefreshRecipeItemData,0);near(calls.MatchDeliveredPayouts,0)
    flush();near(calls.RefreshRecipeItemData,1);near(calls.MatchDeliveredPayouts,1)
    near(calls.InvalidateDeposits,1);near(calls.QueueRecipeScan,0);assert(not FP.discoveryDue)
    flush();near(calls.RefreshRecipeItemData,1)
    for name,fn in pairs(saved) do FP[name]=fn end
end)

test('matching recipe and reagent metadata wake one warmup without resetting discovery retries',function()
    local recipe=fixture();recipe.pendingItemData=true;FP.discoveryRetries=2
    local saved,count=FP.QueueRecipeScan,0
    FP.QueueRecipeScan=function(...) count=count+1;return saved(...) end
    for i=1,50 do
        events.dispatch(nil,'GET_ITEM_INFO_RECEIVED',recipe.outputID,true)
        events.dispatch(nil,'GET_ITEM_INFO_RECEIVED',20,true)
    end
    flush();near(count,1);near(FP.discoveryRetries,2);assert(FP.discoveryDue)
    FP.QueueRecipeScan=saved
end)

test('metadata batches keep item-specific recipe books and ignore unrelated ready books',function()
    fixture();FACTS[500]={class=9};FACTS[501]={class=9}
    local books=FP.RecipeMarketDB();books.items={[500]={itemID=500,recipeID=1001},[501]={itemID=501,recipeID=1002}}
    events.dispatch(nil,'GET_ITEM_INFO_RECEIVED',200,true);flush()
    assert(FP.recipeItemQueue[500] and not FP.recipeItemQueue[501])
    FP.recipeItemQueue[500].attempts=3
    for i=1,50 do FP.QueueRecipeItem(500) end
    near(FP.recipeItemQueue[500].attempts,3)
end)

test('a reload discards queued metadata work from the previous database',function()
    fixture();events.dispatch(nil,'GET_ITEM_INFO_RECEIVED',200,true);assert(FP.itemDataPending)
    FP.Init();assert(not FP.itemDataPending);flush();assert(not FP.priceDeadline)
end)

test('passive recipe redraws reuse valuations but explicit updates recalculate them',function()
    fixture();local calculate,count=FP.CalculateRecipe,0
    FP.CalculateRecipe=function(...) count=count+1;return calculate(...) end
    local first=FP.DisplayRecipeResults();near(count,2)
    for _=1,5 do NOW=NOW+5;assert(passive()==first) end
    near(count,2);FP.Refresh();assert(passive()~=first);near(count,4)
    FP.CalculateRecipe=calculate
end)

test('passive recipe cache expires at a material price boundary before its thirty second limit',function()
    fixture();FP.db.settings.maxAge=10;save(20,100).at=NOW-9
    local first=FP.DisplayRecipeResults();near(FP.recipeDisplayCache.expires,NOW+2)
    NOW=NOW+2;local rows=passive();assert(rows~=first)
    for _,row in ipairs(rows) do if row.recipe.id==1001 then assert(row.stale and not FP.IsPositiveRecipeEstimate(row)) end end
end)

test('passive recipe cache observes disenchant material expiry and loses DE-only profit',function()
    RecipeDisenchantFixture();FP.db.settings.maxAge=10;save(10940,100).at=NOW-9
    local first=FP.DisplayRecipeResults();assert(FP.IsPositiveRecipeEstimate(first[1]))
    near(FP.recipeDisplayCache.expires,NOW+2);NOW=NOW+2
    local rows=passive();assert(rows~=first and not FP.IsPositiveRecipeEstimate(rows[1]))
end)

test('passive recipe cache checks vendor freshness and is discarded after clock rollback',function()
    fixture();FP.market.vendors[20]={unit=1,at=NOW-8};FP.db.settings.maxAge=10
    local first=FP.DisplayRecipeResults();near(FP.recipeDisplayCache.expires,NOW+3)
    NOW=NOW-1;assert(passive()~=first)
end)

test('recipe coverage refreshes empty and priced quotes at their freshness boundary',function()
    fixture();FP.db.settings.maxAge=10;save(20,nil).at=NOW-9
    local first=FP.RecipeCoverage();assert(first.empty>0)
    FP.passiveRefresh=true;assert(FP.RecipeCoverage()==first);NOW=NOW+2
    local nextCoverage=FP.RecipeCoverage();FP.passiveRefresh=nil
    assert(nextCoverage~=first and nextCoverage.missing>first.missing)
end)

test('a failed valuation cannot leave a price deadline or a reusable partial recipe cache',function()
    fixture();local original=FP.RankedRecipes
    FP.RankedRecipes=function() error('test pricing failure') end
    assert(not pcall(FP.DisplayRecipeResults));assert(not FP.priceDeadline and not FP.recipeDisplayCache)
    FP.RankedRecipes=original;assert(#FP.DisplayRecipeResults()>0)
end)

test('recipe coverage expires an absent item when its complete full scan becomes old',function()
    fixture();FP.db.settings.maxAge=10;FP.market.lastFullScan=NOW-9
    FP.market.quotes={};FP.AccountPlanning().quotes={};FP.AccountPlanning().partialScanAt=nil
    local first=FP.RecipeCoverage();near(first.empty,first.total);assert(first.total>0)
    near(FP.recipeCoverageCache.expires,NOW+2)
    FP.passiveRefresh=true;NOW=NOW+2;local nextCoverage=FP.RecipeCoverage();FP.passiveRefresh=nil
    near(nextCoverage.missing,nextCoverage.total);assert(nextCoverage~=first)
end)

local function scanFixture(equipmentOnly)
    fixture();FP.ahOpen=true;FP.market.itemKeys={};FP.market.quotes={};FP.AccountPlanning().quotes={}
    local count=350
    C_AuctionHouse.ReplicateItems=function() end
    C_AuctionHouse.GetNumReplicateItems=function() return count end
    C_AuctionHouse.GetReplicateItemLink=function(i) return 'item:'..(60001+i) end
    C_AuctionHouse.GetReplicateItemInfo=function(i)
        return 'Material',0,1,1,true,1,'',0,0,100,0,nil,nil,'Seller',nil,0,60001+i,true
    end
    for i=60001,60350 do FACTS[i]={name='Item '..i,class=equipmentOnly and 2 or 7,quality=2,sell=1} end
    assert(TestSendFullScan(function() return FP.StartFullScan({equipmentOnly=equipmentOnly}) end));FP.ReplicateEvent()
    for _=1,20 do
        CLOCK=CLOCK+.02;FP.ScanTick()
        if FP.scanner.job and FP.scanner.job.phase=='finalizing' then break end
    end
    assert(FP.scanner.job and FP.scanner.job.phase=='finalizing')
    return FP.scanner.job,function(n) count=n end
end

local function finishScan()
    for _=1,100 do
        if not FP.scanner.job then return end
        CLOCK=CLOCK+.02;FP.ScanTick()
    end
    error('Scan did not finish')
end

test('full scan preparation is bounded and does not publish prices until complete',function()
    local job=scanFixture();assert(job.preparedCount<=100 and job.preparedCount>0)
    assert(not next(FP.market.quotes));assert(not next(FP.AccountPlanning().quotes))
    local text=FP.ScanProgress(job);assert(text:find('finalizing prices',1,true))
    finishScan();near(FP.GetPrice(60001).unit,100);assert(job.completed and FP.priceMaintenance)
end)

test('cancelling scan preparation leaves previous quotes keys and history intact',function()
    local job=scanFixture();local quotes,keys,history=FP.market.quotes,FP.market.itemKeys,FP.market.saleHistory
    local total=0;for _ in pairs(history) do total=total+1 end
    FP.CancelScan();assert(not job.completed and not FP.priceMaintenance)
    assert(FP.market.quotes==quotes and FP.market.itemKeys==keys and FP.market.saleHistory==history)
    assert(not next(quotes));local after=0;for _ in pairs(history) do after=after+1 end;near(after,total)
end)

test('a changing replication buffer aborts price preparation safely',function()
    local job,change=scanFixture();change(351);CLOCK=CLOCK+.1;FP.ScanTick()
    assert(not FP.scanner.job and not job.completed and not next(FP.market.quotes))
    assert(not FP.priceMaintenance)
end)

test('unrelated request errors cannot cancel a received snapshot during finalization',function()
    local job=scanFixture();FP.ScanRequestError()
    assert(FP.scanner.job==job);near(job.attempt.otherRequestErrors,1)
    finishScan();assert(job.completed);near(FP.GetPrice(60001).unit,100)
end)

test('a newer search during finalization keeps its price and native item identity',function()
    local job=scanFixture();local _,prepared=next(job.prepared);local id=prepared.observation.itemKey.itemID
    NOW=NOW+1;save(id,999)
    FP.RememberAuctionKey(key(id,12),false,false)
    finishScan();near(FP.SharedObservation(FP.KeyString(key(id))).unit,999)
    local record=FP.AccountPlanning().auctionKeys[id];assert(not record.inferred);near(record.key.itemLevel,12)
    for _,point in ipairs(FP.market.saleHistory[FP.KeyString(key(id))]) do assert(point.unit~=100) end
end)

test('items bought during scan preparation cannot publish their old replicated offers',function()
    local job=scanFixture();local _,prepared=next(job.prepared);local id=prepared.observation.itemKey.itemID
    FP.NoteScanPurchase(id);finishScan()
    assert(not FP.SharedObservation(FP.KeyString(key(id))))
end)

test('same-second search results win over a full scan that started earlier',function()
    local job=scanFixture();local _,prepared=next(job.prepared);local id=prepared.observation.itemKey.itemID
    local newer=save(id,777);near(newer.at,job.at)
    finishScan();near(FP.SharedObservation(FP.KeyString(key(id))).unit,777)
end)

test('equipment finalization keeps newer searches without dropping other newly found prices',function()
    local job=scanFixture(true);local _,prepared=next(job.prepared);local id=prepared.observation.itemKey.itemID
    local newer=FP.NewObservation(prepared.observation.itemKey);FP.AddListing(newer,777,1)
    FP.SaveObservation(FP.FinishObservation(newer));near(newer.at,job.at)
    finishScan();near(FP.SharedObservation(FP.KeyString(newer.itemKey)).unit,777)
    local count=0
    for _,observation in pairs(FP.market.quotes) do
        count=count+1;near(observation.unit,observation.itemKey.itemID==id and 777 or 100)
    end
    near(count,350)
end)

test('prepared auction metadata cannot overwrite later authoritative commodity classification',function()
    fixture();local k=key(500,20);local prepared=FP.PrepareAuctionKey(k,false,true)
    FP.RememberAuctionKey(k,true,false);FP.RememberAuctionKey(k,false,true,prepared)
    local record=FP.AccountPlanning().auctionKeys[500]
    assert(record.commodity and not record.inferred);near(record.key.itemLevel,0)
end)

test('prepared sale history falls back safely after a newer history observation',function()
    fixture();local o=FP.FinishObservation(FP.NewObservation(key(500)));o.unit=100
    local prepared=FP.PrepareSaleHistory(o)
    local newer=FP.Copy(o);newer.at=NOW+1801;newer.unit=200;FP.RecordSaleHistory(newer)
    FP.RecordSaleHistory(o,prepared)
    local history=FP.market.saleHistory[FP.KeyString(key(500))];near(#history,1);near(history[1].unit,200)
end)

test('deferred price follow-up is bounded and runs only for still-current observations',function()
    fixture();local original,count=FP.QueueRecipeItem,0
    FP.QueueRecipeItem=function(...) count=count+1;return original(...) end
    for id=70001,70100 do
        local o=FP.NewObservation(key(id));FP.AddListing(o,10,2);FP.SaveObservation(FP.FinishObservation(o),nil,true)
    end
    near(count,0);save(70001,99);near(count,1);count=0
    FP.PriceMaintenanceTick();assert(count<=40 and FP.priceMaintenance)
    while FP.priceMaintenance do FP.PriceMaintenanceTick() end
    near(count,99);FP.QueueRecipeItem=original
end)

test('deferred chart and recipe work never leaks into a replacement market',function()
    fixture();local o=FP.NewObservation(key(500));FP.AddListing(o,10,2);FP.SaveObservation(FP.FinishObservation(o),nil,true)
    local old=FP.market;FP.market=FP.Copy(old)
    local fn=FP.QueueRecipeItem;FP.QueueRecipeItem=function() error('old market work') end
    FP.PriceMaintenanceTick();assert(not FP.priceMaintenance);FP.QueueRecipeItem=fn;FP.market=old
end)

test('logout retains completed-scan recipe discoveries even before background work finishes',function()
    fixture();FACTS[500]={name='Pattern',class=9}
    local o=FP.NewObservation(key(500));FP.AddListing(o,10,2);FP.SaveObservation(FP.FinishObservation(o),nil,true)
    assert(not FP.RecipeMarketDB().items[500]);events.dispatch(nil,'PLAYER_LOGOUT')
    assert(not FP.priceMaintenance and FP.RecipeMarketDB().items[500])
end)

test('budget sales index matches direct evidence across characters and ignores vendor sales',function()
    fixture();FP.RecordSale(200,5,1000,50,{},'AH sale invoice');FP.RecordSale(200,9,1000,0,{},'Verified vendor sale')
    local db=FP.LedgerDB();db.entries[#db.entries+1]={kind='deposit',itemID=200,quantity=2,at=NOW}
    db.entries[#db.entries+1]={kind='sale',itemID=200,quantity=30,source='AH sale invoice',at=NOW-15*86400}
    db.auctions[1]={itemID=200,status='active',quantity=5,remaining=2}
    FP.AccountMarket().ledger.characters.Alt={entries={{kind='sale',itemID=200,quantity=3,source='AH sale invoice',at=NOW}},
        auctions={[2]={itemID=200,status='active',quantity=4}}}
    local index=FP.PlanningSalesIndex();local direct,indexed=FP.SalesEvidence(200),FP.SalesEvidence(200,index)
    near(indexed.sold,8);near(indexed.sold,direct.sold);near(indexed.failed,direct.failed)
    assert(indexed.unproven==direct.unproven);near(FP.CommittedOutput(200,index),FP.CommittedOutput(200))
end)

test('budget indexing reads large histories once and yields between chunks',function()
    fixture();local entries=FP.LedgerDB().entries;local reads,yields=0,0
    for i=1,10000 do
        entries[i]=setmetatable({at=NOW,kind='sale',quantity=1,source='AH sale invoice'}, {__index=function(_,field)
            if field=='itemID' then reads=reads+1;return 200 end
        end})
    end
    local index=FP.PlanningSalesIndex(function() yields=yields+1 end)
    local before=reads;for i=1,250 do near(FP.SalesEvidence(200,index).sold,10000) end
    near(reads,before);assert(reads<=40000);near(yields,50)
end)

test('budget acceptance rechecks the sales index rather than accepting an outdated plan',function()
    local final=PlanningFixture();TestRecipes({[1001]=final});FP.db.settings.buyOrCraft=false
    local result=FP.GenerateBudgetPlan({budget=1000,slowPercent=100,maxCrafts=1});assert(#result.additions>0)
    FP.RecordSale(200,1,1000,50,{},'AH sale invoice')
    assert(not FP.AcceptBudgetPlan(result));assert(FP.plannerMessage:find('sales history changed',1,true))
end)

test('receipt pruning is stable and removes only expired duplicate-detection records',function()
    fixture();local records={};local live={}
    for i=1,10000 do
        local receipt={signature=tostring(i),expires=NOW+(i%2==0 and 100 or -1)}
        records[i]=receipt;if i%2==0 then live[#live+1]=receipt end
    end
    FP.PruneMailReceipts(records);near(#records,5000)
    for i,receipt in ipairs(live) do assert(records[i]==receipt) end
    local db=FP.LedgerDB();db.mailSeen={{signature='old',expires=NOW-1},{signature='live',expires=NOW+100}}
    FP.RecordPurchase(20,1,100,'cost');local entries=#db.entries
    FP.purchaseCleanupAt=nil;FP.PurchaseTick();near(#db.mailSeen,1);near(#db.entries,entries)
    near(FP.LedgerTake(20,1).cost,100)
end)

debugprofilestop=originalProfile
FP.passiveRefresh,FP.priceDeadline,FP.itemDataPending,FP.priceMaintenance=nil,nil,nil,nil
