class_name Game
extends Node3D
## The rules: eggs, guardians, rivals, hatching, cash, training and milestones.
##
## Everything about the shared world (functions starting host_ or _sim) runs only on
## the device in charge: this one in solo, or the host in a LAN game. Cash, pets and
## upgrades in `st` belong to this device alone.

enum {ME, REMOTE, RIVAL}
enum Ai {IDLE, SEEK_EGG, RETURN_HOME, STUNNED}
enum Guard {SLEEP, WAKE, CHASE, GO_BACK}
enum EggState {NEST, CARRIED, LOOSE, GONE}

const GRAB_RANGE := 2.6

signal message(text: String)
signal hatched(pet: Dictionary, is_new: bool)
signal wants_menu(which: String)

class Thief:
	var slot := 0
	var kind := RIVAL
	var name := ""
	var body: Mobs.Body
	var trail: CPUParticles3D
	var tag: Label3D
	var pos := Vector3.ZERO
	var vel := Vector3.ZERO
	var yaw := PI
	var egg := -1
	var stun := 0.0
	var recover := 0.0
	var cooldown := 0.0
	var training := false
	var info := {} ## pen contents and progress, as shown to everyone
	# remote players
	var seen := Vector3.ZERO
	var seen_vel := Vector3.ZERO
	var seen_yaw := PI
	var age := 0.0
	# rivals
	var ai := Ai.IDLE
	var wait := 0.0
	var goal := -1
	var dodge := 0.0
	var dodge_dir := 1.0
	var pen_nodes: Array[Node3D] = []

class Guardian:
	var biome := 0
	var pos := Vector3.ZERO
	var yaw := 0.0
	var state := Guard.SLEEP
	var wait := 0.0
	var target := -1
	var body: Mobs.Body
	var tag: Label3D
	var seen := Vector3.ZERO
	var speed := 0.0

class Egg:
	var index := 0
	var key := ""
	var state := EggState.NEST
	var pos := Vector3.ZERO
	var carrier := -1
	var lock_by := -1
	var lock := 0.0
	var wait := 0.0
	var body: Mobs.Body
	var tag: Label3D

var st: Dictionary ## this player's saved progress
var world: World
var mobs: Mobs
var player: Player
var net: NetLan
var sfx: Sfx
var my_slot := 0
var frozen := false ## a menu is open in solo: guardians and rivals wait
var changed := false
var thieves: Array[Thief] = []
var guardians: Array[Guardian] = []
var eggs: Array[Egg] = []
var chased_by := -1 ## biome of the guardian after us, or -1

var _open := 0
var _info_due := 0.0
var _pen_dirty := {}
var _swing_left := 0.0
var _full_note := 0.0


func setup(state: Dictionary, w: World, n: NetLan, sounds: Sfx, slot := 0, roster := [], egg_data := []) -> void:
	st = state
	world = w
	net = n
	sfx = sounds
	my_slot = slot
	mobs = Mobs.new()
	add_child(mobs)
	player = Player.new()
	add_child(player)
	player.setup(world, World.pen_spawn(slot))
	for i in DataDB.THIEVES:
		var t := Thief.new()
		t.slot = i
		thieves.append(t)
	for i in DataDB.THIEVES:
		if i == my_slot:
			_become(thieves[i], ME, my_info())
		elif i < roster.size() and roster[i] is Dictionary:
			set_thief(i, roster[i])
		else:
			_make_rival(i)
	for b in DataDB.BIOMES.size():
		var g := Guardian.new()
		g.biome = b
		g.pos = World.guardian_home(b)
		g.seen = g.pos
		g.body = mobs.spawn(DataDB.BIOMES[b].guardian, 1.9)
		g.tag = _tag(g.body, 4.6, 72, 60.0)
		guardians.append(g)
	for i in DataDB.BIOMES.size() * World.NESTS_PER_BIOME:
		var e := Egg.new()
		e.index = i
		eggs.append(e)
		_refill(e)
		if i < egg_data.size() and egg_data[i] is Array:
			egg_from_net(i, egg_data[i])
	_check_unlocks(true)


func shutdown() -> void:
	for s in world.pen_signs:
		s.text = ""
	world.set_open(1)


func _tag(parent: Node3D, height: float, size: int, reach: float) -> Label3D:
	var l := Label3D.new()
	l.font_size = size
	l.pixel_size = 0.008
	l.outline_size = 12
	l.outline_modulate = Color(0.08, 0.1, 0.18, 0.9)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.position.y = height
	l.visibility_range_begin = 2.2 # or it fills the screen as the camera goes past
	l.visibility_range_end = reach
	parent.add_child(l)
	return l


# --- progress ----------------------------------------------------------------

func set_done(biome: int) -> bool:
	for key in DataDB.biome_pets(biome):
		if not st.index.has(key):
			return false
	return true


## Permanent multiplier from finished Pet Index sets: "cash", "growth" or "speed".
func milestone(kind: String) -> float:
	var m := 1.0
	for b in DataDB.BIOMES.size():
		if DataDB.BIOMES[b].bonus.kind == kind and set_done(b):
			m *= DataDB.BIOMES[b].bonus.mult
	return m


func speed() -> float:
	return DataDB.BASE_SPEED + st.trained * milestone("speed")


func income() -> float:
	var sum := 0.0
	for p: Dictionary in st.pets:
		if p.nest >= 0:
			sum += p.income_per_sec
	return sum * milestone("cash")


func open_biomes() -> int:
	var n := 0
	for b in DataDB.BIOMES:
		n += int(speed() + 0.001 >= b.unlock)
	return n


