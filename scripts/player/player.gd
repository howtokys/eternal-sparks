class_name DungeonPlayer
extends CharacterBody2D

signal weapon_slots_changed
signal shield_stats_changed(current: int, maximum: int)
signal mana_stats_changed(current: float, maximum: float)

enum Stat { HEALTH, SHIELD, MANA }

const MINIMUM_HEALTH := 2
const MINIMUM_SHIELD := 1
const MINIMUM_MANA := 50
const LEGACY_BASE_MANA := 200.0
const LEGACY_BASE_SHIELD := 5
const MANA_REGEN_DELAY := 1.0
const CAMPAIGN_MANA_REGEN_DELAY := 0.7
const CLOSE_STRIKE_COOLDOWN := 0.55
const METEOR_KILL_ACCELERATION := 3.0
const CLOSE_STRIKE_RANGE := 26.0
const ATTACK_SWEEP := preload("res://scripts/effects/attack_sweep.gd")

const SPEED = 125.0
const PICKUP = preload("uid://ddfou1e6ljx0n")
const WEAPON_ITEM_DATA := {
	"pistol": preload("res://resources/loot/Chest_loot/weapon_pistol.tres"),
	"long_katana": preload("res://resources/loot/Chest_loot/weapon_long_katana.tres"),
	"ember_staff": preload("res://resources/loot/Chest_loot/weapon_ember_staff.tres"),
	"shotgun": preload("res://resources/loot/Chest_loot/weapon_shotgun.tres"),
}

#for the player buff (speed)
#@export_group("Buffs")
#@export var starting_buff: BuffData

@export_group("Shield")
@export var max_shield: int = 5
@export var shield_recharge_delay: float = 5.0

@export_group("Mana")
@export var max_mana: float = 100.0
@export var mana_regen_rate: float = 5.0

var current_shield: int
var current_mana: float
var uses_combat_economy := false
var shield_recharge_interval := 0.0
const IMPACT := preload("res://scripts/Buffs/buff_impact.gd")
const METEOR_PERIOD := 30.0
var meteor_remaining := METEOR_PERIOD
var mana_regen_delay: float = 0.0
var weapon_slots: Array[WeaponData] = []
var active_weapon_slot: int = 0
var weapon_switch_lockout: float = 0.0
var close_strike_cooldown := 0.0
var close_strike_aim := Vector2.INF

var base_max_health: int
var base_max_shield: int
var base_max_mana: float
var health_sacrifice: int
var shield_sacrifice: int
var mana_sacrifice: int
var applied_shield_bonus: int

var temp_speed_multiplier: float = 1.0
var temp_speed_time_left: float = 0.0

@onready var health_component: HealthComponent = $HealthComponent
@onready var buff_manager: BuffManager = $BuffManager  #for the speed buff
@onready var shield_timer: Timer = $ShieldTimer
@onready var gun: Weapon = $Gun

var offhand: Weapon
var dual_wield_active := false
var dual_wield_time_left := 0.0
var dual_wield_cooldown := 0.0
const DUAL_WIELD_DURATION := 8.0
const DUAL_WIELD_COOLDOWN := 14.0
const DUAL_WIELD_MANA_COST := 0.0

