extends SceneTree

# Run with godot --headless --path . --script tests/forest_run_regression.gd.

const FOREST := "res://scenes/levels/dungeon/main.tscn"
const PICKUP := "res://scenes/items/pickup.tscn"
const MENU := "res://scenes/ui/Main-Menu.tscn"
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

func move_player(unit: CharacterBody2D, point: Vector2) -> void:
	unit.global_position = point
	unit.reset_physics_interpolation()
	for i in range(6):
		await physics_frame
	await process_frame

func interact() -> void:
	var event := InputEventAction.new()
	event.action = &"interact"
	event.pressed = true
	root.push_input(event)
	await process_frame
	await process_frame

func clear_encounter(room: Node2D) -> void:
	var enemies := room.get_children().filter(func(n): return n.is_in_group("enemy"))
	for enemy in enemies.filter(func(n): return n.visible):
		enemy.take_damage(999)
	for enemy in enemies.filter(func(n): return not n.defeated):
		enemy.take_damage(999)
	await process_frame
	await process_frame

func atlases_in_use(floor: Node2D) -> Dictionary:
	var atlases := {}
	for layer in floor.find_children("*", "TileMapLayer", true, false):
		var tiles: TileSet = layer.tile_set
		if tiles == null:
			continue
		for index in tiles.get_source_count():
			var source := tiles.get_source(tiles.get_source_id(index)) as TileSetAtlasSource
			if source != null and source.texture != null:
				atlases[source.texture.resource_path.get_file()] = true
	return atlases

func shop_entrance(floor: Node2D) -> Marker2D:
	for marker in floor.shop_room.get_children():
		if marker is Marker2D and marker.name.begins_with("Exit") and floor.used_exits.has(marker):
			return marker
	return null

func shop_entrance_is_blocked(floor: Node2D, entrance: Marker2D) -> bool:
	var point := entrance.global_position
	var to_shop := point.direction_to(floor.shop_room.get_node("TraderSpawn").global_position)
	var query := PhysicsRayQueryParameters2D.create(point - to_shop * 24.0, point + to_shop * 24.0, 2)
	return not floor.get_world_2d().direct_space_state.intersect_ray(query).is_empty()

func verify_shop_layout(floor: Node2D, number: int, layout_seed: int) -> void:
	var shop: Node2D = floor.shop_room
	var last: Node2D = floor.encounters[StringName("combat_%d" % floor.config.enemy_counts.size())].room
	check(is_instance_valid(shop) and is_instance_valid(floor.shop_door) and floor.shop_door.get_parent() == last,
		"floor %d seed %d attaches the shop to the final combat room" % [number, layout_seed])
	if not is_instance_valid(shop):
		return
	var entrance := shop_entrance(floor)
	var bounds: Rect2 = floor._floor_bounds(shop)
	var fits := true
	for section in floor.rooms + floor.approach_corridors.values():
		if section != shop and section != last and bounds.intersects(floor._floor_bounds(section)):
			fits = false
	var shop_atlases := atlases_in_use(shop)
	check(fits and not shop_atlases.is_empty() and shop_atlases == atlases_in_use(last) and entrance != null,
		"floor %d seed %d has a themed shop with a clear footprint" % [number, layout_seed])
	if entrance != null:
		check(floor.shop_door.is_closed and shop_entrance_is_blocked(floor, entrance),
			"floor %d seed %d has a physical lock at the shop entrance" % [number, layout_seed])

