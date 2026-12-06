# Forever Profession Browser

Open the book beside the minimap or type `/fpb enchanting`. Select a profession on the left, search its recipes by name or category, and select a recipe to see the materials for one craft. The catalogue works on a character with no professions and opens inside WoW Forever’s Professions window. You can also open **Browse recipes** from the professions overview. Right-click the minimap book for Enchanting or drag it to reposition it.

Hover over an ingredient or crafted item for the normal game item tooltip. With Forever Profit enabled, those tooltips show its pricing, and the recipe shows the total material cost when all required prices are available. For interchangeable ingredients, the estimate uses the least expensive complete option in each slot. Optional reagents are displayed separately from the required cost.

Choose **Open in crafting page** to switch to Blizzard’s native recipe selection when the client can open that trade skill. **My professions** returns to the overview. Browsing uses a read-only catalogue and keeps your learned recipes and crafting queues intact.

## Recipe coverage

The bundled catalogue uses the English client tables for WoW Forever **1.60.1.71309**. It includes named recipes in the profession categories, plus uncategorized profession abilities with reagents or a crafted output. Gathering and class-specific skill lines appear when they have entries. Enchants that apply directly to equipment have their own entries and materials. The client’s live schematic takes precedence when available. Server-only recipes and future additions may require a data update.

The generator reads the SkillLine, SkillLineAbility, TradeSkillCategory, SpellName, SpellReagents, SpellEffect and ItemSparse CSV exports for the same build. Run `python tools/build_profession_browser.py <build-directory>` from the addon checkout to regenerate the catalogue. [Profession abilities](https://wago.tools/db2/SkillLineAbility?build=1.60.1.71309) · [Reagents](https://wago.tools/db2/SpellReagents?build=1.60.1.71309)
