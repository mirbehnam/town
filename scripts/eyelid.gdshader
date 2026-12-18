shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
// Eyelid cap that borrows a smooth skin patch from the scanned head albedo so
// the lids match the face colour/texture. UV.y runs 0 (lid root, hidden) to 1
// (lid edge); the edge gets a soft darker lash line.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 skin_color : source_color = vec3(0.77, 0.51, 0.40);
uniform vec3 skin_shadow : source_color = vec3(0.62, 0.38, 0.30);
uniform vec3 lash_color : source_color = vec3(0.10, 0.07, 0.055);
uniform float lash_strength = 0.92;
// A clean skin area of the scan atlas (cheek) used as the lid texture.
uniform vec2 skin_patch_center = vec2(0.486, 0.346);
uniform vec2 skin_patch_size = vec2(0.044, 0.044);

void fragment() {
	float t = clamp(UV.y, 0.0, 1.0);
	vec2 patch_uv = skin_patch_center + (UV - vec2(0.5, 0.5)) * skin_patch_size;
	vec3 skin = texture(albedo_tex, patch_uv).rgb * vec3(0.88, 0.77, 0.71);
	// Slight vertical shading: darker in the crease/root, warmer at the edge.
	vec3 col = mix(skin * vec3(0.86, 0.82, 0.80), skin, smoothstep(0.0, 0.55, t));
	col = mix(col, skin * vec3(1.02, 0.95, 0.93), smoothstep(0.55, 0.88, t) * 0.25);
	float lash = smoothstep(0.86, 0.975, t);
	col = mix(col, lash_color, lash * lash_strength);
	float band = smoothstep(0.80, 0.875, t) * (1.0 - smoothstep(0.865, 0.95, t));
	col = mix(col, skin_shadow * 0.92, band * 0.38);
	ALBEDO = col;
	ROUGHNESS = 0.78;
	SPECULAR = 0.26;
	METALLIC = 0.0;
}
