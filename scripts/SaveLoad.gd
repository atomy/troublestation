extends Node

const SAVE_DIR: String = "user://saves/"
const QUICKSAVE_PATH: String = "user://saves/quicksave.json"
const TEST_SAVE_PATH: String = "res://saves/test_station.json"

func _ready() -> void:
	_ensure_save_dir()

func _ensure_save_dir() -> void:
	var dir := DirAccess.open("user://")
	if dir and not dir.dir_exists("saves"):
		dir.make_dir("saves")

func save_game(path: String = QUICKSAVE_PATH) -> bool:
	var station := get_tree().get_first_node_in_group("space_station")
	if station == null:
		push_error("SaveLoad: No station found")
		return false
	
	var save_data: Dictionary = {
		"version": 1,
		"game_state": {
			"debris_count": GameState.debris_count,
			"points": GameState.points,
			"altitude": GameState.altitude,
			"oxygen_level": GameState.oxygen_level,
			"is_burning": GameState.is_burning,
		},
		"station": {
			"oxygen_level": station.oxygen_level,
			"gravity_pull": station.gravity_pull,
			"altitude": station.altitude,
			"leak_bonus": station._leak_bonus,
		},
		"modules": []
	}
	
	for m in station.modules:
		var cell: Vector2i = station.world_to_grid(m.global_position)
		var module_data: Dictionary = {
			"cell_x": cell.x,
			"cell_y": cell.y,
			"type": m.module_type as int,
			"health": m.module_health,
			"max_health": m.max_module_health,
			"is_core": m.module_index == 0,
		}
		save_data["modules"].append(module_data)
	
	var json := JSON.stringify(save_data, "\t")
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("SaveLoad: Cannot write to " + path)
		return false
	file.store_string(json)
	file.close()
	print("SaveLoad: Game saved to " + path)
	return true

func load_game(path: String = QUICKSAVE_PATH) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("SaveLoad: Cannot read " + path)
		return false
	
	var json_text := file.get_as_text()
	file.close()
	
	var json := JSON.new()
	var parse_result := json.parse(json_text)
	if parse_result != OK:
		push_error("SaveLoad: JSON parse error: " + json.get_error_message())
		return false
	
	var save_data: Dictionary = json.data
	if not _validate_save_data(save_data):
		push_error("SaveLoad: Invalid save data structure")
		return false
	
	var station := get_tree().get_first_node_in_group("space_station")
	if station == null:
		push_error("SaveLoad: No station found")
		return false
	
	# Reset game state (but don't reload scene)
	GameState.reset()
	
	# Apply game state from save
	var gs: Dictionary = save_data["game_state"]
	GameState.debris_count = int(gs.get("debris_count", 0))
	GameState.points = int(gs.get("points", 0))
	GameState.altitude = float(gs.get("altitude", 150.0))
	GameState.oxygen_level = float(gs.get("oxygen_level", 100.0))
	GameState.is_burning = gs.get("is_burning", false)
	
	# Apply station state
	var ss: Dictionary = save_data["station"]
	station.oxygen_level = float(ss.get("oxygen_level", 100.0))
	station.gravity_pull = float(ss.get("gravity_pull", 0.5))
	station.altitude = float(ss.get("altitude", 150.0))
	station._leak_bonus = float(ss.get("leak_bonus", 0.0))
	
	# Clear existing non-core modules
	var modules_to_remove: Array[Node] = []
	for m in station.modules:
		if m.module_index != 0:
			modules_to_remove.append(m)
	for m in modules_to_remove:
		station.modules.erase(m)
		m.queue_free()
	
	# Find core module
	var core: Node = null
	for m in station.modules:
		if m.module_index == 0:
			core = m
			break
	
	# Spawn modules from save
	var module_scene: PackedScene = load("res://scenes/station/StationModule.tscn")
	var next_index: int = 1
	
	for module_data in save_data["modules"]:
		var is_core: bool = module_data.get("is_core", false)
		if is_core:
			# Update core health
			if core != null:
				core.module_health = float(module_data.get("health", 20.0))
				core.max_module_health = float(module_data.get("max_health", 20.0))
				core._update_health_bar()
			continue
		
		var cell_x: int = int(module_data.get("cell_x", 0))
		var cell_y: int = int(module_data.get("cell_y", 0))
		var module_type: int = int(module_data.get("type", 0))
		var health: float = float(module_data.get("health", 10.0))
		var max_health: float = float(module_data.get("max_health", 10.0))
		
		var module: Area2D = module_scene.instantiate()
		module.module_index = next_index
		module.module_type = module_type as StationModule.Type
		module.position = Vector2(cell_x * 64, cell_y * 64)
		station.module_container.add_child(module)
		station.modules.append(module)
		
		# Set health after adding to tree (deferred so _ready has run)
		module.set_deferred("module_health", health)
		module.set_deferred("max_module_health", max_health)
		module.call_deferred("_update_health_bar")
		
		next_index += 1
	
	station._recalculate_stats()
	
	# Emit signals to update HUD
	GameState.debris_changed.emit(GameState.debris_count)
	GameState.points_changed.emit(GameState.points)
	GameState.altitude_changed.emit(GameState.altitude, 0.0, station.gravity_pull)
	GameState.burn_zone_changed.emit(GameState.is_burning)
	
	print("SaveLoad: Game loaded from save")
	return true

func _validate_save_data(data: Dictionary) -> bool:
	return data.has("version") and data.has("game_state") and data.has("station") and data.has("modules")

func load_test_station() -> bool:
	return load_game(TEST_SAVE_PATH)

func quicksave() -> bool:
	return save_game(QUICKSAVE_PATH)

func quickload() -> bool:
	return load_game(QUICKSAVE_PATH)
