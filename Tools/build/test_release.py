"""Release metadata and live-runner guard tests. No game, profile, or network access."""
import contextlib
import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import plistlib
import re
import tempfile
import types
import unittest
from unittest import mock
import urllib.request
import zipfile


HERE = Path(__file__).resolve().parent


def module(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    result = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


package = module("release_package", HERE / "package.py")
previous = module("previous_client", HERE / "previous_client/run.py")
textures = module("textures", HERE / "textures.py")
TITLE = "Sah Do Mu Sool: FIGHTERS — Community Polish (1/3)"


class ManifestTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="sdms-release-unit-")
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)
        self.source = self.root / "Source"
        self.source.mkdir()
        (self.source / "project.godot").write_text('config/version="2.2.1"\n', encoding="utf-8")
        (self.root / "CHANGELOG.md").write_text("## 2.2.1\n\nCommunity Polish release notes.\n\n## 2.2.0\nOld notes.\n", encoding="utf-8")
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
            package.cmd_manifest(types.SimpleNamespace(dir=self.dist, only=None))
        return json.loads((self.dist / "update.json").read_text(encoding="utf-8"))

    def test_android_separate_feed_and_digest(self):
        desktop = self.manifest()
        apk = self.dist / package.ANDROID_APK
        apk.write_bytes(b"android release")
        self.assertEqual(desktop, self.manifest())
        feed = json.loads((self.dist / "android.json").read_text())
        self.assertEqual(set(feed["files"]), {"android"})
        item = feed["files"]["android"]
        self.assertEqual(item["version_code"], 2020101)
        self.assertEqual(item["sha256"], package.sha256(apk))
        self.assertIn(package.sha256(apk), (self.dist / "SHA256SUMS.txt").read_text())

    def test_title_minimum_and_independent_package_digests(self):
        data = self.manifest()
        self.assertEqual((data["schema"], data["version"], data["minimum_version"]), (1, "2.2.1", "2.2.1"))
        self.assertEqual(data["title"], TITLE)
        self.assertEqual(data["notes"], TITLE + "\n\nCommunity Polish release notes.")
        self.assertLessEqual(len(data["notes"].splitlines()[0]), 64)
        self.assertEqual(set(data["files"]), {"windows", "macos", "linux"})
        for platform, suffix in (("windows", "Windows"), ("macos", "macOS"), ("linux", "Linux")):
            entry = data["files"][platform]
            self.assertEqual(entry["name"], f"SahDoMuSoolFighters-{suffix}.zip")
            blob = (self.dist / entry["name"]).read_bytes()
            self.assertEqual(entry["size"], len(blob))
            self.assertEqual(entry["sha256"], hashlib.sha256(blob).hexdigest())
        sums = (self.dist / "SHA256SUMS.txt").read_text(encoding="utf-8").splitlines()
        self.assertEqual(len(sums), 6)
        for line in sums:
            digest, name = line.split("  ")
            self.assertEqual(digest, hashlib.sha256((self.dist / name).read_bytes()).hexdigest())

    def test_existing_notes_title_is_not_duplicated(self):
        (self.root / "CHANGELOG.md").write_text(f"## 2.2.1\n\n{TITLE}\n\nDetails.\n", encoding="utf-8")
        self.assertEqual(self.manifest()["notes"].count(TITLE), 1)

    def test_previous_prompt_limits_include_the_auto_added_heading(self):
        with mock.patch.object(package, "release_title", return_value="X" * 65):
            with self.assertRaisesRegex(SystemExit, "64 characters"):
                self.manifest()
        (self.root / "CHANGELOG.md").write_text("## 2.2.1\n\n" + "X" * 4000, encoding="utf-8")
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

    def test_two_gib_is_the_first_size_that_is_refused(self):
        # GitHub wants files under 2 GiB, and Godot's zip reader on Windows gives up from 2 GiB on.
        with contextlib.redirect_stdout(io.StringIO()):
            package.check_size("just fits", 2 ** 31 - 1)
            for size in (2 ** 31, 2 ** 31 + 1):
                with self.assertRaisesRegex(SystemExit, "less than 2 GiB"):
                    package.check_size("too large", size)

    def test_oversize_disk_image_and_game_data_are_refused_too(self):
        (self.dist / "SahDoMuSoolFighters-macOS.dmg").write_bytes(b"x" * 200)
        with mock.patch.object(package, "MAX_PACKAGE_BYTES", 150):
            with self.assertRaisesRegex(SystemExit, "dmg.* 2 GiB"):
                self.manifest()
            game = self.root / "game"
            game.mkdir()
            (game / "SahDoMuSoolFighters.pck").write_bytes(b"x" * 150)
            with self.assertRaisesRegex(SystemExit, "pck.* 2 GiB"):
                package.cmd_zip(types.SimpleNamespace(command="zip-windows", game=game, out=self.root / "game.zip"))
            mac = self.root / "mac.zip"
            with zipfile.ZipFile(mac, "w", zipfile.ZIP_DEFLATED) as bundle:
                bundle.writestr("Game.app/Contents/Resources/Game.pck", b"x" * 150)
            with self.assertRaisesRegex(SystemExit, "pck.* 2 GiB"):
                package.unpack_mac(mac, self.root)

    def test_candidate_manifest_equals_the_published_one_for_its_platform(self):
        full = self.manifest()
        (self.dist / "SHA256SUMS.txt").unlink()
        for platform, name in package.ASSETS.items():
            with self.subTest(platform=platform):
                folder = self.root / platform
                folder.mkdir()
                (folder / name).write_bytes((self.dist / name).read_bytes())
                with contextlib.redirect_stdout(io.StringIO()):
                    package.cmd_manifest(types.SimpleNamespace(dir=folder, only=platform))
                single = json.loads((folder / "update.json").read_text(encoding="utf-8"))
                self.assertEqual(single, {**full, "files": {platform: full["files"][platform]}})
                self.assertFalse((folder / "SHA256SUMS.txt").exists(), "a partial checksum file could be published by mistake")

    def test_upload_is_compared_with_the_local_files(self):
        self.manifest()
        def uploaded():
            return [{"name": f.name, "size": f.stat().st_size, "state": "uploaded", "digest": "sha256:" + package.sha256(f)}
                    for f in sorted(self.dist.iterdir())]
        self.assertEqual(package.upload_problems(self.dist, uploaded()), [])
        self.assertEqual(len(uploaded()), 7)
        for change in ({"size": 1}, {"state": "starter"}, {"digest": "sha256:" + "0" * 64}):
            assets = uploaded()
            assets[0].update(change)
            self.assertEqual(len(package.upload_problems(self.dist, assets)), 1, change)
        self.assertIn("not uploaded", package.upload_problems(self.dist, uploaded()[1:])[0])
        self.assertIn("does not belong", package.upload_problems(self.dist, uploaded() + [{"name": "extra.zip"}])[0])
        self.assertIn("duplicate", package.upload_problems(self.dist, uploaded() + uploaded()[:1])[0])

    def test_missing_platform_cannot_hide_behind_a_short_checksum_list(self):
        self.manifest()
        sums = self.dist / "SHA256SUMS.txt"
        lines = sums.read_text(encoding="utf-8").splitlines()
        for platform, name in package.ASSETS.items():
            with self.subTest(platform=platform):
                sums.write_text("\n".join(line for line in lines if not line.endswith(name)), encoding="utf-8")
                self.assertIn("every package", package.upload_problems(self.dist, [])[0])

    def test_tag_needs_finished_patch_notes(self):
        data = self.source / "Data"
        data.mkdir()
        entry = {"version": "2.2.1", "published": True, "release_date": "2026-12-30"}
        def tagged(releases):
            (data / "patch_notes.json").write_text(json.dumps({"releases": releases}), encoding="utf-8")
            with contextlib.redirect_stdout(io.StringIO()):
                package.cmd_version(types.SimpleNamespace(tag="v2.2.1"))
        tagged([entry])
        for broken in ([], [{**entry, "published": False}], [{**entry, "release_date": None}]):
            with self.assertRaisesRegex(SystemExit, "patch_notes.json"):
                tagged(broken)

    def test_mismatched_tag_is_rejected(self):
        with self.assertRaisesRegex(SystemExit, "tag is v1.1.0"):
            package.cmd_version(types.SimpleNamespace(tag="v1.1.0"))


