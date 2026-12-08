extends AudioStreamPlayer

enum Cue {
	SKELETON_WINDUP, BOAR_WINDUP, APE_WINDUP, SHARK_WINDUP, PHANTOM_WINDUP,
	KNIGHT_WINDUP, GOBLIN_WINDUP, ZOMBIE_WINDUP, SWEEP, RUSH, SLAM, HOSTILE_SHOT, BLIGHT,
	STONE_IMPACT, TARGET_IMPACT, RICOCHET, REFLECT,
}

const CUES := {
	Cue.SKELETON_WINDUP: preload("res://sounds/actors/skeleton_windup.wav"),
	Cue.BOAR_WINDUP: preload("res://sounds/actors/boar_windup.wav"),
	Cue.APE_WINDUP: preload("res://sounds/actors/ape_windup.wav"),
	Cue.SHARK_WINDUP: preload("res://sounds/actors/shark_windup.wav"),
	Cue.PHANTOM_WINDUP: preload("res://sounds/actors/phantom_windup.wav"),
	Cue.KNIGHT_WINDUP: preload("res://sounds/actors/knight_ready.wav"),
	Cue.GOBLIN_WINDUP: preload("res://sounds/actors/goblin_ready.wav"),
	Cue.ZOMBIE_WINDUP: preload("res://sounds/actors/zombie_ready.wav"),
	Cue.SWEEP: preload("res://sounds/actors/sweep.wav"),
	Cue.RUSH: preload("res://sounds/actors/rush.wav"),
	Cue.SLAM: preload("res://sounds/actors/slam.wav"),
	Cue.HOSTILE_SHOT: preload("res://sounds/actors/hostile_shot.wav"),
	Cue.BLIGHT: preload("res://sounds/actors/blight.wav"),
	Cue.STONE_IMPACT: preload("res://sounds/weapons/impact_stone.wav"),
	Cue.TARGET_IMPACT: preload("res://sounds/weapons/impact_target.wav"),
	Cue.RICOCHET: preload("res://sounds/weapons/ricochet.wav"),
	Cue.REFLECT: preload("res://sounds/weapons/reflect.wav"),
}
const UI_CONFIRM := preload("res://sounds/ui/portal_confirm.wav")
const UI_BACK := preload("res://sounds/ui/portal_back.wav")
const PICKUP := preload("res://sounds/ui/reward_pickup.wav")
const ROOM_CLEAR := preload("res://sounds/ui/reward_room.wav")
const FLOOR_CLEAR := preload("res://sounds/ui/reward_floor.wav")
const VICTORY := preload("res://sounds/ui/reward_victory.wav")
const MUSIC_LEVEL := -14.0
const MUSIC_FADE := 0.52
const SILENCE := -60.0
const COMBAT_DUCK_DB := -7.0
const COMBAT_DUCK_RADIUS := 160.0
const SFX_POOL_SIZE := 8
const UI_POOL_SIZE := 5
const WORLD_POOL_SIZE := 20
const sfx_bus: StringName = &"SFX"

var sfx_pool: Array[AudioStreamPlayer] = []
var ui_pool: Array[AudioStreamPlayer] = []
var world_pool: Array[AudioStreamPlayer2D] = []
var _last_impact_ms: Dictionary[Cue, int] = {}
var _outgoing_music: AudioStreamPlayer
var _music_fade: Tween
var _combat_duck: Tween
var _music_cue_gain := AudioEffectAmplify.new()

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	bus = &"Music"
	volume_db = MUSIC_LEVEL
	# Keep cue ducking independent of crossfades and the saved Music slider.
	AudioServer.add_bus_effect(AudioServer.get_bus_index(bus), _music_cue_gain)
	_outgoing_music = _make_player(&"Music")
	for index in SFX_POOL_SIZE:
		sfx_pool.append(_make_player(sfx_bus))
	for index in UI_POOL_SIZE:
		ui_pool.append(_make_player(&"UI"))
	for index in WORLD_POOL_SIZE:
		var player := AudioStreamPlayer2D.new()
		player.process_mode = Node.PROCESS_MODE_PAUSABLE
		player.bus = sfx_bus
		player.max_distance = 350.0
		player.panning_strength = 0.65
		add_child(player)
		world_pool.append(player)
	get_tree().scene_changed.connect(_stop_world_sounds)

func _make_player(output: StringName) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.bus = output
	add_child(player)
	return player

func play_music(track: AudioStream) -> void:
	if stream == track and (track == null or playing):
		return
	if _music_fade != null:
		_music_fade.kill()
	_outgoing_music.stop()
	if playing:
		_outgoing_music.stream = stream
		_outgoing_music.volume_db = volume_db
		_outgoing_music.play(get_playback_position())
	stop()
	stream = track
	if track != null:
		volume_db = SILENCE if _outgoing_music.playing else MUSIC_LEVEL
		play()
	if not _outgoing_music.playing:
		return
	_music_fade = create_tween().set_parallel()
	if track != null:
		_music_fade.tween_property(self, "volume_linear", db_to_linear(MUSIC_LEVEL), MUSIC_FADE)
	_music_fade.tween_property(_outgoing_music, "volume_linear", db_to_linear(SILENCE), MUSIC_FADE)
	_music_fade.chain().tween_callback(_outgoing_music.stop)

func play_sfx(sample: AudioStream, gain_db := 0.0, pitch := 1.0) -> void:
	_play_one_shot(sfx_pool, sample, gain_db, pitch)

func play_ui(sample: AudioStream, gain_db := 0.0) -> void:
	_play_one_shot(ui_pool, sample, gain_db, 1.0)

func _play_one_shot(pool: Array[AudioStreamPlayer], sample: AudioStream, gain_db: float, pitch: float) -> void:
	if sample == null:
		return
	for player in pool:
		if not player.playing:
			player.stream = sample
			player.volume_db = gain_db
			player.pitch_scale = pitch
			player.play()
			return

func play_cue(cue: Cue, at: Vector2, gain_db := -5.0) -> void:
	if cue in [Cue.STONE_IMPACT, Cue.TARGET_IMPACT, Cue.RICOCHET]:
		var now := Time.get_ticks_msec()
		if now - _last_impact_ms.get(cue, -1000) < 100:
			return
		_last_impact_ms[cue] = now
	var sample: AudioStream = CUES[cue]
	play_world_sfx(sample, at, 1.0, gain_db)
	if cue <= Cue.BLIGHT:
		var camera := get_viewport().get_camera_2d()
		if camera != null and camera.get_screen_center_position().distance_squared_to(at) <= COMBAT_DUCK_RADIUS * COMBAT_DUCK_RADIUS:
			_make_room_for_cue(sample.get_length())

func _make_room_for_cue(duration: float) -> void:
	if _combat_duck != null:
		_combat_duck.kill()
	_combat_duck = create_tween()
	_combat_duck.tween_property(_music_cue_gain, "volume_db", COMBAT_DUCK_DB, 0.025)
	_combat_duck.tween_interval(duration)
	_combat_duck.tween_property(_music_cue_gain, "volume_db", 0.0, 0.28)

func play_world_sfx(sample: AudioStream, at: Vector2, pitch := 1.0, gain_db := 0.0) -> void:
	if sample == null:
		return
	for player in world_pool:
		if not player.playing:
			player.stream = sample
			player.global_position = at
			player.pitch_scale = pitch
			player.volume_db = gain_db
			player.play()
			return

func _stop_world_sounds() -> void:
	if _combat_duck != null:
		_combat_duck.kill()
	_music_cue_gain.volume_db = 0.0
	for player in world_pool:
		player.stop()
	_last_impact_ms.clear()
