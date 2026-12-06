shader_type sky;
// Пасмурное предзакатное небо поздней осени: градиент, низкое солнце за облаками, два слоя облаков по текстуре.
uniform sampler2D clouds : filter_linear_mipmap, repeat_enable;
uniform vec3 sun_dir = vec3(0.4, 0.35, -0.8);
uniform vec3 horizon_col : source_color = vec3(0.80, 0.77, 0.72);
uniform vec3 zenith_col : source_color = vec3(0.36, 0.46, 0.60);
uniform float cover = 0.52;

void sky() {
	vec3 d = EYEDIR;
	float h = clamp(d.y, 0.0, 1.0);
	vec3 col = mix(horizon_col, zenith_col, pow(h, 0.5));
	if (d.y < 0.0) { col = horizon_col * 0.92; }
	float s = max(dot(d, normalize(sun_dir)), 0.0);
	col += vec3(1.0, 0.78, 0.52) * (pow(s, 6.0) * 0.18 + pow(s, 60.0) * 0.45 + pow(s, 900.0) * 2.0);
	if (d.y > 0.0) {
		vec2 uv = d.xz / (d.y + 0.22);
		float c1 = texture(clouds, uv * 0.11 + vec2(TIME * 0.0015, 0.0)).r;
		float c2 = texture(clouds, uv * 0.27 + vec2(0.37, TIME * 0.003)).r;
		float c = c1 * 0.65 + c2 * 0.35;
		float dens = smoothstep(cover - 0.15, cover + 0.25, c) * smoothstep(0.0, 0.18, d.y);
		vec3 cl = mix(vec3(0.58, 0.60, 0.64), vec3(0.97, 0.93, 0.87), pow(clamp(c, 0.0, 1.0), 1.4));
		cl += vec3(1.0, 0.72, 0.45) * pow(s, 8.0) * 0.35;
		col = mix(col, cl, dens * 0.92);
	}
	COLOR = col;
}