func _ready() -> void:
	$AnimatedSprite2D.set_character_frames(PlayerProfile.equipped_frames())
	if uses_combat_economy:
		max_shield = 3
		max_mana = 100.0
		mana_regen_rate = 1.0
		shield_recharge_delay = 2.25
		shield_recharge_interval = 0.9
	GlobalData.player = self
	GlobalData.enemy_defeated.connect(_on_enemy_defeated)
	_offer_pending_reward.call_deferred()
	base_max_health = health_component.max_health
	base_max_shield = max_shield
	base_max_mana = max_mana
	current_shield = max_shield
	current_mana = max_mana
	weapon_slots.append(gun.data)
	weapon_slots.append(null)
	if uses_combat_economy:
		gun.set_weapon_data(weapon_slots[0])

	health_component.died.connect(_on_player_died)
	
	if shield_timer:
		shield_timer.wait_time = shield_recharge_delay
		shield_timer.one_shot = true
		shield_timer.timeout.connect(_on_shield_recharge_timeout)
	#shield buff connection with buff manager
	
	buff_manager.buff_added.connect(_on_buff_added)
	buff_manager.buff_upgraded.connect(_on_buff_upgraded)
	buff_manager.buffs_cleared.connect(_on_buffs_cleared)
	
	# for testing the buffs
	# Assign the starting buff on a new game.
	#if not GlobalData.is_loading_save and starting_buff != null:
		#buff_manager.add_buff(starting_buff)
		#print("Starting buff: ", starting_buff.buff_name)
		#print("Movement speed: ", SPEED * buff_manager.get_speed_multiplier())
		#
	#if not GlobalData.is_loading_save and starting_buff != null:
		#var shield_buff: BuffData = load ("res://scripts/Buffs/shield.tres") as BuffData
		#if shield_buff != null:
			#buff_manager.add_buff(shield_buff)
			#print("Shield Boost level :", buff_manager.get_buff_level((shield_buff.buff_id)))
		#else:
			#push_error("Shield Boost resources couldn't be loaded.")
			#
	#if not GlobalData.is_loading_save and starting_buff !=null:
		#var mana_buff: BuffData = load("res://scripts/Buffs/mana_regen_buff.tres") as BuffData
		#if mana_buff != null:
			#buff_manager.add_buff(mana_buff)
			#print("== Mana regen boost test ==")
			#print("Mana buff level: ", buff_manager.get_buff_level(mana_buff.buff_id)) 
			#print("Mana regeneration rate: ", mana_regen_rate + buff_manager.get_mana_regen_bonus())
			#
			#
		#else:
			#push_error("Mana regenration buff resource could not be loaded")  
		
	if not GlobalData.run_player_state.is_empty():
		_restore_run_state(GlobalData.run_player_state)
	if GlobalData.is_loading_save:
		if GlobalData.has_saved_position:
			global_position = GlobalData.saved_position
			reset_physics_interpolation()
		GlobalData.is_loading_save = false
	GlobalData.request_save()
	
	offhand = gun.duplicate() as Weapon
	offhand.name = "Offhand"
	add_child(offhand)
	offhand.visible = false
	offhand.process_mode = Node.PROCESS_MODE_DISABLED

func _exit_tree() -> void:
	if GlobalData.player == self:
		if health_component.current_health > 0:
			GlobalData.run_player_state = capture_run_state()
		GlobalData.player = null

func apply_temporary_speed(multiplier: float, duration: float) -> void:
	temp_speed_multiplier = multiplier
	temp_speed_time_left = duration

func capture_run_state() -> Dictionary:
	return {
		"weapon_slots": weapon_slots.map(func(w: WeaponData): return w.resource_path if w else ""),
		"active_weapon_slot": active_weapon_slot,
		"health": health_component.current_health,
		"meteor_remaining": meteor_remaining,
		"shield": current_shield,
		"base_max_shield": base_max_shield,
		"mana": current_mana,
		"base_max_mana": base_max_mana,
		"health_sacrifice": health_sacrifice,
		"shield_sacrifice": shield_sacrifice,
		"mana_sacrifice": mana_sacrifice,
		"shield_recharge_remaining": shield_timer.time_left,
		"mana_regen_delay": mana_regen_delay,
		"buffs": buff_manager.capture_run_buffs(),
	}


func _restore_weapons(state: Dictionary) -> void:
	var saved: Variant = state.get("weapon_slots")
	if not saved is Array or saved.size() != weapon_slots.size():
		return
	for index in weapon_slots.size():
		var path: Variant = saved[index]
		if path is String and path.get_base_dir() == "res://scripts/weapons/data" and path.get_extension() == "tres" and ResourceLoader.exists(path):
			var weapon := load(path) as WeaponData
			if weapon != null:
				weapon_slots[index] = weapon
	active_weapon_slot = clampi(int(GlobalData.read_number(state, "active_weapon_slot", 0)), 0, weapon_slots.size() - 1)
	if weapon_slots[active_weapon_slot] == null:
		active_weapon_slot = 0
	gun.set_weapon_data(weapon_slots[active_weapon_slot])
	weapon_slots_changed.emit()


