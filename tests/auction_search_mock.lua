-- Pool lifecycle for exercising Blizzard's actual TableBuilder / header code.
function CreateFramePoolCollection()
    local collection = {pools = {}}
    function collection:GetOrCreatePool(kind, parent, template)
        local key = kind .. ':' .. template .. ':' .. tostring(parent)
        if not self.pools[key] then
            local pool = {active = {}, inactive = {}}
            function pool:Acquire()
                local frame = table.remove(self.inactive) or CreateFrame(kind, nil, parent, template)
                self.active[frame] = true; return frame
            end
            function pool:Release(frame)
                if not self.active[frame] then return end
                self.active[frame] = nil; self.inactive[#self.inactive + 1] = frame; frame:Hide(); frame:ClearAllPoints()
            end
            function pool:ReleaseAll() for frame in pairs(self.active) do self:Release(frame) end end
            self.pools[key] = pool
        end
        return self.pools[key]
    end
    function collection:ReleaseAll() for _, pool in pairs(self.pools) do pool:ReleaseAll() end end
    return collection
end
function CreateAndInitFromMixin(mixin, ...)
    local object = CreateFromMixins(mixin); object:Init(...); return object
end
tinsert = table.insert
function tDeleteItem(items, value)
    for i, item in ipairs(items) do if item == value then table.remove(items,i); return 1 end end
    return 0
end
function TableIsEmpty(value) return next(value) == nil end
function tCompare(a,b)
    if type(a) ~= 'table' or type(b) ~= 'table' then return a == b end
    for key,value in pairs(a) do if not tCompare(value,b[key]) then return false end end
    for key in pairs(b) do if a[key] == nil then return false end end
    return true
end
AuctionHouseSortOrderState = {PrimarySorted = 1, PrimaryReversed = 2}
Enum.AuctionHouseSortOrder.Name, Enum.AuctionHouseSortOrder.Level, Enum.AuctionHouseSortOrder.Quantity = 1, 2, 3
AuctionHouseUtil = AuctionHouseUtil or {}
AuctionHouseUtil.GetHeaderNameFromSortOrder = function(id) return ({[0]='Price','Name','Level','Quantity'})[id] end
AUCTION_HOUSE_BROWSE_HEADER_NAME = 'Name'

-- Category widget rendering is outside these tests; selection uses native code.
AuctionFrameFilters_Update = function() end
function AuctionHouseCategory_FindDeepest(a,b,c)
    local entry = a and AuctionCategories[a]
    if b then entry = entry and entry.subCategories[b] end
    if c then entry = entry and entry.subCategories[c] end
    return entry
end
function AuctionFrame_DoesCategoryHaveFlag() return false end
