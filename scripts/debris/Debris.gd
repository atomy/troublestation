extends Area2D
class_name Debris

signal collected

const DEBRIS_VALUE: int = 2
const FLOAT_SPEED_MIN: float = 40.0
const FLOAT_SPEED_MAX: float = 90.0
const ROTATION_SPEED_MIN: float = 1.0
const ROTATION_SPEED_MAX: float = 3.5
const FLY_SPEED: float = 600.0
const COLLISION_DAMAGE: float = 5.0
## Maximum angle offset from direct path to center (in radians). Adds variety to trajectories.
const DIRECTION_SPREAD: float = 0.6
## How long debris burns before exploding (seconds).
const BURN_DURATION: float = 1.5

# Burn VFX constants (full values; web uses reduced counts)
const FLAME_PARTICLE_COUNT: int = 30
const FLAME_LIFETIME: float = 0.5
const SPARK_COUNT: int = 20
const SPARK_LIFETIME: float = 0.6
const SMOKE_SPAWN_INTERVAL: float = 0.2
const SMOKE_MAX_COUNT: int = 6
const LIGHT_ENERGY_BASE: float = 0.6
const LIGHT_ENERGY_MAX: float = 1.0
const LIGHT_SCALE: float = 2.5
const RIM_GLOW_SCALE: float = 1.3
# Web export: fewer particles and no light to avoid lag
const FLAME_PARTICLE_COUNT_WEB: int = 12
const SPARK_COUNT_WEB: int = 8
const SMOKE_MAX_COUNT_WEB: int = 3

var _velocity: Vector2
var _rotation_speed: float
var _collected: bool = false
var _hovered: bool = false
var _is_burning: bool = false
var _burn_timer: float = 0.0
var _planet_visual: Node2D = null

# Enhanced burn VFX state
var _flame_particles: GPUParticles2D = null
var _burn_sparks: GPUParticles2D = null
var _burn_light: PointLight2D = null
var _rim_glow: Polygon2D = null
var _smoke_timer: float = 0.0
var _smoke_nodes: Array[Node2D] = []
var _burn_tween: Tween = null
var _heat_tween: Tween = null

# Preloaded resources (static for efficiency)
static var _light_texture: Texture2D = null
static var _spark_texture: Texture2D = null
static var _flame_texture: Texture2D = null
static var _flame_material: ParticleProcessMaterial = null
static var _spark_material: ParticleProcessMaterial = null

func _ready() -> void:
	_rotation_speed = randf_range(ROTATION_SPEED_MIN, ROTATION_SPEED_MAX) * (1.0 if randf() > 0.5 else -1.0)
	input_pickable = true
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	area_entered.connect(_on_area_entered)

func _get_planet_visual() -> Node2D:
	if _planet_visual == null:
		_planet_visual = get_tree().get_first_node_in_group("planet_visual")
	return _planet_visual

## Call after setting position to make debris float toward the center with some spread.
func set_velocity_toward_center() -> void:
	var to_center: Vector2 = -position.normalized()
	var spread_angle: float = randf_range(-DIRECTION_SPREAD, DIRECTION_SPREAD)
	var direction: Vector2 = to_center.rotated(spread_angle)
	var speed: float = randf_range(FLOAT_SPEED_MIN, FLOAT_SPEED_MAX)
	_velocity = direction * speed

## Returns true if debris is moving away from center and far enough to cull.
func is_leaving_map(cull_radius: float) -> bool:
	if position.length() < cull_radius:
		return false
	# Dot product > 0 means velocity points away from center
	return _velocity.dot(position) > 0.0

func _check_planet_collision(delta: float) -> void:
	if _collected:
		return
	var planet: Node2D = _get_planet_visual()
	if planet == null:
		return
	
	# Get positions from planet visual (these align with the actual visual elements)
	var burn_threshold_y: float = 99999.0
	var planet_surface_y: float = 99999.0
	if planet.has_method("get_burn_threshold_y"):
		burn_threshold_y = planet.get_burn_threshold_y()
	if planet.has_method("get_planet_surface_y"):
		planet_surface_y = planet.get_planet_surface_y()
	
	var my_y: float = global_position.y
	
	# Hit planet surface - immediate explosion
	if my_y >= planet_surface_y:
		_collected = true
		set_process(false)
		input_pickable = false
		emit_signal("collected")
		_explode_on_planet()
		return
	
	# In burn zone - start or continue burning
	if my_y >= burn_threshold_y:
		if not _is_burning:
			_start_burning()
		_burn_timer += delta
		if _burn_timer >= BURN_DURATION:
			_collected = true
			set_process(false)
			input_pickable = false
			emit_signal("collected")
			_explode_on_planet()

