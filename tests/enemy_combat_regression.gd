extends SceneTree

# Run headlessly at --fixed-fps 60 so attacks advance through their actual physics frames.
const DUNGEON := "res://scenes/levels/dungeon/main.tscn"
const BOAR := "res://scenes/actors/enemies/boar.tscn"
const BULLET := "res://scenes/combat/bullet.tscn"
const NAVIGATION := preload("res://scripts/enemies/room_navigation.gd")
const STEP := 1.0 / 60.0
const SIZES := [Vector2i(21, 19), Vector2i(23, 21), Vector2i(23, 19)]
var failed := false

func _initialize() -> void:
	call_deferred("run")

func check(works: bool, description: String) -> void:
	failed = failed or not works
	print("PASS " if works else "FAIL ", description)

func settle(frames := 3) -> void:
	for frame in frames:
		await physics_frame
	await process_frame

func move_player(player: CharacterBody2D, feet: Vector2) -> void:
	player.global_position += feet - player.get_node("CollisionShape2D").global_position
	player.reset_physics_interpolation()

func refill(player: CharacterBody2D) -> void:
	player.health_component.heal(99)
	player.restore_shield(99)

func run() -> void:
	var state := root.get_node("GlobalData")
	state.save_path = "user://enemy_combat_regression.json"
	for floor_index in SIZES.size():
		state.start_new_run()
		paused = false
		state.starting_buff_chosen = true
		state.dungeon_floor = floor_index + 1
		state.forest_seed = 16
		change_scene_to_file(DUNGEON)
		await scene_changed
		await settle()
		var dungeon := current_scene
		var player := state.player as CharacterBody2D
		var arena: Node2D = dungeon.boss_arena
		var boss: CharacterBody2D = dungeon.floor_boss
		var center: Vector2 = arena.get_node("BossSpawn").global_position
		var mini: Control = dungeon.find_child("Minimap", true, false)
		var room_floor := arena.get_node("Floor") as TileMapLayer
		check(room_floor.get_used_rect().size == SIZES[floor_index], "%s loads its own larger arena" % boss.boss_name)
		check(not mini._shows_enemy(boss)
			and mini.tiles.get(mini._cell_at(center), true) == false
			and mini.tiles.get(mini._cell_at(room_floor.to_global(room_floor.map_to_local(Vector2i.ZERO))), false),
			"%s minimap includes the larger floor and outer wall, with the dormant boss hidden" % boss.boss_name)
		move_player(player, center + Vector2(58, 12))
		await settle()
		boss.set_physics_process(false)
		boss.player = player
		var encounter = dungeon.encounters[&"boss"]
		check(encounter.gates.size() == 1 and encounter.gates[0].is_closed and mini._shows_enemy(boss),
			"%s gate closes and its minimap marker appears on entry" % boss.boss_name)
		boss.stage = boss.Stage.APPROACH
		for hit in 4:
			boss.receive_weapon_hit(1, "frost", center)
		check(boss.chill_stacks == 1 and not boss.is_frozen()
			and is_equal_approx(boss.chill_movement_scale(), 0.88),
			"%s takes reduced chill while approaching and cannot build to a freeze" % boss.boss_name)

		if floor_index == 0:
			await verify_elements_and_boar(arena, boss, player, center)
		var crates := arena.get_children().filter(func(node): return node.is_in_group("crate"))
		check(crates.size() == [6, 4, 6][floor_index], "%s has its authored breakable cover" % boss.boss_name)
		for broken in [false, true]:
			if broken:
				for crate in crates:
					crate.break_from_impact()
				await settle(18)
				check(crates.all(func(crate): return not is_instance_valid(crate)),
					"%s crates break through the actual crate flow" % boss.boss_name)
			check(connected_escape_lanes(room_floor, player, boss), "%s retains linked entrances and corners with cover %s" %
				[boss.boss_name, "broken" if broken else "intact"])
			var positions := [center, arena.to_global(Vector2(34, center.y - arena.global_position.y)),
				arena.to_global(Vector2(room_floor.get_used_rect().size.x * 16 - 38, 42))]
			for index in positions.size():
				var start: Vector2 = positions[index]
				var inward := start.direction_to(center) if index != 0 else Vector2.RIGHT
				for attack in boss.moves:
					await verify_boss_attack(dungeon, boss, player, start, inward, attack)
		move_player(player, arena.to_global(Vector2(36, 38)))
		boss.global_position = center
		await settle(20)
		var camera := player.get_node("Camera2D") as Camera2D
		check(camera.boss_focus == boss and camera.offset.length() > 0.0
			and camera.offset.length() <= camera.BOSS_MAX_OFFSET + 0.01
			and camera.offset.dot(center - player.global_position) > 0.0,
			"%s camera tracks the boss from a corner and stays within its focus cap" % boss.boss_name)
		boss.take_damage(9999)
		await settle()
		check(not encounter.gates[0].is_closed and not mini._shows_enemy(boss) and camera.boss_focus == null,
			"%s clear opens the gate and removes boss map and camera focus" % boss.boss_name)
	quit(1 if failed else 0)

