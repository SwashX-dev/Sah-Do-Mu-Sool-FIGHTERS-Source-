"""Portraits of Mason and Jonathan, cut from their model.png (already transparent).
Usage: python ArtSource/Characters/Jonathan/portraits/build.py     needs pillow, numpy, opencv-python
Output Source/Characters/<Name>/portraits/{select,bust,icon}.webp"""
import os, sys
import numpy as np, cv2
from PIL import Image
sys.dont_write_bytecode = True
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), '..', '..', '..', '..'))
sys.path.insert(0, ROOT + '/Tools/art')
import build_sprites as B

# bust: square crop. head: outline of the head for the icon. patches: the leg patch sits on the right leg, as in the sprites
LOOK = {
    'Mason': dict(select=1330, bust=(292, 72, 757, 537), head=[(400, 60), (650, 60), (640, 200), (620, 250), (610, 284), (598, 300), (581, 313), (566, 323), (540, 326), (512, 317), (494, 298), (484, 276), (440, 250), (400, 200)]),
    'Jonathan': dict(select=1420, bust=(155, 5, 615, 465), head=[(200, 0), (570, 0), (562, 215), (545, 228), (524, 234), (508, 229), (498, 238), (489, 226), (470, 224), (455, 225), (432, 224), (412, 219), (385, 211), (365, 209), (341, 210), (326, 232), (314, 222), (302, 238), (289, 222), (277, 236), (264, 217), (254, 227), (244, 211), (234, 216), (222, 203), (200, 206)],
                     icon=286, patches=[{'hide': [732, 1240], 'cloth': [-28, -130]}, {'show': [157, 1238, 14]}]),
}


def put(img, size, scale, x, y):
    """Resize with premultiplied alpha and place, so the edges stay clean."""
    M = np.float32([[scale, 0, x], [0, scale, y]]); q = img.astype(np.float32); al = q[..., 3:] / 255
    if scale < 1:
        q = cv2.GaussianBlur(np.dstack([q[..., :3] * al, q[..., 3]]), (0, 0), .35 / scale)
    else:
        q = np.dstack([q[..., :3] * al, q[..., 3]])
    q = cv2.warpAffine(q, M, size, flags=cv2.INTER_CUBIC); a = np.clip(q[..., 3:], 0, 255)
    return Image.fromarray(np.dstack([np.clip(np.where(a > 1, q[..., :3] / np.maximum(a / 255, 1e-3), 0), 0, 255), a]).astype(np.uint8))


for name, look in LOOK.items():
    img = np.asarray(Image.open(f'{ROOT}/ArtSource/Characters/{name}/model.png').convert('RGBA')).copy()
    a = np.clip((img[..., 3].astype(np.float32) - 40) / 190, 0, 1) * 255; img[..., 3] = a       # the faint haze around the painting goes
    m = (img[..., 3] > 90).astype(np.uint8); n, lab, st, _ = cv2.connectedComponentsWithStats(m, connectivity=8)
    keep = cv2.dilate((lab == 1 + st[1:, 4].argmax()).astype(np.uint8), np.ones((5, 5), np.uint8)); img[..., 3] *= keep
    whole = img
    if 'patches' in look:
        f = {'img': img, 'belt': [0, 0, 0]}
        whole = B.patches_moved(f, lambda _: f, look['patches'])['img']
    out = f'{ROOT}/Source/Characters/{name}/portraits'; os.makedirs(out, exist_ok=True)
    x0, y0, x1, y1 = B.bbox(whole); s = look['select'] / (y1 - y0)
    put(whole, (1086, 1448), s, 543 - (x0 + x1) / 2 * s, 1434 - y1 * s).save(out + '/select.webp', quality=92, method=6)
    x0, y0, x1, y1 = look['bust']; s = 512 / (x1 - x0)
    put(img, (512, 512), s, -x0 * s, -y0 * s).save(out + '/bust.webp', quality=92, method=6)
    head = img.copy(); head[..., 3] = (head[..., 3] * B.inside(img.shape, [look['head']], 0)).astype(np.uint8)
    x0, y0, x1, y1 = B.bbox(head); s = min(look.get('icon', 246) / (x1 - x0), 250 / (y1 - y0))
    put(head, (256, 256), s, 128 - (x0 + x1) / 2 * s, 128 - (y0 + y1) / 2 * s).save(out + '/icon.webp', quality=92, method=6)
    print(name, 'portraits')
