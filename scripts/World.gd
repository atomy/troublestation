extends Node2D

@onready var space_station: Node2D = $SpaceStation
@onready var debris_spawner: Node2D = $DebrisSpawner
@onready var camera: Camera2D = $Camera2D

const ZOOM_MIN: float = 0.4
const ZOOM_MAX: float = 3.0
const ZOOM_STEP: float = 0.15
const ZOOM_SMOOTH: float = 10.0

const PAN_SMOOTH: float = 8.0

# World bounds the camera can see (starfield is 8000x6000, covers all panning)
const WORLD_BOUND_X: float = 2200.0  # Wider to reach planet edges when zoomed in
const WORLD_BOUND_Y_UP: float = 1600.0   # Upward into space (negative Y)
const WORLD_BOUND_Y_DOWN: float = 950.0  # Downward toward planet (positive Y)

var _target_zoom: float = 1.2
var _target_pan: Vector2 = Vector2.ZERO
var _is_panning: bool = false
var _pan_start_mouse: Vector2 = Vector2.ZERO
var _pan_start_camera: Vector2 = Vector2.ZERO

func _ready() -> void:
	_target_zoom = camera.zoom.x
	_target_pan = camera.position

func _process(delta: float) -> void:
	var current_zoom: float = camera.zoom.x
	if not is_equal_approx(current_zoom, _target_zoom):
		var new_zoom: float = lerp(current_zoom, _target_zoom, ZOOM_SMOOTH * delta)
		camera.zoom = Vector2(new_zoom, new_zoom)
		# Re-clamp camera position when zoom changes (pan limits change with zoom)
		camera.position = _clamp_camera_position(camera.position)
		_target_pan = _clamp_camera_position(_target_pan)
	
	if not _is_panning and camera.position.distance_to(_target_pan) > 0.5:
		camera.position = camera.position.lerp(_target_pan, PAN_SMOOTH * delta)

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed:
			if event.double_click:
				_reset_camera()
			else:
				_is_panning = true
				_pan_start_mouse = event.position
				_pan_start_camera = camera.position
		else:
			_is_panning = false
			_target_pan = _clamp_camera_position(camera.position)
	
	elif event is InputEventMouseMotion and _is_panning:
		var delta_screen: Vector2 = event.position - _pan_start_mouse
		var delta_world: Vector2 = delta_screen / camera.zoom.x
		var new_pos: Vector2 = _pan_start_camera - delta_world
		new_pos = _clamp_camera_position(new_pos)
		camera.position = new_pos

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_target_zoom = clampf(_target_zoom + ZOOM_STEP, ZOOM_MIN, ZOOM_MAX)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_target_zoom = clampf(_target_zoom - ZOOM_STEP, ZOOM_MIN, ZOOM_MAX)
			get_viewport().set_input_as_handled()
	
	elif event is InputEventKey and event.pressed:
		if event.keycode == KEY_HOME:
			_reset_camera()
			get_viewport().set_input_as_handled()

func _reset_camera() -> void:
	_target_pan = Vector2.ZERO
	_is_panning = false

func _clamp_camera_position(pos: Vector2) -> Vector2:
	# Calculate visible half-size in world coordinates based on viewport and zoom
	var vp_size: Vector2 = get_viewport().get_visible_rect().size
	var visible_half_w: float = (vp_size.x / camera.zoom.x) * 0.5
	var visible_half_h: float = (vp_size.y / camera.zoom.y) * 0.5
	
	# Calculate how far the camera can move while keeping world bounds visible
	# If visible area is larger than world bounds, center the camera
	var max_pan_x: float = maxf(0.0, WORLD_BOUND_X - visible_half_w)
	var max_pan_up: float = maxf(0.0, WORLD_BOUND_Y_UP - visible_half_h)
	var max_pan_down: float = maxf(0.0, WORLD_BOUND_Y_DOWN - visible_half_h)
	
	# Clamp to bounds (asymmetric Y: negative = up into space, positive = down toward planet)
	return Vector2(
		clampf(pos.x, -max_pan_x, max_pan_x),
		clampf(pos.y, -max_pan_up, max_pan_down)
	)

func get_station() -> Node2D:
	return space_station

func get_debris_spawner() -> Node2D:
	return debris_spawner
