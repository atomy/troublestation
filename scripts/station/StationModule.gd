extends Area2D
class_name StationModule

enum Type { STANDARD, O2, PROCESSING, ARMORED, ENERGY, THRUSTER }

const MODULE_SIZE: int = 64

# Per-type config: cost, health, label, name, color, border, description
const TYPE_CONFIG: Dictionary = {
	Type.STANDARD:   { "cost": 5,  "health": 10.0, "label": "MOD",  "name": "Standard",   "color": Color(0.2, 0.45, 0.65, 1.0),  "border": Color(0.4, 0.75, 0.95, 1.0),  "description": "General-purpose hull segment. Adds 10 HP to station hull." },
	Type.O2:         { "cost": 5,  "health": 10.0, "label": "O₂",   "name": "O₂ Module",  "color": Color(0.1, 0.55, 0.55, 1.0),  "border": Color(0.3, 0.9,  0.9,  1.0),  "description": "Life-support module. Reduces O₂ drain by 0.30%/s." },
	Type.PROCESSING: { "cost": 8,  "health": 10.0, "label": "PRO",  "name": "Processing", "color": Color(0.55, 0.35, 0.1, 1.0),  "border": Color(1.0, 0.65, 0.2,  1.0),  "description": "Automated salvage processor. Generates +1 debris every 8s." },
	Type.ARMORED:    { "cost": 8,  "health": 30.0, "label": "ARM",  "name": "Armored",    "color": Color(0.35, 0.35, 0.35, 1.0), "border": Color(0.75, 0.2, 0.2,  1.0),  "description": "Reinforced plating with 30 HP. Absorbs heavy impacts." },
	Type.ENERGY:     { "cost": 6,  "health": 10.0, "label": "NRG",  "name": "Energy",     "color": Color(0.5, 0.45, 0.0, 1.0),   "border": Color(1.0, 0.9,  0.2,  1.0),  "description": "Power module. Reduces survival point interval by 0.5s." },
	Type.THRUSTER:   { "cost": 7,  "health": 10.0, "label": "THR",  "name": "Thruster",   "color": Color(0.6, 0.2, 0.1, 1.0),    "border": Color(1.0, 0.4, 0.15, 1.0),  "description": "Propulsion unit. Provides +0.8 km/s upward thrust." },
}

# Oxygen drain reduction contributed by each type (per module)
# Only O2 modules reduce oxygen drain
const OXYGEN_CONTRIBUTION: Dictionary = {
	Type.O2: 0.30,
}

# Thrust force per thruster module (km/s upward)
const THRUSTER_FORCE: float = 0.8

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
const HIT_LOG_COOLDOWN: float = 2.0
var _hit_log_timer: float = 0.0

# Burn state
var is_burning: bool = false
var _burn_edge_glow: ColorRect = null
var _burn_sparks: GPUParticles2D = null
var _burn_tween: Tween = null
var _original_visual_color: Color = Color.WHITE
var _current_depth_ratio: float = 0.0

# Preloaded shaders
static var _reentry_envelope_shader: Shader = null
static var _spark_texture: Texture2D = null

# Repair over time state
var is_repairing: bool = false
var _repair_target_health: float = 0.0
var _repair_particles: Array[Node2D] = []
var _repair_tween: Tween = null
var _repair_glow: Polygon2D = null
const REPAIR_RATE: float = 0.4  # HP per second

# Selection state
var _selection_highlight: Polygon2D = null

@onready var health_bar: ProgressBar = $HealthBar

func _ready() -> void:
	_apply_type()
	_update_health_bar()
	_create_selection_highlight()
	input_pickable = true
	input_event.connect(_on_input_event)
	GameState.module_selected.connect(_on_module_selected)

func _create_selection_highlight() -> void:
	_selection_highlight = Polygon2D.new()
	var half: float = 30.0
	var thickness: float = 3.0
	var outer: float = half + thickness
	var inner: float = half
	_selection_highlight.polygon = PackedVector2Array([
		Vector2(-outer, -outer), Vector2(outer, -outer),
		Vector2(outer, outer), Vector2(-outer, outer),
		Vector2(-outer, -outer), Vector2(-inner, -inner),
		Vector2(-inner, inner), Vector2(inner, inner),
		Vector2(inner, -inner), Vector2(-inner, -inner)
	])
	_selection_highlight.color = Color(0.4, 0.9, 1.0, 0.9)
	_selection_highlight.z_index = 12
	_selection_highlight.visible = false
	add_child(_selection_highlight)

