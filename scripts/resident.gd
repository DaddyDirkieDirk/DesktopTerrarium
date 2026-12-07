class_name Resident
extends Node2D
## Anything that lives on the island for good: the cat, and every person who has moved in.
## This is the shared interface (identity, clicks, status, saving) the rest of the game talks to;
## each kind brings its own behaviour: Cat (scripts/cat.gd) has her fishing state machine, Person
## (scripts/person.gd) follows an archetype from content/residents/residents.json.
## Residents register themselves with the Residents autoload.

var terrarium: Terrarium
var display_name := ""
var cell := Vector2i.ZERO
## Stable id: "cat" for the cat, "r1", "r2"... for people.
var resident_id := ""
## Key in residents.json ("cat" for the cat).
var archetype := ""


## "Gardener", "Angler", ...: what the resident is, for lists and tooltips.
func kind_label() -> String:
	return Residents.archetype_name(archetype)


## True if a point (island-local) is on the resident's body.
func hit_test(_local_pos: Vector2) -> bool:
	return false


func react() -> void:
	pass


## What a click does (the cat reacts, a person waves).
func clicked() -> void:
	react()


func status_text() -> String:
	return display_name


## Saved state, and the way back from it.
func get_state() -> Dictionary:
	return {}


func set_state(_d: Dictionary) -> void:
	pass
