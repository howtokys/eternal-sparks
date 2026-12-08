extends DungeonEnemy

enum Role { BOAR, APE, SHARK, PHANTOM }
enum Phase { SPAWN, HUNT, WINDUP, ACTION, RECOVERY }

const BULLET := preload("res://scenes/combat/bullet.tscn")
const CHARGE_SPEED := 158.0
const LEAP_TIME := 0.34
const SHARK_MIN_RANGE := 42.0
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
var strafe_sign := 1.0
var sprite_home: Vector2

func _ready() -> void:
	super._ready()
	sprite_home = sprite.position

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if defeated or phase != Phase.ACTION or status.has_effect(&"freeze"):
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
		_hit_near(global_position, 20.0, 2)
		attack_effect(global_position, direction, &"ring", warning_color, 20.0)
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
	if distance > attack_range:
		move_along_route(last_seen, delta, 1.0, shot_range)
		return
	if role == Role.SHARK and distance < SHARK_MIN_RANGE and move_along_route(last_seen, delta, 1.0, shot_range):
		return
	var toward := offset.normalized()
	face(toward)
	direction = toward if not toward.is_zero_approx() else Vector2.RIGHT
	aim_point = global_position + offset.limit_length(40.0) if role == Role.APE else last_seen
	phase = Phase.WINDUP
	Audio.play_cue(WINDUP_CUES[role], global_position)
	time_left = windup_time
	animate(&"windup")

func _execute() -> void:
	animate(&"attack")
	match role:
		Role.BOAR:
			Audio.play_cue(Audio.Cue.RUSH, global_position, -8.0)
			attack_effect(global_position, direction, &"rush", warning_color, 24.0)
			attack_hit = false
			phase = Phase.ACTION
			time_left = 0.37
		Role.APE:
			phase = Phase.ACTION
			time_left = LEAP_TIME
		Role.SHARK:
			Audio.play_cue(Audio.Cue.HOSTILE_SHOT, global_position, -7.0)
			_fire()
			attack_effect(global_position + direction * 13.0 + Vector2.UP * 3.0, direction, &"flash", warning_color, 12.0)
			_recover()
		Role.PHANTOM:
			Audio.play_cue(Audio.Cue.BLIGHT, aim_point, -9.0)
			_hit_near(aim_point, 13.0, 1)
			attack_effect(aim_point, direction, &"ring", warning_color, 13.0)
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

func _recover() -> void:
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
		var color := windup_color(1.0 - time_left / windup_time)
		match role:
			Role.BOAR:
				draw_arc(Vector2(0, 5), 9.0, 0.0, TAU, 16, color, 1.0)
			Role.APE:
				draw_arc(to_local(aim_point).round(), 20.0, 0.0, TAU, 20, color, 1.0)
			Role.SHARK:
				var muzzle := (direction * 13.0 + Vector2.UP * 3.0).round()
				draw_rect(Rect2(muzzle - Vector2.ONE, Vector2(3, 3)), color)
			Role.PHANTOM:
				draw_arc(to_local(aim_point).round(), 13.0, 0.0, TAU, 16, color, 1.0)
	elif role == Role.APE and phase == Phase.ACTION:
		draw_arc(to_local(aim_point).round(), 20.0, 0.0, TAU, 20, warning_color, 1.0)
