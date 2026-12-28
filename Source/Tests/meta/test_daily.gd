extends SceneTree

const Daily = preload("res://Scripts/story/daily.gd")
const Files = preload("res://Scripts/meta/user_files.gd")
const Harness = preload("res://Tests/meta/harness.gd")
var t := Harness.new()


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	await process_frame
	if not Files.is_temporary():
		t.check(false, "Daily checks require temporary storage")
		t.finish(self)
		return
	var save := root.get_node("Save")
	var dir := Files.base() + "daily/"
	Files.remove_dir(dir)
	DirAccess.make_dir_recursive_absolute(dir)
	save.dir = dir
	save.load_profile()
	var coins := int(save.profile.coins)
	Daily.now_override = 20000 * Daily.DAY_SECONDS - 1
	t.check(Daily.available(), "An existing profile without a claim record can claim")
	save.set("_read_only", true)
	t.check(Daily.claim().reason == "save" and Daily.available() and save.profile.coins == coins,
		"A refused write consumes neither the day nor the coins")
	save.set("_read_only", false)
	t.check(Daily.claim().coins == 1000 and Daily.seconds_left() == 1, "One second before UTC midnight")
	t.check(not Daily.claim().ok and save.profile.coins == coins + 1000, "A second click cannot double pay")
	save.load_profile()
	t.check(not Daily.available() and save.profile.coins == coins + 1000, "A reload retains the claim")
	Daily.now_override += 1
	t.check(Daily.available() and Daily.claim().ok and Daily.seconds_left() == 86400, "UTC midnight starts a fresh day")
	Daily.now_override -= 1
	t.check(not Daily.claim().ok and save.profile.coins == coins + 2000, "Stepping back across midnight cannot pay again")
	Daily.now_override += 20 * Daily.DAY_SECONDS
	t.check(Daily.claim().coins == 1000 and save.profile.coins == coins + 3000, "No streak requirement or stacked days")
	Daily.now_override += Daily.DAY_SECONDS
	save.profile.coins = Daily.COIN_LIMIT - 999
	t.check(Daily.claim().reason == "full" and Daily.available(), "Full wallets keep their unclaimed day")
	Daily.now_override = 0
	Files.remove_dir(dir)
	Files.cleanup()
	t.finish(self)
