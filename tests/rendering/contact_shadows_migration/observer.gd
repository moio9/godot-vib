extends CompositorEffect

var mutex := Mutex.new()
var requested := false
var observation: Dictionary = {}

func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_POST_TRANSPARENT

func request() -> void:
	mutex.lock()
	requested = true
	observation = {}
	mutex.unlock()

func read() -> Dictionary:
	mutex.lock()
	var value := observation.duplicate()
	mutex.unlock()
	return value

func _render_callback(_type: int, data: RenderData) -> void:
	mutex.lock()
	var capture := requested
	requested = false
	mutex.unlock()
	if not capture: return
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	if not buffers: return
	var value := {"legacy":buffers.has_texture(&"SSS", &"Shadow"),"standard":buffers.has_texture(&"rb_sscs", &"sscs"),"occluded_pixels":0}
	if value.standard:
		var rd := RenderingServer.get_rendering_device()
		var source := RDShaderSource.new()
		source.source_compute = """#version 450
layout(local_size_x=8,local_size_y=8) in;
layout(set=0,binding=0) uniform sampler2D shadow_map;
layout(set=0,binding=1,std430) buffer Output { uint count; } result;
void main() {
 ivec2 p=ivec2(gl_GlobalInvocationID.xy);
 if(any(greaterThanEqual(p,textureSize(shadow_map,0))))return;
 if(texelFetch(shadow_map,p,0).r<0.99)atomicAdd(result.count,1u);
}
"""
		var shader := rd.shader_create_from_spirv(rd.shader_compile_spirv_from_source(source))
		var pipeline := rd.compute_pipeline_create(shader)
		var sampler := rd.sampler_create(RDSamplerState.new())
		var output := rd.storage_buffer_create(4,PackedInt32Array([0]).to_byte_array())
		var image_uniform := RDUniform.new()
		image_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
		image_uniform.binding = 0
		image_uniform.add_id(sampler)
		image_uniform.add_id(buffers.get_texture_slice(&"rb_sscs", &"sscs", 0, 0, 1, 1))
		var output_uniform := RDUniform.new()
		output_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
		output_uniform.binding = 1
		output_uniform.add_id(output)
		var uniforms: Array[RDUniform] = [image_uniform,output_uniform]
		var set_rid := rd.uniform_set_create(uniforms,shader,0)
		var list := rd.compute_list_begin()
		rd.compute_list_bind_compute_pipeline(list,pipeline)
		rd.compute_list_bind_uniform_set(list,set_rid,0)
		var size := buffers.get_internal_size()
		rd.compute_list_dispatch(list,(size.x+7)/8,(size.y+7)/8,1)
		rd.compute_list_end()
		value.occluded_pixels = rd.buffer_get_data(output).to_int32_array()[0]
		for rid in [set_rid,output,sampler,pipeline,shader]: rd.free_rid(rid)
	mutex.lock()
	observation = value
	mutex.unlock()
