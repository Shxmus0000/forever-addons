"""Download the specific exported Blizzard UI files used for API verification."""
import json
import sys
from pathlib import Path
from urllib.request import Request, urlopen

root = Path(__file__).resolve().parents[2] / "work" / "profession-profit-reference"
root.mkdir(parents=True, exist_ok=True)
repo = "reckhou/WoWBlzCode"
headers = {"User-Agent": "ForeverProfit-development"}

def read(url):
    with urlopen(Request(url, headers=headers), timeout=40) as response:
        return response.read()

tree = json.loads(read(f"https://api.github.com/repos/{repo}/git/trees/main?recursive=1"))
(root / "reference-tree.json").write_text(json.dumps(tree), encoding="utf-8")
names = {"Blizzard_AuctionHouseFrame.lua", "Blizzard_AuctionHouseFrame.xml",
         "Blizzard_AuctionHouseBuySystem.lua", "Blizzard_AuctionHouseBuySystem.xml",
         "Blizzard_AuctionHouseItemList.lua", "Blizzard_AuctionHouseSearchBar.lua",
         "Blizzard_AuctionHouseBuyDisplay.lua", "Blizzard_AuctionHouseUtil.lua",
         "Blizzard_AuctionHouseUI.toc", "Blizzard_AuctionHouseTab.lua", "Blizzard_AuctionHouseTab.xml",
         "Blizzard_AuctionHouseItemBuyFrame.lua", "Blizzard_AuctionHouseCommoditiesBuyFrame.lua", "Blizzard_AuctionHouseBuyDialog.lua"}
if "--professions" in sys.argv:
    names = {"TradeSkillUIDocumentation.lua", "TradeSkillUITypesDocumentation.lua",
             "SkillInfoDocumentation.lua", "SpellBookDocumentation.lua", "Blizzard_ProfessionsFrame.lua",
             "Blizzard_ProfessionsUtil.lua", "Blizzard_ProfessionsRecipeList.lua",
             "Blizzard_ProfessionsRecipeList.xml", "Blizzard_ProfessionsCrafting.lua",
             "ProfessionsUtil.lua", "Blizzard_ProfessionsRecipeLoader.lua"}
if "--selling" in sys.argv:
    names = {"AuctionHouseDocumentation.lua", "ContainerDocumentation.lua", "ItemLocation.lua",
             "Blizzard_AuctionHouseSellFrame.lua", "Blizzard_AuctionHouseCommoditiesSellFrame.lua",
             "Blizzard_AuctionHouseItemSellFrame.lua", "Blizzard_AuctionHouseSellFrame.xml",
             "Blizzard_AuctionHouseAuctionsFrame.lua", "Blizzard_AuctionHouseOwnedAuctionsList.lua",
             "Blizzard_AuctionHouseItemList.lua", "Blizzard_AuctionHouseCommoditiesList.lua",
             "LootFrameDocumentation.lua", "UnitDocumentation.lua"}
if "--economy" in sys.argv:
    names = {"BankDocumentation.lua", "MailInfoDocumentation.lua", "MailFrame.lua",
             "MerchantFrameDocumentation.lua", "ItemDocumentation.lua", "TradeSkillUITypesDocumentation.lua"}
if "--planning" in sys.argv:
    names = {"SimpleLineAPIDocumentation.lua", "PowerDependencyLine.lua", "LootFrame.lua", "TrainerUI.lua",
             "TrainerUI_Camelot.lua", "TradeSkillUITypesDocumentation.lua", "Blizzard_ProfessionsRecipeSchematicForm.lua"}
if "--recipe-market" in sys.argv:
    names = {"TooltipInfoDocumentation.lua", "TooltipInfoSharedDocumentation.lua", "TooltipDataRules.lua",
             "Blizzard_AuctionHouseBrowseResultsFrame.lua", "AuctionHouseDocumentation.lua", "ItemDocumentation.lua"}
