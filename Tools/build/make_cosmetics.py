#!/usr/bin/env python3
"""Writes Documentation/COSMETICS.md from Source/Data, so prices and odds in the document are the ones in the game.

    python Tools/build/make_cosmetics.py            write the document
    python Tools/build/make_cosmetics.py --check    fail when the document is out of date (test_docs.py runs this)
"""
import json
import re
import sys
from fractions import Fraction
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
DATA = REPO / "Source" / "Data"
TARGET = REPO / "Documentation" / "COSMETICS.md"
STATS = {"stamina": "Stamina", "defense": "Defense", "attack_speed": "Attack speed", "power": "Power", "agility": "Agility",
         "move_speed": "Movement speed", "recovery": "Recovery", "knockback": "Knockback"}


def load(name: str) -> dict:
    return json.loads((DATA / name).read_text(encoding="utf-8"))


def percent(part: int, total: int) -> str:
    """Exact when two decimals are enough, otherwise rounded and marked."""
    value = Fraction(part * 100, total)
    text = f"{float(value):.2f}".rstrip("0").rstrip(".")
    return f"{text}%" if value * 100 == int(value * 100) else f"≈{text}%"


def table(head: list, rows: list, right: tuple = ()) -> list:
    marks = [":---" if i not in right else "---:" for i in range(len(head))]
    return ["| " + " | ".join(map(str, row)) + " |" for row in [head, marks, *rows]] + [""]


def fighters() -> dict:
    found = [json.loads(f.read_text(encoding="utf-8")) for f in (REPO / "Source" / "Characters").glob("*/character.json")]
    return {c["id"]: c for c in found}


def daily_bonus() -> int:
    return int(re.search(r"^const REWARD := (\d+)", (REPO / "Source/Scripts/story/daily.gd").read_text(encoding="utf-8"), re.M)[1])


def rarity_odds(crate: dict, rarities: list, rule: dict) -> dict:
    """{rarity: (part, total)} without tokens. The lowest rarity gives up the share of the exclusive fighter, as economy.gd does it."""
    weights = {r["id"]: crate["rarity_weights"][r["id"]] for r in rarities if crate["rarity_weights"].get(r["id"])}
    total = sum(weights.values())
    parts = {k: w * rule["out_of"] for k, w in weights.items()}
    if crate.get("exclusive"):
        parts[next(iter(parts))] -= total * rule["tickets"]
    return {k: (w, total * rule["out_of"]) for k, w in parts.items()}


