# Techniques per move

Binding for both the simulation (hitboxes, timing) and the painted frames. Facing right. "Contact" is the frame shown on active ticks. Frame counts are in `Source/Animations/catalog.json`.

## Original unarmed techniques

| Move | Kyle (fast, close, precise) | Kaden (long, airborne, acrobatic) | Noel (plain fundamentals) |
| --- | --- | --- | --- |
| light1 | Quick backfist, lead hand, head height | Long lead punch, full arm extension, shoulder turned in | Basic jab |
| light2 | Reverse punch, rear hand, hips turned | Roundhouse kick at chest height, long leg | Cross with the other arm |
| light3 | Spinning kick: chamber, back turned to camera, leg fully extended at head height, follow-through, settle, guard | Jumping front kick: deep crouch, take-off with knee up, airborne kick fully extended, hang, landing, guard | Heavy punch: wind-up, load, contact, follow-through, settle, guard |
| light_side | Step-in side kick | Long side kick | Front kick |
| light_up | Rising knife-hand | High crescent kick | Uppercut |
| light_down | Low sweep | Long low sweep, hand on floor | Low kick |
| heavy_side | Spinning roundhouse, charge = coiled stance | Spinning heel kick, charge = wide low stance | Charged straight punch |
| heavy_up | Vertical front snap kick | Rising split kick straight up | Charged uppercut |
| heavy_down | Low spinning sweep covering both sides | Leaping axe kick to the floor in front | Two-fist strike to the floor |
| air_n | Tight spin kick | Jumping spinning heel kick | Jumping knee |
| air_f | Double snap kick | Flying side kick, body horizontal | Jumping punch |
| air_b | Back kick to the left | Turning back kick to the left, long | Back elbow to the left |
| air_u | Overhead flip kick | Overhead bicycle kick | Upward punch |
| air_d | Heel stomp straight down | Downward axe kick | Stomp |
| special_n | Rapid alternating hand strikes: set, left strike, right strike, left strike, palm finish | Leaping roundhouse, high reach: load, take-off, contact, rotation, land | Palm push: load, step, contact, hold, recover |
| special_s | Advancing backfist: load, low dash, backfist contact, slide, recover, guard | Dive roll: diving take-off arms forward, hands touch, shoulder roll tucked, inverted, coming up, low launch stance. Cancels into attacks | Lunging punch: load, step, contact, hold, recover, guard |
| special_u | Rising spiral kick (recovery): coil, rising back turned, kick contact upward, tuck, open | Vertical recovery kick, very high: deep crouch, launch, vertical kick contact, twist, open | Rising uppercut: crouch, launch, contact, top, open |
| special_d | Evasive counter: ready hand, slip aside, turn, counter elbow contact, follow-through, guard | Long diving kick: rise, tilt, diagonal dive kick contact down-right, impact crouch, recover, guard | Ground punch: raise, drop, contact, hold, recover, guard |
| roll | Compact shoulder roll | Wide flowing roll | Plain roll |
| grab/throws | Collar grab, hip throw forward, lifting throw up | Long-arm grab, hip throw forward, lifting throw up | Plain grab, push forward, lift up |

## Expansion unarmed techniques

