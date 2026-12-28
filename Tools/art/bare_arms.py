"""Map original layered arm and jersey art onto the pose, retaining the painted
hands, grips, rank, lettering and body behind the shoulders. Offline bake only.
"""
from functools import lru_cache
from pathlib import Path
import cv2
import numpy as np
from PIL import Image

ART = Path(__file__).resolve().parents[2] / "ArtSource/Outfits"
CUTS = ("tank", "sleeveless")
# Deltoid radius and body half-width in atlas pixels, upper arm study, skin
# exposure and warmth. Separate child, light, middle and heavyweight builds.
FIT = {
    "annemarie":    (12.6, 31, 0, 1.05, 1.06),
    "gavin":        (14.8, 34, 0, 1.04, 1.03),
    "isaiah":       (14.4, 33, 0, 1.01, 1.04),
    "jonathan":     (14.1, 34, 0, 1.00, 1.07),
    "jovanni":      (16.0, 36, 2, 1.04, 1.00),
    "kaden":        (16.3, 36, 2, 1.01, 1.02),
    "kyle":         (13.7, 31, 0, 1.04, 1.08),
    "logan":        (13.6, 32, 0, 1.04, 1.03),
    "mason":        (11.9, 29, 0, 1.00, 1.01),
    "mastergeorge": (17.8, 40, 2, 1.01, 0.91),
    "natalie":      (14.3, 34, 0, 1.02, 0.97),
    "noel":         (15.4, 34, 2, 1.00, 1.00),
    "nolan":        (12.6, 30, 0, 1.00, 0.98),
    "owen":         (16.4, 38, 2, 1.01, 1.08),
    "younggeorge":  (17.7, 40, 2, 1.03, 0.96),
}


def clip(a):
    return np.clip(a, 0, 1)


def blend(dst, src, weight):
    return dst + (src - dst) * weight[..., None]


def unit(v):
    return v / max(1., np.linalg.norm(v))


def grow(m, radius=1):
    size = radius * 2 + 1
    element = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (size, size))
    return cv2.dilate(m.astype(np.uint8), element) > 0


def blurred(m, radius):
    return cv2.GaussianBlur(m.astype(np.float32), (0, 0), radius)


def distance(x, y, a, b):
    ax, ay = x - a[0], y - a[1]
    dx, dy = b - a
    t = clip((ax * dx + ay * dy) / max(1, dx * dx + dy * dy))
    return np.hypot(ax - t * dx, ay - t * dy)


@lru_cache(None)
def studies():
    """Parameterize each painted study by its actual contour, not the page
    bounds. Preserve the taper on both sides of the elbow when it flexes."""
    source = np.asarray(Image.open(ART / "arms210.png").convert("RGBA"))
    result = []
    for left, right in ((40, 284), (320, 599), (626, 932), (940, 1230)):
        study = source[111:1151, left:right]
        opaque = study[..., 3] > 190
        lo = opaque.argmax(1).astype(np.float32)
        hi = (right - left - 1 - opaque[:, ::-1].argmax(1)).astype(np.float32)
        mid, radius = (lo + hi) / 2, (hi - lo) / 2
        # Reference landmarks in the new painting: acromion, elbow, wrist.
        rows = np.arange(len(study), dtype=np.float32)
        x = mid[:, None] + (radius[:, None] - 6) * np.linspace(-.95, .95, 96, dtype=np.float32)
        y = np.broadcast_to(rows[:, None], x.shape)
        rgb = cv2.remap(study[..., :3], x, y, cv2.INTER_LINEAR)
        tile = cv2.resize(rgb, (38, 180), interpolation=cv2.INTER_AREA)
        profile = cv2.GaussianBlur(radius[:, None], (1, 41), 8).ravel() / radius.max()
        result.append((tile, profile))
    return result


@lru_cache(None)
def jersey():
    image = np.asarray(Image.open(ART / "jersey210.png").convert("RGBA"))
    return cv2.resize(image, (887, 444), interpolation=cv2.INTER_AREA)


def arm_segment(x, y, a, b, radius, study, forearm):
    """Sample the generated outside/inside painting in a bone-local frame.
    Return the colour and signed distance to the tapered contour in pixels.
    """
    tile, profile = studies()[study]
    direction = unit(b - a)
    length = max(np.linalg.norm(b - a), 1.)
    along = (x - a[0]) * direction[0] + (y - a[1]) * direction[1]
    cross = (x - a[0]) * direction[1] - (y - a[1]) * direction[0]
    # Light comes from the upper left of the illustration even when inverted.
    if direction[1] - .62 * direction[0] < 0:
        cross = -cross
    t = clip(along / length)
    if forearm:
        row = 542 + 497 * t
        width = radius * (.73 - .22 * t)
        before = -along
    else:
        row = 114 + 428 * t - 114 * clip(-along / radius)
        width = radius * (.96 - .27 * t)
        before = np.maximum(-along - .28 * radius, 0) * 1.30
    painted = profile[np.clip(row, 0, 1039).astype(np.int32)]
    width = width * .55 + radius * .49 * painted
    d = width - np.hypot(cross, np.maximum(np.maximum(before, along - length), 0))
    tx = clip(cross / np.maximum(width, 1) * .5 + .5) * (tile.shape[1] - 1)
    tex = cv2.remap(tile, tx, row * ((tile.shape[0] - 1) / 1039), cv2.INTER_LINEAR,
                    borderMode=cv2.BORDER_REPLICATE)
    return d, tex.astype(np.float32), t


