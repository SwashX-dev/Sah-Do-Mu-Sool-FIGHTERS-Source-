<h1 align="center">Sah Do Mu Sool: FIGHTERS</h1>

<p align="center">
  A free 1v1 platform fighter with four arenas and three martial artists.<br>
  Take on the computer, share a keyboard, or invite a friend online.
</p>

<table align="center">
  <tr>
    <td align="center" width="450">
      <h3><a href="https://github.com/SwashX-dev/Sah-Do-Mu-Sool-FIGHTERS-Source-/releases/latest/download/SahDoMuSoolFighters-Setup.exe">↓ Download for Windows</a></h3>
      Windows 10 or 11 · 64-bit · EXE
    </td>
    <td align="center" width="450">
      <h3><a href="https://github.com/SwashX-dev/Sah-Do-Mu-Sool-FIGHTERS-Source-/releases/latest/download/SahDoMuSoolFighters-macOS.dmg">↓ Download for Mac</a></h3>
      macOS 11+ · Apple silicon and Intel · DMG
    </td>
  </tr>
</table>

<p align="center">
  <a href="#installation">Installation</a> ·
  <a href="#your-first-match">Your first match</a> ·
  <a href="#controls">Controls</a> ·
  <a href="#development">Development</a> ·
  <a href="https://github.com/SwashX-dev/Sah-Do-Mu-Sool-FIGHTERS-Source-/releases/latest">Release notes</a>
</p>

![Kyle launches Kaden across Mountain Dojo in a three-stock match](Documentation/screenshots/fight.png)

<p align="center">
  <a href="Documentation/screenshots/title.png"><img src="Documentation/screenshots/title.png" width="32%" alt="Title screen with Kyle and Kaden"></a>
  <a href="Documentation/screenshots/select.png"><img src="Documentation/screenshots/select.png" width="32%" alt="Fighter selection comparing Kyle’s speed and Kaden’s jumping ability"></a>
  <a href="Documentation/screenshots/crates.png"><img src="Documentation/screenshots/crates.png" width="32%" alt="Legendary Noel and his stat changes after opening a crate"></a>
</p>

## Installation

**Windows** — Open `SahDoMuSoolFighters-Setup.exe`, follow the installer and select **Play now**. You can launch the game again from the Start menu. For a portable copy, [download the Windows ZIP](https://github.com/SwashX-dev/Sah-Do-Mu-Sool-FIGHTERS-Source-/releases/latest/download/SahDoMuSoolFighters-Windows.zip), extract the entire folder and run `SahDoMuSoolFighters.exe` inside it.

**Mac** — Open `SahDoMuSoolFighters-macOS.dmg`, drag the game into **Applications**, then open it from there. The same download runs on Apple silicon and Intel Macs.

<details>
<summary><strong>First launch blocked by Windows or macOS?</strong></summary>

The Windows installer is unsigned. The Mac app is signed locally and has not been notarized by Apple. Only continue if you trust the download. You can compare its SHA-256 hash with the [checksums for the latest release](https://github.com/SwashX-dev/Sah-Do-Mu-Sool-FIGHTERS-Source-/releases/latest/download/SHA256SUMS.txt).

- **Windows** — If SmartScreen shows “Windows protected your PC,” choose **More info** → **Run anyway**.
- **Mac** — If macOS cannot verify the developer, dismiss the alert. In **System Settings** → **Privacy & Security**, find the game and choose **Open Anyway**. On older versions, look in **System Preferences** → **Security & Privacy** → **General**.

</details>

**Updates** — The game checks GitHub at launch. Choose **Update now** and then **Install and restart** to keep playing with your existing save. You can keep playing offline if you skip an update.

## Your first match

Choose **Single Player** to start as **Noel** against another Noel on Easy. Each hit raises your opponent’s damage percentage, which makes the next hit send them farther. Knock them out of the arena to take a stock. Take their last stock to win.

**Off the edge?** Jump back toward the stage, then use **Up + Special** (`W` + `L` on the keyboard) to gain height. In **Training**, turn on **Show hit areas** and **Show frame data** to practice timing.

Finish a solo or online match of at least 20 seconds to earn coins, even if you lose. Your first win of the day adds 200 coins, enough for one **Character Crate**. Crates can unlock **Kyle** for fast, close-range strikes, **Kaden** for long kicks and high jumps, or a new rarity for a fighter you own. Turn on **Balanced stats** to play without rarity bonuses or penalties.

### Play with a friend

- **On one computer** — Choose **Local Multiplayer**. On a shared keyboard, press **Space** to join on the left and **Enter** to join on the right. You can also use controllers.
- **Online** — Both players need the same game version. In **Play Online**, choose **Create Room** and share the six-character code privately. Your friend chooses **Join Room** and enters the code. Select **Ready** to keep your equipped fighter or **Change Character** to pick another. The match starts when both players are ready.

Online matches use a direct peer-to-peer connection, so your opponent can see your IP address. If a network blocks direct connections, try another network.

## Controls

Hold a direction while attacking to change the move. You can remap each layout under **Settings** → **Buttons**.

| Action | Keyboard | Xbox | PlayStation |
| :--- | :--- | :--- | :--- |
| Move and aim | W A S D | Left stick or D-pad | Left stick or D-pad |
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

<details>
<summary><strong>Two players on one keyboard</strong></summary>

| Action | Left player | Right player | Right player without a number pad |
| :--- | :--- | :--- | :--- |
| Move and aim | W A S D | Arrow keys | Arrow keys |
| Jump | Space | Num 0 | Right Shift |
| Light attack | F | Num 1 | Comma |
| Heavy attack | G | Num 2 | Period |
| Special | H | Num 3 | Slash |
| Block | Left Shift | Num 4 | Semicolon |
| Grab | R | Num 5 | Apostrophe |
| Dodge | T | Num 6 | Left bracket |
| Sprint (hold) | E | Num 8 | Right bracket |
| Walk (hold) | Left Ctrl | Num 7 | Right Ctrl |
| Pause | Esc | Num Enter | Backspace |

</details>

## Development

Open [Source/project.godot](Source/project.godot) in [Godot 4.7.2](https://godotengine.org/download/archive/4.7.2-stable/) and press **F5**. The project uses GDScript and includes the WebRTC libraries for Windows and macOS.

| Task | Where to start |
| :--- | :--- |
| Add a fighter | [Character guide](Documentation/ADDING_A_CHARACTER.md) · [Move list](Documentation/MOVES.md) · [Sprite sheets](ArtSource/Characters) |
| Change gameplay | [Simulation](Source/Scripts/sim) · [Fighters](Source/Characters) · [Arenas](Source/Arenas) · [System interfaces](Documentation/CONTRACTS.md) |
| Work on multiplayer | [Rooms and rollback](Source/Networking) · [Optional signaling server](Multiplayer%20Server/README.md) |
| Test and package | [Build instructions](Documentation/BUILDING.md) · [Test suite](Source/Tests) · [macOS testing](Documentation/MACOS_STATUS.md) |
| Publish an update | [Release guide](Documentation/RELEASING.md) · [Changelog](CHANGELOG.md) |

The code uses the [MIT license](LICENSE). The Sah Do Mu Sool logo belongs to its owner and is excluded from that license. See [third-party notices](Documentation/THIRD_PARTY_NOTICES.md) for Godot, WebRTC and the fonts.
