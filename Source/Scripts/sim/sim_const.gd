extends RefCounted
## Shared constants for the deterministic simulation. Integers only.
## Usage: const C = preload("res://Scripts/sim/sim_const.gd")

const TICK_RATE := 60
## 1 world pixel = SUB sub-units. 1 world pixel is about 1 cm of character height. +Y is DOWN.
const SUB := 256
const MAX_FIGHTERS := 6

# ---- Input bits (one int per player per tick) ----
const IN_LEFT := 1
const IN_RIGHT := 2
const IN_UP := 4
const IN_DOWN := 8
const IN_JUMP := 16
const IN_LIGHT := 32
const IN_HEAVY := 64
const IN_SPECIAL := 128
const IN_BLOCK := 256
const IN_GRAB := 512
const IN_DODGE := 1024
const IN_WALK := 2048 ## held = walk instead of run
const IN_SPRINT := 4096 ## held = sprint (costs stamina)
const IN_WEAPON := 8192
const IN_ULTIMATE := 16384
const IN_MASK := 32767
const ULT_MAX := 1000
const DRAW_TICKS := 14
const PICKUP_RADIUS := 112
const PICKUP_WARNING := 150

# ---- Fighter states ----
enum St {
	IDLE, WALK, RUN, SPRINT, CROUCH, JUMPSQUAT, AIR, LAND, ATTACK, BLOCK, BLOCKSTUN, GUARDBREAK,
	GRAB_TRY, GRAB_HOLD, GRABBED, THROW, THROWN, HITSTUN, TUMBLE, DOWN, GETUP, ROLL, SPOTDODGE,
	AIRDODGE, LEDGE, LEDGE_CLIMB, HELPLESS, RESPAWN, KO, VICTORY, DEFEAT
}

# ---- Match phases ----
enum Ph { COUNTDOWN, FIGHT, GAME_SET, DONE }

# ---- Events emitted by MatchSim.step(): [type, fighter, x, y, a, b, c] (x,y in sub-units) ----
enum Ev {
	JUMP, DJUMP, LAND, FASTFALL, DROP, ## a = strength
	SWING, ## attack started. a = move index
	HIT, ## fighter = victim. a = attacker, b = damage tenths, c = knockback 0..1000
	BLOCKED, ## fighter = defender. a = attacker, b = damage tenths
	GUARDBREAK, GRAB, THROW, GRAB_BREAK, ## a = other fighter
	COUNTER, ## a = attacker that was countered
	DODGE, ROLL, LEDGE_GRAB, LEDGE_CLIMB,
	GROUND_IMPACT, ## a = strength 0..1000 (diving attacks, hard tumbles)
	KO, ## a = side 0 left, 1 right, 2 top, 3 bottom. b = credited fighter or -1. c = stocks left
	RESPAWN, COUNTDOWN, ## a = 3,2,1,0 (0 = FIGHT)
	GAME_SET, ## a = winner or -1 on a draw
	PROJECTILE, ## an arrow left the bow; fighter = owner. a = arrow id, b = 0 short bow / 1 longbow, c = charge
	SPECIAL, ## a = move index
	CLANK, ## two ground attacks cancelled each other. a = other fighter
	TECH, ## landed safely out of a tumble. a = 1 when rolling
	SUDDEN_DEATH, ## timer ran out on an exact tie
	ULTIMATE, WEAPON_SPAWN, PICKUP, DISCARD, MARK, MARK_USED, ULT_IMPACT,
	WEAPON_BREAK, ## equipped durability reached zero; fighter = owner
	PROJECTILE_END, ## fighter = owner. a = arrow id, b = End reason, c = victim or -1
	MARK_FADE, ## fighter = marked target. a = owner, b = remaining KOs after this fall
	BLESSING, ## fighter = Mason, a = blast side
	EVADE, ## fighter = dodger, a = attacker whose contact was avoided
	BOON ## Endless Dojo modifiers (run_mods.gd). a = RunMods.Boon, b = value
}
## Why an arrow stopped flying.
enum End { FADED, TERRAIN, HIT, BLOCKED, DEFLECTED }

# ---- State vector layout: one PackedInt64Array ----
# header [H_*], then per fighter F_SIZE ints at H_SIZE + i * F_SIZE, then arrows (arrows.gd) if anybody carries a bow.
## TIME_LEFT is in ticks (always 0 when the match has no timer). WINNER is -1 until GAME_SET, and stays -1 on a draw.
## HITSTOP is the largest hitlag of any fighter this tick. R0 = 1 during sudden death. R1 = end reason (0 stocks, 1 time).
enum H { TICK, PHASE, PHASE_T, TIME_LEFT, RNG, COUNT, WINNER, HITSTOP, R0, R1, R2, R3,
	PICKUP_X, PICKUP_Y, PICKUP_T, PICKUP_INDEX,
	OTHER_X, OTHER_Y, OTHER_T, OTHER_INDEX,
	THIRD_X, THIRD_Y, THIRD_T, THIRD_INDEX,
	FOURTH_X, FOURTH_Y, FOURTH_T, FOURTH_INDEX,
	FIFTH_X, FIFTH_Y, FIFTH_T, FIFTH_INDEX,
	SIXTH_X, SIXTH_Y, SIXTH_T, SIXTH_INDEX,
	WINNER_TEAM, ## -1 unresolved/draw; 0 FFA; positive winning team
	SIZE }
