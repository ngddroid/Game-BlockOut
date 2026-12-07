// Cubie Gates - board tray: rounded union of floor cells, bevelled frame, recessed tiles.
shader_type canvas_item;
render_mode unshaded;

// smoothstep that is well defined when e0 > e1 (GLSL leaves that undefined; some mobile GPUs differ)
float sstep(float e0, float e1, float x) {
	float t = clamp((x - e0) / (e1 - e0), 0.0, 1.0);
	return t * t * (3.0 - 2.0 * t);
}

uniform sampler2D grid : filter_nearest, repeat_disable;  // R > 0.5 floor (walls count as floor)
uniform vec2 cells = vec2(6.0, 6.0);
uniform float pad = 0.6;            // rect padding around grid (cells)
uniform float frame_w = 0.32;       // frame thickness (cells)
uniform float corner = 0.42;
uniform float fillet = 0.28;

uniform vec4 frame_light : source_color = vec4(0.62, 0.45, 1.0, 1.0);
uniform vec4 frame_base : source_color = vec4(0.42, 0.27, 0.86, 1.0);
uniform vec4 frame_dark : source_color = vec4(0.24, 0.13, 0.55, 1.0);
uniform vec4 floor_a : source_color = vec4(0.17, 0.11, 0.38, 1.0);
uniform vec4 floor_b : source_color = vec4(0.20, 0.13, 0.43, 1.0);
uniform vec4 groove : source_color = vec4(0.10, 0.06, 0.25, 1.0);
uniform vec4 outline_color : source_color = vec4(0.07, 0.04, 0.17, 1.0);
uniform int pattern = 0;            // 0 none, 1 wood grain, 2 frost, 3 neon grid, 4 candy stripes, 5 gold sparkle
uniform float pattern_amt = 0.5;

bool on(int x, int y) {
	if (x < 0 || y < 0 || float(x) >= cells.x || float(y) >= cells.y) return false;
	return texelFetch(grid, ivec2(x, y), 0).r > 0.5;
}

// distance from a point in an empty cell to a neighbouring filled cell's facing side,
// a = distance across to that side, b = position along it, r0/r1 = side ends are rounded corners
float side_d(float a, float b, bool r0, bool r1, float rc) {
	if (r0 && b < rc) return length(vec2(a + rc, rc - b)) - rc;
	if (r1 && b > 1.0 - rc) return length(vec2(a + rc, b - (1.0 - rc))) - rc;
	return a;
}

float sdist(vec2 p, float rc, float rf) {
	int cx = int(floor(p.x));
	int cy = int(floor(p.y));
	vec2 f = p - vec2(float(cx), float(cy));
	bool L = on(cx - 1, cy);
	bool R = on(cx + 1, cy);
	bool U = on(cx, cy - 1);
	bool D = on(cx, cy + 1);
	bool UL = on(cx - 1, cy - 1);
	bool UR = on(cx + 1, cy - 1);
	bool DL = on(cx - 1, cy + 1);
	bool DR = on(cx + 1, cy + 1);
	if (on(cx, cy)) {
		float d = 10.0;
		if (!L) d = min(d, f.x);
		if (!R) d = min(d, 1.0 - f.x);
		if (!U) d = min(d, f.y);
		if (!D) d = min(d, 1.0 - f.y);
		if (L && U && !UL) d = min(d, length(f + vec2(rf)) - rf);
		if (R && U && !UR) d = min(d, length(f - vec2(1.0 + rf, -rf)) - rf);
		if (L && D && !DL) d = min(d, length(f - vec2(-rf, 1.0 + rf)) - rf);
		if (R && D && !DR) d = min(d, length(f - vec2(1.0 + rf)) - rf);
		if (!L && !U) { vec2 q = vec2(rc) - f; if (q.x > 0.0 && q.y > 0.0) d = min(d, rc - length(q)); }
		if (!R && !U) { vec2 q = vec2(f.x - (1.0 - rc), rc - f.y); if (q.x > 0.0 && q.y > 0.0) d = min(d, rc - length(q)); }
		if (!L && !D) { vec2 q = vec2(rc - f.x, f.y - (1.0 - rc)); if (q.x > 0.0 && q.y > 0.0) d = min(d, rc - length(q)); }
		if (!R && !D) { vec2 q = f - vec2(1.0 - rc); if (q.x > 0.0 && q.y > 0.0) d = min(d, rc - length(q)); }
		return d;
	}
	if (L && U && f.x < rf && f.y < rf) return length(f - vec2(rf)) - rf;
	if (R && U && f.x > 1.0 - rf && f.y < rf) return length(f - vec2(1.0 - rf, rf)) - rf;
	if (L && D && f.x < rf && f.y > 1.0 - rf) return length(f - vec2(rf, 1.0 - rf)) - rf;
	if (R && D && f.x > 1.0 - rf && f.y > 1.0 - rf) return length(f - vec2(1.0 - rf)) - rf;
	float d = 10.0;
	if (L) d = min(d, side_d(f.x, f.y, !UL, !DL, rc));
	if (R) d = min(d, side_d(1.0 - f.x, f.y, !UR, !DR, rc));
	if (U) d = min(d, side_d(f.y, f.x, !UL, !UR, rc));
	if (D) d = min(d, side_d(1.0 - f.y, f.x, !DL, !DR, rc));
	if (UL) d = min(d, (!L && !U) ? length(f + vec2(rc)) - rc : length(f));
	if (UR) d = min(d, (!R && !U) ? length(f - vec2(1.0 + rc, -rc)) - rc : length(f - vec2(1.0, 0.0)));
	if (DL) d = min(d, (!L && !D) ? length(f - vec2(-rc, 1.0 + rc)) - rc : length(f - vec2(0.0, 1.0)));
	if (DR) d = min(d, (!R && !D) ? length(f - vec2(1.0 + rc)) - rc : length(f - vec2(1.0, 1.0)));
	return -d;
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(41.3, 289.1))) * 45758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0)), u.x), u.y);
}

