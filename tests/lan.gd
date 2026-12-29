extends "res://tests/playtest.gd"
## LAN check. Run one copy each with: --script res://tests/lan.gd -- host | one | two
var role := ""

func until(what: String, f: Callable, limit := 15.0) -> bool:
	var t := Time.get_ticks_msec()
	while not f.call():
		await process_frame
		OS.delay_msec(4)
		if Time.get_ticks_msec() - t > limit * 1000:
			check(what, false, "timed out"); return false
	check(what, true, "%d ms" % (Time.get_ticks_msec() - t)); return true

func check(what: String, ok: bool, extra: Variant = "") -> void:
	super("[%s] %s" % [role, what], ok, extra)

func wait(s: float) -> void:
	var t := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t < s * 1000: await process_frame; OS.delay_msec(4)

func run() -> void:
	role = OS.get_cmdline_user_args()[0]
	for f in [SaveManager.PATH, SaveManager.PATH + ".bak"]:
		if FileAccess.file_exists(f): DirAccess.remove_absolute(f)
	await boot()
	var st: Dictionary = main.st; var net: NetLan = main.net
	st.name = role.capitalize(); st.seen_help = true
	var mine := DataDB.make_pet(DataDB.EGGS.dunefox, 2.0, "Cinder"); mine["nest"] = 0; st.pets.append(mine)
	if role == "host": await be_host(st, net)
	elif role == "late":
		main.net.browse(); await wait(1.0); net.join(OS.get_cmdline_user_args()[1], main._my_hello())
		await until("joined by typed address", func(): return main.game != null)
	else: await be_guest(st, net)
	print("[%s] DONE fails=%d" % [role, fails]); quit(fails)

func be_host(st: Dictionary, net: NetLan) -> void:
	main._host()
	var g: Game = main.game; var p := g.player
	check("hosting", net.mode == NetLan.Mode.HOST and g.my_slot == 0)
	await until("two players joined", func(): return net.player_count() == 3, 25)
	check("rivals fill the last slot only", g.thieves.filter(func(t): return t.kind == Game.RIVAL).size() == 1)
	g.thieves[3].wait = 9999.0; g.thieves[3].ai = Game.Ai.IDLE; g._let_go(3, Vector3.ZERO); g.thieves[3].pos = World.pen_spawn(3)
	await wait(0.3)
	check("guest pets are shown in their own pen", g.thieves[1].info.pets.size() == 1 and g.thieves[1].pen_nodes.size() == 1 and g.thieves[2].pen_nodes.size() == 1)
	var one := 1 if g.thieves[1].name == "One" else 2
	var o := g.thieves[one]
	await until("guest carries an egg", func(): return o.egg == 0)
	await until("guest banked it", func(): return o.egg == -1 and g.eggs[0].state == Game.EggState.GONE)
	await until("guest carries a second egg", func(): return o.egg == 3, 25)
	await wait(0.3)
	p.pos = o.pos + Vector3(0, 0, 2.2); p.facing = PI; p.vel = Vector3.ZERO; await process_frame
	g.swing(); check("host bonk knocked the egg loose", o.egg == -1 and g.eggs[3].state == Game.EggState.LOOSE)
	p.pos = g.eggs[3].pos * Vector3(1, 0, 1); await process_frame; await process_frame
	g.host_grab(0, 3); check("host grabbed it", g.carrying() == g.eggs[3].key)
	p.pos = Vector3(0, 0, 5); await until("host banked it", func(): return st.eggs.size() == 1)
	await until("guest left, a rival takes over", func(): return g.thieves[one].kind == Game.RIVAL, 20)
	check("one guest still here", net.player_count() == 2)
	await until("a late player gets the free slot", func(): return net.player_count() == 3, 20)
	await wait(2.0)
	main.leave_game()
	await wait(0.6)

func be_guest(st: Dictionary, net: NetLan) -> void:
	if role == "two": await wait(1.5)
	net.browse()
	if not await until("found the room without typing", func(): return not net.rooms.is_empty(), 20): return
	print("[%s] rooms " % role, net.rooms, " beacon port ", net._beacon.get_local_port())
	net.join(net.rooms.keys()[0], main._my_hello())
	if not await until("joined", func(): return main.game != null): return
	var g: Game = main.game; var p := g.player
	await until("sees everyone", func(): return net.player_count() == 3, 20)
	check("own pen", g.my_slot in [1, 2] and p.pos.distance_to(World.pen_spawn(g.my_slot)) < 1.0, g.my_slot)
	await wait(0.3)
	check("sees the host's pen", g.thieves[0].name == "Host" and g.thieves[0].pen_nodes.size() == 1)
	if role == "two":
		await until("sees the other guest's position move", func(): return g.thieves.any(func(t): return t.kind == Game.REMOTE and t.name == "One" and t.pos.z < -10))
		await until("host leaving ends the game politely", func(): return main.game == null and main.menus.is_open(), 60)
		check("own save is intact", SaveManager.load_game().pets.size() == 1 and SaveManager.load_game().name == "Two")
		return
	await wait(1.5)
	main.hud.set_process(false); p.move = Vector2.ZERO
	p.pos = Vector3(g.eggs[0].pos.x, 0, g.eggs[0].pos.z + 1); await wait(0.4)
	g.use(); await until("guest grab confirmed", func(): return g.carrying() != "", 3)
	var key := g.carrying()
	await until("guardian comes for the guest", func(): return g.chased_by == 0, 4)
	p.pos = Vector3(-15, 0, 3); await until("guest banked into own save", func(): return st.eggs.size() == 1 and st.eggs[0].key == key, 3)
	await until("guardian back asleep", func(): return g.guardians[0].state == Game.Guard.SLEEP, 15)
	p.pos = Vector3(g.eggs[3].pos.x, 0, g.eggs[3].pos.z + 1); await wait(0.4)
	g.use(); await until("second grab", func(): return g.carrying() != "", 3)
	p.pos = Vector3(4, 0, -9)
	await until("bonked by the host", func(): return p.stun > 0.0, 4)
	check("knocked back, egg gone, pets untouched", p.vel.length() > 5.0 and st.pets.size() == 1 and st.eggs.size() == 1, p.vel)
	await until("egg loss arrives", func(): return g.carrying() == "", 1)
	await wait(1.5)
	main.leave_game()
	var saved := SaveManager.load_game()
	check("guest save holds the egg and the pet", saved.pets.size() == 1 and saved.eggs.size() == 1)
	check("sockets closed", not main.multiplayer.multiplayer_peer is ENetMultiplayerPeer and net._beacon == null)