| Move | Gavin · Muay Thai | Isaiah · Power-focused Sah Do Mu Sool | Logan · Acrobatic Sah Do Mu Sool |
| --- | --- | --- | --- |
| light1 | Lead jab from high guard | Step punch | Lead palm heel |
| light2 | Rear cross | Body roundhouse | Roundhouse kick |
| light3 | Muay Thai roundhouse | Jumping front kick with a heavy landing | Jumping side kick with a short landing |
| light_side | Lead teep to push away | Power side kick | Sliding side kick |
| light_up | Rising elbow | High roundhouse | Inside crescent |
| light_down | Low shin kick | Heel sweep | Ankle sweep |
| heavy_side | Rear roundhouse | Turning back side kick from a planted stance | Turning heel kick |
| heavy_up | Leaping knee | Rising heel strike | Scissor kick |
| heavy_down | Chopping low kick | Crushing axe kick | Hopping axe kick |
| air_n | Tucked knee | Wheel kick | Aerial wheel kick |
| air_f | Flying teep | Jumping side kick | Double side kick, two contacts |
| air_b | Reverse elbow | Back thrust kick | Reverse heel kick |
| air_u | High knee | Overhead heel | Flip kick |
| air_d | Dropping elbow | Hammer heel | Heel bounce |
| special_n | Elbow to knee, two contacts | Power roundhouse | Jumping crescent into aerial follow-up |
| special_s | Flying knee | Charging side kick, chamber then extend | Evasive cartwheel |
| special_u | Rising knee | Rising power kick | Rising kick with air control |
| special_d | Shin check into counter elbow | Driving heel drop | Rebounding dive kick |
| grab | Thai clinch | Planted grab | Wrist grab |
| throw_f | Clinch turn | Shoulder throw | Step-through throw |
| throw_b | Reverse clinch | Pivot throw | Turning throw |
| throw_u | Knee lift | Power lift | Vault throw |
| throw_d | Clinch sweep | Driving slam | Trip throw |

All ten fighters turn before using the `throw_f` clip for `throw_b`. They use the `heavy_down` clip for `throw_d`.

### Timing and follow-ups

- Gavin can switch from the jab or cross into the elbow and knee at close range. The two contacts have separate hit groups. His shin check only releases the elbow if an incoming strike triggers the counter window.
- Isaiah holds his stance while charging `heavy_side`, turns on frame 1 and extends on frame 2. His charging side kick uses frame 2 for the knee chamber and frame 3 for contact. The dive and landing of his heel drop share a hit group, so each opponent can take one hit.
- Logan can exit the cartwheel into an aerial attack or double jump, or wait for landing and sweep. A dive kick that hits bounces him back into the air for a follow-up. A miss commits him to the landing.

For exact windows, read the compiled loadout. The authored ticks in `character.json` scale with attack speed outside contact and invulnerability windows. The unarmed regression tests in `Source/Tests/sim/test_unarmed.gd` exercise these techniques with normal player inputs.

## 1.1.1 unarmed techniques

The four new fighters each have 23 authored moves. They use the existing animation catalog and its frame counts. Positions are relative to the fighter's feet: positive x is forward while facing right; negative y is above the floor. Authored body height equals gameplay height, so no additional size adjustment is required before the ordinary reach and rarity modifiers.

| Move | Nolan · Adaptability | Mason · Defense and counters | Owen · Momentum and power | Jonathan · Reach and downward attacks |
| --- | --- | --- | --- | --- |
| light1 | Quick jab | Guarding palm | Driving straight | Downward backfist |
| light2 | Reverse punch | Intercepting reverse punch | Braced body hook | Long side kick |
| light3 | Planted spinning roundhouse | Planted counter side kick | Driving front kick | Planted inside axe kick |
| light_side | Compact side kick | Stop kick | Advancing shoulder check | Extended side kick |
| light_up | Rising palm | Rising knife-hand | Rising forearm | High roundhouse |
| light_down | Low roundhouse | Ankle reap | Planted low kick | Long ankle sweep |
| heavy_side | Turning roundhouse | Planted heel thrust | Braced power side kick | Turning long heel kick |
| heavy_up | Rising heel | Guarded rising kick | Explosive rising knee | Vertical axe lift |
| heavy_down | Compact heel drop | Rooted low sweep covering both sides | Driving heel stamp | Jumping inside axe kick |
| air_n | Compact wheel kick | Guarded aerial knee | Aerial body check | Long crescent kick |
| air_f | Airborne snap kick | Aerial stop kick | Flying shoulder check | Flying extended side kick |
| air_b | Turning back kick | Retreating heel kick | Reverse elbow | Long back thrust |
| air_u | Upward crescent | Upward palm | Rising aerial knee | Overhead scissor kick |
| air_d | Descending heel | Guarded heel drop | Falling knee | Falling inside axe |
| special_n | Two palms, separate contacts | Intercepting palm | Shoulder into palm drive, separate contacts | Long straight punch aimed toward a shorter upper body |
| special_s | Forward evasive sidestep | Backward guarded retreat | Committed charging shoulder | Advancing defensive side kick |
| special_u | Spiraling recovery kick | Guarded rising palm | Explosive recovery knee | Soaring recovery kick |
| special_d | Slip into palm counter | Parry into heel counter | Braced shoulder counter | Descending axe kick and landing impact |
| grab | Compact sleeve grab | Wrist control | Body lock | Long collar grab |
| throw_f | Turning hip throw | Wrist turn throw | Shoulder toss | Long-lever hip throw |
| throw_b | Reverse hip throw | Pivot reversal | Backward body toss | Turning lever throw |
| throw_u | Palm lift throw | Controlled lift | Explosive lift | High lift throw |
| throw_d | Ankle trip | Leg reap | Driving takedown | Long leg reap |

