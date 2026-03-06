extends Node2D

const MAX_DEBRIS: int = 120
const DEFAULT_SPAWN_RATE: float = 2.5
const MIN_SPAWN_RATE: float = 0.5
const MAX_SPAWN_RATE: float = 10.0
## Extra world-unit padding beyond the viewport edge before debris can spawn.
const SPAWN_MARGIN: float = 40.0
## How far beyond the minimum radius the spawn band extends.
const SPAWN_BAND: float = 350.0
## Debris beyond this distance from the world origin is culled and freed.
const CULL_RADIUS: float = 1200.0

## Current debris spawn rate (per second)
var spawn_rate: float = DEFAULT_SPAWN_RATE:
	set(value):
		spawn_rate = clampf(value, MIN_SPAWN_RATE, MAX_SPAWN_RATE)
		if _timer != null:
			_timer.wait_time = 1.0 / spawn_rate

var _debris_scene: PackedScene
var _active_debris: Array[Node] = []
var _timer: Timer

func _ready() -> void:
	_debris_scene = load("res://scenes/debris/Debris.tscn")
	_timer = Timer.new()
	_timer.wait_time = 1.0 / spawn_rate
	_timer.autostart = true
	_timer.timeout.connect(_on_spawn_timer)
	add_child(_timer)
	_spawn_initial_batch()

func _spawn_initial_batch() -> void:
	for i in range(25):
		_spawn_debris()

func _on_spawn_timer() -> void:
	_clean_dead_debris()
	if _active_debris.size() < MAX_DEBRIS:
		_spawn_debris()

## Returns the minimum spawn radius guaranteed to be off-screen.
func _offscreen_radius() -> float:
	var vp: Viewport = get_viewport()
	var vp_size: Vector2 = vp.get_visible_rect().size
	var cam: Camera2D = get_viewport().get_camera_2d()
	var zoom: Vector2 = cam.zoom if cam else Vector2.ONE
	# Half-size of the visible area in world units
	var half_w: float = (vp_size.x / zoom.x) * 0.5
	var half_h: float = (vp_size.y / zoom.y) * 0.5
	# Farthest visible corner distance from centre
	return Vector2(half_w, half_h).length() + SPAWN_MARGIN

func _spawn_debris() -> void:
	var debris: Area2D = _debris_scene.instantiate()
	# Spawn from upper hemisphere only (negative Y = above station, away from planet)
	# Angle -PI to 0 covers left-up-right arc (270° total, excluding planet side)
	var angle := randf_range(-PI, 0.0)
	var r_min: float = _offscreen_radius()
	var radius := randf_range(r_min, r_min + SPAWN_BAND)
	debris.position = Vector2(cos(angle), sin(angle)) * radius
	debris.set_velocity_toward_center()
	debris.collected.connect(_on_debris_collected.bind(debris))
	add_child(debris)
	_active_debris.append(debris)

func _on_debris_collected(debris: Node) -> void:
	_active_debris.erase(debris)

func _clean_dead_debris() -> void:
	var to_remove: Array[Node] = []
	for d in _active_debris:
		if not is_instance_valid(d):
			to_remove.append(d)
		elif d.is_leaving_map(CULL_RADIUS):
			to_remove.append(d)
			d.queue_free()
	for d in to_remove:
		_active_debris.erase(d)

func spawn_debris_manual() -> void:
	_spawn_debris()

func increase_spawn_rate(amount: float = 0.5) -> void:
	spawn_rate += amount

func decrease_spawn_rate(amount: float = 0.5) -> void:
	spawn_rate -= amount

func reset_spawn_rate() -> void:
	spawn_rate = DEFAULT_SPAWN_RATE
