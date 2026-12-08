extends Node

signal enemy_defeated
signal money_changed(new_balance: int)
signal coins_earned(amount: int)

const SAVE_PATH: String = "user://savegame.json"

const COIN = preload("uid://bemyluq07nctq")
const MANA_PARTICLE = preload("uid://ckrk4ayyc15ff")
const LEGACY_LEVEL_FOLDERS := {
	"First_Room.tscn": "levels/",
	"First_Room_Ice.tscn": "levels/",
	"World.tscn": "levels/",
	"main.tscn": "levels/dungeon/",
	"starting_room.tscn": "levels/dungeon/",
	"room_1.tscn": "levels/dungeon/",
	"room_2.tscn": "levels/dungeon/",
	"room_3.tscn": "levels/dungeon/",
	"room_4.tscn": "levels/dungeon/",
	"room_5.tscn": "levels/dungeon/",
	"shop_room.tscn": "shop/",
	"shop_room_base.tscn": "shop/",
	"mysterious_shop_room.tscn": "shop/",
}

var world: Node2D = null
var player: CharacterBody2D = null
var is_loading_save: bool = false

# Player data to save/load
var saved_position: Vector2 = Vector2.ZERO
var has_saved_position: bool = false
var return_room_path := ""
var return_spawn_id := ""
var saved_scene_path: String = ""
var starting_buff_chosen: bool = false
var run_player_state: Dictionary = {}
var clear_rewards: Dictionary = {}
var defeated_enemies: Dictionary = {}
var sold_shop_stock: Dictionary = {}
var save_path: String = SAVE_PATH
var run_finished: bool = false
var run_id := ""
var save_pending: bool = false
var money: int = 0
var forest_seed: int = 0
var forest_progress: Dictionary = {}
var dungeon_floor := 1
var finished_in_forest := false
var victory_stats: Dictionary = {}

func finish_run(victory := false, stats: Dictionary = {}) -> void:
	if run_finished:
		return
	run_finished = true
	victory_stats = stats
	finished_in_forest = get_tree().current_scene.is_in_group("forest_run")
	is_loading_save = false
	get_tree().paused = true
	if FileAccess.file_exists(save_path):
		var error := DirAccess.remove_absolute(save_path)
		if error != OK:
			# An existing writable checkpoint may still be marked ended if removal fails.
			var file := FileAccess.open(save_path, FileAccess.WRITE)
			if file:
				file.store_string(JSON.stringify({"finished": true}))
				file.close()
			else:
				push_error("Could not retire the finished run checkpoint: %s" % error_string(error))
	var ending := "res://scenes/ui/forest_victory.tscn" if victory else "res://scenes/ui/game_over.tscn"
	get_tree().change_scene_to_file.call_deferred(ending)


func start_new_run() -> void:
	run_finished = false
	run_id = Crypto.new().generate_random_bytes(16).hex_encode()
	# The outgoing player must not repopulate the cleared run as it leaves the tree.
	player = null
	is_loading_save = false
	saved_position = Vector2.ZERO
	has_saved_position = false
	saved_scene_path = ""
	return_room_path = ""
	return_spawn_id = ""
	starting_buff_chosen = false
	forest_seed = 0
	forest_progress.clear()
	dungeon_floor = 1
	finished_in_forest = false
	victory_stats = {}
	run_player_state.clear()
	sold_shop_stock.clear()
	clear_rewards.clear()
	defeated_enemies.clear()
	money = 0
	money_changed.emit(money)


func add_money(amount: int, earned := true) -> void:
	if amount <= 0:
		return
	money += amount
	money_changed.emit(money)
	if earned:
		coins_earned.emit(amount)
	request_save()

func ensure_run_id() -> void:
	if run_id.is_empty():
		run_id = Crypto.new().generate_random_bytes(16).hex_encode()


func try_spend_money(amount: int) -> bool:
	if amount <= 0 or amount > money:
		return false
	money -= amount
	money_changed.emit(money)
	request_save()
	return true
	
func enemy_was_defeated(room_path: String, spawn_path: String) -> bool:
	# Older checkpoints only recorded the reward after the last enemy died.
	if clear_rewards.get(room_path) in ["pending", "claimed"]:
		return true
	var defeats: Variant = defeated_enemies.get(room_path)
	return defeats is Dictionary and defeats.get(spawn_path) == true


