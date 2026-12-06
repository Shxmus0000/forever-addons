local function fixture(quality, class, level)
    SellingFixture();C_SpellBook=nil;FP.db.settings.overhead=0
    FACTS[100].quality=quality or 2;FACTS[100].class=class or 4;FACTS[100].level=level or 20
    FACTS[100].requiredLevel=1
    for i=1,2 do SALE_BAGS[i].level=FACTS[100].level end
    return key(100,FACTS[100].level)
end

local function material(id,unit,name)
    FACTS[id]={name=name or ('Material '..id),sell=1}
    save(id,unit,100)
end

local function enchanter()
    C_SpellBook={ContainsAnyDisenchantSpell=function() return true end};FP.UpdateDisenchanter()
end

local function pricedGreen()
    material(10940,100,'Strange Dust');material(10939,400,'Greater Magic Essence');material(10978,1000,'Small Glimmering Shard')
end

test('item facts retain quality required level and subclass for uncrafted equipment',function()
    fixture();FACTS[100].requiredLevel=12;FACTS[100].subclass=2
    local f=FP.ItemFacts('item:100');near(f.quality,2);near(f.level,20);near(f.requiredLevel,12);near(f.subclassID,2)
end)

test('new characters immediately value green armor and weapons from material prices',function()
    local k=fixture();pricedGreen()
    local armor=FP.DisenchantEstimate(k)
    -- Armor: 75% * 2.5 dust * 100 + 20% * 1.5 essence * 400 + 5% * shard * 1000.
    near(armor.gross,357.5);near(armor.net,339.625);near(armor.samples,0);assert(armor.complete)
    FACTS[100].class=2
    local weapon=FP.DisenchantEstimate(k);near(weapon.gross,550);near(weapon.net,522.5)
    assert(not armor.canDisenchant and not weapon.canDisenchant)
end)

