extends SceneTree

var observer
var output := "user://mesh-blend-hddagi-camera"

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="): output = arg.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(output)
	call_deferred("run")

func frames(count: int) -> void:
	for i in count:
		await process_frame
		await RenderingServer.frame_post_draw

func run() -> void:
	root.size = Vector2i(384,256)
	root.use_taa = false
	ProjectSettings.set_setting("rendering/mesh_blend/enabled", true)
	var world := Node3D.new()
	root.add_child(world)
	var we := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.1,0.1,0.1)
	environment.dynamic_gi_enabled = true
	environment.dynamic_gi_cascades = 1
	environment.dynamic_gi_min_cell_size = 0.2
	environment.ss_shadow_enabled = false
	we.environment = environment
	world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-65,-35,0)
	sun.shadow_enabled = true
	world.add_child(sun)
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(100,100)
	ground.mesh = plane
	ground.position = Vector3(450,0,-330)
	ground.gi_mode = GeometryInstance3D.GI_MODE_STATIC
	world.add_child(ground)
	var shader := Shader.new()
	shader.code = "shader_type spatial; render_mode unshaded; void fragment() { ALBEDO=vec3(0.8,0.25,0.1); MESH_BLEND=1.0; MESH_BLEND_GROUP=7u; }"
	var material := ShaderMaterial.new()
	material.shader = shader
	var target := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(2,2,2)
	target.mesh = box
	target.material_override = material
	target.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
	world.add_child(target)
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.current = true
	observer = preload("res://mask_observer.gd").new()
	var compositor := Compositor.new()
	compositor.compositor_effects = [observer]
	camera.compositor = compositor
	var failures := 0
	var checks := 0
	var rows: Array = []
	for msaa in [Viewport.MSAA_DISABLED,Viewport.MSAA_2X,Viewport.MSAA_4X,Viewport.MSAA_8X]:
		root.msaa_3d = msaa
		for frame in 32:
			target.position = Vector3(450+frame*0.4,1,-330-frame*0.2)
			camera.look_at_from_position(target.position + Vector3(0,1,5),target.position)
			await frames(1)
			observer.request(Vector2i(212,128))
			await frames(1)
			var packed: int = observer.read()
			var group := (packed >> 8) & 255
			checks += 1
			if group != 7: failures += 1
			rows.append({"msaa":msaa,"frame":frame,"group":group})
			if frame in [4,12,20,28]: root.get_texture().get_image().save_png(output.path_join("msaa_%d_frame_%02d.png" % [msaa,frame]))
		# When stopped, the metadata must remain aligned after cascade work finishes.
		await frames(8)
		for frame in 4:
			observer.request(Vector2i(212,128))
			await frames(1)
			var group: int = (observer.read() >> 8) & 255
			checks += 1
			if group != 7: failures += 1
			rows.append({"msaa":msaa,"stationary_frame":frame,"group":group})
	print("MESH_BLEND_GI_CAMERA_RESULT checks=%d failures=%d" % [checks,failures])
	print("MESH_BLEND_GI_CAMERA_ROWS ",JSON.stringify(rows))
	FileAccess.open(output.path_join("measurements.json"),FileAccess.WRITE).store_string(JSON.stringify(rows,"\t"))
	world.queue_free()
	await frames(3)
	quit(1 if failures else 0)
