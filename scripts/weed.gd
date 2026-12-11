class_name Weed
extends Node2D
## A weed: a plain growing bit of the island (not a crop, a worksite object or a decoration). Its TYPE is an entry of
## content/weeds/weeds.json (bush, plant, ...). It grows through three stages, small -> medium -> large, on a timer, and
## stays large. It never dies; only the gardener (or a placed object) removes it.
##
## Drawing: one frame of the shared weed sheet (Content.weed_sheet), pivot = bottom centre of the frame. The sheet texture
## and the sway material are shared by every weed, so weeds batch. Nothing runs per frame: the weed redraws only when its
## stage changes, and the slow island tick calls advance().

const LAST_STAGE := 2  # large

var type_id := ""
var cell := Vector2i.ZERO
## 0 small, 1 medium, 2 large.
var stage := 0
## Game seconds spent in the current stage.
var progress := 0.0
## Mirrored horizontally (a seeded look variant; the sway shader is symmetric).
var flip := false


func type_data() -> Dictionary:
	return Content.weed_types.get(type_id, {})


func stage_name() -> String:
	return Content.WEED_STAGES[stage]


## How long this weed stays in `s` (game seconds): a fixed pseudo-random point of the stage's range, stable per tile and
## stage, so it needs no saving and the same island always grows the same way.
func stage_length(s: int) -> float:
	var r: Vector2 = Tuning.WEED_STAGE_SECONDS[clampi(s, 0, Tuning.WEED_STAGE_SECONDS.size() - 1)]
	return lerpf(r.x, r.y, IslandPlaceholder.hash01(cell, 40 + s))


## Advance by `dt` game seconds (slow tick and offline catch-up). Returns true if the stage changed.
func advance(dt: float) -> bool:
	if stage >= LAST_STAGE:
		return false
	progress += dt
	var changed := false
	while stage < LAST_STAGE and progress >= stage_length(stage):
		progress -= stage_length(stage)
		stage += 1
		changed = true
	if stage >= LAST_STAGE:
		progress = 0.0
	if changed:
		queue_redraw()
	return changed


## Sets the stage directly (debug, placement, loading). Progress restarts.
func set_stage(s: int) -> void:
	stage = clampi(s, 0, LAST_STAGE)
	progress = 0.0
	queue_redraw()


func info_text() -> String:
	return "%s (%s)" % [type_data().get("name", type_id), stage_name()]


func get_state() -> Dictionary:
	return {"t": type_id, "c": [cell.x, cell.y], "stage": stage, "p": snappedf(progress, 0.1), "flip": 1 if flip else 0}


func apply_state(d: Dictionary) -> void:
	stage = clampi(int(d.get("stage", 0)), 0, LAST_STAGE)
	progress = maxf(0.0, float(d.get("p", 0.0))) if stage < LAST_STAGE else 0.0
	flip = int(d.get("flip", 0)) != 0


func _ready() -> void:
	var sway := float(type_data().get("sway", 0.0))
	material = Wind.material_with(sway, Tuning.WEED_SWAY_HEIGHT, Tuning.WEED_PUSH)  # null when still: no material at all
	set_process(false)


func _draw() -> void:
	var frames: Array = type_data().get("frames", [])
	if frames.size() == Content.WEED_STAGES.size() and Art.draw(self, Content.weed_sheet, int(frames[stage]), Vector2.ZERO, flip):
		return
	# No sheet or no such type: a small stand-in so the weed is still visible (Art has logged a warning).
	var h := 4.0 + 4.0 * stage
	draw_rect(Rect2(-2, -h, 4, h), Color(0.35, 0.65, 0.3))
