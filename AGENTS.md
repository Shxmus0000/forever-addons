# WoW Forever addon development

Each addon has a dedicated development chat. **Forever Addons – Suite-wide Changes** handles requests intended for the entire suite. The chat that receives a request owns it through installation for every affected addon, including shared changes first requested in an individual addon chat. Run Git, tests and release commands from this repository, the `addons` directory in the WoW workspace. The remote is `Shxmus0000/forever-addons`.

| Addon | Scope | Local regression command |
| --- | --- | --- |
| Forever Bank Alt | Designated bank character, account-wide saved inventories and gold, categories and storage filters. Integrates with Minimap Menu. | `python tests/run_bank_alt_tests.py` |
| Forever Battleground Calls | Player-selected battleground callouts and editable instance chat drafts | `python tests/run_battleground_calls_tests.py` |
| Forever Battleground Stats | Completed scoreboards, map objectives, per-character history and rolling performance graphs. Integrates with Meter recaps and Minimap Menu. | `python tests/run_battleground_stats_tests.py` |
| Forever Chat | Native chat styling, Ctrl-click copying, history search, mentions and session profession pins. Integrates with Minimap Menu. | `python tests/run_chat_tests.py` |
| Forever Craft Orders | Player crafting requests, claims and COD delivery | `python tests/run_craft_orders_tests.py` |
| Forever Flightbook | Flight-master destination tooltips, completed ride times and airborne countdowns | `python tests/run_flightbook_tests.py` |
| Forever Lifeline | Party and raid click-casting, missing buffs, healing and dispel prompts, native HUD Edit Mode layouts and Minimap Menu integration | `python tests/run_lifeline_tests.py` |
| Forever Meter | Combat meters, reports and character statistics | `python tests/run_meter_tests.py` |
| Forever Minimap Menu | Optional dropdown for the suite’s minimap buttons | `python tests/run_minimap_menu_tests.py` |
| Forever Party Quest | Group quest routes, quest sharing and instance quests | `python tests/run_party_quest_tests.py` |
| Forever Profession Browser | Recipe and reagent reference inside the native Professions window, optional Forever Profit material quotes | `python tests/run_profession_browser_tests.py` |
| Forever Profession Plans | Profession leveling routes, materials and training | `python tests/run_profession_plans_tests.py` |
| Forever Profit | Auction data, shopping, selling and crafting profitability | `python tests/run_tests.py` |
| Forever Quiver | Hunter quiver, ammo pouch and carried ammunition warnings | `python tests/run_quiver_tests.py` |
| Forever Ruleset | Player tooltip rulesets, same-ruleset evidence and optional group announcements | `python tests/run_ruleset_tests.py` |
| Forever Set Builder | Gear, enchants, talent plans, item scores and the live talent guide | `python tests/run_set_builder_tests.py` |

## Inspect and scope changes

- Read the affected TOC, implementation, analogous feature, tests and relevant CI before editing. Identify the smallest change that meets the request and the compatibility risks across callers. Briefly state the scope and verification plan before proceeding.
- Keep unrelated fixes, renames, dependency updates and formatting out of the diff. Respect existing uncommitted work. Use clear control flow and explain client quirks where they affect correctness.

## Preserve addon boundaries and compatibility

- Reuse the addon's existing models, helpers and error handling. Keep calculations, client API calls, saved data and UI rendering in their established modules. In Forever Profit, follow `Scanner.lua` for price scans, `Market.lua` for auction keys and observations, and `Purchases.lua` for purchase tracking.
- Preserve Lua 5.1 compatibility, the affected addon's TOC interface and load order, SavedVariables, and slash commands. Handle existing saved data and consumers explicitly when a change requires a new format or behavior.
- Keep price units, quantities, timestamps and exact item variants intact. Distinguish missing, stale, partial, invalid and valid-zero data. Label estimates and their assumptions. Successful reads establish the read capability only. Verify write and purchase capabilities separately.

## External actions and verification

- Validate client API responses and user input at the boundary. Respect client throttles, protected actions and ownership checks. Keep requests bounded and cancellable. Retry only appropriate failures and preserve action ownership so retries or duplicate events cannot repeat a purchase, listing or other side effect. Count a transaction as complete only after matching confirmation evidence.
- Run the affected regression commands above. Cover meaningful failures and compatibility boundaries when changing behavior, including incomplete responses, older SavedVariables, or duplicate events where relevant. Use synthetic fixtures and keep credentials and private data out of source, tests and logs.
- Review the final diff against the request. Report checks that passed, failed or could not run. Describe offline Lua checks, installed-file verification and live WoW verification according to the evidence each provides.

