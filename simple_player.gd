extends CharacterBody2D

@export var rotation_rate = 3.0 # Radians per second (3.0 is roughly half a circle per second)
@export var max_speed = 300.0   # Pixels per second
@export var acceleration = 1500.0
@export var arm_outer_angle = 135.0
@export var arm_inner_angle = 45.0
@export var arm_pointing_speed = 3.0
@export var arm_control_deadzone = 2
@export var arm_max_reach = 10
@export var arm_extension_speed = 15
@export var arm_tension_release_threshold = 2
@export var arm_tension_recovery_speed = 4

@onready var left_shoulder = $LeftShoulder
@onready var right_shoulder = $RightShoulder
@onready var left_arm = $LeftArm
@onready var right_arm = $RightArm

func _physics_process(delta: float) -> void:
	grab_arms()
	var angular_velocity = get_movement_rotation() * rotation_rate
	movement_body(delta)
	apply_movement_constraints(angular_velocity, delta)
	move_and_slide()
	movement_arms(delta)

func get_movement_direction() -> Vector2:
	# X axis = Backward/Forward (assuming sprite faces Right)
	# Y axis = Left/Right strafing
	return Input.get_vector("Backward", "Forward", "Left", "Right").normalized()

func get_movement_rotation() -> float:
	return Input.get_axis("TurnLeft", "TurnRight")

func movement_body(delta: float) -> void:
	var direction = get_movement_direction().rotated(rotation)
	var target_velocity = direction * max_speed
	velocity = velocity.move_toward(target_velocity, acceleration * delta)

func movement_arms(delta: float) -> void:
	rotate_shoulder(left_shoulder, delta)
	rotate_shoulder(right_shoulder, delta)
	scale_arm(left_shoulder, delta)
	scale_arm(right_shoulder, delta)
	place_arm_collider(left_shoulder, delta)
	place_arm_collider(right_shoulder, delta)

func grab_arms() -> void:
	if Input.is_action_just_pressed("GrabLeftArm"):
		if left_shoulder.locked:
			left_shoulder.toggle_grip()
		elif left_shoulder.palm.position.x > arm_control_deadzone and not is_palm_overlapping_character_body(left_shoulder.palm.global_position, left_shoulder):
			left_shoulder.locked_target_global_position = left_shoulder.palm.global_position
			left_shoulder.toggle_grip()
	if Input.is_action_just_pressed("GrabRightArm"):
		if right_shoulder.locked:
			right_shoulder.toggle_grip()
		elif right_shoulder.palm.position.x > arm_control_deadzone and not is_palm_overlapping_character_body(right_shoulder.palm.global_position, right_shoulder):
			right_shoulder.locked_target_global_position = right_shoulder.palm.global_position
			right_shoulder.toggle_grip()

		#if i make an AABB check_overlap function that returns a bool, I can use it as a check here to prevent
		#arms grabing shit when under the main characters body

func rotate_shoulder(shoulder: Shoulder, delta: float) -> void:
	var localised_target = to_local(shoulder.locked_target_global_position) if shoulder.locked else get_local_mouse_position()
	var to_target = localised_target - shoulder.position
	
	if shoulder.locked:
		shoulder.pin_state = shoulder.PinState.NONE
		shoulder.rotation = clamp(to_target.angle(), shoulder.min_angle, shoulder.max_angle)
		return
		
	if to_target.length() > arm_control_deadzone:
		var desired_angle = to_target.angle()
		if desired_angle >= shoulder.min_angle and desired_angle <= shoulder.max_angle:
			shoulder.pin_state = shoulder.PinState.NONE
		elif shoulder.pin_state == shoulder.PinState.NONE:
			shoulder.pin_state = shoulder.PinState.MIN if desired_angle < shoulder.min_angle else Shoulder.PinState.MAX

		var rotation_target: float
		match shoulder.pin_state:
			Shoulder.PinState.MIN:  rotation_target = shoulder.min_angle
			Shoulder.PinState.MAX:  rotation_target = shoulder.max_angle
			Shoulder.PinState.NONE: rotation_target = desired_angle
			
		shoulder.rotation = move_toward(shoulder.rotation, rotation_target, arm_pointing_speed * delta)