### Proportions and contact poses

- Nolan's body and standing hurtbox reach 152 cm. His Afro brings the visual silhouette to 157 cm without adding vulnerable area. Mason is 150 cm, Owen is 175 cm, and Jonathan is 195 cm. Crouching, aerial and downed hurtboxes follow each body separately. Jonathan is tall and slim; Owen has the broadest new torso.
- Jonathan's backfist sweeps downward in two adjoining contact windows with a shared hit group. Its low contact can hit crouching Mason, Nolan and Kyle. His second strike stays near torso height. His inside axe finisher sweeps from above the shoulder toward the floor; it remains planted so the basic chain does not jump over a short opponent.
- The first two light attacks show contact on frame 1. The finisher shows chamber/turn on frame 1, contact on frame 2, follow-through on frame 3, settle on frame 4 and guard on frame 5. Charged attacks show contact on frame 2. Aerials show contact on frame 1. The authored animation keys remain inside the standard catalog.
- Jonathan has the longest natural reach, including punches, side kicks, sweeps and grabs. His reach advantage comes with a taller vulnerable body. Nolan and Mason stay compact; Owen commits his body to forward attacks. Isaiah retains the strongest unarmed side-heavy horizontal launch.

### Decisions and follow-ups

- Nolan can convert the first jab into a low kick, double-palm special or sidestep. The sidestep moves forward through a short evasion window and can end in a jab, directional attack, grab or jump. The slip counter strikes only after an incoming attack triggers it.
- Mason's stop kick and intercepting palm control the approach. His side special retreats while facing his opponent, then permits a jab, punish, counter or jump. His longer parry window answers a confirmed incoming strike with a heel thrust. Whiffing the parry leaves a recovery period; it never produces an automatic hit. His five-star stamina supports repeated defensive decisions without granting invulnerability.
- Owen advances with a straight, body hook and front kick. His neutral special has two linked contacts, shoulder then palm. The side-special shoulder charge has a visible startup and committed recovery. His down special braces for a strike and only releases the shoulder counter when triggered. His power and weight emphasize grounded pressure; his air control and recovery require commitment.
- Jonathan can branch from his long light attacks into sweeps, aerials or an axe descent. His airborne downward attacks launch downward. The descending axe's aerial contact and landing impact share a hit group, preventing one opponent from taking both hits. The jumping heavy axe has a separate landing recovery sequence.
- All four upward specials are recoveries with a short launch protection window, stamina cost and helpless fall. Their AI preferences reference their actual moves: Nolan mixes options, Mason favors defensive spacing, Owen commits forward, and Jonathan spaces with long kicks and downward aerials. The usual weapon compiler adds staff attacks without replacing their unarmed identity.