def limb(x, y, joints, s, radius, study, shade, warmth, shadow):
    a, b, c = joints[[s, s+2, s+4]]
    upper, upper_rgb, along = arm_segment(x, y, a, b, radius, study, False)
    lower, lower_rgb, fore = arm_segment(x, y, b, c, radius, study+1, True)
    bend = clip((.86 - np.dot(unit(b-a), unit(c-b))) * .7)
    # The near plane of a bent forearm covers the bicep. Terminate its crease
    # before the elbow, so a straight punch has a single unbroken contour.
    seam = clip((fore - .08) * 3.6) * clip((.95 - along) * 3.1) * bend
    weight = clip((lower - upper) * .25 + .5)
    weight = weight + (clip(lower + .5) - weight) * seam
    rgb = blend(upper_rgb, lower_rgb, weight)
    rgb *= 1 - .72 * (seam * clip(1.3 - np.abs(lower)))[..., None]
    rgb *= [shade, shade * warmth, shade * warmth]
    d = np.maximum(upper, lower)
    if shadow:
        # Noel is a living ink silhouette. Match the painted bare shins and
        # hands without turning his new shoulders into pale human skin.
        lum = rgb[..., 1]
        value = 6 + clip((lum - 110) / 80) * 31 + clip((lum - 184) / 26) * 181
        rgb = np.repeat(value[..., None], 3, axis=2)
    ink = np.array([8, 8, 11] if shadow else [41, 20, 19], np.float32)
    rgb = blend(ink, rgb, clip(d - .65))
    return d, rgb, lower, fore, upper


def insignia(x, y, rgba, frame, u, v, width, depth, name):
    """Keep the original studio patch and Taegeuk roundel at their sockets.
    In particular do not treat red, violet or blue cuffs as a patch."""
    r, g, b = rgba[..., :3].astype(np.float32).transpose(2, 0, 1)
    chest = (np.abs(u) < width * 1.06) & (v > -.12 * depth) & (v < depth * .92)
    patch = np.zeros_like(chest)
    for px, py, ax, ay, bx, by in frame.get("patches", []):
        if max(np.hypot(ax, ay), np.hypot(bx, by)) > 78:
            continue
        dx, dy = x - (px - frame["rect"][0]), y - (py - frame["rect"][1])
        det = abs(ax * by - ay * bx)
        if det > 1:
            patch |= (np.abs(dx*by - dy*bx) < det*.56) & (np.abs(dy*ax - dx*ay) < det*.56)
    red = (r > 103) & (g < r*.48) & (b < r*.58)
    blue = (b > 84) & (b > r*1.75) & (b > g*1.22)
    gold = (r > 145) & (g > 97) & (b < .49*g)
    if name == "natalie":
        # On the violet dobok the gold outer ring is more reliable than
        # the tiny red centre. It never shares the lapel's hue. Fill the
        # ring to prevent the jersey from showing through the Taegeuk.
        brass = (r > 130) & (g > 111) & (r < 1.30*g) & (b < .78*g)
        swirl = ((r > 125) & (g < r*.61) & (b < r*.91)) | ((b > 94) & (b > r*1.24) & (b > g*1.03))
        centre = swirl & (blurred(brass, 5) > .065) & chest
        ring = (brass & grow(centre, 9)) | grow(centre, 3)
        contours, _ = cv2.findContours(grow(ring, 2).astype(np.uint8),
                                        cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
        crest = np.zeros_like(r, np.uint8)
        for contour in contours:
            if cv2.contourArea(contour) >= 56:
                cv2.fillConvexPoly(crest, cv2.convexHull(contour), 1)
        return patch | (crest > 0)
    seeds = (red | blue | gold) & chest
    if name in ("younggeorge", "mastergeorge", "annemarie"):
        if name in ("younggeorge", "mastergeorge"):
            # The long red lapel has the same dye as the lettering patch.
            # The roundel contains a blue arc and the name patch contains
            # a vertical run of white glyphs surrounded by dense red ink.
            white = (np.minimum(np.minimum(r, b), g) > 164) & chest
            text = white & (blurred(red, 4.0) > .34) & (v > depth*.10)
            seeds &= grow(blue & chest, 5) | patch | grow(text, 5)
        else:
            # Distinguish the short blue arc from Anne Marie's long lapel.
            white = (np.minimum(np.minimum(r, b), g) > 144) & chest & ~((r > g*1.09) & (g > b*1.11))
            seeds &= (grow(white, 5) & grow(red, 6)) | patch
    badge = grow(seeds, 2) & chest
    badge = cv2.morphologyEx(badge.astype(np.uint8), cv2.MORPH_CLOSE,
                             cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (11, 11))) > 0
    if name in ("younggeorge", "mastergeorge", "annemarie"):
        # Find the roundel by the radial run of white around a red centre.
        # A long coloured lapel has no such rim.
        rim = (np.minimum(np.minimum(r, b), g) > 132) & (np.abs(r-b) < 47)
        seeds = red & (blurred(rim, 4) > .18) & chest
        logo = grow(seeds, 6) & grow(rim, 2)
        badge = (badge & (grow(patch, 2) | grow(text, 4))) if name in ("younggeorge", "mastergeorge") else (badge & grow(patch, 2))
        badge |= cv2.morphologyEx(logo.astype(np.uint8), cv2.MORPH_CLOSE,
                                  cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (11, 11))) > 0
        # Include the bottom of the ring, even when its arc crosses a
        # white highlight or the sleeve ends in a similar colour.
        return patch | badge | grow(seeds, 3) | (grow(badge, 5) & grow(rim, 1))
    return patch | badge | (grow(badge, 4) & (np.minimum(r, b) > 105) & chest)


