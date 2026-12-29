class_name Menus
extends Control
## Title screen, LAN rooms, Pet Index, pen manager, shops and settings.

signal play_solo
signal host_lan
signal browse_lan
signal join_lan(address: String)
signal cancel_lan
signal resume
signal leave
signal setting_changed

const VIEW := [70, 100, 130, 180]
const RES := [50, 60, 70, 85, 100]
const SOFT := Color("b8c6e0")
const GREY := Color("44506b")
const GREEN := Color("2f9e5b")
const RED := Color("b0443e")
const DIM := Color(0.02, 0.04, 0.1, 0.45)
const DEFAULTS := {"view": 130, "res": 70, "auto_res": true, "sens": 1.0, "sound": true, "stats": true}

var settings := DEFAULTS.duplicate()
var st: Dictionary
var game: Game
var net: NetLan

var _screen: Control
var _picked := {} ## the pet selected in the pen manager
var _scroll := 0
var _refresh := Callable() ## redraws rooms while the LAN screen is open


func _ready() -> void:
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	theme = _make_theme()


## Takes settings from a save, ignoring anything of the wrong kind.
func load_settings(saved: Dictionary) -> void:
	for key: String in DEFAULTS:
		var v: Variant = saved.get(key)
		if DEFAULTS[key] is bool:
			if v is bool:
				settings[key] = v
		elif (v is float or v is int) and is_finite(float(v)):
			settings[key] = v
	settings.res = clampi(int(settings.res), 50, 100)
	settings.view = clampi(int(settings.view), 70, 180)
	settings.sens = clampf(settings.sens, 0.3, 3.0)


static func box(col: Color, radius := 16, pad := 14) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = col
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(pad)
	return s


func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 24
	t.set_stylebox("normal", "Button", box(Color("2f6fd6")))
	t.set_stylebox("hover", "Button", box(Color("3a7ce6")))
	t.set_stylebox("pressed", "Button", box(Color("2458b0")))
	t.set_stylebox("disabled", "Button", box(Color("323a4e")))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_stylebox("panel", "PanelContainer", box(Color(0.1, 0.13, 0.21, 0.97), 24, 24))
	t.set_stylebox("normal", "LineEdit", box(Color("1c2436"), 14))
	t.set_stylebox("focus", "LineEdit", box(Color("26314a"), 14))
	t.set_constant("separation", "VBoxContainer", 12)
	t.set_constant("separation", "HBoxContainer", 12)
	return t


func is_open() -> bool:
	return _screen != null


func close() -> void:
	_refresh = Callable()
	if _screen:
		_screen.queue_free()
		_screen = null


func _open(shade: Color) -> void:
	close()
	_screen = ColorRect.new()
	_screen.color = shade
	_screen.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	add_child(_screen)


func _panel(width: float, height := 0.0) -> VBoxContainer:
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_screen.add_child(center)
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(width, height)
	center.add_child(p)
	var v := VBoxContainer.new()
	p.add_child(v)
	return v


func _button(parent: Node, text: String, action: Callable, color := Color.TRANSPARENT) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size.y = 58
	b.focus_mode = FOCUS_NONE
	if color.a > 0.0:
		_paint(b, color)
	b.pressed.connect(action)
	parent.add_child(b)
	return b


func _paint(b: Button, color: Color, pad := 14) -> void:
	b.add_theme_stylebox_override("normal", box(color, 16, pad))
	b.add_theme_stylebox_override("hover", box(color.lightened(0.08), 16, pad))
	b.add_theme_stylebox_override("pressed", box(color.darkened(0.15), 16, pad))


