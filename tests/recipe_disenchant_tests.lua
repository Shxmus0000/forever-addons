local oldTooltip, oldSpellBook, oldBlockedText = C_TooltipInfo, C_SpellBook, ITEM_DISENCHANT_NOT_DISENCHANTABLE
ITEM_DISENCHANT_NOT_DISENCHANTABLE='Cannot be disenchanted'

function RecipeDisenchantFixture()
    SellingFixture(); C_TooltipInfo=nil; C_SpellBook=nil; FP.ClearDisenchantEligibility()
    FP.db.settings.batch=1; FP.db.settings.overhead=0; FP.db.settings.buyOrCraft=false
    FP.onlyProfitable=false; FP.search=nil; FP.professionFilter=nil
    FACTS[100]={name='Disenchant Belt',quality=2,class=4,level=20,sell=100}
    FACTS[101]={name='Light Leather',sell=10}
    FACTS[10940]={name='Strange Dust'}; FACTS[10939]={name='Greater Magic Essence'}
    FACTS[10978]={name='Small Glimmering Shard'}
    save(100,150,100,20); save(101,100,1000)
    save(10940,100); save(10939,400); save(10978,1000)
    local recipe={id=1,name='Disenchant Belt',outputID=100,outputCount=1,reagents={{itemID=101,quantity=2}}}
    TestRecipes({[1]=recipe}); FP.selectedID=1
    return recipe
end

local function calculate(recipe)
    return FP.CalculateRecipe(recipe,FP.GetPrice,FP.db.settings,FP.BagCount)
end

local function has(text, part)
    assert(TextOnly(text):find(part,1,true),part..' missing from '..TextOnly(text))
end

test('craft-to-DE compares material yield against crafting cost and preserves both sale profits',function()
    local r=calculate(RecipeDisenchantFixture()); local de=r.disenchant
    near(r.cost,200); near(de.net,339.625); near(de.profit,139.625)
    near(r.ahFirstProfit,-57.5); near(r.vendorProfit,-100)
    near(FP.FirstSaleEstimate(r).profit,-57.5); assert(de.usable and FP.IsPositiveRecipeEstimate(r))
    assert(not FP.IsPositiveEstimate(r)); assert(not de.estimate.canDisenchant)
    has(FP.RecipeDisenchantDetails(r),'Disenchanting has the higher estimated return.')
    has(FP.RecipeDisenchantDetails(r),'an enchanter is needed')
end)

test('multi-output DE profit includes overhead once per craft and scales the batch once',function()
    local recipe=RecipeDisenchantFixture(); recipe.outputCount=2
    FP.db.settings.overhead=20; FP.db.settings.batch=3
    local de=calculate(recipe).disenchant
    near(de.cost,220); near(de.net,679.25); near(de.profit,459.25); near(de.batchProfit,1377.75)
end)

test('recipe DE uses the supplied AH cut rather than unrelated global settings',function()
    local recipe=RecipeDisenchantFixture(); local settings=FP.Copy(FP.db.settings); settings.cut=.15
    local r=FP.CalculateRecipe(recipe,FP.GetPrice,settings)
    near(r.disenchant.net,303.875); near(r.disenchant.profit,103.875)
end)

