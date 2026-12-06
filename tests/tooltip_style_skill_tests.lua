local oldProfessions,oldInfo=GetProfessions,GetProfessionInfo
local oldAPI=C_TradeSkillUI
local oldTip,oldRef,oldProcessor,oldTipInfo=GameTooltip,ItemRefTooltip,TooltipDataProcessor,C_TooltipInfo
local oldShift,oldIcon,oldDetailed=IsShiftKeyDown,C_Item.GetItemIconByID,C_Item.GetDetailedItemLevelInfo
local oldAuction=C_AuctionHouse
local oldProhibition=ITEM_DISENCHANT_NOT_DISENCHANTABLE

function TooltipEnchantingFixture(rank,cap)
    local _,tip=DisenchantTooltipFixture();FP.professionsReady=true
    GetProfessions=function() return 1,nil,3 end
    GetProfessionInfo=function(index)
        if index==1 then return 'Enchanting',0,rank,cap or 75,0,0,333 end
        return 'First Aid',0,300,300,0,0,129
    end
    C_TradeSkillUI={GetRecipeInfo=function() return nil end}
    return tip
end

local function value(tip,label)
    for _,line in ipairs(tip.lines) do if TextOnly(line.label)==label then return TextOnly(line.value) end end
end
local function contains(tip,text)
    for _,line in ipairs(tip.lines) do if TextOnly(line.label..' '..(line.value or '')):find(text,1,true) then return true end end
end

test('DE skill likelihood follows verified Forever bands at every boundary without claiming percentages',function()
    for _,case in ipairs({{1,'Likely'},{19,'Likely'},{20,'Possible'},{39,'Possible'},
        {40,'Unlikely'},{59,'Unlikely'},{60,'No skill-up'},{75,'No skill-up'},{300,'No skill-up'}}) do
        TooltipEnchantingFixture(case[1],case[1]>=75 and 300 or 75)
        local result=FP.DisenchantSkillUp();assert(result.text==case[2]);near(result.skill,case[1])
        assert(result.estimated and not FP.DisenchantSkillUpText(result):find('%%'))
    end
end)

test('a genuine trained cap below trivial skill prevents a promised skill-up',function()
    TooltipEnchantingFixture(19,19);assert(FP.DisenchantSkillUp().text=='At skill cap - train first')
    TooltipEnchantingFixture(300,300);assert(FP.DisenchantSkillUp().text=='No skill-up')
end)

test('current player difficulty overrides bundled bands only for the actual learned DE recipe',function()
    TooltipEnchantingFixture(25)
    C_TradeSkillUI.GetRecipeInfo=function(id) near(id,13262);return {recipeID=id,learned=true,canSkillUp=true,relativeDifficulty=2} end
    local result=FP.DisenchantSkillUp();assert(result.text=='Unlikely' and not result.estimated)
    C_TradeSkillUI.GetRecipeInfo=function() return {recipeID=999,learned=true,canSkillUp=false} end
    assert(FP.DisenchantSkillUp().text=='Possible')
    C_TradeSkillUI.GetRecipeInfo=function() return {recipeID=13262,learned=true,canSkillUp=false} end
    assert(FP.DisenchantSkillUp().text=='No skill-up')
end)

test('linked and changing professions never lend another players difficulty to the tooltip',function()
    TooltipEnchantingFixture(10)
    C_TradeSkillUI.GetRecipeInfo=function() error('Foreign recipe difficulty read') end
    C_TradeSkillUI.IsTradeSkillLinked=function() return true end
    assert(FP.DisenchantSkillUp().text=='Likely')
    C_TradeSkillUI.IsTradeSkillLinked=function() return false end
    C_TradeSkillUI.IsDataSourceChanging=function() return true end
    assert(FP.DisenchantSkillUp().text=='Likely')
end)

test('alt Enchanting and a stale cached rank do not grant skill-ups to a non-enchanter',function()
    TooltipEnchantingFixture(10)
    FP.ownedProfessions[333]={skill=10,maxSkill=75}
    ForeverProfitAccountDB.markets[FP.marketKey].characters={Alt={name='Enchanter'}}
    GetProfessionInfo=function() return 'Leatherworking',0,140,150,0,0,165 end
    local result=FP.DisenchantSkillUp();assert(result.text=='Requires Enchanting' and not result.known)
end)

test('unavailable rank or profession API produces an unknown skill-up state',function()
    TooltipEnchantingFixture(nil);assert(FP.DisenchantSkillUp().text=='Skill data loading')
    GetProfessions=function() error('Not ready') end;assert(FP.DisenchantSkillUp().text=='Skill data loading')
    GetProfessions=nil;assert(FP.DisenchantSkillUp().text=='Skill data loading')
end)

test('profession holes and a non-first Enchanting slot still use the current base rank',function()
    TooltipEnchantingFixture(10)
    GetProfessions=function() return nil,2 end
    GetProfessionInfo=function(index) near(index,2);return 'Enchanting',0,41,75,0,0,333,0,0,0,20 end
    local result=FP.DisenchantSkillUp();near(result.skill,41);assert(result.text=='Unlikely')
end)

