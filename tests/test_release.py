"""Exercise upload recovery and project metadata without live credentials."""
import base64
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import release


class AddonRegistration(unittest.TestCase):
    def test_each_curseforge_addon_has_a_registered_builder(self):
        for toc in release.ADDONS.glob("*/*.toc"):
            addon = toc.parent.name
            if toc.stem == addon and release.project_id(toc.read_text(encoding="utf-8-sig")):
                with self.subTest(addon=addon):
                    self.assertIn(addon, release.BUILDERS,
                                  f"Register {addon} in tools/release.py for shared tests, publishing and installation")


class ReleasePlanning(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(patch.object(release, "ADDONS", self.root))
        self.git("init", "-q")
        self.git("config", "user.name", "Release test")
        self.git("config", "user.email", "test@example.invalid")
        self.git("config", "commit.gpgSign", "false")
        for addon in release.BUILDERS:
            (self.root / addon).mkdir()
            self.write_toc(addon)
            (self.root / addon / "SuiteUI.lua").write_text("-- original\n")
        (self.root / "README.md").write_text("Profit guide\n")
        self.base = self.commit()

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.root, text=True).strip()

    def commit(self):
        self.git("add", ".")
        self.git("commit", "-qm", "fixture")
        return self.git("rev-parse", "HEAD")

    def write_toc(self, addon, number="1.0.0", project="123"):
        path = self.root / release.manifest(addon)
        path.write_text(f"## Version: {number}\n## X-Curse-Project-ID: {project}\nSuiteUI.lua\n")

    def test_changed_code_requires_bump_on_push_and_pr(self):
        (self.root / "ForeverMeter/SuiteUI.lua").write_text("-- changed\n")
        head = self.commit()
        with self.assertRaisesRegex(ValueError, "ForeverMeter changed"):
            release.releases(self.base, head)
        self.write_toc("ForeverMeter", "1.0.1")
        head = self.commit()
        self.assertEqual(release.releases(self.base, head), ["ForeverMeter"])
        self.assertEqual(release.releases(head, head), [])

    def test_shared_change_requires_a_version_for_each_copy(self):
        for addon in release.BUILDERS:
            (self.root / addon / "SuiteUI.lua").write_text("-- shared UI change\n")
            if addon != "ForeverPartyQuest":
                self.write_toc(addon, "1.1.0")
        with self.assertRaisesRegex(ValueError, "ForeverPartyQuest changed"):
            release.releases(self.base)
        self.write_toc("ForeverPartyQuest", "1.1.0")
        self.assertEqual(set(release.releases(self.base, self.commit())), set(release.BUILDERS))

    def test_profit_guide_and_unrelated_work_in_another_chat(self):
        (self.root / "README.md").write_text("Updated player guide\n")
        with self.assertRaisesRegex(ValueError, "ForeverProfit changed"):
            release.releases(self.base)
        self.write_toc("ForeverProfit", "1.0.1")
        head = self.commit()
        (self.root / "ForeverSetBuilder/SuiteUI.lua").write_text("-- in progress\n")
        self.assertEqual(release.releases(self.base, head), ["ForeverProfit"])

    def test_tooling_only_change_and_protection_against_lost_project_id(self):
        (self.root / "AGENTS.md").write_text("Development instructions\n")
        self.assertEqual(release.releases(self.base, self.commit()), [])
        self.write_toc("ForeverMeter", "1.0.1", "")
        with self.assertRaisesRegex(ValueError, "ForeverMeter lost"):
            release.releases(self.base)


class Publishing(unittest.TestCase):
    addon = "ForeverPartyQuest"
    versions = [{"name": "1.60.1", "gameVersionTypeID": flavor, "id": file_id}
                for flavor, file_id in [(1, 123), (release.FOREVER_TYPE, 456)]]

    def setUp(self):
        temp = self.enterContext(tempfile.TemporaryDirectory())
        root = Path(temp) / "addons"
        toc = release.manifest(self.addon)
        self.toc = (release.ADDONS / toc).read_text(encoding="utf-8")
        (root / self.addon).mkdir(parents=True)
        (root / toc).write_text(self.toc, encoding="utf-8")
        (root.parent / "outputs").mkdir()
        (root.parent / "outputs" / f"{self.addon}-{release.version(self.toc)}.zip").touch()
        self.enterContext(patch.object(release, "ADDONS", root))
        self.enterContext(patch.object(release.os, "environ", {"GITHUB_SHA": "abc", "CF_API_TOKEN": "test",
                                                              "RELEASE_NOTES": "Quest sync fixes"}))
        self.draft = None
        self.posts = []
        self.response = (200, '{"id": 678}')
        self.enterContext(patch.object(release, "curseforge", self.curseforge))
        self.enterContext(patch.object(release, "output", self.github))
        self.enterContext(patch.object(subprocess, "run", self.lookup))

    def lookup(self, cmd, **kwargs):
        self.assertEqual(cmd[:3], ["gh", "release", "view"])
        return subprocess.CompletedProcess(cmd, int(self.draft is None), json.dumps(self.draft),
                                           "release not found" if self.draft is None else "")

    def github(self, *args):
        if args[:2] == ("gh", "api"):
            return base64.b64encode(self.toc.encode()).decode()
        self.assertEqual(args[:2], ("gh", "release"))
        notes = Path(args[args.index("--notes-file") + 1]).read_text(encoding="utf-8")
        self.draft = {"isDraft": "--draft=false" not in args, "body": notes, "targetCommitish": "abc"}

    def curseforge(self, endpoint, token, *args):
        if endpoint == "/game/wow/versions":
            return 200, json.dumps(self.versions)
        self.assertEqual(endpoint, "/projects/1810727/upload-file")
        data_file = Path(args[args.index("--form") + 1].removeprefix("metadata=<"))
        self.posts.append(json.loads(data_file.read_text(encoding="utf-8")))
        return self.response

    def test_published_version_is_submitted_once(self):
        release.publish(self.addon)
        release.publish(self.addon)
        self.assertEqual(len(self.posts), 1)
        self.assertEqual(self.posts[0]["gameVersions"], [456])
        self.assertEqual(self.posts[0]["relations"]["projects"][1]["slug"], "questiedb")
        self.assertIn("678", self.draft["body"])

    def test_uncertain_result_blocks_resubmission(self):
        self.response = (503, "")
        with self.assertRaises(RuntimeError):
            release.publish(self.addon)
        with self.assertRaisesRegex(RuntimeError, "pending"):
            release.publish(self.addon)
        self.assertEqual(len(self.posts), 1)

    def test_definite_rejection_is_retryable(self):
        self.response = (403, "")
        with self.assertRaises(RuntimeError):
            release.publish(self.addon)
        self.response = (200, '{"id": 888}')
        release.publish(self.addon)
        self.assertFalse(self.draft["isDraft"])
        self.assertIn("888", self.draft["body"])

    def test_unsupported_game_patch_stops_before_draft(self):
        self.versions = []
        with self.assertRaisesRegex(ValueError, "WoW Forever version"):
            release.publish(self.addon)
        self.assertIsNone(self.draft)
        self.assertEqual(self.posts, [])


if __name__ == "__main__":
    unittest.main()
