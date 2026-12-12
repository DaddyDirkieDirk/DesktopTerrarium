shader_type canvas_item;
// The island's own drawing (ground tiles, grass fill): the seasonal palette swap, see season.gdshaderinc.
#include "res://shaders/season.gdshaderinc"

void fragment() {
	COLOR.rgb = season_swap(COLOR.rgb);
}
