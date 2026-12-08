extends SceneTree

const DUNGEON := "res://scenes/levels/dungeon/main.tscn"
const MENU := "res://scenes/ui/Main-Menu.tscn"
const PICKUP := "res://scenes/items/pickup.tscn"
const LOOT := "res://resources/loot/Crate_loot/"
const PLACEMENT := preload("res://scripts/levels/reward_placement.gd")
const WEAPON_LOOT := preload("res://scripts/weapons/weapon_loot.gd")
const CRATE := "res://scenes/props/crate.tscn"

var failed := false

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	failed = failed or not ok

func settle() -> void:
	for frame in 15:
		await physics_frame
	await process_frame

func spawn_potion(room: Node2D, filename: String, point: Vector2) -> Node2D:
	var pickup := (load(PICKUP) as PackedScene).instantiate() as Node2D
	pickup.data = load(LOOT + filename)
	pickup.position = room.to_local(point)
	room.add_child(pickup)
	return pickup

func pickup_count(room: Node2D) -> int:
	return room.get_children().filter(func(node): return node.scene_file_path == PICKUP and not node.is_queued_for_deletion()).size()

func resume_checkpoint(state: Node) -> void:
	change_scene_to_file(MENU)
	await scene_changed
	state.start_new_run()
	current_scene.continue_button.pressed.emit()
	await scene_changed
	await settle()

func run() -> void:
	var state := root.get_node("GlobalData")
	state.save_path = "user://reward_pickup_regression.json"
	state.start_new_run()
	state.starting_buff_chosen = true
	state.forest_seed = 16
	change_scene_to_file(DUNGEON)
	await scene_changed
	await settle()
	var room := current_scene as Node2D
	var player := state.player as CharacterBody2D

	for filename in ["starting_room", "room_1", "room_2", "room_3", "room_4", "room_5"]:
		var template := (load("res://scenes/levels/dungeon/%s.tscn" % filename) as PackedScene).instantiate() as Node2D
		# The entrance player also registers itself in GlobalData on ready.
		var preview_player := template.get_node_or_null("Player")
		if preview_player != null:
			preview_player.free()
		root.add_child(template)
		var placer := PLACEMENT.new(template, room.get_bounds_rect(template))
		var fallback: Vector2 = template.get_node("RewardFallback").global_position
		check(placer.is_safe(fallback), "%s has a safe authored reward fallback" % filename)
		for hazard in get_nodes_in_group("reward_hazard"):
			if template.is_ancestor_of(hazard):
				check(not placer.is_safe(hazard.global_position - Vector2(0, 27)), "%s rejects the %s approach" % [filename, hazard.name])
		placer.interior = Rect2(fallback + PLACEMENT.FOOTPRINT.position, Vector2(30, 56))
		check(placer.choose(Vector2.INF) == fallback, "%s uses its marker when grid candidates are blocked" % filename)
		template.free()

	var start := player.global_position
	var health := spawn_potion(room, "health_potion_normal.tres", start)
	var mana := spawn_potion(room, "mana_potion_normal.tres", start + Vector2(26, 0))
	await settle()
	check(health.global_position.is_equal_approx(start) and mana.global_position.is_equal_approx(start + Vector2(26, 0)),
		"full stats leave touching and nearby potions in place")
	spawn_potion(room, "health_potion_normal.tres", start)
	spawn_potion(room, "mana_potion_normal.tres", start + Vector2(26, 0))
	player.health_component.take_damage(1)
	player._set_mana(player.max_mana - 1.0, player.max_mana)
	player.mana_regen_delay = 3.0
	await settle()
	await settle()
	check(player.health_component.current_health == player.health_component.max_health
		and is_equal_approx(player.current_mana, player.max_mana) and pickup_count(room) == 2,
		"overlapping potions recheck eligibility and only one per stat is consumed for partial recovery")
	check(state.save_game(), "saves while unused potions are still on the floor")
	await resume_checkpoint(state)
	room = current_scene
	player = state.player
	check(pickup_count(room) == 2, "Continue restores the uncollected potions without using them")
	player.health_component.take_damage(1)
	player._set_mana(player.max_mana - 1.0, player.max_mana)
	player.mana_regen_delay = 3.0
	await settle()
	await settle()
	check(pickup_count(room) == 0, "restored potions can still be collected without pressing E")

	var encounter = room.encounters[&"combat_1"]
	room._enter_encounter(player, &"combat_1")
	player.health_component.take_damage(1)
	player._set_mana(player.max_mana - 10.0, player.max_mana)
	player.mana_regen_delay = 3.0
	var behind_player := player.global_position - Vector2(24, 0)
	var combat_health := spawn_potion(room, "health_potion_normal.tres", behind_player)
	var combat_mana := spawn_potion(room, "mana_potion_normal.tres", behind_player)
	var before_move := player.global_position
	Input.action_press(&"move_right")
	await settle()
	Input.action_release(&"move_right")
	check(player.global_position.x - before_move.x > 28.0 and room.has_active_encounter()
		and not is_instance_valid(combat_health) and not is_instance_valid(combat_mana)
		and player.health_component.current_health == player.health_component.max_health
		and is_equal_approx(player.current_mana, player.max_mana),
		"health and mana potions catch a running player while an encounter is active")
	for enemy in encounter.enemies:
		enemy.take_damage(999)
	await settle()
	var chest := encounter.room.get_node("Chest") as Node2D
	var weapon_id: String = chest.drop.weapon_data.id
	var moved_from: Vector2 = encounter.room.get_node("ExitWest").position
	chest._open()
	await settle()
	state.save_game()
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(state.save_path))
	saved.forest_progress.rooms.combat_1.position = [moved_from.x, moved_from.y]
	var old_drop: Vector2 = room.to_local(encounter.room.to_global(moved_from) + chest.PICKUP_OFFSET)
	for record in saved.forest_progress.drops:
		if record.kind == "weapon" and record.id == weapon_id:
			record.position = [old_drop.x, old_drop.y]
	var file := FileAccess.open(state.save_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(saved))
	file.close()
	await resume_checkpoint(state)
	room = current_scene
	chest = room.encounters[&"combat_1"].room.get_node("Chest")
	var expected: Vector2 = chest.global_position + chest.PICKUP_OFFSET
	var weapon_drops := room.get_children().filter(func(node): return node.scene_file_path == PICKUP)
	check(chest.is_open and chest.drop.weapon_data.id == weapon_id and not chest.position.is_equal_approx(moved_from),
		"Continue relocates an unsafe chest and preserves its open state and loot")
	check(weapon_drops.size() == 1 and weapon_drops[0].data.weapon_data.id == weapon_id
		and weapon_drops[0].global_position.is_equal_approx(expected), "the uncollected weapon moves with the chest exactly once")
	player = state.player
	player.global_position = expected
	player.reset_physics_interpolation()
	await settle()
	check(is_instance_valid(weapon_drops[0]), "weapons stay on the ground when touched")
	var interact := InputEventAction.new()
	interact.action = &"interact"
	interact.pressed = true
	Input.parse_input_event(interact)
	await settle()
	check(not is_instance_valid(weapon_drops[0]), "E still picks up the weapon in reach")
	test_crate_rolls()
	await test_crate_checkpoint(state)
	quit(1 if failed else 0)

