class_name World
extends Node3D
## The map: a safe zone with four pens, then one long lane through six biomes.
## Everything still is merged into a few meshes per zone. Collision is a list of
## boxes checked directly, which is far cheaper than a physics engine here.

const PEN_X: Array[float] = [-33.0, -11.0, 11.0, 33.0]
const PEN_HALF := 10.0
const PEN_FRONT := 17.0
const SAFE_BACK := 38.0
const SAFE_HALF := 44.0
const LANE_HALF := 30.0
const BIOME_LEN := 48.0
const NESTS_PER_BIOME := 4
const BUCKET := 8.0

const NEST_SPOTS: Array[Vector2] = [Vector2(-15, 5), Vector2(-7, -9), Vector2(7, -9), Vector2(15, 5)]
const FACE_N: Array[Vector3] = [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]
const SHADE := [0.86, 0.8, 1.0, 0.5, 0.92, 0.7]

class Batch:
	var v := PackedVector3Array()
	var n := PackedVector3Array()
	var c := PackedColorArray()
	var uv := PackedVector2Array()
	var i := PackedInt32Array()

	func quad(a: Vector3, b: Vector3, d: Vector3, e: Vector3, normal: Vector3, cols: Array, uvs: Array) -> void:
		var o := v.size()
		v.append_array([a, b, d, e])
		n.append_array([normal, normal, normal, normal])
		c.append_array(cols)
		uv.append_array(uvs)
		i.append_array([o, o + 1, o + 2, o, o + 2, o + 3])

	func mesh(mat: Material) -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = v
		arrays[Mesh.ARRAY_NORMAL] = n
		arrays[Mesh.ARRAY_COLOR] = c
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_INDEX] = i
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		m.surface_set_material(0, mat)
		return m

var pen_signs: Array[Label3D] = []
var fog_distance := 130.0

var _solids := {} ## z bucket -> boxes, six floats each
var _batches := {}
var _gates: Array[Node3D] = []
var _sky: MeshInstance3D
var _fog := Color(0.62, 0.83, 0.95)
var _rng := RandomNumberGenerator.new()


# --- where things are --------------------------------------------------------

static func biome_at(z: float) -> int:
	return -1 if z >= 0.0 else mini(int(-z / BIOME_LEN), DataDB.BIOMES.size() - 1)


static func guardian_home(biome: int) -> Vector3:
	return Vector3(0, 0, -(biome + 0.5) * BIOME_LEN)


static func egg_spot(nest: int) -> Vector3:
	var p := NEST_SPOTS[nest % NESTS_PER_BIOME]
	return guardian_home(nest / NESTS_PER_BIOME) + Vector3(p.x, 0.35, p.y)


static func pen_spawn(slot: int) -> Vector3:
	return Vector3(PEN_X[slot], 0, 8.0)


static func nest_pad(slot: int, i: int) -> Vector3:
	return Vector3(PEN_X[slot] - 7.2 + (i % 4) * 4.8, 0.2, 26.0 + (i / 4) * 4.4)


static func incubator(slot: int, i: int) -> Vector3:
	return Vector3(PEN_X[slot] - 2.6 + i * 2.4, 0.2, 20.5)


static func treadmill(slot: int) -> Vector3:
	return Vector3(PEN_X[slot] - 7.0, 0.3, 20.5)


static func trail_pad(slot: int) -> Vector3:
	return Vector3(PEN_X[slot] + 5.0, 0, 20.0)


static func sell_pad(slot: int) -> Vector3:
	return Vector3(PEN_X[slot] + 8.2, 0, 20.0)


## Which pad of their own pen a player is standing on: treadmill, trail, sell or "".
static func pad_at(slot: int, p: Vector3) -> String:
	if absf(p.x - treadmill(slot).x) < 1.5 and absf(p.z - treadmill(slot).z) < 2.0:
		return "treadmill"
	if Vector2(p.x - trail_pad(slot).x, p.z - trail_pad(slot).z).length() < 1.5:
		return "trail"
	if Vector2(p.x - sell_pad(slot).x, p.z - sell_pad(slot).z).length() < 1.5:
		return "sell"
	return ""


