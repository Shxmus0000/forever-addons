local original = {catalog=FP.vendorCatalog, map=C_Map, vector=CreateVector2D, point=UiMapPoint,
    track=C_SuperTrack, guid=UnitGUID, name=UnitName, faction=UnitFactionGroup,
    count=GetMerchantNumItems, link=GetMerchantItemLink, merchant=C_MerchantFrame}

function VendorFixture()
    local recipe = WorkflowFixture()
    FP.db.vendorWaypoint = nil
    local state = {map=1453,x=0.5,y=0.5,marked=0,cleared=0,opened=0,tracked=false,worldCalls=0,stock={}}
    UnitGUID=function(unit) return unit=='npc' and state.guid or 'EconomyPlayer' end
    UnitName=function(unit) return unit=='npc' and (state.name or 'Observed Supplies') or 'Shamus' end
    UnitFactionGroup=function() return state.faction or 'Alliance' end
    CreateVector2D=function(x,y) return {x=x,y=y} end
    -- UiMapPoint is loaded from the exported native implementation by run_tests.py.
    UiMapPoint=REAL_UI_MAP_POINT
    C_Map={
        GetBestMapForUnit=function() return state.map end,
        GetPlayerMapPosition=function() if state.x then return CreateVector2D(state.x,state.y) end end,
        GetMapInfo=function(id) return {name=({[1453]='Stormwind City',[1429]='Elwynn Forest',[1454]='Orgrimmar'})[id] or 'Test zone',
            mapType=id==999 and 4 or 3} end,
        GetWorldPosFromMapPos=function(id,p)
            state.worldCalls=state.worldCalls+1
            if state.noWorld then return end
            if id==1453 then return 0,CreateVector2D(p.x*1000,p.y*1000) end
            if id==1429 then return 0,CreateVector2D(p.x*10000+500,p.y*10000) end
            return 1,CreateVector2D(p.x*1000,p.y*1000)
        end,
        CanSetUserWaypointOnMap=function() return not state.noPin end,
        SetUserWaypoint=function(point)
            if state.rejectPin then return false end
            state.point=point;state.marked=state.marked+1;return true
        end,
        GetUserWaypoint=function() return state.point end,
        ClearUserWaypoint=function() state.point=nil;state.cleared=state.cleared+1 end,
        OpenWorldMap=function(id) state.opened=id end,
    }
    C_SuperTrack={SetSuperTrackedUserWaypoint=function(v) state.tracked=v end}
    GetMerchantNumItems=function() return #state.stock end
    GetMerchantItemLink=function(i) return state.stock[i] and 'item:'..state.stock[i].id end
    C_MerchantFrame={GetItemInfo=function(i) return state.stock[i] end}
    FP.vendorCatalog={
        [100]={'Far Supply','A',{{1453,0.9,0.5}},{20,30},false},
        [101]={'Near Supply','A',{{1453,0.6,0.5}},{20,30},false},
        [102]={'Wrong faction','H',{{1453,0.51,0.5}},{20},false},
        [103]={'Nearby unrelated','AH',{{1453,0.501,0.5}},{40},false},
    }
    FP.market.vendors[20]={unit=1,at=NOW}
    return recipe,state
end

function RestoreVendorEnvironment()
    FP.vendorCatalog=original.catalog;C_Map=original.map;CreateVector2D=original.vector;UiMapPoint=original.point
    C_SuperTrack=original.track;UnitGUID=original.guid;UnitName=original.name;UnitFactionGroup=original.faction
    GetMerchantNumItems=original.count;GetMerchantItemLink=original.link;C_MerchantFrame=original.merchant
    FP.db.vendorWaypoint=nil
    FP.db.settings.workflowVisible=false
    if FP.workflowFrame then FP.workflowFrame:Hide() end
end