func _label(parent: Node, text: String, font_size := 24, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	parent.add_child(l)
	return l


func _wide(c: Control) -> Control:
	c.size_flags_horizontal = SIZE_EXPAND_FILL
	return c


func _row(parent: Node) -> HBoxContainer:
	var r := HBoxContainer.new()
	parent.add_child(r)
	return r


## Title, cash and a Close button along the top of a menu.
func _header(v: VBoxContainer, title: String) -> void:
	var top := _row(v)
	_wide(_label(top, title, 34))
	var cash := _label(top, DataDB.money(st.cash), 28, Color("ffe08a"))
	cash.name = "Cash"
	var timer := Timer.new()
	timer.wait_time = 0.25
	timer.autostart = true
	timer.timeout.connect(func() -> void: cash.text = DataDB.money(st.cash))
	cash.add_child(timer)
	_button(top, "Close", func() -> void: resume.emit(), GREY)


func _scroller(v: Node) -> ScrollContainer:
	var s := ScrollContainer.new()
	s.size_flags_vertical = SIZE_EXPAND_FILL
	s.size_flags_horizontal = SIZE_EXPAND_FILL
	s.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	s.scroll_deadzone = 12
	v.add_child(s)
	return s


func _picture(parent: Node, key: String, side: float) -> TextureRect:
	var t := TextureRect.new()
	t.texture = Mobs.icons.get(key)
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.custom_minimum_size = Vector2(side, side)
	t.mouse_filter = MOUSE_FILTER_IGNORE
	parent.add_child(t)
	return t


# --- title and LAN -----------------------------------------------------------

func show_title() -> void:
	_open(Color(0.05, 0.12, 0.3, 0.12))
	var v := _panel(470)
	var title := _label(v, "Egg Snatch", 58, Color("ffe08a"))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var row := _row(v)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	for key: String in ["egg:cluck", "egg:claw", "egg:ashhound", "egg:cometcat"]:
		_picture(row, key, 76)
	_button(v, "Play Solo", func() -> void: play_solo.emit(), GREEN).custom_minimum_size.y = 74
	var lan := _row(v)
	_wide(_button(lan, "Host LAN", func() -> void: host_lan.emit()))
	_wide(_button(lan, "Join LAN", func() -> void: browse_lan.emit()))
	_button(v, "Settings", func() -> void: show_settings(show_title), GREY)
	var note := _label(v, "Solo needs no network. LAN needs only shared Wi-Fi.", 18, SOFT)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func show_rooms() -> void:
	_open(DIM)
	var v := _panel(760, 560)
	_label(v, "Join a LAN game", 34)
	_label(v, "The other device needs to pick Host LAN on the same Wi-Fi.", 20, SOFT)
	var list := VBoxContainer.new()
	_wide(list)
	_scroller(v).add_child(list)
	_refresh = func() -> void:
		for c in list.get_children():
			c.queue_free()
		if net.rooms.is_empty():
			_label(list, "Looking for games...", 24, SOFT)
		for address: String in net.rooms:
			var r: Dictionary = net.rooms[address]
			var b := _button(list, "%s's game\n%d of %d players" % [r.name, r.players, NetLan.MAX_PLAYERS], func() -> void: join_lan.emit(address))
			b.alignment = HORIZONTAL_ALIGNMENT_LEFT
			b.mouse_filter = MOUSE_FILTER_PASS
			b.disabled = r.players >= NetLan.MAX_PLAYERS
	_refresh.call()
	var by_hand := _row(v)
	var edit := LineEdit.new()
	edit.placeholder_text = "Not listed? Type the host's address"
	edit.max_length = 15
	edit.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	edit.custom_minimum_size.y = 58
	by_hand.add_child(_wide(edit))
	_button(by_hand, "Join", func() -> void:
		var a := edit.text.strip_edges()
		if a.is_valid_ip_address() and a.count(".") == 3:
			join_lan.emit(a)
		else:
			edit.text = ""
			edit.placeholder_text = "It looks like 192.168.1.20")
	_button(v, "Back", func() -> void: cancel_lan.emit(), GREY)


func refresh_rooms() -> void:
	if _refresh.is_valid():
		_refresh.call()


func show_message(title: String, text: String, button: String, next: Callable) -> void:
	_open(DIM)
	var v := _panel(620)
	_label(v, title, 32)
	if text != "":
		_label(v, text, 24, SOFT).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_button(v, button, next)


# --- in game -----------------------------------------------------------------

func show_pause() -> void:
	_open(DIM)
	var v := _panel(520)
	_label(v, "Egg Snatch", 34)
	if net.mode == NetLan.Mode.HOST:
		var a := NetLan.lan_addresses()
		_label(v, "Hosting. Your address: %s" % (a[0] if a.size() else "no Wi-Fi found"), 20, SOFT)
	elif net.is_on():
		_label(v, "The LAN game keeps going while you're here.", 20, SOFT)
	_button(v, "Keep playing", func() -> void: resume.emit(), GREEN)
	_button(v, "How to play", show_help, GREY)
	_button(v, "Settings", func() -> void: show_settings(show_pause), GREY)
	_button(v, "Save and leave", func() -> void: leave.emit())


func show_help() -> void:
	_open(DIM)
	var v := _panel(880)
	_label(v, "How to play", 34)
	for line: String in ["Run up the lane, stand by an egg and press the green hand (E).",
			"Its guardian wakes up. Get back over the green line before it catches you.",
			"Eggs hatch in your pen. Every pet in a nest earns cash.",
			"Stand still on your treadmill to train. More speed opens the next biome.",
			"Rivals steal eggs too. Swing your bat to knock one loose, then grab it.",
			"Dash gives a short burst of speed every few seconds.",
			"Hatch all four pets of a biome for a permanent bonus.",
			"The paw button (Z) shows pen pets in full, small, or not at all."]:
		_label(v, line, 22, Color("dbe5f7")).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_button(v, "Got it", func() -> void:
		st.seen_help = true
		resume.emit(), GREEN)


func show_index() -> void:
	_open(DIM)
	var v := _panel(1120, 720)
	_header(v, "Pet Index  %d of %d" % [st.index.size(), DataDB.PETS.size()])
	var list := VBoxContainer.new()
	_wide(list)
	_scroller(v).add_child(list)
	for b in DataDB.BIOMES.size():
		var def := DataDB.BIOMES[b]
		var done := game.set_done(b)
		var top := _row(list)
		_wide(_label(top, def.name, 26, Color(def.color).lightened(0.35)))
		_label(top, "%s x%s %s" % [DataDB.BONUS_NAMES[def.bonus.kind].capitalize(), def.bonus.mult, "earned" if done else "for all four"], 22,
			Color("9ff0b0") if done else SOFT)
		var row := _row(list)
		for key in DataDB.biome_pets(b):
			var card := PanelContainer.new()
			var known: bool = st.index.has(key)
			card.add_theme_stylebox_override("panel", box(Color("26304a") if known else Color("1a2132"), 14, 8))
			card.mouse_filter = MOUSE_FILTER_PASS
			row.add_child(_wide(card))
			var h := _row(card)
			var pic := _picture(h, key, 84)
			var text := VBoxContainer.new()
			text.add_theme_constant_override("separation", 0)
			h.add_child(text)
			if known:
				var e: Dictionary = st.index[key]
				_label(text, DataDB.PETS[key].name, 20)
				_label(text, DataDB.PETS[key].rarity, 16, Color(DataDB.RARITIES[DataDB.PETS[key].rarity].color))
				_label(text, "Best %.2fx" % e.best, 16, SOFT)
				_label(text, e.mutation, 16, Color(DataDB.MUTATIONS[e.mutation].tint))
			else:
				pic.modulate = Color(0, 0, 0, 0.55)
				_label(text, "Not found", 20, Color("7c89a5"))
				_label(text, DataDB.PETS[key].rarity, 16, Color(DataDB.RARITIES[DataDB.PETS[key].rarity].color))
	_label(v, "All bonuses: cash x%.2f, hatching x%.2f, trained speed x%.2f" % [game.milestone("cash"), game.milestone("growth"), game.milestone("speed")], 20, SOFT)


func show_pen() -> void:
	_open(DIM)
	var v := _panel(1160, 720)
	_header(v, "Your pen")
	if not Game.is_in(st.pets, _picked):
		_picked = {}
	var tools := _row(v)
	_wide(_button(tools, "Place best pets", func() -> void:
		game.place_best()
		show_pen()))
	if st.nests < DataDB.NESTS_MAX:
		_wide(_button(tools, "Add nest  %s" % DataDB.money(DataDB.nest_cost(st.nests)), func() -> void:
			game.buy_nest()
			show_pen(), GREEN))
	_wide(_button(tools, "Show Pen Pets: %s" % DataDB.PEN_VIEWS[st.pen_view], func() -> void:
		game.set_pen_view(int(st.pen_view) + 1)
		show_pen(), GREY))
	var body := _row(v)
	body.size_flags_vertical = SIZE_EXPAND_FILL
	var scroll := _scroller(body)
	var grid := GridContainer.new()
	grid.columns = 5
	_wide(grid)
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	scroll.add_child(grid)
	var pets: Array = st.pets.duplicate()
	pets.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.nest >= 0 if (a.nest >= 0) != (b.nest >= 0) else a.income_per_sec > b.income_per_sec)
	for p: Dictionary in pets:
		var b := _button(grid, "%s\n%s/s" % [DataDB.PETS[p.id].name, DataDB.money(p.income_per_sec)], func() -> void:
			_picked = p
			_scroll = scroll.scroll_vertical
			show_pen())
		_paint(b, Color("2e7fd0") if is_same(p, _picked) else Color("24503f") if p.nest >= 0 else Color("26304a"), 6)
		b.icon = Mobs.icons.get(p.id)
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.add_theme_constant_override("icon_max_width", 72)
		b.add_theme_font_size_override("font_size", 16)
		b.add_theme_color_override("font_color", Color(DataDB.MUTATIONS[p.mutation].tint))
		b.clip_text = true
		b.custom_minimum_size = Vector2(120, 134)
		b.mouse_filter = MOUSE_FILTER_PASS
		_wide(b)
	if pets.is_empty():
		_label(grid, "No pets yet. Bring an egg home and wait for it to hatch.", 22, SOFT)
	scroll.set_deferred("scroll_vertical", _scroll)
	var side := VBoxContainer.new()
	side.custom_minimum_size.x = 340
	body.add_child(side)
	if _picked.is_empty():
		_label(side, "Nests %d of %d\nStorage %d of %d" % [st.pets.size() - game.stored(), st.nests, game.stored(), DataDB.STORAGE_MAX], 24, SOFT)
		var tip := _label(side, "Tap a pet to place, sell or fuse it. Green ones are earning.", 20, SOFT)
		tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_sell_stored_button(side)
		return
	var p := _picked
	_picture(side, p.id, 120)
	_label(side, DataDB.PETS[p.id].name, 28)
	_label(side, "%s  %.2fx size" % [p.mutation, p.rolled_size], 22, Color(DataDB.MUTATIONS[p.mutation].tint))
	_label(side, "%s per second" % DataDB.money(p.income_per_sec), 22, Color("9ff0b0"))
	_button(side, "Put in storage" if p.nest >= 0 else "Put in a nest", func() -> void:
		game.toggle_pet(p)
		show_pen())
	var group := game.fuse_group(p)
	if group.is_empty():
		var same: int = st.pets.filter(func(q: Dictionary) -> bool: return q.id == p.id).size()
		_button(side, "Fuse needs 3 alike (have %d)" % same, func() -> void: pass, GREY).disabled = true
	else:
		var made := DataDB.fuse(group)
		_button(side, "Fuse 3 into one\n%s %.2fx  %s/s" % [made.mutation, made.rolled_size, DataDB.money(made.income_per_sec)], func() -> void:
			_picked = game.fuse(p)
			show_pen(), Color("7a4fc0")).add_theme_font_size_override("font_size", 20)
	_button(side, "Sell for %s" % DataDB.money(DataDB.sell_value(p)), func() -> void:
		game.sell([p])
		_picked = {}
		show_pen(), RED)


