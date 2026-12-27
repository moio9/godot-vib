extends "res://scene_check.gd"

# Put the near plane below the occluder. Its silhouette cannot contribute via
# screen tracing or cover the pixels we measure. There are no direct lights.
func floor_energy(x: float) -> float:
	var image := root.get_texture().get_image()
	var center := Vector2i(camera.unproject_position(Vector3(x, 0, 0)))
	var total := 0.0
	for y in range(-8, 8):
		for dx in range(-8, 8):
			total += image.get_pixel(center.x + dx, center.y + y).srgb_to_linear().get_luminance()
	return total / 256.0

func sample(label: String) -> Vector2:
	var pair := Vector2(floor_energy(-2.4), floor_energy(2.4))
	print("RIGID_FLOOR ", label, " ", pair)
	root.get_texture().get_image().save_png(out.path_join(label + ".png"))
	return pair

func use_directional_probes() -> bool:
	return false

func run() -> void:
	root.size = Vector2i(480, 270)
	world = Node3D.new()
	root.add_child(world)
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.WHITE
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_energy = 0.0
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.dynamic_gi_enabled = true
	env.dynamic_gi_cascades = 2
	env.dynamic_gi_min_cell_size = 0.2
	env.dynamic_gi_read_sky_light = true
	env.dynamic_gi_screen_probes_enabled = use_directional_probes()
	we.environment = env
	world.add_child(we)
	make_box(world, Vector3(0, -0.15, 0), Vector3(50, 0.3, 50), Color.WHITE)
	camera = Camera3D.new()
	world.add_child(camera)
	camera.set_perspective(45.0, 6.8, 50.0)
	camera.look_at_from_position(Vector3(0, 7, 0), Vector3.ZERO, Vector3.FORWARD)
	camera.current = true
	car = Node3D.new()
	world.add_child(car)
	car.position.x = -2.4
	var body := make_box(car, Vector3(0, 1, 0), Vector3(2.4, 1.1, 4), Color.BLACK, GeometryInstance3D.GI_MODE_DYNAMIC)
	await frames(100)
	var empty := sample("dynamic")
	check(empty.x > 0.01 and empty.y > 0.01, "sky illuminates both floor positions")
	body.gi_mode = GeometryInstance3D.GI_MODE_RIGID
	await frames(75)
	var left := sample("rigid_left")
	check(left.x < empty.x * 0.9, "rigid geometry occludes the sky off screen")
	car.position.x = 2.4
	await frames(1)
	var first := sample("first_frame")
	check(first.x > left.x + 0.1 and first.y < left.y - 0.1, "both positions react on the first frame")
	await frames(75)
	var right := sample("rigid_right")
	check(right.x > empty.x * 0.85 and right.y < empty.y * 0.9, "occlusion follows relocation and clears previous position")
	for i in 48:
		car.position.x -= 0.1
		await frames(1)
	var moving := sample("rigid_moving")
	check(moving.x < empty.x * 0.95 and moving.y > right.y, "occlusion follows continuous movement")
	car.visible = false
	await frames(75)
	var cleared := sample("removed")
	check(cleared.x > empty.x * 0.85 and cleared.y > empty.y * 0.85, "removal clears the floor")
	print("RIGID_RESULT checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)
