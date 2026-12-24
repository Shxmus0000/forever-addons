local _, O = ...
local UI = O.SuiteUI
local iconPath = "Interface\\Icons\\"
local art = {
    browse="INV_Misc_Spyglass_03", requests="INV_Scroll_03", crafting="Trade_BlackSmithing",
    new="INV_Feather_16", filter="INV_Misc_Book_09", refresh="INV_Misc_PocketWatch_01",
    claim="INV_Misc_Note_01", parcel="INV_Box_01", mail="INV_Letter_15", review="INV_Misc_Spyglass_03",
    trainer="INV_Misc_Book_11", vendor="INV_Misc_Coin_01", all="INV_Misc_Map_01",
}
for k,v in pairs(art) do art[k] = iconPath .. v end
art.previous = "Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up"
art.next = "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up"
art.remove = "Interface\\Buttons\\UI-GroupLoot-Pass-Up"
O.OrderIcons = art

function O.ItemIcon(id)
    local icon = C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)
    if not icon or icon == 0 then icon = select(10,C_Item.GetItemInfo(id)) end
    return icon
end

local function orderRecipeCost(owner, id, price)
    local recipe = owner.order and owner.order.item == id and owner.order.recipe or O.Known(id)
    if not recipe or not recipe.fixedYield or not next(recipe.mats) then return end
    local total = 0
    for material, quantity in pairs(recipe.mats) do
        local cost = price(material, quantity)
        if not cost then return end
        total = total + cost
    end
    return total / recipe.yield
end

function O.ShowItem(owner, id)
    if not id then return end
    local tip = UI.beginTooltip(owner)
    if tip then
        owner.foreverOrderAuctionCost = orderRecipeCost
        tip:SetHyperlink("item:"..id)
        tip:Show()
    end
end

function O.BindItemHover(frame)
    frame:SetScript("OnEnter",function(self) O.ShowItem(self,self.itemID) end)
    frame:SetScript("OnLeave",UI.hideTooltip)
    frame:HookScript("OnHide",UI.hideTooltip)
end

function O.SetHoverItem(frame, id)
    if frame.itemID ~= id then
        frame.itemID = id
        if GameTooltip and GameTooltip.GetOwner and GameTooltip:GetOwner() == frame and GameTooltip:IsShown() then
            if id then O.ShowItem(frame,id) else UI.hideTooltip(frame) end
        end
    end
end

local professions = {
    {"Alchemy",171,"Trade_Alchemy"}, {"Blacksmithing",164,"Trade_BlackSmithing"},
    {"Cooking",185,"INV_Misc_Food_15"}, {"Enchanting",333,"Trade_Engraving"},
    {"Engineering",202,"Trade_Engineering"}, {"First Aid",129,"Spell_Holy_SealOfSacrifice"},
    {"Fishing",356,"Trade_Fishing"}, {"Herbalism",182,"Trade_Herbalism"},
    {"Leatherworking",165,"Trade_LeatherWorking"}, {"Mining",186,"Trade_Mining"},
    {"Skinning",393,"INV_Misc_Pelt_Wolf_01"}, {"Tailoring",197,"Trade_Tailoring"},
}
O.professions=professions

function O.OrderButton(parent,text,x,y,width,click,icon)
    local b = CreateFrame("Button",nil,parent,"UIPanelButtonTemplate")
    b:SetPoint("TOPLEFT",x,y); b:SetSize(width,24); b:SetText(text); b:SetScript("OnClick",click)
    if icon then
        b.menuIcon = UI.icon(b,icon,16,6,-4)
        local caption = b:GetFontString()
        caption:ClearAllPoints(); caption:SetPoint("RIGHT",b,"RIGHT",-5,0)
        caption:SetWidth(width-30); caption:SetJustifyH("CENTER"); caption:SetWordWrap(false)
    end
    return b
end

