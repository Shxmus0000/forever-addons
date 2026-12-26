"""Run from the workspace: python addons/tests/run_tests.py.

Uses a workspace-local Lupa installation and its Lua 5.1 runtime (WoW syntax).
Install test dependency: python -m pip install --target work/lua-test-runtime lupa
"""
from pathlib import Path
import sys
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
ref = ROOT / "work/profession-profit-reference"
required = ("Blizzard_AuctionHouseFrame.lua", "Blizzard_AuctionHouseCommoditiesBuyFrame.lua", "Blizzard_AuctionHouseItemList.lua",
            "Blizzard_AuctionHouseCommoditiesList.lua", "Blizzard_AuctionHouseUtil.lua",
            "Blizzard_ProfessionsRecipeList.lua", "ScrollUtil.lua", "Blizzard_AuctionHouseItemSellFrame.lua",
            "TreeListDataProvider.lua", "Blizzard_Professions.lua", "Camelot_Blizzard_Professions.lua", "TooltipDataHandler.lua", "UiMapPoint.lua", "Blizzard_AuctionHouseTableBuilder.lua",
            "Blizzard_ProfessionsCrafting.lua", "Blizzard_ProfessionsFrame.lua", "Blizzard_AuctionHouseBuyDialog.lua",
            "SharedUIPanelTemplates.lua", "SharedUIPanelTemplates.xml", "Blizzard_AuctionHouseTab.lua", "ContainerFrame.lua",
            "Blizzard_AuctionHouseBrowseResultsFrame.lua", "Blizzard_AuctionHouseSearchBar.lua", "TableBuilder.lua", "Blizzard_AuctionHouseCategoriesList.lua", "SecureTemplates.lua", "Blizzard_ProfessionsTransaction.lua", "Mainline_GameDialogDefs.lua", "GameDialogDefs.lua")
if any(not (ref / name).exists() for name in required):
    raise SystemExit("Fetch the native UI test references first: run addons/tools/fetch_reference.py, then --professions, --ui, --selling, --filters, --tooltips, --maps, --payouts, --tabs, --auction-filter, --disenchant-queue and --enchant-queue.")
sys.path.insert(0, str(ROOT / "work" / "lua-test-runtime"))
from lupa.lua51 import LuaRuntime

lua = LuaRuntime(unpack_returned_tuples=True)
lua.execute((ROOT / "addons/tests/wow_mock.lua").read_text(encoding="utf-8"))

addon = ROOT / "addons" / "ForeverProfit"
manifest = (addon / "ForeverProfit.toc").read_text()
loader = lua.eval("function(source, name) local f, err = loadstring(source, name); assert(f, err); f('ForeverProfit', FP) end")
for name in manifest.splitlines():
    if name.endswith(".lua"):
        loader((addon / name).read_text(encoding="utf-8"), name)
    elif name.endswith(".xml"):
        tree = ET.parse(addon / name)
        for frame in tree.getroot():
            assert frame.get("virtual") == "true"
            assert lua.globals()[frame.get("mixin")] is not None, f"Missing XML mixin: {name}"

# Run native-tab integration against Blizzard's actual exported SetDisplayMode body
# when the optional developer reference is present, not just a reimplementation.
reference = ROOT / "work/profession-profit-reference/Blizzard_AuctionHouseFrame.lua"
if reference.exists():
    text = reference.read_text(encoding="utf-8")
    start = text.index("function AuctionHouseFrameMixin:SetDisplayMode(displayMode)")
    end = text.index("function AuctionHouseFrameMixin:GetDisplayMode()", start)
    lua.execute("AuctionHouseFrameMixin = {}; AuctionHouseFrameDialogs = {}; AuctionHouseFramePopups = {}")
    lua.execute(text[start:end])
    lua.execute("REAL_SET_DISPLAY_MODE = AuctionHouseFrameMixin.SetDisplayMode")
    start = text.index("function AuctionHouseFrameMixin:StartItemBuyout(")
    end = text.index("function AuctionHouseFrameMixin:SetSearchText(", start)
    lua.execute(text[start:end])
    lua.execute("REAL_START_ITEM_BUYOUT=AuctionHouseFrameMixin.StartItemBuyout; REAL_START_ITEM_PURCHASE=AuctionHouseFrameMixin.StartItemPurchase")
    start = text.index("local function BuyoutDialogOnAccept(")
    end = text.index("local function BuyoutDialogOnEvent(", start)
    lua.execute(text[start:end] + "\nREAL_BUYOUT_ACCEPT=BuyoutDialogOnAccept")