func test_crate_rolls() -> void:
	const SAMPLES := 100000
	var crate := (load(CRATE) as PackedScene).instantiate()
	var loot := load("res://scripts/props/crate_loot.gd")
	var tiers := {}
	for tier in WEAPON_LOOT.POOLS.size():
		for weapon in WEAPON_LOOT.POOLS[tier]:
			tiers[weapon] = tier
	for level in range(4):
		seed(617 + level)
		var counts: Array[int] = [0, 0, 0]
		var potions := 0
		var unexpected := 0
		for roll in SAMPLES:
			var drop: ItemData = loot.roll(level, crate.possible_loot)
			if drop == null:
				continue
			if tiers.has(drop.weapon_data):
				counts[tiers[drop.weapon_data]] += 1
			elif crate.possible_loot.has(drop) and drop.weapon_data == null:
				potions += 1
			else:
				unexpected += 1
		var brown := counts[0] * 100.0 / SAMPLES
		var blue := counts[1] * 100.0 / SAMPLES
		var gold := counts[2] * 100.0 / SAMPLES
		check(absf(brown - (15.0 + level) * 0.97) <= 0.4 and absf(blue - 7.0 * 0.97) <= 0.4
			and absf(gold - 5.0 * 0.97) <= 0.4 and potions > 0 and unexpected == 0,
			"crate rolls at Looting %d: %.2f%% Brown, %.2f%% Blue, %.2f%% Gold, with potion fallback" %
			[level, brown, blue, gold])
	crate.free()

func test_crate_checkpoint(state: Node) -> void:
	var dungeon := current_scene as Node2D
	var crate: Node2D
	var path: NodePath
	for candidate_path in dungeon.crate_paths:
		var candidate := dungeon.get_node_or_null(candidate_path)
		if candidate != null and candidate.scene_file_path == CRATE:
			crate = candidate
			path = candidate_path
			break
	check(crate != null, "the generated dungeon contains a breakable crate")
	if crate == null:
		return
	var position := crate.get_node("Sprite2D").global_position as Vector2
	# This seed produces a weapon through the real break and debris path.
	seed(5)
	crate.break_from_impact()
	crate.break_from_impact()
	await settle()
	var drops := weapons_at(dungeon, position)
	check(drops.size() == 1, "breaking the same crate twice leaves exactly one uncollected weapon")
	if drops.size() != 1:
		return
	var weapon_id: String = drops[0].data.weapon_data.id
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(state.save_path))
	check(saved.forest_progress.broken_crates.has(String(path)), "breaking a crate requests a checkpoint")
	check(state.save_game(), "the run saves with the crate weapon still on the ground")
	await resume_checkpoint(state)
	dungeon = current_scene
	drops = weapons_at(dungeon, position)
	check(dungeon.get_node_or_null(path) == null, "the crate stays broken on Continue")
	check(drops.size() == 1 and drops[0].data.weapon_data.id == weapon_id,
		"Continue restores the same uncollected crate weapon at its original position")

func weapons_at(dungeon: Node2D, position: Vector2) -> Array[Node]:
	return dungeon.get_children().filter(func(node):
		return node.scene_file_path == PICKUP and node.data != null and node.data.weapon_data != null \
			and node.global_position.is_equal_approx(position))
