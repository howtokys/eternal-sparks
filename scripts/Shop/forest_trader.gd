extends Area2D

signal shop_requested

@export var title := "Forest Trader"

@onready var prompt: Control = $Prompt

func _ready() -> void:
	prompt.set_content(title)
	body_entered.connect(func(body):
		if body.is_in_group("player"):
			prompt.show()
	)
	body_exited.connect(func(body):
		if body.is_in_group("player"):
			prompt.hide()
	)

func _unhandled_input(event: InputEvent) -> void:
	if prompt.visible and event.is_action_pressed(&"interact") and not event.is_echo():
		get_viewport().set_input_as_handled()
		shop_requested.emit()
