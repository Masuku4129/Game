shader_type spatial;
render_mode cull_disabled, diffuse_burley;
uniform sampler2D bark_a : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D bark_n : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float uv_scale = 1.0;
void fragment() {
	vec2 uv = UV * vec2(2.0, 1.0) * uv_scale;
	vec4 t = texture(bark_a, uv);
	ALBEDO = COLOR.rgb * (0.35 + 1.35 * t.rgb);
	ROUGHNESS = 0.92;
	NORMAL_MAP = texture(bark_n, uv).rgb;
	NORMAL_MAP_DEPTH = 1.2;
}
