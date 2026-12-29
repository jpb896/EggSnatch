class_name DataDB
## The catalogue: biomes, eggs, pets, mutations, trails, rivals and prices.
## Everything you might want to rebalance is in this file.

const VERSION := 1 ## save format

# --- pen display -------------------------------------------------------------

const PEN_SCALE_MIN: float = 0.6
const PEN_SCALE_MAX: float = 1.4
const PEN_COLLISION_LAYER: int = 0 # No player-blocking collision inside the pen
const PEN_VIEWS := ["Full", "Compact Icons", "Hidden"]

const MUTATIONS: Dictionary = {
	"Plain":      {"mult": 1.0, "weight": 62.0, "tint": "ffffff"},
	"Sunbaked":   {"mult": 1.4, "weight": 16.0, "tint": "ffb347"},
	"Tideglass":  {"mult": 1.8, "weight": 10.0, "tint": "5ce1e6"},
	"Frostbite":  {"mult": 2.4, "weight": 6.5,  "tint": "b8e7ff"},
	"Cinder":     {"mult": 3.2, "weight": 3.8,  "tint": "ff5e3a"},
	"Starforged": {"mult": 5.0, "weight": 1.7,  "tint": "c77dff"},
}

# --- thieves -----------------------------------------------------------------

const THIEVES := 4 ## players plus AI rivals
const MAX_CREATURES := 80

const BAT := {
	"range": 3.2,
	"arc_deg": 110.0,
	"cooldown": 0.65,
	"knockback": 14.0,
	"lift": 4.5,
	"stun_sec": 1.1,
	"pickup_lock_sec": 1.5,
	# The cooldown is shorter than the stun, so without this a target could be held forever.
	"recover_sec": 1.2,
}

const RIVAL := {
	"speed_empty": 0.88, ## times the guardian speed of the highest unlocked biome
	"speed_carry": 0.78,
	"rest_min": 2.0,
	"rest_max": 5.5,
	"names": ["Nib", "Tuck", "Swipe", "Magpie", "Fidget", "Rook"],
	"shirts": ["d8554f", "8a5fc0", "3fa7a0", "e08a2e"],
}
const PLAYER_SHIRTS := ["ff9f43", "4a8fe0", "58b368", "e066a6"]

const BASE_SPEED := 8.0
const CARRY_SPEED := 0.92 ## players are a little slower with an egg
const DASH_SPEED := 1.5
const DASH_SEC := 0.9
const DASH_COOLDOWN := 5.0
const CATCH_RANGE := 2.3
const LOOSE_EGG_SEC := 12.0 ## a dropped egg goes back to its nest after this
const EGG_RESPAWN_SEC := 7.0

# --- biomes ------------------------------------------------------------------

## unlock = top speed you need to walk in. Finishing the pet set gives `bonus`.
const BIOMES: Array[Dictionary] = [
	{"id": "meadow", "name": "Clover Meadow", "unlock": 0.0, "guard_speed": 9.0, "wake": 2.2, "guardian": "g_meadow", "guardian_name": "Bramblebull",
		"color": "7ccf5a", "tile": "grass", "rock": "stone", "bonus": {"kind": "growth", "mult": 1.25}},
	{"id": "dunes", "name": "Amber Dunes", "unlock": 10.0, "guard_speed": 11.5, "wake": 1.6, "guardian": "g_dunes", "guardian_name": "Dustcoil",
		"color": "f0cf82", "tile": "sand", "rock": "sandstone", "bonus": {"kind": "cash", "mult": 1.25}},
	{"id": "lagoon", "name": "Glass Lagoon", "unlock": 13.0, "guard_speed": 14.5, "wake": 1.5, "guardian": "g_lagoon", "guardian_name": "Tidejaw",
		"color": "58c7c2", "tile": "reef", "rock": "coral", "bonus": {"kind": "speed", "mult": 1.25}},
	{"id": "frost", "name": "Frostpine", "unlock": 16.5, "guard_speed": 18.0, "wake": 1.4, "guardian": "g_frost", "guardian_name": "Hoarhide",
		"color": "e4f1fb", "tile": "snow", "rock": "ice", "bonus": {"kind": "growth", "mult": 1.6}},
	{"id": "ember", "name": "Emberrock", "unlock": 20.5, "guard_speed": 22.0, "wake": 1.4, "guardian": "g_ember", "guardian_name": "Slagback",
		"color": "8a4a3c", "tile": "basalt", "rock": "magma", "bonus": {"kind": "cash", "mult": 1.6}},
	{"id": "star", "name": "Starfall Reach", "unlock": 25.0, "guard_speed": 27.0, "wake": 1.4, "guardian": "g_star", "guardian_name": "Voidwyrm",
		"color": "5a4a9a", "tile": "stardust", "rock": "crystal", "bonus": {"kind": "speed", "mult": 1.6}},
]
const BONUS_NAMES := {"cash": "cash", "growth": "hatching speed", "speed": "trained speed"}

