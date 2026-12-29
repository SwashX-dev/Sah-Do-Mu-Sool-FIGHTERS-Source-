"""Portable package, toolchain pins and native smoke contract. No downloads or game launches."""
import contextlib
import hashlib
import io
import os
from pathlib import Path
import stat
import sys
import tempfile
import types
import unittest
from unittest import mock
import zipfile

import package
import setup_godot


class LinuxPackageTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory(prefix="sdms-linux-")
        self.addCleanup(directory.cleanup)
        root = Path(directory.name)
        self.game = root / "linux"
        self.out = root / package.ASSETS["linux"]
        (self.game / "Licenses").mkdir(parents=True)
        for name in (f"{package.NAME}.pck", "Licenses/game.txt", "Licenses/webrtc_webrtc-native.txt", "README.txt"):
            (self.game / name).write_bytes(b"fixture")
        for name in (package.LINUX_EXE, package.LINUX_RTC):
            (self.game / name).write_bytes(b"\x7fELF\x02\x01" + b"\0" * 12 + b"\x3e\x00")

    def pack(self):
        with contextlib.redirect_stdout(io.StringIO()):
            package.cmd_zip(types.SimpleNamespace(game=self.game, out=self.out, command="zip-linux"))

    def test_cross_export_preserves_linux_layout_and_permissions(self):
        self.pack()
        with zipfile.ZipFile(self.out) as archive:
            self.assertEqual(set(archive.namelist()),
                             {f"{package.NAME}/{p.relative_to(self.game).as_posix()}" for p in self.game.rglob("*") if p.is_file()})
            for entry in archive.infolist():
                self.assertEqual(entry.create_system, 3)
                relative = entry.filename.split("/", 1)[1]
                mode = 0o755 if relative == "SahDoMuSoolFighters.x86_64" else 0o644
                self.assertEqual(entry.external_attr >> 16, stat.S_IFREG | mode)
                self.assertEqual(archive.read(entry), (self.game / relative).read_bytes())

    def test_incomplete_or_wrong_architecture_export_is_rejected(self):
        for filename in (package.LINUX_EXE, package.LINUX_RTC, f"{package.NAME}.pck", "Licenses/game.txt"):
            path = self.game / filename
            data = path.read_bytes()
            path.unlink()
            with self.assertRaisesRegex(SystemExit, "has no"):
                self.pack()
            self.assertFalse(self.out.exists())
            path.write_bytes(data)
        for filename in (package.LINUX_EXE, package.LINUX_RTC):
            path = self.game / filename
            data = path.read_bytes()
            path.write_bytes(data[:-2] + b"\xb7\x00")  # arm64
            with self.assertRaisesRegex(SystemExit, "x86 Linux ELF"):
                self.pack()
            path.write_bytes(data)

    def test_both_webrtc_binaries_match_the_extension_and_original_build(self):
        directory = package.SOURCE / "addons/webrtc_native"
        config = (directory / "webrtc_native.gdextension").read_text(encoding="utf-8")
        for mode, digest in (
                ("debug", "d99224f5411c5083f1d0932f2ed30b0b68f5f697be025671ff0083015f06a033"),
                ("release", "88c927c551592f526fdb13fab28536629fae026f8d738d7d83ce2cf2493db9e3")):
            file = f"lib/libwebrtc_native.linux.template_{mode}.x86_64.so"
            self.assertIn(f'linux.{mode}.x86_64 = "{file}"', config)
            self.assertEqual(package.sha256(directory / file), digest)

    def test_setup_linux_extracts_pinned_editor_and_template(self):
        root = self.game.parent
        binary = f"Godot_v{setup_godot.VERSION}-stable_linux.x86_64"
        templates = f"Godot_v{setup_godot.VERSION}-stable_export_templates.tpz"
        self.assertIn("linux_release.x86_64", setup_godot.TEMPLATES)
        pins = {}
        for name, files in ((binary + ".zip", [binary]), (templates, ["templates/" + f for f in setup_godot.TEMPLATES])):
            self.assertRegex(setup_godot.SHA512[name], r"^[a-f0-9]{128}$")
            with zipfile.ZipFile(root / name, "w") as archive:
                for path in files:
                    archive.writestr(path, b"fixture")
            pins[name] = hashlib.sha512((root / name).read_bytes()).hexdigest()
        with mock.patch.object(sys, "platform", "linux"), mock.patch.dict(setup_godot.SHA512, pins), \
                mock.patch.dict(os.environ, XDG_DATA_HOME=str(root)), mock.patch.object(sys, "argv", [
                    "setup_godot.py", "--dir", str(root), "--templates"]), contextlib.redirect_stdout(io.StringIO()):
            setup_godot.main()
        template = root / "godot/export_templates" / f"{setup_godot.VERSION}.stable/linux_release.x86_64"
        for path in (root / binary, template):
            self.assertEqual(path.read_bytes(), b"fixture")
            if os.name == "posix":
                self.assertTrue(os.access(path, os.X_OK))

    def test_smoke_requires_correct_release_os_architecture_and_a_clean_pass(self):
        args = types.SimpleNamespace(exe=self.game / package.LINUX_EXE, arch="x86_64", window=False)
        header = f"SMOKE start: version {package.project_version()}, Linux x86_64, release"

        def run(command, **kwargs):
            self.assertIn("--headless", command)
            self.assertEqual(command[-2:], ["--", "--smoke-test"])
            log = Path(command[command.index("--log-file") + 1])
            self.assertEqual(kwargs["env"]["XDG_DATA_HOME"], str(log.parent))
            log.write_text(output, encoding="utf-8")
            return types.SimpleNamespace(returncode=0)

        with mock.patch.object(sys, "platform", "linux"), mock.patch.object(package.subprocess, "run", side_effect=run), \
                contextlib.redirect_stdout(io.StringIO()):
            output = header + "\nSMOKE PASS\n"
            package.cmd_smoke(args)
            for bad in (header, "SMOKE PASS", header.replace("Linux", "Windows") + "\nSMOKE PASS",
                        header.replace("release", "debug") + "\nSMOKE PASS", header.replace("x86_64", "arm64") + "\nSMOKE PASS",
                        header.replace(package.project_version(), "0.0.0") + "\nSMOKE PASS",
                        header + "\nSCRIPT ERROR\nSMOKE PASS", header + "\nSMOKE FAIL\nSMOKE PASS"):
                output = bad
                with self.assertRaises(SystemExit):
                    package.cmd_smoke(args)
