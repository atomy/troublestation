extends Node2D

const BURN_THRESHOLD: float = 100.0  # Kármán line - edge of space
const STARTING_ALTITUDE: float = 150.0  # Starting altitude above burn zone
const PLANET_SURFACE_DISTANCE: float = 150.0  # Distance to planet surface at 0 km altitude
const PIXELS_PER_KM: float = 2.5  # Visual scale for altitude

var _starfield: ColorRect
var _planet_container: Node2D
var _planet_surface: Sprite2D
var _danger_zone: Polygon2D
var _danger_zone_line: Line2D
var _is_burning: bool = false

@onready var station: Node2D = get_tree().get_first_node_in_group("space_station")

func _ready() -> void:
	z_index = -5
	add_to_group("planet_visual")
	_create_starfield()
	_create_planet_container()
	GameState.altitude_changed.connect(_on_altitude_changed)
	GameState.burn_zone_changed.connect(_on_burn_zone_changed)
	_update_position(STARTING_ALTITUDE)

func _create_starfield() -> void:
	_starfield = ColorRect.new()
	_starfield.z_index = -10
	# Large enough to cover all panning at all zoom levels
	_starfield.size = Vector2(8000, 6000)
	_starfield.position = Vector2(-4000, -2500)
	_starfield.mouse_filter = Control.MOUSE_FILTER_IGNORE
	
	var shader := load("res://shaders/starfield.gdshader") as Shader
	if shader:
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("star_density", 0.002)
		mat.set_shader_parameter("twinkle_speed", 0.5)
		mat.set_shader_parameter("background_color", Color(0.005, 0.005, 0.015, 1.0))
		_starfield.material = mat
	else:
		_starfield.color = Color(0.005, 0.005, 0.015, 1.0)
	
	add_child(_starfield)

func _create_planet_container() -> void:
	# Container holds planet and danger zone with shared transform
	_planet_container = Node2D.new()
	_planet_container.z_index = -5
	add_child(_planet_container)
	
	# Create planet surface
	_planet_surface = Sprite2D.new()
	_planet_surface.z_index = 0
	
	var texture := load("res://assets/planet_surface.png") as Texture2D
	if texture:
		_planet_surface.texture = texture
		_planet_surface.offset = Vector2(0, texture.get_height() * 0.1)
		
		# Apply shader to make black background transparent
		var shader := load("res://shaders/planet_surface.gdshader") as Shader
		if shader:
			var mat := ShaderMaterial.new()
			mat.shader = shader
			mat.set_shader_parameter("black_threshold", 0.04)
			mat.set_shader_parameter("fade_range", 0.02)
			_planet_surface.material = mat
		
		_planet_container.add_child(_planet_surface)
		
		# Create danger zone based on texture dimensions
		_create_danger_zone(texture)
	else:
		push_warning("Planet surface texture not found, using fallback")
		_create_fallback_planet()
	
	# Apply scale to entire container
	_planet_container.scale = Vector2(3.5, 1.5)

func _create_fallback_planet() -> void:
	var fallback := Polygon2D.new()
	var points: PackedVector2Array = []
	var width: float = 1200.0
	var height: float = 300.0
	var curve_amount: float = 60.0
	var steps: int = 64
	
	for i in range(steps + 1):
		var t: float = float(i) / float(steps)
		var x: float = lerpf(-width / 2.0, width / 2.0, t)
		var curve_t: float = abs(t - 0.5) * 2.0
		var y: float = curve_amount * curve_t * curve_t
		points.append(Vector2(x, y))
	
	points.append(Vector2(width / 2.0, height))
	points.append(Vector2(-width / 2.0, height))
	
	fallback.polygon = points
	fallback.color = Color(0.15, 0.35, 0.55, 1.0)
	_planet_container.add_child(fallback)

