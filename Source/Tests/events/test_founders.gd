extends SceneTree

const Founders := preload("res://Scripts/meta/founders.gd")
const Exclusive := preload("res://Scripts/meta/exclusive.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
const Harness := preload("res://Tests/meta/harness.gd")
const START := "2026-12-28T18:23:47Z"
const OPEN := "Mon, 28 Dec 2026 18:23:47 GMT"
const LAST := "Mon, 04 Jan 2027 18:23:46 GMT"
const END := "Mon, 04 Jan 2027 18:23:47 GMT"
var t := Harness.new()
var payments: Array = []


func _initialize() -> void:
	run.call_deferred()


static func fixture(date: String, fields := {}) -> Array:
	var release := {"tag_name": "v2.1.0", "published_at": START, "draft": false, "prerelease": false}
	release.merge(fields, true)
	return [HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(["dAtE: " + date]), JSON.stringify(release).to_utf8_buffer()]


func run() -> void:
	await process_frame
	if not Files.is_temporary():
		t.check(false, "Disposable save required")
		t.finish(self)
		return
	var save := root.get_node("Save")
	var dir := Files.base() + "founders/"
	save.dir = dir
	save.load_profile()
	root.get_node("Economy").coins_changed.connect(func(_balance: int, amount: int) -> void: payments.append(amount))
	var initial: Dictionary = save.profile.duplicate(true)
	t.check(await Founders.claim() == "offline", "No authority, no payout")
	var missing := fixture(OPEN)
	missing[1] = 404
	Founders.test_response = missing
	t.check(await Founders.claim() == "pending", "Missing public release")
	var invalid := [
		fixture(OPEN, {"tag_name": "v2.1.1"}), fixture(OPEN, {"draft": true}),
		fixture(OPEN, {"prerelease": true}), fixture(OPEN, {"published_at": null}),
		fixture(OPEN, {"published_at": "2026-02-30T10:00:00Z"}), fixture(OPEN, {"published_at": START.left(-1)}),
		fixture("Mon, 28 Dec 2026 18:23:46 GMT"), fixture("Mon, 28 Dec 2026 18:23:47 EST"),
		fixture("Sun, 28 Dec 2026 18:23:47 GMT"), fixture(""), fixture("Mon, 28 Dec 2026 18:60:00 GMT"),
		[0, 200, PackedStringArray(), fixture(OPEN)[3]],
		[0, 200, PackedStringArray(["Date: " + OPEN, "Date: " + LAST]), fixture(OPEN)[3]],
		[0, 200, PackedStringArray(["Date: " + OPEN, "Age: 12"]), fixture(OPEN)[3]],
		[0, 200, fixture(OPEN)[2], "{".to_utf8_buffer()], [0, 403, fixture(OPEN)[2], fixture(OPEN)[3]],
		[HTTPRequest.RESULT_TIMEOUT, 200, fixture(OPEN)[2], fixture(OPEN)[3]],
	]
	for i in invalid.size():
		Founders.test_response = invalid[i]
		t.check(await Founders.claim() == "offline" and save.profile == initial, "Invalid sample %d rejected" % i)
	Founders.test_response = fixture(OPEN)
	t.check(await Founders.refresh(true), "Exact opening instant")
	var s := Founders.status()
	t.check(s.remaining == 604800 and Time.get_datetime_string_from_unix_time(s.ends) == "2027-01-04T18:23:47",
		"Exactly 168 hours, including across the new year")
	t.check(Founders.local_end(s.ends).contains("UTC") and Founders.caption().contains("7d 00:00:00"), "Local date and countdown")
	Founders.test_response = []
	t.check(await Founders.claim() == "offline" and save.profile == initial, "Cached time cannot pay offline")
	Founders.test_response = fixture(LAST, {"published_at": "2026-12-29T18:23:47Z"})
	t.check(await Founders.claim() == "offline", "Moving release date rejected")
	Founders.test_response = fixture(LAST)
	save.profile.coins = save.COIN_LIMIT - 49999
	t.check(await Founders.claim() == "full" and not Founders.status().claimed, "Full wallet retains claim")
	save.profile.coins = 7
	save.profile.tokens = {"char_gold": 2, "rarity_gold": 5, "other": 1}
	save.profile.erase(Founders.KEY)
	var before: Dictionary = save.profile.duplicate(true)
	save.set_meta(&"shop_busy", true)
	t.check(await Founders.claim() == "catalog" and save.profile == before, "Blocked inventory is atomic")
	save.remove_meta(&"shop_busy")
	save.set("_read_only", true)
	t.check(await Founders.claim() == "save" and save.profile == before and payments.is_empty(), "Rollback before notification")
	save.set("_read_only", false)
	t.check(await Founders.claim() == "claimed" and Founders.status().remaining == 1, "Existing profile, final second")
	t.check(await Founders.claim() == "already" and payments == [50000], "Double click pays once")
	save.load_profile()
	t.check(save.profile.coins == 50007 and save.profile.tokens == {"char_gold": 7, "rarity_gold": 10, "other": 1},
		"Coins and both premium token balances persisted")
	t.check(await Founders.claim() == "already" and save.profile.get(Founders.KEY) == s.ends - 1, "Receipt survives reload")
	for item in Exclusive.items_for("og"):
		t.check(Exclusive.owns(item), "Permanent ownership " + item)
	save.dir = Files.base() + "fresh/"
	save.load_profile()
	Founders.test_response = fixture(OPEN)
	t.check(await Founders.claim() == "offline", "Server time going backwards rejected")
	Founders.test_response = fixture(LAST)
	t.check(await Founders.claim() == "claimed", "New profile during event")
	save.dir = Files.base() + "late/"
	save.load_profile()
	Founders.test_response = fixture(END)
	t.check(await Founders.claim() == "ended" and not Founders.status().claimed and payments.size() == 2, "Exact expiry is exclusive")
	save.dir = dir
	save.load_profile()
	t.check(Founders.status().claimed and Exclusive.owns("badge:og") and save.profile.coins == 50007, "No forfeiture after expiry")
	for folder in [dir, Files.base() + "fresh/", Files.base() + "late/"]:
		Files.remove_dir(folder)
	Files.cleanup()
	t.finish(self)
