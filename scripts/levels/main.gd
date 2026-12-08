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
@export var arena_scene: PackedScene

const CHEST := preload("res://scenes/props/chest.tscn")
const BLUE_CHEST := preload("res://sprites/chests/Blue_Chest.png")
const GOLD_CHEST := preload("res://sprites/chests/Golden_Chest.png")
const LOOT := preload("res://scripts/weapons/weapon_loot.gd")
const BUFF_PICKER := preload("res://scenes/ui/BuffSelection.tscn")
const TRADER := preload("res://scenes/shop/forest_trader.tscn")
const SHOP_ROOM := preload("res://scenes/levels/dungeon/pre_boss_shop.tscn")
const SHOP := preload("res://scenes/ui/shop_menu.tscn")
const LEVEL_UI := preload("res://scenes/ui/level_ui.tscn")
const STARTER_PICKER := preload("res://scenes/ui/starter_selection.tscn")
const LEGACY_STARTER := preload("res://scripts/weapons/data/spear.tres")
const CHECKPOINT := preload("res://scripts/levels/forest_checkpoint.gd")
const REWARD_PLACEMENT := preload("res://scripts/levels/reward_placement.gd")
const FLOOR_SUMMARY := preload("res://scenes/ui/floor_summary.tscn")
const MAIN_MENU := "res://scenes/ui/Main-Menu.tscn"
const FLOOR_CONFIGS := [
	preload("res://resources/floors/forest.tres"),
	preload("res://resources/floors/ice.tres"),
	preload("res://resources/floors/ruins.tres"),
]
const FOREST_ATLAS := preload("res://sprites/tilesets/Forest_titlesset.png")
const ICE_ATLAS := preload("res://sprites/tilesets/Ice_tileset.png")

enum Phase { UNENTERED, FIGHTING, CLEARED, CLAIMED }
enum Reward { STARTER, BLUE_CHEST, BROWN_CHEST, SHOP, BUFF, BOSS, GOLD_CHEST }

class RoomProgress:
	var room: Node2D
	var phase := Phase.UNENTERED
	var reward: Reward
	var gates: Array[Node]
	var enemies: Array[Node]
	var first_wave_left := 0
	var enemy_count := 0
	var remaining := 0
	var split := 0
	var reward_position := Vector2.INF


var rooms: Array[Node2D] = []
var used_exits: Dictionary = {}
var used_room_scenes: Array[PackedScene] = []
var rng := RandomNumberGenerator.new()
var boss_arena: Node2D
var floor_boss: DungeonBoss
var encounters: Dictionary[StringName, RoomProgress] = {}
var shop_menu: Control
var shop_room: Node2D
var shop_door: Node2D
var crate_paths: Array[NodePath]
var checkpoint_ready := false
var floor_number: int
var config: DungeonFloor
var approach_corridors: Dictionary[Node2D, Node2D] = {}
var iced_tilesets: Dictionary[TileSet, TileSet] = {}
var floor_elapsed := 0.0
var floor_coins := 0
var completed_stats: Dictionary = {}
var floor_summary: Control
var leaving_floor := false
var starter_selected := false
var gem_notice: Tween

