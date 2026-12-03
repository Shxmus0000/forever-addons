local _, FP = ...
local limit = 200

local function records()
    if type(FP.db.wishlist) ~= "table" then FP.db.wishlist = {} end
    return FP.db.wishlist
end

local function validKey(key)
    if type(key) ~= "table" or not FP.Positive(key.itemID) then return end
    local copy = {}
    for _, field in ipairs({"itemID", "itemLevel", "itemSuffix", "battlePetSpeciesID"}) do
        local n = key[field] or 0
        if not FP.Finite(n) or n ~= math.floor(n) or math.abs(n) > 2147483647 or (field ~= "itemSuffix" and n < 0) then return end
        copy[field] = n
    end
    return copy
end

local function validRecord(identity, entry)
    return type(entry) == "table" and validKey(entry.key) and FP.KeyString(entry.key) == identity and
        FP.Finite(entry.quantity) and FP.DealBuyQuantity(entry.quantity) ~= nil
end

function FP.WishlistEntry(key)
    local identity = FP.KeyString(key)
    local entry = identity and records()[identity]
    return identity and validRecord(identity, entry) and entry or nil
end

-- Re-saving sets the desired quantity; it never silently adds duplicates.
function FP.SaveWishlistItem(key, quantity, link)
    key, quantity = validKey(key), FP.DealBuyQuantity(quantity)
    if not key or not quantity then return false, "Choose an item and enter a whole quantity from 1 to 200." end
    local db, identity = records(), FP.KeyString(key)
    local old, count = db[identity], 0
    for id, entry in pairs(db) do if validRecord(id, entry) then count = count + 1 end end
    if not validRecord(identity, old) and count >= limit then return false, "Wishlist full (200 items). Remove an item first." end
    old = validRecord(identity, old) and old or nil
    local facts = FP.ItemFacts(key.itemID)
    -- Never substitute a base-item hyperlink for a random variant/pet.
    if type(link) ~= "string" or FP.KeyString(FP.ItemKey(key.itemID, link)) ~= identity then link = nil end
    db[identity] = {key = key, quantity = quantity, link = link or (type(old) == "table" and old.link or nil),
        name = facts.name or (old and old.name), addedAt = old and old.addedAt or time(), updatedAt = time()}
    FP.Refresh()
    return true, identity
end

function FP.RemoveWishlistItem(identity)
    if not records()[identity] then return false end
    records()[identity] = nil; FP.Refresh(); return true
end

function FP.WishlistInput(text, quantity)
    text = type(text) == "string" and text:match("^%s*(.-)%s*$") or ""
    local id = tonumber(text:match("item:(%d+)")) or tonumber(text:match("^(%d+)$"))
    if not FP.Positive(id) then return false, "Paste an item link or item ID, or drag an item into the box." end
    local link = text:find("item:", 1, true) and text or nil
    local key = FP.ItemKey(id, link)
    if not key then
        FP.Call(C_Item and C_Item.RequestLoadItemDataByID, id)
        return false, "Item data is loading. Try Add again in a moment."
    end
    return FP.SaveWishlistItem(key, quantity, link)
end

