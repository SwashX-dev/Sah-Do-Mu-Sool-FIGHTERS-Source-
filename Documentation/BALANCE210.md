# Rivals & Legacy combat balance

Across **728 ordinary CPU duels per build** (840 including Master George), the spread in win rates fell from 22.2 to 6.3 percentage points (population standard deviation). **8 of 14** fighters landed in the 45–55% target band, up from 1. Master George won 112 of 112 separate games before and 111 of 112 after.

Mason went from 23.1% to **44.2%** and Nolan from 26.9% to **49.0%**. Jonathan, Mason, and Noel were below the target band. Anne Marie, Kaden, and Young George were above the target band. These are CPU results. Human playtesting is still needed.

With a second 2.1 seed series included, **9 of 14** fighters were in range over 208 games each. The combined spread was 5.5 points. Only series 0 has a matching 2.0 baseline. The table below compares that series alone.

## Win rates by ruleset

| Fighter | 2.0 → 2.1 | 2.1 points / 104 | Duel | Armed | Open | Rare |
|---|---:|---:|---:|---:|---:|---:|
| Anne Marie | 66.3% → 55.8% | 58 | 65% | 50% | 65% | 42% |
| Gavin | 37.5% → 45.2% | 47 | 42% | 38% | 54% | 46% |
| Isaiah | 54.8% → 49.0% | 51 | 46% | 42% | 35% | 73% |
| Jonathan | 66.3% → 42.3% | 44 | 54% | 50% | 27% | 38% |
| Jovanni | 67.3% → 53.8% | 56 | 77% | 58% | 50% | 31% |
| Kaden | 40.4% → 61.5% | 64 | 62% | 65% | 50% | 69% |
| Kyle | 55.8% → 47.1% | 49 | 31% | 65% | 62% | 31% |
| Logan | 33.7% → 51.0% | 53 | 31% | 58% | 58% | 58% |
| Mason | 23.1% → 44.2% | 46 | 46% | 42% | 58% | 31% |
| Natalie | 69.2% → 53.8% | 56 | 58% | 38% | 65% | 54% |
| Noel | 2.9% → 36.5% | 38 | 35% | 38% | 31% | 42% |
| Nolan | 26.9% → 49.0% | 51 | 50% | 73% | 50% | 23% |
| Owen | 70.2% → 54.8% | 57 | 50% | 38% | 50% | 81% |
| Young George | 85.6% → 55.8% | 58 | 54% | 42% | 46% | 81% |

### Rival head-to-head points

| First fighter vs second | 2.0 / 8 | 2.1 / 8 |
|---|---:|---:|
| Kaden vs Jonathan | 2 | 2 |
| Kaden vs Jovanni | 1 | 6 |
| Jonathan vs Jovanni | 2 | 4 |

Each fighter played 26 matches per profile, with sides reversed for every pairing. Each win changes a fighter’s total by 0.96 percentage points, a profile by 3.85 and a head-to-head by 12.5. Updated CPU responses to counters and ultimates also affect the results.

## What changed in play

