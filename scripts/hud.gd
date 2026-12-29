class_name Hud
extends Control
## On-screen controls and readouts. Handles several fingers at once by itself, because
## normal buttons only react to the first finger. Also takes keyboard and mouse on PC.

const TAP_MOVE := 10.0
const STICK := 78.0
const INK := Color(1, 1, 1, 0.95)
const PANEL := Color(0.09, 0.12, 0.2, 0.55)
const LIT := Color(0.18, 0.62, 0.98, 0.9)
const MOUSE := 100 ## pretend finger number for a desktop mouse
const KEYS := {"bat": "Click", "use": "E", "jump": "Space", "dash": "Shift", "drop": "Q", "camera": "V", "pets": "Z", "index": "I", "pen": "P", "menu": "Esc"}

signal open_menu(which: String)

var game: Game
var sensitivity := 1.0
var active := false
var touch := true ## show the thumbstick; off when playing with a mouse

var _buttons := {} ## name -> [centre, radius]
var _fingers := {} ## index -> {role, start, moved}
var _stick_base := Vector2(170, 590)
var _stick_knob := Vector2.ZERO
var _notes: Array[Dictionary] = []
var _prompt := {}
var _card := {} ## the pet that just hatched
var _card_left := 0.0
var _shown_state := []
var _styles := {}


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	touch = DisplayServer.is_touchscreen_available()
	resized.connect(_layout)
	_layout()


func start(g: Game) -> void:
	game = g
	_notes.clear()
	_card_left = 0.0
	game.message.connect(toast)
	game.hatched.connect(_show_card)
	game.wants_menu.connect(func(which: String) -> void: open_menu.emit(which))
	set_active(true)


func stop() -> void:
	set_active(false)
	game = null


func set_active(on: bool) -> void:
	active = on
	visible = on
	_fingers.clear()
	_stick_knob = Vector2.ZERO
	if game:
		game.player.move = Vector2.ZERO
		game.player.jump_held = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on and not touch else Input.MOUSE_MODE_VISIBLE
	queue_redraw()


func toast(text: String) -> void:
	for n in _notes:
		if n.text == text:
			n.left = 3.0
			return
	_notes.append({"text": text, "left": 3.0})
	if _notes.size() > 3:
		_notes.pop_front()
	queue_redraw()


func _show_card(pet: Dictionary, is_new: bool) -> void:
	_card = {"pet": pet, "new": is_new}
	_card_left = 3.2
	queue_redraw()


func _layout() -> void:
	var w := size.x
	var h := size.y
	_buttons = {
		"bat": [Vector2(w - 104, h - 112), 66.0],
		"jump": [Vector2(w - 238, h - 78), 50.0],
		"use": [Vector2(w - 230, h - 200), 56.0],
		"dash": [Vector2(w - 88, h - 246), 46.0],
		"drop": [Vector2(w - 348, h - 74), 38.0],
		"camera": [Vector2(w - 58, 56), 34.0],
		"pets": [Vector2(w - 138, 56), 34.0],
		"index": [Vector2(w - 218, 56), 34.0],
		"pen": [Vector2(w - 298, 56), 34.0],
		"menu": [Vector2(56, 56), 34.0]}
	_stick_base = Vector2(170, h - 170)
	queue_redraw()


# --- input -------------------------------------------------------------------

func _input(e: InputEvent) -> void:
	if not active:
		return
	if e is InputEventScreenTouch:
		if not touch:
			touch = true
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		if e.pressed:
			_press(e.index, e.position)
		else:
			_release(e.index)
		get_viewport().set_input_as_handled()
	elif e is InputEventScreenDrag:
		_drag(e.index, e.position, e.relative)
		get_viewport().set_input_as_handled()
	elif e.device != InputEvent.DEVICE_ID_EMULATION and (e is InputEventMouse or e is InputEventKey):
		_desktop(e)


func _shown(b: String) -> bool:
	match b:
		"use": return not _prompt.is_empty()
		"drop": return game.carrying() != ""
	return true


