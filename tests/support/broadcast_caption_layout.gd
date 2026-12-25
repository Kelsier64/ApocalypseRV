extends RefCounted

static func use_longest_template(schedule: BroadcastSchedule) -> void:
	schedule.rng.seed = 42
	var longest := ""
	for template in schedule.templates:
		if template.length() > longest.length():
			longest = template
	schedule.templates = PackedStringArray([longest])

## A captioned broadcast from a 3D speaker in the player's world, for places with no dispatch equipment.
static func start_receiver(player: CharacterBody3D) -> AudioStreamPlayer3D:
	var schedule := preload("res://core/audio/broadcast_schedule.tscn").instantiate() as BroadcastSchedule
	use_longest_template(schedule)
	var source := AudioStreamPlayer3D.new()
	player.add_child(source)
	source.stream = schedule.draw()
	source.play()
	BroadcastCaptions.show_for(source, schedule.caption)
	schedule.free()
	return source

static func verify(player: CharacterBody3D, source: AudioStreamPlayer3D, check: Callable, manager: PoiInstanceManager = null) -> void:
	var tree := player.get_tree()
	var window := tree.root
	var previous_size := window.size
	var captions := window.get_node_or_null(NodePath(BroadcastCaptions.NODE_NAME)) as BroadcastCaptions
	check.call(captions != null and captions.source == source and captions._panel.visible,
		"%s publishes a visible caption" % source.get_path())
	if captions == null: return

	var interaction = player.interaction
	var was_processing: bool = interaction.is_physics_processing()
	interaction.set_physics_process(false)
	interaction.repair_label.text = "Hold H to repair"
	interaction.repair_label.show()
	interaction.action_panel.show()
	interaction._control_hints.present({"F": "Place", "RMB": "Toggle", "G": "Drop"})
	var controls: Array[Control] = [
		player.inventory_ui.slots_container, player.inventory_ui.selected_name,
		interaction.action_panel, interaction.aim_marker.get_child(0), interaction._control_hints._layout,
		player.health_bar.panel,
	]
	for size in [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(600, 1000), Vector2i(640, 360)]:
		window.size = size
		# Allow the interior composite, HUD scale, and deferred container layout to settle.
		for frame in range(4):
			await tree.process_frame
		var detail := "%s at %s" % [source.get_path(), size]
		var panel := _rect(captions._panel)
		check.call(window.get_visible_rect().size == Vector2(size), detail + " uses the requested window size")
		check.call(captions._panel.is_visible_in_tree() and panel.has_area() and window.get_visible_rect().encloses(panel),
			detail + " fits the visible window")
		check.call(captions._label.get_line_count() > 1 and captions._label.get_visible_line_count() == captions._label.get_line_count(),
			detail + " shows every line of the wrapped caption")
		var composite := Transform2D.IDENTITY
		if manager != null:
			check.call(manager._display.visible and manager._display.texture == manager.viewport.get_texture()
				and captions.layer > manager._layer.layer, detail + " draws over the POI composite")
			composite = manager._display.get_global_transform_with_canvas().scaled_local(manager._display.size / Vector2(manager.viewport.size))
		check.call(controls[0].is_visible_in_tree() and interaction.action_panel.is_visible_in_tree(),
			detail + " shows the hotbar and action prompt")
		if controls[1] != null and controls[1].is_visible_in_tree():
			check.call(not _rect(controls[1]).intersects(_rect(interaction.action_panel)),
				detail + " action prompt clears the selected item name")
		for control in controls:
			if control != null and control.is_visible_in_tree():
				var hud_rect := composite * _rect(control)
				check.call(not panel.intersects(hud_rect), "%s caption %s clears %s %s" % [detail, panel, control.name, hud_rect])
	window.size = previous_size
	interaction.action_panel.hide()
	interaction._control_hints.hide()
	interaction.set_physics_process(was_processing)

static func _rect(control: Control) -> Rect2:
	return control.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, control.size)