# Exercise the native commodity quantity/event logic and profession row callback contract.
ref = ROOT / "work/profession-profit-reference"
def native_block(filename, start, end):
    text = (ref / filename).read_text(encoding="utf-8")
    return text[text.index(start):text.index(end, text.index(start))]

# Exercise the client's bag identity, title updates, sizing and bottom-up grid anchors.
lua.execute("local ContainerFrameMixin, ContainerFrameBackpackMixin, ContainerFrameCombinedBagsMixin = {}, {}, {}; "
    "local NineSliceUtil = {UpdateCornerCropping=function() end}; local AnchorUtil = {CreateAnchor=function(...) return {...} end};\n" +
    native_block("ContainerFrame.lua", "function ContainerFrameMixin:GetBagID()", "function ContainerFrameMixin:GetContainedBagIDs(") +
    native_block("ContainerFrame.lua", "function ContainerFrameMixin:UpdateName()", "function ContainerFrameMixin:GetBackgroundColor()") +
    native_block("ContainerFrame.lua", "function ContainerFrameMixin:UpdateFrameSize()", "function ContainerFrameMixin:GetAnchorLayout()") +
    native_block("ContainerFrame.lua", "function ContainerFrameBackpackMixin:GetInitialItemAnchor()", "function ContainerFrameBackpackMixin:GetPaddingHeight()") +
    native_block("ContainerFrame.lua", "function ContainerFrameCombinedBagsMixin:GetInitialItemAnchor()", "function ContainerFrameCombinedBagsMixin:OnTokenWatchChanged()") +
    "\nNATIVE_BAG_ID=ContainerFrameMixin.GetBagID; NATIVE_BAG_NAME=ContainerFrameMixin.UpdateName; "
    "NATIVE_BAG_SIZE=ContainerFrameMixin.UpdateFrameSize; NATIVE_BACKPACK_ANCHOR=ContainerFrameBackpackMixin.GetInitialItemAnchor; "
    "NATIVE_COMBINED_ANCHOR=ContainerFrameCombinedBagsMixin.GetInitialItemAnchor")

# Exercise the actual secure spell action and item-targeting handler. API stubs
# in the fixture assert that both calls occur inside one simulated player click.
lua.execute("local SECURE_ACTIONS={};\n" + native_block("SecureTemplates.lua",
    "SECURE_ACTIONS.spell =", "SECURE_ACTIONS.toy =") + native_block("SecureTemplates.lua",
    "local PRESS_TYPE_DOWN =", "function SecureUnitButton_OnLoad("))

# Test actual native tab widths, text/texture selection and late OnShow resizing.
# The old approximation omitted 20px of side padding and all artwork overhangs.
lua.execute("local TAB_SIDES_PADDING=20;\n" + native_block("SharedUIPanelTemplates.lua",
    "function PanelTemplates_TabResize(", "function PanelTemplates_ResizeTabsToFit("))
lua.execute("local function GetAppropriateTooltip() return {IsOwned=function() return false end} end;\n" +
    native_block("SharedUIPanelTemplates.lua", "function PanelTemplates_DeselectTab(", "function PanelTemplates_SetDisabledTabState(") +
    "\nREAL_SELECT_TAB=PanelTemplates_SelectTab; REAL_DESELECT_TAB=PanelTemplates_DeselectTab")
lua.execute((ref / "Blizzard_AuctionHouseTab.lua").read_text(encoding="utf-8").split("AuctionHouseFrameTopTabMixin =", 1)[0])
lua.execute("REAL_AH_TAB_SHOW=AuctionHouseFrameTabMixin.OnShow")
ns = {"ui": "http://www.blizzard.com/wow/ui/"}
tab_xml = ET.parse(ref / "SharedUIPanelTemplates.xml").getroot().find("ui:Button[@name='PanelTabButtonTemplate']", ns)
lua.globals().NATIVE_TAB_FRAME_HEIGHT = float(tab_xml.find("ui:Size", ns).attrib["y"])
anchors = {}
for texture in tab_xml.findall("ui:Layers/ui:Layer/ui:Texture", ns):
    anchor = texture.find("ui:Anchors/ui:Anchor", ns)
    if anchor is not None and "x" in anchor.attrib:
        anchors[texture.attrib["parentKey"]] = lua.table_from({"point": anchor.attrib["point"], "x": float(anchor.attrib["x"])})
