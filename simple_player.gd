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

@onready var left_shoulder = $LeftShoulder
@onready var right_shoulder = $RightShoulder
@onready var left_arm = $LeftArm
@onready var right_arm = $RightArm

func _physics_process(delta: float) -> void:
	grab_arms()
	movement_body(delta)
	apply_movement_constraints(delta)
	move_and_slide()
	movement_arms(delta)

func get_movement_direction() -> Vector2:
	# X axis = Backward/Forward (assuming sprite faces Right)
	# Y axis = Left/Right strafing
	return Input.get_vector("Backward", "Forward", "Left", "Right")

func get_movement_rotation() -> float:
	return Input.get_axis("TurnLeft", "TurnRight")

func movement_body(delta: float) -> void:
	rotation += get_movement_rotation() * rotation_rate * delta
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
			left_shoulder.locked = false
		elif left_shoulder.palm.position.x > arm_control_deadzone and not is_palm_overlapping_character_body(left_shoulder.palm.global_position, left_shoulder):
			left_shoulder.locked_target_global_position = left_shoulder.palm.global_position
			left_shoulder.locked = true
	if Input.is_action_just_pressed("GrabRightArm"):
		if right_shoulder.locked:
			right_shoulder.locked = false
		elif right_shoulder.palm.position.x > arm_control_deadzone and not is_palm_overlapping_character_body(right_shoulder.palm.global_position, right_shoulder):
			right_shoulder.locked_target_global_position = right_shoulder.palm.global_position
			right_shoulder.locked = true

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

func apply_movement_constraints(delta: float) -> void:
	var shoulders = [left_shoulder, right_shoulder]
	var rot_step = get_movement_rotation() * rotation_rate * delta
	var prev_rot = rotation - rot_step
	var body_center: Vector2 = $Body.position
	var body_half_size: Vector2 = $Body.shape.size * 0.5
	
	# 1. Revert rotation step if it pushes any locked shoulder past reach, angle limits, or into the body
	for shoulder in shoulders:
		if not shoulder.locked:
			continue
		var target_pos = shoulder.locked_target_global_position
		var prev_shoulder_pos = global_position + shoulder.position.rotated(prev_rot)
		var prev_v = (target_pos - prev_shoulder_pos).rotated(-prev_rot)
		var next_v = (target_pos - shoulder.global_position).rotated(-rotation)
		
		var mid = (shoulder.min_angle + shoulder.max_angle) * 0.5
		var half_span = (shoulder.max_angle - shoulder.min_angle) * 0.5
		var prev_ang_err = abs(wrapf(prev_v.angle() - mid, -PI, PI))
		var next_ang_err = abs(wrapf(next_v.angle() - mid, -PI, PI))
		
		var half_extents = body_half_size + Vector2.ONE * (shoulder.collider.shape.size.y * 0.5)
		var min_b = body_center - half_extents
		var max_b = body_center + half_extents
		var next_local_target = (target_pos - global_position).rotated(-rotation)
		var inside_body = next_local_target.x > min_b.x and next_local_target.x < max_b.x and next_local_target.y > min_b.y and next_local_target.y < max_b.y
		
		var out_of_reach = next_v.length() > arm_max_reach and next_v.length() > prev_v.length()
		var out_of_angle = next_ang_err > half_span and next_ang_err > prev_ang_err
		
		if out_of_reach or out_of_angle or inside_body:
			rotation = prev_rot
			var direction = get_movement_direction().rotated(rotation)
			velocity = velocity.move_toward(direction * max_speed, acceleration * delta)
			break

	# 2. Project velocity against angle rays, max reach, and body-to-palm clearance
	for i in 2:
		for shoulder in shoulders:
			if not shoulder.locked:
				continue
			var target_pos = shoulder.locked_target_global_position
			var next_shoulder_pos = shoulder.global_position + velocity * delta
			var next_v = (target_pos - next_shoulder_pos).rotated(-rotation)
			
			# Angle rays
			var mid = (shoulder.min_angle + shoulder.max_angle) * 0.5
			var half_span = (shoulder.max_angle - shoulder.min_angle) * 0.5
			var angle_offset = wrapf(next_v.angle() - mid, -PI, PI)
			
			if angle_offset > half_span:
				var forbidden_dir = Vector2.RIGHT.rotated(rotation + shoulder.max_angle - PI * 0.5)
				velocity -= forbidden_dir * max(0.0, velocity.dot(forbidden_dir))
			elif angle_offset < -half_span:
				var forbidden_dir = Vector2.RIGHT.rotated(rotation + shoulder.min_angle + PI * 0.5)
				velocity -= forbidden_dir * max(0.0, velocity.dot(forbidden_dir))
				
			# Max reach
			next_shoulder_pos = shoulder.global_position + velocity * delta
			var from_target = next_shoulder_pos - target_pos
			if from_target.length() > arm_max_reach:
				var outward_dir = from_target.normalized()
				velocity -= outward_dir * max(0.0, velocity.dot(outward_dir))
				
			# Body-to-palm clearance (prevents walking over an anchored palm)
			var half_extents = body_half_size + Vector2.ONE * (shoulder.collider.shape.size.y * 0.5)
			var min_b = body_center - half_extents
			var max_b = body_center + half_extents
			var next_local_target = (target_pos - (global_position + velocity * delta)).rotated(-rotation)
			
			if next_local_target.x > min_b.x and next_local_target.x < max_b.x and next_local_target.y > min_b.y and next_local_target.y < max_b.y:
				var dist_left = next_local_target.x - min_b.x
				var dist_right = max_b.x - next_local_target.x
				var dist_top = next_local_target.y - min_b.y
				var dist_bottom = max_b.y - next_local_target.y
				
				var local_push_dir: Vector2
				if min(dist_left, dist_right) < min(dist_top, dist_bottom):
					local_push_dir = Vector2.LEFT if dist_left < dist_right else Vector2.RIGHT
				else:
					local_push_dir = Vector2.UP if dist_top < dist_bottom else Vector2.DOWN
					
				var world_forbidden_dir = local_push_dir.rotated(rotation)
				velocity -= world_forbidden_dir * max(0.0, velocity.dot(world_forbidden_dir))

func is_palm_overlapping_character_body(global_point: Vector2, shoulder: Shoulder, test_body_global_position = null, test_body_global_rotation = null)->bool:
	test_body_global_position = global_position if test_body_global_position == null else test_body_global_position
	test_body_global_rotation = global_rotation if test_body_global_rotation == null else test_body_global_rotation
	var character_body_half_extension = $Body.shape.size*0.5 + Vector2.ONE * (shoulder.collider.shape.size.y * 0.5)
	var padded_character_body_max_bound = $Body.position + character_body_half_extension
	var padded_character_body_min_bound = $Body.position - character_body_half_extension
	var localised_global_point = (global_point-test_body_global_position).rotated(-test_body_global_rotation)
	return (
		padded_character_body_min_bound.x < localised_global_point.x and
		localised_global_point.x < padded_character_body_max_bound.x and
		padded_character_body_min_bound.y < localised_global_point.y and
		localised_global_point.y < padded_character_body_max_bound.y
	)