# --- collision ---------------------------------------------------------------

func is_free(lo: Vector3, hi: Vector3) -> bool:
	if lo.y < 0.0:
		return false
	for b in range(floori(lo.z / BUCKET), floori(hi.z / BUCKET) + 1):
		var s: PackedFloat32Array = _solids.get(b, PackedFloat32Array())
		for k in range(0, s.size(), 6):
			if lo.x < s[k + 3] and hi.x > s[k] and lo.y < s[k + 4] and hi.y > s[k + 1] and lo.z < s[k + 5] and hi.z > s[k + 2]:
				return false
	return true


## Moves a body and slides it along anything solid.
## Returns [new position, hit a wall, standing on something].
func slide(pos: Vector3, step: Vector3, half: float, height: float, open_biomes: int) -> Array:
	var parts := maxi(1, ceili(step.length() / 0.35))
	var d := step / parts
	var wall := false
	var floor_hit := false
	for n in parts:
		for a: int in [1, 0, 2]:
			if d[a] == 0.0:
				continue
			pos[a] += d[a]
			if a == 1 and pos.y <= 0.0:
				pos.y = 0.0
				floor_hit = true
				d.y = 0.0
				continue
			if _push_out(a, d[a], pos, half, height):
				pos = _pushed
				if a != 1:
					wall = true
				elif d.y < 0.0:
					floor_hit = true
					d.y = 0.0
				else:
					d.y = 0.0
	# edges of the map, and biomes that are still locked
	var limit := (LANE_HALF if pos.z < 0.0 else SAFE_HALF) - half - 0.1
	var inside := Vector3(clampf(pos.x, -limit, limit), minf(pos.y, 40.0),
		clampf(pos.z, -BIOME_LEN * clampi(open_biomes, 1, DataDB.BIOMES.size()) + half + 0.3, SAFE_BACK - half - 0.1))
	if inside.x != pos.x or inside.z != pos.z:
		wall = true
	return [inside, wall, floor_hit or inside.y <= 0.0]


var _pushed := Vector3.ZERO

func _push_out(a: int, amount: float, pos: Vector3, half: float, height: float) -> bool:
	var hit := false
	for b in range(floori((pos.z - half) / BUCKET), floori((pos.z + half) / BUCKET) + 1):
		if not _solids.has(b):
			continue
		var s: PackedFloat32Array = _solids[b]
		for k in range(0, s.size(), 6):
			if pos.x - half < s[k + 3] and pos.x + half > s[k] and pos.y < s[k + 4] and pos.y + height > s[k + 1] \
					and pos.z - half < s[k + 5] and pos.z + half > s[k + 2]:
				hit = true
				var size := height if a == 1 else half
				if amount > 0.0:
					pos[a] = s[k + a] - size - 0.001
				else:
					pos[a] = s[k + 3 + a] + (0.0 if a == 1 else half) + 0.001
	_pushed = pos
	return hit


func _solid(lo: Vector3, hi: Vector3) -> void:
	for b in range(floori(lo.z / BUCKET), floori(hi.z / BUCKET) + 1):
		if not _solids.has(b):
			_solids[b] = PackedFloat32Array()
		_solids[b].append_array([lo.x, lo.y, lo.z, hi.x, hi.y, hi.z])


# --- building ----------------------------------------------------------------

func build() -> void:
	_rng.seed = 20
	_build_safe_zone()
	for b in DataDB.BIOMES.size():
		_build_biome(b)
	for key: String in _batches:
		var node := MeshInstance3D.new()
		node.mesh = _batches[key].mesh(TileFactory.material(key.get_slice("|", 1)))
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
	_batches.clear()
	_build_sky()


func _batch(zone: int, tile: String) -> Batch:
	var key := "%d|%s" % [zone, tile]
	if not _batches.has(key):
		_batches[key] = Batch.new()
	return _batches[key]


