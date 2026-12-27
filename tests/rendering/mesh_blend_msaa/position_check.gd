extends SceneTree

var checks := 0
var failures := 0

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok: failures += 1
	print("MESH_BLEND_POSITION_OK " if ok else "MESH_BLEND_POSITION_FAIL ", message)

func _initialize() -> void:
	call_deferred("run")

func uniform(kind: int, binding: int, rid: RID) -> RDUniform:
	var value := RDUniform.new()
	value.uniform_type = kind
	value.binding = binding
	value.add_id(rid)
	return value

func run() -> void:
	var source := FileAccess.get_file_as_string(ProjectSettings.globalize_path("res://../../../servers/rendering/renderer_rd/shaders/effects/mesh_blend_blend.glsl"))
	var begin := source.find("bool reconstruct_position(")
	check(begin >= 0, "tests the actual renderer shader helper")
	if begin < 0:
		quit(1)
		return
	var end := source.find("\n}\n", begin) + 3
	var helper := source.substr(begin, end - begin)
	var rd := RenderingServer.create_local_rendering_device()
	check(rd != null, "local GPU device available")
	if not rd:
		quit(1)
		return
	var compute := RDShaderSource.new()
	compute.source_compute = """#version 450
layout(local_size_x=1,local_size_y=1,local_size_z=1) in;
layout(set=0,binding=0,std140) uniform Camera { mat4 inv_view_projection[2]; } camera_data;
layout(set=0,binding=1,std430) buffer Results { uvec4 values[]; } output_data;
layout(push_constant,std430) uniform Params { int view_index; } params;
""" + helper + """
void main() {
 uint i=gl_GlobalInvocationID.x;
 const float depths[6]=float[](0.5,0.0,-0.1,1.1,uintBitsToFloat(0x7fc00000u),uintBitsToFloat(0x7f800000u));
 vec3 world;
 bool valid=reconstruct_position(vec2(0.5),depths[i],world);
 output_data.values[i]=uvec4(valid?1u:0u,floatBitsToUint(valid?world:vec3(0.0)));
}
"""
	var spirv := rd.shader_compile_spirv_from_source(compute)
	check(spirv.compile_error_compute.is_empty(), "position helper compiles: " + spirv.compile_error_compute)
	if not spirv.compile_error_compute.is_empty():
		rd.free()
		quit(1)
		return
	var shader := rd.shader_create_from_spirv(spirv)
	var pipeline := rd.compute_pipeline_create(shader)
	var camera := rd.uniform_buffer_create(128)
	var output := rd.storage_buffer_create(6 * 16)
	var uniforms: Array[RDUniform] = [uniform(RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, 0, camera), uniform(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 1, output)]
	var set_rid := rd.uniform_set_create(uniforms, shader, 0)
	for mode in 4:
		var matrix := PackedFloat32Array([1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1])
		if mode == 1: matrix[15] = 0.0
		if mode == 2: matrix[12] = INF
		if mode == 3: matrix[12] = NAN
		matrix.append_array(matrix.duplicate())
		rd.buffer_update(camera, 0, 128, matrix.to_byte_array())
		var list := rd.compute_list_begin()
		rd.compute_list_bind_compute_pipeline(list, pipeline)
		rd.compute_list_bind_uniform_set(list, set_rid, 0)
		rd.compute_list_set_push_constant(list, PackedInt32Array([0]).to_byte_array(), 4)
		rd.compute_list_dispatch(list, 6, 1, 1)
		rd.compute_list_end()
		rd.submit()
		rd.sync()
		var bytes := rd.buffer_get_data(output)
		var integers := bytes.to_int32_array()
		var floats := bytes.to_float32_array()
		for i in 6:
			var expected := mode == 0 and i == 0
			check((integers[i * 4] != 0) == expected, "matrix %d depth case %d rejects invalid positions" % [mode, i])
			if expected:
				check(absf(floats[i * 4 + 1]) < 0.000001 and absf(floats[i * 4 + 2]) < 0.000001 and absf(floats[i * 4 + 3] - 0.5) < 0.000001, "finite surface position remains unchanged")
	for rid in [set_rid, output, camera, pipeline, shader]:
		rd.free_rid(rid)
	rd.free()
	print("MESH_BLEND_POSITION_RESULT checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)