func _check_unlocks(quiet := false) -> void:
	var n := open_biomes()
	if n == _open:
		return
	if n > _open and not quiet:
		message.emit("%s is open!" % DataDB.BIOMES[n - 1].name)
		sfx.tune([0, 5, 9, 12])
	_open = n
	player.open_biomes = n
	world.set_open(n)
	_touch()


func pay(cost: float) -> bool:
	if st.cash < cost:
		message.emit("You need %s more" % DataDB.money(cost - st.cash))
		sfx.play("tap", 0.6)
		return false
	st.cash -= cost
	sfx.play("coin")
	_touch()
	return true


func upgrade_treadmill() -> void:
	if st.treadmill < DataDB.TREADMILL_MAX and pay(DataDB.treadmill_cost(st.treadmill)):
		st.treadmill += 1
		message.emit("Treadmill level %d" % st.treadmill)


func buy_nest() -> void:
	if st.nests < DataDB.NESTS_MAX and pay(DataDB.nest_cost(st.nests)):
		st.nests += 1
		message.emit("New nest added")


func choose_trail(id: String) -> void:
	if not id in st.trails:
		if not pay(DataDB.trail(id).cost):
			return
		st.trails.append(id)
	st.trail = id
	_touch()


func free_nest() -> int:
	var used := {}
	for p: Dictionary in st.pets:
		used[int(p.nest)] = true
	for i: int in st.nests:
		if not used.has(i):
			return i
	return -1


func stored() -> int:
	return st.pets.filter(func(p: Dictionary) -> bool: return p.nest < 0).size()


## Puts a stored pet in a nest, or a nesting pet in storage.
func toggle_pet(pet: Dictionary) -> void:
	if pet.nest >= 0:
		pet.nest = -1
	else:
		pet.nest = free_nest()
		if pet.nest < 0:
			message.emit("Every nest is taken")
	_touch()


func place_best() -> void:
	var order: Array = st.pets.duplicate()
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.income_per_sec > b.income_per_sec)
	var best := order.slice(0, st.nests)
	for p: Dictionary in st.pets:
		if not is_in(best, p):
			p.nest = -1
	for p: Dictionary in best:
		if p.nest < 0:
			p.nest = free_nest()
	_touch()


static func is_in(list: Array, pet: Dictionary) -> bool:
	for p: Dictionary in list:
		if is_same(p, pet):
			return true
	return false


func _take(pet: Dictionary) -> void:
	for i in st.pets.size():
		if is_same(st.pets[i], pet):
			st.pets.remove_at(i)
			return


func sell(list: Array) -> void:
	var sum := 0.0
	for p: Dictionary in list.duplicate():
		sum += DataDB.sell_value(p)
		_take(p)
	if sum > 0.0:
		st.cash += sum
		message.emit("Sold for %s" % DataDB.money(sum))
		sfx.play("coin")
		_touch()


## The pet plus the two of its kind that earn least, stored ones first. [] if there aren't three.
func fuse_group(pet: Dictionary) -> Array:
	var others: Array = st.pets.filter(func(p: Dictionary) -> bool: return p.id == pet.id and not is_same(p, pet))
	others.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if (a.nest < 0) != (b.nest < 0):
			return a.nest < 0
		return a.income_per_sec < b.income_per_sec)
	return [pet] + others.slice(0, DataDB.FUSE_COUNT - 1) if others.size() >= DataDB.FUSE_COUNT - 1 else []


func fuse(pet: Dictionary) -> Dictionary:
	var group := fuse_group(pet)
	if group.is_empty():
		return {}
	var made := DataDB.fuse(group)
	made["nest"] = pet.nest
	for p: Dictionary in group:
		if made.nest < 0:
			made.nest = p.nest
		_take(p)
	st.pets.append(made)
	_record(made)
	sfx.tune([0, 7, 12])
	message.emit("Fused into a %.2fx %s" % [made.rolled_size, DataDB.PETS[made.id].name])
	_touch()
	return made


## Writes a pet in the Pet Index. Returns true if it is a new kind.
func _record(pet: Dictionary) -> bool:
	var tiers := DataDB.MUTATIONS.keys()
	var is_new: bool = not st.index.has(pet.id)
	var biome := DataDB.biome_index(pet.biome)
	var old: Dictionary = st.index.get(pet.id, {"count": 0, "best": 0.0, "mutation": "Plain"})
	st.index[pet.id] = {"count": old.count + 1, "best": maxf(old.best, pet.rolled_size),
		"mutation": pet.mutation if tiers.find(pet.mutation) > tiers.find(old.mutation) else old.mutation}
	if is_new and set_done(biome):
		var bonus: Dictionary = DataDB.BIOMES[biome].bonus
		message.emit("%s set complete! %s x%s for good" % [DataDB.BIOMES[biome].name, DataDB.BONUS_NAMES[bonus.kind].capitalize(), bonus.mult])
		sfx.tune([0, 4, 7, 12, 16, 19])
	return is_new


func _economy(dt: float) -> void:
	st.cash += income() * dt
	var rate := milestone("growth")
	_full_note -= dt
	for i in mini(st.eggs.size(), DataDB.INCUBATORS):
		var e: Dictionary = st.eggs[i]
		e.left = maxf(0.0, e.left - dt * rate)
		if e.left <= 0.0:
			if free_nest() < 0 and stored() >= DataDB.STORAGE_MAX:
				if _full_note <= 0.0:
					_full_note = 20.0
					message.emit("Storage is full. Sell or fuse some pets to hatch more")
				continue
			st.eggs.remove_at(i)
			_hatch(e.key)
			break


func _hatch(key: String) -> void:
	var pet := DataDB.roll_pet(DataDB.EGGS[key], DataDB.trail(st.trail).luck)
	pet["nest"] = free_nest()
	st.pets.append(pet)
	var is_new := _record(pet)
	hatched.emit(pet, is_new)
	sfx.tune([0, 4, 7])
	_check_unlocks()
	_touch()