test('skill changes update the open item tooltip without needing an AH scan or reload',function()
    local tip=TooltipEnchantingFixture(19);SHIFT=true;tip:SetBagItem(0,1)
    assert(value(tip,'Enchanting skill-up')=='Likely (19/75)')
    GetProfessionInfo=function() return 'Enchanting',0,20,75,0,0,333 end
    FP.RefreshBagTooltip();CLOCK=CLOCK+.3;FP.BagTooltipTick()
    assert(value(tip,'Enchanting skill-up')=='Possible (20/75)')
    local n=0;for _,line in ipairs(tip.lines) do if TextOnly(line.label)=='Enchanting skill-up' then n=n+1 end end;near(n,1)
    assert(not FP.scanner.job)
end)

test('eligible items retain skill-up guidance when material prices are missing',function()
    local tip=TooltipEnchantingFixture(45)
    FP.market.quotes[FP.KeyString(key(10978))]=nil;FP.AccountPlanning().quotes[FP.KeyString(key(10978))]=nil
    tip:SetBagItem(0,1);assert(not value(tip,'Enchanting skill-up') and contains(tip,'Small Glimmering Shard'))
    SHIFT=true;tip:SetBagItem(0,1);assert(value(tip,'Enchanting skill-up')=='Unlikely (45/75)')
    assert(value(tip,'Disenchant value after AH cut')=='--')
end)

test('non-disenchantable items never acquire skill-up promises or material estimates',function()
    local tip=TooltipEnchantingFixture(1)
    FACTS[20406]={name='Twilight Cultist Mantle',quality=2,class=4,level=20,equip='INVTYPE_SHOULDER'}
    tip:SetItemByID(20406);assert(not value(tip,'Enchanting skill-up'));assert(not contains(tip,'Disenchant / estimated yields'))
    FACTS[200].class=7;tip:SetBagItem(0,1);assert(not value(tip,'Enchanting skill-up'))
end)

test('an eligible item with no supported yield can show skill-up guidance without inventing profit',function()
    local tip=TooltipEnchantingFixture(15);FACTS[200].quality=3;FACTS[200].level=10
    local account=ForeverProfitAccountDB.markets[FP.marketKey];account.outcomes={}
    local data=FP.BagItemDetails(200,'item:200',1,nil,key(200,10))
    assert(not data.disenchant and data.disenchantEligible==true)
    tip:ClearLines();FP.AppendTooltipLines(tip,FP.BagTooltipLines(data,true))
    assert(value(tip,'Enchanting skill-up')=='Likely (15/75)')
    assert(not value(tip,'Expected profit / 100 DE'))
end)

test('custom help tooltips discard old item handlers and survive background price refreshes',function()
    local tip=TooltipEnchantingFixture(10);tip:SetBagItem(0,1);assert(tip:GetPrimaryTooltipInfo())
    local owner=CreateFrame('Button',nil,UIParent)
    FP.ShowHelpTooltip(owner,'Scan this item','Refresh current listings.')
    assert(not tip:GetPrimaryTooltipInfo() and not tip.fpItemInfo and not tip.fpBagAdded)
    assert(contains(tip,'Scan this item') and not contains(tip,'Expected profit'))
    FP.RefreshBagTooltip();CLOCK=CLOCK+.3;FP.BagTooltipTick()
    assert(contains(tip,'Scan this item') and not contains(tip,'Expected profit'))
    SHIFT=true;tip:SetBagItem(0,1);assert(value(tip,'Enchanting skill-up')=='Likely (10/75)')
end)

test('deal tooltips share skill guidance and recheck eligibility before displaying cached returns',function()
    local tip=TooltipEnchantingFixture(25)
    NewAH();FP.ahAttached=nil;DisenchantDealsFixture().finish()
    C_TooltipInfo={GetHyperlink=function() return {lines={{leftText='Armor'}}} end}
    FP.Navigate('deals','disenchant');local button=AuctionHouseFrame.ForeverProfitDeals.disenchant.rows[1]
    button:GetScript('OnEnter')(button)
    assert(value(tip,'Enchanting skill-up')=='Possible (25/75)')
    assert(value(tip,'Avg DE profit / item') and contains(tip,'Available at this price'))
    assert(not value(tip,'Expected profit / 100 DE'))
    SHIFT=true;events.dispatch(nil,'MODIFIER_STATE_CHANGED','LSHIFT',1)
    assert(value(tip,'Expected profit / 100 DE'))
    ITEM_DISENCHANT_NOT_DISENCHANTABLE='Cannot be disenchanted'
    C_TooltipInfo.GetHyperlink=function() return {lines={{leftText=ITEM_DISENCHANT_NOT_DISENCHANTABLE}}} end
    SHIFT=false;events.dispatch(nil,'MODIFIER_STATE_CHANGED','LSHIFT',0)
    assert(not value(tip,'Expected profit / 100 DE') and not value(tip,'Enchanting skill-up'))
end)

GetProfessions,GetProfessionInfo=oldProfessions,oldInfo;C_TradeSkillUI=oldAPI
GameTooltip,ItemRefTooltip,TooltipDataProcessor,C_TooltipInfo=oldTip,oldRef,oldProcessor,oldTipInfo
IsShiftKeyDown,C_Item.GetItemIconByID,C_Item.GetDetailedItemLevelInfo=oldShift,oldIcon,oldDetailed;C_AuctionHouse=oldAuction
ITEM_DISENCHANT_NOT_DISENCHANTABLE=oldProhibition
FP.bagTooltipProcessor,FP.tooltipRefreshDue=nil,nil
if AuctionHouseFrame then AuctionHouseFrame:Hide() end
