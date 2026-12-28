extends RefCounted
## One local profile per machine. Wins, records and coins share a single save.
const Game := preload("res://Scripts/minigames/round.gd")


static func summary(profile: Dictionary) -> Dictionary:
	var raw: Variant = profile.get("minigames",{})
	var stats: Dictionary = raw.duplicate(true) if raw is Dictionary else {}
	for k in ["wins","played","coins"]:
		stats[k] = _count(stats.get(k,0))
	if not stats.get("modes") is Dictionary:
		stats.modes = {}
	for mode: String in Game.MODES:
		if not stats.modes.get(mode) is Dictionary:
			stats.modes[mode] = {}
		var item: Dictionary = stats.modes[mode]
		for k in ["played","wins","best"]:
			item[k] = _count(item.get(k,0))
	return stats


static func _count(n: Variant) -> int:
	return clampi(int(n),0,9007199254740991) if n is int or n is float else 0


static func finish(save: Node, economy: Node, game: Game, local: int, active_ticks: int) -> int:
	if not game.finished or game.settled or local < 0 or local >= game.players.size() or game.players[local].cpu:
		return 0
	var before: Dictionary = save.profile.duplicate(true)
	var stats := summary(before)
	var item: Dictionary = stats.modes[game.mode]
	var p: Dictionary = game.players[local]
	var won := int(game.winner == p.side)
	var balance := int(before.get("coins",0))
	# Short rounds pay proportionally. Idling and disconnects cannot farm coins.
	var coins := 0
	if active_ticks >= 12:
		coins = mini(999999999 - balance, roundi((10 + 20*won) * clampf(game.tick / 1200.0,0.10,1.0)))
	stats.coins += coins
	stats.played += 1
	stats.wins += won
	item.played += 1
	item.wins += won
	item.best = maxi(item.best, p.score)
	save.profile.minigames = stats
	save.profile.coins = balance + coins
	game.settled = true
	if not save.commit():
		save.profile = before
		game.settled = false
		return -1
	if coins:
		economy.coins_changed.emit(balance + coins,coins)
	return coins
