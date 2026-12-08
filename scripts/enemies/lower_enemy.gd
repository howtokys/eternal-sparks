extends DungeonEnemy

enum Role { BOAR, APE, SHARK, PHANTOM }
enum Phase { SPAWN, HUNT, WINDUP, ACTION, RECOVERY }

const BULLET := preload("res://scenes/combat/bullet.tscn")
const CHARGE_SPEED := 158.0
const CHARGE_TIME := 0.37
const BITE_RANGE := 19.0
const BITE_WINDUP := 0.26
const LEAP_TIME := 0.34
const APE_SLAM_RADIUS := 24.0
const PHANTOM_STRIKE_RADIUS := 16.0
const SHARK_MIN_RANGE := 52.0
const WINDUP_CUES := [Audio.Cue.BOAR_WINDUP, Audio.Cue.APE_WINDUP,
	Audio.Cue.SHARK_WINDUP, Audio.Cue.PHANTOM_WINDUP]

@export var role: Role
@export var attack_range := 55.0
@export var windup_time := 0.5
@export var recovery_time := 0.8

var phase := Phase.SPAWN
var time_left := 0.32
var direction := Vector2.RIGHT
var aim_point := Vector2.ZERO
var attack_hit := false
var biting := false
var warning_time := 0.0
var warning_length := 0.0
var strafe_sign := 1.0
var sprite_home: Vector2

func _ready() -> void:
	super._ready()
	sprite_home = sprite.position

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if defeated or phase != Phase.ACTION or is_frozen():
		return
	if role == Role.BOAR:
		if not attack_hit and is_instance_valid(player):
			if global_position.distance_to(target_position()) <= 16.0 and has_clear_path(target_position()):
				attack_hit = true
				player.take_damage(2)
		if get_slide_collision_count() > 0 or time_left <= 0.0:
			_recover()
	elif role == Role.APE and (get_slide_collision_count() > 0 or time_left <= 0.0):
		Audio.play_cue(Audio.Cue.SLAM, global_position, -7.0)
		_hit_near(global_position, APE_SLAM_RADIUS, 2)
		attack_effect(global_position, direction, &"ring", warning_color, APE_SLAM_RADIUS)
		_recover()

func _update_behavior(delta: float) -> void:
	time_left = move_toward(time_left, 0.0, delta)
	queue_redraw()
	match phase:
		Phase.SPAWN:
			animate(&"spawn")
			if time_left <= 0.0:
				phase = Phase.HUNT
		Phase.HUNT:
			_hunt(delta)
		Phase.WINDUP:
			animate(&"windup")
			if time_left <= 0.0:
				_execute()
		Phase.ACTION:
			if role == Role.BOAR:
				velocity = direction * CHARGE_SPEED
			elif role == Role.APE:
				var progress := 1.0 - time_left / LEAP_TIME
				sprite.position.y = sprite_home.y - sin(progress * PI) * 11.0
				velocity = (aim_point - global_position).limit_length(120.0 * delta) / delta
		Phase.RECOVERY:
			if time_left < recovery_time - 0.23:
				animate(&"idle")
				if role == Role.PHANTOM and is_instance_valid(player):
					var toward := global_position.direction_to(target_position())
					velocity = toward.orthogonal() * move_speed * strafe_sign
					face(toward)
					animate(&"walk")
			if time_left <= 0.0:
				phase = Phase.HUNT

func _hunt(delta: float) -> void:
	var shot_range := Vector2(SHARK_MIN_RANGE, attack_range) if role == Role.SHARK else Vector2.ZERO
	if not spot_player():
		investigate_or_roam(delta, shot_range)
		return
	var offset := last_seen - global_position
	var distance := offset.length()
	if distance > attack_range or not has_clear_path(last_seen):
		move_along_route(last_seen, delta, 1.0, shot_range)
		return
	if role == Role.SHARK and distance < SHARK_MIN_RANGE and move_along_route(last_seen, delta, 1.0, shot_range):
		return
	var toward := offset.normalized()
	face(toward)
	direction = toward if not toward.is_zero_approx() else Vector2.RIGHT
	aim_point = _ape_landing_point(offset) if role == Role.APE else last_seen
	biting = role == Role.BOAR and distance <= BITE_RANGE
	phase = Phase.WINDUP
	Audio.play_cue(WINDUP_CUES[role], global_position)
	warning_time = BITE_WINDUP if biting else windup_time
	time_left = warning_time
	if role == Role.BOAR and not biting:
		warning_length = _clear_charge_length()
	animate(&"windup")

func _clear_charge_length() -> float:
	var reach := CHARGE_SPEED * CHARGE_TIME + 16.0
	var ray := PhysicsRayQueryParameters2D.create(global_position, global_position + direction * reach, SIGHT_MASK, [get_rid()])
	var hit := get_world_2d().direct_space_state.intersect_ray(ray)
	return reach if hit.is_empty() else global_position.distance_to(hit.position)

func _ape_landing_point(offset: Vector2) -> Vector2:
	var step := offset.limit_length(40.0)
	while step.length_squared() >= 64.0:
		var point := global_position + step
		if navigation.can_step(global_position, point):
			return point
		step = step.move_toward(Vector2.ZERO, 4.0)
	return global_position