def build() -> str:
    shop, crates, weapons = load("shop.json"), load("crates.json"), load("weapons.json")
    rarities = sorted(load("rarities.json")["rarities"], key=lambda r: r["order"])
    economy, names = load("economy.json"), fighters()
    missions = [m for file in sorted((DATA / "Story").glob("chapter*.json")) for m in load(f"Story/{file.name}")["missions"]]
    rarity_name = {r["id"]: r["name"] for r in rarities}
    kind_name = {c["id"]: c["name"].removesuffix("s") for c in shop["categories"]}
    price = {i["id"]: i["price"] for i in shop["items"] if i["category"] == "token"}
    out = ["# Shop, crates and odds", "",
           "<!-- Written by Tools/build/make_cosmetics.py from Source/Data. Change the data, then run it again. -->", "",
           "Shop purchases use golden coins. Exclusive cosmetics come from achievements, events and promotional rewards. The game has no real-money purchases.", "",
           "- [Coins](#coins)", "- [Shop](#shop)", "- [Exclusive cosmetics](#exclusive-cosmetics)", "- [Mastery](#mastery)", "- [Rarities](#rarities)", "- [Crates](#crates)", "- [Guarantees](#guarantees)",
           "- [Duplicates](#duplicates)", "- [Tokens](#tokens)", "", "## Coins", ""]
    solo, online = economy["rewards"]["solo"], economy["rewards"]["online"]
    out += table(["Match", "Win", "Loss or draw"], [["Against the computer", solo["win"], solo["loss"]], ["Online", online["win"], online["loss"]]], (1, 2))
    out += [f"A match has to last at least {economy['min_match_seconds']} seconds to pay. The first paid win of the day adds {economy['first_daily_win']} coins. "
            f"Finishing all {len(load('tutorial.json')['chapters'])} tutorial chapters pays {load('tutorial.json')['reward_coins']} coins once. "
            "Custom matches on one computer, local multiplayer and Training pay nothing.", "",
            f"The daily bonus is {daily_bonus()} coins, once per UTC day. The {len(missions)} story missions pay {sum(m['reward'] for m in missions)} coins in total, "
            "each one the first time you clear it.", "",
            "The Velvet Lounge starts with practice chips that never touch your coins. If you switch to golden coins, you can win or lose them there.", "", "## Shop", "",
            "An item is bought once and stays yours. Tokens are the exception: each one is used up by one crate. "
            "A fighter can wear one item of each kind, and each fighter has three saved loadouts.", "",
            "Outfits, attributes and fighting styles with a bonus add a small percentage to one stat. Agility is how quickly a fighter speeds up and stops. "
            "Recovery is the power of the upward special and the air dodge. With **Purchased bonuses** off in the match rules, every bonus and bought weapon is "
            "ignored and only the looks stay.", ""]
    default = {"except_kyle": "Free for everyone except Kyle", "kyle": "Kyle only, always owned"}
    kit = {w["id"]: w for w in weapons["weapons"]}
    for category in shop["categories"]:
        items = [i for i in shop["items"] if i["category"] == category["id"] and not i.get("mastery") and not i.get("exclusive")]
        if category["id"] == "token" or not items:
            continue
        out += [f"### {category['name']}", ""]
        if category["id"] == "weapon":
            out += ["The bought weapon replaces the one a fighter picks up in the arena. Each has its own set of attacks, and the percentages apply to those.", ""]
            out += table(["Item", "Coins", "Lasts", "Damage", "Knockback", "Attack speed"],
                         [[i["name"], i["price"], f"{kit[i['id']]['duration_seconds']} s", f"{kit[i['id']]['damage_pct']}%",
                           f"{kit[i['id']]['launch_pct']}%", f"{kit[i['id']]['rate_pct']}%"] for i in items], (1, 2, 3, 4, 5))
            out += ["Weapons that fighters start with:", ""]
            users = {}
            for fighter in sorted(names.values(), key=lambda c: c["order"]):
                users.setdefault(weapons["defaults"].get(fighter["id"], weapons["defaults"]["default"]), []).append(fighter["name"])
            out += table(["Weapon", "Fighters", "Lasts", "Damage", "Knockback"],
                         [[kit[k]["name"], ", ".join(v), f"{kit[k]['duration_seconds']} s", f"{kit[k]['damage_pct']}%", f"{kit[k]['launch_pct']}%"]
                          for k, v in users.items()], (2, 3, 4))
        elif any(i["percent"] for i in items):
            rows = []
            for i in items:
                note = f"{STATS[i['stat']]} +{i['percent']}%" if i["percent"] else "Looks only"
                rows.append([i["name"], i["price"] or "–", note, default.get(i.get("default_for"), "")])
            blank = not any(r[3] for r in rows)
            out += table(["Item", "Coins", "Bonus"] + ([] if blank else ["Note"]), [r[:3] if blank else r for r in rows], (1,))
        else:
            out += ["Looks only.", ""] + table(["Item", "Coins"], [[i["name"], i["price"]] for i in items], (1,))
    out += ["## Exclusive cosmetics", "", "These items have no stat bonuses and cannot be bought with coins.", ""]
    out += table(["Item", "Category", "How to unlock"],
                 [[i["name"], kind_name[i["category"]], i["unlock"]] for i in shop["items"] if i.get("exclusive")])
    levels = {}
    for m in load("mastery.json")["milestones"]:
        levels.setdefault(m["level"], []).append(kind_name[m["category"]])
    out += ["## Mastery", "", "Playing a fighter raises that fighter's mastery. These rewards cannot be bought, belong to one fighter and change only the looks.", ""]
    out += table(["Level", "Reward"], [[level, ", ".join(kinds)] for level, kinds in sorted(levels.items())])
    out += ["## Rarities", "", "A rarity changes the stats of a fighter. The headline number reaches each stat only in part, and never changes body size. "
            "Turn **Rarity bonuses** off in the match rules to play with equal stats.", ""]
    out += table(["Rarity", "Headline strength"], [[r["name"], f"×{r['multiplier']:g}"] for r in rarities], (1,))
    rule, special = crates["exclusive"], load("rarities.json")["grandmaster"]
    owner, odds = names[rule["character"]]["name"], f"{rule['tickets']} in {rule['out_of']}"
    chance = percent(rule["tickets"], rule["out_of"])
    out += [f"**{special['name']}** (×{special['multiplier']:g}) stands outside this list. It belongs to {owner} alone, and he has no other rarity.", ""]
    out += ["## Crates", "", "A crate rolls a fighter and a rarity separately. The result is saved before the animation starts. "
            "Noel is free from the start and is not in any crate.", ""]
    out += [f"{owner} is separate from both rolls. Every crate that can hold him gives {odds} ({chance}) for {special['name']} {owner}. "
            "Tokens, guarantees and the first crate never change that chance. In the tables below, his share comes out of the lowest rarity of the crate, "
            "and the fighter odds are those of all other results.", ""]
    pool, total = crates["characters"], sum(c["weight"] for c in crates["characters"])
    swat = [c for c in pool if c["swat"]]
    swat_total = sum(c["weight"] for c in swat)
    out += table(["Fighter", "Every crate except SWAT", "SWAT Instructor Crate"],
                 [[names[c["id"]]["name"], f"{Fraction(c['weight'], total)} ({percent(c['weight'], total)})",
                   f"{Fraction(c['weight'], swat_total)} ({percent(c['weight'], swat_total)})" if c["swat"] else "–"] for c in pool], (1, 2))
    cols = crates["crates"]
    rows = [["**Coins**"] + [f"**{c['price']}**" for c in cols]]
    odds_of = {c["id"]: rarity_odds(c, rarities, rule) for c in cols}
    for r in rarities:
        rows.append([r["name"]] + [percent(*odds_of[c["id"]][r["id"]]) if r["id"] in odds_of[c["id"]] else "–" for c in cols])
    rows.append([f"{special['name']} ({owner})"] + [chance if c.get("exclusive") else "–" for c in cols])
    out += table(["Rarity"] + [c["name"].replace(" Crate", "") for c in cols], rows, tuple(range(1, len(cols) + 1)))
    pity, refund = crates["pity"], crates["duplicate_percent"]
    out += ["These are the odds without a token or a guarantee. The crate screen shows the exact odds of the next crate before you pay, with everything included.", "",
            "## Guarantees", "",
            "- The first crate of a profile is never below Standard.",
            f"- After {pity['rare']} crates in a row below Rare, the next one is Rare or better.",
            f"- After {pity['epic']} crates in a row below Epic, the next one is Epic or better.",
            "- All crates share these two counts. A result of that rarity or better sets its count back to zero, also when it was luck.",
            "- A guarantee removes the lower rarities. The others keep their odds relative to each other.", "",
            "## Duplicates", "",
            "A fighter in a rarity you already own is paid back in coins, as a share of the crate's price. The share is always below the price.", ""]
    out += table(["Rarity", "Paid back"] + [c["name"].replace(" Crate", "") for c in cols],
                 [[rarity_name[k], f"{v}%"] + [c["price"] * v // 100 if c["rarity_weights"].get(k) else "–" for c in cols] for k, v in refund.items()]
                 + [[special["name"], f"{rule['duplicate_percent']}%"]
                    + [c["price"] * rule["duplicate_percent"] // 100 if c.get("exclusive") else "–" for c in cols]],
                 tuple(range(1, len(cols) + 2)))
    effects = {"target": ("Chosen {axis}", "weight ×{m}"), "swat": ("All SWAT instructors", "weight ×{m}"),
               "discovery": ("All fighters you do not own", "weight ×{m}"), "protection": ("Rarities below Standard", "removed")}
    rows = []
    for key, t in crates["tokens"].items():
        who, what = effects[t["effect"]]
        rows.append([t["name"], price[key], who.format(axis="fighter" if t["axis"] == "character" else "rarity"), what.format(m=t["multiplier"])])
    out += ["## Tokens", "", "One crate takes at most one fighter token and one rarity token. A token that cannot change the odds of a crate is refused and not used up.", ""]
    out += table(["Token", "Coins", "Affects", "Effect"], rows, (1,))
    gold, sample = crates["tokens"]["char_gold"]["multiplier"], pool[0]
    boosted = sample["weight"] * gold
    out += [f"A weight is not a probability. {names[sample['id']]['name']} has {sample['weight']} of {total} shares, {percent(sample['weight'], total)}. "
            f"With a Gold Character Token it is {boosted} of {total - sample['weight'] + boosted}, {percent(boosted, total - sample['weight'] + boosted)}.", ""]
    return "\n".join(out).rstrip() + "\n"


def main() -> None:
    text = build()
    if "--check" in sys.argv[1:]:
        if not TARGET.exists() or TARGET.read_text(encoding="utf-8") != text:
            sys.exit("Documentation/COSMETICS.md is out of date. Run python Tools/build/make_cosmetics.py")
        print("Documentation/COSMETICS.md is current")
        return
    TARGET.write_text(text, encoding="utf-8", newline="\n")
    print("wrote", TARGET.relative_to(REPO))


if __name__ == "__main__":
    main()