func audit_route(floor: Node2D, destination := Vector2.INF) -> bool:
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
	var end := point_key(destination if destination.is_finite() else floor.boss_arena.get_node("BossSpawn").global_position)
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
	create_timer(55.0).timeout.connect(func():
		push_error("Forest run regression timed out.")
		quit(1)
	)
	var state := root.get_node("GlobalData")
	var profile := root.get_node("PlayerProfile")
	state.save_path = "user://forest_route_test.json"
	change_scene_to_file(MENU)
	await scene_changed
	var menu_audio := root.get_node("Audio") as AudioStreamPlayer
	check(menu_audio.stream.resource_path.ends_with("/portal_at_rest.wav") and menu_audio.playing
		and menu_audio.stream.loop_mode == AudioStreamWAV.LOOP_FORWARD, "the main menu plays the looping portal theme")
	await process_frame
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
		check(floor.encounters[&"combat_1"].room == floor.rooms[1]
			and floor.encounters[&"combat_3"].room == floor.rooms[3]
			and floor.encounters[&"boss"].room == floor.boss_arena, "seed %s assigns stable progression IDs" % seed_value)
		headings[Vector2i(signf(direction.x),0) if absf(direction.x) > absf(direction.y) else Vector2i(0, signf(direction.y))] = true
		check(audit_route(floor), "Seed %s has a continuous collision-free route from entrance to boss" % seed_value)
		verify_shop_layout(floor, 1, seed_value)
	check(headings.size() == 4, "tested all four corridor directions")
	var floor := current_scene as Node2D
	var unit := state.player as CharacterBody2D
	var first: Node2D = floor.rooms[1]
	var dormant: Node = floor.encounters[&"combat_1"].enemies[0]
	var full_health: int = dormant.health_component.current_health
	dormant.take_damage(999)
	check(dormant.health_component.current_health == full_health and unit.active_boss() == null,
		"dormant encounters cannot take damage or be targeted as the active boss")
	await move_player(unit, first.get_node("Area2D/CollisionShape2D").global_position)
	var gates := first.get_children().filter(func(n): return n.is_in_group("gate"))
	var foes := first.get_children().filter(func(n): return n.is_in_group("enemy"))
	check(gates.all(func(g): return g.is_closed) and foes.any(func(e): return e.visible) and foes.any(func(e): return not e.visible), "entry locks gates and enables only wave one")
	unit.buff_manager.add_buff(load("res://scripts/Buffs/life.tres"))
	unit.health_component.take_damage(2)
	var injured_health: int = unit.health_component.current_health
	for e in foes.filter(func(foe): return foe.visible):
		e.take_damage(999)
	check(foes.back().visible, "last enemy of wave one starts wave two")
	check(unit.health_component.current_health == injured_health, "Life waits until all waves are cleared")
	for e in foes:
		if not e.defeated:
			e.take_damage(999)
	check(gates.all(func(g): return not g.is_closed), "clearing wave two opens the gates")
	check(unit.health_component.current_health == injured_health + 1, "Life heals once after the whole room is cleared")
	await process_frame
	await process_frame
	var chest := first.get_node_or_null("Chest") as Node2D
	check(chest != null and not chest.is_open and floor.encounters[&"combat_1"].phase == floor.Phase.CLEARED,
		"clearing the first combat room gives an unclaimed chest")
	if chest != null:
		await move_player(unit, chest.global_position + Vector2(-18, 0))
		var is_pickup := func(node): return node.scene_file_path == PICKUP
		var before_pickups := floor.get_children().filter(is_pickup).size()
		await interact()
		check(chest.is_open and floor.encounters[&"combat_1"].phase == floor.Phase.CLAIMED, "opening the chest claims the room reward")
		var pickups := floor.get_children().filter(is_pickup).size()
		await interact()
		check(pickups == before_pickups + 1 and floor.get_children().filter(is_pickup).size() == pickups,
			"the chest creates exactly one pickup across repeated interactions")

	var final_combat: Node2D = floor.encounters[&"combat_3"].room
	var shop_room: Node2D = floor.shop_room
	check(floor.shop_door.is_closed and shop_room.get_node_or_null("ForestTrader") == null,
		"the side shop starts closed before the final encounter")
	await move_player(unit, final_combat.get_node("Area2D/CollisionShape2D").global_position)
	for enemy in floor.encounters[&"combat_3"].enemies.filter(func(foe): return foe.visible):
		enemy.take_damage(999)
	check(floor.shop_door.is_closed, "the shop door stays closed between combat waves")
	await clear_encounter(final_combat)
	var trader := shop_room.get_node_or_null("ForestTrader") as Node2D
	check(trader != null and not floor.shop_door.is_closed, "the last wave unlocks the side room and its trader")
	if trader != null:
		await physics_frame
		check(not shop_entrance_is_blocked(floor, shop_entrance(floor)) and audit_route(floor, trader.global_position + Vector2(0, 18)),
			"the opened doorway has a continuous walkable route to the trader's counter")
		var body := trader.get_node("MerchantBody") as StaticBody2D
		var feet := unit.get_node("CollisionShape2D") as CollisionShape2D
		await move_player(unit, unit.global_position + body.global_position + Vector2(0, 28) - feet.global_position)
		Input.action_press(&"move_up")
		for step in 19:
			await physics_frame
		Input.action_release(&"move_up")
		var contact := unit.get_last_slide_collision()
		check(contact != null and contact.get_collider() == body and feet.global_position.y > body.global_position.y,
			"walking toward the trader stops at their collision body")
		var before_shop := unit.global_position
		await interact()
		check(paused and is_instance_valid(floor.shop_menu) and floor.shop_menu.visible, "trader opens the existing shop panel")
		check(menu_audio.stream == floor.config.music and menu_audio.playing and not menu_audio.stream_paused,
			"the shop panel keeps the exploration track playing")
		if is_instance_valid(floor.shop_menu):
			check(floor.shop_menu.mysterious_tab.visible and floor.shop_menu.pacts.map(func(offer): return offer.buff.buff_id)
				== [&"movement_surge", &"arcane_pact"], "Forest Trader offers Movement Surge and Arcane Pact")
			unit.health_component.take_damage(2)
			state.add_money(75)
			var before_balance: int = state.money
			var before_health: int = unit.health_component.current_health
			var potion: Resource = floor.shop_menu.regular_items[0]
			for button in floor.shop_menu.offers:
				if floor.shop_menu.offers[button] == potion:
					button.pressed.emit()
					break
			check(state.money == before_balance - potion.price() and unit.health_component.current_health > before_health,
				"the Forest Trader purchase spends coins and restores health")
			for button in floor.shop_menu.offers:
				if floor.shop_menu.offers[button].weapon != null:
					button.pressed.emit()
					check(button.disabled and button.text == "Sold out", "buying the trader's weapon marks it sold out")
					break
			floor.shop_menu.request_back()
			check(not paused and current_scene == floor and unit.global_position.is_equal_approx(before_shop)
				and floor.encounters[&"combat_1"].phase == floor.Phase.CLAIMED and is_instance_valid(chest) and chest.is_open,
				"closing the shop preserves the floor, player position, and opened reward chest")

	if floor.encounters.has(&"branch"):
		var branch: Node2D = floor.encounters[&"branch"].room
		await move_player(unit, branch.get_node("Area2D/CollisionShape2D").global_position)
		await clear_encounter(branch)
		var picker := floor.get_node_or_null("LevelUI/PauseLayer/BuffSelection") as Control
		check(picker != null and picker.dungeon_reward and paused, "optional branch clear opens a dungeon-owned buff choice")
		if is_instance_valid(picker):
			picker.select_buff(picker.choices[0])
			await picker.tree_exited
			check(floor.encounters[&"branch"].phase == floor.Phase.CLAIMED and state.clear_rewards.is_empty(),
				"choosing the buff claims only that room's reward")

	var saved_seed: int = state.forest_seed
	var layout: Array = floor.rooms.map(func(room): return [room.scene_file_path, room.position])
	var saved_shop_position: Vector2 = trader.global_position + Vector2(0, 8)
	await move_player(unit, saved_shop_position)
	unit.health_component.take_damage(1)
	state.save_game()
	var safe_stats: Dictionary = floor.floor_stats()
	var saved_balance: int = state.money
	var saved_health: int = unit.health_component.current_health
	var saved_buffs: Array = unit.buff_manager.capture_run_buffs()
	var checkpoint := FileAccess.get_file_as_string(state.save_path)
	var second: Node2D = floor.encounters[&"combat_2"].room
	await move_player(unit, second.get_node("Area2D/CollisionShape2D").global_position)
	check(floor.encounters[&"combat_2"].phase == floor.Phase.FIGHTING, "entered an unfinished fight before quitting")
	floor.encounters[&"combat_2"].enemies[0].take_damage(999)
	check(floor.floor_stats().enemies == safe_stats.enemies + 1, "partial wave kill is counted during combat")
	state.add_money(333)
	state.save_game()
	check(FileAccess.get_file_as_string(state.save_path) == checkpoint, "quitting during combat preserves the previous safe checkpoint")

	change_scene_to_file(MENU)
	await scene_changed
	state.start_new_run()
	current_scene.continue_button.pressed.emit()
	await scene_changed
	floor = current_scene as Node2D
	unit = state.player as CharacterBody2D
	for i in range(6):
		await physics_frame
	check(state.forest_seed == saved_seed and floor.rooms.map(func(room): return [room.scene_file_path, room.position]) == layout,
		"Continue rebuilds the same seed and room layout from disk")
	var restored_stats: Dictionary = floor.floor_stats()
	check(restored_stats.rooms == safe_stats.rooms and restored_stats.enemies == safe_stats.enemies
		and restored_stats.coins == safe_stats.coins and restored_stats.seconds + 0.0001 >= safe_stats.seconds
		and restored_stats.seconds < safe_stats.seconds + 1.0, "Continue restores the safe floor counters and elapsed time")
	check(unit.global_position.distance_to(saved_shop_position) < 2.0 and state.money == saved_balance
		and unit.health_component.current_health == saved_health and unit.buff_manager.capture_run_buffs() == saved_buffs
		and unit.weapon_slots[1] != null and unit.weapon_slots[1].id == "shotgun",
		"Continue restores safe position, coins, health, buffs, and the purchased weapon")
	var restored_chest: Node = floor.encounters[&"combat_1"].room.get_node_or_null("Chest")
	check(is_instance_valid(restored_chest) and restored_chest.is_open
		and floor.encounters[&"combat_1"].phase == floor.Phase.CLAIMED
		and floor.encounters[&"combat_1"].enemies.is_empty()
		and floor.get_children().filter(func(node): return node.scene_file_path == PICKUP).size() == 1
		and floor.encounters[&"combat_2"].phase == floor.Phase.UNENTERED,
		"Continue restores cleared rooms, the opened chest and its one uncollected weapon")
	await interact()
	var sold_out := false
	if is_instance_valid(floor.shop_menu):
		for button in floor.shop_menu.offers:
			if floor.shop_menu.offers[button].weapon != null:
				sold_out = button.disabled and button.text == "Sold out"
				break
		floor.shop_menu.request_back()
	check(sold_out, "Continue preserves sold-out trader stock")
	check(not floor.shop_door.is_closed and floor.shop_room.has_node("ForestTrader"),
		"Continue keeps the shop door unlocked and the trader in the side room")

	var run_rooms := 0
	var run_enemies := 0
	var run_coins := 0
	var run_seconds := 0.0
	for number in range(1, 4):
		var audio := root.get_node("Audio") as AudioStreamPlayer
		check(audio.stream == floor.config.music and audio.stream.loop_mode == AudioStreamWAV.LOOP_FORWARD,
			"floor %d starts its looping exploration music" % number)
		var expected_name: String = ["Dark Knight", "Goblin Giant", "Zombie Man"][number - 1]
		var atlases := atlases_in_use(floor)
		var ice := atlases.has("Ice_tileset.png")
		var forest := atlases.has("Forest_titlesset.png")
		check((number != 1) == ice and (number != 2) == forest, "floor %d applies its configured tilesets" % number)
		check(floor.config.enemy_counts.size() == (3 if number == 1 else 4)
			and floor.encounters.has(&"branch") == (number != 3), "floor %d has its configured combat route" % number)
		var pacts: Array = [[&"movement_surge", &"arcane_pact"], [&"iron_bargain", &"spike_guard"], [&"meteor"]][number - 1]
		check(floor.config.shop_pacts.map(func(offer): return offer.buff.buff_id) == pacts,
			"floor %d defines its campaign pacts" % number)
		if number > 1:
			check(audit_route(floor), "floor %d has a collision-free route to the boss" % number)
		if number == 3:
			unit.buff_manager.add_buff(load("res://scripts/Buffs/meteor.tres"))
			unit.tick_run_buffs(15)
			check(unit.meteor_remaining == unit.METEOR_PERIOD, "campaign Meteor waits for an active fight")

		await move_player(unit, floor.boss_arena.get_node("BossSpawn").global_position + Vector2(-42, 0))
		var boss: CharacterBody2D = floor.floor_boss
		var bar := floor.get_node("%BossHealth") as ProgressBar
		check(bar.is_visible_in_tree() and boss.visible and boss.boss_name == expected_name,
			"floor %d activates %s and its health bar" % [number, expected_name])
		check(audio.stream == floor.config.boss_music and audio.stream.loop_mode == AudioStreamWAV.LOOP_FORWARD,
			"floor %d switches to its boss music" % number)
		if number == 3:
			var previous: float = unit.meteor_remaining
			unit.tick_run_buffs(1)
			check(is_equal_approx(unit.meteor_remaining, previous - 1.0), "campaign Meteor charges during a boss fight")
		boss.take_damage(3)
		check(bar.value == boss.health_component.current_health, "boss bar updates from damage")
		unit.health_component.current_health = 3
		unit._set_mana(10.0, unit.max_mana)
		unit._set_shield(1, unit.max_shield)
		var pre_boss: Dictionary = floor.floor_stats()
		state.add_money(17)
		check(state.try_spend_money(5) and floor.floor_stats().coins == pre_boss.coins + 17,
			"spending does not reduce coins earned")
		var gems_before: int = profile.gems
		boss.take_damage(999)
		check(profile.gems == gems_before + number + 1, "boss %d immediately banks its gem reward" % number)
		check(audio.stream == (floor.config.music if number < 3 else null),
			"floor %d leaves boss music for its post-fight rewards" % number)
		if number < 3:
			var picker: Control
			for i in range(75):
				await process_frame
				picker = floor.get_node_or_null("LevelUI/PauseLayer/BuffSelection")
				if picker != null:
					break
			check(is_instance_valid(picker) and paused, "floor %d boss offers a buff before descending" % number)
			check(audio.stream == floor.config.music and audio.playing and not audio.stream_paused,
				"floor %d exploration music continues during boss reward selection" % number)
			if not is_instance_valid(picker):
				quit(1)
				return
			picker.select_buff(picker.choices[0])
			var buffs: Array = unit.buff_manager.capture_run_buffs()
			await picker.tree_exited
			for i in range(3):
				await process_frame
			var coins: int = state.money
			var health_at_descent: int = unit.health_component.current_health
			var summary: Control = floor.floor_summary
			if not is_instance_valid(summary):
				check(false, "floor clear opens the summary")
				quit(1)
				return
			var stats: Dictionary = summary.stats
			run_rooms += int(stats.rooms)
			run_enemies += int(stats.enemies)
			run_coins += int(stats.coins)
			run_seconds += float(stats.seconds)
			check(current_scene == floor and paused and stats.rooms == pre_boss.rooms + 1
				and stats.enemies == pre_boss.enemies + 1 and stats.coins >= pre_boss.coins + 17,
				"floor summary waits for Descend and counts the boss arena and boss exactly once")
			check(summary.get_node("%RunStats").get_node("%Enemies").text == str(stats.enemies)
				and summary.get_node("%RunStats").get_node("%Coins").text == str(stats.coins),
				"floor summary displays the recorded enemy and coin totals")
			summary.get_node("%MainMenu").pressed.emit()
			await scene_changed
			state.start_new_run()
			current_scene.continue_button.pressed.emit()
			await scene_changed
			check(profile.gems == gems_before + number + 1, "Continue keeps the boss reward banked without granting it again")
			floor = current_scene as Node2D
			unit = state.player as CharacterBody2D
			summary = floor.floor_summary
			var resumed: Dictionary = floor.floor_stats()
			check(is_instance_valid(summary) and paused and floor.floor_number == number
				and resumed.rooms == stats.rooms and resumed.enemies == stats.enemies and resumed.coins == stats.coins
				and is_equal_approx(resumed.seconds, stats.seconds) and not is_instance_valid(floor.floor_boss)
				and unit.buff_manager.capture_run_buffs() == buffs,
				"Continue reopens the summary without replaying the boss or applying its buff twice")
			if number == 1:
				var valid_save_path: String = state.save_path
				state.save_path = "user://missing_checkpoint_folder/summary.json"
				summary.get_node("%Descend").pressed.emit()
				check(current_scene == floor and paused and summary.get_node("%Error").visible
					and state.dungeon_floor == number, "failed transition save keeps the summary open for retry")
				state.save_path = valid_save_path
			summary.get_node("%Descend").pressed.emit()
			await scene_changed
			floor = current_scene as Node2D
			unit = state.player as CharacterBody2D
			check(floor.floor_number == number + 1 and unit.health_component.current_health == health_at_descent
				and unit.current_shield == unit.max_shield and unit.current_mana == unit.max_mana
				and unit.weapon_slots[1].id == "shotgun" and unit.buff_manager.capture_run_buffs() == buffs
				and state.money == coins and state.is_shop_stock_sold(&"forest.1.shotgun"),
				"descent preserves the build and refills only shield and mana")
			for i in range(3):
				await process_frame
			var descent_layout: Array = floor.rooms.map(func(room): return [room.scene_file_path, room.position])
			change_scene_to_file(MENU)
			await scene_changed
			state.start_new_run()
			current_scene.continue_button.pressed.emit()
			await scene_changed
			floor = current_scene as Node2D
			unit = state.player as CharacterBody2D
			check(floor.floor_number == number + 1 and floor.rooms.map(func(room): return [room.scene_file_path, room.position]) == descent_layout
				and unit.weapon_slots[1].id == "shotgun", "Continue restores the next floor and its layout")
			check(floor.floor_stats().rooms == 0 and floor.floor_stats().enemies == 0 and floor.floor_stats().coins == 0
				and floor.completed_stats.rooms == run_rooms and floor.completed_stats.enemies == run_enemies
				and floor.completed_stats.coins == run_coins
				and is_equal_approx(floor.completed_stats.seconds, run_seconds),
				"Continue after descent preserves the completed totals exactly once and starts fresh floor counters")
			for i in range(3):
				await physics_frame
		else:
			await scene_changed
			check(current_scene.scene_file_path.ends_with("forest_victory.tscn") and not FileAccess.file_exists(state.save_path),
				"third boss opens final victory and retires the checkpoint")
			check(state.victory_stats.rooms == run_rooms + pre_boss.rooms + 1
				and state.victory_stats.enemies == run_enemies + pre_boss.enemies + 1
				and state.victory_stats.coins >= run_coins + pre_boss.coins + 17
				and is_equal_approx(state.victory_stats.seconds, run_seconds + pre_boss.seconds)
				and current_scene.get_node("%RunStats").get_node("%TimeLabel").text == "Run time",
				"victory displays the combined totals from all three floors")
	current_scene.get_node("%Restart").pressed.emit()
	await scene_changed
	check(current_scene.scene_file_path == FOREST and not state.starting_buff_chosen and paused, "Run Again starts a new Forest run with the starter picker")
	await test_combat_economy(state)
	await test_clear_shop_checkpoint(state)
	await test_later_floor_shops(state)
	DirAccess.remove_absolute(state.save_path)
	quit(1 if failed else 0)

