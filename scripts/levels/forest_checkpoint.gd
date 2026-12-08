extends RefCounted

const PICKUP := preload("res://scenes/items/pickup.tscn")
const COIN := preload("res://scenes/items/coin.tscn")
const MANA := preload("res://scenes/items/mana_particle.tscn")
const LOOT := preload("res://scripts/weapons/weapon_loot.gd")
const ITEM_DIR := "res://resources/loot/Crate_loot"

static func relocate_chest_drop(floor: Node2D, weapon: WeaponData, from: Vector2, to: Vector2) -> void:
	for node in floor.get_children():
		if node.scene_file_path == PICKUP.resource_path and not node.is_queued_for_deletion():
			var item: ItemData = node.data
			if item != null and item.weapon_data == weapon and node.global_position.is_equal_approx(from):
				node.global_position = to
				node.reset_physics_interpolation()
				return

static func pack_point(point: Vector2) -> Array:
	return [point.x, point.y]

static func unpack_point(value: Variant) -> Vector2:
	if value is Array and value.size() == 2:
		var x: Variant = value[0]
		var y: Variant = value[1]
		if (x is float or x is int) and (y is float or y is int):
			var point := Vector2(x, y)
			if point.is_finite():
				return point
	return Vector2.INF

static func capture_drops(floor: Node2D) -> Array[Dictionary]:
	var drops: Array[Dictionary] = []
	for node in floor.get_children():
		if node.is_queued_for_deletion():
			continue
		var drop: Dictionary
		match node.scene_file_path:
			PICKUP.resource_path:
				var item: ItemData = node.data
				if item == null:
					continue
				if item.weapon_data != null:
					drop = {"kind": "weapon", "id": item.weapon_data.id}
				elif item.resource_path.get_base_dir() == ITEM_DIR:
					drop = {"kind": "item", "id": item.resource_path.get_file()}
				else:
					continue
			COIN.resource_path:
				drop = {"kind": "coin", "type": node.coin_type}
			MANA.resource_path:
				drop = {"kind": "mana"}
			_:
				continue
		drop.position = pack_point(node.position)
		drops.append(drop)
	return drops

static func restore_drops(floor: Node2D, drops: Variant) -> void:
	if not drops is Array:
		return
	for record in drops:
		if not record is Dictionary:
			continue
		var point := unpack_point(record.get("position"))
		if not point.is_finite():
			continue
		var drop: Node2D
		match record.get("kind"):
			"weapon", "item":
				var item := _load_item(record)
				if item == null:
					continue
				drop = PICKUP.instantiate()
				drop.data = item
			"coin":
				drop = COIN.instantiate()
				drop.coin_type = clampi(int(record.get("type", 0)), 0, 2)
			"mana":
				drop = MANA.instantiate()
			_:
				continue
		drop.position = point
		floor.add_child(drop)
		drop.reset_physics_interpolation()

static func _load_item(record: Dictionary) -> ItemData:
	var id: Variant = record.get("id")
	if not id is String:
		return null
	if record.kind == "weapon":
		for pool in LOOT.POOLS:
			for weapon in pool:
				if weapon.id == id:
					return ItemData.from_weapon(weapon)
	elif id == id.get_file() and id.get_extension() == "tres":
		var path := ITEM_DIR.path_join(id)
		if ResourceLoader.exists(path):
			return load(path) as ItemData
	return null
