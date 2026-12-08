extends Camera2D

const BOSS_DEAD_ZONE := 48.0
const BOSS_MAX_OFFSET := 28.0
const OFFSET_RESPONSE := 8.0

var boss_focus: Node2D

func _physics_process(delta: float) -> void:
	var desired := Vector2.ZERO
	if is_instance_valid(boss_focus):
		var to_boss := boss_focus.global_position - global_position
		var distance := clampf((to_boss.length() - BOSS_DEAD_ZONE) * 0.35, 0.0, BOSS_MAX_OFFSET)
		desired = to_boss.normalized() * distance
	offset = offset.lerp(desired, 1.0 - exp(-OFFSET_RESPONSE * delta))
