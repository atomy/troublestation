extends CanvasLayer

const MAX_LOG_LINES: int = 50
const PROMPT: String = "> "

@onready var panel: PanelContainer = %ConsolePanel
@onready var log_label: RichTextLabel = %LogLabel
@onready var input_field: LineEdit = %InputField

var _is_open: bool = false

# Registry of commands: name -> Callable(args: Array[String]) -> String
var _commands: Dictionary = {}

func _ready() -> void:
	panel.visible = false
	_register_commands()
	input_field.text_submitted.connect(_on_command_submitted)
	input_field.gui_input.connect(_on_input_field_gui_input)
	# Godot 4.4+ defaults to releasing focus on Enter; keep it instead
	input_field.keep_editing_on_text_submit = true

func _register_commands() -> void:
	_commands["help"] = _cmd_help
	_commands["kill"] = _cmd_kill
	_commands["kill_core"] = _cmd_kill_core
	_commands["god"] = _cmd_god
	_commands["debris"] = _cmd_debris
	_commands["oxygen"] = _cmd_oxygen
	_commands["material"] = _cmd_material
	_commands["altitude"] = _cmd_altitude
	_commands["burn"] = _cmd_burn

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F1:
			get_viewport().set_input_as_handled()
			_toggle()

func _input(event: InputEvent) -> void:
	# While the console is open, block non-text keys from reaching the game
	# (movement, actions, etc.) but let the LineEdit receive character input normally.
	if not _is_open:
		return
	if event is InputEventKey and event.pressed:
		# Let the LineEdit handle printable characters and editing keys itself.
		# Only swallow keys that would otherwise trigger game actions.
		var keycode: int = event.keycode
		# Always let F1 through so _unhandled_key_input can toggle the console closed
		if keycode == KEY_F1:
			return
		var is_text_key: bool = (
			event.unicode >= 32  # printable character
			or keycode == KEY_BACKSPACE
			or keycode == KEY_DELETE
			or keycode == KEY_LEFT
			or keycode == KEY_RIGHT
			or keycode == KEY_HOME
			or keycode == KEY_END
			or keycode == KEY_ENTER
			or keycode == KEY_KP_ENTER
			or keycode == KEY_TAB
			or keycode == KEY_SHIFT
			or keycode == KEY_CTRL
			or keycode == KEY_ALT
		)
		if not is_text_key:
			get_viewport().set_input_as_handled()

func _toggle() -> void:
	_is_open = not _is_open
	panel.visible = _is_open
	if _is_open:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		input_field.grab_focus()
		input_field.clear()
	else:
		input_field.release_focus()

func _on_command_submitted(raw: String) -> void:
	input_field.clear()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var trimmed := raw.strip_edges()
	if trimmed.is_empty():
		return

	_log_line(PROMPT + trimmed, Color(0.7, 0.9, 1.0))

	var parts := trimmed.split(" ", false)
	var cmd_name := parts[0].to_lower()
	var args := parts.slice(1)

	if _commands.has(cmd_name):
		var result: String = _commands[cmd_name].call(args)
		if not result.is_empty():
			_log_line(result, Color(0.85, 0.85, 0.85))
	else:
		_log_line("Unknown command: '%s'  (type 'help' for a list)" % cmd_name, Color(1.0, 0.5, 0.4))

func _on_input_field_gui_input(event: InputEvent) -> void:
	if not event is InputEventKey:
		return
	if not event.pressed:
		return
	if (event as InputEventKey).keycode != KEY_TAB:
		return
	get_viewport().set_input_as_handled()
	_autocomplete()

func _autocomplete() -> void:
	var prefix := input_field.text.to_lower()
	if prefix.is_empty():
		return
	var matches: Array[String] = []
	for cmd in _commands.keys():
		if cmd.begins_with(prefix):
			matches.append(cmd)
	matches.sort()
	if matches.size() == 0:
		return
	if matches.size() == 1:
		input_field.text = matches[0]
		input_field.set_caret_column(input_field.text.length())
	else:
		# Fill to longest common prefix
		var common := matches[0]
		for m in matches:
			var i := 0
			while i < common.length() and i < m.length() and common[i] == m[i]:
				i += 1
			common = common.left(i)
		input_field.text = common
		input_field.set_caret_column(common.length())
		_log_line("  ".join(matches), Color(0.6, 0.85, 0.6))

