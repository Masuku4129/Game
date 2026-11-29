extends SceneTree
const Animals = preload("res://scripts/animals.gd")

class MockWorld extends Node3D:
	var hero := Node3D.new()
	var rig := Node3D.new()

class MockAP:
	var active := false

class MockAnimal extends Node3D:
	var kind := "roe"
	var far := false
	var _acc := 0.0
	var _sim_tick_interval := 0.08
	var dead := false
	var meat := 1.0
	var state := "wander"
	var parts := {"ap": MockAP.new()}
	var ticks := 0
	var _pv_dur := 0.0
	var _t_seen := -1.0
	var _tick_dt := 0.0
	var _sim_hint := 0.05
	var _anim_iv := 0.0
	var ext_anim := false
	func frame_animate(_d: float) -> void:
		pass
	func pv_step(_d: float) -> void:
		pass
	func tick(_delta: float) -> void:
		ticks += 1

func _initialize() -> void:
	call_deferred("run_test")

func run_test() -> void:
	var world := MockWorld.new()
	root.add_child(world)
	var manager := Animals.new()
	root.add_child(manager)
	manager.main = world
	var near_a := MockAnimal.new()
	var mid_a := MockAnimal.new()
	var far_a := MockAnimal.new()
	near_a.position = Vector3(10.0, 0.0, 0.0)
	mid_a.position = Vector3(45.0, 0.0, 0.0)
	far_a.position = Vector3(80.0, 0.0, 0.0)
	manager.list.append(near_a)
	manager.list.append(mid_a)
	manager.list.append(far_a)
	for i in 57:
		var distant := MockAnimal.new()
		distant.position = Vector3(120.0 + i, 0.0, 120.0)
		manager.list.append(distant)
	for i in 20:
		manager._process(0.05)
	var near_ok := near_a.ticks >= 9  # ближние звери: ~30 Гц (NEAR_DT), а не каждый кадр
	var mid_ok := mid_a.ticks >= 6 and mid_a.ticks <= near_a.ticks
	var far_ok: bool = far_a.ticks <= 2 and not far_a.parts["ap"].active
	print("WILDLIFE_SCHEDULER near=", near_a.ticks, " mid=", mid_a.ticks, " far=", far_a.ticks, " far_anim=", far_a.parts["ap"].active)
	# устаревшая сетка: зверь убежал на 8 м после перестройки; попадание (стрела, удар) обязано его найти
	manager._rebuild_grid()
	near_a.position += Vector3(8.0, 0.0, 0.0)
	var stale_miss: bool = manager.near(near_a.position, 1.0).has(near_a)
	var stale_hit: bool = manager.near(near_a.position, 1.0, 10.0).has(near_a)
	print("WILDLIFE_STALE_GRID plain_finds=", stale_miss, " with_slack_finds=", stale_hit)
	manager.queue_free()
	world.queue_free()
	quit(0 if near_ok and mid_ok and far_ok and stale_hit else 1)
