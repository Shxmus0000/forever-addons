# Forever Party Quest 0.6.0

A **WoW Forever (interface 16001)** addon for questing together. Open it using the **circular map icon beside your minimap**, styled to match Forever Profit and standard addon launchers.

**Left click** the icon to open or close the addon. Use the panel's tabs for Group route, Party status, Needs attention, Dungeons, Raids and Talents. **Right click** the icon to open dungeon quests directly. **Drag** it around the minimap to reposition it; its position is saved per character. Commands remain optional shortcuts. The gold navigation tabs, dark frame and column-based lists match Forever Profit's design.

## Install

**0.3.3 party sync fix:** both players should update to this release and reload the UI (or restart WoW). Earlier releases could discard a party member's messages because they treated Forever surnames as realms. This version uses native full character names, preserves multipart transfers during unchanged roster events, and shows transfer progress or local errors in **Party status**. Click the minimap icon, then **Sync / rescan**, on both clients after updating.

Every party member needs **Forever Party Quest**, **Questie**, and **QuestieDB** enabled. **TomTom** is recommended for the navigation arrow. Use the Forever versions of those addons. Questie 12.6.4's interfaces and the current QuestieDB public contract were checked during development.

**Updating:** restart WoW after installing 0.6.0. Saved settings are preserved. Install the same release on every party member for consistent quest eligibility. The protocol remains compatible with 0.2.x/0.3.x/0.4.x/0.5.x, but older clients do not advertise pickups for the entire instance catalog. Version 0.1.0 uses an older sync protocol.

**0.6.0:** the main panel now includes icons on its tabs and rows: class icons, native talent/spell artwork, build icons, quest-action icons and instance artwork when available from the loaded Encounter Journal. Rows use category/class icons when specific artwork cannot be resolved. **Share all** in Group route, Dungeons and Raids queues every natively shareable, non-failed quest in your log for the normal party share API, including quests outside the route. Offers are spaced by 16 seconds so acceptance dialogs have time to finish. **Stop all** cancels the bulk queue. It works with auto-share disabled and with party members who do not have this addon; the game checks each recipient's eligibility, log space and range. Validation: 117 automated tests and four two-client simulations.

**0.5.0:** dual-spec talent guides. Each character can save a separate build for spec 1 and spec 2. The spec selector edits either guide, and live advice, highlights, tooltip targets and respec checks automatically follow the active spec. Unfollowing one spec leaves the other intact. An existing single guide migrates once to the spec active when the update first detects it. Unknown or changing configurations pause advice instead of comparing against another spec's talents. Validation includes 109 automated tests and the dual-spec event, migration, inactive editing and allocation-isolation regressions.

**0.4.7:** recommended level ranges are green when every party member is within the range (including the endpoints), red if any known member is below it, grey when everyone is above it, and yellow when some are within range and others are above it with nobody too low. Unknown ranges or incomplete party levels stay neutral unless a known member is too low. Hover still shows individual levels.

**0.4.5:** both catalogs sort by recommended minimum level, then maximum level, then name. The **Rec. Level** column shows the suggested range next to each instance. Details compare the party's current levels with that range, and hovering lists each member's level. This comparison includes party members without the addon; their quest eligibility still requires sync. Live Group Finder suggestions take priority over bundled launch ranges. Grouped wings show their combined range. Unknown ranges sort last and are labelled Unknown. Validation: 103 quest/UI/talent tests, including level sorting, live suggested levels versus entry requirements, raid ranges, wing aggregation and unknown member levels.

**0.4.4:** the dungeon and raid catalogs also hide instances without confirmed party pickups or in-log quests. **Show unavailable / Hide unavailable** works on the catalog as well as inside an instance. Filtered counts reflect the quests shown. All clients check catalog quest eligibility before an instance is selected, so a friend's off-zone pickup can reveal an otherwise hidden instance. Pending or stale party eligibility is not treated as available; lists update after indexing and sync. Validation: 98 quest/UI/talent tests and four two-client simulations, including a friend-only pickup in an unselected instance.

**0.4.3:** dungeon and raid quest lists hide unavailable quests by default. Use **Show unavailable / Hide unavailable** to toggle the full list. The choice is shared between both tabs for the current session; reloading starts with unavailable quests hidden.