func verify_elements_and_boar(arena: Node2D, boss: CharacterBody2D, player: CharacterBody2D, center: Vector2) -> void:
	boss.global_position = center + Vector2(0, -80)
	var boar := (load(BOAR) as PackedScene).instantiate() as CharacterBody2D
	arena.add_child(boar)
	boar.global_position = center
	boar.player = player
	boar.set_physics_process(false)
	boar.health_component.set_maximum_health(90)
	boar.health_component.heal(90)
	boar.receive_weapon_hit(1, "burn", center)
	boar._update_weapon_effects(0.4)
	boar.receive_weapon_hit(1, "burn", center)
	var hp: int = boar.health_component.current_health
	boar._update_weapon_effects(0.26)
	check(boar.health_component.current_health == hp - 1 and boar.element_cue.burning
		and boar.element_cue.burn_flash > 0.0, "Ember refreshes the lifetime without adding a tick or resetting its clock")
	boar._update_weapon_effects(1.01)
	check(boar.health_component.current_health == hp - 2, "refreshed burn keeps one damage tick per interval")
	boar._update_weapon_effects(2.0)
	check(not boar.element_cue.burning, "burn embers stop after the effect expires")
	boar.receive_weapon_hit(1, "frost", center)
	check(boar.chill_stacks == 1 and boar.element_cue.chilled == 1 and boar.chill_movement_scale() < 1.0,
		"Frost visibly chills and slows a regular enemy")
	boar.receive_weapon_hit(1, "frost", center)
	check(boar.chill_stacks == 2 and boar.chill_movement_scale() < 0.82, "the second hit adds a visible chill stack")
	boar.receive_weapon_hit(1, "frost", center)
	check(boar.is_frozen() and boar.element_cue.frozen, "three Frost hits briefly freeze the target with a crystal cue")
	boar.receive_weapon_hit(1, "frost", center)
	check(is_equal_approx(boar.freeze_left, boar.FREEZE_DURATION), "Frost cannot refresh the active freeze")
	boar._update_weapon_effects(boar.FREEZE_DURATION)
	boar.receive_weapon_hit(1, "frost", center)
	check(boar.thaw_left > 0.0 and boar.chill_stacks == 0, "thaw immunity prevents immediate re-freezing")
	boar._update_weapon_effects(boar.THAW_IMMUNITY)
	boar.receive_weapon_hit(1, "frost", center)
	check(boar.chill_stacks == 1, "chill can build again after thaw immunity")
	boar._update_weapon_effects(boar.CHILL_DURATION)

	for close in [true, false]:
		refill(player)
		boar.global_position = center
		boar.phase = boar.Phase.HUNT
		move_player(player, center + Vector2(14 if close else 44, 0))
		await settle()
		boar._hunt(STEP)
		check(boar.phase == boar.Phase.WINDUP and boar.biting == close
			and (is_equal_approx(boar.time_left, boar.BITE_WINDUP) if close else boar.warning_length > 0.0),
			"Boar picks the short bite tell at melee range" if close else "Boar picks a charge line at range")
		boar._execute()
		move_player(player, center + Vector2(14, 0))
		for frame in 8:
			await physics_frame
			boar._physics_process(STEP)
		check(player.current_shield == (2 if close else 1) and boar.phase != boar.Phase.WINDUP,
			"one bite deals exactly 1 with no charge hit" if close else "one charge deals exactly 2 with no bite or repeat hit")
	boar.free()
	refill(player)
	await verify_targeted_attacks(arena, player, center)

