extends Area2D

signal shop_requested

@export var title := "Forest Trader"

@onready var prompt: Control = $Prompt
@onready var merchant: AnimatedSprite2D = $Merchant

func _ready() -> void:
	prompt.set_content(title)
	body_entered.connect(func(body: Node2D):
		if body.is_in_group("player"):
			var side := body.global_position.x - global_position.x
			if absf(side) > 2.0:
				merchant.flip_h = side < 0.0
			merchant.stop()
			merchant.play(&"greet")
			prompt.show()
	)
	body_exited.connect(func(body):
		if body.is_in_group("player"):
			prompt.hide()
	)
	merchant.animation_finished.connect(func(): merchant.play(&"idle"))

func _unhandled_input(event: InputEvent) -> void:
	if prompt.visible and event.is_action_pressed(&"interact") and not event.is_echo():
		get_viewport().set_input_as_handled()
		shop_requested.emit()
