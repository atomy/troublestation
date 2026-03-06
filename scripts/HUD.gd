extends CanvasLayer

signal restart_requested

@onready var health_bar: ProgressBar = %HealthBar
@onready var oxygen_bar: ProgressBar = %OxygenBar
@onready var oxygen_drain_label: Label = %OxygenDrainLabel
@onready var oxygen_gen_label: Label = %OxygenGenLabel
@onready var leak_drain_label: Label = %LeakDrainLabel
@onready var debris_label: Label = %DebrisLabel
@onready var points_label: Label = %PointsLabel
@onready var points_rate_label: Label = %PointsRateLabel
@onready var game_over_screen: Control = %GameOverScreen
@onready var top_bar: HBoxContainer = %TopBar
@onready var bottom_bar: HBoxContainer = %BottomBar
@onready var cancel_button: Button = %CancelPlacementButton
@onready var status_label: Label = %StatusLabel
@onready var game_log_text: RichTextLabel = %GameLogText
@onready var game_log_panel: VBoxContainer = %GameLogPanel
@onready var altitude_value: Label = %AltitudeValue
@onready var altitude_thrust_label: Label = %AltitudeThrustLabel

# Kept as a hidden sentinel so game-over hide logic has a node to reference.
@onready var bottom_panel: Control = %BottomPanel

# Module info panel nodes
@onready var module_info_panel: PanelContainer = %ModuleInfoPanel
@onready var type_icon: ColorRect = %TypeIcon
@onready var type_icon_label: Label = %TypeIconLabel
@onready var type_name_label: Label = %TypeNameLabel
@onready var description_label: Label = %DescriptionLabel
@onready var module_health_bar: ProgressBar = %ModuleHealthBar
@onready var repair_button: Button = %RepairButton
@onready var recycle_button: Button = %RecycleButton

# Cheat menu nodes
@onready var cheat_menu_panel: PanelContainer = %CheatMenuPanel
@onready var invulnerable_btn: Button = %InvulnerableBtn
@onready var oxygen_freeze_btn: Button = %OxygenFreezeBtn
@onready var spawn_debris_btn: Button = %SpawnDebrisBtn
@onready var altitude_down_btn: Button = %AltitudeDownBtn
@onready var altitude_up_btn: Button = %AltitudeUpBtn
@onready var altitude_down_100_btn: Button = %AltitudeDown100Btn
@onready var altitude_up_100_btn: Button = %AltitudeUp100Btn
@onready var altitude_down_10_btn: Button = %AltitudeDown10Btn
@onready var altitude_up_10_btn: Button = %AltitudeUp10Btn
@onready var gravity_accel_down_btn: Button = %GravityAccelDownBtn
@onready var gravity_accel_up_btn: Button = %GravityAccelUpBtn
@onready var kill_core_btn: Button = %KillCoreBtn
@onready var spawn_rate_label: Label = %SpawnRateLabel
@onready var spawn_rate_down_btn: Button = %SpawnRateDownBtn
@onready var spawn_rate_up_btn: Button = %SpawnRateUpBtn

const LOG_MAX_ENTRIES: int = 10
var _log_entries: Array[String] = []

var _station: Node = null
var _world: Node2D = null
var _debris_spawner: Node = null
var _placing: bool = false
var _pending_type: StationModule.Type = StationModule.Type.STANDARD
var _selected_module: Node = null

var _placement_overlay: Node2D = null
var _ghost: Polygon2D = null
var _hint_cells: Array[Polygon2D] = []

const MODULE_SIZE: int = 64
const GHOST_COLOR_VALID: Color = Color(0.3, 1.0, 0.5, 0.45)
const GHOST_COLOR_INVALID: Color = Color(1.0, 0.25, 0.25, 0.45)
const HINT_COLOR: Color = Color(0.4, 0.8, 1.0, 0.18)

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	GameState.debris_changed.connect(_on_debris_changed)
	GameState.station_health_changed.connect(_on_health_changed)
	GameState.oxygen_changed.connect(_on_oxygen_changed)
	GameState.game_over.connect(_on_game_over)
	GameState.points_changed.connect(_on_points_changed)
	GameState.module_destroyed.connect(_on_module_destroyed)
	GameState.module_disconnected.connect(_on_module_disconnected)
	GameState.module_hit.connect(_on_module_hit)
	GameState.altitude_changed.connect(_on_altitude_changed)
	GameState.burn_zone_changed.connect(_on_burn_zone_changed)
	GameState.module_selected.connect(_on_module_selected)
	cancel_button.pressed.connect(_exit_placement_mode)
	cancel_button.visible = false
	status_label.visible = false
	game_over_screen.restart_requested.connect(_on_restart_requested)
	repair_button.pressed.connect(_on_repair_pressed)
	recycle_button.pressed.connect(_on_recycle_pressed)
	module_info_panel.visible = false
	_wire_build_buttons()
	_wire_cheat_buttons()
	_refresh_debris_ui()
	points_label.text = "★  %d" % GameState.points
	_on_health_changed(GameState.station_health, GameState.station_max_health)
	_on_altitude_changed(GameState.altitude, 0.0, 0.5)

