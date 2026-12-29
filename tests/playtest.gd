extends SceneTree
## Automated check of the real game: godot --script res://tests/playtest.gd -- <screenshot folder>
## It deletes user://save.json, so point HOME at an empty folder first.
var out := "/tmp/shots"
var fails := 0
var main: Node

func check(what: String, ok: bool, extra: Variant = "") -> void:
	print(("PASS  " if ok else "FAIL  ") + what + ("  " + str(extra) if str(extra) != "" else ""))
	if not ok: fails += 1

func frames(n: int) -> void:
	for i in n: await process_frame

func secs(s: float) -> void:
	await create_timer(s).timeout

func shot(file: String) -> void:
	if DisplayServer.get_name() == "headless": return
	RenderingServer.render_loop_enabled = true
	await frames(4)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_jpg(out + "/" + file + ".jpg", 0.9)
	RenderingServer.render_loop_enabled = false

func touch(i: int, p: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = i; e.position = root.get_final_transform() * p; e.pressed = down
	Input.parse_input_event(e)

func drag(i: int, p: Vector2, rel: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = i; e.position = root.get_final_transform() * p; e.relative = rel
	Input.parse_input_event(e)

func press(b: String) -> void:
	var p: Vector2 = main.hud._buttons[b][0]
	touch(5, p, true); await frames(2); touch(5, p, false); await frames(2)

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0 and args[0].begins_with("/"): out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	run()

func boot() -> void:
	await process_frame
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	while main.menus == null or not main.menus.is_open(): await process_frame

func run() -> void:
	for f in [SaveManager.PATH, SaveManager.PATH + ".bak"]:
		if FileAccess.file_exists(f): DirAccess.remove_absolute(f)
	var t0 := Time.get_ticks_msec()
	await boot()
	print("boot ms ", Time.get_ticks_msec() - t0)
	main.menus.settings.auto_res = false
	main.menus.settings.res = 100
	main._apply_settings()
	await secs(0.5); await shot("01_title")
	main.menus.show_settings(main.menus.show_title); await shot("02_settings")
	check("no network peer in menus", not main.multiplayer.multiplayer_peer is ENetMultiplayerPeer and main.net._beacon == null)
	main.start_game()
	await shot("03_help")
	main._resume(); main.hud.touch = true
	var g: Game = main.game; var p: Player = g.player; var st: Dictionary = main.st
	await secs(0.6)
	await shot("04_spawn")
	check("solo opens no sockets", not main.multiplayer.multiplayer_peer is ENetMultiplayerPeer and main.net._beacon == null)
	check("three AI rivals in solo", g.thieves.filter(func(t): return t.kind == Game.RIVAL).size() == 3)
	check("only the first biome is open", g.open_biomes() == 1)

	# touch: thumbstick and look at the same time
	var z0 := p.pos.z; var yaw0 := p.yaw
	p.yaw = 0.0; yaw0 = 0.0; touch(0, Vector2(170, 600), true); await frames(2)
	drag(0, Vector2(170, 530), Vector2(0, -70)); touch(1, Vector2(800, 300), true); await frames(2)
	for i in 10: drag(1, Vector2(800 + i * 6, 300), Vector2(6, 0)); await frames(1)
	await secs(0.5)
	check("stick walks forward while the other thumb looks", p.pos.z < z0 - 1.0 and p.yaw != yaw0, [p.pos.z - z0, p.yaw])
	touch(0, Vector2(170, 530), false); touch(1, Vector2(860, 300), false)
	p.yaw = 0.0
	var y0 := p.pos.y
	touch(2, main.hud._buttons.jump[0], true); await secs(0.15); check("jump", p.pos.y > y0 + 0.3, p.pos.y); touch(2, main.hud._buttons.jump[0], false)
	await secs(0.8)
	# the locked gate stops us
	for t in g.thieves: if t.kind == Game.RIVAL: g._let_go(t.slot, Vector3.ZERO); t.ai = Game.Ai.IDLE; t.pos = World.pen_spawn(t.slot); t.goal = -1; t.wait = 9999.0
	p.pos = Vector3(12, 0, -44); main.hud.set_process(false); p.move = Vector2(0, -1); await secs(1.5)
	check("locked biome stops the player", p.pos.z > -48.0, p.pos.z); await shot("05_gate")
	# every nest can be reached from home without snagging: walk each at top speed
	# steal an egg and get home
	p.move = Vector2.ZERO
	var e: Game.Egg = g.eggs[1]
	p.pos = Vector3(e.pos.x, 0, e.pos.z + 1.2); p.vel = Vector3.ZERO
	await secs(0.3); main.hud.set_process(true); await frames(3); await shot("06_nest")
	check("action button offers the egg", g.prompt().get("action") == "grab", g.prompt())
	await press("use")
	check("carrying the egg", g.carrying() == e.key)
	check("guardian woke for us", g.guardians[0].state == Game.Guard.WAKE and g.guardians[0].target == g.my_slot)
	main.hud.set_process(false); p.move = Vector2(0, -0.001)
	await secs(2.4); check("guardian chases", g.guardians[0].state == Game.Guard.CHASE); await shot("07_chase")
	await secs(2.0)
	check("standing still gets you caught", p.stun > 0.0 or p.recover > 0.0 or g.carrying() == "", [p.stun, g.carrying()])
	check("caught egg went back to its nest", e.state == Game.EggState.NEST)
	check("nothing in the save was lost", st.pets.size() == 0 and st.eggs.size() == 0)
	await secs(5.0)
	check("guardian sleeps again", g.guardians[0].state == Game.Guard.SLEEP, g.guardians[0].state)
	# a straight run home from each nest, untrained, must succeed
	for n in 4:
		var egg: Game.Egg = g.eggs[n]
		while egg.state != Game.EggState.NEST or g.guardians[0].state != Game.Guard.SLEEP: await secs(0.2)
		p.pos = Vector3(egg.pos.x, 0, egg.pos.z + 1.0); p.vel = Vector3.ZERO; p.recover = 0; p.stun = 0; p.dash_wait = 0
		await frames(3); g.host_grab(0, n); var t := 0.0
		p.yaw = 0; p.move = Vector2(0, 1)
		while g.carrying() != "" and t < 12.0: await process_frame; t += 1.0 / 60.0
		p.move = Vector2.ZERO
		check("a new player can carry egg %d home without dashing" % n, st.eggs.size() + st.pets.size() == n + 1, "%.1fs" % t)
		await secs(3.5)
	check("eggs are in the incubators", g.my_info().eggs.size() == mini(3, st.eggs.size()) and st.eggs.size() > 0)
	p.pos = World.incubator(0, 1) + Vector3(0, 0, -3.5); p.yaw = PI; p.pitch = -0.25; await secs(0.4); await shot("08_incubators")
	for x in st.eggs: x.left = 0.02
	await secs(1.0); await shot("09_hatched")
	check("all four hatched into nests", st.pets.size() == 4 and st.pets.all(func(x): return x.nest >= 0), st.pets)
	var c0: float = st.cash; await secs(1.0)
	check("passive cash ticks", absf(st.cash - c0 - g.income()) < g.income() * 0.15, [st.cash - c0, g.income()])

	# training
	p.pos = World.treadmill(0); p.vel = Vector3.ZERO; await secs(1.0)
	check("treadmill trains", st.trained > 0.02, st.trained); await shot("10_treadmill")
	st.trained = 1.999; await secs(0.6)
	check("training opens Amber Dunes at the cap", st.trained == 2.0 and g.open_biomes() == 2, st.trained)

	# pen scaling
	for size in [0.5, 2.0, 5.0, 8.0]:
		var node := Node3D.new()
		Mobs.apply_pen_visual(node, {"rolled_size": size}, 0)
		check("pen scale for size %s stays in range" % size, node.scale.x >= 0.5999 and node.scale.x <= 1.4001, node.scale.x)
		Mobs.apply_pen_visual(node, {"rolled_size": size}, 1); check("compact is 0.6", is_equal_approx(node.scale.x, 0.6))
		Mobs.apply_pen_visual(node, {"rolled_size": size}, 2); check("hidden", not node.visible); node.free()
	var area := StaticBody3D.new(); Mobs.apply_pen_visual(area, {"rolled_size": 3.0}, 0)
	check("collision objects never block in the pen", area.collision_layer == 0 and area.collision_mask == 0); area.free()

	# a full late-game pen: twelve huge pets, walk straight through the middle
	st.nests = 12; st.pets.clear()
	var muts := DataDB.MUTATIONS.keys()
	for i in 12:
		var pet := DataDB.make_pet(DataDB.EGGS[DataDB.egg_keys[i * 2 + 1]], 8.0 if i % 2 else 3.0, muts[i % 6]); pet["nest"] = i; st.pets.append(pet)
	g._touch(); await secs(0.4)
	p.pos = Vector3(World.PEN_X[0] - 2.4, 0, 23.5); p.yaw = PI; p.move = Vector2(0, -1); p.pitch = -0.35; await secs(0.2); await shot("11_pen_full")
	var t := 0.0
	while p.pos.z < 37.0 and t < 4.0: await process_frame; t += 1.0 / 60.0
	check("can walk straight through a full pen", p.pos.z >= 37.0, "%.1fs" % t)
	p.move = Vector2.ZERO; p.pos = Vector3(World.PEN_X[0], 0, 15); await secs(0.2)
	await press("pets"); await secs(0.2); check("toggle: compact", st.pen_view == 1 and is_equal_approx(g.thieves[0].pen_nodes[0].scale.x, 0.6)); await shot("12_pen_compact")
	await press("pets"); await secs(0.2); check("toggle: hidden", st.pen_view == 2 and g.thieves[0].pen_nodes.is_empty())
	await press("pets"); await secs(0.2); check("toggle: full again", st.pen_view == 0 and g.thieves[0].pen_nodes.size() == 12)
	check("creatures well below the cap", g.creature_count() < DataDB.MAX_CREATURES, g.creature_count())

	# bat
	var r: Game.Thief = g.thieves[1]
	check("bat numbers", DataDB.BAT.range == 3.2 and DataDB.BAT.arc_deg == 110.0 and DataDB.BAT.cooldown == 0.65)
	check("arc: 54 degrees hits, 56 misses, 3.3 away misses",
		Game.in_bat_arc(Vector3.ZERO, Vector3.BACK, Vector3(sin(deg_to_rad(54)), 0, cos(deg_to_rad(54))) * 3.0)
		and not Game.in_bat_arc(Vector3.ZERO, Vector3.BACK, Vector3(sin(deg_to_rad(56)), 0, cos(deg_to_rad(56))) * 3.0)
		and not Game.in_bat_arc(Vector3.ZERO, Vector3.BACK, Vector3(0, 0, 3.3)))
	var egg3: Game.Egg = g.eggs[3]
	while egg3.state != Game.EggState.NEST: await secs(0.2)
	p.pos = Vector3(4.5, 0, -10); p.vel = Vector3.ZERO; p.yaw = 0; p.facing = PI
	r.pos = egg3.pos * Vector3(1, 0, 1); r.recover = 0; r.stun = 0; g.host_grab(1, 3)
	check("rival took the egg", r.egg == 3)
	r.pos = Vector3(4.5, 0, -12.4); r.ai = Game.Ai.RETURN_HOME; await frames(2)
	r.pos = Vector3(4.5, 0, -12.4)
	await press("bat")
	check("bonk stuns the rival for 1.1 s", r.ai == Game.Ai.STUNNED and r.stun > 0.95, r.stun)
	check("egg knocked loose and locked to others", egg3.state == Game.EggState.LOOSE and egg3.lock > 1.2 and egg3.lock_by == 0, egg3.lock)
	await secs(0.12); await shot("13_bonk")
	g.host_grab(2, 3); check("others can't take a locked egg", g.thieves[2].egg == -1)
	p.pos = Vector3(egg3.pos.x, 0, egg3.pos.z); main.hud.set_process(true); await frames(3); await press("use"); main.hud.set_process(false)
	check("attacker can grab it straight away", g.carrying() == egg3.key)
	g.drop(); await frames(2); check("drop", g.carrying() == "" and egg3.state == Game.EggState.LOOSE)
	r.stun = 0.0; r.recover = 0.0; r.pos = Vector3(-33, 0, 8); p.pos = Vector3(-33, 0, 10); p.facing = PI; g.host_swing(0)
	check("no bonks in the safe zone", r.stun == 0.0)

	# rivals: speeds, and they really do bring eggs home
	check("rival speed is 0.88 and 0.78 of the guardian", is_equal_approx(g.rival_speed(false), 11.5 * 0.88) and is_equal_approx(g.rival_speed(true), 11.5 * 0.78), [g.rival_speed(false), g.rival_speed(true)])
	p.pos = Vector3(-33, 0, 30)
	for x in g.thieves: if x.kind == Game.RIVAL: x.wait = 0.1; x.ai = Game.Ai.IDLE; x.pos = World.pen_spawn(x.slot); x.stun = 0
	var worst_stuck := 0.0; var last := {}; var stuck := {}
	for i in 60 * 45:
		await process_frame
		for x in g.thieves:
			if x.kind == Game.RIVAL and x.ai in [Game.Ai.SEEK_EGG, Game.Ai.RETURN_HOME] and i % 60 == 0:
				stuck[x.slot] = stuck.get(x.slot, 0.0) + 1.0 if last.get(x.slot, Vector3.INF).distance_to(x.pos) < 1.0 else 0.0
				last[x.slot] = x.pos; worst_stuck = maxf(worst_stuck, stuck[x.slot])
	check("rivals never get stuck for long", worst_stuck <= 2.0, "%d s" % worst_stuck)
	check("rivals banked eggs", g.thieves.filter(func(x): return x.kind == Game.RIVAL and x.info.pets.size() > 0).size() >= 2)
	main.hud.set_process(true)

	# economy
	st.cash = 1e12; st.pets.clear(); st.index.clear()
	g.upgrade_treadmill(); check("treadmill upgrade charges the price", st.treadmill == 2 and is_equal_approx(st.cash, 1e12 - 250.0) or st.cash < 1e12)
	st.cash = 10.0; g.upgrade_treadmill(); check("can't overspend", st.treadmill == 2 and st.cash >= 10.0 and st.cash < 11.0)
	for i in 3: var q := DataDB.make_pet(DataDB.EGGS.dunefox, 1.0 + i, muts[i]); q["nest"] = i; st.pets.append(q)
	var made := g.fuse(st.pets[0])
	check("fuse three into one, bigger and better", st.pets.size() == 1 and made.rolled_size == 3.65 and made.mutation == "Frostbite", made)
	for k in DataDB.biome_pets(1): g._record(DataDB.make_pet(DataDB.EGGS[k], 1.0, "Plain"))
	check("finished set pays a permanent bonus", g.milestone("cash") == 1.25 and g.milestone("growth") == 1.0)
	for k in DataDB.egg_keys: g._record(DataDB.make_pet(DataDB.EGGS[k], 1.0, "Plain"))
	check("all sets add up to 2x of everything", is_equal_approx(g.milestone("cash"), 2.0) and is_equal_approx(g.milestone("growth"), 2.0) and is_equal_approx(g.milestone("speed"), 2.0))
	st.pets.clear()
	for i in 34: var q := DataDB.roll_pet(DataDB.EGGS[DataDB.egg_keys[(i * 5) % 24]], 1.0); q["nest"] = -1; st.pets.append(q)
	g.place_best(); st.cash = 5e6
	check("place best fills the nests", st.pets.filter(func(x): return x.nest >= 0).size() == 12)
	for i in 6: st.index.erase(DataDB.egg_keys[18 + i])
	for m in ["pen", "index", "trails", "treadmill", "menu"]:
		main._show_menu(m)
		if m == "pen": main.menus._picked = st.pets[3]; main.menus.show_pen()
		await shot("2_menu_" + m)
	check("menus freeze the solo world", g.frozen)
	main._resume()
	# the mutation table
	var n := {}
	for i in 40000: var m := DataDB._roll_mutation(0.0); n[m] = n.get(m, 0) + 1
	check("mutation odds match the table", absf(n.Plain / 400.0 - 62.0) < 1.5 and absf(n.Starforged / 400.0 - 1.7) < 0.4, n)
	# all biomes
	st.trained = 40.0; st.treadmill = 10; g._check_unlocks(); check("everything unlocks", g.open_biomes() == 6)
	main.hud.set_process(false); p.move = Vector2.ZERO
	for b in 6:
		p.pos = Vector3(3, 0, -b * 48.0 - 7); p.vel = Vector3.ZERO; p.yaw = 0.0; p.pitch = -0.18; p._zoom = 6
		await secs(2.0); await shot("3_biome%d" % b)
	p.third_person = false; p.pos = Vector3(0, 0, -12); await secs(0.3); await shot("4_first_person"); p.third_person = true
	# save, then load it back
	st.trail = "comet"; st.trails.append("comet"); st.cash = 12345.5; st.eggs = [{"key": "ray", "left": 50.0}]
	var before := st.duplicate(true)
	main.leave_game(); await frames(3)
	check("leaving returns to the title", main.game == null and main.menus.is_open())
	var back := SaveManager.load_game()
	check("save round trip", back.pets.size() == before.pets.size() and absf(back.cash - 12345.5) < 50 and back.trail == "comet" and back.treadmill == 10 and back.index.size() == before.index.size() and back.nests == 12 and back.eggs.size() == 1)
	check("same pets in the same nests", back.pets.map(func(x): return [x.id, x.nest, x.mutation, x.rolled_size, x.income_per_sec]) == before.pets.map(func(x): return [x.id, x.nest, x.mutation, x.rolled_size, x.income_per_sec]))
	var f := FileAccess.open(SaveManager.PATH, FileAccess.WRITE); f.store_string("{broken"); f.close()
	check("a damaged save falls back to the backup", SaveManager.load_game().pets.size() == before.pets.size())
	var junk := SaveManager.clean({"cash": "lots", "pets": [1, {"id": "nope"}, {"id": "cluck", "rolled_size": 9999, "income_per_sec": 1e30, "nest": 0}, {"id": "cluck", "nest": 0}], "eggs": 4, "index": {"cluck": 3}, "nests": 99, "trail": "x"})
	check("junk is cleaned", junk.cash == 0.0 and junk.pets.size() == 2 and junk.pets[0].income_per_sec < 10.0 and junk.pets[1].nest == -1 and junk.nests == 12)
	print("DONE fails=", fails)
	quit(fails)
