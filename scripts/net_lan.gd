class_name NetLan
extends Node
## Optional co-op over the same Wi-Fi. Nothing here opens a socket until the player
## picks Host LAN or Join LAN, and nothing ever leaves the local network.
##
## The host runs the eggs, guardians and rivals. Each device moves its own player and
## keeps its own save. Rooms are found two ways, because some routers and tablets drop
## one of them: the host announces itself every second, and also answers when asked.

const PORT := 24567
const BEACON_PORT := 24568
const MAX_PLAYERS := 4
const PROTOCOL := 1 ## raise this when the messages below change
const MAGIC := "EGGSNATCH"
const RATE := 1.0 / 15.0
const ROOM_TIMEOUT := 4.0

enum Mode {OFF, BROWSING, HOST, JOINING, CLIENT}

signal joined(slot: int, roster: Array, eggs: Array)
signal failed(reason: String)
signal ended(reason: String)
signal rooms_changed

var mode := Mode.OFF
var game: Game
var rooms := {} ## address -> {name, players, seen}
var player_name := ""

var _slots := {} ## peer id -> pen slot (host only)
var _beacon: PacketPeerUDP
var _wait := 0.0
var _send := 0.0
var _join_left := 0.0
var _hello := {}


func _ready() -> void:
	multiplayer.peer_disconnected.connect(_peer_left)
	multiplayer.connected_to_server.connect(func() -> void: _c_hello.rpc_id(1, PROTOCOL, _hello))
	multiplayer.connection_failed.connect(func() -> void: _fail("Couldn't reach that game. Check both devices are on the same Wi-Fi."))
	multiplayer.server_disconnected.connect(func() -> void:
		if mode == Mode.JOINING:
			_fail("The host closed the connection.")
		elif mode == Mode.CLIENT:
			stop()
			ended.emit("The host left the game."))


func is_on() -> bool:
	return mode == Mode.HOST or mode == Mode.CLIENT


## True when this device runs the shared world: always in solo, and when hosting.
func is_authority() -> bool:
	return mode != Mode.CLIENT


func player_count() -> int:
	if game == null or not is_on():
		return 1
	var n := 0
	for t in game.thieves:
		n += int(t.kind != Game.RIVAL)
	return n


# --- starting and stopping ---------------------------------------------------

func host(who: String) -> bool:
	stop()
	player_name = who
	var peer := ENetMultiplayerPeer.new()
	if peer.create_server(PORT, MAX_PLAYERS - 1) != OK:
		return false
	multiplayer.multiplayer_peer = peer
	mode = Mode.HOST
	_open_beacon(false)
	return true


func browse() -> void:
	stop()
	rooms.clear()
	mode = Mode.BROWSING
	_open_beacon(true)


func join(address: String, hello: Dictionary) -> void:
	_close_beacon()
	_hello = hello
	var peer := ENetMultiplayerPeer.new()
	if peer.create_client(address, PORT) != OK:
		_fail("That address doesn't work.")
		return
	multiplayer.multiplayer_peer = peer
	mode = Mode.JOINING
	_join_left = 8.0


func stop() -> void:
	_close_beacon()
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		if mode == Mode.HOST:
			# let the goodbye go out before the socket closes
			for id: int in _slots:
				multiplayer.multiplayer_peer.disconnect_peer(id)
			multiplayer.multiplayer_peer.host.flush()
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	mode = Mode.OFF
	_slots.clear()


func _fail(reason: String) -> void:
	stop()
	failed.emit(reason)


# --- finding rooms -----------------------------------------------------------

func _open_beacon(client: bool) -> void:
	_beacon = PacketPeerUDP.new()
	_beacon.set_broadcast_enabled(true)
	if _beacon.bind(BEACON_PORT) != OK:
		# another copy of the game on this machine has it; asking still works from any port
		_beacon.close()
		_beacon.set_broadcast_enabled(true)
		if _beacon.bind(0) != OK and not client:
			push_warning("Rooms can't be announced on this device; players can still join by address.")
	_wait = 0.0


func _close_beacon() -> void:
	if _beacon:
		_beacon.close()
		_beacon = null


static func lan_addresses() -> Array[String]:
	var out: Array[String] = []
	for a in IP.get_local_addresses():
		if a.count(".") == 3 and (a.begins_with("192.168.") or a.begins_with("10.") or (a.begins_with("172.") and int(a.get_slice(".", 1)) in range(16, 32))):
			out.append(a)
	return out


func _broadcast(message: Array) -> void:
	var data := JSON.stringify(message).to_utf8_buffer()
	var targets := ["255.255.255.255", "127.0.0.1"]
	for a in lan_addresses():
		targets.append(a.substr(0, a.rfind(".")) + ".255")
	for t: String in targets:
		if _beacon.set_dest_address(t, BEACON_PORT) == OK:
			_beacon.put_packet(data)


func _room_message() -> Array:
	return [MAGIC, PROTOCOL, "room", player_name, player_count()]