## An egg of ours crossed the line.
func receive_egg(key: String) -> void:
	if not DataDB.EGGS.has(key):
		return
	if st.eggs.size() >= DataDB.EGG_QUEUE_MAX:
		message.emit("Your incubators are full")
		return
	st.eggs.append({"key": key, "left": DataDB.EGGS[key].hatch_sec})
	message.emit("%s egg is safe!" % DataDB.PETS[key].name)
	sfx.play("coin", 1.2)
	_touch()


## Something worth saving changed. Also refreshes our pen here and on other devices.
func _touch() -> void:
	changed = true
	_info_due = 0.15


# --- who is in which pen -----------------------------------------------------

func my_info() -> Dictionary:
	var pets := []
	for p: Dictionary in st.pets:
		if p.nest >= 0:
			pets.append({"id": p.id, "rolled_size": p.rolled_size, "mutation": p.mutation, "nest": p.nest})
	var keys := []
	for e: Dictionary in st.eggs.slice(0, DataDB.INCUBATORS):
		keys.append(e.key)
	return {"kind": REMOTE, "name": st.name, "pets": pets, "eggs": keys, "trail": st.trail, "top": open_biomes()}


## Checks everything another device says about itself.
static func clean_info(raw: Dictionary) -> Dictionary:
	var out := {"kind": RIVAL if raw.get("kind") is int and raw.kind == RIVAL else REMOTE, "name": SaveManager.clean_name(raw.get("name"), "Thief"),
		"pets": [], "eggs": [], "trail": "none", "top": 1}
	if raw.get("trail") is String:
		out.trail = DataDB.trail(raw.trail).id
	if raw.get("top") is int:
		out.top = clampi(raw.top, 1, DataDB.BIOMES.size())
	var used := {}
	if raw.get("pets") is Array:
		for p: Variant in raw.pets.slice(0, DataDB.NESTS_MAX):
			var pet := DataDB.clean_pet(p)
			if not pet.is_empty() and p.get("nest") is int and p.nest >= 0 and p.nest < DataDB.NESTS_MAX and not used.has(p.nest):
				used[p.nest] = true
				pet["nest"] = p.nest
				out.pets.append(pet)
	if raw.get("eggs") is Array:
		for k: Variant in raw.eggs.slice(0, DataDB.INCUBATORS):
			if DataDB.EGGS.has(k):
				out.eggs.append(k)
	return out


func _become(t: Thief, kind: int, info: Dictionary) -> void:
	var fresh_body: bool = t.body == null or t.kind != kind
	t.kind = kind
	t.info = clean_info(info)
	t.name = t.info.name
	if fresh_body:
		if t.body:
			mobs.remove(t.body)
		t.body = mobs.spawn("thief:" + (DataDB.RIVAL.shirts[t.slot] if kind == RIVAL else DataDB.PLAYER_SHIRTS[t.slot]), 0.55)
		t.body.give_bat()
		t.tag = _tag(t.body, 2.3, 48, 45.0)
		t.trail = _make_trail()
		t.body.add_child(t.trail)
		t.pos = World.pen_spawn(t.slot)
		t.seen = t.pos
		t.vel = Vector3.ZERO
		t.seen_vel = Vector3.ZERO
		t.stun = 0.0
		t.ai = Ai.IDLE
		t.wait = randf_range(1.0, 4.0)
		t.goal = -1
	t.tag.text = "" if kind == ME else t.name
	t.tag.modulate = Color("ffb3a6") if kind == RIVAL else Color("a8e6ff")
	var trail_color := Color(DataDB.trail(t.info.trail).color)
	t.trail.emitting = trail_color.a > 0.0
	t.trail.color = trail_color
	world.pen_signs[t.slot].text = "Your pen" if kind == ME else t.name + ("'s hideout" if kind == RIVAL else "'s pen")
	_pen_dirty[t.slot] = true


func _make_rival(slot: int) -> void:
	_become(thieves[slot], RIVAL, {"kind": RIVAL, "name": DataDB.RIVAL.names[(slot + randi()) % DataDB.RIVAL.names.size()]})
	for t in thieves:
		if t.slot != slot and t.kind == RIVAL and t.name == thieves[slot].name:
			thieves[slot].info.name = DataDB.RIVAL.names[slot]
			_become(thieves[slot], RIVAL, thieves[slot].info)


func _make_trail() -> CPUParticles3D:
	var p := CPUParticles3D.new()
	var box := BoxMesh.new()
	box.size = Vector3.ONE * 0.17
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	box.material = mat
	p.mesh = box
	p.amount = 16
	p.lifetime = 0.8
	p.local_coords = false
	p.position.y = 0.6
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(0.25, 0.4, 0.25)
	p.direction = Vector3.UP
	p.gravity = Vector3(0, 0.6, 0)
	p.initial_velocity_max = 0.6
	p.emitting = false
	var c := Curve.new()
	c.add_point(Vector2(0, 1))
	c.add_point(Vector2(1, 0))
	p.scale_amount_curve = c
	return p


## Host: everything a new player needs to know about the others.
func roster() -> Array:
	return thieves.map(func(t: Thief) -> Dictionary: return t.info)


## Client: the host says who is in a slot.
func set_thief(slot: int, info: Dictionary) -> void:
	if slot >= 0 and slot < DataDB.THIEVES and slot != my_slot:
		var clean := clean_info(info)
		_become(thieves[slot], clean.kind, clean)


func player_joined(slot: int, info: Dictionary) -> void:
	_let_go(slot, Vector3.ZERO)
	info["kind"] = REMOTE
	_become(thieves[slot], REMOTE, info)
	net.tell_all("_s_thief", [slot, thieves[slot].info])
	message.emit("%s joined" % thieves[slot].name)
	sfx.tune([0, 7])


