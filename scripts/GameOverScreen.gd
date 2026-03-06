extends Control

signal restart_requested

@onready var reason_label: Label = %ReasonLabel
@onready var score_label: Label = %ScoreLabel
@onready var survival_time_label: Label = %SurvivalTimeLabel
@onready var restart_button: Button = %RestartButton

func _ready() -> void:
	restart_button.pressed.connect(_on_restart_pressed)
	visible = false

func show_game_over(reason: String, final_points: int, survival_time: float = 0.0) -> void:
	reason_label.text = reason
	score_label.text = "Score: %d" % final_points
	var minutes: int = int(survival_time) / 60
	var seconds: int = int(survival_time) % 60
	survival_time_label.text = "Survived: %d:%02d" % [minutes, seconds]
	visible = true

func _on_restart_pressed() -> void:
	emit_signal("restart_requested")
