extends CanvasLayer

signal restart_requested

@onready var health_bar: ProgressBar = %HealthBar
@onready var oxygen_bar: ProgressBar = %OxygenBar
@onready var oxygen_drain_label: Label = %OxygenDrainLabel
@onready var oxygen_gen_label: Label = %OxygenGenLabel
@onready var leak_drain_label: Label = %LeakDrainLabel
@onready var debris_label: Label = %DebrisLabel
@onready var points_label: Label = %PointsLabel
@onready var game_over_screen: Control = %GameOverScreen
@onready var top_bar: HBoxContainer = %TopBar
@onready var bottom_bar: HBoxContainer = %BottomBar
@onready var cancel_button: Button = %CancelPlacementButton
@onready var status_label: Label = %StatusLabel
@onready var game_log_text: RichTextLabel = %GameLogText
@onready var game_log_panel: VBoxContainer = %GameLogPanel

# Kept as a hidden sentinel so game-over hide logic has a node to reference.
@onready var bottom_panel: Control = %BottomPanel

const LOG_MAX_ENTRIES: int = 10
var _log_entries: Array[String] = []

var _station: Node = null
var _world: Node2D = null
var _placing: bool = false
var _pending_type: StationModule.Type = StationModule.Type.STANDARD

var _placement_overlay: Node2D = null
var _ghost: Polygon2D = null
var _hint_cells: Array[Polygon2D] = []

const MODULE_SIZE: int = 64
const GHOST_COLOR_VALID: Color = Color(0.3, 1.0, 0.5, 0.45)
const GHOST_COLOR_INVALID: Color = Color(1.0, 0.25, 0.25, 0.45)
const HINT_COLOR: Color = Color(0.4, 0.8, 1.0, 0.18)

func _ready() -> void:
	GameState.debris_changed.connect(_on_debris_changed)
	GameState.station_health_changed.connect(_on_health_changed)
	GameState.oxygen_changed.connect(_on_oxygen_changed)
	GameState.game_over.connect(_on_game_over)
	GameState.points_changed.connect(_on_points_changed)
	GameState.module_destroyed.connect(_on_module_destroyed)
	GameState.module_hit.connect(_on_module_hit)
	cancel_button.pressed.connect(_exit_placement_mode)
	cancel_button.visible = false
	status_label.visible = false
	game_over_screen.restart_requested.connect(_on_restart_requested)
	_wire_build_buttons()
	_refresh_debris_ui()
	points_label.text = "★  %d" % GameState.points
	_on_health_changed(GameState.station_health, GameState.station_max_health)

func _wire_build_buttons() -> void:
	for btn in _get_module_buttons():
		var t: StationModule.Type = btn.get_meta("module_type") as int
		btn.pressed.connect(_on_module_button_pressed.bind(t))

func set_station(station: Node, world: Node2D = null) -> void:
	_station = station
	_world = world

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
	_set_build_buttons_disabled(true)
	cancel_button.visible = true
	var cfg: Dictionary = StationModule.TYPE_CONFIG[_pending_type]
	status_label.text = "Placing %s (cost: %d)\nRight-click or Esc to cancel" % [cfg["name"], cfg["cost"]]
	status_label.visible = true
	_create_placement_overlay()

func _exit_placement_mode() -> void:
	_placing = false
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

	var valid_cells: Array[Vector2i] = _station.get_valid_placement_cells()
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
	if not _placing or not is_instance_valid(_ghost):
		return

	var snapped_cell: Vector2i = _station.world_to_grid(_get_world_mouse())
	_ghost.position = _station.grid_to_world(snapped_cell)
	_ghost.color = GHOST_COLOR_VALID if _station.is_valid_placement(snapped_cell) else GHOST_COLOR_INVALID

func _unhandled_input(event: InputEvent) -> void:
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
					_flash_status("Can't place there!")
			get_viewport().set_input_as_handled()

func _flash_status(text: String) -> void:
	status_label.text = text
	status_label.visible = true
	await get_tree().create_timer(2.0).timeout
	if not _placing:
		status_label.visible = false

func _on_points_changed(new_points: int) -> void:
	points_label.text = "★  %d" % new_points

func _on_game_over(reason: String) -> void:
	if _placing:
		_exit_placement_mode()
	top_bar.visible = false
	bottom_bar.visible = false
	get_node("BottomBarBackground").visible = false
	game_log_panel.visible = false
	game_over_screen.show_game_over(reason, GameState.points)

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
