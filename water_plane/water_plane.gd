
extends Area3D

############################################################################
# Water ripple effect shader - Bastiaan Olij
#
# This is an example of how to implement a more complex compute shader
# in Godot and making use of the new Custom Texture RD API added to
# the RenderingServer.
#
# If thread model is set to Multi-Threaded, the code related to compute will
# run on the render thread. This is needed as we want to add our logic to
# the normal rendering pipeline for this thread.
#
# The effect itself is an implementation of the classic ripple effect
# that has been around since the 90s, but in a compute shader.
# If someone knows if the original author ever published a paper I could
# quote, please let me know :)

@export var rain_size: float = 0#3.0
@export var mouse_size: float = 5.0
@export var texture_size: Vector2i = Vector2i(512, 512)
@export var surface_size: Vector2 = Vector2(5, 5) #Real in-world size of the surface (you can measure with the ruler tool or collisionshapes)
@export_range(1.0, 10.0, 0.1) var damp: float = 1.0
@export var terminal_velocity: float = 10000

var t := 0.0
var max_t := 0.1

var texture: Texture2DRD
var next_texture: int = 0

var add_wave_point: Vector4
var add_wave_velocity: Vector2 #asdwgeijoefkel
var mouse_pos: Vector2
var previous_mouse_pos: Vector2 #Used in order to determine the velocity assigned to water
var mouse_pressed: bool = false

var max_hits: int #Max amount of positions stored in the buffer thingie

var world_3d: World3D
var physics_query_params: PhysicsPointQueryParameters3D
# Called when the node enters the scene tree for the first time.
func _ready() -> void:

	world_3d = get_world_3d()
	physics_query_params = PhysicsPointQueryParameters3D.new()
	physics_query_params.collision_mask = (1 << 3 - 1)

	# Get our texture from our material so we set our RID.
	var material: ShaderMaterial = $MeshInstance3D.material_override
	if material:
		material.set_shader_parameter(&"effect_texture_size", texture_size)

		# Get our texture object.
		texture = material.get_shader_parameter(&"effect_texture")
	max_hits = texture_size.x * texture_size.y * 8
	
	# In case we're running stuff on the rendering thread
	# we need to do our initialisation on that thread.
	RenderingServer.call_on_render_thread(_initialize_compute_code.bind(texture_size))


func _exit_tree() -> void:
	# Make sure we clean up!
	if texture:
		texture.texture_rd_rid = RID()

	RenderingServer.call_on_render_thread(_free_compute_resources)


func _unhandled_input(input_event: InputEvent) -> void:
	# If tool enabled, we don't want to handle our input in the editor.
	if Engine.is_editor_hint():
		return

	if input_event is InputEventMouseMotion or input_event is InputEventMouseButton:
		mouse_pos = input_event.global_position

	if input_event is InputEventMouseButton and input_event.button_index == MouseButton.MOUSE_BUTTON_LEFT:
		mouse_pressed = input_event.pressed


func _check_mouse_pos() -> void:
	# This is a mouse event, do a raycast.
	var camera := get_viewport().get_camera_3d()

	var parameters := PhysicsRayQueryParameters3D.new()
	parameters.from = camera.project_ray_origin(mouse_pos)
	parameters.to = parameters.from + camera.project_ray_normal(mouse_pos) * 100.0
	parameters.collision_mask = 1
	parameters.collide_with_bodies = false
	parameters.collide_with_areas = true

	var result := get_world_3d().direct_space_state.intersect_ray(parameters)
	if not result.is_empty():
		# Transform our intersection point.
		var pos: Vector3 = global_transform.affine_inverse() * result.position
		add_wave_point.x = clamp(pos.x / 5.0, -0.5, 0.5) * texture_size.x + 0.5 * texture_size.x
		add_wave_point.y = clamp(pos.z / 5.0, -0.5, 0.5) * texture_size.y + 0.5 * texture_size.y
		# We have w left over so we use it to indicate mouse is over our water plane.
		add_wave_point.w = 1.0
		add_wave_velocity.x = clamp(mouse_pos.x - previous_mouse_pos.x, -terminal_velocity, terminal_velocity) * 1000 #We gotta circle back to this because flat out multiplying by a thousand feels very wrong (but otherwise waves don't properly spread, so I'm guessing we'd need to lower the damp?)
		add_wave_velocity.y = clamp(mouse_pos.y - previous_mouse_pos.y, -terminal_velocity, terminal_velocity) * 1000
		previous_mouse_pos = mouse_pos
	else:
		add_wave_point.x = 0.0
		add_wave_point.y = 0.0
		add_wave_point.w = 0.0
		add_wave_velocity = Vector2(0,0)


