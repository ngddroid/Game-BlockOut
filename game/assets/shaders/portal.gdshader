// Cubie Gates - colour portal on the board edge. Local space: x along the portal, y outward (0 inner .. 1 outer).
shader_type canvas_item;
render_mode unshaded;

// smoothstep that is well defined when e0 > e1 (GLSL leaves that undefined; some mobile GPUs differ)
float sstep(float e0, float e1, float x) {
	float t = clamp((x - e0) / (e1 - e0), 0.0, 1.0);
	return t * t * (3.0 - 2.0 * t);
}

uniform float length_cells = 2.0;   // portal length in cells
uniform float depth = 0.55;         // thickness in cells
uniform vec4 color : source_color = vec4(0.25, 0.55, 1.0, 1.0);
uniform vec4 light : source_color = vec4(0.6, 0.85, 1.0, 1.0);
uniform vec4 dark : source_color = vec4(0.1, 0.2, 0.6, 1.0);
uniform vec4 outline_color : source_color = vec4(0.07, 0.04, 0.17, 1.0);
uniform float open = 1.0;           // 0 closed .. 1 open
uniform float active = 1.0;         // 0 greyed (colour finished)
uniform float pulse = 0.0;          // exit flash
uniform float shutter = 0.0;        // 1 = shutter visible (locked portal)
uniform float speed = 1.0;

float sd_round_box(vec2 p, vec2 b, float r) {
	vec2 q = abs(p) - b + r;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void fragment() {
	vec2 size = vec2(length_cells, depth);
	vec2 p = (UV - 0.5) * (size + vec2(0.5, 0.5));   // rect has 0.25 cell margin each side
	float d = sd_round_box(p, size * 0.5, depth * 0.5);
	float aa = clamp(fwidth(d), 0.0008, 0.03) * 0.85;
	float inside = sstep(aa, -aa, d);

	vec3 grey = vec3(dot(color.rgb, vec3(0.3, 0.5, 0.2))) * 0.55 + vec3(0.12, 0.1, 0.22);
	vec3 c0 = mix(grey, color.rgb, active);
	vec3 cl = mix(grey * 1.3, light.rgb, active);
	vec3 cd = mix(grey * 0.6, dark.rgb, active);

	// outer glow
	float g = exp(-max(d, 0.0) * 7.0) * (0.55 + 0.45 * pulse) * active * open;
	g *= 1.0 - sstep(0.06, 0.24, d);       // reach zero before the 0.25 cell rect margin (no visible box)
	vec4 col = vec4(cl, g * 0.75);

	// interior: flowing chevrons moving outward (+y)
	float t = TIME * speed;
	float yy = (p.y / depth + 0.5);                    // 0 inner -> 1 outer
	float chev = fract(yy * 2.2 - t * 1.6 - abs(p.x) * 0.9);
	float band = sstep(0.0, 0.18, chev) * sstep(0.55, 0.35, chev);
	float swirl = 0.5 + 0.5 * sin(p.x * 9.0 + t * 4.0 + yy * 6.0);
	vec3 ic = mix(cd, c0, 0.55 + 0.45 * yy);
	ic = mix(ic, cl, band * 0.65 * open);
	ic = mix(ic, vec3(1.0), swirl * band * 0.18 * open);
	// core brightness
	float core = sstep(0.0, -depth * 0.35, d) ;
	ic = mix(ic, cl, core * 0.25 * open);
	ic = mix(ic, vec3(1.0), pulse * 0.6);
	// closed: dark iris
	ic = mix(cd * 0.35, ic, open);

	// shutter bars
	if (shutter > 0.5) {
		float bars = step(0.5, fract(p.x * 4.0));
		vec3 metal = mix(vec3(0.55, 0.58, 0.7), vec3(0.8, 0.84, 0.95), bars);
		metal *= 0.85 + 0.15 * sstep(-0.2, 0.2, p.y);
		ic = mix(ic, metal, 0.88);
	}

	// rim + outline
	float rim = sstep(-0.11, -0.06, d);
	ic = mix(ic, mix(cl, vec3(1.0), 0.3), rim * 0.8);
	float ol = sstep(-0.05, -0.03, d);
	ic = mix(ic, outline_color.rgb, ol);

	col.rgb = mix(col.rgb, ic, inside);
	col.a = max(col.a, inside);
	COLOR = col;
}
