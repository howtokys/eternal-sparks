extends DungeonEnemy
class_name DungeonBoss

enum Move { SWEEP, CHARGE, VOLLEY, STOMP, LEAP, QUAKE, CLAW, SPIT, BLIGHT }
enum Stage { SPAWN, APPROACH, WINDUP, ACTIVE, RECOVERY }

const BULLET := preload("res://scenes/combat/bullet.tscn")
const WINDUP := [0.48, 0.62, 0.55, 0.66, 0.78, 0.72, 0.43, 0.56, 0.72]
const START_RANGE := [41.0, 108.0, 158.0, 53.0, 92.0, 120.0, 37.0, 115.0, 110.0]
const LEAP_TIME := 0.44
const BLIGHT_RADIUS := 22.0

@export var boss_name := "Boss"
@export var moves: Array[Move]
@export var warning_color := Color("#f2b570")

var stage := Stage.SPAWN
var attack: Move
var move_index := 0
var left := 0.4
var direction := Vector2.RIGHT
var origin := Vector2.ZERO
var mark := Vector2.ZERO
var hit_player := false
var hazard_tick := 0.0
var sprite_home: Vector2

func _ready() -> void:
	super._ready()
	sprite_home = sprite.position

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if defeated or stage != Stage.ACTIVE or status.has_effect(&"freeze"):
		return
	if attack == Move.CHARGE:
		if not hit_player:
			hit_player = _hit_circle(global_position, 24.0, 2)
		if left <= 0.0 or get_slide_collision_count() > 0:
			_recover()
	elif attack == Move.LEAP and (left <= 0.0 or get_slide_collision_count() > 0):
		if global_position.distance_squared_to(mark) <= 16.0:
			_hit_circle(mark, 32.0, 2)
		_recover()

func _update_behavior(delta: float) -> void:
	left = move_toward(left, 0.0, delta)
	queue_redraw()
	match stage:
		Stage.SPAWN:
			animate(&"spawn")
			if left <= 0.0:
				stage = Stage.APPROACH
		Stage.APPROACH:
			_approach()
		Stage.WINDUP:
			animate(&"windup")
			if left <= 0.0:
				_execute()
		Stage.ACTIVE:
			_run_attack(delta)
		Stage.RECOVERY:
			if left < 0.48:
				animate(&"idle")
			if left <= 0.0:
				stage = Stage.APPROACH

func _approach() -> void:
	if not is_instance_valid(player) or moves.is_empty():
		animate(&"idle")
		return
	var offset := target_position() - global_position
	if offset.length_squared() > sight_range * sight_range:
		animate(&"idle")
		return
	var toward := offset.normalized()
	face(toward)
	var next := moves[move_index]
	if offset.length() > START_RANGE[next] or not has_clear_path(target_position()):
		velocity = toward * move_speed
		animate(&"walk")
		return
	attack = next
	move_index = (move_index + 1) % moves.size()
	origin = global_position
	direction = toward if not toward.is_zero_approx() else Vector2.RIGHT
	mark = origin + offset.limit_length(84.0) if attack == Move.LEAP else target_position()
	left = WINDUP[attack]
	stage = Stage.WINDUP
	animate(&"windup")

func _execute() -> void:
	animate(&"attack")
	match attack:
		Move.CHARGE:
			hit_player = false
			left = 0.46
			stage = Stage.ACTIVE
			return
		Move.LEAP:
			# The airborne boss can land at the marked point even if the player stands there.
			set_collision_mask_value(1, false)
			left = LEAP_TIME
			stage = Stage.ACTIVE
			return
		Move.BLIGHT:
			left = 1.8
			hazard_tick = 0.0
			stage = Stage.ACTIVE
			return
		Move.SWEEP:
			_hit_sector(53.0, 1.1, 2)
		Move.CLAW:
			_hit_sector(46.0, 0.88, 2)
		Move.STOMP:
			_hit_circle(origin, 59.0, 2)
		Move.QUAKE:
			if is_instance_valid(player):
				var offset := target_position() - origin
				if offset.dot(direction) >= 0.0 and offset.dot(direction) <= 136.0 and absf(offset.cross(direction)) <= 17.0:
					_hit_circle(target_position(), 1.0, 2)
		Move.VOLLEY:
			_fire_spread(5, 0.16, 265, Color("#ffd482"))
		Move.SPIT:
			_fire_spread(3, 0.26, 190, Color("#a1ed77"))
	_recover()

