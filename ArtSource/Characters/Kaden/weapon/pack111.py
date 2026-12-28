"""Pack imagegen-painted Kaden frames, retaining full-body grip relationships.

Run: python -B ArtSource/Characters/Kaden/weapon/pack111.py from repo.
The generator owns all drawing. This script only extracts alpha silhouettes,
uniformly samples them, and packs the atlas; no articulated limb/weapon edits.
Source-space anchors below are reviewed against the saved 1254px sheets.
"""
from __future__ import annotations
import copy
import json
import sys
from pathlib import Path
import cv2
import numpy as np
from PIL import Image

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[3]
DEST = ROOT / "Source/Characters/Kaden/sprites"
sys.path.insert(0, str(ROOT / "Tools/art"))
from find_patches import find
import pack as legacy

PPU = 2.2
SCALE = 1.35
# floor pivot, belt knot, leading [grip, guard, tip], other [grip,guard,tip].
GROUND = [
 ((145,305),(137,164),((226,109),(236,92),(279,43)),((77,164),(62,182),(25,237))),
 ((430,300),(444,172),((566,102),(585,98),(658,98)),((370,182),(354,204),(321,230))),
 ((765,300),(757,172),((868,188),(880,200),(936,226)),((719,126),(734,111),(779,79))),
 ((1078,301),(1075,161),((1120,110),(1131,95),(1172,50)),((1038,133),(1052,116),(1093,77))),
 ((125,611),(130,473),((229,488),(244,500),(289,525)),((55,423),(72,410),(117,388))),
 ((433,613),(423,469),((537,396),(560,395),(623,388)),((354,495),(342,513),(318,555))),
 ((746,611),(745,469),((878,487),(890,503),(935,529)),((692,434),(708,421),(759,393))),
 ((1075,610),(1097,468),((1037,477),(1051,461),(1094,416)),((1159,462),(1147,449),(1095,413))),
 ((142,940),(136,756),((194,731),(209,717),(266,665)),((235,709),(222,698),(190,668))),
 ((437,925),(426,779),((529,690),(541,677),(586,643)),((472,762),(493,762),(566,755))),
 ((747,928),(744,801),((843,825),(854,837),(902,878)),((680,841),(665,852),(627,887))),
 ((1072,928),(1078,780),((1180,685),(1192,669),(1221,623)),((1038,763),(1052,750),(1116,724))),
 ((125,1237),(121,1090),((177,1025),(181,1005),(193,948)),((206,1110),(218,1122),(268,1149))),
 ((435,1233),(439,1113),((566,1130),(579,1142),(617,1180)),((345,1123),(332,1137),(295,1172))),
 ((773,1233),(757,1152),((877,1155),(904,1165),(971,1170)),((672,1129),(660,1142),(628,1174))),
 ((1083,1236),(1091,1115),((1180,1124),(1190,1138),(1230,1167)),((1007,1126),(1017,1141),(1048,1170))),
]
AIR = [
 ((206,307),(224,157),((276,88),(290,70),(327,14)),((137,166),(127,185),(92,234))),
 ((617,323),(617,173),((732,139),(750,138),(813,138)),((507,137),(487,136),(420,137))),
 ((1005,311),(996,161),((1111,184),(1126,194),(1186,235)),((922,100),(936,75),(975,8))),
 ((211,625),(211,475),((214,437),(228,417),(268,357)),((296,438),(296,416),(277,360))),
 ((604,640),(604,490),((723,441),(739,423),(793,359)),((787,439),(774,418),(719,359))),
 ((997,643),(997,493),((1098,390),(1113,376),(1174,336)),((1073,484),(1092,488),(1171,522))),
 ((197,940),(197,790),((305,735),(311,716),(335,660)),((108,742),(91,752),(39,775))),
 ((609,943),(609,793),((734,744),(741,722),(750,657)),((507,757),(486,759),(414,763))),
 ((1018,935),(1018,785),((1075,663),(1090,641),(1124,599)),((1101,692),(1118,672),(1154,618))),
 ((211,1258),(211,1108),((267,1087),(281,1106),(331,1149)),((138,1086),(125,1100),(71,1145))),
 ((597,1262),(597,1112),((692,1123),(706,1137),(760,1171)),((641,1133),(656,1146),(724,1189))),
 ((1000,1243),(1000,1093),((1121,1117),(1134,1136),(1183,1185)),((898,1114),(889,1131),(859,1187))),
]
MOTION = [
 ((210,304),(213,210),((297,172),(308,155),(348,114)),((147,222),(135,238),(90,278))),
 ((602,317),(602,167),((689,132),(701,114),(745,64)),((551,165),(539,181),(493,222))),
 ((1009,301),(1009,151),((1097,87),(1114,71),(1151,33)),((945,149),(930,169),(897,209))),
 ((208,609),(211,459),((284,411),(298,395),(333,352)),((148,455),(133,475),(102,515))),
 ((608,608),(608,458),((679,413),(693,393),(722,355)),((546,456),(532,471),(496,513))),
 ((1019,613),(1018,517),((1091,475),(1105,458),(1141,416)),((936,516),(923,531),(875,565))),
 ((201,924),(210,789),((297,730),(310,713),(347,674)),((138,786),(123,805),(80,842))),
 ((605,924),(608,782),((675,735),(685,714),(739,646)),((718,720),(700,706),(664,657))),
 ((1012,924),(1007,793),((1075,752),(1085,735),(1127,672)),((1105,752),(1094,735),(1061,676))),
 ((216,1236),(234,1126),((308,1053),(322,1037),(356,993)),((122,1108),(108,1122),(69,1164))),
 ((620,1250),(619,1100),((687,1074),(706,1073),(769,1073)),((541,1092),(529,1099),(474,1114))),
 ((1007,1243),(1003,1093),((1071,1031),(1084,1008),(1110,961)),((936,1097),(922,1112),(889,1137))),
]
CORRECTIONS = [
 ((213,500),(208,245),((171,130),(151,111),(81,50)),((331,273),(348,280),(422,344))),
 ((638,500),(671,252),((870,139),(901,139),(1014,138)),((588,245),(575,267),(518,346))),
 ((1186,500),(1198,247),((1317,263),(1343,276),(1442,323)),((1265,137),(1290,107),(1351,30))),
 ((211,1008),(213,788),((126,725),(147,697),(192,622)),((346,730),(333,702),(293,623))),
 ((620,1005),(663,763),((854,682),(894,677),(998,618)),((864,629),(895,630),(1000,671))),
 ((1148,1007),(1177,765),((1383,636),(1409,612),(1511,568)),((1362,715),(1394,716),(1498,742))),
]

