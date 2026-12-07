# Forever Profession Plans

Left-click the scroll on the minimap to open or close your skill plan. Right-click for its shopping list. Drag the scroll to save its position for this character.

Open **Forever Profit → Planning → Profession plans** or choose **Skill plan** beside a profession. The planner reads your current skill. Enter your target and click **Generate plan**. For example, `/profplans Leatherworking 225` at skill 215 shows ten Nightscape Pants, requiring 140 Thick Leather and 40 Silken Thread before inventory deductions. The target is saved per character and profession. To preview a different start, edit it or use `/profplans Leatherworking 215 225`. **My skill** returns to live tracking.

**Craft order** lists the recipes, materials, tools and rank unlocks in sequence. An orange craft grants a point. For yellow and green recipes, the estimate uses a chance that falls from 100% at yellow to 0% at grey. Stop at each target and update the starting skill if rolls differ. Tool crafts can also grant a point. Gathering and Fishing use activity and zone routes and have no fixed attempt counts.

**Shopping list** combines materials, missing tools and unlearned patterns for the selected range. Earlier crafted components reduce later purchases. **Use bags** credits carried reagents, recorded mailbox stock and confirmed incoming auctions when Forever Profit is available. Turn it off for a gross material estimate. Gathering tools assume the basic pole, pick or knife. Training fees are paid separately.

At the auction house, click **Buy entire plan**. Checkout deducts available stock. With Forever Profit 0.44.1 or later, **Next step** follows this skill plan. Review the current material and price in the guide or buyer, then confirm in WoW. A purchase receipt advances the plan to the next batch or material. For partial stock, use **Refresh prices** to retry or **Skip material** in the buyer to keep shopping. Close the buyer to pause and click **Buy entire plan** to resume. For a bind-on-pickup pattern, continue at its listed merchant. When shopping is complete, collect any purchases from the mailbox and choose **View craft order** to return to the profession and skill range you bought for.

Enable **Forever Profit 0.40.0** or later for the integrated workspace and checkout. At the auction house, **Refresh prices** scans just the materials in the selected plan. Away from the AH, the planner uses saved realm and faction price tiers. Expired, incomplete and short-stock quotes identify the affected item and keep the total labelled as a subtotal. Bind-on-pickup patterns list the NPC and base vendor price. The plans remain available when prices are missing.

**Buy to milestone** shops through your next training cap or your target, whichever comes first. For example, with 215/225 Leatherworking and a target of 250, checkout buys through 225. Your 250 target stays saved when you return from Forever Profit's **Next step**. After training, click again for the next stretch.

**Pin next craft** pins one profession and target beside the quest tracker. The row follows your character's live skill, even if you preview a manual range. It shows crafts covered by reagents in your bags. Click the row to open the native recipe. At a training cap, hover for trainer, book or quest directions. Choose **Unpin craft** on the pinned plan to remove it.

**Compare recipes** shows the suggested recipe and learned alternatives that can grant skill throughout the displayed stretch. Open your own profession book to update the list. The price per skill point uses the expected number of crafts and the full reagent cost at recorded price tiers. Pattern and training requirements appear separately. Click a recipe row to use it for just that stretch, or click the suggested recipe to restore it. Your selection applies to the craft order, shopping, checkout, budget and pin. **Refresh prices** on this tab includes the alternatives' reagents.

In **Budget**, enter gold (for example, `20g` or `0.50`) and click **Calculate**. The result shows the highest skill covered by the current shopping estimate and the largest purchase. The **Use bags** setting applies. If the next skill needs an unpriced item or exceeds the quoted quantity, the result names the material and shows how far the available prices cover. Skill-up rolls can vary and trainer fees are extra.

Install the `ForeverProfessionPlans` folder alongside `ForeverProfit` under `World of Warcraft/_forever_/Interface/AddOns/`. Fully restart WoW after adding the folder.

Recipe reagents, output and difficulty thresholds come from the WoW Forever 1.60.1.71037 client tables. Routes cover all twelve professions through 300. Training and acquisition references include [WoW-Professions' Forever guides](https://www.wow-professions.com/forever) and the [Forever recipe and trainer database](https://azeroth.wiki/forever/). Market prices come from the player's installed Forever Profit addon.

The alternate recipe catalogue also uses tool and learning data from [the Forever recipe export](https://github.com/ExcEssIv3/profit/tree/bbf0b653f8c14544e77d261fc2cb8b4606656b69/export), copyright 2026 seth, distributed under the [MIT license](https://github.com/ExcEssIv3/profit/blob/bbf0b653f8c14544e77d261fc2cb8b4606656b69/LICENSE).
