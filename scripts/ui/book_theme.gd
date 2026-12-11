class_name BookTheme
extends RefCounted
## The look of the book: ONE theme built from the pixel font (art/ui/fonts, SIL OFL) and the placeholder art in res://art/ui.
## Everything is sized in game pixels (the book is magnified by the window scale, nearest-neighbour), so any art or font size
## can be swapped without touching the layout code. Missing art falls back to flat boxes.

const INK := Color(0.24, 0.17, 0.1)
const INK_SOFT := Color(0.24, 0.17, 0.1, 0.7)
const GOOD := Color(0.15, 0.45, 0.2)
const BAD := Color(0.6, 0.2, 0.15)
const FONT_PATH := "res://art/ui/fonts/PixelifySans.ttf"


static func tex(name: String) -> Texture2D:
	var path := "res://art/ui/%s.png" % name
	return load(path) as Texture2D if ResourceLoader.exists(path) else null


static func box(name: String, margin: int, tint := Color.WHITE) -> StyleBox:
	var t := tex(name)
	if t == null:
		var f := StyleBoxFlat.new()
		f.bg_color = Color(0.85, 0.78, 0.6) * tint
		f.set_border_width_all(1)
		f.border_color = INK
		return f
	var sb := StyleBoxTexture.new()
	sb.texture = t
	sb.modulate_color = tint
	sb.texture_margin_left = margin
	sb.texture_margin_right = margin
	sb.texture_margin_top = margin
	sb.texture_margin_bottom = margin
	sb.content_margin_left = margin
	sb.content_margin_right = margin
	sb.content_margin_top = margin - 1
	sb.content_margin_bottom = margin - 1
	return sb


static func make(font_size: int) -> Theme:
	var th := Theme.new()
	if ResourceLoader.exists(FONT_PATH):
		var f := load(FONT_PATH) as FontFile
		f.antialiasing = TextServer.FONT_ANTIALIASING_NONE
		f.hinting = TextServer.HINTING_NONE
		f.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
		th.default_font = f
	th.default_font_size = font_size
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		th.set_color(c, "Label" if c == "font_color" else "Button", INK)
	th.set_color("font_disabled_color", "Button", INK_SOFT)
	th.set_constant("outline_size", "Label", 0)
	th.set_constant("line_spacing", "Label", 0)
	th.set_stylebox("normal", "Button", box("book_button", 4))
	th.set_stylebox("hover", "Button", box("book_button", 4, Color(1.1, 1.08, 1.0)))
	th.set_stylebox("pressed", "Button", box("book_button_pressed", 4))
	th.set_stylebox("disabled", "Button", box("book_button", 4, Color(0.8, 0.8, 0.8, 0.7)))
	th.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.24, 0.17, 0.1, 0.25)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.4, 0.62, 0.25)
	th.set_stylebox("background", "ProgressBar", bg)
	th.set_stylebox("fill", "ProgressBar", fill)
	th.set_constant("separation", "VBoxContainer", 2)
	th.set_constant("separation", "HBoxContainer", 3)
	# A thin scroll bar (the mouse wheel scrolls too).
	var grab := StyleBoxFlat.new()
	grab.bg_color = Color(0.48, 0.29, 0.16)
	var empty := StyleBoxEmpty.new()
	th.set_stylebox("scroll", "VScrollBar", empty)
	th.set_stylebox("grabber", "VScrollBar", grab)
	th.set_stylebox("grabber_highlight", "VScrollBar", grab)
	th.set_stylebox("grabber_pressed", "VScrollBar", grab)
	return th
