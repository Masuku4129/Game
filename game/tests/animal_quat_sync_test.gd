extends SceneTree
## Темп клипов Quaternius = скорость тела / естественная скорость опоры клипа (walk_v в skin.gd).
const Animal = preload("res://scripts/animal.gd")
const SK = preload("res://scripts/skin.gd")

class MockWorld extends Node3D:
	func ground_at(_x: float, _z: float) -> float:
		return 0.0

func _initialize() -> void:
	var world := MockWorld.new()
	var ok := true
	for kind in ["roe", "deer", "wolf", "fox"]:
		var a := Animal.new()
		var ap := AnimationPlayer.new()
		var model := Node3D.new()
		a.main = world
		a.kind = kind
		a.scale_k = 1.0
		a.parts = {"ap": ap, "model": model, "L": 1.2, "cur": ""}
		a.sp = {"walk": 1.3, "run": 12.0}
		a.state = "walk"
		a.swim_k = 0.0
		a.add_child(ap)
		a.add_child(model)
		var wv: float = SK.ANIMALS[kind]["walk_v"]
		a.speed = 1.3
		for _i in 40:
			a._animate_model(0.1)
		var want := clampf(1.3 / wv, 0.45, 2.6)
		var good := absf(ap.speed_scale - want) < 0.03
		print("QUAT_SYNC ", kind, " walk_v=", wv, " speed_scale=", snappedf(ap.speed_scale, 0.01), " want=", snappedf(want, 0.01), " ok=", good)
		ok = ok and good
		a.free()
	world.free()
	print("ANIMAL_QUAT_SYNC_TEST passed=", ok)
	quit(0 if ok else 1)
