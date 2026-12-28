# 1.1.2 audit of The Expansion & Customization Update

The published **v1.1.1** source is `2d833d0`, including the Mac save-lock change. The largest omission is **36 missing fighter/outfit combinations**. The shop can sell a tank top, apply its stamina bonus and still show the original jacket in the fight.

Section numbers below refer to the original 1.1.1 requirements. The findings describe that tag. Corrective tests run on the changing 1.1.2 checkout are listed separately. Paths are relative to `Source/` unless linked. [Catalog, prices and odds](COSMETICS.md) provides the item-by-item reference.

| Mark | Assessment |
| --- | --- |
| **T** | Complete and tested for the specific behavior stated |
| **U** | Implemented but unverified in the stated environment or interaction |
| **P** | Partially implemented |
| **V** | Visually unfinished |
| **B** | Broken, with a concrete incorrect result |
| **M** | Missing from the tagged tree |

## What a player could see or lose

| Mark | Requirement | Evidence at the tag and correction to verify |
| --- | --- | --- |
| **M** | §§5, 12 · Outfit art | No `Assets/Outfits/{jonathan,mason,nolan,owen}/manifest.json` or alternate sheets. Each lacks tank, hoodie, sleeveless, white, red, midnight, dragon, tee and elite. That is 135 missing sheets across 5,940 pose references, including weapon poses. |
| **B** | §§11–12 · Paid appearance | `Scripts/match/outfit.gd` returns the base frame when a sheet is absent or the wrong size. `Scripts/sim/loadout.gd` applies the purchased bonus independently. Shop, select and battle all use FighterView. Verify a changed texture in each view after a real purchase and reload. |
| **V** | §§3–4, 13 · Dropped and broken weapons | `match_sim.gd:dropped_weapons` returns the owner. `ultimate_fx.gd:_sync_pickups` passes only the class to `match_marks.gd` for drawing. A dropped skinned or extended staff looks generic. Kaden breaking a bought wooden or reinforced staff triggers dual-sword fragments and sound in `present_event`. |
| **P** | §§11–13 · Shop preview and ultimate accents | `UI/Screens/shop_preview.gd:play_mode` falls back to `special_n` for Ultimate. The color sample cannot show the real attack. `ultimate_fx.gd` draws the ongoing cosmetic for all, but the activation and impact accents only run for the four additions. Changing fighters while viewing tokens can also leave the old preview loaded. |
| **B** | §§13, 21 · Training rules | With Ultimates off, `Scripts/match/match_view.gd:851,925–927` can still fill the meter on reset and every free tick. The simulation rejects activation. Tank plus Endurance gives 1,050 stamina but reset assigns 1,000. `player_info` and `fighter_view.gd:436` divide by 1,000. The main HUD already uses the correct cap. |
| **B** | §§6, 20–21 · Overlapping effects | In `match_sim.gd:attack_pct` Nolan's existing slow takes priority over Gavin's active immunity. In `_damage` friendly-fire hits also charge both teammates' meters. Recheck both effect orders and enemy hits. |
| **P** | §§12–13, 24 · Victory poses | `match_sim.gd:_game_set` requires a grounded, neutral or moving fighter. Winning in the air can skip the pose. `results.gd` then uses a default portrait without the purchased pose or outfit. |
| **B** | §22 · Rebinding edge cases | The input review reproduced missed sub-tick trigger taps, lost player-one unplug notification, default profile thresholds diverging from Controls, failure to restore menu confirmation after shared keyboard play, and raw keypad labels. The tagged profile editor also lacks removal of a saved profile. |
| **P** | §§24–25 · Interrupted saves | `save.gd:196–238` promotes once. A failed replacement after removal of the old file can leave only a backup. A temporarily unreadable file can also look like a conflicting write and block retries. Check recovery and a successful retry without restarting. |
| **B** | §§17–19 · Private hands and player limits | `table_session.gd:snapshot` hides card numbers but still exposes natural and split-ace status. `lounge_service.gd:_accept_state` opens a guest wallet with the host limit, overriding a lower local selection. One pending reservation can reject another player's simultaneous Ready. |
| **P** | §§17–19 · Lounge recovery and display | Focused probes also found unstarted stake recovery, guest departure and save-failure handling gaps, split hands and resized deals shown incompletely, and balance and history revealing roulette before the ball stops. Recheck each using the focused suites below. |
| **P** | §§20, 24 · Room recovery | In-memory peers missed the start or rematch, lost a cancelled vote, or returned to the lobby before peers finished. Verify separate start acknowledgments, cancellation and final result agreement under packet loss. |
| **B** | §23 · Tutorial retries | A missed ultimate or an expired practice weapon can leave an objective without its required resource. Charging the first strike can spoil the 0% damage comparison. The original prompts also assume hold-to-charge and hold-to-block when toggles are active. |

