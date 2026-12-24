# Forever Set Builder

To change one piece, open **/fsb**, select its slot and click a replacement. Choose an enchant or **No enchant**. Items without an eligible enchant go straight into the slot. **Cancel** leaves the original item and enchant alone. Use **Enchant** beside the slot to change just the enchant.

The gear header names the set that receives your edits. Changes save immediately to that set and refresh any queued shopping list. To keep the original, open **Saved sets**, enter a different name and click **Save a copy** before editing. Another character’s saved sets are previews until you save a local copy. When your plan settings differ from the saved configuration, the header tells you that edits apply only to the current plan.

## Building a new set

Open **/fsb custom** or choose **Build a custom set** in Setup. Pick your class, build, PvE or PvP, then a level from 1 to 60. If you want to plan around a profession, select it before clicking the level.

Each slot starts empty. Pick a recommended item or search by name or item ID. Recommendation scores include the suggested enchant. The set score and stats reflect your choices.

Use **Skip slot**, **Back** or the slot list to move around. **Edit enchant** changes the enchant on a selected piece. **Clear slot** removes a pick. On **Review set**, enter a name and click **Save & use** to activate the set and keep it in Saved sets. **Use set** activates the plan without creating a named set. Cancel discards the draft.

Reopening Set Builder takes you straight to Gear when a custom or named set is active. **New set** starts a fresh walkthrough. **Auto set** returns to automatic planning and leaves the named set available to load later.

Choose a class, activity and level, then select a role or keep **Recommended build**. Automatic talent and gear plans cover levels 1–60 for all nine classes and 30 roles. Choose **Use character level** to keep the planner current. To look up a particular piece, select its slot, choose **Browse all items** and enter part of its name or its item ID. Clear the search with Escape.

For Mocha's level-19 PvP builds, choose **level 19**, **PvP**, then open the specialization menu and select a **19 •** preset. There are 24 presets across all nine classes, including flag-carrying, healing and damage variants. Druid offers **Flag carrier: shifting** and **Flag carrier: armour**. The presets use the guide's gear, exact named random suffixes, permanent enchants and separate 10- or 15-point talent allocations; select your actual Talented rank. Intermediate ranks use a legal partial allocation of the 15-point target. Existing automatic plans and manual role selections remain available.