func _poll_beacon(dt: float) -> void:
	_wait -= dt
	if _wait <= 0.0:
		_wait = 1.0
		_broadcast(_room_message() if mode == Mode.HOST else [MAGIC, PROTOCOL, "ask"])
	for i in 32:
		if _beacon == null or _beacon.get_available_packet_count() == 0:
			break
		var data := _beacon.get_packet()
		var from := _beacon.get_packet_ip()
		var port := _beacon.get_packet_port()
		if data.size() > 512 or data.is_empty():
			continue
		var json := JSON.new()
		if json.parse(data.get_string_from_utf8()) != OK or not json.data is Array:
			continue
		var m: Array = json.data
		if m.size() < 3 or not m[0] is String or m[0] != MAGIC or not m[1] is float or int(m[1]) != PROTOCOL or not m[2] is String:
			continue
		if m[2] == "ask" and mode == Mode.HOST:
			_beacon.set_dest_address(from, port)
			_beacon.put_packet(JSON.stringify(_room_message()).to_utf8_buffer())
		elif m[2] == "room" and mode == Mode.BROWSING and m.size() >= 5 and m[4] is float:
			_add_room(from, SaveManager.clean_name(m[3], "LAN game"), clampi(int(m[4]), 1, MAX_PLAYERS))
	if mode == Mode.BROWSING:
		for a: String in rooms.keys():
			rooms[a].seen += dt
			if rooms[a].seen > ROOM_TIMEOUT:
				rooms.erase(a)
				rooms_changed.emit()


func _add_room(address: String, who: String, players: int) -> void:
	var mine := lan_addresses()
	if address == "127.0.0.1" and not mine.is_empty():
		address = mine[0] # the same game heard twice on one computer
	elif address in mine:
		address = mine[0]
	var old: Dictionary = rooms.get(address, {})
	rooms[address] = {"name": who, "players": players, "seen": 0.0}
	if old.get("name") != who or old.get("players") != players:
		rooms_changed.emit()


func _process(dt: float) -> void:
	if _beacon:
		_poll_beacon(dt)
	if mode == Mode.JOINING:
		_join_left -= dt
		if _join_left <= 0.0:
			_fail("No answer from that game. Check both devices are on the same Wi-Fi.")
	if game == null or not is_on():
		return
	_send -= dt
	if _send > 0.0:
		return
	_send = RATE
	if mode == Mode.HOST:
		if not _slots.is_empty():
			var s := game.snapshot()
			for id: int in _slots:
				_s_snapshot.rpc_id(id, s)
	else:
		_c_state.rpc_id(1, game.my_state())


# --- host to players ---------------------------------------------------------

## Calls one of the _s_ functions on every joined player.
func tell_all(method: StringName, args: Array, except := 0) -> void:
	if mode != Mode.HOST:
		return
	for id: int in _slots:
		if id != except:
			callv("rpc_id", [id, method] + args)


func tell_slot(slot: int, method: StringName, args: Array) -> void:
	for id: int in _slots:
		if _slots[id] == slot:
			callv("rpc_id", [id, method] + args)


func _peer_left(id: int) -> void:
	if mode == Mode.HOST and _slots.has(id):
		var slot: int = _slots[id]
		_slots.erase(id)
		if game:
			game.player_left(slot)


@rpc("authority", "call_remote", "reliable")
func _s_welcome(slot: int, roster: Array, eggs: Array) -> void:
	if mode == Mode.JOINING and slot > 0 and slot < DataDB.THIEVES:
		mode = Mode.CLIENT
		joined.emit(slot, roster, eggs)


@rpc("authority", "call_remote", "reliable")
func _s_refuse(reason: String) -> void:
	if mode == Mode.JOINING:
		_fail(reason)


@rpc("authority", "call_remote", "reliable")
func _s_thief(slot: int, info: Dictionary) -> void:
	if game:
		game.set_thief(slot, info)


@rpc("authority", "call_remote", "reliable")
func _s_egg(i: int, data: Array) -> void:
	if game:
		game.egg_from_net(i, data)


@rpc("authority", "call_remote", "unreliable_ordered")
func _s_snapshot(data: PackedFloat32Array) -> void:
	if game:
		game.apply_snapshot(data)


@rpc("authority", "call_remote", "reliable")
func _s_hit(impulse: Vector3, stun: float, by: String) -> void:
	if game:
		game.hit_me(impulse, stun, by)


@rpc("authority", "call_remote", "reliable")
func _s_banked(key: String) -> void:
	if game:
		game.receive_egg(key)


@rpc("authority", "call_remote", "reliable")
func _s_swing(slot: int) -> void:
	if game:
		game.show_swing(slot)


# --- players to host ---------------------------------------------------------

func _sender() -> int:
	return _slots.get(multiplayer.get_remote_sender_id(), -1) if mode == Mode.HOST and game else -1


@rpc("any_peer", "call_remote", "reliable")
func _c_hello(protocol: int, info: Dictionary) -> void:
	var id := multiplayer.get_remote_sender_id()
	if mode != Mode.HOST or game == null or _slots.has(id):
		return
	if protocol != PROTOCOL:
		_s_refuse.rpc_id(id, "The host has a different version of Egg Snatch. Update both devices.")
		return
	for slot in range(1, DataDB.THIEVES):
		if not slot in _slots.values():
			game.player_joined(slot, info)
			_s_welcome.rpc_id(id, slot, game.roster(), game.eggs_to_net())
			_slots[id] = slot
			return
	_s_refuse.rpc_id(id, "That game is full.")


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _c_state(data: PackedFloat32Array) -> void:
	var slot := _sender()
	if slot > 0:
		game.remote_state(slot, data)


@rpc("any_peer", "call_remote", "reliable")
func _c_grab(i: int) -> void:
	var slot := _sender()
	if slot > 0:
		game.host_grab(slot, i)


@rpc("any_peer", "call_remote", "reliable")
func _c_drop() -> void:
	var slot := _sender()
	if slot > 0:
		game.host_drop(slot)


@rpc("any_peer", "call_remote", "reliable")
func _c_swing() -> void:
	var slot := _sender()
	if slot > 0:
		game.host_swing(slot)


@rpc("any_peer", "call_remote", "reliable")
func _c_info(info: Dictionary) -> void:
	var slot := _sender()
	if slot > 0:
		game.remote_info(slot, info)
