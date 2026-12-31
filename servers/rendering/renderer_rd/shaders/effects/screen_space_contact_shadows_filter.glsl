#[compute]

#version 450

#VERSION_DEFINES

layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(set = 0, binding = 0) uniform sampler2D depth_buffer;
layout(set = 0, binding = 1) uniform sampler2D contact_trace;
layout(rg8, set = 0, binding = 2) uniform restrict writeonly image2D filtered;

layout(push_constant, std430) uniform Params {
	vec4 depth_projection;
	vec2 shadow_fade;
}
params;

void main() {
	ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = textureSize(contact_trace, 0);
	if (any(greaterThanEqual(pixel, size))) {
		return;
	}

	vec2 center = texelFetch(contact_trace, pixel, 0).rg;
	float center_depth = texelFetch(depth_buffer, pixel, 0).r;
	float shadow = center.x;
	for (int y = -FILTER_RADIUS; y <= FILTER_RADIUS; y++) {
		for (int x = -FILTER_RADIUS; x <= FILTER_RADIUS; x++) {
			if (x == 0 && y == 0) {
				continue;
			}
			ivec2 xy = clamp(pixel + ivec2(x, y), ivec2(0), size - 1);
			vec2 neighbor = texelFetch(contact_trace, xy, 0).rg;
			float depth = texelFetch(depth_buffer, xy, 0).r;
			float ring = float(max(abs(x), abs(y)));

			// Symmetric weights let a lit pixel receive a soft edge without crossing depth discontinuities.
			float radius = max(center.y, neighbor.y) * 3.0;
			float same_surface = abs(depth - center_depth) < min(depth, center_depth) * (0.012 * ring) ? 1.0 : 0.0;
			float mask = smoothstep(ring - 0.65, ring + 0.25, radius);
#if FILTER_RADIUS == 2
			float weight = ring < 1.5 ? (x * y == 0 ? 0.09 : 0.055) : 0.022;
#else
			float weight = x * y == 0 ? 0.125 : 0.0625;
#endif
			shadow += weight * mask * same_surface * (neighbor.x - center.x);
		}
	}

	// Reconstruct view depth for perspective and orthographic projections.
	vec4 proj = params.depth_projection;
	float view_depth = (proj.x - center_depth * proj.y) / max(proj.z - center_depth * proj.w, 1e-8);
	float far_weight = params.shadow_fade.y > params.shadow_fade.x ? smoothstep(params.shadow_fade.x, params.shadow_fade.y, view_depth) : 1.0;
	float near_shadow = mix(center.x, 1.0, smoothstep(0.5, 1.0, center.y * 3.0));

	// Combining the two fading shadows with min() alone loses contrast halfway.
	// Store the far contribution separately so Forward+ can mix the darker near shadow with the filtered result.
	float visibility = mix(near_shadow, shadow, far_weight);
	float far_occlusion = far_weight * (1.0 - shadow);
	imageStore(filtered, pixel, vec4(visibility, far_occlusion, 0.0, 0.0));
}
