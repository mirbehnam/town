shader_type spatial;
render_mode cull_disabled, diffuse_burley;

uniform sampler2D albedo : source_color;
uniform float wave_strength = 0.16;

void vertex() {
	float edge = clamp(UV.x, 0.0, 1.0);
	float w = sin(UV.x * 7.0 - TIME * 4.5) * 0.5 + sin(UV.y * 4.0 + TIME * 2.7) * 0.25;
	VERTEX.z += w * edge * edge * wave_strength * 6.0;
	VERTEX.y += sin(TIME * 1.6 + UV.x * 5.0) * 0.02 * edge;
}

void fragment() {
	ALBEDO = texture(albedo, UV).rgb;
	ROUGHNESS = 0.88;
	METALLIC = 0.0;
}
