extends DungeonEnemy
class_name DungeonBoss

enum Move { SWEEP, CHARGE, VOLLEY, STOMP, LEAP, QUAKE, CLAW, SPIT, BLIGHT }
enum Stage { SPAWN, APPROACH, WINDUP, ACTIVE, RECOVERY }

const BULLET := preload("res://scenes/combat/bullet.tscn")
const KNIGHT_BOLT := preload("res://sprites/projectiles/storm_bolt.svg")
const KNIGHT_FIRE := Color("#c694ff")
const WINDUP := [0.48, 0.62, 0.55, 0.66, 0.78, 0.72, 0.43, 0.56, 0.72]
const START_RANGE := [41.0, 108.0, 158.0, 53.0, 92.0, 120.0, 37.0, 115.0, 110.0]
const LEAP_TIME := 0.44
const BLIGHT_RADIUS := 22.0
const WINDUP_CUES := [Audio.Cue.KNIGHT_WINDUP, Audio.Cue.GOBLIN_WINDUP, Audio.Cue.ZOMBIE_WINDUP]
const ATTACK_CUES := {
	Move.SWEEP: Audio.Cue.SWEEP, Move.CHARGE: Audio.Cue.RUSH, Move.VOLLEY: Audio.Cue.HOSTILE_SHOT,
	Move.STOMP: Audio.Cue.SLAM, Move.QUAKE: Audio.Cue.SLAM,
	Move.CLAW: Audio.Cue.SWEEP, Move.SPIT: Audio.Cue.HOSTILE_SHOT, Move.BLIGHT: Audio.Cue.BLIGHT,
}

@export var boss_name := "Boss"
@export var moves: Array[Move]
@export var held_weapon: Texture2D
@export var weapon_grip := Vector2(10.0, -8.0)
@export var warning_outline := Color.TRANSPARENT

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
var weapon_sprite: Sprite2D

func _ready() -> void:
	super._ready()
	sprite_home = sprite.position
	if held_weapon != null:
		weapon_sprite = Sprite2D.new()
		weapon_sprite.texture = held_weapon
		weapon_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		weapon_sprite.offset.x = held_weapon.get_width() * 0.33
		add_child(weapon_sprite)
		_update_held_weapon()

func _process(_delta: float) -> void:
	if is_instance_valid(weapon_sprite) and not defeated:
		_update_held_weapon()

func _update_held_weapon() -> void:
	var side := -1.0 if sprite.flip_h else 1.0
	var pitch := -0.26
	var grip := weapon_grip
	weapon_sprite.modulate.a = 1.0 - smoothstep(0.0, 0.28, left) if stage == Stage.SPAWN else 1.0
	match stage:
		Stage.WINDUP:
			var lift := smoothstep(0.0, 0.7, 1.0 - left / WINDUP[attack])
			pitch = lerpf(pitch, -1.83 if attack in [Move.STOMP, Move.LEAP, Move.QUAKE] else -1.25, lift)
			grip += Vector2(-3.0, -8.0) * lift
		Stage.ACTIVE:
			pitch = -1.30 if attack == Move.LEAP else -0.10
			grip.x += 5.0
		Stage.RECOVERY:
			var progress := 0.74 - left
			if progress < 0.22:
				var follow := smoothstep(0.0, 0.14, progress)
				pitch = lerpf(-1.22, 0.82, follow)
				grip += Vector2(8.0, 5.0) * follow
			else:
				pitch = lerpf(0.82, pitch, smoothstep(0.22, 0.58, progress))
				grip += Vector2(8.0, 5.0) * (1.0 - smoothstep(0.22, 0.58, progress))
	weapon_sprite.position = Vector2(grip.x * side, grip.y + sprite.position.y - sprite_home.y)
	weapon_sprite.rotation = pitch if side > 0.0 else PI - pitch
	weapon_sprite.flip_v = side < 0.0

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if defeated or stage != Stage.ACTIVE or is_frozen():
		return
	if attack == Move.CHARGE:
		if not hit_player:
			hit_player = _hit_circle(global_position, 24.0, 2)
		if left <= 0.0 or get_slide_collision_count() > 0:
			_recover()
	elif attack == Move.LEAP and (left <= 0.0 or get_slide_collision_count() > 0):
		Audio.play_cue(Audio.Cue.SLAM, global_position, -3.0)
		if global_position.distance_squared_to(mark) <= 16.0:
			_hit_circle(mark, 32.0, 2)
			attack_effect(mark, direction, &"ring", warning_color, 32.0)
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
			_approach(delta)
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