def tailor(rgba, name, frame, rig, joints):
    """One shared arm composition for the two separate garments."""
    radius, half, study, shade, warmth = FIT[name]
    shadow = name == "noel"
    j = joints.copy()
    adjustments = rig.get("arm_adjustments", {})
    for index, point in adjustments.items():
        if index.isdigit():
            j[int(index)] = point
    sc = (j[11] + j[12]) * .5
    belt = np.asarray(frame["belt"][:2], dtype=np.float32)
    depth = max(np.linalg.norm(belt - sc), 2.9 * radius)
    down = unit(belt - sc)
    side = np.array([down[1], -down[0]])
    span = abs(np.dot(j[12] - j[11], side))
    width = np.clip(.46 * span, .84 * half, 1.08 * half)
    back = frame.get("back", False)
    # Limit the raster work to the vicinity of the original sleeves.
    h, w = rgba.shape[:2]
    x0, y0 = np.maximum(np.floor(j[11:17].min(0) - 3.5*radius), 0).astype(int)
    x1, y1 = np.minimum(np.ceil(np.maximum(j[11:17].max(0), belt) + 3.5*radius), [w, h]).astype(int)
    box = np.s_[y0:y1, x0:x1]
    src = rgba[box]
    y, x = np.mgrid[y0:y1, x0:x1].astype(np.float32)
    u = (x - sc[0])*side[0] + (y - sc[1])*side[1]
    v = (x - sc[0])*down[0] + (y - sc[1])*down[1]
    def marked(field):
        area = np.zeros_like(x, np.uint8)
        vertices = adjustments.get(field)
        if vertices:
            cv2.fillPoly(area, [np.int32(vertices) - [x0, y0]], 1)
        return area > 0

    # In a deep wind-up the far arm passes behind the torso. In an
    # overhead reach the face passes between the two forearms.
    rear = adjustments.get('rear')
    overhead = 'reach' in adjustments
    # In a tuck, inverted dodge or one-frame sweep an arm can pass in
    # front of a thigh. Explicitly ordered joints supersede the depth guess.
    crossing = adjustments.get('front', False)
    between = marked('reach')
    a = src[..., 3] / np.float32(255)
    rgb = src[..., :3].astype(np.float32)
    r, g, b = rgb.transpose(2, 0, 1)
    alpha = a > .01
    nose = np.hypot(x - j[0, 0], y - j[0, 1])
    # Keep the painted chin and curls. A raised elbow can cross in front
    # of either, so a face-sized rectangular exclusion is too large.
    ears = (j[7] + j[8]) * .5
    skull = .38 * j[0] + .62 * ears - down * radius * .7
    face = (np.hypot(x - skull[0], y - skull[1]) < radius*1.85) & (v < -radius*.95)
    hair = (nose < radius*(5.6 if name in ("jonathan","nolan","isaiah","natalie") else 3.4)) & (v < -radius*.60)
    hair &= (r > b*1.22) & (r > g*1.04) & (r < g*2.5) & (r-b > 6) & (g < 108)
    skin = (r > 90) & (g > 43) & (r > g*1.09) & (g > b*1.10) & (r < g*2.1) & (a > .35)
    if shadow:
        skin[:] = False
    insignia_mask = insignia(x, y, src, frame, u, v, width, depth, name)
    weapon = rig["_weapon_mask"][box]
    if adjustments.get('spear'):
        # Violet cuff pixels inside the source weapon's large colour
        # mask sit just beyond either edge of the straight spear shaft.
        shaft = y + .356*(x-240)
        cuff_box = (x > 218) & (x < 269) & (y > 123) & (y < 161)
        weapon = np.where(cuff_box, (shaft > 142) & (shaft < 154), weapon)
    hair = grow((blurred(hair, 1.7) > .40) & (v < -radius*1.10), 2)
    if shadow:
        # With no skin hue to isolate Noel's face, follow his white eye
        # and the manually marked head through reversals and rolls.
        eyes = rig.get("head", j[0])
        face = np.hypot(x - eyes[0], y - eyes[1]) < 1.94*radius
    reserve = marked("keep")
    protect = weapon | insignia_mask | reserve
    # The collar can pass behind the neck, but not through the jaw.
    jaw = (skin & (nose < radius*2.3)) | (face & (v < -radius*1.5))
    if shadow:
        jaw |= face
    # Suppress stray slivers of lapel in the centre of the jersey neck.
    # A hand held at the chin has its own, separate mask.
    throat = (face & (v < -radius*1.33)) | (skin & (nose < radius*3.45) & (v < .44*radius))
    throat |= grow(skin & (nose < radius*2.43) & (v < -1.05*radius))
    if overhead:
        throat = between | (throat & skin)
    if rear:
        throat |= (nose < radius*2.27) & (v < -.32*radius)
    if shadow:
        throat |= face
    hand_mask = np.zeros_like(alpha)
    # Expand any ink directly touching the painted weapon without protecting
    # a whole bounding polygon around a hand.
    if weapon.any():
        protect |= grow(weapon, 1) & (r < 85)
        for polygon in frame.get("weapon_regions", []):
            area = np.zeros_like(a, np.uint8)
            vertices = np.rint(np.asarray(polygon) - [x0, y0]).astype(np.int32)
            cv2.fillPoly(area, [vertices], 1)
            protect |= (area > 0) & grow(weapon, 7)
    if back:
        protect |= (np.abs(u) < width * .89) & (v > 0) & (v < depth) & (g > 138) & (b > 125)
    legs = np.minimum.reduce([distance(x, y, j[hp], j[kn]) for hp, kn in ((23,25),(24,26),(25,27),(26,28))])
    waist = (np.abs(v-depth) < radius*.70) & (np.abs(u) < half*1.20)
    spine = (j[23] + j[24]) * .5 - sc
    lean = np.clip(np.dot(spine, side), -half*.65, half*.65)
    local_u = u - lean * clip(v / depth)
    # Preserve a solid shoulder girdle and allow the hip to turn without
    # trimming through it. Use the head-and-hip centre, not the belt knot.
    under_arm = np.abs(local_u) < half * (1.12 + .04 * clip(v / depth))
    hips = ((np.abs(local_u) < half*1.4) & (v > depth*.96)) | (legs < 2.04*radius)
    torso = (under_arm & (v > -radius*.84) & (v < depth*1.28)) | hips
    # The near arm can cross the chest. The far arm goes behind it when
    # turned sideways. Use landmark confidence to suppress occluded limbs.
    near = 11 if back else 12
    limbs = []
    soft_skin = blurred(skin, 1.65)
    head_shield = face | hair | jaw
    warm_hand = np.zeros_like(a)
    for s in (23-near, near):
        d, color, lower, t, upper = limb(x, y, j, s, radius, study, shade, warmth, shadow)
        wrist = np.hypot(x-j[s+4, 0], y-j[s+4, 1])
        arm = np.minimum(distance(x, y, j[s], j[s+2]), distance(x, y, j[s+2], j[s+4]))
        if shadow:
            hand_mask |= (wrist < radius*(3.35 if crossing else 1.48)) & (t > .89)
        else:
            hand = skin & (wrist < radius*2.3) & (t > .76)
            hand_mask |= grow(hand) & (t > .79)
        warm_hand = np.maximum(warm_hand, clip((t-.29)*2.6) * clip((wrist-radius*2.5)*-.3))
        hand_mask |= (soft_skin > .22) & (wrist < radius*1.3) & (t > .79)
        # Old sleeves roll up at a different point on each forearm. Overlap
        # the skin on either side of that boundary, under the foreground hand.
        if not shadow:
            painted = skin & (lower > -radius*.67) & (t > .08)
            core = blurred(painted, 1.2)
            color = blend(color, rgb, clip((t-.28)*3.7)*clip(core*2.1-.15)*skin)
        visible = np.ones_like(alpha)
        if s != near and span < width*.77:
            visible &= (np.abs(u) > width*.54) | (v < -radius*.62) | (lower > 0)
        confidence = rig["landmarks"][s+2][2]
        if str(s+2) in adjustments:
            confidence = 1.
        if confidence < .58 and str(s+2) not in rig.get("points", {}):
            visible &= (np.abs(u) > width*.89) | (v < -radius*.82) | (lower > 0)
        # An arm can be hidden by a planted leg in a sweep or a tuck.
        visible &= (legs > 1.32*radius) | (arm < .47*legs)
        visible &= (arm < radius*2.38)
        front = s == near and confidence > .5
        if front:
            visible &= ~head_shield | (v > -.4*radius) | ((d > 0) & (arm < radius*.94))
        else:
            visible &= ~((hair | (jaw & (nose < radius*1.80))) & (v < -.32*radius))
        if shadow:
            visible &= ~face | (front & (lower > 1.))
        if overhead:
            visible = ~between if s != near else np.ones_like(alpha)
            if s != near:
                d = np.maximum(d, np.where(marked('cover') & (arm < radius*1.5), -.5, -100))
        if rear:
            visible = (x < j[12,0]+.4*radius) if s != near else np.ones_like(alpha)
        if crossing:
            visible = ~face | (lower > 0)
        limbs.append((d, color, visible, arm, lower, t, upper))
    arm_dist = np.minimum(limbs[0][3], limbs[1][3])
    # Only remove cloth outside the torso. Keep the existing trouser outline,
    # the waist and any foreground body parts. Never erase disconnected paint.
    protect |= hand_mask
    head = (nose < radius*2.80) & (v < -.74*radius) & (arm_dist > radius*.88)
    # Use connected paint behind the limb. A loose corner of a cuff or a
    # folded sleeve is narrower than either the chest or the thigh.
    # A broad region of continuous cloth behind a bent elbow may extend
    # beyond the shoulder span (crouch / knee guard). Preserve its full arc.
    field = cv2.distanceTransform(alpha.astype(np.uint8), cv2.DIST_L2, 5)
    regional = (field > 1.54*radius) & (arm_dist > 1.27*radius)
    body_core = cv2.distanceTransform((~regional).astype(np.uint8), cv2.DIST_L2, 5)
    behind = (body_core < radius*1.67) & (arm_dist > radius*1.21)
    body = (torso | behind | head | waist | (arm_dist > radius*2.22)) & alpha
    k = int(round(radius * .68))
    body = cv2.morphologyEx(body.astype(np.uint8), cv2.MORPH_OPEN,
                            cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (2*k+1, 2*k+1))) > 0
    # Taper forearm openings into the actual wrist. Do not preserve the
    # original rolled cuff inside the elbow when the forearm is extended.
    uncut = protect | hair | (jaw & (arm_dist > radius*.78)) | (arm_dist > radius*3.23)
    uncut |= grow(skin & ((warm_hand > .94) | (arm_dist > radius*1.50)))
    # The far hand may be entirely behind the head. Retain all the host
    # paint in that area and let the visible arm composite in front of it.
    uncut |= head_shield | ((nose < radius*2.38) & (v < -.75*radius))
    if overhead:
        # A marked silhouette is more precise than the automatic face
        # guard. Clip any old fabric protruding from a raised elbow.
        over_head = (v < -.79*radius) & (arm_dist < 2.08*radius)
        edges = (x < j[12,0] - .79*radius) | (x > j[11,0] + .85*radius)
        trim = (over_head & edges) | marked('trim')
        trim &= ~(between | grow(skin, 1) | hair | protect)
        body[trim] = False
        uncut[trim] = False
        uncut |= between
    keep = clip((blurred(body, 2.3)-.47)*5.2)
    keep = np.maximum(keep, clip((arm_dist-radius*2.26)/4. + .5) * clip((field-1.0)/6.))
    keep = np.maximum(keep, clip((soft_skin-.15)*4.) * warm_hand)
    clean = a * np.maximum(keep, uncut)
    if rear:
        # Preserve the second hand and the trouser behind it. Loose cuffs
        # on the two arms can overlap before the shoulders separate.
        outline = rear + .44*(j[13,1]-y)
        arc = .44 * (j[12,0]-x) + j[12,1] - 1.02*radius
        trim_rear = ((x < outline) & (y < adjustments['trouser'])) | ((y < arc) & (x < j[12,0]))
        trim_rear &= (y > min(j[13,1], j[14,1]) - radius*2.06)
        trim_rear |= marked('trim')
        clean = np.where(trim_rear & ~(weapon | reserve | grow(skin,1) | hand_mask | hair | waist), 0, a)
        uncut |= ~trim_rear
    if overhead:
        clean[trim] = 0
    edge_trim = marked('edge') & ~(weapon | hand_mask | reserve | face | jaw)
    if rear:
        # Round the back of the shoulder where the two arms separate.
        edge_trim |= (x < j[12,0]-.18*radius) & (y < j[12,1]) & ~(reserve | hand_mask | skin | hair)
        edge_trim &= (y > j[12,1]-2.85*radius)
        edge_trim &= ~face
    clean[edge_trim] = 0

    cloth = rgb.copy()
    if name == 'isaiah' and back:
        # Keep the curved back lettering as the torso turns but let the
        # shoulder cover the diagonal highlight on the old folded sleeve.
        protect &= ~(insignia_mask & ~weapon & ~hand_mask & (b > r*.83))
    if name == 'natalie' and weapon.any():
        # The spear's polygon also contains a sliver of violet cuff.
        purple = (b > g*1.42) & (r < b*1.36) & (b > 53) & (arm_dist < 1.55*radius)
        protect &= ~(purple & ~weapon & ~hand_mask)
        if adjustments.get('spear'):
            clean[cuff_box & ~weapon & ~hand_mask & (shaft > 139)] = 0
            protect[cuff_box & ~weapon & ~hand_mask] = False
    # Both garments share original belt, patches and hands, but their shoulder
    # openings differ. The sleeveless dobok keeps the existing wrap and trim.
    neck_mask = protect | hair | throat | (waist & (v > depth - radius*.47))
    # Keep the inside of the neck clean where a hidden logo socket
    # overlaps an open lapel. Never mask blank surrounding cloth.
    neckline = (v < radius*.34) & (np.abs(local_u) < half*.42)
    neck_mask &= ~(neckline & insignia_mask & (r < 95) & ~weapon & ~hand_mask & ~hair & ~throat)
    if rear:
        neck_mask |= (v > depth*.84) | (x < rear+8) | (v < -.8*radius)
    if name == "isaiah" and back:
        neck_mask |= (v > -.8*radius) & (v < depth*.95) & (np.abs(local_u) < width*1.15)
    # Neck and binding sit underneath a raised forearm.
    neck_mask |= skin & (arm_dist < radius*1.31) & (np.abs(u) > width*.23)
    if name == 'natalie':
        # The old violet lapel may cross a bounding contour of the badge.
        # Leave only the gold border and its red-blue centre in the knit.
        violet = (b > 44) & (r > 41) & (b > g*1.30) & (r < b*1.38) & (r > b*.72)
        neck_mask &= ~(grow(violet) & ~weapon & ~skin & (v > -.86*radius))
    if back:
        neck_mask |= (v > 0) & (v < depth*.92) & (np.abs(local_u) < width*.87)
    tank = jersey_panel(rgb, local_u, v, half*1.13, depth, radius, name, back, span,
                        neck_mask, shade, warmth)
    if name == "kyle" and not back:
        cloth = lapel(rgb, u, v, width, depth, protect | skin | waist)
    # A high guard or a straight overhead reach places a cuff against
    # the face. Continue the arm study across the residual cuff edge.
    raised = (v < -radius*.84) & ~skin & ~hair if not shadow else np.zeros_like(alpha)
    raised = raised & ((b > g*1.08) | (g < 61) | (r > g*2.3))
    cuff = np.zeros_like(alpha)
    if name in ("mastergeorge", "younggeorge", "natalie"):
        trim = (r > 85) & ((r > g*2.15) if name != "natalie" else (b > g*1.45) & (r < b*1.38))
        cuff = grow(trim, 1) & ((np.abs(u) > width*1.23) | (v < -radius*1.35)) & (v < depth*1.13)
    raised |= cuff
    fringe = np.minimum(1, a + .83*(blurred(alpha, 1.6) > .21))
    output = {}
    for cut, body in (("tank", tank), ("sleeveless", cloth)):
        result = body
        opacity = clean.copy()
        for order, (d, color, visible, arm, lower, t, upper) in enumerate(limbs):
            allowed = visible & ~protect & (~waist | (lower > 0) | (d > 2))
            if rear or overhead or crossing:
                allowed = visible & ~protect
            # A chest print sits underneath the moving arm, including the
            # foreground of a tight guard and a reach across the chest.
            if order == 1 or span > .82*half or rear:
                allowed |= (d > 0) & visible & ~weapon & ~hand_mask & ~reserve & ~waist
            if adjustments.get('guard') and order == 1:
                allowed |= (lower > 0) & ~hand_mask & ~weapon
            if name == 'isaiah' and back:
                allowed |= (d > 0) & ~weapon & ~hand_mask & ~reserve & ~face
            # Keep the inner strip of the cap under the jersey binding.
            if span > half*1.40 and cut == "tank" and not (rear or overhead or crossing):
                strap = (np.abs(local_u) < half*.62) & (np.abs(v) < radius*.86)
                allowed &= ~strap | (lower > 0) | (upper > .23*radius)
            # Blend a narrow contour fringe into the old ink to prevent
            # clipping the tip of a moving elbow against the source sleeve.
            extend = raised & allowed & (d > -radius*np.where(cuff, .76, .38)) & (clean > .6)
            if adjustments.get('spear'):
                extend |= cuff_box & ~weapon & (d > -radius*.54) & (shaft > 132) & (shaft < 148) & alpha
            if rear:
                extend[:] = False
            if overhead:
                extend = marked('cover') & allowed & ~between & (d > -radius*.97) & alpha
                extend &= (arm < arm_dist+.01)
            if extend.any():
                # Propagate the nearest painted skin into the old cuff
                # instead of sampling transparent pixels outside the study.
                _, source = cv2.distanceTransformWithLabels((d < 2).astype(np.uint8),
                    cv2.DIST_L2, 5, labelType=cv2.DIST_LABEL_PIXEL)
                palette = np.vstack([np.zeros((1,3),np.float32), color[d >= 2]])
                if palette.shape[0] > 1:
                    fill = extend & (d < 1.5)
                    color = color.copy()
                    color[fill] = palette[source[fill]] * .84
            weight = np.maximum(clip(d+.5), extend) * allowed
            if not (rear or overhead or crossing):
                weight *= fringe
            if rear and order == 0:
                weight *= clip((j[12,0]+.4*radius-x)/6)
            if overhead and order == 1:
                weight *= 1 - (between & (d < .25*radius))
            if overhead and order == 0:
                weight *= 1 - clip(blurred(between, .62)*1.25)
            result = blend(result, color, weight)
            opacity = np.maximum(opacity, weight)
        # Any tassel of old sleeve left completely detached by the new
        # silhouette is discarded. Preserve weapon markings and smoke.
        _, labels, stats, _ = cv2.connectedComponentsWithStats((opacity > .32).astype(np.uint8))
        scrap = (stats[:, 4] < radius**2 * 1.8)
        scrap[0] = False
        scrap[np.unique(labels[weapon | (arm_dist > 3.20*radius)])] = False
        opacity[scrap[labels]] = 0
        # Round the underarm and soften steps where the overlap mask
        # meets the new skin. Adjacent torso/leg pixels remain untouched.
        contour = clip((blurred(opacity, 1.63)-.38)*4.1)
        mix = clip((radius*2.96 - arm_dist)*.34) * ~uncut
        opacity += (contour-opacity)*mix
        # A sleeve between a folded arm and the torso is an interior
        # overlap. Do not punch through the foreground when the fold turns.
        _, void = cv2.connectedComponents((opacity < .35).astype(np.uint8))
        exterior = np.zeros(int(void.max())+1, bool)
        exterior[np.unique(void[a < .2])] = True
        interior = (void > 0) & ~exterior[void]
        interior &= ~edge_trim
        if rear:
            interior &= ~trim_rear
        opacity[interior] = a[interior]
        if overhead:
            opacity[reserve] = a[reserve]
            # Small remnants tight against the face are groomed as
            # hair, behind the foreground arm. They have the same dye
            # as the lapels, even where they cross the brow.
            if name in ('natalie', 'younggeorge'):
                colored = (result[..., 2] > result[..., 1]*1.38) if name == 'natalie' else (result[..., 0] > result[..., 1]*2.5)
                strand = colored & (v < -.74*radius) & (y > j[0,1]-2.0*radius)
                result[strand] = np.float32([46, 26, 23])
        # An insignia stitched into a turned torso must stay on the fabric,
        # behind the shoulder. Reposition from the fighter's own painting.
        if 'crest' in adjustments:
            px, py, w0, h0, dx, dy = adjustments['crest']
            patch = rgba[py:py+h0,px:px+w0,:3].astype(np.float32)
            area = np.s_[dy-y0:dy-y0+h0,dx-x0:dx-x0+w0]
            keep_patch = (patch[...,0] > 85) & (patch[...,1] > 51) & (patch[...,2] < .8*patch[...,1])
            result[area] = blend(result[area], patch, keep_patch)
        edge = cv2.erode(opacity.astype(np.float32), np.ones((3, 3), np.uint8))
        ink = (1-edge) * clip((2.08*radius-arm_dist)*.5) * (~protect)
        result = blend(result, np.float32([18, 13, 16]), ink*.89)
        out = rgba.copy()
        out[box] = np.clip(np.dstack((result, 255 * opacity))+.5, 0, 255).astype(np.uint8)
        output[cut] = out
    return output


