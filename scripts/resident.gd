class_name Resident
extends Node2D
## Anything that lives on the island for good: Miso (the starting resident) and every person who has moved in.
## This is the shared interface (identity, clicks, status, saving) the rest of the game talks to;
## Person (scripts/person.gd) follows its entry in content/residents/residents.json.
## Residents register themselves with the Residents autoload.

var terrarium: Terrarium
var display_name := ""
var cell := Vector2i.ZERO
## Stable id: "r1", "r2"...
var resident_id := ""
## Id of the entry in residents.json (the pool, or the starting resident).
var archetype := ""


## Units carried: produced but not yet handed in at the door (see hand_over).
var carry := 0


## How many units this resident can carry (a pool entry's `carry_capacity`, else the default).
func carry_capacity() -> int:
	var base := int(Residents.archetype(archetype).get("carry_capacity", Tuning.CARRY_CAPACITY_DEFAULT))
	return clampi(base + Home.carry_bonus(), 1, Tuning.CARRY_HARD_MAX)


## Which resource this resident's job makes (fish, produce or goods).
func carry_resource() -> String:
	return str(Residents.job_for(archetype).get("resource", "fish"))


## What one cycle of this resident's job yields.
func job_yield() -> int:
	return maxi(1, int(Residents.job_for(archetype).get("yield", 1)))


## Hands what is carried over at the delivery point: as much as fits goes into the store, the rest stays in
## their hands (the store is full). Returns the units delivered.
func hand_over() -> int:
	if carry <= 0:
		return 0
	var n := Economy.add_stock(carry, carry_resource())
	carry -= n
	if n > 0 and terrarium != null:
		terrarium.spawn_fx("handoff", position + Vector2(0, -12), {"text": "+%d" % n})
	queue_redraw()
	return n


## Add to what is carried (clamped to the capacity). Returns how many were taken.
func receive(units: int) -> int:
	var n := mini(maxi(units, 0), carry_capacity() - carry)
	carry += n
	if n > 0:
		queue_redraw()
	return n


## " (carrying 3)" for status lines, or "".
func carry_text() -> String:
	return " (carrying %d)" % carry if carry > 0 else ""


## Where a prop is held, relative to the feet, mirrored by `face` (Person overrides it with the per-animation hand anchors).
func hand_offset(face: float) -> Vector2:
	return Vector2(Tuning.CARRY_PROP_OFFSET.x * face, Tuning.CARRY_PROP_OFFSET.y)


## The sack in their hands while they carry something. Call from _draw. Art id "props.sack" (pivot at the
## sack's bottom centre) if drawn, else a small placeholder.
func _draw_carry_prop(face: float) -> void:
	if carry <= 0:
		return
	var at := hand_offset(face)
	if Art.draw(self, "props.sack", 0, at, face < 0.0):
		return
	draw_rect(Rect2(at + Vector2(-2, -4), Vector2(4, 4)), Color(0.72, 0.55, 0.32))
	draw_rect(Rect2(at + Vector2(-1, -5), Vector2(2, 1)), Color(0.45, 0.32, 0.18))


## "Farmer", "Angler", ...: what the resident is, for lists and tooltips.
func kind_label() -> String:
	return Residents.archetype_name(archetype)


## True if a point (island-local) is on the resident's body.
func hit_test(_local_pos: Vector2) -> bool:
	return false


func react() -> void:
	pass


## What a click does (they react).
func clicked() -> void:
	react()


func status_text() -> String:
	return display_name


## Saved state, and the way back from it.
func get_state() -> Dictionary:
	return {}


func set_state(_d: Dictionary) -> void:
	pass
