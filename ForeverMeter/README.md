# Forever Meter

With Forever Battleground Stats installed, **Full stats** on a battleground recap opens the detailed scoreboard and team comparison for the latest match.

Left-click the red bar chart on the minimap to toggle the primary meter. Right-click for character statistics. Drag to save its position for this character. New profiles use the suite's amber heading colour. Both meters keep the accent you select in **Menu → UI colour**.

A standalone combat meter for **World of Warcraft: Forever** (interface 16001). It uses Blizzard's combat sessions and two independently positioned windows. The first opens on damage done. The optional second opens on healing done.

Open **Esc → Edit Mode** and click a highlighted meter. Drag to move it, use the arrow keys for fine adjustments or hold Shift for larger steps. Use the **Width** and **Height** sliders or drag the bottom-right corner to resize. **Edit secondary** and **Edit primary** let you select a hidden or overlapping window. A hidden meter appears only while selected.

**Revert Changes** undoes edits to the selected meter. **Reset To Default Position** keeps its current size. Use **Save** or **Revert All Changes** in HUD Edit Mode to finish. Saving from a Blizzard preset prompts you to name the new layout. Both windows stay fixed during play.

Switching layouts restores both windows. Account layouts share meter placement across characters on this installation. Character layouts keep it on that character. Existing meter positions carry forward. The addon stores placement locally, so Blizzard's layout export string omits it.

## Getting started

Install the `ForeverMeter` folder under `_forever_/Interface/AddOns/` and restart WoW. The manifest belongs directly at `AddOns/ForeverMeter/ForeverMeter.toc`. Type `/fm show` to open the primary window. To use Forever Meter as your only addon meter, you can disable Details and its companion plugins in the character-select AddOns list.

| Control | Action |
| --- | --- |
| Left selector | Choose damage, DPS, healing, HPS, absorbs, damage taken, avoidable damage, enemy damage taken, interrupts, dispels or deaths. |
| Right selector | Pick Current fight, Overall, or a named fight from the client's history. |
| Clear | Reset WoW's shared combat sessions in one click. Current, Overall and the fight list empty in both tracker windows. The next fight starts fresh. Other addons reading the same native meter also see the reset. |
| Click a ranking | Inspect that source's spells. Enemy damage taken opens its contributors. A death entry opens Blizzard's recap when the client supplies a recap ID. |
| Hover over a player | See each ability's total and share of that player's output, including melee swings. Damage abilities show DPS and healing abilities show HPS. Hold Shift and use the mouse wheel over the player to page through longer lists. |
| Hover over a spell in a breakdown | See its reported unit, total, rate and additional spell details. |
| Back | Return to the ranking or dismiss a menu. |
| Mouse wheel or footer arrows | Scroll the list or jump by one visible page. |
| Menu → Copy top 5 | Copy the current ranking or breakdown with Ctrl+C. The report includes the metric and fight. |
| Menu → UI colour | Select a preset to recolour both meters, ability breakdowns and character statistics. The same character preference is available under Settings → AddOns → Forever Meter. Player bars use their class colours. |
| Esc → Edit Mode | Select a meter to move or resize it in the active layout. |
| Menu → Show second meter | Keep two different metrics or fights visible together. |
| Menu → Last activity recap or `/fm recap` | Reopen your latest battleground, dungeon or raid recap. |
| Menu → Battleground statistics or `/fm pvp` | Compare lifetime matches, win rates, killing blows, deaths and kill/death ratios for each battleground and in total. |
| Menu → All character statistics or `/fm stats` | Browse lifetime counters by their category icons. Search by name or category, then scroll or page through matching entries. |
| `/fm`, `/fm show`, `/fm hide` | Toggle, show or hide the primary meter. `/fm second` toggles the second. |
| `/fm resetui` | Show the primary meter and preview both windows' default positions and sizes in HUD Edit Mode. Choose Save to keep the reset. |

Damage rows keep the icon, name, total damage and DPS on one line. At narrow widths the group share appears in the player hover. Wider rows also show it beside DPS. The footer shows group DPS using total damage divided by elapsed fight time when both are readable. Other metrics show their chosen total or rate. In restricted combat, native widgets display the amounts Blizzard supplies. The addon omits calculated shares and copyable reports when their inputs are restricted. Some sources only become eligible for a breakdown after restrictions lift.

In a battleground the rankings, totals, percentages, bars and copy report use friendly players. Forever Meter checks WoW's team marker, group roster and available scoreboard team data. Players whose team cannot be verified are omitted. A restricted friendly amount can still appear on its own row. A team total or share appears when the friendly amounts can be added.

