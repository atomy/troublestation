extends Area2D
class_name StationModule

enum Type { STANDARD, O2, PROCESSING, ARMORED, ENERGY }

const MODULE_SIZE: int = 64

# Per-type config: [cost, health, label, color, description]
const TYPE_CONFIG: Dictionary = {
	Type.STANDARD:   { "cost": 5,  "health": 10.0, "label": "MOD",  "name": "Standard",   "color": Color(0.2, 0.45, 0.65, 1.0),  "border": Color(0.4, 0.75, 0.95, 1.0) },
	Type.O2:         { "cost": 5,  "health": 10.0, "label": "O₂",   "name": "O₂ Module",  "color": Color(0.1, 0.55, 0.55, 1.0),  "border": Color(0.3, 0.9,  0.9,  1.0) },
	Type.PROCESSING: { "cost": 8,  "health": 10.0, "label": "PRO",  "name": "Processing", "color": Color(0.55, 0.35, 0.1, 1.0),  "border": Color(1.0, 0.65, 0.2,  1.0) },
	Type.ARMORED:    { "cost": 8,  "health": 30.0, "label": "ARM",  "name": "Armored",    "color": Color(0.35, 0.35, 0.35, 1.0), "border": Color(0.75, 0.2, 0.2,  1.0) },
	Type.ENERGY:     { "cost": 6,  "health": 10.0, "label": "NRG",  "name": "Energy",     "color": Color(0.5, 0.45, 0.0, 1.0),   "border": Color(1.0, 0.9,  0.2,  1.0) },
}

# Oxygen drain reduction contributed by each type (per module)
const OXYGEN_CONTRIBUTION: Dictionary = {
	Type.STANDARD:   0.15,
	Type.O2:         0.30,
	Type.PROCESSING: 0.10,
	Type.ARMORED:    0.10,
	Type.ENERGY:     0.15,
}

# Debris generated per second by processing modules
const PROCESSING_DEBRIS_INTERVAL: float = 8.0

# Survival point interval reduction per energy module (seconds)
const ENERGY_INTERVAL_REDUCTION: float = 0.5

# Splash damage dealt to adjacent modules on destruction
const EXPLOSION_DAMAGE: float = 8.0
# Explosion visual radius and duration
const EXPLOSION_RADIUS: float = 72.0
const EXPLOSION_DURATION: float = 0.35

var module_index: int = 0
var module_type: Type = Type.STANDARD
var module_health: float = 10.0
var max_module_health: float = 10.0

var _processing_timer: float = 0.0
var _leak_tween: Tween = null
# Minimum seconds between hit log entries for this module
const HIT_LOG_COOLDOWN: float = 2.0
var _hit_log_timer: float = 0.0

@onready var health_bar: ProgressBar = $HealthBar

func _ready() -> void:
	_apply_type()
	_update_health_bar()

func _apply_type() -> void:
	var cfg: Dictionary = TYPE_CONFIG[module_type]
	if module_index == 0:
		# Core always has fixed stats regardless of type
		module_health = 20.0
		max_module_health = 20.0
	else:
		module_health = cfg["health"]
		max_module_health = cfg["health"]

	var visual: Polygon2D = get_node_or_null("Visual")
	if visual:
		visual.color = cfg["color"]
	var border: Polygon2D = get_node_or_null("Border")
	if border:
		border.color = cfg["border"]
	var lbl: Label = get_node_or_null("Label")
	if lbl:
		lbl.text = cfg["label"] if module_index != 0 else "CORE"

func _process(delta: float) -> void:
	if _hit_log_timer > 0.0:
		_hit_log_timer -= delta
	if module_type == Type.PROCESSING and module_index != 0:
		_processing_timer += delta
		if _processing_timer >= PROCESSING_DEBRIS_INTERVAL:
			_processing_timer -= PROCESSING_DEBRIS_INTERVAL
			GameState.add_debris(1)

func get_oxygen_contribution() -> float:
	if module_index == 0:
		return 0.0
	return OXYGEN_CONTRIBUTION.get(module_type, 0.15)

