extends Area2D

signal collected

const DEBRIS_VALUE: int = 2
const FLOAT_SPEED_MIN: float = 40.0
const FLOAT_SPEED_MAX: float = 90.0
const ROTATION_SPEED_MIN: float = 1.0
const ROTATION_SPEED_MAX: float = 3.5
const FLY_SPEED: float = 600.0
const COLLISION_DAMAGE: float = 5.0

var _velocity: Vector2
var _rotation_speed: float
var _collected: bool = false
var _hovered: bool = false

func _ready() -> void:
	var angle := randf() * TAU
	var speed := randf_range(FLOAT_SPEED_MIN, FLOAT_SPEED_MAX)
	_velocity = Vector2(cos(angle), sin(angle)) * speed
	_rotation_speed = randf_range(ROTATION_SPEED_MIN, ROTATION_SPEED_MAX) * (1.0 if randf() > 0.5 else -1.0)
	input_pickable = true
	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)
	area_entered.connect(_on_area_entered)

func _process(delta: float) -> void:
	position += _velocity * delta
	rotation += _rotation_speed * delta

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
	if _collected or not _hovered:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		get_viewport().set_input_as_handled()
		_collect()

func _collect() -> void:
	_collected = true
	set_process(false)
	input_pickable = false
	emit_signal("collected")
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
