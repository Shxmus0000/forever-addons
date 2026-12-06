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
local shift = false
IsShiftKeyDown = function() return shift end
C_Item.GetItemNameByID = function(id) return B.items[id] end
C_Item.GetItemIconByID = function(id) return id + 100000 end
C_Spell.GetSpellTexture = function(id) return id + 200000 end
Professions = {GetProfessionBackgroundAtlas=function(info) return "Profession-background-card-" .. info.professionName end}
local createFrame = CreateFrame
function CreateFrame(kind, name, parent, template)
    local f = createFrame(kind, name, parent, template)
    if template == "WowStyle1DropdownTemplate" then
        function f:SetupMenu(fn) self.build = fn end
        function f:GenerateMenu()
            self.options = {}
            self:build({CreateRadio=function(_, label, isSelected, choose, value)
                self.options[value.id] = function() choose(value) end
                if isSelected(value) then self:SetText(label) end
            end})
        end
    elseif kind == "EditBox" then
        function f:SetNumeric(numeric) self.numeric = numeric end
    elseif template == "LargeSideTabButtonTemplate" then
        assert(kind == "Frame")
        f.Icon = f:CreateTexture()
        function f:SetFillToInterior(fill) self.fillToInterior = fill end
        function f:SetCustomOnMouseUpHandler(handler) self.mouseUp = handler end
    end
    return f
end

local frame = NewProfessionUI({})
frame:SetSize(673, 594)
frame.BookPage = CreateFrame("Frame",nil,frame)
frame.ProfessionsOverviewTab = CreateFrame("Frame",nil,frame)
frame.rightProfessionTabs = {}
for i = 1, 7 do
    frame.rightProfessionTabs[i] = CreateFrame("Frame",nil,frame)
end
local rankBar = CreateFrame("StatusBar", nil, frame.BookPage)
rankBar:SetFrameLevel(180)
local known, currentSkill = 0, nil
function frame:RefreshRightTabs()
    for i, t in ipairs(self.rightProfessionTabs) do
        t:SetShown(i <= known)
        t:SetChecked(i == currentSkill and not self.BookPage:IsShown())
    end
end
function frame:SetTitleFormatted(fmt, name) self.title = fmt:format(name) end
function frame:SetPortraitToAsset(texture) self.portrait = texture end
function frame:GetProfessionInfo() return {professionID=164, professionName="Blacksmithing"} end
C_TradeSkillUI.GetTradeSkillTexture = function(id) assert(id == 164); return 1234 end
function frame:Refresh() self.title = "Blacksmithing"; self.portrait = 1234 end
function frame:SelectBookPage()
    self.BookPage:Show()
    self.CraftingPage:Hide()
    self.ProfessionsOverviewTab:SetChecked(true)
    self.title = "Professions"
    self:RefreshRightTabs()
end
local function selectCraft()
    currentSkill = 1
    frame.BookPage:Hide()
    frame.CraftingPage:Show()
    frame.ProfessionsOverviewTab:SetChecked(false)
    frame:RefreshRightTabs()
