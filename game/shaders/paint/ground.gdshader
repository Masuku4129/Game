shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/paint/paint.gdshaderinc"
#include "res://shaders/paint/atmo.gdshaderinc"
// Земля, написанная пятнами: луг, лесная подстилка, камень на склонах, галька у воды.
// Снег — настоящий слой: поверхность поднята на глубину снега (сугробы неравномерны,
// карта field_tex). Грязь — тёмная мокрая почва, в которую проваливаются.
// Рядом с героем лежит мелкая сетка-«заплатка» (COLOR.a = 0): она повторяет землю и снег
// точно так же, но ещё и продавлена следами из track_tex (вмятины, ямы, траншеи).
// Крупная земля под заплаткой опущена, чтобы не мешать.
uniform vec3 meadow = vec3(0.26, 0.33, 0.18);
uniform vec3 meadow2 = vec3(0.32, 0.37, 0.19);
uniform vec3 forest = vec3(0.19, 0.23, 0.15);
uniform vec3 litter = vec3(0.32, 0.26, 0.18);
uniform vec3 stone = vec3(0.37, 0.36, 0.32);
uniform vec3 bed = vec3(0.40, 0.37, 0.27);
uniform vec3 mud_col = vec3(0.20, 0.14, 0.09);
uniform float water_y = -2.0;
uniform float snow = 0.0;
uniform float wet = 0.0;
// поле: r — густота леса, g — множитель сугроба (×1.4), b — грязевитость
uniform sampler2D field_tex : filter_nearest;
uniform sampler2D hmap_tex : filter_nearest;
uniform sampler2D zone_tex : filter_nearest;
uniform float tsize = 512.0;
uniform float tseg = 384.0;
uniform float torus = 0.0;     // 1: карты-окна «бублик» 384² с периодом tsize (потоковый мир), индекс — по модулю
const float ZERO = 0.0;
uniform float snow_m = 0.0;   // глубина снега (м) при множителе 1
uniform float mud_m = 0.0;    // глубина грязи (м) при грязевитости 1
// следы: r — глубина (×1.25 м), g — отметка «часов засыпания» (0..255)
uniform sampler2D track_tex : filter_linear, repeat_enable;
uniform sampler2D track_near : filter_nearest, repeat_enable;
// гарь после лесного пожара (wildfire.gd): r — обугленность, g — заросль кипреем; 4 м на пиксель
uniform sampler2D burn_map : filter_linear, hint_default_black, repeat_enable;
uniform float burn_size = 512.0;
uniform float track_span = 40.0;
uniform float track_clock = 0.0;
uniform float track_life = 200.0;
uniform float track_res = 0.041666;  // метров на тексель следов
uniform vec2 track_eye = vec2(0.0);   // герой: следы плавно тают с расстоянием от него
uniform float track_r = 13.0;
uniform vec2 patch_c = vec2(0.0);
uniform float patch_h = -100.0;
varying vec3 wp;
varying vec4 zw;      // особые участки: гарь, болото, курумник, бурелом
varying vec3 wn;      // нормаль земли (без снега) — для камня и скал
varying vec3 sn;      // нормаль поверхности снега/земли без следов
varying float v_sd;
varying float v_md;
varying float v_fd;
varying float v_mf;
varying float v_patch;
varying float v_wear;  // build: тропа/расчистка (1 - field.a)

// Значение в точке по треугольникам той же разбивки, что у сетки земли.
ivec2 wrapi(ivec2 i) {
	int n = int(tseg);
	if (torus > 0.5) {
		return ((i % n) + n) % n;
	}
	return clamp(i, ivec2(0), ivec2(n));
}

vec4 tri4(sampler2D t, vec2 xz) {
	vec2 g;
	if (torus > 0.5) {
		g = xz / (tsize / tseg);
	} else {
		g = (xz + tsize * 0.5) / (tsize / tseg);
		g = clamp(g, vec2(0.0), vec2(tseg - 0.0001));
	}
	ivec2 i = ivec2(floor(g));
	vec2 f = g - vec2(i);
	vec4 a = texelFetch(t, wrapi(i), 0);
	vec4 b = texelFetch(t, wrapi(i + ivec2(1, 0)), 0);
	vec4 c = texelFetch(t, wrapi(i + ivec2(0, 1)), 0);
	vec4 d = texelFetch(t, wrapi(i + ivec2(1, 1)), 0);
	if (f.x + f.y <= 1.0) {
		return a + f.x * (b - a) + f.y * (c - a);
	}
	return d + (1.0 - f.x) * (c - d) + (1.0 - f.y) * (b - d);
}

