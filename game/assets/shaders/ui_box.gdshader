// Cubie Gates - candy UI box: rounded face with gradient + gloss, 3D lip, ink border, soft drop shadow.
// The node draws a rect that is `shadow` px larger on every side; `size` is that whole rect in px.
shader_type canvas_item;

// smoothstep that is well defined when e0 > e1 (GLSL leaves that undefined; some mobile GPUs differ)
float sstep(float e0, float e1, float x) {
	float t = clamp((x - e0) / (e1 - e0), 0.0, 1.0);
	return t * t * (3.0 - 2.0 * t);
}

uniform vec2 size = vec2(400.0, 160.0);
uniform vec4 top_color : source_color = vec4(0.56, 0.96, 0.42, 1.0);
uniform vec4 bottom_color : source_color = vec4(0.25, 0.77, 0.23, 1.0);
uniform vec4 lip_color : source_color = vec4(0.14, 0.53, 0.16, 1.0);
uniform vec4 border_color : source_color = vec4(0.106, 0.071, 0.251, 1.0);
uniform float radius = 34.0;
uniform float border = 5.0;
uniform float lip = 12.0;
uniform float press = 0.0;
uniform float gloss = 0.6;
uniform float shadow = 16.0;
uniform float shadow_alpha = 0.38;
uniform float shine = -1.0;      // sweeping highlight position 0..1, <0 = off
uniform float disabled = 0.0;
uniform float flat_face = 0.0;   // 1 = no gradient (cards)
uniform float alpha = 1.0;

float sd_rr(vec2 p, vec2 c, vec2 hs, float r) {
	vec2 q = abs(p - c) - hs + vec2(r);
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 p = UV * size;
	float m = shadow;
	float lp = lip * (1.0 - press);
	vec2 b0 = vec2(m, m + (lip - lp));
	vec2 b1 = size - vec2(m);
	vec2 c = (b0 + b1) * 0.5;
	vec2 hs = max((b1 - b0) * 0.5, vec2(1.0));
	float r = min(radius, min(hs.x, hs.y));
	float d_body = sd_rr(p, c, hs, r);

	float aa = 1.2;
	// soft shadow under the box (hidden under an opaque face, so skip it there)
	float sh = 0.0;
	if (d_body > -aa - 1.0 || top_color.a < 0.999 || bottom_color.a < 0.999 || lip_color.a < 0.999) {
		float d_sh = sd_rr(p, c + vec2(0.0, m * 0.45), hs, r);
		sh = (1.0 - sstep(-m * 0.4, m * 0.95, d_sh)) * shadow_alpha;
	}
	vec4 col = vec4(0.03, 0.0, 0.1, sh);

	// outside the box (shadow margin): only the shadow is visible - skip all face shading
	if (d_body > aa) {
		COLOR = vec4(col.rgb, col.a * alpha) * COLOR;
	} else {
	float in_body = 1.0 - sstep(-aa, aa, d_body);

	vec2 f1 = vec2(b1.x, b1.y - lp);
	vec2 fc = (b0 + f1) * 0.5;
	vec2 fhs = max((f1 - b0) * 0.5, vec2(1.0));
	float fr = min(r, min(fhs.x, fhs.y));
	float d_face = sd_rr(p, fc, fhs, fr);

	// face gradient + gloss
	float t = clamp((p.y - b0.y) / max(1.0, f1.y - b0.y), 0.0, 1.0);
	vec3 face = mix(top_color.rgb, bottom_color.rgb, mix(sstep(0.0, 1.0, t), 0.5, flat_face));
	float gl_d = sd_rr(p, vec2(fc.x, b0.y + fhs.y * 0.52), vec2(fhs.x - border * 2.4, fhs.y * 0.40),
		max(2.0, fr - border * 1.8));
	float gl = (1.0 - sstep(-2.0, 2.0, gl_d)) * gloss * (1.0 - t * 0.9);
	face = mix(face, vec3(1.0), gl * 0.32);
	// thin top highlight just inside the border
	float rim = (1.0 - sstep(0.0, 3.0, abs(d_face + border + 2.5))) * (1.0 - sstep(0.0, 0.35, t));
	face = mix(face, vec3(1.0), rim * 0.35 * gloss);
	if (shine >= 0.0) {
		float sx = (p.x - b0.x) / max(1.0, b1.x - b0.x) - (p.y - b0.y) / max(1.0, f1.y - b0.y) * 0.25;
		float band = 1.0 - sstep(0.0, 0.07, abs(sx - (shine * 1.6 - 0.3)));
		face = mix(face, vec3(1.0), band * 0.35);
	}

	vec3 body = lip_color.rgb;
	float in_face = 1.0 - sstep(-aa, aa, d_face + border * 0.5);
	body = mix(body, face, in_face);
	float ring = sstep(-border - aa, -border + aa, d_body);
	body = mix(body, border_color.rgb, ring);
	// separation line between face and lip
	float sep = (1.0 - sstep(0.0, 2.2, abs(d_face + border * 0.25))) * step(fc.y, p.y) * step(0.5, lp);
	body = mix(body, border_color.rgb, sep * 0.55);

	if (disabled > 0.0) {
		float g = dot(body, vec3(0.3, 0.59, 0.11));
		body = mix(body, vec3(g) * 0.85 + vec3(0.05, 0.04, 0.1), disabled * 0.85);
	}
	// per-style alpha (e.g. "glass"): face/lip use their colour alpha, the border stays solid
	float body_a = mix(lip_color.a, mix(top_color.a, bottom_color.a, t), in_face);
	body_a = mix(body_a, 1.0, max(ring, sep * 0.55));
	float ab = in_body * body_a;
	float out_a = ab + col.a * (1.0 - ab);
	vec3 out_rgb = (body * ab + col.rgb * col.a * (1.0 - ab)) / max(out_a, 1e-4);
	COLOR = vec4(out_rgb, out_a * alpha) * COLOR;
	}
}
