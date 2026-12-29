class_name Sfx
extends Node
## Small synthesised sounds, generated once at start-up.

const RATE := 22050

var enabled := true
var _sounds := {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0


func _ready() -> void:
	_make("tap", 0.05, func(t: float, k: float) -> float: return sin(t * 5200.0) * k * 0.5)
	_make("swing", 0.16, func(t: float, k: float) -> float: return randf_range(-1, 1) * sin(t * 19.0) * k * 0.55)
	_make("bonk", 0.2, func(t: float, k: float) -> float: return (sin(t * (900.0 - t * 2600.0)) + randf_range(-0.3, 0.3)) * k * k)
	_make("grab", 0.14, func(t: float, k: float) -> float: return sin(t * (1500.0 + t * 16000.0)) * k * 0.55)
	_make("wake", 0.7, func(t: float, k: float) -> float: return clampf((sin(t * 330.0 + 7.0 * sin(t * 60.0)) + randf_range(-0.35, 0.35)) * k * 0.8, -1, 1))
	_make("jump", 0.12, func(t: float, k: float) -> float: return sin(t * (1600.0 + t * 9000.0)) * k * 0.3)
	_make("dash", 0.3, func(t: float, k: float) -> float: return randf_range(-0.6, 0.6) * k * sin(t * 10.5))
	_make("coin", 0.22, func(t: float, k: float) -> float: return (sin(t * 6200.0) if t < 0.07 else sin(t * 8300.0)) * k * 0.45)
	_make("note", 0.5, func(t: float, k: float) -> float: return (sin(t * 2764.6) + sin(t * 5529.2) * 0.3) * k * k * 0.6)
	for i in 8:
		var p := AudioStreamPlayer.new()
		p.volume_db = -8.0
		add_child(p)
		_players.append(p)


func _make(key: String, length: float, wave: Callable) -> void:
	var n := int(length * RATE)
	var bytes := PackedByteArray()
	bytes.resize(n)
	for i in n:
		var v: float = wave.call(float(i) / RATE, 1.0 - float(i) / n)
		bytes.encode_s8(i, int(clampf(v, -1.0, 1.0) * 120.0))
	var s := AudioStreamWAV.new()
	s.format = AudioStreamWAV.FORMAT_8_BITS
	s.mix_rate = RATE
	s.data = bytes
	_sounds[key] = s


func play(key: String, pitch := 1.0) -> void:
	if not enabled:
		return
	var p := _players[_next]
	_next = (_next + 1) % _players.size()
	p.stream = _sounds[key]
	p.pitch_scale = pitch
	p.play()


## A few rising notes for hatching, unlocking and finishing a set.
func tune(semitones: Array = [0, 4, 7, 12]) -> void:
	for semitone: int in semitones:
		play("note", pow(2.0, semitone / 12.0))
		await get_tree().create_timer(0.11).timeout
