"""Disposable network-only Android APK and desktop peer for the hosted Internet matrix.

Run on separate hosted machines. No signing secrets or release binaries needed.
"""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "build"))
from cross_platform import rendezvous, check

SRC = Path("Source")
WORK = Path("peer")
GODOT = os.getenv("GODOT")
if os.getenv("GITHUB_ACTIONS") != "true":
    raise SystemExit("Only for disposable hosted runners")


def build():
    WORK.mkdir()
    shutil.copy2(SRC / "Assets/Branding/logo_official.png", WORK / "icon.png")
    for directory in ["Scripts/sim", "Scripts/ai", "Networking", "addons", "Data", "Arenas", "Characters"]:
        shutil.copytree(SRC / directory, WORK / directory,
                        ignore=shutil.ignore_patterns("*.webp", "*.png", "*.import", "*.ogg", "*.mp3", "*.wav"))
    for name in ["Scripts/core/content.gd", "Scripts/meta/arena_book.gd", "Tests/net/fake_sim.gd", "Tests/net/e2e_peer.gd"]:
        (WORK / name).parent.mkdir(exist_ok=True, parents=True)
        shutil.copy2(SRC / name, WORK / name)
    project = (SRC / "project.godot").read_text()
    version = project.split('config/version="')[1].split('"')[0]
    (WORK / "project.godot").write_text(f'''config_version=5
[application]
config/name="FightersNetworkQA"
config/icon="res://icon.png"
config/version="{version}"
run/main_scene="res://test.tscn"
[autoload]
Content="*res://Scripts/core/content.gd"
Net="*res://Networking/net.gd"
[rendering]
renderer/rendering_method="gl_compatibility"
renderer/rendering_method.mobile="gl_compatibility"
textures/vram_compression/import_etc2_astc=true
''')
    peer = (SRC / "Tests/net/e2e_peer.gd").read_text()
    peer = peer.replace("extends SceneTree", "extends Node").replace("func _initialize()", "func _ready()")
    peer = peer.replace('OS.get_cmdline_user_args()', 'str(Engine.get_singleton("AndroidRuntime").getActivity().getIntent().getStringExtra("pair")).split(",")')
    for token in ["process_frame", "create_timer(", "physics_frame", "root.get_node", "quit("]:
        peer = peer.replace(token, "get_tree()." + token)
    # Android truncates individual Godot log lines. Only emit the fields the
    # verifier consumes, split well below the limit, with an explicit end.
    peer = peer.replace('out["diagnostics"] = net.diagnostics', '''var timings := {}
\tfor key in net.diagnostics:
\t\tif key.ends_with("_ms") or key.begins_with("local_") or key.begins_with("remote_"):
\t\t\tif typeof(net.diagnostics[key]) == TYPE_INT:
\t\t\t\ttimings[key] = net.diagnostics[key]
\tvar report := JSON.stringify({"diagnostics":timings, "errors":out.errors, "states":out.states, "sim":out.get("sim"), "rounds":out.rounds, "result_agreed":out.get("result_agreed"), "back_in_lobby":out.get("back_in_lobby")})
\tfor pos in range(0, report.length(), 640):
\t\tprint("REPORTPART ", report.substr(pos, 640))
\tprint("REPORTDONE")''')
    (WORK / "mobile.gd").write_text(peer)
    (WORK / "test.tscn").write_text('[gd_scene format=3]\n[ext_resource type="Script" path="res://mobile.gd" id="1"]\n[node name="QA" type="Node"]\nscript = ExtResource("1")\n')
    preset = (SRC / "export_presets.cfg").read_text().split("[preset.3]")[1].split("[preset.4]")[0]
    preset = ("[preset.0]" + preset.replace("preset.3.", "preset.0.")).replace("Tests/*,", "")
    preset = preset.replace("com.swashx.sahdomusoolfighters", "com.swashx.networkqa")
    preset = preset.replace('launcher_icons/main_192x192="res://Assets/Branding/logo_official.png"', "")
    (WORK / "export_presets.cfg").write_text(preset)
    subprocess.run([GODOT, "--headless", "--path", WORK, "--import"], check=True, stdout=subprocess.DEVNULL)
    if os.environ["CLIENT"] == "macOS":
        return
    sdk = Path(os.environ["ANDROID_HOME"])
    cfg = Path.home() / ".config/godot/editor_settings-4.7.tres"
    cfg.parent.mkdir(exist_ok=True, parents=True)
    cfg.write_text(f'''[gd_resource type="EditorSettings" format=3]
[resource]
export/android/android_sdk_path = "{sdk}"
export/android/java_sdk_path = "{os.environ['JAVA_HOME']}"
''')
    subprocess.run([GODOT, "--headless", "--path", WORK, "--export-release", "Android",
                    str(Path("qa.apk").resolve())], check=True, stdout=subprocess.DEVNULL)
    subprocess.run(["keytool", "-genkeypair", "-keystore", "temporary.p12", "-storepass", "temporary",
                    "-alias", "test", "-keyalg", "RSA", "-dname", "CN=Ephemeral QA"], check=True)
    subprocess.run([sdk / "build-tools/36.0.0/apksigner", "sign", "--ks", "temporary.p12",
                    "--ks-pass", "pass:temporary", "qa.apk"], check=True)
    # Godot shuts the adb daemon down on editor exit. Wait for the new
    # daemon to reattach to the existing emulator before the first install.
    subprocess.run(["adb", "wait-for-device"], check=True, timeout=90)
    subprocess.run(["adb", "install", "qa.apk"], check=True)


def play(pair):
    client = os.environ["CLIENT"]
    role = "host" if pair[0] == client else "guest"
    code = json.loads(Path("rooms.json").read_text())["-".join(pair)][0]
    args = ["role=" + role, "code=" + code, "name=" + client, "mixed=1", "ticks=840"]
    start = rendezvous(pair) + (7 if role == "guest" else 0)
    time.sleep(max(0, start - time.time()))
    env = {k: v for k, v in os.environ.items() if k != "GH_TOKEN"}
    if client == "macOS":
        result = subprocess.run([GODOT, "--headless", "--path", WORK, "-s", "res://Tests/net/e2e_peer.gd",
                                 "--", *args, "dir=" + str(Path.cwd())], capture_output=True, timeout=145, env=env)
        if result.returncode or b"SCRIPT ERROR:" in result.stdout + result.stderr:
            raise RuntimeError("Desktop peer failed")
        data = json.loads(Path(role + ".json").read_text())
    else:
        def adb(*cmd):
            return subprocess.check_output(["adb", *cmd], env=env, text=True, errors="replace")
        adb("shell", "am", "force-stop", "com.swashx.networkqa")
        adb("logcat", "-c")
        adb("shell", "am", "start", "-n", "com.swashx.networkqa/com.godot.game.GodotAppLauncher",
            "--es", "pair", ",".join(args + ["dir=user://"]))
        for _ in range(75):
            time.sleep(2)
            log = adb("logcat", "-d", "-s", "godot:I", "AndroidRuntime:E")
            if "REPORTDONE" in log:
                data = json.loads("".join(line.split("REPORTPART ", 1)[1] for line in log.splitlines()
                                          if "REPORTPART " in line))
                break
            if "SCRIPT ERROR" in log or "FATAL EXCEPTION" in log:
                for line in log.splitlines():
                    if "SCRIPT ERROR" in line or "Failed to load" in line:
                        print(line[:240])
                raise RuntimeError("Emulator script failed")
        else:
            raise RuntimeError("Android peer timed out")
    check(data)


if sys.argv[1] == "build":
    build()
else:
    play(sys.argv[1:3])
