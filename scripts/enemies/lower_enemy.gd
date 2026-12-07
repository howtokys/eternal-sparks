extends DungeonEnemy

enum Role { BOAR, APE, SHARK, PHANTOM }
enum Phase { SPAWN, HUNT, WINDUP, ACTION, RECOVERY }

const BULLET := preload("res://scenes/combat/bullet.tscn")
const CHARGE_SPEED := 158.0
const LEAP_TIME := 0.34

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
		_hit_near(global_position, 20.0, 2)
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
			_hunt()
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

func _hunt() -> void:
	if not is_instance_valid(player):
		animate(&"idle")
		return
	var point := target_position()
	var offset := point - global_position
	var distance := offset.length()
	if distance > sight_range or not has_clear_path(point):
		animate(&"idle")
		return
	var toward := offset.normalized()
	face(toward)
	if role == Role.SHARK and distance < 42.0:
		velocity = -toward * move_speed
	elif distance <= attack_range:
		direction = toward if not toward.is_zero_approx() else Vector2.RIGHT
		aim_point = global_position + offset.limit_length(40.0) if role == Role.APE else point
		phase = Phase.WINDUP
		time_left = windup_time
		animate(&"windup")
		return
	else:
		velocity = toward * move_speed
	animate(&"walk")

func _execute() -> void:
	animate(&"attack")
	match role:
		Role.BOAR:
			attack_hit = false
			phase = Phase.ACTION
			time_left = 0.37
		Role.APE:
			phase = Phase.ACTION
			time_left = LEAP_TIME
		Role.SHARK:
			_fire()
			_recover()
		Role.PHANTOM:
			_hit_near(aim_point, 13.0, 1)
			strafe_sign *= -1.0
			_recover()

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
	bullet.get_node("Sprite2D").modulate = Color("#ff936f")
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
	if role == Role.PHANTOM and phase == Phase.WINDUP:
		var progress := 1.0 - time_left / windup_time
		draw_arc(to_local(aim_point).round(), 13.0, 0.0, TAU, 16, Color(0.79, 0.54, 0.92, 0.45 + progress * 0.45), 1.0)
	elif role == Role.APE and (phase == Phase.WINDUP or phase == Phase.ACTION):
		draw_arc(to_local(aim_point).round(), 20.0, 0.0, TAU, 20, Color("#74c5df"), 1.0)
	elif role == Role.BOAR and phase == Phase.WINDUP:
		for distance in [14.0, 22.0, 30.0]:
			var start: Vector2 = direction * distance
			draw_line(start.round(), (start + direction * 4.0).round(), Color("#e6a26c"), 1.0)