lua.globals().NATIVE_TAB_ANCHORS = lua.table_from(anchors)

lua.execute(native_block("Blizzard_AuctionHouseFrame.lua", "function AuctionHouseFrameMixin:StartCommoditiesPurchase(",
    "function AuctionHouseFrameMixin:StartItemBid("))
lua.execute("REAL_START_COMMODITY_BUY=AuctionHouseFrameMixin.StartCommoditiesPurchase; AuctionHouseBuyDialogMixin={}")
lua.execute("local BuyState={Purchasing=1,Waiting=2};\n" + native_block("Blizzard_AuctionHouseBuyDialog.lua",
    "function AuctionHouseBuyDialogMixin:BuyNow()", "function AuctionHouseBuyDialogMixin:Cancel()"))
lua.execute("REAL_COMMODITY_BUY_NOW=AuctionHouseBuyDialogMixin.BuyNow")
lua.execute("AuctionHouseFrameMixin.Event = {CommoditiesQuantitySelectionChanged='Quantity'}")
lua.execute("AuctionHouseItemListMixin={}")
lua.execute(native_block("Blizzard_AuctionHouseItemList.lua", "function AuctionHouseItemListMixin:OnShow()",
    "function AuctionHouseItemListMixin:OnUpdate("))
lua.execute("REAL_ITEM_LIST_SHOW=AuctionHouseItemListMixin.OnShow")
lua.execute(native_block("Blizzard_AuctionHouseCommoditiesBuyFrame.lua",
    "AuctionHouseCommoditiesBuyDisplayMixin = {};", "AuctionHouseCommoditiesBuyFrameMixin ="))
lua.execute("AuctionHouseCommoditiesBuyListMixin={}; AuctionHouseUtil={SanitizeAuctionHousePrice=function(n) return n end}")
lua.execute(native_block("Blizzard_AuctionHouseCommoditiesList.lua",
    "function AuctionHouseCommoditiesBuyListMixin:SetQuantitySelected(quantity)",
    "function AuctionHouseCommoditiesBuyListMixin:OnShow()"))
lua.execute(native_block("Blizzard_AuctionHouseUtil.lua",
    "function AuctionHouseUtil.AggregateSearchResultsByQuantity(itemID, quantity)",
    "function AuctionHouseUtil.AggregateCommoditySearchResultsByMaxPrice"))
lua.execute("ScrollBoxListMixin={Event={OnInitializedFrame='Initialized'}}; ScrollUtil={}")
lua.execute(native_block("ScrollUtil.lua", "function ScrollUtil.AddInitializedFrameCallback(",
    "function ScrollUtil.AddAcquiredFrameCallback("))
extent = native_block("Blizzard_ProfessionsRecipeList.lua", "view:SetElementExtentCalculator(function(dataIndex, node)",
    "ScrollUtil.InitScrollBoxListWithScrollBar(")
lua.execute(extent.replace("view:SetElementExtentCalculator(", "REAL_RECIPE_EXTENT = ", 1).rsplit(");", 1)[0])
lua.execute("AuctionHouseItemSellFrameMixin={}")
lua.execute(native_block("Blizzard_AuctionHouseItemSellFrame.lua", "function AuctionHouseItemSellFrameMixin:UpdatePriceSelection()",
    "function AuctionHouseItemSellFrameMixin:InitializeItemSellList()"))
lua.execute("REAL_ITEM_PRICE_SELECTION=AuctionHouseItemSellFrameMixin.UpdatePriceSelection")
lua.execute("TooltipDataHandlerMixin={}")
lua.execute(native_block("TooltipDataHandler.lua", "function CreateBaseTooltipInfo(", "TooltipDataHandlerMixin ="))
lua.execute(native_block("TooltipDataHandler.lua", "function TooltipDataHandlerMixin:ProcessInfo(", "function TooltipDataHandlerMixin:ProcessLines("))
lua.execute(native_block("TooltipDataHandler.lua", "function TooltipDataHandlerMixin:RebuildFromTooltipInfo(", "local function CheckAllowSecretArguments("))
lua.execute(native_block("TooltipDataHandler.lua", "function TooltipDataHandlerMixin:ClearHandlerInfo(", "function TooltipDataHandlerMixin:RebuildFromTooltipInfo("))
lua.execute((ref / "UiMapPoint.lua").read_text(encoding="utf-8"))
lua.execute("REAL_UI_MAP_POINT=UiMapPoint")
lua.execute("AuctionHouseTableCellTimeLeftMixin={}")
lua.execute(native_block("Blizzard_AuctionHouseTableBuilder.lua", "function AuctionHouseTableCellTimeLeftMixin:GetTimeLeftSeconds()",
    "function AuctionHouseTableCellTimeLeftMixin:GetTooltipText()"))

