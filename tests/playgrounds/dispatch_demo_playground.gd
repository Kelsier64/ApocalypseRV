extends Node
## The ten-minute demo behind the game's main menu: dispatching a unit starts dispatch_demo_world.tscn.
## A later scenario or --capture goes straight there. The menu is a child here instead of the running
## scene, so it never opens the player's own unit history.
const WORLD := "res://tests/playgrounds/dispatch_demo_world.tscn"
const WAKE := "Wake on the print bed" ## The scenario that starts from the menu.


func _ready() -> void:
	get_window().title = "ApocalypseRV - Dispatch Demo"
	if PlaygroundControls.scenario(WAKE) != WAKE or "--capture" in OS.get_cmdline_user_args():
		get_tree().change_scene_to_file.call_deferred(WORLD)
		return
	RunEnding.world_scene = WORLD
	var title: TitleScreen = preload("res://title/title_screen.tscn").instantiate()
	add_child(title)
	title.started.connect(queue_free.unbind(1)) # The demo loaded under the menu and is the running scene now.
