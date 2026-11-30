shader_type spatial;
// Брусчатка Эрниола: тёмная мокрая в переулках, светлые плиты на площади, кольцевая инкрустация вокруг фонтана.
uniform vec4 plaza_rect = vec4(-26.0, -26.0, 26.0, 26.0);
uniform vec2 center = vec2(0.0, 4.0);
varying vec3 wp;

float h21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	bool inside = wp.x > plaza_rect.x && wp.x < plaza_rect.z && wp.z > plaza_rect.y && wp.z < plaza_rect.w;
	vec2 uv = wp.xz * (inside ? 0.7 : 1.9);
	float row = floor(uv.y);
	uv.x += mod(row, 2.0) * 0.5;
	vec2 id = floor(uv);
	vec2 f = fract(uv);
	float r = h21(id);
	vec2 e = min(f, 1.0 - f);
	float edge = smoothstep(0.0, inside ? 0.05 : 0.12, min(e.x, e.y * (inside ? 1.0 : 1.6)));
	vec3 base = inside ? mix(vec3(0.30, 0.30, 0.32), vec3(0.42, 0.41, 0.43), r) : mix(vec3(0.09, 0.085, 0.09), vec3(0.17, 0.155, 0.16), r);
	base *= 0.85 + 0.3 * h21(id + 7.0);
	float d = length(wp.xz - center);
	if (inside) {
		// кольца вокруг фонтана
		float ring = 0.0;
		ring += smoothstep(0.16, 0.0, abs(d - 7.0));
		ring += smoothstep(0.16, 0.0, abs(d - 12.5));
		base = mix(base, vec3(0.55, 0.43, 0.22), clamp(ring, 0.0, 1.0) * 0.8);
		// дорожка к лестнице замка
		float path = smoothstep(0.2, 0.0, abs(abs(wp.x) - 5.0)) * step(wp.z, 1.0);
		base = mix(base, vec3(0.5, 0.4, 0.22), path * 0.6);
	}
	base *= mix(0.35, 1.0, edge);
	ALBEDO = base;
	ROUGHNESS = inside ? 0.55 : 0.28;     // мокрые переулки блестят
	SPECULAR = 0.5;
}