func _on_input_event(_viewport: Node, event: InputEvent, _shape_idx: int) -> void:
	if GameState.is_game_over or GameState.is_placing:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		GameState.select_module(self)
		get_viewport().set_input_as_handled()

func _on_module_selected(module: Node) -> void:
	_selection_highlight.visible = (module == self)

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
	
	# Repair over time processing
	if is_repairing:
		var heal_amount: float = REPAIR_RATE * delta
		module_health = minf(module_health + heal_amount, _repair_target_health)
		_update_health_bar()
		_notify_station_health()
		
		if module_health >= _repair_target_health:
			_finish_repair()
	
	# Note: Smoke/trail effects are handled at the station level for unified look

func get_oxygen_contribution() -> float:
	if module_index == 0:
		return 0.0
	return OXYGEN_CONTRIBUTION.get(module_type, 0.0)

func can_leak() -> bool:
	return module_type != Type.ARMORED and module_index != 0

func take_damage(amount: float) -> void:
	if module_health <= 0.0:
		return
	if GameState.cheat_invulnerable:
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
	# Check for disconnected modules after this one is removed
	if station and station.has_method("destroy_disconnected_modules"):
		station.call_deferred("destroy_disconnected_modules")

# Called when this module becomes disconnected from the core (no explosion damage)
func destroy_disconnected() -> void:
	if module_index == 0:
		return
	_drift_away_and_destroy()
	GameState.module_disconnected.emit(module_type as int)
	var station := get_tree().get_first_node_in_group("space_station")
	if station and station.has_method("remove_module"):
		station.remove_module(self)

func _drift_away_and_destroy() -> void:
	# Visual effect: module drifts away and fades out
	var drift_dir := Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)).normalized()
	var t := create_tween()
	t.set_parallel(true)
	t.tween_property(self, "position", position + drift_dir * 150.0, 0.8) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.tween_property(self, "rotation", randf_range(-1.5, 1.5), 0.8) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.tween_property(self, "modulate", Color(1.0, 1.0, 1.0, 0.0), 0.8) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	t.chain().tween_callback(queue_free)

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

func take_burn_damage(amount: float) -> void:
	if module_health <= 0.0:
		return
	if GameState.cheat_invulnerable:
		return
	module_health = clampf(module_health - amount, 0.0, max_module_health)
	_update_health_bar()
	_notify_station_health()
	if module_health <= 0.0:
		_destroy()

func start_burning() -> void:
	if is_burning:
		return
	is_burning = true
	_create_burn_vfx()

func stop_burning() -> void:
	if not is_burning:
		return
	is_burning = false
	_destroy_burn_vfx()

func update_burn_intensity(depth_ratio: float) -> void:
	if not is_burning:
		return
	
	_current_depth_ratio = depth_ratio
	
	# Update heat tint on the visual polygon
	var visual: Polygon2D = get_node_or_null("Visual")
	if visual:
		var tint_strength: float = 0.15 + depth_ratio * 0.35
		var heat_color := _original_visual_color.lerp(Color(1.0, 0.55, 0.25), tint_strength)
		visual.color = heat_color
	
	# Update envelope shader depth_ratio parameter
	if is_instance_valid(_burn_edge_glow) and _burn_edge_glow.material is ShaderMaterial:
		var mat: ShaderMaterial = _burn_edge_glow.material
		mat.set_shader_parameter("depth_ratio", depth_ratio)
		# Scale bottom intensity with depth (more intense deeper in atmosphere)
		var bottom_intensity: float = 2.2 + depth_ratio * 1.2
		mat.set_shader_parameter("bottom_intensity", bottom_intensity)
	
	# Update spark particle velocity and emission rate based on depth
	if is_instance_valid(_burn_sparks) and _burn_sparks.process_material is ParticleProcessMaterial:
		var mat: ParticleProcessMaterial = _burn_sparks.process_material
		mat.initial_velocity_min = 18.0 + depth_ratio * 25.0
		mat.initial_velocity_max = 35.0 + depth_ratio * 35.0