## Combat and art

| Mark | Original requirement | Evidence and boundary |
| --- | --- | --- |
| **T** | §§3–5, 13 · Armed combat | All ten signatures and four purchases per fighter give 50 kits. `sim/test_weapon_moves` checks move compilation for 12 rarities, combo contacts at five tiers, standard directional and air hits, charge, cancels and short targets. Kyle's staff gets +8% damage and +10% launch with reach and timing preserved. |
| **T** | §4 · Durability | Actual input tests cover pickup, discard, ground pause, recollection, break once at zero and return to unarmed attacks. Kyle 45 s, Kaden 60 s, eight others 55 s. Wooden staff 54 s, batons 50 s, reinforced 58 s, practice sword 52 s. Countdown, locked casts, KO and respawn suspend wear. Ordinary hitlag counts. |
| **U** | §§3–4, 13 · Grip, transitions and HUD | Kaden has 25 armed clips, 127 references to 50 paintings, two grips and blade lines per reference. Other signatures have painted draw, guard and run plus generated attacks. Ten grip tables cover the body clips. `UI/hud/hud_plate.gd` smooths wear and warns below 20% and 10%. Verify both hands, mirrored arcs, draw order, landing, collision and break in motion for each weapon. |
| **T** | §§5–9 · Roster data | Ten character definitions, ten select/bust/icon sets and all 42 required base clips with their declared frame counts. Nolan 152 cm, Mason 150, Owen and Gavin 175, Jonathan 195. All four stat lines match the brief. Only Jonathan has six-star reach. His combo is downward backfist, long side kick and inside axe kick. |
| **U** | §§5–9, 26 · Visual identity | Pose coverage does not establish likeness, hair silhouette, natural proportions, belts, insignia, or readable victory and defeat transitions. Check Nolan's hair against his hurtbox and Jonathan's unarmed contact against Mason. |
| **T** | §§5–9 · Ultimate mechanics | `sim/test_expansion` exercises Gavin's Reality Manipulation, Logan's Procrastinate, Kyle's Holy Spin Kick, Kaden's Heavenfall, Isaiah's Absolute Impact and Noel's Charged Punch with timing, impacts and rollback. The interaction exceptions above remain separate. |
| **T** | §§6–9 · New ultimate mechanics | `sim/test_integration_111` covers Slur's 440-unit pulse and eight-second slow, The Holy Rosary's 25-point heal, 15-second partial protection and ally guard, Touchdown's single credited throw and football on miss, and Judgment Axe's assisted tracking, steering, lock, evasion and aerial spike. |
| **U** | §§6–9 · Presentation | `ultimate_expansion.gd` and `ultimate_fx.gd` have symbol-only censorship and a beep cue, beads and crucifix, the football warning and target arc. Audio mix, camera readability and overlapping rendered effects need audiovisual review. |

## Customization, economy and tables

