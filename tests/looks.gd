extends "res://tests/playtest.gd"
## Screenshots only: guardians, pens and LAN screens.
func run() -> void:
	await boot()
	main.menus.settings.res = 100; main.menus.settings.auto_res = false; main._apply_settings()
	main.st.seen_help = true; main.st.trained = 20.0; main.st.treadmill = 10; main.st.trail = "comet"; main.st.nests = 12; main.st.pets.clear()
	for i in 12: var q := DataDB.make_pet(DataDB.EGGS[DataDB.egg_keys[i * 2 + i % 2]], 0.6 + i * 0.6, DataDB.MUTATIONS.keys()[i % 6]); q["nest"] = i; main.st.pets.append(q)
	main.net.mode = NetLan.Mode.BROWSING; main.net.rooms = {"192.168.1.20": {"name": "Sunstone", "players": 2, "seen": 0.0}}; main.menus.show_rooms(); await shot("l_rooms"); main.net.mode = 0
	main.start_game(); main.hud.touch = true; var g: Game = main.game; var p := g.player
	await secs(0.4); await shot("l_spawn")
	p.pos = Vector3(-33, 0, 22.5); p.yaw = PI; p.pitch = -0.5; await secs(0.5); await shot("l_pen")
	main.hud.set_process(false)
	for b in 6:
		p.pos = Vector3(0, 0, -(b + 0.5) * 48.0 + 9.0); p.yaw = 0; p.pitch = -0.12; p.vel = Vector3.ZERO; await secs(1.2)
		g.guardians[b].body.scale = Vector3.ONE; g.guardians[b].state = Game.Guard.WAKE; g.guardians[b].wait = 99; g.guardians[b].target = 0; await secs(0.4); await shot("l_g%d" % b)
		g.guardians[b].state = Game.Guard.SLEEP
	quit()