func _ready() -> void:
	GlobalData.ensure_run_id()
	if GlobalData.forest_seed == 0:
		GlobalData.forest_seed = maxi(1, randi())
	floor_number = GlobalData.dungeon_floor
	config = FLOOR_CONFIGS[floor_number - 1]
	Audio.play_music(config.music)
	rng.seed = GlobalData.forest_seed ^ ((floor_number - 1) * 100003)
	var progress: Dictionary = GlobalData.forest_progress if GlobalData.is_loading_save else {}
	if progress.get("floor") != floor_number:
		# Entrance-only checkpoints from the previous milestone keep their old behavior.
		progress = {}
		GlobalData.has_saved_position = false
	var arriving: bool = progress.get("arrival") == true
	starter_selected = progress.get("starter_selected") == true or GlobalData.starting_buff_chosen
	generate()
	if not is_instance_valid(floor_boss):
		return
	%ForestObjective.text = "%d/%d %s  •  Defeat %s" % [floor_number, FLOOR_CONFIGS.size(), config.title, floor_boss.boss_name]
	if arriving:
		var player := GlobalData.player as DungeonPlayer
		player.restore_shield(player.max_shield)
		player.restore_mana(player.max_mana)
	for crate in get_tree().get_nodes_in_group("crate"):
		if is_ancestor_of(crate):
			crate_paths.append(get_path_to(crate))
	_restore_progress(progress)
	setup_room_gates()
	add_child(LEVEL_UI.instantiate())
	for state in encounters.values():
		if state.phase >= Phase.CLEARED:
			_offer_reward.call_deferred(state)
	GlobalData.coins_earned.connect(_on_coins_earned)
	if encounters[&"boss"].phase == Phase.CLAIMED:
		_show_floor_summary()
	elif not GlobalData.starting_buff_chosen:
		_open_starting_selection()
	_enable_checkpoint.call_deferred()

func _open_starting_selection() -> void:
	if not starter_selected:
		var picker := STARTER_PICKER.instantiate()
		picker.weapon_chosen.connect(_choose_starter, CONNECT_ONE_SHOT)
		$LevelUI/PauseLayer.add_child(picker)
		await picker.tree_exited
		if not is_inside_tree() or get_tree().current_scene != self:
			return
	var buff_picker := BUFF_PICKER.instantiate()
	buff_picker.starting_loadout = GlobalData.player.weapon_slots
	$LevelUI/PauseLayer.add_child(buff_picker)

func _choose_starter(weapon: WeaponData) -> void:
	GlobalData.player.set_starting_weapon(weapon)
	starter_selected = true
	GlobalData.request_save()

func _process(delta: float) -> void:
	if checkpoint_ready and encounters[&"boss"].phase < Phase.CLEARED:
		floor_elapsed += delta

func _on_coins_earned(amount: int) -> void:
	if not is_instance_valid(floor_summary):
		floor_coins += amount

func _enable_checkpoint() -> void:
	checkpoint_ready = true
	GlobalData.request_save()

func generate() -> void:
	var start := start_room.instantiate() as Node2D
	var player := start.get_node("Player") as DungeonPlayer
	player.uses_combat_economy = true
	add_child(start)
	rooms.append(start)
	_register_room(&"entrance", start, Reward.STARTER)

	# Reserve a straight backbone along one random compass direction.
	# Every room template has a door on each side, keeping the boss reachable.
	var exits := get_free_exits(start)
	var heading := exits[rng.randi_range(0, exits.size() - 1)].name
	var previous := start
	for index in config.enemy_counts.size():
		var room := spawn_corridor_and_room(previous, previous.get_node(NodePath(heading)))
		if room == null:
			push_error("Could not place a required dungeon room.")
			return
		var roster := config.opening_enemies if index == 0 else config.enemies
		spawn_enemies_in_room(room, config.enemy_counts[index], roster)
		_register_room(StringName("combat_%d" % (index + 1)), room, _combat_reward(index))
		previous = room

	var arena := config.arena if config.arena != null else arena_scene
	boss_arena = spawn_corridor_and_room(previous, previous.get_node(NodePath(heading)), arena)
	if boss_arena == null:
		push_error("Could not place the boss arena.")
		return

	floor_boss = config.boss.instantiate() as DungeonBoss
	var marker := boss_arena.get_node("BossSpawn") as Marker2D
	floor_boss.position = marker.position
	boss_arena.add_child(floor_boss)
	_register_room(&"boss", boss_arena, Reward.BOSS)

	# Optional combat uses a free exit after the required path is in place.
	var side_exits := get_free_exits(rooms[2])
	while config.branch_count > 0 and not side_exits.is_empty():
		var exit: Node2D = side_exits.pop_at(rng.randi_range(0, side_exits.size() - 1))
		var branch := spawn_corridor_and_room(rooms[2], exit)
		if branch != null:
			spawn_enemies_in_room(branch, config.branch_count, config.enemies)
			_register_room(&"branch", branch, Reward.BUFF)
			break
	_place_shop(previous)
	for room in rooms:
		fill_unused_exits(room)
	_apply_floor_tiles()

