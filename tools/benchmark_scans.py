"""Repeatable scan workloads. Server latency is simulated, not measured in WoW."""
from pathlib import Path
import json
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'addons/tests'))
import run_tests

lua = run_tests.lua
lua.execute(r'''
function ScanBenchmarkFixture()
    CLOCK=10000;NOW=1800000000;resetMarket();FP.cancelBatch=nil
    FP.nativeProfessionPage=nil;FP.frame=nil;FP.panels={}
    for _,frame in ipairs(FRAMES) do frame:Hide() end
    FP.ahOpen=true
    for _,name in ipairs({'Refresh','ProfessionTick','AutoScanTick','ListedTick','GatheringTick','LedgerTick',
        'ChartTick','PlannerTick','RecipeItemTick','PurchaseTick','CraftQueueTick','WorkflowTick','BagTooltipTick',
        'PayoutTick','CancelBatchTick','LayoutTick','VendorDealsTick','DisenchantDealsTick'}) do FP[name]=function() end end
    for _,frame in ipairs(FRAMES) do
        if frame.scripts.OnUpdate and frame.scripts.OnEvent then SCAN_UPDATE=frame.scripts.OnUpdate;break end
    end
    assert(SCAN_UPDATE)
    FP.scanner.openedAt=CLOCK-60
    debugprofilestop=function() return os.clock()*1000 end
end
function ScanBenchmarkFrame()
    CLOCK=CLOCK+1/60;NOW=NOW+1/60;SCAN_UPDATE(nil,1/60)
end
function BenchmarkFullScan(rows, variants, partial)
    ScanBenchmarkFixture()
    rows,variants=rows or 60000,variants or 1000
    local reads,keys=0,0
    for id=60001,60000+variants do FACTS[id]={name='Material '..id,class=7,sell=100,level=1} end
    UnitFullName=function() return 'Tester','Realm' end
    C_AuctionHouse.ReplicateItems=function() end
    C_AuctionHouse.GetNumReplicateItems=function() return rows end
    C_AuctionHouse.GetReplicateItemLink=function(i) return 'item:'..(60001+i%variants) end
    C_AuctionHouse.GetReplicateItemInfo=function(i)
        reads=reads+1
        return 'Material',0,(partial and i==rows-1) and 0 or 1,1,true,1,'',0,0,1000,0,nil,nil,'Seller',nil,0,60001+i%variants,rows==60000
    end
    local original=FP.ItemKey
    FP.ItemKey=function(...) keys=keys+1;return original(...) end
    assert(FP.StartFullScan(),FP.scanner.message)
    for i=1,2000 do if FP.scanner.job.phase=='waiting' then break end;ScanBenchmarkFrame() end
    assert(FP.scanner.job.phase=='waiting')
    FP.ReplicateEvent();local start=CLOCK;local frames=0;local worstFrame=0;local loadingAt
    while FP.scanner.job and frames<30000 do
        frames=frames+1;local before=os.clock();ScanBenchmarkFrame();worstFrame=math.max(worstFrame,(os.clock()-before)*1000)
        if FP.scanner.job and FP.scanner.job.phase=='loading' then loadingAt=loadingAt or CLOCK end
    end
    assert(not FP.scanner.job and (partial and FP.market.lastPartialScan or FP.market.lastFullScan))
    local count=0;for _ in pairs(FP.market.quotes) do count=count+1 end;assert(count==variants-(partial and 1 or 0))
    FP.ItemKey=original
    return {listings=rows,variants=variants,reading_seconds=(loadingAt or CLOCK)-start,
        metadata_wait_seconds=loadingAt and CLOCK-loadingAt or 0, frames=frames,listing_reads=reads,item_key_reads=keys,
        prices_saved=count,unresolved=ForeverProfitAccountDB.auctionScan.attempt.unresolved,maximum_frame_ms=worstFrame}
end
function BenchmarkRecipeScan()
    ScanBenchmarkFixture()
    local targets,sent,pending={}, {},nil
    for id=61001,61100 do targets[#targets+1]={key=key(id),itemID=id,identity=FP.KeyString(key(id))} end
    C_AuctionHouse.SendSearchQuery=function(k) sent[#sent+1]=CLOCK;pending={item=k.itemID,due=CLOCK+.05} end
    C_AuctionHouse.HasFullCommoditySearchResults=function() return true end
    C_AuctionHouse.GetNumCommoditySearchResults=function() return 1 end
    C_AuctionHouse.GetCommoditySearchResultInfo=function() return {unitPrice=100,quantity=100,containsOwnerItem=false,containsAccountItem=false} end
    local start=CLOCK;assert(FP.StartTargetScan('recipes',nil,{targets=targets}))
    for _=1,30000 do
        if not FP.scanner.job then break end
        if pending and CLOCK>=pending.due then local item=pending.item;pending=nil;FP.SearchEvent(item,true) end
        ScanBenchmarkFrame()
    end
    assert(not FP.scanner.job);local count=0;for _ in pairs(FP.market.quotes) do count=count+1 end;assert(count==100)
    local maximum=0
    for i,at in ipairs(sent) do local n=0;for j=i,1,-1 do if at-sent[j]>=60 then break end;n=n+1 end;maximum=math.max(maximum,n) end
    assert(maximum<=100)
    return {items=100,scan_seconds=CLOCK-start,queries=#sent,max_queries_per_60s=maximum,simulated_response_seconds=.05}
end
''')
results = {'version': lua.globals().FP.version,
           'note': 'Offline Lua 5.1 at 60 FPS; synthetic listings and 50 ms item responses. Not live server or game CPU measurements.'}
for name, fn, args in [('full', 'BenchmarkFullScan', ()), ('observed_size_full', 'BenchmarkFullScan', (185373, 5000, False)),
                      ('partial_full', 'BenchmarkFullScan', (185373, 5000, True)), ('recipes', 'BenchmarkRecipeScan', ())]:
    started = time.perf_counter()
    results[name] = dict(lua.globals()[fn](*args).items())
    results[name]['host_elapsed_ms'] = round((time.perf_counter()-started)*1000, 2)
destination = ROOT / 'outputs' / (sys.argv[1] if len(sys.argv)>1 else 'scan-performance.json')
destination.write_text(json.dumps(results, indent=2)+'\n', encoding='utf-8')
print(json.dumps(results, indent=2))
