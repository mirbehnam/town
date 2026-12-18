shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
// Procedural eyeball: object-space +Z is the forward gaze direction, so
// rotating the eyeball node moves the iris/pupil naturally inside the lids.

uniform vec3 sclera_color : source_color = vec3(0.58, 0.54, 0.51);
uniform vec3 sclera_edge : source_color = vec3(0.46, 0.33, 0.30);
uniform vec3 iris_color : source_color = vec3(0.24, 0.166, 0.088);
uniform vec3 iris_dark : source_color = vec3(0.085, 0.058, 0.032);
uniform vec3 pupil_color : source_color = vec3(0.012, 0.010, 0.008);
uniform float iris_edge = 0.305;
uniform float pupil_edge = 0.102;

varying vec3 eye_dir;

void vertex() {
	eye_dir = normalize(VERTEX);
}

float hash11(float n) {
	return fract(sin(n * 12.9898) * 43758.5453);
}

void fragment() {
	vec3 d = normalize(eye_dir);
	float ang = acos(clamp(d.z, -1.0, 1.0));
	float r = ang / (PI * 0.5);
	float side = clamp(abs(d.x), 0.0, 1.0);
	// Sclera: slightly pinker toward the corners and the rim.
	vec3 col = mix(sclera_color, sclera_edge, smoothstep(0.35, 0.92, r) * 0.38);
	col = mix(col, sclera_edge, smoothstep(0.30, 0.75, side) * 0.28 * smoothstep(0.28, 0.55, r));
	// Subtle veins on the outer sclera.
	float veins = smoothstep(0.55, 0.85, r) * 0.10 * sin(atan(d.y, d.x) * 19.0 + r * 24.0);
	col = mix(col, sclera_edge * 0.82, clamp(veins, 0.0, 0.12));
	if (r < iris_edge) {
		float t = r / iris_edge;
		float theta = atan(d.y, d.x);
		float fibber = 0.5 + 0.5 * sin(theta * 23.0 + sin(t * 17.0) * 2.2);
		float fibber2 = 0.5 + 0.5 * sin(theta * 41.0 + 1.7 + t * 9.0);
		vec3 iris = mix(iris_color * 1.12, iris_dark, smoothstep(0.42, 1.0, t));
		iris *= 0.80 + 0.32 * fibber + 0.10 * fibber2 * (1.0 - t);
		// Warm central collarette.
		iris = mix(iris_color * 1.28, iris, smoothstep(0.08, 0.55, t));
		// Dark limbal ring at the iris edge.
		iris = mix(iris, iris_dark * 0.55, smoothstep(0.80, 1.0, t));
		col = iris;
		float pupil = 1.0 - smoothstep(pupil_edge * 0.86, pupil_edge, r);
		col = mix(col, pupil_color, pupil);
	}
	ALBEDO = col;
	ROUGHNESS = 0.16;
	SPECULAR = 0.56;
	METALLIC = 0.0;
}