local function label(parent,text,x,y,width,font)
    local f = parent:CreateFontString(nil,"OVERLAY",font or "GameFontNormalSmall")
    f:SetPoint("TOPLEFT",x,y); f:SetWidth(width); f:SetJustifyH("LEFT"); f:SetText(text)
    return f
end
local function edit(parent,name,x,y,w)
    local e = CreateFrame("EditBox",name,parent,"InputBoxTemplate")
    e:SetPoint("TOPLEFT",x,y); e:SetSize(w,23); e:SetAutoFocus(false)
    e:SetScript("OnEscapePressed",e.ClearFocus); e:SetScript("OnEnterPressed",e.ClearFocus)
    return e
end
local function section(parent,x,y,w,h)
    local f = CreateFrame("Frame",nil,parent)
    f:SetPoint("TOPLEFT",x,y); f:SetSize(w,h)
    return f
end

local function sourceText(tags)
    local names = {}
    if tags:find("P") then names[#names+1] = "Profession training"
    elseif tags:find("T") then names[#names+1] = "Trainer"
    elseif tags:find("t") then names[#names+1] = "Trainer (Classic record)" end
    if tags:find("V") then names[#names+1] = "Vendor"
    elseif tags:find("v") then names[#names+1] = "Vendor (Classic record)" end
    if tags:find("Q") then names[#names+1] = "Quest" end
    if tags:find("D") then names[#names+1] = "Drop" end
    if #names == 0 then
        return tags == "L" and "Learned recipe" or tags:find("I") and "Recipe item" or "Source unlisted"
    end
    return table.concat(names," / ")
end

local function catalogue(profession)
    local list, indexed = {}, {}
    for _,row in ipairs(O.Catalog[profession[1]]) do
        list[#list+1],indexed[row[1]] = row,true
    end
    for _,recipe in pairs(O.db.recipes) do
        if recipe.profession == profession[2] and not indexed[recipe.item] then
            local info = O.Item(recipe.item)
            if info then
                list[#list+1] = {recipe.item,info.name,"L"}
                indexed[recipe.item] = true
            end
        end
    end
    table.sort(list,function(a,b)
        if a[2] == b[2] then return a[1] < b[1] end
        return a[2]:lower() < b[2]:lower()
    end)
    return list
end

function O.CreateRequestPicker(parent, back, posted)
    local root = section(parent,12,-74,664,410)
    local chooser = section(root,0,0,664,188)
    local browser = section(root,0,0,664,188)
    local draft, draftPage, resultPage = {},1,1
    local profession, items, filter = nil,{},1
    local offering, requestDraft, offerDraft = false,draft,{}
    local need,options={},{}
    local results, fields, filters = {},{},{}
    local drawDraft, drawResults, choose
    local function pageSize() return offering and 2 or 3 end
    local function deliveryFee(line)
        if not line.paidDelivery then return 0 end
        return O.Integer(O.CoinValue(line.feeText or "",2),1,100000000)
    end
    local notice = label(root,"",4,-373,650,"GameFontNormal")
    local function status(msg) notice:SetText(msg or "") end

    label(chooser,"Choose a profession",4,-4,650,"GameFontNormalLarge")
    for i,p in ipairs(professions) do
        O.OrderButton(chooser,p[1],(i-1)%3*222,-34-math.floor((i-1)/3)*34,214,
            function() choose(p) end,iconPath..p[3])
    end
    label(browser,"Change profession",4,0,145)
    label(browser,"Search items",163,0,215)
    label(browser,"Recipe source",394,0,242)
    local professionButton = O.OrderButton(browser,"",0,-16,148,function()
        browser:Hide(); chooser:Show(); status()
    end,art.crafting)
    local search = edit(browser,"ForeverCraftOrdersSearch",165,-16,211)
    for i,name in ipairs({"All","Trainer","Vendor"}) do
        filters[i] = O.OrderButton(browser,name,385+(i-1)*93,-16,91,function()
            filter,resultPage = i,1; drawResults()
        end,art[({"all","trainer","vendor"})[i]])
    end
    local empty = label(browser,"",8,-63,645,"GameFontHighlight")
    local function selectItem(entry, seed)
        local index
        for i,line in ipairs(draft) do
            local source=seed and seed.offer
            local sameOffer=(not line.offer and not source) or (line.offer and source and line.offer.key==source.key)
            if line.item==entry[1] and sameOffer and
                (not seed or (tonumber(line.qty)==seed.qty and O.GoldValue(line.gold)==seed.cod and line.spell==seed.spell)) then
                if source then line.offer=source end
                index=i; break
            end
        end
        if not index then
            if #draft >= 24 then status("Select up to 24 items at a time."); return end
            index = #draft+1
            draft[index] = {item=entry[1], name=entry[2], qty=tostring(seed and seed.qty or 1),
                gold=O.GoldInput(seed and seed.cod or 0),offer=seed and seed.offer,spell=seed and seed.spell,
                profession=profession and profession[2]}
            O.Item(entry[1]) -- Request the native item data before posting.
        end
        search:ClearFocus()
        draftPage = math.ceil(index/pageSize())
        drawDraft(); drawResults(); status()
        if not draft[index].offer then fields[(index-1)%pageSize()+1].qty:SetFocus() end
        return true
    end
    for i=1,4 do
        local y = -46-(i-1)*26
        local result = O.OrderButton(browser,"",0,y,414,function(self) selectItem(self.entry) end,art.new)
        result:GetFontString():SetJustifyH("LEFT")
        O.BindItemHover(result)
        result.source = label(browser,"",425,y-5,237)
        results[i] = result
    end
    local previous = O.OrderButton(browser,"Previous",0,-155,96,function() resultPage=resultPage-1; drawResults() end,art.previous)
    local following = O.OrderButton(browser,"Next",104,-155,84,function() resultPage=resultPage+1; drawResults() end,art.next)
    local count = label(browser,"",204,-162,210)
    local needButton
    needButton = O.OrderButton(browser,"Shop by need",418,-155,238,function(self)
        MenuUtil.CreateContextMenu(self,function(_,menu)
            local function facet(key,title,values,format)
                O.MenuChoices(menu,title,values,need[key],function(v) need[key]=v; resultPage=1; drawResults() end,format)
            end
            facet("category","Recipe category",options.category)
            facet("kind","Crafted item type",options.kind)
            facet("slot","Equipment slot",options.slot)
            facet("minBag","Bag capacity",options.minBag,function(v) return "At least "..v.." slots" end)
            local levels={}
            for level=1,60 do levels[level]=level end
            facet("maxLevel","Usable at level",levels)
            menu:CreateButton("Clear needs",function() need={}; resultPage=1; drawResults() end)
            if not offering and ForeverProfessionBrowserOrdersAPI then
                menu:CreateButton("More filters in Profession Browser",function()
                    if ForeverProfessionBrowserOrdersAPI.Browse(profession[1],need,search:GetText()) then parent:Hide() end
                end)
            end
        end)
    end,art.filter)
    drawResults = function()
        if not profession then return end
        local query = (search:GetText() or ""):lower():match("^%s*(.-)%s*$")
        local matches = {}
        for _,e in ipairs(items) do
            if (filter == 1 or e[3]:find(filter == 2 and "[TtP]" or "[Vv]")) and e[2]:lower():find(query,1,true)
                and O.MatchesNeed(e[1],profession[2],need) then
                matches[#matches+1] = e
            end
        end
        local pages = math.max(1,math.ceil(#matches/4))
        resultPage = math.max(1,math.min(resultPage,pages))
        for i,b in ipairs(results) do
            local e = matches[(resultPage-1)*4+i]
            O.SetHoverItem(b,e and e[1])
            b.entry = e; b:SetShown(e ~= nil); b.source:SetShown(e ~= nil)
            if e then
                local cap=(O.needFacts[e[1]] or {}).bagSlots
                b:SetText(e[2]); b.source:SetText((cap and (cap.." slots · ") or "")..sourceText(e[3]))
                local texture = O.ItemIcon(e[1])
                b.menuIcon:SetTexture(texture and texture~=0 and texture or iconPath..profession[3])
                local selected = false
                for _,line in ipairs(draft) do if line.item == e[1] then selected=true; break end end
                UI.selectButton(b,selected)
            end
        end
        for i,b in ipairs(filters) do UI.selectButton(b,i==filter) end
        previous:SetEnabled(resultPage>1); following:SetEnabled(resultPage<pages)
        count:SetText(string.format("%d items   ·   Page %d of %d",#matches,resultPage,pages))
        needButton:SetText(next(need) and "Shop by need (filtered)" or "Shop by need")
        empty:SetText(#matches == 0 and (offering and #items==0 and "Open your own profession to record the recipes you can offer."
            or "No matching items. Try another name or filter.") or "")
    end
    search:SetScript("OnTextChanged",function() resultPage=1; drawResults() end)
    choose = function(p)
        profession, items, filter, resultPage = p,catalogue(p),1,1
        need,options={},O.NeedOptions(p)
        if offering then
            local known={}
            for _,e in ipairs(items) do if O.Known(e[1]) then known[#known+1]=e end end
            items=known
        end
        professionButton:SetText(p[1]); professionButton.menuIcon:SetTexture(iconPath..p[3])
        chooser:Hide(); browser:Show(); search:SetText(""); drawResults(); search:SetFocus(); status()
    end

    UI.region(root,0,-190,664,151,"inset")
    local heading = label(root,"",7,-197,290,"GameFontNormal")
    label(root,"Quantity",326,-198,70)
    local priceHeading=label(root,"Total COD (gold)",411,-198,125)
    local shield=section(root,0,0,664,409)
    shield:SetFrameLevel(root:GetFrameLevel()+11); shield:EnableMouse(true); shield:Hide()
    local quote=CreateFrame("Frame",nil,root,"BackdropTemplate")
    quote:SetPoint("TOPLEFT",27,-182); quote:SetSize(610,150); quote:EnableMouse(true)
    quote:SetFrameLevel(root:GetFrameLevel()+12); UI.surface(quote); quote:Hide()
    quote:SetScript("OnShow",function() shield:Show() end)
    quote:SetScript("OnHide",function() shield:Hide() end)
    local quoteTitle=label(quote,"",12,-11,580,"GameFontNormal")
    label(quote,"Tip (gold)",13,-41,92)
    local tip=edit(quote,"ForeverCraftOrdersTip",111,-36,93)
    local sum=label(quote,"",13,-73,583,"GameFontHighlight")
    local function pricePreview()
        local line=quote.line
        local amount=O.GoldValue(tip:GetText())
        local cost=line and O.OrderCost(line.item,line.qty,line.spell,line.profession)
        if not cost then sum:SetText("A complete material quote for this quantity is unavailable."); return end
        if not O.Integer(amount,0,100000000-cost) then sum:SetText("Enter a tip that keeps the total at or below 10,000 gold."); return end
        sum:SetText(O.Money(cost).." estimated materials + "..O.Money(amount).." tip = "..O.Money(cost+amount)
            ..(offering and " craft price before delivery" or " total COD"))
        return cost+amount
    end
    tip:SetScript("OnTextChanged",pricePreview)
    if ForeverProfitPlansAPI and ForeverProfitPlansAPI.RegisterPriceListener then
        ForeverProfitPlansAPI.RegisterPriceListener(function()
            if quote:IsVisible() then pricePreview() end
        end)
    end
    O.OrderButton(quote,"Use total",12,-111,141,function()
        local before=sum:GetText()
        local total=pricePreview()
        if not total or before~=sum:GetText() then return end
        quote.line.gold=O.GoldInput(total); quote:Hide(); drawDraft()
    end,art.vendor)
    O.OrderButton(quote,"Back",162,-111,93,function() quote:Hide() end,art.previous)
    root:SetScript("OnHide",function() quote:Hide() end)
    local function updateDelivery(row)
        local line=row.gold.line
        if not line or not offering then return end
        local fee,base=deliveryFee(line),O.GoldValue(line.gold)
        local summary
        if not fee then summary="Enter a delivery fee greater than zero."
        elseif not O.Integer(base,0,100000000-fee) then summary="Enter a price within the 10,000g total limit."
        else summary=O.OfferPrice(base+fee,fee) end
        row.total:SetText(summary)
    end
    local function bindField(box,key,row)
        box:SetScript("OnTextChanged",function(self)
            if self.line then
                self.line[key] = self:GetText()
                if row then updateDelivery(row) end
            end
        end)
    end
    for i=1,3 do
        local row = section(root,5,-216-(i-1)*27,650,25)
        row.itemHover = section(row,0,0,194,24)
        row.itemHover:EnableMouse(true)
        O.BindItemHover(row.itemHover)
        row.title = label(row.itemHover,"",1,-4,192,"GameFontHighlight")
        row.title:SetWordWrap(false)
        row.price = O.OrderButton(row,"Materials + tip",197,0,124,function()
            quote.line=row.qty.line; quoteTitle:SetText("Price "..quote.line.qty.." × "..quote.line.name)
            tip:SetText("0"); pricePreview(); quote:Show(); tip:SetFocus()
        end,art.vendor)
        row.terms=label(row,"",197,-5,124)
        row.qty = edit(row,"ForeverCraftOrdersQuantity"..i,325,0,59)
        row.gold = edit(row,"ForeverCraftOrdersGold"..i,411,0,95)
        bindField(row.qty,"qty"); bindField(row.gold,"gold",row)
        row.qty:SetScript("OnTabPressed",function() row.gold:SetFocus() end)
        O.OrderButton(row,"Remove",542,0,103,function()
            table.remove(draft,(draftPage-1)*pageSize()+i); drawDraft(); drawResults(); status()
        end,art.remove)
        row.delivery=section(row,0,-24,650,24)
        row.mode=O.OrderButton(row.delivery,"Free delivery",0,0,145,function(self)
            MenuUtil.CreateContextMenu(self,function(_,menu)
                local line=row.gold.line
                menu:CreateRadio("Free delivery",function() return not line.paidDelivery end,function()
                    line.paidDelivery=false; drawDraft()
                end)
                menu:CreateRadio("Paid delivery",function() return line.paidDelivery end,function()
                    line.paidDelivery=true; drawDraft(); row.fee:SetFocus()
                end)
            end)
        end,art.mail)
        row.feeLabel=label(row.delivery,"Fee (silver)",154,-5,63)
        row.fee=edit(row.delivery,"ForeverCraftOrdersDeliveryFee"..i,222,0,69)
        row.total=label(row.delivery,"",305,-5,344)
        bindField(row.fee,"feeText",row)
        fields[i] = row
    end
    local draftEmpty = label(root,"Select an item above to set its quantity and total COD.",8,-234,645,"GameFontHighlight")
    local draftPrev = O.OrderButton(root,"Previous",4,-316,96,function() draftPage=draftPage-1; drawDraft() end,art.previous)
    local draftNext = O.OrderButton(root,"Next",108,-316,84,function() draftPage=draftPage+1; drawDraft() end,art.next)
    local draftCount = label(root,"",204,-322,450)
    local returnButton=O.OrderButton(root,"Back to requests",0,-345,157,back,art.previous)
    local post = O.OrderButton(root,"Post request",477,-345,185,function()
        local lines = {}
        for _,line in ipairs(draft) do
            local fee=offering and deliveryFee(line)
            if offering and not fee then status(line.name.." — enter a positive fee in silver, with up to two decimal places."); return end
            lines[#lines+1] = {item=line.item, name=line.name, qty=line.qty, cod=O.GoldValue(line.gold),offer=line.offer,deliveryFee=fee}
        end
        local orders,err = (offering and O.PostOffers or O.PostRequests)(lines)
        if not orders then status(err); return end
        draft,draftPage,profession,items = {},1,nil,{}
        if offering then offerDraft=draft else requestDraft=draft end
        browser:Hide(); chooser:Show(); drawDraft(); status()
        posted(orders,offering)
    end,art.mail)
    drawDraft = function()
        local size=pageSize()
        local pages = math.max(1,math.ceil(#draft/size))
        draftPage = math.max(1,math.min(draftPage,pages))
        heading:SetText("Selected items ("..#draft..")")
        priceHeading:SetText(offering and "Craft price (gold)" or "Total COD (gold)")
        for i,row in ipairs(fields) do
            local line = i<=size and draft[(draftPage-1)*size+i] or nil
            row:ClearAllPoints(); row:SetPoint("TOPLEFT",5,-216-(i-1)*(offering and 50 or 27))
            row:SetHeight(offering and 48 or 25)
            O.SetHoverItem(row.itemHover,line and line.item)
            row:SetShown(line ~= nil)
            row.qty.line,row.gold.line,row.fee.line = line,line,line
            if line then
                row.title:SetText(UI.iconText(O.ItemIcon(line.item),line.name)..(line.offer and (" · "..line.offer.owner) or ""))
                row.qty:SetEnabled(not line.offer); row.gold:SetEnabled(not line.offer)
                row.price:SetShown(not line.offer and ForeverProfitPlansAPI and ForeverProfitPlansAPI.MaterialCost~=nil)
                row.terms:SetShown(line.offer~=nil)
                if line.offer then row.terms:SetText(O.DeliveryLabel(line.offer.deliveryFee)) end
                row.delivery:SetShown(offering)
                if offering then
                    row.mode:SetText(line.paidDelivery and "Paid delivery" or "Free delivery")
                    row.fee:SetShown(not not line.paidDelivery); row.feeLabel:SetShown(not not line.paidDelivery)
                    row.fee:SetText(line.feeText or "")
                    updateDelivery(row)
                end
                row.qty:SetText(line.qty); row.gold:SetText(line.gold)
            end
        end
        draftPrev:SetShown(pages>1); draftNext:SetShown(pages>1)
        draftPrev:SetEnabled(draftPage>1); draftNext:SetEnabled(draftPage<pages)
        draftCount:SetText(pages>1 and ("Selected page "..draftPage.." of "..pages)
            or offering and "Delivery applies once per parcel." or "One request per item. Enter 0 gold for a free order.")
        draftEmpty:SetShown(#draft==0)
        local noun=offering and "offer" or "request"
        post:SetText(#draft>1 and ("Post "..#draft.." "..noun.."s") or ("Post "..noun)); post:SetEnabled(#draft>0)
    end
    function root:SetMode(isOffer)
        if offering ~= isOffer then
            offering,profession,items,draftPage=isOffer,nil,{},1
            draft=isOffer and offerDraft or requestDraft
            browser:Hide(); chooser:Show(); status()
        end
        returnButton:SetText(offering and "Back to offers" or "Back to requests")
        drawDraft()
    end
    function root:AddItem(item,qty,cod,offer,spell,preferred)
        local entry,prof=O.Entry(item,preferred)
        if not entry then entry={item,O.ItemName(item),"L"} end
        for _,p in ipairs(professions) do if p[1]==prof then choose(p); break end end
        local ok=selectItem(entry,{qty=qty,cod=cod,offer=offer,spell=spell})
        if ok and offer then status(("Request from %s · %d × %s · %s"):format(offer.owner,qty,entry[2],O.OfferPrice(cod,offer.deliveryFee))) end
        return ok
    end
    browser:Hide(); drawDraft()
    return root
end
