class_name Mobs
extends Node3D
## Creature bodies: pets, guardians, thieves and eggs. Each kind is one small mesh
## made of boxes, and legs are animated in the shader. No body here has collision.

const VIEW_FULL := 0
const VIEW_COMPACT := 1
const VIEW_HIDDEN := 2

static var _meshes := {}
static var _material: ShaderMaterial
static var icons := {} ## pet or egg key -> Texture2D

var _shadows: MultiMesh
var _casters: Array[Node3D] = []


## One creature on screen.
class Body extends Node3D:
	var mesh := MeshInstance3D.new()
	var phase := 0.0
	var swing := 0.0
	var shadow := 0.5
	var bat: Node3D
	var bat_time := 1.0
	var _sent := Vector4(-1, 0, 0, 0)

	func _init(key: String) -> void:
		mesh.mesh = Mobs.mesh_for(key)
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mesh)

	## speed drives the legs. breathe is for standing about, flash turns the body white.
	func animate(dt: float, speed: float, breathe := 0.0, flash := 0.0) -> void:
		phase = fmod(phase + dt * minf(speed, 11.0) * 2.0, TAU * 8.0)
		swing = lerpf(swing, clampf(speed / 5.0, 0.0, 0.95), minf(1.0, dt * 10.0))
		if swing < 0.01:
			swing = 0.0
		pose(breathe, flash)
		if bat:
			bat_time += dt
			var k := clampf(bat_time / 0.26, 0.0, 1.0)
			bat.rotation = Vector3(0.5, 0, -0.25) if k >= 1.0 else Vector3(1.75, lerpf(-1.9, 1.7, k), 0)

	func pose(breathe: float, flash := 0.0) -> void:
		var v := Vector4(phase, swing, breathe, flash)
		if v != _sent:
			_sent = v
			mesh.set_instance_shader_parameter("pose", v)

	func set_mutation(mutation: String) -> void:
		var c := Color(DataDB.MUTATIONS[mutation]["tint"])
		mesh.set_instance_shader_parameter("mutation", Vector4(c.r, c.g, c.b, 0.0 if mutation == "Plain" else 1.0))

	func give_bat() -> void:
		bat = Node3D.new()
		bat.position = Vector3(-0.42, 0.95, 0.1)
		var m := MeshInstance3D.new()
		m.mesh = Mobs.mesh_for("bat")
		bat.add_child(m)
		add_child(bat)

	func swing_bat() -> void:
		bat_time = 0.0


func _ready() -> void:
	var quad := QuadMesh.new()
	quad.orientation = PlaneMesh.FACE_Y
	quad.size = Vector2.ONE * 2.0
	var img := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
	for y in 32:
		for x in 32:
			img.set_pixel(x, y, Color(0.05, 0.06, 0.12, 0.42 * smoothstep(1.0, 0.45, Vector2(x - 15.5, y - 15.5).length() / 15.5)))
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture = ImageTexture.create_from_image(img)
	mat.disable_fog = true
	quad.material = mat
	_shadows = MultiMesh.new()
	_shadows.transform_format = MultiMesh.TRANSFORM_3D
	_shadows.mesh = quad
	_shadows.instance_count = DataDB.MAX_CREATURES + 40
	_shadows.visible_instance_count = 0
	var node := MultiMeshInstance3D.new()
	node.multimesh = _shadows
	node.custom_aabb = AABB(Vector3(-60, -2, -320), Vector3(120, 40, 400))
	add_child(node)


func spawn(key: String, shadow := 0.5) -> Body:
	var b := Body.new(key)
	b.shadow = shadow
	b.phase = randf() * TAU
	add_child(b)
	_casters.append(b)
	return b


func remove(b: Body) -> void:
	_casters.erase(b)
	b.queue_free()


## Every soft shadow is one draw call.
func _process(_dt: float) -> void:
	var n := 0
	var cam := get_viewport().get_camera_3d()
	var eye := cam.global_position if cam else Vector3.ZERO
	for b: Body in _casters:
		if not b.visible or n >= _shadows.instance_count or eye.distance_squared_to(b.position) > 4900.0:
			continue
		var r: float = b.shadow * b.scale.x * clampf(1.0 - b.position.y * 0.12, 0.4, 1.0)
		var y := 0.24 if b.position.z > World.PEN_FRONT else 0.07
		_shadows.set_instance_transform(n, Transform3D(Basis.from_scale(Vector3(r, 1, r)), Vector3(b.position.x, y, b.position.z)))
		n += 1
	_shadows.visible_instance_count = n


