"""Exercise the installed TOCs together in the Lua 5.1 client mock."""
from pathlib import Path
import sys

addons = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(addons / "tools"))
sys.path.insert(0, str(addons.parent / "work/lua-test-runtime"))
from lupa.lua51 import LuaRuntime
from release import BUILDERS
from run_minimap_menu_tests import MENU, load_menu

lua = LuaRuntime(unpack_returned_tuples=True)
tests = addons / "tests"
for mock in ("wow_mock.lua", "party_quest_mock.lua", "meter_mock.lua", "set_builder_model_mock.lua"):
    lua.execute((tests / mock).read_text("utf-8"), name=mock)
lua.execute("""
    GameTooltip.IsVisible = function(self) return self.shown == true end
    getmetatable(UIParent).__index.SetNumeric = function() end
    UnitClass = function() return "Mage", "MAGE", 8 end
    UnitRace = function() return "Human", "Human", 1 end
    Minimap:SetSize(140,140); Minimap:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -30, -30)
""")
canonical = (addons / "ForeverProfit/SuiteUI.lua").read_text("utf-8")
# Load the pricing and workspace provider before its optional integrations.
names = ["ForeverProfit", *(addon for addon in BUILDERS if addon not in ("ForeverProfit", MENU))]
for name in names:
    folder = addons / name
    assert (folder / "SuiteUI.lua").read_text("utf-8") == canonical, name
    ns = lua.globals().FP if name == "ForeverProfit" else lua.table()
    if name == "ForeverPartyQuest":
        ns = lua.globals().PQ
    for file in (folder / f"{name}.toc").read_text("utf-8").splitlines():
        if file.endswith(".lua"):
            lua.execute((folder / file).read_text("utf-8"), name, ns, name=file)
    # The common mock records the last event dispatcher. The dedicated suites
    # cover each full login sequence, including the native auction frame hooks.
    if name == "ForeverProfit":
        lua.execute("FP.Init(); FP.CreateLauncher()")
    elif name in ("ForeverPartyQuest", "ForeverSetBuilder"):
        lua.execute("events.dispatch(nil, 'PLAYER_LOGIN')")
    else:
        # Some UI load orders expose the minimap only by PLAYER_LOGIN.
        lua.execute("local map = Minimap; Minimap = nil; events.dispatch(nil, 'ADDON_LOADED', ...); "
                    "Minimap = map; events.dispatch(nil, 'PLAYER_LOGIN')", name)
    if name == "ForeverCraftOrders":
        lua.globals().orders = ns
        lua.execute("""
            FP.market.overrides[2996]={unit=7000, at=time()}
            FP.market.overrides[2320]={unit=250, at=time()}
            local mats={[2996]=12,[2320]=4}
            local cost=orders.Estimate(mats)
            assert(cost==85000 and orders.Money(cost)=='8g 50s' and orders.Money(120000-cost)=='3g 50s')
            FP.market.overrides[2320].at=time()-FP.db.settings.maxAge-1
            assert(not orders.Estimate(mats), 'refuse stale material quotes')
        """)
    if name == "ForeverProfessionPlans":
        lua.globals().plans = ns
    if name == "ForeverProfessionBrowser":
        lua.globals().browser = ns
        lua.execute("""
            local recipe = browser.Search(browser.FindBook("Enchanting"), "20034")[1]
            local oldShard, oldOrb = FP.market.overrides[14344], FP.market.overrides[12811]
            FP.market.overrides[14344] = {unit=2250, at=time()}
            FP.market.overrides[12811] = {unit=5000, at=time()}
            assert(browser.MaterialQuote(browser.Materials(recipe)) == 19000)
            C_Spell.GetSpellTexture = function(id) return id + 200000 end
            assert(browser.AddToShopping(recipe, browser.Materials(recipe), {14344,12811}, 2))
            local shopping=FP.BuildShoppingList()
            assert(shopping.byID[14344].needed==8 and shopping.byID[12811].needed==4)
            assert(#shopping.steps==0 and #shopping.recipes==0)
            local plan = FP.ShoppingGroups(shopping)[1].rows[1]
            assert(plan.recipe.name == recipe.name and plan.crafts == 2 and FP.RecipeIcon(plan.recipe) == 220034)
            FP.ChangeShoppingRecipe(plan)
            assert(#FP.BuildShoppingList().rows == 0)
            FP.market.overrides[12811].at = time() - FP.db.settings.maxAge - 1
            assert(not browser.MaterialQuote(browser.Materials(recipe)))
            FP.market.overrides[14344], FP.market.overrides[12811] = oldShard, oldOrb
        """)

