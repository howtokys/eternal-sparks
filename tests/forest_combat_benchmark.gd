extends SceneTree

# Run headlessly with --fixed-fps 60. Each case starts fresh and uses only its starter.
const DUNGEON := "res://scenes/levels/dungeon/main.tscn"
const NAVIGATION := preload("res://scripts/enemies/room_navigation.gd")
const STEP := 1.0 / 60.0
const LIMIT := 35.0
const MOVEMENT := [&"move_left", &"move_right", &"move_up", &"move_down"]

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var state := root.get_node("GlobalData")
	state.save_path = "user://forest_combat_benchmark.json"
	var label := "benchmark"
	if not OS.get_cmdline_user_args().is_empty():
		label = OS.get_cmdline_user_args()[0]
	print("COMBAT,build,seed,room,weapon,max_hp,max_shield,max_mana,outcome,seconds,damage_taken,mana_spent,empty_seconds,mana_wait_seconds")
	for layout_seed in [6, 16]:
		for room_id: StringName in [&"combat_1", &"combat_2"]:
			for weapon in ["pistol", "spear", "ember_staff"]:
				await measure(state, label, layout_seed, room_id, weapon)
	quit()

func measure(state: Node, label: String, layout_seed: int, room_id: StringName, weapon_id: String) -> void:
	state.start_new_run()
	paused = false
	state.starting_buff_chosen = true
	state.forest_seed = layout_seed
	seed(layout_seed)
	change_scene_to_file(DUNGEON)
	await scene_changed
	var dungeon := current_scene
	var player := state.player as CharacterBody2D
	var encounter = dungeon.encounters[room_id]
	var room := encounter.room as Node2D
	var gun := player.get_node("Gun")
	var weapon := load("res://scripts/weapons/data/%s.tres" % weapon_id) as WeaponData
	player.weapon_slots[0] = weapon
	gun.set_weapon_data(weapon)
	player.get_node("Camera2D").enabled = false
	await physics_frame
	var nav := NAVIGATION.new(player, player.get_node("CollisionShape2D"), 2)
	nav._floors.clear()
	for layer in room.get_children():
		if layer is TileMapLayer and layer.name.to_lower() == "floor":
			nav._floors.append(layer)
	var center: Vector2 = room.get_node("Area2D/CollisionShape2D").global_position
	var spawn := center
	var nearest := INF
	for layer in nav._floors:
		for cell in layer.get_used_cells():
			var point: Vector2 = layer.to_global(layer.map_to_local(cell))
			var distance := center.distance_squared_to(point)
			if distance < nearest and nav._can_stand(point):
				spawn = point
				nearest = distance
	player.global_position = spawn
	player.reset_physics_interpolation()
	dungeon._enter_encounter(player, room_id)
	var caps := [player.health_component.max_health, player.max_shield, player.max_mana]
	var totals := {"mana": 0.0, "damage": 0, "last_mana": player.current_mana,
		"last_shield": player.current_shield, "last_hp": player.health_component.current_health}
	player.mana_stats_changed.connect(func(value: float, _maximum: float):
		totals.mana += maxf(totals.last_mana - value, 0.0)
		totals.last_mana = value
	)
	player.shield_stats_changed.connect(func(value: int, _maximum: int):
		totals.damage += maxi(totals.last_shield - value, 0)
		totals.last_shield = value
	)
	player.health_component.health_changed.connect(func(value: int):
		totals.damage += maxi(totals.last_hp - value, 0)
		totals.last_hp = value
	)
	var empty := 0.0
	var waiting := 0.0
	var elapsed := 0.0
	var outcome := "timeout"
	var shot_clock := 0.0
	for frame in int(LIMIT / STEP):
		await process_frame
		elapsed = (frame + 1) * STEP
		if not is_instance_valid(player) or current_scene != dungeon:
			outcome = "defeated"
			break
		var hp: int = player.health_component.current_health
		if hp <= 0:
			outcome = "defeated"
			break
		if encounter.remaining == 0:
			outcome = "clear"
			break
		var here := player.global_position
		var target := nearest_enemy(encounter.enemies, here)
		if target == null:
			continue
		var goal := target.global_position
		var distance := here.distance_to(goal)
		var melee := weapon.kind == WeaponData.WeaponKind.MELEE
		var reach := 34.0 if melee else 135.0
		var can_attack := distance <= reach and nav.clear_sight(here, goal)
		var direction := Vector2.ZERO
		if not can_attack:
			direction = here.direction_to(nav.next_point(goal, STEP))
		elif distance < (23.0 if melee else 55.0):
			var retreat := here + goal.direction_to(here) * 16.0
			if nav.can_step(here, retreat):
				direction = here.direction_to(retreat)
		move(direction)
		# The headless mouse is stationary. Shift the canvas so normal aiming sees the enemy.
		var canvas := root.canvas_transform
		canvas.origin += canvas.basis_xform(player.get_global_mouse_position() - goal)
		root.canvas_transform = canvas
		shot_clock = maxf(0.0, shot_clock - STEP)
		var cost: float = gun.data.mana_cost
		var dry: bool = cost > 0.0 and player.current_mana + 0.00001 < cost
		if dry:
			empty += STEP
			if can_attack and gun.cooldown_remaining <= STEP:
				waiting += STEP
		if can_attack and shot_clock <= 0.0:
			if distance < 20.0 and player.close_strike_cooldown <= 0.0:
				player.close_strike_aim = goal
			else:
				gun.trigger_pressed(goal)
			# Identical trigger input in both builds, including semi-auto.
			shot_clock = 0.05
	move(Vector2.ZERO)
	print("COMBAT,%s,%d,%s,%s,%d,%d,%d,%s,%.2f,%d,%.2f,%.2f,%.2f" % [
		label, layout_seed, room_id, weapon_id, caps[0], caps[1], caps[2], outcome,
		elapsed, totals.damage, totals.mana, empty, waiting
	])

func nearest_enemy(enemies: Array, here: Vector2) -> Node2D:
	var nearest: Node2D
	var closest := INF
	for foe in enemies:
		if not is_instance_valid(foe) or not foe.visible or foe.defeated:
			continue
		var distance: float = here.distance_squared_to(foe.global_position)
		if distance < closest:
			closest = distance
			nearest = foe
	return nearest

func move(direction: Vector2) -> void:
	var weights := [-direction.x, direction.x, -direction.y, direction.y]
	for index in MOVEMENT.size():
		if weights[index] > 0.15:
			Input.action_press(MOVEMENT[index], weights[index])
		else:
			Input.action_release(MOVEMENT[index])