# --- eggs and pets -----------------------------------------------------------

const RARITIES := {
	"Common": {"weight": 52.0, "color": "dfe6ee"},
	"Uncommon": {"weight": 28.0, "color": "7be08a"},
	"Rare": {"weight": 14.0, "color": "5fb4ff"},
	"Epic": {"weight": 6.0, "color": "e08bff"},
}

## egg key -> definition. The key is the same as the pet it hatches into.
static var EGGS := {}
static var PETS := {}
static var egg_keys: Array[String] = [] ## in Pet Index order, four per biome

# --- shop --------------------------------------------------------------------

## Trails are paid for with cash you earned in the game. Luck improves size and mutations.
const TRAILS: Array[Dictionary] = [
	{"id": "none", "name": "No trail", "cost": 0.0, "luck": 0.0, "color": "00000000"},
	{"id": "leaf", "name": "Leaf Flutter", "cost": 400.0, "luck": 0.25, "color": "7be05a"},
	{"id": "sand", "name": "Sand Swirl", "cost": 6000.0, "luck": 0.5, "color": "ffcf6b"},
	{"id": "bubble", "name": "Bubble Stream", "cost": 60000.0, "luck": 0.8, "color": "6fe6ff"},
	{"id": "flurry", "name": "Snow Flurry", "cost": 700000.0, "luck": 1.2, "color": "ffffff"},
	{"id": "spark", "name": "Ember Sparks", "cost": 8000000.0, "luck": 1.7, "color": "ff7a3a"},
	{"id": "comet", "name": "Comet Tail", "cost": 90000000.0, "luck": 2.4, "color": "c79bff"},
]

const TREADMILL_MAX := 10
const NESTS_START := 6
const NESTS_MAX := 12
const INCUBATORS := 3
const EGG_QUEUE_MAX := 9 ## hatching plus waiting
const STORAGE_MAX := 120
const FUSE_COUNT := 3
const SELL_SECONDS := 40.0


