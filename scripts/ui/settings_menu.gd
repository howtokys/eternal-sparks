
extends PanelContainer

@onready var master_slider: HSlider = %MasterVolume
@onready var music_slider: HSlider = %MusicVolume
@onready var sfx_slider: HSlider = %SFXVolume
@onready var ui_slider: HSlider = %UIVolume
@onready var screen_mode: OptionButton = %ScreenMode
@onready var back_button: Button = %Back

# Some window managers deliver resize and focus events before the mode change is acknowledged.
const MODE_ACK_TIMEOUT_MS := 1000
var requested_mode := -1
var mode_deadline_ms := 0

func _ready() -> void:
	screen_mode.add_item("Fullscreen", DisplayServer.WINDOW_MODE_FULLSCREEN)
	screen_mode.add_item("Windowed", DisplayServer.WINDOW_MODE_WINDOWED)
	screen_mode.item_selected.connect(_apply_screen_mode)
	visibility_changed.connect(_on_settings_visibility_changed)
	_on_settings_visibility_changed()
	_bind_volume(master_slider, &"Master")
	_bind_volume(music_slider, &"Music")
	_bind_volume(sfx_slider, &"SFX")
	_bind_volume(ui_slider, &"UI")

func _bind_volume(slider: HSlider, bus_name: StringName) -> void:
	slider.set_value_no_signal(Preferences.volume(bus_name))
	slider.value_changed.connect(func(value: float): Preferences.set_volume(bus_name, value))

func _apply_screen_mode(index: int) -> void:
	requested_mode = screen_mode.get_item_id(index)
	mode_deadline_ms = Time.get_ticks_msec() + MODE_ACK_TIMEOUT_MS
	# Let the dropdown finish dismissing before resizing its owner window.
	get_window().set_mode.call_deferred(requested_mode)
	set_process(true)


func _on_settings_visibility_changed() -> void:
	_sync_screen_mode()


func _process(_delta: float) -> void:
	_sync_screen_mode()


func _sync_screen_mode() -> void:
	if not is_visible_in_tree() and requested_mode == -1:
		set_process(false)
		return
	var mode := DisplayServer.window_get_mode(get_window().get_window_id())
	var fullscreen := mode in [DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN]
	var actual := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
	# Keep the selected caption until the OS acknowledges the request. If the OS
	# refuses it, restore the actual mode instead of leaving a false caption.
	if requested_mode != -1 and requested_mode != actual and Time.get_ticks_msec() < mode_deadline_ms:
		set_process(true)
		return
	if requested_mode == actual:
		Preferences.remember_fullscreen(fullscreen)
	requested_mode = -1
	if screen_mode.get_selected_id() != actual:
		screen_mode.select(screen_mode.get_item_index(actual))
	set_process(is_visible_in_tree())
