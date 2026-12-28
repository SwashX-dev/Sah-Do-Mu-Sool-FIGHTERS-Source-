"""Optional registration proofs from the packed atlas. No change to game files."""
from pathlib import Path
from functools import lru_cache
import sys
import json

from PIL import Image, ImageDraw

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
BASE = ROOT / 'Source' / 'Characters' / HERE.name / 'sprites'
CELL_W, CELL_H, COLS, ROWS = 284, 244, 6, 6


@lru_cache(None)
def load_page(path):
    return Image.open(path).convert('RGBA')


def inspect(folder, bank):
    manifest = json.loads((BASE / (bank+'.json')).read_text(encoding='utf-8'))
    ppu = manifest['px_per_unit']
    poses = [(clip, number, frame) for clip, seq in manifest['anims'].items()
             for number,frame in enumerate(seq)]
    for start in range(0, len(poses), ROWS*COLS):
        block = poses[start:start+ROWS*COLS]
        canvas = Image.new('RGB', (COLS*CELL_W, ((len(block)+COLS-1)//COLS)*CELL_H), '#444a57')
        for n,(anim,idx,frame) in enumerate(block):
            x,y,w,h = frame['rect']
            page = 'weapon.webp' if bank == 'weapon' else 'atlas_%d.webp' % frame['atlas']
            image = load_page(BASE / page).crop((x,y,x+w,y+h))
            tile = Image.new('RGBA', (CELL_W,CELL_H), '#515a68' if n%2 else '#646f79')
            draw = ImageDraw.Draw(tile)
            pivot = frame['pivot']
            def pos(pt):
                return (round(CELL_W/2+(pt[0]-pivot[0])*.85/ppu),
                        round(CELL_H-13+(pt[1]-pivot[1])*.85/ppu))
            left,top = pos((0,0))
            draw.line([(0,CELL_H-13),(CELL_W,CELL_H-13)],'#a8afb5')
            tile.alpha_composite(image.resize((round(w*.85/ppu),round(h*.85/ppu)), Image.Resampling.LANCZOS), (left,top))
            draw.text((6,4),f'{anim}/{idx}',fill='white')
            for at,color in [(pivot,'#32d8ea'), (frame['belt'],'#ff8be9'), (frame['weapon_grips'][0],'#70ff78'),
                             (frame['weapon_grips'][1],'#ffeb60')]:
                u,v = pos(at)
                draw.ellipse((u-3,v-3,u+3,v+3), outline=color,width=1)
            canvas.paste(tile, (n%COLS*CELL_W, n//COLS*CELL_H))
        canvas.save(folder / f'{bank}_{start // (ROWS*COLS)}.png')


if __name__ == '__main__':
    if len(sys.argv) != 2:
        raise SystemExit('Pass an output folder for the optional review grids.')
    dst = Path(sys.argv[1])
    dst.mkdir(exist_ok=True,parents=True)
    for kind in ['sprites','weapon']:
        inspect(dst,kind)
