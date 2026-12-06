shader_type canvas_item;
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

uniform float sway_amount = 1.0;
uniform float sway_height = 14.0;
// Extra per-node scale; the game leaves this at 1 (a future per-type tweak).
uniform float push_scale = 1.0;

void vertex() {
	vec2 origin = MODEL_MATRIX[3].xy;
	float weight = clamp(-VERTEX.y / sway_height, 0.0, 1.5) * step(0.5, COLOR.a);

	// The gust crest travels along the wind direction.
	float along = dot(origin, wind_dir) / wind_gust_wavelength;
	float crest = 0.5 + 0.5 * sin(6.2831853 * (along - wind_time * wind_gust_speed / wind_gust_wavelength));
	float gust = crest * crest * crest;

	// Breeze that slowly swells and fades, plus a flutter that differs per node.
	float swell = 0.8 + 0.2 * sin(wind_time * 0.21);
	float phase = origin.x * 0.071 + origin.y * 0.113;
	float flutter = sin(wind_time * wind_flutter_speed + phase);

	float strength = wind_base * swell * (1.0 + 0.3 * flutter) + wind_gust * gust;
	VERTEX.x += wind_dir.x * strength * wind_sway_pixels * sway_amount * weight * push_scale;
	VERTEX.y += wind_dir.y * strength * wind_sway_pixels * sway_amount * weight * 0.5 * push_scale;
}
