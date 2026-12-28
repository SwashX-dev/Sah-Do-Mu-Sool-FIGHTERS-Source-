"""Aggregate balance210.gd output. Pass one or more independent Godot logs."""
import argparse
import json
import statistics
from collections import Counter, defaultdict
from pathlib import Path


def ratio(a, b):
    return a / b if b else 0


def collect(paths, partial=False):
    games = {}
    for path in paths:
        raw = path.read_bytes()
        rows = raw.decode("utf-16" if raw.startswith(b"\xff\xfe") else "utf-8-sig")
        if not partial and ("balance210.gd: 2 passed, 0 failed" not in rows or "ERROR:" in rows):
            raise ValueError(f"incomplete or invalid log {path}")
        initial = len(games)
        for line in rows.splitlines():
            if not line.startswith("B210 "):
                continue
            job = json.loads(line[5:])
            left, right = job["fighters"]
            key = job["profile"], job["seed"], left["id"], right["id"]
            if not job["complete"] or key in games or job["winner"] not in (-1, 0, 1):
                raise ValueError(f"unresolved or duplicate game {key}")
            if left["dmg_dealt"] != right["dmg_taken"] or right["dmg_dealt"] != left["dmg_taken"]:
                raise ValueError(f"inconsistent damage {key}")
            for fighter in (left, right):
                dealt = fighter["dmg_dealt"]
                if (sum(fighter["moves"].values()) != dealt or fighter["returns"] > fighter["trips"]
                        or any(fighter[k] > dealt for k in ("combo_dmg", "armed_dmg", "ult_dmg"))):
                    raise ValueError(f"inconsistent telemetry {key} {fighter['id']}")
            games[key] = job
        count = len(games) - initial
        if not partial and f"PASS {count} of {count} matches resolved" not in rows:
            raise ValueError(f"row count mismatch in {path}")
    if not games:
        raise ValueError("no games found")
    if not partial:
        for p, seed, a, b in games:
            if (p, seed, b, a) not in games:
                raise ValueError(f"missing mirror for {p} {seed} {a} {b}")
    return games


def summarize(games, boss=False):
    totals = defaultdict(Counter)
    moves = defaultdict(Counter)
    by = defaultdict(Counter)
    matchups = defaultdict(Counter)
    side = Counter()
    for (profile, _, a, b), job in games.items():
        if ("mastergeorge" in (a, b)) != boss:
            continue
        side[job["winner"]] += 1
        for i, f in enumerate(job["fighters"]):
            who, other = f["id"], job["fighters"][1-i]["id"]
            totals[who].update({k: v for k, v in f.items() if isinstance(v, int)})
            moves[who].update(f["moves"])
            win = 0.5 if job["winner"] == -1 else int(i == job["winner"])
            totals[who].update(games=1, ticks=job["ticks"], wins=win, timed=job["timed"])
            by[who, profile].update(wins=win, games=1)
            matchups[who, other].update(wins=win, games=1)
    return dict(totals), moves, by, matchups, side


def win_rate(c):
    return 100 * ratio(c["wins"], c["games"])


def report(games, boss=False, matrix=False, moves=False):
    totals, damage, profiles, pairs, side = summarize(games, boss)
    names = sorted(totals)
    if not names:
        return
    rates = [win_rate(totals[n]) for n in names]
    t = sum(totals.values(), Counter())
    print(f"{sum(side.values())} games  L/R/D {side[0]}/{side[1]}/{side[-1]}  timer {t['timed']//2}"
          f"  mean {t['ticks']/60/t['games']:.1f}s  SD {statistics.pstdev(rates):.1f} pp"
          f"  in band {sum(45 <= w <= 55 for w in rates)}/{len(names)}")
    print("fighter         W   G    W%   duel armed open rare   out    in   hits  dmg/C    KO  life_s  rec%  U/100  dmg/U   armed/G")
    for n in names:
        c = totals[n]
        g = c["games"]
        line = " ".join(f"{win_rate(profiles[n, p]):4.0f}" if (n, p) in profiles else "   -"
                        for p in ("duel", "armed", "open", "rare"))
        print(f"{n:13s} {c['wins']:3g} {g:3d} {win_rate(c):5.1f}  {line}  {c['dmg_dealt']/10/g:5.1f} {c['dmg_taken']/10/g:5.1f}"
              f"  {c['hits']/g:5.1f}  {ratio(c['combo_dmg'],c['combos'])/10:5.1f}  {c['kos']/g:.2f}   {ratio(c['life_ticks'],c['falls'])/60:5.1f}"
              f"  {100*ratio(c['returns'],c['trips']):4.1f}   {100*c['ult_uses']/g:4.1f}   {ratio(c['ult_dmg'],c['ult_uses'])/10:4.1f}   {c['armed_dmg']/g/10:5.1f}")
        if moves:
            print(" ", damage[n].most_common(8))
    if matrix:
        print("points".ljust(13), " ".join(n[:3].rjust(4) for n in names))
        for n in names:
            print(n.ljust(13), " ".join(f"{pairs[n,o]['wins']:4g}" if pairs[n,o]["games"] else "   -" for o in names))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("logs", nargs="+", type=Path)
    parser.add_argument("--partial", action="store_true", help="inspect an in-progress run")
    parser.add_argument("--boss", action="store_true", help="only games against Master George")
    parser.add_argument("--matrix", action="store_true", help="show points against each opponent")
    parser.add_argument("--moves", action="store_true", help="show damage by current move at hit time")
    args = parser.parse_args()
    report(collect(args.logs, args.partial), args.boss, args.matrix, args.moves)
