extends "res://tests/playtest.gd"
## CPU cost per frame with drawing off, and draw calls, with four full pens.
func wall(n: int) -> float:
	var t := Time.get_ticks_usec()
	for i in n: await process_frame
	return (Time.get_ticks_usec() - t) / 1000.0 / n

func run() -> void:
	await boot()
	main.st.seen_help = true; main.st.trained = 20.0; main.st.treadmill = 10; main.st.nests = 12; main.st.pets.clear()
	for i in 12: var q := DataDB.make_pet(DataDB.EGGS[DataDB.egg_keys[i * 2]], 3.0, "Cinder"); q["nest"] = i; main.st.pets.append(q)
	main.start_game(); main.menus.settings.auto_res = false; main.menus.settings.view = 180; main._apply_settings()
	var g: Game = main.game
	for s in [1, 2, 3]: g._become(g.thieves[s], Game.REMOTE, g.my_info()); g.thieves[s].kind = Game.RIVAL
	await secs(0.5)
	print("creatures ", g.creature_count(), " pen bodies ", g.thieves.map(func(t): return t.pen_nodes.size()))
	RenderingServer.render_loop_enabled = false
	print("cpu ms/frame, 4 full pens: ", await wall(600))
	main.hud.set_process(false)
	for v in [["title view of pens", Vector3(0, 0, 4), PI], ["lane", Vector3(0, 0, -5), 0.0], ["mid", Vector3(0, 0, -100), 0.0], ["home", Vector3(-33, 0, 14), PI]]:
		g.player.pos = v[1]; g.player.yaw = v[2]; g.player.pitch = -0.2; await secs(0.5)
		RenderingServer.render_loop_enabled = true; await frames(4)
		for h in [true, false]:
			main.hud.visible = h; await frames(3)
			print(v[0], " hud=", h, " draws ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), " tris ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
		main.hud.visible = true; await shot("b_" + v[0].left(5)); RenderingServer.render_loop_enabled = false
	print("mem MB ", OS.get_static_memory_usage() / 1048576, " vram MB ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576)
	quit()