func _press(i: int, p: Vector2) -> void:
	for b: String in _buttons:
		if _shown(b) and p.distance_to(_buttons[b][0]) <= _buttons[b][1] + 8.0:
			# dragging off a button keeps turning the camera, so one thumb can do both
			_fingers[i] = {"role": b, "start": p, "moved": true}
			_button(b)
			queue_redraw()
			return
	var stick := p.x < size.x * 0.4 and p.y > size.y * 0.3
	for f: Dictionary in _fingers.values():
		stick = stick and f.role != "stick"
	_fingers[i] = {"role": "stick" if stick else "look", "start": p, "moved": false}
	if stick:
		_stick_base = p.clamp(Vector2(STICK + 20, 0), size - Vector2(0, STICK + 20))
		queue_redraw()


func _drag(i: int, p: Vector2, rel: Vector2) -> void:
	var f: Dictionary = _fingers.get(i, {})
	if f.is_empty():
		return
	if p.distance_to(f.start) > TAP_MOVE:
		f.moved = true
	if f.role == "stick":
		_stick_knob = (p - _stick_base).limit_length(STICK)
		queue_redraw()
	elif f.moved:
		game.player.look(rel * 0.0052 * sensitivity)


func _release(i: int) -> void:
	var f: Dictionary = _fingers.get(i, {})
	_fingers.erase(i)
	if f.get("role", "") == "stick":
		_stick_knob = Vector2.ZERO
		_stick_base = Vector2(170, size.y - 170)
	queue_redraw()


func _button(b: String) -> void:
	match b:
		"bat": game.swing()
		"use": game.use()
		"dash": game.dash()
		"drop": game.drop()
		"camera": game.player.third_person = not game.player.third_person
		"pets": game.set_pen_view(int(game.st.pen_view) + 1)
		"index", "pen", "menu":
			game.sfx.play("tap")
			open_menu.emit(b)


func _desktop(e: InputEvent) -> void:
	var captured := Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if e is InputEventMouseMotion:
		if captured:
			game.player.look(e.relative * 0.0026 * sensitivity)
		elif _fingers.has(MOUSE):
			_drag(MOUSE, e.position, e.relative)
	elif e is InputEventMouseButton:
		if e.button_index == MOUSE_BUTTON_LEFT:
			if captured:
				if e.pressed:
					game.swing()
			elif not e.pressed:
				_release(MOUSE)
			elif touch:
				_press(MOUSE, e.position)
			else:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		elif e.button_index == MOUSE_BUTTON_RIGHT and e.pressed and not captured:
			touch = false
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif e is InputEventKey and e.pressed and not e.echo:
		match e.physical_keycode:
			KEY_E: game.use()
			KEY_F: game.swing()
			KEY_Q: game.drop()
			KEY_SHIFT: game.dash()
			KEY_V: _button("camera")
			KEY_Z: _button("pets")
			KEY_I, KEY_TAB: _button("index")
			KEY_P: _button("pen")
			KEY_ESCAPE: _button("menu")


func _process(dt: float) -> void:
	if not active or game == null:
		return
	var move := _stick_knob / STICK
	move = Vector2.ZERO if move.length() < 0.12 else move
	var jump := false
	for f: Dictionary in _fingers.values():
		jump = jump or f.role == "jump"
	var keys := Vector2(float(_key(KEY_D) or _key(KEY_RIGHT)) - float(_key(KEY_A) or _key(KEY_LEFT)),
		float(_key(KEY_S) or _key(KEY_DOWN)) - float(_key(KEY_W) or _key(KEY_UP)))
	game.player.move = (move + keys).limit_length(1.0)
	game.player.jump_held = jump or _key(KEY_SPACE)
	_prompt = game.prompt()
	_card_left = maxf(0.0, _card_left - dt)
	for n in _notes.duplicate():
		n.left -= dt
		if n.left <= 0.0:
			_notes.erase(n)
	# drawing again costs time, so only do it when something on screen is different
	var now := [DataDB.money(game.st.cash), snappedf(game.speed(), 0.1), game.carrying(), _prompt.get("text", ""), game.chased_by, _notes.size(),
		_card_left > 0.0, ceili(game.player.dash_wait), game.player.stun > 0.0, game.net.player_count(), game.net.mode, game.st.eggs.size(), game.st.pen_view,
		game.thieves[game.my_slot].training, game.income()]
	if now != _shown_state:
		_shown_state = now
		queue_redraw()