func scale_arm(shoulder: Shoulder, delta: float) -> void:
	var localised_target = to_local(shoulder.locked_target_global_position) if shoulder.locked else get_local_mouse_position()
	var to_target = localised_target - shoulder.position
	
	if shoulder.locked:
		shoulder.palm.position.x = clamp(to_target.length(), 0.0, arm_max_reach)
	else:
		var target_reach = clamp(to_target.length(), 0.0, arm_max_reach) if shoulder.pin_state == Shoulder.PinState.NONE else 0.0
		shoulder.palm.position.x = move_toward(shoulder.palm.position.x, target_reach, arm_extension_speed * delta)
		
	shoulder.line.set_point_position(1, shoulder.palm.position)

func place_arm_collider(shoulder: Shoulder, _delta: float) -> void:
	shoulder.collider.global_rotation = shoulder.global_rotation
	
	# Trim 1.0 pixel off the tip only while locked so it doesn't wedge into the wall
	var tip_margin: float = 1.0 if shoulder.locked else 0.0
	var col_length: float = max(shoulder.palm.position.x - tip_margin, 0.1)
	
	shoulder.collider.shape.size.x = col_length
	shoulder.collider.global_position = shoulder.global_position + Vector2.RIGHT.rotated(shoulder.global_rotation) * (col_length * 0.5)

func apply_movement_constraints(angular_velocity: float, delta: float) -> void:
	var predicted_global_rotation = global_rotation + angular_velocity * delta
	var shoulders = [left_shoulder, right_shoulder]
	var constrained_velocities: Dictionary[Shoulder, Vector2] = {}
	var constrained_angular_velocities: Dictionary[Shoulder, float] = {}
	for shoulder in shoulders:
		constrained_velocities[shoulder] = Vector2.ZERO
		constrained_angular_velocities[shoulder] = 0.0

	var can_rotate = true
	for shoulder in shoulders:
		if shoulder.locked and not is_predicted_rotation_valid(shoulder, predicted_global_rotation):
			if is_predicted_rotation_reach_worsened(shoulder, predicted_global_rotation) or is_predicted_rotation_angle_worsened(shoulder, predicted_global_rotation):
				constrained_angular_velocities[shoulder] += angular_velocity
			can_rotate = false

	if can_rotate:
		rotation += angular_velocity * delta
		velocity = velocity.rotated(angular_velocity * delta)

	for i in 2:
		for shoulder in shoulders:
			if not shoulder.locked:
				continue
			var preconstrained_shoulder_velocity = velocity
			velocity = get_angle_preserving_velocity_vector(velocity, shoulder, delta)
			velocity = get_reach_preserving_velocity_vector(velocity, shoulder, delta)
			constrained_velocities[shoulder] += preconstrained_shoulder_velocity - velocity
			velocity = get_body_clearance_velocity_vector(velocity, shoulder, delta)

	for shoulder in shoulders:
		if not shoulder.locked:
			continue
		var tension_this_frame = (constrained_velocities[shoulder].length() + abs(constrained_angular_velocities[shoulder]) * shoulder.palm.position.x) * delta
		if tension_this_frame > 0.0:
			shoulder.accumulated_tension += tension_this_frame
		else:
			shoulder.accumulated_tension = move_toward(shoulder.accumulated_tension, 0.0, arm_tension_recovery_speed * delta)
		if shoulder.accumulated_tension >= arm_tension_release_threshold:
			shoulder.toggle_grip()

