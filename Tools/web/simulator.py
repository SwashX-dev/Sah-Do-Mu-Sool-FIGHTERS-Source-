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
    # CoreSimulator may be initializing its device registry on a cold host.
    timeout = {"list": 240, "bootstatus": 360, "openurl": 180, "io": 60, "shutdown": 90}.get(args[0], 90)
    return subprocess.check_output(["xcrun", "simctl", *args], text=True, timeout=timeout).strip()


def graphics_failure():
    # Only inspect the isolated runner's simulator GPU report. Keep fault
    # symbols and library names, never full process dumps or local paths.
    root = Path.home() / "Library/Logs/DiagnosticReports"
    for file in sorted(root.glob("*WebKit*GPU*.ips"), key=lambda f: f.stat().st_mtime, reverse=True)[:2]:
        try:
            data = json.loads(file.read_text().split("\n", 1)[1])
            print("Simulator GPU exception", data.get("exception"), data.get("termination"))
            images = data["usedImages"]
            for thread in data["threads"]:
                if thread.get("triggered"):
                    for frame in thread["frames"][:25]:
                        print(images[frame["imageIndex"]].get("name"), frame.get("symbol"), frame.get("imageOffset"))
        except (OSError, ValueError, KeyError, IndexError):
            print("No usable GPU fault symbols")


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
    probe = b"""<script>
    let sent=false, last='';
    // Cover the recovery resolution on iPad and the normal path on iPhone.
    if (/iPad/.test(navigator.userAgent)) {
      sessionStorage.setItem('fighters:'+new URL('./',location.href).href+'height:retry','low');
    }
    const logs=[];
    // Check the simulator's own renderer separately from the game canvas.
    // A successful clear alone doesn't establish that it can compile shaders.
    function graphicsProbe() {
      const c=document.createElement('canvas');
      c.width=c.height=4;
      const gl=c.getContext('webgl2',{antialias:false});
      if (!gl) return 'No WebGL 2';
      try {
        const p=gl.createProgram();
        for (const [type,body] of [
          [gl.VERTEX_SHADER,'void main(){gl_Position=vec4(0,0,0,1);gl_PointSize=4.;}'],
          [gl.FRAGMENT_SHADER,'precision mediump float;out vec4 color;void main(){color=vec4(0,1,0,1);}']
        ]) {
          const s=gl.createShader(type);
          gl.shaderSource(s,'#version 300 es\\n'+body);
          gl.compileShader(s);
          if (!gl.getShaderParameter(s,gl.COMPILE_STATUS)) return 'Shader failed '+gl.getShaderInfoLog(s);
          gl.attachShader(p,s);
        }
        gl.linkProgram(p);
        if (!gl.getProgramParameter(p,gl.LINK_STATUS)) return 'Link failed '+gl.getProgramInfoLog(p);
        gl.useProgram(p);
        // Use the same indexed, instanced draw entry point as the game.
        gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER,gl.createBuffer());
        gl.bufferData(gl.ELEMENT_ARRAY_BUFFER,new Uint32Array([0]),gl.STATIC_DRAW);
        gl.drawElementsInstanced(gl.POINTS,1,gl.UNSIGNED_INT,0,1);
        const rgba=new Uint8Array(4);
        gl.readPixels(2,2,1,1,gl.RGBA,gl.UNSIGNED_BYTE,rgba);
        return 'RGBA '+rgba.join(',')+' GL error '+gl.getError()+' lost '+gl.isContextLost()+
          ' renderer '+gl.getParameter(gl.RENDERER);
      } catch(e) {
        return String(e)+' lost '+gl.isContextLost();
      } finally {
        gl.getExtension('WEBGL_lose_context')?.loseContext();
      }
    }
    const graphics=graphicsProbe();
    let contextLoss='';
    // Only this loopback test page gets the timing probe. Keep a compact
    // trace of the final GPU operations if the simulator drops the context.
    const trace={shaders:0,programs:0,draws:0,slow:[],loss:null,firstDraws:[]};
    const proto=WebGL2RenderingContext.prototype;
    for(const key of ['compileShader','linkProgram','getShaderParameter','getProgramParameter',
        'drawElementsInstanced','drawArrays','texImage2D','texStorage2D','bufferData',
        'blitFramebuffer','getUniformBlockIndex','getUniformLocation','getShaderInfoLog',
        'getAttribLocation','getParameter','getBufferSubData','checkFramebufferStatus']) {
      const original=proto[key];
      proto[key]=function(...args) {
        if (key==='compileShader') trace.shaders++;
        if (key==='linkProgram') trace.programs++;
        if (key.startsWith('draw')) trace.draws++;
        const start=performance.now();
        const value=original.apply(this,args);
        // Time the first few completed draws on the simulator's software GPU.
        // A later getShaderParameter can otherwise be blamed for a backlog
        // of work that was actually submitted by the previous draw calls.
        if (key.startsWith('draw') && trace.draws<=32 && !this.isContextLost()) {
          if (/iPad/.test(navigator.userAgent) && trace.draws<=12) {
            this.readPixels(0,0,1,1,this.RGBA,this.UNSIGNED_BYTE,new Uint8Array(4));
          }
          trace.firstDraws.push([trace.draws,trace.programs,args[4],Math.round(performance.now()-start)]);
        }
        const elapsed=Math.round(performance.now()-start);
        if (elapsed>180) {
          trace.slow.push([key,trace.programs,trace.shaders,elapsed]);
          if(trace.slow.length>10) trace.slow.shift();
        }
        if (!trace.loss && this.isContextLost()) trace.loss=[key,trace.programs,trace.shaders,elapsed];
        return value;
      };
    }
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
          await new Promise(resolve=>setTimeout(resolve,2500));
          try{
            const canvas=document.getElementById('canvas');
            const image=await new Promise(resolve=>canvas.toBlob(resolve));
            if(image) await fetch('./__canvas',{method:'POST',body:image});
          }catch(e){record('Canvas capture failed', e)}
        }
        fetch('./__qa',{method:'POST',body:JSON.stringify({phase:document.body.dataset.phase,version:window.sdmsVersion,
          graphics,contextLoss,trace,logs,launch:document.getElementById('loader').innerText,ua:navigator.userAgent})});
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
            for i in range(18):
                done.wait(25)
                print("Safari", i, result, flush=True)
                if done.is_set():
                    time.sleep(2)
                # Avoid asking a busy simulator to composite a screen capture
                # during shader compilation. Keep the final screen either way.
                if not done.is_set() and i < 17:
                    continue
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
                graphics_failure()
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
