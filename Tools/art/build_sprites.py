"""Sprite builder: turns painted sheets into game atlases.

Usage: python Tools/art/build_sprites.py <CharacterFolder> [--check]     e.g.  build_sprites.py Kyle
Needs: Python 3.10+, pillow, numpy, opencv-python

Input   ArtSource/Characters/<Name>/
          art.json          {"chroma": "green" | "magenta", "mono": false}   magenta + mono is for black/white fighters
                            "lettering": true when the clothes carry red name patches or a back print, see find_patches.py
          <sheet>.webp|png  grid of poses on the flat chroma colour
          <sheet>.json      {"cols":4,"rows":2,"cells":["calib","idle/0",...]}  cell 0 is always "calib", the neutral stance that fixes the scale
          overrides*.json   {"light1/0":{"pivot":[x,y],"belt":[x,y,deg],"back":true,"scale":1.0,"sheet":"name"}}  pixels inside that cell
        Source/Characters/<Name>/character.json   height_cm
        Source/Animations/catalog.json            animation names and frame counts
Output  Source/Characters/<Name>/sprites/{atlas_N.webp,sprites.json}
        build/art_preview/<Name>/<sheet>.png      contact sheets with the ground point (cyan) and belt knot (red)
"""
import sys, json, glob, os, hashlib, inspect
from concurrent.futures import ThreadPoolExecutor
import numpy as np, cv2
from PIL import Image, ImageDraw
ROOT=os.path.abspath(os.path.join(os.path.dirname(__file__),'..','..'))
PPU=2.2            # art px per world px
STANCE=0.90        # fighting stance height / standing height
AIR={'jump/1','jump/2','jump/3','djump','fall','air_n','air_f','air_b','air_u','air_d','launch','airdodge','ledge','special_u/1','special_u/2','special_u/3','special_u/4'}
def key(img,char):
    a=np.asarray(img.convert('RGB')).astype(np.float32); r,g,b=a[...,0],a[...,1],a[...,2]
    if char=='mono':
        k=np.minimum(r,b)-g; al=np.clip(1-(k-20)/170,0,1); out=np.stack([g,g,g],-1)
    else:
        k=g-np.maximum(r,b); al=np.clip(1-(k-14)/190,0,1); q=np.maximum(al,.12)[...,None]
        un=(a-(1-al[...,None])*np.array([0,255,0],np.float32))/q            # remove the background's share of edge pixels
        band=cv2.dilate((al<.5).astype(np.uint8),np.ones((11,11),np.uint8))>0  # spill only exists next to the background
        lim=un[...,0]*.42+un[...,2]*.58; un[...,1]=np.where(band&(un[...,1]>lim),lim,un[...,1]); out=np.clip(un,0,255)
    al=np.where(al<.06,0,al)
    # drop specks not connected to the figure
    m=(al>.35).astype(np.uint8); n,lab,st,_=cv2.connectedComponentsWithStats(m,connectivity=8)
    if n>1:
        big=st[1:,4].max(); keep=np.zeros(n,bool); lim=max(60,big*(.0012 if char=='mono' else .004)); keep[1:]=st[1:,4]>=lim
        km=cv2.dilate(keep[lab].astype(np.uint8),np.ones((5,5),np.uint8)); al=al*km
    return np.dstack([np.clip(out,0,255),al*255]).astype(np.uint8)
def keyed(args):
    path,char=args; h=hashlib.sha1(open(path,'rb').read()+KEYSRC).hexdigest()[:16]; cd=f'{ROOT}/build/art_cache'; os.makedirs(cd,exist_ok=True); c=f'{cd}/{char}_{h}.npy'
    try: return np.load(c)
    except Exception: pass
    r=key(Image.open(path),char); t=f'{c}.{os.getpid()}.tmp.npy'
    try: np.save(t,r); os.replace(t,c)
    except OSError: pass
    return r
def bbox(rgba,t=90):
    ys,xs=np.where(rgba[...,3]>t); return (xs.min(),ys.min(),xs.max()+1,ys.max()+1) if len(xs) else None