static func _key(k: Key) -> bool:
	return Input.is_physical_key_pressed(k)


# --- drawing (only when something changes) -----------------------------------

func _draw() -> void:
	if not active or game == null:
		return
	if touch:
		draw_circle(_stick_base, STICK, Color(PANEL, 0.35), true, -1, true)
		draw_circle(_stick_base, STICK, Color(1, 1, 1, 0.35), false, 3.0, true)
		draw_circle(_stick_base + _stick_knob, 34.0, Color(1, 1, 1, 0.6), true, -1, true)
	if not game.player.third_person:
		draw_circle(size * 0.5, 3.5, INK, true, -1, true)
	_draw_buttons()
	_draw_status()
	_draw_notes()
	if _card_left > 0.0:
		_draw_card()


func _draw_buttons() -> void:
	var down := {}
	for f: Dictionary in _fingers.values():
		down[f.role] = true
	for b: String in _buttons:
		if not _shown(b):
			continue
		var p: Vector2 = _buttons[b][0]
		var r: float = _buttons[b][1]
		var fill := LIT if down.has(b) else PANEL
		if b == "use":
			fill = Color(0.16, 0.66, 0.36, 0.95)
		draw_circle(p, r, fill, true, -1, true)
		draw_circle(p, r, Color(1, 1, 1, 0.45), false, 2.5, true)
		if b == "dash" and game.player.dash_wait > 0.0:
			_text(str(ceili(game.player.dash_wait)), p + Vector2(0, 10), 28, Color(1, 1, 1, 0.7), 0)
		else:
			_glyph(b, p, r * 0.5)
		if not touch:
			_text(KEYS[b], p + Vector2(0, r + 20), 17, INK, 0)


func _draw_status() -> void:
	# cash and speed, top left
	_pill(Rect2(106, 22, 268, 94), PANEL, 18)
	_text(DataDB.money(game.st.cash), Vector2(124, 62), 36, Color("ffe08a"), -1)
	_text("+%s/s" % DataDB.money(game.income()), Vector2(124, 98), 21, Color("9ff0b0"), -1)
	_text("Speed %.1f" % game.speed(), Vector2(356, 98), 21, Color("9fd0ff"), 1)
	if not game.st.eggs.is_empty():
		_pill(Rect2(106, 122, 268, 36), PANEL, 14)
		var hatching := mini(game.st.eggs.size(), DataDB.INCUBATORS)
		var waiting: int = game.st.eggs.size() - hatching
		_text("%d hatching%s" % [hatching, ", %d waiting" % waiting if waiting else ""], Vector2(124, 147), 20, INK, -1)
	if game.net.is_on():
		_pill(Rect2(106, 164, 268, 36), Color(0.12, 0.45, 0.4, 0.75), 14)
		_text("LAN %s, %d of %d players" % ["host" if game.net.mode == NetLan.Mode.HOST else "game", game.net.player_count(), NetLan.MAX_PLAYERS], Vector2(124, 189), 19, INK, -1)
	# carried egg and danger, top centre
	var c := size.x * 0.5
	var key := game.carrying()
	if key != "":
		var def: Dictionary = DataDB.PETS[key]
		_pill(Rect2(c - 170, 18, 340, 84), PANEL, 20)
		if Mobs.icons.has("egg:" + key):
			draw_texture_rect(Mobs.icons["egg:" + key], Rect2(c - 164, 22, 76, 76), false)
		_text(def.name + " egg", Vector2(c - 84, 54), 24, INK, -1)
		var to_line := maxf(0.0, -game.player.pos.z)
		_text("%s, get it home" % def.rarity if to_line > 0.0 else "Safe!", Vector2(c - 84, 84), 20, Color(DataDB.RARITIES[def.rarity].color), -1)
	if game.chased_by >= 0:
		_pill(Rect2(c - 170, 108, 340, 44), Color(0.82, 0.2, 0.16, 0.9), 18)
		_text("%s is after you!" % DataDB.BIOMES[game.chased_by].guardian_name, Vector2(c, 138), 23, INK, 0)
	elif game.thieves[game.my_slot].training:
		_pill(Rect2(c - 170, 108, 340, 44), PANEL, 18)
		_text("Training: %.1f of %.0f" % [game.st.trained, DataDB.treadmill_cap(game.st.treadmill)], Vector2(c, 138), 23, Color("9fd0ff"), 0)
	if not _prompt.is_empty():
		var p: Vector2 = _buttons["use"][0]
		var w := _width(_prompt.text, 24) + 36
		var box := Rect2(p.x - 74 - w, p.y - 24, w, 48)
		_pill(box, Color(PANEL, 0.8), 18)
		_text(_prompt.text, Vector2(box.get_center().x, p.y + 9), 24, Color(_prompt.get("color", "ffffff")), 0)