func _restore_run_state(state: Dictionary) -> void:
	_restore_weapons(state)
	health_sacrifice = clampi(int(GlobalData.read_number(state, "health_sacrifice", 0)), 0, maxi(0, base_max_health - MINIMUM_HEALTH))
	var saved_base_shield := maxi(MINIMUM_SHIELD, int(GlobalData.read_number(state, "base_max_shield", LEGACY_BASE_SHIELD)))
	var saved_shield_sacrifice := clampi(int(GlobalData.read_number(state, "shield_sacrifice", 0)), 0, saved_base_shield - MINIMUM_SHIELD)
	shield_sacrifice = clampi(roundi(float(saved_shield_sacrifice) * base_max_shield / saved_base_shield), 0, base_max_shield - MINIMUM_SHIELD)
	# Old checkpoints used a 200-mana base and stored only the remaining mana and sacrifice.
	var saved_base_mana := maxf(1.0, GlobalData.read_number(state, "base_max_mana", LEGACY_BASE_MANA))
	var mana_scale := maxf(1.0, base_max_mana) / saved_base_mana
	var saved_mana_sacrifice := clampf(GlobalData.read_number(state, "mana_sacrifice", 0), 0, saved_base_mana - 1)
	mana_sacrifice = clampi(roundi(saved_mana_sacrifice * mana_scale), 0, maxi(0, floori(base_max_mana - minimum_mana())))
	buff_manager.restore_run_buffs(state.get("buffs", []))
	meteor_remaining = clampf(GlobalData.read_number(state, "meteor_remaining", METEOR_PERIOD), 0, METEOR_PERIOD)
	_update_effective_stats(false)

	# Legacy checkpoints may contain an out-of-range health value. Continue spawns a living player.
	health_component.current_health = clampi(
		int(GlobalData.read_number(state, "health", health_component.max_health)), 1, health_component.max_health)
	var saved_shield_cap := saved_base_shield - saved_shield_sacrifice + buff_manager.get_shield_bonus()
	var saved_shield := GlobalData.read_number(state, "shield", saved_shield_cap)
	_set_shield(roundi(saved_shield * max_shield / saved_shield_cap), max_shield)
	var saved_mana_cap := saved_base_mana - saved_mana_sacrifice
	_set_mana(GlobalData.read_number(state, "mana", saved_mana_cap) * max_mana / saved_mana_cap, max_mana)
	mana_regen_delay = clampf(GlobalData.read_number(state, "mana_regen_delay", 0), 0.0, _mana_recovery_wait())
	var recharge := clampf(GlobalData.read_number(state, "shield_recharge_remaining", 0), 0.0, shield_recharge_delay)
	if recharge > 0 and current_shield < max_shield:
		shield_timer.start(recharge)
	elif current_shield < max_shield and (uses_combat_economy or not state.has("shield_recharge_remaining")):
		# Saves without timer data should still recover a partially depleted shield.
		shield_timer.start(shield_recharge_delay)

func _process(delta: float) -> void:
	tick_run_buffs(delta)
	if weapon_switch_lockout > 0.0:
		weapon_switch_lockout = maxf(weapon_switch_lockout - delta, 0.0)
	gun.trigger_held = weapon_switch_lockout <= 0.0 and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	if dual_wield_active and is_instance_valid(offhand):
			dual_wield_time_left -= delta
			if dual_wield_time_left <= 0.0:
				_end_dual_wield()
			else:
				offhand.trigger_held = gun.trigger_held
				
	if dual_wield_cooldown > 0.0:
		dual_wield_cooldown = maxf(dual_wield_cooldown - delta, 0.0)

		var icon := get_tree().root.find_child("DualWieldIcon", true, false) as TextureButton
		if icon:
			if dual_wield_active:
				icon.modulate = Color(1.3, 1.3, 0.7)
				icon.disabled = false
			elif dual_wield_cooldown > 0.0:
				var ratio := 1.0 - (dual_wield_cooldown / DUAL_WIELD_COOLDOWN)
				icon.modulate = Color(1.0, 1.0, 1.0, 0.35 + ratio * 0.65)
				icon.disabled = true
			else:
				icon.modulate = Color.WHITE
				icon.disabled = false
			icon.progress = 1.0 - (dual_wield_cooldown / DUAL_WIELD_COOLDOWN) if dual_wield_cooldown > 0 else 1.0
			icon.is_active = dual_wield_active
	var regen_time := maxf(delta - mana_regen_delay, 0.0)
	mana_regen_delay = maxf(mana_regen_delay - delta, 0.0)
	if regen_time > 0.0 and current_mana < max_mana:
		restore_mana((mana_regen_rate + buff_manager.get_mana_regen_bonus()) * regen_time)

#func _physics_process(_delta: float) -> void:
	#var input_direction: Vector2 = Input.get_vector("move_left", "move_right", "move_up", "move_down")
	#velocity = input_direction * SPEED
	#move_and_slide()

