shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, filter_linear_mipmap;
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.26;
uniform float ca_strength : hint_range(0.0, 0.02) = 0.0035;
uniform float grain_strength : hint_range(0.0, 0.05) = 0.014;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 dir = uv - vec2(0.5);
	float r2 = dot(dir, dir);

	// Subtle edge chromatic aberration matching React's GradeShader.
	vec2 ca = dir * r2 * ca_strength;
	vec3 col;
	col.r = textureLod(screen_texture, clamp(uv + ca, vec2(0.0), vec2(1.0)), 0.0).r;
	col.g = textureLod(screen_texture, uv, 0.0).g;
	col.b = textureLod(screen_texture, clamp(uv - ca, vec2(0.0), vec2(1.0)), 0.0).b;

	// Natural cinematic vignette.
	float vig = smoothstep(0.84, 0.22, length(dir));
	col *= mix(1.0 - vignette_strength, 1.0, vig);

	// Gentle filmic contrast & desert saturation.
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	col = mix(vec3(lum), col, 1.06);
	col = (col - 0.5) * 1.04 + 0.5;

	// Warm golden highlights / subtle cool shadow split-tone.
	col += vec3(0.018, 0.007, -0.012) * smoothstep(0.45, 1.0, lum);
	col += vec3(-0.01, 0.0, 0.015) * smoothstep(0.32, 0.0, lum);

	// Fine animated film grain.
	float grain = hash21(uv * vec2(1920.0, 1080.0) + fract(TIME) * 431.0) - 0.5;
	col += grain * grain_strength;

	COLOR = vec4(clamp(col, 0.0, 1.0), 1.0);
}
