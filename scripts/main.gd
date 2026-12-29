extends Node
## Starting point: loads the save, shows the title over a live view of the map, and
## switches between menu and game.

const AUTOSAVE := 20.0
const SAVE_SOON := 2.0
const LOWEST := 0.5

var st: Dictionary
var world: World
var menus: Menus
var hud: Hud
var sfx: Sfx
var net: NetLan
var game: Game
var stats: Label

var _title_cam: Camera3D
var _title_time := 0.0
var _save_in := AUTOSAVE
var _scale := 0.7
var _slow := 0.0
var _steady := 0.0
var _raise_after := 15.0
var _stat_in := 0.0


func _ready() -> void:
	randomize()
	name = "Main" # LAN messages find each other by this path
	DataDB.setup()
	st = SaveManager.load_game()
	sfx = Sfx.new()
	add_child(sfx)
	net = NetLan.new()
	net.name = "Net"
	add_child(net)
	await Mobs.bake_icons(self)
	world = World.new()
	add_child(world)
	world.build()
	_title_cam = Camera3D.new()
	_title_cam.fov = 60.0
	add_child(_title_cam)

	var ui := CanvasLayer.new()
	add_child(ui)
	hud = Hud.new()
	hud.visible = false
	ui.add_child(hud)
	stats = Label.new()
	stats.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	stats.position.y -= 24
	stats.position.x = 12
	stats.add_theme_font_size_override("font_size", 16)
	stats.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.7))
	stats.add_theme_constant_override("outline_size", 5)
	ui.add_child(stats)
	menus = Menus.new()
	menus.st = st
	menus.net = net
	ui.add_child(menus)
	menus.load_settings(st.settings)
	menus.play_solo.connect(func() -> void: start_game())
	menus.host_lan.connect(_host)
	menus.browse_lan.connect(func() -> void:
		net.browse()
		menus.show_rooms())
	menus.join_lan.connect(func(address: String) -> void:
		net.join(address, _my_hello())
		menus.show_message("Joining...", "", "Cancel", _to_title))
	menus.cancel_lan.connect(_to_title)
	menus.resume.connect(_resume)
	menus.leave.connect(leave_game)
	menus.setting_changed.connect(_apply_settings)
	hud.open_menu.connect(_show_menu)
	net.joined.connect(start_game)
	net.failed.connect(func(reason: String) -> void: menus.show_message("Couldn't join", reason, "OK", _to_title))
	net.ended.connect(func(reason: String) -> void:
		leave_game()
		menus.show_message("LAN game over", reason + " Your pets and cash are saved on this device.", "OK", _to_title))
	net.rooms_changed.connect(func() -> void: menus.refresh_rooms())
	_apply_settings()
	_to_title()


func _to_title() -> void:
	net.stop()
	_title_cam.make_current()
	menus.show_title()


func _host() -> void:
	if not net.host(st.name):
		menus.show_message("Couldn't host", "Another game on this device is already using the port. Close it and try again.", "OK", _to_title)
		return
	start_game()


## What a new player tells the host about their pen, before they have a Game.
func _my_hello() -> Dictionary:
	var g := Game.new()
	g.st = st
	var info := g.my_info()
	g.free()
	return info


func start_game(slot := 0, roster := [], eggs := []) -> void:
	if game:
		return
	menus.close()
	game = Game.new()
	add_child(game)
	game.setup(st, world, net, sfx, slot, roster, eggs)
	net.game = game
	menus.game = game
	hud.start(game)
	_save_in = AUTOSAVE
	_apply_settings()
	if not st.seen_help:
		_show_menu("help")


func leave_game() -> void:
	if game == null:
		return
	save()
	hud.stop()
	net.stop()
	net.game = null
	menus.game = null
	game.shutdown()
	game.queue_free()
	game = null
	_to_title()


func _show_menu(which: String) -> void:
	hud.set_active(false)
	game.frozen = not net.is_on()
	match which:
		"index": menus.show_index()
		"pen": menus.show_pen()
		"trails": menus.show_trails()
		"treadmill": menus.show_treadmill()
		"help": menus.show_help()
		_: menus.show_pause()


func _resume() -> void:
	menus.close()
	game.frozen = false
	hud.set_active(true)


func save() -> void:
	st.settings = menus.settings.duplicate()
	SaveManager.save_game(st)
	if game:
		game.changed = false
	_save_in = AUTOSAVE


func _apply_settings() -> void:
	var s: Dictionary = menus.settings
	_scale = s.res / 100.0
	_slow = 0.0
	_steady = 0.0
	_raise_after = 15.0
	get_viewport().scaling_3d_scale = _scale
	sfx.enabled = s.sound
	hud.sensitivity = s.sens
	stats.visible = s.stats
	world.set_view_distance(s.view)
	_title_cam.far = s.view + 20.0
	if game:
		game.player.camera.far = s.view + 20.0
		game._touch() # the name may have changed
	save()


func _process(dt: float) -> void:
	if menus == null:
		return
	if game == null:
		_title_time += dt * 0.05
		_title_cam.position = Vector3(sin(_title_time) * 14.0, 8.0, 3.0 + cos(_title_time) * 5.0)
		_title_cam.look_at(Vector3(sin(_title_time * 0.7) * 6.0, 2.0, -26.0))
		world.follow(_title_cam.position, dt)
	elif game.changed:
		# soon after anything worth keeping, but never on every single frame
		_save_in = minf(_save_in, AUTOSAVE if game.thieves[game.my_slot].training else SAVE_SOON)
	if game:
		_save_in -= dt
		if _save_in <= 0.0:
			save()
	_stat_in -= dt
	if _stat_in <= 0.0:
		_stat_in = 0.5
		_watch_frame_rate(Engine.get_frames_per_second())


## Lowers 3D resolution when the game can't hold 60, and carefully raises it again.
func _watch_frame_rate(fps: float) -> void:
	var vp := get_viewport()
	if stats.visible:
		stats.text = "%d FPS   %d draw calls   %dk triangles   %d%% res" % [fps,
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000, roundi(vp.scaling_3d_scale * 100.0)]
	if not menus.settings.auto_res:
		return
	# the counter wobbles between 59 and 60 even when perfectly smooth
	if fps < 58.0:
		_steady = 0.0
		_slow += 0.5
		if _slow >= 1.5 and _scale > LOWEST:
			_slow = 0.0
			_scale = maxf(LOWEST, _scale - 0.05)
			_raise_after = minf(_raise_after * 2.0, 240.0)
			vp.scaling_3d_scale = _scale
	else:
		_slow = 0.0
		_steady += 0.5
		if _steady >= _raise_after and _scale < menus.settings.res / 100.0:
			_steady = 0.0
			_scale = minf(menus.settings.res / 100.0, _scale + 0.05)
			vp.scaling_3d_scale = _scale


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_WM_CLOSE_REQUEST:
			if menus:
				save()
		NOTIFICATION_WM_GO_BACK_REQUEST:
			_back()


func _back() -> void:
	if menus == null:
		return
	if game == null:
		if net.mode == NetLan.Mode.OFF:
			save()
			get_tree().quit()
		else:
			_to_title()
	elif menus.is_open():
		_resume()
	else:
		_show_menu("menu")


func _unhandled_key_input(e: InputEvent) -> void:
	if e.is_pressed() and not e.is_echo() and e is InputEventKey and e.keycode == KEY_ESCAPE and game and menus.is_open():
		_resume()
		get_viewport().set_input_as_handled()
