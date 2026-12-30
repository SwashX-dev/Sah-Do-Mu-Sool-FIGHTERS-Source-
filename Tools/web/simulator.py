"""Launch the packaged site in Mobile Safari on an isolated, hosted iOS simulator."""
import argparse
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
    timeout = {"bootstatus": 360, "io": 40, "shutdown": 45}.get(args[0], 90)
    return subprocess.check_output(["xcrun", "simctl", *args], text=True, timeout=timeout).strip()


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
    runtime, device = max(available, key=lambda row: row[0])
    print(runtime, device["name"], flush=True)
    udid = device["udid"]
    # Run the production worker, scripts and data unchanged. A loopback-only
    # probe in the test response reports the game's startup handshake to CI.
    html = (args.site / "index.html").read_bytes()
    probe = b"""<script>
    let sent=false, last='';
    const logs=[];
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
    setInterval(() => {
      if (sent) return;
      const phase=document.body.dataset.phase;
      const status=document.getElementById('status').textContent;
      if (phase==='playing'||phase==='stopped'||status!==last){
        sent=phase==='playing'||phase==='stopped';
        last=status;
        fetch('./__qa',{method:'POST',body:JSON.stringify({phase,version:window.sdmsVersion,
          logs,launch:document.getElementById('loader').innerText,ua:navigator.userAgent})});
      }
    },500);
    </script>"""
    result = {}
    done = threading.Event()

    class Handler(SimpleHTTPRequestHandler):
        def __init__(self, *pos, **kw):
            super().__init__(*pos, directory=str(args.site), **kw)

        def do_POST(self):
            if self.path != PREFIX + "__qa":
                return self.send_error(404)
            result.update(json.loads(self.rfile.read(min(8192, int(self.headers["Content-Length"])))))
            (args.out / "status.json").write_text(json.dumps(result))
            self.send_response(204)
            self.end_headers()
            if result.get("phase") in ("playing", "stopped"):
                done.set()

        def do_GET(self):
            if not self.path.startswith(PREFIX):
                return self.send_error(404)
            if self.path == PREFIX + "?play":
                data = html.replace(b"</body>", probe + b"</body>")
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
            sim("openurl", udid, f"http://127.0.0.1:{server.server_port}{PREFIX}?play")
            for i in range(12):
                done.wait(25)
                print("Safari", i, result, flush=True)
                if done.is_set():
                    time.sleep(2)
                try:
                    sim("io", udid, "screenshot", str(args.out / f"{args.device}-{i}.png"))
                except (subprocess.TimeoutExpired, subprocess.CalledProcessError):
                    if done.is_set():
                        raise
                    continue
                if done.is_set():
                    break
            (args.out / "status.json").write_text(json.dumps(result))
            version = json.loads((args.site / "version.json").read_text())["version"]
            if result.get("phase") != "playing" or result.get("version") != version:
                raise SystemExit("Safari did not confirm the packaged game launch")
        finally:
            server.shutdown()
            if device["state"] != "Booted":
                sim("shutdown", udid)


if __name__ == "__main__":
    main()
