shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
// Хвоя / листва: цвет в вершинах, мелкая «игольчатая» текстура в трипланаре, лёгкое просвечивание против солнца, ветер.
uniform sampler2D detail : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float wind = 1.0;
uniform float tint_mix = 0.0;
uniform vec3 tint : source_color = vec3(1.0);
varying vec3 wp;
varying vec3 lp;

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = max(VERTEX.y, 0.0);
	float sw = sin(TIME * 1.3 + w.x * 0.21 + w.z * 0.17) * 0.5 + sin(TIME * 2.1 + w.x * 0.5) * 0.25;
	VERTEX.x += sw * 0.012 * h * wind * (0.4 + COLOR.a * 0.0);
	VERTEX.z += sw * 0.008 * h * wind;
	wp = w;
	lp = VERTEX;
}

void fragment() {
	vec3 n = normalize(NORMAL);
	vec3 a = abs((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec2 uv = wp.xz * 1.6 + wp.y * 0.9;
	vec3 d = texture(detail, uv).rgb;
	float dv = dot(d, vec3(0.33));
	vec3 col = COLOR.rgb * mix(vec3(1.0), tint, tint_mix);
	col *= 0.72 + 0.56 * dv;
	ALBEDO = col;
	ROUGHNESS = 0.82;
	SPECULAR = 0.15;
	BACKLIGHT = col * 0.5;
	if (!FRONT_FACING) { NORMAL = -NORMAL; }
}