## Commit and publishing scope

Use the user's verified GitHub identity as the commit author. Follow the task's current publication instructions. Keep local-only work in the checkout and use the publishing steps below for authorized releases.

## Add a new addon to the suite

This is the standing workflow for every future addon. When setting up its dedicated chat, include its scope, its integrations and the shared-change and release instructions below in the opening brief. A concept chat can use these instructions for future development while the design is being discussed.

During the first implementation, add the addon and its regression command to the table above. Register its package builder in `tools/release.py`. The shared UI integration test, release planner and local installer use that registry. Add coverage for its own controls and integrations, and name its regression runner `tests/run_<addon>_tests.py` so `python tests/run_all.py` picks it up. Add the folder to the manual release choices in `.github/workflows/release.yml`. For each new suite minimap launcher, add its folder to `X-Forever-Launchers` in Forever Minimap Menu’s TOC. Test and release the affected menu package with the new addon. Set up its own link-only CurseForge project and record its project ID in the TOC for the first release.

Once the addon is built, the chat handling onboarding is authorized to notify its dedicated chat, **Forever Addons – Suite-wide Changes**, and every other existing suite addon chat in the WoW project. Include the addon name and folder, what it shares with other addons, its regression command and the standing release workflow. Confirm delivery to the current chats. The user has requested this for each new addon.

For each shared change, consult the current addon table and package manifests. The originating chat updates and tests every affected addon, including newly added ones and consumers of changed integrations. For each changed package, it publishes the tested version to GitHub and link-only CurseForge, installs the exact tagged ZIP into WoW Forever and reports the verified local version.

## Ship each completed addon change

1. Fetch `origin/main` and inspect the working tree, index and outgoing commits. The chats share a checkout. For disjoint files, an explicit path list with `git commit --only` keeps another chat's staged files intact. Use an isolated checkout for overlapping edits or unrelated outgoing commits. Push normally and integrate any intervening commits before retrying.
2. Identify the affected addons before editing. For a shared control, style or behavior, inspect the entire suite for consumers, equivalent local implementations and integrations. For an embedded UI change, edit the canonical `ForeverProfit/SuiteUI.lua`, run `python tools/sync_suite_ui.py`, then verify with `python tools/sync_suite_ui.py --check`. All suite addons ship that file. Update addon-specific implementations wherever the requested behavior also applies. Exercise the changed behavior in its tests. Run `python tests/run_all.py` for a suite-wide change. For a shared change affecting a subset, run `python tests/run_suite_ui_tests.py` and every affected regression command above, including integrated consumers. Run the owning addon's regression command for an addon-specific change. Resolve test failures before publishing.
3. Increase each affected addon's three-part TOC version once per completed change. Use a patch for a fix and a minor version for a new compatible feature. The repository-root `README.md` ships in Forever Profit. Changes confined to development tooling or tests only need a GitHub commit.
4. Build each changed ZIP with `python tools/release.py build <AddonFolder>`, or run `python tools/release.py build` once for the whole suite. Commit the changes for all affected packages together, including their TOCs. Put the player-facing change in the version commit message. Run `python tools/release.py plan origin/main --head HEAD` and confirm the listed addons match the packages changed by the request before pushing to `main`. This compares committed files even when another chat has local edits.
5. Publishing each completed addon change to GitHub and its existing **link-only** CurseForge project is authorized. Follow the push's **Build and release addons** run through its publish jobs. Verify the GitHub tag, ZIP, and CurseForge file ID. When the CurseForge download is available, verify it matches the GitHub ZIP. Report both links, the version and any outstanding moderator review. Use the recovery instructions in [.github/README.md](.github/README.md) for interrupted uploads.
6. After publication, each chat is authorized to install its exact published release into the user's local WoW Forever client. Run `python tools/install_release.py <AddonFolder> <published-version>` on this PC for every addon published by the change. The command verifies the GitHub ZIP, installs it in `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns` and compares the installed files with the archive. Include the verified local version in the release summary. If local installation fails, retry the same tag and report any outstanding install error separately. Pending CurseForge moderator review can proceed while the local copy is installed.
7. For a shared release, track each addon through publication and verified local installation. If one publish job or install fails, finish installing the successful releases, then recover the outstanding step at its original version. Report the tests, GitHub and CurseForge links, moderation status and verified local version for each affected addon.
