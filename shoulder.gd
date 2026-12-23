class_name Shoulder
extends Node2D

enum PinState { NONE, MIN, MAX}

@onready var pin_state: PinState = PinState.NONE
@onready var palm = $Palm
@onready var line = $Line2D
@export  var min_angle: float = 0.0
@export var max_angle: float = 0.0
@export var collider: CollisionShape2D

func _ready() -> void:
	min_angle=deg_to_rad(min_angle)
	max_angle=deg_to_rad(max_angle)
