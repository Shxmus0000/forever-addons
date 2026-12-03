local function scanFixture()
    local high,low=PlanningFixture();FP.db.plan={};FP.db.settings.workflowVisible=false
    high.maxTrivialLevel,high.itemLevel=300,45;low.maxTrivialLevel,low.itemLevel=75,15
    high.reagents={{itemID=30,quantity=2},{itemID=40,quantity=1}};low.reagents={{itemID=30,quantity=1}}
    FACTS[40]={name='High recipe material',sell=1};save(40,20,100)
    return high,low
end

test('profession price scans group highest skill recipes first and deduplicate shared materials',function()
    local high,low=scanFixture();FP.professionFilter=999;FP.onlyProfitable=true
    local t=FP.ScanTargets('recipes');near(t[1].itemID,200);near(t[2].itemID,30);near(t[3].itemID,40);near(t[4].itemID,20)
    near(#t,4);FP.professionFilter=nil;FP.onlyProfitable=false
    high.maxTrivialLevel=25;t=FP.ScanTargets('recipes');near(t[1].itemID,20);near(t[2].itemID,30);near(t[3].itemID,200)
end)

test('scan order includes higher level alt recipes and leaves unknown skill levels last',function()
    local high,low=scanFixture();high.maxTrivialLevel=nil
    local alt=FP.Copy(low);alt.id=5000;alt.outputID=60;alt.maxTrivialLevel=250
    FACTS[60]={name='Alt craft',sell=1}
    FP.AccountPlanning().characters.Alt={name='Alchemist',professions={[165]={active=true}},recipes={[5000]=alt}}
    local t=FP.ScanTargets('recipes');near(t[1].itemID,60);near(t[3].itemID,20);near(t[4].itemID,200)
end)

test('scan ties use output level then recipe ID deterministically',function()
    local high,low=scanFixture();high.maxTrivialLevel=75
    local entries={{recipe=low},{recipe=high}};FP.SortRecipeEntries(entries);near(entries[1].recipe.id,1001)
    high.itemLevel=10;FP.SortRecipeEntries(entries);near(entries[1].recipe.id,1002)
    high.itemLevel=15;FP.SortRecipeEntries(entries);near(entries[1].recipe.id,1001)
end)

test('profession discovery reads current high-level recipe metadata before old low-level cache',function()
    scanFixture()
    C_TradeSkillUI.GetRecipeInfo=function(id) return {learned=true,maxTrivialLevel=id==1002 and 400 or 50,itemLevel=1} end
    C_TradeSkillUI.GetProfessionSpells=function() return {1001,1002} end
    FP.BeginDiscovery();near(FP.discoveryJob.entries[1].id,1002);near(FP.discoveryJob.entries[2].id,1001)
    FP.discoveryJob,FP.discoveryDue=nil,nil
end)

test('manual profession refresh reads high to low without mutating the native recipe ID list',function()
    scanFixture();local native={1002,1001};local seen={};local original=FP.ReadRecipe
    C_TradeSkillUI.GetBaseProfessionInfo=function() return {professionID=165} end
    C_TradeSkillUI.GetAllRecipeIDs=function() return native end
    C_TradeSkillUI.GetRecipeInfo=function(id) return {learned=true,maxTrivialLevel=id==1001 and 300 or 75,itemLevel=1} end
    C_TradeSkillUI.GetRecipeSchematic=function() return {} end
    FP.ReadRecipe=function(id) seen[#seen+1]=id;return true end
    FP.ScanRecipes();FP.ReadRecipe=original
    near(seen[1],1001);near(seen[2],1002);near(native[1],1002);near(native[2],1001)
    FP.discoveryDue=nil
end)

test('automatic missing-price scans retain descending recipe priority',function()
    scanFixture();FP.ahOpen=true;FP.ahAttached=nil;NewAH();FP.AttachAuctionUI();FP.ShowWindow('recipes')
    NOW=NOW+22000;FP.db.settings.autoRecipeScan=true;FP.BeginScanVisit()
    FP.discoveryDue,FP.discoveryJob=nil,nil
    C_AuctionHouse.IsThrottledMessageSystemReady=function() return true end
    C_AuctionHouse.SendSearchQuery=function() end
    FP.autoScan.nextCheck=0;FP.AutoScanTick()
    assert(FP.scanner.job and FP.scanner.job.automatic);near(FP.scanner.job.targets[1].itemID,200)
    FP.CancelScan()
end)
