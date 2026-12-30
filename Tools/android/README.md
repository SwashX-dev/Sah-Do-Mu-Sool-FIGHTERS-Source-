# Android release builds

Use Godot 4.7.2 with its matching Android release template, JDK 17, Android SDK platform 36 and Build Tools 36.0.0. Import the whole Source project with ETC2/ASTC enabled. The Android preset includes the ARM64 and x86-64 native WebRTC libraries. Both architectures must have the engine, C++ runtime and networking library in the APK.

The release workflow exports an unsigned APK, adds the Java installer bridge, checks provider authorities, aligns native libraries for 16 KiB pages, signs the result and checks the certificate and contents. A direct editor export omits these steps. To reproduce the build on a trusted signing machine, configure the editor's SDK paths, set ANDROID_HOME, FIGHTERS_KEYSTORE and FIGHTERS_PASS privately and run from the repository root.

```sh
python3 Tools/android/package_android.py --godot "$GODOT" --out dist
```

To check everything except the release identity, export with `--export-only` and then run the script with `--rehearse`. It makes a key for that run, finishes and checks the APK and deletes both. It refuses to run where FIGHTERS_KEYSTORE or FIGHTERS_PASS is set. The release workflow does this on every branch run.

Keep the original signing identity and package name `com.swashx.sahdomusoolfighters`. Store signing material outside this repository. The protected android-release environment supplies the key to the tag build. Preserve an independent private backup. An unrelated signing certificate cannot upgrade existing installations.

For game releases, the Android build code is `(major * 10000 + minor * 100 + patch) * 100 + 1`. The first 2.2.0 package uses 2020001 and 2.2.1 uses 2020101. `package.py` computes the code and refuses one that is not above `ANDROID_PUBLISHED`. Keep future codes strictly increasing. An Android-only respin requires a new code in the package and feed, with the same gameplay version when compatible. Android reads `android.json` from the latest GitHub release. Each file record must match the final signed APK. Keep the published desktop feed and files intact when adding a platform to an existing release.

Before publishing, install on a disposable emulator, test a real upgrade from the previous signed build with a populated profile and confirm both hosting directions. The Android Internet peers workflow tests matchmaking, weapons, ultimates, checksums and a rematch with minimal test clients. The QA touch harness in `qa/multitouch.py` exercises a full installation. Use isolated test devices and profiles only.
