# Forever Profession Browser

Open **Recipe Browser** using the book tab on the right edge of WoW Forever’s Professions window. Choose a profession from the dropdown, search the illustrated recipe list on the left, and select a recipe to see its materials on the right. Switching tabs keeps your place in the catalogue.

The minimap book also opens the browser. Right-click it or type `/fpb enchanting` to jump to Enchanting. Drag the minimap book to reposition it.

Choose **Filters** beside the profession selector to browse without a name. In Enchanting, choose **Enchant target → Wrist** and **Stat bonus → Stamina** for compatible wrist enchants. Target filters also cover crafted oils, armor kits and scopes. In Blacksmithing, try **Crafted item type → Plate** and **Equipment slot → Head**, or choose **Two-Handed Axes** for weapons. The category menu also covers non-equipment recipes such as potions, food and bags.

**Required level** is the character level needed to use the crafted item. **Item level** is the output’s own level. Enter a minimum, a maximum, or both. For a level 19 character, enter **19** in the **Required level** maximum. Both ranges and **Item quality** apply to crafted outputs. Direct enchants can be found by target, stat and recipe category. **Stat bonus** uses the catalogue’s listed item stats and fixed enchant bonuses.

Select multiple choices in one group to include any of them. Choices from different groups combine with each other and the search box. **Recipe knowledge**, **Can craft now**, and **Can give a skill point** use your character’s spellbook and the client’s crafting information. **Clear all filters** restores the full range and keeps your search text. Switching professions starts with fresh filters.

Hover over a recipe or ingredient for its game tooltip. **Shift-click** a recipe, its output, or an ingredient to fill the auction house search box. Recipes that apply an enchant directly use the recipe name. When the auction house is closed, the most recent Shift-click fills the box the next time you open it during this session. Press **Search** when ready.

With **Forever Profit** enabled, set **Crafts** and choose **Add to shopping** to request the required ingredients, even for an unlearned profession. When ingredients are interchangeable, click the one you want. The check mark shows the choice used for pricing and shopping. The initial choice is the first option in the schematic. Optional reagents are excluded. **Shopping list** opens Profit, where owned stock and incoming purchases count toward the request. Use **Find on AH** for the missing quantity or **Clear browser request** on a material to remove its requested quantity.

Choose **Open in crafting page** to switch to Blizzard’s native recipe selection when the client can open that trade skill. Click the overview tab to see your profession ranks, or a learned profession’s tab to return to crafting.

## Recipe coverage

The bundled catalogue uses the English client tables for WoW Forever **1.60.1.71309**. It includes named recipes in the profession categories, plus uncategorized profession abilities with reagents or a crafted output. Gathering and class-specific skill lines appear when they have entries. Enchants that apply directly to equipment have their own entries and materials. The client’s live schematic takes precedence when available. Server-only recipes and future additions may require a data update.

The generator reads the SkillLine, SkillLineAbility, TradeSkillCategory, SpellName, SpellReagents, SpellEffect, SpellEquippedItems, SpellItemEnchantment, Item, ItemSparse, ItemSubClass, ItemEffect and ItemXItemEffect CSV exports for the same build. The browser requests missing output levels and quality from the live item cache. Run `python tools/build_profession_browser.py <build-directory>` from the addon checkout to regenerate the catalogue. [Profession abilities](https://wago.tools/db2/SkillLineAbility?build=1.60.1.71309) · [Reagents](https://wago.tools/db2/SpellReagents?build=1.60.1.71309)
