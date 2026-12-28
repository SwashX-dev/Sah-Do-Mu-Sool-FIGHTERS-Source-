"""Pose-tailored costumes. Offline only; never starts Godot or accesses player data.

python Tools/art/bake_outfits.py --characters Kyle Isaiah --model PATH/pose_landmarker_full.task
python Tools/art/bake_outfits.py --all                 # reproduce from committed fitted landmarks
python Tools/art/bake_outfits.py --all --check         # completeness / source freshness

The original atlas is immutable. Anatomical landmarks and optional artist polygons
are saved in ArtSource/Outfits/rigs. Each output has the exact original atlas layout,
so belt anchors, hand sockets, text rectangles and weapon occlusion remain valid.
No runtime pose model, Python dependency, generated geometry or per-pixel work.
"""
from __future__ import annotations
import argparse
import hashlib
import json
import math
from pathlib import Path
import sys
import numpy as np
import cv2
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
ART = ROOT / 'ArtSource/Outfits'
OUT = ROOT / 'Source/Assets/Outfits'
VERSION = 6
OUTFITS = ('classic', 'tank', 'hoodie', 'sleeveless', 'white', 'red', 'midnight', 'dragon', 'tee', 'elite')
PREVIEW = ('idle', 'run', 'light1', 'air_u', 'heavy_down', 'armed', 'victory')
HEIGHTS = {'kyle': 170, 'kaden': 186, 'gavin': 175, 'isaiah': 165, 'logan': 168, 'noel': 170,
           'nolan': 152, 'mason': 150, 'owen': 175, 'jonathan': 195}


def digest(data):
    return hashlib.sha256(data).hexdigest()


def write_json(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, separators=(',', ':')) + '\n', encoding='utf-8')


def mask_poly(shape, points):
    out = np.zeros(shape, np.uint8)
    cv2.fillPoly(out, [np.rint(points).astype(np.int32)], 255, lineType=cv2.LINE_AA)
    return out.astype(np.float32) / 255


class PoseFitter:
    def __init__(self, model):
        self.detector = None
        if model:
            import mediapipe as mp
            self.mp = mp
            opts = mp.tasks.vision.PoseLandmarkerOptions(
                base_options=mp.tasks.BaseOptions(model_asset_path=str(model)),
                min_pose_detection_confidence=.2, min_pose_presence_confidence=.2)
            self.detector = mp.tasks.vision.PoseLandmarker.create_from_options(opts)

    def fit(self, rgba, frame, cm, ppu):
        h, w = rgba.shape[:2]
        if self.detector:
            # Padding avoids losing raised fists or soles on tightly packed cells.
            flat = Image.new('RGB', (w+80, h+80), (214, 216, 220))
            crop = Image.fromarray(rgba)
            flat.paste(crop, (40, 40), crop)
            for rotation in (0, 90, 270, 180):
                im = flat.rotate(rotation, expand=True)
                result = self.detector.detect(self.mp.Image(image_format=self.mp.ImageFormat.SRGB, data=np.array(im)))
                if not result.pose_landmarks:
                    continue
                pts=[]
                for lm in result.pose_landmarks[0]:
                    x, y = lm.x*im.width, lm.y*im.height
                    if rotation == 90: x, y = flat.width-y, x
                    elif rotation == 270: x, y = y, flat.height-x
                    elif rotation == 180: x, y = flat.width-x, flat.height-y
                    pts.append([round(x-40, 2), round(y-40, 2), round(lm.visibility, 3)])
                return {'landmarks': pts, 'method': 'mediapipe-full', 'rotation': rotation}
        # Deterministic contour fit for completely occluded/tucked poses. The
        # manifest flags it for inspection; explicit artist points override it.
        b = np.array(frame['belt'][:2], float)
        a = math.radians(float(frame['belt'][2] if len(frame['belt']) > 2 else 0))
        right = np.array([math.cos(a), math.sin(a)])
        up = np.array([right[1], -right[0]])
        unit = cm*ppu
        sc = b + up*unit*.23
        hc = b - up*unit*.06
        p = np.zeros((33, 3)); p[:, :2] = sc; p[:, 2] = .1
        p[0,:2] = sc + up*unit*.12
        for s, e, wr, hip, sign in [(11,13,15,23,-1),(12,14,16,24,1)]:
            p[s,:2] = sc + right*unit*.075*sign
            p[e,:2] = sc + right*unit*.13*sign - up*unit*.11
            p[wr,:2] = sc + right*unit*.10*sign + up*unit*.015
            p[hip,:2] = hc + right*unit*.06*sign
        return {'landmarks': p.tolist(), 'method': 'contour-fallback', 'needs_review': True}


def source_sets(directory):
    for filename, prefix in [('sprites.json', 'atlas'), ('weapon.json', 'weapon')]:
        file = directory/filename
        if not file.exists(): continue
        data = json.loads(file.read_text(encoding='utf-8'))
        grouped = {}
        for anim, frames in data['anims'].items():
            for index, frame in enumerate(frames):
                sheet = 'weapon.webp' if prefix == 'weapon' else f'atlas_{frame.get("atlas", 0)}.webp'
                grouped.setdefault(sheet, []).append((anim, index, frame))
        for sheet, frames in grouped.items():
            path = directory/sheet
            if path.exists(): yield path, frames, float(data.get('px_per_unit', 2.2))


S = 2                       # the sleeve cut is drawn at twice the size
LUM=np.array([.299,.587,.114],np.float32)
def ell(r): return cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(2*r+1,2*r+1))
def ek(k): return ell(max(1,round(k*S/3)))
def segd(P,a,b):
    """Distance to a bone and the place along it."""
    x,y=P[...,0]-float(a[0]),P[...,1]-float(a[1]); vx,vy=float(b[0]-a[0]),float(b[1]-a[1]); t=np.clip((x*vx+y*vy)*(1/max(vx*vx+vy*vy,1e-3)),0,1); x-=t*vx; y-=t*vy; return np.sqrt(x*x+y*y),t
def bright_cores(mask, lum):
    """Lettering is the whitest thing on the back; a highlight on a fold is not."""
    if mask.sum() < 60: return np.zeros(mask.shape, bool)
    level = float(np.percentile(lum[mask], 97))*.90; n, lab, st, _ = cv2.connectedComponentsWithStats(mask.astype(np.uint8)); share = np.bincount(lab[mask & (lum > level)], minlength=n)/np.maximum(st[:, 4], 1); share[0] = 0; return (share > .16)[lab]
def skinmask(q):
    r,g,b,a=[q[...,i].astype(np.float32) for i in range(4)]
    return (a>128)&(r>g*1.10)&(g>b*1.08)&(r>95)&(g>50)&(r<g*1.95)
def torso(shape,L,B,alpha,unit,skip,belt):
    """Body under the sleeves: shoulders to the belt, belt width measured in the picture."""
    h,w=shape; sc=(L[11]+L[12])/2; down=B-sc; n=np.linalg.norm(down)
    if n<unit*.08: down=(L[23]+L[24])/2-sc; n=max(np.linalg.norm(down),1)
    down=down/n; side=np.array([down[1],-down[0]]); hw=[]
    for sg in (-1,1):
        o=np.arange(0,unit*.12,1.); X=np.rint(B[0]+side[0]*sg*o).astype(int); Y=np.rint(B[1]+side[1]*sg*o).astype(int); ok=(X>=0)&(X<w)&(Y>=0)&(Y<h)
        k=np.zeros(len(o),bool); k[ok]=(alpha[Y[ok],X[ok]]>128)&~skip[Y[ok],X[ok]]; m=np.flatnonzero(~k[3:]); hw.append(float(np.clip((m[0]+3) if len(m) else len(o),unit*.045,unit*.088)))
    s=sorted([L[11],L[12]],key=lambda p:float((p-sc)@side)); a,b=[float((p-sc)@side) for p in s]; a,b=min(a,-unit*.05),max(b,unit*.05)
    T=np.zeros((h,w),np.uint8); poly=[sc+side*a*.96,sc+side*b*.96,sc+side*b*.98+down*n*.45,B+side*hw[1],B-side*hw[0],sc+side*a*.98+down*n*.45]
    cv2.fillPoly(T,[np.rint(poly).astype(np.int32)],1); cv2.fillPoly(T,[np.rint([B+side*hw[1],B+side*hw[1]*1.12+down*unit*.11,B-side*hw[0]*1.12+down*unit*.11,B-side*hw[0]]).astype(np.int32)],1)
    rot=math.radians(float(belt[2]) if len(belt)>2 else 0); bs=np.array([math.cos(rot),math.sin(rot)]); bd=np.array([-bs[1],bs[0]]); yy,xx=np.mgrid[:h,:w]; dx,dy=xx-B[0],yy-B[1]
    band=(np.abs(dx*bd[0]+dy*bd[1])<unit*.034)&(dx*bs[0]+dy*bs[1]<hw[1]+2)&(dx*bs[0]+dy*bs[1]>-hw[0]-2)
    return T>0,band
