# macOS status

Last changed 28 December 2026. Development and interactive testing took place on Windows. GitHub Actions runs the automated Mac checks on native Mac hosts.

## Checked on Windows by inspecting the exported app

- The export succeeds and has the app bundle layout, icon, version, and bundle id `com.swashx.sahdomusoolfighters`.
- The game binary and the WebRTC library both contain Apple silicon and Intel code, and both carry an ad-hoc signature.
- The executable bits are stored correctly in the zip.
- Earlier versions requested only disabled library validation to load WebRTC in an ad-hoc signed app. Version 2.0 also includes audio input and a microphone usage description for the optional voice feature. The release workflow checks these after signing. Physical microphone input and the permission prompt require separate device testing.

## Checked by the Release workflow on Macs at GitHub

The [packaging run](https://github.com/SwashX-dev/Sah-Do-Mu-Sool-FIGHTERS-Source-/actions/runs/52154892143) launched the candidate on both architectures. After fixing the updater test fixtures, [all 11 Mac updater scenarios passed](https://github.com/SwashX-dev/Sah-Do-Mu-Sool-FIGHTERS-Source-/actions/runs/52156132669/job/161278212053). The [Release workflow](https://github.com/SwashX-dev/Sah-Do-Mu-Sool-FIGHTERS-Source-/actions/workflows/release.yml) repeats the following checks on each release tag before publishing.

- `codesign --verify --deep --strict`.
- The self-check, headless, on Apple silicon (from the disk image) and on Intel (from the zip): all fighters and arenas load, the simulation gives the same result twice, the WebRTC library loads.
- The headless tests, on Apple silicon.
- Updating a real app bundle, including damaged and interrupted downloads, a new version that does not start, and a folder that cannot be written.

After publishing, the workflow also lets the published 1.0.0 and 1.1.0 apps update themselves to the new release on an Intel Mac, and checks that the profile survives.

A launch in a window is also tried, but its result does not block a release, because the build machines have no normal graphics card.

## Not checked by anyone yet

- Playing on a real Mac: graphics, sound, frame rate, full screen, Retina scaling, several displays.
- Controllers on macOS.
- An online match between a Mac and a Windows PC.
- The first-launch steps in the README (Privacy & Security, Open Anyway) with this app.
- Updating a copy in the Applications folder as an ordinary player. macOS may ask for permission to let the game change apps, and accounts without administrator rights may not be able to write there. The game then says what to do.
- macOS versions other than those on the build machines. The stated minimum is macOS 11, from the WebRTC library.

## Not done

- No Developer ID signature and no notarization. Both need a paid Apple Developer membership. Until then, macOS warns on the first launch.
