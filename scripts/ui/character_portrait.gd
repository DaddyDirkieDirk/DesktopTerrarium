class_name CharacterPortrait
extends Control
## A character's portrait: idle frame 0 of their sheet, scaled by a WHOLE number (nearest filter, so it stays crisp), feet at the
## bottom centre. Used by the candidate card and the resident list. `zoom` is the whole-number scale.

var zoom := 4
var _archetype := ""
var _look := ""  # an old-style look (entries without a sheet)


func _init(z := 4) -> void:
	zoom = maxi(1, z)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	custom_minimum_size = Vector2(16 * zoom, 16 * zoom)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Show this person: a pool / starting entry id, or (no sheet) an old look.
func show_person(archetype: String, look := "") -> void:
	_archetype = archetype
	_look = look
	queue_redraw()


func _draw() -> void:
	var ch := Residents.archetype(_archetype)
	var path := str(ch.get("sheet", ""))
	if path != "":
		var idle := CharacterSheets.anim("idle", ch)
		draw_set_transform(Vector2(size.x * 0.5, size.y), 0.0, Vector2(zoom, zoom))
		CharacterSheets.draw(self, path, int(idle.get("first", 0)), Vector2.ZERO, false, ch)
	elif _look != "":
		draw_set_transform(Vector2(size.x * 0.5, size.y), 0.0, Vector2(3, 3))
		Art.draw(self, "people.%s.idle" % _look, 0)