def split(rgba,cols,rows):
    """Assign connected figures to grid cells so a kick that crosses a cell line is not cut."""
    H,W=rgba.shape[:2]; cw,ch=W/cols,H/rows; m=(rgba[...,3]>60).astype(np.uint8); n,lab,st,cen=cv2.connectedComponentsWithStats(m,connectivity=8)
    big=[i for i in range(1,n) if st[i,4]>cw*ch*.02]; owner={}
    for i in big:
        c=min(cols-1,int(cen[i][0]//cw)); r=min(rows-1,int(cen[i][1]//ch)); owner[i]=r*cols+c
    for i in range(1,n):
        if i in owner or st[i,4]<8: continue
        best=min(big,key=lambda j:max(0,max(st[j,0]-cen[i][0],cen[i][0]-st[j,0]-st[j,2]))**2+max(0,max(st[j,1]-cen[i][1],cen[i][1]-st[j,1]-st[j,3]))**2) if big else None
        if best: owner[i]=owner[best]
    cell=np.full(n,-1); 
    for i,o in owner.items(): cell[i]=o
    cm=cell[lab]; out=[]
    for k in range(cols*rows):
        ids=[i for i in range(1,n) if cell[i]==k]; f=np.zeros_like(rgba); b=None
        if ids:
            X0,Y0=max(0,min(st[i,0] for i in ids)-4),max(0,min(st[i,1] for i in ids)-4); X1,Y1=min(W,max(st[i,0]+st[i,2] for i in ids)+4),min(H,max(st[i,1]+st[i,3] for i in ids)+4)
            mk=cv2.dilate((cm[Y0:Y1,X0:X1]==k).astype(np.uint8),np.ones((3,3),np.uint8)); f[Y0:Y1,X0:X1]=rgba[Y0:Y1,X0:X1]; f[Y0:Y1,X0:X1,3]*=mk; b=bbox(f)
        out.append((f,b,(int(k%cols*cw),int(k//cols*ch)),(cw,ch)))
    return out
def belt_guess(f,b,char):
    ox,oy=int(b[0]),int(b[1]); f=f[oy:int(b[3]),ox:int(b[2])]; r=belt_local(f,(0,0,int(b[2])-ox,int(b[3])-oy),char); return [r[0]+ox,r[1]+oy,r[2]]
def belt_local(f,b,char):
    x0,y0,x1,y1=b; h=y1-y0; cy=y0+h*.458
    if char=='mono':
        w=((f[...,:3].min(-1)>200)&(f[...,3]>200)).astype(np.uint8); w=cv2.morphologyEx(w,cv2.MORPH_CLOSE,np.ones((7,7),np.uint8)); w=cv2.morphologyEx(w,cv2.MORPH_OPEN,np.ones((9,9),np.uint8))
        n,lab,st,cen=cv2.connectedComponentsWithStats(w,connectivity=8)
        if n>1:
            i=max(range(1,n),key=lambda j:st[j,4]); ys,xs=np.where(lab==i)
            if len(xs)>250:
                c=np.cov(np.stack([xs,ys]).astype(np.float64)); ev,vec=np.linalg.eigh(c); vx,vy=vec[:,1]; 
                if vx<0: vx,vy=-vx,-vy
                L=2*np.sqrt(max(ev[1],0)); return [float(xs.mean()+vx*L*.32),float(ys.mean()+vy*L*.32),float(np.degrees(np.arctan2(vy,vx)))]
    row=f[int(cy),:,3]; xs=np.where(row>120)[0]; xs=xs[(xs>=x0)&(xs<x1)]
    return [float(xs.mean())+h*.012 if len(xs) else (x0+x1)/2,float(cy),0.0]
KEYSRC=inspect.getsource(key).encode()
def main():
    cv2.setNumThreads(1)
    name=sys.argv[1]; raw=f'{ROOT}/ArtSource/Characters/{name}'; art=json.load(open(raw+'/art.json',encoding='utf8'))
    char='mono' if art.get('mono') else art.get('chroma','green'); cm=float(json.load(open(f'{ROOT}/Source/Characters/{name}/character.json',encoding='utf8'))['height_cm']); only='--check' in sys.argv; ov={}
    for p in sorted(glob.glob(raw+'/overrides*.json')): ov.update(json.load(open(p,encoding='utf8')))
    cat=json.load(open(f'{ROOT}/Source/Animations/catalog.json')); cat.pop('_doc'); frames={}; pv=f'{ROOT}/build/art_preview/{name}'; os.makedirs(pv,exist_ok=True)
    # One-off gestures live with the fighter and do not become required clips for the rest of the roster.
    for key, clip in art.get('animations', {}).items():
        if key in cat or not isinstance(clip.get('frames'), int) or clip['frames'] < 1:
            raise ValueError(f'Invalid additional animation: {key}')
        cat[key] = clip
    img={j:next((j[:-5]+e for e in ('.webp','.png') if os.path.exists(j[:-5]+e)),None) for j in sorted(glob.glob(raw+'/*.json'))}; jss=[j for j in img if img[j] and not os.path.basename(j).startswith(('overrides','art.'))]
    with ThreadPoolExecutor(3) as ex: keys=dict(zip(jss,ex.map(keyed,[(img[j],char) for j in jss])))
    for js in jss:
        s=os.path.basename(js)[:-5]
        if s.startswith('overrides') or not os.path.exists(raw+f'/{s}.png'): continue
        d=json.load(open(js)); im=Image.open(img[js]); rgba=keys[js]; cells=split(rgba,d['cols'],d['rows'])
        cb=cells[0][1]
        if cb is None: print('!! no calib in',s); continue
        scale=cm*STANCE*PPU/(cb[3]-cb[1])*float(d.get('scale',1)); prev=Image.new('RGB',im.size,(96,100,110)); prev.paste(Image.fromarray(rgba),(0,0),Image.fromarray(rgba[...,3])); dr=ImageDraw.Draw(prev)
        for k,nm in enumerate(d['cells']):
            f,b,(ox,oy),(cw,ch)=cells[k]; dr.rectangle([ox,oy,ox+cw-1,oy+ch-1],outline=(60,64,72)); dr.text((ox+6,oy+4),nm,fill=(255,230,120))
            if nm in ('calib','','-'): continue
            if b is None: print('!! empty',s,nm); continue
            o=ov.get(nm,{}); 
            if o.get('sheet',s)!=s: continue
            an,fr=nm.split('/')
            air=nm in AIR or an in AIR
            low=f[int(b[3]-(b[3]-b[1])*.12):b[3],:,3]; xs=np.where(low>120)[1]; px=(xs.min()+xs.max())/2 if len(xs) else (b[0]+b[2])/2
            belt=belt_guess(f,b,char)
            if air: px=belt[0]; py=max(b[3],belt[1]+cm*.47*PPU/scale)
            else: py=b[3]-2
            if 'pivot' in o: px,py=o['pivot'][0]+ox,o['pivot'][1]+oy
            if 'belt' in o: belt=[o['belt'][0]+ox,o['belt'][1]+oy,o['belt'][2] if len(o['belt'])>2 else 0]
            sc=scale*float(o.get('scale',1))
            dr.line([px-14,py,px+14,py],fill=(0,255,255),width=2); dr.line([px,py-14,px,py+14],fill=(0,255,255),width=2); dr.ellipse([belt[0]-6,belt[1]-6,belt[0]+6,belt[1]+6],outline=(255,60,60),width=3)
            pad=2; x0,y0,x1,y1=max(0,b[0]-pad),max(0,b[1]-pad),min(f.shape[1],b[2]+pad),min(f.shape[0],b[3]+pad); c=f[y0:y1,x0:x1].astype(np.float32)
            al=c[...,3:]/255; pm=np.dstack([c[...,:3]*al,al*255]); w,h=max(1,round((x1-x0)*sc)),max(1,round((y1-y0)*sc))
            r=cv2.resize(pm,(w,h),interpolation=cv2.INTER_AREA if sc<1 else cv2.INTER_CUBIC); ra=np.clip(r[...,3:],0,255); rgb=np.where(ra>1,r[...,:3]/np.maximum(ra/255,1e-3),0)
            frames.setdefault(an,{})[int(fr)]=dict(img=np.dstack([np.clip(rgb,0,255),ra]).astype(np.uint8),pivot=[(px-x0)*sc,(py-y0)*sc],belt=[(belt[0]-x0)*sc,(belt[1]-y0)*sc,belt[2]],back=bool(o.get('back',False)))
        prev.save(f'{pv}/{s}.png')
    miss=[f'{a}/{i}' for a,c in cat.items() for i in range(c['frames']) if i not in frames.get(a,{})]
    print(f'{name}: {sum(len(v) for v in frames.values())} frames, missing {len(miss)}:',' '.join(miss[:200]))
    if only: return
    S=2048; items=[(v['img'].shape[0],a,i) for a,fs in frames.items() for i,v in fs.items()]; items.sort(reverse=True); atl=[Image.new('RGBA',(S,S))]; x=y=2; rowh=0; out={a:[None]*cat[a]['frames'] for a in frames}
    for h,a,i in items:
        v=frames[a][i]; w=v['img'].shape[1]
        if x+w+2>S: x=2; y+=rowh+4; rowh=0
        if y+h+2>S: atl.append(Image.new('RGBA',(S,S))); x=y=2; rowh=0
        atl[-1].paste(Image.fromarray(v['img']),(x,y)); 
        if i<len(out[a]): out[a][i]=dict(atlas=len(atl)-1,rect=[x,y,w,h],pivot=[round(q,1) for q in v['pivot']],belt=[round(q,1) for q in v['belt']],back=v['back'])
        x+=w+4; rowh=max(rowh,h)
    for a in out:   # hold the nearest frame until the missing one is painted
        good=[f for f in out[a] if f]
        out[a]=[f or min(((abs(j-i),j) for j,g in enumerate(out[a]) if g))[1] for i,f in enumerate(out[a])]; out[a]=[out[a][f] if isinstance(f,int) else f for f in out[a]]
    od=f'{ROOT}/Source/Characters/{name}/sprites'; os.makedirs(od,exist_ok=True)
    for p in glob.glob(od+'/atlas_*.webp'): os.remove(p)
    for n,im in enumerate(atl): im.save(f'{od}/atlas_{n}.webp',quality=92,method=4,exact=False)
    json.dump({'schema':1,'px_per_unit':PPU,'anims':out},open(od+'/sprites.json','w'),separators=(',',':')); print('atlases',len(atl))
    if art.get('lettering'):
        import find_patches; find_patches.run(name)
if __name__=='__main__': main()