float track_fade(vec2 uv) {
	float tb = floor(texture(track_near, uv).g * 255.0 + 0.5);
	float age = mod(track_clock - tb + 256.0, 256.0);
	return clamp(1.0 - age / track_life, 0.0, 1.0);
}

float track_edge(vec2 xz) {
	// от героя, а не от центра заплатки: при её сдвиге ничего не «прыгает»
	vec2 e = abs(xz - patch_c);
	float box = 1.0 - smoothstep(patch_h - 5.0, patch_h - 3.2, max(e.x, e.y));
	return box * (1.0 - smoothstep(track_r - 3.0, track_r, length(xz - track_eye)));
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_patch = COLOR.a < 0.5 ? 1.0 : 0.0;
	if (v_patch > 0.5) {
		float e = 0.3125;
		float h = tri4(hmap_tex, wp.xz).r;
		float hx = tri4(hmap_tex, wp.xz + vec2(e, 0.0)).r;
		float hz = tri4(hmap_tex, wp.xz + vec2(0.0, e)).r;
		vec4 f = tri4(field_tex, wp.xz);
		zw = tri4(zone_tex, wp.xz);
		float sx = tri4(field_tex, wp.xz + vec2(e, 0.0)).g;
		float sz = tri4(field_tex, wp.xz + vec2(0.0, e)).g;
		float k = snow_m * 1.4;
		v_wear = 1.0 - f.a;
		v_sd = k * f.g * (1.0 - 0.85 * v_wear);
		v_md = mud_m * f.b;
		v_fd = f.r;
		v_mf = f.b;
		wn = normalize(vec3(h - hx, e, h - hz));
		sn = normalize(vec3(h + v_sd - hx - k * sx, e, h + v_sd - hz - k * sz));
		vec2 uv = wp.xz / track_span;
		// сетка реже карты следов: берём наибольшую глубину рядом, чтобы яма в сетке была
		// не меньше нарисованной, а форму и стенки рисует фрагментный шейдер
		float o = 0.5 * e / track_span;
		float tr = max(texture(track_tex, uv).r, max(max(texture(track_tex, uv + vec2(o, 0.0)).r, texture(track_tex, uv - vec2(o, 0.0)).r), max(texture(track_tex, uv + vec2(0.0, o)).r, texture(track_tex, uv - vec2(0.0, o)).r)));
		float t = tr * 1.25 * track_fade(uv) * track_edge(wp.xz);
		t = min(t, v_sd + v_md + 0.03 * wet);
		wp.y = h + v_sd - t + 0.015;
		VERTEX.y = wp.y - MODEL_MATRIX[3].y;
		NORMAL = sn;
	} else {
		wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
		// вершина крупной сетки стоит ровно в узле карты поля
		float step_m = tsize / tseg;
		vec2 gq = torus > 0.5 ? wp.xz / step_m : (wp.xz + tsize * 0.5) / step_m;
		ivec2 g0r = ivec2(round(gq));
		ivec2 g0 = wrapi(g0r);
		ivec2 gi = torus > 0.5 ? g0r : clamp(g0, ivec2(1), ivec2(int(tseg) - 1));
		vec4 f = texelFetch(field_tex, g0, 0);
		zw = texelFetch(zone_tex, g0, 0);
		float sx = texelFetch(field_tex, wrapi(gi + ivec2(1, 0)), 0).g - texelFetch(field_tex, wrapi(gi - ivec2(1, 0)), 0).g;
		float sz = texelFetch(field_tex, wrapi(gi + ivec2(0, 1)), 0).g - texelFetch(field_tex, wrapi(gi - ivec2(0, 1)), 0).g;
		float k = snow_m * 1.4;
		v_wear = 1.0 - f.a;
		v_sd = k * f.g * (1.0 - 0.85 * v_wear);
		v_md = mud_m * f.b;
		v_fd = f.r;
		v_mf = f.b;
		vec3 g = wn / max(wn.y, 0.05);
		sn = normalize(vec3(g.x - k * sx / (2.0 * step_m), 1.0, g.z - k * sz / (2.0 * step_m)));
		// под заплаткой у героя — опустить, по краю — чуть-чуть, чтобы не мерцало
		vec2 d = abs(wp.xz - patch_c);
		float m = max(d.x, d.y);
		float lift = v_sd;
		if (m < patch_h - 1.6) {
			lift = -0.8;
		} else if (m < patch_h + 1.5) {
			lift -= 0.02;
		}
		VERTEX.y += lift;
		wp.y += lift;
		NORMAL = sn;
	}
}

