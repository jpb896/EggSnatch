class_name Player
extends Node3D
## This device's own thief: movement, dash, knockback and the camera.
## Touch and keyboard input arrive from the HUD, which writes `move` and `jump_held`.

const HALF := 0.38
const HEIGHT := 1.75
const EYE := 1.55
const GRAVITY := 26.0
const JUMP := 9.2

var world: World
var camera: Camera3D
var pos := Vector3.ZERO
var vel := Vector3.ZERO
var yaw := 0.0 ## where the camera looks; 0 is up the lane
var pitch := -0.28
var facing := PI ## where the body points
var third_person := true
var on_floor := true
var stun := 0.0
var recover := 0.0
var dash := 0.0
var dash_wait := 0.0
var shake := 0.0
# written by the HUD every frame
var move := Vector2.ZERO
var jump_held := false
# written by the game
var top_speed := DataDB.BASE_SPEED
var open_biomes := 1

var _zoom := 6.0


func setup(w: World, at: Vector3) -> void:
	world = w
	pos = at
	yaw = atan2(at.x, at.z + 30.0) # face the lane, wherever the pen is
	camera = Camera3D.new()
	camera.fov = 70.0
	camera.near = 0.1
	add_child(camera)
	camera.make_current()


func look(delta: Vector2) -> void:
	yaw = wrapf(yaw - delta.x, -PI, PI)
	pitch = clampf(pitch - delta.y, -1.35, 1.2)


func try_dash() -> bool:
	if dash_wait > 0.0 or stun > 0.0:
		return false
	dash = DataDB.DASH_SEC
	dash_wait = DataDB.DASH_COOLDOWN
	return true


## Knocked by a bat or a guardian. Returns false while still recovering from the last hit.
func knock(impulse: Vector3, stun_sec: float) -> bool:
	if stun > 0.0 or recover > 0.0:
		return false
	vel = impulse
	stun = stun_sec
	recover = stun_sec + DataDB.BAT.recover_sec
	dash = 0.0
	on_floor = false
	shake = 0.6
	return true


func speed_now() -> float:
	return Vector2(vel.x, vel.z).length()


func tick(dt: float) -> void:
	stun = maxf(0.0, stun - dt)
	recover = maxf(0.0, recover - dt)
	dash = maxf(0.0, dash - dt)
	dash_wait = maxf(0.0, dash_wait - dt)
	var wish := Vector3.ZERO
	if stun <= 0.0:
		wish = Basis(Vector3.UP, yaw) * Vector3(move.x, 0, move.y) * top_speed * (DataDB.DASH_SPEED if dash > 0.0 else 1.0)
	# a stunned thief flies freely, then skids to a stop
	var grip := (10.0 if on_floor else 5.0) if stun <= 0.0 else (4.0 if on_floor else 0.4)
	var k := 1.0 - exp(-dt * grip)
	vel.x = lerpf(vel.x, wish.x, k)
	vel.z = lerpf(vel.z, wish.z, k)
	vel.y = maxf(vel.y - GRAVITY * dt, -40.0)
	if jump_held and on_floor and stun <= 0.0:
		vel.y = JUMP
	var r := world.slide(pos, vel * dt, HALF, HEIGHT, open_biomes)
	pos = r[0]
	on_floor = r[2] and vel.y <= 0.0
	if on_floor:
		vel.y = 0.0
	if wish.length() > 0.6:
		facing = lerp_angle(facing, atan2(wish.x, wish.z), 1.0 - exp(-dt * 14.0))
	if not third_person:
		facing = yaw + PI


func update_camera(dt: float) -> void:
	shake = maxf(0.0, shake - dt * 1.6)
	camera.basis = Basis.from_euler(Vector3(pitch, yaw, 0))
	var eye := pos + Vector3(0, EYE, 0)
	if third_person:
		var from := eye + Vector3(0, 0.7, 0)
		var back := camera.basis.z
		var room := 6.4
		for i in 13:
			var t := 0.4 + i * 0.5
			var p := from + back * t
			if p.y < 0.3 or not world.is_free(p - Vector3.ONE * 0.2, p + Vector3.ONE * 0.2):
				room = maxf(t - 0.5, 0.3)
				break
		_zoom = minf(room, lerpf(_zoom, room, 1.0 - exp(-dt * 6.0)))
		eye = from + back * _zoom
	if shake > 0.0:
		eye += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * shake * shake * 0.3
	camera.position = eye
	camera.fov = lerpf(camera.fov, 70.0 + clampf(speed_now() - 9.0, 0.0, 26.0) * 0.6, 1.0 - exp(-dt * 5.0))
