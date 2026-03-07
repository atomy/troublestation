extends Node
## Preloads shaders, textures, and effect resources at game startup to avoid
## lag when the first burning/re-entry effects are shown (debris or station modules).

func _ready() -> void:
	_preload_burn_effects()
	_preload_world_effects()


func _preload_burn_effects() -> void:
	# Station module re-entry/burn (shader + spark texture)
	StationModule.preload_burn_resources()
	# Debris burn (light, spark, flame textures) — call static via temporary instance
	var debris_scene: PackedScene = load("res://scenes/debris/Debris.tscn") as PackedScene
	if debris_scene:
		var temp: Node = debris_scene.instantiate()
		temp.call("preload_burn_resources")
		temp.free()
		# Web: warm up GPU particle pipeline so first real burn doesn't compile on main thread
		if OS.get_name() == "Web":
			temp = debris_scene.instantiate()
			temp.call("warmup_gpu_particles", self)
			temp.free()


func _preload_world_effects() -> void:
	# PlanetVisual and background (avoids hitch when World first appears)
	load("res://shaders/starfield.gdshader") as Shader
	load("res://shaders/planet_surface.gdshader") as Shader
	if ResourceLoader.exists("res://assets/planet_surface.png"):
		load("res://assets/planet_surface.png") as Texture2D