test('lowest level greens have no shard and level 16 switches essence and dust yield',function()
    local k=fixture(2,4,15);local low=FP.DisenchantOutcomes(k)
    near(#low.outcomes,2);near(low.outcomes[1].average,1.2);near(low.outcomes[2].itemID,10938)
    k.itemLevel=16;local high=FP.DisenchantOutcomes(k)
    near(#high.outcomes,3);near(high.outcomes[1].average,1.875);near(high.outcomes[2].itemID,10939)
    FACTS[100].class=2;k.itemLevel=5;near(FP.DisenchantOutcomes(k).outcomes[2].average,1.2)
end)

test('yield bands use the item variant level rather than required or character level',function()
    local k=fixture(2,4,20);k.itemLevel=21
    local model=FP.DisenchantOutcomes(k);near(model.outcomes[1].average,3.75);near(model.outcomes[2].itemID,10998)
    local examples={{26,11083,11082,11084},{31,11083,11134,11138},{36,11137,11135,11139},
        {41,11137,11174,11177},{46,11176,11175,11178},{51,11176,16202,14343},
        {56,16204,16203,14344},{61,16204,16203,14344},{80,16204,16203,14344}}
    for _,e in ipairs(examples) do
        k.itemLevel=e[1];model=FP.DisenchantOutcomes(k)
        for i=1,3 do near(model.outcomes[i].itemID,e[i+1]) end
    end
    k.itemLevel=60;near(FP.DisenchantOutcomes(k).outcomes[2].average,.3)
    k.itemLevel=61;near(FP.DisenchantOutcomes(k).outcomes[2].average,.4)
end)

test('Forever green weapons price Greater Magic Essence across both contested bands',function()
    local k=fixture(2,2,20)
    for _, level in ipairs({20,21,25,26,30}) do
        k.itemLevel=level
        near(FP.DisenchantOutcomes(k).outcomes[2].itemID,10939)
    end
    k.itemLevel=31;near(FP.DisenchantOutcomes(k).outcomes[2].itemID,11134)
    FACTS[100].class=4;k.itemLevel=25
    local armor=FP.DisenchantOutcomes(k).outcomes
    near(armor[2].itemID,10998);near(armor[2].chance,.15);near(armor[3].chance,.10)
    k.itemLevel=26;near(FP.DisenchantOutcomes(k).outcomes[2].itemID,11082)
end)

test('uncertain low blue yields do not become buy recommendations from a small local sample',function()
    local k=fixture(3,4,16);material(10978,1000);enchanter()
    for _, class in ipairs({2,4}) do
        FACTS[100].class=class
        for _, level in ipairs({16,20}) do
            k.itemLevel=level
            local estimate,reason,eligible=FP.DisenchantEstimate(k)
            assert(not estimate and eligible and reason:find('reliable average',1,true))
        end
    end
    ForeverProfitAccountDB.markets[FP.marketKey].outcomes[FP.KeyString(k)]={count=1,materials={[10978]=1}}
    assert(FP.DisenchantEstimate(k).source=='Observed')
    assert(not FP.DisenchantDealEstimate(k))
    assert(not FP.AuctionDisenchantResult({itemKey=k,minPrice=1,totalQuantity=1},{},{}))
    k.itemLevel=21;near(FP.DisenchantOutcomes(k).outcomes[1].itemID,10978)
    C_SpellBook=nil
end)

test('rare gear prices its shard and high level rare gear includes the crystal chance',function()
    local k=fixture(3,4,30);material(11084,500)
    local value=FP.DisenchantEstimate(k);near(#value.outcomes,1);near(value.net,475)
    k.itemLevel=56;material(14344,100);material(20725,10000)
    value=FP.DisenchantEstimate(k);near(value.net,142.025);near(value.outcomes[2].average,.005)
end)

test('epic values explicitly use a conservative quantity instead of an invented average',function()
    local k=fixture(4,4,45);material(11177,500)
    local value,reason=FP.DisenchantEstimate(k);assert(value.floor);near(value.net,475);assert(reason:find('Conservative',1,true))
    k.itemLevel=56;material(20725,10000);value=FP.DisenchantEstimate(k);near(value.net,9500);assert(value.floor)
    k.itemLevel=39;assert(not FP.DisenchantEstimate(k))
end)

test('ordinary consumables materials bags shirts and low quality gear have no DE value',function()
    for _,class in ipairs({0,1,7}) do local k=fixture(2,class);assert(not FP.DisenchantEstimate(k));near(#FP.DisenchantMaterials(k),0) end
    for _,quality in ipairs({0,1,5,7}) do local k=fixture(quality);assert(not FP.DisenchantEstimate(k)) end
    local k=fixture()
    for _,equip in ipairs({'INVTYPE_BODY','INVTYPE_TABARD','INVTYPE_BAG'}) do FACTS[100].equip=equip;assert(not FP.DisenchantEstimate(k)) end
end)

test('client tooltip prohibition overrides the generic model in any client language',function()
    local k=fixture();local oldAPI,oldText=C_TooltipInfo,ITEM_DISENCHANT_NOT_DISENCHANTABLE
    ITEM_DISENCHANT_NOT_DISENCHANTABLE='Ne peut pas etre desenchante'
    C_TooltipInfo={GetHyperlink=function(link) assert(link=='item:100');return {lines={{rightText='|cffff0000'..ITEM_DISENCHANT_NOT_DISENCHANTABLE..'|r'}}} end,
        GetItemByID=function(id) near(id,100);return {lines={{leftText=ITEM_DISENCHANT_NOT_DISENCHANTABLE}}} end}
    assert(not FP.DisenchantEstimate(k,'item:100'));near(#FP.DisenchantMaterials(k),0)
    C_TooltipInfo,ITEM_DISENCHANT_NOT_DISENCHANTABLE=oldAPI,oldText
end)

test('uncached item data requests metadata instead of selecting a guessed yield band',function()
    local k=fixture();FACTS[100].loading=true
    local previous=C_Item.RequestLoadItemDataByID;local requested
    C_Item.RequestLoadItemDataByID=function(id) requested=id end
    assert(not FP.DisenchantEstimate(k));near(requested,100)
    FACTS[100].loading=nil;assert(FP.DisenchantOutcomes(k));C_Item.RequestLoadItemDataByID=previous
end)

test('missing stale and future material prices leave the entire DE value unresolved',function()
    local k=fixture();pricedGreen()
    FP.market.quotes[FP.KeyString(key(10978))]=nil
    FP.AccountPlanning().quotes[FP.KeyString(key(10978))]=nil
    local value,reason=FP.DisenchantEstimate(k);assert(not value.complete and not value.net);assert(reason:find('Small Glimmering Shard',1,true))
    material(10978,1000)
    for _,at in ipairs({NOW-FP.db.settings.maxAge-1,NOW+1}) do
        FP.market.quotes[FP.KeyString(key(10940))].at=at
        assert(not FP.DisenchantEstimate(k).net)
    end
    FP.market.quotes[FP.KeyString(key(10940))].at=NOW;assert(FP.DisenchantEstimate(k).net)
end)

test('material overrides and configured AH cut are respected and labelled',function()
    local k=fixture();pricedGreen();FP.db.settings.cut=.15
    FP.market.overrides[10940]={unit=200,at=NOW}
    local value,reason=FP.DisenchantEstimate(k);near(value.gross,545);near(value.net,463.25)
    assert(value.manual and reason:find('manual material prices',1,true));FP.db.settings.cut=.05
end)

test('recorded samples are retained without replacing the built-in estimate',function()
    local k=fixture();pricedGreen();enchanter()
    local sample={count=1,materials={[10978]=1000}}
    ForeverProfitAccountDB.markets[FP.marketKey].outcomes[FP.KeyString(k)]=sample
    local value=FP.DisenchantEstimate(k);near(value.net,339.625);near(value.samples,1)
    sample.count=5;near(FP.DisenchantEstimate(k).net,339.625);near(sample.materials[10978],1000)
    C_SpellBook=nil
end)

test('unsupported low rare yields can display a single observation without endorsing it',function()
    local k=fixture(3,4,10);assert(not FP.DisenchantEstimate(k));enchanter()
    ForeverProfitAccountDB.markets[FP.marketKey].outcomes[FP.KeyString(k)]={count=1,materials={[10978]=2}}
    material(10978,1000);local value=FP.DisenchantEstimate(k)
    near(value.net,1900);near(value.samples,1);assert(value.source=='Observed')
    save(100,400,10,10);assert(FP.AssessSaleItem(FP.CarriedSaleItems()[1],{}).advice~='Disenchant');C_SpellBook=nil
end)

test('known enchanters are scoped by realm and faction without hiding the DE price',function()
    local k=fixture();pricedGreen();enchanter();assert(FP.DisenchantEstimate(k).canDisenchant)
    local marketKey=FP.marketKey;FP.marketKey=marketKey..':other'
    local value=FP.DisenchantEstimate(k);near(value.net,339.625);assert(not value.canDisenchant)
    FP.marketKey=marketKey;C_SpellBook={ContainsAnyDisenchantSpell=function() return false end};FP.UpdateDisenchanter()
    assert(not FP.DisenchantEstimate(k).canDisenchant);C_SpellBook=nil
end)

test('bag scans include predicted materials before the first disenchant',function()
    fixture();SALE_BAGS[3].id=10940;material(10940,100)
    local previous=FP.StartTargetScan;local targets
    FP.StartTargetScan=function(_,_,options) targets=options.targets;return true end
    assert(FP.StartSellingScan());local counts={}
    for _,t in ipairs(targets) do counts[t.itemID]=(counts[t.itemID] or 0)+1 end
    near(counts[10940],1);near(counts[10939],1);near(counts[10978],1);near(counts[100],1)
    FP.StartTargetScan=previous
end)

test('learned recipe scans include deduplicated DE materials for uncrafted and bound outputs',function()
    fixture();SALE_BAGS={};FACTS[100].bind=1
    TestRecipes({[1]={id=1,name='Belt',outputID=100,outputCount=1,reagents={{itemID=10940,quantity=2}}},
        [2]={id=2,name='Another Belt',outputID=100,outputCount=1,reagents={{itemID=101,quantity=2}}}})
    local counts={};for _,t in ipairs(FP.ScanTargets('recipes')) do counts[t.itemID]=(counts[t.itemID] or 0)+1 end
    assert(not counts[100]);near(counts[10940],1);near(counts[10939],1);near(counts[10978],1);near(counts[101],1)
    FP.db.plan={[2]=1};local shopping=FP.ScanTargets('shopping');near(#shopping,1);near(shopping[1].itemID,101)
end)

test('selling details show the built-in value and yields on a non-enchanter',function()
    fixture();pricedGreen();NewAH();FP.ahAttached=nil;FP.ShowSellingTools('inventory')
    local panel=AuctionHouseFrame.ForeverProfitSelling;panel.selected=FP.KeyString(key(100,20));FP.Refresh()
    local text=TextOnly(panel.details:GetText())
    assert(text:find('Disenchant / item (estimate): 3s 40c',1,true))
    assert(text:find('1.875x Strange Dust',1,true) and text:find('an enchanter is needed',1,true))
    assert(not text:find('five',1,true));assert(panel.content:GetHeight()>255)
end)

test('profession details expose DE value and profit for multiple outputs before crafting',function()
    fixture();pricedGreen();SALE_BAGS={}
    TestRecipes({[1]={id=1,name='Two Belts',outputID=100,outputCount=2,reagents={{itemID=101,quantity=2}}}})
    local info={recipeID=1,name='Two Belts',learned=true};local data=FP.ProfessionPriceData(info,3)
    local text=TextOnly(FP.ProfessionPriceDetails(data,info))
    assert(text:find('Disenchant / item (estimate): 3s 40c',1,true))
    assert(text:find('Disenchant profit / craft (estimate): +5s 99c',1,true))
    assert(text:find('Base yields',1,true));assert(FP.ProfessionPriceDetails(data,info,true):find('Disenchant / item',1,true))
    FP.db.settings.overhead=20;data=FP.ProfessionPriceData(info,3)
    assert(TextOnly(FP.ProfessionPriceDetails(data,info)):find('Disenchant profit / craft (estimate): +5s 79c',1,true));FP.db.settings.overhead=0
end)

test('AH recipe selling comparison includes the same disenchant value and material breakdown',function()
    fixture();pricedGreen()
    TestRecipes({[1]={id=1,name='Belt',outputID=100,outputCount=1,reagents={{itemID=101,quantity=2}}}})
    FP.ShowSelling(1);local text=TextOnly(FP.sellingFrame.details:GetText())
    assert(text:find('Disenchant / item (estimate): 3s 40c',1,true));assert(text:find('1.875x Strange Dust',1,true))
    FP.sellingFrame:Hide()
end)

C_SpellBook=nil
