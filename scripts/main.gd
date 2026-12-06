extends Node

const NIGHT_BG := Color(0.07, 0.09, 0.18)
const DAY_BG := Color(0.72, 0.87, 0.90)
const NIGHT_TINT := Color(0.5, 0.55, 0.8)

@onready var _terrarium: Terrarium = $Terrarium
@onready var _hud: Node = $HUD
@onready var _background: ColorRect = $Background/Color
@onready var _modulate: CanvasModulate = $CanvasModulate
@onready var _desktop: Node = $DesktopMode


func _ready() -> void:
	_hud.setup(_terrarium)
	SaveSystem.terrarium = _terrarium
	_desktop.setup(_terrarium, _hud, _background)
	var loaded := SaveSystem.load_game()
	_desktop.place_window(SaveSystem.window_pos)
	if not loaded:
		_terrarium.seed_starter()
		_hud.show_toast("Welcome! Drag a plant or critter from the bar below into the terrarium.")
	_process(0.0)


func _process(_delta: float) -> void:
	_background.color = NIGHT_BG.lerp(DAY_BG, TimeSystem.daylight())
	_modulate.color = NIGHT_TINT.lerp(Color.WHITE, clampf(TimeSystem.light_level() * 1.4, 0.0, 1.0))
