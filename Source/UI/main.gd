extends Control
## Boot scene. Hands the window to the router.

func _ready() -> void:
	App.attach(self)
	Save.save_conflict.connect(_warn_conflict, CONNECT_DEFERRED)
	App.goto(&"boot")


func _warn_conflict() -> void:
	App.alert("Profile changed", "Another copy of the game saved this profile. This window can no longer save. Close it and reopen the game to load your latest progress.")