func _draw_notes() -> void:
	var y := size.y - 62.0
	for i in range(_notes.size() - 1, -1, -1):
		var w := _width(_notes[i].text, 24)
		var c := size.x * 0.44
		_pill(Rect2(c - w * 0.5 - 20, y, w + 40, 42), Color(PANEL, 0.8), 20)
		_text(_notes[i].text, Vector2(c, y + 30), 24, INK, 0)
		y -= 50.0


func _draw_card() -> void:
	var pet: Dictionary = _card.pet
	var c := Vector2(size.x * 0.5, 270)
	var tint := Color(DataDB.MUTATIONS[pet.mutation].tint)
	_pill(Rect2(c.x - 215, c.y - 82, 430, 164), Color(0.09, 0.12, 0.2, 0.88), 26)
	if Mobs.icons.has(pet.id):
		draw_texture_rect(Mobs.icons[pet.id], Rect2(c.x - 205, c.y - 74, 148, 148), false, tint.lerp(Color.WHITE, 0.45))
	_text("New in your Index!" if _card.new else "Hatched!", Vector2(c.x - 46, c.y - 44), 21, Color("ffe08a"), -1)
	_text(DataDB.PETS[pet.id].name, Vector2(c.x - 46, c.y - 10), 30, INK, -1)
	_text("%s  %.2fx" % [pet.mutation, pet.rolled_size], Vector2(c.x - 46, c.y + 24), 23, tint, -1)
	_text("%s/s%s" % [DataDB.money(pet.income_per_sec), "" if pet.nest >= 0 else ", in storage"], Vector2(c.x - 46, c.y + 56), 23, Color("9ff0b0"), -1)


func _width(text: String, font_size: int) -> float:
	return get_theme_default_font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x


