"""Generates every sound effect into Source/Audio/SFX. Usage: python make_sfx.py [name ...]"""
import sys
import pathlib
from concurrent.futures import ProcessPoolExecutor
from dsp import *
from instruments import *

OUT = pathlib.Path(__file__).resolve().parents[2] / "Source/Audio/SFX"


# ---------------------------------------------------------------- building blocks
def noise(r, sec): return r.standard_normal(ns(sec))


def pad_to(x, sec):
    return np.concatenate([x, np.zeros(max(0, ns(sec) - len(x)))])


def swish(r, sec, f0, f1, f2, peak, width=.55, sharp=2.0):
    """air movement: noise band whose centre rises to f1 at `peak` and falls to f2"""
    def m(t, f):
        u = t / peak; d = (t - peak) / (sec - peak)
        c = np.where(t < peak, f0 * (f1 / f0) ** np.clip(u, 0, 1), f1 * (f2 / f1) ** np.clip(d, 0, 1))
        e = np.where(t < peak, np.clip(u, 0, 1) ** sharp, np.clip(1 - d, 0, 1) ** 1.8)
        return (logbump(f, c, width) + .22 * logbump(f, c * 2.6, .5)) * e
    return tf_noise(sec, m, r, 512)


def flap(r, sec, rate=34, f=1500, tau=.09):
    """cloth: irregular noise grains"""
    n = ns(sec); g = np.zeros(n); t = 0.0
    while t < sec * .9:
        add(g, decay(ns(.03), r.uniform(.004, .011), .0015), t, r.uniform(.35, 1) * np.exp(-t / tau)); t += r.exponential(1 / rate) + .004
    return bp(r.standard_normal(n), f * .45, f * 2.6, 1) * g


def thud(sec, f1, f0, tau, dec, drive=1.5):
    n = ns(sec); return sat(sweep(n, f1, f0, tau, .6) * decay(n, dec, .0012), drive)


def wood(r, sec, base, dec=.05, bright=.3):
    n = ns(sec)
    return modal(n, base, [1, 1.58, 2.24, 2.92, 4.1, 5.6], [1, .7, .55, .35, .22 * (1 + bright), .15 * (1 + bright)], [dec, dec * .8, dec * .6, dec * .45, dec * .3, dec * .2], .05, .006, r)


def room(x, r, rt=.45, wet=.16, bright=4500):
    """short stereo space so nothing sounds pasted on"""
    ir = make_ir(r, rt, .004, bright, 9)
    x = fade(x, 0, .02); y = conv(x, ir); d = np.stack([x, x], 1) if x.ndim == 1 else x
    y[:len(d)] = y[:len(d)] * wet * 2.2 + d
    return y


def impact(r, w):
    """w: 0..1 weight. transient + cloth snap + body + wood crack + low end + tail"""
    sec = .28 + .55 * w; n = ns(sec); x = np.zeros(n); j = lambda a, b: r.uniform(a, b)
    add(x, bp(noise(r, .02), 1800, 7500) * decay(ns(.02), .0022, .0002), 0, .75)
    add(x, bp(noise(r, .09), 700, 4200, 1) * decay(ns(.09), .010 + .008 * w, .0004), .0005, 1.35)      # cloth snap
    add(x, bp(noise(r, .2), 170, 720, 1) * decay(ns(.2), .024 + .028 * w, .001), 0, 1.35 + 1.5 * w)                # flesh
    add(x, thud(sec, 260 * j(.92, 1.08) - 60 * w, 92 * j(.95, 1.05) - 34 * w, .016 + .012 * w, .055 + .10 * w), 0, .62 + .12 * w)
    add(x, wood(r, .2, 330 * j(.9, 1.12) - 90 * w, .022 + .02 * w), .001, .24 + .42 * w)
    if w > .5: add(x, thud(sec, 120, 41 * j(.96, 1.05), .05, .20 + .16 * w, 2.0), .002, .42 * w)
    add(x, flap(r, min(sec, .3), 45, 1300, .07), .025, .28)
    return room(sat(x, 1.5), r, .32 + .5 * w, .10 + .09 * w, 3800)


