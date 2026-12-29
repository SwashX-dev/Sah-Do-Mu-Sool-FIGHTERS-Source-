"""Exercise two independent Godot clients through the private loopback relay.

Requires an imported project and npm ci in Multiplayer Server. Each phase
restarts both clients, preserving only the isolated per-role test profiles.
"""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
SERVER = """
const s = require('./server.js').createServer()
s.listen(0, '127.0.0.1', () => console.log(s.address().port))
process.stdin.resume()
process.stdin.once('end', () => s.stop())
"""
FLAGS = getattr(subprocess, "CREATE_NO_WINDOW", 0)


def isolated_copy(src, dst):
    # Link only read-only game resources. Never write the project settings
    # or the private relay configuration through a link to the checkout.
    if Path(src).name not in ("network_config.json", "project.godot"):
        try:
            os.link(src, dst)
            return
        except OSError:
            pass
    shutil.copyfile(src, dst)


def pair(exe, folder, url, phase):
    clients = {}
    try:
        for role in ("host", "guest"):
            home = folder / role
            home.mkdir(exist_ok=True)
            env = dict(os.environ)
            for key in ("HOME", "APPDATA", "LOCALAPPDATA", "USERPROFILE", "XDG_DATA_HOME",
                        "XDG_CONFIG_HOME", "XDG_CACHE_HOME"):
                env[key] = str(home)
            command = [exe, "--headless", "--single-threaded-scene", "--audio-driver", "Dummy",
                       "--max-fps", "100", "--path", folder / "Source", "-s",
                       "res://Tests/social/friends_peer.gd", "--", role, phase, folder, url, "--profile=" + role]
            with (home / "test.log").open("wb") as log:
                clients[role] = subprocess.Popen(command, env=env, stdout=log, stderr=subprocess.STDOUT,
                                                 creationflags=FLAGS)
        for proc in clients.values():
            proc.wait(timeout=150)
    finally:
        for proc in clients.values():
            if proc.poll() is None:
                proc.kill()
            proc.wait()
    passed = True
    for role, proc in clients.items():
        output = (folder / role / "test.log").read_text(encoding="utf-8", errors="replace")
        if proc.returncode or "PASS Friends pair " + phase not in output or "SCRIPT ERROR" in output:
            passed = False
            print(role, phase, proc.returncode)
            print("\n".join(line for line in output.splitlines() if line.startswith(("FAIL ", "SCRIPT ERROR:", "ERROR:", "   at:"))))
    if not passed:
        raise SystemExit("Friends pair failed in " + phase)
    print("PASS both clients", phase, flush=True)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--godot", required=True)
    parser.add_argument("--source", type=Path, default=ROOT / "Source")
    args = parser.parse_args()
    if not (args.source / ".godot/imported").is_dir():
        raise SystemExit("Import the project first.")
    with tempfile.TemporaryDirectory(prefix="friends-pair-") as work:
        folder = Path(work)
        project = folder / "Source"
        shutil.copytree(args.source, project, copy_function=isolated_copy,
                        ignore=shutil.ignore_patterns("override.cfg", ".git", "editor", "shader_cache"))
        (project / "override.cfg").write_text('[application]\nconfig/custom_user_dir_name="QA_' +
                                              folder.name + '"\n', encoding="utf-8")
        relay = subprocess.Popen(["node", "-e", SERVER], cwd=ROOT / "Multiplayer Server", stdin=subprocess.PIPE,
                                 stdout=subprocess.PIPE, text=True, creationflags=FLAGS)
        try:
            url = "ws://127.0.0.1:" + str(int(relay.stdout.readline()))
            (project / "Networking/network_config.json").write_text(json.dumps({
                "signaling_url": url, "mqtt_brokers": [], "stun": [], "turn": [], "force_relay": False
            }), encoding="utf-8")
            for phase in ("pair", "trials", "story", "endless", "restart"):
                pair(args.godot, folder, url, phase)
        finally:
            relay.stdin.close()
            try:
                relay.wait(timeout=10)
            except subprocess.TimeoutExpired:
                relay.kill()
                relay.wait()


if __name__ == "__main__":
    main()
