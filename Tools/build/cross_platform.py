"""Run one side of an internet match against a different hosted operating system.

The Actions API only synchronizes the start. The games use the normal public
brokers and WebRTC. Room codes, network addresses and raw logs stay out of CI logs.
"""
import datetime
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
from urllib.request import Request, urlopen


def rendezvous(pair):
    env = os.environ
    url = (f"{env['GITHUB_API_URL']}/repos/{env['GITHUB_REPOSITORY']}/actions/runs/"
           f"{env['GITHUB_RUN_ID']}/attempts/{env['GITHUB_RUN_ATTEMPT']}/jobs")
    request = Request(url, headers={"Authorization": "Bearer " + env["GH_TOKEN"]})
    deadline = time.monotonic() + 40 * 60
    while time.monotonic() < deadline:
        try:
            with urlopen(request, timeout=20) as response:
                jobs = json.load(response)["jobs"]
        except OSError:
            time.sleep(10)
            continue
        times = []
        for job in jobs:
            if job["name"] not in ["Client " + os_name for os_name in pair]:
                continue
            if job["status"] == "completed":
                raise SystemExit("Partner job finished before rendezvous")
            for step in job["steps"]:
                if step["name"] == " and ".join(pair) and step["status"] == "in_progress":
                    times.append(datetime.datetime.fromisoformat(step["started_at"].replace("Z", "+00:00")).timestamp())
        if len(times) == 2:
            return max(times) + 15
        time.sleep(5)
    raise SystemExit("Partner did not reach the match step in time")


def check(data):
    # Limit the CI log to handshake timings and ICE announcement counts.
    # Raw diagnostic routes, addresses and identifiers remain on the test runner.
    fields = ("keys_ms", "first_route_ms", "room_ms", "offer_ms", "link_ms", "connected_ms", "lobby_ms",
              "local_host", "local_srflx", "local_relay", "remote_host", "remote_srflx", "remote_relay")
    print("Connection", {k: v for k, v in data.get("diagnostics", {}).items()
                         if k in fields and type(v) in (int, float)}, flush=True)
    print("Peer errors", data.get("errors"), "states", data.get("states"))
    rounds = data["rounds"]
    for row in rounds:
        print("Round", row["check_tick"], "checksum", row["checksum"], "desyncs", row["desyncs"])
    assert not data["errors"] and data["sim"] == "match_sim"
    assert data["result_agreed"] and data["back_in_lobby"]
    assert len(rounds) == 2 and rounds[0]["seed"] != rounds[1]["seed"]
    for row, tick in zip(rounds, (840, 300)):
        assert row["why"] == "ok" and row["check_tick"] == tick and row["checksum"]
        assert row["desyncs"] == 0 and row["checks"] >= tick // 30 - 2 and row["fresh"]
        assert row["rules"] == ["courtyard", True, 10, "gavin", "kaden"]
    for index in (0, 1):
        for event in ("PICKUP", "DISCARD", "ULTIMATE"):
            assert rounds[0]["cues"][f"{event}/{index}"] == 1
    print("PASS public match and rematch")


def main():
    if os.environ.get("GITHUB_ACTIONS") != "true":
        raise SystemExit("This test needs two disposable Actions runners")
    pair = sys.argv[1:3]
    role = "host" if os.environ["RUNNER_OS"] == pair[0] else "guest"
    code, party_code, tag = json.loads(Path("rooms.json").read_text())["-".join(pair)]
    start = rendezvous(pair) + (5 if role == "guest" else 0)
    with tempfile.TemporaryDirectory() as folder:
        root = Path(folder)
        env = {k: v for k, v in os.environ.items() if k != "GH_TOKEN"}
        for key in ("HOME", "USERPROFILE", "APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME", "XDG_CACHE_HOME", "XDG_CONFIG_HOME"):
            env[key] = folder
        args = [os.environ["GODOT"], "--headless", "--audio-driver", "Dummy", "--path", "Source",
                "-s", "res://Tests/net/e2e_peer.gd", "--", f"role={role}", f"dir={folder}", "ticks=840",
                "mixed=1", "code=" + code, "name=" + ("Alpha" if role == "host" else "Bravo")]
        time.sleep(max(0, start - time.time()))
        print(role, "launch", time.strftime("%H:%M:%S", time.gmtime()), flush=True)
        try:
            proc = subprocess.run(args, env=env, timeout=125, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        except subprocess.TimeoutExpired:
            raise SystemExit("Peer did not finish")
        if proc.returncode or b"SCRIPT ERROR:" in proc.stdout:
            raise SystemExit("Peer process failed")
        # Use a fresh room and a separately named test profile. Joining the
        # second room is possible only by accepting a real friend invitation.
        override = Path("Source/override.cfg")
        with override.open("x", encoding="utf-8") as cfg:
            cfg.write('[application]\nconfig/custom_user_dir_name="QA_party_' + tag + '"\n')
        party = [*args[:6], "-s", str(Path(__file__).with_name("peer_party.gd").resolve()), "--",
                 role, party_code, tag, "--profile=" + role]
        try:
            # Both sides finish the rematch at about the same time. Give the
            # host a head start on room creation while the guest starts up.
            if role == "guest":
                time.sleep(5)
            result = subprocess.run(party, env=env, timeout=200, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        except subprocess.TimeoutExpired:
            raise SystemExit("Invitation or cooperative match timed out")
        finally:
            override.unlink()
        for line in result.stdout.decode("utf-8", errors="replace").splitlines():
            if line.startswith(("PASS ", "FAIL ", "SCRIPT ERROR:")):
                print(line)
        check(json.loads((root / (role + ".json")).read_text()))
        if result.returncode or b"SCRIPT ERROR:" in result.stdout or b"PASS paired trial" not in result.stdout:
            raise SystemExit("Friend invitation or paired trial failed")


if __name__ == "__main__":
    main()