# Seven slots: anticipation, contact, follow-through, settle, second contact,
# inter-stroke chamber, final anticipation. Shared paintings share atlas rects.
CLIPS = {
 "weapon_light1": ["g0","g1","g2","g3","g1","g0","g0"],
 "weapon_light2": ["g4","g5","g6","g3","g5","g4","g4"],
 "weapon_light3": ["g7","g8","g9","g3","g8","g7","g7"],
 "weapon_light_side": ["g0","g1","g6","g3","g5","g4","g0"],
 "weapon_light_up": ["g10","g11","g12","g3","g12","g10","g10"],
 "weapon_light_down": ["g13","g14","g15","g3","g14","g13","g13"],
 "weapon_heavy_side": ["g7","g8","g9","g3","g9","g7","g7"],
 "weapon_heavy_up": ["g10","g11","a8","m3","a8","g12","g10"],
 "weapon_heavy_down": ["g13","g14","g15","g3","g14","g13","g13"],
 "weapon_air_n": ["a0","a1","a2","m3","a1","a2","a0"],
 "weapon_air_f": ["a3","a4","a5","m3","a4","a3","a3"],
 "weapon_air_b": ["a6","a7","a6","m3","a7","a6","a6"],
 "weapon_air_u": ["a0","a8","a5","m3","a8","a0","a0"],
 "weapon_air_d": ["a9","a10","a11","m4","a10","a9","a9"],
 "armed_jump": ["m0","m1","m2","m3"],
 "armed_djump": ["m10","m2","m3","m11"],
 "armed_fall": ["m4","m11"],
 "armed_land": ["m5","m6"],
 "armed_crouch": ["m0"],
 "armed_block": ["m7","m8"],
 "armed_spotdodge": ["m9","m6"],
 "armed_airdodge": ["m10","m11"],
}