func _place_shop(last_combat: Node2D) -> void:
	var candidate := SHOP_ROOM.instantiate() as Node2D
	var footprint := _floor_bounds(candidate)
	var occupied: Array[Rect2] = []
	for room in rooms:
		if room != last_combat:
			occupied.append(_floor_bounds(room))
	for corridor in approach_corridors.values():
		occupied.append(_floor_bounds(corridor))
	# Add the shop after the established route so older seeds keep their room positions.
	for gate_exit in get_free_exits(last_combat):
		var entrance := candidate.get_node(get_opposite_exit_name(gate_exit.name)) as Marker2D
		var origin := gate_exit.global_position - entrance.position
		var bounds := Rect2(origin + footprint.position, footprint.size)
		if occupied.any(func(rect: Rect2): return rect.intersects(bounds)):
			continue
		var door := spawn_gate_on_exit(last_combat, gate_exit)
		if door == null:
			continue
		candidate.position = to_local(origin)
		add_child(candidate)
		shop_room = candidate
		rooms.append(shop_room)
		used_exits[gate_exit] = true
		used_exits[entrance] = true
		shop_door = door
		shop_door.name = "ShopDoor"
		shop_door.set_closed(true)
		return
	candidate.free()
	push_error("Could not attach the pre-boss shop to %s." % last_combat.name)

func _floor_bounds(section: Node2D) -> Rect2:
	for node in section.get_children():
		if node is TileMapLayer and node.name.to_lower() == "floor":
			var layer := node as TileMapLayer
			var used := layer.get_used_rect()
			var tile_size := Vector2(layer.tile_set.tile_size)
			var first := layer.to_global(layer.map_to_local(used.position)) - tile_size * 0.5
			return Rect2(first, Vector2(used.size) * tile_size)
	return get_bounds_rect(section)

func _combat_reward(index: int) -> Reward:
	if index == config.enemy_counts.size() - 1:
		return Reward.SHOP
	if index == 0:
		return Reward.BLUE_CHEST
	if index == 2:
		return Reward.GOLD_CHEST if config.gold_reward else Reward.BLUE_CHEST
	return Reward.BROWN_CHEST

func _apply_floor_tiles() -> void:
	for index in rooms.size():
		var room := rooms[index]
		# On mixed floors the shop shares the adjoining room's atlas at the doorway.
		var theme_index := rooms.find(shop_door.get_parent()) if room == shop_room else index
		if config.tiles == DungeonFloor.Tiles.ICE or (config.tiles == DungeonFloor.Tiles.MIXED and (theme_index % 2 == 1 or room == boss_arena)):
			_ice_tiles(room)
			if approach_corridors.has(room):
				_ice_tiles(approach_corridors[room])

func _ice_tiles(section: Node2D) -> void:
	for layer in section.find_children("*", "TileMapLayer", true, false):
		var tiles: TileSet = layer.tile_set
		if tiles == null:
			continue
		if not iced_tilesets.has(tiles):
			var themed := tiles.duplicate(true) as TileSet
			for index in themed.get_source_count():
				var source := themed.get_source(themed.get_source_id(index)) as TileSetAtlasSource
				if source != null and source.texture == FOREST_ATLAS:
					source.texture = ICE_ATLAS
			iced_tilesets[tiles] = themed
		layer.tile_set = iced_tilesets[tiles]

func can_checkpoint() -> bool:
	if not checkpoint_ready or leaving_floor:
		return false
	for state in encounters.values():
		if state.phase == Phase.FIGHTING or (state.reward == Reward.BOSS and state.phase == Phase.CLEARED):
			return false
	return true

func has_active_encounter() -> bool:
	return encounters.values().any(func(state: RoomProgress): return state.phase == Phase.FIGHTING)