func _start_burning() -> void:
	_is_burning = true
	_velocity *= 0.5  # Slow down while burning
	input_pickable = false  # Can't collect burning debris
	_hovered = false  # Clear hover state
	_create_burn_vfx()

func _create_burn_vfx() -> void:
	var visual: Polygon2D = get_node_or_null("Visual")
	if visual == null:
		return
	
	_ensure_burn_resources()
	
	# 1. Create rim glow (scaled-up copy of debris shape)
	_create_rim_glow(visual)
	
	# 2. Create flame particles (main comet trail)
	_create_flame_particles()
	
	# 3. Create spark particles (bright dots)
	_create_spark_particles()
	
	# 4. Create point light for heat glow (skipped on web to avoid lag)
	if not _is_web():
		_create_burn_light()
	
	# 5. Start heat progression animation on debris visual
	_start_heat_animation(visual)

## Call at game startup to avoid lag when the first debris enters the burn zone.
static func preload_burn_resources() -> void:
	_ensure_burn_resources()

## On web, render one frame of particles so the GPU pipeline compiles at startup.
static func warmup_gpu_particles(parent: Node) -> void:
	if OS.get_name() != "Web":
		return
	_ensure_burn_resources()
	var n := Node2D.new()
	n.position = Vector2(-10000, -10000)  # Off-screen
	var p := GPUParticles2D.new()
	p.amount = 1
	p.lifetime = 0.1
	p.process_material = _flame_material.duplicate()
	p.texture = _flame_texture
	p.emitting = true
	n.add_child(p)
	parent.add_child(n)
	n.queue_free()  # Free at end of frame, after one draw

static func _is_web() -> bool:
	return OS.get_name() == "Web"

static func _ensure_burn_resources() -> void:
	if _light_texture == null:
		_light_texture = _create_light_texture()
	if _spark_texture == null:
		_spark_texture = _create_spark_texture()
	if _flame_texture == null:
		_flame_texture = _create_flame_texture()
	if _flame_material == null:
		_flame_material = _create_flame_material()
	if _spark_material == null:
		_spark_material = _create_spark_material()

func _create_rim_glow(visual: Polygon2D) -> void:
	_rim_glow = Polygon2D.new()
	var scaled_points: PackedVector2Array = []
	for point in visual.polygon:
		scaled_points.append(point * RIM_GLOW_SCALE)
	_rim_glow.polygon = scaled_points
	_rim_glow.color = Color(1.0, 0.5, 0.1, 0.5)
	_rim_glow.z_index = -1
	add_child(_rim_glow)
	
	# Animate glow intensity with pulsing
	_burn_tween = create_tween().set_loops()
	_burn_tween.tween_property(_rim_glow, "color", Color(1.3, 0.8, 0.3, 0.8), 0.15)
	_burn_tween.tween_property(_rim_glow, "color", Color(1.0, 0.5, 0.1, 0.5), 0.2)

func _create_flame_particles() -> void:
	_flame_particles = GPUParticles2D.new()
	_flame_particles.amount = FLAME_PARTICLE_COUNT_WEB if _is_web() else FLAME_PARTICLE_COUNT
	_flame_particles.lifetime = FLAME_LIFETIME
	_flame_particles.explosiveness = 0.0
	_flame_particles.z_index = 2
	
	var flame_mat: ParticleProcessMaterial = _flame_material.duplicate()
	flame_mat.direction = Vector3(1, 0, 0)  # Updated in _update_burn_orientation
	_flame_particles.process_material = flame_mat
	_flame_particles.texture = _flame_texture
	add_child(_flame_particles)

func _create_spark_particles() -> void:
	_burn_sparks = GPUParticles2D.new()
	_burn_sparks.amount = SPARK_COUNT_WEB if _is_web() else SPARK_COUNT
	_burn_sparks.lifetime = SPARK_LIFETIME
	_burn_sparks.explosiveness = 0.0
	_burn_sparks.z_index = 5
	
	var spark_mat: ParticleProcessMaterial = _spark_material.duplicate()
	spark_mat.direction = Vector3(1, 0, 0)  # Updated in _update_burn_orientation
	_burn_sparks.process_material = spark_mat
	_burn_sparks.texture = _spark_texture
	add_child(_burn_sparks)