The imported choices come from [Mocha's guide, updated 7 December 2026](https://xpoff.com/threads/mochas-all-classes-level-19-forever-twink-master-guide.103698/). The addon checks class, level, faction, professions, unique items and mutually exclusive quest rewards. Your pinned items take priority. When a guide item cannot be used, the output names the slot using an eligible alternative. Profession requirements and reputation grinds still apply; selecting a preset does not grant them. The author's withdrawn Shaman weapon is left to the ordinary ranking. Conditional low-level scopes and armour kits use verified fallbacks; proc effects are not counted as permanent health.

**Set stats** now estimates armour reduction and effective health (EHP) against an attacker of the planned level. Physical EHP is incoming damage before armour; the mixed scenario is half physical and half magic. These estimates use the Classic armour formula, capped at 75%, and exclude healing, avoidance, shield blocks, defensive stances, cooldowns, consumables, pets and absorbs. They are not a PvP win-rate simulation. Base health and attributes below level 60 still use the documented reference estimates. For level-19 Druids, **Compare Bear Form / Compare caster form** changes only the form, keeping the identical gear, race and talents.

Reproduce the full comparison with `python tools/compare_twink_survival.py`. It writes the assumptions, 108 scenarios and exact item/enchant selections to `outputs/twink19-survival.json`. Refresh the factual import from a locally saved guide page using `python tools/import_set_twink_guide.py <saved HTML>`; article prose is not bundled.

Plan talents, gear and permanent enchants for a target level from 1 to 60 in WoW Forever. Open **/fsb** or click the purple helm beside the minimap. **/fsb 19** starts setup with level 19 selected. Left-click the purple helm to open or close setup. Right-click for the live talent guide. Drag to save its position for this character. Enable the updated Party Quest and Set Builder together once to import your followed builds for both specs.

## Projected character stats

On the gear page, click **Set stats** beside the selected slot. **Planned** shows your estimated character sheet at the set level. **From set** shows how much the gear adds compared with the same race, level and talent allocation wearing nothing. It includes the selected random suffixes, permanent enchants from Gear runs + costs and earned item-set bonuses. You can load a saved set or switch characters before opening the overview.

The header shows the planned race, role, activity and points spent in each talent tree. Generic class previews use the class baseline until a character with a recorded race is selected. Druid projections name the assumed form and keep the underlying mana pool visible. Stocked consumables, activated abilities, external buffs and pets are outside the unbuffed estimate. Levels 1–59 use Classic reference progression for base attributes and health adjusted for race. Mana and passive talent values use Forever client data.

## Hunter ammunition, quivers and pouches

The **Ammo bag** row follows your planned ranged weapon. Bows and crossbows use arrow quivers. Guns use bullet pouches. For your level, faction and sources, Set Builder ranks matching bags by ranged attack speed, then by capacity. Pick or pin an alternative by clicking the row. **Gear runs + costs** shows where to get it, and saving the set includes the bag.

The **Ammo** button shows the highest added ranged DPS available for your level and planned weapon. Click it for the source in **Gear runs + costs**, or use **Change ammo** to choose a vendor supply or another eligible round. Quest-only pickup opportunities are shown alongside trade routes when available. A bind-on-pickup dungeon drop can be tracked as a source. Choose a purchasable alternative to restock through the shopping list.

**Add to list** queues one stack of 200. **Subtract bags + bank** reduces that target by the rounds your Hunter already owns. Vendor costs and purchases round up to a full pack. Review or mark the purchase in **Saved sets → Shopping list** or in Forever Profit. Adding a saved set also includes its purchasable ammo. A direct restock and a listed set can share the same stack.

## Group loot rolls

When a missing piece of your selected set drops, the group roll window highlights **Need** and shows **Roll Need • Selected set**. Click the button to roll. If the game disables Need, the window shows **Set item • Need unavailable**.

The reminder follows your planned gear, including pinned picks and sets chosen with **Load saved gear**. It keeps that selection when you close the planner. Switching your active talent group switches the reminder to that group's plan. A ring or weapon planned twice can prompt for a second copy. Pieces marked **Acquired** count toward the target. For random-suffix gear, the addon checks the suffix on the drop and on copies you carry or wear. Mark a banked suffix piece **Acquired** to count it too.

Winning a gear roll or picking up a matching item automatically checks off its slot in **Gear runs** and puts a green check beside the piece in the gear list. If your set uses two copies, the first fills one slot and the Need reminder stays active for the other. You can correct a checkmark with **Undo** in Gear runs.

## Consumables

Open **Consumables** from the gear page or choose **5 Consumables** in Setup. Choose a category to compare health and mana potions, combat potions, elixirs, flasks, Well Fed food, scrolls, weapon buffs and other temporary buffs. Each row shows the item, planning level and effect. Hover for the native item tooltip or Shift-click to search an open auction house.

Enter the number of individual items you want to keep, then press **Enter** or click **Set**. A target of **0** removes the item. **Selected supplies** shows all your choices. Use **Save set…** for a new set or **Save to set** to update the quantities on a loaded set.

Open **Gear runs + costs → Consumables** to see your targets, owned quantities and shortages. **Add supplies to list** queues the finished items in Set Builder and shows them in Forever Profit when installed. You can queue a draft before naming it. Listing several sets combines their targets and counts your bags and bank once. A preview for another character requests the full target. Pickup-only rewards show their quest and the quantity to collect.

Recovery potions are ordered by the amount restored. Buffs use the selected build’s stat weights while active. A row is an individual option. Buff duration, cooldowns and stacking rules matter when deciding which to use together. Weapon buffs use the weapons in the planned set. For pickup-only quest rewards, the planning level includes the minimum quest level.

## Equipped BiS score

Open your character page or inspect another player to see their equipped **BiS Score** beside their level and class. Hover over that line to see the scoring profile and activity. Both screens use the PvE or PvP setting saved for your active talent group. The score uses the displayed character’s level, talent tree and worn items, including their actual rolls, modeled applied enchants and active set bonuses. Both screens use the gear slots visible to Inspect. Bags, ammunition stacks and cosmetic slots are excluded. Uncatalogued equipment and enhancements contribute the stats the client exposes.

Inspect waits for the selected character’s equipment. When talent data is unavailable, the hover text identifies the class default and any unavailable talent modifiers.

## Item tooltip scores

Hover over gear to see a blue score line, for example **BIS Score: 64.6 - Beast Mastery - PvP - 19**. Comparison tooltips show each piece’s own score. The points include the planner’s recommended permanent enchant. With the planner open, the score uses the group you are editing. With it closed, the score uses the saved plan for your active talent group.

Equipped weapons use their actual hand. Loose weapons use their best eligible hand. A specific random roll uses its own stats when available, and a generic preview uses the planner’s target roll. Equipment outside the catalogue uses stats supplied by the client. Gear above your target level can still have a score. In the planner, hold **Shift** over a piece for sources, equip requirements, enchant instructions and the score breakdown.

Hover a planned random-suffix piece to see its full name and stats. For example, **Wild Leather Cloak of Power** shows the cloak’s 33 Armor and the suffix’s 24 Attack Power.

## Preview the set

Click **Preview set** to see the planned outfit on your character. It follows the selected level, activity, role and any pinned items. Drag the model or use **Rotate left/right**; scroll or use **Zoom +/-**. **Reset view** restores the camera. **Equipped gear** compares your current outfit, and **Planned set** returns to the recommendation without equipping anything.

Hunters start with their ranged weapon visible. **Melee weapons** and **Ranged weapon** let you inspect each weapon loadout separately. The preview uses your native character appearance, including while shapeshifted. Empty planned slots stay empty; necks, rings, trinkets and relics have no visible model. Enchant glows are not previewed. Item appearances load from the game; use **Retry** if loading remains incomplete. **Back to gear** returns to the item recommendations.

## Use the planner

1. Choose **PvE** or **PvP**, then **Choose level**.
2. Choose a level and a **Plan: profession** option, then **Open talent guide**. Select **Engineering** to include gear you intend to train for, including goggles, before learning the profession.
3. Review the automatically suggested specialization and spend points in the displayed order for that target build. The **View** control shows the resulting ranks by talent. **Change role** selects a different role, including healing or tanking. **Auto role** restores the default. **Talented** shows the Legacy rank used for the preview.
4. Click **Show gear + enchants**. Select a slot for up to three recommended alternatives, each showing its enchant bonus and the change in complete-plan score. For example, Superior Agility on gloves shows **+15 Agility**. Hover for sources, requirements, score contributions and effect assumptions. Random-suffix items display the target roll. Choose an item and its enchant to pin it. **Unpin slot** restores the automatic pick. **Reset picks** clears pins and enchant overrides for this plan. **Browse all items** pages through every eligible candidate, including situational effects and lower-scoring alternatives.
5. Open **Consumables** to compare recovery potions and temporary buffs for this plan.

**Setup** returns to these steps. **Primary plan** and **Secondary plan** have independent settings once dual spec is available. Opening setup follows your active talent group. Inspecting a plan never changes your active spec or spends talent points. Existing manual role selections are retained until you click **Auto role**.

**Gear runs + costs** opens the acquisition planner. **Gear runs** groups pieces by dungeon, quest area, crafting route or vendor. Mark **Acquired** when you have the required item and random suffix. **Enchants** shows the selected permanent enchant on each piece. **Change enchant** opens the ranked choices and **Applied** marks completion. **Shopping** combines materials, crafting fees, enchant fees and purchase estimates. Enter **gold per unit**, then click **Save** or press Enter. For example, 1.25 means 1 gold and 25 silver. Enter 0 for a free service or clear the field to resume an available quote.

Click a quest item row in **Gear runs** to set a TomTom or in-game waypoint. **Questgiver** marks a direct pickup. **Entrance** marks the way into a dungeon and shows where to go once inside, including which NPC, object or drop starts the quest. **Patrol** marks a spot along a roaming enemy's route. Hover the waypoint button to read the directions again.

For **Lucky Fishing Hat**, click **Find pool** to pin the closest recorded School of Tastyfish to your current position. Click again after moving to find the closest site from there. Schools appear during the Sunday fishing hours shown on the row. If your position cannot be compared with Stranglethorn, the button marks a starting site near Booty Bay. Once you catch Keefer's Angelfish, click **Turn-in** to switch the waypoint to Fishbot 5000.

### Save a set and shop for it

Open **Saved sets** from Setup, Gear or **Gear runs + costs**. Enter a name and click **Save current set** to keep the pieces, suffix targets, enchants and outstanding purchases. **Load saved gear** restores those picks and checks current eligibility. **Edit slot** opens a specific piece in the planner.

Choose **Add to shopping list** on a saved set. **Purchases** lists the required quantities and lets you mark them **Bought**. The snapshot uses your craft-material and bag settings at save time. It includes vendor gear (including Honor rewards), tradable gear (including tradable drops), and materials or finished kits for unapplied enchants. Crafter tips, currencies and bound collection tasks remain in the cost planner.

With Forever Profit enabled, **Open Profit list** shows the purchases in its **Saved set purchases** group. Multiple queued sets share one row per item and target suffix. **Find on AH** opens the item or searches for its named suffix. Vendor entries show the recorded seller. **Mark bought** updates the same checklist in both addons. **Remove from shopping list** keeps the saved outfit. The standalone **Purchases** view works with Forever Profit disabled.

In the gear view, **All sources** cycles through PvE and PvP acquisition routes. PvP activity changes stat weights; its gear can still come from dungeons. The level control can select another target or **Follow current level**. Levels keep separate pins and acquisition checklists.

To see your Hunter’s recommendations on your Rogue, log in to the Hunter once with 1.15.0 or later and then switch characters. Open **/fsb** and select **Hunter**. If you have several recorded Hunters, choose the character by name and realm. The header shows whose plan you are viewing. Gear and alternatives use that character’s last shared role, PvE/PvP activity, target level, Talented rank, professions, quest eligibility and pins. Changes you try in this preview last until you select the character again. A class without a recorded character opens as a generic class preview.

**Saved sets** shows named outfits for the chosen class, including their owner and realm. **Load saved gear** opens the saved pieces, role, enchants and checklist. Loot reminders follow the currently logged-in character’s selected set.

With the Auction House open, Shift-click an item in the planner, run list, saved set or outfit preview to fill the search field. Random-suffix gear uses the full item name. Ctrl-click wearable gear to try it on in the Dressing Room.

## Talent guide and live build following

Right-click the purple helm on the minimap, choose **Talents** in setup, or type `/fsb talents`. **Level plan** shows the gear planner’s level, activity, role and Legacy recommendation in the same guide. You can follow that exact allocation or choose a published build under **Classes / builds**. Use **Spec: 1 / Spec: 2** to choose which guide to edit, select a build for your class, and click **Follow spec 1 / Follow spec 2**. Repeat for the other slot. Both choices are saved per character. The selector only edits the guide; switch your actual spec using the game's talent window. When your active spec changes, the addon automatically uses that slot's guide and opens its saved build in the talent browser. An empty slot shows no live guidance and never borrows the other slot's build. **Classes / builds** lets you browse all nine classes; following is restricted to your character's class. **Unfollow spec 1 / Unfollow spec 2** removes only that slot's guide, without resetting talents.

The addon bundles the [WoW Forever Talent Compendium](https://wow-forever-talent-compendium.loosecocoa8.chatgpt.site), with **44 builds across nine classes**, from the 16 November 2026 snapshot. No web connection is needed in game. Each build retains its original guide URL, calculator code and final rank allocation. Hover its heading for the source. Preview a level from 1–60 with **Set**, and toggle **View** between allocations and the complete point order. These are prerequisite-valid routes to the source builds, not independently optimized leveling recommendations.

Follow a **Level plan** at your current level to advance it automatically as you level. With **Talented 5/5**, the guide keeps the first six points from level 10 and recommends the seventh at level 11. Points stop at 51. A followed level-19 PvP guide continues into its corresponding role at 20, keeping the earlier point order. A future guide starts advancing once you reach its target. Following a lower-level preview keeps it fixed. You can still preview a different level or role without replacing the live guide.

When following a build, the addon compares your actual purchased ranks against its final allocation. It chooses the next legal missing point in the guide order, allowing valid points taken in a different order and points saved up across levels. Opening the native talent window displays the advice below it and outlines the next talent in **blue**. Other build talents with missing points have **red** outlines, including talents for later levels. Talents already at their build target have no outline. Hover any build talent to see **Final build: rank/maximum**, including partially allocated targets such as 3/5. The guide's allocation and point-order rows also show this on hover. Advice updates while previewing changes; spending and applying talents remain manual.

- **Respec needed:** committed ranks exceed the target rank or belong to talents absent from the final build. Hover Live guidance for the full mismatch list. Reset/respec manually through the game's normal interface, then follow the recalculated advice.
- **Undo pending changes:** the preview differs from the build. Cancel or correct the pending changes first; the addon checks again afterwards before recommending a respec.
- **Build complete:** actual purchased ranks match the whole build.
- **Live advice paused:** the active configuration, spell names or rank limits could not be matched reliably. Unknown data never triggers a respec recommendation. Live matching currently requires the guide's English talent names and matching Forever talent data; the offline guide remains browsable.

Bonus/granted active ranks are excluded from purchased-point comparisons. The native overlay hides during inspection, while viewing an inactive spec, or when displaying a different configuration. Talent data is local and is not sent to party members. The guide is a bundled snapshot, so changed game talents require an addon data update.

## Recommended talents

The addon has 21,600 independently computed allocations covering levels 1–60, all 30 supported roles, PvE/PvP and Legacy Talented ranks 0–5. It optimizes the full available point budget at the selected level. Changing the target can move previously allocated points to unlock a stronger ability. The displayed order builds the selected target allocation from zero; a character with a different allocation may need a respec.

Automatic specialization choices favor damage roles. A level-19 hunter defaults to Beast Mastery. PvP hunters switch to the Marksmanship recommendation once their point budget can reach Scatter Shot, including earlier access through Legacy Talented. Healing and tanking can be chosen explicitly and kept in separate plans. Survival has separate melee and ranged profiles.

For example, the default level-19 Hunter with no Legacy Talented uses these allocations:

| Talent | PvP | PvE |
| --- | --- | --- |
| Deadly Aspects | 5/5 | 5/5 |
| Endurance Training | 2/5 | — |
| Hawk Eye | 3/3 | — |
| Focused Fire | — | 2/2 |
| Lethal Attacks | — | 3/5 |

PvP favors range and pet durability; PvE favors throughput. With Legacy Talented rank 5, the level-19 PvP recommendation is 5 Deadly Aspects, 3 Endurance Training, 2 Focused Fire, 1 Bestial Swiftness and 4 Unleashed Fury, matching the 15-point Beast Mastery utility reference in Forever Twinking's level-19 guide.

The optimizer maximizes a documented additive utility score under tree tiers, prerequisites, rank caps and recorded ability unlocks. Its policy favors control/survival/burst for PvP, throughput/resource efficiency for PvE, and role-specific healing or mitigation for support roles. From ten points onward it retains at least half in the selected role's tree when available. Early cross-tree utility remains possible, including a leveling priest's initial wand points.

These utility scores are authored planning estimates. They are not a combat simulation or a guarantee of the strongest build against every matchup, pet choice or gear set. The algorithm finds the exact best allocation for those scores and constraints. The 44 bundled published builds inform role preferences; their level-60 spending order is never used to generate these recommendations. **Role reference** opens a copyable URL for the supporting role guide, whose published allocation can differ from the computed target build.

**Talented** defaults to **Auto** and reads the learned rank from your character’s Adventure Legacy tree. At 5/5 you earn your first point at level 5, have six at level 10 and reach the 51-point cap at level 55. Both level plans and published build previews use this budget. Level plans followed in Auto mode update when your learned rank changes. Left-click **Talented** to preview a different rank. Right-click to return to Auto. Existing manual rank selections are preserved.

## Target-level assumptions

A target plan uses your class, faction and race with the selected level and role. Armor and dual-wield unlocks follow the target level. The plan assumes that your current crafting professions can be trained to the target level's skill cap and that Fishing is trained. At level 19 the crafting cap used is 150. Choose one planned profession in step 2 or in the run window to replace those existing profession assumptions. Engineering 150 includes Green Tinted Goggles and Minor Recombobulator, while excluding goggles requiring higher skill. The override also works while following the character's current level. This plans equip eligibility; crafting a piece can require a higher-skill helper.

Primary and secondary talent groups retain separate settings. A manually selected role remains a planning preference when the target level changes. Automatic recommendations use the planned level and activity.

## Enchants and budgets

The catalogue includes 168 permanent enchant options and 1,230 recipes. Item level, equipment type, weapon subclass and recorded self-enchant requirements determine eligibility. Higher-level helpers can apply ordinary enchants, scopes, armor kits and supported libram rewards through trade. Item-level 24 Venomstrike can take an Accurate Scope in a level-19 plan.

Gear scores include the best eligible enchant. A manual enchant choice applies to that chosen piece. Items, suffixes, effects, set bonuses and enchants share stat units and level scaling. Movement speed and some procs use estimated weights. Crusader assumes continuous melee contact with approximately 23% uptime. Fiery Weapon and modeled direct weapon-damage procs assume one proc per minute. This rate is an explicit estimate, not a verified Forever proc rate. The tooltip labels such estimates.

The default shopping list budgets materials for crafting gear and kits plus crafter fees. **Buy finished crafts** switches eligible crafts to finished-item purchases. Bound crafted items still require crafting. **Subtract bags + bank** deducts available quantities of purchased items and tradable materials after combining duplicate requirements. Marking gear acquired or an enchant applied removes its pending cost.

The summary shows the subtotal of priced entries and the number of unpriced entries. Honor and battleground marks remain separate requirements. Random-suffix crafts budget the minimum crafts and include a separate estimate for extra attempts. Bound reagents appear as collection tasks for the crafter.

Manual prices take priority. With Forever Profit loaded, the planner can read its manual estimates and complete Auction House observations for the same region, realm and faction. Observations must meet its freshness limit and be at most six hours old. These are unit-price estimates. Stock and the cost of buying the full quantity can differ. Random-suffix gear requires a specific manual estimate.

Base vendor prices and libram turn-in fees come from reference data. Confirm discounts, stock and extra tokens in game. Unrecorded PvP costs remain unpriced. The estimate includes listed gear, permanent upgrades and selected consumables that still need purchasing and have a known price. Allow separately for travel, training, formula purchases and repeated farming.

Level-19 necklace recommendations include +5 Agility, with materials in Gear Runs + Costs and saved-set shopping lists. Guide presets use the scored necklace enchant when their source omits that slot. Enchant eligibility follows the client equipment, wearer and item-level restrictions.

The enchant snapshot has incomplete coverage for profession-exclusive upgrades and newer content. The catalogue is not a guarantee of absolute best-in-slot gear: stat caps, effect stacking, unmodeled talent/gear interactions and many situational effects are not simulated.

The specialization button in the gear view can also override the recommendation. For example, select **Feral • Bear** for a tanking set or **Feral • Cat** for melee damage.

## How the rankings work

A ranged Hunter’s melee weapons contribute passive stats. From level 18, the ranged-weapon comparison also values average damage per shot for Multi-Shot. A Combat Rogue’s main hand similarly gains value for Sinister Strike. The tooltip shows the assumed attack frequency. The scorer accounts for selected weapon-damage talents in the applicable hand. Unrestricted spell damage covers the spec’s strongest school, and combined spell power grants the healing and damage contributions of the equivalent separate stats. The [BiS methods review](https://github.com/Shxmus0000/forever-addons/blob/ForeverSetBuilder-v1.15.0/ForeverSetBuilder/BiS-methods.md) compares the published Forever addons and explains the scoring assumptions.

The planner scores individual stats, spell schools, weapon damage and supported effects using the policy in `Profiles.lua` and `Scoring.lua`. It compares both hands together. Unique items, shared equip limits and competing choices from the same quest reserve their places across the set. Rings and trinkets can use two copies when both equip rules and acquisition permit it. Duplicate copies count only once toward a set bonus.

Version 1.5 converts primary stats into their class-specific combat benefits before scoring them. This applies to all nine classes, all 30 roles, every target level and both activities. Strength and Agility no longer receive separate hand-assigned scores. Direct AP, primary stats, random suffixes, set bonuses and enchants use the same derived values.

| Stat | Contribution used by the planner |
| --- | --- |
| Strength | 1 melee AP for Rogue/Hunter/Priest/Mage/Warlock; 2 for Warrior/Paladin/Shaman/Druid. Shield roles also receive 1 block value per 20 Strength. |
| Agility | 1 melee AP for Rogue/Hunter/Cat; 2 ranged AP for Hunter/Rogue/Warrior; 2 armour; class- and level-specific crit. Only the role's attack channel is scored. Bear does not receive Cat's AP. |
| Stamina | 15 health per point above 20 total Stamina, following the December 1 hotfix. |
| Intellect | 15 mana per point above 20 total Intellect and class-/level-specific spell crit for mana classes. No mana value for Warrior or Rogue. |
| Generic item AP | Same AP value as the role's melee or ranged AP. It is not counted twice. Feral-only AP scores only in Cat/Bear roles. |

For example, without a stat-multiplying talent, 10 Strength and 10 AP score equally for a Rogue. For a Warrior damage role, 10 Strength equals 20 AP. Agility can be worth more per point because it also adds crit and armour, but enough direct AP can win the comparison. These equations establish consistent units; the relative priority of damage, survival and mana is still an authored role/activity policy.

The tooltip shows these conversions and their points. Published crit denominators are rounded to one decimal, so their resulting percentages are approximate. Gear is valued as an incremental contribution assuming total Stamina and Intellect are already above 20. Very low-level characters below those thresholds need separate judgment. Agility-to-dodge coefficients have not been verified for Forever and are not assigned invented values; Spirit regeneration retains an explicitly estimated utility value.

Recorded primary-stat talents are applied from the selected target allocation: Careful Aim, Lightning Reflexes (Hunter), Survivalist, Divine Strength/Intellect, Ancestral Knowledge, Mental Dexterity, Heart of the Wild, Living Spirit, Mental Strength and Spiritual Guidance. The selected role controls Cat/Bear effects. Flat healing is not multiplied by a maximum-health talent. Other talent interactions, racial modifiers, temporary buffs and party buffs are not included in these conversions.

Mixed AP effects retain their unconditional portion: Rune of the Guard Captain contributes its base 14 AP, while its extra terrain-dependent bonus stays flagged. Entirely creature-restricted AP does not count as always-on AP. Supported on-use AP buffs use their recorded duration/cooldown assumptions.

The catalogue preserves equip/use text even when an item has no ordinary stats. Supported passive effects include combined healing/spell damage, regeneration, percentage haste, hit, crit and defensive bonuses. Mana regeneration for physical profiles with Intellect weights is valued as 30 seconds of extra mana in PvP or 60 seconds in PvE. Unsupported triggers remain visible with **Not included in points**. Conditional effects are never parsed as unconditional stats just because they mention attack power or critical strikes. Browse all items to inspect effects outside the recommended three; an item with no scored value is browseable but is not automatically equipped just to fill an empty slot.

Set metadata covers 113 sets present in the catalogue. Starting from individual picks, the planner searches combinations of each set's eligible pieces, keeping improvements until none remain. It can accept several individually weaker pieces to unlock a stronger bonus, while retaining pins and equip constraints. This is an improving bundle search, not an exhaustive global search over all possible outfits. Alternative cards compare complete plans using the individual top three, available scored set pieces and the current selection. Their **set** delta includes changed enchants, weapon partners and set bonuses; **item pts** is the standalone piece score. Browse mode orders standalone scores.

For the level-19 PvP Hunter, the Fang gloves/belt/legs/boots are now evaluated together: 10 Intellect, 10 Attack Power and the four-piece emergency health/mana effect. PvP values one ready emergency trigger; PvE averages the effect over its five-minute cooldown. Minor Recombobulator similarly values a ready friendly-target cleanse/heal for PvP and averaged restoration for PvE. Its ten charges and replacement cost are noted in the run plan; the budget covers one item. These are explicit planning assumptions, not simulated uptime or a guaranteed survival benefit.

Hunter ranged slots accept bows, guns and crossbows. Throwing weapons are excluded, including previously pinned choices. Arms, Retribution and melee Survival use two-handed main weapons; Assassination uses daggers. Feral profiles value weapon stats and feral attack power without counting ordinary weapon DPS or melee weapon procs as form damage.

The score estimates value for the selected activity. The tooltip breaks it into base stats, suffix, equip/use effects and enchant, followed by each effect's value and assumptions. Existing pins reserve choices but never change their calculated score. Reset picks to compare an unrestricted automatic plan. Earlier chat recommendations are not treated as ranking overrides: for example, Twisted Chanter's Staff is available for comparison, but higher-scoring stat combinations can outrank it under this policy.

## Gear and sources

The catalogue contains 10,786 gear records. Automatic plans consider 10,177 before applying eligibility and scoring. This includes raid drops, Tier 1 exchanges, raid crafts, dungeon loot, world drops, quest rewards and vendor gear. **Browse all items** also includes 609 manual-only records with incomplete source or stat evidence. You can pin them to compare their recorded stats. An unverified source does not guarantee that a piece is currently obtainable.

Search respects the selected slot, level, class, role, faction, race, proficiency, profession, source filter and other pinned gear. A completed quest reward stays eligible if the character still owns it. Reputation, honor, quest chains, training, currencies and crafting materials can require additional work. An empty slot means no eligible scored item was found. Some slots have no usable gear at low levels.

At level 19, Alliance Hunters can plan one Malignant Root. Buy or loot one Rotheap Innards and exchange it with Rethiel the Greenwarden in the Wetlands. Gear runs can point you to him, and the saved shopping list includes the Innards until you acquire the ring.

The importer checks all 32,011 client item IDs in build **1.60.1.71346**. It joins the inventory table to Forever tooltips, source records and base raid stats. A missing ItemSparse row alone no longer excludes gear. Items with only Classic Era data, unsupported equipment, known test copies, unlisted ranked honor rewards and later-phase items are excluded. The addon uses an offline snapshot. New hotfixes, undiscovered sources and conditional effects can change the results. Sources and credits are in `DataNotices.txt`.

## Installation

Extract the `ForeverSetBuilder` folder into `World of Warcraft/_forever_/Interface/AddOns/` and start the game. Enable **Forever Set Builder** in the character selection AddOns menu. The addon runs standalone with interface 16001.

## Development

After regenerating the gear catalogue, run **python addons/tools/build_set_upgrades.py "<Forever Interface/AddOns directory>"** to regenerate enchant, recipe, reagent and cost facts. It uses the current item tables and cached build-71037 spell CSVs. Run **python addons/tools/build_set_guide_data.py "<QuestieDB folder>"** to refresh quest starts. Only the generated Lua tables load in game.

Run `python addons/tests/run_set_builder_tests.py` to exercise the shipped manifest with the project's Lua 5.1 runtime and WoW UI mock. Run `python addons/tools/package_set_builder.py` to build and verify the release ZIP.

Run `python addons/tools/build_set_stat_conversions.py` to regenerate the class/level tables from `work/set-builder-reference/stat-conversions-71139.json`. The source is ForeverDB's original extraction of the Forever client tables. The health hotfix is separately attributed to Blizzard. Regression checks enforce equivalent primary/direct-stat scores for all 30 roles, all 60 levels and both modes, plus real AP-only gear, enchants, suffixes and selected talents.

Run `python addons/tools/build_set_talents.py` to refresh the bundled talent catalogue from the workspace's talent compendium. Then run `python addons/tools/build_set_level_talents.py` to compile the exact-budget allocations. `addons/tools/set_talent_policy.py` contains the utility ratings, role preferences and ability gates. Compilation takes a few seconds; only the resulting Lua tables load in game.

Tests validate 3,600 full gear plans, all 21,600 talent allocations, live progression from each of the 144 bracket and Talented combinations, activity differences, ability unlocks, target-level respecs, all 44 reference routes, class equipment restrictions and the guided setup. A small exhaustive search independently checks the optimizer. A content signature catches stale generated allocations. These checks run in a Lua mock.

To regenerate the catalogue, run `python addons/tools/build_set_catalog.py "<Forever Interface/AddOns directory>"` with QuestieDB 1.1.14 and ForeverDungeonJournal 3.0.8 installed. The offline build uses Python with `cbor2` and `lupa.lua51`. In `work/set-builder-reference`, keep `codex-gear-audit.json`, `everlook-items-audit.json`, `text.en.json`, `sources.json` and `quests.json`. In its `full-71346` subfolder, put the matching Wago Item, ItemSparse, ItemEffect and ItemXItemEffect CSV files named by table, Forever Spec's English item export as `spec.json` and the WoWSims Forever database as `sim.json`. The generator prints the number of IDs in each inclusion and exclusion category.
