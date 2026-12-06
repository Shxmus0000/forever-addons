-- Exercise both native item post-calls on the same tooltip, including an in-place rebuild.
local tip = CreateFrame("GameTooltip", nil, UIParent)
GameTooltip = tip
function tip:IsForbidden() return false end
function tip:GetOwner() return self.owner end
function tip:SetOwner(owner) self.owner = owner end
function tip:GetItem() return self.itemName, self.link end
function tip:GetProcessingTooltipInfo() return self.info end
function tip:GetPrimaryTooltipInfo() return self.info end
function tip:GetPrimaryTooltipData() return self.info.tooltipData end
function tip:ClearHandlerInfo() self.info = nil end
function tip:ClearLines()
    self.lines = {}
    local clear = self:GetScript("OnTooltipCleared")
    if clear then clear(self) end
end
function tip:SetText(text) self:ClearLines(); self:AddLine(text) end
function tip:AddLine(text) table.insert(self.lines, text) end
function tip:AddDoubleLine(label, value) self:AddLine(label.."  "..value) end

local callbacks = {MockSetBuilderItemPostCall}
TooltipDataProcessor.AddTooltipPostCall = function(_, fn) table.insert(callbacks, fn) end
function tip:SetHyperlink(link)
    self:ClearLines()
    local id = assert(tonumber(link:match("item:(%d+)")))
    self.link, self.itemName = link, FP.ItemName(id)
    self:AddLine(self.itemName)
    local data = {id=id, type=Enum.TooltipDataType.Item, hyperlink=link, lines={{leftText=self.itemName}}}
    self.info = {getterName="GetHyperlink", getterArgs={link}, tooltipData=data}
    for _, fn in ipairs(callbacks) do fn(self, data) end
    self:Show()
end
function tip:RebuildFromTooltipInfo() self:SetHyperlink(self.link) end
FP.BagTooltipHooks()
assert(#callbacks==2)
Click(ForeverSetBuilderFrame.wizard.steps[4])
local card
for _, child in ipairs(ForeverSetBuilderFrame.children) do
    if child.score and child.row and child:IsShown() then card = child; break end
end
assert(card, "expected an active planner card")
local id = card.row.item.id
FP.RecordPurchase(id, 1, 300, "test")
local function count(fragment)
    local n = 0
    for _, text in ipairs(tip.lines) do if text:find(fragment,1,true) then n=n+1 end end
    return n
end
local shift = false
IsShiftKeyDown = function() return shift end
for order=1,2 do
    card:GetScript("OnEnter")(card)
    for _, expanded in ipairs({false,true,false}) do
        shift=expanded
        tip:RebuildFromTooltipInfo()
        assert(count("Set Builder score")==1 and count("Forever Profit / per item")==1, "one contribution from each addon")
        assert(count("Hold Shift for full breakdown.")==(shift and 0 or 1), "one shared detail hint")
        assert(count("Why this score")==(shift and 1 or 0), "gear breakdown survives native rebuilds")
        assert(count(card.row.source.label)>=1 and tip.lines[1]==FP.ItemName(id), "native title and plan source survive")
    end
    callbacks[1],callbacks[2]=callbacks[2],callbacks[1]
end
C_Item.GetItemInventoryTypeByID = function() return 0 end
tip:SetHyperlink("item:123456")
assert(count("Set Builder score")==0 and count("Forever Profit / per item")==0, "quiet unpriced reagent")
local launcher=ForeverPartyQuestMinimapButton
launcher:GetScript("OnEnter")(launcher)
card:GetScript("OnLeave")(card)
assert(tip:GetOwner()==launcher and tip:IsShown() and not tip.info,"stale item hover cannot dismiss launcher help")
print("Verified combined gear and price tooltips in both callback orders, Shift rebuilds and a quiet reagent hover.")
