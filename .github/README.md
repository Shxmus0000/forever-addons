# WoW Forever addons

| Addon | CurseForge project | Player guide |
| --- | --- | --- |
| Forever Bank Alt | [Forever Bank Alt](https://www.curseforge.com/wow/addons/forever-bank-alt) | [Saved account inventories and gold](../ForeverBankAlt/README.md) |
| Forever Battleground Calls | [Forever Battleground Calls](https://www.curseforge.com/wow/addons/forever-battleground-calls) | [Incoming and Clear calls](../ForeverBattlegroundCalls/README.md) |
| Forever Battleground Stats | [Forever Battleground Stats](https://www.curseforge.com/wow/addons/forever-battleground-stats) | [Scoreboards and rolling match statistics](../ForeverBattlegroundStats/README.md) |
| Forever Chat | [Forever Chat Tools](https://www.curseforge.com/wow/addons/forever-chat-tools) | [Chat styling, full-line copying and profession pins](../ForeverChat/README.md) |
| Forever Craft Orders | [Forever Craft Orders](https://www.curseforge.com/wow/addons/forever-craft-orders) | [Crafting noticeboard and COD delivery](../ForeverCraftOrders/README.md) |
| Forever Flightbook | [Forever Flightbook](https://www.curseforge.com/wow/addons/forever-flightbook) | [Flight times and destination tooltips](../ForeverFlightbook/README.md) |
| Forever Lifeline | [Forever Lifeline](https://www.curseforge.com/wow/addons/forever-lifeline) | [Party and raid click-casting, buffs and healing prompts](../ForeverLifeline/README.md) |
| Forever Meter | [ForeverMeter_1](https://www.curseforge.com/wow/addons/forever-meter2) | [Combat meter](../ForeverMeter/README.md) |
| Forever Minimap Menu | [Forever Minimap Menu](https://www.curseforge.com/wow/addons/forever-minimap-menu) | [Suite minimap dropdown](../ForeverMinimapMenu/README.md) |
| Forever Party Quest | [ForeverPartyQuest](https://www.curseforge.com/wow/addons/foreverpartyquest) | [Group questing](../ForeverPartyQuest/README.md) |
| Forever Profession Browser | [Forever Profession Browser](https://www.curseforge.com/wow/addons/forever-profession-browser) | [Browse recipes and materials](../ForeverProfessionBrowser/README.md) |
| Forever Profession Plans | [Forever Profession Plans](https://www.curseforge.com/wow/addons/forever-profession-plans) | [Profession routes](../ForeverProfessionPlans/README.md) |
| Forever Profit | [ForeverProfit_1](https://www.curseforge.com/wow/addons/foreverprofit-1) | [Professions and auctions](../README.md) |
| Forever Quiver | [Forever Quiver Alerts](https://www.curseforge.com/wow/addons/forever-quiver-alerts) | [Hunter ammunition warnings](../ForeverQuiver/README.md) |
| Forever Ruleset | [Forever Ruleset](https://www.curseforge.com/wow/addons/forever-ruleset) | [Player tooltip rulesets](../ForeverRuleset/README.md) |
| Forever Set Builder | [Forever Set Builder](https://www.curseforge.com/wow/addons/forever-set-builder) | [Gear and talent planning](../ForeverSetBuilder/README.md) |

## Suite controls

With Forever Minimap Menu enabled, click the minimap compass to reach the loaded Forever addons that provide buttons. Its rows preserve the individual click shortcuts. Disable the menu and reload to restore the separate buttons. Other addons’ minimap buttons keep their positions. Forever Ruleset appears directly in player tooltips.

Each standalone minimap button opens or closes its main view on left click. Drag a button to save its position for this character.

| Addon | Main view | Right click |
| --- | --- | --- |
| Forever Chat | Search the current chat tab | Pinned professions |
| Forever Craft Orders | Crafting noticeboard | My crafting |
| Forever Profession Browser | Profession recipes and materials | Enchanting catalogue |
| Forever Profit | Auction prices, shopping, sales and crafting margins | Shopping list |
| Forever Profession Plans | Profession skill targets and material requirements | Current plan’s shopping list |
| Forever Set Builder | Gear, enchants and talent plans | Live talent guide |
| Forever Party Quest | Shared quest routes and instance quests | Dungeon quests |
| Forever Meter | Primary combat meter | Character statistics |
| Forever Lifeline | Spell bindings and prompts | Toggle solo frames |

The standalone addons embed the same UI module. After editing `ForeverProfit/SuiteUI.lua`, run `python tools/sync_suite_ui.py`. Use `--check` to verify the copies.

## Release an update

The addon chats and **Forever Addons – Suite-wide Changes** follow the same [development and publishing instructions](../AGENTS.md). A shared UI request can start in any chat. The originating chat updates every affected addon, runs the shared and per-addon regressions, and tracks each release through verified local installation. Run `python tests/run_all.py` to exercise the suite together and each addon individually.

Each completed addon change gets a version and a release on its existing link-only CurseForge project. Before pushing, run `python tools/release.py plan origin/main --head HEAD` to check which addons will publish. CI checks pushes and pull requests for changes in addon folders, including shared UI copies and the root guide packaged with Forever Profit. A missing version bump fails the check and names the manifest to update.

Work in the addon checkout. In the WoW development workspace, this is the `addons` directory. Update the addon, increase the three-part `## Version` in its `.toc` and push the commit to `main` or merge it there. Write the player-facing changes in the version commit message. GitHub Actions builds all suite addons. A version increase submits the ZIP to the CurseForge project identified in the addon TOC and attaches it to a GitHub Release. Adding a project ID to a new addon triggers its first submission. CurseForge makes the file available after approval.

The first push establishes a baseline. Pull requests and the default **Run workflow** option build downloadable ZIPs. To release a current version that is newer than its CurseForge listing, choose **Actions → Build and release addons → Run workflow**, select `main` and the addon, and enter the changes players should see. Check the project's Files tab first when bringing an existing project across.

To build locally, run `python tools/release.py build` from this checkout. The existing builders verify the ZIP members and write to the sibling `outputs` folder. For the full development tools and game tests, clone into a directory named `addons` alongside the workspace's `work` directory.

After a release publishes, the development chat runs `python tools/install_release.py <AddonFolder> <published-version>` on the WoW Forever PC. The installer uses the GitHub CLI to retrieve that tag, checks the recorded CurseForge file ID, GitHub SHA-256 and TOC version, and verifies every installed file. Append `--check` for a read-only comparison. Repeating the install command for the same version verifies an existing installation or repairs it. The previous addon folder is kept under `_forever_\Interface\.forever-addon-installs\<AddonFolder>\previous` when replaced.

## Publishing credentials

The project IDs are stored in the addon TOCs. At upload time the workflow reads the matching WoW Forever patch from CurseForge. To replace the publishing credential, generate an upload token under **Author Settings → API Tokens** in the CurseForge account that owns the projects. From the connected checkout, run `gh secret set CF_API_TOKEN` and paste the new token into its hidden prompt. GitHub also accepts it under **Settings → Secrets and variables → Actions**. [CurseForge upload API](https://support.curseforge.com/support/solutions/articles/9000197321-curseforge-upload-api)

## Recover an interrupted release

Open the failed publish job in **Actions**. For a missing secret, an invalid project ID or an explicit file rejection, correct the cause. Use **Re-run failed jobs** for a settings change, or select the addon in **Run workflow** on the corrected commit for a source change. A retryable draft records the rejected submission. If it points to a different commit, verify the file is absent before removing that draft.

An interrupted upload can leave a draft GitHub Release. Check the CurseForge author's **Files** tab, including files awaiting review. If CurseForge has the file, record its file ID in the draft and publish that GitHub Release. If the file is confirmed absent, delete the draft and rerun the job. The workflow skips completed GitHub Releases and superseded versions.