| Mark | Original requirement | Evidence and boundary |
| --- | --- | --- |
| **P** | §§11–13 · Catalog and fitting | `Data/shop.json` has 55 entries in ten categories, 54 paid for a combined 36,200 coins. `shop.gd` offers fighter switching, comparison, descriptions, price, balance, ownership, equip and confirmation. Verify navigation and the preview defects above. |
| **T** | §§11–13, 25 · Purchase and recall | All 54 paid entries debited once each. Replaying every transaction left the balance unchanged. Reload retained the receipts, all nine tokens and a free third-slot recall of nine equipped categories for uncommon Isaiah. The team also exercised all 30 saved sets. |
| **P** | §12 · Uniforms and rarity | Kyle alone owns the default quarter-zip and can buy classic. Nine others start in classic. The original six have 55 alternate combinations and 265 sheets with matching source hashes, but all six manifests are v5 while the [baker](../Tools/art/bake_outfits.py) is v6. The other four have only defaults. |
| **T** | §13 · Gameplay bonuses | The six stat-bearing outfits, four styles and five attributes affect stamina, movement, defense, power, recovery, attack rate or knockback. `sim/test_stats` exercises the changes in combat, one active item per category and separate rarity and gear switches. Disabling paid bonuses keeps the outfit and skin and restores the signature weapon. |
| **U** | §13 · Remaining equipment | Eight weapon skins use painted masks or procedural materials. Four stance packs and two victory poses use `outfit_motion.gd`. Four effect colors and four results banners use `ultimate_expansion.gd` and `results_table.gd`. Verify all eight skins across the 50 kits, including with purchased bonuses disabled. |
| **T** | §§10, 14–15 · Base tables | All seven `Data/crates.json` tables sum to 10,000 tickets, start at their advertised floor and reference existing art. Standard Uncommon/Rare/Epic are 25/18/10%. All 12 multipliers match, from 0.65× to 1.45×, with per-stat damping. Normal fighter weights give Kyle, Kaden, Mason, Owen and Jonathan 1/13 each, Gavin, Isaiah, Logan and Nolan 2/13 each. Noel is free. SWAT has only the five instructors at 1/5 each, with separate rarity draws. |
| **U** | §§14–16 · Reveals and transaction | Training, Standard, Emerald, Sapphire, Amethyst, SWAT and Celestial cost 100, 200, 400, 750, 1,500, 2,500 and 5,000. `crates.gd` displays exact fractions, guarantees, pity, refunds and token effects before confirmation, then allows skipping the reel. Check animated borders, particles and distinct reveals. |
| **T** | §16 · Tokens and protection | `economy.gd` allows one token per axis, 2×/4×/8× relative weights, SWAT, Discovery or Protection. First pull has a Standard floor. Next eligible pull after 10 Rare or 25 Epic misses uses the higher applicable floor. Exact duplicates refund 10–85% of price. The unchanged economy suite exercised recalculation, failed writes and single consumption by receipt. |
| **T** | §§17–19 · Basic table rules and settlement | The table suite covers practice and earned coins, six seats, confirmations, fresh Ready, ace values, hit, stand, double, split, natural, bust, push and dealer play. Single-zero roulette and shared-deck High Card have history and settlement. Six simulated wallets stayed in sync across 25 rounds with ordered inputs. |
| **U** | §§17–19 · Remote tables | Private room code joining and host-routed views exist. Multi-machine blackjack, roulette, connection loss during settlement and card, chip and wheel motion need separate live review. |

## Sessions, persistence and delivery

| Mark | Original requirement | Evidence and boundary |
| --- | --- | --- |
| **T** | §§20–21 · Local play | Deterministic six-CPU free-for-all and 3v3 completed with each slot landing hits. Inputs, events and states agreed in paired runs. Six overlapping ultimates, four weapon classes, teams, friendly-fire targeting and disabled weapons were exercised. |
| **U** | §§20–21, 24 · Rooms and setup | `battle.gd`, `lobby.gd`, `match_rules.gd` and `Networking/net.gd` provide 2–6 FFA, 2v2, 3v3 and 2v2v2, five CPU levels, character and team edits, four presets, arena, time, stock and saved rules. `multi_session.gd` routes host CPU inputs. Verify room codes, mixed seats, loadout and wear sync, reconnect within 15 s, repeated rematches, retained lobby and a real cross-platform match. |
| **U** | §§20, 24 · Readability and results | Dynamic framing, offscreen markers and compact plates exist. `results_data.gd` and `results.gd` show damage dealt, taken and avoided, KOs, falls, combos, ultimates, pickups, time, coins and shared MVP. Confirm six-way layout, team colors and long names. Collection stars variants and `select_kit.gd` orders favorites first. |
| **U** | §22 · Input | `controls.gd`, Settings and `controller_test.gd` implement combat, pickup/discard, pause and menu bindings, conflicts, reset, device diagrams, live axes, dead zones, trigger thresholds, rumble, reconnect, prompts and profiles. Identical device models share the saved default. No physical DualShock, DualSense, Xbox, Switch Pro, Joy-Con, generic XInput, DirectInput or HID test here. |
| **P** | §23 · Tutorial | `Data/tutorial.json` declares all 16 chapters from movement to practice. `tutorial_session.gd` uses live objectives and a separate demonstration state. `tutorial.gd` has prompts, feedback, dummy, replay, retry, selection and exit. `progress.gd` commits completion and 100 coins together. See retry and accessibility gaps above. |
| **U** | §§24–25 · Save compatibility | `save.gd` migrates to schema 3, keeps a pre-migration copy and two rotating backups. Check name, equipped variants, inventory, records, currency, purchases, tokens, settings, controls and unknown fields through migration, repeated load, lock contention, interruption and failed writes. Accounts here are local profiles. |
| **P** | §25 · Editable balance | `Data/` holds shop prices, bonus percentages, crate odds, economy, rarity, stat curves and weapon duration. Each fighter has `character.json`. Move windows and damage still live in `Scripts/sim/weapon_moves.gd` and ultimate durations in `match_sim.gd`, so some tuning still requires script edits. |
| **U** | §§26–27 · Optimization and QA | Sprite atlases, mipmaps, bounded costume and skin caches, effect quality controls and compact input packets are present. Headless checks cannot establish 60 FPS, memory, startup time, offscreen cost, installation size or six-player readability on integrated graphics. |
| **U** | §§28–29 · Packaging and updater | The local tag, release title, Windows and Mac workflow and `releases/latest/download/update.json` route agree. [Mac status](MACOS_STATUS.md) records earlier native automation and limitations. A real previous-client detection, notification, download, checksum, install, relaunch and retained-profile run is separate from feed and installer fixtures. Linux is excluded by the revised scope. |