class MacAppTests(unittest.TestCase):
    INFO = {"CFBundleIdentifier": "com.swashx.sahdomusoolfighters", "CFBundleShortVersionString": "2.1.0", "CFBundleVersion": "2.1.0",
            "NSMicrophoneUsageDescription": "Optional private room voice and local microphone test."}

    def test_signing_rights_and_export_settings_agree(self):
        rights = plistlib.loads((HERE / "entitlements.plist").read_bytes())
        self.assertEqual(package.macos_problems(self.INFO, rights, "2.1.0"), [])
        preset = (package.SOURCE / "export_presets.cfg").read_text(encoding="utf-8")
        self.assertIn("codesign/entitlements/audio_input=true", preset)
        self.assertRegex(preset, r'privacy/microphone_usage_description="[^"]{10,}"')
        self.assertIn(f'application/bundle_identifier="{package.BUNDLE_ID}"', preset)

    def test_unusable_microphone_and_foreign_identity_are_found(self):
        rights = plistlib.loads((HERE / "entitlements.plist").read_bytes())
        for key in rights:
            self.assertEqual(len(package.macos_problems(self.INFO, {k: v for k, v in rights.items() if k != key}, "2.1.0")), 1, key)
        self.assertEqual(len(package.macos_problems(self.INFO, {**rights, "com.apple.security.device.camera": True}, "2.1.0")), 1)
        for key in self.INFO:
            self.assertEqual(len(package.macos_problems({**self.INFO, key: ""}, rights, "2.1.0")), 1, key)