**0.4.2:** dungeon and raid browsers show one row per quest name, including repeated faction/city versions such as A Donation of Wool. Counts and pagination use these grouped rows. Clicking chooses an available version, preferring your own eligible version; hovering shows the other versions and their requirements. Each underlying quest ID keeps its own party progress and pickup location. Three new regressions cover duplicate rows in both browsers, correct pickup destinations and different versions needed by party members (95 quest/UI/talent tests total).

**0.4.1:** native talent tooltips show the followed build's final rank. Blue outlines mark the next talent; red outlines mark other talents that still need points. Quest pickup filtering independently checks current level, class and Forever's custom race masks, rejects unknown records, rechecks local availability when planning and navigating, and rescans after reputation, skill and spell changes. Party members' active quests remain in the help route. The dungeon/raid catalog still has its explicit all-quests view for inspecting unmet requirements; unavailable entries cannot become pickup directions. Availability still depends on QuestieDB describing the server's quest requirements correctly.

Extract the `ForeverPartyQuest` folder into `World of Warcraft/_forever_/Interface/AddOns/`. The manifest should be at `AddOns/ForeverPartyQuest/ForeverPartyQuest.toc`. Fully restart the game to discover the new addon, then form a normal party and type `/fpq`. The initial availability scan runs over multiple frames and pauses during combat. Allow it to finish on every member before judging the pickup list.

## How it works

1. **Share first.** Members exchange their current quest logs and their own eligibility results. Missing quests are checked against Questie's prerequisite, class, race, level, reputation and other availability rules, plus the recipient's completed quests and free quest-log slots. A share is proposed only when an eligible recipient and an owner with a natively shareable quest are known. When several people own the same quest, one owner is selected deterministically.
2. **Offer quests one at a time.** Auto-share is enabled initially. The owner invokes the normal Share Quest API, and guidance waits up to 15 seconds for the normal acceptance dialog. You accept manually. Blizzard remains authoritative about range, log capacity and actual eligibility. “Offered” means an attempt was made, not that everyone accepted. The addon does not repeatedly offer a declined or failed quest in the same party session. `/fpq retry` explicitly resets your offers. Combat delays sharing; clients that require a click can use **Share next**.
3. **Collect missing quests.** Available, uncompleted quests with known starters in the current map become pickup stops for the members who can accept them. Item-started quests can point to known item drop sources; obtain and use the item to begin that quest. There is no automatic quest acceptance or reward selection. Newly accepted quests add their objectives on the next sync.
4. **Finish the whole party's work.** The route combines every synced member's unfinished objectives located in this zone. A quest remains relevant even if you do not have it, already finished it, or cannot accept it. Each objective lists the people who still need credit. It disappears only when all those members finish, abandon it, leave, or become stale/offline. Proximity alone never marks an objective complete.
5. **Hand in together.** The default places all mapped objectives before completed quest turn-ins. The party leader can untick the batching option to mix ready turn-ins into the objective route. Use that for a full quest log or an important quest-chain unlock. Full logs suppress additional pickups/shares for that recipient and produce a warning. The addon never abandons a quest to free space.

## Panel and commands

- **Group route:** ordered pickups, objectives and ready turn-ins, plus share status. Select a stop, then **Navigate**. Hover to see objective text and each person's progress.
- **Share all:** offers all your shareable logged quests to the party once per click, independently of the route's owner/eligibility selection. It pauses while in combat, dead, or waiting for an existing share offer, and skips quests abandoned or made unshareable before their turn. The queue stops on a party change or sharing API error. **Stop all** cancels the remaining bulk offers; it does not change your existing auto-share preference or withdraw an offer already sent. Recipients still accept each normal game dialog manually. Actual raid-group sharing remains disabled.
- **Party status:** quest and pickup counts, zone and age of the last complete snapshot. A member without the addon is explicitly unknown; their full log cannot be discovered remotely.
- **Needs attention:** unmapped objectives, other-zone work, failed quests, stale/offline members, full logs and provider errors.
- **Dungeons** or `/fpq dungeons`: select an instance, then click an attainable quest for directions to its pickup source. See the dungeon browser details below.
- **Raids** or `/fpq raids`: a separate catalog for raid quests, requirements and pickup directions. Browsing works solo or in a party; in an actual raid group, eligibility is local because the existing party sync remains paused.
- **Talents** or `/fpq talents`: browse builds, preview level allocations, and follow a build for live spending guidance.
- **Defer 10 min:** temporarily skip the pending share or selected stop on this client. It does not mark anything complete. **Restore stops** cancels these local deferrals.
- **Sync / rescan** or `/fpq sync`: refresh the log and rescan local quest availability.
- `/fpq share`: offer the next eligible quest owned by you.
- `/fpq retry`: allow your eligible quests to be offered again; useful after moving into range or freeing a slot.
- `/fpq follow`: toggle advancing your arrow when the stop disappears from the combined plan. Initially enabled. Start navigation with **Navigate**. Only this addon's TomTom waypoint is removed or replaced.
- `/fpq help`: command reminder. Escape closes the panel; drag its background to move it.

