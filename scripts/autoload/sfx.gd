extends Node
## Sound hooks. Game code calls Sfx.play("some_id"); if a matching file exists in
## res://audio/sfx/ (some_id.ogg, .wav or .mp3) it plays, otherwise nothing happens.
## So sounds can be dropped in later without touching any code.
##
## Hook ids currently used:  cat_react, dock_music (a resident starts playing on the dock)

const DIR := "res://audio/sfx/"
const EXTENSIONS := ["ogg", "wav", "mp3"]

var _cache := {}  # id -> AudioStream or null
var _player: AudioStreamPlayer


func _ready() -> void:
	_player = AudioStreamPlayer.new()
	add_child(_player)


func play(id: String) -> void:
	var stream := _find(id)
	if stream == null:
		return
	_player.stream = stream
	_player.play()


func _find(id: String) -> AudioStream:
	if _cache.has(id):
		return _cache[id]
	var stream: AudioStream = null
	for ext in EXTENSIONS:
		var path: String = DIR + id + "." + ext
		if ResourceLoader.exists(path):
			stream = load(path) as AudioStream
			break
	_cache[id] = stream
	return stream
