extends SceneTree
## Isolated profiles only. No route or user data required.
const Wire := preload("res://Scripts/social/friend_wire.gd")
const Store := preload("res://Scripts/social/friend_store.gd")
const Box := preload("res://Networking/crypto_box.gd")
const Files := preload("res://Scripts/meta/user_files.gd")
var fails := 0


func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		fails += 1


func _initialize() -> void:
	await process_frame
	if not Files.is_temporary():
		print("SKIP Friends checks require the temporary -s profile")
		quit()
		return
	var first := Store.new()
	var second := Store.new()
	var dir := "user://friends-test-" + Box.random_hex(6)
	first.start(dir)
	second.start(dir + "-2")
	check(first.id != second.id and first.error == "" and second.error == "", "Independent persistent keys")
	check(Wire.parse(Wire.display(first.id).to_lower()) == first.id and Wire.parse("FIGHTER-!!!!") == "", "Shareable code round trip and invalid code")
	var token := Box.random_hex(16)
	var bytes := Wire.pack(first.key, second.id, second.key.save_to_string(true), {"t":"ask", "name":"Private", "token":token, "char":"noel", "title":"Champion"})
	var msg := Wire.unpack(second.key, second.id, bytes)
	check(msg.get("src") == first.id and msg.msg.token == token and msg.msg.name == "Private", "Authenticated request")
	check(Wire.unpack(first.key, first.id, bytes).is_empty() and bytes.hex_encode().find("Private".to_utf8_buffer().hex_encode()) == -1, "Private payload restricted to recipient")
	bytes[bytes.size() - 1] ^= 1
	check(Wire.unpack(second.key, second.id, bytes).is_empty(), "Damaged envelope refused")
	var proof := Wire.sign_card(first.key, "chat/session")
	check(Wire.verify_card(proof, "chat/session") == first.id and Wire.verify_card(proof, "another") == "", "Profile proof bound to session")
	first.data.friends[second.id] = {"pub":second.key.save_to_string(true), "token":token, "name":"Fighter", "char":"noel", "title":"", "at":1}
	check(first.commit(), "Write friendship")
	var copy := Store.new()
	copy.start(dir)
	check(copy.id == first.id and copy.data.friends.has(second.id), "Key and friendship survive reload")
	first.data.options.status = "dnd"
	check(first.commit() and not copy.commit(), "Stale writer refused")
	var malformed := dir + "-bad"
	DirAccess.make_dir_recursive_absolute(malformed)
	Files.write_atomic(malformed.path_join("friends-v1.json"), "{")
	var damaged := Store.new()
	damaged.start(malformed)
	check(damaged.id == "" and damaged.error != "" and Files.read_text(malformed.path_join("friends-v1.json")) == "{", "Never replace unreadable identity")
	for folder in [dir, dir + "-2", malformed]:
		Files.remove_dir(folder)
	var app := root.get_node("App")
	var friends := root.get_node("Friends")
	while friends._loader != null:
		await process_frame
	check(not friends.friend_code().is_empty() and not friends.is_online(), "New profile stays offline")
	await app.goto(&"friends")
	var scene: Control = app.screen
	if scene != null and scene.has_method("_select"):
		for tab in ["friends", "requests", "party", "recent", "invites", "privacy"]:
			scene._select(tab)
			for frame in 3:
				await process_frame
			check(scene._tab == tab and scene._rows.get_child_count() > 0 and scene._scroll.size.x > 0 and scene._scroll.size.y > 0, "Screen opens " + tab)
			check(scene._scroll.get_global_rect().end.x <= scene.size.x and scene._scroll.get_global_rect().end.y <= scene.size.y, "Panel contained " + tab)
		scene._cycle("keyboard")
		await process_frame
		check(friends.option("keyboard") == "F6", "Keyboard rebind")
		var settings := root.get_node("Settings")
		var scale_before: float = settings.get_value("ui_text_scale", 1.0)
		settings.set_value("ui_text_scale", 1.5)
		await app.goto(&"friends", {"tab":"requests"})
		scene = app.screen
		for frame in 3:
			await process_frame
		check(scene._online.get_global_rect().end.y <= scene.size.y - 100.0, "Large text keeps account controls in bounds")
		check(scene._copy.get_global_rect().end.x < scene.size.x and scene._copy.get_global_rect().end.y < scene._main.global_position.y, "Large text leaves header clear")
		check(scene._field.size.x > 400 and scene._scroll.size.y > 150, "Large text allows code input and request navigation")
		settings.set_value("ui_text_scale", scale_before)
	else:
		check(false, "Friends scene")
	root.get_node("AudioDirector").stop_music(0)
	await create_timer(0.4).timeout
	print("Friend errors = ", fails)
	quit(1 if fails else 0)