func _create_burn_light() -> void:
	_burn_light = PointLight2D.new()
	_burn_light.color = Color(1.0, 0.5, 0.15, 1.0)
	_burn_light.energy = LIGHT_ENERGY_BASE
	_burn_light.texture_scale = LIGHT_SCALE
	_burn_light.z_index = 0
	_burn_light.texture = _light_texture
	add_child(_burn_light)
	
	# Flickering animation
	_burn_tween = create_tween().set_loops()
	_burn_tween.tween_property(_burn_light, "energy", LIGHT_ENERGY_MAX, 0.12) \
		.set_trans(Tween.TRANS_SINE)
	_burn_tween.tween_property(_burn_light, "energy", LIGHT_ENERGY_BASE, 0.18) \
		.set_trans(Tween.TRANS_SINE)
	_burn_tween.tween_property(_burn_light, "energy", 0.7, 0.1) \
		.set_trans(Tween.TRANS_SINE)

func _start_heat_animation(visual: Node2D) -> void:
	_heat_tween = create_tween()
	# Phase 1: Initial heat (0 -> 0.3s)
	_heat_tween.tween_property(visual, "modulate", Color(1.2, 0.9, 0.7, 1.0), 0.3)
	# Phase 2: Full heating (0.3 -> 0.9s)
	_heat_tween.tween_property(visual, "modulate", Color(1.5, 0.8, 0.4, 1.0), 0.6)
	# Phase 3: Critical/white-hot (0.9 -> 1.5s)
	_heat_tween.tween_property(visual, "modulate", Color(2.0, 1.5, 0.8, 1.0), 0.6)

func _spawn_smoke_wisp() -> void:
	if get_parent() == null:
		return
	var smoke_cap: int = SMOKE_MAX_COUNT_WEB if _is_web() else SMOKE_MAX_COUNT
	if _smoke_nodes.size() >= smoke_cap:
		return
	
	var smoke := Polygon2D.new()
	var width := randf_range(12.0, 24.0)
	var height := randf_range(10.0, 18.0)
	
	smoke.polygon = PackedVector2Array([
		Vector2(-width * 0.4, height * 0.3),
		Vector2(-width * 0.5, -height * 0.2),
		Vector2(-width * 0.2, -height * 0.5),
		Vector2(width * 0.3, -height * 0.4),
		Vector2(width * 0.5, height * 0.1),
		Vector2(width * 0.2, height * 0.5),
	])
	
	var grey := randf_range(0.4, 0.55)
	smoke.color = Color(grey, grey, grey, randf_range(0.35, 0.55))
	
	# Spawn behind debris based on velocity direction
	var spawn_offset := Vector2.ZERO
	if _velocity.length() > 0.1:
		spawn_offset = -_velocity.normalized() * randf_range(30.0, 50.0)
	smoke.global_position = global_position + spawn_offset
	smoke.z_index = -2
	smoke.rotation = randf_range(-0.3, 0.3)
	
	# Parent to World so smoke stays in place as debris moves
	get_parent().add_child(smoke)
	_smoke_nodes.append(smoke)
	
	# Animate: drift, expand, fade out
	var tween := smoke.create_tween().set_parallel(true)
	var drift := Vector2(randf_range(-15, 15), randf_range(-30, -50))
	tween.tween_property(smoke, "position", smoke.position + drift, 1.2) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(smoke, "scale", Vector2(1.8, 2.0), 1.2) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(smoke, "color:a", 0.0, 1.2) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_property(smoke, "rotation", smoke.rotation + randf_range(-0.4, 0.4), 1.2)
	tween.chain().tween_callback(func():
		_smoke_nodes.erase(smoke)
		smoke.queue_free()
	)

func _destroy_burn_vfx() -> void:
	if _burn_tween != null:
		_burn_tween.kill()
		_burn_tween = null
	
	if _heat_tween != null:
		_heat_tween.kill()
		_heat_tween = null
	
	if is_instance_valid(_flame_particles):
		_flame_particles.queue_free()
		_flame_particles = null
	
	if is_instance_valid(_burn_sparks):
		_burn_sparks.queue_free()
		_burn_sparks = null
	
	if is_instance_valid(_burn_light):
		_burn_light.queue_free()
		_burn_light = null
	
	if is_instance_valid(_rim_glow):
		_rim_glow.queue_free()
		_rim_glow = null
	
	for smoke in _smoke_nodes:
		if is_instance_valid(smoke):
			smoke.queue_free()
	_smoke_nodes.clear()
	_smoke_timer = 0.0

static func _create_light_texture() -> Texture2D:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	var center := Vector2(31.5, 31.5)
	for x in range(64):
		for y in range(64):
			var dist := Vector2(x, y).distance_to(center)
			var alpha := clampf(1.0 - dist / 32.0, 0.0, 1.0)
			alpha = pow(alpha, 1.5)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	return ImageTexture.create_from_image(img)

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

