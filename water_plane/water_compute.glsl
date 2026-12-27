#[compute]
#version 450

// Invocations in the (x, y, z) dimension.
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

// Our textures.
layout(rgba32f, set = 0, binding = 0) uniform restrict readonly image2D current_image;
layout(rgba32f, set = 1, binding = 0) uniform restrict readonly image2D previous_image;
layout(rgba32f, set = 2, binding = 0) uniform restrict writeonly image2D output_image;

struct Hit {
	uvec2 position;
	vec3 velocity;
};

layout(set = 3, binding = 1, std430) buffer HitBuffer {
	uint count;
	Hit hits[];
} hit_buffer;

// Our push PushConstant.
layout(push_constant, std430) uniform Params {
	vec4 add_wave_point;
	vec2 add_wave_velocity;
	vec2 texture_size;
	float damp;
	float res2;
} params;

// The code we want to execute in each invocation.
void main() {
	ivec2 tl = ivec2(0, 0);
	ivec2 size = ivec2(params.texture_size.x - 1, params.texture_size.y - 1);

	ivec2 uv = ivec2(gl_GlobalInvocationID.xy);

	// Just in case the texture size is not divisible by 8.
	if ((uv.x > size.x) || (uv.y > size.y)) {
		return;
	}

	vec4 current_v = imageLoad(current_image, uv);
	vec4 up_v = imageLoad(current_image, clamp(uv - ivec2(0, 1), tl, size));
	vec4 down_v = imageLoad(current_image, clamp(uv + ivec2(0, 1), tl, size));
	vec4 left_v = imageLoad(current_image, clamp(uv - ivec2(1, 0), tl, size));
	vec4 right_v = imageLoad(current_image, clamp(uv + ivec2(1, 0), tl, size));
	float previous_v = imageLoad(previous_image, uv).a;

	float new_v = 2.0 * current_v.a - previous_v + 0.25 * (up_v.a + down_v.a + left_v.a + right_v.a - 4.0 * current_v.a);
	new_v = new_v - (params.damp * new_v * 0.001);

	if (params.add_wave_point.z > 0.0 && uv.x == floor(params.add_wave_point.x) && uv.y == floor(params.add_wave_point.y)) {
		new_v = params.add_wave_point.z;
	}

	vec3 velocity = vec3(up_v.r, up_v.g, up_v.b) + vec3(down_v.r, down_v.g, down_v.b) + vec3(left_v.r, left_v.g, left_v.b) + vec3(right_v.r, right_v.g, right_v.b) + vec3(current_v.r, current_v.g, current_v.b);
	velocity = velocity / 5;
	velocity = vec3(velocity.x, new_v, velocity.z);
	velocity += vec3(params.add_wave_velocity.x, 0, params.add_wave_velocity.y);

	if (length(velocity) > 10) {
		velocity = normalize(velocity) * 10;
	}

	if (new_v > 0.25) {
		uint i = atomicAdd(hit_buffer.count, 1u);
		hit_buffer.hits[i].position = uvec2(uv);
		hit_buffer.hits[i].velocity = velocity;
	}
	vec4 result = vec4(velocity.x, velocity.y, velocity.z, new_v);

	imageStore(output_image, uv, result);
}
