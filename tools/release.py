"""Build existing packages and publish independently versioned WoW Forever addons."""
import argparse
import base64
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile


ADDONS = Path(__file__).resolve().parents[1]
BUILDERS = {
    "ForeverBankAlt": "package_bank_alt.py",
    "ForeverBattlegroundCalls": "package_battleground_calls.py",
    "ForeverBattlegroundStats": "package_battleground_stats.py",
    "ForeverChat": "package_chat.py",
    "ForeverCraftOrders": "package_craft_orders.py",
    "ForeverFlightbook": "package_flightbook.py",
    "ForeverLifeline": "package_lifeline.py",
    "ForeverMeter": "package_meter.py",
    "ForeverMinimapMenu": "package_minimap_menu.py",
    "ForeverPartyQuest": "package_party_quest.py",
    "ForeverProfessionBrowser": "package_profession_browser.py",
    "ForeverProfit": "package_addon.py",
    "ForeverProfessionPlans": "package_profession_plans.py",
    "ForeverQuiver": "package_quiver.py",
    "ForeverRuleset": "package_ruleset.py",
    "ForeverSetBuilder": "package_set_builder.py",
}
CF_API = "https://wow.curseforge.com/api"
# CurseForge's WoW Forever gameVersionTypeID, also used by BigWigsMods/packager.
FOREVER_TYPE = 88568
RETRYABLE = "<!-- CurseForge rejected the request before accepting a file. -->"


def output(*args):
    return subprocess.check_output(args, cwd=ADDONS, text=True, encoding="utf-8").strip()


def manifest(addon):
    return Path(addon) / f"{addon}.toc"


def version(toc):
    match = re.search(r"^## Version:[ \t]*(\d+\.\d+\.\d+)[ \t]*\r?$", toc, re.M)
    if not match:
        raise ValueError("Expected a numeric major.minor.patch version in the TOC")
    return match[1]


def project_id(toc):
    match = re.search(r"^## X-Curse-Project-ID:[ \t]*([1-9][0-9]*)[ \t]*\r?$", toc, re.M)
    return match[1] if match else None


def releases(before, head=None):
    if not before or before == "0" * 40:
        return []  # A new branch establishes the already-shipped baseline.
    # Disable rename detection so moves between addons count for both owners.
    paths = output("git", "diff", "--no-renames", "--name-only", "-z", before,
                   *([head] if head else []), "--").split("\0")
    touched = {name.partition("/")[0] for name in paths}
    if "README.md" in paths:  # The Profit builder includes the repository-root guide.
        touched.add("ForeverProfit")
    changed = []
    for addon in BUILDERS:
        path = manifest(addon)
        previous = output("git", "ls-tree", "--name-only", before, "--", path.as_posix())
        old_toc = output("git", "show", f"{before}:{path.as_posix()}") if previous else ""
        new_toc = output("git", "show", f"{head}:{path.as_posix()}") if head else (ADDONS / path).read_text(encoding="utf-8")
        old = version(old_toc) if old_toc else None
        new = version(new_toc)
        if old and tuple(map(int, new.split("."))) < tuple(map(int, old.split("."))):
            raise ValueError(f"{addon} version went backwards from {old} to {new}")
        old_project = project_id(old_toc)
        new_project = project_id(new_toc)
        if old_project and not new_project:
            raise ValueError(f"{addon} lost its CurseForge project ID")
        if old_project and addon in touched and old == new:
            raise ValueError(f"{addon} changed but its version is still {new}. Increase ## Version in {path.as_posix()}.")
        if new_project and (old != new or not old_project):
            changed.append(addon)
    return changed


def metadata(addon, toc, versions, notes):
    interface = re.search(r"^## Interface:[ \t]*(\d{5,6})[ \t]*\r?$", toc, re.M)
    if not interface:
        raise ValueError(f"{addon} needs one WoW Forever interface number in its TOC")
    major, remainder = divmod(int(interface[1]), 10000)
    minor, patch = divmod(remainder, 100)
    patch_name = f"{major}.{minor}.{patch}"
    ids = [row["id"] for row in versions
           if row["gameVersionTypeID"] == FOREVER_TYPE and row["name"] == patch_name]
    if len(ids) != 1:
        raise ValueError(f"Expected one CurseForge WoW Forever version for {patch_name}, got {ids}")
    result = {"displayName": f"{addon} {version(toc)}", "changelog": notes,
              "changelogType": "markdown", "gameVersions": ids, "releaseType": "release"}
    if addon == "ForeverPartyQuest":
        result["relations"] = {"projects": [
            {"slug": "questie", "type": "requiredDependency"},
            {"slug": "questiedb", "type": "requiredDependency"},
            {"slug": "tomtom", "type": "optionalDependency"},
        ]}
    if addon in ("ForeverSetBuilder", "ForeverProfessionPlans", "ForeverCraftOrders", "ForeverProfessionBrowser"):
        result["relations"] = {"projects": [{"slug": "foreverprofit-1", "type": "optionalDependency"}]}
    return result


