extends TextureButton

var progress: float = 1.0
var is_active: bool = false

func _process(_delta: float) -> void:
	queue_redraw()

func _draw() -> void:
	if not is_active and progress >= 1.0:
		return
	
	var center := size / 2
	var radius := minf(size.x, size.y) / 2 + 4
	var color := Color(1.0, 0.85, 0.3, 0.9) if is_active else Color(1.0, 1.0, 1.0, 0.75)
	
	if is_active or progress >= 1.0:
		draw_arc(center, radius, 0, TAU, 64, color, 2.5, true)
	else:
		draw_arc(center, radius, -PI/2, -PI/2 + TAU * progress, 64, color, 2.5, true)
