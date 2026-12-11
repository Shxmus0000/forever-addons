# Forever Battleground Stats

Open the draggable minimap button or type `/fbgstats`. Right-click the button to inspect the latest match. Forever Minimap Menu includes both shortcuts. With Forever Meter installed, **Full stats** on its battleground recap opens the match report.

## Read your results

- **Overview** shows totals and personal bests across saved games, alongside average values for the last five and ten games. Choose yourself, your team, opponents, or both teams. Filter by battleground to compare like maps. Win rate uses games with known outcomes, including draws. Damage and healing per minute use the duration of the match.
- **Trends** plots the selected statistic for up to ten games from oldest to newest. Hover a bar for the map, outcome and exact value. Click it to inspect that match.
- **History** lists completed games, with duration, result and your damage and healing. Select a game for its full report.
- **Battlegrounds** compares win rates and average damage and healing by map. Select a map to open its five- and ten-game comparisons.
- **Teams** compares damage, healing, killing blows, honourable kills, deaths, honour and each objective the map reports. Rated games can also supply team ratings and MMR.
- **Players** ranks scoreboard participants by the chosen statistic. Pick a player for their totals, rates, map objectives, visible ranks and share of each complete team total. Rated matches also display the individual rating and MMR fields supplied by the client.

The journal retains the latest 250 completed battlegrounds **per character**, starting when the addon is installed. A recorded zero counts in an average. A dash means that statistic was unavailable. An average such as **340 (3/5)** uses the three games with a complete value in the last five. Team totals require the reported team size and a value for every player. A team subtotal marked with an asterisk covers only known values. Unknown results are excluded from win rate.

## Play with friends

Use **Played with** on Overview, Trends, Battlegrounds or History to search for recorded players and select one or more. Every selected player must match. **Same team** finds matches where all of them appear on your team, including older saved scoreboards. **Queued together** uses the group recorded when you joined that battleground queue.

Selecting your first player switches the statistics to **You + selected**, combining your damage, healing, kills and objectives with those players. You can also choose your own statistics or a team scope. Win rate and rolling averages use the filtered matches. Combined totals require a recorded value for you and every selected teammate, and missing values remain unavailable. Killing blows per death uses the combined kills and deaths. Clear the player selection to restore all players.

Queue groups are recorded for new queues while the addon is running and saved across UI reloads. Each queue keeps its original group if the party later changes. The accepted queue supplies the match's group, including when several queues are open. Match reports and history tooltips show the recorded companions, a solo queue or unknown membership. Queue rosters can be partial when some identities are unavailable. Earlier matches and queues already in progress when tracking begins have unknown queue membership and cannot match **Queued together**. Filtering uses character identities and realm names where available.

The addon listens for the end of a battleground and updates its entry as final scoreboard rows arrive. Leaving early does not create a completed game. It reads the available scoreboard without changing the faction filter in Blizzard's window.
