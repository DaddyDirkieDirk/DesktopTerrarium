extends Node
## Tracks which species the player has discovered.

signal discovered(species_id: String)
signal changed

var _found := {}  # String id -> true


func _ready() -> void:
	reset()


func reset() -> void:
	_found.clear()
	for sp in Content.species.values():
		if sp.starter:
			_found[sp.id] = true
	changed.emit()


func is_discovered(id: String) -> bool:
	return _found.has(id)


func discover(id: String) -> bool:
	if _found.has(id) or not Content.species.has(id):
		return false
	_found[id] = true
	discovered.emit(id)
	changed.emit()
	return true


func count() -> int:
	return _found.size()


func get_state() -> Array:
	return _found.keys()


func set_state(ids: Array) -> void:
	reset()
	for id in ids:
		if Content.species.has(str(id)):
			_found[str(id)] = true
	changed.emit()