def chord(notes, step=.05, orn="", dur=1.6, bright=.6):
    x = np.zeros((ns(step * len(notes) + dur + .1), 2))
    for i, m in enumerate(notes):
        add(x, pan2(pluck(m, i % 3, orn if i == len(notes) - 1 else "", dur, bright), -.4 + .8 * i / max(1, len(notes) - 1)), i * step, .8)
    return x


def mixs(sec, *parts):
    """parts: (signal, at, gain[, pan])"""
    x = np.zeros((ns(sec), 2))
    for p in parts:
        s = fade(p[0], 0, min(.012, len(p[0]) / SR * .3))            # no layer may end on a step
        if s.ndim == 1: s = pan2(s, p[3] if len(p) > 3 else 0)
        add(x, s, p[1], p[2])
    return x


# ---------------------------------------------------------------- the sounds. f(r, i) -> audio
def whoosh_light(r, i):
    s = r.uniform(.9, 1.15); x = swish(r, .24, 700 * s, 2300 * s, 1000 * s, .07)
    return room(x + .35 * pad_to(flap(r, .2, 40, 2200, .06), .24), r, .25, .06)
def whoosh_heavy(r, i):
    s = r.uniform(.9, 1.12); x = swish(r, .42, 240 * s, 1050 * s, 330 * s, .13, .7) + .5 * swish(r, .42, 120, 420 * s, 140, .14, .5)
    return room(x + .3 * pad_to(flap(r, .36, 30, 1200, .12), .42), r, .4, .09)
def hit_light(r, i): return impact(r, .12)
def hit_medium(r, i): return impact(r, .42)
def hit_heavy(r, i): return impact(r, .8)
def hit_crit(r, i):
    x = impact(r, 1.0); n = 1.3
    return mixs(n, (x, 0, 1), (kkw(i, 1), 0, .16), (deok(i), .0, .30), (thud(1.0, 110, 36, .08, .36, 2), .003, .28), (lp(jing(i, 98., 2.5), 1400)[:ns(1.2)], .004, .20))
def block(r, i):
    x = mixs(.34, (wood(r, .25, 270 * r.uniform(.92, 1.1), .036, .8), 0, .8), (bp(noise(r, .1), 350, 1600, 1) * decay(ns(.1), .013, .0004), 0, 1.0), (thud(.3, 210, 105, .015, .05), 0, .7), (flap(r, .2, 40, 1500, .05), .012, .3))
    return room(x, r, .3, .1)
def guard_break(r, i):
    x = mixs(1.1, (impact(r, .7), 0, .75), (wood(r, .4, 215, .09, 1), 0, .7), (wood(r, .3, 388, .05, 1), .016, .6, .3), (deok(2 + i), .004, .5, -.2), (thud(1., 150, 44, .06, .25, 2), 0, .5))
    for _ in range(11):
        add(x, pan2(wood(r, .08, r.uniform(600, 1900), .012, 1) * r.uniform(.08, .3), r.uniform(-.8, .8)), .03 + r.exponential(.09))
    return room(x, r, .7, .16)
def grab(r, i):
    x = mixs(.34, (flap(r, .3, 70, 1100, .08), 0, 1.0), (bp(noise(r, .12), 260, 1500, 1) * decay(ns(.12), .02, .001), 0, .9), (thud(.25, 180, 95, .02, .045), .002, .7), (bp(noise(r, .06), 500, 2600, 1) * decay(ns(.06), .010, .0006), .058, .55))
    return room(x, r, .25, .08)
def throw(r, i):
    s = r.uniform(.92, 1.1)
    return room(mixs(.5, (swish(r, .46, 260 * s, 1300 * s, 380 * s, .12, .7), 0, 1), (flap(r, .42, 38, 1300, .16), 0, .55), (thud(.3, 150, 80, .03, .06), .01, .4)), r, .35, .1)
