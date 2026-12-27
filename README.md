<p align="center"><img src="Source/Assets/Branding/logo_official.png" width="180" alt="Sah Do Mu Sool logo"></p>

<h1 align="center">Sah Do Mu Sool: FIGHTERS</h1>

<p align="center">A 2D platform fighter built around the martial art Sah Do Mu Sool. Play online with a room code, on one computer, or against the computer.</p>

<h2 align="center">
<a href="https://github.com/SwashX-dev/Sah-Do-Mu-Sool-FIGHTERS-Source-/releases/latest/download/SahDoMuSoolFighters-Setup.exe">⬇ Download for Windows</a>
&nbsp;&nbsp;|&nbsp;&nbsp;
<a href="https://github.com/SwashX-dev/Sah-Do-Mu-Sool-FIGHTERS-Source-/releases/latest/download/SahDoMuSoolFighters-macOS.dmg">⬇ Download for macOS</a>
</h2>

Free. No account, no other software needed. Windows 10 or 11 (64-bit), or macOS 11 or newer (Apple silicon and Intel).

## Install on Windows

1. Download and open **SahDoMuSoolFighters-Setup.exe**.
2. Windows may show "Windows protected your PC", because the game is not signed with a paid certificate. Choose **More info**, then **Run anyway**.
3. Follow the installer. It needs no administrator password. Start the game from the desktop or the Start menu.

Without an installer: download [the zip](https://github.com/SwashX-dev/Sah-Do-Mu-Sool-FIGHTERS-Source-/releases/latest/download/SahDoMuSoolFighters-Windows.zip), extract all of it, and open `SahDoMuSoolFighters.exe`.

## Install on macOS

1. Download and open **SahDoMuSoolFighters-macOS.dmg**, then drag the game onto **Applications**.
2. Open the game from Applications. The first time, macOS says it cannot verify the app, because it is not registered with Apple. Choose **Done**.
3. Open **System Settings**, then **Privacy & Security**. Scroll down and choose **Open Anyway** next to the game's name, then confirm.

You do this once. Only do it for a copy you downloaded from this page.

## Play online

1. Both players open the game and choose **Play Online**.
2. One player creates a room and sends the 6-character code to the other.
3. The other player joins with that code. Pick fighters, press ready, fight.

There is nothing to set up on your router. Both players need the same version of the game. The players' computers connect directly to each other, so the other player's computer can see your IP address, as in any peer-to-peer game. Some company, school and mobile networks block direct connections. If a room will not connect, try another network.

## Controls

These are the defaults. Everything can be changed in **Settings**.

| Action | Keyboard | Xbox | PlayStation |
| --- | --- | --- | --- |
| Move | A / D | Left stick or D-pad | Left stick or D-pad |
| Up / down | W / S | Left stick or D-pad | Left stick or D-pad |
| Jump | Space | A | Cross |
| Light attack | J | X | Square |
| Heavy attack | K | Y | Triangle |
| Special | L | B | Circle |
| Block | Left Shift | LT | L2 |
| Grab | I | RB | R1 |
| Dodge | O | RT | R2 |
| Sprint (hold) | E | LB | L1 |
| Walk (hold) | Left Ctrl | Press left stick | L3 |
| Pause | Esc | Menu | Options |

Hold a direction with an attack or special for a different move. With two players on one keyboard, player 1 uses the left side (attacks on F, G, H) and player 2 uses the arrow keys and the number pad.

## Updates

The game looks for a new version each time it starts. If there is one, choose **Update now**, then **Install and restart**. Every download is checked before anything is replaced, and if the new version does not start, the old one is put back. Your progress is kept. Offline play always works without updating.

## Screenshots

| | |
| --- | --- |
| ![Title screen](Documentation/screenshots/title.png) | ![Fighter selection](Documentation/screenshots/select.png) |
| ![A match](Documentation/screenshots/fight.png) | ![Crates](Documentation/screenshots/crates.png) |

---

## For developers

The game is made with [Godot 4.7.2](https://godotengine.org/download/archive/4.7.2-stable/) and GDScript. Open `Source/project.godot` in the editor and press F5. The WebRTC library is included for Windows and macOS.

| Folder | Contents |
| --- | --- |
| `Source/` | The Godot project |
| `Source/Characters/`, `Source/Arenas/` | One folder per fighter and per arena |
| `Source/Scripts/` | Simulation, match view, AI, progression, updater |
| `Source/Networking/` | Rooms, connection and rollback |
| `Source/UI/` | Menus and in-match display |
| `Source/Tests/` | Headless tests |
| `Multiplayer Server/` | Optional signaling server you can host yourself |
| `Tools/build/` | Export, packaging, installer and update tests |
| `Documentation/` | Engineering documents |

- **Run the tests:** `python Tools/build/run_tests.py --godot <Godot binary> --import`
- **Add a fighter:** make a folder in `Source/Characters/` with a `character.json` and its sprites. No code changes. See [Adding a character](Documentation/ADDING_A_CHARACTER.md).
- **Build:** see [Building](Documentation/BUILDING.md).
- **Release:** raise `config/version` in `Source/project.godot`, add a section to `CHANGELOG.md`, commit, then push a tag such as `v1.0.1`. GitHub builds, tests and publishes it. See [Releasing](Documentation/RELEASING.md).
- **Interfaces between systems:** [Contracts](Documentation/CONTRACTS.md). **State of macOS support:** [macOS status](Documentation/MACOS_STATUS.md).

The code is under the [MIT licence](LICENSE). Godot Engine, the WebRTC libraries and the fonts have their own licences, listed in [Third-party notices](Documentation/THIRD_PARTY_NOTICES.md). The Sah Do Mu Sool logo belongs to its owner and is not covered by the MIT licence.
