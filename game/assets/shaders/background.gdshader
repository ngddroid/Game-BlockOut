// Cubie Gates - animated world background: gradient, drifting bokeh, floating cube silhouettes.
shader_type canvas_item;
render_mode unshaded;

// smoothstep that is well defined when e0 > e1 (GLSL leaves that undefined; some mobile GPUs differ)
float sstep(float e0, float e1, float x) {
	float t = clamp((x - e0) / (e1 - e0), 0.0, 1.0);
	return t * t * (3.0 - 2.0 * t);
}

uniform vec4 top_color : source_color = vec4(0.22, 0.10, 0.55, 1.0);
uniform vec4 bottom_color : source_color = vec4(0.55, 0.16, 0.62, 1.0);
uniform vec4 accent_a : source_color = vec4(1.0, 0.45, 0.8, 1.0);
uniform vec4 accent_b : source_color = vec4(0.35, 0.85, 1.0, 1.0);
uniform float aspect = 0.5625;      // width / height
uniform float cube_amt = 0.6;
uniform float bokeh_amt = 0.7;
uniform float rays = 0.25;
uniform float speed = 1.0;

// bokeh layout, precomputed (x, y phase, rise speed, radius) - avoids 45 hash/sin calls per pixel
const vec4 BOKEH[9] = vec4[9](
	vec4(0.6680, 0.9835, 0.0147, 0.0510),
	vec4(0.3398, 0.2417, 0.0162, 0.0763),
	vec4(0.2902, 0.9031, 0.0150, 0.0440),
	vec4(0.9185, 0.3744, 0.0210, 0.0626),
	vec4(0.0822, 0.3401, 0.0182, 0.0814),
	vec4(0.4535, 0.1987, 0.0211, 0.0550),
	vec4(0.6496, 0.4495, 0.0189, 0.0913),
	vec4(0.6674, 0.8910, 0.0132, 0.1268),
	vec4(0.7537, 0.9095, 0.0204, 0.0757)
);
const float BOKEH_MIX[9] = float[9](0.8429, 0.4105, 0.8216, 0.9719, 0.5047, 0.3684, 0.5731, 0.6866, 0.9631);

float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }

float sd_round_box(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + r;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

mat2 rot(float a) { float c = cos(a); float s = sin(a); return mat2(vec2(c, s), vec2(-s, c)); }

void fragment() {
	vec2 uv = UV;
	float t = TIME * speed;
	vec3 col = mix(top_color.rgb, bottom_color.rgb, sstep(0.0, 1.0, uv.y));
	// soft radial light from the top centre
	vec2 c = vec2(0.5, 0.18);
	vec2 d = (uv - c) * vec2(aspect, 1.0);
	float ang = atan(d.y, d.x);
	float ray = 0.5 + 0.5 * sin(ang * 12.0 + t * 0.25);
	col += accent_b.rgb * exp(-length(d) * 2.6) * 0.22;
	col += vec3(1.0) * ray * exp(-length(d) * 1.6) * rays * 0.18;

	vec2 p = uv * vec2(aspect, 1.0);
	// bokeh circles
	for (int i = 0; i < 9; i++) {
		vec4 k = BOKEH[i];
		vec2 cp = vec2(k.x * aspect + sin(t * 0.3 + float(i)) * 0.03, fract(k.y - t * k.z));
		float b = sstep(k.w, k.w * 0.55, length(p - cp));
		col = mix(col, mix(accent_a.rgb, accent_b.rgb, BOKEH_MIX[i]), b * 0.13 * bokeh_amt);
	}
	// floating rounded cubes (outlines)
	vec2 g = p * 4.2 + vec2(0.0, -t * 0.08);
	vec2 id = floor(g);
	vec2 f = fract(g) - 0.5;
	float h = hash(id);
	if (h > 0.55) {
		f = rot(t * 0.2 * (h - 0.75) * 4.0 + h * 6.28) * f;
		float sz = 0.13 + 0.12 * fract(h * 7.0);
		float bd = sd_round_box(f, vec2(sz), sz * 0.35);
		float ring = sstep(0.018, 0.0, abs(bd)) ;
		float fill = sstep(0.01, -0.01, bd);
		vec3 cc = mix(accent_a.rgb, accent_b.rgb, fract(h * 13.0));
		col = mix(col, cc, (fill * 0.06 + ring * 0.16) * cube_amt);
	}
	// vignette
	float v = sstep(1.25, 0.35, length((uv - vec2(0.5, 0.45)) * vec2(1.0, 0.8)));
	col *= mix(0.72, 1.0, v);
	COLOR = vec4(col, 1.0);
}