func _sell_stored_button(parent: Node) -> void:
	var list: Array = st.pets.filter(func(p: Dictionary) -> bool: return p.nest < 0)
	if list.is_empty():
		return
	var sum := 0.0
	for p: Dictionary in list:
		sum += DataDB.sell_value(p)
	_button(parent, "Sell all in storage\n%s" % DataDB.money(sum), func() -> void:
		_open(DIM)
		var v := _panel(620)
		_label(v, "Sell %d stored pets for %s?" % [list.size(), DataDB.money(sum)], 28)
		_label(v, "Your Pet Index keeps them. Pets in nests stay.", 22, SOFT)
		var row := _row(v)
		_wide(_button(row, "Keep them", show_pen, GREY))
		_wide(_button(row, "Sell", func() -> void:
			game.sell(list)
			show_pen(), RED)), RED)


func show_trails() -> void:
	_open(DIM)
	var v := _panel(820, 660)
	_header(v, "Trail shop")
	_label(v, "Luck makes pets hatch bigger and mutations likelier.", 20, SOFT)
	var list := VBoxContainer.new()
	_wide(list)
	_scroller(v).add_child(list)
	for t in DataDB.TRAILS:
		var row := _row(list)
		var dot := ColorRect.new()
		dot.color = Color(t.color) if t.id != "none" else Color("3a435a")
		dot.custom_minimum_size = Vector2(40, 40)
		dot.size_flags_vertical = SIZE_SHRINK_CENTER
		row.add_child(dot)
		_wide(_label(row, t.name, 24))
		_label(row, "Luck +%s" % t.luck, 20, SOFT)
		var owned: bool = t.id in st.trails
		var b := _button(row, "Wearing" if st.trail == t.id else "Wear" if owned else DataDB.money(t.cost), func() -> void:
			game.choose_trail(t.id)
			show_trails(), GREY if owned else GREEN)
		b.disabled = st.trail == t.id
		b.custom_minimum_size.x = 170
		b.mouse_filter = MOUSE_FILTER_PASS


