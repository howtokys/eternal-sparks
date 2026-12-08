class_name DungeonFloor
extends Resource

enum Tiles { FOREST, ICE, MIXED }

@export var title := "Forest"
@export var tiles := Tiles.FOREST
@export var enemy_counts: Array[int] = []
@export var branch_count := 0
@export var opening_enemies: Array[PackedScene] = []
@export var enemies: Array[PackedScene] = []
@export var boss: PackedScene
@export var arena: PackedScene
@export var music: AudioStream
@export var boss_music: AudioStream
@export var shop_weapon: ShopItemData
@export var shop_pacts: Array[ShopItemData] = []
@export var gold_reward := false
