extends SceneTree
## Long runs with CPU brains on both sides. args: first wave, last wave, seed, hero level, heroes (1 or 2).
## Every wave must end by itself, stay valid in every tick and fit the snapshot rules of the network.
## A lost wave is reported and repeated with fresh stocks, so the whole range is always covered.
const Harness := preload("res://Tests/meta/harness.gd")
const Kit := preload("res://Tests/endless/endless_kit.gd")
const Run := preload("res://Scripts/endless/endless_run.gd")

const STYLES: Array[String] = ["kaden", "noel", "natalie", "gavin", "owen", "kyle", "mason", "nolan", "jonathan", "jovanni"]


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var t := Harness.new()
	var kit := Kit.new()
	kit.content = root.get_node("Content")
	var args := OS.get_cmdline_user_args()
	var first := int(args[0]) if args.size() > 0 else 1
	var last := int(args[1]) if args.size() > 1 else 4
	var seed_value := int(args[2]) if args.size() > 2 else 1
	var level: String = args[3] if args.size() > 3 else "expert"
	var seats := int(args[4]) if args.size() > 4 else 1
	var began := Time.get_ticks_msec()
	var heroes: Array = []
	for i in seats:
		heroes.append(kit.hero(STYLES[(seed_value + i * 3) % STYLES.size()]))
	var run := Run.create("solo" if seats == 1 else "local", heroes, seed_value, "long")
	# The road to the first wave: real offers, taken by the same rule a CPU partner uses.
	while run.wave < first:
		run.phase = "pick"
		run.cleared = run.wave
		for i: int in seats:
			run.heroes[i].picked = ""
			Run.auto_pick(run, i)
			run.heroes[i].bosses = run.wave / 5
		Run.next(run)
	var ended := true
	var sound := true
	var won := 0
	var fought := 0
	var stalled: Array[int] = []
	var ticks := 0
	var longest := 0
	var lines: Array[String] = []
	for n in range(first, last + 1):
		var out: Dictionary = kit.fight(run, level, Run.SECONDS * 60 + 600)
		fought += 1
		ended = ended and not out.report.is_empty()
		sound = sound and out.sound
		if out.report.is_empty():
			print("wave %d never ended: %s" % [n, Run.wave(run)])
			break
		ticks += out.report.ticks
		longest = maxi(longest, out.report.ticks)
		var w := Run.wave(run)
		var h: Dictionary = out.report.heroes[0]
		lines.append("%3d %-20s x%d %-5s %5.1fs falls %d taken %d dealt %d combo %d" % [n, w.title.left(20), w.foes.size(), "won" if out.report.cleared else ("clock" if out.report.stalled else "lost"), out.report.ticks / 60.0, h.falls, h.taken / 10, h.dealt / 10, h.combo])
		if out.report.stalled:
			stalled.append(n)
		won += int(out.report.cleared)
		Run.advance(run, out.report)
		if run.phase != "pick":
			# Not cleared: start the next wave fresh, so that the test still sees it.
			run.phase = "pick"
			run.cleared = run.wave
			for hero: Dictionary in run.heroes:
				hero.merge({"stocks": 3, "damage": 0, "weapon": [], "picked": ""}, true)
		for i: int in seats:
			Run.auto_pick(run, i)
		Run.next(run)
		if Run.clean(run) != run:
			sound = false
			print("run is no longer clean after wave %d" % n)
	print("\n".join(lines))
	t.check(ended and fought == last - first + 1, "waves %d to %d all ended, %d won by a %s hero" % [first, last, won, level])
	t.check(sound, "every state was valid (%d ticks)" % ticks)
	t.check(stalled.size() <= maxi(1, fought / 12), "safety clock on %d of %d waves %s, longest %.0fs" % [stalled.size(), fought, stalled, longest / 60.0])
	print("%d ms" % (Time.get_ticks_msec() - began))
	t.finish(self)
