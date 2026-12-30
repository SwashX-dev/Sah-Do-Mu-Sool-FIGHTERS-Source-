# FIGHTERS on iPhone and iPad

**[↓ Download for iOS and iPadOS](https://swashx-dev.github.io/Sah-Do-Mu-Sool-FIGHTERS-Source-/)** · [Player guide and troubleshooting](../../Documentation/IOS.md)

1. Open the download link in Safari. Tap **Share**. On iPhone, look in the **Page Menu** if needed.
2. Choose **Add to Home Screen**. On iPad you may need to tap **View More** first.
3. Turn on **Open as Web App** if shown and tap **Add**.
4. Launch **FIGHTERS** from the icon, turn sideways and stay connected for the first download of about 450 MB.

Keep using that icon for automatic updates and saved progress. **Play in browser** may use a separate save.

## Build

Use Python 3.10 or newer with Pillow and the matching Godot 4.7.2 export templates. Choose a separate working directory outside the checkout. From the repository root, run

```sh
python3 Tools/web/export.py --godot "$GODOT" --work "$WORK"
python3 Tools/ios/package_ios.py --export "$WORK/raw" --output "$WORK/site" --version 2.2.1
```

The output must be new or empty. Host the contents of `site` together over HTTPS at the project path. All links and worker URLs resolve relative to that path. Keep the URL stable across releases so the browser can find its previous storage. The generated `.nojekyll` file is included for static hosting. The `_runtime/` paths are synthetic service worker requests. No server-side runtime or custom cross-origin headers are needed for the [single-threaded Godot export](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_web.html).

The packager expects the release export named `game`, without threads, native extensions or Godot PWA support. It uses the project’s own art and fonts with their license files. For the 4.7.2 JavaScript loader, the packager enables Emscripten MEMFS buffer ownership for the immutable main pack to reduce peak memory. Files are hashed after this step. The game still needs enough device memory for the pack, WebAssembly heap, graphics and sound.

On iPhone and iPad, `app.js` selects the Canvas 2D renderer before engine initialization. `canvas2d.js` draws Godot’s scene batches with simplified lighting, particles and mesh deformation to avoid Mobile Safari shader failures. Other browsers default to WebGL 2. Both use the same simulation and game data. Recheck the draw layout, brush uniforms, animated characters and touch targets on engine upgrades.

## Startup and recovery

* Opening the icon or choosing browser play fetches a small `version.json`. Each entry describes one file and its ordered, content-addressed parts. A matching local release starts from storage. Each differing part is at most 8 MiB. The device checks its length and SHA-256 before storing it. HTTPS and control of the Pages origin establish trust in the manifest.
* The launcher verifies all required parts before replacing the active and previous build records together. The worker serves build-specific URLs and checks the bytes again as it streams them. A fresh engine starts from this build. The main scene calls `window.sdmsReady()` to confirm success. A failed update falls back to the previous working build on retry. Ship a corrected build to supersede a failed one.
* A partial download can resume on the next launch. Missing connectivity, insufficient quota or a malformed update leaves an existing complete build available. Free storage and relaunch to retry. The first installation needs a connection. New worker versions wait for old windows to close. There is no mid-game update poll or forced reload.
* The game uses the same persistent Godot `/userfs` mount between builds. The launcher never clears it. [WebKit may evict site storage](https://webkit.org/blog/14403/updates-to-storage-policy/) and manual clearing of website data may remove both cached builds and progress. Keep enough free space for the current build and changed files.

## Test

Use Python Playwright with its Chromium browser or supply `--browser` pointing to an installed Chromium executable. The tests run a temporary loopback server under the actual Pages project path and isolated headless profiles.

```sh
python3 Tools/ios/qa/test_updates.py
python3 Tools/ios/qa/test_updates.py --webkit
python3 Tools/ios/qa/smoke.py --site "$WORK/site" --screenshot "$WORK/smoke.png"
python3 Tools/ios/qa/smoke.py --site "$WORK/site" --webkit
```

The updater tests use small fixtures for controlled failures. Install Playwright WebKit for the `--webkit` runs. The smoke tests suspend the game mixer, tap Continue and check for nonzero output samples. WebKit needs a working Web Audio output. On a headless Linux runner, start PulseAudio with `pulseaudio --start --exit-idle-time=-1` to use a virtual output.

The [publication workflow](../../Documentation/RELEASING.md#apple-mobile-web) also checks the Intro Class arena, pause menu and Quick Play on iPhone and iPad simulators. Synthetic touches can exercise controls without granting Safari permission to start audio.

Keep the renderer and gesture handler in the hashed runtime so cached launchers get fixes on their next update. The export stages web-specific audio and menu settings in a separate project. The workflow writes the original Founders release metadata to `founders.json` after packaging, outside the service worker cache. This lets the live site read the fresh HTTP date on its own origin.

On physical hardware, check first launch, rotation, keyboard, sound after a tap, simultaneous touch controls, an offline cold start and an upgrade with an existing disposable profile.