if "--tooltips" in sys.argv:
    names = {"TooltipDataHandler.lua", "TooltipUtil.lua", "GameTooltip.lua", "ContainerFrame.lua"}
if "--ui" in sys.argv:
    names = {"Blizzard_AuctionHouseCommoditiesList.lua", "ScrollBoxListView.lua", "ScrollBox.lua", "ScrollBoxLinearView.lua",
             "ScrollUtil.lua", "Blizzard_ProfessionsRecipeSchematicForm.lua", "Blizzard_ProfessionsCrafting.xml"}
if "--filters" in sys.argv:
    names = {"Blizzard_Professions.lua", "TreeListDataProvider.lua", "Menu.lua"}
if "--maps" in sys.argv:
    names = {"MapDocumentation.lua", "UiMapPoint.lua", "MapUtil.lua", "WorldMapFrame.lua",
             "SuperTrackManagerDocumentation.lua", "SuperTrackManagerSharedDocumentation.lua",
             "WaypointLocationDataProvider.lua", "MerchantFrame.lua"}
if "--payouts" in sys.argv:
    names = {"AuctionHouseDocumentation.lua", "Blizzard_AuctionHouseAuctionsFrame.lua",
             "Blizzard_AuctionHouseTableBuilder.lua", "Blizzard_AuctionHouseUtil.lua", "MailFrame.lua"}
if "--layout" in sys.argv:
    names = {"UIParentPanelManager.lua", "SimpleRegionAPIDocumentation.lua", "SimpleFrameAPIDocumentation.lua",
             "Blizzard_ProfessionsFrame.lua", "Blizzard_ProfessionsFrame.xml", "Blizzard_AuctionHouseFrame.xml"}
if "--tabs" in sys.argv:
    names = {"SharedUIPanelTemplates.lua", "SharedUIPanelTemplates.xml", "Blizzard_AuctionHouseTab.lua", "Blizzard_AuctionHouseTab.xml"}
if "--disenchant-queue" in sys.argv:
    names = {"SecureTemplates.lua", "SecureTemplates.xml", "ItemDocumentation.lua", "ContainerDocumentation.lua", "SpellDocumentation.lua"}
if "--enchant-queue" in sys.argv:
    names = {"Blizzard_ProfessionsTransaction.lua", "GameDialogDefs.lua", "Item.lua"}
if "--auction-filter" in sys.argv:
    names = {"Blizzard_AuctionHouseBrowseResultsFrame.lua", "Blizzard_AuctionHouseBrowseResultsFrame.xml",
             "Blizzard_AuctionHouseSearchBar.lua", "Blizzard_AuctionHouseSearchBar.xml", "Blizzard_AuctionHouseItemList.lua",
             "Blizzard_AuctionHouseTableBuilder.lua", "TableBuilder.lua", "Blizzard_AuctionHouseCategoriesList.lua"}
for item in tree["tree"]:
    path = item["path"]
    if path.startswith("Forever/") and Path(path).name in names:
        if "--auction-filter" in sys.argv and Path(path).name == "Blizzard_AuctionHouseCategoriesList.lua" and "/Shared/" not in path:
            continue
        content = read(f"https://raw.githubusercontent.com/{repo}/main/{path}")
        name = Path(path).name
        if "--enchant-queue" in sys.argv and name == "GameDialogDefs.lua" and "/Blizzard_StaticPopup_Game/" in path:
            parent = Path(path).parent.name
            if parent != "Blizzard_StaticPopup_Game": name = parent + "_" + name
        if "--tooltips" in sys.argv and "/Camelot/" in path:
            name = "Camelot_" + name
        elif ("--tooltips" in sys.argv or "--maps" in sys.argv) and "/Vanilla/" in path:
            name = "Vanilla_" + name
        if ("--professions" in sys.argv or "--filters" in sys.argv or "--layout" in sys.argv or "--tabs" in sys.argv) and "/Camelot/" in path:
            name = "Camelot_" + name
        (root / name).write_bytes(content)
        print(name, len(content), path)