def jump(r, i):
    return room(mixs(.24, (bp(noise(r, .08), 200, 1100, 1) * decay(ns(.08), .014, .001), 0, .8), (thud(.2, 170, 110, .02, .03), 0, .4), (swish(r, .22, 600, 1700 * r.uniform(.9, 1.1), 900, .06, .6), .0, .7), (flap(r, .2, 45, 1700, .06), .01, .35)), r, .25, .06)
def djump(r, i):
    s = r.uniform(.93, 1.08)
    return room(mixs(.32, (swish(r, .3, 420 * s, 2600 * s, 1500 * s, .10, .5, 1.2), 0, 1), (flap(r, .24, 50, 2000, .08), .02, .4), (thud(.2, 120, 190, .05, .04), 0, .35)), r, .3, .08)
def land(r, i):
    return room(mixs(.28, (thud(.25, 150, 74 * r.uniform(.93, 1.07), .018, .045), 0, .9), (bp(noise(r, .1), 180, 1000, 1) * decay(ns(.1), .015, .0008), 0, .8), (wood(r, .15, 205 * r.uniform(.9, 1.1), .025), 0, .22), (flap(r, .16, 40, 1600, .05), .012, .25)), r, .25, .08)
def land_heavy(r, i):
    return room(mixs(.6, (thud(.55, 150, 50, .03, .13, 2), 0, 1), (bp(noise(r, .2), 130, 900, 1) * decay(ns(.2), .03, .001), 0, .9), (wood(r, .3, 150 * r.uniform(.92, 1.08), .05), 0, .4), (flap(r, .3, 40, 1200, .09), .015, .3)), r, .5, .13)
def dodge(r, i):
    s = r.uniform(.9, 1.12)
    return room(mixs(.28, (swish(r, .25, 1100 * s, 3200 * s, 1500 * s, .055, .6), 0, 1), (flap(r, .22, 60, 2400, .07), 0, .6)), r, .25, .06)
def roll(r, i):
    x = mixs(.5, (swish(r, .46, 350, 900, 420, .17, .8), 0, .7), (flap(r, .44, 42, 1000, .3), 0, .8))
    for t, g in ((.0, .5), (.13, .8), (.27, .55)): add(x, pan2(thud(.16, 130, 78 * r.uniform(.9, 1.1), .02, .04)), t + r.uniform(0, .015), g)
    return room(x, r, .3, .08)
def dive(r, i):
    s = r.uniform(.94, 1.06)
    return room(mixs(.5, (swish(r, .46, 2600 * s, 1500 * s, 420 * s, .10, .55, .9), 0, 1), (swish(r, .46, 500, 700, 180, .2, .5), 0, .6), (flap(r, .4, 60, 1500, .3), 0, .4)), r, .3, .07)
def ground_impact(r, i):
    x = mixs(1.3, (thud(1.2, 135, 40 * r.uniform(.95, 1.06), .055, .26, 2.2), 0, .7), (buk(i), 0, .35), (bp(noise(r, .4), 110, 850, 1) * decay(ns(.4), .055, .0008), 0, 1.2), (wood(r, .4, 128, .08, 1), 0, .55), (wood(r, .3, 243, .05, 1), .011, .4, .4), (bp(noise(r, .03), 1500, 6000) * decay(ns(.03), .003, .0002), 0, .6))
    for _ in range(16):
        add(x, pan2(wood(r, .06, r.uniform(500, 1700), .009, 1) * r.uniform(.03, .16), r.uniform(-.9, .9)), .06 + r.exponential(.13))
    return room(x, r, .9, .2)
def ko(r, i):
    x = mixs(2.6, (impact(r, 1.0), 0, .9), (boom(i), .004, 1.0), (buk(i), 0, .6), (kkw(i, 0), .002, .13, .15), (jing(i, 87., 4.0)[:ns(2.5)], .006, .42), (swish(r, 1.3, 300, 1800, 200, .1, .9), .02, .55), (bp(noise(r, .5), 200, 2500, 1) * decay(ns(.5), .09, .0005), 0, .9))
    return room(x, r, 1.9, .26)
