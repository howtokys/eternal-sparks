extends SceneTree

# Run with godot --headless --path . --script tests/forest_run_regression.gd.

const FOREST := "res://scenes/levels/dungeon/main.tscn"
var failed := false
var headings := {}

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failed = true
	print("PASS " if ok else "FAIL ", label)

func point_key(point: Vector2) -> Vector2i:
	return Vector2i((point / 8.0).floor())

func audit_route(floor: Node2D) -> bool:
	var tiles := {}
	for layer in floor.find_children("*", "TileMapLayer", true, false):
		if layer.name.to_lower() != "floor":
			continue
		for cell in layer.get_used_cells():
			var center: Vector2 = layer.to_global(layer.map_to_local(cell))
			for corner in [Vector2(-4,-4), Vector2(-4,4), Vector2(4,-4), Vector2(4,4)]:
				tiles[point_key(center + corner)] = true
	var unit := floor.rooms[0].get_node("Player") as CharacterBody2D
	var start := point_key(unit.get_node("CollisionShape2D").global_position)
	var end := point_key(floor.boss_arena.global_position + Vector2(120,120))
	var pending: Array[Vector2i] = [start]
	var visited := {start: true}
	var box := RectangleShape2D.new()
	box.size = Vector2(12.125, 9)
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = box
	query.collision_mask = 2
	var space := floor.get_world_2d().direct_space_state
	var cursor := 0
	while cursor < pending.size():
		var current := pending[cursor]
		cursor += 1
		if current == end:
			return true
		for adjacent in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next: Vector2i = current + adjacent
			if visited.has(next) or not tiles.has(next):
				continue
			visited[next] = true
			query.transform = Transform2D(0.0, Vector2(next * 8) + Vector2(4,4))
			if space.intersect_shape(query, 1).is_empty():
				pending.append(next)
	return false

func run() -> void:
	create_timer(35.0).timeout.connect(func():
		push_error("Forest run regression timed out.")
		quit(1)
	)
	var state := root.get_node("GlobalData")
	state.save_path = "user://forest_route_test.json"
	for seed_value in range(1,17):
		state.start_new_run()
		state.starting_buff_chosen = true
		state.forest_seed = seed_value
		change_scene_to_file(FOREST)
		await scene_changed
		await physics_frame
		await physics_frame
		var floor := current_scene as Node2D
		if floor.rooms.size() < 5 or not is_instance_valid(floor.boss_arena):
			check(false, "Seed %s placed its boss room" % seed_value)
			continue
		var direction: Vector2 = floor.rooms[1].position - floor.rooms[0].position
		headings[Vector2i(signf(direction.x),0) if absf(direction.x) > absf(direction.y) else Vector2i(0, signf(direction.y))] = true
		check(audit_route(floor), "Seed %s has a continuous collision-free route from entrance to boss" % seed_value)
	check(headings.size() == 4, "tested all four corridor directions")
	var floor := current_scene as Node2D
	var unit := state.player as CharacterBody2D
	var first: Node2D = floor.rooms[1]
	unit.global_position = first.get_node("Area2D/CollisionShape2D").global_position
	await physics_frame
	await physics_frame
	await process_frame
	var gates := first.get_children().filter(func(n): return n.is_in_group("gate"))
	var foes := first.get_children().filter(func(n): return n.is_in_group("enemy"))
	check(gates.all(func(g): return g.is_closed) and foes.any(func(e): return e.visible) and foes.any(func(e): return not e.visible), "entry locks gates and enables only wave one")
	for e in foes.filter(func(foe): return foe.visible):
		e.take_damage(999)
	check(foes.back().visible, "last enemy of wave one starts wave two")
	for e in foes:
		if not e.defeated:
			e.take_damage(999)
	check(gates.all(func(g): return not g.is_closed), "clearing wave two opens the gates")
	unit.global_position = floor.boss_arena.global_position + Vector2(115, 120)
	unit.reset_physics_interpolation()
	for i in range(6):
		await physics_frame
	await process_frame
	var boss: CharacterBody2D = floor.boss_arena.get_node("DarkKnight")
	var bar := floor.get_node("%BossHealth") as ProgressBar
	check(bar.is_visible_in_tree() and boss.visible, "arena entry activates the Dark Knight and its health bar")
	boss.take_damage(3)
	check(bar.value == boss.health_component.current_health, "boss bar updates from damage")
	boss.take_damage(999)
	await scene_changed
	check(current_scene.scene_file_path.ends_with("forest_victory.tscn") and not FileAccess.file_exists(state.save_path), "boss death opens victory and retires the checkpoint")
	current_scene.get_node("%Restart").pressed.emit()
	await scene_changed
	check(current_scene.scene_file_path == FOREST and not state.starting_buff_chosen and paused, "Run Again starts a new Forest run with the starter picker")
	DirAccess.remove_absolute(state.save_path)
	quit(1 if failed else 0)
