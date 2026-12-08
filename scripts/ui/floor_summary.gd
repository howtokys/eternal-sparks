extends Control

signal descend_requested
signal menu_requested

var floor_title: String
var stats: Dictionary

func _ready() -> void:
	%Title.text = "%s Cleared" % floor_title
	%RunStats.show_stats(stats)
	%Descend.pressed.connect(func(): descend_requested.emit())
	%MainMenu.pressed.connect(func(): menu_requested.emit())
	%Descend.grab_focus()

func show_error(message: String) -> void:
	%Error.text = message
	%Error.show()
