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
	movement_body(delta)
	movement_arms(delta)

func get_movement_direction() -> Vector2:
	# X axis = Backward/Forward (assuming sprite faces Right)
	# Y axis = Left/Right strafing
	return Input.get_vector("Backward", "Forward", "Left", "Right")

func get_movement_rotation() -> float:
	return Input.get_axis("TurnLeft", "TurnRight")

func movement_body(delta: float) -> void:
	# Rotate the character
	rotation += get_movement_rotation() * rotation_rate * delta
	
	# Rotate the input direction to match where the character is facing
	var direction = get_movement_direction().rotated(rotation)
	var target_velocity = direction * max_speed
	
	# Smoothly accelerate/decelerate toward target velocity
	velocity = velocity.move_toward(target_velocity, acceleration * delta)
	move_and_slide()

func movement_arms(delta: float) -> void:
	rotate_shoulder(left_shoulder, delta)
	rotate_shoulder(right_shoulder, delta)
	scale_arm(left_shoulder, delta)
	scale_arm(right_shoulder, delta)
	place_arm_collider(left_shoulder, delta)
	place_arm_collider(right_shoulder, delta)

func rotate_shoulder(shoulder: Shoulder, delta: float)-> void:
	var localised_mouse = get_local_mouse_position()
	var to_cursor = localised_mouse - shoulder.position
	if to_cursor.length() > arm_control_deadzone:
		var desired_angle = to_cursor.angle()
		if desired_angle >= shoulder.min_angle and desired_angle <= shoulder.max_angle:
			shoulder.pin_state = shoulder.PinState.NONE
		elif shoulder.pin_state == shoulder.PinState.NONE:
			shoulder.pin_state = shoulder.PinState.MIN if desired_angle < shoulder.min_angle else shoulder.PinState.MAX

		var rotation_target: float
		match shoulder.pin_state:
			shoulder.PinState.MIN:  rotation_target = shoulder.min_angle
			shoulder.PinState.MAX:  rotation_target = shoulder.max_angle
			shoulder.PinState.NONE: rotation_target = desired_angle
			
		shoulder.rotation = move_toward(shoulder.rotation, rotation_target, arm_pointing_speed * delta)

func scale_arm(shoulder: Shoulder, delta: float)-> void:
	var localised_mouse = get_local_mouse_position()
	var to_cursor = localised_mouse - shoulder.position
	var target_reach
	if shoulder.pin_state == Shoulder.PinState.NONE:
		target_reach = clamp(to_cursor.length(), 0, arm_max_reach)
	else:
		target_reach = 0
	shoulder.palm.position.x = move_toward(shoulder.palm.position.x, target_reach, arm_extension_speed * delta)
	shoulder.line.set_point_position(1, shoulder.palm.position)

func place_arm_collider(shoulder: Shoulder, delta: float)-> void:
	shoulder.collider.global_rotation = shoulder.global_rotation
	shoulder.collider.shape.size.x = max(shoulder.palm.position.x,0.1)
	shoulder.collider.global_position = 0.5*(shoulder.global_position+shoulder.palm.global_position)
