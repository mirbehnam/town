shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
// Scanned human head material. It keeps the original albedo texture and
// discards only the two painted eye surfaces in object space so the animated
// eyeballs and eyelids can sit inside the sculpted sockets.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform vec3 tint : source_color = vec3(1.0, 1.0, 1.0);
uniform float roughness_value = 0.78;
uniform float specular_value = 0.32;
// xy = eye centre in head model space, zw = half extents of the eye opening.
uniform vec4 eye_left = vec4(0.0368, 0.1474, 0.0088, 0.0060);
uniform vec4 eye_right = vec4(-0.0316, 0.1504, 0.0092, 0.0060);

varying vec3 obj_pos;

void vertex() {
	obj_pos = VERTEX;
}

float eye_hole(vec3 p, vec4 eye) {
	if (p.z < 0.040 || p.z > 0.100) {
		return 0.0;
	}
	vec2 d = (p.xy - eye.xy) / eye.zw;
	return 1.0 - smoothstep(0.82, 1.0, dot(d, d));
}

void fragment() {
	if (eye_hole(obj_pos, eye_left) > 0.2 || eye_hole(obj_pos, eye_right) > 0.2) {
		discard;
	}
	ALBEDO = texture(albedo_tex, UV).rgb * tint;
	ROUGHNESS = roughness_value;
	SPECULAR = specular_value;
	METALLIC = 0.0;
}
