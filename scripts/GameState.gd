extends Node

signal debris_changed(new_count: int)
signal station_health_changed(new_health: float, max_health: float)
signal oxygen_changed(new_oxygen: float, drain: float, gen: float, leak: float)
signal game_over(reason: String)
signal points_changed(new_points: int)
signal module_destroyed(module_type: int)
signal module_disconnected(module_type: int)
signal module_hit(module_type: int, is_core: bool)
signal altitude_changed(altitude: float, net_thrust: float, gravity_pull: float)
signal burn_zone_changed(is_burning: bool)
signal module_selected(module: Node)

var debris_count: int = 0:
	set(value):
		debris_count = value
		emit_signal("debris_changed", debris_count)

var points: int = 0:
	set(value):
		points = value
		emit_signal("points_changed", points)

var station_health: float = 0.0
var station_max_health: float = 0.0
var oxygen_level: float = 100.0
var altitude: float = 150.0
var is_burning: bool = false
var is_game_over: bool = false
var is_placing: bool = false
var selected_module: Node = null
var survival_time: float = 0.0

# Cheat flags
var cheat_invulnerable: bool = false
var cheat_oxygen_freeze: bool = false

func update_station_health(current: float, maximum: float) -> void:
	station_health = current
	station_max_health = maximum
	emit_signal("station_health_changed", station_health, station_max_health)
	if station_health <= 0.0 and not is_game_over:
		trigger_game_over("Hull integrity failure")

func update_oxygen(level: float, drain: float = 0.0, gen: float = 0.0, leak: float = 0.0) -> void:
	oxygen_level = level
	emit_signal("oxygen_changed", oxygen_level, drain, gen, leak)
	if oxygen_level <= 0.0 and not is_game_over:
		trigger_game_over("Oxygen depleted")

func update_altitude(alt: float, net_thrust: float, gravity_pull: float) -> void:
	altitude = alt
	emit_signal("altitude_changed", altitude, net_thrust, gravity_pull)
	if altitude <= 0.0 and not is_game_over:
		trigger_game_over("Crashed into planet")

func set_burning(burning: bool) -> void:
	if is_burning != burning:
		is_burning = burning
		emit_signal("burn_zone_changed", is_burning)

func select_module(module: Node) -> void:
	if selected_module == module:
		return
	selected_module = module
	emit_signal("module_selected", selected_module)

func deselect_module() -> void:
	if selected_module == null:
		return
	selected_module = null
	emit_signal("module_selected", null)

func trigger_game_over(reason: String) -> void:
	is_game_over = true
	get_tree().paused = true
	emit_signal("game_over", reason)

func add_debris(amount: int = 1) -> void:
	if is_game_over:
		return
	debris_count += amount

func spend_debris(amount: int) -> bool:
	if is_game_over:
		return false
	if debris_count >= amount:
		debris_count -= amount
		return true
	return false

func add_points(amount: int) -> void:
	if is_game_over:
		return
	points += amount

func reset() -> void:
	is_game_over = false
	is_placing = false
	debris_count = 0
	points = 0
	station_health = 100.0
	station_max_health = 100.0
	oxygen_level = 100.0
	altitude = 150.0
	is_burning = false
	survival_time = 0.0
	cheat_invulnerable = false
	cheat_oxygen_freeze = false
	deselect_module()
	get_tree().paused = false

func _process(delta: float) -> void:
	if not is_game_over:
		survival_time += delta
