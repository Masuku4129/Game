shader_type spatial;
// Земля «Колеи»: 4 материала (грязь / грунт / трава / лесная подстилка) по весам из цвета вершин, мокрая после дождя.
uniform sampler2D mud_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D dirt_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D floor_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D floor_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float wet : hint_range(0.0, 1.0) = 0.7;
varying vec3 wpos;

float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vn(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y);
}

void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }

void fragment() {
	vec2 p = wpos.xz;
	vec4 w = COLOR;
	float s = w.r + w.g + w.b + w.a + 0.0001;
	w /= s;
	// макро-вариация: убирает повторяемость текстур
	float mac = 0.82 + 0.36 * vn(p * 0.045) + 0.12 * (vn(p * 0.31) - 0.5);
	vec4 m = texture(mud_a, p * 0.28);
	vec3 d = texture(dirt_a, p * 0.22).rgb;
	vec3 g = texture(grass_a, p * 0.17).rgb;
	vec3 f = texture(floor_a, p * 0.2).rgb;
	vec3 alb = m.rgb * w.r + d * w.g + g * w.b + f * w.a;
	// мокрые участки темнее
	float wetk = wet * (w.r * (0.6 + 0.4 * m.a) + w.g * 0.5 + w.a * 0.35 + w.b * 0.25);
	ALBEDO = alb * mac * (1.0 - 0.38 * wetk);
	vec3 nm = texture(mud_n, p * 0.28).rgb * w.r + texture(dirt_n, p * 0.22).rgb * w.g + texture(grass_n, p * 0.17).rgb * w.b + texture(floor_n, p * 0.2).rgb * w.a;
	NORMAL_MAP = nm;
	NORMAL_MAP_DEPTH = 1.1;
	ROUGHNESS = clamp(mix(0.92, 0.38, wetk * (0.5 + 0.5 * w.r)), 0.2, 1.0);
	SPECULAR = 0.35 + 0.35 * wetk;
}
