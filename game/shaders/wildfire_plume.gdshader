shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, fog_disabled;
// Дальний столб дыма над пожаром: вертикальный билборд. Днём серо-бурый, ночью у основания светится оранжевым.
uniform float night = 0.0;
uniform float day = 1.0;
varying float vdist;

void vertex() {
	// билборд только вокруг оси Y; масштаб берём из модели
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	mat4 m = mat4(INV_VIEW_MATRIX[0] * sx, vec4(0.0, sy, 0.0, 0.0), INV_VIEW_MATRIX[2], MODEL_MATRIX[3]);
	m[1] = vec4(0.0, sy, 0.0, 0.0);
	MODELVIEW_MATRIX = VIEW_MATRIX * m;
	vdist = -(VIEW_MATRIX * MODEL_MATRIX[3]).z;
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	// ближе 40 м сплошной лист невидим (альфа и свечение умножаются на smoothstep(40, 110, vdist) = 0)
	if (vdist <= 40.0) {
		discard;
	}
	float h = 1.0 - UV.y;                     // 0 у земли, 1 наверху
	float wob = (noise(vec2(h * 4.0 - TIME * 0.35, TIME * 0.05)) - 0.5) * 0.5 * h;
	float x = (UV.x - 0.5) * 2.0 + wob;
	float width = mix(0.35, 1.0, smoothstep(0.0, 0.8, h));
	float body = 1.0 - smoothstep(width * 0.55, width, abs(x));
	if (body <= 0.0) {
		discard;   // вне столба и альфа, и свечение (оно умножено на body) равны нулю
	}
	float a = body * smoothstep(0.0, 0.06, h) * (1.0 - smoothstep(0.5, 1.0, h));
	a *= 0.42 + 0.2 * noise(vec2(x * 3.0, h * 6.0 - TIME * 0.4));
	a *= smoothstep(40.0, 110.0, vdist);      // вблизи сплошной лист не нужен: там работают частицы
	vec3 smoke = mix(vec3(0.16, 0.15, 0.14), vec3(0.42, 0.4, 0.38), day);
	float glow = pow(max(1.0 - h * 1.6, 0.0), 2.0) * night * body;
	ALBEDO = mix(smoke, vec3(1.0, 0.42, 0.1), clamp(glow, 0.0, 1.0));
	ALPHA = clamp(a + glow * 0.35 * smoothstep(40.0, 110.0, vdist), 0.0, 0.75);
}
