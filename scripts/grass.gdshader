shader_type spatial;
render_mode blend_mix, cull_disabled, diffuse_lambert, specular_disabled;

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_disable;
uniform float sway_strength = 0.09;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float phase = wp.x * 0.35 + wp.z * 0.28;
	float sway = (sin(TIME * 1.7 + phase) + 0.5 * sin(TIME * 3.1 + phase * 1.7)) * sway_strength * UV.y * UV.y;
	VERTEX.x += sway;
	VERTEX.z += sway * 0.6;
}

void fragment() {
	vec4 tex = texture(albedo_texture, UV);
	// Screen-door distance fade: tufts dissolve past ~140 m instead of
	// shimmering (standard foliage LOD trick without real LOD meshes).
	float view_dist = length(VERTEX);
	float fade = clamp(1.0 - smoothstep(70.0, 160.0, view_dist), 0.0, 1.0);
	float hash = fract(sin(dot(FRAGCOORD.xy, vec2(12.9898, 78.233))) * 43758.5453);
	if (tex.a < 0.35 || hash > fade) {
		discard;
	}
	ALBEDO = tex.rgb * COLOR.rgb;
	ROUGHNESS = 1.0;
}
