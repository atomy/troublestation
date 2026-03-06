extends Control

signal restart_requested

@onready var reason_label: Label = %ReasonLabel
@onready var score_label: Label = %ScoreLabel
@onready var restart_button: Button = %RestartButton

func _ready() -> void:
	restart_button.pressed.connect(_on_restart_pressed)
	visible = false

func show_game_over(reason: String, final_points: int) -> void:
	reason_label.text = reason
	score_label.text = "Score: %d" % final_points
	visible = true

func _on_restart_pressed() -> void:
	emit_signal("restart_requested")