func _wire_build_buttons() -> void:
	for btn in _get_module_buttons():
		var t: StationModule.Type = btn.get_meta("module_type") as int
		btn.pressed.connect(_on_module_button_pressed.bind(t))

func set_station(station: Node, world: Node2D = null) -> void:
	_station = station
	_world = world
	if _world != null and _world.has_method("get_debris_spawner"):
		_debris_spawner = _world.get_debris_spawner()
		_update_spawn_rate_label()

func _on_debris_changed(count: int) -> void:
	debris_label.text = "⬡  %d" % count
	_refresh_build_buttons()

func _on_health_changed(current: float, maximum: float) -> void:
	health_bar.max_value = maximum
	health_bar.value = current
	health_bar.get_node("Label").text = "Hull: %.0f / %.0f" % [current, maximum]

func _on_oxygen_changed(level: float, drain: float, gen: float, leak: float) -> void:
	oxygen_bar.value = level
	oxygen_bar.get_node("Label").text = "O₂: %.1f%%" % level
	oxygen_drain_label.text = "▼ %.2f%%/s" % drain
	oxygen_gen_label.text = "▲ %.2f%%/s" % gen
	leak_drain_label.visible = leak > 0.0
	if leak > 0.0:
		leak_drain_label.text = "⚠ Leak: -%.2f%%/s" % leak

func _on_module_button_pressed(type: StationModule.Type) -> void:
	if _station == null or _placing:
		return
	_pending_type = type
	_enter_placement_mode()

func _enter_placement_mode() -> void:
	_placing = true
	GameState.is_placing = true
	GameState.deselect_module()
	_set_build_buttons_disabled(true)
	cancel_button.visible = true
	var cfg: Dictionary = StationModule.TYPE_CONFIG[_pending_type]
	status_label.text = "Placing %s (cost: %d)\nRight-click or Esc to cancel" % [cfg["name"], cfg["cost"]]
	status_label.visible = true
	_create_placement_overlay()

func _exit_placement_mode() -> void:
	_placing = false
	GameState.is_placing = false
	cancel_button.visible = false
	status_label.visible = false
	_destroy_placement_overlay()
	_refresh_debris_ui()

func _set_build_buttons_disabled(value: bool) -> void:
	for btn in _get_module_buttons():
		btn.disabled = value

func _create_placement_overlay() -> void:
	_placement_overlay = Node2D.new()
	_placement_overlay.z_index = 10
	var overlay_parent: Node = _world if _world != null else _station.get_parent()
	if overlay_parent == null:
		push_error("HUD: cannot create placement overlay — no valid parent node found")
		return
	overlay_parent.add_child(_placement_overlay)

	_ghost = Polygon2D.new()
	var half: float = MODULE_SIZE / 2.0 - 6.0
	_ghost.polygon = PackedVector2Array([
		Vector2(-half, -half), Vector2(half, -half),
		Vector2(half, half), Vector2(-half, half)
	])
	_ghost.color = GHOST_COLOR_VALID
	_placement_overlay.add_child(_ghost)

	_rebuild_hint_cells()

func _rebuild_hint_cells() -> void:
	for h in _hint_cells:
		if is_instance_valid(h):
			h.queue_free()
	_hint_cells.clear()

	if _station == null or not is_instance_valid(_placement_overlay):
		return

	var valid_cells: Array[Vector2i] = _station.get_valid_placement_cells(_pending_type)
	var half: float = MODULE_SIZE / 2.0 - 6.0
	for cell in valid_cells:
		var hint := Polygon2D.new()
		hint.polygon = PackedVector2Array([
			Vector2(-half, -half), Vector2(half, -half),
			Vector2(half, half), Vector2(-half, half)
		])
		hint.color = HINT_COLOR
		hint.position = _station.grid_to_world(cell)
		_placement_overlay.add_child(hint)
		_hint_cells.append(hint)

