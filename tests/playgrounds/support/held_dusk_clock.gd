extends WorldClock
## A world clock whose sky stops before nightfall while its time runs on, so quotas and strikes keep their pace.
## It shows the first day until next_morning().
const LAST_HOUR := 17.5 ## Sunset is at 18:00.
const MORNING := 8.0
var held := true


## The second day begins, however long the held one lasted.
func next_morning() -> void:
	held = false
	set_time(super.day_number() + 1, MORNING)


func day_number() -> int:
	return 1 if held else 2


func hour_of_day() -> float:
	return minf(elapsed_seconds / 3600.0, LAST_HOUR) if held else super()


## The corner clock agrees with the sky.
func _notify_minute() -> void:
	super()
	if not held: return
	var minute := floori(hour_of_day() * 60.0)
	if is_instance_valid(label): label.text = "DAY 1   %02d:%02d" % [minute / 60, minute % 60]
