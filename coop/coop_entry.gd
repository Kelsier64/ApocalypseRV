extends RefCounted
class_name CoopEntry
## The hidden way in, until co-op has been accepted: arguments after `--`, and nothing on the menu.
## --coop-host[=port] opens a run others can join. --coop-join=address[:port] joins one.

static var _closed := "" ## Why the last run ended, for the title to say.

## [hosting, address, port], or nothing when this is solo play.
static func requested(arguments := OS.get_cmdline_user_args()) -> Array:
	for argument in arguments:
		var value := argument.get_slice("=", 1) if "=" in argument else ""
		if argument == "--coop-host" or argument.begins_with("--coop-host="):
			return [true, "", value.to_int() if value.is_valid_int() else CoopSession.PORT]
		if argument.begins_with("--coop-join="):
			var port := value.get_slice(":", 1) if ":" in value else ""
			return [false, value.get_slice(":", 0), port.to_int() if port.is_valid_int() else CoopSession.PORT]
	return []

## Gives the title screen its link. Returns without one in solo play.
static func bind(title: TitleScreen) -> void:
	var wanted := requested()
	if wanted.is_empty() and not Coop.active(): return
	if not _closed.is_empty(): title.coop_notice = _closed
	_closed = ""
	if not Coop.active() or Coop.session.stage == CoopSession.Stage.CLOSED:
		if Coop.active(): Coop.session.free()
		if CoopSession.open(wanted[0], wanted[1], wanted[2]) == null:
			title.coop_notice = "Link failed: port %d is in use" % wanted[2]
			return
	var session := Coop.session
	session.roster_changed.connect(title.queue_redraw_menu)
	session.closed.connect(func(reason: String) -> void:
		if is_instance_valid(title) and not title.starting: title.coop_notice = reason)
	if not session.is_host: session.run_started.connect(title.start_linked)

static func status(session: CoopSession) -> String:
	if session.stage == CoopSession.Stage.CLOSED: return "link: lost"
	if not session.is_host and session.roster.is_empty(): return "link: searching"
	var count := "units linked: %d/%d" % [session.roster.size(), CoopSession.MAX_PLAYERS]
	return count if session.is_host else count + ", waiting for dispatch"

## The seed has to be one number for everyone.
static func rules(title: TitleScreen) -> Dictionary:
	var chosen: int = title.commands.pending_seed if title.commands.pending_seed >= 0 else title.world_seed
	if chosen < 0: chosen = absi(hash([Time.get_unix_time_from_system(), Time.get_ticks_usec()]))
	return {"seed": chosen, "difficulty": Difficulty.current}