# Pickup classes follow canonical roster order; only present classes spawn.
# One site per fighter covers a match in which everyone brings a different class.
# All site clocks and indices are part of the rollback snapshot.
const OTHER_SITE := H.OTHER_X - H.PICKUP_X
const PICKUP_SLOTS := [0, 4, 8, 12, 16, 20]
## Every value loadout.weapon.kind can have. A kind is a pickup class of its own.
const WEAPON_KINDS := ["staff", "dual_swords", "batons", "sword", "steel_sword", "spear", "fans",
	"training_cane", "cane", "short_bow", "longbow"]
const BOW_KINDS := ["short_bow", "longbow"]
enum F {
	X, Y, ## feet centre, sub-units
	VX, VY, FACING, ## facing is 1 or -1
	STATE, STATE_T, MOVE, MOVE_T, CHARGE, ## MOVE = index in loadout.moves or -1. CHARGE 0..1000
	DAMAGE, ## tenths of a percent
	STOCKS, STAMINA, ## stamina 0..1000 scaled by loadout.stamina_max
	GROUNDED, PLATFORM, JUMPS_LEFT, FASTFALL, DROP_T,
	HITLAG, HITSTUN, INVULN, COMBO, COMBO_T, HIT_MASK,
	KBX, KBY, LAST_HIT_BY, LAST_HIT_T, GRAB_OTHER, GRAB_T,
	LEDGE_ID, LEDGE_T, RECOVERY_USED, AIRDODGE_USED,
	CD_N, CD_S, CD_U, CD_D, ## special cooldowns in ticks
	IN_PREV, BUF_BTN, BUF_T, TAP_DIR, TAP_T,
	KOS, FALLS, DMG_DEALT, HITS, MAX_COMBO, COMBO_HITS, COMBO_HITS_T,
	TEAM, R0, R1, R2, R3,
	STATE_D, ## planned length in ticks of the current timed state (LAND, ROLL, DOWN, GETUP, BLOCKSTUN, ..), 0 if open-ended
	FLAGS, ## FL_* bits below
	LEDGE_CD, LEDGE_N, ## ticks until a ledge can be grabbed again, ledge grabs since last touching the ground
	TECH_T, ## ticks left in which a tumble landing is teched
	REGEN_T, ## ticks until stamina regenerates
	BUF_DIR, ## directions held when the buffered button was pressed
	GRAB_IMM, ## ticks of grab immunity
	WEAPON, ULT_METER, ULT_T, ULT_AGE, MARK, ULT_STAGE, ULT_AUX, ULT_AUX2, RATE_ACCUM,
	PICKUP_SLOT, DRAW_T, DRAW_X, DRAW_Y,
	DURABILITY = 80, DURABILITY_MAX, ## equipped weapon life, fight ticks
	DMG_TAKEN, DMG_AVOIDED, COMBOS, ULT_USES, PICKUPS,
	ULT_TARGET, ULT_X, ULT_Y, ULT_MASK, ## target slot (-1 none), coordinates, one hit per victim
	SLOW_T, GUARD_T, ## Nolan attack slow and Mason ally protection, fight ticks
	WEAPON_DROP_X, WEAPON_DROP_Y, WEAPON_DROP_DUR, WEAPON_DROP_MAX,
	COMBO_TARGET, ## attacker combo ownership, prevents cross-victim chains
	WIND_T, ## ticks of disrupted air control (Twin Tempest)
	AIM, ## bow tilt in degrees, local to the facing, positive is down
	MARKS, ## two bits per Holy Spin owner, remaining falls. MARK is the visible owner + 1.
	AERIAL_KOS, RECOVERIES, DODGES, ## per-fighter totals for match results
	AERIAL_HIT, ## last credited hit came from an aerial (on the victim)
	OFFSTAGE, EVADED, ## awaiting a safe return, already credited this dodge
	AIR_SHOTS, ## bit per live arrow slot launched in the air
	SIZE
}

const FL_TAP_SPRINT := 1 ## sprint started with a double tap
const FL_HIT := 2 ## the current move has connected (hit or blocked)
const FL_TUMBLE := 4 ## the pending or current launch is a tumble
const FL_LAND_ROLL := 8 ## this ROLL is a momentum roll out of a landing (Kaden)
const FL_EXHAUSTED := 16 ## stamina ran out, no sprint until it recovers
const FL_LEDGE_ROLL := 32 ## this LEDGE_CLIMB is a ledge roll
const FL_LEDGE_ATTACK := 64 ## this LEDGE_CLIMB ends in an attack
const FL_LAUNCH := 256 ## launch velocity in KBX/KBY is applied when hitlag ends
const FL_JUMP_CUT := 512 ## releasing jump still shortens this jump
const FL_AIR_START := 1024 ## the current move started in the air
const FL_ABSOLUTE := 2048 ## confirmed guaranteed launch, protected through the first blast crossing
