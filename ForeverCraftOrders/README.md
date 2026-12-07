# Forever Craft Orders

Open the noticeboard with `/fco` or the hammer and sealed order on your minimap. Right-click the hammer and sealed order for **My crafting**. Drag it to move it.

## Order four bags for 12g

1. Open **My requests → New request → Tailoring**. Search for **Linen Bag** and click it. Enter quantity **4** and **12** in **Total COD (gold)**, then choose **Post request**. Enter **0** for a free order. The total applies to all four bags together.
2. Stay online until a crafter is confirmed. You can cancel while the request is open. Once a crafter is named, you can log out and collect the parcel later.
3. On the tailor, open Tailoring once to record learned recipes. In **Browse orders**, press **Refresh orders**. **Recipes I know** narrows the board to recorded recipes from your current professions. Select the request to check the item, quantity, requester, payment and materials, then press **Take order**. Wait for it to appear under **My crafting** before starting.
4. Supply the materials and craft normally. The job records the crafted quantity and shows **Ready for mailbox** when all four bags are made. Open a mailbox with the unbound bags in inventory. A single ready job prepares automatically in an empty draft. If several jobs are ready, select one and choose **Prepare parcel**.
5. Choose **Send for 12g total COD** in My crafting. Craft Orders checks the parcel and postage and submits one message. **Mailed** appears after the game confirms the send. The requester can use **Sync status** when the crafter is online again or open their inbox to verify the unopened parcel directly.

Posting and refreshing use player-initiated announcements in the **ForeverCraftOrders** channel. Claims and replies use addon whispers. Guild membership is optional. The requester's online addon awards the first matching claim. Retrying a pending claim asks for the same decision. Open listings age out of the browse view after three minutes. Refresh to see who is still offering work.

## Choose items by profession

Anyone can search the bundled catalogue by item name. Choose **Trainer** for taught recipes and starting profession training, or **Vendor** for recipes sold by merchants. **All** also includes other sources and recipes whose source is undocumented. Click the current profession to choose another. Hover over an item to inspect the game's tooltip.

Select several items to post them together. Each selected item has its own quantity, total COD, crafter and parcel. Click a selected item again to edit its quantity or payment. Switching professions or noticeboard tabs keeps the draft until you post it or reload the UI. A posting error keeps the entire selection for correction.

The bundled English names and mailability checks use the Forever 1.60.1 item data (build 71037). The catalogue combines the [LibProfessionDB Forever tables, version 1.10.1](https://www.curseforge.com/wow/addons/libprofessiondb/files/9653856) with the [Forever Profit recipe export, build 70888](https://github.com/ExcEssIv3/profit/tree/bbf0b653f8c14544e77d261fc2cb8b4606656b69/export). A **Classic record** label identifies trainer or vendor sources known only from older records. Newly recorded mailable outputs from your own profession also appear under **All**. The client checks the selected item's binding and stack size before posting.

## Mail and pricing

**Shop by need** combines the selected profession with recipe category, crafted item type, equipment slot, minimum bag capacity and the level at which the item can be used. For a 14-slot bag, choose **Tailoring → Shop by need → Bag capacity → At least 14 slots**. For a level 40 plate helmet, choose **Blacksmithing**, then **Plate**, **Head** and **Usable at level → 40**. With Forever Profession Browser enabled, **More filters in Profession Browser** carries your search across. Choose **Request this item** there to add the result to your draft.

With Forever Profit enabled, each draft line has a **Materials + tip** button. Set the quantity first, enter your tip in gold and check the displayed sum before choosing **Use total**. For example, materials estimated at 8g 50s plus a 3g 50s tip for four bags sets one 12g COD. The estimate covers whole crafts and the required auction quantities. A missing or stale quote leaves manual pricing available. You can edit the total before posting or run the estimate again after changing quantity.

Choose **Order again** on a mailed request to start a fresh, editable draft with its item, quantity and payment. The original order stays in your history.

Requests specify a base item and must fit into one parcel of up to 12 stacks. The addon accepts unbound goods from bags and leaves existing drafts alone. For multiple jobs for the same item, each crafted unit counts toward one job. Open your own profession again after learning new recipes.

A failed or interrupted send goes to **Review delivery**. Check the draft, bags and delivery with the requester. Choose **I verified it was never sent** only after confirming the original parcel was never sent and clearing the draft. An ambiguous send is never retried automatically.

Forever Profit 0.46.0 or later adds a material estimate using its fresh reagent quotes for the full order quantity. Remaining earnings are before postage. Missing or stale prices leave the estimate unavailable. Craft Orders also works standalone.

Hover a crafted item in the catalogue, draft or order list, or hover an individual material in the order details. Forever Profit 0.47.0 adds its per-item AH sale price, AH craft cost and disenchant yields when available. Forever Set Builder 1.18.0 adds the gear score after pricing. Hold Shift for the breakdown. The COD shown on the order covers the whole delivery.

## Find and offer work

In **Browse orders → Watch for work**, pick a profession, an optional recipe category and a minimum total COD. For example, choose **Tailoring**, **Bags** and **10** to hear about bag orders paying at least 10g. Matching new orders show a quiet line in chat while you are online. Refreshing the board suppresses repeat alerts for the same recent order. Remove watches in the same view.

In **My crafting**, choose **Pin job** to track up to four accepted jobs beside the quest tracker. Click an unfinished pin to open its native recipe. When all units are crafted, the pin directs you to a mailbox and opens the job details. A confirmed send clears the pin.

To advertise, open your own profession once, then choose **Offering crafts → New offer**. Select a learned recipe and enter the quantity and the craft price for the whole order in gold. Each item starts with **Free delivery**. To charge for the parcel, click **Free delivery**, choose **Paid delivery**, and enter the fee in silver. For example, four bags at 12g with a fee of **1.20** silver cost **12g 1s 20c total COD**. Free delivery on the same craft costs **12g total COD**. The crafter pays the game's postage at the mailbox. The buyer pays the total shown when requesting the offer.

Buyers use **Refresh offers**, select a listing and choose **Request this offer**. Posting the prefilled draft sends the advertised terms only to that crafter. Accept the request from **Browse orders**. Both players need to be online for confirmation, then ordinary crafting and mailbox delivery take over. The listing can serve further buyers until the crafter chooses **Withdraw offer**.