func _approach(delta: float) -> void:
	if not is_instance_valid(player) or moves.is_empty():
		animate(&"idle")
		return
	var point := target_position()
	var offset := point - global_position
	if not navigation.contains_point(point) or (not hunting_in_encounter and offset.length_squared() > sight_range * sight_range):
		animate(&"idle")
		return
	var toward := offset.normalized()
	face(toward)
	var next := moves[move_index]
	if offset.length() > START_RANGE[next] or not has_clear_path(point):
		var shot_range := Vector2(0.0, START_RANGE[next]) if next in [Move.VOLLEY, Move.SPIT] else Vector2.ZERO
		move_along_route(point, delta, 1.0, shot_range)
		return
	attack = next
	move_index = (move_index + 1) % moves.size()
	origin = global_position
	direction = toward if not toward.is_zero_approx() else Vector2.RIGHT
	mark = origin + offset.limit_length(84.0) if attack == Move.LEAP else target_position()
	left = WINDUP[attack]
	stage = Stage.WINDUP
	@warning_ignore("integer_division")
	var voice := int(attack) / 3
	Audio.play_cue(WINDUP_CUES[voice], global_position, -1.0)
	animate(&"windup")

func _execute() -> void:
	animate(&"attack")
	if ATTACK_CUES.has(attack):
		Audio.play_cue(ATTACK_CUES[attack], mark if attack == Move.BLIGHT else global_position, -3.0)
	match attack:
		Move.CHARGE:
			attack_effect(global_position, direction, &"rush", warning_color, 38.0)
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
			attack_effect(mark, direction, &"ring", warning_color, BLIGHT_RADIUS)
			left = 1.8
			hazard_tick = 0.0
			stage = Stage.ACTIVE
			return
		Move.SWEEP:
			attack_effect(origin, direction, &"slash", warning_color, 53.0, 1.1)
			_hit_sector(53.0, 1.1, 2)
		Move.CLAW:
			attack_effect(origin, direction, &"slash", warning_color, 46.0, 0.88)
			_hit_sector(46.0, 0.88, 2)
		Move.STOMP:
			attack_effect(origin, direction, &"ring", warning_color, 59.0)
			_hit_circle(origin, 59.0, 2)
		Move.QUAKE:
			attack_effect(origin, direction, &"quake", warning_color, 136.0)
			if is_instance_valid(player):
				var offset := target_position() - origin
				if offset.dot(direction) >= 0.0 and offset.dot(direction) <= 136.0 and absf(offset.cross(direction)) <= 17.0:
					_hit_circle(target_position(), 1.0, 2)
		Move.VOLLEY:
			attack_effect(global_position + direction * 20.0, direction, &"flash", KNIGHT_FIRE, 20.0)
			_fire_spread(5, 0.16, 265, KNIGHT_FIRE, KNIGHT_BOLT)
		Move.SPIT:
			attack_effect(global_position + direction * 20.0, direction, &"flash", warning_color, 16.0)
			_fire_spread(3, 0.26, 190, Color("#a1ed77"))
	_recover()

func weapon_damage_multiplier(element: String) -> float:
	if stage == Stage.RECOVERY:
		return 1.35
	if moves.has(Move.SWEEP) and element not in ["beam", "storm"]:
		return 0.72
	if moves.has(Move.STOMP) and element == "frost":
		return 1.40
	if moves.has(Move.CLAW) and element == "burn":
		return 1.40
	return 1.0