function FP.WishlistRows(search)
    local rows = {}
    search = string.lower(search or "")
    for identity, entry in pairs(records()) do
        if validRecord(identity, entry) then
            local facts = FP.ItemFacts(entry.key.itemID)
            local name = facts.name or (type(entry.name) == "string" and entry.name) or ("Item " .. entry.key.itemID)
            if search == "" or name:lower():find(search, 1, true) then
                rows[#rows + 1] = {identity = identity, entry = entry, name = name}
            end
        end
    end
    table.sort(rows, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.identity < b.identity
    end)
    return rows
end

function FP.ScanWishlist()
    if not FP.ahOpen or FP.scanner.job or FP.FullScanActive() then return false end
    local targets = {}
    for _, row in ipairs(FP.WishlistRows()) do
        targets[#targets + 1] = {itemID = row.entry.key.itemID, key = FP.Copy(row.entry.key), link = row.entry.link}
    end
    if #targets == 0 then return false end
    return FP.StartTargetScan("wishlist", nil, {targets = targets, purpose = "wishlist"})
end

local function reveal(identity)
    local f = FP.wishlistFrame
    if not f then return end
    f.search:SetText(""); f.page = 1; f.selected = identity
    for index, row in ipairs(FP.WishlistRows()) do
        if row.identity == identity then f.page = math.ceil(index / 7); break end
    end
    f.message = "Saved for later. Select Find on AH when you are ready."
    FP.RefreshWishlistUI()
end

function FP.SaveViewedWishlistItem(frame)
    local key, commodity = FP.ViewedAuctionItem(frame)
    if not key then return false end
    if not FP.WishlistEntry(key) then
        local controls, display = frame.ForeverProfitActions, frame.BuyDisplay
        local quantity = commodity and display and display.GetQuantitySelected and display:GetQuantitySelected() or
            controls and controls.quantity and tonumber(controls.quantity:GetText()) or 1
        quantity = math.max(1, math.min(200, math.floor(tonumber(quantity) or 1)))
        local ok, reason = FP.SaveWishlistItem(key, quantity)
        if not ok then FP.Say(reason); return false end
    end
    local opened = FP.Navigate("wishlist", nil, true)
    if opened then reveal(FP.KeyString(key)) end
    return opened
end

local function showItem(row)
    local key = row.data.entry.key
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if GameTooltip.SetItemKey then GameTooltip:SetItemKey(key.itemID, key.itemLevel, key.itemSuffix, key.battlePetSpeciesID)
    elseif row.data.entry.link then GameTooltip:SetHyperlink(row.data.entry.link)
    else GameTooltip:SetItemByID(key.itemID) end
    GameTooltip:Show()
end

function FP.CreateWishlistPanel(parent)
    local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    f:SetSize(784, 472); FP.Background(f); f.page = 1; f.rows = {}; FP.wishlistFrame = f
    FP.Label(f, "Wishlist", 12, -10, 350, "GameFontNormalLarge", FP.Palette.heading)
    FP.Label(f, "Save items for later. This character's list is kept between sessions.", 12, -37, 756, nil, FP.Palette.muted)
    FP.Label(f, "Item / link", 12, -69, 74)
    f.input = FP.Entry(f, 90, -61, 360); f.input:SetMaxLetters(512)
    FP.Label(f, "Qty", 466, -69, 30); f.quantity = FP.Entry(f, 502, -61, 48, "1")
    f.quantity:SetMaxLetters(3)
    local function add()
        local ok, message = FP.WishlistInput(f.input:GetText(), f.quantity:GetText())
        if ok then f.input:SetText(""); f.input:ClearFocus(); reveal(message)
        else f.message = message end
        FP.RefreshWishlistUI()
    end
    f.add = FP.Button(f, "Add", 566, -61, 86, add)
    f.input:SetScript("OnEnterPressed", add)
    f.input:SetScript("OnEnter", function(self)
        FP.ShowHelpTooltip(self, "Save an item", "Paste an item link or item ID, or drag an item here.\nYou can also use the wishlist star on AH listing pages.\nQuantity: 1-200. Saving again replaces the desired quantity.")
    end)
    f.input:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    f.input:SetScript("OnReceiveDrag", function()
        local kind, id, link = FP.Call(GetCursorInfo)
        if kind == "item" and FP.Positive(id) then f.input:SetText(link or tostring(id)); FP.Call(ClearCursor) end
    end)
    f.scan = FP.Button(f, "Scan wishlist", 660, -61, 112, function() FP.ScanWishlist(); FP.RefreshWishlistUI() end)
    FP.Label(f, "Find", 12, -110, 30); f.search = FP.Entry(f, 53, -102, 210); f.search:SetMaxLetters(100)
    f.search:SetScript("OnTextChanged", function() f.page = 1; FP.RefreshWishlistUI() end)
    f.status = FP.Label(f, "", 280, -108, 490, nil, FP.Palette.muted)
    for _, spec in ipairs({{"ITEM", 18, 236}, {"QTY", 264, 52}, {"AH / ITEM", 326, 105}, {"TOTAL COST", 442, 112}}) do
        FP.Label(f, spec[1], spec[2], -140, spec[3], nil, FP.Palette.heading)
    end
    for i = 1, 7 do
        local row = CreateFrame("Button", nil, f); f.rows[i] = row
        row:SetPoint("TOPLEFT", 12, -160 - (i - 1) * 37); row:SetSize(760, 36)
        row.bg = row:CreateTexture(nil, "BACKGROUND"); row.bg:SetAllPoints(); row.bg:SetColorTexture(.88, .73, .44, i % 2 == 0 and .025 or .055)
        row.icon = row:CreateTexture(nil, "ARTWORK"); row.icon:SetPoint("TOPLEFT", 5, -5); row.icon:SetSize(26, 26); row.icon:SetTexCoord(.07, .93, .07, .93)
        row.name = FP.Label(row, "", 37, -3, 199); row.name:SetWordWrap(false)
        row.status = FP.Label(row, "", 37, -20, 199, "GameFontDisableSmall", FP.Palette.muted); row.status:SetWordWrap(false)
        row.quantity = FP.Entry(row, 252, -6, 48); row.quantity:SetMaxLetters(3)
        local function updateQuantity(self)
            if not row.data then return end
            local entry = row.data.entry
            local ok, message = FP.SaveWishlistItem(entry.key, self:GetText(), entry.link)
            if not ok then f.message = message; self:SetText(tostring(entry.quantity)) end
            self:ClearFocus(); FP.RefreshWishlistUI(); return ok
        end
        row.quantity:SetScript("OnEnterPressed", updateQuantity)
        row.quantity:SetScript("OnEscapePressed", function(self) self:SetText(tostring(row.data.entry.quantity)); self:ClearFocus() end)
        row.unit = FP.Label(row, "", 314, -10, 108); row.unit:SetWordWrap(false)
        row.total = FP.Label(row, "", 430, -10, 110); row.total:SetWordWrap(false)
        row.find = FP.Button(row, "Find on AH", 550, -5, 113, function()
            local key = FP.Copy(row.data.entry.key)
            if not updateQuantity(row.quantity) then return end
            -- Saving refreshes the list; newly loaded item names may reorder it.
            local entry = FP.WishlistEntry(key)
            if not entry then return end
            if not FP.FindOnAH(entry.key.itemID, entry.quantity, FP.Copy(entry.key)) then
                f.message = FP.scanner.message; FP.RefreshWishlistUI()
            end
        end)
        row.remove = FP.Button(row, "Remove", 673, -5, 81, function() FP.RemoveWishlistItem(row.data.identity) end)
        row:SetScript("OnEnter", showItem); row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    end
    f.empty = FP.Label(f, "", 24, -230, 736, "GameFontHighlight")
    f.pages = FP.Label(f, "", 12, -430, 490, nil, FP.Palette.muted)
    f.prev = FP.Button(f, "Previous", 574, -421, 92, function() f.page = f.page - 1; FP.RefreshWishlistUI() end)
    f.next = FP.Button(f, "Next", 676, -421, 92, function() f.page = f.page + 1; FP.RefreshWishlistUI() end)
    FP.Label(f, "Totals use scanned price bands where available. Find on AH checks current listings; purchases need confirmation.", 12, -453, 758, nil, FP.Palette.muted)
    f:SetScript("OnShow", FP.RefreshWishlistUI)
    return f
end

function FP.RefreshWishlistUI()
    local f = FP.wishlistFrame
    if not f or not f:IsVisible() then return end
    local rows = FP.WishlistRows(f.search:GetText())
    local pages = math.max(1, math.ceil(#rows / 7)); f.page = math.max(1, math.min(f.page, pages))
    f.pages:SetText(#rows .. " saved items / page " .. f.page .. " of " .. pages)
    f.prev:SetEnabled(f.page > 1); f.next:SetEnabled(f.page < pages)
    local busy = FP.scanner.job or FP.FullScanActive() or FP.DealBuyBusy() or FP.CancelBatchBusy() or FP.Call(InCombatLockdown)
    f.scan:SetEnabled(FP.ahOpen and not busy and next(records()) ~= nil)
    f.status:SetText(FP.scanner.job and FP.scanner.job.purpose == "wishlist" and FP.scanner.message or
        f.message or "Edit a quantity, then press Enter to save.")
    for i, row in ipairs(f.rows) do
        local data = rows[(f.page - 1) * 7 + i]
        if not data or not row.data or row.data.identity ~= data.identity then row.quantity:ClearFocus() end
        row.data = data; row:SetShown(data ~= nil)
        if data then
            local entry = data.entry
            local price = FP.GetAuctionPrice(entry.key.itemID, entry.link, entry.key)
            local total, covered
            if price then total, covered = FP.QuoteCost(price, entry.quantity) end
            row.name:SetText(data.name); row.icon:SetTexture(FP.ItemIcon(entry.key.itemID, entry.link))
            row.bg:SetColorTexture(.88, .73, .44, data.identity == f.selected and .16 or i % 2 == 0 and .025 or .055)
            if not row.quantity:HasFocus() then row.quantity:SetText(tostring(entry.quantity)) end
            row.unit:SetText(FP.MoneyText(price and price.unit, price and price.stale and "warning" or "price"))
            row.total:SetText(FP.CostText(covered and total or nil))
            local status = not price and "No scanned buyout price" or price.stale and "Old / incomplete price" or
                not covered and "Not enough scanned supply" or "Scanned " .. (price.age and math.floor(math.max(0, price.age) / 60) .. "m ago" or "price")
            if (entry.key.itemSuffix or 0) ~= 0 then status = "Variant " .. entry.key.itemSuffix .. " / " .. status end
            row.status:SetText(status)
            row.find:SetEnabled(FP.ahOpen and not FP.CancelBatchBusy() and not FP.Call(InCombatLockdown))
        end
    end
    f.empty:SetShown(#rows == 0)
    f.empty:SetText(f.search:GetText() ~= "" and "No saved items match this search." or
        "Your wishlist is empty. Add an item above, or click the wishlist star beside Scan item at the auction house.")
end
