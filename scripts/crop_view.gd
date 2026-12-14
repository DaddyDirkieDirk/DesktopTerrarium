class_name CropView
extends Node2D
## One crop tile of a worksite (its own node so it sorts with the characters walking over the plot and sways
## in the wind through the shared shader material). Draws only when the crop's look changes: the worksite calls
## `refresh()` after a task or when a growth stage is crossed, never per frame.
## Art: the worksite def's `art.crop` sheet, 4 frames (seed, sprout, mature, ripe), pivot at the base.

var ws: Worksite
var index := 0
var cell := Vector2i.ZERO
var _key := -1


func _ready() -> void:
	material = Wind.material_for("crop")
	refresh()


## The current look: 0 = nothing to show (empty or only tilled), otherwise 1 + growth stage (1..4).
func look() -> int:
	var c: Dictionary = ws.crops[index]
	if int(c["s"]) != Worksite.PLANTED:
		return 0
	return 1 + mini(int(float(c["g"])), 3)


func refresh() -> void:
	var k := look()
	if k != _key:
		_key = k
		visible = k > 0
		queue_redraw()


func _draw() -> void:
	if _key <= 0:
		return
	var stage := _key - 1
	var art: Dictionary = ws.def.get("art", {})
	var tile_id := str(art.get("tile", ""))
	if tile_id != "" and Art.sheet(tile_id) != null:
		if stage > 0:  # the seed stage is the bare plot (frame 0), which the ground plate already shows
			Art.draw(self, tile_id, mini(stage, 3))
		return
	var sheet_id := str(art.get("crop", ""))
	if sheet_id != "" and Art.sheet(sheet_id) != null:
		Art.draw(self, sheet_id, stage)
		return
	# Placeholder: a few blades that grow with the stage, golden when ripe. Blades start at the base (y = 0)
	# and grow up, which is what the sway shader needs.
	var k := Tuning.TILE_SCALE
	var h := (4.0 + stage * 6.0) * 1.0
	var col := Color(0.38, 0.62, 0.28) if stage < 3 else Color(0.92, 0.78, 0.3)
	if stage == 0:
		draw_circle(Vector2(0, -2.0 * k), 2.0 * k, Color(0.45, 0.32, 0.2))
		return
	for i in 3:
		var dx := (i - 1) * 4.0 * k
		draw_line(Vector2(dx, 0), Vector2(dx + (i - 1) * 1.5, -h * k), col, maxf(1.0, 2.0 * k))
		if stage == 3:
			draw_circle(Vector2(dx + (i - 1) * 1.5, -h * k), 1.8 * k, Color(1.0, 0.9, 0.45))