def regions(swords, transform):
    grips, lines, polygons = [], [], []
    for grip, guard, tip in swords:
        grip, guard, tip = map(lambda p: np.array(transform(p), dtype=float), (grip,guard,tip))
        direction = tip - guard
        direction /= max(np.linalg.norm(direction), 1)
        side = np.array([-direction[1], direction[0]])
        # Blade, guard and hilt material corridor, with room for guard quillons.
        # The skin baker still excludes all skin pixels inside these regions.
        pommel = grip - direction * 16
        poly = [pommel+side*12,pommel-side*12,guard-side*19,tip-side*4,
                tip+side*4,guard+side*19]
        grips.append(grip.round(1).tolist())
        lines.append([guard.round(1).tolist(),tip.round(1).tolist()])
        polygons.append(np.round(poly,1).tolist())
    return dict(weapon_grips=grips, weapon_lines=lines, weapon_regions=polygons,
                baked_weapon=True, weapon_style="dual_swords", blade_cm=49)


def extract(filename, cols, poses, prefix, rows=4, scale=SCALE):
    src = np.array(Image.open(HERE / filename).convert("RGBA"))
    _, labels, stats, centers = cv2.connectedComponentsWithStats((src[:,:,3] > 128).astype(np.uint8))
    ids = [i for i in range(1,len(stats)) if stats[i,4] > 15000]
    assert len(ids) == len(poses), (filename, len(ids))
    ids.sort(key=lambda i: (min(int(centers[i,1]/(src.shape[0]/rows)),rows-1), centers[i,0]))
    assert len(ids) == cols * rows
    for index, (component, pose) in enumerate(zip(ids, poses, strict=True)):
        x,y,w,h,_ = stats[component].tolist()
        assert x > 1 and y > 1 and x+w < src.shape[1]-1 and y+h < src.shape[0]-1, (filename,index,"clipped")
        left,top,right,bottom = max(0,x-5),max(0,y-5),min(src.shape[1],x+w+5),min(src.shape[0],y+h+5)
        crop = src[top:bottom,left:right].copy()
        connected = cv2.dilate((labels[top:bottom,left:right] == component).astype(np.uint8),np.ones((7,7),np.uint8))
        crop[:,:,3] *= connected
        crop[crop[:,:,3] <= 6] = 0  # transparent background speckle, not painted pixels
        img = Image.fromarray(crop).convert("RGBa").resize((round(crop.shape[1]*scale),round(crop.shape[0]*scale)),Image.Resampling.LANCZOS).convert("RGBA")
        sx,sy = img.width/crop.shape[1],img.height/crop.shape[0]
        def local(point): return [round((point[0]-left)*sx,1),round((point[1]-top)*sy,1)]
        floor,belt,lead,other = pose
        meta = dict(atlas=0,pivot=local(floor),belt=local(belt)+[0],back=prefix=="a" and index in (6,7),source_pose=f"{prefix}{index}")
        meta.update(regions([lead,other],local))
        # Detect clothing lettering with weapon material excluded, so a gold
        # crossguard is never misidentified as the gold back emblem.
        lettering = np.array(img)
        mask = np.zeros(lettering.shape[:2],np.uint8)
        for poly in meta["weapon_regions"]:
            cv2.fillPoly(mask,[np.round(poly).astype(np.int32)],1)
        lettering[mask>0,3] = 0
        meta["patches"] = [[round(float(v),1) for v in patch] for patch in find(lettering)]
        yield f"{prefix}{index}",img,meta


