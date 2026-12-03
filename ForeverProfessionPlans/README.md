# Forever Profession Plans

Left-click the scroll on the minimap to open or close your skill plan. Right-click for its shopping list. Drag the scroll to save its position for this character.

Open **Forever Profit → Planning → Profession plans** or choose **Skill plan** beside a profession. The planner reads your current skill. Enter your target and click **Generate plan**. For example, `/profplans Leatherworking 225` at skill 215 shows ten Nightscape Pants, requiring 140 Thick Leather and 40 Silken Thread before inventory deductions. The target is saved per character and profession. To preview a different start, edit it or use `/profplans Leatherworking 215 225`. **My skill** returns to live tracking.

**Craft order** lists the recipes, materials, tools and rank unlocks in sequence. An orange craft grants a point. For yellow and green recipes, the estimate uses a chance that falls from 100% at yellow to 0% at grey. Stop at each target and update the starting skill if rolls differ. Tool crafts can also grant a point. Gathering and Fishing use activity and zone routes and have no fixed attempt counts.

**Shopping list** combines materials, missing tools and unlearned patterns for the selected range. Earlier crafted components reduce later purchases. **Use bags** credits carried reagents, recorded mailbox stock and confirmed incoming auctions when Forever Profit is available. Turn it off for a gross material estimate. Gathering tools assume the basic pole, pick or knife. Training fees are paid separately.

At the auction house, click **Buy entire plan**. Checkout always deducts available stock. Forever Profit checks live listings, shows the price, and prepares the next material after WoW confirms your purchase. Confirm each commodity batch or individual auction in the native purchase dialog. For partial stock, use **Refresh prices** to retry or **Skip material** to keep shopping. Close the buyer to pause. Click **Buy entire plan** again to resume. Collect purchases from the mailbox before crafting. For a bind-on-pickup pattern, open its listed merchant and use the same button there.

Enable **Forever Profit 0.40.0** or later for the integrated workspace and checkout. At the auction house, **Refresh prices** scans just the materials in the selected plan. Away from the AH, the planner uses saved realm and faction price tiers. Expired, incomplete and short-stock quotes identify the affected item and keep the total labelled as a subtotal. Bind-on-pickup patterns list the NPC and base vendor price. The plans remain available when prices are missing.

Install the `ForeverProfessionPlans` folder alongside `ForeverProfit` under `World of Warcraft/_forever_/Interface/AddOns/`. Fully restart WoW after adding the folder.

Recipe reagents, output and difficulty thresholds come from the WoW Forever 1.60.1.71037 client tables. Routes cover all twelve professions through 300. Training and acquisition references include [WoW-Professions' Forever guides](https://www.wow-professions.com/forever) and the [Forever recipe and trainer database](https://azeroth.wiki/forever/). Market prices come from the player's installed Forever Profit addon.
