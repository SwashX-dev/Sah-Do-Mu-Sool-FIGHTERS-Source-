extends RefCounted
## Offline bearer vouchers use a packaged allowlist of public commitments.
## Only a use count is saved per voucher. A local save and clock cannot enforce
## limits across installs. Account and global policies always require authority.

const Files := preload("res://Scripts/meta/user_files.gd")
const Exclusive := preload("res://Scripts/meta/exclusive.gd")
const Shop := preload("res://Scripts/meta/shop_service.gd")
const Trusted := preload("res://Scripts/promo/trusted_service.gd")
const MANIFEST := "res://Data/promotions.json"
const ALPHABET := "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"
const LENGTH := 28
const INPUT_LIMIT := 96
const MAX_USES := 2_000_000_000
const MAX_DATE := 253_402_300_799
const FIELDS := ["starts", "expires", "disabled", "max_per_account", "max_global", "account", "items", "coins", "tokens"]

var authority := Trusted.new()
var _vouchers: Dictionary = {}
var _catalogue := Shop.new()
var _save: Node
var _economy: Node


func _init() -> void:
	var root := (Engine.get_main_loop() as SceneTree).root
	_save = root.get_node("Save")
	_economy = root.get_node("Economy")
	var data: Variant = Files.parse(Files.read_text(MANIFEST))
	if data is Dictionary and _whole(data.get("version"), 1, 1) and data.get("vouchers") is Dictionary:
		_vouchers = data.vouchers


## Case and grouping are cosmetic. Reject non-ASCII input before case folding.
static func _proof(raw: String) -> String:
	if raw.length() > INPUT_LIMIT:
		return ""
	var code := ""
	for ch: String in raw:
		if ch in ["-", " ", "\t", "\n", "\r"]:
			continue
		if ch.unicode_at(0) > 127 or ch.to_upper() not in ALPHABET:
			return ""
		code += ch.to_upper()
	return ("sdms/v1/" + code).sha256_text() if code.length() == LENGTH else ""


static func _whole(value: Variant, maximum: int, minimum := 0) -> bool:
	return (value is int or value is float) and value >= minimum and value <= maximum and value == floorf(value)


## Every policy field is required. A missing, mistyped or future policy must
## never silently relax an account restriction, date or use cap.
func _rewards(row: Dictionary) -> PackedStringArray:
	if row.size() != FIELDS.size() or not row.has_all(FIELDS) or not row.disabled is bool \
			or not _whole(row.starts, MAX_DATE) or not _whole(row.expires, MAX_DATE) \
			or (row.expires != 0 and row.expires <= row.starts) \
			or not _whole(row.max_per_account, MAX_USES, 1) or not _whole(row.max_global, MAX_USES) \
			or not row.account is String or (row.account not in ["", "*"] and not Trusted.fingerprint(row.account)) \
			or not row.items is Array or not row.tokens is Dictionary or not _whole(row.coins, Shop.COIN_LIMIT):
		return []
	var labels := PackedStringArray()
	var seen := {}
	for key: Variant in row.items:
		if not key is String or seen.has(key) or Exclusive.source(key) != "developer":
			return []
		var item := _catalogue.item(key.get_slice(":", 0), key.get_slice(":", 1))
		if not Exclusive.valid_row(key, item):
			return []
		labels.append(item.name)
		seen[key] = true
	if row.coins > 0:
		labels.append("%d golden coins" % int(row.coins))
	var tokens: Dictionary = _economy.token_catalog()
	for key: Variant in row.tokens:
		if not tokens.has(key) or not _whole(row.tokens[key], Shop.TOKEN_LIMIT, 1):
			return []
		labels.append("%d × %s" % [int(row.tokens[key]), tokens[key].name])
	return labels


static func _error(reason: String) -> Dictionary:
	return {"ok": false, "reason": reason, "rewards": PackedStringArray()}


func redeem(input: String) -> Dictionary:
	if _save.get_meta(&"promo_busy", false) or _save.get_meta(&"shop_busy", false):
		return _error("busy")
	_save.set_meta(&"promo_busy", true)
	var result := await _claim(_proof(input))
	_save.remove_meta(&"promo_busy")
	return result


func _claim(proof: String) -> Dictionary:
	var digest := proof.sha256_text()
	if proof == "" or not _vouchers.get(digest) is Dictionary:
		return _error("invalid")
	var row: Dictionary = _vouchers[digest]
	var rewards := _rewards(row)
	if rewards.is_empty():
		return _error("content")
	if row.disabled:
		return _error("disabled")
	var owner := ""
	var key := digest
	if row.max_global > 0 or row.account != "":
		owner = authority.account()
		if owner == "":
			return _error("offline")
		# "*" requires a verified account without restricting the voucher to one owner.
		if row.account not in ["", "*"] and owner != row.account:
			return _error("account")
		key = (digest + "/" + owner).sha256_text()
	else:
		var now := int(Time.get_unix_time_from_system())
		if now < row.starts:
			return _error("early")
		if row.expires > 0 and now >= row.expires:
			return _error("expired")
	var ledger: Variant = _save.profile.get("promotions", {})
	if not ledger is Dictionary or not _whole(ledger.get(key, 0), MAX_USES):
		return _error("save")
	var used := int(ledger.get(key, 0))
	if used >= row.max_per_account:
		return _error("used")
	if not _fits(row):
		return _error("full")
	if owner != "":
		# Persist a random installation nonce before a remote attempt. A new save
		# cannot masquerade as a retry of the same account's previous request.
		if not ledger.has("_client"):
			var before: Dictionary = _save.profile.duplicate(true)
			ledger["_client"] = Crypto.new().generate_random_bytes(16).hex_encode()
			_save.profile["promotions"] = ledger
			if not _save.commit():
				_save.profile = before
				return _error("save")
		var client: Variant = ledger["_client"]
		if not client is String or client.length() != 32 or not client.is_valid_hex_number(false):
			return _error("save")
		var status := await authority.authorize(proof, owner, client, used + 1)
		if status != "authorized":
			return _error(status if status != "" else "offline")
		# Another operation may have updated the wallet while the request ran.
		ledger = _save.profile.get("promotions")
		if not ledger is Dictionary or not is_same(ledger.get("_client"), client) or not is_same(ledger.get(key, 0), used):
			return _error("save")
		if not _fits(row):
			return _error("full")
	return _commit(row, key, used + 1, rewards)


func _fits(row: Dictionary) -> bool:
	var profile: Dictionary = _save.profile
	if not _whole(profile.get("coins"), Shop.COIN_LIMIT - int(row.coins)) or not profile.get("tokens") is Dictionary:
		return false
	for token: String in row.tokens:
		if not _whole(profile.tokens.get(token, 0), Shop.TOKEN_LIMIT - int(row.tokens[token])):
			return false
	return true


func _commit(row: Dictionary, key: String, count: int, labels: PackedStringArray) -> Dictionary:
	var before: Dictionary = _save.profile
	var next := before.duplicate(true)
	_save.profile = next
	if not row.items.is_empty() and not Exclusive.grant(row.items):
		_save.profile = before
		return _error("content")
	next.coins += int(row.coins)
	for token: String in row.tokens:
		next.tokens[token] = int(next.tokens.get(token, 0)) + int(row.tokens[token])
	if not next.has("promotions"):
		next["promotions"] = {}
	next.promotions[key] = count
	if not _save.commit():
		_save.profile = before
		return _error("save")
	if row.coins > 0:
		_economy.emit_signal("coins_changed", int(_save.profile.coins), int(row.coins))
	return {"ok": true, "reason": "claimed", "rewards": labels}
