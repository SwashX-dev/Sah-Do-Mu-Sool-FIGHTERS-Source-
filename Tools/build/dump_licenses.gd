extends SceneTree
## Writes the licence texts of Godot and every library inside it, as reported by the engine itself.
## Usage: godot --headless --path Source -s <absolute path of this file> -- <output file>


func _initialize() -> void:
	var out := PackedStringArray()
	out.append("GODOT ENGINE\nhttps://godotengine.org/license\n\n" + Engine.get_license_text())
	out.append("\n\nTHIRD-PARTY COMPONENTS INSIDE GODOT ENGINE\n")
	for component: Dictionary in Engine.get_copyright_info():
		out.append("\n" + str(component["name"]))
		for part: Dictionary in component["parts"]:
			for line: String in part["copyright"]:
				out.append("  (c) " + line)
			out.append("  Licence: " + str(part["license"]))
	out.append("\n\nLICENCE TEXTS\n")
	var texts := Engine.get_license_info()
	for key: String in texts:
		out.append("\n---- %s ----\n\n%s" % [key, texts[key]])
	var file := FileAccess.open(OS.get_cmdline_user_args()[0], FileAccess.WRITE)
	file.store_string("\n".join(out) + "\n")
	file.close()
	quit(0)
