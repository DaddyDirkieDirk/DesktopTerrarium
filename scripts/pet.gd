class_name Pet
extends Animal
## A bought pet (duck, tortoise, dog). Behaves like a chicken (scripts/animal.gd: wanders, idles, sleeps in its home), but its home is the
## animal house (a PlacedObject). Defined in content/creatures/creatures.json; bought and saved by the Pets autoload.


func _home_live() -> bool:
	return home != null and is_instance_valid(home)


func status_text() -> String:
	var busy := str(_def().get("busy", "pottering about"))
	var what := busy if _pecking else ("heading home" if _homing else ("walking" if _moving else "sitting about"))
	return "%s - %s. Click to say hi." % [str(_def().get("name", kind.capitalize())), what]


## No art yet: each pet is drawn in code, facing `_facing`. A click makes a small heart.
func _placeholder(slot: String) -> void:
	var f := _facing
	var bob := float(int(_t * 6.0) % 2) if _moving else 0.0
	var down := 1.0 if slot == "peck" else 0.0
	draw_set_transform(Vector2(0, 1), 0.0, Vector2(1.0, 0.45))
	draw_circle(Vector2.ZERO, 5.0, Color(0, 0, 0, 0.22))
	draw_set_transform(Vector2(0, -bob), 0.0, Vector2(f, 1.0))  # everything below is drawn facing right
	match kind:
		"duck":
			draw_rect(Rect2(-2, -1, 2, 1), Color("e8892b"))
			draw_rect(Rect2(-5, -6, 8, 5), Color("f4d35e"))
			draw_rect(Rect2(-6, -7, 2, 2), Color("f4d35e"))
			draw_rect(Rect2(1, -10 + down * 4, 4, 5), Color("f4d35e"))
			draw_rect(Rect2(5, -8 + down * 4, 2, 1), Color("e8892b"))
			draw_rect(Rect2(3, -9 + down * 4, 1, 1), Color("1d1d22"))
		"tortoise":
			draw_rect(Rect2(-5, -2, 2, 2), Color("8fae5a"))
			draw_rect(Rect2(2, -2, 2, 2), Color("8fae5a"))
			draw_rect(Rect2(-6, -6, 10, 4), Color("6b4f2a"))
			draw_rect(Rect2(-4, -8, 6, 2), Color("8a6a38"))
			draw_rect(Rect2(-2, -6, 2, 2), Color("a88a50"))
			draw_rect(Rect2(4, -5 + down * 2, 3, 3), Color("8fae5a"))
			draw_rect(Rect2(5, -4 + down * 2, 1, 1), Color("1d1d22"))
		_:  # dog
			draw_rect(Rect2(-5, -3, 2, 3), Color("8a5a34"))
			draw_rect(Rect2(1, -3, 2, 3), Color("8a5a34"))
			draw_rect(Rect2(-6, -7, 9, 4), Color("b98050"))
			draw_rect(Rect2(-7, -10, 2, 4), Color("b98050"))  # tail
			draw_rect(Rect2(2, -11 + down * 5, 5, 5), Color("b98050"))
			draw_rect(Rect2(2, -11 + down * 5, 2, 4), Color("6e4527"))  # ear
			draw_rect(Rect2(5, -9 + down * 5, 1, 1), Color("1d1d22"))
			draw_rect(Rect2(7, -8 + down * 5, 1, 2), Color("1d1d22"))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	if slot == "react":
		var heart := Color("e0576b")
		draw_rect(Rect2(-3, -17, 2, 2), heart)
		draw_rect(Rect2(1, -17, 2, 2), heart)
		draw_rect(Rect2(-3, -16, 6, 2), heart)
		draw_rect(Rect2(-1, -14, 2, 1), heart)