def jersey_panel(rgb, u, v, width, depth, radius, name, back, span, saved, shade, warmth):
    """Sample the front/back knit in torso coordinates, keeping the chest
    print and belt. Open a round, bound neckline under the chin."""
    z = v / depth
    offset = width * (.065 if not back else 0) * clip(1 - 2*z)
    wide = width * (1.06 - .16 * clip(z))
    tx = (u - offset) / wide
    ty = (v + radius*1.12) / (depth + radius*1.12)
    sample = cv2.remap(jersey(), (tx * 247 + (1250 if back else 521))*.5,
                        (ty * 845 + 19)*.5, cv2.INTER_LINEAR)
    material = sample[..., :3].astype(np.float32) * [1.22, 1.32, 1.53]
    panel = (np.abs(tx) < 1.09) & (ty > -.12) & (ty < .95) & ~saved
    base = np.float32([30, 36, 46])
    content = blend(base, material, sample[..., 3] / 255.)
    result = blend(rgb, content, panel * .98)
    if not back and span > width*.75:
        # The scoop follows the camera turn, and stops before the badge.
        rise = clip((-v/radius-.2)*.76)
        opening = np.hypot((u-offset) / (width*(.38-.15*rise)), np.maximum(v+radius*.42, 0) / (radius*1.58))
        skin = np.array([246, 169, 117], np.float32) * [shade, warmth, warmth]
        if name == "noel":
            skin = np.float32([19, 19, 20])
        neck = skin * (.88 + .12 * clip((v + radius*.42)/radius))[..., None]
        neck *= (1-.13*clip((u-offset)/width*3))[..., None]
        clavicle = clip(1.05 - np.abs(v - radius*.26 + .33*np.abs(u-offset)))
        neck *= (1 - .13*clavicle)[..., None]
        binding = np.float32([131, 147, 167])
        result = blend(result, np.float32([24, 26, 32]), clip((1.26-opening)*10) * panel)
        result = blend(result, binding, clip(1.45 - np.abs(opening-1.09)*14) * panel)
        result = blend(result, neck, clip((1-opening)*11+.5) * panel)
        # Outer binding follows the armhole to the underarm. It remains
        # visible even at game scale on dark stages.
        hem = (np.abs(u) - width * (.56 + .12 * clip(z*3.4)**2))
        rib = clip(1.48 - np.abs(hem)) * clip((.40-z)*12)
        result = blend(result, binding, rib * panel * .86)
    return result