func record_enemy_defeat(room_path: String, spawn_path: String) -> void:
	var defeats: Variant = defeated_enemies.get(room_path)
	if not defeats is Dictionary:
		defeats = {}
		defeated_enemies[room_path] = defeats
	defeats[spawn_path] = true
	request_save()


func is_shop_stock_sold(stock_id: StringName) -> bool:
	return not stock_id.is_empty() and sold_shop_stock.get(String(stock_id), false) == true


func mark_shop_stock_sold(stock_id: StringName) -> void:
	if not stock_id.is_empty():
		sold_shop_stock[String(stock_id)] = true
		request_save()


func drop_money(pos: Vector2, chance: float) -> void:
	if randf() > chance:
		return
		
	var roll = randf()
	var count: int
	if roll < 0.60: # 60%
		count = 1
	elif roll < 0.85: # 25%
		count = 2
	elif roll < 0.95: # 10%
		count = 3
	elif roll < 0.99: # 4%
		count = 4
	else: 
		count = 5 # 1%
		
	for i in count:
		var drop = COIN.instantiate()
		
		var type_roll = randf()
		if type_roll < 0.6:
			drop.coin_type = 0
		elif type_roll < 0.9:
			drop.coin_type = 1
		else:
			drop.coin_type = 2
		
		var offset = Vector2(randf_range(-10, 10), randf_range(-10, 10))
		drop.global_position = pos + offset
		drop.visible = false
		get_tree().current_scene.add_child.call_deferred(drop)
		drop.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		drop.reset_physics_interpolation()
		drop.visible = true

func drop_mana(pos: Vector2, chance: float) -> void:
	if randf() > chance:
		return

	# Same weighted chances as coins
	var roll = randf()
	var count: int
	if roll < 0.60:
		count = 1
	elif roll < 0.85:
		count = 2
	elif roll < 0.95:
		count = 3
	elif roll < 0.99:
		count = 4
	else:
		count = 5

	for i in count:
		var drop = MANA_PARTICLE.instantiate()
		var offset = Vector2(randf_range(-10, 10), randf_range(-10, 10))
		drop.global_position = pos + offset
		drop.visible = false
		get_tree().current_scene.add_child.call_deferred(drop)
		drop.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		drop.reset_physics_interpolation()
		drop.visible = true

func request_save() -> void:
	if run_finished or save_pending:
		return
	# Coalesce a coin deduction and its synchronous shop effect into one checkpoint.
	save_pending = true
	save_game.call_deferred()


func save_game(next_floor := 0) -> bool:
	save_pending = false
	if run_finished or not is_instance_valid(player) or player.is_queued_for_deletion():
		return false
	var scene := get_tree().current_scene
	if scene == null or scene.scene_file_path.is_empty() or scene.is_in_group("practice_room"):
		return false
	var forest := scene.is_in_group("forest_run")
	if forest and next_floor == 0 and not scene.can_checkpoint():
		return false
	var next_progress: Dictionary = {}
	if forest:
		next_progress = scene.capture_arrival(next_floor) if next_floor > 0 else scene.capture_progress()

	var player_state: Dictionary = player.capture_run_state()
	var position := player.global_position
	var data := player_state.duplicate()
	ensure_run_id()
	data.merge({
		"pos_x": position.x,
		"pos_y": position.y,
		"scene": scene.scene_file_path,
		"return_room_path": return_room_path,
		"return_spawn_id": return_spawn_id,
		"money": money,
		"starting_buff_chosen": starting_buff_chosen,
		"sold_shop_stock": sold_shop_stock,
		"clear_rewards": clear_rewards,
		"defeated_enemies": defeated_enemies,
		"forest_seed": forest_seed,
		"run_id": run_id,
		"forest_progress": next_progress,
	})
	if next_floor > 0:
		data.erase("pos_x")
		data.erase("pos_y")

	var temporary_path := save_path + ".tmp"
	var file := FileAccess.open(temporary_path, FileAccess.WRITE)
	if file == null:
		push_warning("Could not open run checkpoint: %s" % error_string(FileAccess.get_open_error()))
		return false
	file.store_string(JSON.stringify(data))
	file.flush()
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		push_warning("Could not write run checkpoint: %s" % error_string(write_error))
		return false
	var rename_error := DirAccess.rename_absolute(temporary_path, save_path)
	if rename_error != OK:
		push_warning("Could not replace run checkpoint: %s" % error_string(rename_error))
		return false
	if forest:
		forest_progress = next_progress
	saved_position = position
	has_saved_position = next_floor == 0
	saved_scene_path = scene.scene_file_path
	run_player_state = player_state
	return true