# --- pen display -------------------------------------------------------------

## A pet's rolled size decides its income and badge. In the pen its body is always
## drawn between PEN_SCALE_MIN and PEN_SCALE_MAX, so big pets never fill the pen.
static func apply_pen_visual(node: Node3D, pet_data: Dictionary, view_mode: int) -> void:
	# view_mode: 0 = Full (clamped), 1 = Compact (0.6x), 2 = Hidden
	node.visible = (view_mode != 2)
	if view_mode == 2:
		return
	var visual_scale: float = 0.6 if view_mode == 1 else clampf(
		remap(float(pet_data["rolled_size"]), 0.5, 5.0, DataDB.PEN_SCALE_MIN, DataDB.PEN_SCALE_MAX),
		DataDB.PEN_SCALE_MIN,
		DataDB.PEN_SCALE_MAX
	)
	node.scale = Vector3.ONE * visual_scale
	if node is CollisionObject3D:
		node.collision_layer = DataDB.PEN_COLLISION_LAYER
		node.collision_mask = 0


static func badge(pet: Dictionary) -> String:
	var m: String = "" if pet.mutation == "Plain" else pet.mutation + " "
	return "%s%s\n%.2fx  %s/s" % [m, DataDB.PETS[pet.id].name, pet.rolled_size, DataDB.money(pet.income_per_sec)]


# --- meshes ------------------------------------------------------------------

static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = load("res://shaders/mob.gdshader")
	return _material


## key is a pet key, "egg:<pet key>", a guardian ("g_meadow"), "thief:<shirt colour>" or "bat".
static func mesh_for(key: String) -> ArrayMesh:
	if not _meshes.has(key):
		_meshes[key] = _egg_mesh(Color(DataDB.EGGS[key.substr(4)].a), Color(DataDB.EGGS[key.substr(4)].b)) if key.begins_with("egg:") else _box_mesh(parts(key))
	return _meshes[key]


static func _box_mesh(list: Array) -> ArrayMesh:
	var s := World.Batch.new()
	var uv2 := PackedVector2Array()
	for p: Array in list:
		var lo := Vector3(p[0], p[1], p[2]) / 16.0
		var hi := Vector3(p[3], p[4], p[5]) / 16.0
		var col := Color(p[6])
		for f in 6:
			var axis := f / 2
			var u := (axis + 1) % 3
			var w := (axis + 2) % 3
			var q: Array[Vector3] = []
			for k: Vector2i in ([Vector2i(0, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, 0)] if f % 2 == 0 else [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]):
				var c := lo
				c[axis] = hi[axis] if f % 2 == 0 else lo[axis]
				c[u] = hi[u] if k.x else lo[u]
				c[w] = hi[w] if k.y else lo[w]
				q.append(c)
			var tint: Color = col * World.SHADE[f]
			tint.a = 1.0
			var uv := Vector2(hi.y, p[7])
			s.quad(q[0], q[1], q[2], q[3], World.FACE_N[f], [tint, tint, tint, tint], [uv, uv, uv, uv])
			for k in 4:
				uv2.append(Vector2((lo.z + hi.z) * 0.5, 0))
	return _finish(s, uv2)