func player_left(slot: int) -> void:
	message.emit("%s left" % thieves[slot].name)
	_let_go(slot, Vector3.ZERO)
	_make_rival(slot)
	net.tell_all("_s_thief", [slot, thieves[slot].info])


func remote_info(slot: int, info: Dictionary) -> void:
	info["kind"] = REMOTE
	_become(thieves[slot], REMOTE, info)
	net.tell_all("_s_thief", [slot, thieves[slot].info])


# --- pens --------------------------------------------------------------------

func set_pen_view(mode: int) -> void:
	st.pen_view = posmod(mode, DataDB.PEN_VIEWS.size())
	for t in thieves:
		_pen_dirty[t.slot] = true
	changed = true
	message.emit("Pen pets: %s" % DataDB.PEN_VIEWS[st.pen_view])


func _build_pen(t: Thief) -> void:
	for n in t.pen_nodes:
		mobs.remove(n)
	t.pen_nodes.clear()
	if st.pen_view != Mobs.VIEW_HIDDEN:
		for p: Dictionary in t.info.pets:
			if mobs.get_child_count() >= DataDB.MAX_CREATURES + 40:
				break
			var b := mobs.spawn(p.id, 0.62)
			b.position = World.nest_pad(t.slot, p.nest)
			b.rotation.y = PI
			b.set_mutation(p.mutation)
			b.pose(1.0)
			Mobs.apply_pen_visual(b, p, st.pen_view)
			var l := _tag(b, 1.6 / b.scale.y, 34, 17.0)
			l.pixel_size = 0.0065 / b.scale.y
			l.text = Mobs.badge(p) if st.pen_view == Mobs.VIEW_FULL else DataDB.money(p.income_per_sec) + "/s"
			l.modulate = Color(DataDB.MUTATIONS[p.mutation].tint)
			t.pen_nodes.append(b)
	for i: int in t.info.eggs.size():
		var b := mobs.spawn("egg:" + t.info.eggs[i], 0.6)
		b.position = World.incubator(t.slot, i)
		b.pose(1.5)
		if t.kind == ME:
			b.set_meta("timer", _tag(b, 1.7, 40, 17.0))
		t.pen_nodes.append(b)


func creature_count() -> int:
	var n := guardians.size() + thieves.size()
	for t in thieves:
		n += t.pen_nodes.size()
	return n


# --- every frame -------------------------------------------------------------

func _process(dt: float) -> void:
	dt = minf(dt, 0.05)
	_economy(dt)
	var me := thieves[my_slot]
	if not frozen:
		_move_me(me, dt)
		if net.is_authority():
			_sim(dt)
		else:
			_follow_host(dt)
	_draw_thieves(dt)
	_draw_guardians(dt)
	_draw_eggs()
	player.update_camera(dt)
	world.follow(player.camera.position, dt)
	if _info_due > 0.0:
		_info_due -= dt
		if _info_due <= 0.0:
			_become(me, ME, my_info())
			if net.mode == NetLan.Mode.HOST:
				net.tell_all("_s_thief", [my_slot, me.info])
			elif net.mode == NetLan.Mode.CLIENT:
				net._c_info.rpc_id(1, me.info)
	for slot: int in _pen_dirty:
		_build_pen(thieves[slot])
	_pen_dirty.clear()
	_update_timers(me)


func _update_timers(me: Thief) -> void:
	var i := 0
	var rate := milestone("growth")
	for n in me.pen_nodes:
		if n.has_meta("timer"):
			if i < st.eggs.size():
				var text := "%ds" % ceili(st.eggs[i].left / rate)
				var l: Label3D = n.get_meta("timer")
				if l.text != text:
					l.text = text
			i += 1


func _move_me(me: Thief, dt: float) -> void:
	player.top_speed = speed() * (DataDB.CARRY_SPEED if me.egg >= 0 else 1.0)
	player.tick(dt)
	_swing_left = maxf(0.0, _swing_left - dt)
	me.pos = player.pos
	me.vel = player.vel
	me.yaw = player.facing
	me.stun = player.stun
	me.recover = player.recover
	me.training = false
	if World.pad_at(my_slot, player.pos) == "treadmill" and player.stun <= 0.0 and player.speed_now() < 1.0:
		me.yaw = lerp_angle(me.yaw, 0.0, 1.0)
		player.facing = 0.0
		var cap := DataDB.treadmill_cap(st.treadmill)
		if st.trained < cap:
			me.training = true
			st.trained = minf(cap, st.trained + DataDB.treadmill_rate(st.treadmill) * dt)
			changed = true
			_check_unlocks()


func _draw_thieves(dt: float) -> void:
	for t in thieves:
		t.body.position = t.pos + (Vector3(0, 0.3, 0) if t.training else Vector3.ZERO)
		t.body.rotation = Vector3(0, t.yaw, 0)
		if t.stun > 0.0:
			t.body.rotation.x = -1.1 * clampf(t.stun * 3.0, 0.0, 1.0)
		var s := Vector2(t.vel.x, t.vel.z).length()
		t.body.animate(dt, 9.0 if t.training else (0.0 if t.stun > 0.0 else s), 0.6, 0.55 if t.stun > 0.85 else 0.0)
		t.body.visible = t.kind != ME or player.third_person