func is_palm_overlapping_character_body(global_point: Vector2, shoulder: Shoulder, test_body_global_position = null, test_body_global_rotation = null)->bool:
	test_body_global_position = global_position if test_body_global_position == null else test_body_global_position
	test_body_global_rotation = global_rotation if test_body_global_rotation == null else test_body_global_rotation
	var character_body_half_extension = $Body.shape.size*0.5 + Vector2.ONE * (shoulder.collider.shape.size.y * 0.5)
	var padded_character_body_max_boundary = $Body.position + character_body_half_extension
	var padded_character_body_min_boundary = $Body.position - character_body_half_extension
	var localised_global_point = (global_point-test_body_global_position).rotated(-test_body_global_rotation)
	return (
		padded_character_body_min_boundary.x < localised_global_point.x and
		localised_global_point.x < padded_character_body_max_boundary.x and
		padded_character_body_min_boundary.y < localised_global_point.y and
		localised_global_point.y < padded_character_body_max_boundary.y
	)

func get_body_clearance_velocity_vector(current_velocity: Vector2, shoulder: Shoulder, delta) -> Vector2:
	var predicted_body_global_position = global_position + current_velocity * delta
	if not is_palm_overlapping_character_body(shoulder.locked_target_global_position, shoulder, predicted_body_global_position, global_rotation):
		return current_velocity
	
	var character_body_half_extension = $Body.shape.size * 0.5 + Vector2.ONE * (shoulder.collider.shape.size.y * 0.5)
	var padded_character_body_max_bound = $Body.position + character_body_half_extension
	var padded_character_body_min_bound = $Body.position - character_body_half_extension
	var localised_global_point = (shoulder.locked_target_global_position - predicted_body_global_position).rotated(-global_rotation)
	
	var distance_to_left_side = localised_global_point.x - padded_character_body_min_bound.x
	var distance_to_right_side = padded_character_body_max_bound.x - localised_global_point.x
	var distance_to_top_side = localised_global_point.y - padded_character_body_min_bound.y
	var distance_to_bottom_side = padded_character_body_max_bound.y - localised_global_point.y
	
	var blocked_x_axis_direction = Vector2.LEFT if distance_to_left_side < distance_to_right_side else Vector2.RIGHT
	var blocked_y_axis_direction = Vector2.UP if distance_to_top_side < distance_to_bottom_side else Vector2.DOWN
	
	var minimum_x_axis_distance = min(distance_to_left_side, distance_to_right_side)
	var minimum_y_axis_distance = min(distance_to_top_side, distance_to_bottom_side)
	
	var localised_blocked_movement_direction: Vector2
	
	if is_equal_approx(minimum_x_axis_distance, minimum_y_axis_distance):
		localised_blocked_movement_direction = (blocked_x_axis_direction + blocked_y_axis_direction).normalized()
	elif minimum_x_axis_distance < minimum_y_axis_distance:
		localised_blocked_movement_direction = blocked_x_axis_direction
	else:
		localised_blocked_movement_direction = blocked_y_axis_direction
	
	var blocked_movement_direction = localised_blocked_movement_direction.rotated(global_rotation)
	var outward_speed = max(0.0, current_velocity.dot(blocked_movement_direction))
	return current_velocity - outward_speed * blocked_movement_direction

func get_reach_preserving_velocity_vector(current_velocity: Vector2, shoulder: Shoulder, delta)->Vector2:
	var predicted_shoulder_global_position = shoulder.global_position + current_velocity*delta
	var predicted_palm_to_shoulder_displacement = predicted_shoulder_global_position-shoulder.locked_target_global_position
	if predicted_palm_to_shoulder_displacement.length() <= arm_max_reach:
		return current_velocity
	else:
		var displacement_vector_direction = predicted_palm_to_shoulder_displacement.normalized()
		var outward_speed = max(0.0, current_velocity.dot(displacement_vector_direction))
		return current_velocity-outward_speed*displacement_vector_direction