func _destroy_placement_overlay() -> void:
	if is_instance_valid(_placement_overlay):
		_placement_overlay.queue_free()
	_placement_overlay = null
	_ghost = null
	_hint_cells.clear()

func _get_world_mouse() -> Vector2:
	if _world != null:
		return _world.get_global_mouse_position()
	return get_viewport().get_mouse_position()

func _process(_delta: float) -> void:
	if _placing and is_instance_valid(_ghost):
		var snapped_cell: Vector2i = _station.world_to_grid(_get_world_mouse())
		_ghost.position = _station.grid_to_world(snapped_cell)
		_ghost.color = GHOST_COLOR_VALID if _station.is_valid_placement(snapped_cell, _pending_type) else GHOST_COLOR_INVALID
	
	_update_module_info_panel()

func _input(event: InputEvent) -> void:
	if not _placing:
		return
	
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_exit_placement_mode()
		get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_exit_placement_mode()
			get_viewport().set_input_as_handled()
			return

		if event.button_index == MOUSE_BUTTON_LEFT:
			var cell: Vector2i = _station.world_to_grid(_get_world_mouse())
			if _station.build_module_at(cell, _pending_type):
				var cfg: Dictionary = StationModule.TYPE_CONFIG[_pending_type]
				_add_log_entry("[color=#7ecba1]Built[/color] [b]%s[/b] module" % cfg["name"])
				_exit_placement_mode()
			else:
				var cost: int = _station.get_module_cost(_pending_type)
				if GameState.debris_count < cost:
					_flash_status("Need %d debris!" % cost)
				else:
					var error: String = _station.get_placement_error(cell, _pending_type)
					if error == "Thruster exhaust blocked":
						_flash_status("Can't place: module below blocks exhaust!")
					elif error == "Would block thruster above":
						_flash_status("Can't place: would block thruster above!")
					else:
						_flash_status("Can't place there!")
			get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent) -> void:
	if _placing:
		return
	
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		GameState.deselect_module()

func _flash_status(text: String) -> void:
	status_label.text = text
	status_label.visible = true
	await get_tree().create_timer(2.0).timeout
	if not _placing:
		status_label.visible = false

func _on_points_changed(new_points: int) -> void:
	points_label.text = "★  %d" % new_points

func _on_altitude_changed(altitude: float, net_thrust: float, _gravity_pull: float) -> void:
	altitude_value.text = "%.0f km" % altitude
	if net_thrust >= 0:
		altitude_thrust_label.text = "▲ +%.2f km/s" % net_thrust
		altitude_thrust_label.add_theme_color_override("font_color", Color(0.3, 1.0, 0.5, 1.0))
	else:
		altitude_thrust_label.text = "▼ %.2f km/s" % net_thrust
		altitude_thrust_label.add_theme_color_override("font_color", Color(1.0, 0.5, 0.3, 1.0))

func _on_burn_zone_changed(is_burning: bool) -> void:
	if is_burning:
		_add_log_entry("[color=#ff6633]Warning:[/color] Entering burn zone!")
	else:
		_add_log_entry("[color=#7ecba1]Clear:[/color] Left burn zone")

func _on_module_selected(module: Node) -> void:
	_selected_module = module
	if module == null:
		module_info_panel.visible = false
		return
	
	var cfg: Dictionary = StationModule.TYPE_CONFIG[module.module_type]
	type_icon.color = cfg["color"]
	type_icon_label.text = cfg["label"] if module.module_index != 0 else "CORE"
	type_name_label.text = cfg["name"] if module.module_index != 0 else "Core Module"
	description_label.text = cfg["description"]
	
	var is_core: bool = module.module_index == 0
	recycle_button.visible = not is_core
	
	_update_module_info_panel()
	module_info_panel.visible = true

func _update_module_info_panel() -> void:
	if _selected_module == null or not is_instance_valid(_selected_module):
		if _selected_module != null:
			_selected_module = null
			module_info_panel.visible = false
			GameState.deselect_module()
		return
	
	var module: Node = _selected_module
	module_health_bar.max_value = module.max_module_health
	module_health_bar.value = module.module_health
	module_health_bar.get_node("HealthLabel").text = "HP: %.0f / %.0f" % [module.module_health, module.max_module_health]
	
	var repair_cost: int = _get_repair_cost(module)
	var is_full_health: bool = module.module_health >= module.max_module_health
	var is_repairing: bool = module.is_repairing
	
	if is_repairing:
		repair_button.text = "⟳ Repairing..."
		repair_button.disabled = true
	else:
		repair_button.text = "Repair  ⬡ %d" % repair_cost
		repair_button.disabled = is_full_health or GameState.debris_count < repair_cost
	
	var cfg: Dictionary = StationModule.TYPE_CONFIG[module.module_type]
	var recycle_refund: int = int(floor(cfg["cost"] * 0.5))
	
	# Check if recycling would disconnect other modules
	var would_disconnect: bool = false
	if _station != null and _station.has_method("would_disconnect_modules"):
		would_disconnect = _station.would_disconnect_modules(module)
	
	if would_disconnect:
		recycle_button.text = "Recycle (would disconnect)"
		recycle_button.disabled = true
	else:
		recycle_button.text = "Recycle  (+⬡ %d)" % recycle_refund
		recycle_button.disabled = false