func _log_line(text: String, color: Color = Color.WHITE) -> void:
	var hex := "#%s" % color.to_html(false)
	log_label.append_text("[color=%s]%s[/color]\n" % [hex, text])
	# Trim old lines
	while log_label.get_line_count() > MAX_LOG_LINES:
		log_label.remove_paragraph(0)
	log_label.scroll_to_line(log_label.get_line_count())

# ---------------------------------------------------------------------------
# Commands
# ---------------------------------------------------------------------------

func _cmd_help(_args: Array) -> String:
	return (
		"[b]Available commands:[/b]\n" +
		"  kill            — set hull integrity to 0\n" +
		"  kill_core       — destroy the core module\n" +
		"  god             — set hull integrity to max\n" +
		"  debris [n]      — add n materials (default 100)\n" +
		"  material <x>    — set material storage to exactly x\n" +
		"  oxygen [0-100]  — set oxygen level\n" +
		"  altitude [km]   — set altitude (default 100, burn zone <100)\n" +
		"  burn            — shortcut: set altitude to 50km (deep burn zone)\n" +
		"  help            — show this list"
	)

func _cmd_kill_core(_args: Array) -> String:
	if GameState.is_game_over:
		return "Already dead."
	var station := get_tree().get_first_node_in_group("space_station")
	if station == null:
		return "No station found."
	for m in station.modules:
		if m.module_index == 0:
			m.take_damage(m.max_module_health)
			return "Core destroyed."
	return "Core module not found."

func _cmd_kill(_args: Array) -> String:
	if GameState.is_game_over:
		return "Already dead."
	GameState.update_station_health(0.0, GameState.station_max_health)
	return "Hull integrity set to 0."

func _cmd_god(_args: Array) -> String:
	if GameState.is_game_over:
		return "Can't use god mode — game is over. Restart first."
	GameState.update_station_health(GameState.station_max_health, GameState.station_max_health)
	return "Hull restored to %.0f." % GameState.station_max_health

func _cmd_debris(args: Array) -> String:
	if GameState.is_game_over:
		return "Game is over."
	var amount := 100
	if args.size() > 0 and args[0].is_valid_int():
		amount = args[0].to_int()
	GameState.add_debris(amount)
	return "Added %d materials. Total: %d." % [amount, GameState.debris_count]

func _cmd_material(args: Array) -> String:
	if GameState.is_game_over:
		return "Game is over."
	if args.size() == 0:
		return "Usage: material <x>"
	if not args[0].is_valid_int():
		return "Invalid value. Usage: material <x>"
	var amount := maxi(args[0].to_int(), 0)
	GameState.debris_count = amount
	return "Material storage set to %d." % amount

func _cmd_oxygen(args: Array) -> String:
	if GameState.is_game_over:
		return "Game is over."
	if args.size() == 0:
		return "Usage: oxygen <0-100>"
	if not args[0].is_valid_float():
		return "Invalid value. Usage: oxygen <0-100>"
	var level := clampf(args[0].to_float(), 0.0, 100.0)
	GameState.update_oxygen(level)
	return "Oxygen set to %.1f%%." % level

func _cmd_altitude(args: Array) -> String:
	if GameState.is_game_over:
		return "Game is over."
	var station := get_tree().get_first_node_in_group("space_station")
	if station == null:
		return "No station found."
	var alt := 100.0
	if args.size() > 0 and args[0].is_valid_float():
		alt = maxf(args[0].to_float(), 0.0)
	station.altitude = alt
	var status := "BURNING" if alt < 100.0 else "safe"
	return "Altitude set to %.0f km (%s)." % [alt, status]

func _cmd_burn(_args: Array) -> String:
	if GameState.is_game_over:
		return "Game is over."
	var station := get_tree().get_first_node_in_group("space_station")
	if station == null:
		return "No station found."
	station.altitude = 50.0
	return "Altitude set to 50 km — DEEP BURN ZONE!"
