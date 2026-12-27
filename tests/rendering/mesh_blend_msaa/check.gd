extends SceneTree

var out := "user://mesh-blend-msaa"
var camera: Camera3D
var records: Array = []
var failures := 0
var checks := 0
var with_ssao := false

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="): out = arg.trim_prefix("--out=")
		if arg == "--with-ssao": with_ssao = true
	DirAccess.make_dir_recursive_absolute(out)
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok: failures += 1
	print("MESH_BLEND_MSAA_OK " if ok else "MESH_BLEND_MSAA_FAIL ", message)

func plane(world: Node3D, size: Vector2, position: Vector3, rotation: Vector3, color: Color) -> void:
	var mesh := PlaneMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	material.mesh_blend = 1.0
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = position
	instance.rotation_degrees = rotation
	world.add_child(instance)

func frames(count: int) -> void:
	for i in count:
		await process_frame
		await RenderingServer.frame_post_draw

func run() -> void:
	root.size = Vector2i(384, 256)
	root.use_taa = false
	root.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	var world := Node3D.new()
	root.add_child(world)
	var we := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.05, 0.12, 0.35)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.WHITE
	environment.ambient_light_energy = 1.0
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	environment.ss_shadow_enabled = false
	environment.ssao_enabled = with_ssao
	we.environment = environment
	world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.shadow_enabled = false
	world.add_child(sun)
	# Close road/terrain surfaces plus a silhouette and a depth discontinuity.
	plane(world, Vector2(24, 24), Vector3(0, -0.025, 0), Vector3.ZERO, Color(0.10, 0.65, 0.12))
	plane(world, Vector2(5, 24), Vector3(0, 0.02, 0), Vector3(0, 13, 0.4), Color(0.65, 0.12, 0.08))
	plane(world, Vector2(3, 5), Vector3(4, 2, -1), Vector3(0, -20, 0), Color(0.50, 0.50, 0.08))
	camera = Camera3D.new()
	camera.near = 0.05
	camera.far = 80.0
	world.add_child(camera)
	camera.look_at_from_position(Vector3(0, 5, 9), Vector3.ZERO)
	camera.current = true
	for msaa in [Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X, Viewport.MSAA_8X]:
		root.msaa_3d = msaa
		var unblended: Image
		for enabled in [false, true]:
			ProjectSettings.set_setting("rendering/mesh_blend/enabled", enabled)
			await frames(8)
			var previous: Image
			var maximum_step := 0.0
			var mean_step := 0.0
			var dark_pixels := 0
			var blend_pixels := 0
			for frame in 12:
				var offset := float(frame) * 0.012
				camera.look_at_from_position(Vector3(offset, 5, 9), Vector3(offset, 0, 0))
				await frames(1)
				var image := root.get_texture().get_image()
				check(not image.is_empty(), "capture msaa=%d enabled=%s frame=%d" % [msaa, enabled, frame])
				if previous:
					var sum := 0.0
					for y in range(24, 230):
						for x in range(24, 360):
							var c := image.get_pixel(x, y)
							var p := previous.get_pixel(x, y)
							var difference := maxf(absf(c.r-p.r), maxf(absf(c.g-p.g), absf(c.b-p.b)))
							maximum_step = maxf(maximum_step, difference)
							sum += difference
							if c.r+c.g+c.b < 0.005: dark_pixels += 1
					mean_step += sum / (206.0 * 336.0 * 11.0)
				if frame in [0, 6, 11]:
					image.save_png(out.path_join("msaa_%d_blend_%s_frame_%02d.png" % [msaa, enabled, frame]))
				if frame == 6:
					if not enabled:
						unblended = image.duplicate()
					else:
						for y in image.get_height():
							for x in image.get_width():
								var delta := image.get_pixel(x, y) - unblended.get_pixel(x, y)
								if maxf(absf(delta.r), maxf(absf(delta.g), absf(delta.b))) > 0.06:
									blend_pixels += 1
				previous = image
			var record := {"msaa": msaa, "enabled": enabled, "max_step": maximum_step, "mean_step": mean_step, "black_pixels": dark_pixels, "blend_pixels": blend_pixels}
			records.append(record)
			print("MESH_BLEND_MSAA_SAMPLE ", JSON.stringify(record))
			check(dark_pixels == 0, "no invalid black pixels in unshaded road scene")
			if enabled:
				check(blend_pixels > 1000, "MSAA %d keeps Mesh Blend visibly active (SSAO=%s)" % [msaa, with_ssao])
	FileAccess.open(out.path_join("measurements.json"), FileAccess.WRITE).store_string(JSON.stringify(records, "\t"))
	print("MESH_BLEND_MSAA_RESULT checks=%d failures=%d" % [checks, failures])
	world.queue_free()
	await frames(3)
	quit(1 if failures else 0)