static func setup() -> void:
	if not EGGS.is_empty():
		return
	# key, pet name, rarity, income, hatch seconds, body plan, main colour, second colour
	_biome("meadow", [
		["cluck", "Clovercluck", "Common", 1.0, 8, "bird", "f6f1df", "7ccf5a"],
		["buttonbun", "Buttonbun", "Uncommon", 2.0, 14, "bunny", "e7c8a4", "f7ccd6"],
		["mossmutt", "Mossmutt", "Rare", 4.5, 24, "dog", "8dbb63", "5b7f3e"],
		["honeyhorn", "Honeyhorn", "Epic", 10.0, 40, "horned", "f3c04a", "7a5434"]])
	_biome("dunes", [
		["skitter", "Sandskitter", "Common", 6.0, 14, "crab", "e5a95c", "b87333"],
		["dunefox", "Dunefox", "Uncommon", 12.0, 22, "fox", "f0b46a", "fff1d8"],
		["prickle", "Pricklepup", "Rare", 26.0, 38, "spiky", "6bb06a", "e8f0c0"],
		["scarabold", "Scarabold", "Epic", 58.0, 60, "beetle", "d9a520", "3c6e71"]])
	_biome("lagoon", [
		["puddle", "Puddlepup", "Common", 34.0, 22, "seal", "7fb2cc", "d8eef5"],
		["claw", "Coralclaw", "Uncommon", 68.0, 34, "crab", "ff7f6b", "ffd2c4"],
		["newt", "Mistnewt", "Rare", 150.0, 55, "newt", "67d0c0", "f2a3c7"],
		["ray", "Pearlray", "Epic", 330.0, 85, "ray", "c9d6f2", "8fa0e0"]])
	_biome("frost", [
		["snowpip", "Snowpip", "Common", 190.0, 34, "penguin", "44597c", "ffffff"],
		["frostfawn", "Frostfawn", "Uncommon", 380.0, 52, "antler", "c9d8e6", "8fb6d4"],
		["glacilynx", "Glacilynx", "Rare", 820.0, 80, "cat", "dcefff", "7fb8e8"],
		["snowking", "Drift Yetling", "Epic", 1850.0, 120, "yeti", "f4faff", "7aa7d6"]])
	_biome("ember", [
		["chick", "Cinderchick", "Common", 1050.0, 50, "bird", "ff7a3a", "ffd24a"],
		["lavasnail", "Lavasnail", "Uncommon", 2100.0, 75, "snail", "d1573a", "3a2b2e"],
		["ashhound", "Ashhound", "Rare", 4600.0, 115, "dog", "4b4548", "ff6a2e"],
		["magmadon", "Magmadon", "Epic", 10500.0, 170, "tusk", "7a3328", "ffb03a"]])
	_biome("star", [
		["moonmoth", "Moonmoth", "Common", 6000.0, 75, "moth", "b9a7f0", "fff3b0"],
		["cometcat", "Cometcat", "Uncommon", 12000.0, 110, "cat", "4b3f8f", "ffd76b"],
		["nebulowl", "Nebulowl", "Rare", 27000.0, 165, "owl", "6b4fb8", "9be8ff"],
		["astrodrake", "Astrodrake", "Epic", 60000.0, 240, "drake", "3a3178", "ff9bf0"]])


static func _biome(id: String, rows: Array) -> void:
	for r: Array in rows:
		egg_keys.append(r[0])
		PETS[r[0]] = {"id": r[0], "name": r[1], "rarity": r[2], "biome": id, "plan": r[5], "a": r[6], "b": r[7]}
		EGGS[r[0]] = {"pet_id": r[0], "biome": id, "base_income": r[3], "hatch_sec": float(r[4]), "a": r[6], "b": r[7],
			"weight": RARITIES[r[2]].weight, "rarity": r[2]}


static func biome_index(id: String) -> int:
	for i in BIOMES.size():
		if BIOMES[i].id == id:
			return i
	return 0


static func biome_pets(biome: int) -> Array[String]:
	return egg_keys.slice(biome * 4, biome * 4 + 4)


static func pick_egg(biome: int) -> String:
	var roll := randf() * 100.0
	for key in biome_pets(biome):
		roll -= float(EGGS[key].weight)
		if roll <= 0.0:
			return key
	return egg_keys[biome * 4]


# --- rolling -----------------------------------------------------------------

static func roll_pet(egg_def: Dictionary, luck_bonus: float) -> Dictionary:
	var rolled_size: float = snappedf(clampf(randf_range(0.5, 4.5) + luck_bonus * 0.25, 0.5, 8.0), 0.01)
	var mutation: String = _roll_mutation(luck_bonus)
	return make_pet(egg_def, rolled_size, mutation)


