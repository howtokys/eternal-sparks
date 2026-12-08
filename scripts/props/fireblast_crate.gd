extends StaticBody2D

@onready var sprite_2d: Sprite2D = $Sprite2D
@onready var collision: CollisionShape2D = $Collision
@onready var hurt_box: Area2D = $HurtBox

const EXPLOSION = preload("uid://bm54psv80h73n")
@export var status_effect: StatusEffect  

var is_broken: bool = false

func _ready() -> void:
	hurt_box.area_entered.connect(_on_hurt_box_area_entered)

func _on_hurt_box_area_entered(area: Area2D) -> void:
	if is_broken:
		return
	if area is Bullet:
		if area.claim_target_hit():
			break_from_impact()
	elif area is WeaponHitbox and area.claim_target_hit(self):
		break_from_impact()

func _explode() -> void:
	if is_broken:
		return
	is_broken = true
	
	collision.set_deferred("disabled", true)
	hurt_box.set_deferred("monitoring", false)
	hurt_box.set_deferred("collision_layer", 0)
	sprite_2d.hide()
	
	var explosion := EXPLOSION.instantiate() as Area2D
	if status_effect != null:
		explosion.status_effect = status_effect
	explosion.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var room := get_tree().current_scene
	explosion.position = room.to_local(global_position) if room is Node2D else global_position
	room.add_child(explosion)
	explosion.reset_physics_interpolation()
	GlobalData.request_save()
	
	await get_tree().create_timer(0.1).timeout
	queue_free()

func break_from_impact() -> void:
	if is_broken:
		return
	_explode.call_deferred()
