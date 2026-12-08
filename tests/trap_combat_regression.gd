extends Node

# Run with --headless --fixed-fps 60 res://tests/trap_combat_regression.tscn.
const PLAYER := "res://scenes/actors/Player.tscn"
const ENEMY := "res://scenes/actors/enemies/enemy.tscn"
const CRATE_DIR := "res://scenes/props/"
const WEAPON_DIR := "res://scripts/weapons/data/"
const CRATES := ["crate", "fireblast_crate", "ice_crate", "poison_crate"]

var player: DungeonPlayer
var feet: Vector2
var failed := false
var room: Node2D

func _ready() -> void:
	run.call_deferred()

func check(condition: bool, description: String) -> void:
	failed = failed or not condition
	print("PASS " if condition else "FAIL ", description)

func settle(frames: int) -> void:
	for frame in frames:
		await get_tree().physics_frame

func fixture() -> void:
	if is_instance_valid(room):
		room.free()
	GlobalData.run_player_state.clear()
	GlobalData.starting_buff_chosen = true
	room = Node2D.new()
	get_tree().root.add_child(room)
	get_tree().current_scene = room
	player = load(PLAYER).instantiate()
	player.get_node("Camera2D").enabled = false
	room.add_child(player)
	player.set_process(false)
	player.position = player.get_global_mouse_position() - Vector2(120, 4)
	feet = player.get_node("CollisionShape2D").global_position

func spawn(path: String, at: Vector2) -> Node2D:
	var node: Node2D = load(path).instantiate()
	node.position = at
	room.add_child(node)
	return node

func enemy_at(body_center: Vector2) -> DungeonEnemy:
	var enemy := spawn(ENEMY, body_center - Vector2(0, 3)) as DungeonEnemy
	enemy.set_physics_process(false)
	return enemy

func player_vitals() -> int:
	return player.current_shield + player.health_component.current_health

func fire(weapon: String) -> void:
	player.gun.trigger_pressed(player.get_global_mouse_position())
	player.gun.trigger_held = weapon == "laser_gun"

func run() -> void:
	for weapon in ["auto_rifle", "ember_staff", "laser_gun", "spear"]:
		fixture()
		var enemy := enemy_at(feet + Vector2(11.0625, 0))
		player.gun.set_weapon_data(load(WEAPON_DIR + weapon + ".tres"))
		await settle(3)
		fire(weapon)
		await settle(32)
		check(enemy.health_component.current_health < enemy.health_component.max_health,
			"%s damages an enemy touching the player" % weapon)

	for weapon in ["auto_rifle", "laser_gun"]:
		for behind_wall in [false, true]:
			fixture()
			var enemy := enemy_at(feet + Vector2(78, 0))
			if behind_wall:
				var wall := StaticBody2D.new()
				wall.position = feet + Vector2(16, 0)
				wall.collision_layer = 2
				var shape := RectangleShape2D.new()
				shape.size = Vector2(8, 48)
				var collision := CollisionShape2D.new()
				collision.shape = shape
				wall.add_child(collision)
				room.add_child(wall)
			player.gun.set_weapon_data(load(WEAPON_DIR + weapon + ".tres"))
			await settle(3)
			fire(weapon)
			await settle(30)
			var damaged := enemy.health_component.current_health < enemy.health_component.max_health
			check(damaged != behind_wall, "%s %s" %
				[weapon, "respects a wall before the muzzle" if behind_wall else "hits at normal range"])

	for crate_name in CRATES:
		fixture()
		player.gun.set_weapon_data(load(WEAPON_DIR + "spear.tres"))
		var crate := spawn(CRATE_DIR + crate_name + ".tscn", feet + Vector2(22, 0))
		await settle(3)
		player.gun.trigger_pressed(player.get_global_mouse_position())
		await settle(35)
		check(not is_instance_valid(crate), "equipped melee breaks %s" % crate_name)

		fixture()
		var enemy := enemy_at(feet + Vector2(11.0625, 0))
		crate = spawn(CRATE_DIR + crate_name + ".tscn", feet + Vector2(22, 10))
		await settle(3)
		player.close_strike_aim = feet + Vector2.RIGHT * 30
		await settle(30)
		check(not is_instance_valid(crate), "close strike breaks %s with an enemy touching the player" % crate_name)
		check(enemy.health_component.current_health < enemy.health_component.max_health,
			"close strike also damages the touching enemy near %s" % crate_name)

	fixture()
	enemy_at(feet + Vector2(0, -8.5))
	player.gun.set_weapon_data(load(WEAPON_DIR + "auto_rifle.tres"))
	var crate := spawn(CRATE_DIR + "crate.tscn", feet + Vector2(15, 5))
	await settle(3)
	player.gun.trigger_pressed(player.get_global_mouse_position())
	await settle(22)
	check(not is_instance_valid(crate), "a shot breaks a nearby crate with an enemy touching the player's side")

	for trap in ["fireblast", "ice", "poison"]:
		fixture()
		var enemy := enemy_at(feet + Vector2(44, 0))
		var hazard_crate := spawn(CRATE_DIR + trap + "_crate.tscn", feet + Vector2(22, 0))
		await settle(3)
		var vitals := player_vitals()
		var health := enemy.health_component.current_health
		player.close_strike_aim = feet + Vector2.RIGHT * 30
		await settle(40)
		check(not is_instance_valid(hazard_crate), "%s trap crate breaks in the hazard fixture" % trap)
		var effect: StringName = {"fireblast": &"fire", "ice": &"freeze", "poison": &"poison"}[trap]
		var player_effects := player.get_node("StatusEffectComponent") as StatusEffectComponent
		check(player_effects.has_effect(effect) and enemy.status.has_effect(effect),
			"%s affects both player and enemy" % trap)
		if trap == "poison":
			await settle(150)
		check(player_vitals() < vitals and enemy.health_component.current_health < health,
			"%s damages both player and enemy" % trap)

	room.free()
	get_tree().quit(1 if failed else 0)