func show_treadmill() -> void:
	_open(DIM)
	var v := _panel(640)
	_header(v, "Treadmill")
	var level: int = st.treadmill
	_label(v, "Level %d.  Your speed is %.1f" % [level, game.speed()], 24)
	_label(v, "Trained %.1f of %.0f" % [st.trained, DataDB.treadmill_cap(level)], 22, SOFT)
	if level >= DataDB.TREADMILL_MAX:
		_label(v, "This is the best treadmill there is.", 22, SOFT)
	else:
		_label(v, "Level %d trains up to %.0f, and faster." % [level + 1, DataDB.treadmill_cap(level + 1)], 22, SOFT)
		_button(v, "Upgrade for %s" % DataDB.money(DataDB.treadmill_cost(level)), func() -> void:
			game.upgrade_treadmill()
			show_treadmill(), GREEN)
	var next := game.open_biomes()
	if next < DataDB.BIOMES.size():
		_label(v, "%s opens at speed %s" % [DataDB.BIOMES[next].name, DataDB.short(DataDB.BIOMES[next].unlock)], 22, Color("ffe08a"))


# --- settings ----------------------------------------------------------------

func show_settings(back: Callable) -> void:
	_open(DIM)
	var v := _panel(740)
	_label(v, "Settings", 34)
	var row := _row(v)
	_wide(_label(row, "Your name"))
	var edit := LineEdit.new()
	edit.text = st.name
	edit.max_length = 14
	edit.custom_minimum_size = Vector2(260, 54)
	edit.text_changed.connect(func(t: String) -> void: st.name = SaveManager.clean_name(t, st.name))
	row.add_child(edit)
	_choice(v, "3D resolution", "res", RES, "%d%%")
	_choice(v, "Lower resolution if it slows down", "auto_res", [true, false])
	_choice(v, "View distance", "view", VIEW, "%d m")
	_choice(v, "Look speed", "sens", [0.6, 0.8, 1.0, 1.3, 1.6], "%.1fx")
	_choice(v, "Sound", "sound", [true, false])
	_choice(v, "Show frame rate", "stats", [true, false])
	_button(v, "Done", func() -> void:
		setting_changed.emit()
		back.call())


func _choice(parent: Node, title: String, key: String, values: Array, format := "") -> void:
	var row := _row(parent)
	_wide(_label(row, title))
	var show_value := func() -> String:
		var cur: Variant = settings[key]
		if cur is bool:
			return "On" if cur else "Off"
		return format % cur
	var b := _button(row, show_value.call(), func() -> void: pass, Color("39435c"))
	b.custom_minimum_size = Vector2(190, 54)
	b.pressed.connect(func() -> void:
		var i := 0
		for k in values.size():
			if is_equal_approx(float(values[k]), float(settings[key])):
				i = k
		settings[key] = values[(i + 1) % values.size()]
		b.text = show_value.call()
		setting_changed.emit())
