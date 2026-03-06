extends Node2D

const CHEAT_KILL_CORE: String = "kill_core"

@onready var world: Node2D = $World
@onready var hud: CanvasLayer = $HUD

var _cheat_buffer: String = ""

func _ready() -> void:
	hud.set_station(world.get_station(), world)
	hud.restart_requested.connect(_on_restart_requested)

func _input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return
	if not event.pressed:
		return
	var key_event: InputEventKey = event as InputEventKey
	if key_event.keycode == KEY_F4:
		GameState.add_debris(100)
		return
	if key_event.keycode == KEY_F5:
		SaveLoad.load_test_station()
		return
	if key_event.keycode == KEY_F6:
		SaveLoad.quicksave()
		return
	if key_event.keycode == KEY_F7:
		SaveLoad.quickload()
		return
	if get_viewport().gui_get_focus_owner() != null:
		return
	if key_event.unicode == 0:
		return
	var ch: String = char(key_event.unicode).to_lower()
	_cheat_buffer += ch
	if _cheat_buffer.length() > CHEAT_KILL_CORE.length():
		_cheat_buffer = _cheat_buffer.right(CHEAT_KILL_CORE.length())
	if _cheat_buffer == CHEAT_KILL_CORE:
		_cheat_buffer = ""
		_cheat_execute_kill_core()

func _cheat_execute_kill_core() -> void:
	var station: Node2D = world.get_station()
	if station == null:
		return
	for m in station.modules:
		if m.module_index == 0:
			m.take_damage(m.max_module_health)
			return

func _on_restart_requested() -> void:
	GameState.reset()
	get_tree().reload_current_scene()
