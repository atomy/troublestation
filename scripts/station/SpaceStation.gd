extends Node2D

const BASE_OXYGEN_DRAIN: float = 1.5
const MIN_OXYGEN_DRAIN: float = 0.3
const DAMAGE_LEAK_INCREMENT: float = 0.2
const MODULE_SIZE: int = 64

# The core occupies a single grid cell at (0,0) for placement purposes.
# Its visual is larger than a regular module but modules still attach at 1-cell distance.
const CORE_BLOCKED_CELLS: Array[Vector2i] = [
	Vector2i(0, 0),
]

const SURVIVAL_POINT_INTERVAL_BASE: float = 5.0
const SURVIVAL_POINT_REWARD: int = 2

var modules: Array[Node] = []
var oxygen_level: float = 100.0
var _survival_timer: float = 0.0
var _leak_bonus: float = 0.0

@onready var module_container: Node2D = $ModuleContainer

var _module_scene: PackedScene

func _ready() -> void:
	add_to_group("space_station")
	_module_scene = load("res://scenes/station/StationModule.tscn")
	for child in module_container.get_children():
		if child is Area2D:
			modules.append(child)
	_recalculate_stats()
	GameState.game_over.connect(_on_game_over)

func _on_game_over(_reason: String) -> void:
	set_process(false)

func _process(delta: float) -> void:
	var gen := _get_oxygen_generation()
	var effective_drain := BASE_OXYGEN_DRAIN + _leak_bonus
	# Positive net = oxygen falling; negative net = oxygen rising
	var net := effective_drain - gen
	# Apply a floor only when we are still draining (net > 0)
	if net > 0.0:
		net = maxf(net, MIN_OXYGEN_DRAIN)
	oxygen_level = clampf(oxygen_level - net * delta, 0.0, 100.0)
	GameState.update_oxygen(oxygen_level, effective_drain, gen, _leak_bonus)

	_survival_timer += delta
	var interval := _get_survival_interval()
	if _survival_timer >= interval:
		_survival_timer -= interval
		GameState.add_points(SURVIVAL_POINT_REWARD)

func _get_oxygen_generation() -> float:
	var gen: float = 0.0
	for m in modules:
		gen += m.get_oxygen_contribution()
	return gen

func _get_survival_interval() -> float:
	var energy_count: int = 0
	for m in modules:
		if m.module_type == StationModule.Type.ENERGY and m.module_index != 0:
			energy_count += 1
	var reduction: float = energy_count * StationModule.ENERGY_INTERVAL_REDUCTION
	return maxf(SURVIVAL_POINT_INTERVAL_BASE - reduction, 1.0)

# Returns the set of grid cells currently occupied by modules.
# The core uses a fixed absolute 3×3 block; all other modules occupy one cell each.
func get_occupied_cells() -> Dictionary:
	var cells: Dictionary = {}
	for m in modules:
		if m.module_index == 0:
			for c in CORE_BLOCKED_CELLS:
				cells[c] = true
		else:
			var cell := _world_to_grid(m.global_position)
			cells[cell] = true
	return cells

# Returns all valid grid cells where a new module can be placed:
# adjacent (4-directional) to an existing module and not already occupied.
func get_valid_placement_cells() -> Array[Vector2i]:
	var occupied := get_occupied_cells()
	var valid: Array[Vector2i] = []
	var checked: Dictionary = {}
	var offsets: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for cell in occupied:
		for offset in offsets:
			var candidate: Vector2i = cell + offset
			if not occupied.has(candidate) and not checked.has(candidate):
				checked[candidate] = true
				valid.append(candidate)
	return valid

func world_to_grid(world_pos: Vector2) -> Vector2i:
	return _world_to_grid(world_pos)

func grid_to_world(cell: Vector2i) -> Vector2:
	return module_container.global_position + Vector2(cell.x * MODULE_SIZE, cell.y * MODULE_SIZE)

func _world_to_grid(world_pos: Vector2) -> Vector2i:
	var local: Vector2 = world_pos - module_container.global_position
	return Vector2i(roundi(local.x / MODULE_SIZE), roundi(local.y / MODULE_SIZE))

func is_valid_placement(cell: Vector2i) -> bool:
	var occupied := get_occupied_cells()
	if occupied.has(cell):
		return false
	var offsets: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for offset in offsets:
		if occupied.has(cell + offset):
			return true
	return false

func get_module_cost(type: StationModule.Type) -> int:
	return StationModule.TYPE_CONFIG[type]["cost"]

func build_module_at(cell: Vector2i, type: StationModule.Type = StationModule.Type.STANDARD) -> bool:
	if not is_valid_placement(cell):
		return false
	var cost: int = get_module_cost(type)
	if not GameState.spend_debris(cost):
		return false
	var module: Area2D = _module_scene.instantiate()
	module.module_index = modules.size()
	module.module_type = type
	module.position = Vector2(cell.x * MODULE_SIZE, cell.y * MODULE_SIZE)
	module_container.add_child(module)
	modules.append(module)
	_recalculate_stats()
	GameState.add_points(5)
	return true

func register_module_damage(type: StationModule.Type = StationModule.Type.STANDARD) -> void:
	if type != StationModule.Type.ARMORED:
		_leak_bonus += DAMAGE_LEAK_INCREMENT

func remove_module(module: Node) -> void:
	modules.erase(module)
	_recalculate_stats()

func recalculate_stats() -> void:
	_recalculate_stats()

func _recalculate_stats() -> void:
	var total_health: float = 0.0
	var total_max: float = 0.0
	for m in modules:
		total_health += m.module_health
		total_max += m.max_module_health
	GameState.update_station_health(total_health, total_max)