func get_angle_preserving_velocity_vector(current_velocity: Vector2, shoulder: Shoulder, delta)->Vector2:
	var predicted_shoulder_global_position = shoulder.global_position + current_velocity*delta
	var predicted_shoulder_to_palm_displacement = shoulder.locked_target_global_position - predicted_shoulder_global_position
	var localised_predicted_shoulder_to_palm_displacement = predicted_shoulder_to_palm_displacement.rotated(-global_rotation)
	
	var predicted_shoulder_angle = localised_predicted_shoulder_to_palm_displacement.angle()
	
	if (shoulder.min_angle <= predicted_shoulder_angle) and (predicted_shoulder_angle <= shoulder.max_angle):
		return current_velocity
	else:
		var boundary_angle
		var localised_boundary_projection_ray
		var localised_ortogonal_boundary_direction
		if predicted_shoulder_angle < shoulder.min_angle:
			boundary_angle = shoulder.min_angle
			localised_boundary_projection_ray = Vector2.RIGHT.rotated(boundary_angle)
			localised_ortogonal_boundary_direction = -localised_boundary_projection_ray.orthogonal()
		if predicted_shoulder_angle > shoulder.max_angle:
			boundary_angle = shoulder.max_angle
			localised_boundary_projection_ray = Vector2.RIGHT.rotated(boundary_angle)
			localised_ortogonal_boundary_direction = localised_boundary_projection_ray.orthogonal()
		var ortogonal_boundary_direction = localised_ortogonal_boundary_direction.rotated(global_rotation)
		var outward_speed = max(0.0, current_velocity.dot(ortogonal_boundary_direction))
		return current_velocity-outward_speed*ortogonal_boundary_direction

func is_predicted_rotation_reach_worsened(shoulder: Shoulder, predicted_global_rotation: float) -> bool:
	var localised_current_palm_to_shoulder_displacement = (shoulder.locked_target_global_position - shoulder.global_position).rotated(-global_rotation)
	var predicted_shoulder_global_position = global_position + shoulder.position.rotated(predicted_global_rotation)
	var localised_predicted_palm_to_shoulder_displacement = (shoulder.locked_target_global_position - predicted_shoulder_global_position).rotated(-predicted_global_rotation)
	
	var current_palm_to_shoulder_distance = localised_current_palm_to_shoulder_displacement.length()
	var predicted_palm_to_shoulder_distance = localised_predicted_palm_to_shoulder_displacement.length()
	
	return (predicted_palm_to_shoulder_distance > current_palm_to_shoulder_distance) and (predicted_palm_to_shoulder_distance > arm_max_reach)

func is_predicted_rotation_angle_worsened(shoulder: Shoulder, predicted_global_rotation: float) -> bool:
	var localised_current_palm_to_shoulder_displacement = (shoulder.locked_target_global_position - shoulder.global_position).rotated(-global_rotation)
	var predicted_shoulder_global_position = global_position + shoulder.position.rotated(predicted_global_rotation)
	var localised_predicted_palm_to_shoulder_displacement = (shoulder.locked_target_global_position - predicted_shoulder_global_position).rotated(-predicted_global_rotation)
	
	var current_shoulder_angle = localised_current_palm_to_shoulder_displacement.angle()
	var predicted_shoulder_angle = localised_predicted_palm_to_shoulder_displacement.angle()
	
	var current_angle_error = max(0.0, max(shoulder.min_angle - current_shoulder_angle, current_shoulder_angle - shoulder.max_angle))
	var predicted_angle_error = max(0.0, max(shoulder.min_angle - predicted_shoulder_angle, predicted_shoulder_angle - shoulder.max_angle))
	
	return (predicted_angle_error > current_angle_error) and (predicted_angle_error > 0.0)

func is_predicted_rotation_valid(shoulder: Shoulder, predicted_global_rotation: float) -> bool:
	return not (
	is_palm_overlapping_character_body(shoulder.locked_target_global_position, shoulder, global_position, predicted_global_rotation) or
	is_predicted_rotation_angle_worsened(shoulder, predicted_global_rotation) or
	is_predicted_rotation_reach_worsened(shoulder, predicted_global_rotation)
	)
