extends SceneTree
const AnimalModel := preload("res://scripts/animal_model.gd")
## Печатает число треугольников моделей зверей (для замера бюджета).
func _initialize() -> void:
	var tot := 0
	for k in ["moose", "lynx", "wolverine", "muskdeer", "capercaillie", "hare", "squirrel", "boar", "bear", "tiger"]:
		for male in [true, false]:
			for w in [false, true]:
				var root := Node3D.new()
				var d: Dictionary = AnimalModel.build_taiga(root, k, 1.0, male, w)
				var t: int = d["def"]["tris"]
				if male and not w:
					print("TRIS ", k, " ", t)
					tot += t
				root.free()
	print("TRIS_TOTAL ", tot)
	quit()
