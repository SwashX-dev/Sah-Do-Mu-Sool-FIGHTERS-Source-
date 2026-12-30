"""Launch the packaged site in Mobile Safari on an isolated, hosted iOS simulator."""
import argparse
import ios_gameplay
import json
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import subprocess
import threading
import time
from urllib.parse import urlsplit

PREFIX = "/Sah-Do-Mu-Sool-FIGHTERS-Source-/"


def sim(*args):
    # Preserve the failure evidence even if a hosted simulator stops responding.
    print("simctl", args[0], flush=True)
    # CoreSimulator may be initializing its device registry on a cold host.
    timeout = {"list": 240, "bootstatus": 360, "openurl": 180, "io": 60, "shutdown": 90}.get(args[0], 90)
    return subprocess.check_output(["xcrun", "simctl", *args], text=True, timeout=timeout).strip()


def screenshot(udid, path):
    previous = path.stat().st_mtime_ns if path.exists() else None
    try:
        sim("io", udid, "screenshot", str(path))
    except subprocess.TimeoutExpired:
        # Some hosted simulators finish the PNG but hang closing the command.
        # Check the file from this invocation with Apple's image decoder.
        if not path.is_file() or path.stat().st_mtime_ns == previous:
            raise
        if not path.read_bytes().endswith(b"\x00\x00\x00\x00IEND\xaeB\x60\x82"):
            raise
        info = subprocess.check_output(["sips", "-g", "pixelWidth", "-g", "pixelHeight", str(path)],
                                       timeout=15, text=True)
        if not all(any(line.strip().startswith(key) and line.split()[-1].isdecimal()
                       and int(line.split()[-1]) > 0 for line in info.splitlines())
                   for key in ("pixelWidth:", "pixelHeight:")):
            raise
        print("simctl timed out after writing the device screenshot", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--site", type=Path, required=True)
    parser.add_argument("--device", choices=["iPhone", "iPad"], required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    devices = json.loads(sim("list", "devices", "available", "--json"))["devices"]
    available = [(k, d) for k, rows in devices.items() if ".iOS-" in k
                 for d in rows if d["name"].startswith(args.device)]
    def version(row):
        return tuple(map(int, row[0].split(".iOS-")[1].split("-")))

    # Cover two generations where hosted images provide an older runtime.
    print("Available runtimes", sorted({row[0] for row in available}), flush=True)
    older = [row for row in available if version(row)[0] == 18]
    choices = older if args.device == "iPad" and older else available
    runtime, device = max(choices, key=lambda row: (version(row),
        row[1]["name"].startswith("iPhone 17") or "iPad mini" in row[1]["name"],
        "Pro" not in row[1]["name"]))
    print(runtime, device["name"], flush=True)
    udid = device["udid"]
    # Run the production worker, scripts and data unchanged. A loopback-only
    # probe in the test response reports the game's startup handshake to CI.
    html = (args.site / "index.html").read_bytes()
    audio = b"<script>" + Path(__file__).with_name("audio_probe.js").read_bytes() + b"</script>"
    probe = b"""<script>
    let sent=false, last='';
    const logs=[];
    let contextLoss='';
    document.getElementById('canvas').addEventListener('webglcontextlost',e=>{
        contextLoss=e.statusMessage||'lost';
    },true);
    function record(...args) {
      logs.push(args.map(x=>String(x).slice(0,220)).join(' '));
      if(logs.length>10) logs.shift();
    }
    window.addEventListener("error",e=>record(e.message,e.filename,e.lineno));
    window.addEventListener("unhandledrejection",e=>record(e.reason));
    for(const key of ["warn","error"]) {
      const original=console[key];
      console[key]=(...args)=>{record(...args); original.apply(console,args)};
    }
    new MutationObserver(()=>record(document.getElementById("status").textContent))
      .observe(document.getElementById("status"),{childList:true});
    setInterval(async () => {
      if (sent) return;
      const phase=document.body.dataset.phase;
      const status=document.getElementById('status').textContent;
      if (phase==='playing'||phase==='stopped'||status!==last){
        sent=phase==='playing'||phase==='stopped';
        last=status;
        // Simulators start upright. Keep the device screenshot with its
        // rotation prompt and also capture the actual landscape game buffer.
        if(phase==='playing'){
          try {
            await window.exerciseGame();
          } catch(error) {
            record('Gameplay failed', String(error));
            document.body.dataset.phase='stopped';
          }
          try{
            const canvas=document.getElementById('canvas');
            const image=await new Promise(resolve=>canvas.toBlob(resolve));
            if(image) await fetch('./__canvas',{method:'POST',body:image});
          }catch(e){record('Canvas capture failed', e)}
        }
        fetch('./__qa',{method:'POST',body:JSON.stringify({phase:document.body.dataset.phase,version:window.sdmsVersion,
          canvas2d:window.fightersCanvas2D,contextLoss,logs,
          audio:window.mix?.outputs[0]?.context.state, peak:window.mix?.peak,
          launch:document.getElementById('loader').innerText,ua:navigator.userAgent})});
      }
    },500);
    </script>"""
    result = {}
    lock = threading.Lock()
    done = threading.Event()
    requested = threading.Event()

    class Handler(SimpleHTTPRequestHandler):
        def __init__(self, *pos, **kw):
            super().__init__(*pos, directory=str(args.site), **kw)

        def do_POST(self):
            if ios_gameplay.save_capture(self, PREFIX, args.out):
                return
            if self.path == PREFIX + "__canvas":
                length = int(self.headers["Content-Length"])
                if not 0 < length <= 8 * 1024 * 1024:
                    return self.send_error(413)
                (args.out / "canvas.png").write_bytes(self.rfile.read(length))
                self.send_response(204)
                self.end_headers()
                return
            if self.path != PREFIX + "__qa":
                return self.send_error(404)
            report = json.loads(self.rfile.read(min(8192, int(self.headers["Content-Length"]))))
            # A delayed progress post must never overwrite terminal evidence.
            with lock:
                if not done.is_set():
                    result.update(report)
                    (args.out / "status.json").write_text(json.dumps(result))
                    if result.get("phase") in ("playing", "stopped"):
                        done.set()
            self.send_response(204)
            self.end_headers()

        def do_GET(self):
            if not self.path.startswith(PREFIX):
                return self.send_error(404)
            if self.path == PREFIX + "?play":
                requested.set()
                data = html.replace(b"</body>", audio + ios_gameplay.SCRIPT + probe + b"</body>")
                self.send_response(200)
                self.send_header("Content-Type", "text/html; charset=utf-8")
                self.send_header("Content-Length", str(len(data)))
                self.end_headers()
                self.wfile.write(data)
                return
            self.path = "/" + urlsplit(self.path[len(PREFIX):]).path
            super().do_GET()

    with ThreadingHTTPServer(("127.0.0.1", 0), Handler) as server:
        threading.Thread(target=server.serve_forever, daemon=True).start()
        if device["state"] != "Booted":
            sim("boot", udid)
        try:
            sim("bootstatus", udid, "-b")
            try:
                sim("launch", udid, "com.apple.mobilesafari")
            except subprocess.SubprocessError:
                print("Safari still starting")
            url = f"http://127.0.0.1:{server.server_port}{PREFIX}?play"
            # SpringBoard can time out while launching Safari on a cold VM.
            # Observe the HTTP request before attempting a second launch.
            try:
                sim("openurl", udid, url)
            except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as error:
                if getattr(error, "returncode", 60) != 60:
                    raise
                if not requested.wait(45):
                    try:
                        sim("io", udid, "screenshot", str(args.out / "before-launch.png"))
                    except (subprocess.TimeoutExpired, subprocess.CalledProcessError):
                        print("SpringBoard is still starting up", flush=True)
                    if not requested.is_set():
                        sim("openurl", udid, url)
            for i in range(28):
                done.wait(25)
                print("Safari", i, result, flush=True)
                if done.is_set():
                    time.sleep(2)
                # Avoid asking a busy simulator to composite a screen capture
                # during shader compilation. Keep the final screen either way.
                if not done.is_set() and i < 27:
                    continue
                try:
                    screenshot(udid, args.out / f"{args.device}-{i}.png")
                except (subprocess.TimeoutExpired, subprocess.CalledProcessError):
                    if done.is_set():
                        raise
                    continue
                if done.is_set():
                    break
            (args.out / "status.json").write_text(json.dumps(result))
            version = json.loads((args.site / "version.json").read_text())["version"]
            if result.get("phase") != "playing" or result.get("version") != version:
                try:
                    print(sim("spawn", udid, "log", "show", "--last", "6m", "--style", "compact",
                              "--predicate", 'eventMessage CONTAINS[c] "WebGL" OR eventMessage CONTAINS[c] "GPU process" '
                              'OR eventMessage CONTAINS[c] "GPUProcess" OR eventMessage CONTAINS[c] "jetsam" '
                              'OR eventMessage CONTAINS[c] "context lost" OR eventMessage CONTAINS[c] "GPU timeout"')[-8000:])
                except subprocess.SubprocessError:
                    print("No simulator graphics diagnostics available")
                raise SystemExit("Safari did not confirm the packaged game launch")
        finally:
            server.shutdown()
            if device["state"] != "Booted":
                try:
                    sim("shutdown", udid)
                except (subprocess.TimeoutExpired, subprocess.CalledProcessError) as error:
                    print("CoreSimulator cleanup failed", error, flush=True)


if __name__ == "__main__":
    main()
