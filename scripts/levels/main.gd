extends Node2D

@export var start_room: PackedScene
@export var room_scenes: Array[PackedScene]
@export var corridor_right: PackedScene
@export var corridor_left: PackedScene
@export var corridor_up: PackedScene
@export var corridor_down: PackedScene
@export var gate_horizontal: PackedScene
@export var gate_vertical: PackedScene
@export var wall_horizontal: PackedScene
@export var wall_vertical: PackedScene
@export var enemy_scene: PackedScene
@export var additional_enemy_scenes: Array[PackedScene]
@export var boss_room: PackedScene

const STARTER_CHEST := preload("res://scenes/props/chest.tscn")
const LEVEL_UI := preload("res://scenes/ui/combat_level_ui.tscn")
const STARTER_WEAPON := preload("res://scripts/weapons/data/spear.tres")
const COMBAT_ROOM_COUNT := 3


var rooms: Array[Node2D] = []
var used_exits: Dictionary = {}
var used_room_scenes: Array[PackedScene] = []
var rng := RandomNumberGenerator.new()
var boss_arena: Node2D

func _ready() -> void:
	if GlobalData.forest_seed == 0:
		GlobalData.forest_seed = maxi(1, randi())
	rng.seed = GlobalData.forest_seed
	# Generated checkpoints resume at the entrance. Old saves may contain mid-floor coordinates.
	GlobalData.has_saved_position = false
	generate()
	add_child(LEVEL_UI.instantiate())

func generate() -> void:
	var start := start_room.instantiate() as Node2D
	add_child(start)
	rooms.append(start)

	# Reserve a straight backbone along one random compass direction.
	# Every Forest template has a door on each side, keeping the boss reachable.
	var exits := get_free_exits(start)
	var heading := exits[rng.randi_range(0, exits.size() - 1)].name
	var previous := start
	for index in COMBAT_ROOM_COUNT:
		var room := spawn_corridor_and_room(previous, previous.get_node(NodePath(heading)))
		if room == null:
			push_error("Could not place a required Forest room.")
			return
		spawn_enemies_in_room(room, index + 3)
		previous = room

	boss_arena = spawn_corridor_and_room(previous, previous.get_node(NodePath(heading)), boss_room)
	if boss_arena == null:
		push_error("Could not place the Dark Knight arena.")
		return

	# Optional combat uses a free exit after the required path is in place.
	var side_exits := get_free_exits(rooms[2])
	while not side_exits.is_empty():
		var exit: Node2D = side_exits.pop_at(rng.randi_range(0, side_exits.size() - 1))
		var branch := spawn_corridor_and_room(rooms[2], exit)
		if branch != null:
			spawn_enemies_in_room(branch, 4)
			break
	for room in rooms:
		fill_unused_exits(room)
	setup_room_gates()

	var chest := STARTER_CHEST.instantiate() as Node2D
	chest.position = Vector2(168, 116)
	chest.drop = ItemData.from_weapon(STARTER_WEAPON)
	start.add_child(chest)

