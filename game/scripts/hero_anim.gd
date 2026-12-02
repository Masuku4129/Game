extends RefCounted
## Выбор походки героя и переходы между клипами без рывков (чистые функции, тест: tests/ski_anim_test.gd).
## Замер «земли» клипов — tests/hero_stride_probe.gd: Walk ≈ 0,97 м/с, Jog_Fwd ≈ 4,2 м/с при масштабе 1.
## Что исправлено против старого выбора по одному порогу:
##   • порог шаг/бег с гистерезисом (вход в бег 2,3 м/с, выход 2,0): клип не мигает на границе;
##   • быстрее 5 м/с вместо Jog_Fwd на 1,6× — клип Sprint (его «земля» 6,05 м/с): ноги не «пулемёт»;
##   • шаг тянется до 2,5× (было 1,85×): между 1,8 и 2,2 м/с стопы больше не скользят на 20 %;
##   • медленно (0,12…0,5 м/с) Walk идёт в своём темпе вместо «ползёт в 2,4 раза быстрее земли»;
##   • время перехода зависит от пары клипов (стоп↔шаг, шаг↔бег, присед, лазание, прыжок, сидя);
##   • при смене Walk↔Jog_Fwd↔Sprint фаза шага переносится, а не начинается с нуля (нет «подскока» ног).

const STRIDE_WALK := 0.97
const STRIDE_JOG := 4.2
const STRIDE_SPRINT := 6.05     # Sprint: v_med из hero_stride_probe
const SPRINT_ON := 5.0
const SPRINT_OFF := 4.5
const SPRINT_MIN := 0.8
const SPRINT_MAX := 1.3
const JOG_ON := 2.3
const JOG_OFF := 2.0
const WALK_ON := 0.22
const WALK_OFF := 0.12
const WALK_MIN := 0.22
const WALK_MAX := 2.5
const JOG_MIN := 0.52
const JOG_MAX := 1.7

## Походка по скорости тела v (м/с) с учётом прежней: "idle", "walk", "jog", "sprint".
static func gait(prev: String, v: float) -> String:
	match prev:
		"sprint":
			if v >= SPRINT_OFF:
				return "sprint"
			return "jog" if v >= JOG_OFF else ("walk" if v >= WALK_OFF else "idle")
		"jog":
			if v >= SPRINT_ON:
				return "sprint"
			if v >= JOG_OFF:
				return "jog"
			return "walk" if v >= WALK_OFF else "idle"
		"walk":
			if v >= JOG_ON:
				return "jog"
			return "walk" if v >= WALK_OFF else "idle"
	if v >= SPRINT_ON:
		return "sprint"
	if v >= JOG_ON:
		return "jog"
	return "walk" if v >= WALK_ON else "idle"

## Масштаб времени клипа: скорость стоп по земле равна скорости тела.
static func scale_for(g: String, v: float) -> float:
	if g == "sprint":
		return clampf(v / STRIDE_SPRINT, SPRINT_MIN, SPRINT_MAX)
	if g == "jog":
		return clampf(v / STRIDE_JOG, JOG_MIN, JOG_MAX)
	return clampf(v / STRIDE_WALK, WALK_MIN, WALK_MAX)

## Скорость стоп по земле при выбранной походке (для проверки скольжения).
static func ground_speed(g: String, v: float) -> float:
	if g == "idle":
		return 0.0
	return scale_for(g, v) * (STRIDE_SPRINT if g == "sprint" else (STRIDE_JOG if g == "jog" else STRIDE_WALK))

const GAIT_CLIPS := ["Walk", "Jog_Fwd", "Sprint", "Walk_Carry", "Crouch_Fwd"]

## Время перехода (с) из клипа a в клип b; "" — ничего не играло.
static func blend_time(a: String, b: String) -> float:
	if a == "" or a == b:
		return 0.0
	if b == "ClimbUp_1m":
		return 0.15
	if a == "ClimbUp_1m":
		return 0.28
	if b == "Jump":
		return 0.12
	if a == "Jump" or a == "Jump_Land":
		return 0.2
	if b == "Sitting_Idle" or a == "Sitting_Idle":
		return 0.45
	if b.begins_with("Crouch") or a.begins_with("Crouch"):
		return 0.3
	if b.begins_with("Swim") or a.begins_with("Swim"):
		return 0.3
	if a in GAIT_CLIPS and b in GAIT_CLIPS:
		return 0.3
	if a == "Idle" and b in GAIT_CLIPS:
		return 0.2
	if b == "Idle" and a in GAIT_CLIPS:
		return 0.28
	if b == "Death01":
		return 0.2
	return 0.25

## Переносить ли фазу шага при переходе a → b.
static func keeps_phase(a: String, b: String) -> bool:
	return a != b and a in GAIT_CLIPS and b in GAIT_CLIPS