def respawn(r, i):
    x = mixs(1.7, (swish(r, .8, 400, 3000, 1600, .5, .6, 1.5), 0, .45), (chord([62, 67, 69, 74], .085, "v", 1.2, .5), .08, .6), (jing(0, 146., 2.4)[:ns(1.6)], .10, .15))
    return room(x, r, 1.2, .25, 5000)
def ledge(r, i):
    return room(mixs(.3, (wood(r, .2, 262 * r.uniform(.93, 1.07), .03, .4), 0, .6), (bp(noise(r, .08), 400, 2400, 1) * decay(ns(.08), .010, .0004), 0, 1), (thud(.2, 170, 100, .02, .04), 0, .6), (flap(r, .22, 40, 1500, .06), .03, .4)), r, .3, .1)
def count_tick(r, i):
    return room(mixs(.95, (moktak(1, 470), 0, .7), (buk(0), 0, .55), (rim(0), 0, .3)), r, .8, .17)
def count_fight(r, i):
    return room(mixs(2.4, (buk(1), 0, .9), (boom(1), 0, .7), (deok(1), 0, .5), (kkw(1, 0), .0, .22), (jing(1, 131., 4.)[:ns(2.3)], .0, .55), (gung(1), 0, .5)), r, 1.6, .22)
def game_set(r, i):
    x = mixs(4.2, (jing(2, 98., 6.)[:ns(4.1)], .5, .75), (boom(2), .5, .9), (buk(2), .5, .9), (kkw(2, 0), .5, .2), (deok(3), .5, .45))
    for t, g in ((0, .75), (.17, .6), (.34, .8)): add(x, pan2(buk(int(t * 10))), t, g); add(x, pan2(deok(int(t * 10)), .2), t, g * .4)
    add(x, chord([50, 57, 62, 69], .028, "", 2.4, .7), .5, .35)
    return room(x, r, 2.2, .26)
def step(r, i):
    return room(mixs(.13, (thud(.1, 150, 95 * r.uniform(.9, 1.1), .012, .018), 0, .7), (bp(noise(r, .06), 250, 1500, 1) * decay(ns(.06), .009, .001), 0, .9), (flap(r, .1, 40, 1800, .04), .008, .25)), r, .18, .05)

# ---- UI
def move(r, i): return room(mixs(.1, (wood(r, .08, 760 * (1 + .04 * i), .012), 0, .8), (bp(noise(r, .01), 1500, 5000) * decay(ns(.01), .0015, .0002), 0, .3)), r, .18, .06)
def confirm(r, i): return room(mixs(.75, (rim(1), 0, .35), (deok(1, 0), 0, .22), (pluck(69, 0, "", .6, .6), 0, .6, -.15), (pluck(74, 1, "", .65, .6), .055, .8, .15)), r, .5, .13)
def back(r, i): return room(mixs(.5, (rim(2), 0, .25), (pluck(69, 1, "", .3, .4), 0, .6), (pluck(62, 2, "", .45, .4), .06, .7)), r, .4, .1)
def error(r, i): return room(mixs(.46, (fade(gung(0, 0)[:ns(.13)], 0, .05), 0, .7), (wood(r, .1, 190, .02), 0, .4), (fade(gung(1, 0)[:ns(.24)], 0, .09), .11, .8), (wood(r, .1, 180, .02), .11, .4)), r, .25, .06)
def ready(r, i): return room(mixs(1.1, (gung(1), 0, .7), (deok(1), 0, .55), (deok(2), .1, .35), (chord([62, 69, 74], .02, "", 1.0, .7), .1, .5), (kkw(0, 1), .1, .12)), r, .8, .16)
def coin(r, i):
    n = ns(.5); x = np.zeros(n); f = 2350 * [1, 1.06, 1.122][i % 3]
    for d, k, g in ((0, 1, .7), (.045, 1.335, 1)): add(x, modal(ns(.42), f * k, [1, 1.52, 2.32, 3.1], [1, .4, .3, .15], [.11, .07, .04, .025], 0, .01, r), d, g)
    return room(x + .15 * hp(noise(r, .5), 5000) * decay(n, .004), r, .4, .1, 8000)
