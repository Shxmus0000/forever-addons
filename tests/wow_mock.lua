FP = {}
NOW, CLOCK = 100000, 1000
time = function() return NOW end
GetTime = function() return CLOCK end
GetCurrentRegion = function() return 1 end
GetRealmName = function() return 'TestRealm' end
UnitFactionGroup = function() return 'Alliance' end
UnitFullName = function() return 'Tester', 'TestRealm' end
InCombatLockdown = function() return false end
Enum = { CraftingReagentType = { Basic = 0, Optional = 1 }, AuctionHouseSortOrder = { Price = 0 } }
C_Spell = { GetSpellName = function() return 'Leatherworking' end }
ROSTER = {1}
PROFESSION_ROWS = {[1]={id=165,name='Leatherworking',rank=140,max=225}}
GetProfessions = function() return ROSTER[1],ROSTER[2],ROSTER[3],ROSTER[4],ROSTER[5],ROSTER[6],ROSTER[7] end
GetProfessionInfo = function(index)
    local r=PROFESSION_ROWS[index];if not r then return nil end
    return r.name,0,r.rank or 1,r.max or 300,1,index*10,r.id
end
FACTS, BAGS = {}, {}
C_Item = {
    GetItemInfo = function(id)
        if type(id) == 'string' then id = tonumber(id:match('item:(%d+)')) end
        local f = FACTS[id] or {}
        if f.loading then return nil end
        return f.name or ('Item ' .. id), f.link or ('item:' .. id), f.quality or 1, f.level or 1, f.requiredLevel or 1, '', '', f.stackSize or 20,
            f.equip or '', 0, f.sell or 0, f.class or 7, f.subclass or 1, f.bind or 0
    end,
    GetItemCount = function(id) return BAGS[id] or 0 end,
    RequestLoadItemDataByID = function() end,
}
SlashCmdList, UISpecialFrames, events, FRAMES = {}, {}, {}, {}
C_Timer = { After = function(_, fn) fn() end }

