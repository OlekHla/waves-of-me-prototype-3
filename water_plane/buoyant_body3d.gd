class_name BuoyantBody3D extends RigidBody3D

@export var water_plane: WaterPlaneArea3D
@export var buoyancy_multiplier := 1.0
@export_range(0.5, 10.0, 0.001) var buoyancy_power := 1.5
@export var submerged_drag_linear := 0.05
@export var submerged_drag_angular := 0.1

var submerged: bool = false
var gravity: Vector3 = ProjectSettings.get_setting("physics/3d/default_gravity_vector")

func _physics_process(delta: float) -> void:
	apply_force(Vector3.LEFT)
	if not is_instance_valid(water_plane):
		water_plane = get_tree().get_root().get_node("Main/WaterPlane")
		
	var sensors: Array[BuoyancySensor3D]
	for node in get_children(): 
		if node is BuoyancySensor3D:
			sensors.append(node)
	
	submerged = false
	for sensor in sensors:
		var data: Color = water_plane._sample_texture(sensor.global_position)
		var flow: Vector3 = water_plane._get_surface_flow_velocity_from_color(data)
		var depth: float = sensor.global_position.y - water_plane._get_surface_height_from_color(data)
		print(flow)
		if depth < 0.0:
			var buoyancy: float = pow(abs(depth), buoyancy_power) * buoyancy_multiplier * sensor.buoyancy_multiplier
			apply_force(-gravity * buoyancy * delta, sensor.global_position - global_position)
			apply_force(flow * delta, sensor.global_position - global_position)
			submerged = true 
	
			
			
func _integrate_forces(_state:PhysicsDirectBodyState3D) -> void:
	if submerged:
		linear_velocity *= 1.0 - submerged_drag_linear
		angular_velocity *= 1.0 - submerged_drag_angular

	