func _execute() -> void:
	animate(&"attack")
	match role:
		Role.BOAR:
			if biting:
				Audio.play_cue(Audio.Cue.SWEEP, global_position, -12.0)
				attack_effect(global_position, direction, &"slash", warning_color, BITE_RANGE, 0.8)
				if is_instance_valid(player) and direction.dot(global_position.direction_to(target_position())) >= 0.5:
					_hit_near(global_position, BITE_RANGE, 1)
				_recover()
				return
			Audio.play_cue(Audio.Cue.RUSH, global_position, -8.0)
			attack_effect(global_position, direction, &"rush", warning_color, 24.0)
			attack_hit = false
			phase = Phase.ACTION
			time_left = CHARGE_TIME
		Role.APE:
			set_collision_mask_value(1, false)
			phase = Phase.ACTION
			time_left = LEAP_TIME
		Role.SHARK:
			Audio.play_cue(Audio.Cue.HOSTILE_SHOT, global_position, -7.0)
			_fire()
			attack_effect(global_position + direction * 13.0 + Vector2.UP * 3.0, direction, &"flash", warning_color, 12.0)
			_recover()
		Role.PHANTOM:
			Audio.play_cue(Audio.Cue.BLIGHT, aim_point, -9.0)
			_hit_near(aim_point, PHANTOM_STRIKE_RADIUS, 1)
			attack_effect(aim_point, direction, &"ring", warning_color, PHANTOM_STRIKE_RADIUS)
			strafe_sign *= -1.0
			_recover()

func weapon_damage_multiplier(element: String) -> float:
	match role:
		Role.BOAR:
			if phase == Phase.ACTION:
				return 0.60
			if phase == Phase.RECOVERY:
				return 1.40
		Role.APE:
			if element == "burn":
				return 1.5
			if element == "frost":
				return 0.65
		Role.SHARK:
			if phase == Phase.RECOVERY:
				return 1.35
		Role.PHANTOM:
			if element in ["storm", "beam"]:
				return 1.5
			if phase == Phase.RECOVERY:
				return 1.25
	return 1.0

func chill_movement_scale() -> float:
	# An airborne ape still lands on the advertised mark after a chill.
	return 1.0 if role == Role.APE and phase == Phase.ACTION else super.chill_movement_scale()

func _recover() -> void:
	if role == Role.APE:
		set_collision_mask_value(1, true)
	phase = Phase.RECOVERY
	time_left = recovery_time
	sprite.position = sprite_home
	queue_redraw()

func _hit_near(center: Vector2, radius: float, amount: int) -> void:
	if not is_instance_valid(player):
		return
	var point := target_position()
	if center.distance_squared_to(point) <= radius * radius and has_clear_path(point):
		player.take_damage(amount)

func _fire() -> void:
	var world := get_tree().current_scene
	var muzzle := global_position + direction * 13.0 + Vector2.UP * 3.0
	var bullet: Bullet = BULLET.instantiate()
	bullet.hostile = true
	bullet.speed = 230
	bullet.despawn_time = 0.85
	bullet.target_position = muzzle.direction_to(aim_point)
	bullet.rotation = bullet.target_position.angle()
	bullet.position = muzzle
	if world is Node2D:
		bullet.position = world.to_local(muzzle)
		bullet.rotation -= world.global_rotation
	bullet.get_node("Sprite2D").modulate = warning_color
	bullet.prepare_launch(global_position)
	world.add_child(bullet)
	bullet.reset_physics_interpolation()

func _on_died() -> void:
	sprite.position = sprite_home
	queue_redraw()
	super._on_died()

func _draw() -> void:
	if defeated:
		return
	if phase == Phase.WINDUP:
		var color := windup_color(1.0 - time_left / maxf(warning_time, 0.01))
		match role:
			Role.BOAR:
				if biting:
					var jaw := direction * 9.0
					var side := direction.orthogonal() * 4.0
					draw_polyline(PackedVector2Array([jaw + side, jaw + direction * 6.0, jaw - side]), color, 2.0)
				else:
					draw_dashed_line(Vector2.ZERO, direction * warning_length, Color("#573322"), 4.0, 7.0)
					draw_dashed_line(Vector2.ZERO, direction * warning_length, color, 2.0, 7.0)
			Role.APE:
				draw_arc(to_local(aim_point).round(), APE_SLAM_RADIUS, 0.0, TAU, 24, color, 1.5)
			Role.SHARK:
				var muzzle := (direction * 13.0 + Vector2.UP * 3.0).round()
				draw_rect(Rect2(muzzle - Vector2.ONE, Vector2(3, 3)), color)
				draw_dashed_line(muzzle, to_local(aim_point), Color(color, color.a * 0.7), 1.0, 5.0)
			Role.PHANTOM:
				var center := to_local(aim_point).round()
				draw_circle(center, PHANTOM_STRIKE_RADIUS, Color(color, color.a * 0.2))
				draw_arc(center, PHANTOM_STRIKE_RADIUS, 0.0, TAU, 20, color, 1.5)
	elif role == Role.APE and phase == Phase.ACTION:
		draw_arc(to_local(aim_point).round(), APE_SLAM_RADIUS, 0.0, TAU, 24, warning_color, 1.5)
