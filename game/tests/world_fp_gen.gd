extends SceneTree
## Генератор «золотых» отпечатков старого мира (gen_ver 3): WORLD_FP_SCRIPT=путь к main.gd, WORLD_FP_OUT=файл json.
##   WORLD_FP_SCRIPT=/tmp/orig/main_orig.gd WORLD_FP_OUT=res://tests/golden/world_fp_v3.json godot --headless --script res://tests/world_fp_gen.gd
const SEEDS := [20261127, 1, 7, 12345, 99991, 424242]

static func fingerprint(m: Object, gv: int, sd: int) -> Dictionary:
	m.set("map_seed", sd)
	m.set("gen_ver", gv)
	m._setup_noise()
	var acc_h := 0.0
	var acc_f := 0.0
	var acc_l := 0.0
	var acc_z := 0
	var acc_w := 0.0
	var n := 0
	for ix in range(-256, 257, 16):
		for iz in range(-256, 257, 16):
			var x := float(ix) + 0.37
			var z := float(iz) - 0.21
			acc_h += m.height(x, z) * (1.0 + float(n % 7) * 0.01)
			acc_f += m.forest_density(x, z) * (1.0 + float(n % 5) * 0.01)
			acc_l += m.lake_k(x, z) + m.river_dist(x, z) * 0.001
			acc_z += int(m.zone(x, z)) * (1 + n % 3)
			acc_w += m.wet_k(x, z, m.height(x, z))
			n += 1
	return {"h": snappedf(acc_h, 0.0001), "f": snappedf(acc_f, 0.0001), "l": snappedf(acc_l, 0.0001), "z": acc_z, "w": snappedf(acc_w, 0.0001), "n": n}

func _initialize() -> void:
	var m = load(OS.get_environment("WORLD_FP_SCRIPT")).new()
	var out := {}
	for sd in SEEDS:
		out[str(sd)] = fingerprint(m, 3, sd)
	var f := FileAccess.open(OS.get_environment("WORLD_FP_OUT"), FileAccess.WRITE)
	f.store_string(JSON.stringify(out, "\t"))
	f.close()
	print("WORLD_FP_GEN done ", out.size())
	quit(0)