func can_leak() -> bool:
	return module_type != Type.ARMORED and module_index != 0

func take_damage(amount: float) -> void:
	if module_health <= 0.0:
		return
	module_health = clampf(module_health - amount, 0.0, max_module_health)
	_update_health_bar()
	_flash_damage()
	if can_leak():
		_show_leak_indicator()
	_notify_station_health()
	if _hit_log_timer <= 0.0:
		_hit_log_timer = HIT_LOG_COOLDOWN
		GameState.module_hit.emit(module_type as int, module_index == 0)
	var station := get_tree().get_first_node_in_group("space_station")
	if station and station.has_method("register_module_damage"):
		station.register_module_damage(module_type)
	if module_health <= 0.0:
		_destroy()

func _notify_station_health() -> void:
	var station := get_tree().get_first_node_in_group("space_station")
	if station and station.has_method("recalculate_stats"):
		station.recalculate_stats()

func _destroy() -> void:
	if module_index == 0:
		GameState.trigger_game_over("Core destroyed")
		return
	_explode_visuals()
	_splash_damage_neighbors()
	GameState.module_destroyed.emit(module_type as int)
	var station := get_tree().get_first_node_in_group("space_station")
	if station and station.has_method("remove_module"):
		station.remove_module(self)
	queue_free()

func _splash_damage_neighbors() -> void:
	var station := get_tree().get_first_node_in_group("space_station")
	if station == null:
		return
	var my_cell: Vector2i = station.world_to_grid(global_position)
	var offsets: Array[Vector2i] = [
		Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)
	]
	# Collect neighbors first to avoid mutating the list mid-iteration
	var neighbors: Array[StationModule] = []
	for m in station.modules:
		if not is_instance_valid(m) or m == self:
			continue
		var cell: Vector2i = station.world_to_grid(m.global_position)
		for offset in offsets:
			if cell == my_cell + offset:
				neighbors.append(m as StationModule)
				break
	for neighbor in neighbors:
		if is_instance_valid(neighbor):
			neighbor.take_damage(EXPLOSION_DAMAGE)

func _explode_visuals() -> void:
	# Spawn the burst on the parent so it survives after queue_free
	var parent: Node = get_parent()
	if parent == null:
		return
	var burst := Polygon2D.new()
	# Rough circle polygon
	var pts: PackedVector2Array = PackedVector2Array()
	var steps: int = 12
	for i in range(steps):
		var a: float = (float(i) / float(steps)) * TAU
		pts.append(Vector2(cos(a), sin(a)) * EXPLOSION_RADIUS)
	burst.polygon = pts
	burst.color = Color(1.0, 0.55, 0.1, 0.85)
	burst.position = position
	burst.z_index = 15
	parent.add_child(burst)
	var t := burst.create_tween()
	t.set_parallel(true)
	t.tween_property(burst, "scale", Vector2(2.2, 2.2), EXPLOSION_DURATION) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	t.tween_property(burst, "color", Color(1.0, 0.3, 0.0, 0.0), EXPLOSION_DURATION) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.chain().tween_callback(burst.queue_free)

func _flash_damage() -> void:
	var visual: Node2D = get_node_or_null("Visual")
	if visual == null:
		return
	var flash := create_tween()
	flash.tween_property(visual, "modulate", Color(2.0, 0.4, 0.4, 1.0), 0.05) \
		.set_trans(Tween.TRANS_LINEAR)
	flash.tween_property(visual, "modulate", Color(1.0, 1.0, 1.0, 1.0), 0.2) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

func _show_leak_indicator() -> void:
	if _leak_tween != null:
		return
	_leak_tween = create_tween()
	_leak_tween.set_loops()
	_leak_tween.tween_property(self, "self_modulate", Color(1.5, 0.2, 0.2, 1.0), 0.5) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_leak_tween.tween_property(self, "self_modulate", Color(1.0, 1.0, 1.0, 1.0), 0.5) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

func _update_health_bar() -> void:
	health_bar.max_value = max_module_health
	health_bar.value = module_health