The unarmed tests exercise all four three-hit chains against the full roster at three starting distances, both facings and every rarity. They also cover shorter crouching opponents, true counter triggers and misses, linked special contacts, movement cancels, helpless recovery, shared axe hit groups, stat profiles, body heights, natural reach and catalog frame bounds.

## 1.1.1 weapons

Weapons last for a number of seconds in a fighter's hands, set in `Source/Data/weapons.json`. The time stops during ultimates, knockouts and grabs, and while the weapon lies on the ground.

- Nolan, Mason, Owen and Jonathan each have 14 staff attacks of their own. Unarmed moves and specials stay the same with a staff.
- The four shop weapons (wooden staff, batons, reinforced staff and practice sword) have complete sets of 14 attacks. Every fighter can use them.
- Kaden's sword attacks are painted with the swords in his hands, in `Source/Characters/Kaden/sprites/weapon.webp`. `Source/Scripts/match/kaden_weapon_pose.gd` picks the frame from the hit windows, so timing and reach come from the simulation only. A shop weapon uses the drawn weapon over his unarmed poses instead.

## 2.0 weapons

All 15 weapons are in the shop and every fighter can carry each of them. `defaults` in `Source/Data/weapons.json` names the signature weapon. Jonathan now starts with the dual short staffs; his bamboo staff attacks are still his own when he picks that staff.

| Weapon | Character |
| --- | --- |
| Korean steel sword | Quick crescents with a medium reach |
| Spear | The point does more damage than the shaft. Long recovery |
| Fans | Alternating hands at close range. They open for each contact and close again |
| Training cane, curved-handle cane | Low hooks pull an opponent closer, lifts use the crook. The curved cane is heavier and slower |
| Short bow | 16 ticks to a charged release, 520 px range, 80% walking speed while aiming |
| Longbow | 28 ticks, 1180 px range, 72% more arrow damage, 25% walking speed while aiming |

Ticks and range are before attack speed and reach. Bows strike with their limbs up close. Arrows lose damage near the end of their range.

`specialties` in the same file gives each fighter a preferred weapon class. Carrying it adds 5% durability and 3% handling speed, never damage, launch or reach. Isaiah's specialty is unarmed: his bare-handed strikes are 3% faster. Kyle gets no extra durability, so his staff still breaks first (45 seconds) and Kaden's swords last longest (63 seconds). `guest` holds the values of a signature weapon in someone else's hands.

A custom fighter takes attacks, default weapon and specialty from the moveset, and hurtboxes and drawings from the body. Master George's mastery of every weapon is not passed on.

`Tests/sim/test_weapon_catalog.gd` covers the catalog and `Tests/sim/test_weapon_moves.gd` fights with every pairing. The second one is long: `--part 0/4` runs the signature checks and `--part 1/4` to `--part 4/4` the four slices of the matrix.

## 1.1.1 ultimates

Times are in ticks, 60 per second, counted from the button press. Radii are world pixels, about 1 cm each.

| Fighter | Length | What happens |
| --- | ---: | --- |
| Nolan · Slur | 510 | A pulse at 30 reaches 440 px. It staggers opponents and slows their attacks for 480 ticks. Nolan moves 20% faster until the end. |
| Mason · The Holy Rosary | 900 | Removes up to 25 damage points at once. Mason takes 35% less damage and 30% less knockback, and moves 10% faster. Teammates within 440 px get weaker protection for 480 ticks. |
| Owen · Touchdown | 150 | A tackle from 18 to 47 carries the first opponent it reaches, and the throw at 66 knocks them out. A football lands in the middle of the stage at 112, also after a miss. It never hits the tackled opponent. |
| Jonathan · Judgment Axe | 100 | He leaps and follows a target from 12, adjusts from 44 and cannot steer after 56. He lands at 72. The dive and the landing hit each opponent once at most. |
