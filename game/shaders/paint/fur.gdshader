shader_type spatial;
render_mode cull_back;
#include "res://shaders/paint/paint.gdshaderinc"
// Шерсть мазками: цвет из вершин (спина темнее, брюхо светлее), штрихи вдоль тела,
// мягкий живописный свет и тёплый контровой край. Полосы для тигра.
uniform float stripes = 0.0;
// узор по маске COLOR.a: 1 — пятна (рысь, кабарга), 2 — поперечная рябь (глухарка)
uniform float spots = 0.0;
uniform vec3 tint = vec3(1.0);
// выводок: 1 — светлые пятна по спине (оленята), 2 — продольные полосы (поросята); узор в системе тела
uniform float young = 0.0;
uniform bool use_vc = true;
uniform float snow = 0.0;
uniform float wet = 0.0;
varying vec3 wn;
varying vec3 lp;

// Постеризация по яркости, а не по каналам: покраска каналов по отдельности давала на тёмно-коричневой шерсти
// (лось, кабан) рыжие и оливковые пятна — «блики» на спине. Оттенок сохраняется, ступени остаются мягкими.
vec3 fur_cartoon(vec3 c) {
	float l0 = dot(c, vec3(0.3, 0.55, 0.15));
	c = max(mix(vec3(l0), c, 1.12), vec3(0.0));
	vec3 g = pow(c, vec3(0.4545));
	float l = max(dot(g, vec3(0.3, 0.55, 0.15)), 0.001);
	float lq = mix(l, floor(l * 9.0 + 0.5) / 9.0, 0.45);
	g *= lq / l;
	return pow(g, vec3(2.2)) * 0.82 + vec3(0.022, 0.03, 0.022);
}

void vertex() {
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	lp = VERTEX * length(MODEL_MATRIX[0].xyz);   // метры в системе тела: узор не «плывёт» вместе с движением зверя
}

void fragment() {
	vec3 base = use_vc ? COLOR.rgb : tint;
	base = lin(base);
	float s = vnoise(vec2(UV.x * 7.0, UV.y * 2.0));
	vec3 c = base * mix(0.78, 1.12, s);
	if (stripes > 0.5) {
		float st = sin(UV.y * 26.0 + vnoise(UV * vec2(4.0, 9.0)) * 5.0 + UV.x * 3.0);
		float m = smoothstep(0.55, 0.7, st) * smoothstep(0.15, 0.45, COLOR.g);
		c = mix(c, lin(vec3(0.08, 0.06, 0.05)), m);
	}
	if (spots > 0.5) {
		float pm = COLOR.a;
		if (spots < 1.5) {
			float sp = vnoise(UV * vec2(34.0, 15.0)) * 0.75 + vnoise(UV * vec2(70.0, 30.0)) * 0.25;
			c *= 1.0 - smoothstep(0.6, 0.7, sp) * 0.45 * pm;
		} else {
			float br = sin(UV.y * 140.0 + vnoise(UV * vec2(14.0, 40.0)) * 4.0) * 0.6 + vnoise(UV * vec2(40.0, 60.0)) * 0.8;
			c *= 1.0 - smoothstep(0.45, 0.9, br) * 0.35 * pm;
		}
	}
	if (young > 0.5) {
		float dm = smoothstep(0.0, 0.5, wn.y);
		if (young < 1.5) {
			vec2 q = lp.xz * 20.0;
			vec2 g = floor(q);
			vec2 f = fract(q) - 0.5;
			vec2 o = (vec2(h21(g + 7.1), h21(g + 3.7)) - 0.5) * 0.45;
			float sp = (1.0 - smoothstep(0.17, 0.26, length(f - o))) * step(0.3, h21(g));
			c = mix(c, lin(vec3(0.9, 0.82, 0.68)), sp * dm * 0.85);
		} else {
			float st = smoothstep(0.34, 0.44, abs(fract(lp.x * 11.0 + 0.5) - 0.5)) * (1.0 - smoothstep(0.46, 0.5, abs(fract(lp.x * 11.0 + 0.5) - 0.5)));
			c = mix(c, lin(vec3(0.74, 0.6, 0.42)), st * dm * 0.8);
		}
	}
	c = mix(c, vec3(0.85, 0.88, 0.92), smoothstep(0.55, 0.9, wn.y) * snow * 0.6);
	c *= 1.0 - wet * 0.25;
	ALBEDO = fur_cartoon(c);
	ROUGHNESS = mix(0.95, 0.55, wet);
	SPECULAR = 0.15;
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	EMISSION = base * rim * 0.12;
}
