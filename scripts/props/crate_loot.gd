extends RefCounted

const PICKUP := preload("res://scenes/items/pickup.tscn")
const POTION_DROP_CHANCE := 0.01
const LOOTING_BONUS_PER_LEVEL := 0.35

static func roll(looting: int, possible_loot: Array[ItemData]) -> ItemData:
	if randf() >= POTION_DROP_CHANCE * (1.0 + LOOTING_BONUS_PER_LEVEL * looting):
		return null
	var potions: Array[ItemData] = []
	var total_weight := 0
	for item in possible_loot:
		if item == null or item.item_type == ItemData.Type.GUN or item.drop_chance_weight <= 0:
			continue
		potions.append(item)
		total_weight += item.drop_chance_weight
	if total_weight == 0:
		return null
	var selection := randi_range(0, total_weight - 1)
	for potion in potions:
		selection -= potion.drop_chance_weight
		if selection < 0:
			return potion
	return null

static func drop_at(crate: Node2D, point: Vector2, possible_loot: Array[ItemData] = []) -> void:
	var player := GlobalData.player
	var level: int = player.buff_manager.get_buff_level(&"looting") if is_instance_valid(player) else 0
	var item := roll(level, possible_loot)
	if item == null:
		return
	var room := crate.get_tree().current_scene as Node2D
	var pickup := PICKUP.instantiate() as Node2D
	pickup.data = item
	pickup.position = room.to_local(point)
	pickup.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	room.add_child(pickup)
	pickup.reset_physics_interpolation()