static func make_pet(egg_def: Dictionary, rolled_size: float, mutation: String) -> Dictionary:
	var base_income: float = float(egg_def["base_income"])
	var mut_mult: float = float(MUTATIONS[mutation]["mult"])
	return {
		"id": egg_def["pet_id"],
		"biome": egg_def["biome"],
		"rolled_size": rolled_size,
		"mutation": mutation,
		"income_per_sec": snappedf(base_income * pow(rolled_size, 0.85) * mut_mult, 0.1),
	}


## Luck makes every mutation likelier and leaves Plain alone, so odds only ever improve.
static func _roll_mutation(luck_bonus: float) -> String:
	var total := 0.0
	for key: String in MUTATIONS:
		total += _mutation_weight(key, luck_bonus)
	var roll := randf() * total
	for key: String in MUTATIONS:
		roll -= _mutation_weight(key, luck_bonus)
		if roll <= 0.0:
			return key
	return "Plain"


static func _mutation_weight(key: String, luck_bonus: float) -> float:
	var w := float(MUTATIONS[key]["weight"])
	return w if key == "Plain" else w * (1.0 + maxf(luck_bonus, 0.0) * 0.35)


## Three of a kind become one: bigger than the biggest, one mutation better than the best.
static func fuse(pets: Array) -> Dictionary:
	var size := 0.0
	var tier := 0
	var tiers := MUTATIONS.keys()
	for p: Dictionary in pets:
		size = maxf(size, float(p.rolled_size))
		tier = maxi(tier, tiers.find(p.mutation))
	return make_pet(EGGS[pets[0].id], snappedf(minf(size * 1.15 + 0.2, 8.0), 0.01), tiers[mini(tier + 1, tiers.size() - 1)])


## Rebuilds a pet from untrusted data (an old save, or another player's device).
## Income is worked out again rather than believed. Returns {} if it isn't a real pet.
static func clean_pet(raw: Variant) -> Dictionary:
	if not raw is Dictionary or not EGGS.has(raw.get("id", null)):
		return {}
	var size: Variant = raw.get("rolled_size", 1.0)
	var mutation: Variant = raw.get("mutation", "Plain")
	if not (size is float or size is int) or not is_finite(float(size)):
		size = 1.0
	if not MUTATIONS.has(mutation):
		mutation = "Plain"
	return make_pet(EGGS[raw.id], snappedf(clampf(float(size), 0.5, 8.0), 0.01), mutation)


# --- prices ------------------------------------------------------------------

## Trained speed can't go past this on a treadmill of the given level.
static func treadmill_cap(level: int) -> float:
	return 2.0 * level


static func treadmill_rate(level: int) -> float:
	return 0.035 * level


static func treadmill_cost(level: int) -> float:
	return 250.0 * pow(6.0, level - 1)


static func nest_cost(nests: int) -> float:
	return 500.0 * pow(8.0, nests - NESTS_START)


static func sell_value(pet: Dictionary) -> float:
	return ceilf(float(pet.income_per_sec) * SELL_SECONDS)


static func trail(id: String) -> Dictionary:
	for t in TRAILS:
		if t.id == id:
			return t
	return TRAILS[0]


## 10.0 -> "10", 16.5 -> "16.5"
static func short(v: float) -> String:
	return str(int(v)) if is_equal_approx(v, roundf(v)) else str(v)


static func money(v: float) -> String:
	if v < 1000.0:
		return "$%s" % (str(snappedf(v, 0.1)) if v < 100.0 and absf(v - roundf(v)) > 0.05 else str(int(v)))
	var units := ["K", "M", "B", "T", "Qa", "Qi", "Sx"]
	var i := -1
	while v >= 1000.0 and i < units.size() - 1:
		v /= 1000.0
		i += 1
	return "$%s%s" % [("%.2f" if v < 10.0 else "%.1f" if v < 100.0 else "%.0f") % (floorf(v * 100.0) / 100.0), units[i]]