func test_clear_shop_checkpoint(state: Node) -> void:
	await process_frame
	change_scene_to_file(MENU)
	await scene_changed
	var legacy := {
		"scene": FOREST, "forest_seed": 16, "health": 6, "starting_buff_chosen": true,
		"sold_shop_stock": {"forest.1.shotgun": true},
		"forest_progress": {"floor": 1, "rooms": {"combat_3": {"phase": 3, "position": [120, 120]}}},
	}
	var file := FileAccess.open(state.save_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(legacy))
	file.close()
	state.start_new_run()
	current_scene.continue_button.pressed.emit()
	await scene_changed
	await physics_frame
	await process_frame
	var floor := current_scene as Node2D
	var unit := state.player as CharacterBody2D
	var trader := floor.shop_room.get_node_or_null("ForestTrader") as Node2D
	check(not floor.shop_door.is_closed and not shop_entrance_is_blocked(floor, shop_entrance(floor))
		and trader != null and floor.encounters[&"combat_3"].enemies.is_empty(),
		"an old cleared checkpoint opens the side shop without respawning combat")
	if trader == null:
		return
	await move_player(unit, trader.global_position + Vector2(0, 8))
	await interact()
	var sold_out := false
	if is_instance_valid(floor.shop_menu):
		for button in floor.shop_menu.offers:
			if floor.shop_menu.offers[button].weapon != null:
				sold_out = button.disabled and button.text == "Sold out"
		floor.shop_menu.request_back()
	check(sold_out, "a sale from before the shop moved stays sold out")

