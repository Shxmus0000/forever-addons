local samples={
    {id=171,name='Alchemy'}, {id=164,name='Blacksmithing'}, {id=333,name='Enchanting'},
    {id=202,name='Engineering'}, {id=165,name='Leatherworking'}, {id=197,name='Tailoring'},
    {id=186,name='Mining'}, {id=185,name='Cooking'}, {id=129,name='First Aid'},
    {id=182,name='Herbalism',gathering=true}, {id=393,name='Skinning',gathering=true},
    {id=356,name='Fishing',gathering=true},
}
local meta, spells, schematics, owners, changing, foreign, current
local function setup(selected)
    resetMarket();FP.db.professions={};FP.db.recipes={};FP.db.plan={};FP.recipeSession={}
    FP.ownedProfessions={};FP.professionsReady=false;FP.professionFilter=nil
    FP.discoveryJob=nil;FP.discoveryDue=nil;FP.discoveryRetries=0;FP.newRecipeIDs={}
    FP.rosterSignature=nil;FP.rosterCheckDue=nil
    ROSTER={};PROFESSION_ROWS={};meta={};spells={};schematics={};owners={};changing=false;foreign=false;current=nil
    for slot,prof in pairs(selected or {}) do
        ROSTER[slot]=slot;PROFESSION_ROWS[slot]={id=prof.id,name=prof.name,rank=140,max=225}
        local id=prof.id*100
        spells[prof.id]=prof.gathering and {} or {id,id+1}
        if not prof.gathering then
            meta[id]={name=prof.name .. ' recipe',learned=true}
            meta[id+1]={name='Unlearned recipe',learned=false}
            owners[id]={professionID=prof.id};owners[id+1]={professionID=prof.id}
            schematics[id]={quantityMin=1,quantityMax=1,outputItemID=10,
                reagentSlotSchematics={{required=true,quantityRequired=2,reagents={{itemID=20}}}}}
        end
    end
    C_TradeSkillUI={
        GetProfessionSpells=function(id) return spells[id] end,
        GetProfessionInfoByRecipeID=function(id) return owners[id] end,
        GetProfessionInfoBySkillLineID=function(id) return {professionID=id,profession=id+1000} end,
        GetRecipeInfo=function(id) return meta[id] end,
        GetRecipeSchematic=function(id) return schematics[id] end,
        GetRecipeOutputItemData=function(id) local s=schematics[id];return s and {itemID=s.outputItemID} end,
        GetBaseProfessionInfo=function() return current and {professionID=current,professionName='Open profession'} end,
        IsDataSourceChanging=function() return changing end,
        IsTradeSkillLinked=function() return foreign end,
        OpenTradeSkill=function(id) current=id;return true end,
    }
    FP.RefreshProfessions()
end
local function discover()
    FP.ScheduleDiscovery();CLOCK=CLOCK+0.5;FP.ProfessionTick()
    for _=1,100 do if not FP.discoveryJob then break end;CLOCK=CLOCK+0.1;FP.ProfessionTick() end
end
for _,prof in ipairs(samples) do
    test('automatic discovery supports '..prof.name,function()
        setup({[1]=prof});discover()
        assert(FP.ownedProfessions[prof.id]);near(FP.ownedProfessions[prof.id].skill,140)
        if prof.gathering then assert(next(FP.db.recipes)==nil)
        else
            local r=FP.db.recipes[prof.id*100];assert(r and FP.IsRecipeAvailable(r));near(r.professionID,prof.id)
            assert(not FP.db.recipes[prof.id*100+1]);assert(current==nil,'discovery opened a profession window')
        end
    end)
