shader_type spatial;
render_mode blend_mix, cull_disabled, specular_disabled;

uniform vec4 shallow_color : source_color = vec4(0.05, 0.34, 0.54, 0.78);
uniform vec4 deep_color : source_color = vec4(0.0, 0.08, 0.3, 0.96);
uniform float wave_height = 0.09;
uniform float wave_speed = 1.1;

vec3 wave_normal(vec2 p) {
	float t = TIME * wave_speed;
	float a = sin(p.x * 0.11 + t) * 0.5 + sin(p.y * 0.13 - t * 1.3) * 0.35 + sin((p.x + p.y) * 0.05 + t * 0.6) * 0.4;
	float b = sin(p.x * 0.23 - t * 1.7) * 0.35 + sin(p.y * 0.19 + t) * 0.3;
	return normalize(vec3(a * 0.14, 1.0, b * 0.14));
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float t = TIME * wave_speed;
	VERTEX.y += (sin(wp.x * 0.11 + t) + sin(wp.z * 0.13 - t * 1.3) + sin((wp.x + wp.z) * 0.05 + t * 0.6)) * wave_height * 0.33;
}

void fragment() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 n = wave_normal(wp.xz);
	NORMAL = normalize((VIEW_MATRIX * vec4(n.x, n.y, n.z, 0.0)).xyz);
	float fresnel = pow(1.0 - clamp(dot(normalize(VIEW), NORMAL), 0.0, 1.0), 3.0);
	vec3 col = mix(shallow_color.rgb, deep_color.rgb, clamp(0.5 + fresnel * 0.8, 0.0, 1.0));
	ALBEDO = col;
	EMISSION = col * 0.32;
	ALPHA = mix(shallow_color.a, deep_color.a, fresnel * 0.7 + 0.3);
	ROUGHNESS = 0.6;
}
