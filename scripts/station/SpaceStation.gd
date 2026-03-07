extends Node2D

const BASE_OXYGEN_DRAIN: float = 1.5
const MIN_OXYGEN_DRAIN: float = 0.3
const DAMAGE_LEAK_INCREMENT: float = 0.2
const MODULE_SIZE: int = 64

# Gravity system constants
const GRAVITY_BASE: float = 0.5
const GRAVITY_ACCELERATION_DEFAULT: float = 0.004  # 80% lower than original 0.02
var gravity_acceleration: float = GRAVITY_ACCELERATION_DEFAULT
const BURN_THRESHOLD: float = 100.0  # Kármán line - edge of space
const BURN_DAMAGE_BASE: float = 0.3  # Base burn damage at threshold
const BURN_DAMAGE_MAX: float = 3.0   # Maximum burn damage at altitude 0
const BURN_DEPTH_PER_ROW: float = 30.0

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

# Gravity system state
var altitude: float = 150.0  # Starting altitude above burn zone
var gravity_pull: float = GRAVITY_BASE
var _was_burning: bool = false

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
	_stop_all_burning()

func _process(delta: float) -> void:
	# Oxygen system
	var gen := _get_oxygen_generation()
	var effective_drain := BASE_OXYGEN_DRAIN + _leak_bonus
	var net := effective_drain - gen
	if net > 0.0:
		net = maxf(net, MIN_OXYGEN_DRAIN)
	if not GameState.cheat_oxygen_freeze:
		oxygen_level = clampf(oxygen_level - net * delta, 0.0, 100.0)
	GameState.update_oxygen(oxygen_level, effective_drain, gen, _leak_bonus)

	# Survival points
	_survival_timer += delta
	var interval := _get_survival_interval()
	if _survival_timer >= interval:
		_survival_timer -= interval
		GameState.add_points(SURVIVAL_POINT_REWARD)

	# Gravity system
	gravity_pull += gravity_acceleration * delta
	var total_thrust := _get_total_thrust()
	var net_thrust := total_thrust - gravity_pull
	altitude = maxf(altitude + net_thrust * delta, 0.0)
	GameState.update_altitude(altitude, net_thrust, gravity_pull)

	# Burn zone check - now based on visual position, not just altitude number
	var any_burning := _apply_burn_damage(delta)
	if any_burning != _was_burning:
		_was_burning = any_burning
		GameState.set_burning(any_burning)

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

func _get_total_thrust() -> float:
	var thruster_count: int = 0
	for m in modules:
		if m.module_type == StationModule.Type.THRUSTER and m.module_index != 0:
			thruster_count += 1
	return thruster_count * StationModule.THRUSTER_FORCE

func _apply_burn_damage(delta: float) -> bool:
	var any_burning := false
	
	if modules.is_empty():
		return false

	# Get the visual burn threshold Y position from PlanetVisual
	var planet_visual := get_tree().get_first_node_in_group("planet_visual")
	if planet_visual == null or not planet_visual.has_method("get_burn_threshold_y"):
		return false
	
	# Calculate burn intensity based on altitude depth into burn zone
	# At threshold (100km): base damage, at 0km: max damage
	var depth_ratio: float = 1.0 - clampf(altitude / BURN_THRESHOLD, 0.0, 1.0)
	var burn_damage: float = lerpf(BURN_DAMAGE_BASE, BURN_DAMAGE_MAX, depth_ratio)

	# Apply damage only to modules whose global Y position is at or below the burn threshold
	# The burn threshold varies with X position due to the planet's curvature
	for m in modules:
		var module_bottom_y: float = m.global_position.y + MODULE_SIZE * 0.5
		var burn_threshold_y: float = planet_visual.get_burn_threshold_y(m.global_position.x)
		var is_in_burn_zone: bool = module_bottom_y >= burn_threshold_y
		
		if is_in_burn_zone:
			any_burning = true
			m.start_burning()
			m.update_burn_intensity(depth_ratio)
			m.take_burn_damage(burn_damage * delta)
		else:
			m.stop_burning()
	
	return any_burning

func _stop_all_burning() -> void:
	for m in modules:
		if is_instance_valid(m) and m.is_burning:
			m.stop_burning()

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
# If type is specified, applies type-specific placement rules (e.g., thrusters can't have modules below).
func get_valid_placement_cells(type: StationModule.Type = StationModule.Type.STANDARD) -> Array[Vector2i]:
	var occupied := get_occupied_cells()
	var valid: Array[Vector2i] = []
	var checked: Dictionary = {}
	var offsets: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	for cell in occupied:
		for offset in offsets:
			var candidate: Vector2i = cell + offset
			if not occupied.has(candidate) and not checked.has(candidate):
				checked[candidate] = true
				# Apply type-specific rules
				if type == StationModule.Type.THRUSTER:
					var cell_below := candidate + Vector2i(0, 1)
					if occupied.has(cell_below):
						continue  # Skip this cell - thruster can't have module below
				# Cannot place any module directly below an existing thruster
				var cell_above := candidate + Vector2i(0, -1)
				if _has_thruster_at_cell(cell_above):
					continue  # Skip this cell - would block thruster exhaust above
				valid.append(candidate)
	return valid

func world_to_grid(world_pos: Vector2) -> Vector2i:
	return _world_to_grid(world_pos)

func grid_to_world(cell: Vector2i) -> Vector2:
	return module_container.global_position + Vector2(cell.x * MODULE_SIZE, cell.y * MODULE_SIZE)