- **Mason** reaches full speed in six ticks, down from eight. Guarded Rising Palm now travels farther sideways toward the stage. His stop kick hits on tick five from 90 px. On contact he can guard on move tick 12 instead of 23. Intercepting Palm similarly allows guard on tick 16 instead of 26. Empty swings retain normal recovery. The tested counter against Noel went from 8.6 to 9.7 points of damage, even with Noel's stronger defense.
- **Nolan** reverses in four ticks instead of five, reaches full speed in seven instead of eight, and lands a 90 px side kick on tick five instead of seven. Higher air acceleration and shorter landing lag make it easier to stay close. Double Palm connects twice against every fighter from 90 px. The second palm and roundhouse finishers launch harder. His low staff poke leaves a little more time to respond.
- **Kaden** keeps his six-star jump. Faster acceleration and strikes, better air steering and a shorter axe-kick landing make it easier to start another attack. The dive roll still exits faster than a run. Diving Kick gives the opponent more time to punish a landing. **Jonathan** retains the longest jab, with more recovery after an axe landing. **Jovanni** keeps his six-star agility. In the movement test he reached top speed in five ticks, turned in three, and recovered from a normal landing in two.
- **Anne Marie** can answer attacks sooner and steer more strongly in the air. Her first armed strike lands a tick earlier, and both cuts of Flowing Fan Step connect at 156 px. Four Winds Palms has a longer cooldown and two lighter setup hits. **Natalie** has a faster spear opener and can guard nine move ticks earlier after Long Lunge connects. The heavy thrust still rewards the tip over the shaft. Her faster transitions on contact leave an opening on a miss.
- **Gavin** has better knee finishes and more control during recovery. **Logan** gets a stronger aerial follow-up, more jump height and less landing lag. **Isaiah** keeps his six-star launch advantage and gets better footing, recovery and stamina. **Noel** keeps a simple kit with a more forgiving front kick, a faster palm push and earlier heavy staff attacks.
- **Young George** keeps six-star power but has to commit to slower strikes and can be punished after a missed rush. **Master George** remains unchanged. **Kyle** keeps the quickest attack rate with a more committed heavy staff thrust. **Owen** keeps the guaranteed tackle KO, with a clearer windup and a softer football impact.

### Ultimate checks

The isolated ultimate tests compared the old and new kick with the same fighters and measured approximately 35% more horizontal launch from Kyle’s Holy Spin Kick at 0%, 50% and 100% starting damage. His mark adds 50% damage from that Kyle until the affected rival loses two stocks, counting the kick itself if it scores the KO. Mason’s 18-second Rosary can save one side or top launch. Nolan’s 550 px shockwave gives him a ten-second speed advantage. A missed Heavenfall still creates a wave with a 680 px radius, with at most one impact per target. Owen’s tackle still guarantees a KO, while the football’s base and growth are 12% lower. The related regression tests are in `test_ult210.gd` and `test_arts200.gd`.

The timing tests use ordinary controls at 60 ticks per second. A hit on tick zero would land on the initial press. Guard windows use the move clock, which pauses during hitstop. The speed and counter probes use Standard Noel in each build.

<details>
<summary>Independent seed check, tuning passes, full match statistics and method</summary>

## Independent seed check

After tuning, we played another 840 matches on 2.1 using seed series 1. Its ordinary spread was 6.1 points, with 8 fighters in range. Pooling both 2.1 series gives **9 of 14** in range and a spread of **5.5 points**. Kyle, Mason, and Noel were below the target band. Anne Marie and Kaden were above the target band. Master George won 223 of 224 separate games. Only seed series 0 has a matched 2.0 baseline.

Each series includes 104 games per fighter. The combined column covers 208.

| Fighter | 2.1 series 0 | 2.1 series 1 | 2.1 combined |
|---|---:|---:|---:|
| Anne Marie | 55.8% | 55.8% | 55.8% |
| Gavin | 45.2% | 59.6% | 52.4% |
| Isaiah | 49.0% | 47.1% | 48.1% |
| Jonathan | 42.3% | 51.9% | 47.1% |
| Jovanni | 53.8% | 54.8% | 54.3% |
| Kaden | 61.5% | 55.8% | 58.7% |
| Kyle | 47.1% | 38.5% | 42.8% |
| Logan | 51.0% | 50.0% | 50.5% |
| Mason | 44.2% | 43.3% | 43.8% |
| Natalie | 53.8% | 49.0% | 51.4% |
| Noel | 36.5% | 38.5% | 37.5% |
| Nolan | 49.0% | 51.0% | 50.0% |
| Owen | 54.8% | 52.9% | 53.8% |
| Young George | 55.8% | 51.9% | 53.8% |

Across both series, Kaden scored 6 of 16 against Jonathan and 10 of 16 against Jovanni. Jonathan scored 7 of 16 against Jovanni.

For player testing, check Kaden’s advantage across the roster and Jonathan’s weaker results with regular pickups. Kyle won 27% of unarmed duels and 67% of armed starts. Mason won 62% with pickups and 27% when both fighters started with full meter. Noel trailed the field in the combined results. These gaps are worth checking with human players before tuning again.

