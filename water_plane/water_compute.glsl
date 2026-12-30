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

vec3 rgbaToVelocity(vec4 rgba) {
	return vec3(rgba.r - 127, rgba.g - 127, rgba.b - 127);
}

vec3 velocityToRgb(vec3 velocity) {
	return vec3(velocity.x + 127, velocity.y + 127, velocity.z + 127);
}

vec3 velocityTransfer(vec4 v, ivec2 positionOffset, ivec2 pixelPosition) {
	vec3 velocity = rgbaToVelocity(v);
	vec2 horizontal_velocity = vec2(velocity.x, velocity.z);
	if (length(horizontal_velocity) == 0 || length(pixelPosition) == 0) {
		return vec3(0,velocity.y,0);
	}
	float angle = dot(normalize(horizontal_velocity), normalize(positionOffset * -1)); //dot(normalize(pixelPosition + positionOffset + horizontal_velocity), normalize(pixelPosition));
	//Pushed away or towards the origin point (the one that we're borrowing velocity from) depending on whether the velocity direction is towards or against us
	//And the strength of the borrowed velocity scales with the angle (the more parallel it is, the higher the influence and vice versa. Perpendicular pixels are influenced only indirectly by their neighbor pixels)

	if (angle < 0) { //.95 //0
		return vec3(0,0,0);
		angle /= 2; //arbitrarily reducing the velocity passover if the node is of opposite direction (so propagation occurs more in direction of the impulse)
	}
	vec2 calculated_velocity = normalize(-positionOffset) * angle * length(horizontal_velocity) / 2;
	return vec3(calculated_velocity.x, velocity.y * angle, calculated_velocity.y);
}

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

	vec4 up_v = imageLoad(current_image, clamp(uv + ivec2(0, -1), tl, size));
	vec4 upright_v = imageLoad(current_image, clamp(uv + ivec2(1, -1), tl, size));
	vec4 upleft_v = imageLoad(current_image, clamp(uv + ivec2(-1, -1), tl, size));

	vec4 down_v = imageLoad(current_image, clamp(uv + ivec2(0, 1), tl, size));
	vec4 downright_v = imageLoad(current_image, clamp(uv + ivec2(1, 1), tl, size));
	vec4 downleft_v = imageLoad(current_image, clamp(uv + ivec2(-1, 1), tl, size));


	vec4 left_v = imageLoad(current_image, clamp(uv + ivec2(-1, 0), tl, size));
	vec4 right_v = imageLoad(current_image, clamp(uv + ivec2(1, 0), tl, size));

	vec4 previous_v = imageLoad(previous_image, uv);

	float new_v = 2.0 * current_v.a - previous_v.a + 0.25 * (up_v.a + down_v.a + left_v.a + right_v.a - 4.0 * current_v.a);
	new_v = new_v - (params.damp * new_v * 0.001);



	vec3 velocity = rgbaToVelocity(current_v) + (velocityTransfer(up_v, ivec2(0,-1), uv) + velocityTransfer(upright_v, ivec2(1,-1), uv) + velocityTransfer(upleft_v, ivec2(-1,-1), uv) + velocityTransfer(downright_v, ivec2(1,1), uv) + velocityTransfer(downleft_v, ivec2(-1,1), uv) + velocityTransfer(down_v, ivec2(0,1), uv) + velocityTransfer(left_v, ivec2(-1,0), uv) + velocityTransfer(right_v, ivec2(1,0), uv));//rgbaToVelocity(current_v) + (rgbaToVelocity(up_v) + rgbaToVelocity(down_v) + rgbaToVelocity(left_v) + rgbaToVelocity(right_v))/4;
	velocity /= 2;
	//(velocityTransfer(up_v, ivec2(0,-1), uv) + velocityTransfer(down_v, ivec2(0,1), uv) + velocityTransfer(left_v, ivec2(-1,0), uv) + velocityTransfer(right_v, ivec2(1,0), uv))/5;
	//velocityTransfer(down_v, ivec2(0,1), uv) + velocityTransfer(right_v, ivec2(1,0), uv);
	//velocityTransfer(down_v, ivec2(0,1), uv) + velocityTransfer(up_v, ivec2(0,-1), uv); //

	if (params.add_wave_point.z > 0.0 && uv.x == floor(params.add_wave_point.x) && uv.y == floor(params.add_wave_point.y)) {
		new_v = params.add_wave_point.z;
		velocity += vec3(params.add_wave_velocity.x, 0, params.add_wave_velocity.y);
	}
	velocity = velocity - (params.damp * velocity * 0.01);

	if (length(velocity) > 25) {
		uint i = atomicAdd(hit_buffer.count, 1u);
		hit_buffer.hits[i].position = uvec2(uv);
		hit_buffer.hits[i].velocity = velocity;
	}

	velocity.y = 0; //TEMPORARY!!!
	velocity = velocityToRgb(velocity);
	vec4 result = vec4(velocity.x, velocity.y, velocity.z, new_v);

	imageStore(output_image, uv, result);
}