// Distance to the board outline for points outside: uses a far-reaching search for the frame.
float frame_sdist(vec2 p) {
	// sample the floor sdf at points pulled towards the board to extend beyond one cell
	float s = sdist(p, corner, fillet);
	return s;
}

void fragment() {
	vec2 total = cells + vec2(2.0 * pad);
	vec2 p = UV * total - vec2(pad);
	float s = sdist(p, corner * 0.6, fillet);          // floor (inner edge of frame)
	float so = s + frame_w;                             // frame outer
	float aa = clamp(fwidth(s), 0.0008, 0.03) * 0.85;
	vec4 col = vec4(0.0);

	// drop shadow of the whole tray
	float sh = sdist(p - vec2(0.0, 0.22), corner * 0.6, fillet) + frame_w;
	col = vec4(0.02, 0.0, 0.08, sstep(-0.35, 0.05, sh) * 0.55);

	vec2 grad = vec2(dFdx(so), dFdy(so));
	vec2 n = length(grad) > 1e-6 ? normalize(grad) : vec2(0.0, -1.0);
	vec2 ltl = normalize(vec2(-0.5, -0.86));
	float facing = dot(-n, ltl);

	// frame
	float in_frame = sstep(-aa, aa, so);
	float ft = clamp(so / frame_w, 0.0, 1.0);
	vec3 fc = mix(frame_light.rgb, frame_base.rgb, sstep(0.0, 0.7, ft));
	fc = mix(fc, frame_dark.rgb, sstep(0.65, 1.0, ft) * 0.6);
	fc += vec3(1.0) * pow(1.0 - ft, 2.0) * max(facing, 0.0) * 0.35;
	fc = mix(fc, frame_dark.rgb, pow(1.0 - ft, 1.5) * max(-facing, 0.0) * 0.6);
	if (pattern == 1) {
		float g = noise(vec2(p.x * 1.5, p.y * 14.0) + noise(p * 2.0) * 3.0);
		fc = mix(fc, fc * 0.78, sstep(0.45, 0.55, g) * pattern_amt);
	} else if (pattern == 5) {
		float spk = step(0.985, hash(floor(p * 18.0))) * (0.5 + 0.5 * sin(TIME * 3.0 + hash(floor(p * 18.0)) * 20.0));
		fc += vec3(1.0, 0.95, 0.7) * spk * pattern_amt;
	} else if (pattern == 4) {
		float st = step(0.5, fract((p.x + p.y) * 1.2));
		fc = mix(fc, mix(fc, vec3(1.0), 0.35), st * pattern_amt);
	}
	float out_line = sstep(0.045 + aa, 0.045 - aa, so);
	fc = mix(fc, outline_color.rgb, out_line);
	col.rgb = mix(col.rgb, fc, in_frame);
	col.a = max(col.a, in_frame);

	// floor
	float in_floor = sstep(-aa, aa, s);
	vec2 f = fract(p);
	vec2 ci = floor(p);
	bool chk = mod(ci.x + ci.y, 2.0) < 0.5;
	vec3 flc = chk ? floor_a.rgb : floor_b.rgb;
	// tile inset
	vec2 q = abs(f - 0.5) - vec2(0.5 - 0.07 - 0.12) ;
	float tile = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 0.12;
	float tile_in = sstep(0.012, -0.012, tile);
	vec3 tilec = mix(flc * 1.18, flc, sstep(-0.35, 0.0, tile));
	tilec += vec3(1.0) * sstep(-0.05, 0.0, tile) * step(f.y, 0.5) * 0.05;
	flc = mix(groove.rgb, tilec, tile_in);
	if (pattern == 3) {
		float gl = sstep(0.03, 0.0, abs(tile)) ;
		flc += frame_light.rgb * gl * 0.35 * pattern_amt * (0.7 + 0.3 * sin(TIME * 2.0 + ci.x + ci.y));
	} else if (pattern == 2) {
		flc = mix(flc, vec3(0.85, 0.95, 1.0), noise(p * 5.0) * 0.12 * pattern_amt);
	}
	// recessed: inner shadow near the frame edge (stronger on top-left)
	float inner = 1.0 - sstep(0.0, 0.32, s);
	flc = mix(flc, groove.rgb * 0.7, inner * 0.75);
	float lip = sstep(0.03, 0.0, s) ;
	flc = mix(flc, outline_color.rgb, lip);
	col.rgb = mix(col.rgb, flc, in_floor);
	col.a = max(col.a, in_floor);
	COLOR = col;
}
