// Cubie Gates - jelly cubie renderer.
// Draws one polyomino (up to 4x4 cells, bitmask) with analytic signed distance, so it stays
// razor-sharp at any resolution. Jelly body, bevel light, gloss, inner outline, face, ice, rails, stone.
shader_type canvas_item;
render_mode unshaded;

// smoothstep that is well defined when e0 > e1 (GLSL leaves that undefined; some mobile GPUs differ)
float sstep(float e0, float e1, float x) {
	float t = clamp((x - e0) / (e1 - e0), 0.0, 1.0);
	return t * t * (3.0 - 2.0 * t);
}

uniform int bw = 2;                 // bounding box width in cells
uniform int bh = 2;                 // bounding box height in cells
uniform int mask = 15;              // bit (y*4 + x) set = cell present
uniform float pad = 0.3;            // padding (cells) between rect edge and bbox

uniform vec4 base_color : source_color = vec4(1.0, 0.30, 0.37, 1.0);
uniform vec4 light_color : source_color = vec4(1.0, 0.55, 0.6, 1.0);
uniform vec4 dark_color : source_color = vec4(0.75, 0.12, 0.22, 1.0);
uniform vec4 outline_color : source_color = vec4(0.106, 0.071, 0.251, 1.0);

uniform float corner = 0.24;        // convex corner radius (cells)
uniform float fillet = 0.12;        // concave fillet radius (cells)
uniform float outline_w = 0.055;    // inner outline width (cells)
uniform float bevel = 0.22;

uniform float glow = 0.0;           // selection glow 0..1
uniform vec4 glow_color : source_color = vec4(1.0, 0.95, 0.6, 1.0);
uniform float shadow = 0.45;        // drop shadow strength
uniform float flash = 0.0;          // white flash 0..1
uniform float opacity = 1.0;
uniform float ghost = 0.0;          // hint ghost 0..1

// face
uniform int face_mode = 0;          // -1 none, 0 smile, 1 grin, 2 worried, 3 surprised, 4 sleeping, 5 cheer
uniform vec2 face_pos = vec2(1.0, 1.0);   // face centre in bbox cell space
uniform float face_size = 1.0;
uniform vec2 look = vec2(0.0);      // pupils -1..1
uniform float blink = 0.0;          // 0 open .. 1 closed

// extras
uniform float ice = 0.0;            // frozen 0..1
uniform int rail = 0;               // 1 horizontal, 2 vertical
uniform float stone = 0.0;          // wall material
uniform float seed = 0.0;

bool on(int x, int y) {
	if (x < 0 || y < 0 || x >= bw || y >= bh) return false;
	return ((mask >> (y * 4 + x)) & 1) != 0;
}

// distance from a point in an empty cell to a neighbouring filled cell's facing side,
// a = distance across to that side, b = position along it, r0/r1 = side ends are rounded corners
float side_d(float a, float b, bool r0, bool r1, float rc) {
	if (r0 && b < rc) return length(vec2(a + rc, rc - b)) - rc;
	if (r1 && b > 1.0 - rc) return length(vec2(a + rc, b - (1.0 - rc))) - rc;
	return a;
}

// signed distance in cell units: positive inside, negative outside
float sdist(vec2 p) {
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
	float rc = corner;
	float rf = fillet;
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
	// outside: concave fillets first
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

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7)) + seed * 17.13) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0)), u.x), u.y);
}

vec4 over(vec4 dst, vec3 c, float a) {
	return vec4(mix(dst.rgb, c, a), max(dst.a, a));
}

// ellipse signed distance approximation (negative inside)
float sd_ellipse(vec2 p, vec2 r) {
	float k = length(p / r);
	return (k - 1.0) * min(r.x, r.y);
}

