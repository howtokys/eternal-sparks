extends DungeonEnemy

enum Phase { SPAWNING, HUNTING, WINDUP, RECOVERY }

@export var attack_range := 19.0
@export var attack_damage := 1
@export var windup_time := 0.44
@export var recovery_time := 0.66

const SWING_HALF_ANGLE_COS := 0.5
const SPAWN_TIME := 0.32

var phase := Phase.SPAWNING
var phase_left := SPAWN_TIME
var swing_direction := Vector2.RIGHT

func _update_behavior(delta: float) -> void:
	phase_left = move_toward(phase_left, 0.0, delta)
	if phase == Phase.WINDUP:
		queue_redraw()
	match phase:
		Phase.SPAWNING:
			animate(&"spawn")
			if phase_left <= 0.0:
				phase = Phase.HUNTING
		Phase.HUNTING:
			_hunt(delta)
		Phase.WINDUP:
			animate(&"windup")
			if phase_left <= 0.0:
				_swing()
		Phase.RECOVERY:
			animate(&"swing" if phase_left > recovery_time - 0.18 else &"idle")
			if phase_left <= 0.0:
				phase = Phase.HUNTING

func _hunt(delta: float) -> void:
	if not spot_player():
		investigate_or_roam(delta)
		return
	if global_position.distance_squared_to(last_seen) > attack_range * attack_range or not has_clear_path(last_seen):
		move_along_route(last_seen, delta)
		return
	swing_direction = global_position.direction_to(last_seen)
	face(swing_direction)
	phase = Phase.WINDUP
	Audio.play_cue(Audio.Cue.SKELETON_WINDUP, global_position)
	phase_left = windup_time
	animate(&"windup")
	queue_redraw()

func _swing() -> void:
	phase = Phase.RECOVERY
	Audio.play_cue(Audio.Cue.SWEEP, global_position, -10.0)
	queue_redraw()
	phase_left = recovery_time
	animate(&"swing")
	attack_effect(global_position, swing_direction, &"slash", warning_color, attack_range, acos(SWING_HALF_ANGLE_COS))
	if not is_instance_valid(player):
		return
	var point := target_position()
	var offset := point - global_position
	if offset.length_squared() > attack_range * attack_range:
		return
	if not offset.is_zero_approx() and offset.normalized().dot(swing_direction) < SWING_HALF_ANGLE_COS:
		return
	if has_clear_path(point):
		player.take_damage(attack_damage)

func _on_died() -> void:
	queue_redraw()
	super._on_died()

func _draw() -> void:
	if defeated or phase != Phase.WINDUP:
		return
	var angle := swing_direction.angle()
	var half_angle := acos(SWING_HALF_ANGLE_COS)
	draw_arc(Vector2.ZERO, attack_range, angle - half_angle, angle + half_angle, 12,
		windup_color(1.0 - phase_left / windup_time), 1.0)
