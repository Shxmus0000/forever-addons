# Forever Profession Plans

Left-click the scroll on the minimap to open or close your skill plan. Right-click for its shopping list. Drag the scroll to save its position for this character.

Open **Forever Profit → Planning → Profession plans** or choose **Skill plan** beside a profession. The planner reads your current skill. Enter your target and click **Generate plan**. For example, `/profplans Leatherworking 225` at skill 215 shows ten Nightscape Pants, requiring 140 Thick Leather and 40 Silken Thread before inventory deductions. The target is saved per character and profession. To preview a different start, edit it or use `/profplans Leatherworking 215 225`. **My skill** returns to live tracking.

**Craft order** lists the recipes, materials, tools and rank unlocks in sequence. An orange craft grants a point. For yellow and green recipes, the estimate uses a chance that falls from 100% at yellow to 0% at grey. Stop at each target and update the starting skill if rolls differ. Tool crafts can also grant a point. Gathering and Fishing use activity and zone routes and have no fixed attempt counts.

**Shopping list** combines materials, missing tools and unlearned patterns for the selected range. Earlier crafted components reduce later purchases. **Use bags** credits carried reagents, recorded mailbox stock and confirmed incoming auctions when Forever Profit is available. Turn it off for a gross material estimate. Gathering tools assume the basic pole, pick or knife. Training fees are paid separately.

With **Forever Profit 0.62.0** or later, **Add to shopping** adds the full route to Forever Profit. **Open shopping** shows each recipe with its craft count and ingredients. Use the plus, minus and remove buttons to edit the list. Adding the plan again replaces this profession's route, preserving your other professions and Recipe Browser entries. Shopping accounts for earlier crafts and shared stock. Adding a plan never starts a purchase.

Generating a plan at the auction house scans the crafted items, ingredients, tools and tradeable patterns in the route, including items already in your bags. **Refresh prices** repeats the scan. If the auction house is busy, the latest request waits until it is free. Away from the auction house, the planner uses saved prices and marks incomplete estimates. Bind-on-pickup patterns show the seller and base vendor price.

**Shift-left-click** a craft or ingredient with the auction house open to put its name in the search box. This also works on a pinned craft and the recipe comparison rows. Press Enter when you're ready to search.

**Pin next craft** pins one profession and target beside the quest tracker. The row follows your character's live skill, even if you preview a manual range. It shows crafts covered by reagents in your bags. Click the row to open the native recipe. At a training cap, hover for trainer, book or quest directions. Choose **Unpin craft** on the pinned plan to remove it.

**Compare recipes** shows the suggested recipe and learned alternatives that can grant skill throughout the displayed stretch. Open your own profession book to update the list. The price per skill point uses the expected number of crafts and the full reagent cost at recorded price tiers. Pattern and training requirements appear separately. Click a recipe row to use it for just that stretch, or click the suggested recipe to restore it. Your selection applies to the craft order, shopping list, budget and pin. **Refresh prices** on this tab includes the alternatives' reagents.

In **Budget**, enter gold (for example, `20g` or `0.50`) and click **Calculate**. The result shows the highest skill covered by the current shopping estimate and the largest purchase. The **Use bags** setting applies. If the next skill needs an unpriced item or exceeds the quoted quantity, the result names the material and shows how far the available prices cover. Skill-up rolls can vary and trainer fees are extra.

Install the `ForeverProfessionPlans` folder alongside `ForeverProfit` under `World of Warcraft/_forever_/Interface/AddOns/`. Fully restart WoW after adding the folder.

Recipe reagents, output and difficulty thresholds come from the WoW Forever 1.60.1.71037 client tables. Routes cover all twelve professions through 300. Training and acquisition references include [WoW-Professions' Forever guides](https://www.wow-professions.com/forever) and the [Forever recipe and trainer database](https://azeroth.wiki/forever/). Market prices come from the player's installed Forever Profit addon.

The alternate recipe catalogue also uses tool and learning data from [the Forever recipe export](https://github.com/ExcEssIv3/profit/tree/bbf0b653f8c14544e77d261fc2cb8b4606656b69/export), copyright 2026 seth, distributed under the [MIT license](https://github.com/ExcEssIv3/profit/blob/bbf0b653f8c14544e77d261fc2cb8b4606656b69/LICENSE).