def crate_open(r, i):
    x = mixs(1.7, (wood(r, .4, 170, .08, 1), 0, .7), (wood(r, .3, 300, .05, 1), .02, .6), (thud(.5, 160, 55, .03, .12, 2), 0, .9), (riser(.75, 3, 500, 5000), .1, .28), (chord([57, 62, 64, 69, 74], .06, "v", 1.1, .6), .42, .45))
    for k in range(6): add(x, pan2(wood(r, .05, 420 + 60 * k + r.uniform(-20, 20), .012, 1), .2), .12 + k * .045, .22)
    return room(x, r, 1.0, .18)
def reel_tick(r, i): return room(mixs(.14, (rim(i), 0, .7), (wood(r, .07, 520 * r.uniform(.97, 1.03), .010), 0, .5)), r, .15, .05)
def reel_stop(r, i): return room(mixs(.6, (moktak(0, 420), 0, .6), (rim(1), 0, .5), (thud(.4, 170, 66, .025, .09, 2), 0, .9), (gung(2), .0, .4)), r, .6, .14)
def reveal_common(r, i): return room(mixs(1.1, (gung(1, 0), 0, .4), (chord([62, 67, 69], .045, "", .95, .5), 0, .7)), r, .7, .16)
def reveal_rare(r, i): return room(mixs(1.6, (gung(1), 0, .6), (deok(1), 0, .35), (chord([62, 67, 69, 74], .055, "v", 1.4, .6), 0, .7), (jing(0, 196., 2.)[:ns(1.5)], 0, .12)), r, 1.0, .2)
def reveal_epic(r, i): return room(mixs(2.3, (buk(1), 0, .8), (deok(1), 0, .4), (deok(2), .09, .25), (chord([57, 62, 64, 69, 74, 76], .06, "v", 1.8, .7), .0, .65), (jing(1, 146., 3.4)[:ns(2.2)], 0, .28), (pad([50, 57, 62], 1.0, 7), 0, .22)), r, 1.4, .23)
def reveal_legendary(r, i):
    ln = line([(.42, .22, 74, .7, ""), (.64, .22, 76, .8, ""), (.86, 1.5, 81, .95, "~/")], 2.9, "flute", 5)
    return room(mixs(3.3, (buk(1), 0, .9), (buk(2), .16, .7), (boom(0), .32, .8), (deok(2), .32, .4), (kkw(0, 0), .32, .16), (chord([50, 57, 62, 64, 69, 74, 76, 81], .055, "v", 2.2, .75), .32, .55), (jing(2, 131., 5.)[:ns(2.9)], .32, .4), (pad([50, 57, 62, 66], 1.9, 8), .3, .3), (ln, 0, .30)), r, 1.8, .24)
def reveal_mythical(r, i):
    ln = line([(.9, .2, 74, .75, ""), (1.1, .2, 78, .8, ""), (1.3, .2, 81, .9, ""), (1.5, 2.0, 86, 1.0, "~/")], 4.1, "flute", 6)
    low = line([(.7, 3.0, 50, .9, "")], 4.1, "low", 7)
    x = mixs(4.6, (riser(.7, 5, 250, 5000), 0, .4), (boom(1), .7, 1.0), (jing(3, 98., 6.)[:ns(3.8)], .7, .5), (kkw(1, 0), .7, .2), (chord([50, 57, 62, 66, 69, 74, 78, 81, 86], .05, "v", 2.6, .8), .7, .5), (pad([50, 57, 62, 66, 69], 2.8, 9), .65, .35), (ln, 0, .28), (low, 0, .16))
    for k in range(8): add(x, pan2(deok(k % 4), -.6 + .17 * k), .08 + .078 * k, .12 + .05 * k)
    for t in (.7, .86, 1.5): add(x, pan2(buk(int(t * 9) % 4)), t, .8)
    return room(x, r, 2.2, .25)
