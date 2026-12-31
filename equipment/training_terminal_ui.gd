extends CanvasLayer
signal close_requested
const COMPONENTS = preload("res://equipment/terminal_components.gd")
const MANUAL = preload("res://equipment/training_manual.gd")
const PAGE_IDS := ["reference", "manual"]
const PAGE_NAMES := ["Controls", "Manual"]
var current_page := "manual"
var controls: Dictionary = {}
var _screen: Control
var _body: VBoxContainer
var _pages: Dictionary = {}
var _reference: Label
var _manual: Label
var _search: LineEdit

func _ready() -> void:
	layer = 20
	# A container root can retain its content's minimum height beyond the
	# viewport. Keep the viewport frame independent of scroll-page contents.
	_screen = Control.new()
	_screen.name = "Screen"
	_screen.theme = RVTerminalTheme.make()
	add_child(_screen)
	var background := ColorRect.new()
	background.color = RVTerminalTheme.BACKGROUND
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_screen.add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	_screen.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.offset_bottom = -60
	margin.clip_contents = true
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 20)
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", COMPONENTS.PAGE_SPACING)
	margin.add_child(_body)
	COMPONENTS.label(_body, "FIELD TERMINAL / CIVIL DEFENSE", RVTerminalTheme.CYAN)
	var navigation := HFlowContainer.new()
	_body.add_child(navigation)
	for index in PAGE_IDS.size():
		var id: String = PAGE_IDS[index]
		controls[id] = COMPONENTS.button(navigation, "F%d %s" % [index + 1, PAGE_NAMES[index]], select_page.bind(id))
	_reference = COMPONENTS.label(_page("reference", "Controls"), "")
	var manual_body := _page("manual", "Survival manual")
	_search = LineEdit.new()
	_search.placeholder_text = "Search manual"
	_search.context_menu_enabled = false
	_search.text_changed.connect(_refresh_manual.unbind(1))
	manual_body.add_child(_search)
	_manual = COMPONENTS.label(manual_body, "")
	# Keep keyboard guidance outside page/container minimum-size negotiation.
	# Pages may scroll, but their content cannot displace the viewport footer.
	var footer := COMPONENTS.label(_screen, "F1-F2 Pages   Tab Focus   Enter Select   Esc Close", RVTerminalTheme.DIM)
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	footer.offset_left = 20
	footer.offset_right = -20
	footer.offset_top = -56
	footer.offset_bottom = -16
	footer.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	UILayout.attach(self, _screen)
	select_page("manual", false)

func _page(id: String, heading: String) -> VBoxContainer:
	var scroll := COMPONENTS.scroll_page(_body)
	_pages[id] = scroll
	return COMPONENTS.panel(scroll, heading, COMPONENTS.PAGE_SPACING)

func on_open() -> void:
	get_node("/root/Sfx").ui(&"open")
	_search.text = ""
	select_page("manual")

func select_page(id: String, focus: bool = true) -> void:
	if not _pages.has(id): return
	if visible and current_page != id: get_node("/root/Sfx").ui(&"page")
	current_page = id
	for page in _pages: _pages[page].visible = page == id
	_reference.text = MANUAL.format("key reference")
	_refresh_manual()
	if focus: controls[id].grab_focus()

func _refresh_manual() -> void:
	_manual.text = MANUAL.format(_search.text)

func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey or not event.pressed or event.echo: return
	if event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		get_node("/root/Sfx").ui(&"close")
		close_requested.emit()
	elif event.keycode >= KEY_F1 and event.keycode <= KEY_F2:
		get_viewport().set_input_as_handled()
		select_page(PAGE_IDS[event.keycode - KEY_F1])
