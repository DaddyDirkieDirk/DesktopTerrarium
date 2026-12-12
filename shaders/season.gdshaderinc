// Seasonal palette swap (Phase 9), shared by the ground and the weeds. The island's greens are replaced by a four-colour ramp for the
// season (set by the Seasons autoload on a season change, never per frame). Stepped, never blended: pixel-crisp.
global uniform float season_on;
global uniform vec3 season_ramp0;
global uniform vec3 season_ramp1;
global uniform vec3 season_ramp2;
global uniform vec3 season_ramp3;

vec3 season_swap(vec3 c) {
	if (season_on < 0.5 || c.g <= c.r + 0.04 || c.g <= c.b + 0.04) {
		return c;  // no swap, or not a green pixel (flowers, stone, cliffs keep their colours)
	}
	float lum = dot(c, vec3(0.299, 0.587, 0.114));
	int i = int(floor(clamp((lum - 0.30) / 0.40, 0.0, 0.999) * 4.0));
	if (i == 0) { return season_ramp0; }
	if (i == 1) { return season_ramp1; }
	if (i == 2) { return season_ramp2; }
	return season_ramp3;
}