static func _egg_mesh(a: Color, b: Color) -> ArrayMesh:
	var s := World.Batch.new()
	var sides := 10
	var rings := 8
	var uv2 := PackedVector2Array()
	for r in rings:
		for k in sides:
			var q: Array[Vector3] = []
			for c: Vector2i in [Vector2i(k, r), Vector2i(k, r + 1), Vector2i(k + 1, r + 1), Vector2i(k + 1, r)]:
				var up := PI * c.y / rings
				var width := sin(up) * (0.5 - 0.09 * -cos(up))
				q.append(Vector3(cos(TAU * c.x / sides) * width, 0.62 - cos(up) * 0.62, sin(TAU * c.x / sides) * width))
			var spot := (k * 7 + r * 5) % 11 < 3 or r == 3
			var n := ((q[0] + q[2]) * 0.5 - Vector3(0, 0.6, 0)).normalized()
			var col := (b if spot else a) * (0.78 + 0.2 * n.y + 0.1 * n.z)
			col.a = 1.0
			s.quad(q[0], q[1], q[2], q[3], n, [col, col, col, col], [Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
			uv2.append_array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	return _finish(s, uv2)


static func _finish(s: World.Batch, uv2: PackedVector2Array) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = s.v
	arrays[Mesh.ARRAY_COLOR] = s.c
	arrays[Mesh.ARRAY_TEX_UV] = s.uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_INDEX] = s.i
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	m.surface_set_material(0, material())
	return m


# --- shapes ------------------------------------------------------------------

static func _legs(out: Array, x: float, z: float, w: float, h: float, col: String) -> void:
	out.append_array([[-x - w, 0, z - w, -x + w, h, z + w, col, 1], [x - w, 0, z - w, x + w, h, z + w, col, -1],
		[-x - w, 0, -z - w, -x + w, h, -z + w, col, -1], [x - w, 0, -z - w, x + w, h, -z + w, col, 1]])


## A pair of boxes, mirrored left and right.
static func _pair(out: Array, x0: float, y0: float, z0: float, x1: float, y1: float, z1: float, col: String, swing := 0.0) -> void:
	out.append([x0, y0, z0, x1, y1, z1, col, swing])
	out.append([-x1, y0, z0, -x0, y1, z1, col, -swing])


static func _eyes(out: Array, x: float, y: float, z: float, s := 1.2) -> void:
	_pair(out, x, y, z, x + s, y + s * 1.25, z + 0.25, "23242c")
	_pair(out, x + s * 0.5, y + s * 0.7, z + 0.2, x + s * 0.9, y + s * 1.1, z + 0.32, "ffffff")


## Each part: [x0,y0,z0, x1,y1,z1 (sixteenths, centred on x and z), colour, swing]. Fronts face +Z.
static func parts(key: String) -> Array:
	if key.begins_with("thief:"):
		return _thief(key.substr(6))
	if key.begins_with("g_"):
		return _guardian(key)
	if key == "bat":
		return [[-0.7, 0, -0.7, 0.7, 5, 0.7, "3a3f52", 0], [-1.1, 5, -1.1, 1.1, 10, 1.1, "c8965a", 0], [-1.6, 10, -1.6, 1.6, 18, 1.6, "dba96a", 0]]
	var def: Dictionary = DataDB.PETS[key]
	return _pet(def.plan, def.a, def.b)


static func _thief(shirt: String) -> Array:
	var out := []
	var skin := "f0c49b"
	_pair(out, 0.2, 0, -2, 3.8, 9, 2, "3a3f58", -1)
	out.append_array([[-4.2, 9, -2.4, 4.2, 18, 2.4, shirt, 0], [-4.3, 9, -2.5, 4.3, 10.2, 2.5, "2b2d3a", 0],
		[-3.8, 18, -3.6, 3.8, 25, 3.6, skin, 0], [-4, 21.2, -3.8, 4, 23.6, 3.8, "2b2d3a", 0],
		[-4.1, 24.4, -3.9, 4.1, 27.4, 3.9, shirt, 0], [-0.9, 27.4, -0.9, 0.9, 28.8, 0.9, "ffffff", 0]])
	_pair(out, 4.2, 9, -1.8, 7.2, 18, 1.8, shirt, 1)
	_pair(out, 4.3, 8, -1.7, 7.1, 9.6, 1.7, skin)
	_pair(out, 1, 21.6, 3.7, 2.6, 23.2, 3.95, "ffffff")
	_pair(out, 1.5, 21.7, 3.8, 2.4, 22.9, 4.05, "23242c")
	return out


static func _pet(plan: String, a: String, b: String) -> Array:
	var o := []
	var dark := "3a3038"
	match plan:
		"bird", "owl", "penguin":
			_pair(o, 0.6, 0, -0.4, 2.2, 2.4, 2.2, "f0a030", 1)
			o.append_array([[-3.6, 2, -3.6, 3.6, 9, 3.4, a, 0], [-3.2, 8, -2.4, 3.2, 14, 3.6, a, 0], [-2.4, 2.4, 3.2, 2.4, 8, 3.8, b, 0],
				[-1.6, 5, -5.6, 1.6, 9.4, -3.4, b, 0]])
			_pair(o, 3.6, 3, -2.4, 4.7, 8.6, 1.8, b if plan != "penguin" else a, 0.5)
			o.append([-1.2, 9.2, 3.6, 1.2, 10.8, 5.6, "f7a83a", 0])
			if plan == "owl":
				_pair(o, 0.4, 9.8, 3.4, 3, 13, 4, "ffffff")
				_pair(o, 1.8, 14, -1, 3.4, 16.6, 1, b)
				_eyes(o, 1, 10.6, 3.9, 1.5)
			else:
				_eyes(o, 1.3, 10.8, 3.6)
				o.append([-0.7, 14, -1.6, 0.7, 16, 2.2, b if plan == "bird" else "e2433b", 0])
		"bunny":
			_legs(o, 2, 2.4, 1, 2.2, a)
			o.append_array([[-3, 2, -4, 3, 7.4, 3, a, 0], [-2.8, 5.6, 1, 2.8, 11.4, 6, a, 0], [-1.3, 3, -5.6, 1.3, 5.6, -4, "ffffff", 0], [-0.6, 7.2, 6, 0.6, 8, 6.4, b, 0]])
			_pair(o, 0.5, 11.4, 2, 2.3, 17.4, 3.4, a)
			_pair(o, 0.9, 12, 3.3, 1.9, 16.4, 3.6, b)
			_eyes(o, 1.1, 8.2, 5.95)
		"crab", "beetle":
			for z: float in [-2.6, 0.0, 2.6]:
				_pair(o, 4.4, 0, z - 0.6, 5.8, 3.4, z + 0.6, b, 1.0 if z == 0.0 else -1.0)
			if plan == "crab":
				o.append_array([[-5, 2.4, -3.8, 5, 7, 3.6, a, 0], [-4, 7, -2.8, 4, 8, 2.6, b, 0]])
				_pair(o, 5.4, 3, 3, 7.6, 5, 6, a, 0.4)
				_pair(o, 4.6, 3.4, 5.6, 8.4, 7.4, 9, a, 0.4)
				_pair(o, 1.4, 8, 1.8, 2.4, 10.4, 2.8, a)
				_eyes(o, 1.2, 10, 2.7, 1.5)
			else:
				o.append_array([[-4.4, 2.4, -6, 4.4, 9, 3, a, 0], [-0.3, 9, -5.8, 0.3, 9.4, 2.8, dark, 0], [-3.4, 9, -4.6, 3.4, 10.4, 1.6, a, 0], [-3.2, 2.6, 3, 3.2, 7.4, 6.6, b, 0],
					[-0.8, 6.6, 5.6, 0.8, 9, 9.6, a, 0], [-0.7, 9, 8.6, 0.7, 12, 9.6, a, 0]])
				_eyes(o, 1.4, 4.6, 6.5)
		"seal", "ray", "newt", "snail":
			if plan == "seal":
				o.append_array([[-3.8, 0, -6, 3.8, 6, 4, a, 0], [-3.2, 4, 1, 3.2, 11, 6.4, a, 0], [-1.8, 5, 6.2, 1.8, 7.4, 7.6, b, 0], [-0.7, 7, 7.4, 0.7, 8, 7.9, dark, 0], [-2.6, 0.4, 3.8, 2.6, 4, 4.3, b, 0]])
				_pair(o, 3.6, 0, -0.6, 7, 1.2, 2.6, a, 0.5)
				_pair(o, 0.4, 0, -9, 3.4, 1.4, -5.8, a)
				_eyes(o, 1.3, 7.8, 6.35, 1.4)
			elif plan == "ray":
				o.append_array([[-4, 3, -5, 4, 6, 5, a, 0], [-3, 2.6, -4, 3, 3.1, 5.2, "ffffff", 0], [-0.6, 4, -12, 0.6, 5, -5, b, 0]])
				_pair(o, 4, 3.6, -3.4, 7.6, 5.4, 3.4, a)
				_pair(o, 7.6, 4, -2, 10.4, 5, 1.4, b)
				_pair(o, 1.6, 6, 2.4, 3.2, 7.6, 4.4, a)
				_eyes(o, 1.7, 6, 4.35)
			elif plan == "newt":
				_legs(o, 3.6, 3.4, 1, 3, a)
				o.append_array([[-2.8, 2, -5, 2.8, 6.4, 4.4, a, 0], [-3.4, 3.4, 3.4, 3.4, 9, 9, a, 0], [-1.6, 2.6, -11, 1.6, 5.4, -5, a, 0], [-0.5, 6.2, -10, 0.5, 8.6, 3, b, 0]])
				_pair(o, 3.4, 5, 4, 6, 6.2, 5, b)
				_pair(o, 3.4, 7.4, 4, 5.6, 8.6, 5, b)
				_eyes(o, 1.5, 6.2, 8.95)
			else:
				o.append_array([[-2.4, 0, -6, 2.4, 2.6, 7, b, 0], [-2.2, 2, 4.4, 2.2, 7.4, 8, b, 0], [-3.4, 2, -5, 3.4, 10, 3, a, 0], [-3.8, 3.6, -3.4, 3.8, 8.4, 1.4, "ffb03a", 0], [-2.4, 10, -3.6, 2.4, 11.6, 1.4, a, 0]])
				_pair(o, 0.8, 7.4, 6, 1.8, 10.4, 7, b)
				_eyes(o, 0.7, 10, 6.9)
		"moth":
			o.append_array([[-1.8, 4, -4.4, 1.8, 8, 3, a, 0], [-2.2, 5, 2.4, 2.2, 9.8, 6, b, 0]])
			_pair(o, 1.8, 6, -1.6, 8.6, 7, 4, a)
			_pair(o, 4.6, 6.9, 0, 7.4, 7.3, 2.8, b)
			_pair(o, 1.8, 5, -6, 6.4, 6, -1.6, b)
			_pair(o, 0.7, 9.8, 4.4, 1.4, 13.6, 5.2, a)
			_eyes(o, 0.8, 6.4, 5.95)
		"yeti":
			_pair(o, 0.6, 0, -2, 3.6, 5, 2, a, 1)
			o.append_array([[-4.6, 4.6, -3, 4.6, 13, 3, a, 0], [-3.6, 13, -3, 3.6, 19, 3.4, a, 0], [-2.8, 13.6, 3.3, 2.8, 17.6, 3.8, b, 0], [-2, 14, 3.7, 2, 14.8, 4, "ffffff", 0]])
			_pair(o, 4.6, 4, -1.8, 7.4, 13, 1.8, a, 0.8)
			_pair(o, 2.6, 17.6, -0.8, 4.6, 21, 0.8, "c9b48a")
			_eyes(o, 0.8, 15.4, 3.75, 1.3)
		"drake":
			_legs(o, 2.8, 4, 1.2, 4.4, a)
			o.append_array([[-3.4, 4, -6, 3.4, 10, 5, a, 0], [-2.6, 4.2, 4.6, 2.6, 9, 5.4, b, 0], [-3.2, 9.4, 3.6, 3.2, 15.4, 9.4, a, 0], [-2.2, 9.6, 9.4, 2.2, 12.4, 12.4, a, 0],
				[-1.5, 5, -10.6, 1.5, 8, -6, a, 0], [-1, 6, -14, 1, 8, -10.6, b, 0]])
			for z: float in [-4.6, -1.4, 1.8]:
				o.append([-0.6, 10, z, 0.6, 12.2, z + 1.8, b, 0])
			_pair(o, 3.4, 9, -3, 10, 10, 2, b)
			_pair(o, 8, 9.8, -3.8, 11, 13, 1, b)
			_pair(o, 1.6, 15.4, 4, 2.8, 18.6, 5.2, b)
			_eyes(o, 1.5, 12.4, 9.35, 1.4)
		_: # four-legged: dog, fox, cat, spiky, horned, antler, tusk
			var big := 1.0 if plan in ["horned", "tusk", "antler"] else 0.0
			_legs(o, 2.4 + big * 0.6, 3.8 + big, 1.1 + big * 0.2, 4.6 + big * 1.4, b if plan in ["fox", "dog", "horned"] else a)
			var y := 4.0 + big * 1.4
			o.append_array([[-3.3 - big, y, -5.6 - big, 3.3 + big, y + 6, 5 + big, a, 0], [-3.4, y + 3.6, 4 + big, 3.4, y + 10, 9.6 + big, a, 0],
				[-1.7, y + 4, 9.6 + big, 1.7, y + 6.6, 11.8 + big, b, 0], [-0.7, y + 6, 11.6 + big, 0.7, y + 7, 12.1 + big, dark, 0]])
			var head := y + 10
			var z := 9.55 + big
			_eyes(o, 1.4, y + 6.8, z, 1.3)
			match plan:
				"dog":
					_pair(o, 3.3, y + 4.6, 5, 4.5, y + 10, 7.6, b)
					o.append([-0.8, y + 4, -8.6, 0.8, y + 8.6, -5.4, b, 0])
				"fox":
					_pair(o, 0.8, head, 5.4, 3.6, head + 4.6, 6.8, a)
					o.append_array([[-1.7, y + 1, -11, 1.7, y + 5, -5.4, a, 0], [-1.3, y + 1.4, -13.6, 1.3, y + 4.6, -11, b, 0]])
				"cat":
					_pair(o, 1, head, 5.6, 3.2, head + 2.8, 7, b)
					o.append_array([[-0.7, y + 3.6, -9.4, 0.7, y + 5, -5.4, a, 0], [-0.7, y + 3.6, -10.8, 0.7, y + 10, -9.4, b, 0], [-3.4, y + 5.9, -4, 3.4, y + 6.2, -2.4, b, 0], [-3.4, y + 5.9, 0, 3.4, y + 6.2, 1.6, b, 0]])
				"spiky":
					for k in 9:
						o.append([(k % 3) * 2.4 - 2.9, y + 6, (k / 3) * 3.4 - 5.0, (k % 3) * 2.4 - 1.9, y + 8.2, (k / 3) * 3.4 - 4.0, b, 0])
					o.append([-1.2, head, 6, 1.2, head + 1.6, 8, "ff8fb0", 0])
				"horned":
					o.append_array([[-0.9, y + 8, z, 0.9, y + 9.8, z + 3.4, "fff1d0", 0], [-0.8, y + 9.6, z + 2.2, 0.8, y + 13, z + 3.4, "fff1d0", 0], [-4.4, y + 1, -3.4, 4.4, y + 5.4, -1.4, b, 0], [-4.4, y + 1, 1, 4.4, y + 5.4, 3, b, 0]])
				"antler":
					_pair(o, 1.4, head, 6, 2.4, head + 6, 7, b)
					_pair(o, 2.4, head + 2.4, 6, 5, head + 3.4, 7, b)
					_pair(o, 4.2, head + 3.4, 6, 5, head + 6, 7, b)
				"tusk":
					_pair(o, 1.8, y + 2.6, z, 2.9, y + 4.2, z + 4, "fff1d0")
					_pair(o, 3.4, y + 5, 5, 5.6, y + 10, 6.4, a)
					o.append_array([[-1.1, y - 1, z + 1.6, 1.1, y + 5, z + 3.2, a, 0], [-3.4, y + 6, -5, 3.4, y + 7.6, 2.4, b, 0]])
	return o


## Guardians are drawn at full size here, two to three times a player's height.
static func _guardian(key: String) -> Array:
	var small := []
	match key:
		"g_meadow":
			small = _pet("horned", "5f9a48", "4a3524")
			_pair(small, 3.4, 13.4, 7, 6.4, 15, 8.6, "efe3c0")
			_pair(small, 5.4, 15, 7, 6.4, 18, 8.6, "efe3c0")
			small.append_array([[-3.6, 11.4, -5, 3.6, 13, 3, "7ccf5a", 0], [-1, 13, -2, 1, 14.4, 0, "ff8fb0", 0]])
		"g_dunes":
			small = _pet("crab", "c98a3c", "6e4622")
			small.append_array([[-1.6, 5, -8, 1.6, 8, -3.6, "c98a3c", 0], [-1.4, 7, -10, 1.4, 13, -7.6, "6e4622", 0], [-1.3, 12, -9, 1.3, 15, -4, "c98a3c", 0], [-0.7, 10, -4.6, 0.7, 14, -3.2, "2b2430", 0]])
		"g_lagoon":
			small = _pet("newt", "2f8f8a", "f2d06a")
			small.append_array([[-2.8, 3.6, 9, 2.8, 6, 14, "2f8f8a", 0], [-2.6, 3, 9, 2.6, 3.7, 13.6, "ffffff", 0], [-2.8, 6.4, -4, 2.8, 7.6, 3, "247470", 0]])
		"g_frost":
			small = _pet("yeti", "d6e8f7", "5a88b8")
			small.append_array([[-5, 11, -3.6, 5, 14, 3.4, "ffffff", 0], [-1, 19, -1, 1, 22, 1, "8fd8ff", 0]])
		"g_ember":
			small = _pet("tusk", "4a3336", "ff7a2e")
			small.append_array([[-5, 10, -7, 5, 14, 4, "3a282c", 0], [-3.6, 14, -5.4, 3.6, 16.6, 2.4, "ff7a2e", 0], [-2, 16.6, -4, 2, 18.4, 0.6, "ffd24a", 0]])
		"g_star":
			small = _pet("drake", "2c2468", "7de8ff")
			small.append_array([[-1, 15.4, 5, 1, 19, 6.4, "ffd76b", 0], [-3.6, 6, -3, 3.6, 7, -1, "ff9bf0", 0], [-3.6, 6, 1, 3.6, 7, 3, "ff9bf0", 0]])
	var size := 3.4 if key in ["g_dunes", "g_lagoon"] else 2.7
	for p: Array in small:
		for k in 6:
			p[k] *= size
	return small


# --- icons -------------------------------------------------------------------

## Photographs every pet and egg once at start-up for the menus.
static func bake_icons(parent: Node) -> void:
	if not icons.is_empty() or DisplayServer.get_name() == "headless":
		return # nothing is ever drawn without a screen
	var cell := 128
	var cols := 8
	var keys: Array[String] = []
	for k in DataDB.egg_keys:
		keys.append(k)
	for k in DataDB.egg_keys:
		keys.append("egg:" + k)
	var vp := SubViewport.new()
	vp.size = Vector2i(cols * cell, ceili(keys.size() / float(cols)) * cell)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	parent.add_child(vp)
	RenderingServer.global_shader_parameter_set("fog_far", 100000.0)
	var rows := float(vp.size.y) / cell
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = rows * 2.0
	cam.position = Vector3(cols - 1.0, -(rows - 1.0), 30)
	vp.add_child(cam)
	for i in keys.size():
		var m := MeshInstance3D.new()
		m.mesh = mesh_for(keys[i])
		m.set_instance_shader_parameter("pose", Vector4.ZERO)
		m.set_instance_shader_parameter("mutation", Vector4(1, 1, 1, 0))
		var box := m.mesh.get_aabb()
		var k := 1.55 / maxf(maxf(box.size.y, box.size.x), box.size.z * 0.85)
		var b := Basis.from_euler(Vector3(0.32, 0, 0)) * Basis(Vector3.UP, 0.62)
		m.transform = Transform3D(b.scaled(Vector3.ONE * k), Vector3((i % cols) * 2.0, -(i / cols) * 2.0, 0) - b * box.get_center() * k)
		vp.add_child(m)
	# the first frame can draw before the fog settings reach the graphics card
	for i in 3:
		await RenderingServer.frame_post_draw
	var tex: Texture2D
	var img := vp.get_texture().get_image()
	tex = ImageTexture.create_from_image(img) if img and not img.is_empty() else PlaceholderTexture2D.new()
	for i in keys.size():
		var t := AtlasTexture.new()
		t.atlas = tex
		t.region = Rect2((i % cols) * cell, (i / cols) * cell, cell, cell)
		icons[keys[i]] = t
	vp.queue_free()