var asdfg = 10
func _process(delta: float) -> void:
	asdfg -= 1
	if(asdfg <= 0):
		asdfg = 60
		var bytes: PackedByteArray = rd.buffer_get_data(buffer_rds[0])
		if bytes.size() < 8:
			push_error("Hit buffer response is too small")
			return

		var reported_count: int = bytes.decode_u32(0)
		
		var space_state := world_3d.direct_space_state
		for i in range(reported_count):
			var offset := 16 + i * 32
			if offset + 8 > bytes.size():
				push_error( str(offset + 8) + " Hit buffer data is overflowing (how tf???)")
				break
			var x := bytes.decode_u32(offset)
			var y := bytes.decode_u32(offset + 4)

			var pixel_velocity := Vector3(bytes.decode_float(offset + 16), bytes.decode_float(offset + 20), bytes.decode_float(offset + 24))
			#print(pixel_velocity)
			pixel_velocity /= 10
			#Subtracting half of the surface size because 0,0 of texture is -size.x/2,-size.y/2 of surface (cuz 0,0 of surface is in the center)
			var world_position: Vector3 = position + Vector3((surface_size.x / texture_size.x) * x, 0, (surface_size.y / texture_size.y) * y) - Vector3(surface_size.x/2, 0, surface_size.y/2)
			physics_query_params.position = world_position
			var result := space_state.intersect_point(physics_query_params)
			if(!result.is_empty()):
				for target in result:
					#Diving by (texture_size / surface_size) cuz otherwise with higher densities (higher pixel res on smaller seas) the velocity would stack and reach absurd values
					target.collider.apply_impulse(pixel_velocity / (texture_size.x / surface_size.x), world_position - target.collider.position)
	
	# If tool is enabled, ignore mouse input.
	if Engine.is_editor_hint():
		add_wave_point.w = 0.0
	else:
		# Check where our mouse intersects our area, can change if things move.
		_check_mouse_pos()

	# If we're not using the mouse, animate water drops, we (ab)used our W for this.
	if add_wave_point.w == 0.0:
		t += delta
		if t > max_t:
			t = 0
			add_wave_point.x = randi_range(0, texture_size.x)
			add_wave_point.y = randi_range(0, texture_size.y)
			add_wave_point.z = rain_size
		else:
			add_wave_point.z = 0.0
	else:
		add_wave_point.z = mouse_size if mouse_pressed else 0.0

	# Increase our next texture index.
	next_texture = (next_texture + 1) % 3

	# Update our texture to show our next result (we are about to create).
	# Note that `_initialize_compute_code` may not have run yet so the first
	# frame this my be an empty RID.
	if texture:
		texture.texture_rd_rid = texture_rds[next_texture]

	# While our render_process may run on the render thread it will run before our texture
	# is used and thus our next_rd will be populated with our next result.
	# It's probably overkill to sent texture_size and damp as parameters as these are static
	# but we sent add_wave_point as it may be modified while process runs in parallel.
	RenderingServer.call_on_render_thread(_render_process.bind(next_texture, add_wave_point, add_wave_velocity, texture_size, damp))

###############################################################################
# Everything after this point is designed to run on our rendering thread.

var rd: RenderingDevice

var shader: RID
var pipeline: RID

# We use 3 textures:
# - One to render into
# - One that contains the last frame rendered
# - One for the frame before that
var texture_rds: Array[RID] = [RID(), RID(), RID()]
var texture_sets: Array[RID] = [RID(), RID(), RID(), RID(), RID(), RID(), RID(), RID(), RID()]
var buffer_rds: Array[RID] = [RID()]
var buffer_sets: Array[RID] = [RID()]

func _create_uniform_set(texture_rd: RID, uniform_set: int) -> RID:
	var uniform := RDUniform.new()
	uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	uniform.binding = 0
	uniform.add_id(texture_rd)
	return rd.uniform_set_create([uniform], shader, uniform_set)


