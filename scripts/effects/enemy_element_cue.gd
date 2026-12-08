extends Node2D

const EMBER := Color("#ff813d")
const SPARK := Color("#ffe19b")
const ICE_EDGE := Color("#244660")
const ICE_LIGHT := Color("#a5edff")

var age := 0.0
var burn_flash := 0.0
var burning := false
var chilled := 0
var frozen := false
var span := 8.0

func _process(delta: float) -> void:
	age += delta
	burn_flash = move_toward(burn_flash, 0.0, delta)
	queue_redraw()

func show_effects(has_burn: bool, chill: int, is_frozen: bool) -> void:
	burning = has_burn
	chilled = chill
	frozen = is_frozen
	var active := burning or chilled > 0 or frozen
	if visible != active:
		visible = active
		set_process(active)
		queue_redraw()

func _draw() -> void:
	if burning:
		for index in 4:
			var rise := fposmod(age * 1.55 + index * 0.23, 1.0)
			var side := -1.0 if index % 2 == 0 else 1.0
			var point := Vector2(side * (span * (0.65 + rise * 0.5)), -rise * 14.0 + index)
			var color := SPARK if rise < 0.3 or burn_flash > 0.0 else EMBER
			draw_rect(Rect2(point.round(), Vector2.ONE * (2.0 if rise < 0.7 else 1.0)), color)
	if chilled > 0 or frozen:
		var shards := 4 if frozen else chilled
		for index in shards:
			var side := -1.0 if index % 2 == 0 else 1.0
			var height := 8.0 if frozen else 4.0
			var point := Vector2(side * (span + (index / 2.0) * 2.0), 5.0 + index % 3).round()
			var shape := PackedVector2Array([point + Vector2(-2, 1), point + Vector2(-1, -height),
				point + Vector2(2, -height + 3), point + Vector2(3, 1)])
			draw_colored_polygon(shape, ICE_LIGHT)
			draw_polyline(PackedVector2Array([shape[0], shape[1], shape[2], shape[3], shape[0]]), ICE_EDGE, 1.0)