# Source-switch regressions use the native selection fallback and frame refresh,
# including a foreign recipe absent from the returning player's data provider.
lua.execute("ProfessionsCraftingPageMixin={}; ProfessionsMixin={}; ProfessionsRecipeListMixin={}")
lua.execute(native_block("Blizzard_ProfessionsCrafting.lua", "local function FindFirstRecipe(",
    "function ProfessionsCraftingPageMixin:GetSchematicWidth("))
lua.execute(native_block("Blizzard_ProfessionsCrafting.lua", "function ProfessionsCraftingPageMixin:Reset()",
    "function ProfessionsCraftingPageMixin:GetDesiredPageWidth()"))
lua.execute(native_block("Blizzard_ProfessionsFrame.lua", "function ProfessionsMixin:SetProfessionInfo(",
    "local recipeTabName ="))
lua.execute(native_block("Blizzard_ProfessionsRecipeList.lua", "function ProfessionsRecipeListMixin:ProfessionChanged()",
    "ProfessionsRecipeListCategoryMixin ="))

lua.execute("ProfessionsRecipeTransactionMixin={};\n" + native_block("Blizzard_ProfessionsTransaction.lua",
    "function ProfessionsRecipeTransactionMixin:CraftEnchant(", "function ProfessionsRecipeTransactionMixin:CraftSalvage("))
lua.execute("REAL_CRAFT_ENCHANT=ProfessionsRecipeTransactionMixin.CraftEnchant")
lua.execute("local FailValidationReason={Cooldown=1,InsufficientReagents=2,DependentReagentMissing=3,Disabled=4,Requirement=5,LockedReagentSlot=6,RecraftOptionalReagentLimit=7};\n" +
    native_block("Blizzard_ProfessionsCrafting.lua", "function ProfessionsCraftingPageMixin:ValidateCraftRequirements(", "local function DoesEnchantTargetSupportStacks("))
lua.execute("REAL_ENCHANT_REQUIREMENTS=ProfessionsCraftingPageMixin.ValidateCraftRequirements;StaticPopupDialogs=StaticPopupDialogs or {}")
lua.execute(native_block("Mainline_GameDialogDefs.lua", 'StaticPopupDialogs["REPLACE_TRADESKILL_ENCHANT"] =', 'StaticPopupDialogs["CONFIRM_BLOCK_FRIEND"] ='))
lua.execute('REAL_REPLACE_ENCHANT_ACCEPT=StaticPopupDialogs["REPLACE_TRADESKILL_ENCHANT"].OnAccept')
lua.execute(native_block("GameDialogDefs.lua", 'StaticPopupDialogs["REPLACE_ENCHANT"] =', 'StaticPopupDialogs["TRADE_REPLACE_ENCHANT"] ='))
lua.execute('REAL_LEGACY_REPLACE_ENCHANT_ACCEPT=StaticPopupDialogs["REPLACE_ENCHANT"].OnAccept')