func load_save_data() -> bool:
	var file := FileAccess.open(save_path, FileAccess.READ)
	if file == null:
		return false
	var payload := file.get_as_text()
	var parsed: Variant = JSON.parse_string(payload)
	file.close()
	if not parsed is Dictionary:
		return false

	var data: Dictionary = parsed
	if run_finished or data.get("finished") == true or read_number(data, "health", 1) <= 0:
		return false
	var position := Vector2(read_number(data, "pos_x", NAN), read_number(data, "pos_y", NAN))
	has_saved_position = position.is_finite()
	saved_position = position if has_saved_position else Vector2.ZERO
	var spawn: Variant = data.get("return_spawn_id")
	return_room_path = _resolve_saved_scene(data.get("return_room_path"))
	return_spawn_id = spawn if spawn is String else ""
	saved_scene_path = _resolve_saved_scene(data.get("scene"))
	starting_buff_chosen = data.get("starting_buff_chosen", false) == true
	var saved_seed: Variant = data.get("forest_seed", 0)
	forest_seed = int(saved_seed) if saved_seed is int or saved_seed is float else 0
	var saved_progress: Variant = data.get("forest_progress")
	forest_progress = saved_progress if saved_progress is Dictionary else {}
	dungeon_floor = clampi(int(read_number(forest_progress, "floor", 1)), 1, 3)
	var saved_id: Variant = data.get("run_id")
	run_id = saved_id if saved_id is String and not saved_id.is_empty() else "legacy-" + payload.sha256_text()
	if saved_scene_path == "res://scenes/levels/dungeon/main.tscn":
		_restore_gem_milestones()
	run_player_state = data
	clear_rewards = _resolve_saved_rooms(data.get("clear_rewards"))
	defeated_enemies = _resolve_saved_rooms(data.get("defeated_enemies"))
	var stock: Variant = data.get("sold_shop_stock")
	sold_shop_stock = stock if stock is Dictionary else {}
	money = maxi(0, int(read_number(data, "money", 0)))
	money_changed.emit(money)
	return true

func _restore_gem_milestones() -> void:
	var rooms: Variant = forest_progress.get("rooms", {})
	var cleared_combat := dungeon_floor > 1
	var cleared_boss := false
	if rooms is Dictionary:
		for id in rooms:
			var record: Variant = rooms[id]
			if not record is Dictionary or int(read_number(record, "phase", 0)) < 2:
				continue
			cleared_combat = cleared_combat or str(id).begins_with("combat_") or str(id) == "branch"
			cleared_boss = cleared_boss or str(id) == "boss"
	if cleared_combat:
		PlayerProfile.grant(run_id, "first_combat")
	for floor_number in range(1, dungeon_floor):
		PlayerProfile.grant(run_id, "boss_%d" % floor_number)
	if cleared_boss:
		PlayerProfile.grant(run_id, "boss_%d" % dungeon_floor)


func _resolve_saved_scene(value: Variant) -> String:
	if not value is String:
		return ""
	var path: String = value
	var filename := path.get_file()
	if path.get_base_dir() == "res://scenes" and LEGACY_LEVEL_FOLDERS.has(filename):
		return "res://scenes/" + LEGACY_LEVEL_FOLDERS[filename] + filename
	return path


func _resolve_saved_rooms(value: Variant) -> Dictionary:
	var resolved := {}
	if value is Dictionary:
		for path in value:
			resolved[_resolve_saved_scene(path)] = value[path]
	return resolved


func read_number(data: Dictionary, key: String, fallback: float) -> float:
	var value: Variant = data.get(key)
	if (value is int or value is float) and is_finite(float(value)):
		return float(value)
	return fallback