func _world_to_grid(world_pos: Vector2) -> Vector2i:
	var local: Vector2 = world_pos - module_container.global_position
	return Vector2i(roundi(local.x / MODULE_SIZE), roundi(local.y / MODULE_SIZE))

func is_valid_placement(cell: Vector2i, type: StationModule.Type = StationModule.Type.STANDARD) -> bool:
	var occupied := get_occupied_cells()
	if occupied.has(cell):
		return false
	var offsets: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var is_adjacent := false
	for offset in offsets:
		if occupied.has(cell + offset):
			is_adjacent = true
			break
	if not is_adjacent:
		return false
	
	# Thruster-specific rule: cannot place if there's a module directly below (thruster exhaust)
	if type == StationModule.Type.THRUSTER:
		var cell_below := cell + Vector2i(0, 1)
		if occupied.has(cell_below):
			return false
	
	# Cannot place any module directly below an existing thruster (would block its exhaust)
	var cell_above := cell + Vector2i(0, -1)
	if _has_thruster_at_cell(cell_above):
		return false
	
	return true

func _has_thruster_at_cell(cell: Vector2i) -> bool:
	for m in modules:
		if m.module_index == 0:
			continue  # Core is never a thruster
		var module_cell := _world_to_grid(m.global_position)
		if module_cell == cell and m.module_type == StationModule.Type.THRUSTER:
			return true
	return false

func get_module_cost(type: StationModule.Type) -> int:
	return StationModule.TYPE_CONFIG[type]["cost"]

# Returns the reason why placement is invalid, or empty string if valid
func get_placement_error(cell: Vector2i, type: StationModule.Type = StationModule.Type.STANDARD) -> String:
	var occupied := get_occupied_cells()
	if occupied.has(cell):
		return "Cell is occupied"
	
	var offsets: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var is_adjacent := false
	for offset in offsets:
		if occupied.has(cell + offset):
			is_adjacent = true
			break
	if not is_adjacent:
		return "Must be adjacent to existing module"
	
	if type == StationModule.Type.THRUSTER:
		var cell_below := cell + Vector2i(0, 1)
		if occupied.has(cell_below):
			return "Thruster exhaust blocked"
	
	var cell_above := cell + Vector2i(0, -1)
	if _has_thruster_at_cell(cell_above):
		return "Would block thruster above"
	
	return ""

func build_module_at(cell: Vector2i, type: StationModule.Type = StationModule.Type.STANDARD) -> bool:
	if not is_valid_placement(cell, type):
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

func recycle_module(module: StationModule) -> bool:
	if module.module_index == 0:
		return false
	if would_disconnect_modules(module):
		return false
	var cost: int = StationModule.TYPE_CONFIG[module.module_type]["cost"]
	var refund: int = int(floor(cost * 0.5))
	GameState.add_debris(refund)
	remove_module(module)
	module.queue_free()
	return true

# Check if removing a module would leave other modules disconnected from the core
func would_disconnect_modules(module_to_remove: Node) -> bool:
	if module_to_remove.module_index == 0:
		return true  # Can't remove core
	
	# Build adjacency map excluding the module to remove
	var module_cells: Dictionary = {}  # cell -> module
	var core_cell: Vector2i = Vector2i.ZERO
	
	for m in modules:
		if m == module_to_remove:
			continue
		if m.module_index == 0:
			core_cell = Vector2i.ZERO
			module_cells[core_cell] = m
		else:
			var cell: Vector2i = _world_to_grid(m.global_position)
			module_cells[cell] = m
	
	# BFS from core to find all reachable modules
	var visited: Dictionary = {}
	var queue: Array[Vector2i] = [core_cell]
	visited[core_cell] = true
	var offsets: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	
	while not queue.is_empty():
		var current: Vector2i = queue.pop_front()
		for offset in offsets:
			var neighbor: Vector2i = current + offset
			if module_cells.has(neighbor) and not visited.has(neighbor):
				visited[neighbor] = true
				queue.append(neighbor)
	
	# Check if all remaining modules are reachable
	return visited.size() < module_cells.size()

# Get all modules connected to the core
func get_connected_modules() -> Array[Node]:
	var connected: Array[Node] = []
	
	# Build cell -> module map
	var module_cells: Dictionary = {}
	var core_cell: Vector2i = Vector2i.ZERO
	
	for m in modules:
		if m.module_index == 0:
			module_cells[core_cell] = m
		else:
			var cell: Vector2i = _world_to_grid(m.global_position)
			module_cells[cell] = m
	
	# BFS from core
	var visited: Dictionary = {}
	var queue: Array[Vector2i] = [core_cell]
	visited[core_cell] = true
	var offsets: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	
	while not queue.is_empty():
		var current: Vector2i = queue.pop_front()
		if module_cells.has(current):
			connected.append(module_cells[current])
		for offset in offsets:
			var neighbor: Vector2i = current + offset
			if module_cells.has(neighbor) and not visited.has(neighbor):
				visited[neighbor] = true
				queue.append(neighbor)
	
	return connected

# Destroy all modules not connected to the core
func destroy_disconnected_modules() -> void:
	var connected: Array[Node] = get_connected_modules()
	var to_destroy: Array[Node] = []
	
	for m in modules:
		if not connected.has(m):
			to_destroy.append(m)
	
	for m in to_destroy:
		if is_instance_valid(m) and m.has_method("destroy_disconnected"):
			m.destroy_disconnected()

func recalculate_stats() -> void:
	_recalculate_stats()

func _recalculate_stats() -> void:
	var total_health: float = 0.0
	var total_max: float = 0.0
	for m in modules:
		total_health += m.module_health
		total_max += m.max_module_health
	GameState.update_station_health(total_health, total_max)