func _draw_guardians(dt: float) -> void:
	chased_by = -1
	for g in guardians:
		g.body.position = g.pos
		g.body.rotation.y = g.yaw
		g.body.animate(dt, g.speed * 0.6, 1.0 if g.state == Guard.SLEEP else 0.3)
		# a sleeping guardian is curled down in its nest
		g.body.scale = g.body.scale.lerp(Vector3(1.06, 0.72, 1.0) if g.state == Guard.SLEEP else Vector3.ONE, 1.0 - exp(-dt * 7.0))
		var text: String = ["z z z", "!", "!!", ""][g.state]
		if g.tag.text != text:
			g.tag.text = text
			g.tag.modulate = Color("dfe9ff") if g.state == Guard.SLEEP else Color("ff6a5a")
		if g.state in [Guard.WAKE, Guard.CHASE] and g.target == my_slot:
			chased_by = g.biome


func _draw_eggs() -> void:
	for e in eggs:
		e.body.visible = e.state != EggState.GONE
		if e.state == EggState.CARRIED and e.carrier >= 0:
			var t := thieves[e.carrier]
			# in first person the egg sits low in view instead of on our head
			if t.kind == ME and not player.third_person:
				var f := Basis(Vector3.UP, player.yaw)
				e.body.position = player.pos + f * Vector3(0.55, 0.45, -1.3)
			else:
				e.body.position = t.body.position + Vector3(0, 1.85 if t.stun <= 0.0 else 0.4, 0)
			e.body.rotation.y = t.yaw
			e.tag.visible = t.kind != ME # the HUD already names it
		else:
			e.tag.visible = true
			e.body.position = e.body.position.lerp(e.pos, 0.25) if e.body.position.distance_squared_to(e.pos) < 64.0 else e.pos


# --- actions of this player --------------------------------------------------

func carrying() -> String:
	var i := thieves[my_slot].egg
	return eggs[i].key if i >= 0 else ""


func _egg_near() -> int:
	var best := -1
	var best_d := GRAB_RANGE
	for e in eggs:
		if (e.state == EggState.NEST or e.state == EggState.LOOSE) and not (e.lock > 0.0 and e.lock_by != my_slot):
			var d := Vector2(e.pos.x - player.pos.x, e.pos.z - player.pos.z).length()
			if d < best_d:
				best_d = d
				best = e.index
	return best


## What the action button would do right now: {text, action} or {}.
func prompt() -> Dictionary:
	if player.stun > 0.0:
		return {}
	if thieves[my_slot].egg < 0:
		var i := _egg_near()
		if i >= 0:
			var def: Dictionary = DataDB.PETS[eggs[i].key]
			return {"text": "Grab %s egg" % def.name, "action": "grab", "egg": i, "color": DataDB.RARITIES[def.rarity].color}
	match World.pad_at(my_slot, player.pos):
		"treadmill": return {"text": "Upgrade treadmill", "action": "treadmill"}
		"trail": return {"text": "Trail shop", "action": "trails"}
		"sell": return {"text": "Sell and fuse", "action": "pen"}
	return {}


func use() -> void:
	var p := prompt()
	if p.is_empty():
		return
	if p.action != "grab":
		wants_menu.emit(p.action)
	elif st.eggs.size() >= DataDB.EGG_QUEUE_MAX:
		message.emit("Your incubators are full. Wait for one to hatch")
	elif net.is_authority():
		host_grab(my_slot, p.egg)
	else:
		net._c_grab.rpc_id(1, p.egg)


func swing() -> void:
	if _swing_left > 0.0 or player.stun > 0.0:
		return
	_swing_left = DataDB.BAT.cooldown
	if not player.third_person:
		player.facing = player.yaw + PI
	if net.is_authority():
		host_swing(my_slot)
	else:
		show_swing(my_slot)
		net._c_swing.rpc_id(1)


func drop() -> void:
	if thieves[my_slot].egg < 0:
		return
	if net.is_authority():
		host_drop(my_slot)
	else:
		net._c_drop.rpc_id(1)


func dash() -> void:
	if player.try_dash():
		sfx.play("dash")


func hit_me(impulse: Vector3, stun: float, by: String) -> void:
	if not impulse.is_finite():
		return
	if player.knock(impulse.limit_length(40.0), clampf(stun, 0.0, 3.0)):
		message.emit("%s got you!" % by)
		sfx.play("bonk")


func show_swing(slot: int) -> void:
	if slot >= 0 and slot < DataDB.THIEVES:
		thieves[slot].body.swing_bat()
		if thieves[slot].pos.distance_to(player.pos) < 25.0:
			sfx.play("swing", randf_range(0.9, 1.1))


# --- the shared world (host or solo) -----------------------------------------

func host_grab(slot: int, i: int) -> void:
	if i < 0 or i >= eggs.size():
		return
	var e := eggs[i]
	var t := thieves[slot]
	if t.egg >= 0 or t.stun > 0.0 or not e.state in [EggState.NEST, EggState.LOOSE] or (e.lock > 0.0 and e.lock_by != slot):
		return
	# a little further than the button allows, because remote positions arrive late
	if Vector2(e.pos.x - t.pos.x, e.pos.z - t.pos.z).length() > GRAB_RANGE + (0.2 if t.kind == ME else 2.5):
		return
	e.state = EggState.CARRIED
	e.carrier = slot
	e.lock = 0.0
	t.egg = i
	_share_egg(e)
	var g := guardians[i / World.NESTS_PER_BIOME]
	# a guardian already after a rival prefers a player
	if g.state in [Guard.SLEEP, Guard.GO_BACK] or (thieves[g.target].kind == RIVAL and t.kind != RIVAL):
		var awake := g.state != Guard.SLEEP
		g.state = Guard.CHASE if awake else Guard.WAKE
		g.wait = DataDB.BIOMES[g.biome].wake
		g.target = slot


func host_drop(slot: int) -> void:
	_let_go(slot, Basis(Vector3.UP, thieves[slot].yaw) * Vector3(0, 0, 1.4))