def curseforge(endpoint, token, *args):
    # Supply the credential through stdin and send it only to the author API.
    proc = subprocess.run(
        ["curl", "--silent", "--show-error", "--proto", "=https", "--connect-timeout", "15",
         "--max-time", "180", "--header", "@-", "--write-out", r"\n%{http_code}",
         *args, CF_API + endpoint],
        input=f"X-Api-Token: {token}\n", capture_output=True, text=True, encoding="utf-8",
    )
    if proc.returncode:
        raise RuntimeError(f"CurseForge connection failed (curl {proc.returncode})")
    body, _, status = proc.stdout.rpartition("\n")
    return int(status), body


def publish(addon):
    path = manifest(addon)
    toc = (ADDONS / path).read_text(encoding="utf-8")
    number = version(toc)
    tag = f"{addon}-v{number}"
    sha = os.environ["GITHUB_SHA"]
    archive = ADDONS.parent / "outputs" / f"{addon}-{number}.zip"
    if not archive.is_file():
        raise FileNotFoundError(archive)

    # A delayed run must not make an older package the latest CurseForge download.
    current = output("gh", "api", f"repos/{{owner}}/{{repo}}/contents/{path.as_posix()}?ref=main",
                     "--jq", ".content")
    if version(base64.b64decode(current).decode("utf-8")) != number:
        print(f"Skipping superseded release {tag}")
        return
    existing = subprocess.run(["gh", "release", "view", tag, "--json", "isDraft,body,targetCommitish"],
                              cwd=ADDONS, capture_output=True, text=True, encoding="utf-8")
    if existing.returncode == 0:
        release = json.loads(existing.stdout)
        if not release["isDraft"]:
            print(f"{tag} was already published")
            return
        if not (release["targetCommitish"] == sha and release["body"].rstrip().endswith(RETRYABLE)):
            raise RuntimeError(f"Verify the pending {tag} draft against the CurseForge Files tab "
                               "before retrying. See the repository release guide.")
    elif "release not found" not in existing.stderr.lower() and "HTTP 404" not in existing.stderr:
        raise RuntimeError(existing.stderr.strip() or "GitHub release lookup failed")

    project = project_id(toc)
    if not project:
        raise ValueError(f"Add the numeric X-Curse-Project-ID for the owned {addon} listing to {path}")
    token = os.environ.get("CF_API_TOKEN", "")
    if not token:
        raise ValueError("Set the CF_API_TOKEN Actions repository secret")
    status, body = curseforge("/game/wow/versions", token)
    if status != 200:
        raise RuntimeError(f"CurseForge game version lookup returned HTTP {status}")
    notes = os.environ.get("RELEASE_NOTES", "").strip() or output(
        "git", "log", "-1", "--format=%B", "--", path.as_posix())
    payload = metadata(addon, toc, json.loads(body), notes)

    with tempfile.TemporaryDirectory() as temp:
        note_file = Path(temp) / "notes.md"
        data_file = Path(temp) / "metadata.json"
        note_file.write_text(notes, encoding="utf-8")
        data_file.write_text(json.dumps(payload), encoding="utf-8")
        if existing.returncode:
            output("gh", "release", "create", tag, str(archive), "--draft", "--target", sha,
                   "--title", payload["displayName"], "--notes-file", str(note_file))
        else:
            output("gh", "release", "edit", tag, "--notes-file", str(note_file))

        # Reserve the version with a GitHub draft before the single upload attempt.
        # If the connection drops, the draft keeps a rerun from submitting it twice.
        status, body = curseforge(f"/projects/{project}/upload-file", token,
                                  "--form", f"metadata=<{data_file}",
                                  "--form", f"file=@{archive};type=application/zip")
        if not 200 <= status < 300:
            if status in (400, 401, 403, 404, 413, 415, 422):
                note_file.write_text(f"{notes}\n\n{RETRYABLE}\n", encoding="utf-8")
                output("gh", "release", "edit", tag, "--notes-file", str(note_file))
            raise RuntimeError(f"CurseForge rejected {tag} or could not confirm acceptance (HTTP {status})")
        file_id = json.loads(body)["id"]
        if type(file_id) is not int or file_id <= 0:
            raise ValueError("CurseForge did not return a valid file ID")
        print(f"CurseForge accepted {tag} as file {file_id}", flush=True)
        note_file.write_text(f"{notes}\n\nCurseForge file ID {file_id}.\n", encoding="utf-8")
        output("gh", "release", "edit", tag, "--draft=false", "--notes-file", str(note_file))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("build").add_argument("addon", choices=BUILDERS, nargs="?")
    plan = commands.add_parser("plan")
    plan.add_argument("before")
    plan.add_argument("--head", help="Compare committed trees, ignoring local edits in other addon chats")
    plan.add_argument("selection", nargs="?", choices=["", "build-only", *BUILDERS], default="")
    commands.add_parser("publish").add_argument("addon", choices=BUILDERS)
    args = parser.parse_args()
    if args.command == "build":
        subprocess.run([sys.executable, str(ADDONS / "tools/sync_suite_ui.py"), "--check"], check=True)
        for addon in ([args.addon] if args.addon else BUILDERS):
            subprocess.run([sys.executable, str(ADDONS / "tools" / BUILDERS[addon])], check=True)
    elif args.command == "plan":
        if args.selection == "build-only":
            selected = []
        elif args.selection:
            selected = [args.selection]
        else:
            selected = releases(args.before, args.head)
        print("releases=" + json.dumps(selected))
    else:
        publish(args.addon)


if __name__ == "__main__":
    main()
