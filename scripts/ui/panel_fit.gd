class_name PanelFit
extends RefCounted
## Keeps a centred HUD panel inside the window. The HUD works in window pixels, so at the 1x window size
## (400x336) a wide or tall panel would be cut off. `wrap` puts the panel's content in a scroll area whose
## size is the content's wanted size, but never more than the window leaves room for.

const MARGIN := 12.0


static func wrap(panel: PanelContainer, want_width: float) -> void:
	var content: Control = panel.get_child(0)
	panel.remove_child(content)
	panel.custom_minimum_size = Vector2.ZERO
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(content)
	var fit := func() -> void:
		var root := panel.get_parent() as Control
		if root == null or not panel.visible:
			return
		var spare := panel.get_theme_stylebox("panel").get_minimum_size() + Vector2(MARGIN, MARGIN) * 2.0
		var avail := root.size - spare
		var size := Vector2(minf(want_width, avail.x), minf(content.get_combined_minimum_size().y, avail.y))
		if scroll.custom_minimum_size != size:
			scroll.custom_minimum_size = size
	panel.visibility_changed.connect(fit.call_deferred)
	content.minimum_size_changed.connect(fit.call_deferred)
