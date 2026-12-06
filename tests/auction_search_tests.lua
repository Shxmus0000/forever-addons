local originalAPI, originalMenu, originalTooltip = FP.Copy(C_AuctionHouse), Menu, C_TooltipInfo
local originalModified = IsModifiedClick

local function mix(frame, methods) for name, method in pairs(methods) do frame[name] = method end end

function AuctionSearchFixture(rows)
    FP.db.settings.auctionDisenchantProfit = false
    FP.db.settings.auctionDisenchantSort = nil; FP.db.auctionSearch = nil
    FP.db.settings.auctionSearchMinPrice, FP.db.settings.auctionSearchMaxPrice = nil, nil
    NewAH(); FP.ahAttached = nil
    DisenchantDealsFixture().finish()
    local ah, data = AuctionHouseFrame, {rows = rows or {}, full = true, requests = 0, ready = true, menus = {}}
    ah:SetPoint('TOPLEFT', UIParent, 'TOPLEFT', 20, -30)
    local browse = ah.BrowseResultsFrame
    browse:SetSize(582, 430); browse:SetPoint('TOPLEFT', ah, 'TOPLEFT', 195, -73)
    mix(browse, AuctionHouseSortOrderSystemMixin); mix(browse, AuctionHouseBrowseResultsFrameMixin); browse.headers = {}
    browse.GetAuctionHouseFrame = function() return ah end
    ah.GetBrowseSortOrderState = function() return AuctionHouseSortOrderState.PrimarySorted end
    ah.GetDisplayMode = function() return ah.displayMode or AuctionHouseFrameDisplayMode.Buy end
    ah.SetBrowseSortOrder = function(_, sortOrder) data.nativeSort = sortOrder end
    local nativeBrowseStarted = browse.OnBrowseSearchStarted
    ah.SendBrowseQuery = function() data.queries = (data.queries or 0) + 1; nativeBrowseStarted(browse) end
    ah.TriggerEvent = function() end; AuctionHouseFrameMixin.Event = AuctionHouseFrameMixin.Event or {}; AuctionHouseFrameMixin.Event.CategorySelected = 'CategorySelected'
    ah.GetCategoriesList = function() return ah.CategoriesList end
    AuctionCategories = {{name='Weapons', subCategories={{name='Swords',subCategories={{name='One-handed'}}}}}, {name='Armor',subCategories={{name='Leather'}}}}
    local function flags(categories)
        for _, category in ipairs(categories) do category.HasFlag = function() return false end; flags(category.subCategories or {}) end
    end
    flags(AuctionCategories)
    ah.CategoriesList = CreateFrame('Frame', nil, ah); mix(ah.CategoriesList, AuctionHouseCategoriesListMixin)
    ah.CategoriesList.GetAuctionHouseFrame = function() return ah end
    ah.SearchBar = CreateFrame('Frame', nil, ah); local bar = ah.SearchBar
    mix(bar, AuctionHouseSearchBarMixin)
    bar.GetAuctionHouseFrame = function() return ah end
    bar.SearchBox = CreateFrame('EditBox', nil, bar); mix(bar.SearchBox, AuctionHouseSearchBoxMixin)
    bar:SetScript('OnShow', bar.OnShow)
    bar.FilterButton = CreateFrame('Frame', nil, bar); mix(bar.FilterButton, AuctionHouseFilterButtonMixin)
    bar.FilterButton.ClearFiltersButton = CreateFrame('Button', nil, bar.FilterButton)
    bar.FilterButton:Reset()
    Menu = {ModifyMenu = function(tag, callback) data.menus[tag] = callback end}
    C_AuctionHouse.GetBrowseResults = function() return data.rows end
    C_AuctionHouse.HasFullBrowseResults = function() return data.full end
    C_AuctionHouse.RequestMoreBrowseResults = function() data.requests = data.requests + 1; return data.pageReturn end
    C_AuctionHouse.IsThrottledMessageSystemReady = function() return data.ready end
    C_AuctionHouse.SupportsCopperValues = function() return true end
    C_AuctionHouse.GetFilterGroups = function() return {{filters={1,2,3}}} end
    local list = CreateFrame('Frame', nil, browse); browse.ItemList = list
    list:SetSize(600, 430); list:SetPoint('TOPLEFT', browse, 'TOPLEFT', 0, -1); list:SetPoint('BOTTOMRIGHT', browse, 'BOTTOMRIGHT', 18, 0)
    list.SetDataProvider = AuctionHouseItemListMixin.SetDataProvider
    list.SetRefreshCallback = AuctionHouseItemListMixin.SetRefreshCallback
    list.SetTableBuilderLayout = AuctionHouseItemListMixin.SetTableBuilderLayout
    list.UpdateTableBuilderLayout = AuctionHouseItemListMixin.UpdateTableBuilderLayout
    list.ScrollBox = CreateFrame('Frame',nil,list); list.ScrollBox:SetWidth(582)
    list.headerContainer = CreateFrame('Frame',nil,list); list.headerContainer:SetSize(582,22)
    list.GetHeaderContainer = function() return list.headerContainer end
    list.tableBuilder = CreateAndInitFromMixin(TableBuilderMixin); mix(list.tableBuilder, AuctionHouseTableBuilderMixin)
    browse:SetupTableBuilder(); list.isInitialized = true
    list.DirtyScrollFrame = function(self) self.dirty = true end
    list.Reset = function(self) self.resets = (self.resets or 0) + 1; self:DirtyScrollFrame() end
    list.SetCustomError = function(self, text) self.error = text end
    list:SetDataProvider(function() return browse.searchStarted end,
        function(index) return browse.browseResults[index] end,
        function() return #browse.browseResults end, C_AuctionHouse.HasFullBrowseResults)
    browse:Reset(); FP.AttachAuctionSearchFilter()
    list:UpdateTableBuilderLayout()
    data.ah, data.browse, data.list, data.filter = ah, browse, list, browse.ForeverProfitFilter
    data.filter:SetWidth(browse:GetWidth()) -- Resolve the two native stretch anchors in the offline mock.
    function data.tick(seconds)
        CLOCK = CLOCK + (seconds or .1); FP.AuctionSearchTick()
    end
    function data.finish()
        for _ = 1, 100 do data.tick(); if not data.filter.dirty then break end end
        assert(not data.filter.dirty)
    end
    function data.update(newRows, appended)
        if appended then tAppendAll(data.rows, newRows) else data.rows = newRows end
        -- The API returns a separate array: native appended events extend its own copy.
        if appended then browse:UpdateBrowseResults(newRows) else browse:UpdateBrowseResults() end
    end
    C_AuctionHouse.GetBrowseResults = function() local out = {}; for i, row in ipairs(data.rows) do out[i] = row end; return out end
    browse:UpdateBrowseResults()
    FP.SetAuctionDisenchantProfit(true); data.finish()
    return data
end

function AuctionSearchRow(id, price, level, suffix)
    return {itemKey = key(id or 90001, level or 20, suffix), minPrice = price or 300, totalQuantity = 1, containsOwnerItem = false}
end

test('auction profit filter uses average material proceeds after cut and preserves native row selection', function()
    local good, loss, zero = AuctionSearchRow(), AuctionSearchRow(nil, 340), AuctionSearchRow(nil, 339.625)
    local s = AuctionSearchFixture({good, loss, zero})
    near(s.list.getNumEntries(), 1); assert(s.list.getEntry(1) == good); near(#s.browse.browseResults, 3)
    near(FP.AuctionDisenchantResult(good, {}, {}), 39.625)
    near(s.browse:GetNumBrowseResults(), 3)
    IsModifiedClick = function() return false end
    local selected; s.ah.SelectBrowseResult = function(_, row) selected = row end
    s.browse:OnBrowseResultSelected(s.list.getEntry(1)); assert(selected == good)
    FP.SetAuctionDisenchantProfit(false); near(s.list.getNumEntries(), 3); assert(s.list.getEntry(2) == loss)
end)

test('Native scroll callback captures visible equipment from the displayed provider', function()
    local cheap, loss, outside=AuctionSearchRow(nil,200,20,4),AuctionSearchRow(nil,9999,20,5),AuctionSearchRow(nil,250,20,6)
    local s=AuctionSearchFixture({loss,cheap,outside})
    local list=s.list
    list.GetScrollBoxDataIndexBegin=AuctionHouseItemListMixin.GetScrollBoxDataIndexBegin
    list.CallRefreshCallback=AuctionHouseItemListMixin.CallRefreshCallback
    list.ScrollBox.GetDataIndexBegin=function() return 1 end
    list.ScrollBox.GetDataIndexEnd=function() return 1 end
    FP.scanner.addonBrowseRequest=true;s.browse:UpdateBrowseResults();s.finish()
    AuctionHouseItemListMixin.OnScrollBoxScroll(list)
    assert(not (FP.market.disenchantBrowseLeads or {})[FP.KeyString(cheap.itemKey)])
    FP.scanner.addonBrowseRequest=nil;s.browse:UpdateBrowseResults();s.finish()
    AuctionHouseItemListMixin.OnScrollBoxScroll(list)
    local saved=FP.market.disenchantBrowseLeads
    assert(saved[FP.KeyString(cheap.itemKey)] and not saved[FP.KeyString(loss.itemKey)] and not saved[FP.KeyString(outside.itemKey)])
    list.ScrollBox.GetDataIndexBegin=function() return 2 end
    list.ScrollBox.GetDataIndexEnd=function() return 2 end
    AuctionHouseItemListMixin.OnScrollBoxScroll(list)
    assert(saved[FP.KeyString(outside.itemKey)])
    near(s.requests,0)
    FP.scanner.nativeBrowseOwner,FP.scanner.nativeBrowseUsed=nil,nil
end)

test('auction profit filter excludes restricted gear wands bags and unsupported qualities', function()
    local s = AuctionSearchFixture()
    FACTS[11290] = {name='Greater Magic Wand',class=2,quality=2,level=20,equip='INVTYPE_RANGEDRIGHT'}
    FACTS[91000] = {name='Green Silk Pack',class=1,quality=2,level=20,equip='INVTYPE_BAG'}
    FACTS[91001] = {name='White armour',class=4,quality=1,level=20,equip='INVTYPE_CHEST'}
    s.update({AuctionSearchRow(11290,1), AuctionSearchRow(91000,1), AuctionSearchRow(91001,1), AuctionSearchRow()}); s.finish()
    near(s.list.getNumEntries(),1); near(s.list.getEntry(1).itemKey.itemID,90001)
    C_TooltipInfo = {GetItemKey=function() return {lines={{leftText='Cannot be disenchanted'}}} end}
    local old = ITEM_DISENCHANT_NOT_DISENCHANTABLE; ITEM_DISENCHANT_NOT_DISENCHANTABLE='Cannot be disenchanted'
    s.update({AuctionSearchRow()}); s.finish(); near(s.list.getNumEntries(),0)
    ITEM_DISENCHANT_NOT_DISENCHANTABLE=old; C_TooltipInfo=nil
end)

test('auction search keeps exact item levels suffixes and rejects pets or unavailable offers', function()
    local low, high = AuctionSearchRow(nil,300,20,3), AuctionSearchRow(nil,300,60,8)
    local pet, unavailable = AuctionSearchRow(), AuctionSearchRow()
    pet.itemKey.battlePetSpeciesID=7; unavailable.totalQuantity=0
    local s=AuctionSearchFixture({low,high,pet,unavailable}); near(s.list.getNumEntries(),1)
    assert(s.list.getEntry(1)==low); near(s.filter.needPrices,1)
end)

test('missing stale incomplete or manual-only material prices cannot create search matches', function()
    local s=AuctionSearchFixture({AuctionSearchRow()})
    FP.market.overrides[10940]=999999; save(10940,nil); s.tick(2); s.finish()
    near(s.list.getNumEntries(),0); near(s.filter.needPrices,1)
    local p=save(10940,100); p.at=NOW-3601; s.tick(2); s.finish(); near(s.list.getNumEntries(),0)
    p.at=NOW+100; s.tick(2); s.finish(); near(s.list.getNumEntries(),0)
    p.at=NOW; p.complete=false; s.tick(2); s.finish(); near(s.list.getNumEntries(),0)
    save(10940,100); s.tick(2); s.finish(); near(s.list.getNumEntries(),1)
    FP.db.settings.cut=.5; s.tick(2); s.finish(); near(s.list.getNumEntries(),0)
end)

test('loading item metadata is retried on its event without accepting guessed profit', function()
    local s=AuctionSearchFixture()
    local info, instant = C_Item.GetItemInfo, C_Item.GetItemInfoInstant
    C_Item.GetItemInfo=function(id) if id~=91002 then return info(id) end end
    C_Item.GetItemInfoInstant=function(id) if id~=91002 and instant then return instant(id) end end
    s.update({AuctionSearchRow(91002)}); s.finish()
    near(s.list.getNumEntries(),0); near(s.filter.needData,1)
    FACTS[91002]={name='Loaded armour',class=4,quality=2,level=20,equip='INVTYPE_CHEST'}
    C_Item.GetItemInfo,C_Item.GetItemInfoInstant=info,instant
    FP.AuctionSearchFilterEvent('GET_ITEM_INFO_RECEIVED',91002); s.finish()
    near(s.list.getNumEntries(),1); near(s.filter.needData,0)
end)

test('filtered browse automatically reaches a profitable later page even when the first page is empty', function()
    local s=AuctionSearchFixture({AuctionSearchRow(nil,99999)})
    s.full=false; s.pageReturn=false; s.browse:UpdateBrowseResults(); s.finish(); near(s.requests,1)
    assert(s.filter.awaiting and not s.filter.failed)
    for _=1,10 do s.tick() end; near(s.requests,1)
    local match=AuctionSearchRow(nil,200); s.full=true; s.update({match},true); s.finish()
    near(s.list.getNumEntries(),1); assert(s.list.getEntry(1)==match); near(#s.browse.browseResults,2)
    near(s.requests,1); assert(s.list.hasFullResultsFunc())
end)

test('profitable-only click excludes losses even with the independent profit sort enabled', function()
    local good,loss=AuctionSearchRow(nil,230),AuctionSearchRow(nil,480,20,2)
    local s=AuctionSearchFixture({loss,good})
    FP.SetAuctionDisenchantProfit(false);FP.SetAuctionDisenchantSort('desc');s.finish()
    assert(TextOnly(s.filter.status:GetText()):find('Profit filter off',1,true))
    assert(s.filter.check.hitRectInsets[2]<-100 and s.list.getEntry(2)==loss)
    local value=s.filter.values[good]
    s.filter.check:SetChecked(true);Click(s.filter.check)
    assert(s.filter.values[good]==value and not s.filter.dirty)
    near(s.list.getNumEntries(),1);assert(s.list.getEntry(1)==good)
    assert(TextOnly(s.filter.status:GetText()):find('1 profitable',1,true))
    s.filter.check:SetChecked(false);Click(s.filter.check);s.finish()
    near(s.list.getNumEntries(),2);assert(s.list.getEntry(1)==good)
end)

test('native Search applies saved filters when the browse callback was registered before the addon hook', function()
    local s=AuctionSearchFixture({AuctionSearchRow()})
    assert(FP.ApplyAuctionSearch({query='Gear',filters={},disenchant=true}))
    assert(s.filter.awaitingPreset and not s.queries)
    s.ah:SendBrowseQuery();assert(not s.filter.awaitingPreset)
    s.update({AuctionSearchRow(nil,200),AuctionSearchRow(nil,9999,20,2)});s.finish()
    near(s.list.getNumEntries(),1);near(s.list.getEntry(1).minPrice,200)
end)

test('item metadata arriving during a large browse pass does not restart it', function()
    local s=AuctionSearchFixture()
    local rows={AuctionSearchRow(91002,50)}
    for i=1,80 do rows[#rows+1]=AuctionSearchRow(nil,200,20,i) end
    local info,instant=C_Item.GetItemInfo,C_Item.GetItemInfoInstant
    C_Item.GetItemInfo=function(id) if id~=91002 then return info(id) end end
    C_Item.GetItemInfoInstant=function(id) if id~=91002 and instant then return instant(id) end end
    s.update(rows);s.tick()
    assert(s.filter.pendingItems[91002] and FP.AuctionSearchWorkPending())
    local cursor=s.filter.cursor
    FACTS[91002]={name='Loaded armour',class=4,quality=2,level=20,equip='INVTYPE_CHEST'}
    C_Item.GetItemInfo,C_Item.GetItemInfoInstant=info,instant
    FP.AuctionSearchFilterEvent('GET_ITEM_INFO_RECEIVED',91002)
    near(s.filter.cursor,cursor);s.finish();s.tick(2);s.finish()
    near(s.list.getNumEntries(),81);assert(s.list.getEntry(1)==rows[1])
end)

test('browse paging respects throttling hidden pages active purchases and scan search ownership', function()
    local s=AuctionSearchFixture({AuctionSearchRow(nil,99999)})
    s.full=false; s.ready=false; s.browse:UpdateBrowseResults(); s.finish(); near(s.requests,0)
    s.ready=true; s.browse:Hide(); s.tick(); near(s.requests,0)
    s.browse:Show(); FP.scanner.job={kind='targets'}; s.finish(); near(s.requests,0)
    FP.scanner.purchaseJob={}; FP.scanner.job=nil; s.tick(); near(s.requests,0)
    FP.scanner.purchaseJob=nil; FP.scanner.job={kind='targets',external={kind='browse'}}; s.tick(); near(s.requests,1)
    local full={kind='full',phase='collect',index=55}; FP.scanner.job=full
    s.filter.awaiting,s.filter.requestAt=nil,0
    FP.scanner.hooked=nil; FP.ScannerHooks(); s.tick()
    near(s.requests,2); assert(FP.scanner.job==full and full.external.kind=='browse'); near(full.index,55)
    FP.scanner.job=nil
end)

test('stalled failed and timed out browse pages stop retrying and recover with a new search', function()
    local s=AuctionSearchFixture({AuctionSearchRow(nil,99999)})
    s.full=false; s.browse:UpdateBrowseResults(); s.finish(); near(s.requests,1)
    s.tick(16); assert(s.filter.failed and s.list.hasFullResultsFunc()); s.tick(20); near(s.requests,1)
    s.browse:OnBrowseSearchStarted(); s.update({AuctionSearchRow(nil,99999)}); s.finish(); near(s.requests,2)
    s.update({},true); s.finish(); assert(s.filter.failed); s.tick(20); near(s.requests,2)
    s.browse:OnBrowseSearchStarted(); s.update({AuctionSearchRow(nil,99999)}); s.finish(); near(s.requests,3)
    FP.AuctionSearchFilterEvent('AUCTION_HOUSE_BROWSE_FAILURE'); s.tick(); assert(s.filter.failed)
    s.full=true; s.browse:OnBrowseSearchStarted(); s.update({AuctionSearchRow()}); s.finish()
    assert(not s.filter.failed); near(s.list.getNumEntries(),1)
end)

test('new queries and sort replacements discard old filtered entries and preserve native order', function()
    local first, second = AuctionSearchRow(nil,200,20,2), AuctionSearchRow(nil,210,20,7)
    local s=AuctionSearchFixture({first,second})
    s.update({second,first}); s.finish(); assert(s.list.getEntry(1)==second)
    s.browse:OnBrowseSearchStarted(); near(s.list.getNumEntries(),0)
    s.update({AuctionSearchRow(nil,9999)}); s.finish(); near(s.list.getNumEntries(),0)
    FP.SetAuctionDisenchantProfit(false); near(s.list.getNumEntries(),1)
end)

test('native clear filters resets the disenchant filter without hiding the original result list', function()
    local s=AuctionSearchFixture({AuctionSearchRow(),AuctionSearchRow(nil,9999)})
    local dropdown=s.ah.SearchBar.FilterButton
    assert(dropdown.ClearFiltersButton:IsShown())
    local entries={}; local root={CreateCheckbox=function(_,label,selected,toggle) entries[#entries+1]={label=label,selected=selected,toggle=toggle} end}
    s.menus['MENU_AUCTION_HOUSE_SEARCH_FILTER']({},root); near(#entries,0)
    s.menus['MENU_AUCTION_HOUSE_SEARCH_FILTER'](dropdown,root); near(#entries,1)
    assert(entries[1].selected()); entries[1].toggle(); near(s.list.getNumEntries(),2)
    entries[1].toggle(); s.finish(); near(s.list.getNumEntries(),1)
    dropdown:Reset(); assert(not FP.db.settings.auctionDisenchantProfit and not dropdown.ClearFiltersButton:IsShown())
    near(s.list.getNumEntries(),2)
end)

test('search material scanning targets only required enchanting materials without purchases', function()
    local s=AuctionSearchFixture({AuctionSearchRow()})
    local start, scope, options=FP.StartTargetScan
    FP.StartTargetScan=function(value,_,args) scope,options=value,args; return true end
    assert(FP.ScanAuctionDisenchantMaterials()); assert(scope=='disenchant materials'); near(#options.targets,3)
    local ids={}; for _,target in ipairs(options.targets) do ids[target.itemID]=true end
    assert(ids[10940] and ids[10939] and ids[10978] and not ids[90001])
    FP.StartTargetScan=start
end)

test('search valuations are batched and pause while hidden but support an unfiltered profit column', function()
    local s=AuctionSearchFixture()
    local rows={};for i=1,81 do rows[i]=AuctionSearchRow(nil,200,20,i) end
    s.update(rows); s.tick(); assert(s.filter.cursor <= 21 and s.filter.dirty)
    local cursor=s.filter.cursor; s.browse:Hide(); s.tick(1); near(s.filter.cursor,cursor)
    s.browse:Show(); s.finish(); near(s.list.getNumEntries(),81)
    FP.SetAuctionDisenchantProfit(false)
    s.finish(); near(s.list.getNumEntries(),81); near(s.filter.values[rows[1]].profit,139.625)
    local estimate=FP.DisenchantEstimate; FP.DisenchantEstimate=function() error('unchanged prices re-evaluated') end
    s.tick(2); FP.DisenchantEstimate=estimate
    local count=#FRAMES; FP.AttachAuctionSearchFilter(); near(#FRAMES,count)
    near(select(5,s.list:GetPoint(1)),-55); near(select(4,s.list:GetPoint(2)),18)
    assert(s.filter.check:GetWidth()+2 <= 26)
end)

test('profit cells show signed per-item values and never invent a value for restricted or unpriced items', function()
    local good, loss, zero, blocked = AuctionSearchRow(), AuctionSearchRow(nil,400), AuctionSearchRow(nil,339.625), AuctionSearchRow(11290,1)
    local s=AuctionSearchFixture({good,loss,zero,blocked}); FP.SetAuctionDisenchantProfit(false); s.finish()
    local columns=s.list.tableBuilder:GetColumns(); local column=columns[#columns]
    local row=CreateFrame('Frame'); row.cells={}
    local cell=column:ConstructCell(row,good,1)
    assert(cell.Text:GetText():find('|cff8cdaa0',1,true)); assert(TextOnly(cell.Text:GetText()):find('+',1,true))
    cell:Populate(loss); assert(cell.Text:GetText():find('|cfff09589',1,true)); near(s.filter.values[loss].profit,-60.375)
    cell:Populate(zero); assert(TextOnly(cell.Text:GetText())=='0s 0c')
    cell:Populate(blocked); assert(TextOnly(cell.Text:GetText())=='--')
    save(10940,nil); s.tick(2); s.finish(); cell:Populate(good); assert(TextOnly(cell.Text:GetText())=='Scan')
    local estimate=FP.DisenchantEstimate; FP.DisenchantEstimate=function() error('cell paint calculated profit') end
    cell:Populate(good); cell:OnLineEnter(); cell:OnLineLeave(); FP.DisenchantEstimate=estimate
end)

test('profit sorting keeps native row identity stable ties losses and missing prices', function()
    local loss, a, b, best, missing=AuctionSearchRow(nil,400),AuctionSearchRow(nil,200,20,1),AuctionSearchRow(nil,200,20,2),AuctionSearchRow(nil,20),AuctionSearchRow(nil,5,60)
    local s=AuctionSearchFixture({loss,a,missing,b,best}); FP.SetAuctionDisenchantProfit(false)
    Click(s.filter.profitHeader); s.finish()
    assert(s.list.getEntry(1)==best and s.list.getEntry(2)==a and s.list.getEntry(3)==b and s.list.getEntry(4)==loss and s.list.getEntry(5)==missing)
    assert(FP.db.settings.auctionDisenchantSort=='desc'); assert(s.filter.profitHeader.Arrow:IsShown())
    assert(s.browse.browseResults[1]==loss and s.browse.browseResults[3]==missing)
    Click(s.filter.profitHeader); s.finish(); assert(s.list.getEntry(1)==loss and s.list.getEntry(5)==missing)
    FP.SetAuctionDisenchantProfit(true); s.finish(); near(s.list.getNumEntries(),3); assert(s.list.getEntry(3)==best)
end)

test('highest-profit sort fetches all later pages even when thirty matches are already visible', function()
    local rows={}; for i=1,40 do rows[i]=AuctionSearchRow(nil,300,20,i) end
    local s=AuctionSearchFixture(rows); s.full=false; s.update(rows); s.finish(); near(s.requests,0)
    FP.SetAuctionDisenchantSort('desc'); s.finish(); near(s.requests,1)
    local best=AuctionSearchRow(nil,1); s.full=true; s.update({best},true); s.finish()
    near(s.list.getNumEntries(),41); assert(s.list.getEntry(1)==best); near(s.requests,1)
    s.update({rows[1],AuctionSearchRow(nil,2)}); s.finish(); near(s.list.getNumEntries(),2); near(s.list.getEntry(1).minPrice,2)
end)

test('native sort and reset return control to native headers after pooled column rebuilds', function()
    local a,b=AuctionSearchRow(nil,300),AuctionSearchRow(nil,10)
    local s=AuctionSearchFixture({a,b}); FP.SetAuctionDisenchantSort('desc'); s.finish()
    for i=1,4 do
        s.browse:SetupTableBuilder(i%2==0 and 'Level' or nil)
        local columns=s.list.tableBuilder:GetColumns(); near(#columns,i%2==0 and 6 or 5)
        near(columns[#columns]:GetCalculatedWidth(),110); assert(columns[2]:GetCellWidth()>130)
        assert(s.filter.profitHeader.Arrow:IsShown())
        assert(not columns[1]:GetHeaderFrame().Arrow:IsShown())
    end
    local price=s.list.tableBuilder:GetColumns()[1]:GetHeaderFrame(); Click(price); s.finish()
    assert(FP.db.settings.auctionDisenchantSort==nil); near(s.nativeSort,Enum.AuctionHouseSortOrder.Price)
    assert(s.list.getEntry(1)==a and price.Arrow:IsShown() and not s.filter.profitHeader.Arrow:IsShown())
    FP.SetAuctionDisenchantSort('desc'); s.ah.SearchBar.FilterButton:Reset(); s.finish()
    assert(not FP.db.settings.auctionDisenchantSort and not FP.db.settings.auctionDisenchantProfit)
    assert(not s.ah.SearchBar.FilterButton.ClearFiltersButton:IsShown())
end)

test('changed market quotes update search estimates and profit filtering without another item query', function()
    local row=AuctionSearchRow(nil,400); local s=AuctionSearchFixture({row}); FP.SetAuctionDisenchantSort('desc'); s.finish()
    near(s.list.getNumEntries(),0); save(10940,200); s.tick(2); s.finish()
    near(s.list.getNumEntries(),1); near(s.filter.values[row].profit,117.75)
    assert(not s.queries); save(10940,nil); s.tick(2); s.finish(); near(s.list.getNumEntries(),0)
end)

test('named presets restore query category levels native filters and profit order without sending searches', function()
    local s=AuctionSearchFixture({AuctionSearchRow()}); local bar=s.ah.SearchBar
    bar.SearchBox:SetText('Sword'); s.ah.CategoriesList:SetSelectedCategory(1,1,1)
    g_auctionHouseFilters.minLevel,g_auctionHouseFilters.maxLevel=12,25; g_auctionHouseFilters.filters={[1]=true,[2]=false,[3]=true}
    FP.SetAuctionDisenchantSort('desc'); assert(FP.SaveAuctionSearchPreset('Green swords'))
    local saved=FP.db.auctionSearch.presets['Green swords']
    bar.SearchBox:SetText('Other'); s.ah.CategoriesList:SetSelectedCategory(2); bar.FilterButton:Reset()
    assert(saved.query=='Sword' and saved.filters[1] and saved.sort=='desc')
    assert(FP.LoadAuctionSearchPreset('Green swords')); assert(bar.SearchBox:GetText()=='Sword')
    local a,b,c=s.ah.CategoriesList:GetSelectedCategory(); near(a,1); near(b,1); near(c,1)
    near(g_auctionHouseFilters.minLevel,12); near(g_auctionHouseFilters.maxLevel,25)
    assert(g_auctionHouseFilters.filters[1] and g_auctionHouseFilters.filters[3] and not g_auctionHouseFilters.filters[2])
    assert(FP.db.settings.auctionDisenchantSort=='desc' and FP.db.settings.auctionDisenchantProfit)
    assert(not s.queries and not s.list.searchStartedFunc()); s.update({AuctionSearchRow()}); s.tick()
    assert(not s.list.searchStartedFunc()) -- Late response belongs to the previous search.
    bar:StartSearch(); near(s.queries,1); assert(s.list.searchStartedFunc())
    s.update({AuctionSearchRow()}); s.finish(); near(s.list.getNumEntries(),1)
    g_auctionHouseFilters.filters[1]=false; assert(saved.filters[1] and FP.db.auctionSearch.last.filters[1])
end)

test('last-used filters survive tab switches auction reopen and a restored saved-variable table', function()
    local s=AuctionSearchFixture(); local bar=s.ah.SearchBar
    bar.SearchBox:SetText('Leather'); bar.SearchBox:GetScript('OnTextChanged')(bar.SearchBox,true)
    bar.FilterButton:ToggleFilter(2); FP.SetAuctionDisenchantSort('desc'); local saved=FP.Copy(FP.db.auctionSearch)
    bar:Hide(); bar:Show(); assert(bar.SearchBox:GetText()=='Leather')
    FP.AuctionSearchFilterEvent('AUCTION_HOUSE_CLOSED'); bar.SearchBox:SetText(''); g_auctionHouseFilters.filters={}
    FP.db.settings.auctionDisenchantSort=nil; FP.db.auctionSearch=FP.Copy(saved); s.tick()
    assert(bar.SearchBox:GetText()=='Leather' and g_auctionHouseFilters.filters[2] and FP.db.settings.auctionDisenchantSort=='desc')
    assert(s.filter.awaitingPreset and not s.queries)
    local other=FP.Copy(saved); other.last.query='Another character'; FP.db.auctionSearch=other
    s.filter.restorePending=true; s.tick(); assert(bar.SearchBox:GetText()=='Another character')
end)

test('native clear filters remains cleared when remembered while named presets are retained', function()
    local s=AuctionSearchFixture(); FP.SetAuctionDisenchantSort('desc')
    s.ah.SearchBar.FilterButton:ToggleFilter(1); assert(FP.SaveAuctionSearchPreset('Keep me'))
    s.ah.SearchBar.FilterButton:Reset(); FP.AuctionSearchFilterEvent('AUCTION_HOUSE_CLOSED'); s.tick()
    assert(not FP.db.settings.auctionDisenchantSort and not FP.db.settings.auctionDisenchantProfit)
    assert(not g_auctionHouseFilters.filters[1]); assert(FP.db.auctionSearch.presets['Keep me'].disenchant)
end)

test('preset categories match names after reordering and invalid filters cannot enter native query flags', function()
    local s=AuctionSearchFixture(); s.ah.CategoriesList:SetSelectedCategory(1,1,1)
    assert(FP.SaveAuctionSearchPreset('Path'))
    AuctionCategories[1],AuctionCategories[2]=AuctionCategories[2],AuctionCategories[1]
    assert(FP.LoadAuctionSearchPreset('Path')); near(select(1,s.ah.CategoriesList:GetSelectedCategory()),2)
    local saved=FP.db.auctionSearch.presets.Path; saved.filters={[999]=true,evil=true,[1]=true}; saved.minLevel=-5; saved.maxLevel=0/0
    saved.category[3].name='No such category'; FP.LoadAuctionSearchPreset('Path')
    assert(s.ah.CategoriesList:GetSelectedCategory()==nil); assert(g_auctionHouseFilters.filters[1] and not g_auctionHouseFilters.filters[999] and not g_auctionHouseFilters.filters.evil)
    near(g_auctionHouseFilters.minLevel,0); near(g_auctionHouseFilters.maxLevel,0)
end)

test('programmatic find text does not replace saved searches but explicit user changes do', function()
    local s=AuctionSearchFixture(); local bar=s.ah.SearchBar
    bar.SearchBox:SetText('My search'); FP.RememberAuctionSearch()
    bar:SetSearchText('Helper item'); bar:Hide(); bar:Show()
    assert(bar.SearchBox:GetText()=='Helper item' and FP.db.auctionSearch.last.query=='My search')
    bar:StartSearch(); assert(FP.db.auctionSearch.last.query=='Helper item')
    s.ah.CategoriesList:OnFilterClicked({type='category',categoryIndex=2},'LeftButton')
    assert(FP.db.auctionSearch.last.category[1].name=='Armor')
    g_auctionHouseFilters.minLevel=24; bar:UpdateClearFiltersButton(); near(FP.db.auctionSearch.last.minLevel,24)
end)

test('preset save update load and delete controls work with remember disabled and persist independent copies', function()
    local s=AuctionSearchFixture(); FP.ShowAuctionSearchPresets(); local f=s.filter.presetsFrame
    assert(f:IsShown() and not f.load:IsEnabled()); f.name:SetText('My filter'); Click(f.save)
    near(#FP.AuctionSearchPresetNames(),1); Click(f.rows[1]); assert(f.load:IsEnabled()); Click(f.load)
    assert(s.filter.awaitingPreset); assert(f.status:GetText():find('Press Search',1,true))
    f.remember:SetChecked(false); Click(f.remember); assert(not FP.db.auctionSearch.remember and not FP.db.auctionSearch.last)
    s.ah.SearchBar.SearchBox:SetText('New search'); FP.RememberAuctionSearch(); assert(not FP.db.auctionSearch.last)
    assert(FP.db.auctionSearch.presets['My filter'].query=='')
    Click(f.save); near(#FP.AuctionSearchPresetNames(),1); assert(FP.db.auctionSearch.presets['My filter'].query=='New search')
    Click(f.delete); near(#FP.AuctionSearchPresetNames(),0); assert(not f.load:IsEnabled())
    f.remember:SetChecked(true); Click(f.remember); assert(FP.db.auctionSearch.last.query=='New search')
    FP.AuctionSearchFilterEvent('AUCTION_HOUSE_CLOSED'); assert(not f:IsShown())
end)

test('saved filter limits page controls and blank names are handled without losing other presets', function()
    local s=AuctionSearchFixture(); assert(not FP.SaveAuctionSearchPreset('  ')); assert(not FP.SaveAuctionSearchPreset(string.rep('x',41)))
    for i=1,20 do assert(FP.SaveAuctionSearchPreset(string.format('Search %02d',i))) end
    assert(not FP.SaveAuctionSearchPreset('Over limit')); assert(FP.SaveAuctionSearchPreset('Search 01'))
    FP.ShowAuctionSearchPresets(); local f=s.filter.presetsFrame
    Click(f.next); Click(f.next); Click(f.next); near(f.page,4); assert(not f.next:IsEnabled())
    Click(f.rows[5]); assert(f.selected=='Search 20'); Click(f.delete); near(#FP.AuctionSearchPresetNames(),19)
    assert(FP.SaveAuctionSearchPreset('New slot')); near(#FP.AuctionSearchPresetNames(),20)
end)

test('price range filters are inclusive per-item browse prices and combine with profit sort', function()
    local cheap, min, max, high = AuctionSearchRow(nil,50),AuctionSearchRow(nil,100),AuctionSearchRow(nil,300),AuctionSearchRow(nil,500)
    min.totalQuantity=500
    local s=AuctionSearchFixture({cheap,min,max,high}); FP.SetAuctionDisenchantProfit(false)
    assert(FP.SetAuctionSearchPrices(100,300)); s.finish(); near(s.list.getNumEntries(),2)
    assert(s.list.getEntry(1)==min and s.list.getEntry(2)==max)
    FP.SetAuctionDisenchantSort('desc'); s.finish(); assert(s.list.getEntry(1)==min)
    FP.SetAuctionSearchPrices(nil,0); s.finish(); near(s.list.getNumEntries(),0)
    FP.SetAuctionSearchPrices(nil,nil); s.finish(); near(s.list.getNumEntries(),4)
end)

test('price-only filtering pages past unavailable ranges and clear restores all results', function()
    local s=AuctionSearchFixture({AuctionSearchRow(nil,10000)}); FP.SetAuctionDisenchantProfit(false)
    FP.SetAuctionSearchPrices(nil,500); s.finish(); s.full=false; s.update({AuctionSearchRow(nil,10000)}); s.finish()
    near(s.requests,1); near(s.list.getNumEntries(),0)
    s.full=true; s.update({AuctionSearchRow(nil,200)},true); s.finish(); near(s.list.getNumEntries(),1)
    assert(s.ah.SearchBar.FilterButton.ClearFiltersButton:IsShown())
    s.ah.SearchBar.FilterButton:Reset(); s.finish(); near(s.list.getNumEntries(),2)
    assert(not FP.db.settings.auctionSearchMinPrice and not FP.db.settings.auctionSearchMaxPrice)
end)

test('price inputs accept decimal gold with copper precision and reject invalid reversed or negative bounds', function()
    local s=AuctionSearchFixture(); s.filter.minimum:SetText('0.0001'); s.filter.maximum:SetText('0.50')
    assert(FP.CommitAuctionSearchPrices()); near(FP.db.settings.auctionSearchMinPrice,1); near(FP.db.settings.auctionSearchMaxPrice,5000)
    s.filter.minimum:SetText('bad'); assert(not FP.CommitAuctionSearchPrices()); assert(not FP.SaveAuctionSearchPreset('Invalid'))
    near(FP.db.settings.auctionSearchMinPrice,1)
    s.filter.minimum:SetText('1'); assert(not FP.CommitAuctionSearchPrices()); near(FP.db.settings.auctionSearchMinPrice,1)
    s.filter.minimum:SetText('-2'); assert(not FP.CommitAuctionSearchPrices())
    s.filter.minimum:SetText(''); s.filter.maximum:SetText(''); assert(FP.CommitAuctionSearchPrices())
    assert(FP.db.settings.auctionSearchMinPrice==nil and FP.db.settings.auctionSearchMaxPrice==nil)
    assert(not FP.SetAuctionSearchPrices(0/0,nil)); assert(not FP.SetAuctionSearchPrices(nil,math.huge))
end)

test('named and remembered presets keep price bounds and legacy presets clear them', function()
    local s=AuctionSearchFixture(); FP.SetAuctionSearchPrices(10,2500)
    assert(FP.SaveAuctionSearchPreset('Below 25 silver')); FP.SetAuctionSearchPrices(nil,nil)
    assert(FP.LoadAuctionSearchPreset('Below 25 silver'))
    near(FP.db.settings.auctionSearchMinPrice,10); near(FP.db.settings.auctionSearchMaxPrice,2500)
    assert(s.filter.maximum:GetText()=='0.25'); assert(FP.AuctionSearchPresetSummary(FP.db.auctionSearch.last):find('25s',1,true))
    FP.AuctionSearchFilterEvent('AUCTION_HOUSE_CLOSED'); s.tick(); near(FP.db.settings.auctionSearchMaxPrice,2500)
    FP.ApplyAuctionSearch({query='',filters={}}); assert(not FP.db.settings.auctionSearchMinPrice and not FP.db.settings.auctionSearchMaxPrice)
end)

test('price filter controls and two-row search strip leave space for native list headers', function()
    local s=AuctionSearchFixture(); local f=s.filter
    near(f:GetHeight(),54); near(select(5,s.list:GetPoint(1)),-55)
    local function right(control) return select(2,control:GetPoint(1)) + control:GetWidth() end
    assert(right(f.minimum) < select(2,f.maximum:GetPoint(1)))
    assert(right(f.maximum) < f:GetWidth()-f.scan:GetWidth())
    assert(f.status:GetWidth() < f:GetWidth()-f.presets:GetWidth())
    FP.SetAuctionSearchPrices(1,200); FP.SetAuctionDisenchantSort('desc')
    local count=#FRAMES; FP.AttachAuctionSearchFilter(); near(#FRAMES,count)
end)

FP.db.settings.auctionDisenchantProfit=false; FP.db.settings.auctionDisenchantSort=nil
FP.db.settings.auctionSearchMinPrice, FP.db.settings.auctionSearchMaxPrice = nil,nil
Menu,C_TooltipInfo,IsModifiedClick=originalMenu,originalTooltip,originalModified
for name in pairs(C_AuctionHouse) do C_AuctionHouse[name]=nil end
for name,value in pairs(originalAPI) do C_AuctionHouse[name]=value end
