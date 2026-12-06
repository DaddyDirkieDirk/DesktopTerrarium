extends Node2D
## Draws the front glass panes on top of the plants and creatures.


func _draw() -> void:
	get_parent().draw_front(self)
