extends Area2D

const PICKUP_RADIUS := 8.0
@export var attract_radius := 40.0
@export var attract_speed := 320.0

var _data: ItemData
@export var data: ItemData:
	get:
		return _data
	set(value):
		_data = value
		_update_visual()

@onready var sprite_2d: Sprite2D = $Sprite2D
@onready var prompt = $Prompt

var player_in_range: Node2D
var player: Node2D
var attracted := false

func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)
	_update_visual()

func _update_visual() -> void:
	if not is_instance_valid(sprite_2d):
		return
	set_physics_process(_is_potion())
	if data:
		sprite_2d.texture = data.item_texture
		sprite_2d.centered = true 
	if data and is_instance_valid(prompt):
		prompt.set_content(data.item_name)
		prompt.visible = not _is_potion() and is_instance_valid(player_in_range)

func _is_potion() -> bool:
	return data != null and data.item_type in [ItemData.Type.HEALTH_POTION, ItemData.Type.MANA_POTION]

func _physics_process(delta: float) -> void:
	if is_queued_for_deletion():
		return
	if not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("player") as Node2D
	if player == null or not player.can_restore_stat(_potion_stat(player), data.restore_amount):
		attracted = false
		return
	if player == player_in_range:
		use_item(player)
		return
	var target := player.global_position
	if not attracted and global_position.distance_squared_to(target) > attract_radius * attract_radius:
		return
	attracted = true
	global_position = global_position.move_toward(target, attract_speed * delta)
	if global_position.distance_squared_to(target) <= PICKUP_RADIUS * PICKUP_RADIUS:
		use_item(player)

func _potion_stat(body: Node2D) -> int:
	return body.Stat.HEALTH if data.item_type == ItemData.Type.HEALTH_POTION else body.Stat.MANA

func _on_body_entered(body: Node2D) -> void:
	if not body.is_in_group("player"):
		return
	player_in_range = body
	if _is_potion():
		use_item(body)
	else:
		prompt.visible = data != null
			
func _on_body_exited(body: Node2D) -> void:
	if body == player_in_range:
		player_in_range = null
		prompt.hide()
			
func _unhandled_input(event: InputEvent) -> void:
	if is_instance_valid(player_in_range) and data != null and not _is_potion() \
			and not is_queued_for_deletion() and event.is_action_pressed("interact"):
		get_viewport().set_input_as_handled()
		use_item(player_in_range)

func use_item(body: Node2D) -> void:
	if data == null or is_queued_for_deletion() or body.health_component.current_health <= 0:
		return
	match data.item_type:
		ItemData.Type.HEALTH_POTION, ItemData.Type.MANA_POTION:
			if not body.restore_stat(_potion_stat(body), data.restore_amount):
				return
		ItemData.Type.GUN:
			if data.weapon_data == null:
				push_error("Weapon pickup is missing WeaponData.")
				return
			body.equip_weapon(data.weapon_data, global_position)
	Audio.play_ui(Audio.PICKUP, -3.0)
	queue_free()
	GlobalData.request_save()