static func _create_flame_texture() -> Texture2D:
	# Larger, softer circular gradient for flame particles
	var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
	var center := Vector2(15.5, 15.5)
	for x in range(32):
		for y in range(32):
			var dist := Vector2(x, y).distance_to(center)
			var alpha := clampf(1.0 - dist / 16.0, 0.0, 1.0)
			# Softer falloff for smoother flames
			alpha = pow(alpha, 1.2)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	return ImageTexture.create_from_image(img)

static func _create_flame_material() -> ParticleProcessMaterial:
	var mat := ParticleProcessMaterial.new()
	mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	mat.emission_sphere_radius = 8.0
	mat.direction = Vector3(1, 0, 0)
	mat.spread = 25.0
	mat.initial_velocity_min = 50.0
	mat.initial_velocity_max = 100.0
	mat.damping_min = 30.0
	mat.damping_max = 50.0
	mat.gravity = Vector3(0, 0, 0)
	mat.scale_min = 3.0
	mat.scale_max = 6.0
	var color_ramp := Gradient.new()
	color_ramp.set_color(0, Color(1.0, 0.95, 0.7, 0.9))
	color_ramp.add_point(0.2, Color(1.0, 0.8, 0.3, 0.85))
	color_ramp.add_point(0.5, Color(1.0, 0.5, 0.1, 0.7))
	color_ramp.add_point(0.75, Color(0.9, 0.25, 0.05, 0.4))
	color_ramp.set_color(1, Color(0.6, 0.1, 0.0, 0.0))
	var color_tex := GradientTexture1D.new()
	color_tex.gradient = color_ramp
	mat.color_ramp = color_tex
	var scale_curve := Curve.new()
	scale_curve.add_point(Vector2(0.0, 1.0))
	scale_curve.add_point(Vector2(0.3, 0.8))
	scale_curve.add_point(Vector2(0.7, 0.4))
	scale_curve.add_point(Vector2(1.0, 0.1))
	var scale_tex := CurveTexture.new()
	scale_tex.curve = scale_curve
	mat.scale_curve = scale_tex
	return mat

static func _create_spark_material() -> ParticleProcessMaterial:
	var mat := ParticleProcessMaterial.new()
	mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	mat.emission_sphere_radius = 6.0
	mat.direction = Vector3(1, 0, 0)
	mat.spread = 40.0
	mat.initial_velocity_min = 80.0
	mat.initial_velocity_max = 160.0
	mat.damping_min = 40.0
	mat.damping_max = 70.0
	mat.gravity = Vector3(0, 20, 0)
	mat.scale_min = 1.0
	mat.scale_max = 2.0
	var color_ramp := Gradient.new()
	color_ramp.set_color(0, Color(1.0, 0.95, 0.5, 1.0))
	color_ramp.add_point(0.3, Color(1.0, 0.7, 0.2, 0.9))
	color_ramp.add_point(0.6, Color(1.0, 0.4, 0.1, 0.6))
	color_ramp.set_color(1, Color(0.8, 0.2, 0.0, 0.0))
	var color_tex := GradientTexture1D.new()
	color_tex.gradient = color_ramp
	mat.color_ramp = color_tex
	return mat

func _explode_on_planet() -> void:
	# Clean up burn VFX and remove debris immediately
	_destroy_burn_vfx()
	queue_free()

func _process(delta: float) -> void:
	position += _velocity * delta
	rotation += _rotation_speed * delta
	
	# Update burn VFX orientation and spawn smoke
	if _is_burning:
		_update_burn_orientation()
		_smoke_timer += delta
		if _smoke_timer >= SMOKE_SPAWN_INTERVAL:
			_smoke_timer = 0.0
			_spawn_smoke_wisp()
	
	_check_planet_collision(delta)

func _update_burn_orientation() -> void:
	if _velocity.length() < 0.1:
		return
	
	# Get direction opposite to velocity (trailing behind)
	var trail_dir := -_velocity.normalized()
	var dir3 := Vector3(trail_dir.x, trail_dir.y, 0)
	
	# Update flame particle direction
	if _flame_particles and _flame_particles.process_material:
		var mat := _flame_particles.process_material as ParticleProcessMaterial
		if mat:
			mat.direction = dir3
	
	# Update spark particle direction
	if _burn_sparks and _burn_sparks.process_material:
		var mat := _burn_sparks.process_material as ParticleProcessMaterial
		if mat:
			mat.direction = dir3

func _on_mouse_entered() -> void:
	_hovered = true
	var visual := get_node_or_null("Visual")
	if visual:
		visual.modulate = Color(1.4, 1.4, 1.0, 1.0)