func verify_targeted_attacks(arena: Node2D, player: CharacterBody2D, center: Vector2) -> void:
	var ape := (load("res://scenes/actors/enemies/snow_ape.tscn") as PackedScene).instantiate() as CharacterBody2D
	arena.add_child(ape)
	ape.set_physics_process(false)
	ape.global_position = center
	var cover: Node2D = arena.get_node("CoverCrate1")
	var blocked: Vector2 = cover.global_position
	ape.global_position = blocked + Vector2(40, 0)
	await settle()
	var landing: Vector2 = ape._ape_landing_point(blocked - ape.global_position)
	check(landing.distance_to(blocked) >= 10.0 and ape.navigation.can_step(ape.global_position, landing),
		"Snow Ape marks a reachable landing before it jumps into cover")
	ape.free()
	var phantom := (load("res://scenes/actors/enemies/phantom.tscn") as PackedScene).instantiate() as CharacterBody2D
	arena.add_child(phantom)
	phantom.set_physics_process(false)
	phantom.player = player
	for dodge in [false, true]:
		phantom.global_position = center
		phantom.phase = phantom.Phase.HUNT
		refill(player)
		move_player(player, center + Vector2(32, 0))
		await settle()
		phantom._hunt(STEP)
		if dodge:
			move_player(player, center + Vector2(32, 32))
		phantom._execute()
		check(player.current_shield == (3 if dodge else 2),
			"moving sideways escapes Phantom's marked strike" if dodge else "Phantom's marked strike hits a stationary player")
	phantom.free()
	refill(player)

func connected_escape_lanes(floor_layer: TileMapLayer, player: CharacterBody2D, boss: CharacterBody2D) -> bool:
	var nav := NAVIGATION.new(player, player.get_node("CollisionShape2D"), 2)
	nav._floors.assign([floor_layer])
	nav._query.exclude = [player.get_rid(), boss.get_rid()]
	var size := floor_layer.get_used_rect().size
	@warning_ignore("integer_division")
	var center := size / 2
	var pending: Array[Vector2i] = [center]
	var visited := {center: true}
	var cursor := 0
	while cursor < pending.size():
		var cell := pending[cursor]
		cursor += 1
		var point := floor_layer.to_global(floor_layer.map_to_local(cell))
		for direction in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var next: Vector2i = cell + direction
			if visited.has(next) or not Rect2i(Vector2i.ONE, size - Vector2i(2, 2)).has_point(next):
				continue
			var target := floor_layer.to_global(floor_layer.map_to_local(next))
			if nav.can_step(point, target):
				pending.append(next)
				visited[next] = true
	for target in [Vector2i(2, 2), Vector2i(size.x - 3, 2), size - Vector2i(3, 3), Vector2i(2, size.y - 3),
		Vector2i(center.x, 2), Vector2i(center.x, size.y - 3), Vector2i(2, center.y), Vector2i(size.x - 3, center.y)]:
		if not visited.has(target):
			return false
	return true

func verify_boss_attack(dungeon: Node, boss: CharacterBody2D, player: CharacterBody2D,
		start: Vector2, inward: Vector2, attack: int) -> void:
	for node in dungeon.get_children():
		if node.scene_file_path == BULLET:
			node.queue_free()
	refill(player)
	boss.global_position = start
	boss.knockback = Vector2.ZERO
	boss.origin = start
	boss.direction = inward
	boss.attack = attack
	boss.mark = start + inward * 44.0
	boss.stage = boss.Stage.WINDUP
	move_player(player, boss.mark + inward.orthogonal() * 6.0)
	await settle()
	boss.receive_weapon_hit(1, "frost", start - inward * 10.0, 6.0)
	check(boss.chill_stacks == 1 and not boss.is_frozen()
		and boss.chill_movement_scale() == 1.0 and boss.knockback.is_zero_approx(),
		"%s committed attack %d ignores chill movement and frost knockback" % [boss.boss_name, attack])
	boss._execute()
	if attack == boss.Move.VOLLEY:
		var shots := dungeon.get_children().filter(func(node): return node.scene_file_path == BULLET and not node.is_queued_for_deletion())
		check(shots.size() == 5 and shots[0].get_node("Sprite2D").texture.resource_path.ends_with("storm_bolt.svg"),
			"Dark Knight launches five animated violet fireballs")
	var ended: bool = boss.stage == boss.Stage.RECOVERY
	for frame in 120:
		if ended:
			break
		await physics_frame
		boss._physics_process(STEP)
		ended = boss.stage == boss.Stage.RECOVERY
	var rect: Rect2 = dungeon.get_bounds_rect(boss.get_parent()).grow(20.0)
	check(ended and rect.has_point(boss.global_position),
		"%s attack %d recovers inside the arena from %s" % [boss.boss_name, attack, boss.get_parent().to_local(start)])
