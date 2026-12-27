extends SceneTree

const Observer = preload("res://observer.gd")
var checks := 0
var failures := 0
var out := "user://contact-shadows-migration"

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="): out = arg.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(out)
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures += 1
	print("CONTACT_MIGRATION_OK " if ok else "CONTACT_MIGRATION_FAIL ",label)

func frames(count: int) -> void:
	for frame in count:
		await process_frame
		await RenderingServer.frame_post_draw

func box(parent: Node3D, position: Vector3, size: Vector3) -> void:
	var mesh := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = size
	mesh.mesh = shape
	mesh.position = position
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.75,0.75,0.75)
	material.roughness = 1
	mesh.material_override = material
	parent.add_child(mesh)

func difference(a: Image, b: Image) -> float:
	var amount := 0.0
	for y in a.get_height():
		for x in a.get_width():
			var delta := a.get_pixel(x,y)-b.get_pixel(x,y)
			amount += maxf(absf(delta.r),maxf(absf(delta.g),absf(delta.b)))
	return amount / float(a.get_width()*a.get_height())

func run() -> void:
	root.size = Vector2i(384,256)
	root.use_taa = false
	root.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	var world := Node3D.new()
	root.add_child(world)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.1,0.1,0.1)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_energy = 0.1
	we.environment = env
	world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35,-35,0)
	sun.shadow_enabled = true
	sun.shadow_contact_shadows_allow = true
	world.add_child(sun)
	box(world,Vector3(0,-0.1,0),Vector3(12,0.2,12))
	box(world,Vector3(0,0.55,0),Vector3(1.4,1,1.4))
	box(world,Vector3(1.2,0.1,-0.5),Vector3(0.15,0.1,1.2))
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.look_at_from_position(Vector3(3,2.5,4),Vector3(0,0.2,0))
	camera.current = true
	var observer := Observer.new()
	var compositor := Compositor.new()
	compositor.compositor_effects = [observer]
	camera.compositor = compositor
	var legacy_properties := 0
	for property in env.get_property_list():
		if str(property.name).begins_with("ss_shadow_"):
			legacy_properties += 1
			check((int(property.usage) & PROPERTY_USAGE_EDITOR)==0,"legacy property is hidden: "+str(property.name))
	check(legacy_properties==10,"all legacy script values remain loadable")
	var old_scene := out.path_join("legacy_environment.tres")
	FileAccess.open(old_scene,FileAccess.WRITE).store_string("[gd_resource type=\"Environment\" format=3]\n\n[resource]\nss_shadow_enabled=true\nss_shadow_steps=32\nss_shadow_thickness=0.25\n")
	var restored := ResourceLoader.load(old_scene,"",ResourceLoader.CACHE_MODE_IGNORE) as Environment
	check(restored!=null and restored.ss_shadow_enabled and restored.ss_shadow_steps==32 and is_equal_approx(restored.ss_shadow_thickness,0.25),"old Environment resource loads unchanged")
	for msaa in [Viewport.MSAA_DISABLED,Viewport.MSAA_2X,Viewport.MSAA_4X]:
		root.msaa_3d = msaa
		var reference: Image
		for legacy in [false,true,false]:
			env.ss_shadow_enabled = legacy
			await frames(12)
			observer.request()
			await frames(1)
			var info := observer.read()
			check(not info.is_empty(),"GPU observation available")
			check(not info.get("legacy",true),"legacy shadow buffer stays absent")
			check(info.get("standard",false),"standard SSCS buffer is allocated")
			check(int(info.get("occluded_pixels",0))>0,"standard SSCS contains occlusion")
			print("CONTACT_MIGRATION_SAMPLE ",msaa," ",legacy," ",JSON.stringify(info))
			var image := root.get_texture().get_image()
			if reference: check(difference(reference,image)<0.0001,"legacy toggles preserve standard SSCS within sampling noise")
			else: reference = image
			image.save_png(out.path_join("msaa_%d_legacy_%s.png" % [msaa,legacy]))
	world.queue_free()
	restored = null
	await frames(3)
	print("CONTACT_MIGRATION_RESULT checks=%d failures=%d" % [checks,failures])
	quit(1 if failures else 0)
