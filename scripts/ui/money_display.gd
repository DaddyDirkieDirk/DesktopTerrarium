class_name MoneyDisplay
extends HBoxContainer
## The money number: a coin icon plus the amount. ONE small component driven by ONE data entry (`money` in content/ui/book.json:
## slot, icon, color), so it can be moved or restyled without touching code. Updates from Economy.money_changed only, and only
## while it is in the tree.

var _label := Label.new()
var _icon := TextureRect.new()


func configure(cfg: Dictionary) -> void:
	_icon.texture = Content.coin_icon() if str(cfg.get("icon", "coin")) == "coin" and Content.coin_icon() != null else BookTheme.tex(str(cfg.get("icon", "coin")))
	_icon.stretch_mode = TextureRect.STRETCH_KEEP
	_icon.custom_minimum_size = Vector2(16, 16)
	_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var col: Array = cfg.get("color", [])
	if col.size() >= 3:
		_label.add_theme_color_override("font_color", Color(float(col[0]), float(col[1]), float(col[2])))
	add_theme_constant_override("separation", 2)
	add_child(_icon)
	add_child(_label)
	_show_money(Economy.money)


func _enter_tree() -> void:
	if not Economy.money_changed.is_connected(_show_money):
		Economy.money_changed.connect(_show_money)
	_show_money(Economy.money)


func _exit_tree() -> void:
	if Economy.money_changed.is_connected(_show_money):
		Economy.money_changed.disconnect(_show_money)


func _show_money(money: int) -> void:
	_label.text = str(money)
