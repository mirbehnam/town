shader_type canvas_item;

uniform float damage : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec2 uv = UV;
	float d = distance(uv, vec2(0.5, 0.5));
	float edge = smoothstep(0.24, 0.74, d);
	float top_bottom = smoothstep(0.05, 0.32, uv.y) * smoothstep(1.05, 0.68, uv.y);
	float amount = clamp(edge * (0.55 + 0.45 * top_bottom), 0.0, 1.0);
	COLOR = vec4(0.62, 0.04, 0.02, amount * damage * 0.85);
}