func _create_danger_zone(texture: Texture2D) -> void:
	# Danger zone is child of planet container - inherits same scale
	var tex_width: float = texture.get_width()
	var tex_height: float = texture.get_height()
	
	# The planet curve in the image - estimate the arc radius from the texture
	var planet_radius: float = 1200.0
	
	# The burn threshold line (top of danger zone) position in local coords
	# At altitude 100 km: planet_distance = 150 + 100*2.5 = 400 px
	# For line at station level: line_offset_global = -400, local = -400/1.5 ≈ -267
	var burn_line_offset: float = -267.0
	
	# Bottom of danger zone connects to planet atmosphere (near y=0, slightly above)
	var zone_bottom: float = -20.0  # Slightly above planet center to overlap with atmosphere
	
	_danger_zone = Polygon2D.new()
	_danger_zone.z_index = 1
	
	var points: PackedVector2Array = []
	var steps: int = 100
	var half_width: float = tex_width / 2.0
	
	# Top edge - arc at burn_line_offset (the 100 km threshold)
	for i in range(steps + 1):
		var t: float = float(i) / float(steps)
		var x: float = lerpf(-half_width, half_width, t)
		var x_ratio: float = x / planet_radius
		if abs(x_ratio) < 1.0:
			var arc_y: float = planet_radius * (1.0 - sqrt(1.0 - x_ratio * x_ratio))
			var y: float = burn_line_offset + arc_y
			points.append(Vector2(x, y))
	
	# Bottom edge - arc near planet surface (reversed)
	for i in range(steps, -1, -1):
		var t: float = float(i) / float(steps)
		var x: float = lerpf(-half_width, half_width, t)
		var x_ratio: float = x / planet_radius
		if abs(x_ratio) < 1.0:
			var arc_y: float = planet_radius * (1.0 - sqrt(1.0 - x_ratio * x_ratio))
			var y: float = zone_bottom + arc_y
			points.append(Vector2(x, y))
	
	_danger_zone.polygon = points
	_danger_zone.color = Color(0.9, 0.15, 0.1, 0.25)
	_planet_container.add_child(_danger_zone)
	
	# Danger zone top line (burn threshold)
	_danger_zone_line = Line2D.new()
	_danger_zone_line.z_index = 2
	_danger_zone_line.width = 2.0
	_danger_zone_line.default_color = Color(1.0, 0.3, 0.1, 0.9)
	
	var line_points: PackedVector2Array = []
	for i in range(steps + 1):
		var t: float = float(i) / float(steps)
		var x: float = lerpf(-half_width, half_width, t)
		var x_ratio: float = x / planet_radius
		if abs(x_ratio) < 1.0:
			var arc_y: float = planet_radius * (1.0 - sqrt(1.0 - x_ratio * x_ratio))
			var y: float = burn_line_offset + arc_y
			line_points.append(Vector2(x, y))
	
	_danger_zone_line.points = line_points
	_planet_container.add_child(_danger_zone_line)

func _on_altitude_changed(altitude: float, _net_thrust: float, _gravity_pull: float) -> void:
	_update_position(altitude)

func _on_burn_zone_changed(is_burning: bool) -> void:
	_is_burning = is_burning
	_update_burn_visuals()

func _update_burn_visuals() -> void:
	if _danger_zone:
		var target_alpha: float = 1.0 if _is_burning else 0.5
		var tween := create_tween()
		tween.tween_property(_danger_zone, "modulate:a", target_alpha, 0.3)
	if _danger_zone_line:
		var target_alpha: float = 1.0 if _is_burning else 0.7
		var tween := create_tween()
		tween.tween_property(_danger_zone_line, "modulate:a", target_alpha, 0.3)

func _update_position(altitude: float) -> void:
	var station_y: float = 0.0
	if station != null:
		station_y = station.global_position.y
	
	# Calculate planet position based on altitude
	# At 0 km: planet surface is at PLANET_SURFACE_DISTANCE below station
	# Position scales linearly with altitude
	var planet_distance: float = PLANET_SURFACE_DISTANCE + (altitude * PIXELS_PER_KM)
	
	var planet_y: float = station_y + planet_distance
	
	if _planet_container:
		_planet_container.global_position = Vector2(0, planet_y)
	
	if _starfield:
		_starfield.global_position = Vector2(-4000, station_y - 2500)

## Returns the global Y position where the burn zone starts (top of danger zone).
## If global_x is provided, returns the Y position at that X coordinate on the curved arc.
func get_burn_threshold_y(global_x: float = 0.0) -> float:
	if _planet_container == null:
		return 99999.0  # Far below, no burning
	
	# Base burn line offset in local coords
	var burn_line_local: float = -267.0
	
	# Calculate arc offset based on X position (same formula as visual line)
	var planet_radius: float = 1200.0
	var local_x: float = global_x / _planet_container.scale.x
	var x_ratio: float = local_x / planet_radius
	var arc_y: float = 0.0
	if abs(x_ratio) < 1.0:
		arc_y = planet_radius * (1.0 - sqrt(1.0 - x_ratio * x_ratio))
	
	# Combine burn line offset with arc curvature
	var total_local_y: float = burn_line_local + arc_y
	var burn_line_global: float = total_local_y * _planet_container.scale.y
	return _planet_container.global_position.y + burn_line_global

## Returns the global Y position of the planet surface.
func get_planet_surface_y() -> float:
	if _planet_container == null:
		return 99999.0
	return _planet_container.global_position.y
