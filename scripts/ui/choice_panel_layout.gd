extends CenterContainer

func _ready() -> void:
	if OS.has_feature("web"):
		get_viewport().size_changed.connect(_fit_to_viewport)
		_fit_to_viewport.call_deferred()

func _fit_to_viewport() -> void:
	var viewport_size := get_viewport_rect().size
	var picker := get_parent() as Control
	var shade := picker.get_node("Shade") as Control
	for control: Control in [picker, shade, self]:
		control.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		control.size = viewport_size