void fragment() {
	vec2 total = vec2(float(bw), float(bh)) + vec2(2.0 * pad);
	vec2 p = UV * total - vec2(pad);
	float s = sdist(p);
	float aa = clamp(fwidth(s), 0.0008, 0.03) * 0.85;
	float inside = sstep(-aa, aa, s);
	// derivatives must be taken before any branching (undefined in divergent control flow)
	vec2 grad = vec2(dFdx(s), dFdy(s));

	vec4 col = vec4(0.0);

	// ---- glow + drop shadow (only where the body does not fully cover; nothing reaches past ~0.45 cell)
	if (inside < 1.0) {
		if (s > -0.45 && shadow > 0.0) {
			float sh_d = sdist(p - vec2(0.05, 0.13));
			float sh = sstep(0.16, -0.06, -sh_d) * shadow;
			col = vec4(0.03, 0.01, 0.10, sh * 0.8);
		}
		if (glow > 0.0) {
			float g = exp(-max(-s, 0.0) * 9.0) * glow;
			col = vec4(mix(col.rgb, glow_color.rgb, g), max(col.a, g * 0.9));
		}
	}

	// ---- body (skipped entirely for pixels outside the shape)
	if (inside > 0.0) {
	vec2 n = length(grad) > 1e-6 ? normalize(grad) : vec2(0.0, -1.0); // points inward
	vec2 ltl = normalize(vec2(-0.55, -0.85));
	float t = clamp(s / bevel, 0.0, 1.0);
	float edge = 1.0 - t;
	float vy = clamp(p.y / float(bh), 0.0, 1.0);

	vec3 body = mix(light_color.rgb, base_color.rgb, sstep(0.0, 0.55, vy));
	body = mix(body, dark_color.rgb, sstep(0.55, 1.05, vy) * 0.55);
	// subsurface: centre glows slightly brighter (jelly)
	body = mix(body, light_color.rgb, sstep(0.25, 0.9, t) * 0.18);
	float facing = dot(-n, ltl);
	body += vec3(1.0) * pow(edge, 1.6) * max(facing, 0.0) * 0.38;
	body = mix(body, dark_color.rgb * 0.82, pow(edge, 1.3) * max(-facing, 0.0) * 0.75);

	// gloss band along upper edges
	float above = sdist(p - vec2(0.0, 0.30));
	float band = sstep(0.02, -0.05, above) * sstep(outline_w + 0.02, outline_w + 0.07, s);
	body = mix(body, vec3(1.0), band * 0.22);

	// stone material
	if (stone > 0.0) {
		float nz = noise(p * 6.0) * 0.6 + noise(p * 15.0) * 0.4;
		vec3 st = mix(vec3(0.42, 0.40, 0.55), vec3(0.62, 0.60, 0.74), nz);
		st += vec3(1.0) * pow(edge, 1.6) * max(facing, 0.0) * 0.3;
		st = mix(st, vec3(0.2, 0.18, 0.32), pow(edge, 1.3) * max(-facing, 0.0) * 0.7);
		float crack = sstep(0.03, 0.0, abs(noise(p * 3.0 + 7.0) - 0.5)) * 0.5;
		st = mix(st, vec3(0.18, 0.16, 0.3), crack);
		body = mix(body, st, stone);
	}

	// rails: chevron stripes along the axis
	if (rail > 0) {
		vec2 cp = fract(p) - 0.5;
		float along = rail == 1 ? cp.x : cp.y;
		float across = rail == 1 ? cp.y : cp.x;
		float ch = abs(fract((along * 2.0 + abs(across) * 1.6)) - 0.5);
		float stripe = sstep(0.12, 0.06, ch) * sstep(0.34, 0.26, abs(across));
		body = mix(body, vec3(1.0), stripe * 0.32);
		float trackline = sstep(0.035, 0.0, abs(abs(across) - 0.36));
		body = mix(body, dark_color.rgb * 0.7, trackline * 0.6);
	}

	vec4 bodyc = vec4(body, 1.0);

	// ---- shine dot near face cell top-left
	vec2 shine_c = floor(face_pos - vec2(0.5)) + vec2(0.27, 0.24);
	float shine = sstep(0.0, -0.02, sd_ellipse(p - shine_c, vec2(0.11, 0.065)));
	float shine2 = sstep(0.0, -0.015, length(p - shine_c - vec2(0.15, 0.0)) - 0.035);
	bodyc.rgb = mix(bodyc.rgb, vec3(1.0), (shine * 0.75 + shine2 * 0.7) * (1.0 - stone));

	// ---- face
	if (face_mode >= 0 && stone < 0.5 && length(p - face_pos) < 0.55 * face_size) {
		float fs = face_size;
		vec2 fp = (p - face_pos) / fs;
		vec3 ink = outline_color.rgb;
		float ex = 0.19;
		vec2 er = vec2(0.115, 0.135);
		for (int i = 0; i < 2; i++) {
			float sx = i == 0 ? -1.0 : 1.0;
			vec2 ep = fp - vec2(sx * ex, -0.07);
			if (face_mode == 4 || face_mode == 5) {
				// closed eyes: arcs (sleep = down arc, cheer = ^ arc)
				float yy = face_mode == 4 ? 0.02 : -0.02;
				float cur = face_mode == 4 ? 1.0 : -1.0;
				float arc = abs(length(ep - vec2(0.0, yy - cur * 0.07)) - 0.085);
				float m = sstep(0.03, 0.012, arc) * step(0.0, cur * (ep.y - (yy - cur * 0.07)) );
				bodyc.rgb = mix(bodyc.rgb, ink, m);
			} else {
				float lid = blink;
				float de = sd_ellipse(ep, er);
				float ring = sstep(0.02, 0.0, de + 0.0) * sstep(-0.03, -0.015, de);
				float white = sstep(0.0, -0.012, de + 0.018);
				// eyelid cut
				float lidline = -er.y + 2.0 * er.y * lid;
				float open = step(lidline, ep.y);
				bodyc.rgb = mix(bodyc.rgb, vec3(1.0), white * open);
				vec2 pp = ep - look * vec2(0.045, 0.05) - vec2(0.0, 0.012);
				float pupil = sstep(0.012, -0.004, length(pp) - 0.072) * open * white;
				bodyc.rgb = mix(bodyc.rgb, ink, pupil);
				float hl = sstep(0.008, -0.004, length(pp - vec2(-0.028, -0.032)) - 0.027) * open * white;
				bodyc.rgb = mix(bodyc.rgb, vec3(1.0), hl);
				float hl2 = sstep(0.006, -0.003, length(pp - vec2(0.03, 0.03)) - 0.012) * open * white;
				bodyc.rgb = mix(bodyc.rgb, vec3(1.0), hl2 * 0.9);
				bodyc.rgb = mix(bodyc.rgb, ink, ring * 0.9);
				if (lid > 0.02) {
					float lid_edge = sstep(0.02, 0.0, abs(ep.y - lidline)) * sstep(0.0, -0.01, de);
					bodyc.rgb = mix(bodyc.rgb, ink, lid_edge);
				}
			}
			// cheeks
			vec2 cp = fp - vec2(sx * 0.30, 0.10);
			float cheek = sstep(0.0, -0.05, sd_ellipse(cp, vec2(0.085, 0.05)));
			bodyc.rgb = mix(bodyc.rgb, vec3(1.0, 0.45, 0.62), cheek * 0.5 * (1.0 - ice));
		}
		vec2 mp = fp - vec2(0.0, 0.13);
		if (face_mode == 0 || face_mode == 4) {
			float a = abs(length(mp - vec2(0.0, -0.075)) - 0.085);
			float m = sstep(0.027, 0.012, a) * step(-0.02, mp.y);
			bodyc.rgb = mix(bodyc.rgb, ink, m);
		} else if (face_mode == 1 || face_mode == 5) {
			float dm = sd_ellipse(mp - vec2(0.0, 0.0), vec2(0.12, 0.095));
			float m = sstep(0.012, -0.004, dm) * step(-0.005, mp.y);
			bodyc.rgb = mix(bodyc.rgb, vec3(0.32, 0.06, 0.16), m);
			float tongue = sstep(0.01, -0.004, sd_ellipse(mp - vec2(0.0, 0.07), vec2(0.07, 0.04))) * m;
			bodyc.rgb = mix(bodyc.rgb, vec3(1.0, 0.42, 0.52), tongue);
			float rim = sstep(0.02, 0.0, abs(dm)) * step(-0.02, mp.y);
			bodyc.rgb = mix(bodyc.rgb, ink, rim);
		} else if (face_mode == 2) {
			float w = mp.y - 0.01 - sin(mp.x * 40.0) * 0.012;
			float m = sstep(0.022, 0.008, abs(w)) * step(abs(mp.x), 0.09);
			bodyc.rgb = mix(bodyc.rgb, ink, m);
			// sweat drop
			vec2 sp = fp - vec2(0.36, -0.2);
			float drop = sstep(0.01, -0.005, length(sp * vec2(1.0, 0.8)) - 0.045);
			bodyc.rgb = mix(bodyc.rgb, vec3(0.6, 0.9, 1.0), drop);
		} else if (face_mode == 3) {
			float dm = sd_ellipse(mp - vec2(0.0, 0.02), vec2(0.055, 0.07));
			bodyc.rgb = mix(bodyc.rgb, vec3(0.32, 0.06, 0.16), sstep(0.01, -0.004, dm));
			bodyc.rgb = mix(bodyc.rgb, ink, sstep(0.02, 0.0, abs(dm)));
		}
	}

	// ---- ice
	if (ice > 0.0) {
		float fr = noise(p * 9.0);
		vec3 icec = mix(vec3(0.70, 0.93, 1.0), vec3(0.95, 1.0, 1.0), fr);
		icec += vec3(1.0) * pow(edge, 2.0) * 0.35;
		float crack = sstep(0.035, 0.0, abs(noise(p * 4.0 + 3.0) - 0.5)) * 0.8;
		icec = mix(icec, vec3(0.45, 0.75, 0.95), crack);
		bodyc.rgb = mix(bodyc.rgb, icec, ice * 0.72);
	}

	// ---- inner outline
	float ol = sstep(outline_w + aa, outline_w - aa, s);
	vec3 olc = mix(outline_color.rgb, dark_color.rgb * 0.45, 0.25);
	bodyc.rgb = mix(bodyc.rgb, olc, ol);

	bodyc.rgb = mix(bodyc.rgb, vec3(1.0), flash);

	// ghost: translucent with dashed rim
	if (ghost > 0.0) {
		float dash = step(0.5, fract((p.x + p.y) * 3.0 - TIME * 1.5));
		bodyc.a = mix(1.0, 0.35 + ol * dash * 0.5, ghost);
	}

	col.rgb = mix(col.rgb, bodyc.rgb, inside);
	col.a = mix(col.a, bodyc.a, inside);
	}
	col.a *= opacity;
	COLOR = col;
}
