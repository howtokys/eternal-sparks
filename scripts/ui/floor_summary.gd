extends Control

signal descend_requested
signal menu_requested

var floor_title: String
var stats: Dictionary

func _ready() -> void:
	%Title.text = "%s Cleared" % floor_title
	%RunStats.show_stats(stats)
	%Descend.pressed.connect(_descend)
	%MainMenu.pressed.connect(_menu)
	%Descend.grab_focus()

func _descend() -> void:
	Audio.play_ui(Audio.UI_CONFIRM)
	descend_requested.emit()

func _menu() -> void:
	Audio.play_ui(Audio.UI_BACK)
	menu_requested.emit()

func show_error(message: String) -> void:
	%Error.text = message
	%Error.show()