## A box standing on `at` (centre of its base).
func _box(zone: int, tile: String, at: Vector3, size: Vector3, tint := Color.WHITE, solid := false) -> void:
	var s := _batch(zone, tile)
	var lo := at - Vector3(size.x * 0.5, 0, size.z * 0.5)
	var hi := lo + size
	if solid:
		_solid(lo, hi)
	for f in 6:
		if f == 3 and lo.y <= 0.01:
			continue
		var axis := f / 2
		var u := (axis + 1) % 3
		var w := (axis + 2) % 3
		var p: Array[Vector3] = []
		for k: Vector2i in ([Vector2i(0, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(1, 0)] if f % 2 == 0 else [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]):
			var q := lo
			q[axis] = hi[axis] if f % 2 == 0 else lo[axis]
			q[u] = hi[u] if k.x else lo[u]
			q[w] = hi[w] if k.y else lo[w]
			p.append(q)
		var cols := []
		var uvs := []
		for q in p:
			# the foot of everything is a little darker, which plants it on the ground
			var foot := 0.8 if f != 2 and q.y < 0.05 else 1.0
			cols.append(tint * (SHADE[f] * foot))
			uvs.append((Vector2(q.x, q.z) if axis == 1 else Vector2(q.z, -q.y) if axis == 0 else Vector2(q.x, -q.y)) * 0.5)
		s.quad(p[0], p[1], p[2], p[3], FACE_N[f], cols, uvs)


## Flat ground, cut into squares so fog and glints stay smooth.
func _floor(zone: int, tile: String, lo: Vector2, hi: Vector2, y := 0.0, cell := 6.0, tint := Color.WHITE) -> void:
	var s := _batch(zone, tile)
	var nx := maxi(1, roundi((hi.x - lo.x) / cell))
	var nz := maxi(1, roundi((hi.y - lo.y) / cell))
	for i in nx:
		for k in nz:
			var a := Vector2(lerpf(lo.x, hi.x, float(i) / nx), lerpf(lo.y, hi.y, float(k) / nz))
			var b := Vector2(lerpf(lo.x, hi.x, float(i + 1) / nx), lerpf(lo.y, hi.y, float(k + 1) / nz))
			var cols := []
			var uvs := []
			for q: Vector2 in [a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]:
				cols.append(tint)
				uvs.append(q * 0.5)
			s.quad(Vector3(a.x, y, a.y), Vector3(b.x, y, a.y), Vector3(b.x, y, b.y), Vector3(a.x, y, b.y), Vector3.UP, cols, uvs)


func _label(text: String, at: Vector3, size := 64, color := Color.WHITE, reach := 70.0) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = 0.012
	l.modulate = color
	l.outline_size = 14
	l.outline_modulate = Color(0.08, 0.1, 0.18, 0.9)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position = at
	l.visibility_range_begin = 6.5 # or it fills the screen as the camera goes past
	l.visibility_range_end = reach
	add_child(l)
	return l


func _build_safe_zone() -> void:
	_floor(0, "plaza", Vector2(-SAFE_HALF, 0), Vector2(SAFE_HALF, PEN_FRONT))
	_floor(0, "grass", Vector2(-SAFE_HALF, PEN_FRONT), Vector2(SAFE_HALF, SAFE_BACK))
	# bright finish line: eggs are safe past this
	_floor(0, "plain", Vector2(-LANE_HALF, 0.0), Vector2(LANE_HALF, 1.6), 0.03, 2.0, Color("7dff9a"))
	for side: float in [-1.0, 1.0]:
		_box(0, "stone", Vector3(side * 37.5, 0, -0.5), Vector3(15, 2.6, 1), Color.WHITE, true)
		_box(0, "leaves", Vector3(side * (SAFE_HALF + 1.5), 0, 19), Vector3(3, 3.4, 40), Color.WHITE)
	_box(0, "leaves", Vector3(0, 0, SAFE_BACK + 1.5), Vector3(94, 3.4, 3))
	for i in 5:
		var x := -44.0 + i * 22.0
		_fence(Vector3(x, 0, PEN_FRONT), Vector3(x, 0, SAFE_BACK))
	for slot in 4:
		_build_pen(slot)
	for x: float in [-22.0, 0.0, 22.0]:
		_tree(0, Vector3(x, 0, 11.5), "leaves", Color.WHITE)
		_box(0, "wood", Vector3(x, 0, 11.5), Vector3(3.4, 0.45, 3.4), Color.WHITE, true)


func _fence(a: Vector3, b: Vector3) -> void:
	var mid := (a + b) * 0.5
	var span := (b - a).length()
	for y: float in [0.45, 0.95]:
		_box(0, "wood", mid + Vector3(0, y, 0), Vector3(0.14, 0.18, span))
	for i in int(span / 3.0) + 1:
		_box(0, "wood", a + Vector3(0, 0, minf(i * 3.0, span)), Vector3(0.34, 1.35, 0.34))
	_solid(Vector3(a.x - 0.17, 0, a.z), Vector3(a.x + 0.17, 1.3, b.z))


func _build_pen(slot: int) -> void:
	var x := PEN_X[slot]
	var shirt := Color(DataDB.PLAYER_SHIRTS[slot])
	_floor(0, "path", Vector2(x - 9.4, PEN_FRONT + 0.2), Vector2(x + 9.4, 23.6), 0.03)
	for i in DataDB.NESTS_MAX:
		var p := nest_pad(slot, i)
		_box(0, "straw", Vector3(p.x, 0, p.z), Vector3(2.5, 0.14, 2.5))
		_box(0, "plain", Vector3(p.x, 0, p.z), Vector3(1.9, 0.2, 1.9), shirt.lerp(Color.WHITE, 0.55))
	for i in DataDB.INCUBATORS:
		var p := incubator(slot, i)
		_box(0, "wood", Vector3(p.x, 0, p.z), Vector3(1.7, 0.12, 1.7))
		_box(0, "straw", Vector3(p.x, 0, p.z), Vector3(1.3, 0.2, 1.3), Color(1.1, 1.05, 0.9))
	var t := treadmill(slot)
	_box(0, "stone", Vector3(t.x, 0, t.z), Vector3(2.8, 0.22, 3.8), Color(0.75, 0.8, 0.9))
	_box(0, "plain", Vector3(t.x, 0, t.z), Vector3(1.9, 0.3, 3.5), Color(0.24, 0.26, 0.33))
	for side: float in [-1.2, 1.2]:
		_box(0, "plain", Vector3(t.x + side, 0.2, t.z + 1.6), Vector3(0.2, 1.3, 0.2), Color("4a8fe0"))
	_box(0, "plain", Vector3(t.x, 1.4, t.z + 1.6), Vector3(2.6, 0.45, 0.25), Color("4a8fe0"))
	for spec: Array in [[trail_pad(slot), "c77dff", "Trails"], [sell_pad(slot), "ffb347", "Sell / Fuse"]]:
		var p: Vector3 = spec[0]
		_box(0, "stone", p, Vector3(2.8, 0.1, 2.8))
		_box(0, "plain", p, Vector3(2.4, 0.14, 2.4), Color(spec[1]))
		_label(spec[2], p + Vector3(0, 2.6, 0), 40, Color(spec[1]).lightened(0.4), 26.0)
	_label("Treadmill", t + Vector3(0, 2.6, 0), 40, Color("9fd0ff"), 26.0)
	_label("Incubators", incubator(slot, 1) + Vector3(0, 2.6, 0), 36, Color("ffe9a8"), 26.0)
	# archway with the owner's name
	for side: float in [-3.4, 3.4]:
		_box(0, "wood", Vector3(x + side, 0, PEN_FRONT), Vector3(0.5, 4.0, 0.5), Color.WHITE, true)
	_box(0, "wood", Vector3(x, 3.6, PEN_FRONT), Vector3(7.6, 0.9, 0.4), shirt.lerp(Color.WHITE, 0.3), true)
	pen_signs.append(_label("", Vector3(x, 5.2, PEN_FRONT), 60, shirt.lightened(0.35)))


func _tree(zone: int, at: Vector3, leaf: String, tint: Color) -> void:
	var h := _rng.randf_range(2.2, 3.4)
	_box(zone, "wood", at, Vector3(0.6, h, 0.6), Color(0.8, 0.75, 0.7), true)
	_box(zone, leaf, at + Vector3(0, h - 0.5, 0), Vector3(3.2, 1.3, 3.2), tint)
	_box(zone, leaf, at + Vector3(0, h + 0.8, 0), Vector3(2.0, 1.1, 2.0), tint.lightened(0.08))


func _build_biome(b: int) -> void:
	var def := DataDB.BIOMES[b]
	var zone := b + 1
	var z1 := -b * BIOME_LEN
	var z0 := z1 - BIOME_LEN
	_floor(zone, def.tile, Vector2(-LANE_HALF, z0), Vector2(LANE_HALF, z1))
	_floor(zone, "path", Vector2(-3, z0), Vector2(3, z1), 0.03, 6.0, Color(def.color).lerp(Color.WHITE, 0.45))
	# hills along both sides
	for side: float in [-1.0, 1.0]:
		var z := z1
		while z > z0 + 0.1:
			var h := _rng.randf_range(4.0, 9.5)
			_box(zone, def.rock, Vector3(side * (LANE_HALF + 3.0), 0, z - 4.0), Vector3(6, h * 0.6, 8))
			_box(zone, def.rock, Vector3(side * (LANE_HALF + 8.0), 0, z - 4.0), Vector3(6, h * 1.25, 8), Color(0.94, 0.94, 0.97))
			z -= 8.0
	var home := guardian_home(b)
	_box(zone, "straw", home, Vector3(6.4, 0.16, 6.4), Color(0.8, 0.76, 0.72))
	for i in NESTS_PER_BIOME:
		var p := egg_spot(b * NESTS_PER_BIOME + i)
		_box(zone, "straw", Vector3(p.x, 0, p.z), Vector3(2.4, 0.2, 2.4))
		for k in 4:
			var o := Vector3(1.05, 0, 0).rotated(Vector3.UP, k * PI / 2.0)
			_box(zone, "straw", Vector3(p.x, 0, p.z) + o, Vector3(0.45 if k % 2 == 0 else 2.4, 0.5, 2.4 if k % 2 == 0 else 0.45), Color(0.9, 0.88, 0.8))
	for i in 26:
		var p := Vector3(_rng.randf_range(10.5, 28.0) * (-1.0 if i % 2 else 1.0), 0, _rng.randf_range(z0 + 3.0, z1 - 4.0))
		var clear := p.distance_to(home) > 6.5
		for n in NESTS_PER_BIOME:
			# room round each nest, and a clear start for the run home
			var spot := egg_spot(b * NESTS_PER_BIOME + n)
			clear = clear and p.distance_to(spot) > 4.5 and not (absf(p.x - spot.x) < 2.4 and p.z > spot.z)
		if clear:
			_scenery(b, zone, p)
	if b == DataDB.BIOMES.size() - 1:
		_box(zone, def.rock, Vector3(0, 0, z0 - 3.0), Vector3(LANE_HALF * 2 + 22, 9, 6))
	if b > 0:
		_build_gate(b, zone, z1)
	else:
		_label(def.name, Vector3(0, 6.5, -3), 90, Color(def.color).lightened(0.4), 110.0)


func _scenery(b: int, zone: int, p: Vector3) -> void:
	var r := _rng.randf()
	var s := _rng.randf_range(0.8, 1.5)
	match b:
		0:
			if r < 0.6:
				_tree(zone, p, "leaves", Color(1.0, 1.0, 0.95) if r < 0.4 else Color(1.5, 0.95, 1.4))
			else:
				_box(zone, "stone", p, Vector3(1.6, 0.9, 1.3) * s, Color.WHITE, true)
		1:
			if r < 0.55:
				_box(zone, "leaves", p, Vector3(0.7, 2.6 * s, 0.7), Color(0.8, 1.1, 0.8), true)
				_box(zone, "leaves", p + Vector3(0.7, 1.1 * s, 0), Vector3(0.9, 0.4, 0.4), Color(0.8, 1.1, 0.8))
				_box(zone, "leaves", p + Vector3(1.0, 1.1 * s, 0), Vector3(0.4, 1.2, 0.4), Color(0.8, 1.1, 0.8))
			else:
				_box(zone, "sandstone", p, Vector3(2.4, 1.2, 2.0) * s, Color.WHITE, true)
				_box(zone, "sandstone", p + Vector3(0, 1.2 * s, 0), Vector3(1.3, 0.8, 1.2) * s)
		2:
			if r < 0.4:
				_floor(zone, "water", Vector2(p.x - 2.6 * s, p.z - 2.0 * s), Vector2(p.x + 2.6 * s, p.z + 2.0 * s), 0.05, 3.0)
			else:
				_box(zone, "coral", p, Vector3(0.6, 1.8 * s, 0.6), Color.WHITE if r < 0.7 else Color(0.85, 0.75, 1.4), true)
				_box(zone, "coral", p + Vector3(0.55, 0.8 * s, 0), Vector3(0.7, 0.4, 0.4), Color.WHITE if r < 0.7 else Color(0.85, 0.75, 1.4))
				_box(zone, "coral", p + Vector3(-0.4, 1.8 * s, 0), Vector3(1.4, 0.5, 0.5), Color.WHITE if r < 0.7 else Color(0.85, 0.75, 1.4))
		3:
			if r < 0.6:
				var h := 1.4
				_box(zone, "wood", p, Vector3(0.5, 1.6, 0.5), Color(0.7, 0.65, 0.65), true)
				for k in 3:
					_box(zone, "leaves", p + Vector3(0, h, 0), Vector3(3.0 - k * 0.9, 0.9, 3.0 - k * 0.9), Color(0.55, 0.85, 0.85))
					_box(zone, "snow", p + Vector3(0, h + 0.9, 0), Vector3(2.7 - k * 0.9, 0.15, 2.7 - k * 0.9))
					h += 1.05
			else:
				_box(zone, "ice", p, Vector3(1.1, 2.4, 1.1) * s, Color.WHITE, true)
				_box(zone, "ice", p + Vector3(0.8 * s, 0, 0.3), Vector3(0.7, 1.3, 0.7) * s)
		4:
			if r < 0.5:
				_box(zone, "magma", p, Vector3(2.0, 1.0, 1.8) * s, Color.WHITE, true)
				_box(zone, "magma", p + Vector3(0.1, 1.0 * s, 0), Vector3(1.0, 1.1, 1.0) * s, Color(1.1, 1, 1))
			else:
				_box(zone, "basalt", p, Vector3(1.0, 3.0, 1.0) * s, Color(0.8, 0.8, 0.85), true)
		5:
			_box(zone, "crystal", p, Vector3(0.9, 2.8, 0.9) * s, Color(1, 1, 1) if r < 0.5 else Color(0.8, 1.25, 1.2), true)
			_box(zone, "crystal", p + Vector3(0.7 * s, 0, 0.4 * s), Vector3(0.6, 1.5, 0.6) * s, Color(1.2, 0.9, 1.1))


func _build_gate(b: int, zone: int, z: float) -> void:
	var def := DataDB.BIOMES[b]
	var col := Color(def.color)
	for side: float in [-1.0, 1.0]:
		_box(zone, def.rock, Vector3(side * 5.0, 0, z), Vector3(1.2, 6, 1.2), Color.WHITE, true)
	_box(zone, def.rock, Vector3(0, 5.6, z), Vector3(12.4, 1.1, 1.4), Color(1.08, 1.08, 1.08), true)
	_label(def.name, Vector3(0, 7.8, z), 90, col.lightened(0.45), 110.0)
	var gate := Node3D.new()
	gate.position = Vector3(0, 0, z)
	var quad := QuadMesh.new()
	quad.size = Vector2(LANE_HALF * 2, 5.0)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/barrier.gdshader")
	mat.set_shader_parameter("color", Color("ff4f6e"))
	quad.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = quad
	mi.position.y = 2.5
	mi.visibility_range_end = 90.0
	gate.add_child(mi)
	add_child(gate)
	var l := _label("Needs speed %s" % DataDB.short(def.unlock), Vector3(0, 3.0, 0.3), 84, Color("ffe08a"), 60.0)
	l.reparent(gate, false)
	_gates.append(gate)


## Shows a barrier in front of each biome that is still locked.
func set_open(open_biomes: int) -> void:
	for i in _gates.size():
		_gates[i].visible = i + 1 >= open_biomes


# --- sky and fog -------------------------------------------------------------

func _build_sky() -> void:
	var s := Batch.new()
	var rings := 8
	var sides := 20
	for r in rings:
		for k in sides:
			var p: Array[Vector3] = []
			for q: Vector2i in [Vector2i(k, r), Vector2i(k + 1, r), Vector2i(k + 1, r + 1), Vector2i(k, r + 1)]:
				var up := lerpf(-0.25, PI * 0.5, float(q.y) / rings)
				var a := TAU * q.x / sides
				p.append(Vector3(cos(a) * cos(up), sin(up), sin(a) * cos(up)))
			s.quad(p[0], p[1], p[2], p[3], Vector3.UP, [Color(1, 1, 1, 0), Color(1, 1, 1, 0), Color(1, 1, 1, 0), Color(1, 1, 1, 0)],
				[Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	for i in 16:
		var a := TAU * i / 16.0 + _rng.randf_range(-0.15, 0.15)
		var up := _rng.randf_range(0.2, 0.65)
		var c := Vector3(cos(a) * cos(up), sin(up), sin(a) * cos(up)) * 0.96
		var right := Vector3(-sin(a), 0, cos(a))
		for part: Array in [[0.0, 0.0, 0.11, 0.018], [0.02, 0.022, 0.06, 0.016]]:
			var m: Vector3 = c + right * part[0] + Vector3(0, part[1], 0)
			var x: Vector3 = right * part[2] * _rng.randf_range(0.8, 1.4)
			var y := Vector3(0, part[3], 0)
			s.quad(m - x - y, m + x - y, m + x + y, m - x + y, Vector3.UP, [Color(1, 1, 1, 1), Color(1, 1, 1, 1), Color(1, 1, 1, 1), Color(1, 1, 1, 1)],
				[Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/sky.gdshader")
	_sky = MeshInstance3D.new()
	_sky.mesh = s.mesh(mat)
	_sky.custom_aabb = AABB(Vector3(-2, -2, -2), Vector3(4, 4, 4))
	add_child(_sky)


func set_view_distance(d: float) -> void:
	fog_distance = d
	RenderingServer.global_shader_parameter_set("fog_far", d)
	_sky.scale = Vector3.ONE * d * 0.98


const FOG := ["9ed4f2", "9ed4f2", "f4dcae", "a6e6e2", "dcebf6", "b0685a", "4a3d86"]
const SKY_TOP := ["3880e0", "3880e0", "5a94d6", "2f9ac0", "7fa8d8", "4a2530", "161038"]

## The sky follows the camera and takes on the colour of the biome it is in.
func follow(cam: Vector3, dt: float) -> void:
	_sky.position = Vector3(cam.x, 0, cam.z)
	var i := biome_at(cam.z) + 1
	var k := 1.0 - exp(-dt * 1.5)
	_fog = _fog.lerp(Color(FOG[i]), k)
	RenderingServer.global_shader_parameter_set("fog_tint", Vector4(_fog.r, _fog.g, _fog.b, 1.0))
	RenderingServer.set_default_clear_color(_fog)
	var mat: ShaderMaterial = (_sky.mesh as ArrayMesh).surface_get_material(0)
	var top: Color = mat.get_shader_parameter("top") if mat.get_shader_parameter("top") != null else Color(SKY_TOP[0])
	mat.set_shader_parameter("top", top.lerp(Color(SKY_TOP[i]), k))
