extends SceneTree
## Asks every configured STUN server for the public address of this machine. Prints types and timings,
## never addresses. A "srflx" candidate means the server answered.

const PeerLink := preload("res://Networking/peer_link.gd")
const NetConfig := preload("res://Networking/net_config.gd")


func _initialize() -> void:
	await process_frame
	var links := []
	var cfg := NetConfig.load_config()
	for url: String in cfg.stun:
		var link := PeerLink.new()
		var seen := {}
		var t0 := Time.get_ticks_msec()
		link.local_candidates.connect(func(list: Array) -> void:
			for c: Array in list:
				var kind := str(c[2]).get_slice(" typ ", 1).get_slice(" ", 0)
				if not seen.has(kind):
					seen[kind] = Time.get_ticks_msec() - t0)
		link.open([{"urls": [url]}], false, true)
		links.append([url, link, seen])
	var end := Time.get_ticks_msec() + 7000
	while Time.get_ticks_msec() < end:
		for l: Array in links:
			l[1].poll()
		await process_frame
	var good := 0
	for l: Array in links:
		print("%s %s: %s" % ["PASS" if l[2].has("srflx") else "INFO", l[0], l[2]])
		good += 1 if l[2].has("srflx") else 0
		l[1].close()
	print("%s %d of %d STUN servers answered" % ["PASS" if good > 0 else "FAIL", good, links.size()])
	print("RESULT %s" % ("PASS" if good > 0 else "FAIL"))
	quit(0 if good > 0 else 1)
