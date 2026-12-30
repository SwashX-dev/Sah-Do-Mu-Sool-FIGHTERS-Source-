# FIGHTERS on iPhone and iPad

This folder builds a static Web app. Use the [Safari installation steps on iPhone](https://support.apple.com/guide/iphone/iphea86e5236/ios) or [iPad](https://support.apple.com/guide/ipad/ipad8f1f7a29/ipados). The Home Screen icon opens the game in standalone mode. For a browser session, choose **Play in browser**. Safari and Home Screen installs may have separate saves. Start from the icon before playing if you intend to keep playing there.

## Build

Use Python 3.10 or newer with Pillow and the matching Godot 4.7.2 export templates. Choose a separate working directory outside the checkout. From the repository root, run

```sh
python3 Tools/web/export.py --godot "$GODOT" --work "$WORK"
python3 Tools/ios/package_ios.py --export "$WORK/raw" --output "$WORK/site" --version 2.2.1
```

The output must be new or empty. Host the contents of `site` together over HTTPS at the project path. All links and worker URLs resolve relative to that path. Keep the URL stable across releases so the browser can find its previous storage. The generated `.nojekyll` file is included for static hosting. The `_runtime/` paths are synthetic service worker requests. No server-side runtime or custom cross-origin headers are needed for the [single-threaded Godot export](https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_web.html).

The packager expects the release export named `game`, without threads, native extensions or Godot PWA support. It uses the project’s own art and fonts with their license files. For the 4.7.2 JavaScript loader, the packager enables Emscripten MEMFS buffer ownership for the immutable main pack to reduce peak memory. Files are hashed after this step. The game still needs enough device memory for the pack, WebAssembly heap, graphics and sound.

## Startup and recovery

* Opening the icon or choosing browser play fetches a small `version.json`. Each entry describes one file and its ordered, content-addressed parts. A matching local release starts from storage. Each differing part is at most 8 MiB. The device checks its length and SHA-256 before storing it. HTTPS and control of the Pages origin establish trust in the manifest.
* The launcher verifies all required parts before replacing the active and previous build records together. The worker serves build-specific URLs and checks the bytes again as it streams them. A fresh engine starts from this build. The main scene calls `window.sdmsReady()` to confirm success. A failed update falls back to the previous working build on retry. Ship a corrected build to supersede a failed one.
* A partial download can resume on the next launch. Missing connectivity, insufficient quota or a malformed update leaves an existing complete build available. Free storage and relaunch to retry. The first installation needs a connection. New worker versions wait for old windows to close. There is no mid-game update poll or forced reload.
* The game uses the same persistent Godot `/userfs` mount between builds. The launcher never clears it. [WebKit may evict site storage](https://webkit.org/blog/14403/updates-to-storage-policy/) and manual clearing of website data may remove both cached builds and progress. Keep enough free space for the current build and changed files.

## Test

Use Python Playwright with its Chromium browser or supply `--browser` pointing to an installed Chromium executable. The tests run a temporary loopback server under the actual Pages project path and isolated headless profiles.

```sh
python3 Tools/ios/qa/test_updates.py
python3 Tools/ios/qa/smoke.py --site "$WORK/site" --screenshot "$WORK/smoke.png"
```

The first test replaces only the engine payload with small fixtures for controlled failures. The second loads the real packaged game and waits for the scene handshake. Neither substitutes for a physical Safari test. On both an iPhone and an iPad, check first launch, rotation, keyboard, sound after a tap, simultaneous touch controls, an offline cold start and an upgrade with an existing disposable profile.
