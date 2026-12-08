extends StaticBody2D

@onready var sprite_2d: Sprite2D = $Sprite2D
@onready var collision: CollisionShape2D = $Collision
@onready var hurt_box: Area2D = $HurtBox

const EXPLOSION = preload("uid://bm54psv80h73n")
const CRATE_LOOT := preload("res://scripts/props/crate_loot.gd")
@export var status_effect: StatusEffect  

var is_broken: bool = false

func _ready() -> void:
	hurt_box.area_entered.connect(_on_hurt_box_area_entered)

func _on_hurt_box_area_entered(area: Area2D) -> void:
	if is_broken:
		return
	if area is Bullet and area.claim_target_hit():
		call_deferred("_explode", area)

func _explode(area: Area2D) -> void:
	if is_broken:
		return
	is_broken = true
	
	collision.set_deferred("disabled", true)
	hurt_box.set_deferred("monitoring", false)
	hurt_box.set_deferred("collision_layer", 0)
	sprite_2d.hide()
	
	#explosion
	var explosion = EXPLOSION.instantiate()
	explosion.visible = false
	get_tree().current_scene.add_child(explosion)
	explosion.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	explosion.global_position = global_position
	explosion.reset_physics_interpolation()
	CRATE_LOOT.drop_at(self, sprite_2d.global_position)
	GlobalData.request_save()
	
	await get_tree().process_frame
	explosion.visible = true
	
	if is_instance_valid(area):
		area.queue_free()
	
	await get_tree().create_timer(0.1).timeout
	queue_free()

func break_from_impact() -> void:
	if is_broken:
		return
	_explode(null)
