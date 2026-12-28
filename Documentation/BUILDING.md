# Building

## What you need

- Python 3.10 or newer.
- Godot 4.7.2 and its export templates. This downloads both, checks their SHA-512 and installs the templates (about 1.4 GB of downloads, 330 MB kept):

```
python Tools/build/setup_godot.py --dir ../tools/godot --templates
```

The last line it prints is the path of the Godot binary. In the commands below that path is `<godot>`.

## Test

```
python Tools/build/run_tests.py --godot <godot> --import            # all headless tests
python Tools/build/run_tests.py --godot <godot> --part 1/3          # a third of them, as the build machines do
python Tools/build/update_test/run.py --godot <godot>               # real update of an exported test game
python -m unittest discover -s Tools/build -p "test_*.py"           # release tools and documents, no Godot needed
```

A test file is `Source/Tests/<area>/test_*.gd`. It prints `PASS` and `FAIL` lines and ends with `quit(1)` on failure. `Tools/build/tests.json` lists the tests the runner leaves out, each with the reason, and how long the slow ones take, which decides the three parts. The runner gives every test an empty profile, and names the user folder through a temporary `Source/override.cfg`. Some tests refuse to start without it, so do not start them directly. Use `--all` on a computer with a display and internet access to include rendering, live multiplayer, performance and AI ladder tests.

## Build on Windows

```
.\Tools\build\package_local.ps1 -Out "$HOME\Desktop\Sah Do Mu Sool - FIGHTERS" -Godot <godot> [-Inno <path to ISCC.exe>]
```

This fills `Windows/`, `macOS/` and `Distribution/` in the output folder and leaves everything else there alone. The installer is built only when you pass Inno Setup 7 with `-Inno`.

The macOS app made on Windows has Godot's built-in ad-hoc signature. To move it to a Mac, use the zip in `Distribution/`. The unpacked copy in `macOS/` has lost its executable bits, because Windows cannot store them.

## Build on macOS

```
python3 Tools/build/package.py export --godot <godot> --platform macos --out build/macos
bash Tools/build/sign_macos.sh build/macos/SahDoMuSoolFighters.app
bash Tools/build/make_dmg.sh build/macos/SahDoMuSoolFighters.app SahDoMuSoolFighters-macOS.dmg
```

## Self-check of a build

Every build can test itself. It loads all ten fighters in all twelve rarities and all 19 maps with their pictures. On every map it plays 600 ticks of a scripted match twice and compares the results, and it does the same with six fighters, in teams and unarmed. It also opens a WebRTC connection object, boots to the title, and plays a match with two and with six fighters.

```
python Tools/build/package.py smoke --exe <path of the game binary>
```

This starts the game with `--headless -- --smoke-test`. The exit code is 0 or 1.

## Files

| File | Purpose |
| --- | --- |
| `Source/export_presets.cfg` | Export settings. `Tests/` is not exported |
| `Tools/build/package.py` | Export, zip, self-check, `update.json` |
| `Tools/build/make_icons.py` | Makes the icons from the official logo (needs Pillow). Run it only when the logo changes |
| `Tools/build/dump_licenses.gd` | Writes `Source/Licenses/godot.txt`. Run it again after changing the Godot version |
| `Tools/build/installer.iss`, `test_installer.ps1` | Windows installer and its test |
| `Tools/build/run_tests.py`, `tests.json` | Test runner, and which tests need special treatment |
| `Tools/build/release.json` | Release titles, and the oldest version that can still play online, see [Releasing](RELEASING.md) |
| `Tools/build/make_cosmetics.py` | Writes [COSMETICS.md](COSMETICS.md) from `Source/Data`. Run it after changing a price, crate or rarity |
| `Tools/build/previous_client/` | Updates the published previous versions to the new release, on GitHub's machines only |

To change the Godot version, change `VERSION` and the three checksums in `setup_godot.py`, using `SHA512-SUMS.txt` from the official release.