func floor_stats() -> Dictionary:
	# Safe checkpoints only contain finished encounters. Their original spawn
	# counts also restore the stats when loading an older checkpoint.
	var cleared := 0
	var defeats := 0
	for state in encounters.values():
		if state.enemy_count == 0:
			continue
		if state.phase >= Phase.CLEARED:
			cleared += 1
			defeats += state.enemy_count
		elif state.phase == Phase.FIGHTING:
			defeats += state.enemy_count - state.remaining
	return {"seconds": floor_elapsed, "rooms": cleared, "enemies": defeats, "coins": floor_coins}

func _run_totals() -> Dictionary:
	var totals := floor_stats()
	for key in totals:
		totals[key] += completed_stats.get(key, 0)
	return totals

func capture_arrival(next_floor: int) -> Dictionary:
	return {"floor": next_floor, "arrival": true, "completed_stats": _run_totals()}

func capture_progress() -> Dictionary:
	var progress := {}
	for id in encounters:
		var state := encounters[id]
		if state.phase >= Phase.CLEARED:
			var record := {"phase": state.phase}
			if state.reward_position.is_finite():
				record.position = CHECKPOINT.pack_point(state.reward_position)
			progress[String(id)] = record
	var broken: Array[String] = []
	for path in crate_paths:
		var crate := get_node_or_null(path)
		if crate == null or crate.is_queued_for_deletion() or crate.is_broken:
			broken.append(String(path))
	return {
		"floor": floor_number,
		"starter_selected": starter_selected,
		"stats": floor_stats(),
		"completed_stats": completed_stats,
		"rooms": progress,
		"broken_crates": broken,
		"drops": CHECKPOINT.capture_drops(self),
	}

func _restore_progress(progress: Dictionary) -> void:
	var stats: Variant = progress.get("stats")
	if stats is Dictionary:
		floor_elapsed = maxf(0.0, GlobalData.read_number(stats, "seconds", 0.0))
		floor_coins = maxi(0, int(GlobalData.read_number(stats, "coins", 0.0)))
	var totals: Variant = progress.get("completed_stats")
	if totals is Dictionary:
		for key in ["seconds", "rooms", "enemies", "coins"]:
			completed_stats[key] = maxf(0.0, GlobalData.read_number(totals, key, 0.0))

	var saved_rooms: Variant = progress.get("rooms", {})
	if saved_rooms is Dictionary:
		for id in encounters:
			var state := encounters[id]
			var saved: Variant = saved_rooms.get(String(id))
			if not saved is Dictionary:
				continue
			var saved_phase := int(GlobalData.read_number(saved, "phase", -1))
			if saved_phase not in [Phase.CLEARED, Phase.CLAIMED]:
				continue
			if state.reward == Reward.BOSS and (saved_phase != Phase.CLAIMED or floor_number == FLOOR_CONFIGS.size()):
				continue
			state.phase = Phase.CLAIMED if saved_phase == Phase.CLAIMED else Phase.CLEARED
			var point := CHECKPOINT.unpack_point(saved.get("position"))
			if point.is_finite() and state.reward != Reward.SHOP:
				state.reward_position = point
			elif state.reward == Reward.STARTER:
				state.reward_position = Vector2(168, 116)
	var broken: Variant = progress.get("broken_crates", [])
	if broken is Array:
		for path in crate_paths:
			if broken.has(String(path)):
				get_node(path).free()
	CHECKPOINT.restore_drops(self, progress.get("drops", []))

func _register_room(id: StringName, room: Node2D, reward: Reward) -> void:
	var state := RoomProgress.new()
	state.room = room
	state.reward = reward
	encounters[id] = state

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
	approach_corridors[new_room] = corridor
	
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
	

