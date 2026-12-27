"""Writes the visual fields (layers, ambient, clouds, shafts, props, water, light) of every arena.json.

Collision fields belong to the simulation and are never touched. Run again after arena.json was regenerated.
Usage: python Tools/vfx/arena_visuals.py
"""
import json, os
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "Source", "Arenas")


def layers(p_sky, p_far, p_mid, p_near, **extra):
    out = [{"file": "sky.webp", "parallax": p_sky, "z": -100}, {"file": "far.webp", "parallax": p_far, "z": -90},
           {"file": "mid.webp", "parallax": p_mid, "z": -80}, {"file": "near.webp", "parallax": p_near, "z": -60},
           {"file": "foreground.webp", "parallax": 1.15, "z": 60, "optional": True}]
    for l in out:
        l.update(extra.get(l["file"].split(".")[0], {}))
    return out


V = {
    "Dojo": {
        "layers": layers(0.03, 0.12, 0.26, 0.45, sky={"sway": [16, 80]}),
        "stage_art": [{"file": "stage.webp"}, {"file": "platform.webp"}],
        "clouds": {"count": 5, "y": [-330, -60], "speed": 9, "color": "#fff3e070", "parallax": 0.14, "scale": [0.6, 1.1], "z": -85},
        "shafts": [{"pos": [-760, -820], "angle": -28, "size": [420, 1250], "color": "#ffdf9a3c", "parallax": 0.5, "speed": 0.30},
                   {"pos": [-330, -860], "angle": -26, "size": [260, 1150], "color": "#ffdf9a2e", "parallax": 0.5, "speed": 0.42}],
        "ambient": [{"kind": "petals", "rate": 34, "color": "#ffc3cf", "parallax": 1.0},
                    {"kind": "petals", "rate": 22, "color": "#eeb0bed0", "parallax": 0.5, "z": -50},
                    {"kind": "mist", "rate": 5, "color": "#fff0dc38", "parallax": 0.3, "z": -70, "area": [-1300, 60, 2600, 240]}],
        "light": {"tint": "#fff6ea", "rim": "#ffdb9d", "rim_strength": 0.16, "outline": 0.3, "key": [-0.72, -0.69], "shadow": 0.7, "dust": "#e6d6bd", "reflection": 0.0},
    },
    "Rooftop": {
        "layers": layers(0.02, 0.09, 0.22, 0.42),
        "stage_art": [{"file": "stage.webp"}, {"file": "platform.webp"}],
        "ambient": [{"kind": "city", "rate": 46, "color": "#ffd48ac0", "parallax": 0.12, "z": -85, "area": [-1100, -260, 2200, 420]},
                    {"kind": "rain", "rate": 46, "color": "#a9c4ff50", "parallax": 1.0},
                    {"kind": "mist", "rate": 5, "color": "#8f7ae030", "parallax": 0.3, "z": -70, "area": [-1300, 40, 2600, 260]}],
        "light": {"tint": "#dfe3ff", "rim": "#7fd2ff", "rim_strength": 0.26, "outline": 0.8, "key": [0.72, -0.69], "shadow": 0.6, "dust": "#a9aec6", "reflection": 0.0,
                  "points": [{"pos": [-520, -120], "color": "#ff3f8e", "radius": 420, "energy": 0.30, "flicker": 0.15},
                             {"pos": [560, -160], "color": "#35c8ff", "radius": 460, "energy": 0.28}]},
    },
    "Temple": {
        "layers": layers(0.02, 0.10, 0.24, 0.42),
        "stage_art": [{"file": "stage.webp"}, {"file": "platform.webp"}],
        "clouds": {"count": 6, "y": [-60, 300], "speed": 13, "color": "#ffd9c0a0", "parallax": 0.2, "scale": [0.6, 1.2], "z": -85},
        "shafts": [{"pos": [720, -840], "angle": 30, "size": [460, 1300], "color": "#ffb46a40", "parallax": 0.45, "speed": 0.26}],
        "ambient": [{"kind": "embers", "rate": 24, "color": "#ffb25ad0", "parallax": 1.0},
                    {"kind": "mist", "rate": 8, "color": "#ffe2cc50", "parallax": 0.55, "z": -40, "area": [-1300, 130, 2600, 260]}],
        "light": {"tint": "#fff0e4", "rim": "#ffb36b", "rim_strength": 0.2, "outline": 0.45, "key": [0.75, -0.66], "shadow": 0.7, "dust": "#e3c3a6", "reflection": 0.0},
    },
    "Forest": {
        "layers": layers(0.03, 0.12, 0.26, 0.46),
        "stage_art": [{"file": "stage.webp"}, {"file": "platform.webp"}],
        "shafts": [{"pos": [-520, -860], "angle": -18, "size": [340, 1250], "color": "#e4ffb03c", "parallax": 0.5, "speed": 0.33},
                   {"pos": [210, -880], "angle": -16, "size": [260, 1200], "color": "#e4ffb02c", "parallax": 0.5, "speed": 0.45}],
        "ambient": [{"kind": "leaves", "rate": 20, "color": "#b9cf6a", "parallax": 1.0},
                    {"kind": "fireflies", "rate": 26, "color": "#e6ff9ac0", "parallax": 0.8, "z": -30, "area": [-1100, -420, 2200, 520]},
                    {"kind": "mist", "rate": 7, "color": "#dff5ea48", "parallax": 0.35, "z": -70, "area": [-1300, 40, 2600, 280]}],
        "light": {"tint": "#f3fbea", "rim": "#dcff9e", "rim_strength": 0.16, "outline": 0.5, "key": [-0.5, -0.86], "shadow": 0.7, "dust": "#cbbf98", "reflection": 0.0},
    },
}
for name, vis in V.items():
    p = os.path.join(ROOT, name, "arena.json")
    if not os.path.exists(p):
        print("skip", name); continue
    d = json.load(open(p, encoding="utf8"))
    for k in ("layers", "stage_art", "ambient", "clouds", "shafts", "props", "water", "light"):
        d.pop(k, None)
    d.update(vis)
    head = ["  " + json.dumps(k) + ": " + (json.dumps(v, ensure_ascii=False) if not isinstance(v, list) or not v or not isinstance(v[0], dict)
            else "[\n" + ",\n".join("    " + json.dumps(i, ensure_ascii=False) for i in v) + "\n  ]") for k, v in d.items()]
    open(p, "w", encoding="utf8", newline="\n").write("{\n" + ",\n".join(head) + "\n}\n")
    print("wrote", name)
