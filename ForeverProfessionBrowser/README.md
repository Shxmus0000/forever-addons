# Forever Profession Browser

Open **Recipe Browser** using the book tab on the right edge of WoW Forever’s Professions window. Choose a profession from the dropdown, search the illustrated recipe list on the left, and select a recipe to see its materials on the right. Switching tabs keeps your place in the catalogue.

The minimap book also opens the browser. Right-click it or type `/fpb enchanting` to jump to Enchanting. Drag the minimap book to reposition it.

Hover over a recipe or ingredient for its game tooltip. **Shift-click** a recipe, its output, or an ingredient to fill the auction house search box. Recipes that apply an enchant directly use the recipe name. When the auction house is closed, the most recent Shift-click fills the box the next time you open it during this session. Press **Search** when ready.

With **Forever Profit** enabled, set **Crafts** and choose **Add to shopping** to request the required ingredients, even for an unlearned profession. When ingredients are interchangeable, click the one you want. The check mark shows the choice used for pricing and shopping. The initial choice is the first option in the schematic. Optional reagents are excluded. **Shopping list** opens Profit, where owned stock and incoming purchases count toward the request. Use **Find on AH** for the missing quantity or **Clear browser request** on a material to remove its requested quantity.

Choose **Open in crafting page** to switch to Blizzard’s native recipe selection when the client can open that trade skill. Click the overview tab to see your profession ranks, or a learned profession’s tab to return to crafting.

## Recipe coverage

The bundled catalogue uses the English client tables for WoW Forever **1.60.1.71309**. It includes named recipes in the profession categories, plus uncategorized profession abilities with reagents or a crafted output. Gathering and class-specific skill lines appear when they have entries. Enchants that apply directly to equipment have their own entries and materials. The client’s live schematic takes precedence when available. Server-only recipes and future additions may require a data update.

The generator reads the SkillLine, SkillLineAbility, TradeSkillCategory, SpellName, SpellReagents, SpellEffect and ItemSparse CSV exports for the same build. Run `python tools/build_profession_browser.py <build-directory>` from the addon checkout to regenerate the catalogue. [Profession abilities](https://wago.tools/db2/SkillLineAbility?build=1.60.1.71309) · [Reagents](https://wago.tools/db2/SpellReagents?build=1.60.1.71309)