func spawn_gate_on_exit(room: Node2D, exit: Node2D) -> Node2D:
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
			return null
	
	if gate_scene_to_use == null:
		print("Missing gate scene for ", exit.name)
		return null
	
	var gate = gate_scene_to_use.instantiate()
	room.add_child(gate)
	
	var marker = gate.get_node_or_null(marker_name)
	if marker == null:
		print("Missing marker: ", marker_name)
		gate.queue_free()
		return null
	
	gate.global_position += exit.global_position - marker.global_position
	
	var bottom_half = gate.get_node_or_null("BottomHalf")
	if bottom_half:
		bottom_half.z_index = room.z_index - 1

	if is_vertical:
		gate.z_index = room.z_index
	
	print("Gate placed on ", exit.name)
	return gate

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
	for id in encounters:
		var state := encounters[id]
		var area := state.room.get_node_or_null("Area2D") as Area2D
		if area == null:
			continue
		state.gates = state.room.get_children().filter(func(node): return node.is_in_group("gate"))
		if state.reward == Reward.SHOP and is_instance_valid(shop_door):
			shop_door.set_closed(state.phase < Phase.CLEARED)
		state.enemies = state.room.get_children().filter(func(node): return node.is_in_group("enemy"))
		state.enemy_count = state.enemies.size()
		if state.phase >= Phase.CLEARED:
			for enemy in state.enemies:
				enemy.free()
			state.enemies.clear()
			continue
		if state.enemies.is_empty():
			continue
		state.remaining = state.enemies.size()
		state.split = ceili(state.remaining * 0.5)
		state.first_wave_left = state.split
		for enemy in state.enemies:
			enemy.encounter_active = false
			enemy.process_mode = Node.PROCESS_MODE_DISABLED
			enemy.hide()
		area.body_entered.connect(_enter_encounter.bind(id))
		for index in state.enemies.size():
			var enemy := state.enemies[index] as DungeonEnemy
			enemy.health_component.died.connect(_enemy_died.bind(id, index, enemy), CONNECT_ONE_SHOT)

func _enter_encounter(body: Node2D, id: StringName) -> void:
	var state := encounters[id]
	if not body.is_in_group("player") or state.phase != Phase.UNENTERED:
		return
	state.phase = Phase.FIGHTING
	for gate in state.gates:
		gate.set_closed(true)
	_show_wave(state.enemies.slice(0, state.split))
	if state.reward == Reward.BOSS:
		_show_boss_health(state.enemies[0])

func _enemy_died(id: StringName, index: int, enemy: DungeonEnemy) -> void:
	var state := encounters[id]
	if state.phase != Phase.FIGHTING:
		return
	state.remaining -= 1
	if index < state.split:
		state.first_wave_left -= 1
		if state.first_wave_left == 0:
			_show_wave(state.enemies.slice(state.split))
	if state.remaining != 0:
		return
	state.phase = Phase.CLEARED
	GlobalData.player.heal_life_on_clear()
	for gate in state.gates:
		gate.set_closed(false)
	if state.reward == Reward.BOSS:
		_bank_gems("boss_%d" % floor_number)
		_win_after_boss(enemy)
	else:
		_bank_gems("first_combat")
		Audio.play_ui(Audio.ROOM_CLEAR, -4.0)
		_offer_reward.call_deferred(state)

func _bank_gems(milestone: String) -> void:
	var amount := PlayerProfile.grant(GlobalData.run_id, milestone)
	if amount <= 0:
		return
	var notice: Label = %GemNotice
	if is_instance_valid(gem_notice):
		gem_notice.kill()
	notice.text = "+%d gem banked" % amount if amount == 1 else "+%d gems banked" % amount
	notice.modulate.a = 1.0
	notice.show()
	gem_notice = create_tween()
	gem_notice.tween_interval(2.6)
	gem_notice.tween_property(notice, "modulate:a", 0.0, 0.35)
	gem_notice.tween_callback(notice.hide)

func _claim_reward(state: RoomProgress) -> void:
	if state.phase == Phase.CLEARED:
		state.phase = Phase.CLAIMED
		GlobalData.request_save()

