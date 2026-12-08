extends CharacterBody2D
class_name DungeonEnemy

const DAMAGE_NUMBER = preload("res://scenes/effects/damage_number.tscn")
const SIGHT_MASK := 2
const ATTACK_SWEEP := preload("res://scripts/effects/attack_sweep.gd")
const RoomNavigation := preload("res://scripts/enemies/room_navigation.gd")
const ELEMENT_CUE := preload("res://scripts/effects/enemy_element_cue.gd")
const SEARCH_TIME := 5.0
const ROAM_RADIUS := 26.0
const BURN_DURATION := 2.7
const BURN_INTERVAL := 1.0
const CHILL_DURATION := 1.8
const FREEZE_DURATION := 0.65
const THAW_IMMUNITY := 1.6

@export var move_speed := 42.0
@export var sight_range := 96.0
@export var warning_color := Color("#ffe1a1")

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var health_component: HealthComponent = $HealthComponent
@onready var hurt_box: Area2D = $HurtBox
@onready var reset_timer: Timer = $HitCountResetTimer
@onready var status: StatusEffectComponent = $StatusEffectComponent

var player: DungeonPlayer
var knockback := Vector2.ZERO
var defeated := false
var encounter_active := true
var hunting_in_encounter := false
var room_path := ""
var spawn_path := ""
var recent_damage := 0
var active_label: Label
var burn_left := 0.0
var burn_tick := 0.0
var chill_left := 0.0
var chill_stacks := 0
var freeze_left := 0.0
var thaw_left := 0.0
var element_cue: ELEMENT_CUE
var hurt_left := 0.0
var navigation: RoomNavigation
var spawn_position: Vector2
var last_seen := Vector2.INF
var search_left := 0.0
var roam_target := Vector2.INF
var roam_wait := 0.0
var roam_rng := RandomNumberGenerator.new()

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
	navigation = RoomNavigation.new(self, $BodyCollisionShape, SIGHT_MASK)
	element_cue = ELEMENT_CUE.new()
	element_cue.z_index = 4
	element_cue.span = maxf(7.0, ($BodyCollisionShape.shape as RectangleShape2D).size.x * 0.5)
	element_cue.hide()
	add_child(element_cue)
	element_cue.set_process(false)
	spawn_position = global_position
	roam_rng.seed = get_instance_id()
	roam_wait = roam_rng.randf_range(0.3, 1.1)

func _physics_process(delta: float) -> void:
	if defeated:
		return
	_update_weapon_effects(delta)
	if defeated:
		return
	if not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("player") as DungeonPlayer
	hurt_left = move_toward(hurt_left, 0.0, delta)
	if is_frozen():
		velocity = Vector2.ZERO
		knockback = Vector2.ZERO
		sprite.pause()
		return
	velocity = Vector2.ZERO
	_update_behavior(delta)
	velocity *= chill_movement_scale()
	velocity += knockback
	knockback = knockback.move_toward(Vector2.ZERO, 480.0 * delta)
	move_and_slide()

func _update_behavior(_delta: float) -> void:
	pass

func target_position() -> Vector2:
	return player.get_node("CollisionShape2D").global_position

func has_clear_path(point: Vector2) -> bool:
	return navigation.clear_sight(global_position, point)

func spot_player() -> bool:
	if not is_instance_valid(player):
		return false
	var point := target_position()
	if not navigation.contains_point(point):
		return false
	if not hunting_in_encounter and (global_position.distance_squared_to(point) > sight_range * sight_range \
			or not has_clear_path(point)):
		return false
	last_seen = point
	search_left = SEARCH_TIME
	roam_target = Vector2.INF
	return true

func move_along_route(point: Vector2, delta: float, speed_scale := 1.0, shot_range := Vector2.ZERO) -> bool:
	var waypoint := navigation.next_point(point, delta, shot_range)
	var offset := waypoint - global_position
	if offset.is_zero_approx():
		animate(&"idle")
		return false
	velocity = offset.limit_length(move_speed * speed_scale * delta) / delta
	face(velocity)
	animate(&"walk")
	return true

func investigate_or_roam(delta: float, shot_range := Vector2.ZERO) -> void:
	if last_seen != Vector2.INF:
		search_left -= delta
		if search_left > 0.0:
			if not move_along_route(last_seen, delta, 1.0, shot_range):
				search_left = minf(search_left, 0.6)
			return
		last_seen = Vector2.INF
		roam_wait = 0.5

	if roam_target != Vector2.INF:
		if move_along_route(roam_target, delta, 0.6):
			return
		roam_target = Vector2.INF
		roam_wait = roam_rng.randf_range(0.7, 1.5)

	roam_wait -= delta
	animate(&"idle")
	if roam_wait > 0.0:
		return
	if global_position.distance_to(spawn_position) > ROAM_RADIUS:
		move_along_route(spawn_position, delta, 0.6)
		return
	roam_wait = 0.8
	for attempt in 6:
		var candidate := spawn_position + Vector2.from_angle(roam_rng.randf_range(0.0, TAU)) * roam_rng.randf_range(10.0, ROAM_RADIUS)
		if global_position.distance_to(candidate) >= 8.0 and navigation.can_step(global_position, candidate):
			roam_target = candidate
			return

