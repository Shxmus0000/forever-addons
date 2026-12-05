import hashlib
from io import BytesIO
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
from zipfile import ZipFile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import install_release as installer


ADDON = "ForeverMeter"
NUMBER = "1.2.0"


def package(number=NUMBER, extra=None):
    data = BytesIO()
    with ZipFile(data, "w") as archive:
        archive.writestr(f"{ADDON}/{ADDON}.toc", f"## Version: {number}\n")
        archive.writestr(f"{ADDON}/Media/Logo.tga", b"new logo")
        for name in extra or ():
            archive.writestr(name, b"extra")
    return data.getvalue()


class TestInstallRelease(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.addons = Path(temp.name) / "Interface" / "AddOns"
        self.addons.mkdir(parents=True)
        self.target = self.addons / ADDON
        self.files = installer.release_files(package(), ADDON, NUMBER)

    def install(self, check=False):
        return installer.install(self.addons, ADDON, NUMBER, self.files, check)

    def test_exact_files_and_idempotent_retry(self):
        self.target.mkdir()
        (self.target / "Retired.lua").write_text("old")
        (self.target / f"{ADDON}.toc").write_bytes(b"damaged manifest")
        neighbor = self.addons / "ForeverProfit"
        neighbor.mkdir()
        (neighbor / "Profit.lua").write_text("unrelated")
        self.assertEqual(self.install(), "Installed and verified")
        self.assertFalse((self.target / "Retired.lua").exists())
        self.assertEqual((self.target / "Media/Logo.tga").read_bytes(), b"new logo")
        self.assertEqual((neighbor / "Profit.lua").read_text(), "unrelated")
        self.assertEqual(self.install(), "Verified")
        (self.target / "Media/Logo.tga").write_bytes(b"damaged")
        with self.assertRaisesRegex(ValueError, "differ"):
            self.install(check=True)
        self.assertEqual((self.target / "Media/Logo.tga").read_bytes(), b"damaged")
        self.install()
        self.assertEqual(self.install(check=True), "Verified")

    def test_read_only_check_and_new_install(self):
        with self.assertRaisesRegex(ValueError, "differ"):
            self.install(check=True)
        self.assertEqual(list(self.addons.parent.iterdir()), [self.addons])
        self.assertEqual(self.install(), "Installed and verified")

    def test_no_downgrade(self):
        self.target.mkdir()
        toc = self.target / f"{ADDON}.toc"
        toc.write_text("## Version: 1.10.0")
        with self.assertRaisesRegex(ValueError, "newer"):
            self.install()
        self.assertEqual(toc.read_text(), "## Version: 1.10.0")

    def test_failed_final_verification_restores_original(self):
        self.target.mkdir()
        (self.target / "original.lua").write_bytes(b"original")
        with patch.object(installer, "matches", side_effect=[False, True, False]):
            with self.assertRaisesRegex(OSError, "Installed files differ"):
                self.install()
        self.assertEqual([p.name for p in self.target.iterdir()], ["original.lua"])
        self.assertEqual((self.target / "original.lua").read_bytes(), b"original")
        self.assertEqual(self.install(), "Installed and verified")

    def test_interruption_between_renames_recovers_backup(self):
        previous = self.addons.parent / ".forever-addon-installs" / ADDON / "previous"
        previous.mkdir(parents=True)
        (previous / "original.lua").write_bytes(b"original")
        self.assertEqual(self.install(), "Installed and verified")
        self.assertEqual((previous / "original.lua").read_bytes(), b"original")

    def test_rejects_wrong_version_and_unexpected_paths(self):
        with self.assertRaisesRegex(ValueError, "TOC"):
            installer.release_files(package("1.3.0"), ADDON, NUMBER)
        for name in ("Other/main.lua", f"{ADDON}/../main.lua", f"{ADDON}/C:/main.lua",
                     f"{ADDON}/..\\main.lua", f"{ADDON}/media/logo.TGA"):
            with self.subTest(name=name), self.assertRaises(ValueError):
                installer.release_files(package(extra=[name]), ADDON, NUMBER)

    def test_published_zip_requires_matching_tag_curseforge_id_and_digest(self):
        data = package()
        tag = f"{ADDON}-v{NUMBER}"
        name = f"{ADDON}-{NUMBER}.zip"
        asset = {"name": name, "digest": "sha256:" + hashlib.sha256(data).hexdigest()}
        published = {"tagName": tag, "isDraft": False, "body": "CurseForge file ID 123.\n", "assets": [asset]}
        with patch.object(installer.subprocess, "check_output", side_effect=[json.dumps(published), data]) as gh:
            self.assertEqual(installer.published_zip(ADDON, NUMBER), data)
            download = gh.call_args.args[0]
            self.assertIn(tag, download)
            self.assertIn(name, download)
        for changes in ({"isDraft": True}, {"tagName": "other"}, {"body": ""}, {"assets": []}):
            with self.subTest(changes=changes), patch.object(
                installer.subprocess, "check_output", return_value=json.dumps(published | changes)
            ) as gh, self.assertRaises(ValueError):
                installer.published_zip(ADDON, NUMBER)
            gh.assert_called_once()
        with patch.object(installer.subprocess, "check_output", side_effect=[json.dumps(published), b"wrong"]):
            with self.assertRaisesRegex(ValueError, "SHA-256"):
                installer.published_zip(ADDON, NUMBER)


if __name__ == "__main__":
    unittest.main()
