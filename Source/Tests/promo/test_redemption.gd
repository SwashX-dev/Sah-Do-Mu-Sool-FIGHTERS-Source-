extends SceneTree
## The packaged manifest is never modified. Fixtures are local to this process.

const Service := preload("res://Scripts/promo/redemption.gd")
const Trusted := preload("res://Scripts/promo/trusted_service.gd")
const Exclusive := preload("res://Scripts/meta/exclusive.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
const Harness := preload("res://Tests/meta/harness.gd")
const VECTOR := "f7dc5040fa67b8b421163ffd2a1616b40b326d80d9bc2c8cc2fee608f1eaaca0"
var t := Harness.new()
var service: Service
var save: Node
var paid := 0


class TestAuthority extends Trusted:
	var accepted := {}
	var fault := ""
	var capacity := 1
	var requests := 0
	var owner := "fixture account".sha256_text()
	var overlap := ""

	func _post(body: Dictionary, _token: String) -> Dictionary:
		requests += 1
		if requests == 1:
			overlap = (await Service.new().redeem("")).reason
		await (Engine.get_main_loop() as SceneTree).process_frame
		if not accepted.has(body.request_id):
			if accepted.size() >= capacity:
				return {"ok": false, "reason": "limit"}
			accepted[body.request_id] = true
		var reply := {"ok": true, "commitment": body.proof.sha256_text(), "account": body.account,
			"request_id": body.request_id, "coins": 9000}
		match fault:
			"drop": return {}
			"switch": owner = "different".sha256_text()
			"save": (Engine.get_main_loop() as SceneTree).root.get_node("Save").set("_read_only", true)
			"full": (Engine.get_main_loop() as SceneTree).root.get_node("Save").profile.coins = Service.Shop.COIN_LIMIT
			"account", "request_id", "commitment": reply[fault] = 13
			"ok": reply[fault] = "wrong"
		return reply


func _initialize() -> void:
	_run.call_deferred()


func _fixture(index: int, changes := {}) -> String:
	var code := (Service.ALPHABET + Service.ALPHABET).substr(index, Service.LENGTH)
	var row := {"items": [], "coins": 25, "tokens": {}, "disabled": false, "starts": 0, "expires": 0,
		"max_per_account": 1, "max_global": 0, "account": ""}
	row.merge(changes, true)
	# Use JSON numbers, including fractional cases, just like the exported catalogue.
	service._vouchers[Service._proof(code).sha256_text()] = Files.parse(JSON.stringify(row))
	return code


func _run() -> void:
	await process_frame
	if not Files.is_temporary():
		quit(2)
		return
	save = root.get_node("Save")
	save.dir = Files.base() + "promo/"
	save.load_profile()
	root.get_node("Economy").coins_changed.connect(func(_balance: int, delta: int) -> void: paid += delta)
	service = Service.new()
	t.check(service._catalogue.errors.is_empty(), "Shop and exclusive catalogues agree")
	var manifest: Variant = Files.parse(Files.read_text(Service.MANIFEST))
	t.check(manifest is Dictionary and manifest.version == 1 and manifest.vouchers == service._vouchers,
		"Packaged promotion manifest loads")
	var valid := true
	for key: Variant in service._vouchers:
		valid = valid and Trusted.fingerprint(key) and not service._rewards(service._vouchers[key]).is_empty()
	t.check(valid, "Public manifest has valid commitments and policies")
	t.check(not service._vouchers.has(VECTOR), "Issuer fixture is absent from the shipped catalogue")
	service._vouchers = {}
	await _local_tests()
	await _remote_tests()
	await _screen_tests()
	# Give the Dummy audio driver time to release the menu and keypad sounds.
	var audio := root.get_node("AudioDirector")
	audio.stop_music(0.01)
	await create_timer(0.25).timeout
	audio.queue_free()
	await create_timer(0.25).timeout
	Files.remove_dir(save.dir)
	Files.remove_dir(Files.base() + "promo/")
	Files.cleanup()
	t.finish(self)


func _local_tests() -> void:
	var code := _fixture(0, {"items": ["outfit:blackout"], "tokens": {"char_gold": 3}})
	t.check(Service._proof(code).sha256_text() == VECTOR, "Python issuer and client derive the same commitment")
	var before: Dictionary = save.profile.duplicate(true)
	for bad: String in ["", code.left(-1), code + "X", "!" + code, "0" + code.substr(1), "ß" + code,
			" ".repeat(120) + code, code.reverse(), VECTOR, Service._proof(code)]:
		t.check((await service.redeem(bad)).reason == "invalid", "Reject unknown, malformed or non-secret input")
	var now := int(Time.get_unix_time_from_system())
	for args: Array in [[{"starts": now + 3600}, "early"], [{"expires": now}, "expired"],
			[{"disabled": true}, "disabled"], [{"starts": 20, "expires": 10}, "content"],
			[{"account": "player"}, "content"], [{"account": 0}, "content"], [{"max_global": -1}, "content"],
			[{"max_per_account": 0}, "content"], [{"disabled": 0}, "content"],
			[{"new_policy": true}, "content"], [{"coins": 0.5}, "content"], [{"coins": -1}, "content"],
			[{"coins": 0}, "content"], [{"tokens": {"unknown": 1}}, "content"],
			[{"tokens": {"rarity_gold": 0}}, "content"], [{"items": ["outfit:dragon"]}, "content"],
			[{"items": ["outfit:blackout", "title:og"]}, "content"],
			[{"items": ["badge:grandmaster"]}, "content"], [{"items": ["outfit:bogus"]}, "content"]]:
		t.check((await service.redeem(_fixture(1, args[0]))).reason == args[1], "Policy check for " + str(args[0].keys()[0]))
	t.check(save.profile == before and paid == 0, "Rejected codes never affect balances, ownership or receipts")
	save.profile.promotions[VECTOR] = -1
	t.check((await service.redeem(code)).reason == "save", "Corrupt ledger fails closed")
	save.profile.promotions.clear()
	save.profile.coins = Service.Shop.COIN_LIMIT - 24
	t.check((await service.redeem(code)).reason == "full" and not Exclusive.owns("outfit:blackout"), "Coin cap prevents partial grant")
	save.profile.coins = 0
	save.profile.tokens["char_gold"] = Service.Shop.TOKEN_LIMIT - 2
	t.check((await service.redeem(code)).reason == "full" and save.profile.coins == 0, "Token cap prevents partial grant")
	save.profile.tokens.clear()
	save.set("_read_only", true)
	t.check((await service.redeem(code)).reason == "save" and save.profile == before and paid == 0, "Save failure rolls back everything")
	save.set("_read_only", false)
	var formatted := "\t" + code.left(4).to_lower() + " - " + code.substr(4).to_lower() + "\n"
	var result := await service.redeem(formatted)
	t.check(result.ok and result.rewards.size() == 3 and save.profile.revision == before.revision + 1,
		"Grouped lowercase input yields all rewards in one commit")
	save.load_profile()
	t.check(save.profile.promotions.get(VECTOR) == 1 and save.profile.coins == 25 and paid == 25 \
		and save.profile.tokens.get("char_gold") == 3 and Exclusive.owns("outfit:blackout"), "Durable rewards and use count")
	t.check((await service.redeem(code)).reason == "used" and paid == 25, "Reformatted replay rejected after restart")
	var disk := Files.read_text(save.dir + "profile.sav")
	t.check(code not in disk and Service._proof(code) not in disk and formatted not in disk and code not in str(result),
		"No voucher or private proof in receipt, result or save")
	var multi := _fixture(2, {"max_per_account": 2, "starts": now - 1, "expires": now + 600})
	t.check((await service.redeem(multi)).ok and (await service.redeem(multi)).ok \
		and (await service.redeem(multi)).reason == "used" and paid == 75, "Configurable per-save use count")
	var items := Exclusive.items_for("developer")
	for i in items.size():
		var single := _fixture(i + 3, {"coins": 0, "items": [items[i]]})
		t.check((await service.redeem(single)).ok, "Individual grant for " + items[i])
	save.load_profile()
	for item: String in items:
		t.check(service._catalogue.owns(item.get_slice(":", 0), item.get_slice(":", 1)) \
			and save.profile.item_acquired.has(item), "Permanent shop ownership for " + item)


func _remote_tests() -> void:
	var server := TestAuthority.new()
	var online := _fixture(23, {"max_global": 1})
	var bound := _fixture(24, {"account": server.owner})
	var any_account := _fixture(26, {"account": "*"})
	var before: Dictionary = save.profile.duplicate(true)
	t.check((await service.redeem(online)).reason == "offline" and (await service.redeem(bound)).reason == "offline" \
		and (await service.redeem(any_account)).reason == "offline" and save.profile == before,
		"Account and global policies fail closed without a provider")
	service.authority = server
	Trusted.endpoint = "http://example.invalid/"
	Trusted.session = func() -> Dictionary: return {"account": server.owner, "token": "fixture"}
	t.check((await service.redeem(online)).reason == "offline", "Cleartext transport refused")
	Trusted.endpoint = "https://example.invalid/"
	var other := _fixture(25, {"account": "someone else".sha256_text()})
	t.check((await service.redeem(other)).reason == "account" and server.requests == 0, "Wrong account never submits")
	var owner := server.owner
	for fault: String in ["drop", "request_id", "account", "commitment", "ok", "switch", "save", "full"]:
		server.fault = fault
		var response := await service.redeem(online)
		t.check(not response.ok and paid == 75, "No payment on remote " + fault)
		server.owner = owner
		save.set("_read_only", false)
		save.load_profile()
	server.fault = ""
	t.check(server.overlap == "busy", "Overlapping submissions share one profile guard")
	t.check((await service.redeem(online)).ok and paid == 100 and server.accepted.size() == 1,
		"Lost reply or failed local write retries same request and ignores remote reward overrides")
	t.check((await service.redeem(online)).reason == "used", "A confirmed grant cannot be replayed")
	save.dir = Files.base() + "promo-second/"
	save.load_profile()
	t.check((await service.redeem(online)).reason == "limit" and save.profile.coins == 0,
		"A separate save is a distinct request subject to the trusted global cap")
	server.capacity = 2
	t.check((await service.redeem(bound)).ok and save.profile.coins == 25, "Account-specific award on verified account")
	server.capacity = 3
	t.check((await service.redeem(any_account)).ok and save.profile.coins == 50, "Per-account limit without a global cap")
	Trusted.session = Callable()
	Trusted.endpoint = ""


func _screen_tests() -> void:
	var scene := load("res://UI/Screens/redeem.tscn") as PackedScene
	var settings := root.get_node("Settings")
	var original: float = settings.get_value("ui_text_scale", 1.0)
	for scale: float in [1.0, 1.5]:
		settings.set_value("ui_text_scale", scale)
		var screen = scene.instantiate()
		if not screen.has_method("enter"):
			t.check(false, "Redeem scene compiles")
			screen.free()
			break
		screen.set_anchors_preset(Control.PRESET_TOP_LEFT)
		root.add_child(screen)
		screen.size = Vector2(1920, 1080)
		screen.enter({})
		await process_frame
		await process_frame
		t.check(screen._field.secret and screen._redeem.disabled and screen._keys.get_child_count() == 32,
			"Private blank field and complete keypad")
		t.check(screen._keys.get_global_rect().end.x <= 1808 and screen._scroll.get_global_rect().end.y < 966 \
			and screen._keys.get_global_rect().end.y < 862, "Form and keypad fit at text scale " + str(scale))
		var code := _fixture(27 if scale == 1.0 else 28, {"items": ["outfit:golden_dragon"], "coins": 0})
		screen._service._vouchers = service._vouchers
		screen._field.text = "?"
		screen._field.text_submitted.emit("?")
		t.check(screen._status.text == screen.ERRORS.invalid and screen._field.text == "", "Reject and clear invalid private entry")
		screen._keys.get_child(0).pressed.emit()
		screen._erase()
		t.check(screen._field.text == "", "Erase a keypad entry")
		for ch: String in code:
			for key: Button in screen._keys.get_children():
				if key.text == ch:
					key.pressed.emit()
					break
		t.check(screen._field.text == code and not screen._redeem.disabled and screen._redeem.has_focus(),
			"Keypad assembles a valid entry and moves focus to Redeem")
		screen._redeem.pressed.emit()
		await process_frame
		t.check(screen._status.text.contains("Golden Dragon") and screen._field.text.is_empty() \
			and code not in screen._status.text and screen._back.has_focus(), "Receipt names reward and clears secret")
		screen._field.text = code
		screen._field.text_submitted.emit(code)
		t.check(screen._status.text == screen.ERRORS.used, "Enter routes through the same replay checks")
		screen._field.text = code
		screen.leave()
		t.check(screen._field.text.is_empty(), "Navigation clears private input")
		screen.queue_free()
		await process_frame
	settings.set_value("ui_text_scale", original)
