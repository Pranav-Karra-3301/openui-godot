shader_type canvas_item;
// Lightweight OpenUI diagonal shimmer wave shader for rounded placeholder cards
// and skeleton loaders. Works cleanly on both GL Compatibility and Forward Plus.
// Set `speed = 0.0` to respect a static / reduced-motion `animate = false` toggle.

uniform vec4 base_color : source_color = vec4(0.094, 0.094, 0.110, 1.0);
uniform vec4 highlight_color : source_color = vec4(0.165, 0.165, 0.195, 1.0);
uniform float speed : hint_range(0.0, 10.0) = 1.4;
uniform float band_width : hint_range(0.05, 1.0) = 0.34;
uniform float angle : hint_range(-1.57, 1.57) = 0.35;
uniform float pause_ratio : hint_range(0.0, 2.0) = 0.45;

void fragment() {
	// Preserve anti-aliased rounded StyleBoxFlat / Control alpha mask in COLOR.a
	float shape_alpha = COLOR.a;
	vec4 out_col = base_color;

	if (speed > 0.0001) {
		float s = sin(angle);
		float c = cos(angle);
		float proj = UV.x * c + UV.y * s;

		float span = 1.0 + abs(s) + band_width * 2.0 + pause_ratio;
		float phase = fract(TIME * speed * 0.45) * span - band_width;
		float dist = abs(proj - phase) / max(band_width, 0.001);
		float wave = smoothstep(1.0, 0.0, dist);
		wave = wave * wave * (3.0 - 2.0 * wave);
		out_col = mix(base_color, highlight_color, wave);
	}

	COLOR = vec4(out_col.rgb, out_col.a * shape_alpha);
}
