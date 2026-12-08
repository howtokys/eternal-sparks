extends Control

const BGM := preload("res://sounds/music/portal_at_rest.wav")
const START_ROOM := "res://scenes/levels/dungeon/main.tscn"
const LEGACY_SAVE_ROOM := "res://scenes/levels/World.tscn"

@onready var start_button: Button = %NewGame
@onready var continue_button: Button = %Continue
@onready var wardrobe_button: Button = %Wardrobe
@onready var wardrobe_menu = %WardrobeMenu
@onready var settings_button: Button = %Settings
@onready var exit_button: Button = %Quit
@onready var settings_menu = %SettingsMenu
@onready var actions: VBoxContainer = %Actions
@onready var title: Label = %Title
@onready var gem_count: Label = %GemCount
@onready var hover_sound: AudioStreamPlayer = $HoverSound
@onready var click_sound: AudioStreamPlayer = $ClickSound

var is_processing_input := false

func _ready() -> void:
	Audio.play_music(BGM)
	PlayerProfile.changed.connect(_update_gem_count)
	_update_gem_count()
	start_button.pressed.connect(_on_start_pressed)
	continue_button.pressed.connect(_on_continue_pressed)
	wardrobe_button.pressed.connect(_on_wardrobe_pressed)
	wardrobe_menu.back_button.pressed.connect(_on_wardrobe_back)
	settings_button.pressed.connect(_on_settings_pressed)
	exit_button.pressed.connect(_on_exit_pressed)
	settings_menu.back_button.pressed.connect(_on_back_pressed)

	var main_controls: Array[Control] = [start_button, continue_button, wardrobe_button, settings_button, exit_button]
	var settings_controls: Array[Control] = [
		settings_menu.screen_mode, settings_menu.master_slider,
		settings_menu.music_slider, settings_menu.sfx_slider, settings_menu.ui_slider,
		settings_menu.back_button,
	]
	_set_focus_order(main_controls)
	_set_focus_order(settings_controls)
	_set_focus_order(wardrobe_menu.focus_controls())
	for button: Button in wardrobe_menu.focus_controls():
		button.mouse_entered.connect(_play_hover)
	for button in main_controls:
		button.mouse_entered.connect(_play_hover)
	settings_menu.back_button.mouse_entered.connect(_play_hover)
	start_button.grab_focus.call_deferred()

func _update_gem_count() -> void:
	gem_count.text = "Gems  %d" % PlayerProfile.gems

func _input(event: InputEvent) -> void:
	if wardrobe_menu.visible and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_wardrobe_back()
		return
	if settings_menu.visible and event.is_action_pressed(&"ui_cancel") \
			and not settings_menu.screen_mode.get_popup().visible:
		get_viewport().set_input_as_handled()
		_on_back_pressed()

func _set_focus_order(controls: Array[Control]) -> void:
	for index in controls.size():
		var control := controls[index]
		var previous := controls[posmod(index - 1, controls.size())]
		var next := controls[(index + 1) % controls.size()]
		control.focus_mode = Control.FOCUS_ALL
		control.focus_neighbor_top = control.get_path_to(previous)
		control.focus_neighbor_bottom = control.get_path_to(next)
		control.focus_previous = control.focus_neighbor_top
		control.focus_next = control.focus_neighbor_bottom

func _on_start_pressed() -> void:
	if is_processing_input:
		return
	is_processing_input = true
	click_sound.play()
	await click_sound.finished
	GlobalData.start_new_run()
	_enter_room(START_ROOM)

func _on_continue_pressed() -> void:
	if is_processing_input:
		return
	click_sound.play()
	if not FileAccess.file_exists(GlobalData.save_path):
		show_feedback_dialog("No save file found.")
		return
	if not GlobalData.load_save_data():
		show_feedback_dialog("Could not read the saved run.")
		return

	is_processing_input = true
	GlobalData.is_loading_save = true
	var room_path: String = GlobalData.saved_scene_path
	if room_path.is_empty():
		room_path = LEGACY_SAVE_ROOM
	elif not ResourceLoader.exists(room_path, "PackedScene"):
		# A renamed or removed room cannot reuse the old room's coordinates.
		GlobalData.is_loading_save = false
		room_path = LEGACY_SAVE_ROOM
	await click_sound.finished
	_enter_room(room_path)

func _enter_room(room_path: String) -> void:
	var result := get_tree().change_scene_to_file(room_path)
	if result != OK:
		is_processing_input = false
		GlobalData.is_loading_save = false
		show_feedback_dialog("Could not open the dungeon room.")

func _on_settings_pressed() -> void:
	if is_processing_input:
		return
	click_sound.play()
	actions.hide()
	title.hide()
	settings_menu.show()
	settings_menu.screen_mode.grab_focus()

func _on_wardrobe_pressed() -> void:
	if is_processing_input:
		return
	click_sound.play()
	actions.hide()
	title.hide()
	wardrobe_menu.open()

func _on_wardrobe_back() -> void:
	Audio.play_ui(Audio.UI_BACK)
	wardrobe_menu.hide()
	actions.show()
	title.show()
	wardrobe_button.grab_focus()

func _on_back_pressed() -> void:
	Audio.play_ui(Audio.UI_BACK)
	settings_menu.hide()
	actions.show()
	title.show()
	settings_button.grab_focus()

func _on_exit_pressed() -> void:
	if is_processing_input:
		return
	is_processing_input = true
	click_sound.play()
	await click_sound.finished
	get_tree().quit()

func show_feedback_dialog(message: String) -> void:
	var dialog := AcceptDialog.new()
	dialog.title = "Eternal Sparks"
	dialog.dialog_text = message
	dialog.theme = theme
	add_child(dialog)
	dialog.visibility_changed.connect(func():
		if not dialog.visible:
			continue_button.grab_focus.call_deferred()
			dialog.queue_free()
	)
	dialog.popup_centered()

func _play_hover() -> void:
	hover_sound.play()