func test_later_floor_shops(state: Node) -> void:
	for number in [2, 3]:
		for layout_seed in [1, 2, 5, 6, 11, 16]:
			await process_frame
			state.start_new_run()
			state.starting_buff_chosen = true
			state.dungeon_floor = number
			state.forest_seed = layout_seed
			change_scene_to_file(FOREST)
			await scene_changed
			await physics_frame
			await physics_frame
			var floor := current_scene as Node2D
			verify_shop_layout(floor, number, layout_seed)
			check(audit_route(floor), "floor %d seed %d can reach the boss past the locked shop" % [number, layout_seed])
			var final: Node2D = floor.encounters[StringName("combat_%d" % floor.config.enemy_counts.size())].room
			var unit := state.player as CharacterBody2D
			await move_player(unit, final.get_node("Area2D/CollisionShape2D").global_position)
			await clear_encounter(final)
			await physics_frame
			var trader := floor.shop_room.get_node_or_null("ForestTrader") as Node2D
			check(trader != null and not floor.shop_door.is_closed
				and not shop_entrance_is_blocked(floor, shop_entrance(floor)),
				"floor %d seed %d unlocks a walk-in shop after the last wave" % [number, layout_seed])
			if layout_seed == 16 and trader != null:
				await move_player(unit, trader.global_position + Vector2(0, 8))
				await interact()
				var audio := root.get_node("Audio") as AudioStreamPlayer
				check(paused and audio.stream == floor.config.music and audio.playing and not audio.stream_paused,
					"floor %d shop continues its exploration loop while open" % number)
				if is_instance_valid(floor.shop_menu):
					floor.shop_menu.request_back()

