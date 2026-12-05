# WoW Forever addon development

Each addon has a dedicated development chat. Run Git, tests and release commands from this repository, the `addons` directory in the WoW workspace. The remote is `Shxmus0000/forever-addons`.

| Addon | Scope | Local regression command |
| --- | --- | --- |
| Forever Meter | Combat meters, reports and character statistics | `python tests/run_meter_tests.py` |
| Forever Party Quest | Group quest routes, quest sharing and instance quests | `python tests/run_party_quest_tests.py` |
| Forever Profession Plans | Profession leveling routes, materials and training | `python tests/run_profession_plans_tests.py` |
| Forever Profit | Auction data, shopping, selling and crafting profitability | `python tests/run_tests.py` |
| Forever Set Builder | Gear, enchants, talent plans, item scores and the live talent guide | `python tests/run_set_builder_tests.py` |

## Ship each completed addon change

1. Fetch `origin/main` and inspect the working tree, index and outgoing commits. The chats share a checkout. For disjoint files, an explicit path list with `git commit --only` keeps another chat's staged files intact. Use an isolated checkout for overlapping edits or unrelated outgoing commits. Push normally and integrate any intervening commits before retrying.
2. Implement the request and run the addon's regression command. For a shared UI change, edit `ForeverProfit/SuiteUI.lua`, run `python tools/sync_suite_ui.py`, and run `python tests/run_suite_ui_tests.py` and the affected suites.
3. Increase each affected addon's three-part TOC version once per completed change. Use a patch for a fix and a minor version for a new compatible feature. The repository-root `README.md` ships in Forever Profit. Changes confined to development tooling or tests only need a GitHub commit.
4. Build the affected ZIP with `python tools/release.py build <AddonFolder>`. Commit only the paths belonging to this change. Put the player-facing change in the version commit message. Run `python tools/release.py plan origin/main --head HEAD` and check the listed addons before pushing to `main`. This compares committed files even when another chat has local edits.
5. Publishing each completed addon change to GitHub and its existing **link-only** CurseForge project is authorized. Follow the push's **Build and release addons** run through its publish jobs. Verify the GitHub tag, ZIP, and CurseForge file ID. When the CurseForge download is available, verify it matches the GitHub ZIP. Report both links, the version and any outstanding moderator review. Use the recovery instructions in [.github/README.md](.github/README.md) for interrupted uploads.
6. After publication, each chat is authorized to install its exact published release into the user's local WoW Forever client. Run `python tools/install_release.py <AddonFolder> <published-version>` on this PC for every addon published by the change. The command verifies the GitHub ZIP, installs it in `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns` and compares the installed files with the archive. Include the verified local version in the release summary. If local installation fails, retry the same tag and report any outstanding install error separately. Pending CurseForge moderator review can proceed while the local copy is installed.
