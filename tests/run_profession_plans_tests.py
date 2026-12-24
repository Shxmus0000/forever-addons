"""Exercise the standalone addon in Lua 5.1 using the repository's WoW API mock."""
from pathlib import Path
import sys

ADDONS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ADDONS.parent / "work/lua-test-runtime"))
from lupa.lua51 import LuaRuntime

lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute((ADDONS / "tests/wow_mock.lua").read_text(encoding="utf-8"))
lua.execute("getmetatable(UIParent).__index.SetNumeric = function(self, value) self.numeric = value end")
addon = ADDONS / "ForeverProfessionPlans"
name = addon.name
ns = lua.table()
for line in (addon / f"{name}.toc").read_text().splitlines():
    if line.endswith(".lua"):
        lua.execute((addon / line).read_text(encoding="utf-8"), name, ns, name=line)
lua.globals().P = ns
lua.execute("""
local function zero() return 0 end
local function no() return false end
local opts = {countItem = zero, knows = no}
assert(#P.order == 12)
for _, profession in ipairs(P.order) do
    for from = 1, 299 do
        local result = P.Build(profession, from, from + 1, opts)
        assert(#result.steps > 0, profession .. ' gap at ' .. from)
        local scan = P.PlanItems(result)
        for id, qty in pairs(result.shopping) do assert(scan[id] and P.items[id] and qty > 0 and qty == math.floor(qty)) end
        for _, step in ipairs(result.steps) do
            assert(not step.output or scan[step.output])
            for id in pairs(step.materials or {}) do assert(scan[id]) end
        end
    end
    assert(#P.Build(profession, 300, 300, opts).steps == 0)
    assert(#P.Build(profession, 1, 300, opts).steps > 0)
end
local lw = P.Build('Leatherworking', 215, 225, opts)
assert(#lw.steps == 1 and lw.steps[1].crafts == 10)
assert(lw.shopping[4304] == 140 and lw.shopping[4291] == 40)
local bag = P.Build('Leatherworking', 215, 225, {useBags = true,
    countItem = function(id) return id == 4304 and 43 or 0 end})
assert(bag.shopping[4304] == 97 and bag.shopping[4291] == 40)
local tailoring = P.Build('Tailoring', 1, 60, opts)
assert(tailoring.shopping[2996] == nil, 'Earlier bolts must pay for belts')
assert(P.PlanItems(tailoring)[2996], 'Scan the bolts even though none need buying')
assert(tailoring.steps[1].keep and tailoring.steps[1].keep > 0)
assert(P.Build('Tailoring', 35, 60, opts).shopping[2996] > 0, 'Partial routes must source missing bolts')
local smith = P.Build('Blacksmithing', 210, 245, opts)
assert(smith.shopping[7989] == 1, 'Repeated steps need only one plan')
assert(not P.Build('Blacksmithing', 210, 245, {knows=function() return true end}).shopping[7989])
assert(not P.Build('Cooking', 215, 225, opts).shopping[7974])
assert(P.Build('Cooking', 225, 226, opts).shopping[7974] == 10)
assert(not P.Build('Cooking', 225, 226, {cap=300}).shopping[7974])
assert(P.Build('Fishing', 150, 160, opts).shopping[16083] == 1)
assert(not next(P.Build('Herbalism', 25, 65, opts).shopping))
assert(not P.Build('Blacksmithing', 100, 110, opts).shopping[5956], 'Sharpening stones do not use a hammer')
local scope = P.Build('Engineering', 60, 65, opts)
assert(scope.shopping[5956] == 1 and scope.shopping[2840] == 6)
assert(P.Build('Enchanting',100,105,opts).shopping[6217]==1, 'Minor Protection needs a copper rod')

local m = {now=100, maxAge=60, own={quotes={}}, shared={quotes={}, auctionKeys={}}}
local leather = {at=98, complete=true, commodity=true, levels={{unit=10,quantity=100},{unit=30,quantity=40}}}
m.shared.quotes["4304:0:0:0"] = leather
m.own.quotes["4291:0:0:0"] = {at=99, complete=true, levels={{unit=2,quantity=200}}}
assert(P.Price(m,4304,140) == 2200 and not P.Price(m,4304,141))
local full = P.CostPlan(lw,m)
assert(full.total == 2280 and full.costs[1] == 2280 and full.missing == 0)
m.own.quotes["4304:0:0:0"] = {at=99, complete=false, invalidatedAt=100}
local incomplete = P.CostPlan(lw,m)
assert(incomplete.total == 80 and incomplete.missing == 1 and incomplete.costs[1] == nil)
m.own.quotes["4304:0:0:0"] = nil
m.now=170
assert(not P.Price(m,4304,1))
m.now=100
m.shared.auctionKeys[7989]={key={itemID=7989,itemLevel=42}}
m.shared.quotes["7989:42:0:0"]={at=99,complete=true,levels={{unit=1200,quantity=1}}}
assert(P.Price(m,7989,1)==1200)
assert(P.Price(m,15725,1)==12000)
assert(not P.Price({now=100,maxAge=60},4304,1))

-- Load through the manifest, exercise slash command, controls and saved range.
C_Item.GetItemIconByID = function(id) return 100000 + id end
C_Spell.GetSpellTexture = function(id) return 200000 + id end
local function rowIcon(title)
    for _, row in ipairs(ForeverProfessionPlansScroll.scrollChild.children) do
        if row.kind == "FontString" and row:IsShown() and row:GetText():find(title, 1, true) then
            return tonumber(row:GetText():match('^|T(%d+):'))
        end
    end
    error('Missing plan row: ' .. title)
end
events.dispatch(nil, 'ADDON_LOADED', 'ForeverProfessionPlans')
SlashCmdList.FOREVERPROFESSIONPLANS('Leatherworking 215 225')
assert(ForeverProfessionPlansFrame:IsShown())
assert(ForeverProfessionPlansDB.ranges.Leatherworking.first==215)
assert(rowIcon('10 x Nightscape Pants') == 108193)
GameTooltip = {
    SetOwner=function(self,owner) self.owner=owner end,
    GetOwner=function(self) return self.owner end,
    SetItemByID=function(self,id) self.item=id end,
    Hide=function(self) self.owner=nil end,
}
local function hoverPlanItem(id)
    for _, row in ipairs(ForeverProfessionPlansScroll.scrollChild.children) do
        if row.itemID==id and row:IsShown() then
            row:GetScript('OnEnter')(row)
            assert(GameTooltip.owner==row and GameTooltip.item==id)
            row:GetScript('OnLeave')(row)
            assert(not GameTooltip.owner)
            return
        end
    end
    error('Missing item hover: '..id)
end
hoverPlanItem(8193)
local shopping
for _,f in ipairs(FRAMES) do if f.kind=='Button' and f.text=='Shopping list' then shopping=f end end
Click(shopping)
hoverPlanItem(4304)
assert(rowIcon('Thick Leather')==104304)
local craft
for _,f in ipairs(FRAMES) do if f.kind=='Button' and f.text=='Craft order' then craft=f end end
Click(craft)
SlashCmdList.FOREVERPROFESSIONPLANS('Enchanting 1 2')
assert(rowIcon('Make once: Runed Copper Rod') == 106218)
assert(rowIcon('1 x Enchant Bracer - Inferior Stamina') == 207418)
SlashCmdList.FOREVERPROFESSIONPLANS('Mining 1 2')
assert(rowIcon('Bring: Mining Pick') == nil and rowIcon('Mine Copper Veins') == nil)
local function find(text)
    for _, f in ipairs(FRAMES) do if f.text==text and f.kind=='Button' then return f end end
end
Click(find('Shopping list'))
Click(find('Use bags: off'))
assert(not find('Refresh prices'):IsShown() and not find('Add to shopping'):IsShown())
assert(not find('Open shopping'):IsShown() and not find('Buy entire plan'))
assert(ForeverProfessionPlansDB.bags)
for _, p in ipairs(P.order) do Click(find(p)) end
SlashCmdList.FOREVERPROFESSIONPLANS('First Aid 150-225')
assert(ForeverProfessionPlansDB.ranges['First Aid'].target==225)
SlashCmdList.FOREVERPROFESSIONPLANS('First Aid 295 20')
assert(ForeverProfessionPlansDB.ranges['First Aid'].first==150)
ForeverProfessionPlansFrame:Hide()
SlashCmdList.FOREVERPROFESSIONPLANS('')
assert(ForeverProfessionPlansDB.selected=='First Aid')
""")
lua.execute((ADDONS / "tests/profession_route_options.lua").read_text(encoding="utf-8"),
            name="profession_route_options.lua")
print("Verified all 3,588 single-skill ranges, all 12 routes, pricing, alternate crafts, milestone limits, budgets and live pins.")