class TextureTests(unittest.TestCase):
    SETTINGS = b'[remap]\n\npath="res://.godot/imported/a.ctex"\n\n[params]\n\ncompress/mode=0\ncompress/lossy_quality=0.7\nmipmaps/generate=true\n'

    def test_only_the_two_values_change_and_undo_restores_the_mode(self):
        with tempfile.TemporaryDirectory(prefix="sdms-release-unit-") as folder:
            root = Path(folder)
            files = [root / f for f in ("Assets/Outfits/kyle/tank/atlas_0.webp", "Characters/Kyle/sprites/atlas_0.webp",
                                        "Characters/Kyle/portraits/icon.webp", "Assets/UI/menu.webp")]
            for f in files:
                f.parent.mkdir(parents=True, exist_ok=True)
                f.write_bytes(b"picture")
                f.with_name(f.name + ".import").write_bytes(self.SETTINGS)
            outfit = files[0].with_name("atlas_0.webp.import")
            self.assertEqual(textures.sheets(root), sorted(files[:2]))
            self.assertEqual(textures.sheets(root, textures.OUTFITS), files[:1])
            self.assertTrue(textures.set_mode(outfit, textures.LOSSY))
            self.assertEqual(outfit.read_bytes(), self.SETTINGS.replace(b"mode=0", b"mode=1").replace(b"quality=0.7", b"quality=0.95"))
            self.assertFalse(textures.set_mode(outfit, textures.LOSSY), "a second run changes nothing")
            self.assertTrue(textures.set_mode(outfit, textures.LOSSLESS))
            self.assertIn(b"compress/mode=0\n", outfit.read_bytes())


class ImportTests(unittest.TestCase):
    def test_cached_import_checks_the_current_project_and_retries_initialization_once(self):
        with tempfile.TemporaryDirectory() as root, mock.patch.object(package, "SOURCE", Path(root)), \
                mock.patch.object(package.subprocess, "run") as run, contextlib.redirect_stdout(io.StringIO()):
            (Path(root) / ".godot/imported").mkdir(parents=True)
            ok, error = [types.SimpleNamespace(returncode=code, stdout="") for code in (0, 1)]
            run.side_effect = [ok, error, ok, error, error]
            package.import_project("godot")
            self.assertEqual(run.call_count, 1)
            package.import_project("godot")
            self.assertEqual(run.call_count, 3)
            with self.assertRaisesRegex(SystemExit, "ended with code 1"):
                package.import_project("godot")
            self.assertEqual(run.call_count, 5)

    def test_missing_results_are_found_and_ignored_folders_are_not(self):
        with tempfile.TemporaryDirectory(prefix="sdms-release-unit-") as folder, mock.patch.object(package, "SOURCE", Path(folder)):
            root = Path(folder)
            for name in ("Art/a.webp.import", "Notes/b.webp.import"):
                (root / name).parent.mkdir()
                (root / name).write_text('dest_files=["res://.godot/imported/x.ctex"]\n', encoding="utf-8")
            (root / "Notes/.gdignore").touch()
            self.assertEqual(package.missing_imports(), ["Art/a.webp.import"])
            (root / ".godot/imported").mkdir(parents=True)
            (root / ".godot/imported/x.ctex").touch()
            self.assertEqual(package.missing_imports(), [])


