extends CharacterBody2D
class_name DungeonEnemy

const DAMAGE_NUMBER = preload("res://scenes/effects/damage_number.tscn")
const SIGHT_MASK := 2

@export var move_speed := 42.0
@export var sight_range := 96.0

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var health_component: HealthComponent = $HealthComponent
@onready var hurt_box: Area2D = $HurtBox
@onready var reset_timer: Timer = $HitCountResetTimer
@onready var status: StatusEffectComponent = $StatusEffectComponent

var player: DungeonPlayer
var knockback := Vector2.ZERO
var defeated := false
var room_path := ""
var spawn_path := ""
var recent_damage := 0
var active_label: Label
var burn_left := 0.0
var burn_tick := 0.0
var slow_left := 0.0
var hurt_left := 0.0

func _ready() -> void:
	# Preserve saved defeats for enemies authored directly into a room scene.
	if owner != null and owner.get_parent() == get_tree().root:
		room_path = owner.scene_file_path
		spawn_path = String(owner.get_path_to(self))
		if GlobalData.enemy_was_defeated(room_path, spawn_path):
			hide()
			queue_free()
			return
	hurt_box.area_entered.connect(_on_hurt_box_area_entered)
	health_component.died.connect(_on_died)
	reset_timer.timeout.connect(_reset_hit_counter)

func _physics_process(delta: float) -> void:
	if defeated:
		return
	_update_weapon_effects(delta)
	if defeated:
		return
	if not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("player") as DungeonPlayer
	hurt_left = move_toward(hurt_left, 0.0, delta)
	if status.has_effect(&"freeze"):
		velocity = Vector2.ZERO
		knockback = Vector2.ZERO
		sprite.pause()
		return
	velocity = Vector2.ZERO
	_update_behavior(delta)
	if slow_left > 0.0:
		velocity *= 0.5
	velocity += knockback
	knockback = knockback.move_toward(Vector2.ZERO, 480.0 * delta)
	move_and_slide()

func _update_behavior(_delta: float) -> void:
	pass

func target_position() -> Vector2:
	return player.get_node("CollisionShape2D").global_position

func has_clear_path(point: Vector2) -> bool:
	if global_position.is_equal_approx(point):
		return true
	var query := PhysicsRayQueryParameters2D.create(global_position, point, SIGHT_MASK, [get_rid()])
	query.hit_from_inside = true
	var space := get_world_2d().direct_space_state
	while true:
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			return true
		if not hit.collider.is_in_group("enemy"):
			return false
		query.exclude = query.exclude + [hit.rid]
	return false

func face(direction: Vector2) -> void:
	if absf(direction.x) > 0.05:
		sprite.flip_h = direction.x < 0.0

func animate(motion: StringName) -> void:
	sprite.play(&"hurt" if hurt_left > 0.0 and motion in [&"idle", &"walk"] else motion)

func _on_hurt_box_area_entered(area: Area2D) -> void:
	if defeated:
		return
	if area is Bullet:
		if not area.hit_enemy(self):
			return
	elif area is WeaponHitbox:
		if not area.claim_target_hit(self):
			return
		knockback += area.global_position.direction_to(global_position) * area.knockback
	elif not area.is_in_group("enemy_attack") or not "damage" in area:
		return

	take_damage(area.damage)
	if defeated or not "element" in area:
		return
	match area.element:
		"burn":
			burn_left = 3.0
			burn_tick = 0.0
		"slow", "frost":
			slow_left = 2.0

func _update_weapon_effects(delta: float) -> void:
	if burn_left > 0.0:
		burn_left -= delta
		burn_tick -= delta
		if burn_tick <= 0.0:
			burn_tick = 1.0
			take_damage(1)
	slow_left = move_toward(slow_left, 0.0, delta)

func take_damage(amount: int) -> void:
	if defeated or amount <= 0:
		return
	hurt_left = 0.12
	recent_damage += amount
	if not is_instance_valid(active_label):
		active_label = DAMAGE_NUMBER.instantiate()
		active_label.z_index = 100
		get_tree().current_scene.add_child(active_label)
	active_label.display(recent_damage, global_position + Vector2(0, -16))
	reset_timer.start()
	health_component.take_damage(amount)

func _reset_hit_counter() -> void:
	recent_damage = 0
	active_label = null

func _on_died() -> void:
	if defeated:
		return
	defeated = true
	remove_from_group("enemy")
	set_physics_process(false)
	set_deferred("collision_layer", 0)
	hurt_box.set_deferred("monitoring", false)
	hurt_box.set_deferred("collision_layer", 0)
	if not room_path.is_empty():
		GlobalData.record_enemy_defeat(room_path, spawn_path)
	if not get_tree().current_scene.is_in_group("practice_room"):
		GlobalData.drop_money(global_position, 1.0)
		GlobalData.drop_mana(global_position, 1.0)
		GlobalData.enemy_defeated.emit()

	sprite.play(&"death")
	await sprite.animation_finished
	queue_free()
