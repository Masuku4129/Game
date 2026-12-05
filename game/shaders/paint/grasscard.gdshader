shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/paint/paint.gdshaderinc"
#include "res://shaders/paint/atmo.gdshaderinc"
#include "res://shaders/fade.gdshaderinc"
// Пучок травы мазками: перекрещенные карточки с текстурой штрихов, без одиночных волосков.
uniform sampler2D strokes_tex : filter_linear_mipmap, repeat_disable;
uniform vec3 col_root = vec3(0.17, 0.25, 0.09);
uniform vec3 col_tip = vec3(0.32, 0.38, 0.15);
uniform float wind = 0.0;
uniform float snow = 0.0;
uniform float dry = 0.0;
uniform float grass_r = 38.0;
uniform sampler2D field_tex : filter_linear;
uniform float mud_m = 0.0;
// гарь (wildfire.gd): трава сгорает, потом отрастает; в конце — цветущий кипрей
uniform sampler2D burn_map : filter_linear, hint_default_black;
uniform float burn_size = 512.0;
varying vec3 vburn;
varying float hgt;
varying float vis;
// новая клетка травы вырастает за 0,7 с, а не появляется разом: INSTANCE_CUSTOM.z — время постройки
uniform float grass_now = 0.0;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	hgt = 1.0 - UV.y;
	// Wind animation intentionally disabled: preserve static grass as requested.
	vec2 dv = w.xz - hero_pos.xz;
	float d = length(dv);
	float near = (1.0 - smoothstep(0.2, 0.8, d)) * step(abs(w.y - hero_pos.y + 1.0), 1.5);
	VERTEX += inverse(mat3(MODEL_MATRIX)) * vec3(dv.x / max(d, 0.001), -0.5, dv.y / max(d, 0.001)) * near * hgt * 0.35;
	// под снегом трава уходит целиком, а не расплющивается по земле
	VERTEX *= max(0.0, 1.0 - snow * 1.8);
	// у края области трава плавно вырастает, а не появляется клеткой
	VERTEX *= 1.0 - smoothstep(grass_r - 14.0, grass_r - 2.0, d);
	// в вязкой грязи трава вытоптана и редкая
	vec4 fld = texture(field_tex, ((w.xz + 256.0) / (512.0 / 384.0) + 0.5) / 385.0);
	float mf = fld.b;
	// build: на тропе и расчищенной площадке травы нет (износ = 1 - fld.a)
	VERTEX *= 1.0 - smoothstep(0.3, 0.6, 1.0 - fld.a);
	VERTEX *= 1.0 - smoothstep(0.3, 0.7, mf) * clamp(mud_m / 0.15, 0.0, 1.0) * 0.85;
	if (INSTANCE_CUSTOM.z > 0.0) {
		VERTEX *= clamp((grass_now - INSTANCE_CUSTOM.z) / 0.7, 0.0, 1.0);
	}
	vec2 bm = textureLod(burn_map, (w.xz + burn_size * 0.5) / burn_size, 0.0).rg;
	float bch = smoothstep(0.35, 0.65, bm.r);
	VERTEX *= 1.0 - bch * (1.0 - smoothstep(0.2, 0.9, bm.g) * 0.8);
	vburn = vec3(bch, bm.g, fract(sin(dot(floor(w.xz * 0.9), vec2(12.9898, 78.233))) * 43758.5453));
	NORMAL = vec3(0.0, 1.0, 0.0);
	vis = dist_vis(INSTANCE_CUSTOM, MODEL_MATRIX[3].xyz);
	if (abs(vis) < 0.001) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	// ранний отброс по альфе штрихов (порог 0,5 = ALPHA_SCISSOR_THRESHOLD); выборка до любого discard
	vec4 s = texture(strokes_tex, UV);
	if (s.a < 0.5 || vis_discard(vis, FRAGCOORD.xy)) {
		discard;
	}
	vec3 c = mix(lin(col_root), lin(col_tip), smoothstep(0.0, 1.0, hgt) * (0.7 + s.g * 0.5)) * (0.85 + COLOR.r * 0.3);
	c = mix(c, lin(vec3(0.78, 0.66, 0.38)) * (0.6 + hgt * 0.5), dry);
	if (vburn.x > 0.0) {
		c = mix(c, lin(vec3(0.05, 0.045, 0.04)), vburn.x * (1.0 - smoothstep(0.1, 0.5, vburn.y)));
		c = mix(c, lin(vec3(0.7, 0.26, 0.5)), vburn.x * smoothstep(0.55, 0.95, vburn.y) * step(0.6, vburn.z) * 0.8);
	}
	// иней: белёсые кончики; роса: тусклее и мелкие блестки по верхушкам (только при dew_k/frost_k > 0, uniform-ветви)
	if (frost_k > 0.0) {
		c = frost_col(c, hgt * 0.9 + 0.15, s.g, (1.0 - snow) * (1.0 - vburn.x));
	}
	if (dew_k > 0.0) {
		c *= 1.0 - dew_k * 0.06;
		EMISSION = dew_glint(pow(1.0 - abs(dot(NORMAL, VIEW)), 3.0), UV * vec2(22.0, 44.0) + vburn.z * 40.0, smoothstep(0.25, 0.8, hgt) * (1.0 - vburn.x));
	}
	ALBEDO = cartoon(c);
	ALPHA = s.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	BACKLIGHT = c * 0.4;
}
