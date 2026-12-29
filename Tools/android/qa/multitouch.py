"""Exercise actual Android touch dispatch on an isolated API 34 AVD.

Start a fresh two-player Quick Play round at 1440x720 without a display
cutout. Wait for the fight to begin, then run with the AVD serial, AVD name
and an empty output directory. Requires Python 3, Pillow, JDK 17+, SDK platform
36 and build-tools 36.0.0. No embedded test hooks or debuggable app required.
"""
import argparse
import os
import re
import subprocess
import tempfile
from pathlib import Path

from PIL import Image

PACKAGE = "com.swashx.sahdomusoolfighters"
TARGETS = {"right": (227, 551), "jump": (1360, 614), "light": (1229, 605)}


def check_image(path, pressed):
    with Image.open(path) as image:
        if image.size != (1440, 720):
            raise ValueError("Use a landscape 1440x720 test AVD without a cutout")
        for name, (x, y) in TARGETS.items():
            pixels = image.load()
            red = 0
            for i in range(x - 32, x + 32):
                for j in range(y - 32, y + 32):
                    r, g, b = pixels[i, j][:3]
                    red += r > 150 and g < 95 and b < 95
            if (red >= 1850) != pressed:
                raise AssertionError(f"{path} {name} has {red}/4096 pressed pixels")
            print(f"{path.name} {name} {red}/4096")


def compile_jar(sdk, folder):
    platform = sdk / "platforms/android-36/android.jar"
    d8 = sdk / "build-tools/36.0.0/lib/d8.jar"
    jar = folder / "gesture.jar"
    subprocess.run(["javac", "--release", "11", "-cp", platform, "-d", folder,
                    Path(__file__).with_name("Gesture.java")], check=True)
    subprocess.run(["java", "-cp", d8, "com.android.tools.r8.D8", "--lib", platform,
                    "--min-api", "34", "--output", jar, folder / "Gesture.class"], check=True)
    return jar


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--serial", required=True)
    parser.add_argument("--avd", required=True, help="Name of the disposable test AVD")
    parser.add_argument("--sdk", type=Path, default=os.environ.get("ANDROID_HOME"))
    parser.add_argument("--adb", default="adb")
    parser.add_argument("--port", type=int, default=5037)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    if args.sdk is None or not re.fullmatch(r"emulator-[0-9]+", args.serial):
        parser.error("Set --sdk and choose an emulator serial")

    def adb(*cmd):
        return subprocess.check_output(
            [args.adb, "-P", str(args.port), "-s", args.serial, *cmd],
            text=True, encoding="utf-8", errors="replace", timeout=45).strip()

    if adb("emu", "avd", "name").splitlines()[0] != args.avd:
        parser.error("Wrong test AVD")
    if adb("shell", "getprop ro.build.version.sdk") != "34":
        parser.error("This fixture targets the API 34 emulator")
    args.output.mkdir(parents=True, exist_ok=False)
    with tempfile.TemporaryDirectory() as folder:
        jar = compile_jar(args.sdk, Path(folder))
        remote = adb("shell", "mktemp -d /data/local/tmp/fighters.XXXXXXXX")
        if not re.fullmatch(r"/data/local/tmp/fighters\.[a-zA-Z0-9]+", remote):
            raise ValueError(f"Unexpected temporary directory {remote}")
        try:
            adb("push", jar, remote + "/gesture.jar")
            adb("shell", "chmod", "444", remote + "/gesture.jar")
            focus = adb("shell", "dumpsys window | grep mCurrentFocus")
            if PACKAGE + "/" not in focus:
                raise ValueError("Bring the test fight to the foreground")
            adb("shell", f"CLASSPATH={remote}/gesture.jar app_process / Gesture {remote}")
            for name in ("pressed.png", "released.png"):
                adb("pull", remote + "/" + name, args.output / name)
        finally:
            for name in ("pressed.png", "released.png", "gesture.jar"):
                adb("shell", "rm", "-f", remote + "/" + name)
            adb("shell", "rmdir", remote)
    check_image(args.output / "pressed.png", True)
    check_image(args.output / "released.png", False)


if __name__ == "__main__":
    main()
