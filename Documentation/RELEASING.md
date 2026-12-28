# Releasing

1. Raise `config/version` in `Source/project.godot`, for example to `1.0.1`. Raise `RELEASE_VERSION` in `Source/Scripts/update/smoke_test.gd` too, and its lists when fighters, rarities, screens or the number of maps change.
2. Add a section `## 1.0.1` at the top of `CHANGELOG.md`. It becomes the release notes. Its first line is the title that players see in the update window, up to 64 characters. The same title belongs in `titles` in `Tools/build/release.json`.
3. Add the version to `Source/Data/patch_notes.json` with its date and `"published": true`. A tag is refused while the notes are a draft.
4. Add the last release and its SHA-256 values to `PREVIOUS` in `Tools/build/previous_client/run.py`, the new version with all versions that update to it to `UPGRADES`, and its title to `driver.gd`. The workflow reads its list from there.
5. Push the commit to the `release-check` branch. This runs the whole Release workflow and cannot publish. Wait until it passes.
6. Push the same commit to `main` and wait for the Tests workflow. This also fills the import cache that the tag uses.
7. Tag and push:

```
git tag v1.0.1
git push origin v1.0.1
```

The Release workflow does the rest. You can also run it by hand from the Actions tab. With **publish** unticked it only builds and tests. The default Mac build uses Intel to produce a universal app. Choose `macos-26` as **mac_runner** to require Apple silicon for the full suite and DMG launch. On push builds a separate Apple silicon workflow also checks the exact DMG and source revision after a successful Release run. That follow-up depends on runner availability and is outside the publish gate.

## What the workflow checks before it publishes

- The tag matches the project version and the commit being built, the changelog has a section for it, and the patch notes in the game are published.
- Godot, its templates and Inno Setup match pinned checksums.
- The headless tests pass on Windows and macOS, in three parallel Windows jobs and one macOS job, except those listed as skipped in `Tools/build/tests.json`. Run those by hand before a release: `python Tools/build/run_tests.py --godot <godot> --all`.
- Every file and the game data inside are smaller than 2 GiB, see [Building](BUILDING.md#size-limits).
- Both packaged downloads contain Intel and Apple silicon code in the game executable and WebRTC framework. The Mac app has the right name and version, the text for the microphone question and the right to use it.
- The app is signed ad hoc, passes `codesign --verify --deep --strict`, and passes its self-check when copied out of the finished disk image on the chosen Mac architecture, and out of the zip on Intel.
- The portable Windows game and the installed Windows game pass the self-check, and the uninstaller removes the game.
- The updater updates a real test game on both systems, and keeps the old version after damaged, interrupted and wrong downloads.

- The published 1.1.2, 1.1.1, 1.1.0 and 1.0.0 games on Windows, and 1.1.2 on an Intel Mac, update themselves to the unpublished build and keep the player's progress.
- The files GitHub received have the size and SHA-256 of the files that were tested.

If anything fails, nothing is published. The release is a draft until all files are uploaded and compared. A draft left by a failed run is reused, and a published release is never changed.

## What it checks after publishing

The `previous-client` job downloads the published 1.0.0, 1.1.0, 1.1.1 and 1.1.2 games on fresh Windows and Intel Mac machines. Each finds the new release by itself, shows its own update window, downloads, installs and restarts. The job then checks that coins, fighters, rarities, records, settings and buttons survived, starts the game a second time and runs the self-check. If it fails, treat the release as a bad release, see below.

## Size

The updater of every published version refuses a package above 2 GiB, needs three times the package size as free disk space, and players download the whole package for each update. GitHub has the same limit, and the build stops when a file reaches it. [Building](BUILDING.md#size-limits) explains how to make the pictures smaller.

## Files in a release

The names never change, so the links in the README always give the newest version.

| File | For |
| --- | --- |
| `SahDoMuSoolFighters-Setup.exe` | Windows players |
| `SahDoMuSoolFighters-Windows.zip` | Windows without installer, and the updater |
| `SahDoMuSoolFighters-macOS.dmg` | macOS players |
| `SahDoMuSoolFighters-macOS.zip` | The updater |
| `update.json` | Version, sizes and SHA-256 that the game reads |
| `SHA256SUMS.txt` | Checksums for people |

## Online compatibility

`minimum_version` in `Tools/build/release.json` is the oldest version that can still play online with the new one. Older games then say that online play needs the update.

It is `"same"`, meaning the version being released, because the online handshake requires both players to have the same version. If the handshake is ever relaxed, put the oldest compatible version there, such as `"1.2.0"`, and raise it each time the protocol or the match simulation changes.

## A bad release

Mark the previous release as "latest" on GitHub, or delete the bad one. Players who have not updated stop seeing it at once. Players who already updated are not moved back, because the game never installs an older version. Publish a fixed version with a higher number.

A version with a suffix, such as `1.1.0-beta.1`, is published as a pre-release. The updater and the README links ignore it.

## Signing

Builds are not signed with a paid certificate, which is why Windows and macOS warn on first launch. To remove the warnings:

- **macOS:** Apple Developer Program membership (paid yearly). Sign with a Developer ID certificate through `sign_macos.sh <app> "<identity>"`, then notarize and staple the app and the disk image.
- **Windows:** a code signing certificate or a signing service (paid). Sign the game's exe and the installer. SmartScreen can still warn until the certificate has a reputation.

Keep certificates in GitHub Actions secrets, never in this repository.