func _offer_reward(state: RoomProgress) -> void:
	if state.phase < Phase.CLEARED or GlobalData.run_finished:
		return
	match state.reward:
		Reward.STARTER:
			_add_chest(state, LOOT.Tier.BROWN, LEGACY_STARTER)
		Reward.BLUE_CHEST, Reward.BROWN_CHEST, Reward.GOLD_CHEST:
			var tier := LOOT.Tier.BROWN
			if state.reward == Reward.BLUE_CHEST:
				tier = LOOT.Tier.BLUE
			elif state.reward == Reward.GOLD_CHEST:
				tier = LOOT.Tier.GOLD
			var pool: Array = LOOT.POOLS[tier]
			var reward_rng := RandomNumberGenerator.new()
			reward_rng.seed = rng.seed ^ (int(state.reward) * 100003)
			var weapon: WeaponData = pool[reward_rng.randi_range(0, pool.size() - 1)]
			_add_chest(state, tier, weapon)
		Reward.SHOP:
			if not is_instance_valid(shop_room) or shop_room.has_node("ForestTrader"):
				return
			var trader := TRADER.instantiate() as Area2D
			trader.title = "%s Trader" % config.title
			trader.position = shop_room.get_node("TraderSpawn").position
			trader.shop_requested.connect(_open_shop.bind(state))
			shop_room.add_child(trader)
		Reward.BUFF:
			if state.phase == Phase.CLAIMED:
				return
			var player := GlobalData.player as DungeonPlayer
			var choices := player.buff_manager.clear_choices(player.weapon_slots)
			if choices.is_empty():
				_claim_reward(state)
				return
			var picker := BUFF_PICKER.instantiate() as Control
			picker.dungeon_reward = true
			picker.clear_options = choices
			picker.choice_committed.connect(_claim_reward.bind(state), CONNECT_ONE_SHOT)
			$LevelUI/PauseLayer.add_child(picker)
	GlobalData.request_save()

func _add_chest(state: RoomProgress, tier: int, weapon: WeaponData) -> void:
	var previous := state.reward_position
	var point := _saved_reward_position(state)
	if not point.is_finite():
		return
	var chest := CHEST.instantiate() as Node2D
	chest.position = point
	chest.loot_tier = tier
	chest.drop = ItemData.from_weapon(weapon)
	if tier == LOOT.Tier.BLUE:
		chest.closed_texture = BLUE_CHEST
	elif tier == LOOT.Tier.GOLD:
		chest.closed_texture = GOLD_CHEST
	chest.opened.connect(_claim_reward.bind(state), CONNECT_ONE_SHOT)
	state.room.add_child(chest)
	if state.phase == Phase.CLAIMED:
		chest.restore_open()
		if previous.is_finite() and not previous.is_equal_approx(point):
			CHECKPOINT.relocate_chest_drop(self, weapon, state.room.to_global(previous) + chest.PICKUP_OFFSET,
				chest.global_position + chest.PICKUP_OFFSET)

func _saved_reward_position(state: RoomProgress) -> Vector2:
	var room := state.room
	var placement := REWARD_PLACEMENT.new(room, get_bounds_rect(room))
	var saved := room.to_global(state.reward_position) if state.reward_position.is_finite() else Vector2.INF
	var chosen := placement.choose(saved)
	if chosen.is_finite():
		state.reward_position = room.to_local(chosen)
	else:
		return Vector2.INF
	return state.reward_position

func _open_shop(state: RoomProgress) -> void:
	if get_tree().paused or GlobalData.run_finished:
		return
	if not is_instance_valid(shop_menu):
		shop_menu = SHOP.instantiate()
		var weapon := config.shop_weapon
		shop_menu.regular_items.append(weapon)
		shop_menu.limited_offers[weapon] = StringName("forest.%d.%s" % [floor_number, weapon.weapon.id])
		shop_menu.pacts = config.shop_pacts.duplicate()
		shop_menu.offer_pacts = not config.shop_pacts.is_empty()
		shop_menu.back_requested.connect(_close_shop)
		$LevelUI/PauseLayer.add_child(shop_menu)
	_claim_reward(state)
	get_tree().paused = true
	shop_menu.open()

