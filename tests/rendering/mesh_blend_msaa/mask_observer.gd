extends CompositorEffect

var mutex := Mutex.new()
var requested := false
var point := Vector2i.ZERO
var result := -1

func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT

func request(p: Vector2i) -> void:
	mutex.lock()
	point = p
	requested = true
	result = -1
	mutex.unlock()

func read() -> int:
	mutex.lock()
	var value := result
	mutex.unlock()
	return value

func _render_callback(_type: int, data: RenderData) -> void:
	mutex.lock()
	var capture := requested
	var sample_point := point
	requested = false
	mutex.unlock()
	if not capture: return
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	if not buffers or not buffers.has_texture(&"render_buffers", &"vb_aux"): return
	var rd := RenderingServer.get_rendering_device()
	var source := RDShaderSource.new()
	source.source_compute = """#version 450
layout(local_size_x=1) in;
layout(set=0,binding=0) uniform usampler2D mask;
layout(set=0,binding=1,std430) buffer Output { uint value; } result;
layout(push_constant,std430) uniform Params { ivec2 point; } params;
void main() { result.value=texelFetch(mask,params.point,0).r; }
"""
	var shader := rd.shader_create_from_spirv(rd.shader_compile_spirv_from_source(source))
	var pipeline := rd.compute_pipeline_create(shader)
	var sampler := rd.sampler_create(RDSamplerState.new())
	var output := rd.storage_buffer_create(4)
	var texture := buffers.get_texture_slice(&"render_buffers", &"vb_aux", 0, 0, 1, 1)
	var image_uniform := RDUniform.new()
	image_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	image_uniform.binding = 0
	image_uniform.add_id(sampler)
	image_uniform.add_id(texture)
	var output_uniform := RDUniform.new()
	output_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	output_uniform.binding = 1
	output_uniform.add_id(output)
	var uniforms: Array[RDUniform] = [image_uniform, output_uniform]
	var set_rid := rd.uniform_set_create(uniforms, shader, 0)
	var list := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(list, pipeline)
	rd.compute_list_bind_uniform_set(list, set_rid, 0)
	rd.compute_list_set_push_constant(list, PackedInt32Array([sample_point.x,sample_point.y]).to_byte_array(), 8)
	rd.compute_list_dispatch(list, 1, 1, 1)
	rd.compute_list_end()
	var value := rd.buffer_get_data(output).to_int32_array()[0]
	for rid in [set_rid, output, sampler, pipeline, shader]: rd.free_rid(rid)
	mutex.lock()
	result = value
	mutex.unlock()