func _get_repair_cost(module: Node) -> int:
	var cfg: Dictionary = StationModule.TYPE_CONFIG[module.module_type]
	var build_cost: float = cfg["cost"]
	var max_health: float = module.max_module_health
	var damage: float = max_health - module.module_health
	if damage <= 0.0:
		return 0
	var cost_per_hp: float = build_cost / max_health
	return int(ceil(damage * cost_per_hp))

func _on_repair_pressed() -> void:
	if _selected_module == null or not is_instance_valid(_selected_module):
		return
	if _selected_module.is_repairing:
		return
	
	var repair_cost: int = _get_repair_cost(_selected_module)
	if repair_cost <= 0 or not GameState.spend_debris(repair_cost):
		return
	
	_selected_module.start_repair_over_time()
	
	var cfg: Dictionary = StationModule.TYPE_CONFIG[_selected_module.module_type]
	_add_log_entry("[color=#66ddaa]Repairing[/color] [b]%s[/b] module..." % cfg["name"])

func _on_recycle_pressed() -> void:
	if _selected_module == null or not is_instance_valid(_selected_module):
		return
	if _selected_module.module_index == 0:
		return
	if _station == null or not _station.has_method("recycle_module"):
		return
	
	var cfg: Dictionary = StationModule.TYPE_CONFIG[_selected_module.module_type]
	if _station.recycle_module(_selected_module):
		_add_log_entry("[color=#e0a050]Recycled[/color] [b]%s[/b] module" % cfg["name"])
		GameState.deselect_module()

func _on_game_over(reason: String) -> void:
	if _placing:
		_exit_placement_mode()
	GameState.deselect_module()
	top_bar.visible = false
	bottom_bar.visible = false
	get_node("BottomBarBackground").visible = false
	game_log_panel.visible = false
	module_info_panel.visible = false
	cheat_menu_panel.visible = false
	game_over_screen.show_game_over(reason, GameState.points, GameState.survival_time)

func _on_restart_requested() -> void:
	emit_signal("restart_requested")

func _add_log_entry(text: String) -> void:
	var time_sec: int = int(Time.get_ticks_msec() / 1000.0)
	var minutes: int = time_sec / 60
	var seconds: int = time_sec % 60
	var entry: String = "[color=#6a8caf][%02d:%02d][/color] %s" % [minutes, seconds, text]
	_log_entries.push_front(entry)
	if _log_entries.size() > LOG_MAX_ENTRIES:
		_log_entries.pop_back()
	game_log_text.text = "\n".join(_log_entries)

func _on_module_destroyed(type: int) -> void:
	var cfg: Dictionary = StationModule.TYPE_CONFIG[type as StationModule.Type]
	_add_log_entry("[color=#e07070]Lost[/color] [b]%s[/b] module" % cfg["name"])

func _on_module_disconnected(type: int) -> void:
	var cfg: Dictionary = StationModule.TYPE_CONFIG[type as StationModule.Type]
	_add_log_entry("[color=#cc88ff]Disconnected[/color] [b]%s[/b] module drifted away" % cfg["name"])

func _on_module_hit(type: int, is_core: bool) -> void:
	if is_core:
		_add_log_entry("[color=#ff9966]⚠ Core[/color] taking damage!")
	else:
		var cfg: Dictionary = StationModule.TYPE_CONFIG[type as StationModule.Type]
		_add_log_entry("[color=#e0a050]Hit![/color] [b]%s[/b] module struck by debris" % cfg["name"])

func _refresh_debris_ui() -> void:
	debris_label.text = "⬡  %d" % GameState.debris_count
	_refresh_build_buttons()

