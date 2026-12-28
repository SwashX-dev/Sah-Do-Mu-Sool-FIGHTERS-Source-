extends RefCounted
## Display in plain Labels only. Filtering is a convenience, not a guarantee.
## Preset-only mode accepts an exact allowlist in *both* directions.
const Proto := preload("res://Networking/protocol.gd")
const PHRASES := ["Hello!", "Good luck!", "Ready?", "One moment.", "Nice move!", "Good game!", "Rematch?", "Thanks!"]
const REASONS := ["Harassment", "Spam", "Unsafe content", "Impersonation"]
const DEFAULTS := {"rooms_only": false, "quick_only": false, "filter": true, "sounds": false, "badges": true, "visible": true}
const MAX_HISTORY := 100
const MAX_NAMES := 100
const MAX_REPORTS := 20

# Cover common addresses, links and pasted credentials. Never make text into links.
static var _contact := RegEx.create_from_string(r"(?i)(?:\b(?:\d{1,3}\.){3}\d{1,3}\b|(?:[\da-f]{0,4}:){2,7}[\da-f]{0,4}:[\da-f]{0,4}|(?:https?://|www\.)\S+|\S+@\S+\.\S+|\b(?:password|token|passcode)\s*[:=]\s*\S+)")
static var _language := RegEx.create_from_string(r"(?i)\b(?:fuck(?:ing|er|ed)?|shit(?:ty)?|bitch(?:es)?|asshole|bastard|dick|cunt|slut|kys|kill yourself)\b")


static func contains_contact(value: String) -> bool:
	return _contact.search(value) != null


static func display(value: String, filter: bool) -> String:
	var safe := _contact.sub(Proto.clean_text(value), "[private]", true)
	return _language.sub(safe, "•••", true) if filter else safe


static func safe_name(raw: Variant) -> String:
	var label := Proto.clean_name(raw)
	return "Player" if contains_contact(label) else label
