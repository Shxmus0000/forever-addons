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
local smith, tailor = B.FindBook("Blacksmithing"), B.FindBook("Tailoring")
local missing = B.Search(smith, "Demon Forged Breastplate")[1]
assert(missing and not B.outputInfo[missing.output].quality)
FACTS[missing.output] = {loading=true}
local function found(book, id, filters)
    for _, recipe in ipairs(B.Search(book, tostring(id), filters)) do
        if recipe.id == id then return true end
    end
    return false
end
assert(found(enchanting, 20034, {target={Daggers=true}}))
assert(found(enchanting, 1231128, {target={Staves=true}})) -- seasonal category, generic weapon enchant
assert(found(enchanting, 7793, {target={["Two-hand weapons"]=true}}))
assert(not found(enchanting, 7793, {target={Daggers=true, ["One-hand weapons"]=true}}))
assert(found(enchanting, 13631, {target={Shield=true}})) -- subclass-only shield restriction
assert(found(enchanting, 13485, {target={Shield=true}})) -- inventory-slot-only shield restriction
assert(found(enchanting, 20011, {target={Wrist=true}, stat={Stamina=true}}))
assert(not found(enchanting, 20011, {target={Wrist=true}, stat={Intellect=true}}))
assert(found(enchanting, 20025, {target={Chest=true}, stat={Intellect=true}})) -- all stats aura
assert(found(smith, 16729, {kind={Plate=true}, stat={Strength=true}}))
assert(found(enchanting, 25130, {target={Daggers=true}})) -- crafted weapon oil
assert(found(B.FindBook("Leatherworking"), 3780, {target={Hands=true}}))
assert(not found(B.FindBook("Leatherworking"), 3780, {target={Head=true}}))
assert(found(B.FindBook("Engineering"), 3977, {target={Bows=true}}))
assert(found(enchanting, 20034, {maxRequired=19}))
assert(found(enchanting, 20011, {target={Wrist=true}, minRequired=19, maxRequired=19}))
assert(not found(enchanting, 1231128, {target={Weapons=true}, maxRequired=19}))
for _, spell in ipairs({1249019, 1249057, 1249058, 1249059, 1249060}) do
    assert(found(enchanting, spell, {target={Neck=true}, minRequired=19, maxRequired=19}))
    assert(not found(enchanting, spell, {target={Hands=true}, maxRequired=19}))
end
assert(found(enchanting, 1249059, {target={Neck=true}, stat={Agility=true}, maxRequired=19}))
local eng = B.FindBook("Engineering")
assert(found(eng, 3979, {target={Bows=true}, maxRequired=19, maxItem=24}))
assert(not found(eng, 3979, {target={Bows=true}, maxRequired=19, maxItem=19}))
assert(not found(enchanting, 25130, {target={Daggers=true}, minRequired=19, maxItem=24}))
assert(found(B.FindBook("Leatherworking"), 10487, {target={Legs=true}, maxRequired=19, maxItem=25}))
assert(not found(B.FindBook("Leatherworking"), 10487, {target={Legs=true}, maxRequired=19, maxItem=24}))
assert(not found(enchanting, 20034, {minRequired=20, maxRequired=19}))
assert(found(smith, 16729, {kind={Plate=true}, slot={Head=true}, quality={Epic=true},
    minRequired=56, maxRequired=56, minItem=61, maxItem=61}))