func _initialize_compute_code(init_with_texture_size: Vector2i) -> void:
	# As this becomes part of our normal frame rendering,
	# we use our main rendering device here.
	rd = RenderingServer.get_rendering_device()

	# Create our shader.
	var shader_file := load("res://water_plane/water_compute.glsl")
	var shader_spirv: RDShaderSPIRV = shader_file.get_spirv()
	shader = rd.shader_create_from_spirv(shader_spirv)
	pipeline = rd.compute_pipeline_create(shader)
	
	# Create our textures to manage our wave.
	var tf: RDTextureFormat = RDTextureFormat.new()
	tf.format = RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT
	tf.texture_type = RenderingDevice.TEXTURE_TYPE_2D
	tf.width = init_with_texture_size.x
	tf.height = init_with_texture_size.y
	tf.depth = 1
	tf.array_layers = 1
	tf.mipmaps = 1
	tf.usage_bits = (
			RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT |
			RenderingDevice.TEXTURE_USAGE_STORAGE_BIT |
			RenderingDevice.TEXTURE_USAGE_CAN_COPY_TO_BIT
		)

	for i in 3:
		# Create our texture.
		texture_rds[i] = rd.texture_create(tf, RDTextureView.new(), [])

		# Make sure our textures are cleared.
		rd.texture_clear(texture_rds[i], Color(127, 127, 127, 0), 0, 1, 0, 1)

	# Ensure all 3 textures have been initialized before creating the uniform sets.
	for i in 3:
		var next_texture_rd := texture_rds[i]
		var current_texture_rd := texture_rds[(i + 2) % 3]
		var previous_texture_rd := texture_rds[(i + 1) % 3]

		texture_sets[i * 3 + 0] = _create_uniform_set(current_texture_rd, 0)
		texture_sets[i * 3 + 1] = _create_uniform_set(previous_texture_rd, 1)
		texture_sets[i * 3 + 2] = _create_uniform_set(next_texture_rd, 2)
	
	buffer_rds[0] = rd.storage_buffer_create(8 + max_hits * 8)
	var buffer_uniform := RDUniform.new()
	buffer_uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	buffer_uniform.binding = 1
	buffer_uniform.add_id(buffer_rds[0])
	buffer_sets[0] = rd.uniform_set_create([buffer_uniform], shader, 3)

func _render_process(with_next_texture: int, wave_point: Vector4, wave_velocity: Vector2, tex_size: Vector2i, p_damp: float) -> void:
	# We don't have structures (yet) so we need to build our push constant
	# "the hard way"...
	var push_constant := PackedFloat32Array()
	push_constant.push_back(wave_point.x)
	push_constant.push_back(wave_point.y)
	push_constant.push_back(wave_point.z)
	push_constant.push_back(wave_point.w)

	push_constant.push_back(wave_velocity.x) #127 is the "0", since rgb stores 0-255 and velocity is stored in rgb in shader
	push_constant.push_back(wave_velocity.y)

	
	push_constant.push_back(tex_size.x)
	push_constant.push_back(tex_size.y)
	push_constant.push_back(p_damp)
	push_constant.push_back(0.0)

	# Calculate our dispatch group size.
	# We do `n - 1 / 8 + 1` in case our texture size is not nicely
	# divisible by 8.
	# In combination with a discard check in the shader this ensures
	# we cover the entire texture.
	@warning_ignore("integer_division")
	var x_groups := (tex_size.x - 1) / 8 + 1
	@warning_ignore("integer_division")
	var y_groups := (tex_size.y - 1) / 8 + 1

	# Figure out which texture to assign to which set.
	var current_set := texture_sets[with_next_texture * 3]
	var previous_set := texture_sets[with_next_texture * 3 + 1]
	var next_set := texture_sets[with_next_texture * 3 + 2]

	if not (pipeline.is_valid() and current_set.is_valid() and previous_set.is_valid() and next_set.is_valid()):
		return

	
	rd.buffer_clear(buffer_rds[0], 0, 4)

	# Run our compute shader.
	var compute_list := rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(compute_list, pipeline)
	rd.compute_list_bind_uniform_set(compute_list, current_set, 0)
	rd.compute_list_bind_uniform_set(compute_list, previous_set, 1)
	rd.compute_list_bind_uniform_set(compute_list, next_set, 2)
	rd.compute_list_bind_uniform_set(compute_list, buffer_sets[0], 3)
	rd.compute_list_set_push_constant(compute_list, push_constant.to_byte_array(), push_constant.size() * 4)
	rd.compute_list_dispatch(compute_list, x_groups, y_groups, 1)
	rd.compute_list_end()

	# We don't need to sync up here, Godots default barriers will do the trick.
	# If you want the output of a compute shader to be used as input of
	# another computer shader you'll need to add a barrier:
	#rd.barrier(RenderingDevice.BARRIER_MASK_COMPUTE)


func _free_compute_resources() -> void:
	# Note that our sets and pipeline are cleaned up automatically as they are dependencies :P
	for i in 3:
		if texture_rds[i] && rd.texture_is_valid(texture_rds[i]):
			rd.free_rid(texture_rds[i])

	for i in 9:
		if texture_sets[i] and texture_sets[i].is_valid():
			rd.free_rid(texture_sets[i])
	rd.free_rid(buffer_sets[0])

	#if shader:
	#	rd.free_rid(shader)
