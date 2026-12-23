# Forever Profession Browser

Open **Recipe Browser** using the book tab on the right edge of WoW Forever’s Professions window. Choose a profession from the dropdown, search the illustrated recipe list on the left, and select a recipe to see its materials on the right. Switching tabs keeps your place in the catalogue.

The minimap book also opens the browser. Right-click it or type `/fpb enchanting` to jump to Enchanting. Drag the minimap book to reposition it.

Choose **Filters** beside the profession selector to browse without a name. In Enchanting, choose **Enchant target → Wrist** and **Stat bonus → Stamina** for compatible wrist enchants. Target filters also cover crafted oils, armor kits and scopes. In Blacksmithing, try **Crafted item type → Plate** and **Equipment slot → Head**, or choose **Two-Handed Axes** for weapons. The category menu also covers non-equipment recipes such as potions, food and bags.

For crafted gear, **Required level** is the character level needed to use it. **Item level** is the output’s own level. Enter a minimum, a maximum, or both. **Item quality** filters crafted outputs. **Stat bonus** uses listed item stats and fixed enchant bonuses.

**To enchant a specific item**, open `/fpb enchanting` and select **Choose an item to enchant → Equipped** or **Bags**. Pick your bracers or weapon. The browser uses your character’s current level and the selected piece’s actual item level. To plan for level 19, enter **19** in the **Wearer level** maximum. You can still narrow the list by stat and add a result’s materials to shopping. Choose **Any item** to clear the selection.

**Game-checked target** means WoW accepted that exact item as a target for the displayed direct enchant. **Catalogue match** uses the recorded equipment class, subclass, slot and level restrictions. This also covers enchants applied with a crafted item, such as oils, scopes and armor kits. To browse before you own the piece, pick **Filters → Enchant target**, enter the wearer level, and enter the piece’s item level in both **Gear ilvl** fields for an exact match.

Ordinary enchants can come from another enchanter. The four personal Grand weapon enchants require the owner’s Enchanting 280. With a specific piece selected, the browser checks the character’s actual profession rank for personal requirements. Necklace enchants appear for level-19 wearers, including +5 Agility. Their eligibility follows the client equipment, wearer and item-level restrictions. [Client enchant restrictions](https://wago.tools/db2/SpellItemEnchantment?build=1.60.1.71346) · [Scope, oil and armor kit observations](https://forevertwinking.com/guides/twink-armor-kits-oils-scopes)

Select multiple choices in one group to include any of them. Choices from different groups combine with each other and the search box. **Recipe knowledge**, **Can craft now**, and **Can give a skill point** use your character’s spellbook and the client’s crafting information. **Clear all filters** restores the full range and keeps your search text. Switching professions starts with fresh filters.

Hover over a recipe output or reagent to see its item icon and native tooltip. Forever Profit adds the AH sale price, per-item AH craft cost and disenchant materials with their chances and values when available. Forever Set Builder adds the score for eligible gear. Hold **Shift** for the companion addons’ breakdowns. Direct enchants show their spell tooltip.

When Profit lacks a recipe, the browser can supply its ingredient quantities and fixed output count. For a craftable reagent, the browser looks up the reagent’s own recipe. A craft cost requires AH listings that cover the required materials. The shopping estimate in the detail pane covers a whole craft.

**Shift-click** a recipe, its output or an ingredient to fill the auction house search box. Recipes that apply an enchant directly use the recipe name. When the auction house is closed, the most recent Shift-click fills the box the next time you open it during this session. Press **Search** when ready.

With **Forever Profit** enabled, set **Crafts** and choose **Add to shopping** to request the required ingredients, even for an unlearned profession. Click an interchangeable ingredient to choose it for pricing and shopping. The check mark starts on the first option. Optional reagents are excluded.

Open **Shopping list → Recipes** in Forever Profit 0.60.0 or later. Select the recipe to see its materials, use **+** or **−** to adjust crafts, or click **×** to remove the recipe and its share of the materials. Repeated additions with the same ingredients combine. Different ingredient choices get separate rows. Profit counts owned stock and incoming purchases toward the total and offers **Find on AH** for the missing quantity. Older requests saved without a recipe can be cleared on the material with **Clear ungrouped request**.

Choose **Open in crafting page** to switch to Blizzard’s native recipe selection when the client can open that trade skill. Click the overview tab to see your profession ranks, or a learned profession’s tab to return to crafting.

For bags, **Filters → Bag capacity** sets a minimum slot count. With Forever Craft Orders 1.3.0 or later, **Can request by mail** filters eligible outputs and **Request this item** adds the selected item to a Craft Orders draft. Set the quantity and total COD there. Browsing from Craft Orders carries the profession, search and selected needs into this window.

## Recipe coverage

The bundled catalogue uses the English client tables for WoW Forever **1.60.1.71309**. It includes named recipes in the profession categories, plus uncategorized profession abilities with reagents or a crafted output. Gathering and class-specific skill lines appear when they have entries. Enchants that apply directly to equipment have their own entries and materials. The client’s live schematic takes precedence when available. Server-only recipes and future additions may require a data update.

The generator reads the SkillLine, SkillLineAbility, TradeSkillCategory, Spell, SpellName, SpellReagents, SpellEffect, SpellEquippedItems, SpellItemEnchantment, Item, ItemSparse, ItemSubClass, ItemEffect and ItemXItemEffect CSV exports for the same build. The browser requests missing output levels and quality from the live item cache. Run `python tools/build_profession_browser.py <build-directory>` from the addon checkout to regenerate the catalogue. [Profession abilities](https://wago.tools/db2/SkillLineAbility?build=1.60.1.71309) · [Reagents](https://wago.tools/db2/SpellReagents?build=1.60.1.71309)
