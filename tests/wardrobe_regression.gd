extends SceneTree

const DUNGEON := "res://scenes/levels/dungeon/main.tscn"
const MENU := "res://scenes/ui/Main-Menu.tscn"
var failed := false

func _initialize() -> void:
	call_deferred("run")

func check(works: bool, description: String) -> void:
	failed = failed or not works
	print("PASS " if works else "FAIL ", description)

func settle() -> void:
	for frame in 5:
		await physics_frame
	await process_frame

func go(path: String) -> void:
	await process_frame
	paused = false
	change_scene_to_file(path)
	await scene_changed
	await settle()

func continue_from_menu() -> void:
	await go(MENU)
	current_scene.continue_button.pressed.emit()
	await scene_changed
	await settle()

func clear_room(player: Node2D, room_id: StringName) -> void:
	var dungeon := current_scene
	var encounter = dungeon.encounters[room_id]
	player.global_position = encounter.room.get_node("Area2D/CollisionShape2D").global_position
	player.reset_physics_interpolation()
	await settle()
	check(encounter.phase == dungeon.Phase.FIGHTING and encounter.enemies[0].hunting_in_encounter,
		"entering a campaign room activates room-wide pursuit")
	for wave in 2:
		for enemy in encounter.enemies:
			if is_instance_valid(enemy) and enemy.encounter_active and not enemy.defeated:
				enemy.take_damage(9999)
		await settle()
	check(encounter.phase >= dungeon.Phase.CLEARED, "both waves clear the combat room")

func run() -> void:
	var state := root.get_node("GlobalData")
	var profile := root.get_node("PlayerProfile")
	state.save_path = "user://wardrobe_test_run.json"
	profile.profile_path = "user://wardrobe_test_profile.json"
	if FileAccess.file_exists(profile.profile_path):
		DirAccess.remove_absolute(profile.profile_path)
	profile.load_profile()
	check(profile.gems == 0 and profile.owns("knight") and profile.equipped == "knight", "Knight is free on a fresh profile")
	check(not profile.buy("elite_knight") and not profile.equip("cappy_knight"), "locked skins cannot be bought without gems or equipped")
	state.start_new_run()
	state.starting_buff_chosen = true
	state.forest_seed = 16
	await go(DUNGEON)
	var run_id: String = state.run_id
	check(state.save_game(), "run checkpoint stores the stable ID before the reward")
	var rollback: String = FileAccess.get_file_as_string(state.save_path)
	await clear_room(state.player, &"combat_1")
	check(profile.gems == 1, "the first combat room immediately banks one gem")
	var hud := current_scene.find_child("HUD", true, false)
	check(hud.gem_count.text == "1", "the gameplay HUD updates as soon as a gem is banked")
	profile.load_profile()
	check(profile.gems == 1, "the gem is on disk before the run is restarted")
	await clear_room(state.player, &"combat_2")
	check(profile.gems == 1, "later rooms do not pay the first combat reward again")

	await go(MENU)
	var file := FileAccess.open(state.save_path, FileAccess.WRITE)
	file.store_string(rollback)
	file.close()
	await continue_from_menu()
	check(state.run_id == run_id and profile.gems == 1, "Continue preserves the run ID with an older checkpoint")
	await clear_room(state.player, &"combat_1")
	check(profile.gems == 1, "re-clearing the same milestone after Continue pays zero")
	state.finish_run()
	await scene_changed
	await settle()
	profile.load_profile()
	check(profile.gems == 1 and not FileAccess.file_exists(state.save_path), "banked gems survive death and run retirement")

	await go(MENU)
	state.start_new_run()
	var legacy := {
		"scene": DUNGEON, "health": 6, "forest_seed": 16, "starting_buff_chosen": true,
		"forest_progress": {"floor": 3, "rooms": {}},
	}
	file = FileAccess.open(state.save_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(legacy))
	file.close()
	check(state.load_save_data(), "an older checkpoint with no run ID still loads")
	var legacy_id: String = state.run_id
	check(profile.gems == 7 and state.load_save_data() and state.run_id == legacy_id and profile.gems == 7,
		"the legacy checkpoint banks the proven first room and first two bosses exactly once")
	check(profile.grant(legacy_id, "boss_3") == 4 and profile.grant(legacy_id, "boss_3") == 0,
		"the third boss banks four gems once")
	check(profile.grant("other-run", "boss_3") == 4 and profile.gems == 15,
		"the same milestone can pay again in a different run")

	var menu := current_scene
	check(menu.gem_count.text == "Gems  15", "the main menu shows the saved gem balance")
	menu.wardrobe_button.pressed.emit()
	var wardrobe = menu.wardrobe_menu
	check(wardrobe.visible and not menu.actions.visible
		and root.gui_get_focus_owner() == wardrobe.skin_buttons["knight"], "Wardrobe opens with the equipped skin focused")
	wardrobe.skin_buttons["elite_knight"].pressed.emit()
	check(profile.owns("elite_knight") and profile.equipped == "knight" and profile.gems == 10,
		"the Wardrobe buys Elite Knight for five gems")
	wardrobe.skin_buttons["elite_knight"].pressed.emit()
	check(profile.equipped == "elite_knight" and profile.gems == 10, "equipping Elite Knight is free after purchase")
	wardrobe.skin_buttons["cappy_knight"].pressed.emit()
	wardrobe.skin_buttons["cappy_knight"].pressed.emit()
	check(profile.owns("cappy_knight") and profile.equipped == "cappy_knight" and profile.gems == 0,
		"the Wardrobe buys Cappy Knight for ten gems and equips it separately")
	wardrobe.back_button.pressed.emit()
	check(not wardrobe.visible and root.gui_get_focus_owner() == menu.wardrobe_button, "Back returns focus to Wardrobe")
	profile.load_profile()
	check(profile.owns("elite_knight") and profile.owns("cappy_knight") and profile.equipped == "cappy_knight" and profile.gems == 0,
		"gems, ownership, and the equipped skin survive a profile reload")

	await continue_from_menu()
	check(state.player.get_node("AnimatedSprite2D").sprite_frames == profile.equipped_frames() and state.run_id == legacy_id,
		"an existing run uses the globally equipped skin on Continue")
	await go(MENU)
	current_scene.start_button.pressed.emit()
	await scene_changed
	await settle()
	check(state.run_id != legacy_id and state.player.get_node("AnimatedSprite2D").sprite_frames == profile.equipped_frames()
		and state.player.health_component.max_health == 6 and state.player.max_shield == 3 and state.player.max_mana == 60,
		"New Game uses the equipped skin with the same combat stats and a new run ID")
	await go(MENU)
	file = FileAccess.open(state.save_path, FileAccess.WRITE)
	file.store_string(JSON.stringify({"health": 6, "starting_buff_chosen": true, "scene": "res://scenes/World.tscn"}))
	file.close()
	await continue_from_menu()
	check(current_scene.scene_file_path == "res://scenes/levels/World.tscn"
		and state.player.get_node("AnimatedSprite2D").sprite_frames == profile.equipped_frames(),
		"older authored-world checkpoints also use the profile skin")
	quit(1 if failed else 0)