func _run_attack(delta: float) -> void:
	match attack:
		Move.CHARGE:
			velocity = direction * 226.0
		Move.LEAP:
			sprite.position.y = sprite_home.y - sin((1.0 - left / LEAP_TIME) * PI) * 22.0
			velocity = (mark - global_position).limit_length(210.0 * delta) / delta
		Move.BLIGHT:
			animate(&"idle")
			hazard_tick -= delta
			if hazard_tick <= 0.0:
				hazard_tick = 0.55
				_hit_circle(mark, BLIGHT_RADIUS, 1)
			if left <= 0.0:
				_recover()

func _recover() -> void:
	if attack == Move.LEAP:
		set_collision_mask_value(1, true)
	stage = Stage.RECOVERY
	left = 0.74
	sprite.position = sprite_home
	queue_redraw()

func _hit_sector(radius: float, half_angle: float, amount: int) -> void:
	if is_instance_valid(player) and direction.dot(origin.direction_to(target_position())) >= cos(half_angle):
		_hit_circle(origin, radius, amount)

func _hit_circle(center: Vector2, radius: float, amount: int) -> bool:
	if not is_instance_valid(player):
		return false
	var point := target_position()
	if center.distance_squared_to(point) > radius * radius or not has_clear_path(point):
		return false
	player.take_damage(amount)
	return true

func _fire_spread(count: int, spread_step: float, shot_speed: int, tint: Color) -> void:
	var world := get_tree().current_scene
	var muzzle := global_position + direction * 20.0
	# A volley can clip the player with adjacent shots, especially at point-blank range.
	var shared_hit: Dictionary[StringName, bool] = {&"hit": false}
	for index in count:
		var ray := direction.rotated((index - (count - 1) * 0.5) * spread_step)
		var shot: Bullet = BULLET.instantiate()
		shot.hostile = true
		shot.speed = shot_speed
		shot.damage = 1
		shot.player_hit_group = shared_hit
		shot.despawn_time = 1.25
		shot.target_position = ray
		shot.position = world.to_local(muzzle) if world is Node2D else muzzle
		shot.rotation = ray.angle() - (world.global_rotation if world is Node2D else 0.0)
		shot.get_node("Sprite2D").modulate = tint
		shot.prepare_launch(global_position)
		world.add_child(shot)
		shot.reset_physics_interpolation()

func _on_died() -> void:
	sprite.position = sprite_home
	queue_redraw()
	super._on_died()

func _draw() -> void:
	if defeated:
		return
	if stage == Stage.ACTIVE and attack == Move.BLIGHT:
		draw_circle(to_local(mark), BLIGHT_RADIUS, Color(0.31, 0.66, 0.36, 0.32))
		draw_arc(to_local(mark), BLIGHT_RADIUS, 0, TAU, 24, warning_color, 1.5)
		return
	if stage != Stage.WINDUP:
		return
	var color := warning_color
	color.a = lerpf(0.45, 1.0, 1.0 - left / WINDUP[attack])
	var start := to_local(origin)
	var angle := direction.angle()
	match attack:
		Move.SWEEP, Move.CLAW:
			var radius := 53.0 if attack == Move.SWEEP else 46.0
			var half := 1.1 if attack == Move.SWEEP else 0.88
			draw_arc(start, radius, angle - half, angle + half, 16, color, 1.5)
			for side in [-half, half]:
				draw_line(start, start + direction.rotated(side) * radius, color, 1.0)
		Move.STOMP, Move.LEAP, Move.BLIGHT:
			var center := start if attack == Move.STOMP else to_local(mark)
			var radius := 59.0 if attack == Move.STOMP else (32.0 if attack == Move.LEAP else BLIGHT_RADIUS)
			draw_arc(center, radius, 0, TAU, 24, color, 1.5)
		Move.CHARGE, Move.QUAKE:
			var width := direction.orthogonal() * (24.0 if attack == Move.CHARGE else 17.0)
			var finish := start + direction * (104.0 if attack == Move.CHARGE else 136.0)
			draw_polyline(PackedVector2Array([start-width, finish-width, finish+width, start+width]), color, 1.5)
		Move.VOLLEY, Move.SPIT:
			var count := 5 if attack == Move.VOLLEY else 3
			var step := 0.16 if attack == Move.VOLLEY else 0.26
			for index in count:
				var ray := direction.rotated((index - (count-1)*0.5) * step)
				draw_dashed_line(start + direction*20.0, start + direction*20.0 + ray*87.0, color, 1.0, 5.0)