func test_combat_economy(state: Node) -> void:
	var player := state.player as CharacterBody2D
	check(player.health_component.max_health == 6 and player.max_shield == 3 and player.max_mana == 60,
		"new Forest runs start at 6 HP, 3 shield and 60 mana")
	await process_frame
	await process_frame
	paused = false
	change_scene_to_file(MENU)
	await scene_changed
	var legacy := {
		"scene": FOREST, "forest_seed": 16, "starting_buff_chosen": true,
		"health": 4, "health_sacrifice": 1, "shield": 2, "shield_sacrifice": 1,
		"mana": 40, "base_max_mana": 100, "mana_sacrifice": 20,
		"shield_recharge_remaining": 1.6, "mana_regen_delay": 0.75,
		"buffs": [{"id": "arcane_pact", "level": 1}, {"id": "protection", "level": 1}],
	}
	var file := FileAccess.open(state.save_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(legacy))
	file.close()
	state.start_new_run()
	current_scene.continue_button.pressed.emit()
	await scene_changed
	player = state.player
	check(player.health_component.current_health == 4 and player.health_component.max_health == 5
		and player.current_shield == 1 and player.max_shield == 3
		and is_equal_approx(player.current_mana, 24.0) and player.max_mana == 48
		and player.shield_sacrifice == 1 and player.mana_sacrifice == 12
		and player.buff_manager.get_buff_level(&"arcane_pact") == 1
		and is_equal_approx(player.shield_timer.time_left, 1.6), "Continue scales legacy pools and keeps pacts, buffs and the recharge timer")
	await process_frame
	await process_frame
	check(state.save_game(), "the migrated checkpoint can be saved")
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(state.save_path))
	check(saved.base_max_shield == 3 and saved.base_max_mana == 60 and saved.mana_sacrifice == 12,
		"the next save records the new base caps for future Continue")
	change_scene_to_file(MENU)
	await scene_changed
	state.start_new_run()
	current_scene.continue_button.pressed.emit()
	await scene_changed
	player = state.player
	check(is_equal_approx(player.current_mana, 24.0) and player.current_shield == 1,
		"resuming a migrated checkpoint does not scale resources a second time")

	player.buff_manager.clear_buffs()
	player._set_shield(2, player.max_shield)
	player.take_damage(2)
	check(is_equal_approx(player.shield_timer.time_left, 2.25), "damage resets the shield recharge delay")
	await player.shield_timer.timeout
	check(player.current_shield == 1 and is_equal_approx(player.shield_timer.time_left, 0.9),
		"the shield gives back one point after the pause and schedules the next")
	await player.shield_timer.timeout
	check(player.current_shield == 2 and player.shield_timer.is_stopped(), "shield recharge stops at the cap")

	player._set_mana(2, player.max_mana)
	check(player.use_mana(2.0), "an attack can spend the last available mana")
	player._process(0.69)
	check(is_zero_approx(player.current_mana) and not player.use_mana(2), "mana is dry during the 0.7 second recovery delay")
	player._process(0.26)
	check(is_equal_approx(player.current_mana, 1.0), "mana recovers at four per second after the delay")

	for entry in [["pistol", 1.25], ["shotgun", 4.0], ["auto_rifle", 1.0], ["ember_staff", 1.5], ["laser_gun", 2.0], ["spear", 0.0]]:
		var weapon = load("res://scripts/weapons/data/%s.tres" % entry[0])
		player.set_starting_weapon(weapon)
		player._set_mana(20, player.max_mana)
		var gun = player.gun
		gun.cooldown_remaining = 0.0
		var aim := player.global_position + Vector2(60, 0)
		if entry[0] == "laser_gun":
			gun._aim_at(aim)
			gun.trigger_held = true
			gun._physics_process(0)
			gun._physics_process(0)
		else:
			gun.trigger_pressed(aim)
		check(is_equal_approx(player.current_mana, 20.0 - entry[1]) and player.weapon_slots[0] == weapon,
			"%s charges once per shot, cast or beam damage tick and keeps its saved weapon resource" % entry[0])
		if entry[0] == "laser_gun":
			gun.cooldown_remaining = 0.0
			gun._physics_process(0)
			check(is_equal_approx(player.current_mana, 16.0), "a subsequent laser tick charges once")
		if entry[0] == "spear":
			check(gun.attack_in_progress and gun.data.damage == 3, "Spear is free and hits for three in the campaign")
