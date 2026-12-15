shader_type canvas_item;
// Cloud shadow: two layers of seamless noise scrolling over the island all the time. The node only
// draws the land tiles in white (so the sky and the desktop behind the window are never tinted);
// everything else happens here on the GPU: TIME moves the noise, so there is no script work per frame.
// The weather changes only three numbers: cover (how much of the noise is cloud), strength (how dark)
// and speed (how fast it drifts).

uniform sampler2D noise_tex : repeat_enable, filter_linear;
uniform float cover = 0.3;            // 0 = clear sky .. 1 = overcast
uniform float strength = 0.3;         // darkest alpha
uniform float speed = 1.0;            // 0 = frozen (motion Off), 1 = normal drift
uniform vec2 drift = vec2(1.0, 0.2);  // island-local direction of travel (unit)
uniform float scale = 150.0;          // pixels per noise tile, big layer
uniform float bands = 4.0;            // soft edge in this many steps (pixel-art look); 0 = smooth
uniform float softness = 0.2;

// Building sprites that stick out above the land are drawn by a second node (skip_land = true): where the land tiles already carry
// the shadow (land_mask = 1) those pixels are skipped, so the shadow is not laid on twice.
uniform bool skip_land = false;
uniform sampler2D land_mask : filter_nearest;
uniform vec2 mask_origin = vec2(0.0);
uniform vec2 mask_size = vec2(1.0);

varying vec2 local;

void vertex() {
	local = VERTEX;
}

void fragment() {
	// Ground is drawn squashed 2:1, so the clouds are too.
	vec2 p = vec2(local.x, local.y * 2.0);
	vec2 d = vec2(drift.x, drift.y * 2.0);
	float t = TIME * speed;
	float n1 = texture(noise_tex, p / scale + d * t * 6.0 / scale).r;
	float n2 = texture(noise_tex, p / (scale * 0.45) + vec2(0.37, 0.61) + d * t * 9.0 / (scale * 0.45)).r;
	float n = n1 * 0.68 + n2 * 0.32;
	float edge = mix(0.72, 0.36, clamp(cover, 0.0, 1.0));
	float a = smoothstep(edge, edge + softness, n);
	if (bands > 0.0) {
		a = floor(a * bands + 0.5) / bands;
	}
	if (a <= 0.0) {
		discard;
	}
	if (skip_land) {
		vec2 m = (local - mask_origin) / mask_size;
		if (m.x >= 0.0 && m.y >= 0.0 && m.x < 1.0 && m.y < 1.0 && texture(land_mask, m).r > 0.5) {
			discard;
		}
	}
	COLOR = vec4(0.05, 0.08, 0.2, a * strength * texture(TEXTURE, UV).a);
}