void fragment() {
	float big = vnoise(wp.xz * 0.07);
	float s = vnoise(wp.xz * 0.5) * 0.65 + vnoise(wp.xz * 1.7 + 3.0) * 0.35;
	float fine = vnoise(wp.xz * 1.3);
	float paint_detail = vnoise(wp.xz * 0.55) * 0.82 + fine * 0.18;
	// луг: плавное широкое изменение оттенка вместо резких пятен
	vec3 c = mix(lin(meadow), lin(meadow2), smoothstep(0.2, 0.9, big + (s - 0.5) * 0.18));
	float fd = v_fd;  // густота леса
	vec3 fl = mix(lin(forest), lin(litter), smoothstep(0.4, 0.7, s + big * 0.3 - 0.2));
	c = mix(c, fl, smoothstep(0.35, 0.65, fd + (s - 0.5) * 0.3));
	float slope = 1.0 - wn.y;
	c = mix(c, lin(stone) * (0.85 + fine * 0.3), smoothstep(0.28, 0.42, slope + (s - 0.5) * 0.12));
	// отвесная скала: серый камень, блоки и тёмные расщелины (считаем только на крутом)
	if (slope > 0.45) {
		vec2 cuv = vec2(wp.x + wp.z, wp.y);
		float blocks = vnoise(cuv * vec2(1.2, 0.5));
		float crev = smoothstep(0.72, 0.82, vnoise(cuv * vec2(1.6, 0.25)));
		vec3 cliff = lin(vec3(0.43, 0.42, 0.39)) * (0.78 + blocks * 0.3) * (1.0 - crev * 0.45);
		c = mix(c, cliff, smoothstep(0.5, 0.7, slope));
	}
	// особые участки: гарь, болото, курумник, бурелом (края рваные от шума)
	float ze = (s - 0.5) * 0.26 + (big - 0.5) * 0.16;
	float kb = smoothstep(0.35, 0.65, zw.x + ze);
	float kg = smoothstep(0.35, 0.65, zw.y + ze);
	float swd = clamp(zw.z, 0.0, 1.0);   // реальная глубина трясины (main.swamp_depth_at / 1.45): цвет совпадает с опасностью
	float kw = smoothstep(0.35, 0.65, zw.w + ze);
	// гарь: обугленная земля, пепел лишь слегка высветляет её (раньше — контрастные чёрно-белые пятна)
	// (участки считаются только там, где их доля не нулевая: вне гари/болота результат тот же, а ~15 шумов на пиксель не нужны)
	if (kb > 0.0) {
		vec3 ash = mix(lin(vec3(0.10, 0.09, 0.08)), lin(vec3(0.19, 0.18, 0.16)), smoothstep(0.25, 0.85, big * 0.7 + s * 0.3));
		ash = mix(ash, lin(vec3(0.16, 0.20, 0.09)), smoothstep(0.6, 0.9, big) * 0.25);
		c = mix(c, ash, kb);
	}
	// свежая гарь после пожара: уголь и пепел; через дни — молодая поросль, потом розовый кипрей
	vec2 buv = (wp.xz + burn_size * 0.5) / burn_size;   // карта пожара привязана к центру мира; вне неё (потоковый мир) гари нет
	vec2 bm = (buv.x < 0.0 || buv.y < 0.0 || buv.x > 1.0 || buv.y > 1.0) ? vec2(0.0) : texture(burn_map, buv).rg;
	float bch = smoothstep(0.3, 0.6, bm.r + (s - 0.5) * 0.45);
	if (bch > 0.001) {
		vec3 coal = mix(lin(vec3(0.05, 0.045, 0.04)), lin(vec3(0.2, 0.19, 0.18)), smoothstep(0.55, 0.8, vnoise(wp.xz * 1.9 + 7.0)) * 0.8);
		float grow = smoothstep(0.12, 0.7, bm.g + (s - 0.5) * 0.3);
		float bloom = smoothstep(0.55, 0.72, vnoise(wp.xz * 1.3 + 3.0)) * smoothstep(0.5, 0.95, bm.g);
		vec3 bc2 = mix(coal, lin(vec3(0.22, 0.34, 0.12)) * (0.85 + fine * 0.3), grow * 0.85);
		bc2 = mix(bc2, lin(vec3(0.7, 0.26, 0.5)), bloom * 0.7);
		c = mix(c, bc2, bch);
	}
	float bog_water = 0.0;
	if (kg > 0.0) {
		// Болото: не одно зелёное пятно, а торф, моховые островки и мокрые окна.
		float bog_macro = vnoise(wp.xz * 0.11 + vec2(17.0, -9.0));
		float bog_moss = smoothstep(0.42, 0.72, vnoise(wp.xz * 0.22 + vec2(-4.0, 13.0)));
		float bog_peat = smoothstep(0.36, 0.68, vnoise(wp.xz * 0.19 + vec2(8.0, 21.0)));
		vec3 bog = mix(lin(vec3(0.34, 0.39, 0.17)), lin(vec3(0.20, 0.27, 0.12)), smoothstep(0.3, 0.7, s));
		bog = mix(bog, lin(vec3(0.43, 0.34, 0.20)), bog_peat * 0.62);
		bog = mix(bog, lin(vec3(0.48, 0.53, 0.25)), bog_moss * 0.72);
		bog = mix(bog, lin(vec3(0.08, 0.13, 0.10)), smoothstep(0.64, 0.78, big + bog_macro * 0.25) * 0.7);
		// irregular, shallow standing-water pockets, edged by dark saturated peat
		float bog_water_mask = smoothstep(0.5, 0.7, vnoise(wp.xz * 0.16 + vec2(29.0, 4.0))) * (1.0 - bog_moss * 0.7);
		bog_water = bog_water_mask * kg * (0.25 + wet * 0.75) * (1.0 - smoothstep(0.08, 0.2, swd));
		bog = mix(bog, lin(vec3(0.10, 0.19, 0.20)), bog_water * 0.9);
		// кочки: плотные моховые бугры там, где болото держит; топкий торф темнеет; «окна» — открытая чёрная вода
		float safe_k = 1.0 - smoothstep(0.08, 0.2, swd);
		float hum = smoothstep(0.52, 0.72, vnoise(wp.xz * 0.9 + vec2(3.0, 8.0)) * 0.7 + vnoise(wp.xz * 2.3) * 0.3);
		bog = mix(bog, lin(vec3(0.50, 0.57, 0.24)) * (0.9 + fine * 0.2), hum * safe_k * 0.85);
		bog = mix(bog, lin(vec3(0.17, 0.12, 0.07)), smoothstep(0.15, 0.4, swd) * 0.75);
		float bog_win = smoothstep(0.42, 0.56, swd + (bog_macro - 0.5) * 0.14);
		bog = mix(bog, lin(vec3(0.045, 0.095, 0.085)), bog_win * 0.96);
		// пузыри газа поднимаются в топи и лопаются кольцами
		vec2 bq = wp.xz * 1.15;
		vec2 bcell = floor(bq);
		vec2 bfr = fract(bq) - 0.5;
		float bph = fract(TIME * 0.35 + h21(bcell));
		float bon = step(0.7, h21(bcell + 7.7)) * smoothstep(0.3, 0.5, swd);
		float bring = smoothstep(0.045, 0.0, abs(length(bfr) - bph * 0.42)) * (1.0 - bph) * bon;
		bog = mix(bog, lin(vec3(0.62, 0.72, 0.6)), bring * 0.8);
		bog_water = max(bog_water, bog_win);
		c = mix(c, bog, kg);
	}
	c = mix(c, lin(litter) * (0.8 + fine * 0.3), kw * 0.6);
	// дно и берег: песок с округлыми камешками (только у воды)
	float sh = smoothstep(water_y + 0.5, water_y - 0.1, wp.y);
	if (sh > 0.01) {
		vec2 pq = wp.xz * 1.6 + vec2(vnoise(wp.xz * 1.3), vnoise(wp.zx * 1.3 + 5.0)) * 0.9;
		vec2 cell = floor(pq);
		vec2 f = fract(pq) - 0.5;
		float pr = h21(cell);
		float peb = 0.5 * smoothstep(0.32, 0.22, length(f + (vec2(h21(cell + 3.1), h21(cell + 7.7)) - 0.5) * 0.3)) * step(0.6, pr);
		vec3 bc = mix(lin(bed), lin(mix(vec3(0.42, 0.42, 0.38), vec3(0.62, 0.58, 0.48), pr)), peb);
		c = mix(c, bc * (0.9 + fine * 0.2), sh);
	}
	// Широкие цветовые пятна + мягкая постеризация: мультяшная палитра без мелкого шума.
	c *= 0.93 + paint_detail * 0.10;
	vec3 cg = sqrt(max(c, vec3(0.0)));  // уровни считаем в гамме, иначе тёмная земля округляется в чёрный
	vec3 poster = pow(floor(cg * 12.0 + 0.5) / 12.0, vec3(2.0));
	c = mix(c, poster, 0.22);
	// build: натоптанная тропа и расчищенная площадка — вытертая трава, утоптанная земля
	float worn = smoothstep(0.25, 0.65, v_wear + (s - 0.5) * 0.25);
	c = mix(c, lin(vec3(0.36, 0.29, 0.2)) * (0.85 + fine * 0.3), worn * 0.8);
	// грязь: тёмная, мокрая, блестит; лужицы в низинах
	float mudv = clamp(v_md / 0.12, 0.0, 1.0) * smoothstep(0.1, 0.4, v_mf + (s - 0.5) * 0.35);
	float puddle = mudv * smoothstep(0.62, 0.72, s + big * 0.2) * clamp(wet * 1.5 + 0.2, 0.0, 1.0);
	c = mix(c, lin(mud_col) * (0.8 + fine * 0.3), mudv);
	c = mix(c, lin(vec3(0.12, 0.11, 0.1)), puddle * 0.6);
	// следы
	float t = 0.0;
	float wall = 0.0;
	vec3 nw = sn;
	if (v_patch > 0.5) {
		vec2 uv = wp.xz / track_span;
		float fade = track_fade(uv) * track_edge(wp.xz) * 1.25;
		float cap = v_sd + v_md + 0.03 * wet;
		float e = track_res;
		t = min(texture(track_tex, uv).r * fade, cap);
		float tx = min(texture(track_tex, uv + vec2(e / track_span, 0.0)).r * fade, cap) - min(texture(track_tex, uv - vec2(e / track_span, 0.0)).r * fade, cap);
		float tz = min(texture(track_tex, uv + vec2(0.0, e / track_span)).r * fade, cap) - min(texture(track_tex, uv - vec2(0.0, e / track_span)).r * fade, cap);
		vec3 g = sn / max(sn.y, 0.05);
		nw = normalize(vec3(g.x + tx / (2.0 * e), 1.0, g.z + tz / (2.0 * e)));
		// стенка следа: чёткий тонкий контур
		wall = smoothstep(0.3, 1.5, length(vec2(tx, tz)) / (2.0 * e));
	}
	// снег: слой по глубине сугроба, на кручах не держится
	float cover = smoothstep(0.012, 0.07, v_sd + (fine - 0.5) * 0.02) * smoothstep(0.35, 0.6, wn.y + (s - 0.5) * 0.1);
	cover = max(cover, smoothstep(0.2, 0.5, snow + wn.y * 0.2 - 0.2) * step(0.01, snow) * 0.5 * smoothstep(0.5, 0.7, wn.y));
	float drift = clamp(v_sd / 0.8, 0.0, 1.0);
	float packed = smoothstep(0.2, 0.6, v_wear);
	vec3 sc = vec3(0.64, 0.675, 0.76) * (0.94 + fine * 0.05 + drift * 0.04);
	sc = mix(sc, vec3(0.6, 0.63, 0.7) * (0.9 + fine * 0.15), packed * 0.7);
	// в яме снег голубеет и темнеет, на дне грязного следа стоит вода
	// в яме — лёгкая прохладная тень, глубже чуть темнее; стенки рисует нормаль
	float hole = smoothstep(0.0, 0.03, t) * 0.5 + smoothstep(0.05, 0.6, t) * 0.5;
	sc = mix(sc, sc * vec3(0.8, 0.85, 0.94), hole);
	sc *= 1.0 - wall * vec3(0.3, 0.26, 0.18);
	sc = mix(sc, c * 0.6 + sc * 0.4, smoothstep(0.9, 1.0, t / max(v_sd, 0.001)) * step(0.05, t) * 0.6);
	vec3 mudt = c * (1.0 - smoothstep(0.0, 0.15, t) * 0.6) * (1.0 - wall * 0.3);
	c = mix(mudt, sc, cover);
	c *= 1.0 - wet * 0.25 * (1.0 - cover);
	// роса темнит землю, иней белит её пятнами (тропа и следы героя иней не держат), лужи и грязь подёргиваются ледком
	float bare = 1.0 - cover;
	if (dew_k > 0.0) {
		c *= 1.0 - dew_k * 0.1 * bare;
	}
	if (frost_k > 0.0) {
		float fm = smoothstep(0.3, 0.7, s * 0.6 + fine * 0.4 + frost_k * 0.3) * frost_k * bare * (1.0 - worn * 0.7);
		c = mix(c, vec3(0.34, 0.38, 0.44) * (0.9 + fine * 0.15), fm * 0.6);
		c = mix(c, vec3(0.42, 0.52, 0.6), max(puddle, mudv * 0.5) * frost_k * bare * 0.6);
	}
	// поверхность снега: застружины, вытянутые по ветру, и редкие искры наста (раньше снег был ровной заливкой)
	vec2 sp = vec2(wp.x * 0.55 + wp.z * 0.2, wp.z * 1.1 - wp.x * 0.1);
	float sr0 = vnoise(sp) * 0.65 + vnoise(sp * 2.7 + 5.0) * 0.35;
	float srx = vnoise(sp + vec2(0.1, 0.0)) * 0.65 + vnoise((sp + vec2(0.1, 0.0)) * 2.7 + 5.0) * 0.35;
	float srz = vnoise(sp + vec2(0.0, 0.1)) * 0.65 + vnoise((sp + vec2(0.0, 0.1)) * 2.7 + 5.0) * 0.35;
	float near_k = 1.0 - smoothstep(12.0, 38.0, -VERTEX.z);
	float rk = cover * (1.0 - wall) * (0.35 + 0.65 * near_k);
	nw = normalize(nw + vec3(-(srx - sr0), 0.0, -(srz - sr0)) * 2.6 * rk);
	c *= 1.0 + (sr0 - 0.5) * 0.10 * cover;
	float spark = step(0.9935, h21(floor(wp.xz * 34.0))) * near_k * cover;
	EMISSION = vec3(0.6, 0.68, 0.8) * spark * 0.35;
	ALBEDO = c * 0.88 + vec3(0.018, 0.024, 0.017);   // подъём теней: лесная подстилка не должна уходить в чёрное
	float gloss = max(wet, mudv * 0.8) * (1.0 - cover);
	float bog_gloss = bog_water * (1.0 - cover);
	ROUGHNESS = mix(mix(1.0, 0.6, wet), 0.85, cover) - gloss * 0.2 * mudv - puddle * 0.2 - bog_gloss * 0.22;
	SPECULAR = (mudv * 0.2 + puddle * 0.15 + bog_gloss * 0.12) * (1.0 - cover);
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);
}