# speed buf movement 
func _physics_process(_delta: float) -> void:
	close_strike_cooldown = move_toward(close_strike_cooldown, 0.0, _delta)
	var status = get_node_or_null("StatusEffectComponent")
	if status and status.has_effect(&"freeze"):
		close_strike_aim = Vector2.INF
		velocity = Vector2.ZERO
		move_and_slide()
		return

	if temp_speed_time_left > 0.0:
		temp_speed_time_left -= _delta
		if temp_speed_time_left <= 0.0:
			temp_speed_multiplier = 1.0

	var input_direction: Vector2 = Input.get_vector(
		"move_left",
		"move_right",
		"move_up",
		"move_down"
	)

	var final_speed = SPEED * buff_manager.get_speed_multiplier() * temp_speed_multiplier
	velocity = input_direction * final_speed
	move_and_slide()
	if close_strike_aim.is_finite():
		_close_strike(close_strike_aim)
		close_strike_aim = Vector2.INF

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		if close_strike_cooldown <= 0.0:
			close_strike_aim = get_canvas_transform().affine_inverse() * event.position
		get_viewport().set_input_as_handled()

func _close_strike(aim: Vector2) -> void:
	if close_strike_cooldown > 0.0 or health_component.current_health <= 0:
		return
	var center: Vector2 = $CollisionShape2D.global_position
	var direction := center.direction_to(aim)
	if direction.is_zero_approx():
		direction = gun.global_transform.x.normalized()
	close_strike_cooldown = CLOSE_STRIKE_COOLDOWN
	var burst_recovery := gun.data.burst_cooldown if gun.burst_shots_left > 0 else gun.burst_cooldown_remaining
	gun.cancel_attack()
	gun.burst_cooldown_remaining = burst_recovery
	gun.trigger_held = false
	weapon_switch_lockout = maxf(weapon_switch_lockout, 0.20)
	Audio.play_sfx(preload("res://sounds/weapons/swing_katana.wav"), -8.0)
	ATTACK_SWEEP.spawn(get_tree().current_scene, center, direction, &"slash", Color("#e5e1c9"), 25.0, 1.5)
	if buff_manager.get_buff_level(&"reflect") > 0:
		_reflect_close_projectiles(center, direction)
	var enemies: Array[RID] = []
	for node in get_tree().get_nodes_in_group("enemy"):
		var enemy := node as DungeonEnemy
		if enemy == null:
			continue
		enemies.append(enemy.get_rid())
		var offset := enemy.global_position - center
		if offset.length_squared() <= CLOSE_STRIKE_RANGE * CLOSE_STRIKE_RANGE and offset.normalized().dot(direction) >= -0.10 and enemy.has_clear_path(center):
			enemy.receive_weapon_hit(2, "", center, 95.0)

	var space := get_world_2d().direct_space_state
	for node in get_tree().get_nodes_in_group("crate"):
		var crate := node as StaticBody2D
		var offset := crate.global_position - center
		if offset.length_squared() > CLOSE_STRIKE_RANGE * CLOSE_STRIKE_RANGE or offset.normalized().dot(direction) < -0.10:
			continue
		var ray := PhysicsRayQueryParameters2D.create(center, crate.global_position, collision_mask, enemies)
		ray.hit_from_inside = true
		if space.intersect_ray(ray).get("collider") == crate:
			crate.break_from_impact()

func _reflect_close_projectiles(center: Vector2, direction: Vector2) -> void:
	var circle := CircleShape2D.new()
	circle.radius = CLOSE_STRIKE_RANGE
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = circle
	query.transform.origin = center
	query.collision_mask = 8 # Hostile projectiles.
	query.collide_with_bodies = false
	query.collide_with_areas = true
	for hit in get_world_2d().direct_space_state.intersect_shape(query):
		var shot := hit.collider as Bullet
		if shot != null and center.direction_to(shot.global_position).dot(direction) >= -0.10:
			shot.reflect_projectile()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_Q:
		_toggle_dual_wield()
		return
	if (
		event is InputEventMouseButton
		and event.button_index == MOUSE_BUTTON_LEFT
		and event.pressed
		and weapon_switch_lockout <= 0.0
	):
		var aim = get_canvas_transform().affine_inverse() * event.position
		gun.trigger_pressed(aim)
		if dual_wield_active and is_instance_valid(offhand):
			offhand.trigger_pressed(aim)
		return
	if event.is_action_pressed("weapon_slot_1"):
		switch_weapon(0)
		return
	if event.is_action_pressed("weapon_slot_2"):
		switch_weapon(1)
		return