func _create_burn_vfx() -> void:
	if _burn_tween != null:
		_burn_tween.kill()
	
	_ensure_burn_resources()
	
	# Store original visual color for heat tint
	var visual: Polygon2D = get_node_or_null("Visual")
	if visual:
		_original_visual_color = visual.color
	
	# Create heat envelope using the new shader
	# Tight envelope - only extends 20px beyond module edges
	var envelope_margin: float = 20.0
	var envelope_size: float = MODULE_SIZE + envelope_margin * 2.0
	
	_burn_edge_glow = ColorRect.new()
	_burn_edge_glow.size = Vector2(envelope_size, envelope_size)
	_burn_edge_glow.position = Vector2(-envelope_size * 0.5, -envelope_size * 0.5)
	_burn_edge_glow.z_index = -1
	
	var glow_mat := ShaderMaterial.new()
	glow_mat.shader = _reentry_envelope_shader
	glow_mat.set_shader_parameter("depth_ratio", _current_depth_ratio)
	glow_mat.set_shader_parameter("time_scale", 1.0)
	glow_mat.set_shader_parameter("envelope_size", envelope_margin / envelope_size)
	glow_mat.set_shader_parameter("bottom_intensity", 2.5)
	_burn_edge_glow.material = glow_mat
	add_child(_burn_edge_glow)
	
	# Create subtle spark particles (reduced count for cleaner look)
	var half: float = MODULE_SIZE * 0.5
	_burn_sparks = GPUParticles2D.new()
	_burn_sparks.amount = 4
	_burn_sparks.lifetime = 0.6
	_burn_sparks.emitting = true
	_burn_sparks.position = Vector2(0, half * 0.3)
	_burn_sparks.z_index = 6
	
	var mat := ParticleProcessMaterial.new()
	mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	mat.emission_box_extents = Vector3(half * 0.5, half * 0.2, 0.0)
	mat.direction = Vector3(0, -1, 0)
	mat.spread = 25.0
	mat.initial_velocity_min = 20.0
	mat.initial_velocity_max = 40.0
	mat.gravity = Vector3(0, -10, 0)
	mat.scale_min = 1.0
	mat.scale_max = 2.5
	
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1.0, 0.95, 0.7, 0.8))
	gradient.add_point(0.5, Color(1.0, 0.6, 0.25, 0.5))
	gradient.set_color(1, Color(1.0, 0.35, 0.1, 0.0))
	var gradient_tex := GradientTexture1D.new()
	gradient_tex.gradient = gradient
	mat.color_ramp = gradient_tex
	
	_burn_sparks.process_material = mat
	_burn_sparks.texture = _spark_texture
	add_child(_burn_sparks)

## Call at game startup to avoid lag when the first module enters the burn zone.
static func preload_burn_resources() -> void:
	_ensure_burn_resources()

static func _ensure_burn_resources() -> void:
	if _reentry_envelope_shader == null:
		_reentry_envelope_shader = load("res://shaders/module_reentry_envelope.gdshader")
	if _spark_texture == null:
		_spark_texture = _create_spark_texture()

static func _create_spark_texture() -> Texture2D:
	var img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	var center := Vector2(3.5, 3.5)
	for x in range(8):
		for y in range(8):
			var dist := Vector2(x, y).distance_to(center)
			var alpha := clampf(1.0 - dist / 4.0, 0.0, 1.0)
			alpha = alpha * alpha
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	return ImageTexture.create_from_image(img)

func _destroy_burn_vfx() -> void:
	if _burn_tween != null:
		_burn_tween.kill()
		_burn_tween = null
	
	# Restore original visual color
	var visual: Polygon2D = get_node_or_null("Visual")
	if visual:
		visual.color = _original_visual_color
	
	# Clean up heat envelope
	if is_instance_valid(_burn_edge_glow):
		_burn_edge_glow.queue_free()
		_burn_edge_glow = null
	
	# Clean up sparks
	if is_instance_valid(_burn_sparks):
		_burn_sparks.queue_free()
		_burn_sparks = null
	
	_current_depth_ratio = 0.0

# Repair over time system
func start_repair_over_time(target_health: float = -1.0) -> void:
	if is_repairing:
		return
	if target_health < 0.0:
		target_health = max_module_health
	_repair_target_health = minf(target_health, max_module_health)
	if module_health >= _repair_target_health:
		return
	is_repairing = true
	_create_repair_vfx()

