extends WorldClock
## A world clock whose sky stops before nightfall while its time runs on, so quotas and strikes keep their pace.
const LAST_HOUR := 17.5 ## Sunset is at 18:00.


func hour_of_day() -> float:
	return minf(elapsed_seconds / 3600.0, LAST_HOUR)


## The corner clock agrees with the sky.
func _notify_minute() -> void:
	super()
	var minute := floori(hour_of_day() * 60.0)
	if is_instance_valid(label): label.text = "DAY 1   %02d:%02d" % [minute / 60, minute % 60]
