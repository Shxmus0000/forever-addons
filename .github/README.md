# WoW Forever addons

| Addon | CurseForge project | Player guide |
| --- | --- | --- |
| Forever Meter | [ForeverMeter_1](https://www.curseforge.com/wow/addons/forever-meter2) | [Combat meter](../ForeverMeter/README.md) |
| Forever Party Quest | [ForeverPartyQuest](https://www.curseforge.com/wow/addons/foreverpartyquest) | [Group questing](../ForeverPartyQuest/README.md) |
| Forever Profit | [ForeverProfit_1](https://www.curseforge.com/wow/addons/foreverprofit-1) | [Professions and auctions](../README.md) |
| Forever Set Builder | Awaiting its first project ID | [Gear and talent planning](../ForeverSetBuilder/README.md) |

## Release an update

Work in the addon checkout. In the WoW development workspace, this is the `addons` directory. Update the addon, increase the three-part `## Version` in its `.toc` and push the commit to `main` or merge it there. Write the player-facing changes in the version commit message. GitHub Actions builds all four ZIPs and submits each addon whose version increased to its own CurseForge project. The same ZIP is attached to its GitHub Release. CurseForge makes the file available after approval.

The first push establishes a baseline. Pull requests and the default **Run workflow** option build downloadable ZIPs. To release a current version that is newer than its CurseForge listing, choose **Actions → Build and release addons → Run workflow**, select `main` and the addon, and enter the changes players should see. Check the project's Files tab first when bringing an existing project across.

To build locally, run `python tools/release.py build` from this checkout. The existing builders verify the ZIP members and write to the sibling `outputs` folder. For the full development tools and game tests, clone into a directory named `addons` alongside the workspace's `work` directory.

## Connect GitHub and CurseForge

From the addon checkout, sign in to GitHub CLI with `gh auth login --hostname github.com --web`. To create a new private repository using this checkout, run `gh repo create forever-addons --private --source . --remote origin --push`.

Create an upload token under **API Tokens** in the CurseForge author account that owns the projects. From the connected checkout, run `gh secret set CF_API_TOKEN` and paste the token into its hidden prompt. GitHub also accepts this as a repository secret under **Settings → Secrets and variables → Actions**. The workflow reads the project IDs from the addon TOCs and resolves the matching WoW Forever patch at upload time. [CurseForge upload API](https://support.curseforge.com/support/solutions/articles/9000197321-curseforge-upload-api)

For Forever Set Builder, create or identify its CurseForge listing, add the line `## X-Curse-Project-ID: 123456` to its TOC using the assigned numeric ID, and commit it. Select Set Builder in **Run workflow** to publish its current version. Future version increases then release automatically.

## Recover an interrupted release

Open the failed publish job in **Actions**. For a missing secret, an invalid project ID or an explicit file rejection, correct the cause. Use **Re-run failed jobs** for a settings change, or select the addon in **Run workflow** on the corrected commit for a source change. A retryable draft records the rejected submission. If it points to a different commit, verify the file is absent before removing that draft.

An interrupted upload can leave a draft GitHub Release. Check the CurseForge author's **Files** tab, including files awaiting review. If CurseForge has the file, record its file ID in the draft and publish that GitHub Release. If the file is confirmed absent, delete the draft and rerun the job. The workflow skips completed GitHub Releases and superseded versions.
