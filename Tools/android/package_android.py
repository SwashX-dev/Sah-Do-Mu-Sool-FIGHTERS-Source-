"""Assemble the Android installer bridge and sign a Godot release export with Android SDK tools."""
import argparse
import hashlib
import os
from pathlib import Path
import re
import subprocess
import tempfile
import zipfile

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


def assemble(unsigned, out, sdk, expected_code, version):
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
        if CERTIFICATE not in verify or "Number of signers: 1" not in verify:
            raise ValueError("Wrong signing identity")
        subprocess.run([align, "-c", "-P", "16", "4", candidate], check=True)
        info = subprocess.check_output([tools / ("aapt2" + suffix), "dump", "badging", candidate]).decode("utf8")
        for required in [f"name='{PACKAGE}' versionCode='{expected_code}' versionName='{version}'",
                         "minSdkVersion:'24'", "targetSdkVersion:'36'", "android.permission.INTERNET",
                         "android.permission.REQUEST_INSTALL_PACKAGES", "android.permission.RECORD_AUDIO"]:
            if required not in info:
                raise ValueError("Invalid manifest: missing " + required)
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
    parser.add_argument("--sign-only", action="store_true")
    parser.add_argument("--export-only", action="store_true")
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    src = ROOT / "Source"
    version = re.search(r'config/version="([^"]+)"', (src / "project.godot").read_text())[1]
    major, minor, patch = map(int, version.split("."))
    code = (major * 10000 + minor * 100 + patch) * 100 + 1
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
