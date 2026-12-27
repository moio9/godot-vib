extends SceneTree

func source_expanded(path: String) -> String:
	var result := ""
	for line in FileAccess.get_file_as_string(path).split("\n"):
		if line.begins_with("#include \""):
			var relative := line.trim_prefix("#include \"").trim_suffix("\"")
			result += source_expanded(path.get_base_dir().path_join(relative).simplify_path()) + "\n"
		else:
			result += line + "\n"
	return result

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var rd := RenderingServer.create_local_rendering_device()
	var variants := [
		"\n#define MODE_SURFACE\n",
		"\n#define MODE_DIRECTIONAL_REPROJECT\n",
		"\n#define MODE_DIRECTIONAL_REPROJECT\n#define MODE_ADAPTIVE\n",
		"\n#define MODE_DIRECTIONAL_TRACE\n",
		"\n#define MODE_DIRECTIONAL_TRACE\n#define MODE_MULTISAMPLE\n",
		"\n#define MODE_DIRECTIONAL_ACCUMULATE\n",
		"\n#define MODE_DIRECTIONAL_GUIDE\n",
		"\n#define MODE_DIRECTIONAL_TRACE\n#define MODE_GUIDED\n",
		"\n#define MODE_DIRECTIONAL_ACCUMULATE\n#define MODE_GUIDED\n",
		"\n#define MODE_DIRECTIONAL_ACCUMULATE\n#define MODE_DIRECTIONAL_TRACE_IMPORTANCE\n#define MODE_MULTISAMPLE\n",
		"\n#define MODE_DIRECTIONAL_IRRADIANCE\n",
		"\n#define MODE_RESOLVE\n",
		"\n#define MODE_RESOLVE\n#define MODE_SVGF_PREPARE\n",
		"\n#define MODE_APPLY\n",
		"\n#define MODE_APPLY\n#define MODE_SVGF_APPLY\n",
		"\n#define MODE_APPLY\n#define MODE_SHORT_RANGE_AO\n",
		"\n#define MODE_APPLY\n#define MODE_SVGF_APPLY\n#define MODE_SHORT_RANGE_AO\n",
		"\n#define MODE_SPECULAR_TRACE\n",
		"\n#define MODE_SPECULAR_TRACE\n#define MODE_SPECULAR_EMITTERS\n",
		"\n#define MODE_SPECULAR_APPLY\n",
		"\n#define MODE_SPECULAR_APPLY\n#define MODE_SPECULAR_UPSCALE\n",
		"\n#define MODE_SPECULAR_TRACE\n#define MODE_SPECULAR_RETRACE\n",
		"\n#define MODE_DIRECTIONAL_ADAPTIVE_MARK\n",
		"\n#define MODE_DIRECTIONAL_ADAPTIVE_SPAWN\n",
		"\n#define MODE_RESOLVE\n#define MODE_ADAPTIVE\n",
		"\n#define MODE_RESOLVE\n#define MODE_SVGF_PREPARE\n#define MODE_ADAPTIVE\n",
	]
	var filters := [
		"#define MODE_TEMPORAL\n",
		"#define MODE_HISTORY_FIX\n",
		"#define MODE_ATROUS\n#define ATROUS_STEP_SIZE 1\n",
		"#define MODE_ATROUS\n#define ATROUS_STEP_SIZE 2\n",
		"#define MODE_ATROUS\n#define ATROUS_STEP_SIZE 4\n",
		"#define MODE_ATROUS\n#define ATROUS_STEP_SIZE 8\n",
		"#define MODE_ATROUS\n#define ATROUS_STEP_SIZE 16\n",
		"#define MODE_SPECULAR_RECONSTRUCT\n",
		"#define MODE_TEMPORAL\n#define SVGF_SPECULAR\n",
		"#define MODE_SPECULAR_SPATIAL\n",
	]
	var checks := 0
	var failures := 0
	for file in ["hddagi_directional", "hddagi_directional_svgf"]:
		var code := source_expanded(ProjectSettings.globalize_path("res://../../../servers/rendering/renderer_rd/shaders/environment/" + file + ".glsl")).replace("#[compute]", "")
		var cases: Array = filters if file.ends_with("svgf") else variants
		for config in ([""] if file.ends_with("svgf") else ["", "#define SCREEN_PROBE_WIDE_UPSCALE\n#define USE_RADIANCE_OCTMAP_ARRAY\n"]):
			for variant in cases:
				var source := RDShaderSource.new()
				source.source_compute = code.replace("#VERSION_DEFINES", "#define LIGHTPROBE_OCT_SIZE 5\n" + config + variant)
				var spirv := rd.shader_compile_spirv_from_source(source)
				checks += 1
				if not spirv.compile_error_compute.is_empty():
					failures += 1
					print("FAIL ", variant.strip_edges().replace("\n", " "), " ", spirv.compile_error_compute)
	rd.free()
	print("DIRECTIONAL_RESULT checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)
