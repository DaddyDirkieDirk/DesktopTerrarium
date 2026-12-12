shader_type canvas_item;
#include "res://shaders/season.gdshaderinc"
// Wind sway for grass, flowers and light foliage.
//
// Needs no texture and no UV: a vertex's weight is its height above the node's origin
// (-VERTEX.y), so the base (origin) stays put and the tip moves most. Real sprites must
// therefore have their node origin (pivot) at the plant's base, with the plant growing
// upwards (negative y) from it.
// Vertices with alpha < 0.5 (ground shadows) do not move.
// The phase comes from the node's world position, so neighbours are out of step.

global uniform vec2 wind_dir;
global uniform float wind_time;
global uniform float wind_base;
global uniform float wind_gust;
global uniform float wind_gust_speed;
global uniform float wind_gust_wavelength;
global uniform float wind_flutter_speed;
global uniform float wind_sway_pixels;
// 1.0 = move in whole pixels of the game canvas (crisp, stepped); 0.0 = smooth sub-pixel motion.
global uniform float wind_snap;

// Walk-through reaction. push_map is a tiny data texture shared by everything (no per-node
// parameters exist in 2D): for tile (x, y), texel (2x, y) = (touch time, push dir x, dir y,
// strength) and texel (2x+1, y) = (mover x, y) in island pixels. Written only when something
// enters a tile; the shader works out the damped wobble from the current time.
global uniform sampler2D push_map;
global uniform vec2 island_origin;
global uniform float island_scale;
global uniform vec2 push_tile;
global uniform float push_pixels;
global uniform float push_freq;
global uniform float push_damping;
global uniform float push_duration;
global uniform float push_radius;
global uniform float push_wind_bend;

uniform float sway_amount = 1.0;
uniform float sway_height = 14.0;
// How strongly this kind reacts to movers (0 = not at all).
uniform float push_scale = 0.0;

void vertex() {
	vec2 origin = MODEL_MATRIX[3].xy;
	float weight = clamp(-VERTEX.y / sway_height, 0.0, 1.5) * step(0.5, COLOR.a);

	// The gust crest travels along the wind direction.
	float along = dot(origin, wind_dir) / wind_gust_wavelength;
	float crest = 0.5 + 0.5 * sin(6.2831853 * (along - wind_time * wind_gust_speed / wind_gust_wavelength));
	float gust = crest * crest * crest;

	// Breeze that slowly swells and fades, plus a flutter that differs per node.
	float swell = 0.8 + 0.2 * sin(wind_time * 0.21);
	float tile_u = 32.0 / 88.0;  // the flutter was tuned at 32 px tiles; keep it the same in pixels whatever the tile size
	float phase = (origin.x * 0.071 + origin.y * 0.113) / tile_u;
	float flutter = sin(wind_time * wind_flutter_speed + phase);

	float strength = wind_base * swell * (1.0 + 0.3 * flutter) + wind_gust * gust;
	vec2 offset = wind_dir * strength * wind_sway_pixels * sway_amount * weight;
	offset.y *= 0.5;

	int grid = textureSize(push_map, 0).y;  // rows = Tuning.GRID
	if (push_scale > 0.0 && weight > 0.0) {
		vec2 lp = (origin - island_origin) / island_scale;  // island-local pixels
		float a = lp.x / (push_tile.x * 0.5);
		float b = lp.y / (push_tile.y * 0.5);
		ivec2 cell = ivec2(int(floor((a + b) * 0.5 + 0.5)), int(floor((b - a) * 0.5 + 0.5)));
		if (cell.x >= 0 && cell.y >= 0 && cell.x < grid && cell.y < grid) {
			vec4 hit = texelFetch(push_map, ivec2(cell.x * 2, cell.y), 0);
			float t = wind_time - hit.x;
			if (t > 0.0 && t < push_duration) {
				vec2 mover = texelFetch(push_map, ivec2(cell.x * 2 + 1, cell.y), 0).xy;
				float fall = 1.0 - smoothstep(0.0, push_radius, distance(lp, mover));
				float wobble = exp(-push_damping * t) * sin(6.2831853 * push_freq * t);
				vec2 dir = normalize(hit.yz + wind_dir * push_wind_bend + vec2(0.0001));
				offset += dir * vec2(1.0, 0.5) * (hit.w * fall * wobble * push_pixels * push_scale * weight);
			}
		}
	}
	// Offsets are in canvas pixels (one pixel = 1/window-scale of a screen pixel), so rounding them
	// keeps the art on the pixel grid. Tuning.WIND_SNAP_PIXELS picks stepped or smooth.
	offset = mix(offset, round(offset), wind_snap);
	VERTEX += offset;
}

// Seasonal palette swap for the greens (see season.gdshaderinc).
void fragment() {
	COLOR.rgb = season_swap(COLOR.rgb);
}
