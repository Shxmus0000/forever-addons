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
FACTS[id]={name=card.row.item.name, class=4, quality=2, level=25, equip="INVTYPE_SHOULDER"}
local dust=10940
FACTS[dust]={name="Strange Dust"}
local function quote(itemID,unit,link)
    local obs=FP.NewObservation(FP.ItemKey(itemID,link))
    FP.AddListing(obs,unit,30)
    FP.SaveObservation(FP.FinishObservation(obs))
end
local gearLink="item:"..id.."::::::"..(card.row.roll and card.row.roll.bonusID or 0)
quote(id,2000,gearLink)
quote(id,2000)
quote(dust,100)
FP.db.catalog[777777]={id=777777,outputID=id,outputCount=2,reagents={{itemID=dust,quantity=4}}}
FP.RecordPurchase(id, 1, 300, "test")
local function count(fragment)
    local n = 0
    for _, text in ipairs(tip.lines) do if text:find(fragment,1,true) then n=n+1 end end
    return n
end
local function position(fragment)
    for i,text in ipairs(tip.lines) do if text:find(fragment,1,true) then return i end end
    error("Missing tooltip line "..fragment.." in "..table.concat(tip.lines," / "))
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
        if not shift then
            assert(position("AH sale price")<position("AH craft cost / item"))
            assert(position("AH craft cost / item")<position("Strange Dust"))
            assert(position("Strange Dust")<position("Set Builder score"))
            assert(count("Vendor sale")==0 and count("AH sale price")==1 and count("AH craft cost / item")==1)
        end
    end
    callbacks[1],callbacks[2]=callbacks[2],callbacks[1]
end
-- The native comparison manager appends the equipped item after its own header.
local compare=CreateFrame("GameTooltip",nil,UIParent)
tip.shoppingTooltips={compare}
for _,name in ipairs({"GetOwner","SetOwner","GetItem","IsForbidden","GetProcessingTooltipInfo","GetPrimaryTooltipInfo",
    "GetPrimaryTooltipData","ClearLines","AddLine","AddDoubleLine"}) do compare[name]=tip[name] end
compare:SetOwner(tip)
local function showComparison()
    compare:ClearLines();compare:AddLine("Currently Equipped")
    local data={id=id,hyperlink=gearLink,type=Enum.TooltipDataType.Item}
    compare.info={append=true,tooltipData=data}
    for _,fn in ipairs(callbacks) do fn(compare,data) end
end
for order=1,2 do
    showComparison()
    local lines=table.concat(compare.lines,"\n")
    assert(compare.lines[1]=="Currently Equipped")
    assert(assert(lines:find("Forever Profit / per item",1,true))<assert(lines:find("Set Builder score",1,true)))
    local _,sections=lines:gsub("Forever Profit / per item","")
    assert(sections==1)
    callbacks[1],callbacks[2]=callbacks[2],callbacks[1]
end
local oldManager=TooltipComparisonManager
local refreshes=0
TooltipComparisonManager={tooltip=tip,RefreshItems=function() refreshes=refreshes+1;showComparison() end}
shift=true;FP.RefreshBagTooltip();CLOCK=CLOCK+0.3;FP.BagTooltipTick()
assert(refreshes==1 and compare.lines[1]=="Currently Equipped" and table.concat(compare.lines):find("Vendor sale",1,true))
shift=false;TooltipComparisonManager=oldManager
compare:Hide();tip.shoppingTooltips=nil
-- Hover an order row and the individual material link through the live noticeboard.
local order={id="1000-1",qty=1,item=id,owner="Tester",state="open",cod=10000,
    recipe={name="Sample recipe",item=id,mats={[dust]=4},yield=2}}
orders.db.requests[order.id]=order
C_Item.GetItemIconByID=function(itemID) return 100000+itemID end
orders.Open(2)
local board=ForeverCraftOrdersFrame
local orderRow=board.rows[1]
orderRow:GetScript("OnEnter")(orderRow)
assert(tip.link=="item:"..id and count("AH sale price")==1 and count("AH craft cost / item")==1)
assert(orderRow:GetText():find("|T"..(100000+id),1,true))
-- The crafter may know this recipe even if Profit has never seen its schematic.
FP.db.catalog={}
order.recipe.fixedYield=true
tip:RebuildFromTooltipInfo()
assert(count("AH craft cost / item")==1 and tip.lines[position("AH craft cost / item")]:find("2s 0c",1,true))
order.recipe.fixedYield=false
tip:RebuildFromTooltipInfo()
assert(count("AH craft cost / item")==0)
assert(board.detailOwner.hyperlinksEnabled and board.details:GetText():find("|Hitem:"..dust.."|h|T"..(100000+dust),1,true))
C_Item.GetItemInventoryTypeByID = function() return 0 end
board.detailOwner:GetScript("OnHyperlinkEnter")(board.detailOwner,"item:"..dust)
assert(tip.link=="item:"..dust and count("AH sale price")==1 and count("AH craft cost / item")==0)
orderRow:GetScript("OnLeave")(orderRow)
assert(tip:IsShown() and tip:GetOwner()==board.detailOwner)
board.detailOwner:GetScript("OnHyperlinkLeave")(board.detailOwner)
assert(not tip:IsShown())
FP.db.settings.bagTooltips=false
orderRow:GetScript("OnEnter")(orderRow)
assert(count("AH sale price")==0 and count("Set Builder score")==1)
FP.db.settings.bagTooltips=true
tip:SetHyperlink("item:123456")
assert(count("Set Builder score")==0 and count("No cached price")==1, "unpriced reagent has an explicit scan status")
local launcher=ForeverPartyQuestMinimapButton
launcher:GetScript("OnEnter")(launcher)
card:GetScript("OnLeave")(card)
assert(tip:GetOwner()==launcher and tip:IsShown() and not tip.info,"stale item hover cannot dismiss launcher help")
print("Verified native order and material hovers, one price per item, score ordering in both callback orders and Shift rebuilds.")