## Independent checks for 1.1.2

Windows, Godot 4.7.2 headless, dummy audio, temporary project and test data. Only the isolated QA runner was used. No personal installation, saves or running game were accessed. The original coordination, time budget and delivery messages (§§1–2, 26, 29–30) are process requirements and cannot be inferred from the repository.

**All 13 suites included at the audit cutoff passed.** Twelve reported 7,634 passing checks in total. The costume suite reported pass or fail only. These results come from `res://Tests/<suite>.gd` in the evolving checkout. They exclude unfinished runs and the separate team evidence below. A passing correction does not change the historical finding.

| Suite | Result | What it exercised |
| --- | --- | --- |
| `sim/test_integration_111` | 165 passed | Real inputs, all ten signatures, four new ultimates, CPU battles and rollback |
| `sim/test_weapon_moves` | 304 passed | 50 kits, contact windows, combos, short targets, Kyle's buff. This run predates the Skipping Thrust change. |
| `sim/test_expansion` | 191 passed | Original ultimates, interruptions, pickups and replay |
| `sim/test_rules111` | 87 passed | Corrected immunity and friendly fire, team scoring, simultaneous ultimates and replay |
| `sim/test_stats` | 182 passed | In-combat bonuses, zero-effect cosmetics, independent rarity and purchased-bonus switches, equipment snapshots |
| `sim/test_kaden_painted` | 2,490 passed | Paired grips and blade metadata, 50 unique paintings, contact frames, motion transitions and repeatable backward seeks |
| `gear/test_weapon_gear` | 3,611 passed | Four purchased weapons per fighter, grip coordinates, reach, Kaden's timing, material palettes and the painted sword mask |
| `costumes/test_outfits` | Passed | Kyle's exclusivity, alternate texture geometry, poses, armed preview, roster coverage and rarity |
| `fx111/test_ultimate_presentation` | 27 passed | Effect timing, simultaneous breaks, cleanup and simulation isolation |
| `meta/test_save` | 123 passed | Schema 1 and 2 migrations, original archive, purchases and unlocks, settings, unknown keys, backups, concurrent writers, failed writes, retries and restart |
| `meta/test_economy` | 172 passed | 1.25 million draws across seven crates and a two-token combination, pity, refunds, staging failures, pending rewards and duplicate transactions |
| `shop/test_shop` | 70 passed | All 30 saved sets, reload, transaction failures and spending each of the nine tokens exactly once |
| [`audit112/test_shop_to_match`](../Source/Tests/audit112/test_shop_to_match.gd) | 212 passed | Every paid item and receipt replay, profile reload, all 101 outfit entitlements, 91 sheet sets, idle and armed tank swaps for ten fighters, green Isaiah in MatchView with 1,050 stamina and ultimates disabled through reset |

The corrective checkout supplied all 400 alternate sheets. File resolution and selected frame substitutions passed. Confirm a fresh import of all sheets before testing the exported game.

### Interim visual review