The leader's turn-in preference and latest same-zone position anchor the route. Clients converge after receiving the same party snapshots; they may briefly show different routes while syncing. Deferrals and navigation selections are local. A party member in another zone still contributes objectives that actually have coordinates here, but their remote-zone pickups/shares are not added. Raid syncing/sharing is paused; this version is designed for ordinary parties and solo use.

## Dungeon and raid quest browsers

Open **Dungeons** or **Raids**, choose the instance you intend to run, then **click a Pick up quest**. The addon creates a TomTom waypoint (or a native map waypoint when available) and shows the quest giver, zone and coordinates. The **Navigate** button repeats directions for the selected quest. **Back to dungeons / Back to raids** is always available inside an instance, including empty, loading and error screens. It restores the catalog page you came from. **Previous page / Next page** only paginate; on the first detail page, Previous becomes **Back to list**.

The two catalogs split the installed Questie instance table using raid AreaTable IDs. Duplicate names and wings are grouped. Instances sort from lowest to highest suggested level, with unknown ranges last. By default, only instances with party pickups or in-log quests appear; **Show unavailable** reveals the entire catalog. Non-dungeon portal zones, PvP halls and battlegrounds are excluded. This table includes later-expansion entries and does not prove that an instance is accessible on Forever. The first use builds an index over several frames and pauses during combat.