func spawn_corridor_and_room(parent_room: Node2D, exit: Node2D, fixed_scene: PackedScene = null) -> Node2D:

	# 1. Spawn corridor
	var corridor_scene: PackedScene
	match exit.name:
		"ExitEast":
			corridor_scene = corridor_right
		"ExitWest":
			corridor_scene = corridor_left
		"ExitSouth":
			corridor_scene = corridor_down
		"ExitNorth":
			corridor_scene = corridor_up
		_:
			print("Unknown exit name: ", exit.name)
			return null
	
	if corridor_scene == null:
		push_error("Missing corridor scene for ", exit.name)
		return null
	
	var corridor = corridor_scene.instantiate()
	add_child(corridor)
	
	if exit.name == "ExitNorth":
		corridor.z_index = parent_room.z_index - 1
	
	var c_start = corridor.get_node_or_null("Start")
	var c_end = corridor.get_node_or_null("End")
	if c_start == null or c_end == null:
		push_error("Corridor missing Start or End")
		corridor.queue_free()
		return null
	
	# 2. Align corridor Start marker to the exit
	corridor.global_position += exit.global_position - c_start.global_position
	
	# A boss arena occupies its own slot. Combat templates are sampled without replacement.
	var available_scenes: Array[PackedScene] = []
	if fixed_scene != null:
		available_scenes.append(fixed_scene)
	else:
		for scene in room_scenes:
			if not used_room_scenes.has(scene):
				available_scenes.append(scene)
	var new_room: Node2D
	var room_exit: Node2D
	while not available_scenes.is_empty():
		var scene: PackedScene = available_scenes.pop_at(rng.randi_range(0, available_scenes.size() - 1))
		var candidate := scene.instantiate() as Node2D
		var candidate_exit := candidate.get_node_or_null(get_opposite_exit_name(exit.name)) as Node2D
		if candidate_exit == null:
			candidate.free()
			continue

		# Reject overlaps before entering the tree so rejected rooms cannot spawn actors.
		var candidate_position := to_local(c_end.global_position) - candidate_exit.position
		if overlaps_existing(get_bounds_rect(candidate, to_global(candidate_position))):
			candidate.free()
			continue
		candidate.position = candidate_position
		add_child(candidate)
		new_room = candidate
		room_exit = candidate_exit
		used_room_scenes.append(scene)
		break

	if new_room == null:
		print("All attempts failed for ", exit.name)
		corridor.queue_free()
		return null
	
	# Mark exits as used only on success
	used_exits[exit] = true
	used_exits[room_exit] = true
	rooms.append(new_room)
	
	if exit.name == "ExitNorth":
		var base_z = parent_room.z_index - 1
		corridor.z_index = base_z
		var wall = corridor.get_node("Floor/Wall")
		wall.z_index = base_z
		var first = corridor.get_node("Floor/Wall/FinalWallFirstHalf")
		first.z_index = new_room.z_index + 1
		var second = corridor.get_node("Floor/Wall/FinalWallFirstHalf/FinalWallSecondHalf")
		second.z_index = new_room.z_index + 1
	
	# Spawn gates
	spawn_gate_on_exit(parent_room, exit)
	spawn_gate_on_exit(new_room, room_exit)
	print("=== ROOM PLACED ===")
	return new_room

func get_opposite_exit_name(exit_name: String) -> String:
	match exit_name:
		"ExitNorth": return "ExitSouth"
		"ExitSouth": return "ExitNorth"
		"ExitEast": return "ExitWest"
		"ExitWest": return "ExitEast"
		_: return ""

func get_free_exits(room: Node2D) -> Array[Node2D]:
	var result: Array[Node2D] = []
	for child in room.get_children():
		if child.name.begins_with("Exit") and not used_exits.has(child):
			result.append(child)
	return result
	

func spawn_gate_on_exit(room: Node2D, exit: Node2D) -> void:
	print("Trying gate on ", room.name, " / ", exit.name)
	
	var gate_scene_to_use: PackedScene
	var marker_name: String
	var is_vertical := false
	
	match exit.name:
		"ExitNorth":
			gate_scene_to_use = gate_horizontal
			marker_name = "Top"
		"ExitSouth":
			gate_scene_to_use = gate_horizontal
			marker_name = "Bottom"
		"ExitWest":
			gate_scene_to_use = gate_vertical
			marker_name = "Left"
			is_vertical = true
		"ExitEast":
			gate_scene_to_use = gate_vertical
			marker_name = "Right"
			is_vertical = true
		_:
			return
	
	if gate_scene_to_use == null:
		print("Missing gate scene for ", exit.name)
		return
	
	var gate = gate_scene_to_use.instantiate()
	room.add_child(gate)
	
	var marker = gate.get_node_or_null(marker_name)
	if marker == null:
		print("Missing marker: ", marker_name)
		gate.queue_free()
		return
	
	gate.global_position += exit.global_position - marker.global_position
	
	var bottom_half = gate.get_node_or_null("BottomHalf")
	if bottom_half:
		bottom_half.z_index = room.z_index - 1

	if is_vertical:
		gate.z_index = room.z_index
	
	print("Gate placed on ", exit.name)

func fill_unused_exits(room: Node2D) -> void:
	for exit in get_free_exits(room):
		var wall_scene: PackedScene
		var marker_name: String
		
		match exit.name:
			"ExitNorth":
				wall_scene = wall_horizontal
				marker_name = "Top"   
			"ExitSouth":
				wall_scene = wall_horizontal
				marker_name = "Bottom"      # Top of wall aligns to ExitSouth
			"ExitWest":
				wall_scene = wall_vertical
				marker_name = "Left"     # Left of wall aligns to ExitWest
			"ExitEast":
				wall_scene = wall_vertical
				marker_name = "Right"    # Right of wall aligns to ExitEast
			_:
				continue
		
		if wall_scene == null:
			continue
		
		var wall = wall_scene.instantiate()
		room.add_child(wall)
		
		var marker = wall.get_node_or_null(marker_name)
		if marker == null:
			wall.queue_free()
			continue
		
		wall.global_position += exit.global_position - marker.global_position
		# Vertical wall z-index
		if exit.name == "ExitWest" or exit.name == "ExitEast":
			wall.z_as_relative = false
			wall.z_index = room.z_index + 1
			
			var bottom_half = wall.get_node_or_null("Wall/TopHalf/BottomHalf")
			if bottom_half:
				bottom_half.z_as_relative = false
				bottom_half.z_index = room.z_index
		print("Wall placed on ", room.name, " / ", exit.name)
	

