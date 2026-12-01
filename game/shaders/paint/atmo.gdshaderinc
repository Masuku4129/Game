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
	float sp = step(0.87, h21(floor(q)));
	return vec3(0.75, 0.85, 1.0) * (sp * 0.65 + rim * 0.25) * dew_k * sky_light * k;
}