func face(direction: Vector2) -> void:
	if absf(direction.x) > 0.05:
		sprite.flip_h = direction.x < 0.0

func animate(motion: StringName) -> void:
	sprite.play(&"hurt" if hurt_left > 0.0 and motion in [&"idle", &"walk"] else motion)

func presses_player_body(player_shape: CollisionShape2D) -> bool:
	if not encounter_active:
		return false
	var body := $BodyCollisionShape as CollisionShape2D
	var enemy_box := body.shape as RectangleShape2D
	var player_box := player_shape.shape as RectangleShape2D
	var reach := (enemy_box.size * body.global_scale.abs() + player_box.size * player_shape.global_scale.abs()) * 0.5
	var separation := (body.global_position - player_shape.global_position).abs()
	return separation.x <= reach.x + 1.5 and separation.y <= reach.y + 1.5

func attack_effect(point: Vector2, bearing: Vector2, style: StringName, color: Color, reach: float, half_angle := 1.0) -> void:
	ATTACK_SWEEP.spawn(get_tree().current_scene, point, bearing, style, color, reach, half_angle)

func windup_color(progress: float) -> Color:
	var color := warning_color
	color.a *= lerpf(0.45, 1.0, clampf(progress, 0.0, 1.0))
	return color

func _on_hurt_box_area_entered(area: Area2D) -> void:
	if defeated:
		return
	if area is Bullet:
		if not area.hit_enemy(self):
			return
	elif area is WeaponHitbox:
		if not area.claim_target_hit(self):
			return
	elif not area.is_in_group("enemy_attack") or not "damage" in area:
		return

	var element: String = area.element if "element" in area else ""
	var push: float = area.knockback if "knockback" in area else 0.0
	receive_weapon_hit(area.damage, element, area.global_position, push)

func receive_weapon_hit(amount: int, element: String, source: Vector2, push := 0.0) -> void:
	if defeated or not encounter_active or amount <= 0:
		return
	knockback += source.direction_to(global_position) * push * weapon_push_scale(element)
	take_damage(maxi(1, roundi(amount * weapon_damage_multiplier(element))))
	if defeated:
		return
	match element:
		"burn":
			if burn_left <= 0.0:
				burn_tick = 0.65
			burn_left = BURN_DURATION
		"slow", "frost":
			_apply_chill()
		"storm":
			knockback += source.direction_to(global_position) * 65.0
			attack_effect(global_position, Vector2.RIGHT, &"ring", Color("#a4dcff"), 12.0)
	_update_element_cue()

func weapon_damage_multiplier(_element: String) -> float:
	return 1.0

func weapon_push_scale(_element: String) -> float:
	return 1.0

func can_freeze_from_weapon() -> bool:
	return true

func is_frozen() -> bool:
	return freeze_left > 0.0 or status.has_effect(&"freeze")

func chill_movement_scale() -> float:
	return 1.0 - chill_stacks * 0.18

func _apply_chill() -> void:
	if freeze_left > 0.0 or thaw_left > 0.0:
		return
	chill_left = CHILL_DURATION
	if not can_freeze_from_weapon():
		chill_stacks = 1
		return
	chill_stacks += 1
	if chill_stacks >= 3:
		chill_stacks = 0
		chill_left = 0.0
		freeze_left = FREEZE_DURATION

func _update_weapon_effects(delta: float) -> void:
	if burn_left > 0.0:
		burn_tick -= minf(burn_left, delta)
		burn_left = move_toward(burn_left, 0.0, delta)
		while burn_tick <= 0.0 and not defeated:
			burn_tick += BURN_INTERVAL
			element_cue.burn_flash = 0.18
			take_damage(1)
	chill_left = move_toward(chill_left, 0.0, delta)
	if chill_left <= 0.0:
		chill_stacks = 0
	if freeze_left > 0.0:
		freeze_left = move_toward(freeze_left, 0.0, delta)
		if freeze_left <= 0.0:
			thaw_left = THAW_IMMUNITY
	else:
		thaw_left = move_toward(thaw_left, 0.0, delta)
	_update_element_cue()

func _update_element_cue() -> void:
	element_cue.position = sprite.position + Vector2(0, 7)
	element_cue.show_effects(not defeated and burn_left > 0.0,
		chill_stacks if not defeated else 0, not defeated and freeze_left > 0.0)

func take_damage(amount: int) -> void:
	if defeated or not encounter_active or amount <= 0:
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
	element_cue.hide()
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