## Tuning passes

All passes used the same pairings, profiles and seeds. Master George stayed outside the ordinary pool.

- In the first pass the spread fell to 9.8 points. Mason won 40 of 104, Natalie 73.
- In the second pass the spread rose to 11.0 points. Anne Marie won 72 and Natalie 68. Both kept their faster defensive transitions but became easier to launch. Anne Marie gained a recovery star.
- In the third pass the spread fell to 8.1 points. Kaden won 66 of 104, Nolan 38 and Noel 32. Kaden retained his jump and launch ratings, with more time to punish a Diving Kick. Nolan gained stronger finishers and Noel’s basic strikes became easier to recover from.
- In the fourth pass the spread fell to 6.1 points. Mason won 6 of 26 unarmed duels and Noel won 9 of 26 armed starts. In the last pass Mason gained stronger palm and parry launches and more control over his recovery. Noel’s heavy staff attacks start one tick earlier. Four Winds Palms keeps its three linked hits with less damage on the first two.

### Final CPU update

Opponents now recognize Anne Marie’s recovery after Twin Tempest as an opening to counterattack. For series 0, we replayed all 56 open and rare games involving Anne Marie, including both starting positions and the matches against Master George. We replaced each affected result by profile, seed, left fighter and right fighter. Seven records changed, including three with a different winner. The other 784 results stayed in the sample. Series 0 uses the corrected set of 840 distinct games. Series 1 ran entirely on the final code.

## Ordinary combat telemetry for series 0

Average match length moved from 34.9 to 37.6 seconds. Left wins, right wins and draws were 371/357/0 before and 380/348/0 after. Owen won 21 of 26 in the full-meter test and 10 of 26 with signature weapons. The difference illustrates why several rulesets matter.

| Fighter | Dealt | Taken | Hits | Combo | KOs | Life (s) | Return % | U/100 | dmg/U | armed/G |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 2.0 all | 87.9 | 87.9 | 13.9 | 10.8 | 0.69 | 28.9 | 77.1 | 34.1 | 22.5 | 45.2 |
| 2.1 all | 94.9 | 94.9 | 14.4 | 10.9 | 0.72 | 31.5 | 79.6 | 37.5 | 25.0 | 49.4 |
| Anne Marie | 110.7 | 79.6 | 23.6 | 10.1 | 0.78 | 31.8 | 81.0 | 43.3 | 19.2 | 61.6 |
| Gavin | 90.4 | 92.0 | 13.9 | 11.0 | 0.65 | 30.8 | 77.2 | 40.4 | 46.9 | 46.4 |
| Isaiah | 57.3 | 98.5 | 7.6 | 11.0 | 0.64 | 25.7 | 68.5 | 27.9 | 12.9 | 26.2 |
| Jonathan | 104.9 | 104.7 | 12.7 | 12.8 | 0.65 | 29.7 | 77.5 | 43.3 | 14.0 | 55.0 |
| Jovanni | 105.5 | 90.6 | 16.8 | 10.5 | 0.74 | 34.6 | 83.9 | 34.6 | 25.0 | 55.2 |
| Kaden | 98.1 | 92.4 | 11.3 | 13.5 | 0.85 | 36.4 | 84.1 | 43.3 | 17.0 | 57.0 |
| Kyle | 91.6 | 85.2 | 24.8 | 9.3 | 0.69 | 28.2 | 74.6 | 30.8 | 15.3 | 49.8 |
| Logan | 107.1 | 93.7 | 15.1 | 11.7 | 0.72 | 33.6 | 82.4 | 43.3 | 43.0 | 52.6 |
| Mason | 97.5 | 99.8 | 13.0 | 10.3 | 0.68 | 36.3 | 81.2 | 38.5 | 31.0 | 48.8 |
| Natalie | 104.5 | 90.7 | 13.0 | 13.5 | 0.76 | 30.6 | 81.1 | 38.5 | 32.6 | 55.4 |
| Noel | 78.3 | 114.3 | 9.9 | 8.1 | 0.59 | 31.1 | 79.6 | 30.8 | 10.0 | 38.1 |
| Nolan | 107.7 | 94.1 | 19.8 | 9.3 | 0.70 | 35.1 | 81.9 | 42.3 | 21.5 | 58.6 |
| Owen | 75.3 | 97.9 | 9.1 | 11.2 | 0.76 | 29.1 | 75.0 | 35.6 | 22.7 | 37.3 |
| Young George | 99.9 | 95.3 | 11.6 | 16.0 | 0.81 | 28.3 | 78.3 | 32.7 | 31.3 | 48.9 |

