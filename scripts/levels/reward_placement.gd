extends RefCounted

const FOOTPRINT := Rect2(-15, -11, 30, 33)
const APPROACH := Rect2(-8, 20, 16, 25)
const DOOR_SIZE := Vector2(48, 48)

var room: Node2D
var floor: TileMapLayer
var interior: Rect2
var blocked: Array[Rect2] = []

func _init(reward_room: Node2D, bounds: Rect2) -> void:
	room = reward_room
	interior = bounds.grow(-8.0)
	for node in room.get_children():
		if node is TileMapLayer and node.name.to_lower() == "floor":
			floor = node
		elif node is Marker2D and node.name.begins_with("Exit"):
			blocked.append(Rect2(node.global_position - DOOR_SIZE * 0.5, DOOR_SIZE))
	for node in room.find_children("*", "TileMapLayer", true, false):
		_add_solid_tiles(node)
	for node in room.find_children("*", "CollisionShape2D", true, false):
		var shape := node as CollisionShape2D
		var parent := shape.get_parent()
		if shape.shape == null or parent.is_queued_for_deletion():
			continue
		# Reserve the footprint of traps even while they are retracted.
		if parent.is_in_group("reward_hazard") or (parent is StaticBody2D and not shape.disabled):
			blocked.append(shape.global_transform * shape.shape.get_rect())

func _add_solid_tiles(layer: TileMapLayer) -> void:
	if not layer.enabled or not layer.collision_enabled or layer.tile_set == null:
		return
	var size := Vector2(layer.tile_set.tile_size)
	for cell in layer.get_used_cells():
		var data := layer.get_cell_tile_data(cell)
		if data == null:
			continue
		for physics_layer in layer.tile_set.get_physics_layers_count():
			if data.get_collision_polygons_count(physics_layer) > 0:
				blocked.append(layer.global_transform * Rect2(layer.map_to_local(cell) - size * 0.5, size))
				break

func is_safe(point: Vector2) -> bool:
	if not point.is_finite() or not is_instance_valid(floor):
		return false
	return _is_clear(Rect2(point + FOOTPRINT.position, FOOTPRINT.size)) and _is_clear(
		Rect2(point + APPROACH.position, APPROACH.size)
	)

func _is_clear(rect: Rect2) -> bool:
	if not interior.encloses(rect):
		return false
	var first := floor.local_to_map(floor.to_local(rect.position + Vector2(0.01, 0.01)))
	var last := floor.local_to_map(floor.to_local(rect.end - Vector2(0.01, 0.01)))
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			if floor.get_cell_source_id(Vector2i(x, y)) == -1:
				return false
	for obstacle in blocked:
		if obstacle.intersects(rect):
			return false
	return true

func choose(saved: Vector2) -> Vector2:
	if is_safe(saved):
		return saved
	if floor != null:
		var center := interior.get_center()
		var candidates: Array[Vector2] = []
		for cell in floor.get_used_cells():
			var point := floor.to_global(floor.map_to_local(cell))
			if interior.has_point(point):
				candidates.append(point)
		candidates.sort_custom(func(a: Vector2, b: Vector2): return center.distance_squared_to(a) < center.distance_squared_to(b))
		for point in candidates:
			if is_safe(point):
				return point
	var marker := room.get_node_or_null("RewardFallback") as Marker2D
	if marker != null and is_safe(marker.global_position):
		return marker.global_position
	push_warning("No safe reward position in %s" % room.name)
	return Vector2.INF
