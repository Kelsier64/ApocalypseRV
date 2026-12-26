extends Resource
class_name OverprintSettings
## Chase tuning for the Overprint. Distances are metres, times are seconds.

@export_group("Hearing")
## Multiplies the radius of every indoor noise. It hunts by sound alone, so it hears further than a Raker.
@export var hearing := 2.5
## The same while it hunts or searches.
@export var hunting_hearing := 3.5
## The same while it sleeps, when walls also muffle: noises on its floor have to come round through the doorways.
@export var sleeping_hearing := 1.25
## Distance added for each floor between it and the noise.
@export var floor_muffle := 12.0
## Steps this close in time make a trail, and it runs on along the trail where the sound ends.
@export var trail_seconds := 1.5
## Doorways it runs on through before it stops to listen.
@export var guesses := 2
## How long it ignores a noise from a place it has found empty.
@export var machine_seconds := 60.0
## Distance from the line of its body at which it notices anyone, however quiet. Walls block it.
@export var sense := 4.0
## The same while it sleeps. It comes for them at once, without the moment a noise takes to wake it.
@export var sleeping_sense := 3.6
@export_group("Movement")
@export var top_speed := 9.5
@export var acceleration := 5.0
@export var braking := 12.0
@export var creep_speed := 1.6
## Its pace while it wanders, once it has been woken.
@export var patrol_speed := 2.4
## Radians per second.
@export var turn_rate := 3.2
## Share of its speed left while it faces away from where it wants to go.
@export_range(0.0, 1.0) var turning_speed := 0.25
@export_group("Doorways")
## Time one doorway holds it, from the first hands through to the shoulders.
@export var doorway_seconds := 1.6
@export_group("Reactions")
@export var wake_seconds := 1.8
@export var react_seconds := 0.4
@export var listen_seconds := 3.0
@export var grope_seconds := 4.0
## Places it feels out before it gives up and wanders on.
@export var searches := 3
@export var search_radius := 7.0
@export_group("Reach")
@export var strike_range := 3.4
@export var strike_reach := 0.9
## Speed it throws itself forward at as its arms close.
@export var lunge_speed := 3.5
@export var doorway_reach := 0.6
@export var grope_reach := 0.35
@export var strike_wait := 1.2
## After a kill it spares the revived player this long, counted from when it leaves.
@export var spare_seconds := 6.0
## Time it takes to haul a caught player into its body.
@export var seize_seconds := 1.2
@export_group("Size")
## The most middles it starts with. It grows by one for every body it takes.
@export var largest_start := 2
## Shares of the values above for the smallest and the largest. A big one hears
## further and runs faster, but every doorway holds it longer.
@export var size_speed := Vector2(0.9, 1.12)
@export var size_hearing := Vector2(0.85, 1.3)
@export var size_doorway := Vector2(0.6, 1.5)
@export_group("Remains")
## Time it stays with a body it has found.
@export var fuse_seconds := 3.0