func set_starting_weapon(weapon: WeaponData) -> void:
	weapon_slots[0] = weapon
	active_weapon_slot = 0
	gun.cancel_attack()
	gun.set_weapon_data(weapon)
	weapon_slots_changed.emit()

func equip_weapon(new_data: WeaponData, drop_position := Vector2.INF) -> void:
	if new_data == null:
		push_error("Cannot equip a null WeaponData.")
		return

	for slot_index in weapon_slots.size():
		var slot_data := weapon_slots[slot_index]
		if slot_data != null and slot_data.id == new_data.id:
			switch_weapon(slot_index)
			return

	for slot_index in weapon_slots.size():
		if weapon_slots[slot_index] == null:
			weapon_slots[slot_index] = new_data
			switch_weapon(slot_index)
			return

	var replaced_data := weapon_slots[active_weapon_slot]
	weapon_slots[active_weapon_slot] = new_data
	gun.cancel_attack()
	gun.set_weapon_data(new_data)
	weapon_switch_lockout = 0.25
	weapon_slots_changed.emit()
	GlobalData.request_save()
	var dropped_item: ItemData = WEAPON_ITEM_DATA.get(replaced_data.id)
	if dropped_item == null:
		dropped_item = ItemData.from_weapon(replaced_data)

	var pickup = PICKUP.instantiate()
	pickup.data = dropped_item
	get_tree().current_scene.add_child(pickup)
	pickup.global_position = drop_position if drop_position.is_finite() else global_position + Vector2(0, 18)
	pickup.reset_physics_interpolation()

func switch_weapon(slot_index: int) -> void:
	if slot_index < 0 or slot_index >= weapon_slots.size():
		return
	if weapon_slots[slot_index] == null or slot_index == active_weapon_slot:
		return

	active_weapon_slot = slot_index
	gun.cancel_attack()
	gun.set_weapon_data(weapon_slots[slot_index])
	weapon_switch_lockout = 0.25
	weapon_slots_changed.emit()
	GlobalData.request_save()

# Custom damage filter: shield absorbs first, leftover damages HealthComponent
func take_damage(amount: int) -> void:
	if amount <= 0:
		return

	shield_timer.start(shield_recharge_delay / _shield_recovery_multiplier())

	var absorbed := mini(amount, current_shield)
	_set_shield(current_shield - absorbed, max_shield)
	amount -= absorbed
	if amount == 0:
		$AnimatedSprite2D.react_to_damage(true)

	if amount > 0:
		health_component.take_damage(amount)
		if health_component.current_health <= 0:
			return
	var wave := buff_manager.get_buff_level(&"shockwave")
	if wave > 0:
		var spikes := buff_manager.get_buff_level(&"spike_guard") > 0
		spawn_impact(IMPACT.Shape.SPIKES if spikes else IMPACT.Shape.WAVE, global_position, wave * (3 if spikes else 2))

func heal_life_on_clear() -> void:
	if health_component.current_health > 0 and buff_manager.get_buff_level(&"life") > 0:
		health_component.heal(1)

func tick_run_buffs(delta: float) -> void:
	if buff_manager.get_buff_level(&"meteor") == 0:
		return
	var room := get_tree().current_scene
	if room != null and room.is_in_group("forest_run") and not room.has_active_encounter():
		return
	meteor_remaining -= delta
	if meteor_remaining > 0:
		return
	meteor_remaining = METEOR_PERIOD
	var boss := active_boss()
	var at := boss.global_position if boss != null else meteor_target()
	spawn_impact(IMPACT.Shape.METEOR, at, 12, boss)
	GlobalData.request_save()

func active_boss() -> Node2D:
	for boss in get_tree().get_nodes_in_group("boss"):
		if boss is DungeonEnemy and (not boss.encounter_active or boss.defeated):
			continue
		if boss is Node2D and not boss.is_queued_for_deletion():
			return boss
	return null

