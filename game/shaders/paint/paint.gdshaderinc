vec3 lin(vec3 c) { return pow(c, vec3(2.2)); }
// Мультяшный цвет: чуть насыщеннее и сведён к крупным цветовым пятнам (постеризация).
vec3 cartoon(vec3 c) {
	float l = dot(c, vec3(0.3, 0.55, 0.15));
	c = max(mix(vec3(l), c, 1.22), vec3(0.0));
	// Постеризация в гамма-пространстве: в линейном floor() обнулял всё тёмное (<0,08) — тени листвы и земли
	// проваливались в чёрное. Здесь темнота сохраняет оттенок.
	vec3 g = pow(c, vec3(0.4545));
	g = mix(g, floor(g * 7.0 + 0.5) / 7.0, 0.5);
	// подъём теней: тёмная зелень листвы и камня имела альбедо ~0,01 и после экспозиции давала чёрные пятна
	return pow(g, vec3(2.2)) * 0.82 + vec3(0.022, 0.03, 0.022);
}
// Живописный свет: мягкая «ступень» света вместо физически точного затухания,
// тени уходят в холодный цвет, освещённые стороны — в тёплый.
uniform vec3 shade_cool = vec3(0.60, 0.68, 0.88);
uniform float ramp_lo = -0.05;
uniform float ramp_hi = 0.45;
uniform float shadow_fill = 0.95;
uniform float ramp_soft = 0.0;   // 0 — резкие ступени (мультяшно), 1 — плавный переход (сугробы читаются объёмом)

void light() {
	float ndl = dot(NORMAL, LIGHT);
	// мультяшный свет: три ступени (тень / полутень / свет) с узким переходом — дёшево и читаемо
	float band = smoothstep(ramp_lo - 0.02 - 0.2 * ramp_soft, ramp_lo + 0.05 + 0.2 * ramp_soft, ndl) * 0.55 + smoothstep(ramp_hi - 0.04 - 0.3 * ramp_soft, ramp_hi + 0.04 + 0.3 * ramp_soft, ndl) * 0.45;
	if (!LIGHT_IS_DIRECTIONAL) {
		// факел, лампа, костёр: свет только с расстоянием (ATTENUATION), без холодной подсветки теней.
		// Раньше она добавлялась всей земле в радиусе света без затухания — ночью снег вокруг героя
		// выгорал плоским кругом, а «пятно» факела не зависело от расстояния.
		DIFFUSE_LIGHT += vec3(1.0, 0.97, 0.9) * band * ATTENUATION * LIGHT_COLOR / PI;
	} else {
		float t = band * mix(0.3, 1.0, smoothstep(0.3, 0.65, ATTENUATION));
		// тень не проваливается в черноту: холодная подсветка от неба (shadow_fill)
		vec3 c = mix(lin(shade_cool) * shadow_fill, vec3(1.0, 0.95, 0.85), t);
		DIFFUSE_LIGHT += c * LIGHT_COLOR / PI;
	}
}

// Мазки: вытянутый шум для живописной неровности цвета.
// хеш без sin(): на мобильных GPU sin больших чисел неточен и даёт квадраты
float h21(vec2 p) {
	p = mod(p, 1024.0);
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), f.x), mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), f.x), f.y);
}
float strokes(vec2 p) {
	// одно пятно шума вместо двух слоёв: мультяшная заливка дешевле и чище
	return vnoise(vec2(p.x * 0.35 + p.y * 0.2, p.y * 1.6 - p.x * 0.3));
}

float whash3(vec3 p) { p = mod(p, 1024.0); p = fract(p * 0.1031); p += dot(p, p.zyx + 31.32); return fract((p.x + p.y) * p.z); }
// Осенний цвет кроны: у каждого дерева свой оттенок (r — хеш дерева) — от лимонного до багряного.
uniform float autumn_red = 0.55;
vec3 autumn_col(vec3 base, float g, float r) {
	vec3 a = lin(base);
	a = mix(a, lin(vec3(0.86, 0.72, 0.26)), (1.0 - smoothstep(0.0, 0.35, r)) * 0.5);
	a = mix(a, lin(vec3(0.72, 0.3, 0.14)), smoothstep(0.6, 1.0, r) * autumn_red);
	return a * mix(0.62, 1.05, g);
}