func _on_mouse_exited() -> void:
	_hovered = false
	var visual := get_node_or_null("Visual")
	if visual:
		visual.modulate = Color(1.0, 1.0, 1.0, 1.0)

func _unhandled_input(event: InputEvent) -> void:
	if _collected or not _hovered or GameState.is_placing:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		get_viewport().set_input_as_handled()
		_collect()

func _collect() -> void:
	_collected = true
	set_process(false)
	input_pickable = false
	emit_signal("collected")
	_spawn_pickup_text()
	_play_collect_animation()

func _play_collect_animation() -> void:
	var visual: Node2D = get_node_or_null("Visual")
	if visual == null:
		GameState.add_debris(DEBRIS_VALUE)
		GameState.add_points(1)
		queue_free()
		return

	# Resolve the core's position in this node's local coordinate space.
	# Tweening local `position` is reliable; tweening `global_position` is not.
	var core := get_tree().get_first_node_in_group("station_core")
	var target_pos: Vector2 = position  # fallback: no movement
	if core and get_parent():
		target_pos = get_parent().to_local(core.global_position)

	var distance: float = global_position.distance_to(core.global_position if core else global_position)
	var fly_duration: float = maxf(distance / FLY_SPEED, 0.05)

	visual.modulate = Color(1.0, 1.0, 1.0, 1.0)

	# Phase 1 — pop scale up briefly before flying
	var pop := create_tween()
	pop.tween_property(visual, "scale", Vector2(1.6, 1.6), 0.08) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	pop.tween_callback(func():
		# Phase 2 — fly toward core, shrink, and spin all at the same time
		var fly := create_tween().set_parallel(true)
		fly.tween_property(self, "position", target_pos, fly_duration) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		fly.tween_property(visual, "scale", Vector2.ZERO, fly_duration) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		fly.tween_property(self, "rotation", rotation + TAU * 2.0, fly_duration) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		# Switch back to sequential just for the finish callback
		fly.chain().tween_callback(func():
			GameState.add_debris(DEBRIS_VALUE)
			GameState.add_points(1)
			_flash_core(core)
			queue_free()
		)
	)

func _on_area_entered(area: Area2D) -> void:
	if _collected:
		return
	if area.has_method("take_damage"):
		_collected = true
		set_process(false)
		input_pickable = false
		emit_signal("collected")
		area.take_damage(COLLISION_DAMAGE)
		_explode()

func _explode() -> void:
	var visual: Node2D = get_node_or_null("Visual")
	if visual == null:
		queue_free()
		return
	var burst := create_tween().set_parallel(true)
	burst.tween_property(visual, "scale", Vector2(2.2, 2.2), 0.08) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	burst.tween_property(visual, "modulate", Color(2.0, 1.2, 0.3, 1.0), 0.05)
	burst.chain().tween_property(visual, "scale", Vector2.ZERO, 0.12) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	burst.chain().tween_callback(queue_free)

func _flash_core(core: Node) -> void:
	if core == null:
		return
	var core_visual: Node2D = core.get_node_or_null("Visual")
	if core_visual == null:
		return
	var flash := core.create_tween()
	flash.tween_property(core_visual, "modulate", Color(1.8, 2.0, 1.4, 1.0), 0.06) \
		.set_trans(Tween.TRANS_LINEAR)
	flash.tween_property(core_visual, "modulate", Color(1.0, 1.0, 1.0, 1.0), 0.25) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

func _spawn_pickup_text() -> void:
	if get_parent() == null:
		return
	
	# Create floating text label
	var label := Label.new()
	label.text = "+" + str(DEBRIS_VALUE)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	
	# Style the text - bright yellow/gold color, bold
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_color", Color(1.0, 0.9, 0.3, 1.0))
	label.add_theme_color_override("font_outline_color", Color(0.2, 0.15, 0.0, 1.0))
	label.add_theme_constant_override("outline_size", 3)
	
	# Position at debris location (offset slightly up and right from center)
	label.global_position = global_position + Vector2(10, -15)
	label.pivot_offset = label.size / 2.0
	label.z_index = 100
	
	# Add to parent so it persists after debris is freed
	get_parent().add_child(label)
	
	# Animate: float up and fade out
	var tween := label.create_tween().set_parallel(true)
	tween.tween_property(label, "global_position:y", label.global_position.y - 40, 0.7) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(label, "modulate:a", 0.0, 0.7) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN).set_delay(0.2)
	tween.tween_property(label, "scale", Vector2(1.3, 1.3), 0.15) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.chain().tween_callback(label.queue_free)
