#!/usr/bin/env python3
"""Assemble a static Pages site from a Godot Web export and the project's art."""
import argparse
from hashlib import sha256
from io import BytesIO
import json
from pathlib import Path
import re
from shutil import copyfile

from PIL import Image

HERE = Path(__file__).resolve().parent
ASSETS = HERE.parents[1] / "Source" / "Assets"
CHUNK = 8 * 1024 * 1024
FILES = ("game.js", "game.audio.worklet.js", "game.audio.position.worklet.js",
         "game.wasm", "game.pck")

# Godot's generic canvas shader includes LCD and distance-field font
# sampling in every textured pixel, including the full-screen backgrounds.
# All the fonts in this pack use grayscale coverage. Leave the flags intact
# if a future font needs the other paths.
def grayscale_fonts():
    imports = list((ASSETS / "Fonts").glob("*.ttf.import"))
    return bool(imports) and all(
        "multichannel_signed_distance_field=false" in text and "antialiasing=1" in text
        for text in (p.read_text("utf8") for p in imports))


def compact(obj):
    return json.dumps(obj, separators=(",", ":"))


def canvas_stream(js):
    # Keep this adapter atomic and specific to the 4.7.2 Web template. A
    # template change must never pair a replacement draw with an old shader.
    hooks = {
        b"GLctx.attachShader(GL.programs[program],GL.shaders[shader])":
            b"if(GL.shaders[shader].sdmsStream)GL.programs[program].sdmsStream=true;",
        b"GLctx.bindVertexArray(GL.vaos[vao])":
            b"GLctx.sdmsVao=GL.vaos[vao]||GLctx;",
        b"GLctx.bindBuffer(target,GL.buffers[buffer])":
            b"if(target===34962)GLctx.sdmsArray=GL.buffers[buffer];"
            b"if(target===35345)GLctx.sdmsUniform=GL.buffers[buffer];",
        b"GLctx.bindBufferBase(target,index,GL.buffers[buffer])":
            b"if(target===35345)GLctx.sdmsUniform=GL.buffers[buffer];",
        b"GLctx.bindBufferRange(target,index,GL.buffers[buffer],offset,ptrsize)":
            b"if(target===35345)GLctx.sdmsUniform=GL.buffers[buffer];",
        b"GLctx.vertexAttribPointer(index,size,type,!!normalized,stride,ptr)":
            b"if(index===8&&stride===128){const v=GLctx.sdmsVao||GLctx;"
            b"v.sdmsBuffer=GLctx.sdmsArray;v.sdmsOffset=ptr;}",
        b"GLctx.drawElementsInstanced(mode,count,type,indices,primcount)":
            (HERE / "sprite_stream.js").read_bytes(),
    }
    marker = b"GLctx.shaderSource(GL.shaders[shader],source)"
    if any(js.count(k) != 1 for k in [marker, *hooks]):
        return js
    for call, before in hooks.items():
        js = js.replace(call, before + call)
    return js.replace(marker, (
        br'if(!globalThis.fightersCanvas2D&&source.includes("uniform CanvasStream {")){'
        br'GL.shaders[shader].sdmsStream=true;source=source.replace("#version 300 es","#version 300 es\n#define CANVAS_STREAM");}'
    ) + marker)


def split(src, parts):
    chunks = []
    if src.name == "game.js":
        # Godot 4.7.2 release glue writes a second full copy into MEMFS. Our
        # launcher hands over an exact, immutable ArrayBuffer for this file
        # only. Let MEMFS own that buffer to limit peak RAM on mobile Safari.
        js = src.read_bytes()
        write = b"FS.writeFile(path,new Uint8Array(buffer))"
        if js.count(write) == 1 and b"if(canOwn)" in js:
            js = js.replace(write, b'FS.writeFile(path,new Uint8Array(buffer),{canOwn:path==="game.pck"})')
        # The single-threaded export already presents on the main canvas.
        # Keep its pixels across callbacks without allocating Emscripten's
        # second color/depth buffer or blitting it onto itself on WebKit.
        offscreen = b"contextAttributes.renderViaOffscreenBackBuffer=true"
        if js.count(offscreen) == 1 and b"contextAttributes.explicitSwapControl&&!" in js:
            js = js.replace(offscreen, b"contextAttributes.preserveDrawingBuffer=true")
        # This game is entirely 2D. Godot 4.7.2 still synchronously compiles
        # two expensive default spatial lighting programs during startup.
        # Use Godot's unshaded variant for those passes only, keeping canvas
        # shaders intact and avoiding a long GPU stall on mobile WebKit.
        hook = b"GLctx.shaderSource(GL.shaders[shader],source)"
        if js.count(hook) == 1:
            js = js.replace(hook, br'if(source.includes("#define MAX_FORWARD_LIGHTS ")&&source.includes("#define USE_RADIANCE_MAP")&&source.includes("#define BASE_PASS"))source=source.replace("#define BASE_PASS","#define BASE_PASS\n#define MODE_UNSHADED");' + hook)
        if js.count(hook) == 1 and grayscale_fonts():
            # Only the stock rectangle variant. Leave custom materials,
            # particles, meshes, primitives and lit passes to the engine.
            vert, frag = [compact((HERE / name).read_text("utf8")).encode()
                          for name in ("sprite.vert", "sprite.frag")]
            js = js.replace(hook, (
                br'if(source.startsWith("#version 300 es\n#define DISABLE_LIGHTING\n\n#define MAX_GLOBAL_SHADER_UNIFORMS ")'
                b'&&source.includes("INSTANCE_FLAGS_TRANSPOSE_RECT")){'
                b'if(source.includes("in highp vec4 attrib_A;"))source=' + vert +
                b';else if(source.includes("out vec4 frag_color;"))source=' + frag + b';}'
            ) + hook)
            js = canvas_stream(js)
        if b"GodotAudio.ctx=ctx;" in js:
            # Keep the adapters with the verified runtime. A previously
            # installed launcher can still be active during an update.
            if js.count(b"GodotAudio.ctx=ctx;") != 1:
                raise ValueError("Review the Godot Web Audio hook")
            js = js.replace(b"GodotAudio.ctx=ctx;", b"GodotAudio.ctx=ctx;window.sdmsAudioReady(ctx);")
            js = (HERE / "canvas2d.js").read_bytes() + b"\n" + (HERE / "audio.js").read_bytes() + b"\n" + js
        elif b"GodotAudio" in js:
            raise ValueError("Missing Godot Web Audio hook")
        stream = BytesIO(js)
    else:
        stream = src.open("rb")
    with stream:
        while data := stream.read(CHUNK):
            digest = sha256(data).hexdigest()
            path = parts / f"{digest}.bin"
            if not path.exists():
                path.write_bytes(data)
            chunks.append(dict(sha256=digest, bytes=len(data)))
    return dict(name=src.name, bytes=sum(part["bytes"] for part in chunks), parts=chunks)


