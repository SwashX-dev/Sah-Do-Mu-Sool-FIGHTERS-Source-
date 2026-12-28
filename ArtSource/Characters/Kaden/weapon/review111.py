"""Review packed pixels/anchors without starting Godot or touching game data."""
from pathlib import Path
import json
from PIL import Image,ImageDraw

HERE=Path(__file__).resolve().parent
DEST=HERE.parents[3]/"Source/Characters/Kaden/sprites"
data=json.loads((DEST/"weapon.json").read_text())
atlas=Image.open(DEST/"weapon.webp").convert("RGBA")
unique={f["source_pose"]:f for seq in data["anims"].values() for f in seq}
for key,f in unique.items():
    x,y,w,h=f["rect"]
    assert x>=0 and y>=0 and x+w<=atlas.width and y+h<=atlas.height,key
    assert len(f["weapon_grips"])==len(f["weapon_lines"])==len(f["weapon_regions"])==2,key
    for grip in f["weapon_grips"]:
        assert -5<=grip[0]<=w+5 and -5<=grip[1]<=h+5,(key,grip)
    crop=atlas.crop((x,y,x+w,y+h))
    bbox=crop.getchannel("A").getbbox()
    assert bbox and bbox[0]>0 and bbox[1]>0 and bbox[2]<w and bbox[3]<h,(key,"alpha clipped",bbox)
for key,f in unique.items():
    x,y,w,h=f["rect"]
    for other,g in unique.items():
        if key>=other: continue
        a,b,c,d=g["rect"]
        assert x+w<=a or a+c<=x or y+h<=b or b+d<=y,(key,other,"overlap")
samples=[("legacy_armed0","Guard"),("g1","Lead contact"),("g5","Opposite contact"),("g8","Crossed contact"),
         ("a4","Flying crosscut"),("a10","Descending contact"),("m5","Landing compression"),("m7","Cross guard")]
sheet=Image.new("RGB",(1400,720),(37,43,53))
draw=ImageDraw.Draw(sheet)
for i,(key,label) in enumerate(samples):
    f=unique[key]
    x,y,w,h=f["rect"]
    im=atlas.crop((x,y,x+w,y+h))
    im=im.resize((round(w*.7),round(h*.7)),Image.Resampling.LANCZOS)
    left=(i%4)*350
    top=(i//4)*360
    draw.line((left+12,top+324,left+338,top+324),fill=(78,89,105),width=1)
    sheet.paste(im,(round(left+155-f["pivot"][0]*.7),round(top+324-f["pivot"][1]*.7)),im)
    draw.text((left+15,top+10),label,fill=(237,239,245))
sheet.save(HERE/"review111.png")
print(f"PASS: {len(unique)} unique rects; alpha padding, two grips/blades, bounds and no atlas overlap")