## Puts a carried egg on the ground. `by` gets first claim on it.
func _let_go(slot: int, offset: Vector3, by := -1) -> void:
	var i := thieves[slot].egg
	if i < 0:
		return
	thieves[slot].egg = -1
	var e := eggs[i]
	e.state = EggState.LOOSE
	e.carrier = -1
	e.wait = DataDB.LOOSE_EGG_SEC
	e.lock_by = by
	e.lock = DataDB.BAT.pickup_lock_sec if by >= 0 else 0.0
	var p := thieves[slot].pos + offset
	var biome := maxi(World.biome_at(p.z), 0)
	# never past a gate the slowest player can't open, inside scenery, or beyond the walls
	e.pos = world.slide(Vector3(thieves[slot].pos.x, 0.0, minf(thieves[slot].pos.z, -1.0)), Vector3(offset.x, 0, offset.z), 0.5, 1.0, biome + 1)[0]
	_share_egg(e)


func host_swing(slot: int) -> void:
	var t := thieves[slot]
	if t.cooldown > 0.0 or t.stun > 0.0:
		return
	# a touch shorter than the button's own wait, so network jitter never eats a swing
	t.cooldown = DataDB.BAT.cooldown - (0.12 if t.kind == REMOTE else 0.0)
	show_swing(slot)
	net.tell_all("_s_swing", [slot])
	var forward := Vector3(sin(t.yaw), 0, cos(t.yaw))
	for o in thieves:
		if o == t or not in_bat_arc(t.pos, forward, o.pos) or o.stun > 0.0 or o.recover > 0.0:
			continue
		if o.pos.z >= 0.0:
			continue # nobody gets bonked in the safe zone
		var away := o.pos - t.pos
		away.y = 0.0
		away = away.normalized() if away.length() > 0.05 else forward
		_let_go(o.slot, away * 1.6, slot)
		_hit(o, away * DataDB.BAT.knockback + Vector3(0, DataDB.BAT.lift, 0), DataDB.BAT.stun_sec, t.name)


static func in_bat_arc(from: Vector3, forward: Vector3, to: Vector3) -> bool:
	var d := to - from
	if absf(d.y) > 2.5:
		return false
	d.y = 0.0
	if d.length() > DataDB.BAT.range:
		return false
	return d.length() < 0.3 or forward.angle_to(d) <= deg_to_rad(DataDB.BAT.arc_deg * 0.5)


func _hit(t: Thief, impulse: Vector3, stun: float, by: String) -> void:
	if t.kind == ME:
		hit_me(impulse, stun, by)
		return
	t.stun = stun
	t.recover = stun + DataDB.BAT.recover_sec
	if t.kind == REMOTE:
		net.tell_slot(t.slot, "_s_hit", [impulse, stun, by])
	else:
		t.vel = impulse
		t.ai = Ai.STUNNED
		t.goal = -1
	if t.pos.distance_to(player.pos) < 25.0:
		sfx.play("bonk")


func _sim(dt: float) -> void:
	for t in thieves:
		t.cooldown = maxf(0.0, t.cooldown - dt)
		if t.kind != ME:
			t.stun = maxf(0.0, t.stun - dt)
			t.recover = maxf(0.0, t.recover - dt)
		if t.kind == RIVAL:
			_think(t, dt)
		elif t.kind == REMOTE:
			_glide(t, dt)
		if t.egg >= 0 and t.pos.z > 0.4:
			_bank(t)
	for g in guardians:
		_guard(g, dt)
	for e in eggs:
		e.lock = maxf(0.0, e.lock - dt)
		if e.state == EggState.LOOSE or e.state == EggState.GONE:
			e.wait -= dt
			if e.wait <= 0.0:
				if e.state == EggState.GONE:
					_refill(e)
				else:
					_send_home(e)
				_share_egg(e)


func _refill(e: Egg) -> void:
	e.key = DataDB.pick_egg(e.index / World.NESTS_PER_BIOME)
	_send_home(e)


func _send_home(e: Egg) -> void:
	e.state = EggState.NEST
	e.carrier = -1
	e.lock = 0.0
	e.pos = World.egg_spot(e.index)
	_dress_egg(e)


## Makes the egg's body match its kind.
func _dress_egg(e: Egg) -> void:
	if e.body and e.body.get_meta("key") == e.key:
		return
	if e.body:
		mobs.remove(e.body)
	e.body = mobs.spawn("egg:" + e.key, 0.55)
	e.body.set_meta("key", e.key)
	e.body.mesh.visibility_range_end = 75.0
	e.body.pose(0.8)
	e.body.position = e.pos
	var def: Dictionary = DataDB.PETS[e.key]
	if def.rarity == "Epic":
		e.body.scale = Vector3.ONE * 1.3
	e.tag = _tag(e.body, 1.7, 40, 26.0)
	e.tag.text = "%s\n%s" % [def.name, def.rarity]
	e.tag.modulate = Color(DataDB.RARITIES[def.rarity].color)


func _bank(t: Thief) -> void:
	var e := eggs[t.egg]
	t.egg = -1
	e.state = EggState.GONE
	e.carrier = -1
	e.wait = DataDB.EGG_RESPAWN_SEC
	_share_egg(e)
	match t.kind:
		ME:
			receive_egg(e.key)
		REMOTE:
			net.tell_slot(t.slot, "_s_banked", [e.key])
		RIVAL:
			# rivals show off their last few prizes
			var pet := DataDB.roll_pet(DataDB.EGGS[e.key], 0.0)
			var info := t.info.duplicate(true)
			if info.pets.size() >= 3:
				info.pets.pop_front()
			info.pets.append(pet)
			for i: int in info.pets.size():
				info.pets[i]["nest"] = i
			_become(t, RIVAL, info)
			net.tell_all("_s_thief", [t.slot, t.info])
			message.emit("%s stole a %s egg" % [t.name, DataDB.PETS[e.key].name])


