extends Node2D

const PICKUP := preload("res://scenes/items/pickup.tscn")
const LOOT := preload("res://scripts/weapons/weapon_loot.gd")
const CHARACTERS := {
	"Knight": preload("res://sprites/player/knight_0_frames.tres"),
	"Elite Knight": preload("res://sprites/player/knight_1_frames.tres"),
	"Cappy Knight": preload("res://sprites/player/knight_31_frames.tres"),
}
const ENCOUNTERS := {
	"All lower enemies": [
		preload("res://scenes/actors/enemies/enemy.tscn"), preload("res://scenes/actors/enemies/boar.tscn"),
		preload("res://scenes/actors/enemies/snow_ape.tscn"), preload("res://scenes/actors/enemies/gun_shark.tscn"),
		preload("res://scenes/actors/enemies/phantom.tscn"),
	],
	"Sword Skeleton": [preload("res://scenes/actors/enemies/enemy.tscn")],
	"Boar": [preload("res://scenes/actors/enemies/boar.tscn")],
	"Baby Snow Ape": [preload("res://scenes/actors/enemies/snow_ape.tscn")],
	"Gun Shark": [preload("res://scenes/actors/enemies/gun_shark.tscn")],
	"Phantom": [preload("res://scenes/actors/enemies/phantom.tscn")],
	"Dark Knight": [preload("res://scenes/actors/bosses/dark_knight.tscn")],
	"Goblin Giant": [preload("res://scenes/actors/bosses/goblin_giant.tscn")],
	"Zombie Man": [preload("res://scenes/actors/bosses/zombie_man.tscn")],
}

@onready var player: DungeonPlayer = $Player
@onready var roster: OptionButton = %Roster
@onready var character_picker: OptionButton = %CharacterPicker
@onready var boss_name: Label = %BossName
@onready var boss_health: ProgressBar = %BossHealth
@onready var combatants: Node2D = $Combatants

func _ready() -> void:
	for name in ENCOUNTERS:
		roster.add_item(name)
	roster.select(0)
	for name in CHARACTERS:
		character_picker.add_item(name)
	character_picker.select(0)
	character_picker.item_selected.connect(_select_character)
	%Start.pressed.connect(start_encounter)
	%Refill.pressed.connect(refill)
	%Refill.focus_mode = Control.FOCUS_NONE
	%Start.focus_mode = Control.FOCUS_NONE
	for tier in LOOT.POOLS.size():
		var weapons: Array = LOOT.POOLS[tier]
		for column in weapons.size():
			var item := PICKUP.instantiate()
			item.data = ItemData.from_weapon(weapons[column])
			item.position = Vector2(56 + 42 * column, 42 + 28 * tier)
			add_child(item)

func _select_character(index: int) -> void:
	var frames: SpriteFrames = CHARACTERS[character_picker.get_item_text(index)]
	player.get_node("AnimatedSprite2D").set_character_frames(frames)

func refill() -> void:
	var health := player.health_component
	health.current_health = health.max_health
	health.health_stats_changed.emit(health.current_health, health.max_health)
	player.restore_mana(player.max_mana)
	player.restore_shield(player.max_shield)

func reset_after_defeat() -> void:
	start_encounter()

func start_encounter() -> void:
	for enemy in combatants.get_children():
		combatants.remove_child(enemy)
		enemy.queue_free()
	for node in get_children():
		if node is Bullet:
			node.queue_free()
	refill()
	player.global_position = $PlayerStart.global_position
	player.reset_physics_interpolation()
	player.get_node("Camera2D").reset_smoothing()
	boss_name.hide()
	boss_health.hide()
	var templates: Array = ENCOUNTERS[roster.get_item_text(roster.selected)]
	for index in templates.size():
		var enemy: DungeonEnemy = templates[index].instantiate()
		var row := floori(index / 3.0)
		enemy.position = Vector2(420 + 58 * (index % 3), 170 + 65 * row) if templates.size() > 1 else Vector2(488, 206)
		combatants.add_child(enemy)
		enemy.reset_physics_interpolation()
		if enemy is DungeonBoss:
			boss_name.text = enemy.boss_name
			boss_health.max_value = enemy.health_component.max_health
			boss_health.value = enemy.health_component.current_health
			enemy.health_component.health_changed.connect(boss_health.set_value)
			enemy.health_component.died.connect(boss_health.hide)
			enemy.health_component.died.connect(boss_name.hide)
			boss_name.show()
			boss_health.show()

