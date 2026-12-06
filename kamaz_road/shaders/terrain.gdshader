shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;
// Рельеф: вершины смещаются по текстуре высот плитки (float32), ниже вычитается динамическая колея (rut-карта, тороидальное окно).
uniform sampler2D heights : filter_nearest, repeat_disable;
uniform sampler2D wts : filter_linear, repeat_disable;   // R асфальт, G гравий, B грязь, A подстилка леса
uniform sampler2D rutmap : filter_linear, repeat_enable;
uniform sampler2D t_asph : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D t_asph_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D t_grav : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D t_grav_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D t_mud : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D t_mud_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D t_lit : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D t_lit_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D t_gra : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D t_gra_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 tile_org;       // мировые x,z угла плитки
uniform float tile_size = 32.0;
uniform int n = 129;         // вершин по стороне
uniform float rut_world = 128.0;   // сторона окна колеи, м
uniform float rut_max = 0.5;       // глубина при значении 1.0
uniform float rut_on = 1.0;

varying vec3 wpos;
varying vec2 tuv;
varying float rutd;

float rut_at(vec2 xz) {
	return textureLod(rutmap, xz / rut_world, 0.0).r * rut_max;
}

void vertex() {
	vec2 uv = UV;                       // 0..1 по плитке
	ivec2 ij = ivec2(floor(uv * float(n - 1) + 0.5));
	float h = texelFetch(heights, ij, 0).r;
	float cell = tile_size / float(n - 1);
	vec2 xz = tile_org + vec2(VERTEX.x, VERTEX.z);
	float rd = rut_at(xz) * rut_on;
	h -= rd;
	// нормаль по соседям
	ivec2 i0 = clamp(ij + ivec2(-1, 0), ivec2(0), ivec2(n - 1));
	ivec2 i1 = clamp(ij + ivec2(1, 0), ivec2(0), ivec2(n - 1));
	ivec2 j0 = clamp(ij + ivec2(0, -1), ivec2(0), ivec2(n - 1));
	ivec2 j1 = clamp(ij + ivec2(0, 1), ivec2(0), ivec2(n - 1));
	float r0 = rut_at(xz + vec2(-cell, 0.0)) * rut_on, r1 = rut_at(xz + vec2(cell, 0.0)) * rut_on;
	float q0 = rut_at(xz + vec2(0.0, -cell)) * rut_on, q1 = rut_at(xz + vec2(0.0, cell)) * rut_on;
	float dx = (texelFetch(heights, i1, 0).r - r1) - (texelFetch(heights, i0, 0).r - r0);
	float dz = (texelFetch(heights, j1, 0).r - q1) - (texelFetch(heights, j0, 0).r - q0);
	float sx = float(i1.x - i0.x) * cell;
	float sz = float(j1.y - j0.y) * cell;
	vec3 nrm = normalize(vec3(-dx / max(sx, 0.001), 1.0, -dz / max(sz, 0.001)));
	float skirt = COLOR.r;
	VERTEX.y = h - skirt * 1.6;
	NORMAL = nrm;
	vec3 T = normalize(vec3(1.0, 0.0, 0.0) - nrm * nrm.x);
	TANGENT = T;
	BINORMAL = cross(nrm, T);
	wpos = vec3(xz.x, h, xz.y);
	tuv = uv;
	rutd = rd;
}

vec3 blend_n(vec3 a, vec3 b, float t) { return normalize(mix(a, b, t)); }

void fragment() {
	vec2 w2 = wpos.xz;
	vec4 w = texture(wts, tuv * (float(n - 1) / float(n)) + 0.5 / float(n));
	// шум для неровных краёв зон
	float nz = texture(t_gra, w2 * 0.37 + 0.3).g;
	float jitter = (nz - 0.4) * 0.35;
	float wa = smoothstep(0.42, 0.58, w.r + jitter * 0.6);
	float wg = smoothstep(0.35, 0.55, w.g + jitter) * (1.0 - wa);
	float wm = smoothstep(0.30, 0.50, w.b + jitter * 0.8) * (1.0 - wa);
	float wl = smoothstep(0.25, 0.55, w.a + jitter * 0.5) * (1.0 - wa) * (1.0 - wm) * (1.0 - wg);
	float wgr = clamp(1.0 - wa - wg - wm - wl, 0.0, 1.0);
	// два масштаба — без заметной повторяемости
	vec4 A = mix(texture(t_asph, w2 * 0.16), texture(t_asph, w2 * 0.047 + 0.37), 0.4);
	vec4 G = mix(texture(t_grav, w2 * 0.5), texture(t_grav, w2 * 0.131 + 0.2), 0.35);
	vec4 M = mix(texture(t_mud, w2 * 0.33), texture(t_mud, w2 * 0.097 + 0.5), 0.45);
	vec4 L = mix(texture(t_lit, w2 * 0.30), texture(t_lit, w2 * 0.083 + 0.1), 0.4);
	vec4 R = mix(texture(t_gra, w2 * 0.28), texture(t_gra, w2 * 0.072 + 0.7), 0.45);
	vec3 nA = mix(texture(t_asph_n, w2 * 0.16).rgb, texture(t_asph_n, w2 * 0.047 + 0.37).rgb, 0.4);
	vec3 nG = mix(texture(t_grav_n, w2 * 0.5).rgb, texture(t_grav_n, w2 * 0.131 + 0.2).rgb, 0.35);
	vec3 nM = mix(texture(t_mud_n, w2 * 0.33).rgb, texture(t_mud_n, w2 * 0.097 + 0.5).rgb, 0.45);
	vec3 nL = mix(texture(t_lit_n, w2 * 0.30).rgb, texture(t_lit_n, w2 * 0.083 + 0.1).rgb, 0.4);
	vec3 nR = mix(texture(t_gra_n, w2 * 0.28).rgb, texture(t_gra_n, w2 * 0.072 + 0.7).rgb, 0.45);
	vec4 col = A * wa + G * wg + M * wm + L * wl + R * wgr;
	vec3 nm = nA * wa + nG * wg + nM * wm + nL * wl + nR * wgr;
	// колея: дно мокрое и тёмное, края отжаты
	float wet = smoothstep(0.015, 0.12, rutd) * wm;
	col.rgb = mix(col.rgb, col.rgb * vec3(0.55, 0.52, 0.5), wet);
	col.a = mix(col.a, 0.18, wet * 0.85);
	// влажные места в грязи: тёмные пятна
	float patch = texture(t_mud, w2 * 0.05 + 0.13).g;
	float wm2 = wm * smoothstep(0.45, 0.62, patch);
	col.rgb *= 1.0 - 0.25 * wm2;
	col.a = mix(col.a, 0.2, wm2 * 0.7);
	ALBEDO = col.rgb;
	ROUGHNESS = col.a;
	SPECULAR = 0.35;
	NORMAL_MAP = nm;
	NORMAL_MAP_DEPTH = 1.1;
}
