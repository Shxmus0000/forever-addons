local originalCursor,originalClear=GetCursorInfo,ClearCursor
local originalTooltip=C_TooltipInfo

function WishlistFixture()
    if FP.frame then FP.frame:Hide() end
    SellingFixture(); FP.db.wishlist={}; FP.cancelBatch=nil; C_TooltipInfo=nil
    FP.db.settings.autoRecipeScan=false; FP.db.settings.workflowVisible=false
    NewAH(); FP.ahAttached=nil; FP.AttachAuctionUI()
    FP.Navigate('wishlist',nil,true)
    local f=FP.wishlistFrame; f.message=nil; f.search:SetText(''); f.page=1; FP.RefreshWishlistUI()
    return f
end

local function has(text,part)
    assert(TextOnly(text):find(part,1,true),part..' missing from '..TextOnly(text))
end

test('wishlist is per character and survives saved-variable initialization',function()
    WishlistFixture(); assert(FP.SaveWishlistItem(key(100,20),3))
    local saved=FP.db.wishlist; FP.Init(); assert(FP.db.wishlist==saved); near(FP.WishlistEntry(key(100,20)).quantity,3)
    FP.db.wishlist={}; near(#FP.WishlistRows(),0); FP.db.wishlist=saved; near(#FP.WishlistRows(),1)
end)

test('wishlist saving updates desired quantity without duplicating or mutating the original key',function()
    WishlistFixture(); local k=key(100,20); assert(FP.SaveWishlistItem(k,3)); k.itemSuffix=7
    assert(FP.WishlistEntry(key(100,20)) and not FP.WishlistEntry(k))
    assert(FP.SaveWishlistItem(key(100,20),5)); near(#FP.WishlistRows(),1); near(FP.WishlistEntry(key(100,20)).quantity,5)
end)

test('wishlist keeps random suffixes and pet species as separate exact identities',function()
    WishlistFixture()
    for _,k in ipairs({key(100,20),key(100,20,7),key(100,20,-9),{itemID=82800,itemLevel=1,itemSuffix=0,battlePetSpeciesID=42}}) do
        assert(FP.SaveWishlistItem(k,1)); assert(FP.WishlistEntry(k))
    end
    near(#FP.WishlistRows(),4)
end)

test('invalid wishlist quantities and item keys are rejected without changing saved entries',function()
    WishlistFixture(); assert(FP.SaveWishlistItem(key(100,20),2))
    for _,q in ipairs({0,-1,201,1.5,'abc',math.huge}) do assert(not FP.SaveWishlistItem(key(100,20),q)) end
    for _,k in ipairs({{}, {itemID=0}, {itemID=1.5}, {itemID=100,itemSuffix='wrong'}, {itemID=100,itemLevel=-1}}) do
        assert(not FP.SaveWishlistItem(k,1))
    end
    near(#FP.WishlistRows(),1); near(FP.WishlistEntry(key(100,20)).quantity,2)
    FP.db.wishlist.broken={key={itemID=1,itemLevel='wrong'},quantity=1}; near(#FP.WishlistRows(),1)
end)

test('wishlist limit still permits editing existing entries',function()
    WishlistFixture(); FP.frame:Hide()
    for id=1000,1199 do local k=key(id); FP.db.wishlist[FP.KeyString(k)]={key=k,quantity=1} end
    assert(not FP.SaveWishlistItem(key(1200),1)); assert(FP.SaveWishlistItem(key(1000),7)); near(#FP.WishlistRows(),200)
end)

test('wishlist accepts numeric IDs and item links while waiting for missing metadata',function()
    WishlistFixture(); assert(FP.WishlistInput('101','5'))
    assert(FP.WishlistInput('|cff1eff00|Hitem:100:0:0:0:0:0:7|h[Crafted Belt]|h|r',2))
    assert(FP.WishlistEntry(key(100,20,7))); assert(not FP.WishlistInput('Light Leather',1))
    FACTS[999]={loading=true}; local ok,message=FP.WishlistInput('999',1)
    assert(not ok); has(message,'loading'); near(#FP.WishlistRows(),2)
end)

test('wishlist drag and Add controls store a linked item without purchasing anything',function()
    local f=WishlistFixture(); local cleared=0
    GetCursorInfo=function() return 'item',100,'item:100:0:0:0:0:0:7' end
    ClearCursor=function() cleared=cleared+1 end
    f.input:GetScript('OnReceiveDrag')(); near(cleared,1); f.quantity:SetText('4'); Click(f.add)
    near(FP.WishlistEntry(key(100,20,7)).quantity,4); assert(f.input:GetText()=='')
    assert(not FP.dealBuy and not FP.scanner.job)
end)

test('wishlist search paging and removal keep one pooled row per visible saved item',function()
    local f=WishlistFixture()
    for id=1000,1008 do FACTS[id]={name='Saved '..id}; assert(FP.SaveWishlistItem(key(id),1)) end
    local frames=#FRAMES; near(#f.rows,7); has(f.pages:GetText(),'page 1 of 2'); Click(f.next)
    assert(f.rows[2]:IsShown() and not f.rows[3]:IsShown()); Click(f.rows[2].remove); near(#FP.WishlistRows(),8)
    f.search:SetText('1000'); f.search:GetScript('OnTextChanged')(); has(f.rows[1].name:GetText(),'Saved 1000')
    assert(not f.rows[2]:IsShown()); Click(f.rows[1].remove); assert(f.empty:IsShown()); near(#FRAMES,frames)
end)

test('wishlist page changes discard unsaved quantities instead of applying them to another item',function()
    local f=WishlistFixture()
    for id=1000,1007 do FACTS[id]={name='Saved '..id}; FP.SaveWishlistItem(key(id),1) end
    f.rows[1].quantity:SetFocus(); f.rows[1].quantity:SetText('99'); Click(f.next)
    assert(f.rows[1].quantity:GetText()=='1' and not f.rows[1].quantity:HasFocus())
    near(f.rows[1].data.entry.key.itemID,1007); near(FP.WishlistEntry(key(1007)).quantity,1)
end)

test('wishlist Add reveals the saved item even with an unrelated search active',function()
    local f=WishlistFixture(); f.search:SetText('missing'); f.search:GetScript('OnTextChanged')()
    f.input:SetText('101'); f.quantity:SetText('2'); Click(f.add)
    assert(f.search:GetText()=='' and f.rows[1]:IsShown()); near(f.rows[1].data.entry.key.itemID,101)
end)

test('wishlist totals price the requested depth and flag old or insufficient supply',function()
    local f=WishlistFixture(); local o=FP.NewObservation(key(101))
    FP.AddListing(o,100,2); FP.AddListing(o,200,3); FP.SaveObservation(FP.FinishObservation(o))
    FP.SaveWishlistItem(key(101),4); has(f.rows[1].unit:GetText(),'1s 0c'); has(f.rows[1].total:GetText(),'6s 0c')
    FP.SaveWishlistItem(key(101),6); has(f.rows[1].total:GetText(),'--'); has(f.rows[1].status:GetText(),'Not enough')
    FP.SaveWishlistItem(key(101),4); FP.market.quotes[FP.KeyString(key(101))].at=NOW-FP.db.settings.maxAge-1
    FP.RefreshWishlistUI(); has(f.rows[1].status:GetText(),'Old'); assert(f.rows[1].unit:GetText():find('|cfff0bd70',1,true))
end)

test('wishlist does not substitute a different variant quote or manual-only price',function()
    local f=WishlistFixture(); FP.SaveWishlistItem(key(100,20,7),1)
    FP.market.overrides[100]={unit=1,at=NOW}; FP.RefreshWishlistUI()
    has(f.rows[1].unit:GetText(),'--'); has(f.rows[1].status:GetText(),'No scanned buyout')
    save(100,500,2,20); FP.RefreshWishlistUI(); has(f.rows[1].unit:GetText(),'--')
end)

test('wishlist quantity changes save on Enter and invalid changes cannot start Find',function()
    local f=WishlistFixture(); FP.SaveWishlistItem(key(101),3); local row=f.rows[1]
    row.quantity:SetText('5'); row.quantity:SetFocus(); FP.RefreshWishlistUI(); assert(row.quantity:GetText()=='5')
    row.quantity:GetScript('OnEnterPressed')(row.quantity); near(FP.WishlistEntry(key(101)).quantity,5)
    row.quantity:SetText('0'); Click(row.find); assert(not AuctionHouseFrame.selection)
    row.quantity:SetText('7'); Click(row.find)
    near(AuctionHouseFrame.CommoditiesBuyFrame.BuyDisplay:GetQuantitySelected(),7)
    assert(not FP.frame:IsShown()); near(FP.WishlistEntry(key(101)).quantity,7)
end)

test('wishlist Find preserves individual-auction identity and sets buy-helper quantity',function()
    local f=WishlistFixture(); local k=key(100,20,7); FP.SaveWishlistItem(k,4); Click(f.rows[1].find)
    assert(FP.KeyString(AuctionHouseFrame.selection.itemKey)==FP.KeyString(k))
    assert(AuctionHouseFrame.ItemBuyFrame.ForeverProfitActions.quantity:GetText()=='4')
end)

test('wishlist Find follows the clicked item if loading names reorder the saved rows',function()
    local f=WishlistFixture(); FP.SaveWishlistItem(key(100,20),2); FP.SaveWishlistItem(key(101),5)
    near(f.rows[1].data.entry.key.itemID,100)
    FACTS[100].name='Z newly loaded name'; Click(f.rows[1].find)
    near(AuctionHouseFrame.selection.itemKey.itemID,100)
    assert(AuctionHouseFrame.ItemBuyFrame.ForeverProfitActions.quantity:GetText()=='2')
end)

test('native wishlist star saves individual items and opens existing entries without resetting quantity',function()
    WishlistFixture(); FP.frame:Hide(); AuctionHouseFrame:SelectBrowseResult({itemKey=key(100,20,7),minPrice=400})
    local c=AuctionHouseFrame.ItemBuyFrame.ForeverProfitActions; c.quantity:SetText('4'); Click(c.wishlist)
    near(FP.WishlistEntry(key(100,20,7)).quantity,4); assert(FP.frame.section=='wishlist')
    FP.frame:Hide(); c.quantity:SetText('1'); Click(c.wishlist); near(FP.WishlistEntry(key(100,20,7)).quantity,4)
    near(#AuctionHouseFrame.Tabs,9); assert(c.wishlist.icon.atlas=='auctionhouse-icon-favorite')
end)

test('native commodity wishlist star copies the chosen quantity and remains usable during scans',function()
    WishlistFixture(); FP.frame:Hide(); AuctionHouseFrame:SelectBrowseResult({itemKey=key(101),minPrice=40})
    AuctionHouseFrame:TriggerEvent(AuctionHouseFrameMixin.Event.CommoditiesQuantitySelectionChanged,12)
    local job={kind='full',phase='waiting',started=GetTime(),done=0,total=100}; FP.scanner.job=job
    FP.RefreshAuctionBuyControls(); local c=AuctionHouseFrame.CommoditiesBuyFrame.ForeverProfitActions
    assert(not c.scan.enabled and c.wishlist.enabled); Click(c.wishlist)
    near(FP.WishlistEntry(key(101)).quantity,12); assert(FP.scanner.job==job)
    FP.scanner.job=nil
end)

test('wishlist scans only saved exact keys and reuses the normal scanner',function()
    WishlistFixture(); FP.SaveWishlistItem(key(100,20,7),1); FP.SaveWishlistItem(key(101),3)
    assert(FP.ScanWishlist()); local job=FP.scanner.job; near(#job.targets,2); assert(job.purpose=='wishlist')
    local found={}; for _,target in ipairs(job.targets) do found[FP.KeyString(target.key)]=true end
    assert(found[FP.KeyString(key(100,20,7))] and found[FP.KeyString(key(101))]); assert(not FP.ScanWishlist())
    FP.CancelScan(); FP.ahOpen=false; assert(not FP.ScanWishlist())
end)

test('wishlist is usable away from the AH and hidden views do no price work',function()
    local f=WishlistFixture(); FP.ahOpen=false; FP.SaveWishlistItem(key(101),1)
    assert(not f.scan.enabled and not f.rows[1].find.enabled); FP.frame:Hide()
    local price=FP.GetAuctionPrice; FP.GetAuctionPrice=function() error('hidden wishlist repriced') end
    FP.RefreshWishlistUI(); FP.GetAuctionPrice=price
    SlashCmdList.FOREVERPROFIT('wishlist'); assert(FP.frame:IsShown() and FP.frame.section=='wishlist')
end)

test('wishlist listing stars fit in the existing strip and controls attach only once',function()
    WishlistFixture(); local frames=#FRAMES; FP.AttachAuctionBuyControls(); near(#FRAMES,frames)
    local c=AuctionHouseFrame.ItemBuyFrame.ForeverProfitActions
    local _,x=c.buy:GetPoint(1); local _,starX=c.wishlist:GetPoint(1)
    assert(starX>=x+c.buy:GetWidth()+8); assert(starX+c.wishlist:GetWidth()<=c:GetWidth())
    assert(127+c:GetWidth()<450)
end)

GetCursorInfo,ClearCursor=originalCursor,originalClear; C_TooltipInfo=originalTooltip
FP.db.wishlist={}; FP.scanner.job=nil; if FP.frame then FP.frame:Hide() end