def main():
    # Regenerate the original draw/guard/run atlas using its checked-in source
    # and calibration. This preserves its original pivots, body scale and run.
    legacy.main()
    old = json.loads((DEST/"weapon.json").read_text())
    old_image = Image.open(DEST/"weapon.webp").convert("RGBA")
    frames = {}
    clips = {}
    pi = 0
    for name,seq in old["anims"].items():
        clips[name] = []
        for i,f in enumerate(seq):
            x,y,w,h = f["rect"]
            meta = copy.deepcopy(f)
            meta["patches"] = [[round(v-o,1) for v,o in zip(p,(x,y,0,0,0,0))] for p in f.get("patches",[])]
            pose = legacy.POSES[pi]
            scale = .85 if name=="armed_run" else .661
            offset = np.array(f["pivot"])-np.array(pose[1])*scale
            swords = []
            for pommel,guard,tip in (pose[4],pose[3]):
                pommel,guard,tip = map(lambda p:np.array(p,dtype=float),(pommel,guard,tip))
                direction=(tip-guard)/np.linalg.norm(tip-guard)
                hilt=float((guard-pommel)@direction)
                shift=((legacy.TOTAL_CM-legacy.BLADE_CM)*PPU/scale-hilt)/2
                grip=(pommel+guard)/2
                guard=guard+direction*shift
                tip=guard+direction*legacy.BLADE_CM*PPU/scale
                swords.append((grip,guard,tip))
            meta.update(regions(swords,lambda p:np.array(p)*scale+offset))
            key=f"legacy_{name}{i}"
            meta["source_pose"]=key
            frames[key]=(old_image.crop((x,y,x+w,y+h)),meta)
            clips[name].append(key)
            pi+=1
    old_image.close()
    for filename,cols,poses,prefix in [("attacks111.png",4,GROUND,"g"),("air111.png",3,AIR,"a"),("motion111.png",3,MOTION,"m")]:
        for key,img,meta in extract(filename,cols,poses,prefix):
            frames[key]=(img,meta)
    # Contact-sheet review: repaint, rather than mirror, the opposite-hand
    # sequence and the long forward extension of the crossed finisher.
    for index,(_,img,meta) in enumerate(extract("corrections111.png",3,CORRECTIONS,"c",rows=2,scale=.81)):
        key=f"g{index+4}"
        meta["source_pose"]=key
        meta["source_sheet"]="corrections111.png"
        frames[key]=(img,meta)
    clips.update(CLIPS)
    # Power-of-two width, transparent padding prevents neighboring mip bleed.
    atlas=Image.new("RGBA",(4096,4096))
    packed={}
    x=y=4
    row=0
    for key,(img,meta) in frames.items():
        if x+img.width+4>atlas.width:
            x,y,row=4,y+row+8,0
        assert y+img.height+4<=atlas.height
        atlas.paste(img,(x,y))
        f=copy.deepcopy(meta)
        f["rect"]=[x,y,img.width,img.height]
        f["patches"]=[[round(v+o,1) for v,o in zip(p,(x,y,0,0,0,0))] for p in f.get("patches",[])]
        packed[key]=f
        x+=img.width+8
        row=max(row,img.height)
    atlas=atlas.crop((0,0,4096,y+row+4))
    atlas.save(DEST/"weapon.webp",lossless=True,exact=True,method=6)
    output=dict(schema=1,px_per_unit=PPU,authored_cm=186,blade_cm=49,
                art_revision="111-integrated-dual-swords",unique_frames=len(frames),
                anims={name:[packed[key] for key in keys] for name,keys in clips.items()})
    (DEST/"weapon.json").write_text(json.dumps(output,separators=(",",":"))+"\n",encoding="utf-8")
    report=dict(atlas=list(atlas.size),unique_frames=len(frames),clips={name:len(keys) for name,keys in clips.items()},source_sheets=["attacks111.png","air111.png","motion111.png","corrections111.png"],blade_cm=49,px_per_unit=PPU)
    (HERE/"validation111.json").write_text(json.dumps(report,indent=2)+"\n",encoding="utf-8")
    print(json.dumps(report,indent=2))


if __name__=="__main__":
    main()
