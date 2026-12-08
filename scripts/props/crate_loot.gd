extends RefCounted

const PICKUP := preload("res://scenes/items/pickup.tscn")
const WEAPON_LOOT := preload("res://scripts/weapons/weapon_loot.gd")
const DROP_RATE_MULTIPLIER := 0.97
const BROWN_WEAPON_CHANCE := 0.15
const BLUE_WEAPON_CHANCE := 0.07
const GOLD_WEAPON_CHANCE := 0.05

static func roll(looting: int, possible_loot: Array[ItemData]) -> ItemData:
	var drop_roll := randf()
	if drop_roll >= DROP_RATE_MULTIPLIER:
		return null
	# Rescale the remaining rolls so weapon tiers and the potion fallback keep their proportions.
	var weapon_roll := drop_roll / DROP_RATE_MULTIPLIER
	var brown_cutoff := BROWN_WEAPON_CHANCE + looting * 0.01
	var blue_cutoff := brown_cutoff + BLUE_WEAPON_CHANCE
	if weapon_roll < brown_cutoff:
		return WEAPON_LOOT.roll(WEAPON_LOOT.Tier.BROWN)
	if weapon_roll < blue_cutoff:
		return WEAPON_LOOT.roll(WEAPON_LOOT.Tier.BLUE)
	if weapon_roll < blue_cutoff + GOLD_WEAPON_CHANCE:
		return WEAPON_LOOT.roll(WEAPON_LOOT.Tier.GOLD)

	var candidates: Array[ItemData] = []
	for item in possible_loot:
		if randf() * 100.0 < item.drop_chance_weight * (1.0 + 0.35 * looting):
			candidates.append(item)
	return candidates.pick_random() if not candidates.is_empty() else null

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
