extends Control
## Boot scene. Hands the window to the router.

func _ready() -> void:
	App.attach(self)
	App.goto(&"boot")