assert(not found(smith, 16729, {minRequired=57}) and not found(smith, 16729, {maxItem=60}))
assert(found(smith, 16994, {kind={Daggers=true, ["Two-Handed Axes"]=true}, slot={["Two-hand"]=true}}))
assert(not found(smith, 16994, {kind={Plate=true}}))
assert(#B.Search(tailor, "Mooncloth Robe", {slot={Chest=true}, kind={Cloth=true}, quality={Rare=true}}) == 1)
assert(#B.Search(tailor, "", {minItem=50,maxItem=49}) == 0)
local mats = B.Materials(crusader)
assert(#mats == 2 and mats[1].choices[1] == 14344 and mats[1].count == 4)
assert(mats[2].choices[1] == 12811 and mats[2].count == 2)
assert(not B.MaterialQuote(mats))
local prices = {[14344]=2250, [12811]=5000}
local pricesChanged
ForeverProfitPlansAPI = {
    MaterialCost=function(id, n) return prices[id] and prices[id]*n end,
    RegisterPriceListener=function(callback) pricesChanged=callback end,
}
assert(B.MaterialQuote(mats) == 19000)
local live = {reagentSlotSchematics={
    {required=true, quantityRequired=3, reagents={{itemID=14344},{itemID=12811}}},
    {required=false, reagentType=Enum.CraftingReagentType.Optional, quantityRequired=1, reagents={{itemID=99}}}}}
C_TradeSkillUI = {GetRecipeSchematic=function(id) assert(id==20034); return live end}
assert(B.MaterialQuote(B.Materials(crusader)) == 6750)
prices[14344]=nil; assert(not B.MaterialQuote(B.Materials(crusader))); prices[14344]=2250

local bronze = B.Search(B.FindBook("Mining"), "2659")[1]
local bomb = B.Search(eng, "3937")[1]
local function coins(_, count) return count * 100 end
C_TradeSkillUI.GetRecipeSchematic = function() return nil end
assert(B.TooltipCraftCost(2841,bronze,nil,coins)==100, "two bronze bars share one craft's inputs")
assert(not B.TooltipCraftCost(bomb.output,bomb,nil,coins), "variable catalogue yield")
C_TradeSkillUI.GetRecipeSchematic = function() return {recipeID=2659,reagentSlotSchematics={}} end
assert(B.TooltipCraftCost(2841,bronze,nil,coins)==100, "empty native placeholder keeps the catalogue recipe usable")
local requirements = {outputItemID=2841,quantityMin=3,quantityMax=3,reagentSlotSchematics={
    {required=true,quantityRequired=2,reagents={{itemID=2840},{itemID=3576}}},
    {required=true,quantityRequired=1,reagents={{itemID=3576}}},
    {required=false,quantityRequired=5,reagents={{itemID=99}}}}}
C_TradeSkillUI.GetRecipeSchematic = function() return requirements end
assert(B.TooltipCraftCost(2841,bronze,{3576,3576},function(id,qty)
    assert(id==3576 and qty==3); return 900 end)==300, "combined selected slots, optional slot excluded")
assert(not B.TooltipCraftCost(2841,bronze,nil,function() return nil end), "missing quote")
requirements.quantityMax=4
assert(not B.TooltipCraftCost(2841,bronze,nil,coins), "variable native yield")
requirements.quantityMax=3; requirements.reagentSlotSchematics[1].variableQuantities={{}}
assert(not B.TooltipCraftCost(2841,bronze,nil,coins), "variable material quantity")

local opened, selectedSpell
C_Item.GetItemCount = function(id) return id == 14344 and 3 or 0 end
C_TradeSkillUI.GetRecipeSchematic = function() return nil end
C_TradeSkillUI.OpenTradeSkill = function(id) opened=id; return false end
C_TradeSkillUI.GetBaseProfessionInfo = function() return nil end
local shift = false
IsShiftKeyDown = function() return shift end
C_Item.GetItemNameByID = function(id) return B.items[id] end
C_Item.GetItemIconByID = function(id) return id + 100000 end
local worn, bags = {}, {{}}
local function location(slot, bag)
    return {IsEquipmentSlot=function() return bag==nil end, GetBagAndSlot=function() return bag,slot end,
        item=function() return bag and bags[bag+1][slot] or (not bag and worn[slot]) end}
end
ItemLocation = {CreateFromEquipmentSlot=function(_,slot) return location(slot) end,
    CreateFromBagAndSlot=function(_,bag,slot) return location(slot,bag) end}
C_Container = {GetContainerNumSlots=function(bag) return #(bags[bag+1] or {}) end}
C_Item.DoesItemExist = function(loc) return loc.item() ~= nil end
C_Item.GetItemGUID = function(loc) return loc.item().guid end
C_Item.GetItemID = function(loc) return loc.item().id end
C_Item.GetItemLink = function(loc) return "item:" .. loc.item().id end
C_Item.GetItemInfoInstant = function(id) return id,nil,nil,nil,nil,FACTS[id].class,FACTS[id].subclass end
C_Item.GetItemInventoryType = function(loc) return loc.item().inv end
C_Item.GetCurrentItemLevel = function(loc) return loc.item().level end
C_Item.GetItemLocation = function(guid)
    for slot, item in pairs(worn) do if item.guid == guid then return location(slot) end end
    for slot, item in ipairs(bags[1]) do if item.guid == guid then return location(slot,0) end end
end
UnitLevel = function() return 19 end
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
    elseif template == "WowStyle1FilterDropdownTemplate" then
        function f:SetupMenu(fn) self.build = fn end
        function f:SetDefaultCallback(fn) self.reset = fn end
        function f:SetIsDefaultCallback(fn) self.isDefault = fn end
        function f:SetUpdateCallback(fn) self.update = fn end
        function f:ValidateResetState() self.canReset = not self.isDefault() end
        function f:GenerateMenu()
            local dropdown = self
            local function menu()
                local m = {}
                function m:CreateButton(name, callback)
                    local child = menu()
                    self[name] = child
                    if callback then child.click = function() callback(); dropdown.update() end end
                    return child
                end
                function m:CreateCheckbox(name, checked, callback, value)
                    self[name] = {checked=function() return checked(value) end,
                        click=function() callback(value); dropdown.update() end}
                end
                m.CreateRadio = m.CreateCheckbox
                function m:SetScrollMode(height) self.scroll = height end
                return m
            end
            self.menu = menu()
            self:build(self.menu)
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
local filter = page.filter
local function bound(key, value)
    local box = page.bounds[key]
    box:SetText(value); box:GetScript("OnTextChanged")(box)
end
filter.menu["Crafted item type"].Plate.click()
filter.menu["Equipment slot"].Head.click()
filter.menu["Item quality"].Epic.click()
bound("minRequired","56"); bound("maxRequired","56"); bound("minItem","61"); bound("maxItem","61")
assert(filter.canReset and page.rows[1].recipe)
for _, row in ipairs(page.rows) do
    if row.recipe then
        local item = B.outputInfo[row.recipe.output]
        assert(item.kind=="Plate" and item.slot=="Head" and item.quality==4 and item.itemLevel==61 and item.requiredLevel==56)
    end
end
assert(page.category:GetText():find("Required level 56") and page.category:GetText():find("Item level 61"))
bound("minRequired","57")
assert(page.empty:IsShown() and page.empty:GetText():find("Minimum") and not page.next:IsEnabled())
filter.menu["Clear all filters"].click()
assert(not filter.canReset and page.bounds.maxRequired:GetText()=="" and page.next:IsEnabled())
filter.menu["Crafted item type"].Plate.click()
page.profession.options[333](); assert(B.db.profession==333)
assert(not filter.canReset and not filter.menu["Crafted item type"].Plate)
local bracers = {id=700001,guid="bracers-a",inv=9,level=24}
local dagger = {id=700002,guid="dagger-b",inv=13,level=22}
local necklace = {id=700003,guid="necklace-c",inv=2,level=24}
FACTS[bracers.id]={class=4,subclass=2,requiredLevel=18}
FACTS[dagger.id]={class=2,subclass=15,requiredLevel=19}
FACTS[necklace.id]={class=4,subclass=0,requiredLevel=19}
worn[9],bags[1][1]=bracers,dagger
local nativeResults = {[20011]=true, [20008]=false, [20034]=true}
C_TradeSkillUI.IsEnchantTargetValid=function(spell,guid)
    assert(guid==bracers.guid or guid==dagger.guid or guid==necklace.guid)
    return nativeResults[spell] or false
end
page.gear:GenerateMenu()
local function pick(group)
    local menu = page.gear.menu[group]
    for name, option in pairs(menu) do if type(option) == "table" and option.click then option.click(); return end end
    error("No gear in " .. group)
end
pick("Equipped")
assert(page.levelLabel:GetText()=="Wearer level" and page.gear:GetText():find("Wrist"))
assert(page.rows[1].recipe.id==20011 and not page.rows[2]:IsShown() and page.category:GetText():find("Game%-checked target"))
bound("maxRequired","17"); assert(page.empty:IsShown())
bound("maxRequired","19"); assert(page.rows[1].recipe.id==20011)
bound("maxItem","23"); assert(page.empty:IsShown())
bound("maxItem","24"); assert(page.rows[1].recipe.id==20011)
worn[9]=nil
events.dispatch(nil,"PLAYER_EQUIPMENT_CHANGED",9)
assert(page.empty:IsShown() and page.empty:GetText():find("no longer"))
bags[1][2]=bracers
events.dispatch(nil,"BAG_UPDATE_DELAYED"); assert(page.rows[1].recipe.id==20011)
-- Select the bag dagger from the previously opened menu. It has a different instance and weapon subclass.
pick("Bags")
page.search:SetText("Crusader"); page.search:GetScript("OnTextChanged")(page.search)
assert(page.rows[1].recipe.id==20034 and not page.rows[2]:IsShown())
nativeResults[20034]=false
events.dispatch(nil,"TRADE_SKILL_LIST_UPDATE"); assert(page.empty:IsShown())
filter.reset(); page.search:SetText(""); page.search:GetScript("OnTextChanged")(page.search)
assert(not page.gear.canReset and page.gear:GetText()=="Choose an item to enchant")
-- A real necklace selection checks the native target API at the wearer's level 19.
worn[2]=necklace
nativeResults[1249059]=true
page.gear:GenerateMenu()
pick("Equipped")
assert(page.rows[1].recipe.id==1249059 and not page.rows[2]:IsShown())
assert(page.category:GetText():find("Game%-checked target"))
nativeResults[1249059]=false
events.dispatch(nil,"TRADE_SKILL_LIST_UPDATE"); assert(page.empty:IsShown())
C_TradeSkillUI.IsEnchantTargetValid=nil
events.dispatch(nil,"TRADE_SKILL_LIST_UPDATE")
assert(#B.Search(enchanting,"Necklace",{gear=necklace})==5,"catalogue fallback includes every necklace recipe")
worn[2]=nil
filter.reset()
filter.menu["Enchant target"].Wrist.click()
filter.menu["Enchant target"].Hands.click()
assert(filter.menu["Enchant target"].Wrist.checked() and filter.menu["Enchant target"].Hands.checked())
filter.menu["Stat bonus"].Stamina.click()
page.search:SetText("Bracer"); page.search:GetScript("OnTextChanged")(page.search)
assert(page.rows[1].recipe.name:find("Bracer"))
page.search:SetText("Crusader"); page.search:GetScript("OnTextChanged")(page.search)
assert(not page.rows[1]:IsShown() and page.empty:IsShown() and not page.output:IsShown())
filter.reset()
assert(page.rows[1].recipe.id == 20034 and not filter.canReset)
C_SpellBook = {IsSpellKnown=function(id) return id == 20034 end}
C_TradeSkillUI.GetRecipeInfo = function(id) return {learned=false, canSkillUp=id == 20034} end
C_TradeSkillUI.GetCraftableCount = function(id) return id == 20034 and 1 or 0 end
filter.menu["Recipe knowledge"].Learned.click()
filter.menu["Can craft now"].click()
filter.menu["Can give a skill point"].click()
assert(page.rows[1].recipe.id == 20034 and not page.rows[2]:IsShown())
C_TradeSkillUI.GetCraftableCount = function() return 0 end
events.dispatch(nil, "BAG_UPDATE_DELAYED"); assert(page.empty:IsShown())
filter.reset(); filter.menu["Recipe knowledge"].Unlearned.click()
assert(page.rows[1].recipe.name:find("Grand Crusader") and not page.rows[2]:IsShown())
filter.reset()
-- Missing sparse records are filled when the client receives them, without touching the user's query.
assert(not found(smith, missing.id, {minItem=55}))
FACTS[missing.output] = {quality=3, level=57, requiredLevel=52}
events.dispatch(nil, "GET_ITEM_INFO_RECEIVED", missing.output, true)
assert(found(smith, missing.id, {minRequired=52, maxItem=57}))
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
page.crafts:SetText("7")
prices[14344]=2500;pricesChanged()
assert(page.status:GetText():find("20000") and page.crafts:GetText()=="7")
prices[14344]=nil;pricesChanged()
assert(page.status:GetText():find("unavailable"))
prices[14344]=2250;pricesChanged();page.crafts:SetText("1")
assert(page.rows[1].icon.texture == 220034 and page.output.icon.texture == 220034)
assert(page.materialRows[1].icon.texture == 114344)
-- Actual browser controls with native tooltips and no pricing or gear addon.
local oldTip,oldTitle,oldProfit=GameTooltip,GameTooltipTextLeft1,ForeverProfitPlansAPI
ForeverProfitPlansAPI=nil
GameTooltipTextLeft1=page:CreateFontString()
GameTooltip=CreateFrame("GameTooltip",nil,UIParent)
function GameTooltip:SetOwner(owner) self.owner=owner end
function GameTooltip:GetOwner() return self.owner end
function GameTooltip:SetHyperlink(link) self.link=link; GameTooltipTextLeft1:SetText(link) end
local function enter(row) row:GetScript("OnEnter")(row) end
enter(page.rows[1])
assert(GameTooltip.link=="spell:20034" and GameTooltipTextLeft1:GetText():find("|T220034",1,true))
enter(page.materialRows[1])
assert(GameTooltip.link=="item:14344" and GameTooltipTextLeft1:GetText():find("|T114344",1,true))
page.search:SetText("Brilliant Mana Oil"); page.search:GetScript("OnTextChanged")(page.search)
enter(page.output)
assert(GameTooltip.link=="item:20748" and GameTooltipTextLeft1:GetText():find("|T120748",1,true))
C_TradeSkillUI.GetRecipeOutputItemData=function() return {itemID=20748,hyperlink="item:20748::::::42"} end
enter(page.output); assert(GameTooltip.link=="item:20748::::::42")
C_TradeSkillUI.GetRecipeOutputItemData=function() return {itemID=20748,hyperlink="item:14344"} end
enter(page.output); assert(GameTooltip.link=="item:20748")
C_TradeSkillUI.GetRecipeOutputItemData=nil
page.search:SetText("Crusader"); page.search:GetScript("OnTextChanged")(page.search)
assert(GameTooltip:GetOwner()==page.output and GameTooltip.link=="spell:20034")
page.output:GetScript("OnLeave")(page.output); assert(not GameTooltip:IsShown())
GameTooltip,GameTooltipTextLeft1,ForeverProfitPlansAPI=oldTip,oldTitle,oldProfit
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
assert(submitted[12811] == 9 and not submitted[14344] and not submitted[99] and page.status:GetText():find("Update"))
submitted = nil
ForeverProfitPlansAPI.AddShoppingRecipe = function(recipe, count, totals)
    assert(recipe.id == crusader.id and recipe.name == crusader.name and recipe.icon == 220034)
    assert(not recipe.outputID and count == 3 and totals[12811] == 9 and not totals[14344] and not totals[99])
    assert(not submitted, "sent loose materials as well as a recipe")
    submitted = recipe
    return true
end
Click(page.add)
assert(submitted.id == crusader.id and page.status:GetText():find("3"))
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
local sentItem,sentSpell
ForeverCraftOrdersAPI={CanRequest=function(id) return id==14046 or id==4238 or id==7922 end,
    Request=function(id,spell) sentItem,sentSpell=id,spell end}
assert(ForeverProfessionBrowserOrdersAPI.Browse("Tailoring",{category="Bags",minBag=14},"Runecloth Bag"))
page.filter:GenerateMenu()
assert(page.filter.menu["Bag capacity"]["At least 14 slots"].checked())
local foundBag
for _,row in ipairs(page.rows) do
    if row.recipe and row.recipe.id==18405 then Click(row); foundBag=true; break end
end
assert(foundBag and page.request:IsVisible() and page.category:GetText():find("14 slots"))
Click(page.request); assert(sentItem==14046 and sentSpell==18405)
assert(ForeverProfessionBrowserOrdersAPI.Browse("Blacksmithing",{kind="Plate",slot="Head",maxLevel=40},""))
assert(page.rows[1].recipe.output==7922 and page.request:IsShown())
assert(ForeverProfessionBrowserOrdersAPI.Browse("Enchanting",{},"Crusader"))
assert(not page.request:IsShown())
ForeverCraftOrdersAPI=nil
ForeverProfessionBrowserOrdersAPI.Browse("Tailoring",{},"Linen Bag"); assert(not page.request:IsShown())
print(("Verified %d recipes, equipment and enchant filters, level ranges, character filters, native navigation, materials and Profit pricing."):format(total))
