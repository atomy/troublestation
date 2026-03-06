extends Node2D

@onready var space_station: Node2D = $SpaceStation
@onready var debris_spawner: Node2D = $DebrisSpawner
@onready var camera: Camera2D = $Camera2D

const ZOOM_MIN: float = 0.4
const ZOOM_MAX: float = 3.0
const ZOOM_STEP: float = 0.15
const ZOOM_SMOOTH: float = 10.0

var _target_zoom: float = 1.2

func _ready() -> void:
	_target_zoom = camera.zoom.x

func _process(delta: float) -> void:
	var current: float = camera.zoom.x
	if not is_equal_approx(current, _target_zoom):
		var new_zoom: float = lerp(current, _target_zoom, ZOOM_SMOOTH * delta)
		camera.zoom = Vector2(new_zoom, new_zoom)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_target_zoom = clampf(_target_zoom + ZOOM_STEP, ZOOM_MIN, ZOOM_MAX)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_target_zoom = clampf(_target_zoom - ZOOM_STEP, ZOOM_MIN, ZOOM_MAX)
			get_viewport().set_input_as_handled()

func get_station() -> Node2D:
	return space_station
