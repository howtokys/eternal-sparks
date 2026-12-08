extends RefCounted

const CELL_SIZE := 8.0
const MAX_SEARCH_STEPS := 48
const REPATH_TIME := 0.3
const ARRIVAL_DISTANCE := 2.0
const STEPS := [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]

var _actor: CharacterBody2D
var _body: CollisionShape2D
var _floors: Array[TileMapLayer] = []
var _path := PackedVector2Array()
var _path_index := 0
var _goal := Vector2.INF
var _shot_range := Vector2.ZERO
var _repath_left := 0.0
var _query := PhysicsShapeQueryParameters2D.new()

func _init(actor: CharacterBody2D, body: CollisionShape2D, obstacle_mask: int) -> void:
	_actor = actor
	_body = body
	_query.shape = body.shape
	_query.collision_mask = obstacle_mask
	_query.exclude = [actor.get_rid()]
	var parent := actor.get_parent()
	while parent is Node2D:
		for child in parent.get_children():
			if child is TileMapLayer and child.name.to_lower().contains("floor"):
				_floors.append(child)
		if not _floors.is_empty():
			break
		parent = parent.get_parent()

func contains_point(point: Vector2) -> bool:
	for floor in _floors:
		if floor.get_cell_source_id(floor.local_to_map(floor.to_local(point))) != -1:
			return true
	return _floors.is_empty()

func _probe_at(point: Vector2) -> void:
	var transform := _body.global_transform
	transform.origin += point - _actor.global_position
	_query.transform = transform
	_query.motion = Vector2.ZERO

func _can_stand(point: Vector2) -> bool:
	if not contains_point(point):
		return false
	_probe_at(point)
	return _actor.get_world_2d().direct_space_state.intersect_shape(_query, 1).is_empty()

func can_step(from: Vector2, to: Vector2, check_destination := true) -> bool:
	if check_destination and not _can_stand(to):
		return false
	# Keep straight segments on the room floor, including near open doorways.
	for step in range(1, ceili(from.distance_to(to) / CELL_SIZE)):
		if not contains_point(from.move_toward(to, step * CELL_SIZE)):
			return false
	_probe_at(from)
	_query.motion = to - from
	return _actor.get_world_2d().direct_space_state.cast_motion(_query)[0] >= 1.0

func clear_sight(from: Vector2, to: Vector2) -> bool:
	if from.is_equal_approx(to):
		return true
	var ray := PhysicsRayQueryParameters2D.create(from, to, _query.collision_mask, [_actor.get_rid()])
	ray.hit_from_inside = true
	var space := _actor.get_world_2d().direct_space_state
	while true:
		var hit := space.intersect_ray(ray)
		if hit.is_empty():
			return true
		if not hit.collider.is_in_group("enemy"):
			return false
		ray.exclude = ray.exclude + [hit.rid]
	return false

func next_point(goal: Vector2, delta: float, shot_range := Vector2.ZERO) -> Vector2:
	var here := _actor.global_position
	_repath_left -= delta
	var goal_changed := _goal.distance_squared_to(goal) >= CELL_SIZE * CELL_SIZE
	if _goal == Vector2.INF or goal_changed or _shot_range != shot_range or _repath_left <= 0.0:
		_goal = goal
		_shot_range = shot_range
		_repath_left = REPATH_TIME
		var excluded: Array[RID] = [_actor.get_rid()]
		# Allies are temporary blockers. Include nearby ones if physical movement got stuck.
		if _actor.get_real_velocity().length_squared() > 4.0 or _path.is_empty():
			for ally in _actor.get_tree().get_nodes_in_group("enemy"):
				if ally is CharacterBody2D and ally != _actor:
					excluded.append(ally.get_rid())
		_query.exclude = excluded
		_path = _find_path(here, goal, shot_range)
		_path_index = 0
	while _path_index < _path.size() and here.distance_squared_to(_path[_path_index]) <= ARRIVAL_DISTANCE * ARRIVAL_DISTANCE:
		_path_index += 1
	return _path[_path_index] if _path_index < _path.size() else here

func _find_path(from: Vector2, goal: Vector2, shot_range: Vector2) -> PackedVector2Array:
	if shot_range == Vector2.ZERO and can_step(from, goal):
		return PackedVector2Array([goal])
	# Sample only cells reached by this search. Bodies are queried at their current
	# positions, so broken crates and opening gates need no manual grid update.
	var start := Vector2i((from / CELL_SIZE).round())
	var frontier: Array[Vector2i] = [start]
	var came_from: Dictionary[Vector2i, Vector2i] = {start: start}
	var standable: Dictionary[Vector2i, bool] = {}
	var closest := start
	var distance := from.distance_squared_to(goal)
	var cursor := 0
	while cursor < frontier.size():
		var cell := frontier[cursor]
		cursor += 1
		var point := from if cell == start else Vector2(cell) * CELL_SIZE
		if shot_range != Vector2.ZERO:
			var range_to_goal := point.distance_to(goal)
			if range_to_goal >= shot_range.x and range_to_goal <= shot_range.y and clear_sight(point, goal):
				return _unwind(came_from, start, cell)
		elif point.distance_squared_to(goal) <= CELL_SIZE * CELL_SIZE * 4.0 and can_step(point, goal):
			var path := _unwind(came_from, start, cell)
			path.append(goal)
			return path
		if point.distance_squared_to(goal) < distance:
			distance = point.distance_squared_to(goal)
			closest = cell
		for step: Vector2i in STEPS:
			var next := cell + step
			if came_from.has(next) or absi(next.x - start.x) + absi(next.y - start.y) > MAX_SEARCH_STEPS:
				continue
			var destination := Vector2(next) * CELL_SIZE
			if not standable.has(next):
				standable[next] = _can_stand(destination)
			if not standable[next] or not can_step(point, destination, false):
				continue
			came_from[next] = cell
			frontier.append(next)
	if shot_range != Vector2.ZERO and from.distance_to(goal) < shot_range.x and clear_sight(from, goal):
		return PackedVector2Array()
	return _unwind(came_from, start, closest)

func _unwind(came_from: Dictionary[Vector2i, Vector2i], start: Vector2i, end: Vector2i) -> PackedVector2Array:
	var path := PackedVector2Array()
	while end != start:
		path.append(Vector2(end) * CELL_SIZE)
		end = came_from[end]
	path.reverse()
	return path