def write_shell(site, version, size):
    for name in ("app.js", "updates.js", "canvas2d.js", "style.css", "manifest.webmanifest"):
        copyfile(HERE / name, site / name)
    for name in ("Anton-Regular.ttf", "OFL-Anton.txt", "Barlow-Medium.ttf", "OFL-Barlow.txt"):
        copyfile(ASSETS / "Fonts" / name, site / name)
    for name in ("title_bg.webp", "brush_line.webp"):
        copyfile(ASSETS / "UI" / name, site / name)
    logo = Image.open(ASSETS / "Branding" / "logo_official.png").convert("RGBA")
    for width in (180, 192, 512):
        icon = Image.new("RGB", (width, width), "#0b0809")
        mark = logo.resize((width, width), Image.Resampling.LANCZOS)
        icon.paste(mark, mask=mark)
        icon.save(site / f"icon-{width}.png")
    html = (HERE / "index.html").read_text("utf8")
    html = html.replace("@VERSION@", version).replace("@SIZE@", str(max(1, round(size / 1e6))))
    (site / "index.html").write_text(html, encoding="utf8", newline="\n")
    # A browser installs a new worker only if the script changes. Hash the complete
    # offline shell, independently of the downloadable content manifest.
    shell = {p.name: sha256(p.read_bytes()).hexdigest() for p in sorted(site.iterdir()) if p.is_file()}
    revision = sha256(compact(shell).encode()).hexdigest()
    worker = (HERE / "sw.js").read_text("utf8")
    worker = worker.replace("@REVISION@", revision).replace("/*@SHELL@*/null", compact(shell))
    (site / "sw.js").write_text(worker, encoding="utf8", newline="\n")


def package(raw, site, version):
    if not re.fullmatch(r"(?:0|[1-9][0-9]{0,5})(?:\.(?:0|[1-9][0-9]{0,5})){2}", version):
        raise ValueError("Expected a major.minor.patch version")
    if site.exists() and any(site.iterdir()):
        raise ValueError("Choose a new or empty output directory")
    for name in FILES:
        if not (raw / name).stat().st_size:
            raise ValueError(f"Empty Web export file {name}")
    if (raw / "game.worker.js").exists() or (raw / "game.service.worker.js").exists():
        raise ValueError("Disable threads and Godot PWA support, then export to a clean directory")
    site.mkdir(parents=True, exist_ok=True)
    parts = site / "parts"
    parts.mkdir()
    files = [split(raw / name, parts) for name in FILES]
    build = sha256(compact([version, files]).encode()).hexdigest()
    total = sum(file["bytes"] for file in files)
    manifest = dict(schema=1, version=version, build=build, bytes=total, files=files)
    write_shell(site, version, total)
    (site / "version.json").write_text(compact(manifest) + "\n", encoding="utf8", newline="\n")
    (site / ".nojekyll").touch()
    size = sum(p.stat().st_size for p in site.rglob("*") if p.is_file())
    print(f"FIGHTERS {version}  {build}  {total:,} game bytes  {size:,} site bytes")
    if size >= 1_000_000_000:
        raise ValueError("Site exceeds the 1 GB Pages target")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--export", dest="raw", required=True, type=Path)
    parser.add_argument("--output", dest="site", required=True, type=Path)
    parser.add_argument("--version", required=True)
    package(**vars(parser.parse_args()))