func meteor_target() -> Vector2:
	var view := get_viewport_rect()
	var canvas := get_canvas_transform()
	var closest := INF
	var target := canvas.affine_inverse() * view.get_center()
	for node in get_tree().get_nodes_in_group("enemy"):
		var enemy := node as DungeonEnemy
		if enemy == null or not enemy.encounter_active or enemy.defeated or not view.has_point(canvas * enemy.global_position):
			continue
		var distance := global_position.distance_squared_to(enemy.global_position)
		if distance < closest:
			closest = distance
			target = enemy.global_position
	return target

func spawn_impact(shape: int, at: Vector2, power: int, boss: Node2D = null) -> void:
	var impact := IMPACT.new()
	impact.tracked_boss = boss
	impact.shape = shape
	impact.damage = power
	get_tree().current_scene.add_child(impact)
	impact.global_position = at

func _on_enemy_defeated() -> void:
	if buff_manager.get_buff_level(&"meteor") > 0:
		meteor_remaining = maxf(0.0, meteor_remaining - METEOR_KILL_ACCELERATION)
		GlobalData.request_save()
	var room := get_tree().current_scene
	if room == null or room.is_in_group("forest_run") or GlobalData.clear_rewards.has(room.scene_file_path):
		return
	for enemy in get_tree().get_nodes_in_group("enemy"):
		if room.is_ancestor_of(enemy) and not enemy.is_queued_for_deletion():
			return
	GlobalData.clear_rewards[room.scene_file_path] = "pending"
	heal_life_on_clear()
	_offer_pending_reward()

func _offer_pending_reward() -> void:
	var room := get_tree().current_scene
	if room == null or room.is_in_group("forest_run") or GlobalData.clear_rewards.get(room.scene_file_path, "") != "pending":
		return
	# Older First Room saves can owe both choices. Give each picker its own pause.
	var starter := get_tree().get_first_node_in_group(&"starting_buff_picker")
	if starter != null:
		if not starter.tree_exited.is_connected(_offer_pending_reward):
			starter.tree_exited.connect(_offer_pending_reward, CONNECT_ONE_SHOT | CONNECT_DEFERRED)
		return
	var choices := buff_manager.clear_choices()
	if choices.is_empty():
		GlobalData.clear_rewards[room.scene_file_path] = "claimed"
	GlobalData.request_save()
	if not choices.is_empty():
		var picker := (load("res://scenes/ui/BuffSelection.tscn") as PackedScene).instantiate()
		picker.clear_options = choices
		var layer := CanvasLayer.new()
		layer.layer = 5
		room.add_child(layer)
		layer.add_child(picker)
		picker.tree_exited.connect(layer.queue_free)

func use_mana(cost: float) -> bool:
	if current_mana >= cost:
		_set_mana(current_mana - cost, max_mana)
		if cost > 0.0:
			mana_regen_delay = _mana_recovery_wait()
		return true
	return false

func _mana_recovery_wait() -> float:
	return CAMPAIGN_MANA_REGEN_DELAY if uses_combat_economy else MANA_REGEN_DELAY

func minimum_mana() -> int:
	return 30 if uses_combat_economy else MINIMUM_MANA

func can_restore_stat(stat: Stat, amount: int) -> bool:
	if amount <= 0 or health_component.current_health <= 0:
		return false
	match stat:
		Stat.HEALTH:
			return health_component.current_health < health_component.max_health
		Stat.SHIELD:
			return current_shield < max_shield
		Stat.MANA:
			return current_mana < max_mana
	return false


func restore_stat(stat: Stat, amount: int) -> bool:
	if not can_restore_stat(stat, amount):
		return false
	match stat:
		Stat.HEALTH:
			return health_component.heal(amount)
		Stat.SHIELD:
			return restore_shield(amount)
		Stat.MANA:
			return restore_mana(amount)
	return false


func restore_shield(amount: int) -> bool:
	if amount <= 0:
		return false
	return _set_shield(current_shield + amount, max_shield)


func restore_mana(amount: float) -> bool:
	if amount <= 0.0:
		return false
	return _set_mana(current_mana + amount, max_mana)


func _set_shield(value: int, maximum: int) -> bool:
	value = clampi(value, 0, maximum)
	if value == current_shield and maximum == max_shield:
		return false
	max_shield = maximum
	current_shield = value
	shield_stats_changed.emit(current_shield, max_shield)
	return true


func _set_mana(value: float, maximum: float) -> bool:
	value = clampf(value, 0.0, maximum)
	if value == current_mana and maximum == max_mana:
		return false
	max_mana = maximum
	current_mana = value
	mana_stats_changed.emit(current_mana, max_mana)
	return true