func _finish_repair() -> void:
	if not is_repairing:
		return
	is_repairing = false
	module_health = _repair_target_health
	_update_health_bar()
	_notify_station_health()
	_destroy_repair_vfx()
	# Clear the leak indicator if we're at full health
	if module_health >= max_module_health and _leak_tween != null:
		_leak_tween.kill()
		_leak_tween = null
		self_modulate = Color(1.0, 1.0, 1.0, 1.0)

func cancel_repair() -> void:
	if not is_repairing:
		return
	is_repairing = false
	_destroy_repair_vfx()

func get_repair_over_time_cost() -> int:
	var cfg: Dictionary = TYPE_CONFIG[module_type]
	var build_cost: float = cfg["cost"]
	var max_hp: float = max_module_health
	var damage: float = max_hp - module_health
	if damage <= 0.0:
		return 0
	var cost_per_hp: float = build_cost / max_hp
	return int(ceil(damage * cost_per_hp))

func _create_repair_vfx() -> void:
	if _repair_tween != null:
		_repair_tween.kill()
	
	# Create a subtle pulsing glow behind the module
	_repair_glow = Polygon2D.new()
	var half: float = MODULE_SIZE / 2.0
	_repair_glow.polygon = PackedVector2Array([
		Vector2(-half, -half), Vector2(half, -half),
		Vector2(half, half), Vector2(-half, half)
	])
	_repair_glow.color = Color(0.2, 0.9, 0.6, 0.0)
	_repair_glow.z_index = -1
	add_child(_repair_glow)
	
	# Create welding spark particles
	for i in range(4):
		var spark := Polygon2D.new()
		var size := randf_range(3.0, 6.0)
		# Diamond shape for sparks
		spark.polygon = PackedVector2Array([
			Vector2(0, -size),
			Vector2(size * 0.6, 0),
			Vector2(0, size),
			Vector2(-size * 0.6, 0)
		])
		spark.color = Color(0.4, 1.0, 0.8, 0.9)
		spark.position = Vector2(randf_range(-20.0, 20.0), randf_range(-20.0, 20.0))
		spark.z_index = 15
		add_child(spark)
		_repair_particles.append(spark)
	
	_repair_tween = create_tween()
	_repair_tween.set_loops()
	
	# Glow pulse
	_repair_tween.parallel().tween_property(_repair_glow, "color", Color(0.2, 0.9, 0.6, 0.25), 0.4) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	
	# Spark animations - flicker and move
	for spark in _repair_particles:
		var random_offset := Vector2(randf_range(-25.0, 25.0), randf_range(-25.0, 25.0))
		_repair_tween.parallel().tween_property(spark, "position", random_offset, 0.4) \
			.set_trans(Tween.TRANS_QUAD)
		_repair_tween.parallel().tween_property(spark, "color", Color(0.8, 1.0, 0.4, 0.6), 0.4) \
			.set_trans(Tween.TRANS_SINE)
		_repair_tween.parallel().tween_property(spark, "scale", Vector2(1.5, 1.5), 0.4) \
			.set_trans(Tween.TRANS_SINE)
	
	_repair_tween.chain()
	
	# Second phase - glow dims, sparks reset
	_repair_tween.parallel().tween_property(_repair_glow, "color", Color(0.2, 0.9, 0.6, 0.1), 0.3) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	
	for spark in _repair_particles:
		var new_pos := Vector2(randf_range(-20.0, 20.0), randf_range(-20.0, 20.0))
		_repair_tween.parallel().tween_property(spark, "position", new_pos, 0.3) \
			.set_trans(Tween.TRANS_QUAD)
		_repair_tween.parallel().tween_property(spark, "color", Color(0.4, 1.0, 0.8, 0.9), 0.3) \
			.set_trans(Tween.TRANS_SINE)
		_repair_tween.parallel().tween_property(spark, "scale", Vector2(1.0, 1.0), 0.3) \
			.set_trans(Tween.TRANS_SINE)

func _destroy_repair_vfx() -> void:
	if _repair_tween != null:
		_repair_tween.kill()
		_repair_tween = null
	for spark in _repair_particles:
		if is_instance_valid(spark):
			spark.queue_free()
	_repair_particles.clear()
	if is_instance_valid(_repair_glow):
		_repair_glow.queue_free()
		_repair_glow = null
