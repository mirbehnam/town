shader_type sky;

uniform vec3 sun_dir = vec3(-0.55, 0.3, 0.78);
uniform vec3 zenith_color : source_color = vec3(0.095, 0.31, 0.56);
uniform vec3 mid_sky_color : source_color = vec3(0.32, 0.55, 0.76);
uniform vec3 horizon_color : source_color = vec3(0.95, 0.72, 0.48);
uniform vec3 sun_color : source_color = vec3(1.0, 0.84, 0.58);
uniform vec3 cloud_shadow : source_color = vec3(0.52, 0.45, 0.52);
uniform vec3 cloud_lit : source_color = vec3(1.0, 0.89, 0.76);
uniform vec3 moon_dir = vec3(0.0, 1.0, 0.0);
uniform float night_amount = 0.0;
uniform float clouds = 1.0;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

vec2 grad2(vec2 p) {
	float a = hash21(p) * 6.2831853;
	return vec2(cos(a), sin(a));
}

// Smooth 2D gradient noise avoids grid-aligned ridges even under oblique horizon projection.
float gnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	float a = dot(grad2(i), f);
	float b = dot(grad2(i + vec2(1.0, 0.0)), f - vec2(1.0, 0.0));
	float c = dot(grad2(i + vec2(0.0, 1.0)), f - vec2(0.0, 1.0));
	float d = dot(grad2(i + vec2(1.0, 1.0)), f - vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y) * 0.5 + 0.5;
}

float fbm5(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	mat2 rot = mat2(vec2(1.6, 1.2), vec2(-1.2, 1.6));
	for (int i = 0; i < 5; i++) {
		v += a * gnoise(p);
		p = rot * p;
		a *= 0.5;
	}
	return v;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float h = max(dir.y, 0.0);

	// Three-stop golden-hour sky: warm sunset horizon -> clear cerulean -> deep zenith.
	vec3 col = mix(horizon_color, mid_sky_color, smoothstep(0.0, 0.28, h));
	col = mix(col, zenith_color, smoothstep(0.18, 0.78, h));
	col = mix(col, horizon_color, exp(-h * 11.0) * 0.45);

	vec3 sd3 = normalize(sun_dir);
	float sd = max(dot(dir, sd3), 0.0);
	col += sun_color * pow(sd, 4.0) * 0.07;
	col += sun_color * pow(sd, 24.0) * 0.22;
	col += sun_color * pow(sd, 240.0) * 0.85;
	float disc = smoothstep(0.99982, 0.99993, sd);
	col += sun_color * disc * 3.0;

	vec3 flat_dir = normalize(vec3(dir.x, 0.0, dir.z));
	vec3 flat_sun = normalize(vec3(sd3.x, 0.0, sd3.z));
	float sun_azimuth = max(dot(flat_dir, flat_sun), 0.0);
	col += sun_color * pow(sun_azimuth, 4.0) * exp(-h * 5.5) * 0.26;

	// Moon disc plus a procedural star field, visible only after sunset.
	vec3 md3 = normalize(moon_dir);
	float md = max(dot(dir, md3), 0.0);
	float moon = smoothstep(0.99955, 0.99976, md);
	col += vec3(0.82, 0.87, 1.0) * moon * night_amount * 2.6;
	col += vec3(0.5, 0.62, 0.92) * pow(md, 280.0) * night_amount * 0.4;

	vec2 star_uv = vec2(atan(dir.z, dir.x) * 92.0, dir.y * 270.0);
	vec2 star_cell = floor(star_uv);
	float star_hash = hash21(star_cell);
	vec2 star_local = fract(star_uv) - 0.5;
	float star_shape = 1.0 - smoothstep(0.05, 0.2, length(star_local));
	float star = step(0.9935, star_hash) * star_shape * smoothstep(0.02, 0.12, dir.y);
	float twinkle = 0.72 + 0.28 * sin(TIME * 2.2 + star_hash * 43.0);
	col += vec3(0.9, 0.94, 1.0) * star * twinkle * night_amount * 1.25;

	if (clouds > 0.5) {
		vec2 cuv = dir.xz / (dir.y + 0.16);
		vec2 wind = vec2(TIME * 0.004, TIME * 0.0014);
		vec2 warp = vec2(fbm5(cuv * 0.28 + wind), fbm5(cuv * 0.28 - wind + 4.2)) - 0.5;

		float mass = fbm5(cuv * 0.42 + warp * 0.65 + wind);
		float detail = fbm5(cuv * 1.15 + warp * 0.4 + wind * 1.4 + 3.7);
		float cumulus = smoothstep(0.50, 0.78, mass * 0.78 + detail * 0.22);

		float cirrus = fbm5(vec2(cuv.x * 0.45, cuv.y * 0.95) + warp * 0.7 + wind * 1.9 + 11.0);
		cirrus = smoothstep(0.56, 0.84, cirrus) * 0.36;

		float mask = clamp(cumulus + cirrus, 0.0, 1.0);
		mask *= smoothstep(0.03, 0.16, dir.y);
		mask *= 1.0 - smoothstep(0.58, 0.96, dir.y) * 0.42;

		float sun_side = clamp(sd * 1.5 + 0.2, 0.0, 1.0);
		float crest = smoothstep(0.42, 0.85, detail);
		vec3 cloud_col = mix(cloud_shadow, cloud_lit, clamp(sun_side * 0.7 + crest * 0.4, 0.0, 1.0));
		cloud_col += sun_color * pow(sd, 10.0) * 0.65 * (1.0 - cumulus * 0.5);
		col = mix(col, cloud_col, mask * 0.88);
		col += sun_color * disc * mask * 1.4;
	}

	col += (hash21(FRAGCOORD.xy + TIME) - 0.5) * 0.005;
	COLOR = col;
}
