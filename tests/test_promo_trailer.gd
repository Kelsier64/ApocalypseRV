extends "res://tests/support/promo_takes.gd"

const TAKES := ["T1", "T2", "T3", "T4", "T5", "T6"]

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	await _check_takes(TAKES)
	await _finish("promo trailer stages, narration and chase continuity")