class PreviousClientTests(unittest.TestCase):
    def test_only_supported_forward_upgrade_paths(self):
        self.assertEqual(previous.UPGRADES["2.2.1"], ("2.2.0", "2.1.0", "2.0.0", "1.1.2", "1.1.1", "1.1.0", "1.0.0"))
        self.assertEqual(previous.UPGRADES["2.2.0"], ("2.1.0", "2.0.0", "1.1.2", "1.1.1", "1.1.0", "1.0.0"))
        self.assertEqual(previous.UPGRADES["2.1.0"], ("2.0.0", "1.1.2", "1.1.1", "1.1.0", "1.0.0"))
        self.assertEqual(previous.UPGRADES["2.0.0"], ("1.1.2", "1.1.1", "1.1.0", "1.0.0"))
        self.assertEqual(previous.UPGRADES["1.1.2"], ("1.1.1", "1.1.0", "1.0.0"))
        self.assertEqual(set(previous.UPGRADES["1.1.1"]), {"1.0.0", "1.1.0"})
        self.assertEqual(previous.UPGRADES["1.1.0"], ("1.0.0",))
        for target, versions in previous.UPGRADES.items():
            for version in versions:
                self.assertLess(tuple(map(int, version.split("."))), tuple(map(int, target.split("."))))
                systems = {"Windows", "macOS", "Linux"} if version == "2.2.0" else {"Windows", "macOS"}
                self.assertEqual(set(previous.PREVIOUS[version]), systems)
                for digest in previous.PREVIOUS[version].values():
                    self.assertRegex(digest, r"^[a-f0-9]{64}$")

    def test_every_published_version_updates_straight_to_this_one(self):
        version = package.project_version()
        self.assertEqual(set(previous.UPGRADES[version]), set(previous.PREVIOUS))
        plan = previous.plan(version)
        self.assertEqual(plan["previous"], list(previous.UPGRADES[version]))
        self.assertEqual({r["os"] for r in plan["rehearsal"] if r["previous"] == plan["previous"][0]},
                         {"windows-2025", "macos-26-intel", "ubuntu-24.04"})
        self.assertEqual({r["previous"] for r in plan["rehearsal"]}, set(previous.PREVIOUS))
        self.assertEqual({r["previous"] for r in plan["rehearsal"] if r["os"] == "windows-2025"}, set(previous.PREVIOUS))
        self.assertEqual([r["previous"] for r in plan["rehearsal"] if r["os"] == "macos-26-intel"], ["2.2.0", "1.1.2"])
        self.assertEqual([r["previous"] for r in plan["rehearsal"] if r["os"] == "ubuntu-24.04"], ["2.2.0"])
        for system, runner in previous.RUNNERS.items():
            self.assertEqual([r["previous"] for r in plan["live"] if r["os"] == runner],
                             [v for v in previous.UPGRADES[version] if system in previous.PREVIOUS[v]], system)
        with self.assertRaisesRegex(SystemExit, "UPGRADES"):
            previous.plan("9.9.9")

    def test_candidate_server_answers_like_a_release(self):
        with tempfile.TemporaryDirectory(prefix="sdms-release-unit-") as directory:
            folder = Path(directory)
            blob = bytes(range(256)) * 20
            (folder / previous.ARCHIVE).write_bytes(blob)
            entry = {"name": previous.ARCHIVE, "size": len(blob), "sha256": hashlib.sha256(blob).hexdigest()}
            files = {previous.SYSTEM.lower(): entry}
            (folder / "update.json").write_text(json.dumps({"version": "2.1.0", "files": files}), encoding="utf-8")
            server = previous.Candidate(folder, "2.1.0")
            try:
                with urllib.request.urlopen(server.base + "/releases/latest/download/update.json", timeout=10) as r:
                    self.assertEqual(json.load(r)["version"], "2.1.0")
                url = f"{server.base}/releases/download/v2.1.0/{previous.ARCHIVE}"
                with urllib.request.urlopen(url, timeout=10) as r:
                    self.assertEqual(r.read(), blob)
                with urllib.request.urlopen(urllib.request.Request(url, headers={"Range": "bytes=1000-"}), timeout=10) as r:
                    self.assertEqual((r.status, r.headers["Content-Range"]), (206, f"bytes 1000-{len(blob) - 1}/{len(blob)}"))
                    self.assertEqual(r.read(), blob[1000:])
                self.assertEqual(server.downloads, 2)
            finally:
                server.close()
            (folder / previous.ARCHIVE).write_bytes(blob[:-1])
            with self.assertRaisesRegex(SystemExit, "does not hold"):
                previous.Candidate(folder, "2.1.0")

    def test_release_and_observer_agree(self):
        observer = (HERE / "previous_client/driver.gd").read_text(encoding="utf-8")
        for target in previous.UPGRADES:
            self.assertIn(f'"{target}": "{package.release_title(target)}"', observer)
        smoke = (package.SOURCE / "Scripts/update/smoke_test.gd").read_text(encoding="utf-8")
        self.assertIn(f'const RELEASE_VERSION := "{package.project_version()}"', smoke)

    def test_observer_knows_every_version_schema_and_backup(self):
        observer = (HERE / "previous_client/driver.gd").read_text(encoding="utf-8")
        schemas = dict(re.findall(r'"([\d.]+)": (\d+)', re.search(r"^const SAVE_SCHEMAS := (\{.*?\})", observer, re.M | re.S)[1]))
        self.assertEqual(list(schemas), [*previous.PREVIOUS, package.project_version()], "oldest first, _since() needs the order")
        backups = dict(re.findall(r'"([\d.]+)": "([^"]+)"', re.search(r"^const MIGRATION_BACKUPS := (\{.*?\})", observer, re.M | re.S)[1]))
        save = (package.SOURCE / "Scripts/meta/save.gd").read_text(encoding="utf-8")
        self.assertIn(f"const SCHEMA := {schemas[package.project_version()]}\n", save)
        self.assertIn(f'const MIGRATION_BACKUP := "{backups[package.project_version()].removeprefix("profile.sav")}"\n', save)

    def test_linux_client_gets_only_the_mode_its_archive_declares(self):
        with tempfile.TemporaryDirectory(prefix="sdms-release-unit-") as directory:
            blob = io.BytesIO()
            with zipfile.ZipFile(blob, "w") as archive:
                info = zipfile.ZipInfo("SahDoMuSoolFighters/SahDoMuSoolFighters.x86_64")
                info.create_system, info.external_attr = 3, 0o100755 << 16
                archive.writestr(info, b"game")
            pin = {"2.2.0": {"Linux": hashlib.sha256(blob.getvalue()).hexdigest()}}
            blob.seek(0)
            with mock.patch.multiple(previous, MAC=False, LINUX=True, SYSTEM="Linux", PREVIOUS=pin,
                                     ARCHIVE="SahDoMuSoolFighters-Linux.zip"), \
                    mock.patch.object(previous.urllib.request, "urlopen", return_value=blob) as fetch, \
                    mock.patch.object(previous.Path, "chmod") as chmod, contextlib.redirect_stdout(io.StringIO()):
                exe = previous.fetch_previous(Path(directory), "2.2.0")
                self.assertTrue(fetch.call_args[0][0].endswith("/v2.2.0/SahDoMuSoolFighters-Linux.zip"))
            self.assertEqual(exe.read_bytes(), b"game")
            chmod.assert_called_once_with(0o755)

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
                    # 2.2.0 is the first release with hashes on all three desktops.
                    previous.fetch_previous(Path(directory), "2.2.0")
                unzip.assert_not_called()
                launch.assert_not_called()


if __name__ == "__main__":
    unittest.main()