Level sources: live `C_LFGList.GetActivityInfoTable` suggested levels (not minimum entry levels), with bundled Classic dungeon launch ranges from [Forever Mastery's client-data table](https://forevermastery.com/en/tools/leveling) and new-dungeon ranges from [Blizzard's dungeon overview](https://worldofwarcraft.blizzard.com/en-us/news/24301455/explore-the-new-dungeons-of-world-of-warcraft-forever). No historical expansion levels are assumed for unsupported raids or dungeons. Suggested levels are guidance, not a guarantee that the party has the gear or roles for every wing.

Related quests are found from category, alternate areas, parent/subzone mappings, NPC/object spawns and zone fallback, item drops/containers/vendors, quest givers and finishers, kill credits, spell objectives, event/hidden coordinates and references, and required source items. The index also follows grouped/alternative prerequisites, breadcrumbs, parent quests and enabling quests, with cycle protection. Earlier steps are labelled **Prerequisite**. An outdoor quest whose items also come from an instance can appear in its list; association does not mean exclusive completion there. Counts include both factions/classes, completed quests and prerequisite steps, not just unique quests currently obtainable by this character.

The default view shows **quests you or a synced party member can pick up or already have**, with columns for name, availability and requirements/party status. It checks prerequisites, level, faction/class, completed history and quest-log space. **Show unavailable** includes other known quests and prerequisites; **Hide unavailable** restores the filtered list. An empty filtered result can itself be clicked to show all quests. Selecting an instance requests eligibility checks from other party addons without opening their browser. Hover for full requirements, ownership and unknown peer eligibility. Missing/stale peers are never assumed eligible.

**Sync / rescan** rebuilds the entire instance index, including after it previously completed or failed. An empty provider catalog is retried when ready. A failed quest record is reported as partial coverage instead of discarding every other match. Locked follow-ups remain locked; click an attainable prerequisite for its pickup directions. Database omissions are labelled **No data**, separately from filtering and unmet requirements. The addon cannot manufacture quests absent from its data source.

Pickup searches cover all zones, not just the current zone. Same-world distances are used when HereBeDragons is available; otherwise current-zone sources are preferred and other destinations use a stable order. Item-started quests describe obtaining and using the item. An inside-dungeon starter without usable interior coordinates points to a labelled outdoor entrance, with instructions to find the giver inside. Missing or phase-specific coordinates are reported without inventing a location. Waypoints are destinations, not a sequence of flight paths, portals or transport legs.

Clicking a quest still respects the pending share queue. Finish/defer sharing, then click again. A dungeon pickup arrow is kept separate from the current-zone route and is not cleared just because its giver is elsewhere. It clears when the synced group no longer needs that pickup; it does not automatically redirect you to a different zone quest. The normal route resumes when you select a route stop and click **Navigate**.

## Routing and data limits

The route is a **map-distance heuristic**, not a guarantee of the globally fastest XP/hour or a walkable path. It prioritizes collecting available quests, uses nearby destinations with a bonus for work benefiting several members, then performs two bounded route-shortening passes inside each phase. Distances use map dimensions. Dense spawn fields are sampled to at most 96 real locations per objective; they are not replaced with fictional center coordinates.

There is no terrain graph, cave/floor traversal, transport planning, travel-time model, combat difficulty model or drop-rate/XP optimizer. Use the game map and Questie's icons to navigate around obstacles. Banked items, escort scripts, reputation objectives, stage changes and uncommon quest mechanics may need manual interpretation. Source-item work without a mapped native objective is not synthesized into invented instructions.

Questie/QuestieDB supply discovery, prerequisites and locations, including their current Forever coverage and errors. This addon cannot enumerate quests absent from that database or prove that an NPC currently offers a quest. It excludes phase-specific spawn coordinates when their phase cannot be verified, and lists unsupported or out-of-zone active work under **Needs attention**. Completed historical quests are not offered again, including repeatable quests. Unknown data never becomes a fabricated coordinate or a claim that the zone is fully cleared.

**Normal turn-ins remain manual.** They appear when the client reports the quest complete, and may unlock a new pickup wave. The batching preference can delay chain unlocks; switch it off when that tradeoff is undesirable.

## Talent guide and live build following

Open the minimap panel's **Talents** tab. Use **Spec: 1 / Spec: 2** to choose which guide to edit, select a build for your class, and click **Follow spec 1 / Follow spec 2**. Repeat for the other slot. Both choices are saved per character. The selector only edits the guide; switch your actual spec using the game's talent window. When your active spec changes, the addon automatically uses that slot's guide and opens its saved build in the talent browser. An empty slot shows no live guidance and never borrows the other slot's build. **Classes / builds** lets you browse all nine classes; following is restricted to your character's class. **Unfollow spec 1 / Unfollow spec 2** removes only that slot's guide, without resetting talents.

The addon bundles the [WoW Forever Talent Compendium](https://wow-forever-talent-compendium.loosecocoa8.chatgpt.site), with **44 builds across nine classes**, from the 16 November 2026 snapshot. No web connection is needed in game. Each build retains its original guide URL, calculator code and final rank allocation. Hover its heading for the source. Preview a level from 1–60 with **Set**, and toggle **View** between allocations and the complete point order. These are prerequisite-valid routes to the source builds, not independently optimized leveling recommendations.

When following a build, the addon compares your actual purchased ranks against its final allocation. It chooses the next legal missing point in the guide order, allowing valid points taken in a different order and points saved up across levels. Opening the native talent window displays the advice below it and outlines the next talent in **blue**. Other build talents with missing points have **red** outlines, including talents for later levels. Talents already at their build target have no outline. Hover any build talent to see **Final build: rank/maximum**, including partially allocated targets such as 3/5. The guide's allocation and point-order rows also show this on hover. Advice updates while previewing changes; spending and applying talents remain manual.

- **Respec needed:** committed ranks exceed the target rank or belong to talents absent from the final build. Hover Live guidance for the full mismatch list. Reset/respec manually through the game's normal interface, then follow the recalculated advice.
- **Undo pending changes:** the preview differs from the build. Cancel or correct the pending changes first; the addon checks again afterwards before recommending a respec.
- **Build complete:** actual purchased ranks match the whole build.
- **Live advice paused:** the active configuration, spell names or rank limits could not be matched reliably. Unknown data never triggers a respec recommendation. Live matching currently requires the guide's English talent names and matching Forever talent data; the offline guide remains browsable.

Bonus/granted active ranks are excluded from purchased-point comparisons. The native overlay hides during inspection, while viewing an inactive spec, or when displaying a different configuration. Talent data is local and is not sent to party members. The guide is a bundled snapshot, so changed game talents require an addon data update.

## Sync and saved settings

Party-only addon messages carry quest IDs, objective progress/text, available/eligible IDs, current zone/position, remaining log capacity, share-attempt state, selected dungeon and explicitly checked dungeon quest IDs. No public chat or whisper messages are sent. Messages are split below the client byte limit, paced, retried on throttle and assembled atomically; incomplete snapshots never erase a log. Only current party senders are accepted. Stale snapshots are excluded after 100 seconds. Party logs are held only in memory; saved variables contain this character's settings. Leaving a party drops departed members and queued packets. Auto-share attempts reset when party membership changes or on reload.

## Validation

Development checks run under Lua 5.1 and exercise all modules, actual UI construction, normal/failed quest log reads, route ordering, friend-only objectives, differing completion states, eligibility, phased/unmapped coordinates, deferrals, malformed/out-of-order/duplicate packets, abandoned quests, stale members, message throttle, share selection restoration, manual/automatic sharing and navigation. Dungeon regressions cover wing grouping, objective/drop-based association, locked/completed and party-only eligibility, cross-zone and interior pickups, item starters, missing coordinates, click actions and waypoint lifetime. A separate two-client simulation exchanges actual packet strings through independent Lua event loops and tests reciprocal sharing, group progress and dungeon eligibility requests without opening the other client's UI.

Run from the workspace:

```text
python addons/tests/run_party_quest_tests.py
python addons/tests/party_quest_multiclient.py
python addons/tools/audit_instance_quests.py
python addons/tools/preview_party_quest.py
python addons/tools/preview_party_quest.py --talents
python addons/tools/preview_party_quest.py --raids
python addons/tools/preview_party_quest.py --empty
python addons/tools/package_party_quest.py
```

The offline preview uses actual Lua controls with approximate fonts/native frame art. **An in-game multiplayer smoke test remains required:** use two characters with different logs, accept a shared quest, compare counters, finish one character's objective before the other's, test an unshareable/locked quest, fill a quest log, turn in and discover a follow-up, change zones, and leave/rejoin. Verify the TomTom arrow and the native sharing result on the live client.

The 0.4.1 suite passes 75 quest/UI/identity tests, 17 talent tests and three two-client simulations. Talent regressions validate all 44 routes and 2,640 level allocations, native API mapping, out-of-order valid points, excess ranks, pending changes, missing data, bonus ranks, red/blue outlines, final-rank tooltips without duplicate lines, inspection/spec guards and browser controls. Eligibility regressions cover class restrictions, custom race bits above 32 bits, current level bounds, unknown data, stale pickups/shares and retaining a friend's class-specific objectives. A live-client talent smoke test remains necessary: follow a build, open talents, hover early and later talents, preview a point, undo it, apply a valid point, and verify the next recommendation. Check the respec warning with an already incompatible allocation; no paid reset is needed to test the warning.

## Development references

The 21 November 2026 audit of installed QuestieDB 1.1.3 read **5,982 baked quest records**, covering the catalog's **76 dungeon and 35 raid entries**. There were zero index errors, every directly categorized quest was retained, and all associations from the 0.3.3 baseline were preserved. The expanded index found matches in 32 entries. The remaining catalog records have no matching data in that installed snapshot. This verifies stored-fact coverage, not completeness against the live server; player-specific runtime corrections are outside the offline audit. The JSON report is generated in `outputs/ForeverPartyQuest-0.4.0-instance-audit.json`.

- [QuestieDB public API](https://github.com/Questie/QuestieDB/blob/master/docs/api.md) and [quest field schema](https://github.com/Questie/QuestieDB/blob/master/src/meta/questMeta.lua).
- [Questie quest projection and availability checks](https://github.com/Questie/Questie/blob/master/Database/QuestieDB.lua).
- [Exported Forever client API definitions](https://github.com/reckhou/WoWBlzCode/tree/main/Forever/BlizzardInterfaceCode/Interface/AddOns/Blizzard_APIDocumentationGenerated) and the native Vanilla `QuestLogFrame.xml` Share Quest handler from that export.

References were checked on 16 November 2026. External addons remain separate runtime dependencies; their source/database is not bundled in this addon.
