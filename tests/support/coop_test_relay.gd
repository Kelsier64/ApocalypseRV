extends RefCounted
class_name CoopTestRelay
## A UDP relay on its own thread that holds every packet back and loses a few.
var half_trip_ms := 40
var jitter_ms := 8
var loss := 0.01
var _listener := PacketPeerUDP.new()
var _outlet := PacketPeerUDP.new()
var _thread := Thread.new()
var _running := true
var _client := ["", 0]

func _init(port: int, target: int) -> void:
	_listener.bind(port, "127.0.0.1")
	_outlet.bind(0, "127.0.0.1")
	_outlet.set_dest_address("127.0.0.1", target)
	_thread.start(_run)

func stop() -> void:
	_running = false
	if _thread.is_started(): _thread.wait_to_finish()

func _run() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var held: Array = []
	while _running:
		var now := Time.get_ticks_msec()
		while _listener.get_available_packet_count() > 0:
			var packet := _listener.get_packet()
			_client = [_listener.get_packet_ip(), _listener.get_packet_port()]
			if rng.randf() >= loss: held.append([now + half_trip_ms + rng.randi_range(0, jitter_ms), _outlet, packet])
		while _outlet.get_available_packet_count() > 0:
			var packet := _outlet.get_packet()
			if rng.randf() >= loss: held.append([now + half_trip_ms + rng.randi_range(0, jitter_ms), _listener, packet])
		var later: Array = []
		for entry: Array in held:
			if entry[0] > now: later.append(entry)
			elif entry[1] == _outlet: _outlet.put_packet(entry[2])
			elif _client[1] != 0:
				_listener.set_dest_address(_client[0], _client[1])
				_listener.put_packet(entry[2])
		held = later
		OS.delay_msec(1)
