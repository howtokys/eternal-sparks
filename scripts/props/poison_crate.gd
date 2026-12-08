extends StaticBody2D

@onready var sprite_2d: Sprite2D = $Sprite2D
@onready var collision: CollisionShape2D = $Collision
@onready var hurt_box: Area2D = $HurtBox

const GAS_CLOUD = preload("uid://b3p5nwjj5sfyf")
const BREAK_SOUND = preload("res://sounds/world/poison_crate_break.wav")
const CRATE_LOOT := preload("res://scripts/props/crate_loot.gd")

var is_broken: bool = false

func _ready() -> void:
	hurt_box.area_entered.connect(_on_hurt_box_area_entered)

func _on_hurt_box_area_entered(area: Area2D) -> void:
	if is_broken:
		return
	if area is Bullet and area.claim_target_hit():
		call_deferred("_break_crate", area)

func _break_crate(area: Area2D) -> void:
	if is_broken:
		return
	is_broken = true
	Audio.play_world_sfx(BREAK_SOUND, global_position, randf_range(0.95, 1.05))
	
	var hit_direction = Vector2.RIGHT
	if area and "target_position" in area:
		hit_direction = area.target_position.normalized()
	
	collision.set_deferred("disabled", true)
	hurt_box.set_deferred("monitoring", false)
	hurt_box.set_deferred("collision_layer", 0)
	sprite_2d.hide()
	
	var gas = GAS_CLOUD.instantiate()
	gas.visible = false
	get_tree().current_scene.add_child(gas)
	
	gas.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	gas.global_position = global_position
	gas.reset_physics_interpolation()
	CRATE_LOOT.drop_at(self, sprite_2d.global_position)
	GlobalData.request_save()
	
	await get_tree().process_frame
	gas.visible = true
	
	if is_instance_valid(area):
		area.queue_free()
	
	await get_tree().create_timer(0.1).timeout
	queue_free()
	
func break_from_impact() -> void:
	if is_broken:
		return
	_break_crate(null)