for name in ("profit_tests.lua", "sales_tests.lua", "deposit_model_tests.lua", "profession_tests.lua", "scanner_tests.lua", "auto_scan_tests.lua", "ui_tests.lua",
             "shopping_ui_tests.lua", "profession_ui_tests.lua", "profit_display_tests.lua", "selling_tests.lua", "profession_workflow_tests.lua", "disenchant_tests.lua", "profession_filter_tests.lua", "inventory_ledger_sourcing_tests.lua", "planning_tests.lua", "recipe_market_tests.lua", "shopping_flow_tests.lua", "workflow_tests.lua", "mail_reconcile_tests.lua", "scan_order_tests.lua", "bag_tooltip_tests.lua", "first_sale_tests.lua", "vendor_tests.lua", "payout_tests.lua", "mailbox_gold_tests.lua", "cancel_batch_tests.lua", "essence_selling_tests.lua", "layout_tests.lua", "profession_source_tests.lua", "cleanup_tests.lua", "vendor_deals_tests.lua", "disenchant_deals_tests.lua"):
    if name == "profession_filter_tests.lua":
        lua.execute((ROOT / "addons/tests/profession_filter_mock.lua").read_text(encoding="utf-8"))
        lua.execute((ref / "TreeListDataProvider.lua").read_text(encoding="utf-8"))
        lua.execute(native_block("Blizzard_Professions.lua", "local function SortRootData(", "local function GetBestQualityCVar("))
        lua.execute((ref / "Camelot_Blizzard_Professions.lua").read_text(encoding="utf-8"))
        lua.execute(native_block("Blizzard_Professions.lua", "function Professions.InitFilterMenu(", "function Professions.OnRecipeListSearchTextChanged("))
    lua.execute((ROOT / "addons/tests" / name).read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/auction_identity_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/profession_inline_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/profession_list_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/scan_recovery_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/display_launcher_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/scan_isolation_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/full_scan_metadata_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/disenchant_buy_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/vendor_buy_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/selling_side_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/bag_values_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/deals_ui_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/shopping_layout_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/essence_shopping_tests.lua").read_text(encoding="utf-8"), name="essence_shopping_tests.lua")
lua.execute((ROOT / "addons/tests/auction_buy_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/disenchant_tooltip_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/deal_availability_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/scan_durability_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/scan_progress_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/commodity_undercut_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/full_scan_resilience_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/undercut_integrity_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/buy_tooltip_eligibility_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/disenchant_restriction_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/tooltip_style_skill_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/deal_rescan_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/live_deals_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/live_buy_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/disenchant_browse_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/potential_payout_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/combined_payout_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/auction_navigation_tests.lua").read_text(encoding="utf-8"))
lua.execute("AuctionHouseSortOrderSystemMixin={}; AuctionHouseSystemMixin={}; AUCTION_HOUSE_DEFAULT_FILTERS={}")
lua.execute((ref / "Blizzard_AuctionHouseBrowseResultsFrame.lua").read_text(encoding="utf-8"))
lua.execute((ref / "Blizzard_AuctionHouseSearchBar.lua").read_text(encoding="utf-8"))
lua.execute(native_block("Blizzard_AuctionHouseItemList.lua", "function AuctionHouseItemListMixin:SetDataProvider(", "-- quantityFunc:"))
lua.execute(native_block("Blizzard_AuctionHouseItemList.lua", "function AuctionHouseItemListMixin:SetRefreshCallback(", "function AuctionHouseItemListMixin:UpdateTableBuilderLayout("))
exec((ROOT / "addons/tests/auction_search_native.py").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/auction_search_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/recipe_disenchant_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/recipe_sort_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/wishlist_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/mailbox_performance_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/performance_audit_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/buy_speed_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/scan_interaction_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/buy_chain_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/disenchant_queue_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/enchant_queue_tests.lua").read_text(encoding="utf-8"))
lua.execute((ROOT / "addons/tests/theme_tests.lua").read_text(encoding="utf-8"))
# The strict mock exposes one event dispatcher at a time. Load and initialize
# the companion with its own dispatcher, then return auction receipts to the host.
lua.execute("PLAN_HOST_EVENTS=events.dispatch; getmetatable(UIParent).__index.SetNumeric=function() end")
plans = ROOT / "addons/ForeverProfessionPlans"
plan_ns = lua.table()
for name in (plans / "ForeverProfessionPlans.toc").read_text().splitlines():
    if name.endswith(".lua"):
        lua.execute((plans / name).read_text(encoding="utf-8"), plans.name, plan_ns, name=name)
lua.execute("PLAN_EVENTS=events.dispatch; PLAN_EVENTS(nil,'ADDON_LOADED','ForeverProfessionPlans'); events.dispatch=PLAN_HOST_EVENTS")
lua.execute((ROOT / "addons/tests/profession_checkout_tests.lua").read_text(encoding="utf-8"), plan_ns,
            name="profession_checkout_tests.lua")
lua.execute("io.flush()")
print(f"\n{lua.globals().TEST_COUNT} tests passed under Lua 5.1. All addon modules loaded.", flush=True)
