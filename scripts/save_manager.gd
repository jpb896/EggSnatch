class_name SaveManager
## One JSON file in the app's private storage. Android keeps it when a newer APK is
## installed over the top. The previous save is kept as save.json.bak.

const PATH := "user://save.json"


static func fresh() -> Dictionary:
	return {"version": DataDB.VERSION, "name": "Thief %d" % randi_range(10, 99), "cash": 0.0, "trained": 0.0, "treadmill": 1,
		"nests": DataDB.NESTS_START, "pets": [], "eggs": [], "trail": "none", "trails": ["none"], "index": {}, "pen_view": 0,
		"seen_help": false, "settings": {}}


static func load_game() -> Dictionary:
	var d := _read(PATH)
	if d.is_empty():
		d = _read(PATH + ".bak")
	return clean(d)


## Fills in anything missing and drops anything damaged, so old saves always load.
static func clean(raw: Dictionary) -> Dictionary:
	var d := fresh()
	d.name = clean_name(raw.get("name", d.name), d.name)
	d.cash = maxf(_num(raw, "cash", 0.0), 0.0)
	d.treadmill = clampi(int(_num(raw, "treadmill", 1.0)), 1, DataDB.TREADMILL_MAX)
	d.trained = clampf(_num(raw, "trained", 0.0), 0.0, DataDB.treadmill_cap(d.treadmill))
	d.nests = clampi(int(_num(raw, "nests", 0.0)), DataDB.NESTS_START, DataDB.NESTS_MAX)
	d.pen_view = clampi(int(_num(raw, "pen_view", 0.0)), 0, 2)
	d.seen_help = raw.get("seen_help", false) == true
	var used := {}
	for p: Variant in _list(raw, "pets"):
		var pet := DataDB.clean_pet(p)
		if pet.is_empty():
			continue
		var nest := int(_num(p, "nest", -1.0))
		pet["nest"] = nest if nest >= 0 and nest < d.nests and not used.has(nest) else -1
		if pet.nest >= 0:
			used[nest] = true
		d.pets.append(pet)
	for e: Variant in _list(raw, "eggs"):
		if e is Dictionary and DataDB.EGGS.has(e.get("key", null)) and d.eggs.size() < DataDB.EGG_QUEUE_MAX:
			d.eggs.append({"key": e.key, "left": clampf(_num(e, "left", 0.0), 0.0, DataDB.EGGS[e.key].hatch_sec)})
	for t: Variant in _list(raw, "trails"):
		if t is String and DataDB.trail(t).id == t and not t in d.trails:
			d.trails.append(t)
	if raw.get("trail", "") in d.trails:
		d.trail = raw.trail
	if raw.get("index") is Dictionary:
		for key: Variant in raw.index:
			if DataDB.PETS.has(key) and raw.index[key] is Dictionary:
				var best := clampf(_num(raw.index[key], "best", 0.5), 0.5, 8.0)
				var mutation: Variant = raw.index[key].get("mutation", "Plain")
				d.index[key] = {"count": maxi(int(_num(raw.index[key], "count", 1.0)), 1), "best": best,
					"mutation": mutation if DataDB.MUTATIONS.has(mutation) else "Plain"}
	if raw.get("settings") is Dictionary:
		d.settings = raw.settings
	return d


static func clean_name(v: Variant, fallback: String) -> String:
	if not v is String:
		return fallback
	var s: String = v.strip_escapes().strip_edges().left(14)
	return s if s != "" else fallback


static func _num(d: Dictionary, key: String, fallback: float) -> float:
	var v: Variant = d.get(key, fallback)
	return float(v) if (v is float or v is int) and is_finite(float(v)) else fallback


static func _list(d: Dictionary, key: String) -> Array:
	var v: Variant = d.get(key)
	return v if v is Array else []


static func save_game(d: Dictionary) -> bool:
	d["version"] = DataDB.VERSION
	var f := FileAccess.open(PATH + ".tmp", FileAccess.WRITE)
	if f == null:
		push_error("Could not save (error %d)" % FileAccess.get_open_error())
		return false
	var ok := f.store_string(JSON.stringify(d))
	f.close()
	if not ok:
		return false
	# keep the previous save until the new one is safely on disk
	if FileAccess.file_exists(PATH):
		DirAccess.rename_absolute(PATH, PATH + ".bak")
	return DirAccess.rename_absolute(PATH + ".tmp", PATH) == OK


static func _read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) != OK:
		return {}
	return json.data if json.data is Dictionary else {}
