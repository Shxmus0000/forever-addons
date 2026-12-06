local seen, total = {}, 0
for _, book in ipairs(B.books) do
    assert(not seen[book.id] and #book.recipes > 0); seen[book.id] = true
    local spells = {}
    for _, r in ipairs(book.recipes) do
        assert(not spells[r.id] and r.name ~= "" and #r.mats % 2 == 0)
        spells[r.id] = true; total = total + 1
        for i = 1, #r.mats, 2 do assert(r.mats[i] > 0 and r.mats[i+1] > 0) end
    end
end
assert(total >= 2500 and seen[333] and seen[186] and seen[40] and seen[182])
local enchanting = B.FindBook("enCHANTing")
local crusader = B.Search(enchanting, "  Crusader ")[1]
assert(crusader.id == 20034 and crusader.output == 0)
assert(#B.Search(enchanting, "Chest Enchants") > 1)
assert(#B.Search(enchanting, "unfindable[") == 0)
local mats = B.Materials(crusader)
assert(#mats == 2 and mats[1].choices[1] == 14344 and mats[1].count == 4)
assert(mats[2].choices[1] == 12811 and mats[2].count == 2)
assert(not B.MaterialQuote(mats))
local prices = {[14344]=2250, [12811]=5000}
ForeverProfitPlansAPI = {MaterialCost=function(id, n) return prices[id] and prices[id]*n end}
assert(B.MaterialQuote(mats) == 19000)
local live = {reagentSlotSchematics={
    {required=true, quantityRequired=3, reagents={{itemID=14344},{itemID=12811}}},
    {required=false, reagentType=Enum.CraftingReagentType.Optional, quantityRequired=1, reagents={{itemID=99}}}}}
C_TradeSkillUI = {GetRecipeSchematic=function(id) assert(id==20034); return live end}
assert(B.MaterialQuote(B.Materials(crusader)) == 6750)
prices[14344]=nil; assert(not B.MaterialQuote(B.Materials(crusader))); prices[14344]=2250

local opened, selectedSpell
C_Item.GetItemCount = function(id) return id == 14344 and 3 or 0 end
C_TradeSkillUI.GetRecipeSchematic = function() return nil end
C_TradeSkillUI.OpenTradeSkill = function(id) opened=id; return false end
C_TradeSkillUI.GetBaseProfessionInfo = function() return nil end
ProfessionsFrame = NewProfessionUI({})
ProfessionsFrame.BookPage = CreateFrame("Frame",nil,ProfessionsFrame)
function ProfessionsFrame:SelectBookPage() self.CraftingPage:Hide(); self.BookPage:Show() end
function ShowUIPanel(f) f:Show() end
function HideUIPanel(f) f:Hide() end
GetMoneyString = tostring
SlashCmdList = SlashCmdList or {}
events.dispatch(nil, "PLAYER_LOGIN")
SlashCmdList.FOREVERPROFESSIONBROWSER("enchanting")
local page = ForeverProfessionBrowserPage
assert(page:IsVisible() and page:GetParent() == ProfessionsFrame.BookPage)
assert(not opened and B.db.profession == 333)
page.search:SetText("Crusader"); page.search:GetScript("OnTextChanged")(page.search)
assert(page.rows[1].recipe.id == 20034 and page.rows[2].recipe.name:find("Grand Crusader"))
assert(not page.rows[3]:IsShown())
assert(page.materialRows[1].link == "item:14344" and page.materialRows[2].link == "item:12811")
assert(page.materialRows[1].text:GetText():find("3 in bags") and page.materialRows[2].text:GetText():find("0 in bags"))
assert(page.status:GetText():find("19000"))
Click(page.native); assert(opened==333 and page:IsVisible())
ProfessionsUtil = {OpenProfessionFrameToRecipe=function(id) selectedSpell=id; return true end}
C_TradeSkillUI.OpenTradeSkill = function() return true end
EventRegistry = {TriggerEvent=function(_,event) assert(event=="Professions.ShowSelectedCraftingPage") end}
Click(page.native); assert(selectedSpell==20034 and not page:IsVisible())
SlashCmdList.FOREVERPROFESSIONBROWSER("Tailoring")
assert(page.next:IsEnabled()); local id=page.rows[1].recipe.id
Click(page.next); assert(page.rows[1].recipe.id ~= id); Click(page.prev); assert(page.rows[1].recipe.id == id)
ProfessionsFrame.BookPage:Hide(); assert(not page:IsShown())
SlashCmdList.FOREVERPROFESSIONBROWSER("Fishing"); assert(B.db.profession==356)
print(("Verified %d recipes, unowned Enchanting, native navigation, reagent alternatives and Profit pricing."):format(total))