func can_freeze_from_weapon() -> bool:
	return false

func chill_movement_scale() -> float:
	return 0.88 if chill_stacks > 0 and stage == Stage.APPROACH else 1.0

func weapon_push_scale(element: String) -> float:
	return 0.0 if element == "frost" and stage in [Stage.WINDUP, Stage.ACTIVE] else 1.0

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
				_hit_circle(mark, BLIGHT_RADIUS, 1, true)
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

func _hit_circle(center: Vector2, radius: float, amount: int, sight_from_center := false) -> bool:
	if not is_instance_valid(player):
		return false
	var point := target_position()
	var sight_origin := center if sight_from_center else global_position
	if center.distance_squared_to(point) > radius * radius or not navigation.clear_sight(sight_origin, point):
		return false
	player.take_damage(amount)
	return true

func _fire_spread(count: int, spread_step: float, shot_speed: int, tint: Color, magic_texture: Texture2D = null) -> void:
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
		if magic_texture != null:
			shot.set_magic_visual(magic_texture, 4, Vector2.ONE)
			shot.impact_tint = tint
		else:
			shot.get_node("Sprite2D").modulate = tint
		shot.prepare_launch(global_position)
		world.add_child(shot)
		shot.reset_physics_interpolation()

func _on_died() -> void:
	sprite.position = sprite_home
	if is_instance_valid(weapon_sprite):
		weapon_sprite.hide()
	queue_redraw()
	super._on_died()

func _draw() -> void:
	if defeated:
		return
	if stage == Stage.ACTIVE and attack == Move.BLIGHT:
		draw_circle(to_local(mark), BLIGHT_RADIUS, Color(warning_color, 0.28))
		if warning_outline.a > 0.0:
			draw_arc(to_local(mark), BLIGHT_RADIUS, 0, TAU, 24, warning_outline, 4.0)
		draw_arc(to_local(mark), BLIGHT_RADIUS, 0, TAU, 24, warning_color, 1.5)
		return
	if stage != Stage.WINDUP:
		return
	var color := windup_color(1.0 - left / WINDUP[attack])
	if warning_outline.a > 0.0:
		_draw_warning(Color(warning_outline, color.a), 4.0)
	_draw_warning(color, 1.5)

func _draw_warning(color: Color, width_px: float) -> void:
	var start := to_local(origin)
	var angle := direction.angle()
	match attack:
		Move.SWEEP, Move.CLAW:
			var radius := 53.0 if attack == Move.SWEEP else 46.0
			var half := 1.1 if attack == Move.SWEEP else 0.88
			draw_arc(start, radius, angle - half, angle + half, 16, color, width_px)
			for side in [-half, half]:
				draw_line(start, start + direction.rotated(side) * radius, color, width_px)
		Move.STOMP, Move.LEAP, Move.BLIGHT:
			var center := start if attack == Move.STOMP else to_local(mark)
			var radius := 59.0 if attack == Move.STOMP else (32.0 if attack == Move.LEAP else BLIGHT_RADIUS)
			draw_arc(center, radius, 0, TAU, 24, color, width_px)
		Move.CHARGE, Move.QUAKE:
			var width := direction.orthogonal() * (24.0 if attack == Move.CHARGE else 17.0)
			var finish := start + direction * (104.0 if attack == Move.CHARGE else 136.0)
			draw_polyline(PackedVector2Array([start-width, finish-width, finish+width, start+width]), color, width_px)
		Move.VOLLEY, Move.SPIT:
			var count := 5 if attack == Move.VOLLEY else 3
			var step := 0.16 if attack == Move.VOLLEY else 0.26
			for index in count:
				var ray := direction.rotated((index - (count-1)*0.5) * step)
				draw_dashed_line(start + direction*20.0, start + direction*20.0 + ray*87.0, color, width_px, 5.0)