def tooltip_only(name):
    return "## X-Forever-Launcher: none" in (addons / name / f"{name}.toc").read_text("utf-8").splitlines()


lua.execute("""
    local bag=browser.Search(browser.FindBook("Tailoring"),"18405",{minBag=14})[1]
    assert(bag.output==14046 and ForeverCraftOrdersAPI.CanRequest(bag.output))
    assert(orders.MatchesNeed(bag.output,197,{category="Bags",minBag=14}))
    assert(not orders.MatchesNeed(4238,197,{minBag=14}))
    local bolt,thread=FP.market.overrides[2996],FP.market.overrides[2320]
    FP.market.overrides[2996]={unit=7000,at=time()}; FP.market.overrides[2320]={unit=250,at=time()}
    assert(orders.OrderCost(4238,4,3755)==87000)
    FP.market.overrides[2320].at=time()-FP.db.settings.maxAge-1
    assert(not orders.OrderCost(4238,4,3755))
    FP.market.overrides[2996],FP.market.overrides[2320]=bolt,thread
""")


launchers = [name for name in names if not tooltip_only(name)]
lua.globals().names = lua.table_from(launchers)
lua.execute("""
    local old = {}
    for _, name in ipairs(names) do
        local b = assert(_G[name .. 'MinimapButton'], name)
        local _, parent, _, x, y = b:GetPoint(1)
        assert(parent == Minimap and b:GetWidth() == 31 and b:GetHeight() == 31)
        b:GetScript("OnEnter")(b)
        assert(GameTooltip.title:find("|T", 1, true) and GameTooltip.lines["Left click"] and GameTooltip.lines["Right click"])
        assert((GameTooltip.lines["Shift-left click"] ~= nil) == (name == "ForeverProfit"))
        assert(GameTooltip.lines[#GameTooltip.lines]:find("Drag")); b:GetScript("OnLeave")(b)
        assert(not GameTooltip.shown)
        assert(b.icon:GetWidth() == 17 and b.border:GetWidth() == 53)
        assert(b.border.texture == "Interface\\\\Minimap\\\\MiniMap-TrackingBorder")
        for _, p in ipairs(old) do assert((p.x-x)^2 + (p.y-y)^2 > 31^2, 'overlapping defaults') end
        old[#old+1] = {x=x, y=y}
    end
    Minimap:SetScale(.75)
    for i, name in ipairs(names) do
        local b = _G[name .. 'MinimapButton']
        local radians = i * .8
        local dx, dy = math.cos(radians), math.sin(radians)
        GetCursorPosition = function()
            local x, y = Minimap:GetCenter()
            return (x + 100 * dx) * .75, (y + 100 * dy) * .75
        end
        b:GetScript("OnDragStart")(b); b:GetScript("OnDragStop")(b)
        assert(not b:GetScript("OnUpdate"))
        local db = name == "ForeverProfit" and FP.db.settings or _G[name .. "DB"]
        assert(math.abs(db.minimapX - dx) < .00001 and math.abs(db.minimapY - dy) < .00001)
        assert(b.ignoreClickUntil > GetTime())
        Minimap:SetSize(190,160); Minimap:GetScript("OnSizeChanged")(Minimap,190,160)
        local _, _, _, x, y = b:GetPoint(1)
        assert(math.abs(x - dx*101) < .00001 and math.abs(y - dy*86) < .00001)
    end
    CLOCK = CLOCK + 1
    local function right(b) b:GetScript("OnClick")(b,"RightButton") end
    Click(ForeverCraftOrdersMinimapButton); assert(ForeverCraftOrdersFrame:IsShown())
    Click(ForeverCraftOrdersMinimapButton); assert(not ForeverCraftOrdersFrame:IsShown())
    right(ForeverCraftOrdersMinimapButton); assert(FindButton(ForeverCraftOrdersFrame,"My crafting").selected)
    Click(ForeverProfessionPlansMinimapButton)
    assert(FP.frame:IsVisible() and FP.frame.activeView == ForeverProfessionPlansFrame)
    Click(ForeverProfessionPlansMinimapButton); assert(not FP.frame:IsVisible())
    right(ForeverProfessionPlansMinimapButton); assert(ForeverProfessionPlansFrame:IsVisible())
    local shopping
    for _, f in ipairs(FRAMES) do
        if f.kind == "Button" and f:GetText() == "Shopping list" and f:IsVisible() and f.selected then shopping = f end
    end
    assert(shopping, 'right click selects the plan shopping list')
    Click(ForeverProfitMinimapButton); assert(not FP.frame:IsShown())
    Click(ForeverProfitMinimapButton); assert(FP.frame:IsShown() and FP.frame.section == "recipes")
    right(ForeverProfitMinimapButton); assert(FP.frame.section == "shopping")
    Click(ForeverPartyQuestMinimapButton); assert(PQ.frame:IsShown())
    Click(ForeverPartyQuestMinimapButton); assert(not PQ.frame:IsShown())
    right(ForeverPartyQuestMinimapButton); assert(PQ.frame.tab == "dungeons")
    Click(ForeverMeterMinimapButton); assert(not ForeverMeterWindow1:IsShown())
    Click(ForeverMeterMinimapButton); assert(ForeverMeterWindow1:IsShown())
    right(ForeverMeterMinimapButton); assert(ForeverMeterStatistics:IsShown())
    Click(ForeverSetBuilderMinimapButton); assert(ForeverSetBuilderFrame:IsShown())
    Click(ForeverSetBuilderMinimapButton); assert(not ForeverSetBuilderFrame:IsShown())
    right(ForeverSetBuilderMinimapButton)
    local talents = ForeverSetBuilderFrame.wizard.talents
    assert(talents:IsVisible(), 'Set Builder right click opens the talent step')
    Click(ForeverSetBuilderMinimapButton); assert(not talents:IsVisible())
    SlashCmdList.FOREVERPARTYQUEST("talents")
    assert(talents:IsVisible(), 'Party Quest shortcut opens the Set Builder talent step')
""")
lua.execute((tests / "suite_tooltip_tests.lua").read_text("utf-8"), name="suite_tooltip_tests.lua")
# First exercise the standalone buttons, then enable the menu over the same live addon instances.
assert (addons / MENU / "SuiteUI.lua").read_text("utf-8") == canonical
dispatch_menu = load_menu(lua)
dispatch_menu(None, "ADDON_LOADED", MENU)
for name in BUILDERS:
    logo = rf"Interface\AddOns\{name}\Media\Logo"
    toc = (addons / name / f"{name}.toc").read_text("utf-8").splitlines()
    assert f"## IconTexture: {logo}" in toc and (addons / name / "Media/Logo.tga").is_file()
    button = lua.globals()[name + "MinimapButton"]
    if tooltip_only(name):
        assert button is None, name
    else:
        assert button.icon.texture == logo, name