def lapel(rgb, u, v, width, depth, saved):
    """Kyle wears a quarter zip in the source. Give him crossed dobok lapels
    like the rest of the class without overwriting his gold chest crest."""
    a = (u / width) - .09
    b = v / depth
    panel = (np.abs(a) < .63) & (b < .90) & (b > -.24) & ~saved
    result = blend(rgb, np.float32([33, 32, 39]), panel * .88)
    neck = np.abs(a) + .79*b - .23
    result = blend(result, np.float32([225, 143, 103]), clip(.5 - 32*neck)*panel)
    for sign in (1, -1):
        band = np.abs(sign * a + .79*b - .32)
        mask = panel & ((b < .45) if sign < 0 else True)
        result = blend(result, np.float32([10, 10, 15]), clip((.17-band)*30)*mask)
        result = blend(result, np.float32([77, 76, 84]), clip((.12-band)*30)*mask)
    return result


def coverage(src, name, rig):
    """Skin pixels over the chest, including the painted hand. Restrict the
    colour test to the joint envelope to avoid hair, lettering and brass.
    Noel's silhouette has no hue, so use his narrower anatomical profile.
    """
    j = np.asarray(rig["landmarks"], np.float32)[:, :2].copy()
    for field in ("points", "arm_adjustments"):
        for k, xy in rig.get(field, {}).items():
            if k.isdigit():
                j[int(k)] = xy
    radius = FIT[name][0]
    envelope = np.zeros(src.shape[:2], np.uint8)
    shadow = name == "noel"
    hands = np.zeros_like(envelope) if shadow else None
    for s in (11, 12):
        a, b, c = np.rint(j[[s, s+2, s+4]]).astype(int)
        if shadow:
            cv2.circle(envelope, a, round(radius*.86), 255, -1)
            cv2.line(envelope, a, b, 255, round(radius*1.36))
            cv2.line(envelope, b, c, 255, round(radius*1.09))
            palm = np.rint(c + unit(c-b)*radius*.56).astype(int)
            cv2.line(hands, c, palm, 255, round(radius*1.79))
            cv2.circle(hands, palm, round(radius*.99), 255, -1)
        else:
            cv2.line(envelope, a, b, 255, round(radius*2.43))
            cv2.line(envelope, b, c, 255, round(radius*2.05))
            cv2.circle(envelope, c, round(radius*2.04), 255, -1)
    r, g, b, a = src.astype(np.float32).transpose(2, 0, 1)
    if not shadow:
        skin = (r > 90) & (g > 36) & (r > g*1.07) & (g > b*1.045) & (r < g*2.50) & (b > g*.32)
        envelope[~skin] = 0
    else:
        head = np.zeros_like(envelope)
        center = np.rint(rig.get('head', j[0])).astype(int)
        cv2.circle(head, center, round(radius*1.58), 255, -1)
        envelope[head > 0] = 0
    hidden = (a < 140) | rig['_weapon_mask']
    envelope[hidden] = 0
    if shadow:
        hands[hidden] = 0
        # Separate palm coverage enables full-sleeve custom shadow fighters
        # to use the same sheet without tinting the painted fabric.
        bare = np.maximum(envelope, hands)
        # The cuff plane cuts across the wrist. Trim just the green
        # full-sleeve channel there, retaining the full bare forearm.
        yy, xx = np.nonzero(hands)
        palm_region = np.zeros(len(yy), bool)
        for s in (11, 12):
            b, c = j[[s+2, s+4]]
            axis = unit(c-b)
            along = (xx-c[0])*axis[0] + (yy-c[1])*axis[1]
            palm_region |= (along > -.22*radius) & (np.hypot(xx-c[0], yy-c[1]) < radius*2)
        hands[yy[~palm_region], xx[~palm_region]] = 0
        return np.dstack([bare, hands, np.zeros_like(hands)])
    return envelope
