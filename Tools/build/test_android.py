"""Android build numbers, package contents and the signing rehearsal. No SDK, no keys and no signing."""
import contextlib
import io
import os
from pathlib import Path
import sys
import tempfile
import types
import unittest
from unittest import mock
import zipfile

import package

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "android"))
import package_android as android


class VersionCodes(unittest.TestCase):
    def test_every_release_installs_over_the_one_before(self):
        self.assertEqual(package.android_version_code("2.2.1"), 2020101)
        with mock.patch.object(package, "ANDROID_PUBLISHED", {"0": 0}):
            codes = [package.android_version_code(v) for v in ("2.2.0", "2.2.1-beta.1", "2.2.1", "2.2.2", "2.3.0", "3.0.0", "20.99.99")]
        self.assertEqual(codes[0], 2020001)
        self.assertEqual(codes, sorted(set(codes)))
        self.assertLess(codes[-1], 2100000000, "the largest number Android and the game accept")

    def test_a_number_that_phones_would_ignore_is_refused(self):
        for version in ("2.2.0", "2.1.9"):
            with self.assertRaisesRegex(SystemExit, "would not update"):
                package.android_version_code(version)
        with self.assertRaisesRegex(SystemExit, "does not fit"):
            package.android_version_code("2.2.100")


class Contents(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory(prefix="sdms-android-")
        self.addCleanup(folder.cleanup)
        self.apk = Path(folder.name) / "game.apk"
        self.files = {f"lib/{arch}/{lib}": b"x" for arch, feature in (("arm64-v8a", "arm64"), ("x86_64", "x86_64")) for lib in
                      ("libgodot_android.so", "libc++_shared.so", f"libwebrtc_native.android.template_release.{feature}.so")}
        self.files.update({f"assets/UI/mobile/{n}.gdc": b"x" for n in ("navigation", "touch_controls", "touch_art")})
        self.files["classes2.dex"] = b"x"
        self.files.update({n: f.read_bytes() for n, f in android.game_data(package.SOURCE).items()})

    def check(self, files):
        with zipfile.ZipFile(self.apk, "w") as archive:
            for name, data in files.items():
                archive.writestr(name, data)
        android.check_contents(self.apk)

    def test_all_fighters_arenas_and_chapters_have_to_be_packed(self):
        self.check(self.files)
        names = [n for n in self.files if n.endswith(".json")]
        self.assertEqual([sum(n.startswith(p) for n in names) for p in ("assets/Characters/", "assets/Arenas/", "assets/Data/Story/chapter")],
                         [15, 40, 12])
        for name in ("assets/Data/Story/chapter1.json", next(n for n in names if "/Arenas/" in n), "classes2.dex",
                     "lib/arm64-v8a/libwebrtc_native.android.template_release.arm64.so"):
            with self.assertRaisesRegex(ValueError, "Missing"):
                self.check({k: v for k, v in self.files.items() if k != name})
        with self.assertRaisesRegex(ValueError, "different"):
            self.check({**self.files, "assets/Data/shop.json": b"{}"})

    def test_tests_and_keys_are_refused(self):
        for name in ("assets/Tests/x.gdc", "assets/release.p12", "assets/x.keystore"):
            with self.assertRaisesRegex(ValueError, "Private or test"):
                self.check({**self.files, name: b"x"})


class Rehearsal(unittest.TestCase):
    def test_release_key_and_rehearsal_never_meet(self):
        with tempfile.TemporaryDirectory(prefix="sdms-android-") as folder, mock.patch.object(android.subprocess, "run") as run:
            for name in ("FIGHTERS_KEYSTORE", "FIGHTERS_PASS"):
                with mock.patch.dict(os.environ, {name: "real"}), self.assertRaisesRegex(SystemExit, "release key"):
                    android.throwaway_key(Path(folder))
            run.assert_not_called()

    def test_rehearsal_uses_a_new_key_and_keeps_nothing(self):
        seen = {}

        def assemble(unsigned, out, sdk, code, version, certificate):
            seen.update(out=out, code=code, version=version, certificate=certificate, key=os.environ["FIGHTERS_KEYSTORE"],
                        password=os.environ["FIGHTERS_PASS"])
            out.write_bytes(b"signed")

        clean = {k: v for k, v in os.environ.items() if not k.startswith("FIGHTERS_")}
        with tempfile.TemporaryDirectory(prefix="sdms-android-") as folder, \
                mock.patch.dict(os.environ, {**clean, "ANDROID_HOME": folder}, clear=True), \
                mock.patch.object(android.subprocess, "run") as keytool, \
                mock.patch.object(android.subprocess, "check_output", return_value=b"certificate"), \
                mock.patch.object(android, "assemble", side_effect=assemble), \
                mock.patch.object(sys, "argv", ["package_android.py", "--out", folder, "--rehearse"]), \
                contextlib.redirect_stdout(io.StringIO()):
            android.main()
            self.assertNotIn(seen["password"], map(str, keytool.call_args[0][0]), "passwords do not belong on a command line")
            self.assertEqual(list(Path(folder).iterdir()), [])
        self.assertFalse(seen["out"].exists() or Path(seen["key"]).exists())
        self.assertNotEqual(seen["certificate"], android.CERTIFICATE)
        self.assertEqual((seen["version"], seen["code"]), (package.project_version(), package.android_version_code(package.project_version())))

    def test_release_signing_expects_the_published_certificate(self):
        with tempfile.TemporaryDirectory(prefix="sdms-android-") as folder:
            root = Path(folder)
            with zipfile.ZipFile(root / "unsigned.apk", "w") as archive:
                archive.writestr("AndroidManifest.xml", b"manifest")
            (root / "classes.dex").write_bytes(b"dex")
            other = "Number of signers: 1\ncertificate SHA-256 digest: " + "0" * 64
            with mock.patch.dict(os.environ, {"FIGHTERS_KEYSTORE": "unused"}), \
                    mock.patch.object(android, "bridge", return_value=root / "classes.dex"), \
                    mock.patch.object(android.subprocess, "run"), \
                    mock.patch.object(android.subprocess, "check_output", return_value=other):
                with self.assertRaisesRegex(ValueError, "Wrong signing identity"):
                    android.assemble(root / "unsigned.apk", root / "out.apk", root, 2020101, "2.2.1")
            self.assertFalse((root / "out.apk").exists())


if __name__ == "__main__":
    unittest.main()
