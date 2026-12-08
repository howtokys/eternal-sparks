extends Node2D

const LIFE := 0.26
var age := 0.0
var style: StringName
var tint: Color
var reach: float
var half_angle: float

static func spawn(room: Node2D, point: Vector2, direction: Vector2, shape: StringName, color: Color, span: float, angle := 1.0) -> void:
	var fx := new()
	fx.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	fx.position = room.to_local(point)
	fx.rotation = direction.angle() - room.global_rotation
	fx.style = shape
	fx.tint = color
	fx.reach = span
	fx.half_angle = angle
	fx.z_index = 3
	room.add_child(fx)

func _process(delta: float) -> void:
	age += delta
	if age >= LIFE:
		queue_free()
	else:
		queue_redraw()

func _draw() -> void:
	var t := age / LIFE
	var color := tint
	color.a *= 1.0 - t
	match style:
		&"slash":
			var leading := lerpf(-half_angle, half_angle + 0.35, t)
			for index in range(3):
				var start := maxf(-half_angle, leading - 0.82 - 0.08 * index)
				var finish := minf(half_angle, leading + 0.14)
				if finish > start:
					draw_arc(Vector2.ZERO, reach - index * 2, start, finish, 9, color, 2.0 - 0.5 * index)
		&"ring":
			var radius := lerpf(reach * 0.22, reach, ease(t, 0.55))
			draw_arc(Vector2.ZERO, radius, 0, TAU, 24, color, 2)
			for index in range(10):
				var ray := Vector2.from_angle(TAU * index / 10)
				draw_rect(Rect2((ray * radius * 0.86).round(), Vector2(2, 2)), color)
		&"quake":
			for index in range(6):
				var distance := reach * (index + 1) / 6
				if distance <= reach * (t * 1.5 + 0.18):
					var rise := 4.0 + 13.0 * sin(t * PI)
					draw_polyline(PackedVector2Array([Vector2(distance-6, 13), Vector2(distance, -rise), Vector2(distance+7, -13)]), color, 2)
		&"flash":
			for index in range(5):
				var ray := Vector2.from_angle((index - 2) * 0.25)
				draw_line((ray * reach * t).round(), (ray * reach * (0.45 + t)).round(), color, 2)
		&"rush":
			for index in range(-1, 2):
				var point := Vector2(-reach * t, index * 6)
				draw_line(point.round(), (point + Vector2.LEFT * reach * (1.0 - t)).round(), color, 2)