lua.execute("""
    local hub, menu = ForeverMinimapMenuMinimapButton, ForeverMinimapMenuDropdown
    Click(hub)
    local bySource = {}
    for _, row in ipairs(menu.children) do
        if row.source then bySource[row.source] = row end
    end
    for _, name in ipairs(names) do
        local button = _G[name .. 'MinimapButton']
        assert(not button:IsShown() and bySource[button], name)
        assert(bySource[button].children[1]:GetTexture() == button.icon:GetTexture(), name)
    end
    assert(hub:IsVisible() and not bySource[hub])
    local chat = assert(bySource[ForeverChatMinimapButton])
    Click(chat)
    assert(not menu:IsShown() and ForeverChatWindow:IsShown() and ForeverChatWindow.mode=="history")
    Click(hub)
    chat:GetScript("OnClick")(chat,"RightButton")
    assert(not menu:IsShown() and ForeverChatWindow.mode=="pins")
    ForeverChatWindow:Hide()
    Click(hub)
    Click(assert(bySource[ForeverLifelineMinimapButton]))
    assert(not menu:IsShown() and ForeverLifelineSettings:IsShown())
    ForeverLifelineSettings:Hide()
    Click(hub)
    local lifeline=bySource[ForeverLifelineMinimapButton]
    lifeline:GetScript("OnClick")(lifeline, "RightButton")
    assert(not menu:IsShown() and ForeverLifelineDB.solo)
    Click(hub)
    Click(assert(bySource[ForeverBattlegroundStatsMinimapButton]))
    assert(not menu:IsShown() and ForeverBattlegroundStatsFrame:IsShown())
    ForeverBattlegroundStatsFrame:Hide()
    Click(hub)
    local call = assert(bySource[ForeverBattlegroundCallsMinimapButton])
    call:GetScript("OnClick")(call, "LeftButton")
    assert(not menu:IsShown() and ForeverBattlegroundCallsFrame:IsShown())
    Click(hub)
    call:GetScript("OnClick")(call, "RightButton")
    assert(not menu:IsShown() and not ForeverBattlegroundCallsFrame:IsShown())
    Click(hub)
    local row = bySource[ForeverProfitMinimapButton]
    row:GetScript("OnClick")(row, "RightButton")
    assert(not menu:IsShown() and FP.frame.section == "shopping")
    Click(hub)
    local shifted = 0
    local oldShift, oldQueue = IsShiftKeyDown, FP.ShowDisenchantQueue
    IsShiftKeyDown = function() return true end
    FP.ShowDisenchantQueue = function() shifted = shifted + 1 end
    Click(row)
    assert(not menu:IsShown() and shifted == 1)
    IsShiftKeyDown, FP.ShowDisenchantQueue = oldShift, oldQueue
    Click(hub)
    local before = ForeverCraftOrdersFrame:IsShown()
    Click(bySource[ForeverCraftOrdersMinimapButton])
    assert(not menu:IsShown() and ForeverCraftOrdersFrame:IsShown() ~= before)
""")
print(f"Verified {len(launchers)} standalone minimap buttons, per-character drag positions, resize handling, both clicks and the talent shortcut.")
lua.execute("""
    local panel = ForeverSetBuilderFrame
    panel:Show()
    local run = panel.runWindow
    run.info.set,run.info.state = {},{stock={[3385]=2}}
    run:Show(); Click(run.stock); Click(run.queueStock); Click(run.shopping)
    local priceBox = run.rows[1].price
    priceBox:SetText("3.1415")
    assert(FP.ShoppingScanPending() and run.plan.unknown==1)
    local recipe = browser.Search(browser.FindBook("Enchanting"), "20034")[1]
    assert(browser.AddToShopping(recipe, browser.Materials(recipe), {14344,12811}, 1))
    FP.ahOpen=true
    C_AuctionHouse={
        IsThrottledMessageSystemReady=function() return true end,
        GetItemKeyInfo=function() return {isCommodity=true} end,
        SendSearchQuery=function() end,
        HasFullCommoditySearchResults=function() return true end,
        GetNumCommoditySearchResults=function() return 1 end,
        GetCommoditySearchResultInfo=function() return {quantity=10,unitPrice=125} end,
    }
    FP.BeginScanVisit()
    CLOCK=CLOCK+1; FP.AutoScanTick()
    local job=assert(FP.scanner.job)
    assert(job.scope=="shopping" and #job.targets==3)
    for _,target in ipairs(job.targets) do
        assert(job.sent and job.current==target)
        FP.SearchEvent(target.itemID,true)
        CLOCK=CLOCK+1; FP.ScanTick()
    end
    assert(job.completed and job.done==3 and not FP.ShoppingScanPending())
    assert(run.plan.subtotal==250 and run.plan.unknown==0 and priceBox:GetText()=="3.1415")
    assert(browser.MaterialQuote(browser.Materials(recipe))==750)
    assert(orders.Estimate({[14344]=4,[12811]=2})==750)
    assert(plans.Price(plans.Market(),14344,4)==500)
    save(3385,nil);FP.Refresh()
    assert(run.plan.unknown==1 and priceBox:GetText()=="3.1415")
    local enchant = browser.Search(browser.FindBook("Enchanting"), "7428")[1]
    assert(enchant.id==7428 and browser.AddToShopping(enchant, browser.Materials(enchant), {10938}, 3))
    CLOCK=CLOCK+1; FP.AutoScanTick()
    local scan=assert(FP.scanner.job)
    local scanned={}
    for _,target in ipairs(scan.targets) do
        assert(scan.current==target and not scanned[target.itemID])
        scanned[target.itemID]=true
        FP.SearchEvent(target.itemID,true)
        CLOCK=CLOCK+1; FP.ScanTick()
    end
    assert(scanned[10938] and scanned[10939] and scan.completed)
    local lesser=FP.BuildShoppingList().byID[10938]
    assert(lesser.missing==3 and lesser.conversion.buy==1 and lesser.conversion.savings==250)
    assert(browser.MaterialQuote(browser.Materials(enchant))==125, "Per-craft quotes keep the actual reagent")
""")
print("Verified a joint shopping scan, live Set Builder budget and quotes across all four pricing integrations.")