def update_ready(r, i): return room(mixs(1.5, (chord([69, 74, 76], .13, "", 1.1, .45), 0, .7)), r, .9, .18)
def room_joined(r, i): return room(mixs(1.0, (gung(0), 0, .6), (deok(0), .12, .4), (pluck(62, 0, "", .7, .6), .12, .5, -.2), (pluck(69, 1, "", .8, .6), .2, .7, .2)), r, .7, .15)


# name: (variations, loudest-100ms target in LUFS). The target sets the in-game balance between sounds.
SPEC = {
    "whoosh_light": (4, -23), "whoosh_heavy": (3, -20), "hit_light": (4, -15.5), "hit_medium": (4, -13), "hit_heavy": (4, -10.5), "hit_crit": (3, -9.5),
    "block": (3, -16), "guard_break": (2, -11), "grab": (3, -18), "throw": (3, -17.5), "jump": (3, -23), "djump": (3, -21.5), "land": (3, -21), "land_heavy": (3, -15),
    "dodge": (3, -21.5), "roll": (2, -20.5), "dive": (2, -19.5), "ground_impact": (3, -11), "ko": (2, -8.5), "respawn": (1, -18), "ledge": (2, -18.5),
    "count_tick": (1, -15), "count_fight": (1, -10.5), "game_set": (1, -9.5), "step": (4, -28),
    "move": (3, -26), "confirm": (1, -19), "back": (1, -21), "error": (1, -20), "ready": (1, -16.5), "coin": (3, -21.5), "crate_open": (1, -15),
    "reel_tick": (3, -24), "reel_stop": (1, -15.5), "reveal_common": (1, -17), "reveal_rare": (1, -15.5), "reveal_epic": (1, -14), "reveal_legendary": (1, -12.5),
    "reveal_mythical": (1, -11.5), "update_ready": (1, -20), "room_joined": (1, -18),
}


def finish(x, target, name):
    x = hp(x, 28)
    m, s = (x[:, 0] + x[:, 1]) / 2, (x[:, 0] - x[:, 1]) / 2; s = hp(s, 200)                    # mono low end
    x = np.stack([m + s, m - s], 1)
    e = np.abs(x).max(1); on = np.argmax(e > .02 * e.max())                                     # start exactly at the first sound
    if name not in ("whoosh_light", "whoosh_heavy", "dodge", "djump", "dive", "respawn", "throw"): x = x[max(0, on - 22):]
    run = np.sqrt(np.maximum(0, uniform_filter1d(np.mean(x ** 2, 1), ns(.02)))); last = len(x) - np.argmax(run[::-1] > run.max() * db(-46))
    x = fade(x[:max(last, ns(.05))], 0, min(.12, last / SR * .3))
    for _ in range(3): x = limit(x * db(target - burst_loud(x)), -1.5, look=.0015, rel=.05)
    return x


def build(name):
    var, target = SPEC[name]; long = name in LONG
    for old in OUT.glob(name + "_[0-9].*"):
        if not old.name.endswith(".import"): old.unlink()
    for i in range(var):
        x = finish(globals()[name](R(900, sum(ord(c) * (k + 7) for k, c in enumerate(name)), i), i), target, name)
        write_ogg(OUT / f"{name}_{i + 1}.ogg", x, 5) if long else write_wav(OUT / f"{name}_{i + 1}.wav", x)
    return name


LONG = {"ko", "respawn", "count_fight", "game_set", "crate_open", "reveal_rare", "reveal_epic", "reveal_legendary", "reveal_mythical", "reveal_common", "update_ready", "ready"}

if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    names = sys.argv[1:] or list(SPEC)
    with ProcessPoolExecutor(7) as ex:
        for n in ex.map(build, names): print(n, end=" ", flush=True)
    print()
