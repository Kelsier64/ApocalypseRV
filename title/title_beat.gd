class_name TitleBeat
extends RefCounted
## The timing of one sequence on the title screen. Every wait answers false once the sequence was cut,
## so whoever runs it returns instead of drawing over what came next.

var alive := true
var hurry := false ## Skips every wait that is left.
var _screen: TitleScreen
var _due := 0.0


func _init(screen: TitleScreen) -> void:
	_screen = screen
	_due = screen.clock


func wait(seconds: float) -> bool:
	# Due times add up, so steps shorter than a frame keep their pace; a long frame is not caught up on.
	_due = maxf(_due, _screen.clock - .05) + seconds
	while alive and not hurry and _screen.clock < _due: await _screen.ticked
	return alive
