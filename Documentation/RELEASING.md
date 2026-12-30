# Releasing

Players see **2.2.1**. The project, updater, gameplay and online minimum use **2.2.1**. The GitHub release and the first line of the update prompt must read **Sah Do Mu Sool: FIGHTERS — Community Polish (1/3)**. The export presets are, in this order, Windows, universal macOS, Linux x86-64, Android and Web. Android must stay the fourth, because `package_android.py` finds it by number. The Web build has its own workflow and is not part of a GitHub release.

1. Match `config/version` in `Source/project.godot` to `RELEASE_VERSION` in `Source/Scripts/update/smoke_test.gd`. Update the smoke checks for new content. Set `version/code` and `version/name` of the Android preset, see [Android](#android).
2. Add a section headed `## 2.2.1` at the top of `CHANGELOG.md`. Its first line must match `titles` in `Tools/build/release.json`. Older clients display up to 64 characters for the title and 4000 for the whole section, including the title.
3. Add the version to `Source/Data/patch_notes.json` with its artwork, date and `"published": true`. A tag is refused while the notes are a draft. Check that the public notes, assets and source contain no private codes, credentials or player files.
4. Pin the last release's Windows, macOS and Linux ZIP hashes in `PREVIOUS` in `Tools/build/previous_client/run.py`. Take them from its `SHA256SUMS.txt` and compare them with the digests GitHub shows for the files. Add the new target with all older clients to `UPGRADES`, newest first. Add the title, save schema and backup name to `driver.gd`, and seed and content checks for what is new. Add the last Android build number to `ANDROID_PUBLISHED` in `package.py`.
5. Run `python Tools/build/make_cosmetics.py` after final catalog or mission changes. Run `python -m unittest discover -s Tools/build -p "test_*.py"` and `python Tools/build/package.py version --tag v2.2.1`.
6. Push the commit to the `release-check` branch. This runs the Release workflow without publishing. Wait for all required jobs to pass. Push the same commit to `main` and wait for Tests.
7. Tag the tested commit and push the tag.

```
git tag v2.2.1
git push origin v2.2.1
```

The Release workflow does the rest. You can also run it by hand from the Actions tab. With **publish** unticked it only builds and tests. Tick **publish** only for a run on the tag itself. A run on a branch is refused at once, because it cannot use the Android release key. The default Mac build uses Intel to produce a universal app. Choose `macos-26` as **mac_runner** to require Apple silicon for the full suite and DMG launch. For both manual and push builds, a separate Apple silicon workflow also checks the exact DMG and source revision after a successful Release run. That follow-up depends on runner availability and is outside the publish gate.

## Import cache

Tests, Release and Apple silicon verification share the local `import-assets` action. It keys imported resources by runner OS, architecture, Godot setup, project settings, import options and source asset paths and blob IDs. Each job runs Godot import and verifies the outputs even on a hit. Editor state and script caches are rebuilt from the checkout. Only the first test shard saves a new cache. A cold cache is safe for exports.

## What the workflow checks before it publishes

- The tag matches the project version and the commit being built, the changelog has a section for it, and the patch notes in the game are published.
- Godot, its templates and Inno Setup match pinned checksums.
- The headless tests pass on Windows, macOS and Linux, except those listed as skipped in `Tools/build/tests.json`. Run those by hand before a release: `python Tools/build/run_tests.py --godot <godot> --all`.
- Two separate clients per platform exchange friend requests, restart, and join Trials, Story and Endless rooms via a private loopback relay. Reproduce on an imported test project with `npm ci --prefix "Multiplayer Server" --ignore-scripts` and `python Tools/build/check_friends.py --godot <godot>`. The Tests workflow also tries a match and rematch over public signaling on each OS. Inspect that step separately because an unavailable third-party broker does not fail the job. Mixed operating systems and traversal between different networks require separate testing.
- Every file and the game data inside are smaller than 2 GiB, see [Building](BUILDING.md#size-limits).
- Both packaged downloads contain Intel and Apple silicon code in the game executable and WebRTC framework. The Mac app has the right name and version, the text for the microphone question and the right to use it.
- The app is signed ad hoc, passes `codesign --verify --deep --strict`, and passes its self-check when copied out of the finished disk image on the chosen Mac architecture, and out of the zip on Intel.
- The portable Windows game and the installed Windows game pass the self-check, and the uninstaller removes the game. The same self-check runs on macOS and Linux. It checks all 12 chapters and 180 missions, story and patch artwork, the new screens and exclusive rewards, and runs two- and six-player matches.
- The updater updates a real test game on all three systems, and keeps the old version after damaged, interrupted and wrong downloads.
- The published 2.2.0, 2.1.0, 2.0.0, 1.1.2, 1.1.1, 1.1.0 and 1.0.0 games on Windows update themselves to the unpublished ZIP. Intel Mac rehearses 2.2.0 and 1.1.2, and Linux 2.2.0, its first version. Only the feed address changes for rehearsal. The old game must display the correct title, download and verify the ZIP, install it and acknowledge the restart.
- 2.2.1 still uses save schema 6. A 2.2.0 profile must keep every byte through the update, two launches and repeated loads, without a new migration copy. Its test profile has an original fighter, a favorite arena, a mission in Chapter 7 and a suspended Endless run.
- For older profiles, migration to schema 6 keeps a byte-for-byte copy of each original save in `profile.sav.pre-2.2.0`. The 2.0.0 client also saves a custom fighter and a three-star mission win before updating. The observer checks the fighter, gear, stars and next mission along with the original inventory, balance, records, settings and controls.
- The Android package has both 64-bit libraries, the installer bridge and the same fighter, arena, story and settings data as the source, is not a debug build, and has a higher build number than every published one. On a tag it also has the certificate of the published game. On a branch the same steps run with a key that is made for that run and deleted with the package.
- The files GitHub received have the size and SHA-256 of the files that were tested.

If anything fails, nothing is published. The release is a draft until all files are uploaded and compared. A draft left by a failed run is reused, and a published release is never changed.

## What it checks after publishing

The `previous-client` job downloads all seven older releases on both Windows and Intel Mac, and 2.2.0 on Linux. Each must discover the new version through the public feed and complete installation. Rehearsal and live jobs use disposable profiles on fresh GitHub-hosted machines. Both verify the migrated profile on relaunch, restart the upgraded game, reload the data repeatedly and run a fresh-profile self-check. The workflow retains the logs for 14 days. If any live upgrade fails, follow the bad release procedure below.

The `downloads` job compares every file behind the latest links with the tested ones. Confirm that they serve the five desktop packages, the Android APK, `update.json`, `android.json` and `SHA256SUMS.txt`. Confirm the public GitHub timestamp for the original event tag `v2.1.0` and the OG Founders countdown. The seven-day window runs for 604800 seconds from `published_at`. A draft, build time or date in the patch notes cannot start the event.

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
| `SahDoMuSoolFighters-Linux.zip` | Linux x86-64 players and the updater |
| `SahDoMuSoolFighters-Android.apk` | Android players and the Android updater |
| `update.json` | Version, sizes and SHA-256 that the desktop games read |
| `android.json` | The same for Android, with the build number |
| `SHA256SUMS.txt` | Checksums for people |

## Android

The Android build number is `(major * 10000 + minor * 100 + patch) * 100 + 1`, so 2.2.1 is **2020101** and the published 2.2.0 is 2020001. `package.py` computes it for the feed and the package, and the tests compare it with the preset. A pre-release ends in 00.

The key is in the `android-release` environment, which only `v*` tags may use, and only the signing step receives it. The certificate must match the one in `package_android.py`. With any other certificate Android refuses to update an installed game.

No job installs the APK. Before a release, update the signed 2.2.0 on a disposable emulator or a test device that has a used profile, see [Android release builds](../Tools/android/README.md).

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


## Internet multiplayer checks

Run **Internet peer matrix** from Actions to exercise each pair of supported operating systems on separate hosted runners. A push to `peer-check` also runs it. Run all jobs together so the peers start with the same single-use test codes. Each pair plays a match and a rematch over the public brokers, then uses two disposable profiles to exchange a friend request and accept a new invitation to Grandmaster Trials. Compare both reported checksums at ticks 840 and 300 and the cooperative checksum at tick 600. An outage or blocked public route can cause this diagnostic to fail even when the private relay tests pass.

## Apple mobile web

Push the candidate to `ios-check` for a rehearsal. **Apple mobile web** exports the full game, tests the installation page and launch in Chromium, then boots the same site in Safari on iPhone and iPad simulators. Inspect the two Safari artifacts for rendering problems. Simulator results do not establish physical device performance.

Use GitHub Actions as the Pages source. Keep the Pages origin and project path stable so players retain access to browser storage. Both Safari jobs must reach Quick Play, register simultaneous movement and action touches, and release the controls before deployment.

- For automatic publication, set the repository variable `APPLE_WEB_RELEASES` to `enabled`. After **Release** succeeds for a tag, **Apple mobile web** checks that the latest public release, tag, commit and game version agree.
- For web-only repairs and retries, choose **Apple mobile web → Run workflow** on `main` and select **publish**. The workflow checks that the revision is still current and that its entire `Source` tree matches the latest release tag. No new native release is needed.
- Check the [installation page](https://swashx-dev.github.io/Sah-Do-Mu-Sool-FIGHTERS-Source-/), `version.json` and all referenced parts before announcing the release. Verify an offline restart with a fresh test profile.

The iPhone and iPad renderer reads Godot 4.7.2 canvas batches in `Tools/ios/canvas2d.js`. It uses the same game pack and simulation with simplified visual effects. Recheck the batch layout, material offsets, screenshots and touch behavior when changing Godot versions.
