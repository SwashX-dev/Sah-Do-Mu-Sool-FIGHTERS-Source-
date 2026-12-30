"""Assemble the Android installer bridge and sign a Godot release export with Android SDK tools.

  package_android.py --godot G --out dist --export-only    export dist/unsigned.apk
  package_android.py --out dist --sign-only                finish it with the release key, on a version tag only
  package_android.py --out dist --rehearse                 the same steps with a key that is made and thrown away here,
                                                           so a branch finds packaging mistakes without the release key
"""
import argparse
import hashlib
import os
from pathlib import Path
import re
import secrets
import subprocess
import sys
import tempfile
import zipfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "build"))
import package

APK = "SahDoMuSoolFighters-Android.apk"
PACKAGE = "com.swashx.sahdomusoolfighters"
CERTIFICATE = "6eff53df4933690102e8c361dd16a9c419739c71f4fab03944161f2d85788ff7"
ROOT = Path(__file__).resolve().parents[2]


def bridge(sdk, tools, folder):
    classes = folder / "classes"
    classes.mkdir()
    platform = sdk / "platforms/android-36/android.jar"
    subprocess.run(["javac", "--release", "8", "-classpath", platform, "-d", classes,
                    Path(__file__).with_name("AndroidUpdate.java")], check=True)
    subprocess.run(["java", "-cp", tools / "lib/d8.jar", "com.android.tools.r8.D8", "--lib", platform,
                    "--min-api", "24", "--output", folder, *classes.rglob("*.class")], check=True)
    return folder / "classes.dex"


def game_data(source):
    """Every fighter, arena and story chapter. The desktop self-check cannot run on Android, so compare the files."""
    found = [f for pattern in ("Characters/*/character.json", "Arenas/*/arena.json", "Data/Story/*.json", "Data/*.json")
             for f in source.glob(pattern)]
    return {"assets/" + f.relative_to(source).as_posix(): f for f in found}


def check_contents(apk):
    with zipfile.ZipFile(apk) as archive:
        names = set(archive.namelist())
        if len(names) != len(archive.infolist()):
            raise ValueError("Duplicate APK entries")
        for arch, feature in [("arm64-v8a", "arm64"), ("x86_64", "x86_64")]:
            for lib in ["libgodot_android.so", "libc++_shared.so", f"libwebrtc_native.android.template_release.{feature}.so"]:
                if f"lib/{arch}/{lib}" not in names:
                    raise ValueError("Missing " + lib)
        for name in ["classes2.dex", "assets/UI/mobile/navigation.gdc", "assets/UI/mobile/touch_controls.gdc",
                     "assets/UI/mobile/touch_art.gdc", "assets/Data/Story/chapter12.json"]:
            if name not in names:
                raise ValueError("Missing " + name)
        for name, original in game_data(ROOT / "Source").items():
            if name not in names or archive.read(name) != original.read_bytes():
                raise ValueError("Missing or different " + name)
        if any(n.startswith(("assets/Tests/", "assets/Device/")) or n.endswith((".jks", ".keystore", ".p12")) for n in names):
            raise ValueError("Private or test data in APK")


def fix_authorities(archive):
    # The 4.7.2 exporter changes both .androidx-startup and .fileprovider
    # authorities to .fileprovider. These are separate UTF-16 string pool
    # entries. Preserve their lengths, the original indexes and all flags.
    name = "AndroidManifest.xml"
    manifest = archive.read(name)
    provider = (PACKAGE + ".fileprovider").encode("utf-16-le")
    initializer = (PACKAGE + ".startup-init").encode("utf-16-le")
    if manifest.count(provider) == 2:
        if len(initializer) != len(provider):
            raise ValueError("Unexpected Android manifest string lengths")
        info = archive.getinfo(name)
        archive.filelist.remove(info)
        del archive.NameToInfo[name]
        archive.writestr(name, manifest.replace(provider, initializer, 1))


def throwaway_key(folder):
    """Sets up a new signing key for this process and returns the SHA-256 of its certificate."""
    if os.environ.get("FIGHTERS_KEYSTORE") or os.environ.get("FIGHTERS_PASS"):
        raise SystemExit("A rehearsal must not run where the release key is available")
    store = folder / "rehearsal.p12"
    os.environ.update(FIGHTERS_KEYSTORE=str(store), FIGHTERS_PASS=secrets.token_hex(16))
    key = ["-keystore", store, "-storepass:env", "FIGHTERS_PASS", "-alias", "fighters"]
    subprocess.run(["keytool", "-genkeypair", *key, "-storetype", "PKCS12", "-keyalg", "RSA", "-keysize", "2048",
                    "-validity", "2", "-dname", "CN=Release rehearsal"], check=True)
    return hashlib.sha256(subprocess.check_output(["keytool", "-exportcert", *key])).hexdigest()