def cut(crop,lm,belt,cm,ppu=2.2,tc=.50,head_r=.062,long_sleeve=False,keep=None,body=(),front=(),leave=(),printed=False):
    """-> new crop, mask of drawn skin, list of notes per arm (first letter: k ok, h hidden, x problem)"""
    h,w=crop.shape[:2]; unit=cm*ppu; L=np.asarray(lm,np.float32)[:,:2]; B=np.array(belt[:2],np.float32)
    yy,xx=np.mgrid[:h,:w].astype(np.float32); G=np.stack([xx,yy],-1)
    skin1=skinmask(crop); sc=(L[11]+L[12])/2; down=(B-sc)/max(np.linalg.norm(B-sc),1); headc=L[0]-down*unit*.022
    head1=np.linalg.norm(G-headc,axis=-1)<unit*head_r
    T1,band1=torso((h,w),L,B,crop[...,3],unit,skin1,belt)
    for poly in body: T1|=mask_poly((h,w),poly)>.5      # drawn by hand where an arm hides the back
    ahead=np.zeros((h,w),bool)
    for poly in front: ahead|=mask_poly((h,w),poly)>.5   # a leg or the head in front of the arm
    leg1=np.full((h,w),1e9,np.float32)
    for a,b in ((23,25),(24,26),(25,27),(26,28)): leg1=np.minimum(leg1,segd(G,L[a],L[b])[0])
    px=crop[skin1&(cv2.erode(skin1.astype(np.uint8),ell(1))>0)&(leg1>unit*.05)][:,:3].astype(np.float32); notes=[]; exposed=np.zeros((h,w),np.float32); hems=np.zeros((h,w),np.float32); res=crop.copy()
    if len(px)<60: return crop,exposed,hems,['x nocolour']
    lu=px@LUM; pc=np.percentile(lu,[8,22,45,80,90]); base=np.median(px[(lu>=pc[2])&(lu<=pc[3])],0); hi=np.median(px[lu>=pc[4]],0); shd=np.median(px[(lu>=pc[0])&(lu<=pc[1])],0)
    for s,e,wr in ((11,13,15),(12,14,16)):
        if s in leave: notes.append('h'); continue
        r0=unit*.032; sh,el,ha=L[s],L[e],L[wr]; path=[]
        for a,b,part in ((sh,el,0),(el,ha,1)):
            v=b-a; ln=float(np.linalg.norm(v))
            if ln<1: continue
            v=v/ln; nr=np.array([-v[1],v[0]])
            for t in np.arange(ln*.45 if part==0 else 0,ln*(1. if part==0 else 1.6 if long_sleeve else .97),1.): path.append((a+v*t,v,nr,part,t))
        cs=[]
        for c,v,nr,part,t in path:
            o=np.arange(-1.7*r0,1.7*r0,.5); X=np.rint(c[0]+nr[0]*o).astype(int); Y=np.rint(c[1]+nr[1]*o).astype(int); ok=(X>=0)&(X<w)&(Y>=0)&(Y<h); k=np.zeros(len(o),int); k[ok]=(skin1[Y[ok],X[ok]]&~head1[Y[ok],X[ok]])
            ed=np.flatnonzero(np.diff(np.r_[0,k,0])); runs=[(ed[i],ed[i+1]) for i in range(0,len(ed),2) if ed[i+1]-ed[i]>r0*.9]
            best=min(runs,key=lambda z:abs((z[0]+z[1])/2-len(o)/2)) if runs else None
            cs.append(None if best is None or abs((best[0]+best[1])/2-len(o)/2)*.5>r0*1.1 else ((o[best[0]]+o[best[1]-1])/2,(best[1]-best[0])*.25))
        nu=sum(q[3]==0 for q in path); tail=cs[max(0,nu-int(r0*.8)):nu+2]
        start=0 if tail and sum(bool(q) for q in tail)>len(tail)*.8 else nu
        i0=next((i for i in range(start,len(cs)-5) if all(cs[i:i+5])),None)
        if start==0 and nu>6:
            i0=nu-1
            while i0>0 and (cs[i0-1] or (i0>2 and cs[i0-2] and cs[i0-3])): i0-=1
            while i0<len(cs)-1 and not cs[i0]: i0+=1
            if not cs[i0]: i0=None
        # sleeve present at the elbow?
        if long_sleeve:
            # only the hand is painted: the arm ends at the first skin near the wrist
            q=[i for i in range(nu,len(cs)) if cs[i] and path[i][4]>.45*np.linalg.norm(ha-el)]; i0=q[0] if q else max(range(len(path)),key=lambda i:(path[i][3],-abs(path[i][4]-np.linalg.norm(ha-el))))
            if not path or path[i0][3]!=1 or np.linalg.norm(ha-el)<unit*.018: notes.append('x wrist'); continue
        if i0 is None: notes.append('h'); continue
        c,v,nr,part,t=path[i0]; ul=float(np.linalg.norm(el-sh))
        if ul<unit*(.02 if long_sleeve else .045): notes.append('x stub'); continue
        if part==0:
            rs=[q[1] for q in cs[i0:i0+int(r0*1.5)] if q]; f0=c+nr*np.median([q[0] for q in cs[i0:i0+8] if q]); el2=f0; ax=v
        else:
            tl=[(t,0.,r0)] if long_sleeve else [(path[i][4],)+cs[i] for i in range(i0,len(cs)) if cs[i] and path[i][4]<t+max(12,.45*np.linalg.norm(ha-el))]; tl=np.array(tl); med=np.median(tl[:,1]); g=tl[abs(tl[:,1]-med)<r0*.5]
            k=np.polyfit(g[:,0],g[:,1],1) if len(g)>8 and np.ptp(g[:,0])>r0 else [0.,med]; k=[np.clip(k[0],-.45,.45),k[1]] if abs(k[0])<.45 else [0.,med]
            rs=list(g[:max(4,len(g)//2),2]); f0=el+v*t+nr*(k[0]*t+k[1]); q=el+v*(t+20)+nr*(k[0]*(t+20)+k[1]); ax=(q-f0)/np.linalg.norm(q-f0); el2=f0-ax*max(t,0)
        long_=long_sleeve
        if long_: el2=el; f0=el+v*t; ax=v; rs=[unit*.029]
        re=float(np.clip(np.median(rs),unit*.024,unit*.036)); uv=el2-sh; ul=float(np.linalg.norm(uv)); uh=uv/ul
        if ul<unit*(.02 if long_sleeve else .05): notes.append('x stub'); continue
        cutl=max(ul*tc,ul-unit*.085) if part==1 else min(ul*tc,ul-2) # distance of the hem from the shoulder
        C=sh+uh*cutl; Rz=unit*(.066 if abs(down[0])>.42 and part==1 else .115)     # leaning over, the back lies right behind the arm
        bb=np.array([C,el2,f0]); x0,y0=np.maximum(np.floor(bb.min(0)-Rz-6),0).astype(int); x1,y1=np.minimum(np.ceil(bb.max(0)+Rz+6),[w,h]).astype(int)
        if x1-x0<8 or y1-y0<8: notes.append('x box'); continue
        sub=res[y0:y1,x0:x1]; hh,ww=sub.shape[:2]; al=sub[...,3:].astype(np.float32)/255
        big=cv2.resize(np.dstack([sub[...,:3]*al,al*255]),(ww*S,hh*S),interpolation=cv2.INTER_CUBIC).clip(0,255); A=big[...,3]/255; rgb=np.where(A[...,None]>.02,big[...,:3]/np.maximum(A[...,None],.02),0).clip(0,255).astype(np.float32)
        edgeink=None; up=lambda m:cv2.resize(m[y0:y1,x0:x1].astype(np.float32),(ww*S,hh*S),interpolation=cv2.INTER_LINEAR)
        Y,X=np.mgrid[:hh*S,:ww*S].astype(np.float32); P=np.stack([(X+.5)/S-.5+x0,(Y+.5)/S-.5+y0],-1)      # source pixels
        Q=np.dstack([rgb,A*255]).astype(np.uint8); sil=A>.5; skin=skinmask(Q)&sil; skin=cv2.morphologyEx(skin.astype(np.uint8),cv2.MORPH_CLOSE,ek(2))>0; exb=up(exposed)>.5; skin|=exb
        lum=rgb@LUM; chroma=rgb.max(-1)-rgb.min(-1); head=up(head1)>.5; T=up(cv2.GaussianBlur((T1|band1).astype(np.float32),(0,0),1.6))>.5; leg=up(np.minimum(leg1,999))
        colour=(chroma>58)&~skin&sil&(cv2.dilate(skin.astype(np.uint8),ek(4))==0)&(lum>45)   # patches, belt
        colour=cv2.morphologyEx(colour.astype(np.uint8),cv2.MORPH_OPEN,ek(2))|((lum>185)&(chroma<40)&sil&(cv2.dilate(colour.astype(np.uint8),ek(12))>0)).astype(np.uint8)
        colour=cv2.dilate(cv2.morphologyEx(colour,cv2.MORPH_CLOSE,ek(4)),ek(4))>0
        crown=cv2.morphologyEx(((rgb[...,0]>140)&(rgb[...,1]>95)&(rgb[...,2]<rgb[...,1]*.55)).astype(np.uint8),cv2.MORPH_OPEN,ek(4))
        if printed and crown.sum()>150: colour|=cv2.dilate(bright_cores((lum>140)&(chroma<40)&sil&(cv2.dilate(crown,ell(int(unit*.125*S)))>0),lum).astype(np.uint8),ek(4))>0
        band=up(cv2.GaussianBlur(band1.astype(np.float32),(0,0),1.))>.5
        if front: colour|=up(ahead)>.5
        cloth=sil&~skin&~head&~colour
        if keep is not None and keep.any(): held=cv2.dilate(up(keep),ell(1))>.3; cloth&=~held; colour|=held
        d1,t1=segd(P,C,el2); d2,t2=segd(P,el2,f0); d=np.minimum(d1,d2) if part else d1
        al1=(P-sh)@uh; ac=(P-sh)@np.array([-uh[1],uh[0]]); hem=cutl+unit*.007*(1-np.clip(ac/(unit*.05),-1,1)**2)
        beyond=al1>hem
        ot=[q for q in ((11,13,15),(12,14,16)) if q[0]!=s][0]; do=np.minimum(segd(P,L[ot[0]],L[ot[1]])[0],segd(P,L[ot[1]],L[ot[2]])[0])
        zone=beyond&(d<Rz)&(d<leg*1.15)&(d<do*1.1+unit*.01)&cloth
        # only cloth joined to the sleeve itself; forget the thin ink around painted hands
        thick=cv2.morphologyEx(cloth.astype(np.uint8),cv2.MORPH_OPEN,ek(5))>0
        skr=cv2.dilate(skin.astype(np.uint8),ell(int(2.2*S)))>0
        far=(P-f0)@ax>re*.35+1.5 if part else (P-f0)@uh>2.5
        line=skr&far&~(cv2.dilate(thick.astype(np.uint8),ek(2))>0)
        handink=skr&far
        zone&=~(line|(skr&~(cv2.dilate(thick.astype(np.uint8),ell(1))>0)&(d>re*1.35)))
        zone&=~((cv2.erode(cv2.dilate(skin.astype(np.uint8),ek(6)),ek(6))>0)&(d>re*1.25))
        nz,lz=cv2.connectedComponents((zone&~T).astype(np.uint8)); hit=np.unique(lz[(zone&~T)&(d<re*1.8)]); zone&=T|np.isin(lz,hit[hit>0])
        # shape of the arm
        ra=re*(1.16-.16*t1)+0*d1; sd=d1-ra
        if part: rb=re*(1.02-(.30*t2 if long_ else 0)); sd=np.minimum(sd,d2-rb)
        else: sd=np.minimum(sd,np.maximum(d1-ra,0)+sd*0+1e3*(d1-ra>0))
        silsd=cv2.distanceTransform(sil.astype(np.uint8),cv2.DIST_L2,5)/S; sd=np.maximum(sd,-silsd+.2)
        # sleeve pixels become air outside the body, cloth inside it
        air=zone&~T; body=zone&T&~band
        # a gap closed in by the body is the back or the hip behind the arm, not air
        gap=air&~(sd<0); ng,lg,sg,_=cv2.connectedComponentsWithStats(gap.astype(np.uint8),connectivity=4)
        if ng>1:
            for gi in range(1,ng):
                gx,gy,gw,gh=sg[gi,:4]; sl=(slice(max(0,gy-2),gy+gh+2),slice(max(0,gx-2),gx+gw+2)); m1=lg[sl]==gi; r1=(cv2.dilate(m1.astype(np.uint8),ell(1))>0)&~m1
                no=(r1&~sil[sl]).sum(); nb=(r1&((cloth[sl]&~zone[sl])|(T[sl]&sil[sl]))).sum()
                if nb and no<.5*nb: air[sl]&=~m1          # stays as painted
        fringe=(cv2.dilate(air.astype(np.uint8),ell(int(1.6*S)))>0)&(A<=.5)&~skr; air=air|fringe
        if body.any():
            src=(cloth&T&(lum<70)); wsrc=cv2.GaussianBlur(src.astype(np.float32),(0,0),6*S); bl=cv2.GaussianBlur(rgb*src[...,None],(0,0),6*S)/np.maximum(wsrc,.02)[...,None]; bl=np.where((wsrc>.05)[...,None],bl,34.)
            wt=cv2.GaussianBlur(body.astype(np.float32),(0,0),1.*S)[...,None]*body[...,None]; rgb2=rgb*(1-wt)+bl*wt
        else: rgb2=rgb
        a2=np.where(air,0,A)
        # new body edge gets the ink line
        ed=T&zone&(cv2.dilate((air).astype(np.uint8),ell(int(1.5*S)))>0); rgb2=np.where(ed[...,None],np.array([15,15,18.]),rgb2)
        # cel shading: light from above left, as painted
        lit=np.array([-.45,-.89]); n1=(P-(C+t1[...,None]*(el2-C)))/re; 
        if part: nn=np.where((d1-ra<d2-re*1.02)[...,None],n1,(P-(el2+t2[...,None]*(f0-el2)))/re)
        else: nn=n1
        l=nn@lit; under=np.clip((hem+unit*.013-al1)/2,0,1)            # shadow under the hem
        col=np.where((l<-.50)[...,None],shd,np.where((l>.58)[...,None],hi,base)); col=np.where((under>.5)[...,None],shd*.96,col); col=cv2.GaussianBlur(col.astype(np.float32),(0,0),.55*S)
        ink=np.array([28,17,15.]); edge=np.clip((sd+1.55)/.5,0,1)
        if part: along=(P-f0)@ax; near=(d2<re*1.25)
        else: along=(P-f0)@uh; near=(np.abs(ac-float((f0-sh)@np.array([-uh[1],uh[0]])))<re*1.3)
        edge=np.where((along>-1.)&near,0,edge); col=col*(1-edge[...,None])+ink*edge[...,None]
        inside=np.clip(.5-sd*S,0,1)*beyond
        inner=cv2.erode(skin.astype(np.uint8),ek(2))>0
        m=inside*(~head)*(~colour)*(~inner)*(~line)
        # hide the old hem line and its shadow where arm and painted forearm meet
        soft=np.where(inner&near&(along<5.5),np.clip(1-(along-1)/4.5,0,1)*np.clip(-(sd+1.6)/1.2,0,1),0)*inside*(~head)
        m=np.maximum(m,soft)*(1-exb)
        rgb3=rgb2*(1-m[...,None])+col*m[...,None]; a3=np.maximum(a2,m*np.clip(inside,0,1))
        # hem of the short sleeve
        slv=cloth&(al1<=hem)&(d1<Rz)&(np.abs(ac)<unit*.075)&~skr|(cloth&(al1<=hem)&(np.abs(ac)<re*1.3)); slv&=(leg*1.3>np.abs(ac)); q=hem-al1; act=(cv2.dilate((air|(m>.5)).astype(np.uint8),ell(int(3.5*S)))>0)
        hl=np.clip(1.4-np.abs(q-.4),0,1)*slv*act; rgb3=rgb3*(1-hl[...,None])+np.array([14,14,17.])*hl[...,None]
        hs=np.clip(.9-np.abs(q-4.2),0,1)*.55*slv*(cv2.dilate((air|(m>.5)).astype(np.uint8),ell(int(6*S)))>0); hems[y0:y1,x0:x1]=np.maximum(hems[y0:y1,x0:x1],cv2.resize(hs.astype(np.float32),(ww,hh),interpolation=cv2.INTER_AREA))
        o=cv2.resize(np.dstack([rgb3*a3[...,None],a3*255]).astype(np.float32),(ww,hh),interpolation=cv2.INTER_AREA); oa=o[...,3:]/255; o=np.dstack([np.where(oa>.01,o[...,:3]/np.maximum(oa,.01),0),o[...,3]]).clip(0,255).astype(np.uint8)
        ch=cv2.resize((np.abs(rgb3-rgb).max(-1)+255*np.abs(a3-A)>4).astype(np.float32),(ww,hh),interpolation=cv2.INTER_AREA)>.02
        res[y0:y1,x0:x1]=np.where(ch[...,None],o,sub); exposed[y0:y1,x0:x1]=np.maximum(exposed[y0:y1,x0:x1],cv2.resize(m.astype(np.float32),(ww,hh),interpolation=cv2.INTER_AREA))
        notes.append('k%d'%part)
    # threads: anything thin that only the cut has left behind
    a1=(res[...,3]>60).astype(np.uint8); thin=(a1>0)&~(cv2.dilate(cv2.morphologyEx(a1,cv2.MORPH_OPEN,ell(2)),ell(1))>0); a0=(crop[...,3]>60).astype(np.uint8); was=(a0>0)&~(cv2.dilate(cv2.morphologyEx(a0,cv2.MORPH_OPEN,ell(2)),ell(1))>0)
    thin&=~was&~skin1&(exposed<.1); res[cv2.dilate(thin.astype(np.uint8),ell(1)).astype(bool)&(thin|(res[...,3]<=60)),3]=0
    # loose scraps of the old sleeve; a loose hand means the pose cannot be cut
    k=(res[...,3]>40).astype(np.uint8); n,lab,st,_=cv2.connectedComponentsWithStats(k,connectivity=8); k0=(crop[...,3]>40).astype(np.uint8); n0,lab0,st0,_=cv2.connectedComponentsWithStats(k0,connectivity=8)
    changed=(np.abs(res.astype(int)-crop.astype(int)).max(-1)>3)
    big0=lab0==(1+int(st0[1:,4].argmax()))
    if n>2:
        main_=1+int(st[1:,4].argmax())
        for i in range(1,n):
            if i==main_: continue
            m=lab==i
            if not (m&big0).any(): continue      # was loose in the painting too
            if st[i,4]>60 and (m&skin1).sum()>.25*st[i,4]: notes.append('x split')
            else: res[cv2.dilate(m.astype(np.uint8),ell(1)).astype(bool)&(m|(k==0)),3]=0
    return res,exposed,hems,notes


KIDS = ('mason', 'nolan')   # drawn as children: painted sleeves and neckline in every outfit
BROWN = ('gavin', 'isaiah')  # coloured belts are found by colour, black ones by their ink lines
LONG = ('kyle',)            # painted with sleeves to the wrist
CURLS = {'nolan': .27, 'isaiah': .19}     # reach of the hair round the nose, in body heights
PRINTED = ('gavin', 'isaiah', 'kaden')   # white lettering round a gold crown on the back
CUT = ('tank', 'sleeveless', 'tee')


def soft(mask, sigma): return cv2.GaussianBlur(mask.astype(np.float32), (0, 0), sigma)
def grow(mask, r): return cv2.dilate(mask.astype(np.uint8), ell(r)) > 0


def trace_belt(rgba, belt, unit, skin):
    """The belt lies between two ink lines. Fit both lines near the knot, then follow them outwards."""
    h, w = rgba.shape[:2]; lum = (rgba[..., :3].astype(np.float32)@LUM)*(rgba[..., 3] > 128)+90*(rgba[..., 3] <= 128)
    lum = cv2.GaussianBlur(lum, (0, 0), .8); base = math.radians(float(belt[2]) if len(belt) > 2 else 0); hb = unit*.0165; hl = unit*.12
    mask = np.zeros((h, w), bool); best = None; o = np.arange(-unit*.066, unit*.066, 2.); cloth = ((rgba[..., 3] > 128) & ~skin).astype(np.float32)
    reach = hb*4.9+5; offs = np.arange(-reach, reach, .5)
    for da in np.radians(np.arange(-14, 15, 3.5)):      # mean brightness of every parallel line, once per angle
        s = np.array([math.cos(base+da), math.sin(base+da)]); n = np.array([-s[1], s[0]])
        X = np.clip(np.rint(belt[0]+s[0]*o[None]+n[0]*offs[:, None]).astype(int), 0, w-1); Y = np.clip(np.rint(belt[1]+s[1]*o[None]+n[1]*offs[:, None]).astype(int), 0, h-1); part = cloth[Y, X]; cover = part.sum(1); mean = np.where(cover > .38*len(o), (lum[Y, X]*part).sum(1)/np.maximum(cover, 1), 60.)
        c = np.arange(-hb*3.3, hb*3.31, 1.); at = lambda x: mean[np.clip(np.rint((x+reach)*2).astype(int), 0, len(mean)-1)]
        for k in (.8, .95, 1.1, 1.25):
            rim = np.minimum(np.minimum(at(c), at(c-hb*k-3.5)+4), at(c+hb*k+3.5)+4)
            score = rim-(at(c-hb*k)+at(c+hb*k))/2-.35*abs(math.degrees(da))-.22*np.abs(c+hb*.3)-3*np.maximum(0, np.abs(c/hb+.3)-.9); q = int(score.argmax())
            if best is None or score[q] > best[0]: best = (float(score[q]), base+da, float(c[q]), hb*k)
    if best is None or best[0] < 2.6: return mask
    _, ang, off, k = best; s = np.array([math.cos(ang), math.sin(ang)]); n = np.array([-s[1], s[0]]); alpha = rgba[..., 3]
    polys = []
    for sign in (1, -1):
        top, bot, bad, pts = off-k, off+k, 0, []
        for bu in np.arange(0, hl, 1.):
            def walk(p):
                q = np.array([p+dd for dd in (-1., -.5, 0, .5, 1.)]); x = belt[0]+s[0]*bu*sign+n[0]*q; y = belt[1]+s[1]*bu*sign+n[1]*q
                X = np.clip(np.rint(x).astype(int), 0, w-1); Y = np.clip(np.rint(y).astype(int), 0, h-1); v = lum[Y, X]+3*np.abs(q-p); i = int(v.argmin()); return q[i], lum[Y[i], X[i]]
            t2, lt = walk(top); b2, lb = walk(bot)
            if k*1.45 < b2-t2 < k*2.7: top, bot = t2, b2
            m = (top+bot)/2; x, y = belt[0]+s[0]*bu*sign+n[0]*m, belt[1]+s[1]*bu*sign+n[1]*m; xi, yi = int(round(x)), int(round(y))
            if not (0 <= xi < w and 0 <= yi < h) or alpha[yi, xi] < 100: break
            inner = np.mean([lum[min(h-1, max(0, int(round(belt[1]+s[1]*bu*sign+n[1]*z)))), min(w-1, max(0, int(round(belt[0]+s[0]*bu*sign+n[0]*z))))] for z in (m-k*.35, m, m+k*.35)])
            bad = bad+1 if min(lt, lb) > inner*.86 or max(lt, lb) > inner*1.12 else max(0, bad-1)
            pts.append((top, bot, bu*sign))
            if bad > 7: pts = pts[:-8]; break
        if len(pts) > 3:
            up = [(belt[0]+s[0]*u+n[0]*t, belt[1]+s[1]*u+n[1]*t) for t, b, u in pts]; lo = [(belt[0]+s[0]*u+n[0]*b, belt[1]+s[1]*u+n[1]*b) for t, b, u in pts][::-1]; polys.append(np.rint(up+lo).astype(np.int32))
    if polys and sum(len(p) for p in polys)/2 < unit*.062: return mask      # a scrap, not a belt
    m = np.zeros((h, w), np.uint8)
    for p in polys: cv2.fillPoly(m, [p], 1)
    return cv2.dilate(m, ell(1)) > 0


def belt_strip(shape, line):
    """A belt placed by hand: its middle line and half its width."""
    p = np.asarray(line['points'], np.float32); d = np.gradient(p, axis=0); n = np.stack([-d[:, 1], d[:, 0]], 1); n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-3)
    m = np.zeros(shape, np.uint8); cv2.fillPoly(m, [np.rint(np.concatenate([p+n*line['half'], (p-n*line['half'])[::-1]])*8).astype(np.int32)], 1, cv2.LINE_8, 3)
    return m > 0


def shadow_skin(rgba, L, belt, unit, nearhead, down, rig):
    """Noel's skin and cloth are the same grey, but an ink line always parts them: grow both sides up to it."""
    h, w = rgba.shape[:2]; lum = rgba[..., :3].astype(np.float32)@LUM; solid = rgba[..., 3] > 60; m = np.zeros((h, w), np.int32); m[~solid] = 1
    def mark(a, b, v, t):
        q = np.zeros((h, w), np.uint8); cv2.line(q, tuple(int(round(float(z))) for z in a), tuple(int(round(float(z))) for z in b), 1, t); m[(q > 0) & solid] = v
    sc = (L[11]+L[12])/2; n, lab, st, cen = cv2.connectedComponentsWithStats(((lum > 170) & solid).astype(np.uint8)); head = L[0]
    # the white eye is the only small white spot with solid black round it
    eyes = []
    for i in range(1, n):
        if 3 <= st[i, 4] <= 90 and np.linalg.norm(cen[i]-belt) > unit*.10:
            x, y = np.rint(cen[i]).astype(int); q = (slice(max(0, y-9), y+10), slice(max(0, x-9), x+10)); ring = ~grow(lab[q] == i, 2) & solid[q]
            if ring.sum() > 90: eyes.append((float(np.percentile(lum[q][ring], 70))+.10*float(np.linalg.norm(cen[i]-L[0])), cen[i]))
    if eyes and min(eyes, key=lambda e: e[0])[0] < 34: head = np.array(min(eyes, key=lambda e: e[0])[1], np.float32)
    limbs = rig.get('limbs'); head = np.array(rig.get('head', head), np.float32)
    if limbs is None: mark(sc, sc+(belt-sc)*.8, 2, 5)
    if limbs is None:
        for a, b, e in ((11, 13, 15), (12, 14, 16)): mark(L[a], L[a]+(L[b]-L[a])*.62, 2, 5)
        for a, b, e in ((23, 25, 27), (24, 26, 28)): mark(L[a], L[b], 2, 7); mark(L[b], L[b]+(L[e]-L[b])*.62, 2, 5)
        for b, e, t in ((13, 15, 19), (14, 16, 20)): mark(L[b]+(L[e]-L[b])*.45, L[e], 3, 5); mark(L[e], L[t], 3, 5)
        for e, t in ((27, 31), (28, 32), (27, 29), (28, 30)): mark(L[e]+(L[t]-L[e])*.3, L[t], 3, 3)
    up = np.array(rig['up'], np.float32) if 'up' in rig else head-sc; up = up/max(np.linalg.norm(up), 1); mark(head-up*unit*.02, head+up*unit*.035, 3, 9)
    yy, xx = np.mgrid[:h, :w].astype(np.float32); grid = np.stack([xx, yy], -1); body = grow(cv2.morphologyEx((rgba[..., 3] > 100).astype(np.uint8), cv2.MORPH_OPEN, ell(6)) > 0, 1)
    rise = up if 'up' in rig else -down+up*.6; rise = rise/max(float(np.linalg.norm(rise)), 1e-3); skull = (np.linalg.norm(grid-(head+rise*unit*.008), axis=-1) < unit*.088) & (((grid-head)@rise) > -unit*.030); skull |= np.linalg.norm(grid-(head-rise*unit*.016), axis=-1) < unit*.044; skull &= body
    near = np.linalg.norm(grid-head, axis=-1) < unit*.068
    if limbs is not None:      # hands and feet placed by hand; whatever is far from them is cloth
        far = np.full((h, w), 1e6, np.float32); lines = [np.asarray(q, np.float32).reshape(-1, 2) for q in limbs]
        for q in lines:
            for a, b in zip(q[:-1], q[1:]): far = np.minimum(far, segd(grid, a, b)[0])
        m[(far > unit*.062) & ~grow(skull, 5) & (np.linalg.norm(grid-head, axis=-1) > unit*.10) & solid & (lum > 14)] = 2; near = (far < unit*.050) | (np.linalg.norm(grid-head, axis=-1) < unit*.068)
        for q in lines:
            for a, b in zip(q[:-1], q[1:]): mark(a, b, 3, 5)
        mark(sc, belt, 2, 3)
    else:
        for a, b in ((13, 15), (14, 16), (15, 19), (16, 20)): near |= segd(grid, L[a], L[b])[0] < unit*.034
        for a, b in ((27, 31), (28, 32), (27, 29), (28, 30)): near |= segd(grid, L[a], L[b])[0] < unit*.036
    q = np.clip(255-lum*3.2, 0, 255).astype(np.uint8); cv2.watershed(np.dstack([q, q, q]), m)
    out = grow(((m == 3) & near) | skull | (np.linalg.norm(grid-head, axis=-1) < unit*.028), 1) & solid
    # lit rims of toes, knuckles and the back of the head: thin scraps beside skin are skin, not cloth
    cloth = solid & ~out & ~(grow(lum > 215, 2) & (np.linalg.norm(grid-belt, axis=-1) < unit*.10)); core = cv2.morphologyEx(cloth.astype(np.uint8), cv2.MORPH_OPEN, ell(5)); cn, cl, cs, _ = cv2.connectedComponentsWithStats(core)
    core = np.isin(cl, [k for k in range(1, cn) if cs[k, 4] > unit*unit*.0022]); scrap = cloth & ~grow(core, 3) & grow(near, 6)
    return out | (scrap & grow(out, int(unit*.02)))


def segmentation(rgba, f, rig, name, cm, ppu, drawn=None):
    """Cloth, skin, hair, belt and badges of one pose, measured in the picture; landmarks only say where things are."""
    h, w = rgba.shape[:2]; yy, xx = np.mgrid[:h, :w].astype(np.float32); grid = np.stack([xx, yy], -1); unit = cm*ppu
    L = np.asarray(rig['landmarks'], np.float32)[:, :2]; belt = np.asarray(f['belt'][:2], np.float32); sc = (L[11]+L[12])*.5
    axis = belt-sc; length = float(np.linalg.norm(axis))
    if length < unit*.09: axis = (L[23]+L[24])*.5-sc; length = max(float(np.linalg.norm(axis)), unit*.15)
    down = axis/max(float(np.linalg.norm(axis)), 1); side = np.array([down[1], -down[0]]); sep = abs(float((L[12]-L[11])@side)); sw = float(np.clip(sep, unit*.12, unit*.2))
    u, v = ((grid-sc)@side), ((grid-sc)@down); alpha = rgba[..., 3]/255.; rgb = rgba[..., :3].astype(np.float32); r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    lum = rgb@LUM; chroma = rgb.max(-1)-rgb.min(-1); mono = name.lower() == 'noel'; solid = alpha > .02
    drawn = np.zeros((h, w), np.float32) if drawn is None else drawn
    gold = (r > 140) & (g > 95) & (b < g*.55) & solid; skin = ((skinmask(rgba) & ~gold) | (drawn > .3)) & solid; head = L[0]-down*unit*.022; nearhead = np.linalg.norm(grid-head, axis=-1)
    sn, sl, ss, _ = cv2.connectedComponentsWithStats(skin.astype(np.uint8)); core = np.bincount(sl[cv2.morphologyEx(skin.astype(np.uint8), cv2.MORPH_OPEN, ell(2)) > 0], minlength=sn)
    skin &= ((core > 12) | (np.bincount(sl[nearhead < unit*.10], minlength=sn) > 0))[sl]      # a warm glint on a fold is not skin
    if name.lower() == 'nolan':      # his trousers have tan glints as big as a hand; real skin is far more orange
        pale = (r-b)/np.maximum(r, 1); ids = [i for i in range(1, sn) if core[i] > 0 and np.median(pale[sl == i]) < .36]; skin &= ~np.isin(sl, ids) | (drawn > .3)
    warm = (chroma > 26) & (r > b*1.18) & ~skin & (alpha > .5) & (lum < 190)      # hair, coloured belts, staff
    warm &= (nearhead < unit*(.36 if name.lower() == 'jonathan' else .17)) | (name.lower() in BROWN)
    dens = soft(warm, 2.2)/np.maximum(soft(alpha > .5, 2.2), .05)
    hair = (dens > .34) & solid & (chroma < 400); hair |= grow(warm & (dens > .3), 1); hair &= nearhead < unit*(.36 if name.lower() == 'jonathan' else .17)
    if name.lower() in CURLS:      # a ball of curls with near black gaps: take the whole outline of it
        up = -down; curls = (r > b*1.12) & (r > g*1.04) & (chroma > 9) & solid & ~grow(skin, 2) & (np.linalg.norm(grid-(L[0]+up*unit*.06), axis=-1) < unit*CURLS[name.lower()]) & (((grid-sc)@up) > unit*.035)
        curls = cv2.morphologyEx(cv2.morphologyEx(curls.astype(np.uint8), cv2.MORPH_CLOSE, ell(3)), cv2.MORPH_OPEN, ell(3)); cn, cl, cs, _ = cv2.connectedComponentsWithStats(curls)
        if cn > 1:
            pts = np.argwhere(cl == 1+int(cs[1:, 4].argmax()))[:, ::-1].astype(np.int32); ball = np.zeros((h, w), np.uint8); cv2.fillConvexPoly(ball, cv2.convexHull(pts), 1); hair |= grow(ball, 2) & solid & ~skin
    red = (r > 95) & (r > g*1.7) & (r > b*1.5) & solid; blue = (b > r*1.8) & (b > 75) & (chroma > 55) & solid; gold &= (nearhead > unit*.09) & ~skin
    seeds = cv2.morphologyEx((red | blue).astype(np.uint8), cv2.MORPH_OPEN, ell(1)) > 0
    white = (lum > 165) & (chroma < 45) & solid; badge = (red | blue) & grow(seeds, 2) & ~grow(skin, 1); badge |= white & grow(seeds & ~skin, 7)
    badge = cv2.morphologyEx(badge.astype(np.uint8), cv2.MORPH_CLOSE, ell(4)) > 0
    badge = (grow(badge & grow(seeds, 9), 1) | gold) & ~skin
    outline = grow(skin & (alpha > .4), 2) & ~skin & (lum < 52)                   # ink round hands, face and feet
    outline |= grow(hair & (nearhead < unit*.12), 3) & ~skin & ~hair & (lum < 60) & (nearhead < unit*.13)
    beltmask = trace_belt(rgba, f['belt'] if not rig.get('belt') else rig['belt'], unit, skin) if not mono else (lum > 170) & (np.linalg.norm(grid-belt, axis=-1) < unit*.13) & (np.abs((grid-belt)@down) < unit*.06)
    if mono: beltmask = grow(cv2.morphologyEx(beltmask.astype(np.uint8), cv2.MORPH_OPEN, ell(2)) > 0, 3) & (soft(beltmask, 3) > .2)
    if name.lower() in BROWN:
        beltmask = warm & (np.linalg.norm(grid-belt, axis=-1) < unit*.16); beltmask = cv2.morphologyEx(cv2.morphologyEx(beltmask.astype(np.uint8), cv2.MORPH_CLOSE, ell(4)), cv2.MORPH_OPEN, ell(2)) > 0; beltmask = grow(beltmask, 2)
    if rig.get('belt') is False: beltmask[:] = False
    if rig.get('belt_line'): beltmask = belt_strip((h, w), rig['belt_line'])
    beltmask &= ~skin
    gold &= ~grow(beltmask, 2) & (np.linalg.norm(grid-belt, axis=-1) > unit*.05)
    crown = cv2.morphologyEx((gold & ~grow(hair, 2) & (v > -unit*.02) & (v < length) & (np.abs(u) < unit*.16) & (rig['_weapon_mask'] < 1 if '_weapon_mask' in rig else True)).astype(np.uint8), cv2.MORPH_OPEN, ell(2)); cn, cl, cs, _ = cv2.connectedComponentsWithStats(cv2.dilate(crown, ell(3))); crown = (cl == 1+int(cs[1:, 4].argmax())) & (crown > 0) if cn > 1 else crown > 0
    letters = bright_cores((lum > 150) & (chroma < 40) & grow(crown, int(unit*.125)) & ~badge & solid, lum) if crown.sum() > 40 and name.lower() in PRINTED and not mono else np.zeros((h, w), bool)
    outline |= grow(outline | hair, 1) & (alpha < .92) & ~skin
    garment = solid & ~skin & ~hair & ~badge & ~letters & ~outline & ~beltmask
    if not mono: garment &= ~((nearhead < unit*.06) & (v < -unit*.03) & (chroma > 14))
    else:
        limbs = shadow_skin(rgba, L, belt, unit, nearhead, down, rig)
        limbs |= solid & ~grow(cv2.morphologyEx((alpha > .4).astype(np.uint8), cv2.MORPH_OPEN, ell(5)) > 0, 2)      # smoke
        garment &= ~limbs
    trunk = (np.abs(u) < sw*(.62-.06*np.clip(v/max(length, 1), 0, 1))) & (v > -unit*.03) & (v < length-unit*.012)
    arms = np.zeros((h, w), bool)
    for s, el, ha in ((11, 13, 15), (12, 14, 16)): arms |= np.minimum(segd(grid, L[s]+(L[el]-L[s])*.35, L[el])[0], segd(grid, L[el], L[ha])[0]) < unit*.040
    legs = np.zeros((h, w), bool)
    for hp, kn, an in ((23, 25, 27), (24, 26, 28)): legs |= np.minimum(segd(grid, L[hp]+(L[kn]-L[hp])*.3, L[kn])[0], segd(grid, L[kn], L[an])[0]) < unit*.055
    for poly in rig.get('preserve', []): garment &= mask_poly((h, w), poly) < .5
    if '_weapon_mask' in rig: garment &= ~rig['_weapon_mask']
    for poly in f.get('weapon_regions', []): garment &= mask_poly((h, w), poly) < .01
    # open neck: skin between the head and the chest, never a fist held in front of it
    fists = np.zeros((h, w), bool)
    for a_, b_ in ((15, 19), (16, 20), (15, 17), (16, 18), (13, 15), (14, 16)): fists |= segd(grid, L[a_], L[b_])[0] < unit*.030
    neck = skin & (np.abs(u) < unit*.05) & (v > -unit*.075) & (v < length*.45) & ~fists & (nearhead > unit*.035) & (drawn < .1)
    ncount, nlab, nstat, _ = cv2.connectedComponentsWithStats(neck.astype(np.uint8))
    if ncount > 1:
        i = 1+int(nstat[1:, 4].argmax()); neck = nlab == i if nstat[i, 4] > 25 else neck & False
    vs = v[neck]; low = float(np.percentile(vs, 98)) if len(vs) else length*.10; at = float(np.median(u[neck & (v > low-3)])) if len(vs) and (neck & (v > low-3)).any() else 0.
    front = not f.get('back', False) and sep > unit*.065 and letters.sum() < 20 and length > unit*.11
    return dict(grid=grid, u=u, v=v, sw=sw, length=length, unit=unit, sc=sc, side=side, down=down, garment=garment, trunk=trunk & ~arms & ~legs, skin=skin, neck=neck, low=float(np.clip(low, 0, length*.45)), at=at,
                front=front, letters=letters, alpha=alpha, lum=lum, drawn=drawn, badge=badge, belt=beltmask, name=name.lower())


def line_mask(shape, pts, width):
    k = 4; out = np.zeros((shape[0]*k, shape[1]*k), np.uint8); p = (np.asarray(pts, np.float32)+.5)*k; x0, y0 = np.maximum(p.min(0)-width*k-4, 0).astype(int)//k; x1, y1 = np.minimum((p.max(0)+width*k+4)//k+1, [shape[1], shape[0]]).astype(int)
    full = np.zeros(shape, np.float32)
    if x1 <= x0 or y1 <= y0: return full
    part = np.zeros(((y1-y0)*k, (x1-x0)*k), np.uint8); cv2.polylines(part, [np.rint(p-[x0*k, y0*k]).astype(np.int32)], False, 255, max(1, round(width*k)), cv2.LINE_AA)
    full[y0:y1, x0:x1] = cv2.resize(part, (x1-x0, y1-y0), interpolation=cv2.INTER_AREA)/255.; return full


PALETTE = {'classic': [45, 47, 53], 'tank': [40, 43, 49], 'hoodie': [66, 69, 78], 'sleeveless': [43, 45, 52], 'white': [230, 230, 223], 'red': [124, 24, 33],
           'midnight': [33, 43, 62], 'dragon': [41, 39, 43], 'tee': [47, 50, 57], 'elite': [32, 39, 53]}
COLLAR = {'classic': ([74, 76, 84], None), 'tank': ([112, 115, 123], None), 'sleeveless': ([120, 122, 130], None), 'tee': ([25, 26, 31], [104, 107, 115]), 'white': ([33, 32, 37], [168, 34, 42]),
          'red': ([26, 22, 26], None), 'dragon': ([190, 146, 62], None), 'midnight': ([92, 106, 132], None), 'elite': ([176, 142, 78], None), 'hoodie': ([88, 92, 103], None)}


def paint(rgba, seg, outfit, materials, hems=None):
    rgb = rgba[..., :3].astype(np.float32).copy(); h, w = rgb.shape[:2]; u, v, sw, ln, unit = seg['u'], seg['v'], seg['sw'], seg['length'], seg['unit']; garment, trunk = seg['garment'], seg['trunk']; sc, side, down = seg['sc'], seg['side'], seg['down']
    kid = seg['name'] in KIDS; kyle = seg['name'] in LONG; lum = seg['lum']
    if (outfit in ('tank', 'tee', 'hoodie', 'midnight', 'elite') and not kid and seg['front']) or (kyle and seg['front']):
        # a knit or zipped front has no cross-over lapel: smooth the old one away inside the chest
        k = (garment & trunk).astype(np.float32); m = soft(k, 1.5)*k; b = cv2.GaussianBlur(lum*k, (0, 0), 3.2)/np.maximum(cv2.GaussianBlur(k, (0, 0), 3.2), .05); lum = lum*(1-m)+np.maximum(b, 20)*m
    shade = np.clip(lum/74., .10, 1.7)
    if seg['name'] == 'noel': shade = np.minimum(shade, 1.35)
    if outfit == 'white':
        x = np.clip(cv2.GaussianBlur(lum, (0, 0), .7)/95., 0, 1); shade = .40+.60*np.power(x, .5); edge = cv2.erode((seg['alpha'] > .5).astype(np.uint8), ell(1)) == 0; shade = np.where(edge & (lum < 60), np.minimum(shade, .22), shade)
    tile = materials[{'classic': 2, 'tank': 1, 'hoodie': 4, 'sleeveless': 2, 'white': 7, 'red': 2, 'midnight': 1, 'dragon': 5, 'tee': 0, 'elite': 3}[outfit]]
    out = np.array(PALETTE[outfit], np.float32)*shade[..., None]
    if outfit in ('red', 'dragon', 'midnight', 'elite', 'hoodie'): out += np.clip(lum-95, 0, 90)[..., None]*.35
    if outfit == 'dragon':
        k = .90; sample = tile[np.mod(np.rint(v*k).astype(int), tile.shape[0]), np.mod(np.rint(u*k).astype(int), tile.shape[1])].astype(np.float32)
        gold = (sample[..., 0] > sample[..., 2]*1.8) & (sample[..., 0] > 85) & trunk & (v > unit*.05) & (v < ln*.93) & (np.abs(u) > sw*.08) & (seg['front'] or seg['letters'].sum() > 20) & ~grow(seg['letters'], 6)
        out = np.where(gold[..., None], sample*(.55+.38*np.clip(shade, 0, 1))[..., None], out)
    a = np.clip(cv2.GaussianBlur(garment.astype(np.float32), (0, 0), .6)*1.6-.3, 0, 1)*garment; rgb = rgb*(1-a[..., None])+out*a[..., None]
    chest = garment & trunk
    def put(m, color, lit=.0):
        nonlocal rgb
        c = np.array(color, np.float32)*(1 if not lit else (1-lit+lit*np.clip(shade, .3, 1.15))[..., None]); rgb = rgb*(1-m[..., None])+c*m[..., None]
    def world(x, y): return sc+side*x+down*y
    def middle(y): return seg['at']*(1-np.clip((y-seg['low'])/max(ln-seg['low'], 1), 0, 1))     # from the neck opening to the knot
    def stroke(points, color, width=1.1, strength=1.): put(line_mask((h, w), [world(x, y) for x, y in points], width)*chest*strength, color)
    low = seg['low']
    cross = [(seg['at']-sw*.20, -unit*.012), (seg['at']+sw*.02, ln*.34), (sw*.16, ln*.74)]; free = line_mask((h, w), [world(x, y) for x, y in cross], 2.) if kyle else chest
    if seg['front'] and kyle and (free*chest).sum() > .8*free.sum() and outfit in ('classic', 'white', 'red', 'dragon', 'sleeveless'):
        c = COLLAR[outfit][0]; x = seg['at']; stroke([(x-sw*.20, -unit*.012), (x+sw*.02, ln*.34), (sw*.16, ln*.74)], [16, 16, 20], 3.6); stroke([(x-sw*.20, -unit*.012), (x+sw*.02, ln*.34), (sw*.16, ln*.74)], c, 2.2); stroke([(x+sw*.20, -unit*.012), (x+sw*.03, ln*.31)], c, 2.2)
    if seg['front'] and outfit == 'hoodie':
        for q in (-1, 1): stroke([(middle(low)+q*sw*.09, low+unit*.016), (middle(ln*.5)+q*sw*.11, max(low+unit*.05, ln*.52))], [186, 185, 178], 1.2)
        x = middle(ln*.8); stroke([(x-sw*.31, ln*.93), (x-sw*.29, ln*.76), (x-sw*.20, ln*.66), (x+sw*.20, ln*.66), (x+sw*.29, ln*.76), (x+sw*.31, ln*.93)], [27, 28, 34], 1.5)
    if seg['front'] and outfit == 'elite':
        path = [(middle(y), y) for y in np.linspace(low+1, ln, 12)]; stroke(path, [20, 23, 30], 3.4); stroke(path, [176, 181, 188], 1.5)
    if seg['front'] and outfit in ('midnight', 'elite'):
        for q in (-1, 1): stroke([(q*sw*.36, unit*.012), (q*sw*.43, ln*.3), (q*sw*.37, ln*.95)], COLLAR[outfit][0], 1.2, .8)
    # collar: follows the painted edge of the open neck, so it is right in every turn of the body
    if seg['neck'].any():
        near = garment & (v > -unit*.055) & (np.abs(u-seg['at']) < unit*.075); d = cv2.distanceTransform((~seg['neck']).astype(np.uint8), cv2.DIST_L2, 5); c, thin = COLLAR[outfit]; wide = {'hoodie': 7.5, 'tee': 4.6, 'white': 4.4, 'elite': 5.}.get(outfit, 3.4)
        put(np.clip(wide+.5-d, 0, 1)*np.clip(d-1.2, 0, 1)*near, c, .5)
        if thin: put(np.clip(1.1-np.abs(d-wide-.6), 0, 1)*near, thin)
        if outfit == 'hoodie': put(np.clip(1.1-np.abs(d-wide-.4), 0, 1)*near, [24, 25, 30])
    if hems is not None and hems.any(): put(hems*garment*.8, COLLAR[outfit][1] or COLLAR[outfit][0])
    if seg['letters'].any():
        m = np.clip((seg['lum']-70)/110, 0, 1)*grow(seg['letters'], 1)*~seg['badge']; base = np.array(PALETTE[outfit], np.float32)*(.86 if outfit == 'white' else .8); ink = np.array([30, 30, 35.] if outfit == 'white' else [236, 234, 226.]); z = grow(seg['letters'], 1) & ~seg['badge'] & ~seg['skin']; rgb = np.where(z[..., None], base*(1-m[..., None])+ink*m[..., None], rgb)
    out = np.dstack([np.clip(rgb, 0, 255).astype(np.uint8), rgba[..., 3]])
    out[~grow(out[..., 3] > 0, 2)] = 0
    return out


def load_materials():
    source=np.array(Image.open(ART/'materials.png').convert('RGB'))
    h,w=source.shape[:2]
    return [np.array(Image.fromarray(source[(i//4)*h//2:(i//4+1)*h//2,(i%4)*w//4:(i%4+1)*w//4]).resize((96,96),Image.Resampling.LANCZOS)) for i in range(8)]


def whole_staff(mask):
    """The staff mask skips the cloth wrap in the middle. Fill the band between its two ends."""
    p = np.argwhere(mask)[:, ::-1].astype(np.float32)
    if len(p) < 200: return mask
    vx, vy, x0, y0 = cv2.fitLine(p, cv2.DIST_HUBER, 0, .01, .01).ravel(); t = (p-[x0, y0])@[vx, vy]; c = np.abs((p-[x0, y0])@[-vy, vx]); near = c < 8; lo, hi = np.percentile(t[near], [.5, 99.5]); half = float(np.percentile(c[near], 90))+1
    m = np.zeros(mask.shape, np.uint8); q = [(x0+vx*a-vy*b, y0+vy*a+vx*b) for a, b in ((lo, -half), (hi, -half), (hi, half), (lo, half))]; cv2.fillPoly(m, [np.rint(np.array(q)*8).astype(np.int32)], 1, cv2.LINE_8, 3)
    return mask | (m > 0)


def dress(name, crop, f, rig, cm, ppu, materials, wanted, painted):
    """All outfits of one pose. `painted` keeps the painted sleeves. -> pictures, notes of the sleeve cut"""
    if rig.get('points'):      # single joints corrected by hand
        rig = dict(rig, landmarks=[list(q) for q in rig['landmarks']])
        for k, q in rig['points'].items(): rig['landmarks'][int(k)][:2] = q
    low = name.lower()
    if low != 'kaden' and rig.get('_weapon_mask') is not None: rig = dict(rig, _weapon_mask=whole_staff(rig['_weapon_mask']))      # he carries swords
    plain = None; notes = []; short = None
    if any(o in CUT for o in wanted) and not painted and low not in KIDS and low != 'noel':
        src = crop.copy(); keep = rig.get('_weapon_mask'); pic, drawn, hems, notes = cut(src, rig['landmarks'], f['belt'], cm, ppu, long_sleeve=low in LONG, keep=keep, body=rig.get('body', []), front=rig.get('front', []), leave=rig.get('leave', []), printed=low in PRINTED)
        if not any(n[0] == 'x' for n in notes): short = (pic, segmentation(pic, f, rig, name, cm, ppu, drawn), hems)
    result = {}
    for o in wanted:
        if o in CUT and short: result[o] = paint(short[0], short[1], o, materials, short[2])
        else:
            if plain is None: plain = segmentation(crop, f, rig, name, cm, ppu)
            result[o] = paint(crop, plain, o, materials)
    return result, notes


def bake(name,args,fitter,materials):
    name=name.capitalize(); directory=ROOT/'Source/Characters'/name/'sprites'
    character=directory.parent/'character.json'
    if not (directory/'sprites.json').exists():
        print(f'{name}: sprites not ready',flush=True); return False
    cm=float(json.loads(character.read_text(encoding='utf-8')).get('height_cm',HEIGHTS.get(name.lower(),170)))
    rigfile=ART/'rigs'/f'{name.lower()}.json'
    rigs=json.loads(rigfile.read_text()) if rigfile.exists() else {'schema':1,'poses':{}}
    overrides=ART/'overrides'/f'{name.lower()}.json'
    override=json.loads(overrides.read_text()) if overrides.exists() else {}
    manifest={'schema':1,'version':VERSION,'character':name.lower(),'outfits':{},'sources':{},'poses':0,'fallbacks':[]}
    thumbnails={key:[] for key in OUTFITS}
    target=OUT/name.lower(); target.mkdir(parents=True,exist_ok=True)
    for path,frames,ppu in source_sets(directory):
        content=path.read_bytes(); stamp=digest(content)
        source=np.array(Image.open(path).convert('RGBA'))
        manifest['sources'][path.name]=stamp
        selected=[o for o in OUTFITS if not (o=='classic' and name!='Kyle')]
        atlases={o:source.copy() for o in selected}
        weapon_mask=np.zeros(source.shape[:2],bool)
        maskfile=ROOT/'Source/Assets/Gear/weapon_masks.json'
        if path.name=='weapon.webp' and maskfile.exists():
            masks=json.loads(maskfile.read_text()).get('atlases',{})
            entry=masks.get(f'res://Characters/{name}/sprites/{path.name}',{})
            if entry.get('width')==source.shape[1] and entry.get('height')==source.shape[0]:
                for wy,wx,count in entry.get('runs',[]): weapon_mask[wy,wx:wx+count]=True
        rendered={}; skip=set(override.get('painted_sleeves',[])); clip=lambda a:('w:' if path.stem=='weapon' else '')+a
        order=[]
        for anim,index,f in frames:
            x,y,w,h=f['rect']; crop=source[y:y+h,x:x+w]
            key=f'{path.stem}/{anim}/{index}'
            signature=digest(crop.tobytes())[:16]
            rig=rigs['poses'].get(key)
            if not rig or rig.get('source')!=signature:
                if not fitter.detector:
                    raise RuntimeError(f'{name} {key}: new art needs --model; refusing a stale outfit bake')
                rig=fitter.fit(crop,f,cm,ppu); rig['source']=signature
                rigs['poses'][key]=rig
            fitted=dict(rig); fitted.update(override.get(key,{}))
            fitted['_weapon_mask']=weapon_mask[y:y+h,x:x+w]
            if fitted.get('needs_review'): manifest['fallbacks'].append(key)
            order.append((anim,index,f,crop,fitted))
            manifest['poses']+=1
        write_json(rigfile,rigs)
        # A clip with one pose that cannot be cut keeps the painted sleeves from start to end.
        for anim,index,f,crop,fitted in order:
            identity=(tuple(f['rect']),tuple(f['belt']),f.get('back',False))
            if identity not in rendered: rendered[identity]=dress(name,crop,f,fitted,cm,ppu,materials,selected,clip(anim) in skip)
            if any(n[0]=='x' for n in rendered[identity][1]): skip.add(clip(anim))
        for anim,index,f,crop,fitted in order:
            identity=(tuple(f['rect']),tuple(f['belt']),f.get('back',False)); x,y,w,h=f['rect']; looks,notes=rendered[identity]
            if clip(anim) in skip and notes and all(n[0]!='x' for n in notes) and all(clip(a) in skip for a,_,q,_,_ in order if q['rect']==f['rect']):
                looks=dict(looks,**dress(name,crop,f,fitted,cm,ppu,materials,[o for o in selected if o in CUT],True)[0])
            for o in selected: atlases[o][y:y+h,x:x+w]=looks[o]
            pick=0 if anim in ('idle','armed') else (2 if anim in ('run','heavy_down','victory') else 1)
            if anim in PREVIEW and index==pick:
                for o in selected: thumbnails[o].append((anim,Image.fromarray(looks[o])))
        manifest.setdefault('painted_sleeves',[]).extend(sorted(skip&{clip(a) for a,_,_,_,_ in order}))
        for outfit,atlas in atlases.items():
            dest=target/outfit/path.name; dest.parent.mkdir(parents=True,exist_ok=True)
            Image.fromarray(atlas).save(dest,'WEBP',quality=84,method=4,exact=True)
            manifest['outfits'].setdefault(outfit,{})[path.name]=f'{outfit}/{path.name}'
        print(f'{name} {path.name}: fitted {len(frames)} poses x {len(selected)} costumes',flush=True)
    write_json(target/'manifest.json',manifest)
    if args.preview:
        pv=ROOT/'build/outfit_preview'; pv.mkdir(parents=True,exist_ok=True)
        cols=len(PREVIEW); cw,ch=210,300
        sheet=Image.new('RGB',(cw*cols,ch*len(OUTFITS)),(30,34,43)); dr=ImageDraw.Draw(sheet)
        for row,outfit in enumerate(OUTFITS):
            for anim,im in thumbnails[outfit]:
                col=PREVIEW.index(anim); im.thumbnail((cw-16,ch-32),Image.Resampling.LANCZOS)
                sheet.paste(im,(col*cw+(cw-im.width)//2,row*ch+ch-26-im.height),im)
                dr.text((col*cw+8,row*ch+ch-21),f'{outfit} / {anim}',fill=(236,223,193))
        sheet.save(pv/f'{name}.jpg',quality=90)
    print(f'{name}: {manifest["poses"]} poses; {len(manifest["fallbacks"])} contour fits require review',flush=True)
    return True


def check(names):
    failures=[]
    for name in names:
        directory=ROOT/'Source/Characters'/name.capitalize()/'sprites'
        mpath=OUT/name.lower()/'manifest.json'
        if not mpath.exists(): failures.append(f'{name}: no costume manifest'); continue
        manifest=json.loads(mpath.read_text())
        if manifest.get('version')!=VERSION: failures.append(f'{name}: outdated baker version')
        for path,frames,ppu in source_sets(directory):
            if manifest['sources'].get(path.name)!=digest(path.read_bytes()): failures.append(f'{name}: stale {path.name}')
            if path.name=='weapon.webp':
                entry=json.loads((ROOT/'Source/Assets/Gear/weapon_masks.json').read_text())['atlases'].get(f'res://Characters/{directory.parent.name}/sprites/weapon.webp',{})
                if entry.get('source')!=digest(path.read_bytes()): failures.append(f'{name}: weapon mask made from another weapon.webp, run bake_weapon_gear.py')
            for outfit in OUTFITS:
                if outfit=='classic' and name.lower()!='kyle': continue
                rel=manifest['outfits'].get(outfit,{}).get(path.name)
                if not rel or not (mpath.parent/rel).exists(): failures.append(f'{name}: missing {outfit}/{path.name}')
                elif Image.open(mpath.parent/rel).size!=Image.open(path).size: failures.append(f'{name}: size mismatch {rel}')
        print(f'{name}: {manifest.get("poses",0)} poses / {len(manifest.get("outfits",{}))} baked outfits',flush=True)
    for failure in failures: print('FAIL',failure)
    return not failures


def main():
    # The user may be playing a separate installation. Limit this offline bake
    # to background CPU priority; never inspect or control another process.
    if sys.platform=='win32':
        import ctypes
        ctypes.windll.kernel32.SetPriorityClass(ctypes.windll.kernel32.GetCurrentProcess(),0x4000)
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--characters',nargs='+')
    parser.add_argument('--all',action='store_true')
    parser.add_argument('--model',type=Path)
    parser.add_argument('--check',action='store_true')
    parser.add_argument('--preview',action='store_true')
    args=parser.parse_args()
    names=args.characters or [p.name for p in sorted((ROOT/'Source/Characters').iterdir()) if (p/'sprites/sprites.json').exists()]
    cv2.setNumThreads(1)
    if args.check: return 0 if check(names) else 1
    fitter=PoseFitter(args.model); materials=load_materials()
    for name in names: bake(name,args,fitter,materials)
    return 0


if __name__=='__main__': sys.exit(main())