func _guard(g: Guardian, dt: float) -> void:
	var def := DataDB.BIOMES[g.biome]
	g.speed = 0.0
	match g.state:
		Guard.WAKE:
			g.wait -= dt
			if g.wait <= 0.0:
				g.state = Guard.CHASE
				if g.pos.distance_to(player.pos) < 60.0:
					sfx.play("wake", 1.1 - g.biome * 0.07)
		Guard.CHASE:
			var t := thieves[g.target]
			var has_ours := t.egg >= 0 and t.egg / World.NESTS_PER_BIOME == g.biome
			# rivals only have to reach the edge of the biome; players are chased all the way home
			if not has_ours or (t.kind == RIVAL and World.biome_at(t.pos.z) != g.biome):
				g.state = Guard.GO_BACK
				return
			_walk(g, t.pos, def.guard_speed, dt)
			if Vector2(g.pos.x - t.pos.x, g.pos.z - t.pos.z).length() < DataDB.CATCH_RANGE:
				var e := eggs[t.egg]
				t.egg = -1
				_send_home(e)
				_share_egg(e)
				var away := (t.pos - g.pos) * Vector3(1, 0, 1)
				away = away.normalized() if away.length() > 0.05 else Vector3.BACK
				_hit(t, away * 15.0 + Vector3(0, 7, 0), 1.3, def.guardian_name)
				g.state = Guard.GO_BACK
		Guard.GO_BACK:
			var home := World.guardian_home(g.biome)
			_walk(g, home, def.guard_speed * 0.6, dt)
			if g.pos.distance_to(home) < 0.4:
				g.pos = home
				g.state = Guard.SLEEP


func _walk(g: Guardian, to: Vector3, pace: float, dt: float) -> void:
	var d := (to - g.pos) * Vector3(1, 0, 1)
	if d.length() < 0.05:
		return
	g.speed = pace
	g.pos += d.limit_length(pace * dt)
	g.yaw = lerp_angle(g.yaw, atan2(d.x, d.z), 1.0 - exp(-dt * 8.0))


# --- AI rivals ---------------------------------------------------------------

## Rivals only go as far as the player who has unlocked least, so nobody is outrun.
func rival_biomes() -> int:
	var top := DataDB.BIOMES.size()
	for t in thieves:
		if t.kind != RIVAL:
			top = mini(top, _open if t.kind == ME else int(t.info.top))
	return maxi(top, 1)


func rival_speed(with_egg: bool) -> float:
	return DataDB.BIOMES[rival_biomes() - 1].guard_speed * (DataDB.RIVAL.speed_carry if with_egg else DataDB.RIVAL.speed_empty)


func _think(t: Thief, dt: float) -> void:
	match t.ai:
		Ai.STUNNED:
			var k := exp(-dt * (4.0 if t.pos.y <= 0.01 else 0.4))
			t.vel = Vector3(t.vel.x * k, t.vel.y - Player.GRAVITY * dt, t.vel.z * k)
			var r := world.slide(t.pos, t.vel * dt, Player.HALF, Player.HEIGHT, DataDB.BIOMES.size())
			t.pos = r[0]
			if r[2]:
				t.vel.y = maxf(t.vel.y, 0.0)
			if t.stun <= 0.0:
				t.ai = Ai.SEEK_EGG
				t.goal = _choose_egg(t)
		Ai.IDLE:
			t.vel = Vector3.ZERO
			t.wait -= dt
			if t.wait <= 0.0:
				t.goal = _choose_egg(t)
				t.ai = Ai.SEEK_EGG if t.goal >= 0 else Ai.IDLE
				t.wait = 1.5
		Ai.SEEK_EGG:
			if t.goal < 0 or not eggs[t.goal].state in [EggState.NEST, EggState.LOOSE] or (eggs[t.goal].lock > 0.0 and eggs[t.goal].lock_by != t.slot):
				t.goal = _choose_egg(t)
				if t.goal < 0:
					t.ai = Ai.RETURN_HOME
					return
			var e := eggs[t.goal]
			if _run(t, e.pos, rival_speed(false), dt) < 1.4:
				host_grab(t.slot, t.goal)
				t.goal = -1
				if t.egg >= 0:
					t.ai = Ai.RETURN_HOME
		Ai.RETURN_HOME:
			# down the lane first, then across to the pen
			var home := World.pen_spawn(t.slot)
			var to := home if t.pos.z > -1.0 else Vector3(clampf(home.x, -14.0, 14.0), 0, 3.0)
			if _run(t, to, rival_speed(t.egg >= 0), dt) < 1.0 and t.pos.z > 5.0:
				t.ai = Ai.IDLE
				t.wait = randf_range(DataDB.RIVAL.rest_min, DataDB.RIVAL.rest_max)


func _choose_egg(t: Thief) -> int:
	var best := -1
	var best_score := -INF
	var top := rival_biomes()
	for e in eggs:
		var biome := e.index / World.NESTS_PER_BIOME
		if biome >= top or not e.state in [EggState.NEST, EggState.LOOSE] or (e.lock > 0.0 and e.lock_by != t.slot):
			continue
		var taken := false
		for o in thieves:
			taken = taken or (o != t and o.kind == RIVAL and o.goal == e.index)
		if taken:
			continue
		var score := randf_range(0.0, 60.0) + biome * 9.0 - t.pos.distance_to(e.pos) * 0.15
		if score > best_score:
			best_score = score
			best = e.index
	return best