func _refresh_build_buttons() -> void:
	if _station == null or _placing:
		return
	for btn in _get_module_buttons():
		var t: StationModule.Type = btn.get_meta("module_type") as int
		var cost: int = _station.get_module_cost(t)
		var cfg: Dictionary = StationModule.TYPE_CONFIG[t]
		btn.text = "%s\n⬡ %d" % [cfg["name"], cost]
		btn.disabled = GameState.debris_count < cost

func _get_module_buttons() -> Array[Button]:
	var result: Array[Button] = []
	for child in bottom_bar.get_children():
		for grandchild in child.get_children():
			if grandchild is Button and grandchild.has_meta("module_type"):
				result.append(grandchild)
		if child is Button and child.has_meta("module_type"):
			result.append(child)
	return result

func _wire_cheat_buttons() -> void:
	invulnerable_btn.toggled.connect(_on_invulnerable_toggled)
	oxygen_freeze_btn.toggled.connect(_on_oxygen_freeze_toggled)
	spawn_debris_btn.pressed.connect(_on_spawn_debris_pressed)
	spawn_rate_down_btn.pressed.connect(_on_spawn_rate_down_pressed)
	spawn_rate_up_btn.pressed.connect(_on_spawn_rate_up_pressed)
	altitude_down_btn.pressed.connect(_on_altitude_down_pressed)
	altitude_up_btn.pressed.connect(_on_altitude_up_pressed)
	altitude_down_100_btn.pressed.connect(_on_altitude_down_100_pressed)
	altitude_up_100_btn.pressed.connect(_on_altitude_up_100_pressed)
	altitude_down_10_btn.pressed.connect(_on_altitude_down_10_pressed)
	altitude_up_10_btn.pressed.connect(_on_altitude_up_10_pressed)
	gravity_accel_down_btn.pressed.connect(_on_gravity_accel_down_pressed)
	gravity_accel_up_btn.pressed.connect(_on_gravity_accel_up_pressed)
	kill_core_btn.pressed.connect(_on_kill_core_pressed)

func _on_invulnerable_toggled(enabled: bool) -> void:
	GameState.cheat_invulnerable = enabled
	invulnerable_btn.text = "Invulnerable: %s" % ("ON" if enabled else "OFF")

func _on_oxygen_freeze_toggled(enabled: bool) -> void:
	GameState.cheat_oxygen_freeze = enabled
	oxygen_freeze_btn.text = "Oxygen Freeze: %s" % ("ON" if enabled else "OFF")

func _on_spawn_debris_pressed() -> void:
	if _debris_spawner != null and _debris_spawner.has_method("spawn_debris_manual"):
		_debris_spawner.spawn_debris_manual()

func _on_spawn_rate_down_pressed() -> void:
	if _debris_spawner != null and _debris_spawner.has_method("decrease_spawn_rate"):
		_debris_spawner.decrease_spawn_rate()
		_update_spawn_rate_label()

func _on_spawn_rate_up_pressed() -> void:
	if _debris_spawner != null and _debris_spawner.has_method("increase_spawn_rate"):
		_debris_spawner.increase_spawn_rate()
		_update_spawn_rate_label()

func _update_spawn_rate_label() -> void:
	if _debris_spawner != null and "spawn_rate" in _debris_spawner:
		spawn_rate_label.text = "Spawn: %.1f/s" % _debris_spawner.spawn_rate

func _on_altitude_down_pressed() -> void:
	if _station != null and "altitude" in _station:
		_station.altitude = maxf(_station.altitude - 50.0, 0.0)

func _on_altitude_up_pressed() -> void:
	if _station != null and "altitude" in _station:
		_station.altitude += 50.0

func _on_altitude_down_100_pressed() -> void:
	if _station != null and "altitude" in _station:
		_station.altitude = maxf(_station.altitude - 100.0, 0.0)

func _on_altitude_up_100_pressed() -> void:
	if _station != null and "altitude" in _station:
		_station.altitude += 100.0

func _on_altitude_down_10_pressed() -> void:
	if _station != null and "altitude" in _station:
		_station.altitude = maxf(_station.altitude - 10.0, 0.0)

func _on_altitude_up_10_pressed() -> void:
	if _station != null and "altitude" in _station:
		_station.altitude += 10.0

func _on_gravity_accel_down_pressed() -> void:
	if _station != null and "gravity_pull" in _station:
		_station.gravity_pull = maxf(_station.gravity_pull - 0.1, 0.0)

func _on_gravity_accel_up_pressed() -> void:
	if _station != null and "gravity_pull" in _station:
		_station.gravity_pull += 0.1

func _on_kill_core_pressed() -> void:
	GameState.trigger_game_over("Core destroyed")
