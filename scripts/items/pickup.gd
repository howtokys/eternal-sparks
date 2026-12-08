extends Area2D

var _data: ItemData
@export var data: ItemData:
	get:
		return _data
	set(value):
		_data = value
		_update_visual()

@onready var sprite_2d: Sprite2D = $Sprite2D
@onready var prompt = $Prompt

var player_in_range: Node2D = null

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	_update_visual()

func _update_visual() -> void:
	if data and is_instance_valid(sprite_2d):
		sprite_2d.texture = data.item_texture
		sprite_2d.centered = true 
	if data and is_instance_valid(prompt):
		prompt.set_content(data.item_name)
		prompt.visible = is_instance_valid(player_in_range)

func _on_body_entered(body: Node2D) -> void:
	if body.is_in_group("player"):
		player_in_range = body
		prompt.visible = data != null
			
func _on_body_exited(body: Node2D) -> void:
	if body == player_in_range:
		player_in_range = null
		prompt.hide()
			
func _unhandled_input(event: InputEvent) -> void:
	if player_in_range and not is_queued_for_deletion() and event.is_action_pressed("interact"):
		get_viewport().set_input_as_handled()
		use_item(player_in_range)

func use_item(body: Node2D) -> void:
	if data:
		if data.item_type == ItemData.Type.HEALTH_POTION:
			print("Used health potion: ", data.item_name)
			body.health_component.heal(data.restore_amount)

		elif data.item_type == ItemData.Type.MANA_POTION:
			print("Used mana potion: ", data.item_name)
			body.restore_mana(data.restore_amount)
			
		elif data.item_type == ItemData.Type.GUN:
			if data.weapon_data == null:
				push_error("Weapon pickup is missing WeaponData.")
				return
			body.equip_weapon(data.weapon_data, global_position)
			print("Equipped weapon: ", data.item_name)
		Audio.play_ui(Audio.PICKUP, -3.0)
			
	queue_free()
	GlobalData.request_save()