func get_bounds_rect(node: Node2D, origin := Vector2.INF) -> Rect2:
	var room_origin := origin if origin.is_finite() else node.global_position
	var shape_node := node.get_node_or_null("Area2D/CollisionShape2D") as CollisionShape2D
	if shape_node != null and shape_node.shape is RectangleShape2D:
		var size: Vector2 = shape_node.shape.size
		var area := node.get_node("Area2D") as Node2D
		var center := area.position + shape_node.position
		return Rect2(room_origin + center - size * 0.5, size)
	return Rect2(room_origin, Vector2(240, 240))

func overlaps_existing(rect: Rect2) -> bool:
	rect = rect.grow(-4)
	for existing in rooms:
		var existing_rect = get_bounds_rect(existing).grow(-4)
		if rect.intersects(existing_rect):
			return true
	# Also check previously placed corridors if you store them
	return false

func setup_room_gates() -> void:
	for room in rooms:
		var area := room.get_node_or_null("Area2D") as Area2D
		if area == null:
			continue
		var gates := room.get_children().filter(func(node): return node.is_in_group("gate"))
		var enemies := room.get_children().filter(func(node): return node.is_in_group("enemy"))
		for gate in gates:
			gate.set_closed(false)
		if enemies.is_empty():
			continue

		# Waves stay dormant until the player is across the threshold.
		for enemy in enemies:
			enemy.process_mode = Node.PROCESS_MODE_DISABLED
			enemy.hide()
		var split := ceili(enemies.size() * 0.5)
		var encounter := {"started": false, "first_left": split, "remaining": enemies.size()}
		area.body_entered.connect(func(body):
			if not body.is_in_group("player") or encounter.started:
				return
			encounter.started = true
			for gate in gates:
				gate.set_closed(true)
			_show_wave(enemies.slice(0, split))
			if room == boss_arena:
				_show_boss_health(enemies[0])
		)
		for index in enemies.size():
			var enemy := enemies[index] as DungeonEnemy
			enemy.health_component.died.connect(func():
				encounter.remaining -= 1
				if index < split:
					encounter.first_left -= 1
					if encounter.first_left == 0:
						_show_wave(enemies.slice(split))
				if encounter.remaining == 0:
					for gate in gates:
						gate.set_closed(false)
					if room == boss_arena:
						_win_after_boss(enemy)
			, CONNECT_ONE_SHOT)

func _show_wave(wave: Array) -> void:
	for enemy in wave:
		enemy.set_deferred("process_mode", Node.PROCESS_MODE_INHERIT)
		enemy.show()

func _show_boss_health(boss: DungeonBoss) -> void:
	%ForestObjective.hide()
	%BossName.text = boss.boss_name
	%BossHealth.max_value = boss.health_component.max_health
	%BossHealth.value = boss.health_component.current_health
	boss.health_component.health_changed.connect(%BossHealth.set_value)
	%BossHUD.show()

func _win_after_boss(boss: DungeonEnemy) -> void:
	%BossHUD.hide()
	await boss.tree_exited
	if is_inside_tree() and get_tree().current_scene == self:
		GlobalData.finish_run(true)

func spawn_enemies_in_room(room: Node2D, count: int) -> void:
	var markers := room.get_node("SpawnSpot").get_children()
	var roster: Array[PackedScene] = [enemy_scene]
	var extras := additional_enemy_scenes.slice(0, 1) if count == 3 else additional_enemy_scenes
	roster.append_array(extras)
	for index in mini(count, markers.size()):
		var marker: Node2D = markers.pop_at(rng.randi_range(0, markers.size() - 1))
		var enemy := roster[index % roster.size()].instantiate() as Node2D
		enemy.position = room.to_local(marker.global_position)
		room.add_child(enemy)
		enemy.reset_physics_interpolation()
