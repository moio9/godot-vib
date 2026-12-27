extends "res://scene_check.gd"

const PREFIX := "rendering/global_illumination/hddagi/"

class ProbeObserver extends CompositorEffect:
	var lock := Mutex.new()
	var snapshot := {}
	func _init() -> void:
		effect_callback_type = EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT

	func _render_callback(_type: int, data: RenderData) -> void:
		var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
		if not buffers:
			return
		var sizes := {"full": buffers.get_internal_size()}
		for scope in [&"hddagi_screen_probes", &"hddagi_screen_probe_denoiser", &"hddagi_specular_reflections"]:
			for key in [&"reprojection", &"resolved_radiance", &"directional_ambient", &"output", &"raw", &"denoised", &"retrace", &"emitters"]:
				if buffers.has_texture(scope, key):
					var fmt := buffers.get_texture_format(scope, key)
					sizes[key] = Vector2i(fmt.width, fmt.height)
		lock.lock()
		snapshot = sizes
		lock.unlock()

	func read() -> Dictionary:
		lock.lock()
		var result := snapshot.duplicate()
		lock.unlock()
		return result

func run() -> void:
	root.size = Vector2i(497, 281)
	root.use_taa = true
	for setting in ["advanced_screen_probes", "screen_probe_specular_reflections", "screen_probe_directional_adaptive", "screen_probe_detail_trace", "screen_probe_importance_sampling"]:
		ProjectSettings.set_setting(PREFIX + setting, true)
	ProjectSettings.set_setting(PREFIX + "screen_probe_denoiser", 1)
	world = Node3D.new()
	root.add_child(world)
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.65, 0.73, 0.83)
	env.dynamic_gi_enabled = true
	env.dynamic_gi_read_sky_light = true
	env.dynamic_gi_cascades = 2
	env.dynamic_gi_min_cell_size = 0.2
	env.dynamic_gi_screen_probes_enabled = true
	we.environment = env
	world.add_child(we)
	make_box(world, Vector3(0, -0.15, 0), Vector3(60, 0.3, 80), Color(0.4, 0.4, 0.4))
	var lamp := make_box(world, Vector3(-2, 2, 0), Vector3(0.4, 0.6, 2), Color.WHITE)
	lamp.material_override.emission_enabled = true
	lamp.material_override.emission = Color(1.0, 0.4, 0.1)
	lamp.material_override.emission_energy_multiplier = 3.0
	car = Node3D.new()
	world.add_child(car)
	var body := make_box(car, Vector3(0, 0.7, 0), Vector3(2, 0.6, 4), Color(0.6, 0.6, 0.6), GeometryInstance3D.GI_MODE_RIGID)
	body.material_override.metallic = 1.0
	body.material_override.roughness = 0.4
	camera = Camera3D.new()
	world.add_child(camera)
	camera.look_at_from_position(Vector3(2, 2.4, 5), Vector3(0, 0.7, 0))
	camera.current = true
	observer = ProbeObserver.new()
	camera.compositor = Compositor.new()
	camera.compositor.compositor_effects = [observer]
	for quality: int in [2, 1, 0, 2]:
		ProjectSettings.set_setting(PREFIX + "quality", quality)
		ProjectSettings.set_setting(PREFIX + "screen_probe_candidate_count", 2 if quality == 2 else 1)
		ProjectSettings.set_setting(PREFIX + "screen_probe_short_range_ao", quality == 1)
		ProjectSettings.set_setting(PREFIX + "screen_probe_importance_sampling", quality != 0)
		root.msaa_3d = Viewport.MSAA_2X if quality == 1 else Viewport.MSAA_DISABLED
		await frames(24, Vector3(0, 0, -0.08))
		var sizes: Dictionary = observer.read()
		print("PROBES ", quality, " ", sizes)
		var full: Vector2i = sizes.get("full", Vector2i.ZERO)
		var step := 1 << (2 - quality)
		var diffuse := (full + Vector2i.ONE * (step - 1)) / step
		var specular := full if quality == 2 else (full + Vector2i.ONE) / 2
		check(sizes.has("reprojection") and sizes.get("directional_ambient") == full, "directional reconstruction at viewport resolution")
		check(sizes.get("resolved_radiance") == diffuse and sizes.get("output") == diffuse, "diffuse SVGF resolution")
		check(sizes.get("raw") == specular and sizes.get("denoised") == specular, "GGX reconstruction resolution")
		check(quality == 2 or sizes.has("retrace"), "half resolution retrace queue")
		check(quality == 0 or sizes.has("emitters"), "emissive history")
		var image := root.get_texture().get_image()
		check(image.get_pixelv(image.get_size() / 2).get_luminance() > 0.01, "visible metallic receiver")
	for enabled in [false, true]:
		ProjectSettings.set_setting(PREFIX + "advanced_screen_probes", enabled)
		await frames(12)
		check(observer.read().has("reprojection") == enabled, "can switch between implementations")
	env.dynamic_gi_screen_probes_enabled = false
	await frames(5)
	check(not observer.read().has("reprojection"), "probe resources released")
	print("DIRECTIONAL_SCENE_RESULT checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)