func _close_shop() -> void:
	shop_menu.hide()
	get_tree().paused = false

func _show_wave(wave: Array) -> void:
	for enemy in wave:
		enemy.encounter_active = true
		enemy.hunting_in_encounter = true
		enemy.set_deferred("process_mode", Node.PROCESS_MODE_INHERIT)
		enemy.show()

func _show_boss_health(boss: DungeonBoss) -> void:
	Audio.play_music(config.boss_music)
	%ForestObjective.hide()
	GlobalData.player.get_node("Camera2D").boss_focus = boss
	%BossName.text = boss.boss_name
	%BossHealth.max_value = boss.health_component.max_health
	%BossHealth.value = boss.health_component.current_health
	boss.health_component.health_changed.connect(%BossHealth.set_value)
	%BossHUD.show()

func _win_after_boss(boss: DungeonEnemy) -> void:
	%BossHUD.hide()
	Audio.play_music(config.music if floor_number < FLOOR_CONFIGS.size() else null)
	GlobalData.player.get_node("Camera2D").boss_focus = null
	await boss.tree_exited
	if not is_inside_tree() or get_tree().current_scene != self or GlobalData.run_finished:
		return
	if floor_number == FLOOR_CONFIGS.size():
		GlobalData.finish_run(true, _run_totals())
		return

	var player := GlobalData.player as DungeonPlayer
	var choices := player.buff_manager.clear_choices(player.weapon_slots)
	if not choices.is_empty():
		var picker := BUFF_PICKER.instantiate() as Control
		picker.dungeon_reward = true
		picker.reward_title = "%s cleared • Choose a buff" % config.title
		picker.clear_options = choices
		picker.choice_committed.connect(_claim_reward.bind(encounters[&"boss"]), CONNECT_ONE_SHOT)
		$LevelUI/PauseLayer.add_child(picker)
		await picker.tree_exited
	if not is_inside_tree() or get_tree().current_scene != self or GlobalData.run_finished:
		return
	_claim_reward(encounters[&"boss"])
	Audio.play_ui(Audio.FLOOR_CLEAR)
	_show_floor_summary()

func _show_floor_summary() -> void:
	%ForestObjective.hide()
	floor_summary = FLOOR_SUMMARY.instantiate()
	floor_summary.floor_title = config.title
	floor_summary.stats = floor_stats()
	floor_summary.descend_requested.connect(_leave_floor.bind(true))
	floor_summary.menu_requested.connect(_leave_floor.bind(false))
	$LevelUI/PauseLayer.add_child(floor_summary)
	get_tree().paused = true
	GlobalData.request_save()

func _leave_floor(descend: bool) -> void:
	if leaving_floor:
		return
	var next_floor := floor_number + 1
	if not GlobalData.save_game(next_floor if descend else 0):
		floor_summary.show_error("Could not save. Try again.")
		return
	leaving_floor = true
	_change_after_summary.call_deferred(descend, next_floor)

func _change_after_summary(descend: bool, next_floor: int) -> void:
	if descend:
		GlobalData.dungeon_floor = next_floor
		GlobalData.is_loading_save = true
	var tree := get_tree()
	var result := tree.reload_current_scene() if descend else tree.change_scene_to_file(MAIN_MENU)
	if result != OK:
		leaving_floor = false
		GlobalData.dungeon_floor = floor_number
		GlobalData.is_loading_save = false
		GlobalData.save_game()
		floor_summary.show_error("Could not open the next screen.")
		return
	tree.paused = false

func spawn_enemies_in_room(room: Node2D, count: int, roster: Array[PackedScene]) -> void:
	var markers := room.get_node("SpawnSpot").get_children()
	for index in mini(count, markers.size()):
		var marker: Node2D = markers.pop_at(rng.randi_range(0, markers.size() - 1))
		var enemy := roster[index % roster.size()].instantiate() as Node2D
		enemy.position = room.to_local(marker.global_position)
		room.add_child(enemy)
		enemy.reset_physics_interpolation()
