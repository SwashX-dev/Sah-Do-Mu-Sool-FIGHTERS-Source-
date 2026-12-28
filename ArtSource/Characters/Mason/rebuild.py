"""Rebuild Mason from retained original paintings with the shared sprite pipeline.

Run from any working directory: python ArtSource/Characters/Mason/rebuild.py
Only this fighter's output is changed. Requires the project's Pillow/NumPy/OpenCV.
The external likeness photograph is neither required for rebuild nor packaged.
"""
from pathlib import Path
import hashlib
import json
import subprocess
import sys
import math
import numpy as np
from PIL import Image, ImageDraw

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
OUT = ROOT / "Source/Characters/Mason"
sys.path.insert(0, str(ROOT / "Tools/art"))
import build_sprites as builder

def read(path):
    return json.loads(path.read_text(encoding="utf-8"))

def write(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")

def sources():
    spec = read(HERE / "generation.json")
    anchors = read(HERE / "anchors.json")
    for sheet in spec["sheets"]:
        name = sheet["name"]
        path = HERE / (name + ".png")
        if not path.exists():
            raise FileNotFoundError(path)
        rgba = builder.key(Image.open(path), "green")
        cells = builder.split(rgba, sheet["cols"], sheet["rows"])
        scale = 150 * builder.STANCE * builder.PPU / (cells[0][1][3] - cells[0][1][1])
        for k, key in enumerate(sheet["cells"]):
            if key in ("calib", "-", ""):
                continue
            pixels, bounds, origin, dims = cells[k]
            if bounds is None:
                raise ValueError(f"Missing painted figure {name} cell {k}: {key}")
            yield name, key, k, pixels, bounds, origin, dims, scale, anchors.get(name, {}).get(str(k), {})

def prepare_anchors():
    overrides = {}
    for name,key,k,pixels,b,origin,dims,scale,a in sources():
        h,w = pixels.shape[:2]
        sx,sy = w/1774,h/887
        o = {"sheet": name}
        if "belt" in a:
            bx,by,ang = a["belt"]
            o["belt"] = [bx*sx-origin[0],by*sy-origin[1],ang]
        if "pivot" in a:
            px,py = a["pivot"]
            o["pivot"] = [px*sx-origin[0],py*sy-origin[1]]
        if "scale" in a:
            o["scale"] = a["scale"]
        if a.get("back"):
            o["back"] = True
        overrides[key] = o
    write(HERE / "overrides_anchors.json", overrides)

def attach_grips():
    path = OUT / "sprites/sprites.json"
    manifest = read(path)
    for name,key,k,pixels,b,origin,dims,scale,a in sources():
        if "grips" not in a:
            continue
        h,w = pixels.shape[:2]
        sx,sy = w/1774,h/887
        x0,y0 = max(0,b[0]-2),max(0,b[1]-2)
        sc = scale*a.get("scale",1)
        anim,index = key.split("/")
        f = manifest["anims"][anim][int(index)]
        f["weapon_grips"] = [[round((x*sx-x0)*sc,1),round((y*sy-y0)*sc,1)] for x,y in a["grips"]]
    manifest["reference_height_cm"] = 150
    manifest["reference_height_px"] = 150*builder.PPU
    manifest["stance_ratio"] = builder.STANCE
    write(path,manifest)

def portraits():
    sizes = {"icon":(256,256), "bust":(512,512), "select":(1086,1448)}
    for name,size in sizes.items():
        path = HERE / "portraits" / (name+".png")
        if not path.exists():
            raise FileNotFoundError(path)
        source = Image.open(path).convert("RGBA")
        if source.getextrema()[3][0] != 0:
            raise ValueError(f"Portrait lacks transparency: {path}")
        source.thumbnail(size,Image.Resampling.LANCZOS)
        canvas = Image.new("RGBA",size)
        canvas.alpha_composite(source,((size[0]-source.width)//2,(size[1]-source.height)//2))
        canvas.save(OUT/"portraits"/(name+".webp"),quality=96,method=6)
    Image.open(HERE/"model.png").convert("RGBA").save(OUT/"portraits/full.webp",quality=96,method=6)

def validate():
    cat=read(ROOT/"Source/Animations/catalog.json")
    cat.pop("_doc",None)
    manifest=read(OUT/"sprites/sprites.json")
    assert set(manifest["anims"])==set(cat), "Required clip list mismatch"
    images={int(p.stem.split("_")[-1]):Image.open(p).convert("RGBA") for p in (OUT/"sprites").glob("atlas_*.webp")}
    hashes=set()
    count=0
    grips=0
    for an,clip in cat.items():
        frames=manifest["anims"][an]
        assert len(frames)==clip["frames"], (an,"frame count")
        for index,f in enumerate(frames):
            x,y,w,h=f["rect"]
            im=images[f["atlas"]]
            assert w>0 and h>0 and 0<=x<x+w<=im.width and 0<=y<y+h<=im.height,(an,index,"rect")
            sprite=im.crop((x,y,x+w,y+h))
            assert sprite.getbbox(),(an,index,"empty")
            digest=hashlib.sha256(sprite.tobytes()).hexdigest()
            assert digest not in hashes,(an,index,"duplicate image")
            hashes.add(digest)
            for p in [f["pivot"], f["belt"][:2], *f.get("weapon_grips",[])]:
                assert all(math.isfinite(v) for v in p),(an,index,"invalid anchor")
            if f.get("weapon_grips"):
                assert len(f["weapon_grips"])==2,(an,index,"grip count")
                grips+=1
            count+=1
    assert count==153
    for n in ("select","bust","icon","full"):
        im=Image.open(OUT/"portraits"/(n+".webp"))
        assert im.mode=="RGBA" and im.getextrema()[3][0]==0,n
    report={"character":"Mason","clips":len(cat),"frames":count,"unique_frame_images":len(hashes),
            "frames_with_weapon_grips":grips,"atlas_count":len(images),"px_per_unit":manifest["px_per_unit"],
            "height_cm":150,"portraits":["select","bust","icon","full"],"in_engine_tested":False}
    write(HERE/"validation.json",report)
    print(json.dumps(report,indent=2))

if __name__=="__main__":
    prepare_anchors()
    subprocess.run([sys.executable,str(ROOT/"Tools/art/build_sprites.py"),"Mason"],cwd=ROOT,check=True)
    attach_grips()
    portraits()
    subprocess.run([sys.executable,str(HERE/"weapon/pack.py")],cwd=ROOT,check=True)
    validate()

