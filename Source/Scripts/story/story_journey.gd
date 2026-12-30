extends RefCounted
## Where the student is in their training. Presentation only: it never locks, pays or saves anything.
## Chapters keep their own titles. This is the longer road that the story, the hall and the results share.

const STAGES: Array[String] = ["Intro Class", "White Belt", "First Test", "Color Belts", "Color Belts", "Color Belts",
	"Tournament", "Tournament", "Optional Leadership", "Black Belt Candidate", "Black Belt Candidate", "Final Testing"]
## Reaching black belt is not the end of training.
const AFTER := "Black Belt"
const SHEETS: Array[String] = ["res://Assets/Story/rivals.png", "res://Assets/Story/road.png", "res://Assets/Story/legacy.png"]
const PLATES := 12


static func stage(chapter: int) -> String:
	return AFTER if chapter > STAGES.size() else STAGES[clampi(chapter, 1, STAGES.size()) - 1]


## The illustration a dialogue line asks for with "plate", or -1 for the speaker's portrait.
static func plate(line: Dictionary) -> int:
	var index: Variant = line.get("plate", -1)
	return int(index) if (index is int or index is float) and index >= 0 and index < PLATES else -1
