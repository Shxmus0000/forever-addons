# WoW Forever addons

| Addon | CurseForge project | Player guide |
| --- | --- | --- |
| Forever Meter | [ForeverMeter_1](https://www.curseforge.com/wow/addons/forever-meter2) | [Combat meter](../ForeverMeter/README.md) |
| Forever Party Quest | [ForeverPartyQuest](https://www.curseforge.com/wow/addons/foreverpartyquest) | [Group questing](../ForeverPartyQuest/README.md) |
| Forever Profit | [ForeverProfit_1](https://www.curseforge.com/wow/addons/foreverprofit-1) | [Professions and auctions](../README.md) |
| Forever Set Builder | [Forever Set Builder](https://www.curseforge.com/wow/addons/forever-set-builder) | [Gear and talent planning](../ForeverSetBuilder/README.md) |

## Release an update

Work in the addon checkout. In the WoW development workspace, this is the `addons` directory. Update the addon, increase the three-part `## Version` in its `.toc` and push the commit to `main` or merge it there. Write the player-facing changes in the version commit message. GitHub Actions builds all four ZIPs and submits each addon whose version increased to its own CurseForge project. The same ZIP is attached to its GitHub Release. CurseForge makes the file available after approval.

The first push establishes a baseline. Pull requests and the default **Run workflow** option build downloadable ZIPs. To release a current version that is newer than its CurseForge listing, choose **Actions → Build and release addons → Run workflow**, select `main` and the addon, and enter the changes players should see. Check the project's Files tab first when bringing an existing project across.

To build locally, run `python tools/release.py build` from this checkout. The existing builders verify the ZIP members and write to the sibling `outputs` folder. For the full development tools and game tests, clone into a directory named `addons` alongside the workspace's `work` directory.

## Publishing credentials

The four project IDs are stored in the addon TOCs. At upload time the workflow reads the matching WoW Forever patch from CurseForge. To replace the publishing credential, generate an upload token under **Author Settings → API Tokens** in the CurseForge account that owns the projects. From the connected checkout, run `gh secret set CF_API_TOKEN` and paste the new token into its hidden prompt. GitHub also accepts it under **Settings → Secrets and variables → Actions**. [CurseForge upload API](https://support.curseforge.com/support/solutions/articles/9000197321-curseforge-upload-api)

## Recover an interrupted release

Open the failed publish job in **Actions**. For a missing secret, an invalid project ID or an explicit file rejection, correct the cause. Use **Re-run failed jobs** for a settings change, or select the addon in **Run workflow** on the corrected commit for a source change. A retryable draft records the rejected submission. If it points to a different commit, verify the file is absent before removing that draft.

An interrupted upload can leave a draft GitHub Release. Check the CurseForge author's **Files** tab, including files awaiting review. If CurseForge has the file, record its file ID in the draft and publish that GitHub Release. If the file is confirmed absent, delete the draft and rerun the job. The workflow skips completed GitHub Releases and superseded versions.
