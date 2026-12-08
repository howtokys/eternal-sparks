extends SceneTree

# Run with godot --headless --path . --script tests/enemy_navigation_regression.gd.
const ACTORS := "res://scenes/actors/"
var failed := false
var room: Node2D
var player: CharacterBody2D

func _initialize() -> void:
	call_deferred("run")

func check(condition: bool, label: String) -> void:
	print("PASS " if condition else "FAIL ", label)
	failed = failed or not condition

func step(frames: int) -> void:
	for frame in frames:
		await physics_frame

func spawn(scene_path: String, location: Vector2) -> Node2D:
	var actor := (load(scene_path) as PackedScene).instantiate() as Node2D
	actor.position = location
	room.add_child(actor)
	return actor

func make_room(start: Vector2) -> void:
	if is_instance_valid(room):
		room.queue_free()
		await process_frame
		await process_frame
	room = Node2D.new()
	room.add_to_group("practice_room")
	root.add_child(room)
	current_scene = room
	var floor_layer := TileMapLayer.new()
	floor_layer.name = "Floor"
	var atlas := TileSetAtlasSource.new()
	atlas.texture = ImageTexture.create_from_image(Image.create_empty(16, 16, false, Image.FORMAT_RGBA8))
	atlas.create_tile(Vector2i.ZERO)
	floor_layer.tile_set = TileSet.new()
	floor_layer.tile_set.add_source(atlas, 0)
	for x in 20:
		for y in 14:
			floor_layer.set_cell(Vector2i(x, y), 0, Vector2i.ZERO)
	room.add_child(floor_layer)
	player = spawn(ACTORS + "Player.tscn", start) as CharacterBody2D
	player.set_physics_process(false)
	await step(3)

func wall(location: Vector2, dimensions: Vector2) -> void:
	var body := StaticBody2D.new()
	body.position = location
	body.collision_layer = 2
	var box := RectangleShape2D.new()
	box.size = dimensions
	var collider := CollisionShape2D.new()
	collider.shape = box
	body.add_child(collider)
	room.add_child(body)

func run() -> void:
	var state := root.get_node("GlobalData")
	state.start_new_run()
	state.starting_buff_chosen = true
	await make_room(Vector2(290, 188))
	var skeleton = spawn(ACTORS + "enemies/enemy.tscn", Vector2(64, 104))
	skeleton.roam_rng.seed = 2
	var patrol_distance := 0.0
	for frame in 240:
		await physics_frame
		patrol_distance = maxf(patrol_distance, skeleton.position.distance_to(skeleton.spawn_position))
	check(patrol_distance > 8.0 and patrol_distance <= 26.0 and skeleton.last_seen == Vector2.INF,
		"skeleton roams near spawn without seeing the player")

	await make_room(Vector2(133, 104))
	skeleton = spawn(ACTORS + "enemies/enemy.tscn", Vector2(64, 104))
	await step(23)
	var remembered: Vector2 = skeleton.last_seen
	check(remembered.is_finite(), "skeleton spots a visible player")
	wall(Vector2(96, 106), Vector2(16, 46))
	player.global_position = Vector2(290, 190)
	await step(135)
	check(skeleton.last_seen == remembered and skeleton.position.x > 105.0,
		"skeleton routes around a wall toward the last seen position")
	await step(390)
	check(skeleton.last_seen == Vector2.INF and skeleton.position.distance_to(skeleton.spawn_position) <= 26.0,
		"skeleton forgets the target and returns to its patrol area")

	await make_room(Vector2(260, 104))
	skeleton = spawn(ACTORS + "enemies/enemy.tscn", Vector2(64, 104))
	wall(Vector2(112, 104), Vector2(16, 72))
	skeleton.hunting_in_encounter = true
	var damage := [0]
	player.shield_stats_changed.connect(func(value: int, _maximum: int):
		if value < 5:
			damage[0] += 1
	)
	await step(24)
	check(skeleton.last_seen.is_finite() and not skeleton.has_clear_path(skeleton.last_seen),
		"an active wave tracks a distant player even behind cover")
	await step(410)
	check(skeleton.position.x > 120.0 and damage[0] > 0,
		"an active skeleton routes around the obstruction and reaches a far-corner player")

	await make_room(Vector2(128, 100))
	var shark = spawn(ACTORS + "enemies/gun_shark.tscn", Vector2(104, 100))
	# Direct retreat is blocked, but the shark can back away around the crate.
	var crate = spawn("res://scenes/props/crate.tscn", Vector2(88, 103))
	await step(3)
	check(not shark.navigation.can_step(Vector2(104, 100), Vector2(72, 100)), "intact crate blocks a straight route")
	await step(120)
	check(shark.position.distance_to(player.position) >= 39.0 and shark.has_clear_path(shark.target_position()),
		"gun shark finds a clear firing position when a crate blocks direct retreat")
	crate.break_from_impact()
	await step(5)
	check(shark.navigation.can_step(Vector2(104, 100), Vector2(72, 100)), "broken crate opens the route without a rebuild")

	await make_room(Vector2(145, 108))
	var boss = spawn(ACTORS + "bosses/dark_knight.tscn", Vector2(64, 106))
	wall(Vector2(100, 106), Vector2(18, 44))
	await step(190)
	check(boss.position.x > 105.0 and boss.move_index > 0, "boss routes around a wall and starts an attack")
	player.position = Vector2(280, 195)
	boss.position = Vector2(176, 110)
	boss.stage = boss.Stage.ACTIVE
	boss.attack = boss.Move.CHARGE
	boss.direction = Vector2.RIGHT
	boss.left = 0.3
	await step(9)
	check(boss.position.x > 196.0 and is_equal_approx(boss.position.y, 110.0),
		"committed boss charge still moves straight at attack speed")

	await make_room(Vector2(280, 195))
	boss = spawn(ACTORS + "bosses/goblin_giant.tscn", Vector2(64, 104))
	boss.stage = boss.Stage.WINDUP
	boss.attack = boss.Move.LEAP
	boss.direction = Vector2.RIGHT
	boss.mark = Vector2(144, 104)
	boss.left = 0.01
	await step(40)
	check(boss.position.distance_to(Vector2(144, 104)) <= 2.0 and boss.stage == boss.Stage.RECOVERY,
		"committed boss leap still lands at its marked point")
	quit(1 if failed else 0)
