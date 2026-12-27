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

All six fighters turn before using the `throw_f` clip for `throw_b`. They use the `heavy_down` clip for `throw_d`.

### Timing and follow-ups

- Gavin can switch from the jab or cross into the elbow and knee at close range. The two contacts have separate hit groups. His shin check only releases the elbow if an incoming strike triggers the counter window.
- Isaiah holds his stance while charging `heavy_side`, turns on frame 1 and extends on frame 2. His charging side kick uses frame 2 for the knee chamber and frame 3 for contact. The dive and landing of his heel drop share a hit group, so each opponent can take one hit.
- Logan can exit the cartwheel into an aerial attack or double jump, or wait for landing and sweep. A dive kick that hits bounces him back into the air for a follow-up. A miss commits him to the landing.

For exact windows, read the compiled loadout. The authored ticks in `character.json` scale with attack speed outside contact and invulnerability windows. The unarmed regression tests in `Source/Tests/sim/test_unarmed.gd` exercise these techniques with normal player inputs.
