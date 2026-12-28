"""Release metadata and live-runner guard tests. No game, profile, or network access."""
import contextlib
import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import tempfile
import types
import unittest
from unittest import mock


HERE = Path(__file__).resolve().parent


def module(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    result = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


package = module("release_package", HERE / "package.py")
previous = module("previous_client", HERE / "previous_client/run.py")
TITLE = "Sah Do Mu Sool: FIGHTERS — Completion & Stability Update"


class ManifestTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="sdms-release-unit-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.source = self.root / "Source"
        self.source.mkdir()
        (self.source / "project.godot").write_text('config/version="1.1.2"\n', encoding="utf-8")
        (self.root / "CHANGELOG.md").write_text("## 1.1.2\n\nStability release notes.\n\n## 1.1.1\nOld notes.\n", encoding="utf-8")
        self.dist = self.root / "dist"
        self.dist.mkdir()
        for name in package.PUBLISHED:
            (self.dist / name).write_bytes(("fixture: " + name).encode())
        for attribute, value in (("REPO", self.root), ("SOURCE", self.source)):
            patch = mock.patch.object(package, attribute, value)
            patch.start()
            self.addCleanup(patch.stop)

    def manifest(self):
        with contextlib.redirect_stdout(io.StringIO()):
            package.cmd_manifest(types.SimpleNamespace(dir=self.dist))
        return json.loads((self.dist / "update.json").read_text(encoding="utf-8"))

    def test_title_minimum_and_independent_package_digests(self):
        data = self.manifest()
        self.assertEqual((data["schema"], data["version"], data["minimum_version"]), (1, "1.1.2", "1.1.2"))
        self.assertEqual(data["title"], TITLE)
        self.assertEqual(data["notes"], TITLE + "\n\nStability release notes.")
        self.assertLessEqual(len(data["notes"].splitlines()[0]), 64)
        self.assertEqual(set(data["files"]), {"windows", "macos"})
        for platform, suffix in (("windows", "Windows"), ("macos", "macOS")):
            entry = data["files"][platform]
            self.assertEqual(entry["name"], f"SahDoMuSoolFighters-{suffix}.zip")
            blob = (self.dist / entry["name"]).read_bytes()
            self.assertEqual(entry["size"], len(blob))
            self.assertEqual(entry["sha256"], hashlib.sha256(blob).hexdigest())
        sums = (self.dist / "SHA256SUMS.txt").read_text(encoding="utf-8").splitlines()
        self.assertEqual(len(sums), 5)
        for line in sums:
            digest, name = line.split("  ")
            self.assertEqual(digest, hashlib.sha256((self.dist / name).read_bytes()).hexdigest())

    def test_existing_notes_title_is_not_duplicated(self):
        (self.root / "CHANGELOG.md").write_text(f"## 1.1.2\n\n{TITLE}\n\nDetails.\n", encoding="utf-8")
        self.assertEqual(self.manifest()["notes"].count(TITLE), 1)

    def test_previous_prompt_limits_include_the_auto_added_heading(self):
        with mock.patch.object(package, "release_title", return_value="X" * 65):
            with self.assertRaisesRegex(SystemExit, "64 characters"):
                self.manifest()
        (self.root / "CHANGELOG.md").write_text("## 1.1.2\n\n" + "X" * 4000, encoding="utf-8")
        with self.assertRaisesRegex(SystemExit, "4000-character"):
            self.manifest()
        self.assertFalse((self.dist / "update.json").exists())

    def test_missing_asset_writes_no_metadata(self):
        (self.dist / package.PUBLISHED[-1]).unlink()
        with self.assertRaisesRegex(SystemExit, "missing files"):
            self.manifest()
        self.assertFalse((self.dist / "update.json").exists())

    def test_empty_asset_writes_no_metadata(self):
        (self.dist / package.PUBLISHED[0]).write_bytes(b"")
        with self.assertRaisesRegex(SystemExit, "empty files"):
            self.manifest()
        self.assertFalse((self.dist / "update.json").exists())

    def test_missing_notes_writes_no_metadata(self):
        (self.root / "CHANGELOG.md").write_text("## 1.1.0\nOld notes.\n", encoding="utf-8")
        with self.assertRaisesRegex(SystemExit, "no release notes"):
            self.manifest()
        self.assertFalse((self.dist / "update.json").exists())

    def test_incompatible_online_minimum_is_rejected(self):
        with mock.patch.object(package, "release_config", return_value={"minimum_version": "1.1.0"}):
            with self.assertRaisesRegex(SystemExit, "online minimum"):
                self.manifest()

    def test_oversize_update_cannot_be_published(self):
        with mock.patch.object(package, "MAX_PACKAGE_BYTES", 8):
            with self.assertRaisesRegex(SystemExit, "2 GiB"):
                self.manifest()

    def test_mismatched_tag_is_rejected(self):
        with self.assertRaisesRegex(SystemExit, "tag is v1.1.0"):
            package.cmd_version(types.SimpleNamespace(tag="v1.1.0"))


class PreviousClientTests(unittest.TestCase):
    def test_only_supported_forward_upgrade_paths(self):
        self.assertEqual(previous.UPGRADES["1.1.2"], ("1.1.1", "1.1.0", "1.0.0"))
        self.assertEqual(set(previous.UPGRADES["1.1.1"]), {"1.0.0", "1.1.0"})
        self.assertEqual(previous.UPGRADES["1.1.0"], ("1.0.0",))
        for target, versions in previous.UPGRADES.items():
            for version in versions:
                self.assertLess(tuple(map(int, version.split("."))), tuple(map(int, target.split("."))))
                self.assertEqual(set(previous.PREVIOUS[version]), {"Windows", "macOS"})
                for digest in previous.PREVIOUS[version].values():
                    self.assertRegex(digest, r"^[a-f0-9]{64}$")

    def test_release_and_observer_agree(self):
        observer = (HERE / "previous_client/driver.gd").read_text(encoding="utf-8")
        for target in previous.UPGRADES:
            self.assertIn(f'"{target}": "{package.release_title(target)}"', observer)
        smoke = (package.SOURCE / "Scripts/update/smoke_test.gd").read_text(encoding="utf-8")
        self.assertIn(f'const RELEASE_VERSION := "{package.project_version()}"', smoke)

    def test_local_execution_is_refused_before_any_launch(self):
        with mock.patch.dict(os.environ, {}, clear=True), mock.patch.object(previous.subprocess, "run") as launch:
            with self.assertRaisesRegex(SystemExit, "GitHub-hosted"):
                previous.runner_temp()
            launch.assert_not_called()

    def test_tampered_previous_archive_is_never_extracted(self):
        with tempfile.TemporaryDirectory(prefix="sdms-release-unit-") as directory:
            with mock.patch.object(previous.urllib.request, "urlopen", return_value=io.BytesIO(b"wrong archive")), \
                    mock.patch.object(previous.subprocess, "run") as launch, \
                    mock.patch.object(previous.zipfile, "ZipFile") as unzip, \
                    contextlib.redirect_stdout(io.StringIO()):
                with self.assertRaisesRegex(SystemExit, "unexpected SHA-256"):
                    previous.fetch_previous(Path(directory), "1.1.1")
                unzip.assert_not_called()
                launch.assert_not_called()


if __name__ == "__main__":
    unittest.main()