## Reproducing the comparison

Use a separate QA project and save directory. The long benchmark is opt-in. It plays both seats of every distinct pairing and uses the engine's winner, including its clock, sudden death and pending-launch rules. It rejects unfinished bouts. Copy `balance210.gd`, `balance210.py` and `test_balance210.gd` into `Source/Tests/sim` of the isolated 2.0 project at `8f9d55f`. Use the same test scripts and Python reader for both builds. Run the following commands from each QA project root, using a different log for each build. Append `measure` to the final command on 2.0 to skip the new assertions.

```sh
Tools/gd.sh test res://Tests/sim/balance210.gd 0 > round.log
python Source/Tests/sim/balance210.py round.log --matrix
python Source/Tests/sim/balance210.py round.log --boss
Tools/gd.sh test res://Tests/sim/test_balance210.gd
```

Pass `1` in place of `0` for the second 2.1 series. To reproduce the pooled rates, pass the two 2.1 logs together to the Python reader. The optional next two arguments are comma-separated profile and fighter lists, e.g. `0 duel,armed,open,rare kaden,jonathan,jovanni`. The Python reader accepts multiple independent logs and checks mirror pairs, duplicate keys, row counts and damage conservation. Use `--moves` for damage grouped by the attacker's current move at contact.

| Profile | Arena | CPU | Spacing | Stocks | Limit | Rarity | Weapons | Ultimate meter |
|---|---|---|---:|---:|---:|---|---|---|
| duel | Rooftop | Hard | 800 px | 1 | 80 s | Standard | Off | Off |
| armed | Courtyard | Expert | 320 px | 1 | 70 s | Standard | Both start with signature | Off |
| open | Dojo | Hard | 660 px | 2 | 145 s | Standard | Regular pickups | Starts empty |
| rare | Courtyard | Normal | 460 px | 1 | 100 s | Rare | Off | Both start full |

The four profiles share equal weight. Armed and rare deliberately stress specific tools. Loadouts use no shop bonuses or custom fighters. Both pilots use the same difficulty and the game's own reaction delay and fighter preferences. Seeds stay with the seat when characters swap sides. Each profile plays 105 distinct pairs twice, including 28 fights involving Master George. He always uses Grandmaster rarity and is counted separately. Each ordinary fighter therefore plays 104 scored games per series, eight against each rival. Draws score half a point.

### Reading the metrics

The records keep match duration in fight ticks at 60 Hz and damage in tenths. The report converts these to seconds and percentage points. Damage, hits and credited KOs are per appearance. Combo damage uses the simulator's continuous hit counter, includes the opener and excludes single hits. Mean stock life uses only completed stocks, from fight start or respawn to KO. The recovery proxy counts airborne departures beyond the outer ledges and credits reaching ground or grabbing a ledge before a KO. This includes voluntary excursions and blast launches. Unresolved departures at the bell get no return credit.

`U/100` counts casts per 100 games. `dmg/U` is damage dealt while an ultimate is active divided by casts. It includes ordinary strikes under buffs and omits benefits such as healing, delayed marks and later ring-outs. `armed/G` is damage dealt while holding a weapon per game across the full mix, including shared specials. These measures describe the circumstances of a hit. They cannot isolate the causal value of an ultimate or weapon. Use the profile columns to check ruleset sensitivity, and the matchup matrix for opposing styles.

</details>
