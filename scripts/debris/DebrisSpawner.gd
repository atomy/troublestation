extends Node2D

const MAX_DEBRIS: int = 120
const SPAWN_INTERVAL: float = 0.4
## Extra world-unit padding beyond the viewport edge before debris can spawn.
const SPAWN_MARGIN: float = 40.0
## How far beyond the minimum radius the spawn band extends.
const SPAWN_BAND: float = 350.0
## Debris beyond this distance from the world origin is culled and freed.
const CULL_RADIUS: float = 1200.0

var _debris_scene: PackedScene
var _active_debris: Array[Node] = []
var _timer: Timer

func _ready() -> void:
	_debris_scene = load("res://scenes/debris/Debris.tscn")
	_timer = Timer.new()
	_timer.wait_time = SPAWN_INTERVAL
	_timer.autostart = true
	_timer.timeout.connect(_on_spawn_timer)
	add_child(_timer)
	_spawn_initial_batch()

func _spawn_initial_batch() -> void:
	for i in range(50):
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
	var angle := randf() * TAU
	var r_min: float = _offscreen_radius()
	var radius := randf_range(r_min, r_min + SPAWN_BAND)
	debris.position = Vector2(cos(angle), sin(angle)) * radius
	debris.collected.connect(_on_debris_collected.bind(debris))
	add_child(debris)
	_active_debris.append(debris)

func _on_debris_collected(debris: Node) -> void:
	_active_debris.erase(debris)

func _clean_dead_debris() -> void:
	for d in _active_debris:
		if is_instance_valid(d) and d.position.length() > CULL_RADIUS:
			d.queue_free()
	_active_debris = _active_debris.filter(func(d): return is_instance_valid(d))