## align: -1 left, 0 centre, 1 right. `at` is on the baseline.
func _text(text: String, at: Vector2, font_size: int, color: Color, align: int) -> void:
	var x := at.x - (0.0 if align < 0 else _width(text, font_size) * (0.5 if align == 0 else 1.0))
	var font := get_theme_default_font()
	draw_string_outline(font, Vector2(x, at.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 4, Color(0, 0, 0, 0.35))
	draw_string(font, Vector2(x, at.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


func _pill(r: Rect2, col: Color, radius: int) -> void:
	var key := [col, radius]
	if not _styles.has(key):
		var s := StyleBoxFlat.new()
		s.bg_color = col
		s.set_corner_radius_all(radius)
		_styles[key] = s
	draw_style_box(_styles[key], r)


func _glyph(b: String, p: Vector2, s: float) -> void:
	var w := maxf(4.0, s * 0.18)
	match b:
		"jump":
			draw_polyline([p + Vector2(-s * 0.7, s * 0.1), p + Vector2(0, -s * 0.65), p + Vector2(s * 0.7, s * 0.1)], INK, w, true)
			draw_line(p + Vector2(0, -s * 0.6), p + Vector2(0, s * 0.75), INK, w, true)
		"bat":
			draw_line(p + Vector2(-s * 0.75, s * 0.75), p + Vector2(-s * 0.1, s * 0.1), Color("7a86a8"), w * 1.1, true)
			draw_line(p + Vector2(-s * 0.15, s * 0.15), p + Vector2(s * 0.6, -s * 0.6), Color("e0ae70"), w * 2.4, true)
			draw_circle(p + Vector2(s * 0.62, -s * 0.62), w * 1.2, Color("e0ae70"), true, -1, true)
		"use":
			_pill(Rect2(p + Vector2(-s * 0.62, -s * 0.05), Vector2(s * 1.24, s * 0.8)), INK, 9)
			for i in 4:
				draw_line(p + Vector2(-s * 0.48 + i * s * 0.32, s * 0.2), p + Vector2(-s * 0.48 + i * s * 0.32, -s * (0.55 if i in [0, 3] else 0.75)), INK, w * 1.1, true)
		"dash":
			for x in [-0.55, 0.15]:
				draw_polyline([p + Vector2(x * s, -s * 0.6), p + Vector2((x + 0.55) * s, 0), p + Vector2(x * s, s * 0.6)], INK, w, true)
		"drop":
			draw_line(p + Vector2(0, -s * 0.8), p + Vector2(0, s * 0.2), INK, w, true)
			draw_polyline([p + Vector2(-s * 0.45, -s * 0.2), p + Vector2(0, s * 0.3), p + Vector2(s * 0.45, -s * 0.2)], INK, w, true)
			draw_line(p + Vector2(-s * 0.7, s * 0.75), p + Vector2(s * 0.7, s * 0.75), INK, w, true)
		"camera":
			draw_circle(p + Vector2(0, -s * 0.4), s * 0.38, INK, true, -1, true)
			_pill(Rect2(p + Vector2(-s * 0.65, s * 0.1), Vector2(s * 1.3, s * 0.75)), INK, 7)
		"pets":
			# paw: full, small or crossed out, matching the pen view
			var k: float = [1.0, 0.62, 1.0][game.st.pen_view]
			var col := INK if game.st.pen_view != 2 else Color(1, 1, 1, 0.4)
			draw_circle(p + Vector2(0, s * 0.35) * k, s * 0.42 * k, col, true, -1, true)
			for o: Vector2 in [Vector2(-0.62, -0.05), Vector2(-0.24, -0.5), Vector2(0.24, -0.5), Vector2(0.62, -0.05)]:
				draw_circle(p + o * s * k, s * 0.2 * k, col, true, -1, true)
			if game.st.pen_view == 2:
				draw_line(p + Vector2(-s, -s) * 0.8, p + Vector2(s, s) * 0.8, Color("ff7a6b"), w, true)
		"index":
			_pill(Rect2(p + Vector2(-s * 0.9, -s * 0.65), Vector2(s * 0.84, s * 1.3)), INK, 4)
			_pill(Rect2(p + Vector2(s * 0.06, -s * 0.65), Vector2(s * 0.84, s * 1.3)), INK, 4)
		"pen":
			for x in [-0.7, 0.0, 0.7]:
				draw_line(p + Vector2(x * s, -s * 0.7), p + Vector2(x * s, s * 0.7), INK, w * 1.1, true)
			for y in [-0.25, 0.35]:
				draw_line(p + Vector2(-s, y * s), p + Vector2(s, y * s), INK, w * 0.8, true)
		"menu":
			for y in [-0.55, 0.0, 0.55]:
				draw_line(p + Vector2(-s * 0.75, y * s), p + Vector2(s * 0.75, y * s), INK, w, true)
