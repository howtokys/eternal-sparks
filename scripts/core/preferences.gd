extends Node

const PATH := "user://preferences.cfg"
const AUDIO_BUSES := [&"Master", &"Music", &"SFX", &"UI"]

var _config := ConfigFile.new()
var _save_timer: Timer
var _dirty := false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_save_timer = Timer.new()
	_save_timer.one_shot = true
	_save_timer.wait_time = 0.25
	_save_timer.timeout.connect(flush)
	add_child(_save_timer)

	if _config.load(PATH) != OK:
		return
	for bus in AUDIO_BUSES:
		var value: Variant = _config.get_value("audio", bus, "")
		if (value is float or value is int) and is_finite(float(value)):
			_apply_volume(bus, clampf(float(value), 0.0, 1.0))
	var fullscreen: Variant = _config.get_value("display", "fullscreen", "")
	if fullscreen is bool and DisplayServer.get_name() != "headless":
		var mode := Window.MODE_FULLSCREEN if fullscreen else Window.MODE_WINDOWED
		get_window().set_mode.call_deferred(mode)

func volume(bus: StringName) -> float:
	var index := AudioServer.get_bus_index(bus)
	if index < 0:
		return 1.0
	return 0.0 if AudioServer.is_bus_mute(index) else db_to_linear(AudioServer.get_bus_volume_db(index))

func set_volume(bus: StringName, value: float) -> void:
	_apply_volume(bus, value)
	_config.set_value("audio", bus, value)
	_dirty = true
	_save_timer.start()

func _apply_volume(bus: StringName, value: float) -> void:
	var index := AudioServer.get_bus_index(bus)
	if index < 0:
		return
	AudioServer.set_bus_mute(index, value == 0.0)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(value, 0.0001)))

func remember_fullscreen(fullscreen: bool) -> void:
	_config.set_value("display", "fullscreen", fullscreen)
	_dirty = true
	flush()

func flush() -> void:
	if not _dirty:
		return
	_save_timer.stop()
	var temporary_path := PATH + ".tmp"
	var error := _config.save(temporary_path)
	if error == OK:
		error = DirAccess.rename_absolute(temporary_path, PATH)
	if error == OK:
		_dirty = false
	else:
		push_warning("Could not save preferences: %s" % error_string(error))

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		flush()

func _exit_tree() -> void:
	flush()
