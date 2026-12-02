extends SceneTree
## Снимки вспышки молнии: до удара и в пике (xvfb-run -a godot --rendering-driver opengl3 --resolution 1170x540 --script res://tests/storm_shot.gd)
func _initialize() -> void:
	call_deferred("_run")
func _run() -> void:
	OS.set_environment("SAVE_AUTO", "new")
	var m: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(m)
	var w := 0
	while not m.boot_done and w < 4000:
		await process_frame
		w += 1
	for i in 40:
		await process_frame
	var wx = m.weather
	m.day_count = 39
	m.t_hours = 15.0
	wx.next_change = 9999.0
	for p: String in ["cloud", "t_cloud"]:
		wx.set(p, 1.0)
	wx.wind = 2.0
	wx.t_wind = 2.0
	wx.precip = 0.3
	wx.t_precip = 0.3
	wx.temp = 18.0
	wx.gust_timer = 999.0
	var st = wx.storm
	st._lazy()
	for i in 20:
		await process_frame
	root.get_texture().get_image().save_png("/tmp/st_before.png")
	var hp: Vector3 = m.hero.position
	st.strike(hp + Vector3(40, 0, -40), 0)
	for i in 4:
		await process_frame
	print("flash_t=", st.flash_t, " peak=", st.flash_peak, " rect.vis=", st.rect.visible, " a=", st.rect.color.a, " light=", st.light.visible, " e=", st.light.light_energy, " bolt=", st.bolt.visible)
	root.get_texture().get_image().save_png("/tmp/st_flash.png")
	print("thunder slots on: ", st.th_on, " t=", st.th_t, " sfx stats=", m.sfx.stats)
	quit()