local function rows(...)
    local result={}
    for _,id in ipairs({...}) do result[#result+1]={itemID=id,missing=6,price={source='Vendor',stale=false}} end
    return result
end

local function receive(id,n)
    TEST_INV[0]={{itemID=id,stackCount=n}};FP.CaptureBags()
end

test('vendor guide finds the closest friendly stockist without requiring a visit',function()
    VendorFixture();local s=FP.WorkflowState()
    assert(s.action=='vendorMap' and s.enabled);near(s.vendor.npcID,101);near(s.vendor.distance,100)
    assert(s.message:find('Near Supply',1,true));assert(s.message:find('60.0, 50.0',1,true))
    assert(s.message:find('Catalog stock',1,true));near(s.quantity,6)
end)

test('vendor routing compares world distances across zones, not normalized map coordinates',function()
    VendorFixture()
    FP.vendorCatalog[104]={'Next zone','A',{{1429,0.001,0.05}},{20},false}
    local v=FP.FindMaterialVendor(rows(20));near(v.npcID,104);near(v.distance,10)
    FP.vendorCatalog[104][3][1]={1429,0.5,0.5}
    v=FP.FindMaterialVendor(rows(20));near(v.npcID,101)
end)

test('vendor routing avoids different continents and instance floors when a local supplier exists',function()
    VendorFixture()
    FP.vendorCatalog[104]={'Another continent','A',{{1454,0.5,0.5}},{20},false}
    FP.vendorCatalog[105]={'Dungeon supplier','A',{{999,0.5,0.5}},{20},false}
    near(FP.FindMaterialVendor(rows(20)).npcID,101)
    FP.vendorCatalog[100]=nil;FP.vendorCatalog[101]=nil
    local v=FP.FindMaterialVendor(rows(20));near(v.npcID,104);assert(v.distance==nil)
    assert(FP.WorkflowState().title=='Visit a known supplier')
end)

test('missing player location still offers a known vendor without claiming nearest',function()
    local _,state=VendorFixture();state.x=nil
    local s=FP.WorkflowState();assert(s.vendor and not s.vendor.distance)
    assert(s.title=='Visit a known supplier');assert(s.message:find('distance unavailable',1,true))
end)

test('all AH shopping precedes vendor markers and same-vendor supplies are grouped',function()
    local recipe=VendorFixture();FP.db.plan={[1001]=1}
    recipe.reagents={{itemID=10,quantity=2},{itemID=20,quantity=3},{itemID=30,quantity=4}}
    save(10,100,50);FP.market.vendors[30]={unit=1,at=NOW}
    local s=FP.WorkflowState();assert(s.action=='find');near(s.itemID,10)
    FP.ConfirmShoppingPurchase(10,2);s=FP.WorkflowState();assert(s.action=='vendorMap')
    near(#s.vendor.items,2);near(s.vendor.items[1].quantity,3);near(s.vendor.items[2].quantity,4)
    assert(s.message:find('3x ',1,true) and s.message:find('4x ',1,true))
end)

test('the next vendor is chosen across all remaining supplies, not item ID order',function()
    VendorFixture();FP.vendorCatalog[104]={'Closer salt','A',{{1453,0.52,0.5}},{30},false}
    local v=FP.FindMaterialVendor(rows(20,30));near(v.npcID,104);near(v.items[1].itemID,30)
end)

test('opening vendor directions sets the native waypoint and tracking without completing shopping',function()
    local _,state=VendorFixture();local s=FP.WorkflowState();assert(FP.WorkflowAction(s))
    near(state.marked,1);near(state.opened,1453);assert(state.tracked)
    near(state.point.uiMapID,1453);near(state.point.position.x,0.6);near(state.point.position.y,0.5)
    near(FP.WorkflowState().quantity,6);near(FP.BagCount(20),0);near(FP.db.plan[1001],2)
end)

test('marker failures are visible and do not erase another waypoint',function()
    local _,state=VendorFixture();state.noPin=true;state.point={uiMapID=1453,position={x=0.1,y=0.1}}
    assert(not FP.WorkflowAction(FP.WorkflowState()));near(state.marked,0);near(state.cleared,0)
    assert(FP.workflowNotice:find('marker unavailable',1,true));near(state.opened,1453)
    state.noPin=false;state.rejectPin=true
    assert(not FP.WorkflowAction(FP.WorkflowState()));near(state.marked,0);assert(not FP.db.vendorWaypoint)
end)

test('stale vendor buttons and combat cannot place an unexpected waypoint',function()
    local _,state=VendorFixture();local s=FP.WorkflowState();state.x=0.89
    assert(not FP.WorkflowAction(s));near(state.marked,0)
    local old=InCombatLockdown;InCombatLockdown=function() return true end
    assert(not FP.WorkflowAction(FP.WorkflowState()));assert(not FP.ShowVendorOnMap(s.vendor))
    near(state.marked,0);InCombatLockdown=old
end)

test('partial purchases keep the marker and buying all needed supplies clears only that marker',function()
    local _,state=VendorFixture();assert(FP.WorkflowAction(FP.WorkflowState()))
    receive(20,2);near(FP.WorkflowState().quantity,4);near(state.cleared,0)
    ForeverProfitDB=FP.Copy(FP.db);ForeverProfitAccountDB=FP.Copy(ForeverProfitAccountDB);FP.Init()
    receive(20,6);assert(FP.WorkflowState().stage=='Craft');near(state.cleared,1)
    assert(not FP.db.vendorWaypoint);FP.WorkflowState();near(state.cleared,1)
end)

test('finishing shopping preserves a waypoint replaced by the player',function()
    local _,state=VendorFixture();assert(FP.WorkflowAction(FP.WorkflowState()))
    state.point={uiMapID=1453,position={x=0.3,y=0.2}}
    receive(20,6);FP.WorkflowState();near(state.cleared,0);near(state.point.position.x,0.3)
    assert(not FP.db.vendorWaypoint)
end)

test('merchant events save real stock and an approximate location using the npc unit',function()
    local _,state=VendorFixture();state.guid='Creature-0-1-0-1-8080-0001'
    state.stock={{id=20,price=4,stackCount=2,numAvailable=-1,isPurchasable=true}}
    events.dispatch(nil,'MERCHANT_SHOW')
    near(FP.market.vendors[20].unit,2);near(FP.market.vendors[20].npcID,8080)
    local seen=FP.VendorLocations()[8080];near(seen.locations[1453].x,0.5)
    local v=FP.FindMaterialVendor(rows(20));near(v.npcID,8080);assert(v.approximate)
    assert(FP.VendorDirections(v):find('Stock seen 0 min ago',1,true))
    assert(FP.VendorDirections(v):find('Approximate',1,true))
    ForeverProfitAccountDB=FP.Copy(ForeverProfitAccountDB);FP.Init()
    near(FP.FindMaterialVendor(rows(20)).npcID,8080)
end)

test('limited and extended-cost merchant stock never becomes an unlimited gold quote',function()
    local _,state=VendorFixture();state.guid='Creature-0-1-0-1-8080-0001'
    state.stock={{id=30,price=4,stackCount=2,numAvailable=1,isPurchasable=true},
        {id=40,price=4,stackCount=1,numAvailable=-1,isPurchasable=true,hasExtendedCost=true}}
    events.dispatch(nil,'MERCHANT_SHOW')
    assert(not FP.market.vendors[30] and not FP.market.vendors[40])
    local v=FP.FindMaterialVendor(rows(30));near(v.npcID,8080)
    assert(FP.VendorDirections(v):find('limited stock',1,true))
    near(FP.FindMaterialVendor(rows(40)).npcID,103)
end)

test('observed out-of-stock and inaccessible listings override catalog stock for this character',function()
    local _,state=VendorFixture();state.guid='Creature-0-1-0-1-101-0001'
    state.stock={{id=20,price=2,stackCount=1,numAvailable=0,isPurchasable=true}}
    events.dispatch(nil,'MERCHANT_SHOW');near(FP.FindMaterialVendor(rows(20)).npcID,100)
    state.stock[1].numAvailable=-1;state.stock[1].isPurchasable=false
    events.dispatch(nil,'MERCHANT_UPDATE');near(FP.FindMaterialVendor(rows(20)).npcID,100)
    NOW=NOW+FP.db.settings.maxAge+1
    near(FP.FindMaterialVendor(rows(20)).npcID,101)
end)

test('alt vendor access never supplies this character with a vendor discount or restriction',function()
    local _,state=VendorFixture()
    FP.VendorLocations()[101]={name='Near Supply',locations={},observers={Alt={at=NOW,complete=true,
        items={[20]={gold=true,purchasable=false,available=-1,unit=0.1}}}}}
    near(FP.FindMaterialVendor(rows(20)).npcID,101);near(FP.GetPrice(20,nil,'reagent').unit,1)
    local oldKey=FP.marketKey;FP.marketKey='OtherFactionMarket'
    assert(not next(FP.VendorLocations()));FP.marketKey=oldKey
end)

test('merchant observation rejects missing NPC identities and never captures the player target',function()
    local _,state=VendorFixture()
    UnitGUID=function(unit) if unit=='target' then return 'Creature-0-1-0-1-8080-0001' end return 'EconomyPlayer' end
    state.stock={{id=20,price=2,stackCount=1,numAvailable=-1,isPurchasable=true}}
    events.dispatch(nil,'MERCHANT_SHOW');assert(not next(FP.VendorLocations()))
    near(FP.market.vendors[20].unit,2)
end)

test('secret merchant GUIDs preserve price updates and recover when the identity becomes public', function()
    local _, state = VendorFixture()
    state.guid = 'Creature-0-1-0-1-8080-0001'
    state.stock = {{id=20,price=4,stackCount=2,numAvailable=-1,isPurchasable=true}}
    local oldSecret = issecretvalue
    local restricted = true
    -- Secret strings still report type "string" on the client.
    issecretvalue = function(value) return restricted and rawequal(value, state.guid) end
    events.dispatch(nil, 'MERCHANT_SHOW')
    assert(not next(FP.VendorLocations()))
    near(FP.market.vendors[20].unit, 2)
    assert(FP.market.vendors[20].npcID == nil)
    state.stock[1].price = 6
    events.dispatch(nil, 'MERCHANT_UPDATE')
    near(FP.market.vendors[20].unit, 3)
    assert(not next(FP.VendorLocations()))
    restricted = false
    events.dispatch(nil, 'MERCHANT_UPDATE')
    near(FP.market.vendors[20].npcID, 8080)
    near(FP.VendorLocations()[8080].locations[1453].x, 0.5)
    issecretvalue = oldSecret
end)

test('secret merchant names use a public fallback and retain the last known name', function()
    local _, state = VendorFixture()
    state.guid = 'Creature-0-1-0-1-8080-0001'
    state.stock = {{id=20,price=4,stackCount=2,numAvailable=-1,isPurchasable=true}}
    local oldSecret = issecretvalue
    local secretName = 'Restricted merchant name'
    issecretvalue = function(value) return rawequal(value, secretName) end
    state.name = secretName
    events.dispatch(nil, 'MERCHANT_SHOW')
    assert(FP.VendorLocations()[8080].name == 'Vendor 8080')
    near(FP.market.vendors[20].unit, 2)
    state.name = 'Known merchant'
    events.dispatch(nil, 'MERCHANT_UPDATE')
    assert(FP.VendorLocations()[8080].name == 'Known merchant')
    state.name = secretName
    events.dispatch(nil, 'MERCHANT_UPDATE')
    assert(FP.VendorLocations()[8080].name == 'Known merchant')
    issecretvalue = oldSecret
end)

test('an unavailable merchant identity API still lets merchant prices refresh', function()
    local _, state = VendorFixture()
    state.stock = {{id=20,price=4,stackCount=2,numAvailable=-1,isPurchasable=true}}
    UnitGUID = function() error('Unit identity is unavailable') end
    events.dispatch(nil, 'MERCHANT_SHOW')
    assert(not next(FP.VendorLocations()))
    near(FP.market.vendors[20].unit, 2)
    UnitGUID = nil
    state.stock[1].price = 6
    events.dispatch(nil, 'MERCHANT_UPDATE')
    assert(not next(FP.VendorLocations()))
    near(FP.market.vendors[20].unit, 3)
end)

test('filtered or incomplete merchant lists cannot disprove a known catalog seller',function()
    local _,state=VendorFixture();state.guid='Creature-0-1-0-1-101-0001'
    state.stock={{id=30,price=2,stackCount=1,numAvailable=-1,isPurchasable=true}}
    local oldFilter,oldAll=GetMerchantFilter,LE_LOOT_FILTER_ALL
    LE_LOOT_FILTER_ALL=1;GetMerchantFilter=function() return 2 end
    events.dispatch(nil,'MERCHANT_SHOW');near(FP.FindMaterialVendor(rows(20)).npcID,101)
    GetMerchantFilter=function() return 1 end
    events.dispatch(nil,'MERCHANT_UPDATE');near(FP.FindMaterialVendor(rows(20)).npcID,100)
    GetMerchantFilter,LE_LOOT_FILTER_ALL=oldFilter,oldAll
    state.stock[2]={id=0};GetMerchantItemLink=function(i) return i==1 and 'item:30' or nil end
    events.dispatch(nil,'MERCHANT_UPDATE');near(FP.FindMaterialVendor(rows(20)).npcID,101)
end)

test('mixed observed and reference stock stays labelled as catalog availability',function()
    local _,state=VendorFixture();state.guid='Creature-0-1-0-1-101-0001'
    FP.ObserveVendorLocation({[20]={gold=true,purchasable=true,available=-1,unit=1}},false)
    local v=FP.FindMaterialVendor(rows(20,30));near(#v.items,2)
    assert(FP.VendorDirections(v):find('Catalog stock',1,true))
end)

test('unknown stockists and missing map APIs give readable fallbacks without inventing a marker',function()
    VendorFixture();FP.vendorCatalog={};local s=FP.WorkflowState()
    assert(s.action=='vendor' and not s.enabled);assert(s.message:find('known location',1,true))
    FP.vendorCatalog={[101]={'Supply','A',{{1453,0.6,0.5}},{20},false}};C_Map=nil
    s=FP.WorkflowState();assert(s.vendor and not s.enabled);assert(s.title=='Visit a known supplier')
end)

test('distance conversions are cached for fixed reference vendors between guide refreshes',function()
    local _,state=VendorFixture();FP.FindMaterialVendor(rows(20));local calls=state.worldCalls
    FP.FindMaterialVendor(rows(20));near(state.worldCalls,calls+1)
end)

test('bundled catalog contains corrected Forever stock and valid faction-specific map points',function()
    VendorFixture();FP.vendorCatalog=original.catalog
    local count=0
    for id,v in pairs(FP.vendorCatalog) do
        count=count+1;assert(type(id)=='number' and type(v[1])=='string')
        assert(v[2]=='A' or v[2]=='H' or v[2]=='AH');assert(#v[3]>0 and #v[4]>0)
        for _,p in ipairs(v[3]) do assert(p[1]>0 and p[2]>0 and p[2]<1 and p[3]>0 and p[3]<1) end
    end
    assert(count>1000)
    assert(FP.vendorCatalog[1347][1]=='Alexandra Bolero')
    assert(FP.vendorCatalog[3366][1]=='Tamar')
    assert(FP.FindMaterialVendor(rows(2320)) ~= nil)
    local vendor=FP.FindMaterialVendor(rows(2320))
    assert(vendor.items[1].itemID==2320 and vendor.distance)
end)

test('vendor guide button and long directions fit in the dynamically sized guide',function()
    VendorFixture();FP.ShowWorkflow();local f=FP.workflowFrame
    assert(f.primary.text=='Show vendor on map' and f.primary.enabled)
    assert(f.detail.text:find('Near Supply',1,true));Click(f.primary)
    assert(f.progress.text:find('Marked Near Supply',1,true))
    local _,_,detailY=f.detail:GetPoint(1)
    local _,_,buttonY=f.primary:GetPoint(1)
    assert(-buttonY > -detailY+f.detail:GetHeight())
end)

RestoreVendorEnvironment()