end
frame:SetScript("OnShow", function() frame:SelectBookPage() end)
frame:SelectBookPage()
function ShowUIPanel(f) f:Show() end
function HideUIPanel(f) f:Hide() end
GetMoneyString = tostring
events.dispatch(nil, "PLAYER_LOGIN")
local page, tab = ForeverProfessionBrowserPage, ForeverProfessionBrowserTab
assert(page:GetParent() == frame and tab:GetParent() == frame)
assert(tab:IsVisible() and rankBar:IsVisible() and not page:IsShown())
assert(#frame.rightProfessionTabs == 7 and select(2, tab:GetPoint(1)) == frame.ProfessionsOverviewTab)
page.scroll:SetWidth(235) -- The frame mock does not compute widths from pairs of anchors.
tab:mouseUp("LeftButton", false)
tab:mouseUp("RightButton", true)
assert(not page:IsShown() and rankBar:IsVisible())
local function assertBrowsing()
    assert(page:IsVisible() and tab:GetChecked() and frame.title == "Recipe Browser")
    assert(not rankBar:IsVisible() and not frame.BookPage:IsShown() and not frame.CraftingPage:IsShown())
    assert(not frame.ProfessionsOverviewTab:GetChecked())
    for _, t in ipairs(frame.rightProfessionTabs) do assert(not t:GetChecked()) end
end
tab:mouseUp("LeftButton", true)
assertBrowsing()
assert(not opened and B.db.profession == 333)
assert(page.profession:GetText():find("Enchanting") and page.profession:GetText():find("136244",1,true))
page.profession.options[164](); assert(B.db.profession==164)
page.profession.options[333](); assert(B.db.profession==333)
known, currentSkill = 3, 1
frame:RefreshRightTabs()
frame:Refresh()
assertBrowsing()
assert(select(2, tab:GetPoint(1)) == frame.rightProfessionTabs[3])
page.search:SetText("Crusader"); page.search:GetScript("OnTextChanged")(page.search)
assert(page.rows[1].recipe.id == 20034 and page.rows[2].recipe.name:find("Grand Crusader"))
assert(not page.rows[3]:IsShown())
assert(page.materialRows[1].link == "item:14344" and page.materialRows[2].link == "item:12811")
assert(page.materialRows[1].text:GetText():find("3 in bags") and page.materialRows[2].text:GetText():find("0 in bags"))
local _, _, reagentY = page.materialRows[2]:GetPoint(1)
assert(reagentY == -page.materialRows[1]:GetHeight() and page.materials:GetWidth() == page.scroll:GetWidth())
assert(page.status:GetText():find("19000"))
assert(page.rows[1].icon.texture == 220034 and page.output.icon.texture == 220034)
assert(page.materialRows[1].icon.texture == 114344)
AuctionHouseFrame = CreateFrame("Frame"); AuctionHouseFrame:Hide()
AuctionHouseFrameDisplayMode = {Buy="buy", ItemSell="sell"}
function AuctionHouseFrame:SetSearchText(name)
    if self.mode ~= "buy" then return false end
    self.query = name
    return true
end
function AuctionHouseFrame:SetDisplayMode(mode) self.mode = mode end
events.dispatch(nil, "ADDON_LOADED", "Blizzard_AuctionHouseUI")
shift = true
Click(page.materialRows[1]); Click(page.materialRows[2])
AuctionHouseFrame:Show()
assert(AuctionHouseFrame.query == B.items[12811])
AuctionHouseFrame.mode = "sell"
Click(page.rows[2])
assert(AuctionHouseFrame.mode == "buy" and AuctionHouseFrame.query == page.rows[2].recipe.name)
assert(page.output.spellName == crusader.name)
Click(page.output); assert(AuctionHouseFrame.query == crusader.name)
page.search:SetText("Brilliant Mana Oil"); page.search:GetScript("OnTextChanged")(page.search)
assert(page.output.icon.texture == 120748 and page.rows[1].icon.texture == 120748)
local cachedIcon = C_Item.GetItemIconByID
local late = {}
C_Item.GetItemIconByID = function(id) if id ~= 20748 then return cachedIcon(id) end end
Item = {CreateFromItemID=function() return {ContinueOnItemLoad=function(_,fn) late[#late+1]=fn end} end}
page.search:GetScript("OnTextChanged")(page.search)
assert(page.rows[1].icon.texture == 225130 and #late > 0)
page.search:SetText("Crusader"); page.search:GetScript("OnTextChanged")(page.search)
C_Item.GetItemIconByID = cachedIcon
for _,done in ipairs(late) do done() end
assert(page.rows[1].icon.texture == 220034 and page.output.icon.texture == 220034)
page.search:SetText("Brilliant Mana Oil"); page.search:GetScript("OnTextChanged")(page.search)
Click(page.rows[1]); assert(AuctionHouseFrame.query == B.items[20748])
AuctionHouseFrame.query = ""; Click(page.output); assert(AuctionHouseFrame.query == B.items[20748])
shift = false
page.search:SetText("Crusader"); page.search:GetScript("OnTextChanged")(page.search)
local submitted
ForeverProfitPlansAPI.AddShoppingMaterials = function(needs) submitted = needs; return true end
C_TradeSkillUI.GetRecipeSchematic = function() return live end
Click(page.rows[1]); page.crafts:SetText("3")
Click(page.materialRows[2]); Click(page.add)
assert(submitted[12811] == 9 and not submitted[14344] and not submitted[99] and page.status:GetText():find("3"))
submitted=nil; page.crafts:SetText("0"); Click(page.add); assert(not submitted)
page.crafts:SetText("1")
C_TradeSkillUI.GetRecipeSchematic = function() return nil end
Click(page.rows[1])
frame:SelectBookPage()
assert(not tab:GetChecked() and not page:IsVisible() and rankBar:IsVisible() and frame.title == "Professions")
tab:mouseUp("LeftButton", true)
assertBrowsing()
assert(page.search:GetText() == "Crusader" and page.rows[1].recipe.id == 20034)
selectCraft()
assert(not page:IsShown() and not tab:GetChecked() and frame.CraftingPage:IsVisible() and frame.rightProfessionTabs[1]:GetChecked())
assert(frame.title == "Blacksmithing" and frame.portrait == 1234)
tab:mouseUp("LeftButton", true)
assertBrowsing()
Click(page.native); assert(opened==333 and page:IsVisible())
ProfessionsUtil = {OpenProfessionFrameToRecipe=function(id) selectedSpell=id; return true end}
C_TradeSkillUI.OpenTradeSkill = function() return true end
Click(page.native); assert(selectedSpell==20034 and not page:IsVisible() and frame.CraftingPage:IsVisible())
SlashCmdList.FOREVERPROFESSIONBROWSER("Tailoring")
assertBrowsing()
assert(page.next:IsEnabled()); local id=page.rows[1].recipe.id
Click(page.next); assert(page.rows[1].recipe.id ~= id); Click(page.prev); assert(page.rows[1].recipe.id == id)
Click(B.minimap)
assert(not frame:IsShown() and not page:IsShown() and frame.BookPage:IsShown())
ShowUIPanel(frame)
assert(rankBar:IsVisible() and not page:IsVisible() and not tab:GetChecked())
HideUIPanel(frame)
SlashCmdList.FOREVERPROFESSIONBROWSER("Fishing"); assert(B.db.profession==356)
assertBrowsing()
B.minimap:GetScript("OnClick")(B.minimap, "RightButton")
assert(B.db.profession == 333)
known = 0; frame:RefreshRightTabs()
assert(select(2, tab:GetPoint(1)) == frame.ProfessionsOverviewTab)
assertBrowsing()
events.dispatch(nil, "ADDON_LOADED", "AnotherAddon")
assert(tab == ForeverProfessionBrowserTab and page == ForeverProfessionBrowserPage)
print(("Verified %d recipes, independent browser tab, rank bar isolation, native navigation, materials and Profit pricing."):format(total))
