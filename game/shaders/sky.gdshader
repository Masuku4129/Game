shader_type sky;
// Небо игры: градиент как у ProceduralSkyMaterial + солнечный диск и ореол, ночью звёзды и луна с фазой.
// Все направления и цвета задаёт main.gd (_update_sky) четыре раза в секунду; ночью без огня небо — единственный свет.
uniform vec3 top_color : source_color = vec3(0.31, 0.41, 0.53);
uniform vec3 horizon_color : source_color = vec3(0.58, 0.62, 0.64);
uniform vec3 ground_horizon_color : source_color = vec3(0.5, 0.53, 0.55);
uniform vec3 ground_bottom_color : source_color = vec3(0.2, 0.22, 0.24);
uniform float sky_curve = 0.15;
uniform float sun_angle_max = 25.0;
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform vec3 sun_color : source_color = vec3(1.0, 0.9, 0.7);
uniform float sun_k = 1.0;
uniform vec3 moon_dir = vec3(0.0, -1.0, 0.0);
uniform float moon_phase = 0.5;   // 0 новолуние, 0,5 полнолуние
uniform float moon_k = 0.0;       // яркость диска: фаза, облака; 0 — не видна
uniform float star_k = 0.0;       // яркость звёзд: ночь, облака, луна
// Время мерцания звёзд приходит от main.gd (15 Гц, только пока звёзды видны). Встроенный TIME нельзя: движок считает небо
// «зависящим от времени» и каждый кадр заново рендерит и фильтрует радиансную карту (6 граней + MIP-цепочка), даже днём.
uniform float star_t = 0.0;

float h13(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

void sky() {
	vec3 d = normalize(EYEDIR);
	float y = d.y;
	vec3 col;
	if (y >= 0.0) {
		float c = clamp(y, 0.0, 1.0);
		col = mix(horizon_color, top_color, clamp(1.0 - pow(1.0 - c, 1.0 / max(sky_curve, 0.02)), 0.0, 1.0));
	} else {
		float c = clamp(-y, 0.0, 1.0);
		col = mix(ground_horizon_color, ground_bottom_color, clamp(1.0 - pow(1.0 - c, 3.0), 0.0, 1.0));
	}
	float up = smoothstep(-0.02, 0.06, y);
	if (sun_k > 0.001) {
		float cs = dot(d, sun_dir);
		// ореол и диск отличны от нуля только внутри sun_angle_max градусов от солнца: вне круга acos и pow не нужны
		if (cs > cos(radians(min(sun_angle_max, 89.0)))) {
			float a = degrees(acos(clamp(cs, -1.0, 1.0)));
			float glow = pow(max(1.0 - a / sun_angle_max, 0.0), 12.5);
			float disc = smoothstep(2.4, 1.7, a);
			col += sun_color * (glow * 0.9 + disc * 4.0) * sun_k * up;
		}
	}
	if (star_k > 0.001 && y > 0.0) {
		vec3 p = d * 170.0;
		vec3 id = floor(p);
		float hv = h13(id);
		// звезда есть лишь в ~3 % ячеек: остальные 97 % пикселей не считают положение, размер и мерцание
		if (hv >= 0.968) {
			vec3 f = fract(p);
			vec3 jit = vec3(h13(id + 11.1), h13(id + 23.7), h13(id + 5.3)) * 0.6 + 0.2;
			float r = length(f - jit);
			float sz = mix(0.16, 0.36, h13(id + 91.0));
			float tw = 0.78 + 0.22 * sin(star_t * (1.5 + hv * 4.0) + hv * 40.0);
			float s = smoothstep(sz, 0.0, r) * tw * mix(0.35, 1.0, h13(id + 3.0));
			// звёзды гаснут к горизонту (дымка)
			col += vec3(0.85, 0.9, 1.0) * s * star_k * smoothstep(0.02, 0.35, y) * 3.0;
		}
	}
	if (moon_k > 0.001) {
		float cosa = dot(d, moon_dir);
		float ang = acos(clamp(cosa, -1.0, 1.0));
		float R = 0.052;
		col += vec3(0.55, 0.65, 0.9) * pow(max(cosa, 0.0), 260.0) * 0.18 * moon_k * up;
		if (ang < R * 1.3) {
			vec3 rgt = normalize(cross(moon_dir, vec3(0.0, 1.0, 0.0)));
			vec3 upv = cross(rgt, moon_dir);
			vec3 t = d - moon_dir * cosa;
			vec2 q = vec2(dot(t, rgt), dot(t, upv)) / R;
			float r2 = dot(q, q);
			if (r2 < 1.0) {
				vec3 n = vec3(q.x, q.y, sqrt(1.0 - r2));
				float a2 = moon_phase * 6.2831853;
				vec3 sl = vec3(sin(a2), 0.0, -cos(a2));
				float lit = smoothstep(-0.03, 0.1, dot(n, sl));
				float crater = 0.85 + 0.15 * h13(floor(vec3(q * 7.0, 1.0)));
				float v = (0.05 + 0.95 * lit) * crater;
				col = mix(col, vec3(0.78, 0.82, 0.92) * v * 1.3, smoothstep(1.0, 0.9, sqrt(r2)) * moon_k * up);
			}
		}
	}
	COLOR = col;
}
