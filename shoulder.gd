class_name Shoulder
extends Node2D

enum PinState { NONE, MIN, MAX}

@onready var locked: bool = false
@onready var pin_state: PinState = PinState.NONE
@onready var palm = $Palm
@onready var line = $Line2D
@export var accumulated_tension: float = 0
@export  var min_angle: float = 0.0
@export var max_angle: float = 0.0
@export var collider: CollisionShape2D
var locked_target_global_position: Vector2 

func _ready() -> void:
	min_angle=deg_to_rad(min_angle)
	max_angle=deg_to_rad(max_angle)

func toggle_grip():
	locked = not locked
	accumulated_tension = 0
