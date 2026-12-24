local oldTooltip,oldProcessor,oldTooltipInfo,oldShift=GameTooltip,TooltipDataProcessor,C_TooltipInfo,IsShiftKeyDown

function BagTooltipFixture()
    local recipe=WorkflowFixture();FP.db.plan={};FP.db.settings.bagTooltips=true;FP.tooltipRecipeIndex=nil
    FP.bagTooltipProcessor,FP.tooltipRefreshDue=nil,nil
    FACTS[200]={name='Crafted Leather Shoulders',sell=50,level=25,class=4,quality=2,equip='INVTYPE_SHOULDER'}
    recipe.name=FACTS[200].name
    FACTS[10940]={name='Strange Dust',sell=1};FACTS[10998]={name='Lesser Astral Essence',sell=1}
    FACTS[10978]={name='Small Glimmering Shard',sell=1}
    C_AuctionHouse.GetItemKeyInfo=function(k) return {isCommodity=(FACTS[k.itemID] or {}).class~=4} end
    C_Item.GetDetailedItemLevelInfo=function(link)
        local id=type(link)=='string' and tonumber(link:match('item:(%d+)')) or link
        return (FACTS[id] or {}).level or 0
    end
    C_AuctionHouse.GetItemKeyFromItem=function(loc)
        local i=TEST_INV[loc.bag][loc.slot];return i.itemKey or FP.ItemKey(i.itemID,i.hyperlink)
    end
    TEST_INV[0]={{itemID=200,stackCount=1,hyperlink='item:200'}}
    save(200,1000,50,25);save(10940,100);save(10998,500);save(10978,1000)
    FP.CaptureBags();FP.InvalidateDeposits()
    SHIFT=false;IsShiftKeyDown=function() return SHIFT end
    Enum.TooltipDataType={Item=0}
    TIP_CALLBACKS={}
    TooltipDataProcessor={AddTooltipPostCall=function(kind,fn) assert(kind==0);TIP_CALLBACKS[#TIP_CALLBACKS+1]=fn end}
    securecallfunction=function(fn,...) return fn(...) end
    SafePack=function(...) return {n=select('#',...),...} end
    SafeUnpack=function(t) return unpack(t,1,t.n or #t) end
    ProcessTooltipPreCalls=function() return false end
    ProcessTooltipPostCalls=function(_,tip,data) for _,fn in ipairs(TIP_CALLBACKS) do fn(tip,data) end end
    GameTooltip_AddBlankLineToTooltip=function(tip) tip:AddLine(' ') end
    C_TooltipInfo={
        GetBagItem=function(bag,slot)
            local i=(TEST_INV[bag] or {})[slot];if not i then return end
            return {type=0,id=i.itemID,lines={{leftText=FP.ItemName(i.itemID)}}}
        end,
        GetHyperlink=function(link) return {type=0,id=tonumber(link:match('item:(%d+)')),lines={{leftText='Another item'}}} end,
    }
    local tip=CreateFrame('GameTooltip','ForeverProfitTestTooltip',UIParent,'BackdropTemplate');GameTooltip=tip
    function tip:SetOwner(owner,anchor) self.owner,self.anchor=owner,anchor end
    function tip:GetOwner() return self.owner end
    tip:SetSize(460,30);FP.Background(tip);tip.lines={};tip.y=12
    for name,fn in pairs(TooltipDataHandlerMixin) do tip[name]=fn end
    function tip:ClearLines()
        self.lines={};self.y=12
        for _,child in ipairs(self.children) do child:Hide() end
        if self:GetScript('OnTooltipCleared') then self:GetScript('OnTooltipCleared')(self) end
    end
    function tip:AddLine(text,r,g,b,wrap)
        local label=FP.Label(self,text,12,-self.y,436,nil,r and {r,g,b} or nil)
        local height=label:GetStringHeight();label:SetHeight(height);self.y=self.y+height+2;self:SetHeight(self.y+12)
        self.lines[#self.lines+1]={label=text}
    end
    function tip:AddDoubleLine(left,right,lr,lg,lb,rr,rg,rb)
        local a=FP.Label(self,left,12,-self.y,252,nil,{lr,lg,lb})
        local b=FP.Label(self,right,270,-self.y,178,nil,{rr,rg,rb});b:SetJustifyH('RIGHT')
        local height=math.max(a:GetStringHeight(),b:GetStringHeight());a:SetHeight(height);b:SetHeight(height)
        self.y=self.y+height+2;self:SetHeight(self.y+12)
        self.lines[#self.lines+1]={label=left,value=right}
    end
    function tip:ProcessLines() for _,line in ipairs(self.processingInfo.tooltipData.lines) do self:AddLine(line.leftText) end end
    function tip:IsForbidden() return self.forbidden end
    AddTooltipDataAccessor(tip,'SetBagItem','GetBagItem')
    AddTooltipDataAccessor(tip,'SetHyperlink','GetHyperlink')
    FP.BagTooltipHooks()
    return recipe,tip
end

local function details()
    return FP.BagItemDetails(200,'item:200',TEST_INV[0][1].stackCount,ItemLocation:CreateFromBagAndSlot(0,1))
end
local function value(rows,label)
    for _,line in ipairs(rows) do if line.label==label then return TextOnly(line.value) end end
end
local function contains(rows,text)
    for _,line in ipairs(rows) do if TextOnly(line.label..' '..(line.value or '')):find(text,1,true) then return true end end
    return false
end
local function headers(tip)
    local n=0;for _,line in ipairs(tip.lines) do if TextOnly(line.label)=='Forever Profit / per item' then n=n+1 end end;return n
end

test('native bag tooltip shows craft cost, fee-adjusted profit with signs and percentages, and DE values',function()
    local _,tip=BagTooltipFixture();SHIFT=true;tip:SetBagItem(0,1);near(headers(tip),1)
    assert(value(tip.lines,'AH sale price')=='10s 0c');assert(value(tip.lines,'AH craft cost / item')=='3s 0c')
    assert(value(tip.lines,'Craft profit / AH first sale'):find('+216.7%',1,true))
    assert(value(tip.lines,'Profit after 1 failed listing(s)'):find('+215.0%',1,true))
    assert(value(tip.lines,'Craft profit / vendor'):find('-83.3%',1,true))
    assert(value(tip.lines,'Disenchant value after AH cut')=='5s 58c')
    assert(contains(tip.lines,'Strange Dust') and contains(tip.lines,'Lesser Astral Essence'))
    assert(contains(tip.lines,'Built-in average yield'))
end)

test('native tooltip clearing and asynchronous rebuilds never duplicate addon sections',function()
    local _,tip=BagTooltipFixture();tip:SetBagItem(0,1);local count=#tip.lines
    ProcessTooltipPostCalls(0,tip,tip:GetTooltipData());near(headers(tip),1);near(#tip.lines,count)
    tip:RebuildFromTooltipInfo();near(headers(tip),1);near(#tip.lines,count)
    tip:SetBagItem(0,1);near(headers(tip),1);near(#tip.lines,count)
    FP.BagTooltipHooks();near(#TIP_CALLBACKS,1)
end)

test('tooltip updates current AH quotes and Shift details while the mouse remains on the bag slot',function()
    local _,tip=BagTooltipFixture();tip:SetBagItem(0,1)
    save(200,2000,50,25);FP.RefreshBagTooltip();CLOCK=CLOCK+.3;FP.BagTooltipTick()
    assert(value(tip.lines,'AH sale price')=='20s 0c');near(headers(tip),1)
    SHIFT=true;events.dispatch(nil,'MODIFIER_STATE_CHANGED','LSHIFT',1);CLOCK=CLOCK+.3;FP.BagTooltipTick()
    assert(contains(tip.lines,'Materials / craft (1 output)'));assert(contains(tip.lines,'Bags:'))
    SHIFT=false;FP.RefreshBagTooltip();CLOCK=CLOCK+.3;FP.BagTooltipTick()
    assert(not contains(tip.lines,'Materials / craft (1 output)'))
end)

test('a delayed bag price refresh cannot follow the mouse onto a Hearthstone action or another item',function()
    local _,tip=BagTooltipFixture()
    local rebuilds=0
    tip.RebuildFromTooltipInfo=function() rebuilds=rebuilds+1 end
    tip:SetBagItem(0,1);FP.RefreshBagTooltip();assert(FP.tooltipRefreshDue)
    tip:SetHyperlink('item:200');CLOCK=CLOCK+.3;FP.BagTooltipTick();near(rebuilds,0)
    local info={getterName='GetAction',getterArgs={4},tooltipData={type=0,id=6948,hyperlink='item:6948',lines={{leftText='Hearthstone'}}}}
    tip:ProcessInfo(info)
    assert(tip.fpItemInfo and not tip.fpItemInfo.setter)
    FP.RefreshBagTooltip();CLOCK=CLOCK+.3;FP.BagTooltipTick();near(rebuilds,0)
    tip.GetPrimaryTooltipInfo=function() end
    tip.SetAction=function() rebuilds=rebuilds+1 end
    FP.RefreshBagTooltip();CLOCK=CLOCK+.3;FP.BagTooltipTick();near(rebuilds,0)
end)

test('tooltip refresh leaves forbidden, protected, custom and combat interactions alone',function()
    local _,tip=BagTooltipFixture()
    local combat,rebuilds=InCombatLockdown,0
    tip:SetBagItem(0,1)
    tip.RebuildFromTooltipInfo=function() rebuilds=rebuilds+1 end
    FP.RefreshBagTooltip();InCombatLockdown=function() return true end
    CLOCK=CLOCK+.3;FP.BagTooltipTick();near(rebuilds,0)
    InCombatLockdown=combat
    FP.RefreshBagTooltip();tip.owner={IsProtected=function() return true end}
    CLOCK=CLOCK+.3;FP.BagTooltipTick();near(rebuilds,0)
    tip.owner={UpdateTooltip=function() tip:SetBagItem(0,1) end}
    SHIFT=true;FP.RefreshBagTooltip();CLOCK=CLOCK+.3;FP.BagTooltipTick();near(rebuilds,0)
    tip.owner:UpdateTooltip();assert(contains(tip.lines,'Materials / craft'))
    tip.owner=nil
    tip:GetPrimaryTooltipInfo().rebuildPreCall=function() end
    FP.RefreshBagTooltip();CLOCK=CLOCK+.3;FP.BagTooltipTick();near(rebuilds,0)
    tip.forbidden=true
    tip.IsVisible=function() error('must not read a forbidden frame') end
    FP.RefreshBagTooltip();CLOCK=CLOCK+.3;FP.BagTooltipTick();near(rebuilds,0)
    tip.IsVisible,tip.forbidden,SHIFT=nil,nil,false
end)

test('item links and bank bag slots receive pricing while appended info does not duplicate it',function()
    local _,tip=BagTooltipFixture();tip:SetHyperlink('item:200');near(headers(tip),1)
    for _,bag in ipairs({-1,6}) do
        TEST_INV[bag]={{itemID=200,stackCount=1,hyperlink='item:200'}};tip:SetBagItem(bag,1);near(headers(tip),1)
        assert(value(tip.lines,'AH sale price')=='10s 0c')
    end
    tip:SetBagItem(0,1);local count=#tip.lines
    tip:AppendInfo('GetHyperlink','item:20');near(headers(tip),1);near(#tip.lines,count+1)
    local other=CreateFrame('GameTooltip',nil,UIParent);FP.AddBagTooltip(other,0,1);assert(not other.fpBagAdded)
end)

test('forbidden or inaccessible tooltips and mismatched bag responses are left alone',function()
    local _,tip=BagTooltipFixture();tip.forbidden=true;tip:SetBagItem(0,1);near(headers(tip),0)
    tip.forbidden=false;canaccessallvalues=function() return false end;tip:SetBagItem(0,1);near(headers(tip),0)
    canaccessallvalues=nil;tip:ClearLines();FP.AddBagTooltip(tip,0,1,999);near(headers(tip),0)
    TEST_INV[0]={};tip:SetBagItem(0,1);assert(not tip:IsShown())
end)

test('settings disable and re-enable bag details without removing the native tooltip',function()
    local _,tip=BagTooltipFixture();tip:SetBagItem(0,1);FP.ShowSettings()
    FP.settingsFrame.bagTooltips:SetChecked(false);Click(FindButton(FP.settingsFrame,'Apply settings'))
    CLOCK=CLOCK+.3;FP.BagTooltipTick();near(headers(tip),0);assert(contains(tip.lines,'Crafted Leather Shoulders'))
    FP.ShowSettings();FP.settingsFrame.bagTooltips:SetChecked(true);Click(FindButton(FP.settingsFrame,'Apply settings'))
    CLOCK=CLOCK+.3;FP.BagTooltipTick();near(headers(tip),1)
end)

test('bag tooltips preserve multi-output craft and stack units and the buy-or-craft cost model',function()
    local r=BagTooltipFixture();r.outputCount=2;TEST_INV[0][1].stackCount=4
    local d=details();near(d.cost,150);near(d.result.ahRiskProfit/2,795)
    local rows=FP.BagTooltipLines(d,true);assert(value(rows,'Stack of 4 / AH gross')=='40s 0c')
    assert(value(rows,'Craft profit / AH first sale'):find('+533.3%',1,true))
    assert(value(rows,'Profit after 1 failed listing(s)'):find('+530.0%',1,true))
    assert(value(rows,'Stack profit / AH first sale'):find('+32s 0c',1,true))
    FP.db.settings.buyOrCraft=true;d=details();near(d.cost,20)
end)

test('raw item profit uses complete recorded average cost without consuming ledger lots',function()
    BagTooltipFixture();FP.db.recipes={};FP.RecordPurchase(200,2,400,'test');FP.RecordPurchase(200,1,500,'test')
    local before=FP.Copy(FP.LedgerDB().lots[200]);local d=details()
    assert(d.basis=='recorded');near(d.cost,300);near(d.result.ahRiskProfit,645)
    near(FP.LedgerDB().lots[200][1].quantity,before[1].quantity);near(FP.LedgerDB().lots[200][2].quantity,before[2].quantity)
end)

test('AH craft cost prices one full cast at auction depth and ignores other sources',function()
    local r=BagTooltipFixture()
    r.outputCount=2; r.reagents={{itemID=20,quantity=3}}
    FP.market.overrides[20]={unit=1,at=NOW}
    local quote=FP.NewObservation(key(20))
    FP.AddListing(quote,100,1);FP.AddListing(quote,250,2);FP.SaveObservation(FP.FinishObservation(quote))
    near(details().auctionCraft,300)
    save(20,100,2)
    assert(not details().auctionCraft and details().cost, 'insufficient AH depth cannot fall back to manual pricing')
    save(20,100,3);NOW=NOW+FP.db.settings.maxAge+1
    assert(not details().auctionCraft, 'old AH costs are omitted')
end)

test('unknown and partially known inventory costs never become free profit',function()
    BagTooltipFixture();FP.db.recipes={};local d=details();assert(d.cost==nil and d.result.profit==nil)
    assert(value(FP.BagTooltipLines(d,true),'Estimated profit / AH first sale'):find('--',1,true))
    FP.RecordPurchase(200,1,100,'test')
    -- An unknown-cost lot saved by the old gathering tracker still counts as stock.
    table.insert(FP.LedgerDB().lots[200],{quantity=1,gatherSession=12})
    d=details();assert(d.cost==nil and d.unknownCosts==1)
    assert(d.result.ahFirstNet~=nil and d.result.vendorNet~=nil)
end)

test('zero recorded cost has a money profit but no infinite percentage',function()
    BagTooltipFixture();FP.db.recipes={};FP.RecordPurchase(200,1,0,'test');local d=details();near(d.cost,0)
    local rows=FP.BagTooltipLines(d,true);assert(value(rows,'Estimated profit / AH first sale'):find('percentage unavailable',1,true))
end)

test('stale material prices and unpriced DE yields stay explicit in the tooltip',function()
    BagTooltipFixture();NOW=NOW+22000;save(200,1000,50,25)
    local d=details();assert(d.result.stale);assert(d.disenchant.net==nil)
    local rows=FP.BagTooltipLines(d,true);assert(contains(rows,'Old / undated prices'));assert(contains(rows,'missing or old material prices'))
    assert(value(rows,'Disenchant value after AH cut')=='--')
end)

test('bound bag gear can show a market reference but never recommend an AH sale',function()
    BagTooltipFixture();TEST_INV[0][1].bound=true;local d=details()
    assert(d.bound and d.result.route=='Vendor' and d.result.ahFirstProfit==nil)
    local rows=FP.BagTooltipLines(d,true);assert(value(rows,'AH sale price'):find('cannot list',1,true))
    assert(not value(rows,'Craft profit / AH first sale'));assert(contains(rows,'Bound items require an enchanter on this character'))
end)

test('bag prices use the exact native variant instead of another suffix with the same item ID',function()
    BagTooltipFixture();TEST_INV[0][1].itemKey=key(200,25,7)
    local observation=FP.NewObservation(key(200,25,7));FP.AddListing(observation,4321,5);FP.SaveObservation(FP.FinishObservation(observation))
    local d=details();near(d.price.unit,4321);near(d.result.outputPrice.unit,4321);near(d.result.ahFirstNet,4321*.95)
end)

test('missing craft inputs fall back only to a known recorded cost and do not show partial material totals',function()
    BagTooltipFixture();FP.market.quotes[FP.KeyString(key(20))]=nil;FP.AccountPlanning().quotes[FP.KeyString(key(20))]=nil
    local d=details();assert(d.cost==nil);FP.RecordPurchase(200,1,400,'test')
    d=details();assert(d.basis=='recorded');near(d.cost,400)
end)

test('learned alt recipes supply craft estimates and their crafter is named',function()
    local r=BagTooltipFixture();local db=FP.AccountPlanning()
    db.characters.Alt={name='Hideworker',professions={[165]={active=true}},recipes={[1001]=FP.Copy(r)}}
    FP.db.recipes={};local d=details();assert(d.basis=='craft' and d.candidate.owner=='Alt')
    assert(contains(FP.BagTooltipLines(d,true),'Hideworker'))
end)

test('hovering bags never starts an AH scan, buys, crafts or posts anything',function()
    local _,tip=BagTooltipFixture();FP.ahOpen=false
    local function denied() error('unexpected transaction or scan from tooltip') end
    C_AuctionHouse.SendSearchQuery=denied;C_AuctionHouse.PlaceBid=denied;C_AuctionHouse.PostItem=denied
    C_AuctionHouse.ConfirmCommoditiesPurchase=denied;C_TradeSkillUI.CraftRecipe=denied
    tip:SetBagItem(0,1);near(headers(tip),1);assert(not FP.scanner.job)
end)

test('legacy bag setter hook remains idempotent when the data processor is unavailable',function()
    local _,tip=BagTooltipFixture();TooltipDataProcessor=nil;FP.bagTooltipProcessor=nil;TIP_CALLBACKS={}
    FP.BagTooltipHooks();FP.BagTooltipHooks();tip:SetBagItem(0,1);near(headers(tip),1)
    tip:SetBagItem(0,1);near(headers(tip),1)
end)

test('asynchronous item metadata replaces loading values without duplicate tooltip lines',function()
    local _,tip=BagTooltipFixture();SHIFT=true;FACTS[200].loading=true;tip:SetBagItem(0,1)
    near(headers(tip),1);assert(value(tip.lines,'Vendor sale')=='--');assert(contains(tip.lines,'Item data is loading'))
    FACTS[200].loading=false;FP.RefreshBagTooltip();CLOCK=CLOCK+.3;FP.BagTooltipTick()
    near(headers(tip),1);assert(value(tip.lines,'Vendor sale')=='0s 50c')
    assert(value(tip.lines,'Disenchant value after AH cut')=='5s 58c')
end)

test('default bag tooltip lists AH prices then icon-labelled disenchant materials with chances, yields and unit prices',function()
    local _,tip=BagTooltipFixture();tip:SetBagItem(0,1)
    near(headers(tip),1);assert(#tip.lines<=10)
    assert(tip.lines[3].label:find("|T"..FP.ItemIcon(200),1,true))
    assert(tip.lines[4].label=='AH sale price' and tip.lines[5].label=='AH craft cost / item')
    assert(value(tip.lines,'Disenchant value after AH cut')=='~5s 58c')
    assert(tip.lines[7].label:find('|T',1,true) and contains(tip.lines,'Strange Dust 75% / 4-6x'))
    assert(contains(tip.lines,'1s 0c each') and not contains(tip.lines,'Deposit'))
    assert(not contains(tip.lines,'Vendor sale') and not contains(tip.lines,'Profit / AH first sale'))
    assert(not contains(tip.lines,'Expected profit / 100 DE'))
    assert(contains(tip.lines,'Hold Shift for full breakdown.'))
end)

test('compact non-disenchantable items omit DE warnings, stack totals and the full fee breakdown',function()
    BagTooltipFixture();FACTS[200].class=0;FACTS[200].sell=100;save(200,nil);TEST_INV[0][1].stackCount=2
    local d=details();d.disenchant=nil;d.price=nil;d.result.vendorProfit=-145
    local rows=FP.BagTooltipLines(d)
    assert(#rows<=4);assert(not value(rows,'Profit / Vendor sale') and not value(rows,'Vendor sale'))
    assert(not value(rows,'AH sale price'));assert(not contains(rows,'Disenchant'))
    assert(not contains(rows,'Stack') and not contains(rows,'failed listing'))
end)

test('compact profit suppresses unknown costs and unactionable auction prices',function()
    BagTooltipFixture();FP.db.recipes={};local d=details();local rows=FP.BagTooltipLines(d)
    assert(not value(rows,'Recorded cost / item') and not value(rows,'Profit / AH first sale'))
    d.price.stale=true;assert(value(FP.BagTooltipLines(d),'AH sale price'):find('(old)',1,true))
    d.bound=true;rows=FP.BagTooltipLines(d)
    assert(not value(rows,'AH sale price'))
    d.price,d.vendor,d.result,d.disenchant,d.disenchantEligible=nil,nil,{},nil,false
    assert(value(FP.BagTooltipLines(d),'Auction house')=='Bound · cannot list')
    d.bound=false;assert(value(FP.BagTooltipLines(d),'Auction house')=='No cached price')
end)

GameTooltip,TooltipDataProcessor,C_TooltipInfo,IsShiftKeyDown=oldTooltip,oldProcessor,oldTooltipInfo,oldShift
FP.bagTooltipProcessor,FP.tooltipRefreshDue=nil,nil