The statistics browser reads the same character counters as WoW's Statistics page. It includes Alterac Valley, Arathi Basin, Darkspear Islands and Warsong Gulch when their counters are available. A star beside losses means the addon calculated played minus wins, subtracting separately reported draws when available. Unreported draws can therefore count toward starred losses. A dash means a value is unavailable or a win rate has no matches to use. [Blizzard's Forever statistics UI](https://github.com/Gethe/wow-ui-source/blob/forever/Interface/AddOns/Blizzard_Statistics/Camelot/StatisticsFrame.lua)

**All battlegrounds** adds played, won and lost across the maps with recorded match results. Win percentage is total wins divided by total games played. An incomplete column shows a dash. If the client reports only overall match results, the row uses those instead.

**Kills** counts your killing blows. **All battlegrounds** adds kills and deaths across maps with recorded activity. Empty maps contribute nothing. If an active map is missing a counter, the row uses the client's battleground total for that counter when available. **K/D** divides total kills by total deaths and shows a dash when either count is unavailable or deaths are zero.

Forever Meter saves window settings per character. Upgrading removes the old saved fight exclusions and Overall snapshots. The client supplies any history available before the first Clear. Lifetime statistics stay with the character when combat is cleared. If the window suggests enabling tracking, search for **Damage Meter** in WoW Options.

## Activity recaps

At the end of a battleground, the recap shows the result, duration, honour gained, killing blows, deaths, and personal damage and healing with your rank among friendlies. Map-specific objectives appear with the names and values the scoreboard supplies, including zero flag returns. Late scoreboard updates refresh the recap in place. [Forever PvP scoreboard API](https://raw.githubusercontent.com/Gethe/wow-ui-source/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/PvpInfoDocumentation.lua)

Dungeon and raid recaps combine tracked trash and boss pulls. They show your damage and healing, rank among observed group members, deaths, bosses defeated, failed boss attempts and time tracked. A recognised final boss, completed instance lockout or group-finder completion opens the recap. Leaving after activity without a completion signal shows **Left instance**. Tracking starts when you enter the instance, reload the UI or clear the meter. Tied totals share a rank. A dash marks an unavailable amount, and a rank appears once the comparison data is readable. [Forever combat sessions](https://raw.githubusercontent.com/Gethe/wow-ui-source/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/DamageMeterDocumentation.lua)

Only the most recent recap is kept in memory. **Clear** discards it along with tracked pulls. Reloading the UI or logging out also discards it. Lifetime character statistics remain available under `/fm pvp` and `/fm stats`.

## Analysis of the installed Details build

The reference was the local Forever release `Details.20261109.15410.172` and its `Details_Camelot.toc`. The installed package includes both modern and legacy implementations. The manifest loads combat, actor and spell containers plus separate modules for windows, reports, saved data and plugins. Details' published API describes a much broader set of historical combat attributes than Forever exposes through its native meter. [Details source](https://github.com/Tercioo/Details-Damage-Meter) · [Details API reference](https://github.com/Tercioo/Details-Damage-Meter/blob/master/API.txt)

| Area | What the installed code does | Forever Meter 0.1.0 |
| --- | --- | --- |
| Combat collection | The Forever parser listens for native session updates, associates session IDs with segments and maintains a second combat model. The segment picker has providers for game and Details history. | Queries the selected Blizzard session by type or ID. WoW owns combat boundaries, ranking, rates and pet attribution. |
| Analysis | The breakdown provider builds player, spell, target and comparison views. The death path uses recap data. | Offers source-to-spell inspection, contributor rows, eleven metric views and the native death recap. |
| Window management | Instance code maintains geometry, snap links and group moves. The Forever parser also contains paths to place Blizzard session windows over Details instances and swap displays. | Uses one parent anchor per window, no inter-window dependencies and a fixed row pool that grows with the viewport. A refresh updates visible rows in place. |
| Sharing and persistence | Report windows format lines for destinations such as chat. Profiles, per-character data, segment storage and layout imports have separate lifecycles. | Offers a top-five copy field and per-character window settings. Historical fights come from the client's retained session list. |
| Extensions | Installed companions include Compare, Encounter Details, Data Storage, Raid Check, Tiny Threat, Streamer and Vanguard. | Long-term archives, encounter graphs, side-by-side player comparison tools, threat, raid checks, skins and plugin compatibility are outside this release. |

Concrete functions inspected include `bParser.MakeAsOverlay`, `windowSnap.ImportLayout`, `windowSnap.BeginMove`, `windowSnap.EndMove`, `AllInOneWindow:RefreshWindow`, `GenerateGameSegmentData` and `Details:SendReportLines`. Window handoffs, snap restoration and scrolling through changing ranks provide specific cases worth testing. The reported glitch still needs an in-game reproduction to identify its cause. [Details window integration](https://github.com/Tercioo/Details-Damage-Meter/blob/master/core/parser_nocleu.lua) · [Details window snapping](https://github.com/Tercioo/Details-Damage-Meter/blob/master/classes/class_instance_snap.lua)

One specific finding in the installed version is in `bParser.UpdateDamageMeterSwap`. Its return-to-Details branch hides the native meter and returns before the cleanup loop that releases its windows and refreshes the Details display. Whether your setup entered that branch is unknown. Forever Meter keeps combat refreshes separate from geometry and only changes frames it creates.

## Verification

Run `python addons/tests/run_meter_tests.py` from the workspace root with the repository's Lua 5.1 test runtime. The suite exercises the actual TOC load order, mock combat-session API and frame callbacks. It covers combat restrictions, event bursts, disappearing data, historical IDs, spell and death drilldowns, scrolling, HUD Edit Mode controls, saved settings and recovery after screen size changes. Blizzard's documentation specifies the exact session structures, conditional identifiers and widget APIs used here. [Forever meter API](https://raw.githubusercontent.com/Gethe/wow-ui-source/forever/Interface/AddOns/Blizzard_APIDocumentationGenerated/DamageMeterDocumentation.lua) · [Blizzard's session window](https://github.com/Gethe/wow-ui-source/blob/forever/Interface/AddOns/Blizzard_DamageMeter/DamageMeterSessionWindow.lua)

For a live check, compare a completed pull's damage total and DPS with Blizzard's meter for the same fight. Open a player's spells, swap to healing in the second window, resize the first in HUD Edit Mode, save and type `/reload`. Confirm that both windows retain their settings and the next pull updates only the selected views.
