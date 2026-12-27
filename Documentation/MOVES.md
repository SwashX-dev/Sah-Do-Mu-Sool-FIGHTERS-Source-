# Techniques per move

Binding for both the simulation (hitboxes, timing) and the painted frames. Facing right. "Contact" is the frame shown on active ticks. Frame counts are in `Source/Animations/catalog.json`.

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

throw_b uses throw_f after turning round. throw_d uses the heavy_down frames.
