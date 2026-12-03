"""Deterministic offline workload counts; elapsed time is not live WoW CPU usage."""
from pathlib import Path
import json
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "addons/tests"))
import run_tests

lua = run_tests.lua
lua.execute(r'''
-- IsShown tests the frame itself; IsVisible also checks every parent in WoW.
local frameMethods=getmetatable(UIParent).__index
function frameMethods:IsShown() return self.shown end
function frameMethods:IsVisible() return self.shown and (not self.parent or self.parent:IsVisible()) end
function BenchmarkFixture(mode)
    FirstSaleFixture()
    for _,frame in ipairs(FRAMES) do
        if frame:GetParent()==UIParent and frame~=UIParent then frame:Hide() end
    end
    local ah=AuctionHouseFrame
    FP.panels={ah.ForeverProfitRecipes,ah.ForeverProfitShopping}
    FP.frame=nil;FP.ahOpen=false;FP.ShowWindow('recipes')
    FP.frame:Hide();ah:Hide();FP.nativeProfessionPage=nil
    FP.db.settings.workflowVisible=false;FP.db.settings.autoRecipeScan=false
    FP.db.settings.buyOrCraft=true;FP.db.plan={};FP.search=nil;FP.onlyProfitable=false;FP.professionFilter=nil
    local records,infos={},{}
    for i=1,250 do
        local id,output=10000+i,20000+i
        records[id]={id=id,name='Benchmark craft '..i,outputID=output,outputCount=1,professionID=165,
            reagents={{itemID=20,quantity=1},{itemID=30,quantity=1}}}
        FACTS[output]={name=records[id].name,sell=100,class=7,bind=0}
        save(output,1500+i,100)
        if i<=10 then infos[#infos+1]={recipeID=id,name=records[id].name,learned=true} end
    end
    save(20,100,10000);save(30,10,10000);TestRecipes(records)
    FP.professionOpen=false;FP.discoveryJob=nil;FP.discoveryDue=nil;FP.rosterCheckDue=nil
    FP.recipeHistoryDue=nil;FP.chartRecipeQueue=nil;FP.scanner.job=nil;FP.ledgerDirtyAt=nil;FP.pendingCrafts={}
    FP.professionFilter=nil;FP.newRecipeIDs={};FP.QueueRecipeScan()
    if mode=='recipes' then FP.ahOpen=true;ah:Show();ah:SetDisplayMode(FP.recipeMode)
    elseif mode=='profession' then
        local frame=NewProfessionUI(infos);frame:SetPoint('TOPLEFT',UIParent,'TOPLEFT',100,-100)
        local page=frame.CraftingPage;page.CreateButton=FP.Button(page,'Create',0,0,110,function() end)
        page.CreateButton:ClearAllPoints();page.CreateButton:SetPoint('BOTTOMRIGHT',page,'BOTTOMRIGHT',-9,13)
        FP.AttachProfessionUI();FP.professionOpen=true
    end
    FP.discoveryJob=nil;FP.discoveryDue=nil;FP.recipeHistoryDue=nil;FP.chartRecipeQueue=nil
    for _,frame in ipairs(FRAMES) do
        if frame.scripts.OnUpdate and frame.scripts.OnEvent then BENCH_UPDATE=frame.scripts.OnUpdate;break end
    end
    assert(BENCH_UPDATE)
end
function BenchmarkAdvance(seconds)
    for i=1,seconds*10 do
        CLOCK=CLOCK+.1;NOW=NOW+.1;BENCH_UPDATE(nil,.1)
    end
end
function BenchmarkCounters()
    BENCH_COUNTS={};BENCH_ORIGINALS={}
    for _,name in ipairs({'Calculate','CalculateMaterials','GetSaleInfo','KnownCrafters','BuildShoppingList','ScanTargets','ItemFacts',
        'RecipeCoverage','ProfitReport','RenderRecipePanel','RefreshProfessionPrices','WorkflowState'}) do
        local original=FP[name];BENCH_ORIGINALS[name]=original;BENCH_COUNTS[name]=0
        FP[name]=function(...) BENCH_COUNTS[name]=BENCH_COUNTS[name]+1;return original(...) end
    end
end
function BenchmarkRestore()
    for name,fn in pairs(BENCH_ORIGINALS) do FP[name]=fn end
end
''')
results = {"version": lua.globals().FP.version, "recipes": 250, "simulated_seconds": 60,
           "note": "Offline Lua 5.1 workload; illustrative data, not measured game-client CPU.", "scenarios": {}}
for scenario in ("closed", "recipes", "profession"):
    lua.globals().BenchmarkFixture(scenario)
    lua.globals().BenchmarkAdvance(30)
    lua.globals().BenchmarkCounters()
    started = time.perf_counter()
    lua.globals().BenchmarkAdvance(60)
    elapsed = time.perf_counter() - started
    counts = dict(lua.globals().BENCH_COUNTS.items())
    lua.globals().BenchmarkRestore()
    results["scenarios"][scenario] = {"elapsed_ms": round(elapsed * 1000, 2), "calls": counts}
destination = ROOT / "outputs" / (sys.argv[1] if len(sys.argv) > 1 else "performance-current.json")
destination.write_text(json.dumps(results, indent=2) + "\n", encoding="utf-8")
print(json.dumps(results, indent=2))
