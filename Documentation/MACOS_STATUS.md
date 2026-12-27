# macOS status

Last changed: 27 December 2026. The project was developed on Windows, with no Mac at hand. This page separates what was checked from what was not.

## Checked on Windows by inspecting the exported app

- The export succeeds and has the app bundle layout, icon, version, and bundle id `com.swashx.sahdomusoolfighters`.
- The game binary and the WebRTC library both contain Apple silicon and Intel code, and both carry an ad-hoc signature.
- The executable bits are stored correctly in the zip.
- The only entitlement asked for is "disable library validation", which Godot needs to load the WebRTC library in an ad-hoc signed app. The app asks for no camera, microphone, location or file permissions.

## Checked by the Release workflow on Macs at GitHub

These checks exist, and a release cannot be published unless they pass. They say nothing until the workflow has run, so look at the newest run in the Actions tab.

- `codesign --verify --deep --strict`.
- The self-check, headless, on Apple silicon (from the disk image) and on Intel (from the zip): all fighters and arenas load, the simulation gives the same result twice, the WebRTC library loads.
- The headless tests, on Apple silicon.
- Updating a real app bundle, including damaged and interrupted downloads, a new version that does not start, and a folder that cannot be written.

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
