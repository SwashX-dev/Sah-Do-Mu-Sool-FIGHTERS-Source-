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

A test file is `Source/Tests/<area>/test_*.gd`. It prints `PASS` and `FAIL` lines and ends with `quit(1)` on failure. `Tools/build/tests.json` lists the tests the runner leaves out, each with the reason, and how long the slow ones take, which decides the three parts. A new test runs automatically. Add it there only if it needs a window or public servers, or takes longer than about 15 seconds. The runner gives every test an empty profile, and names the user folder through a temporary `Source/override.cfg`. Some tests refuse to start without it, so do not start them directly. Use `--all` on a computer with a display and internet access to include rendering, live multiplayer, performance and AI ladder tests.

`--import` runs `package.py import`, which also checks that every picture, sound and font really was imported. Godot itself can report success with files missing.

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

## Build on Linux

Use the Linux x86-64 release template for the same Godot version as the editor. Run these commands at the repository root after importing the project.

```sh
python3 Tools/build/package.py export --godot "$GODOT" --platform linux --out build/linux
python3 Tools/build/package.py zip-linux --game build/linux --out dist/SahDoMuSoolFighters-Linux.zip
```

Check the unpacked game in a writable folder under a separate test account. The executable must retain mode 0755. Keep its PCK, WebRTC shared library and licenses together. The same ZIP serves fresh installations and updates.

## Self-check of a build

Every build can test itself. It loads all 15 fighters with their portraits, outfits and rarities, the 19 ordinary rarities and Grandmaster, which only Master George has, and all 22 maps with their pictures. On every map it plays 600 ticks of a scripted match twice and compares the results, and it does the same with six fighters, in teams and unarmed, and with a custom fighter. It also creates a WebRTC connection object, boots to the title, opens the story, creator, mastery, social, voice and daily screens, and plays a match with two and with six fighters. Voice chat must be off, and no microphone is opened.

```
python Tools/build/package.py smoke --exe <path of the game binary>
```

This starts the game with `--headless -- --smoke-test`. The exit code is 0 or 1. On a Mac, `--arch arm64` or `--arch x86_64` chooses the half of the universal app to test.

The expected numbers are constants at the top of `Source/Scripts/update/smoke_test.gd`. `test_docs.py` fails when they no longer match the project.

## Size limits

Every download, and the `.pck` file inside it, must be smaller than 2 GiB (2,147,483,648 bytes). GitHub does not accept larger files, the updater of every published version refuses them, and on Windows those versions cannot unpack a larger file. Splitting the zip would not help players who already have the game. The build stops at the limit and warns from 2,000,000,000 bytes:

```
python Tools/build/package.py check-size <files>
```

Most of the size is picture sheets. They are lossy `.webp` files, but a sheet imported as **Lossless** is stored again at three to five times the size. This shows how the sheets are imported, and changes it:

```
python Tools/build/textures.py                          # report only
python Tools/build/textures.py --apply --outfits-only   # outfits to Lossy, quality 0.95
python Tools/build/textures.py --undo                   # back to Lossless
```

Import the project again afterwards and look at a few outfits in the game.

## Microphone on macOS

Voice chat needs two things in the app: the text macOS shows when it asks for permission, from `Source/export_presets.cfg`, and the audio input right. `sign_macos.sh` signs the app again with `Tools/build/entitlements.plist` and replaces the rights Godot wrote, so the right must be in that file as well. The script ends with `package.py check-macos`, which reads both back from the signed app.

## Build machines

The Tests workflow runs on every push, the Release workflow on a version tag, on the `release-check` branch, or by hand. Only a tag, or a run by hand with **publish** ticked, can publish.

Importing the project takes 8 to 10 minutes on GitHub's machines, so both workflows keep `Source/.godot` in a cache. Godot compares checksums and imports only what changed. Release builds accept only a cache made from exactly the same files.

Before anything is published, the `rehearsal` jobs take the published games of earlier versions and let them update themselves to the new, unpublished build from a web server on the same machine. After publishing, `previous-client` does it again with the real release.

## Files

| File | Purpose |
| --- | --- |
| `Source/export_presets.cfg` | Export settings. `Tests/` is not exported |
| `Tools/build/package.py` | Import, export, zip, size limits, self-check, `update.json`, check of the upload |
| `Tools/build/entitlements.plist`, `sign_macos.sh`, `make_dmg.sh` | Rights, signature and disk image of the Mac app |
| `Tools/build/textures.py` | Shows and changes how the picture sheets are stored |
| `Tools/build/make_icons.py` | Makes the icons from the official logo (needs Pillow). Run it only when the logo changes |
| `Tools/build/dump_licenses.gd` | Writes `Source/Licenses/godot.txt`. Run it again after changing the Godot version |
| `Tools/build/installer.iss`, `test_installer.ps1` | Windows installer and its test |
| `Tools/build/run_tests.py`, `tests.json` | Test runner, and which tests need special treatment |
| `Tools/build/release.json` | Release titles, and the oldest version that can still play online, see [Releasing](RELEASING.md) |
| `Tools/build/make_cosmetics.py` | Writes [COSMETICS.md](COSMETICS.md) from `Source/Data`. Run it after changing a price, crate or rarity |
| `Tools/build/previous_client/` | Updates the published previous versions to a new build or release, on GitHub's machines only |

To change the Godot version, change `VERSION` and the three checksums in `setup_godot.py`, using `SHA512-SUMS.txt` from the official release.
