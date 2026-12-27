# Releasing

1. Raise `config/version` in `Source/project.godot`, for example to `1.0.1`.
2. Add a section `## 1.0.1` at the top of `CHANGELOG.md`. It becomes the release notes.
3. Commit and push to `main`. Wait for the Tests workflow.
4. Tag and push:

```
git tag v1.0.1
git push origin v1.0.1
```

The Release workflow does the rest. To try everything without publishing, run it by hand from the Actions tab and leave **publish** unticked.

## What the workflow checks before it publishes

- The tag matches the project version, and the changelog has a section for it.
- Godot, its templates and Inno Setup match pinned checksums.
- The headless tests pass on Windows and macOS, except those listed as skipped in `Tools/build/tests.json`. Run those by hand before a release: `python Tools/build/run_tests.py --godot <godot> --all`.
- The app is signed ad hoc, passes `codesign --verify --deep --strict`, and passes its self-check when copied out of the finished disk image on Apple silicon, and out of the zip on Intel.
- The portable Windows game and the installed Windows game pass the self-check, and the uninstaller removes the game.
- The updater updates a real test game on both systems, and keeps the old version after damaged, interrupted and wrong downloads.

If anything fails, nothing is published. The release is a draft until all files are uploaded.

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
