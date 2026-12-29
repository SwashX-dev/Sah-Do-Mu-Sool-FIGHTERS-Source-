extends "res://Scripts/match/local_session.gd"
## A local match whose controls stay quiet until every button that opened or resumed it has been released.

var _held := {}


## seats: the fighters played by people.
func hold_input(seats: int) -> void:
	for i in seats:
		_held[i] = true


func advance(local_inputs: PackedInt32Array) -> int:
	if _held.is_empty():
		return super(local_inputs)
	var inputs := local_inputs.duplicate()
	for i: int in _held.keys():
		if i >= inputs.size() or inputs[i] == 0:
			_held.erase(i)
		else:
			inputs[i] = 0
	return super(inputs)