test('DE-only profits stay in the recipe filter and rank by their displayed best return',function()
    local recipe=RecipeDisenchantFixture()
    FACTS[102]={name='Vendor craft',sell=250}; save(102,100)
    local other={id=2,name='Vendor craft',outputID=102,outputCount=1,reagents={{itemID=101,quantity=2}}}
    TestRecipes({[1]=recipe,[2]=other}); FP.onlyProfitable=true
    local rows=FP.RankedRecipes(); near(#rows,2); near(rows[1].recipe.id,1)
    near(FP.RecipeRankingProfit(rows[1]),139.625); near(FP.RecipeRankingProfit(rows[2]),50)
end)

test('higher sale profits remain ahead of DE and both losses disappear from Profitable',function()
    local recipe=RecipeDisenchantFixture(); save(100,600,100,20)
    local r=calculate(recipe); near(FP.RecipeRankingProfit(r),370)
    has(FP.RecipeDisenchantDetails(r),'Selling the crafted item has the higher estimated return.')
    save(101,400); r=calculate(recipe); assert(not FP.IsPositiveRecipeEstimate(r)); assert(r.disenchant.profit<0)
    assert(FP.RecipeDisenchantDetails(r):find('|cfff09589',1,true))
end)

test('no output AH quote is needed to value the crafted disenchant outputs',function()
    local recipe=RecipeDisenchantFixture(); save(100,nil,0,20)
    local r=calculate(recipe); assert(not r.ahFirstProfit); near(r.disenchant.profit,139.625)
    assert(FP.IsPositiveRecipeEstimate(r))
end)

test('missing enchanting prices never create a partial DE profit',function()
    local recipe=RecipeDisenchantFixture(); save(10978,nil)
    local r=calculate(recipe); assert(not r.disenchant.profit and not r.disenchant.net)
    assert(not FP.IsPositiveRecipeEstimate(r)); has(FP.RecipeDisenchantDetails(r),'Small Glimmering Shard')
end)

test('stale future incomplete and manual-only enchanting quotes cannot create a recipe DE profit',function()
    for _,mode in ipairs({'stale','future','incomplete','manual'}) do
        local recipe=RecipeDisenchantFixture(); local quote=FP.market.quotes[FP.KeyString(key(10940))]
        if mode=='stale' then quote.at=NOW-FP.db.settings.maxAge-1
        elseif mode=='future' then quote.at=NOW+1
        elseif mode=='incomplete' then quote.complete=false
        else save(10940,nil); FP.market.overrides[10940]={unit=100,at=NOW} end
        assert(not calculate(recipe).disenchant.profit,mode)
    end
end)

test('missing and stale craft costs never count as zero or current DE profit',function()
    local recipe=RecipeDisenchantFixture(); save(101,nil)
    local r=calculate(recipe); assert(not r.disenchant.profit); near(r.disenchant.net,339.625)
    has(FP.RecipeDisenchantDetails(r),'Scan missing crafting material prices')
    save(101,100); FP.market.quotes[FP.KeyString(key(101))].at=NOW-FP.db.settings.maxAge-1
    r=calculate(recipe); assert(not r.disenchant.profit and r.disenchant.costStale)
    assert(not FP.IsPositiveRecipeEstimate(r)); has(FP.RecipeDisenchantDetails(r),'Craft prices are old')
end)

test('an old equipment sale price does not invalidate fresh craft-to-DE profit',function()
    local recipe=RecipeDisenchantFixture(); save(100,1000,100,20)
    FP.market.quotes[FP.KeyString(key(100,20))].at=NOW-FP.db.settings.maxAge-1
    local r=calculate(recipe); assert(r.disenchant.usable); near(r.disenchant.profit,139.625)
    assert(FP.IsPositiveRecipeEstimate(r))
end)

test('insufficient craft supplies stay out of the profitable filter for the selected batch',function()
    local recipe=RecipeDisenchantFixture(); FP.db.settings.batch=5; save(101,100,4)
    local r=calculate(recipe); assert(r.thin and not r.disenchant.usable)
    assert(not FP.IsPositiveRecipeEstimate(r)); has(FP.RecipeDisenchantDetails(r),'Not enough scanned crafting materials')
end)

test('recipe comparisons exclude prohibited wands bags shirts and ordinary quality gear',function()
    for _,change in ipairs({'wand','bag','shirt','quality','tooltip'}) do
        local recipe=RecipeDisenchantFixture()
        if change=='wand' then recipe.outputID=11288; FACTS[11288]={quality=2,class=2,level=23}
        elseif change=='bag' then FACTS[100].equip='INVTYPE_BAG'
        elseif change=='shirt' then FACTS[100].equip='INVTYPE_BODY'
        elseif change=='quality' then FACTS[100].quality=1
        else C_TooltipInfo={GetItemByID=function() return {lines={{leftText=ITEM_DISENCHANT_NOT_DISENCHANTABLE}}} end} end
        assert(not calculate(recipe).disenchant,change)
    end
end)

test('loading equipment and unsupported recipe costs never produce DE profits',function()
    local recipe=RecipeDisenchantFixture(); FACTS[100].loading=true
    local r=calculate(recipe); assert(r.disenchant and not r.disenchant.profit)
    FACTS[100].loading=nil; recipe.costUnsupported='Complex ingredients'; assert(not calculate(recipe).disenchant)
    recipe.costUnsupported=nil; recipe.outputCount=nil; assert(not calculate(recipe).disenchant)
end)

test('bound recipe outputs show DE reference value and the current-character requirement',function()
    local recipe=RecipeDisenchantFixture(); FACTS[100].bind=1; recipe.cannotAuction=true
    recipe.unsupported='Bound / quest item output'; recipe.vendorEligible=true
    local r=calculate(recipe); assert(not r.ahFirstProfit); near(r.disenchant.profit,139.625)
    has(FP.RecipeDisenchantDetails(r),'this character must be able to disenchant it')
end)

test('recipe redraws cache eligibility but immediately reprice changed material quotes',function()
    local recipe=RecipeDisenchantFixture(); local calls=0
    C_TooltipInfo={GetItemByID=function() calls=calls+1; return {lines={{leftText='Disenchant Belt'}}} end}
    local first=calculate(recipe).disenchant.profit
    calculate(recipe); calculate(recipe); near(calls,1)
    save(10940,200); assert(calculate(recipe).disenchant.profit>first); near(calls,1)
    FP.ClearDisenchantEligibility(100); calculate(recipe); near(calls,2)
end)

test('recipe scan covers the exact output ingredients and every DE material once',function()
    local recipe=RecipeDisenchantFixture(); recipe.reagents[#recipe.reagents+1]={itemID=10940,quantity=1}
    local counts={}; for _,target in ipairs(FP.ScanTargets('recipes',1)) do counts[target.itemID]=(counts[target.itemID] or 0)+1 end
    for _,id in ipairs({100,101,10940,10939,10978}) do near(counts[id],1) end
end)

test('AH recipe rows keep sale profit and show a separate coloured DE estimate',function()
    RecipeDisenchantFixture(); NewAH(); FP.ahAttached=nil; FP.ShowWindow('recipes')
    local panel=AuctionHouseFrame.ForeverProfitRecipes; local row=panel.rows[1]
    has(row.profit:GetText(),'-0s 58c'); has(row.profitBasis:GetText(),'DE ~ +1s 40c')
    assert(row.profitBasis:GetText():find('|cff8cdaa0',1,true)); has(row.state:GetText(),'AH first sale')
    has(panel.details:GetText(),'DE value / craft after AH cut: 3s 40c')
    has(panel.details:GetText(),'Disenchant profit / craft (estimate): +1s 40c')
    panel.filter:SetChecked(true); Click(panel.filter); assert(panel.rows[1]:IsShown())
    save(10940,nil); FP.Refresh(); assert(not panel.rows[1]:IsShown())
    panel.filter:SetChecked(false); Click(panel.filter); has(panel.rows[1].profitBasis:GetText(),'Scan prices')
end)

test('profession inline and detailed recipe panels share the craft-to-DE totals',function()
    RecipeDisenchantFixture(); local info={recipeID=1,name='Disenchant Belt',learned=true}
    local data=FP.ProfessionPriceData(info,3)
    for _,text in ipairs({FP.ProfessionPriceDetails(data,info),FP.InlineProfessionText(data,info)}) do
        has(text,'Disenchant profit / craft (estimate): +1s 40c'); has(text,'DE profit / batch of 3: +4s 19c')
        has(text,'AH profit'); has(text,'Vendor profit')
    end
end)

C_TooltipInfo,C_SpellBook=oldTooltip,oldSpellBook
ITEM_DISENCHANT_NOT_DISENCHANTABLE=oldBlockedText
FP.onlyProfitable=false; FP.db.settings.buyOrCraft=true; FP.ClearDisenchantEligibility()
