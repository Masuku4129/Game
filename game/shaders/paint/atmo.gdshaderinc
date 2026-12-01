// Роса и иней (weather.gd -> main.gd, 2 раза в секунду): глобальные 0..1, ночью и на рассвете.
global uniform float dew_k;
global uniform float frost_k;
global uniform float sky_light;
// Иней: белёсая шапка на верхних гранях и кончиках, неровная по шуму n; up — «верхность» 0..1, cover — чем закрыть (снег уже скрыл — 0).
vec3 frost_col(vec3 c, float up, float n, float cover) {
	float m = smoothstep(0.35, 0.75, up + (n - 0.5) * 0.45) * frost_k * cover;
	return mix(c, vec3(0.74, 0.8, 0.88), m * 0.8);
}
// Роса: мелкие блестки и лёгкий ободок по краю (rim 0..1), только пока на небе есть свет.
vec3 dew_glint(float rim, vec2 q, float k) {
	// редкие круглые искорки (раньше — квадраты в 13% клеток: белая «чешуя» на кронах)
	vec2 cell = floor(q);
	float on = step(0.965, h21(cell));
	float dot_r = 1.0 - smoothstep(0.12, 0.3, length(fract(q) - 0.5));
	return vec3(0.75, 0.85, 1.0) * (on * dot_r * 0.5 + rim * 0.08) * dew_k * sky_light * k;
}