## Runs towards a point, stepping round anything in the way. Returns the distance left.
func _run(t: Thief, to: Vector3, pace: float, dt: float) -> float:
	var d := (to - t.pos) * Vector3(1, 0, 1)
	var dist := d.length()
	if dist < 0.1:
		t.vel = Vector3.ZERO
		return dist
	var dir := d / dist
	t.dodge = maxf(0.0, t.dodge - dt)
	if t.dodge > 0.0:
		dir = (dir * 0.25 + Vector3(-dir.z, 0, dir.x) * t.dodge_dir).normalized()
	t.vel = dir * pace
	var before := t.pos
	var r := world.slide(t.pos, (t.vel * dt).limit_length(dist) + Vector3(0, -8.0 * dt, 0), Player.HALF, Player.HEIGHT, DataDB.BIOMES.size())
	t.pos = r[0]
	if r[1] and before.distance_to(t.pos) < pace * dt * 0.6:
		if t.dodge <= 0.0:
			t.dodge_dir = -t.dodge_dir if randf() < 0.35 else t.dodge_dir
		else:
			t.dodge_dir = -t.dodge_dir
		t.dodge = randf_range(0.25, 0.5)
	t.yaw = lerp_angle(t.yaw, atan2(dir.x, dir.z), 1.0 - exp(-dt * 12.0))
	return dist


# --- LAN ---------------------------------------------------------------------

func _share_egg(e: Egg) -> void:
	_dress_egg(e)
	if net.mode == NetLan.Mode.HOST:
		net.tell_all("_s_egg", [e.index, _pack_egg(e)])
	if e.state == EggState.CARRIED and e.carrier == my_slot:
		sfx.play("grab")


func _pack_egg(e: Egg) -> Array:
	return [e.key, e.state, e.pos, e.carrier, e.lock_by, e.lock]


func eggs_to_net() -> Array:
	return eggs.map(_pack_egg)


func egg_from_net(i: int, d: Array) -> void:
	if i < 0 or i >= eggs.size() or d.size() != 6 or not DataDB.EGGS.has(d[0]) or not d[1] is int or not d[2] is Vector3 or not d[3] is int \
			or not d[4] is int or not d[5] is float or d[1] < 0 or d[1] > EggState.GONE or d[3] >= DataDB.THIEVES:
		return
	var e := eggs[i]
	for t in thieves:
		if t.egg == i:
			t.egg = -1
	e.key = d[0]
	e.state = d[1]
	e.pos = d[2]
	e.carrier = d[3] if e.state == EggState.CARRIED else -1
	e.lock_by = d[4]
	e.lock = d[5]
	if e.carrier >= 0:
		thieves[e.carrier].egg = i
		if e.carrier == my_slot:
			sfx.play("grab")
	_dress_egg(e)


## Player to host, 15 times a second.
func my_state() -> PackedFloat32Array:
	var t := thieves[my_slot]
	return PackedFloat32Array([t.pos.x, t.pos.y, t.pos.z, t.vel.x, t.vel.z, t.yaw, t.stun, float(t.training)])


func remote_state(slot: int, d: PackedFloat32Array) -> void:
	if d.size() == 8:
		_see(thieves[slot], d, 0)


func _see(t: Thief, d: PackedFloat32Array, o: int) -> void:
	for k in 8:
		if not is_finite(d[o + k]) or absf(d[o + k]) > 1000.0:
			return
	t.seen = Vector3(d[o], d[o + 1], d[o + 2])
	t.seen_vel = Vector3(d[o + 3], 0, d[o + 4])
	t.seen_yaw = d[o + 5]
	t.stun = d[o + 6] if not net.is_authority() or d[o + 6] > t.stun else t.stun
	t.training = d[o + 7] > 0.5
	t.age = 0.0


## Host to players: four thieves, then six guardians.
func snapshot() -> PackedFloat32Array:
	var d := PackedFloat32Array()
	for t in thieves:
		d.append_array([t.pos.x, t.pos.y, t.pos.z, t.vel.x, t.vel.z, t.yaw, t.stun, float(t.training)])
	for g in guardians:
		d.append_array([g.pos.x, g.pos.z, g.yaw, float(g.state), float(g.target), g.speed])
	return d


func apply_snapshot(d: PackedFloat32Array) -> void:
	if d.size() != DataDB.THIEVES * 8 + guardians.size() * 6:
		return
	for t in thieves:
		if t.kind != ME:
			_see(t, d, t.slot * 8)
	for g in guardians:
		var o := DataDB.THIEVES * 8 + g.biome * 6
		if is_finite(d[o]) and is_finite(d[o + 1]) and is_finite(d[o + 2]):
			g.seen = Vector3(d[o], 0, d[o + 1])
			g.yaw = d[o + 2]
			var was := g.state
			g.state = clampi(int(d[o + 3]), 0, 3) as Guard
			g.target = int(d[o + 4])
			g.speed = d[o + 5]
			if g.state == Guard.CHASE and was == Guard.WAKE and g.pos.distance_to(player.pos) < 60.0:
				sfx.play("wake", 1.1 - g.biome * 0.07)


## Smooths a player or rival whose position comes over the network.
func _glide(t: Thief, dt: float) -> void:
	t.age += dt
	var to := t.seen + t.seen_vel * minf(t.age, 0.2)
	t.pos = to if t.pos.distance_to(to) > 9.0 else t.pos.lerp(to, 1.0 - exp(-dt * 16.0))
	t.vel = t.seen_vel
	t.yaw = lerp_angle(t.yaw, t.seen_yaw, 1.0 - exp(-dt * 14.0))


func _follow_host(dt: float) -> void:
	for t in thieves:
		if t.kind != ME:
			t.stun = maxf(0.0, t.stun - dt)
			_glide(t, dt)
	for g in guardians:
		g.pos = g.seen if g.pos.distance_to(g.seen) > 12.0 else g.pos.lerp(g.seen, 1.0 - exp(-dt * 12.0))
	for e in eggs:
		e.lock = maxf(0.0, e.lock - dt)