def assemble(unsigned, out, sdk, expected_code, version, certificate=CERTIFICATE):
    tools = sdk / "build-tools/36.0.0"
    signer = ["java", "-jar", tools / "lib/apksigner.jar"]
    suffix = ".exe" if os.name == "nt" else ""
    align = tools / ("zipalign" + suffix)
    with tempfile.TemporaryDirectory(dir=out.parent) as tmp:
        folder = Path(tmp)
        dex = bridge(sdk, tools, folder)
        with zipfile.ZipFile(unsigned, "a", zipfile.ZIP_DEFLATED) as archive:
            if "classes2.dex" in archive.namelist():
                raise ValueError("Expected a clean Godot 4.7.2 APK")
            fix_authorities(archive)
            archive.write(dex, "classes2.dex")
        aligned = folder / "aligned.apk"
        subprocess.run([align, "-P", "16", "4", unsigned, aligned], check=True)
        unsigned.unlink()
        candidate = folder / APK
        subprocess.run([*signer, "sign", "--ks", os.environ["FIGHTERS_KEYSTORE"],
                        "--ks-key-alias", "fighters", "--ks-pass", "env:FIGHTERS_PASS",
                        "--v4-signing-enabled", "false", "--out", candidate, aligned], check=True)
        verify = subprocess.check_output([*signer, "verify", "--verbose", "--print-certs", candidate], text=True)
        if certificate not in verify or "Number of signers: 1" not in verify:
            raise ValueError("Wrong signing identity")
        subprocess.run([align, "-c", "-P", "16", "4", candidate], check=True)
        info = subprocess.check_output([tools / ("aapt2" + suffix), "dump", "badging", candidate]).decode("utf8")
        for required in [f"name='{PACKAGE}' versionCode='{expected_code}' versionName='{version}'",
                         "minSdkVersion:'24'", "targetSdkVersion:'36'", "android.permission.INTERNET",
                         "android.permission.REQUEST_INSTALL_PACKAGES", "android.permission.RECORD_AUDIO"]:
            if required not in info:
                raise ValueError("Invalid manifest: missing " + required)
        if "application-debuggable" in info:
            raise ValueError("The APK is a debug build")
        check_contents(candidate)
        tree = subprocess.check_output([tools / ("aapt" + suffix), "dump", "xmltree", candidate,
                                        "AndroidManifest.xml"]).decode("utf8")
        providers = tree.split("E: provider")[1:]
        if not any("androidx.core.content.FileProvider" in p and PACKAGE + ".fileprovider" in p for p in providers):
            raise ValueError("Installer provider is missing")
        if any("androidx.startup.InitializationProvider" in p and PACKAGE + ".fileprovider" in p for p in providers):
            raise ValueError("Duplicate Android provider")
        candidate.replace(out)
        print("Verified", out.name, out.stat().st_size, "bytes")
        with out.open("rb") as stream:
            print(hashlib.file_digest(stream, "sha256").hexdigest())


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--godot")
    step = parser.add_mutually_exclusive_group()
    step.add_argument("--sign-only", action="store_true")
    step.add_argument("--rehearse", action="store_true")
    step.add_argument("--export-only", action="store_true")
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    src = ROOT / "Source"
    version = package.project_version()
    code = package.android_version_code(version)
    preset = src / "export_presets.cfg"
    original = preset.read_bytes()
    config = original.decode().split("[preset.3.options]")
    config[1] = re.sub(r'version/code=\d+', f'version/code={code}', config[1])
    config[1] = re.sub(r'version/name="[^"]+"', f'version/name="{version}"', config[1])
    args.out.mkdir(exist_ok=True, parents=True)
    unsigned = (args.out / "unsigned.apk").resolve()
    if args.sign_only:
        assemble(unsigned, args.out.resolve() / APK, Path(os.environ["ANDROID_HOME"]), code, version)
        return
    if args.rehearse:
        with tempfile.TemporaryDirectory(prefix="fighters-rehearsal-") as folder:
            out = Path(folder) / "rehearsal.apk"
            assemble(unsigned, out, Path(os.environ["ANDROID_HOME"]), code, version, throwaway_key(Path(folder)))
        print("PASS rehearsal. The APK had a throwaway signature and was deleted")
        return
    if not args.godot:
        parser.error("Supply --godot to export the project")
    try:
        preset.write_bytes("[preset.3.options]".join(config).encode())
        subprocess.run([args.godot, "--headless", "--path", src, "--export-release", "Android", unsigned], check=True)
    finally:
        preset.write_bytes(original)
    if args.export_only:
        return
    assemble(unsigned, args.out.resolve() / APK, Path(os.environ["ANDROID_HOME"]), code, version)


if __name__ == "__main__":
    main()