func _on_shield_recharge_timeout() -> void:
	if shield_recharge_interval <= 0.0:
		_set_shield(max_shield, max_shield)
		return
	restore_shield(1)
	if current_shield < max_shield:
		shield_timer.start(shield_recharge_interval / _shield_recovery_multiplier())

func _shield_recovery_multiplier() -> float:
	return 1.0 + 0.5 * buff_manager.get_buff_level(&"protection")

func _on_player_died() -> void:
	if GlobalData.player == self:
		var room := get_tree().current_scene
		if is_instance_valid(room) and room.has_method("reset_after_defeat"):
			room.reset_after_defeat.call_deferred()
			return
		GlobalData.finish_run()
	
func can_sacrifice_stat(stat: Stat, amount: int) -> bool:
	if amount <= 0 or health_component.current_health <= 0:
		return false
	match stat:
		Stat.HEALTH:
			return base_max_health - health_sacrifice - amount >= MINIMUM_HEALTH
		Stat.SHIELD:
			return base_max_shield - shield_sacrifice - amount >= MINIMUM_SHIELD
		Stat.MANA:
			return base_max_mana - mana_sacrifice - amount >= minimum_mana()
	return false


func apply_shop_pact(buff: BuffData, stat: Stat, amount: int) -> bool:
	if not can_sacrifice_stat(stat, amount) or not buff_manager.can_add_buff(buff):
		return false

	_commit_sacrifice(stat, amount)
	return buff_manager.add_buff(buff)


func apply_weapon_pact(weapon: WeaponData, stat: Stat, amount: int, drop_position: Vector2) -> bool:
	if weapon == null or not can_sacrifice_stat(stat, amount):
		return false
	for held in weapon_slots:
		if held != null and held.id == weapon.id:
			return false
	_commit_sacrifice(stat, amount)
	_update_effective_stats(false)
	equip_weapon(weapon, drop_position)
	return true


func _commit_sacrifice(stat: Stat, amount: int) -> void:
	match stat:
		Stat.HEALTH:
			health_sacrifice += amount
		Stat.SHIELD:
			shield_sacrifice += amount
		Stat.MANA:
			mana_sacrifice += amount


func _on_buff_added(_buff: BuffData) -> void:
	_update_effective_stats()


func _on_buff_upgraded(_buff: BuffData, _level: int) -> void:
	_update_effective_stats()


func _on_buffs_cleared() -> void:
	meteor_remaining = METEOR_PERIOD
	_update_effective_stats()


func _update_effective_stats(adjust_current_shield: bool = true) -> void:
	health_component.set_maximum_health(maxi(MINIMUM_HEALTH, base_max_health - health_sacrifice + buff_manager.get_buff_level(&"life")))
	var shield_bonus := buff_manager.get_shield_bonus()
	var bonus_change := shield_bonus - applied_shield_bonus if adjust_current_shield else 0
	applied_shield_bonus = shield_bonus
	# Keep the existing shield buff capacity adjustment. A sacrifice alone only clamps.
	_set_shield(current_shield + bonus_change, maxi(MINIMUM_SHIELD, base_max_shield - shield_sacrifice + shield_bonus))
	_set_mana(current_mana, maxf(minimum_mana(), base_max_mana - mana_sacrifice))

func _toggle_dual_wield() -> void:
	if dual_wield_cooldown > 0.0:
			return
	if dual_wield_active:
		_end_dual_wield()
		return
	if gun.data == null or not use_mana(DUAL_WIELD_MANA_COST):
		return
	dual_wield_active = true
	dual_wield_time_left = DUAL_WIELD_DURATION
	offhand.set_weapon_data(gun.data)
	if offhand.data:
		offhand.data = offhand.data.duplicate()
		offhand.data.fire_sound = null
	offhand.texture = gun.texture
	offhand.base_position = Vector2(-gun.base_position.x + 5 , gun.base_position.y + 1)
	offhand.position = offhand.base_position
	offhand.visible = true
	offhand.process_mode = Node.PROCESS_MODE_INHERIT

func _end_dual_wield() -> void:
	dual_wield_active = false
	dual_wield_time_left = 0.0
	dual_wield_cooldown = DUAL_WIELD_COOLDOWN
	if is_instance_valid(offhand):
		offhand.visible = false
		offhand.process_mode = Node.PROCESS_MODE_DISABLED
		offhand.cancel_attack()