-- A strict frame API mock. Unimplemented UI methods fail instead of silently passing.
local M = {}
local function newFrame(kind, name, parent, template)
    local f = setmetatable({kind=kind, name=name, parent=parent, template=template, scripts={}, children={},
        points={}, shown=true, width=0, height=0, text='', enabled=true, level=1}, {__index=M})
    FRAMES[#FRAMES+1] = f
    if name then _G[name] = f end
    if parent then parent.children[#parent.children+1] = f end
    if template == 'AuctionHouseFrameDisplayModeTabTemplate' and MockNativeTab then MockNativeTab(f) end
    if template and template:find('SecureActionButtonTemplate',1,true) then f.scripts.OnClick=SecureActionButton_OnClick end
    if template == 'ForeverProfitAuctionProfitCellTemplate' then
        for key, value in pairs(ForeverProfitAuctionProfitCellMixin) do f[key] = value end
        f.Text = f:CreateFontString(nil, 'ARTWORK', 'GameFontHighlightSmall'); f.Text:SetAllPoints(); f.Text:SetJustifyH('RIGHT')
    elseif template == 'AuctionHouseTableHeaderStringTemplate' and AuctionHouseTableHeaderStringMixin then
        for key, value in pairs(AuctionHouseTableHeaderStringMixin) do f[key] = value end
        f.Arrow = f:CreateTexture(nil,'OVERLAY'); f:SetScript('OnClick', f.OnClick)
    end
    return f
end
CreateFrame = newFrame
function TextOnly(text) return (tostring(text or ''):gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r',''):gsub('|T.-|t ?', '')) end
function M:SetScript(kind, fn) self.scripts[kind] = fn; if kind == 'OnEvent' then events.dispatch = fn end end
function M:GetScript(kind) return self.scripts[kind] end
function M:SetHyperlinksEnabled(enabled) self.hyperlinksEnabled=enabled end
function M:HookScript(kind, fn)
    local previous = self.scripts[kind]
    self.scripts[kind] = function(...) if previous then previous(...) end; fn(...) end
end
function M:SetPoint(...) self.points[#self.points+1] = {...} end
function M:GetPoint(i) return unpack(self.points[i]) end
function M:GetNumPoints() return #self.points end
function M:GetParent() return self.parent end
function M:SetParent(parent)
    if self.parent then for i, child in ipairs(self.parent.children) do if child == self then table.remove(self.parent.children, i); break end end end
    self.parent = parent
    if parent then parent.children[#parent.children+1] = self end
end
function M:GetScale() return self.scale or 1 end
function M:GetEffectiveScale() return self:GetScale() * (self.parent and self.parent:GetEffectiveScale() or 1) end
local anchors={TOPLEFT={0,1},TOP={.5,1},TOPRIGHT={1,1},LEFT={0,.5},CENTER={.5,.5},RIGHT={1,.5},BOTTOMLEFT={0,0},BOTTOM={.5,0},BOTTOMRIGHT={1,0}}
function M:GetRect()
    if self==UIParent then return 0,0,self.width,self.height end
    local p=self.points[#self.points];if not p then return nil end
    local ref,rp,x,y
    if type(p[2])=='number' then ref,rp,x,y=self.parent,p[1],p[2],p[3]
    else ref,rp,x,y=p[2] or self.parent,p[3] or p[1],p[4] or 0,p[5] or 0 end
    if type(ref)=='string' then ref=_G[ref] end
    if not ref then return nil end
    local left,bottom,w,h=ref:GetRect();if not left then return nil end
    local rs=ref:GetEffectiveScale()/UIParent:GetEffectiveScale()
    local s=self:GetEffectiveScale()/UIParent:GetEffectiveScale()
    local a,b=anchors[p[1]],anchors[rp]
    return ((left+b[1]*w)*rs+x*s-self.width*s*a[1])/s,
        ((bottom+b[2]*h)*rs+y*s-self.height*s*a[2])/s,self.width,self.height
end
function M:ClearAllPoints() self.points={} end
function M:SetSize(w,h) self.width,self.height=w,h end
function M:SetWidth(w)
    local old=self.width;self.width=w
    if self.fpTestNativeTab and old~=w and self.scripts.OnSizeChanged then self.scripts.OnSizeChanged(self,w,self.height) end
end
function M:SetWordWrap(value) self.wordWrap=value end
function M:SetAlpha(value) self.alpha=value end
function M:SetIgnoreParentAlpha(value) self.ignoreParentAlpha=value end
function M:GetAlpha() return self.alpha or 1 end
function M:GetStringWidth()
    return #(self.text:gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r',''):gsub('|T.-|t','cc'))*6
end
function M:SetHeight(h) self.height=h end
function M:GetWidth() return self.width end
function M:GetHeight() return self.height end
function M:GetCenter()
    local left,bottom,width,height=self:GetRect()
    if left then return left+width/2,bottom+height/2 end
end
function M:GetFrameLevel() return self.level end
function M:SetFrameLevel(v) self.level=v end
function M:SetText(v)
    self.text=tostring(v or '')
    if self.Text then self.Text:SetText(self.text) end
end
function M:GetText() return self.text end
function M:GetFontString()
    if not self.Text then
        self.Text=newFrame('FontString',nil,self);self.Text.font='GameFontNormal'
        self.Text:SetSize(self.width,14);self.Text:SetPoint('CENTER',self,'CENTER',0,0);self.Text:SetText(self.text)
    end
    return self.Text
end
function M:SetNormalTexture(value) self.normalTexture=value end
function M:LockHighlight() self.highlightLocked=true end
function M:UnlockHighlight() self.highlightLocked=false end
function M:SetDisabledFontObject(value) self.disabledFont=value end
function M:SetTitle(v) self.title=v end
function M:SetAllPoints() self.allPoints=true end
function M:SetColorTexture(...) self.color={...} end
function M:SetTextColor(...) self.color={...} end
function M:SetChecked(v) self.checked=v end
function M:GetChecked() return self.checked end
function M:SetEnabled(v) self.enabled=not not v end
function M:IsEnabled() return self.enabled end
function M:Disable() self.enabled=false end
function M:Enable() self.enabled=true end
function M:Show()
    local old=self.shown; self.shown=true
    if not old and self.scripts.OnShow then self.scripts.OnShow(self) end
end
function M:Hide()
    local old=self.shown; self.shown=false
    if old and self.scripts.OnHide then self.scripts.OnHide(self) end
end
function M:IsShown() return self.shown end
function M:IsVisible() return self.shown and (not self.parent or self.parent:IsVisible()) end
function M:SetHitRectInsets(...) self.hitRectInsets={...} end
function M:SetShown(v) if v then self:Show() else self:Hide() end end
function M:SetID(v) self.id=v end
function M:GetID() return self.id end
function M:CreateFontString(_,layer,font) local f=newFrame('FontString',nil,self); f.font=font; f.drawLayer=layer; return f end
function M:CreateTexture(_,layer,template,sublevel)
    local f=newFrame('Texture',nil,self);f.drawLayer=layer;f.drawSublevel=sublevel;return f
end
function M:SetTexture(value) self.texture=value end
function M:GetTexture() return self.texture end
function M:SetAtlas(value) self.atlas=value end
function M:SetTexCoord(...) self.texCoords={...} end
function M:CreateLine() return newFrame('Line',nil,self) end
function M:SetThickness(value) self.thickness=value end
-- SimpleLineAPIDocumentation requires a ScriptRegion as the second argument.
function M:SetStartPoint(point, relativeTo, x, y)
    assert(type(relativeTo)=='table' and relativeTo.kind, 'Line start requires a region');self.startPoint={point,relativeTo,x,y}
end
function M:SetEndPoint(point, relativeTo, x, y)
    assert(type(relativeTo)=='table' and relativeTo.kind, 'Line end requires a region');self.endPoint={point,relativeTo,x,y}
end
function M:GetStringHeight()
    local lines=0
    local plain=self.text:gsub('|c%x%x%x%x%x%x%x%x',''):gsub('|r',''):gsub('|T.-|t','   ')
    for line in (plain..'\n'):gmatch('(.-)\n') do lines=lines+math.max(1,math.ceil(#line/math.max(1,self.width/6))) end
    return math.max(14,lines*15)
end
function M:SetScrollChild(f) self.scrollChild=f end
function M:SetVerticalScroll(y)
    self.verticalScroll=y
    if self.scripts.OnVerticalScroll then self.scripts.OnVerticalScroll(self,y) end
end
function M:GetVerticalScroll() return self.verticalScroll or 0 end
function M:SetMinMaxValues(low,high) self.minimum,self.maximum=low,high end
function M:SetValue(value)
    value=math.max(self.minimum or value,math.min(value,self.maximum or value))
    local old=self.value;self.value=value
    if old~=value and self.scripts.OnValueChanged then self.scripts.OnValueChanged(self,value) end
end
function M:SetValueStep(step) self.valueStep=step end
function M:SetObeyStepOnDrag(value) self.obeyStep=value end
function M:SetOrientation(value) self.orientation=value end
function M:SetThumbTexture(texture) self.thumb=texture end
function M:EnableMouseWheel(value) self.mouseWheel=value end
function M:SetAttribute(key,value) self[key]=value end
function M:GetAttribute(key) return self[key] end
function M:RegisterEvent(event)
    events[event]=true
    self.registeredEvents=self.registeredEvents or {}
    self.registeredEvents[event]=true
end
function M:UnregisterEvent(event)
    if self.registeredEvents then self.registeredEvents[event]=nil end
end
function M:IsEventRegistered(event) return self.registeredEvents and self.registeredEvents[event] end
function M:RegisterCallback(event, fn, owner)
    self.callbacks=self.callbacks or {};self.callbacks[event]=self.callbacks[event] or {}
    self.callbacks[event][owner]=fn
end
function M:UnregisterCallback(event,owner) if self.callbacks and self.callbacks[event] then self.callbacks[event][owner]=nil end end
function M:TriggerEvent(event,...)
    for owner,fn in pairs(self.callbacks and self.callbacks[event] or {}) do fn(owner,...) end
end
function M:SetScale(scale) self.scale=scale end
function M:SetJustifyH(value) self.justifyH=value end
for _, name in ipairs({'SetJustifyV','SetSpacing','SetAutoFocus','SetMaxLetters','ClearFocus',
    'SetFrameStrata','SetClampedToScreen',
    'EnableMouse','SetMovable','RegisterForDrag','StartMoving','StopMovingOrSizing','RegisterForClicks',
    'SetHighlightTexture'}) do M[name]=function() end end
function M:HasFocus() return self.focused == true end
function M:SetFocus() self.focused = true end
function M:ClearFocus() self.focused = false end
function M:SetBackdrop(value) self.backdrop=value end
function M:SetBackdropColor(...) self.backdropColor={...} end
function M:SetBackdropBorderColor(...) self.borderColor={...} end
function Click(frame) assert(frame.enabled, 'button disabled'); local fn=frame:GetScript('OnClick'); assert(fn); fn(frame, 'LeftButton') end
function FindButton(parent, text)
    for _, f in ipairs(parent.children) do if f.kind=='Button' and f.text==text then return f end end
end
UIParent = CreateFrame('Frame','UIParent'); UIParent:SetSize(1920,1080)
Minimap = CreateFrame('Frame','Minimap',UIParent); Minimap:SetSize(140,140)
function hooksecurefunc(object, name, callback)
    local original = object[name]
    object[name] = function(...) local result={original(...)}; callback(...); return unpack(result) end
end
PanelTemplates_TabResize = function(tab) tab:SetSize(math.max(70,#tab.text*7+20),30) end
PanelTemplates_SetNumTabs = function(ah,n) ah.numTabs=n end
PanelTemplates_SetTab = function(ah,n)
    ah.selectedTab=n
    if REAL_SELECT_TAB then
        for i,tab in ipairs(ah.Tabs) do
            if i==n then REAL_SELECT_TAB(tab) else REAL_DESELECT_TAB(tab) end
        end
    end
end

function MockNativeTab(tab)
    tab.fpTestNativeTab=true;tab:SetSize(10,NATIVE_TAB_FRAME_HEIGHT or 32);tab:GetFontString()
    tab.TabTextures={}
    for _,name in ipairs({'Left','Middle','Right','LeftActive','MiddleActive','RightActive'}) do
        local region=tab:CreateTexture(nil,'BACKGROUND');region:SetSize(20,tab:GetHeight());tab[name]=region
        local spec=NATIVE_TAB_ANCHORS and NATIVE_TAB_ANCHORS[name]
        if spec then region:SetPoint(spec.point,tab,spec.point,spec.x,0) end
        tab.TabTextures[#tab.TabTextures+1]=region
    end
    tab:SetScript('OnShow',function(self) if REAL_AH_TAB_SHOW then REAL_AH_TAB_SHOW(self) end end)
end

function NewAH()
    AuctionHouseFrameDisplayMode = {Buy={'BrowseResultsFrame'},ItemSell={'ItemSellFrame'},Auctions={'AuctionsFrame'},
        CommoditiesBuy={'CommoditiesBuyFrame'},ItemBuy={'ItemBuyFrame'}}
    AuctionHouseSearchContext={BuyCommodities=1,BuyItems=2}
    local ah=CreateFrame('Frame','AuctionHouseFrame',UIParent); ah:SetSize(800,538)
    ah.Tabs={}; ah.tabsForDisplayMode={}
    for i, name in ipairs({'Buy','ItemSell','Auctions'}) do
        local mode=AuctionHouseFrameDisplayMode[name]; local tab=CreateFrame('Button',nil,ah,'AuctionHouseFrameDisplayModeTabTemplate')
        tab:SetText(name=='ItemSell' and 'Sell' or name); tab:SetID(i); ah.Tabs[i]=tab; ah.tabsForDisplayMode[mode]=i
        ah[mode[1]]=CreateFrame('Frame',nil,ah)
    end
    for _,name in ipairs({'CommoditiesBuy','ItemBuy'}) do
        local mode=AuctionHouseFrameDisplayMode[name];ah[mode[1]]=CreateFrame('Frame',nil,ah)
        ah[mode[1]]:Hide();ah.tabsForDisplayMode[mode]=1
    end
    function ah:SetDisplayMode(mode)
        self.displayMode=mode
        for _, candidate in pairs(AuctionHouseFrameDisplayMode) do
            for _, field in ipairs(candidate) do self[field]:SetShown(candidate==mode) end
        end
        self.selectedTab=self.tabsForDisplayMode[mode]
    end
    if REAL_SET_DISPLAY_MODE then ah.SetDisplayMode=REAL_SET_DISPLAY_MODE end
    function ah:GetDisplayMode() return self.displayMode end
    function ah:GetCategoriesList() return {IsWoWTokenCategorySelected=function() return false end} end
    function ah:UpdateTitle() self.title='Auction House' end
    AddNativeCommodityControls(ah)
    function ah.ItemBuyFrame:SetItemKey(k) self.itemKey=k end
    function ah.CommoditiesBuyFrame:SetItemIDAndPrice(id)
        local display,list=self.BuyDisplay,self.ItemList
        display.itemID=id;list.itemID=id
        display:SetQuantitySelected(1);list:SetQuantitySelected(1)
    end
    function ah:SelectBrowseResult(result)
        self.selection=result
        local commodity=C_AuctionHouse.GetItemKeyInfo(result.itemKey).isCommodity
        if commodity then
            self.CommoditiesBuyFrame:SetItemIDAndPrice(result.itemKey.itemID,result.minPrice)
        else
            self.ItemBuyFrame:SetItemKey(result.itemKey)
        end
        self:SetDisplayMode(commodity and AuctionHouseFrameDisplayMode.CommoditiesBuy or AuctionHouseFrameDisplayMode.ItemBuy)
    end
    function ah:QueryItem(context,key)
        self.query={context=context,key=key};self.searchRequests=(self.searchRequests or 0)+1
    end
    -- The native item list's OnShow initiates the search. Use the actual body,
    -- including this callback, so duplicate addon requests cannot pass unnoticed.
    for _, name in ipairs({'ItemBuyFrame','CommoditiesBuyFrame'}) do
        local frame=ah[name]
        local list=frame.ItemList or CreateFrame('Frame',nil,frame);frame.ItemList=list
        list.Init=function() end;list.UpdateTableBuilderLayout=function() end;list.RefreshScrollFrame=function() end
        list.refreshResultsFunc=function()
            ah:QueryItem(name=='ItemBuyFrame' and AuctionHouseSearchContext.BuyItems or AuctionHouseSearchContext.BuyCommodities,ah.selection.itemKey)
        end
        frame:HookScript('OnShow',function() REAL_ITEM_LIST_SHOW(list) end)
    end
    return ah
end

function AddNativeCommodityControls(ah)
    local frame=ah.CommoditiesBuyFrame
    local display=CreateFrame('Frame',nil,frame);frame.BuyDisplay=display
    for k,v in pairs(AuctionHouseCommoditiesBuyDisplayMixin) do display[k]=v end
    display.QuantityInput={quantity=1,SetQuantity=function(self,q) self.quantity=q end,GetQuantity=function(self) return self.quantity end}
    function display:GetItemID() return self.itemID end
    function display:GetAuctionHouseFrame() return ah end
    function display:SetPrice(unit,total) self.unitPrice,self.totalPrice=unit,total end
    local list=CreateFrame('Frame',nil,frame);frame.ItemList=list
    list.ScrollBox={HasView=function() return false end}
    list.SetQuantitySelected=AuctionHouseCommoditiesBuyListMixin.SetQuantitySelected
    function list:UpdateDynamicCallbacks() end
    function list:DirtyScrollFrame() end
    local event=AuctionHouseFrameMixin.Event.CommoditiesQuantitySelectionChanged
    frame:SetScript('OnShow',function()
        display.resultsLoaded=false;list.resultsLoaded=false
        ah:RegisterCallback(event,display.OnQuantitySelectionChanged,display)
        ah:RegisterCallback(event,list.SetQuantitySelected,list)
    end)
    frame:SetScript('OnHide',function() ah:UnregisterCallback(event,display);ah:UnregisterCallback(event,list) end)
    C_AuctionHouse.MakeItemKey=function(id) return key(id) end
    COMMODITY_RESULTS={};COMMODITY_LOADED=false
    C_AuctionHouse.HasSearchResults=function() return COMMODITY_LOADED end
    C_AuctionHouse.GetNumCommoditySearchResults=function() return #COMMODITY_RESULTS end
    C_AuctionHouse.GetCommoditySearchResultInfo=function(_,i) return COMMODITY_RESULTS[i] end
    C_AuctionHouse.GetCommoditySearchResultsQuantity=function()
        local total=0;for _,r in ipairs(COMMODITY_RESULTS) do total=total+r.quantity-r.numOwnerItems end;return total
    end
end

-- Runs the exported native quantity methods before/after asynchronous results arrive.
function ReceiveCommodityResults(results)
    COMMODITY_RESULTS=results;COMMODITY_LOADED=true
    local ah=AuctionHouseFrame;local frame=ah.CommoditiesBuyFrame
    frame.BuyDisplay.resultsLoaded=true;frame.ItemList.resultsLoaded=true
    local event=AuctionHouseFrameMixin.Event.CommoditiesQuantitySelectionChanged
    ah:TriggerEvent(event,frame.ItemList.quantitySelected)
    ah:TriggerEvent(event,frame.ItemList.quantitySelected)
end

function RecipeNode(info)
    return {data={recipeInfo=info},GetData=function(self) return self.data end}
end

function NewProfessionUI(infos)
    local frame=CreateFrame('Frame','ProfessionsFrame',UIParent);frame:SetSize(750,580)
    local page=CreateFrame('Frame',nil,frame);frame.CraftingPage=page;page:SetSize(750,540)
    page:SetPoint('TOPLEFT',0,-30)
    local list=CreateFrame('Frame',nil,page);page.RecipeList=list;list:SetSize(304,460);list:SetPoint('TOPLEFT',5,-72)
    local scroll=CreateFrame('Frame',nil,list);list.ScrollBox=scroll;scroll:SetPoint('TOPLEFT',8,-35);scroll:SetSize(276,410)
    local view={calculator=REAL_RECIPE_EXTENT}
    function view:GetElementExtentCalculator() return self.calculator end
    function view:SetElementExtentCalculator(fn) self.calculator=fn end
    function view:ClearElementExtentData() end
    function scroll:GetView() return view end
    scroll.rows={}
    function scroll:ForEachFrame(fn) for _,row in ipairs(self.rows) do fn(row,row.node) end end
    function scroll:FullUpdate()
        local y=0
        for i,row in ipairs(self.rows) do
            row:ClearAllPoints();row:SetPoint('TOPLEFT',0,-y);row:SetHeight(view.calculator(i,row.node));y=y+row:GetHeight()+1
            self:TriggerEvent(ScrollBoxListMixin.Event.OnInitializedFrame,row,row.node)
        end
    end
    for _,info in ipairs(infos) do
        local row=CreateFrame('Button',nil,scroll);row:SetSize(276,20);row.node=RecipeNode(info)
        function row:GetElementData() return self.node end
        row.Label=FP.Label(row,info.name,21,-4,220);row.SkillUps=CreateFrame('Button',nil,row)
        row.SkillUps:SetPoint('LEFT',-9,0);row.LockedIcon=CreateFrame('Button',nil,row);row.LockedIcon:SetPoint('RIGHT',0,0)
        scroll.rows[#scroll.rows+1]=row
    end
    local form=CreateFrame('Frame',nil,page);page.SchematicForm=form
    form:SetSize(360,430);form:SetPoint('TOPLEFT',list,'TOPRIGHT',2,0)
    function form:GetRecipeInfo() return self.currentRecipeInfo end
    function form:Init(info) self.currentRecipeInfo=info end
    function page:SelectRecipe(info) self.selectedRecipeID=info.recipeID;self.SchematicForm:Init(info) end
    form:Init(infos[1]);scroll:FullUpdate()
    return frame
end

TEST_COUNT=0
function test(name,fn)
    local ok,err=xpcall(fn,debug.traceback); assert(ok,name .. ': ' .. tostring(err)); TEST_COUNT=TEST_COUNT+1; print('PASS ' .. name)
end
function near(a,b) assert(type(a)=='number' and math.abs(a-b)<0.0001,tostring(a)..' ~= '..tostring(b)) end
function key(id,level,suffix) return {itemID=id,itemLevel=level or 0,itemSuffix=suffix or 0,battlePetSpeciesID=0} end
-- Existing accounting scenarios assert after the queued inbox read settles.
-- Performance tests dispatch raw events to inspect the work before each frame.
function DrainTestMailbox()
    for _=1,1000 do
        if not FP.MailboxPending() then
            if FP.refreshPending then FP.Refresh() end
            return
        end
        CLOCK=math.max(CLOCK+.016,(FP.mailCapture.due or CLOCK)+.001)
        FP.MailboxTick()
    end
    error('Mailbox did not settle')
end
function TestMailEvent(event,...)
    events.dispatch(nil,event,...);DrainTestMailbox()
end
function save(id,unit,quantity,level)
    local o=FP.NewObservation(key(id,level)); if unit then FP.AddListing(o,unit,quantity or 100) end
    FP.SaveObservation(FP.FinishObservation(o)); return o
end
function resetMarket()
    if FP.db then FP.db.settings.chainBuyConfirmations=false end
    FP.mailCapture=nil
    FP.itemDataPending=nil
    FP.recipeDisplayCache,FP.recipeCoverageCache=nil,nil
    FP.priceMaintenance=nil
    FP.lastBuySearch=nil
    FP.AccountMarket().planning = nil
    FP.sourceIndex = nil
    FP.scanner.job=nil; FP.scanner.purchaseJob=nil; FP.scanner.nextRequest=0; FP.ahOpen=true
    FP.dealBuy=nil;FP.dealBuyAttempts=nil;FP.preparedItemRequest=nil
    FP.scanner.openedAt=CLOCK-60;FP.scanner.lateFull=nil;FP.scanner.fullFailure=nil
    FP.scanner.lastAuctionActivity=nil
    ForeverProfitAccountDB.auctionScan=nil
    FP.market.quotes={}; FP.market.overrides={}; FP.market.vendors={}; FP.market.lastFullRequest=nil
    FP.market.deposits={}; FP.market.depositOverrides={}; FP.market.itemDeposits={}; FP.InvalidateDeposits()
    FP.depositCalibration=nil;FP.depositVenue=nil;FP.market.lastDepositVenue=nil;FP.market.depositModel=nil
    FP.market.depositItemKinds={}
    FP.market.saleHistory={}; FP.market.payouts={}; FP.db.sellIgnored={}; FP.listed.snapshots={}; FP.listed.checks={}; FP.listed.nextCheck=0; FP.listed.paused=false
    FP.listed.needOwned=nil;FP.listed.awaitOwned=nil;FP.listed.nextOwned=nil
    FP.listed.ownedReady=nil
    FP.market.lastFullScan=nil;FP.market.lastPartialScan=nil
    FP.market.vendorDeals=nil;FP.market.vendorDealSequence=nil;FP.vendorDealFocus=nil
    FP.market.disenchantDeals=nil;FP.market.disenchantDealSequence=nil;FP.disenchantDealFocus=nil
    FP.autoScan.attempts={};FP.autoScan.requested={};FP.autoScan.nextCheck=0;FP.autoScan.nextWarm=0
    FP.autoScan.warm=nil;FP.autoScan.paused=false;FP.autoScan.dirty=false
    FP.autoScan.shoppingDue=nil; FP.db.shoppingScanPending=nil
    FACTS={}; BAGS={}
    C_AuctionHouse={ IsThrottledMessageSystemReady=function() return true end,
        GetItemKeyInfo=function(k) return {isCommodity=k.itemLevel==0} end,
        CalculateCommodityDeposit=function() return 0 end }
end
function TestSendFullScan(start)
    local ok=(start or FP.StartFullScan)()
    if ok then CLOCK=CLOCK+1.1;FP.ScanTick() end
    return ok
end
function TestRecipes(records)
    FP.db.recipes=records;FP.recipeSession={}
    for id,r in pairs(records) do
        r.id=id;r.professionID=r.professionID or 165;r.professionName=r.professionName or 'Leatherworking';r.learned=true
        FP.recipeSession[id]=true
    end
    FP.RefreshProfessions()
end