end
test('client-reported profession IDs work without a hardcoded allowlist',function()
    setup({[1]={id=9999,name='New crafting profession'}});discover()
    assert(FP.IsRecipeAvailable(FP.db.recipes[999900]));near(FP.db.recipes[999900].professionID,9999)
end)
test('empty primary slots do not hide secondary professions',function()
    setup({[1]=samples[1],[4]=samples[8],[7]=samples[9]});discover()
    near(#FP.ProfessionList(),3);assert(FP.db.recipes[18500] and FP.db.recipes[12900])
end)
test('profession enum fallback is read and assigned to the real skill line',function()
    setup({[1]=samples[1]});spells[1171]=spells[171];spells[171]={};discover();assert(FP.IsRecipeAvailable(FP.db.recipes[17100]))
end)
test('same recipe IDs from different discovery paths are processed once',function()
    setup({[1]=samples[1]});spells[171]={17100,17100};discover();near(#FP.RankedRecipes(),1)
end)
test('foreign profession returned by recipe metadata cannot be relabelled as owned',function()
    setup({[1]=samples[1]});owners[17100]={professionID=197};discover();assert(not FP.db.recipes[17100])
end)
test('child skill line is attached to the learned parent profession',function()
    setup({[1]=samples[1]});owners[17100]={professionID=2500,parentProfessionID=171};discover()
    near(FP.db.recipes[17100].professionID,171);near(FP.db.recipes[17100].skillLineID,2500)
end)
test('zero parent ID falls back to the actual profession ID',function()
    setup({[1]=samples[1]});owners[17100]={professionID=171,parentProfessionID=0};discover();assert(FP.db.recipes[17100])
end)
test('linked or NPC profession view blocks automatic ownership discovery',function()
    setup({[1]=samples[1]});foreign=true;discover();assert(next(FP.db.recipes)==nil)
    foreign=false;C_TradeSkillUI.IsNPCCrafting=function() return true end;discover();assert(next(FP.db.recipes)==nil)
end)
test('switching recipe source defers rather than committing stale source data',function()
    setup({[1]=samples[1]});changing=true;discover();assert(next(FP.db.recipes)==nil)
    changing=false;events.dispatch(nil,'TRADE_SKILL_DATA_SOURCE_CHANGED');discover();assert(FP.db.recipes[17100])
end)
test('new recipe event discovers a learned recipe without opening its profession',function()
    setup({[1]=samples[1]});discover();meta[17102]={name='New potion',learned=true};owners[17102]={professionID=171};schematics[17102]=schematics[17100]
    events.dispatch(nil,'NEW_RECIPE_LEARNED',17102);CLOCK=CLOCK+0.5;FP.ProfessionTick()
    assert(FP.db.recipes[17102] and current==nil)
end)
test('late new-recipe metadata is retried after the learning event',function()
    setup({[1]=samples[1]});events.dispatch(nil,'NEW_RECIPE_LEARNED',17102);CLOCK=CLOCK+0.5;FP.ProfessionTick()
    assert(FP.discoveryDue)
    meta[17102]={name='Delayed potion',learned=true};owners[17102]={professionID=171};schematics[17102]=schematics[17100]
    CLOCK=CLOCK+2.1;FP.ProfessionTick();assert(FP.db.recipes[17102])
end)
test('unknown recipe metadata never turns into proof of learning',function()
    setup({[1]=samples[1]});meta[17100].learned=nil;discover();assert(not FP.db.recipes[17100])
end)
test('delayed login roster triggers discovery when it becomes available',function()
    setup({[1]=samples[1]});ROSTER={};discover();assert(next(FP.db.recipes)==nil)
    ROSTER={1};CLOCK=CLOCK+1.1;FP.ProfessionTick();CLOCK=CLOCK+0.5;FP.ProfessionTick()
    assert(FP.db.recipes[17100])
end)
test('busy profession source at login is automatically retried',function()
    setup({[1]=samples[1]});changing=true;discover();assert(FP.discoveryDue)
    changing=false;CLOCK=CLOCK+2.1;FP.ProfessionTick();assert(FP.db.recipes[17100])
end)
test('known recipe can be shown loading but never costed from missing reagents',function()
    setup({[1]=samples[1]});local saved=schematics[17100];schematics[17100]=nil;discover()
    local r=FP.db.recipes[17100];assert(FP.IsRecipeAvailable(r) and r.loading and not FP.CanPlan(r))
    assert(not FP.AddToPlan(17100,1))
    schematics[17100]=saved;CLOCK=CLOCK+2.1;FP.ProfessionTick();assert(FP.CanPlan(FP.db.recipes[17100]))
end)
test('item-data event finishes recipe pricing even with the profession window closed',function()
    setup({[1]=samples[1]});FACTS[10]={loading=true};discover();assert(FP.db.recipes[17100].pendingItemData)
    FACTS[10]=nil;FP.professionOpen=false;events.dispatch(nil,'GET_ITEM_INFO_RECEIVED',10)
    CLOCK=CLOCK+.11;FP.FlushDeferredScanWork()
    CLOCK=CLOCK+0.5;FP.ProfessionTick();assert(not FP.db.recipes[17100].pendingItemData)
end)
test('opening a profession uses its actual detected skill ID',function()
    setup({[1]=samples[6]});assert(FP.OpenProfession(197));near(current,197);assert(not FP.OpenProfession(165))
end)
test('filtered lists never remove other learned recipes',function()
    setup({[1]=samples[1]});discover();meta[17102]={name='Filtered potion',learned=true};owners[17102]={professionID=171};schematics[17102]=schematics[17100]
    current=171;C_TradeSkillUI.GetFilteredRecipeIDs=function() return {17102} end;FP.ScanRecipes()
    assert(FP.db.recipes[17100] and FP.db.recipes[17102] and FP.db.professions[171].filtered)
    C_TradeSkillUI.GetFilteredRecipeIDs=function() return {} end;FP.ScanRecipes();assert(FP.db.recipes[17100] and FP.db.recipes[17102])
end)
test('learned recipes are remembered separately for each profession',function()
    setup({[1]=samples[1],[2]=samples[6],[5]=samples[8]});discover();near(#FP.RankedRecipes(),3)
    FP.professionFilter=197;near(#FP.RankedRecipes(),1);near(FP.RankedRecipes()[1].recipe.professionID,197)
    for _,target in ipairs(FP.ScanTargets('recipes')) do assert(target.itemID==10 or target.itemID==20) end
end)
test('changing professions hides old recipes and removes their plans after stable confirmation',function()
    setup({[1]=samples[1],[2]=samples[6]});discover();FP.AddToPlan(17100,2)
    ROSTER={[2]=2};FP.RefreshProfessions()
    assert(not FP.IsRecipeAvailable(FP.db.recipes[17100]));near(#FP.BuildShoppingList().recipes,0)
    assert(not FP.AddToPlan(17100,1));near(FP.db.plan[17100],2)
    CLOCK=CLOCK+1;FP.RefreshProfessions();assert(not FP.db.recipes[17100] and not FP.db.plan[17100]);assert(FP.db.recipes[19700])
end)
test('temporary empty login roster never deletes saved recipes',function()
    setup({[1]=samples[1]});discover();ROSTER={};FP.RefreshProfessions();CLOCK=CLOCK+1;FP.RefreshProfessions()
    assert(FP.db.recipes[17100] and not FP.IsRecipeAvailable(FP.db.recipes[17100]))
end)
test('explicit unlearned state removes recipe and its shopping plan',function()
    setup({[1]=samples[1]});discover();FP.AddToPlan(17100,2);meta[17100].learned=false;discover()
    assert(FP.db.recipes[17100] and FP.db.plan[17100]==2)
    current=171;FP.professionOpen=true
    C_TradeSkillUI.GetAllRecipeIDs=function() return {17100} end
    FP.ScanRecipes();FP.professionOpen=false
    assert(not FP.db.recipes[17100] and not FP.db.plan[17100])
end)
test('saved learned recipes can be priced before crafting knowledge is reverified',function()
    setup({[1]=samples[1]});discover();FP.recipeSession={}
    near(#FP.RankedRecipes(),1);assert(not FP.CanPlan(FP.db.recipes[17100]))
    discover();assert(FP.CanPlan(FP.db.recipes[17100]))
end)
test('AH Add to shopping uses saved recipes after reload with no book or a different profession open',function()
    setup({[1]=samples[5],[2]=samples[1]})
    schematics[17100].outputItemID=11
    schematics[17100].reagentSlotSchematics[2]={required=true,quantityRequired=3,reagents={{itemID=21}}}
    discover()
    FP.professionOpen=false;FP.recipeSession={};FP.Init()
    C_TradeSkillUI.GetRecipeInfo=function(id)
        if current then return {recipeID=id,name=meta[id].name,learned=owners[id].professionID==current} end
    end
    discover()
    local ah=NewAH();FP.ahAttached=nil;FP.ahOpen=true;FP.AttachAuctionUI();FP.ShowWindow('recipes')
    local panel=ah.ForeverProfitRecipes
    local function add(id,count)
        for _,row in ipairs(panel.rows) do
            if row.result and row.result.recipe.id==id then
                Click(row);assert(panel.add.enabled,'saved recipe should be available for shopping')
                panel.quantity:SetText(tostring(count));Click(panel.add)
                return
            end
        end
        error('missing recorded recipe '..id)
    end
    local batch=FP.db.settings.batch
    add(17100,2)
    assert(not current and not FP.professionOpen and not next(FP.recipeSession))
    near(FP.BuildShoppingList().byID[21].needed,6)
    current=171;FP.professionOpen=true;discover()
    assert(not FP.recipeSession[16500])
    add(16500,3)
    assert(current==171 and not FP.recipeSession[16500] and FP.ShoppingScanPending())
    local targets={}
    for _,t in ipairs(FP.ScanTargets('shopping')) do targets[t.itemID]=true end
    assert(targets[10] and targets[11] and targets[20] and targets[21])
    current=nil;FP.professionOpen=false;FP.recipeSession={};FP.Init();FP.RefreshProfessions()
    FP.ShowWindow('shopping')
    local shopping=ah.ForeverProfitShopping
    near(#shopping.list.recipes,2);near(shopping.list.byID[20].needed,10);near(shopping.list.byID[21].needed,6)
    near(FP.db.plan[16500],3);near(FP.db.plan[17100],2)
    Click(shopping.planRows[1].plus);near(shopping.list.byID[20].needed,12)
    assert(not current and not next(FP.recipeSession))
    Click(shopping.planRows[1]);assert(shopping.find:GetText()=='Open recipe' and shopping.find.enabled)
    local previous,selected=FP.nativeProfessionPage
    FP.nativeProfessionPage=CreateFrame('Frame',nil,UIParent)
    FP.nativeProfessionPage.SelectRecipe=function(_,info) selected=info.recipeID end
    Click(shopping.find)
    assert(current==165 and selected==16500 and not FP.recipeSession[16500])
    FP.nativeProfessionPage:Hide();FP.nativeProfessionPage=previous;FP.professionOpen=false
    FP.db.settings.batch=batch;ah:Hide();FP.ahOpen=false
end)
test('character DB switch cannot supply another characters profession recipes',function()
    setup({[1]=samples[1]});discover();local first=ForeverProfitDB
    ForeverProfitDB={};FP.recipeSession={};FP.ownedProfessions={};FP.Init();FP.RefreshProfessions()
    assert(next(FP.db.recipes)==nil)
    ForeverProfitDB=first;FP.Init();FP.recipeSession={};near(#FP.RankedRecipes(),1)
end)
test('reading Leatherworking then Alchemy preserves both books for later AH scans',function()
    setup({[1]=samples[5],[2]=samples[1]})
    schematics[17100].outputItemID=11
    schematics[17100].reagentSlotSchematics[2]={required=true,quantityRequired=1,reagents={{itemID=21}}}
    C_TradeSkillUI.GetAllRecipeIDs=function() return current and spells[current] or {} end
    C_TradeSkillUI.GetRecipeInfo=function(id)
        return {recipeID=id,name=meta[id].name,learned=meta[id].learned and owners[id].professionID==current}
    end
    FP.professionOpen=true;current=165;FP.ScanRecipes()
    assert(FP.AddToPlan(16500,2))
    current=171;FP.ScanRecipes();discover()
    assert(FP.db.recipes[16500] and FP.db.recipes[17100] and FP.db.plan[16500]==2)
    assert(not FP.db.catalog[16500] and FP.AccountPlanning().characters[FP.CharacterKey()].recipes[16500])

    -- After a reload, the client has a roster but no open book to report learning from.
    FP.professionOpen=false;current=nil;FP.recipeSession={};FP.Init();discover()
    near(#FP.RankedRecipes(),2);assert(FP.db.plan[16500]==2 and not FP.CanPlan(FP.db.recipes[16500]))
    local ah=NewAH();FP.ahAttached=nil;FP.ahOpen=true;FP.AttachAuctionUI();FP.ShowWindow('recipes')
    local panel=ah.ForeverProfitRecipes
    local prices={[10]=500,[11]=600,[20]=100,[21]=30}
    C_AuctionHouse.SendSearchQuery=function() end
    C_AuctionHouse.HasFullCommoditySearchResults=function() return true end
    C_AuctionHouse.GetNumCommoditySearchResults=function() return 1 end
    C_AuctionHouse.GetCommoditySearchResultInfo=function(id) return {unitPrice=prices[id],quantity=100} end
    for pass=1,2 do
        -- A profession filter changes the list, never the scan. Repeat while quotes are fresh.
        FP.professionFilter=pass==1 and 165 or 171
        FP.Refresh();Click(panel.scan)
        local job=assert(FP.scanner.job);near(#job.targets,4)
        local seen={}
        for _,target in ipairs(job.targets) do
            assert(prices[target.itemID] and not seen[target.itemID]);seen[target.itemID]=true
        end
        for tick=1,30 do
            if not FP.scanner.job then break end
            CLOCK=CLOCK+1;FP.ScanTick()
            if job.current and job.sent then FP.SearchEvent(job.current.itemID,true) end
        end
        assert(not FP.scanner.job)
        for id,expected in pairs(prices) do near(FP.GetPrice(id,nil,'output').unit,expected) end
        prices[10],prices[11]=700,850
    end
    FP.professionFilter=nil;FP.Refresh();near(#FP.RankedRecipes(),2)
    assert(panel.professionFilter:GetText()=='All professions' and not panel.rows[3].result)
    for i=1,2 do
        local result=assert(panel.rows[i].result)
        near(result.outputPrice.unit,prices[result.recipe.outputID])
    end
    ah:Hide();FP.ahOpen=false
end)
test('AH recipe rows distinguish professions even when recipe names match',function()
    setup({[1]=samples[5],[2]=samples[1]})
    local name='A long recipe name shared by two professions'
    meta[16500].name=name;meta[17100].name=name;discover()
    FP.db.recipes[16500].professionName=nil
    local ah=NewAH();FP.ahAttached=nil;FP.ahOpen=true;FP.AttachAuctionUI();FP.ShowWindow('recipes')
    local panel=ah.ForeverProfitRecipes
    local function checkRows()
        local shown={}
        for _,row in ipairs(panel.rows) do
            if row:IsShown() then
                assert(row.name:GetText()==name)
                shown[row.result.recipe.id]=row.profession:GetText()
                assert(row.profession:GetStringWidth()<=row.profession:GetWidth())
            end
        end
        return shown
    end
    local all=checkRows()
    assert(all[16500]=='Leatherworking' and all[17100]=='Alchemy')
    Click(panel.professionFilter)
    local filtered=checkRows()
    assert(filtered[17100]=='Alchemy' and not filtered[16500])
    Click(panel.professionFilter);Click(panel.professionFilter)
    all=checkRows()
    assert(all[16500]=='Leatherworking' and all[17100]=='Alchemy')
    ah:Hide();FP.ahOpen=false
end)
test('incomplete background reads keep the last usable schematic',function()
    setup({[1]=samples[1]});discover()
    local previous=FP.db.recipes[17100]
    schematics[17100]=nil;discover()
    assert(FP.db.recipes[17100]==previous);near(#FP.ScanTargets('recipes'),2)
    schematics[17100]={quantityMin=1,quantityMax=1,reagentSlotSchematics={}};discover()
    assert(FP.db.recipes[17100]==previous);near(#FP.ScanTargets('recipes'),2)
end)
test('a recipe with temporarily missing profession metadata keeps its recorded owner',function()
    setup({[1]=samples[5],[2]=samples[1]});discover()
    local leather=FP.db.recipes[16500]
    owners[16500]=nil
    current=171;FP.professionOpen=true
    C_TradeSkillUI.GetAllRecipeIDs=function() return {16500,17100} end
    FP.ScanRecipes();FP.professionOpen=false
    assert(FP.db.recipes[16500]==leather and leather.professionID==165)
end)
test('enchant services support material costs and plans without a fabricated AH profit',function()
    setup({[1]=samples[3]});meta[33300].isEnchantingRecipe=true;schematics[33300].outputItemID=nil;discover();save(20,100)
    local r=FP.db.recipes[33300];assert(FP.CanPlan(r));local result=FP.Calculate(r,FP.GetPrice,FP.db.settings,FP.BagCount)
    near(result.cost,200);assert(result.materialsComplete and not result.profit and not result.complete)
    assert(FP.AddToPlan(33300,2));near(FP.BuildShoppingList().rows[1].needed,4)
    local targets=FP.ScanTargets('recipes');near(#targets,1);near(targets[1].itemID,20)
end)
test('tradeable enchanting output is priced as an item when provided by the client',function()
    setup({[1]=samples[3]});meta[33300].isEnchantingRecipe=true;discover();save(20,100);save(10,1000)
    local result=FP.Calculate(FP.db.recipes[33300],FP.GetPrice,FP.db.settings,FP.BagCount)
    assert(result.complete);near(result.profit,750)
end)
test('zero item ID for an enchant service does not wait for nonexistent item data',function()
    setup({[1]=samples[3]});meta[33300].isEnchantingRecipe=true;schematics[33300].outputItemID=0;discover()
    local r=FP.db.recipes[33300];assert(FP.CanPlan(r) and not r.outputID and not r.pendingItemData)
    assert(r.unsupported=='Enchant service: no AH item output')
end)
test('bound crafts support material plans but no AH profit',function()
    setup({[1]=samples[4]});FACTS[10]={bind=1};discover();save(20,100)
    local r=FP.db.recipes[20200];assert(FP.CanPlan(r));local result=FP.Calculate(r,FP.GetPrice,FP.db.settings,FP.BagCount)
    near(result.cost,200);assert(not result.profit)
end)
test('missing materials do not make a learned recipe unavailable for analysis',function()
    setup({[1]=samples[1]});meta[17100].craftable=false;discover();assert(FP.CanPlan(FP.db.recipes[17100]))
end)
test('complex required ingredient alternatives stay explicitly unsupported',function()
    setup({[1]=samples[1]});schematics[17100].reagentSlotSchematics[1].reagents[2]={itemID=21};discover()
    assert(FP.IsRecipeAvailable(FP.db.recipes[17100]) and not FP.CanPlan(FP.db.recipes[17100]))
    assert(not FP.AddToPlan(17100,1))
end)
test('large discovery yields after 20 recipes instead of blocking a frame',function()
    setup({[1]=samples[1]});spells[171]={}
    for i=1,65 do local id=20000+i;spells[171][i]=id;meta[id]={name='Potion '..i,learned=true};owners[id]={professionID=171};schematics[id]=schematics[17100] end
    FP.BeginDiscovery();FP.ProfessionTick();assert(FP.discoveryJob);near(FP.discoveryJob.index,21)
    FP.ProfessionTick();FP.ProfessionTick();FP.ProfessionTick();assert(not FP.discoveryJob);near(#FP.RankedRecipes(),65)
end)
-- Restore a normal character for the rest of the scanner and UI suite.
setup({[1]=samples[5],[2]=samples[11],[4]=samples[8]})
FP.discoveryJob=nil;FP.discoveryDue=nil;FP.newRecipeIDs={};FP.professionFilter=nil