I reviewed the team's bake 6 idle sheet for all 101 eligible combinations, movement and weapon contact samples for every fighter, and the Standard and Uncommon Isaiah pairs. The green aura stayed behind Isaiah, with hair, belt and skin visibly consistent. Tank, sleeveless and tee still looked too similar. Nolan and Mason retained long sleeves, Owen had dark gaps near the elbows and Kyle's elbow angles looked unnaturally sharp. Jonathan's heavy side attack placed the staff under his extended foot while both hands were up. Kaden held both blades in the sampled run and crossed strike. Recheck the affected poses after the next bake and weapon changes.

### Additional team evidence

These isolated runs are separate from the independent results above. Initial failures are recorded to explain the corrections.

- `lounge/test_tables` passed 93 checks and `ui_lounge/test_lounge_ui` reported zero failures in three practice games. The expanded `lounge/test_lounge_flows112` and `ui_lounge/test_lounge_ui112` probes exposed 19 and 10 failures respectively. Corrective reruns passed all 31 logic and 16 UI checks.
- Expanded `meta/test_controls` found seven failures on the tagged input implementation. After changes, the separate Settings screen suite passed 15 checks, including all 19 actions per layout, conflict warning and cancellation.
- The network team reproduced room recovery issues with synthetic peers. Corrective runs passed dropped-start and end-of-match recovery cases. Six local WebRTC peers also agreed on the setup and checksums, rematched, reconnected, replaced a missing player with a CPU and routed private lounge updates. They used scripted clients and a test simulation on one machine.
- `shop/test_shop_ui` passed 20 checks, including navigation, comparisons, focus and preview behavior at three window sizes.
- The match team reported 315 checks on equipped gear, including 46 equippable entries, eight skins, 15 bonuses, HUD, results and Training. Their six-player render also verified that the revised ultimate labels leave both outside fighters visible.
- A later `sim/test_weapon_moves` run found that the corrected Skipping Thrust also reached 220 px. The revised run passed all 316 checks. Only Kyle reached 220 px and Logan kept five active frames at all 12 rarities.
- `update/test_release_feed` accepted the Windows and macOS 1.1.2 manifest fixtures for previous clients. This does not test a published package.
- Expanded `tutorial/test_tutorial` initially failed 12 recovery and prompt checks. The team rerun passed all 120 checks and the tutorial UI suite reported no failures.
- `gear/test_weapon_motion112` initially failed 38 checks, including floor clearance during rolls and low strikes missing their visible contact areas. The first sweep omitted the reinforced staff. The expanded five-kit sweep passed 131,095 checks. These measurements supplement combat tests and still need visual review.

## Integrated follow-up checks

The second Windows review used imported textures for every sample. All 101 eligible fighter and outfit combinations and ten Uncommon Isaiah variants rendered in 16 poses each. All 1,600 alternate poses differed from their defaults. In the 130 comparable Isaiah samples, the green glow persisted without changing any of 208,737 sampled warm interior pixels by more than one channel level. This pass covered the sleeve and collar revisions before the final belt and edge-color corrections.

The grip review led to closed-hand poses for three staff attacks, lower wrists during short baton sweeps, a connected far forearm for Flying Crosscut and corrected Reverse Edge and Skyward Blades contact areas. After those changes, all 700 sampled attack midpoints intersected their active region within the four-pixel visual tolerance. The automated motion suite passed 131,122 checks including the five short-baton cases originally excluded. Sampling a midpoint does not verify every animation frame.

Owen no longer snaps horizontally when a charge crosses a gap. The integration test covered 120 platform edges with a maximum horizontal step of 32 pixels and a maximum vertical drop of 26 pixels. All 166 checks passed. The Windows save suite passed 124 checks including live lock file protection. The UI flow passed with cleanup warnings at process exit.

Two isolated Windows clients played an online match from the menu, saw matching results, started a rematch and handled a guest forfeit. The host returned to the lobby alone. Both clients used local signaling and separate profiles on the same computer.

At Starlit Observatory, Noel now aims for the reachable middle deck when climbing to the highest pickup. At Temple of the Falls, a five-hit match ended with two credited KOs and no self-destructs. For a short finish like this the AI suite now also requires a completed return match with hits by both fighters and at least ten hits total. Reversing the fighters at the same seed yielded 18 and 15 hits.

## Platform verification

The release workflow records packaging and previous-client upgrade results separately. Cross-machine matches and physical controllers remain outside the scope of these automated checks.
