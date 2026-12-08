extends Node

signal changed

const SAVE_PATH := "user://player_profile.json"
const SKINS := {
	"knight": {"name": "Knight", "price": 0, "frames": preload("res://sprites/player/knight_0_frames.tres")},
	"elite_knight": {"name": "Elite Knight", "price": 5, "frames": preload("res://sprites/player/knight_1_frames.tres")},
	"cappy_knight": {"name": "Cappy Knight", "price": 10, "frames": preload("res://sprites/player/knight_31_frames.tres")},
}
const MILESTONES := {"first_combat": 1, "boss_1": 2, "boss_2": 3, "boss_3": 4}

var profile_path := SAVE_PATH
var gems := 0
var equipped := "knight"
var _owned: Dictionary = {"knight": true}
var _grants: Dictionary = {}
var _readable := true

func _ready() -> void:
	load_profile()

func load_profile() -> bool:
	gems = 0
	equipped = "knight"
	_owned = {"knight": true}
	_grants = {}
	_readable = true
	if FileAccess.file_exists(profile_path):
		var saved: Variant = JSON.parse_string(FileAccess.get_file_as_string(profile_path))
		if not saved is Dictionary or not saved.get("grants") is Dictionary or not saved.get("owned") is Dictionary:
			_readable = false
			push_warning("Could not read the Wardrobe profile at %s." % profile_path)
		else:
			var balance: Variant = saved.get("gems", 0)
			if balance is float or balance is int:
				gems = maxi(0, int(balance))
			for id in SKINS:
				if saved.owned.get(id) == true:
					_owned[id] = true
			var selection: Variant = saved.get("equipped")
			if selection is String and owns(selection):
				equipped = selection
			_grants = saved.grants
	changed.emit()
	return _readable

func owns(id: String) -> bool:
	return _owned.has(id)

func equipped_frames() -> SpriteFrames:
	return SKINS[equipped].frames

func buy(id: String) -> bool:
	if not SKINS.has(id) or owns(id) or gems < SKINS[id].price:
		return false
	var owned := _owned.duplicate()
	owned[id] = true
	return _commit(gems - SKINS[id].price, owned, equipped, _grants)

func equip(id: String) -> bool:
	return owns(id) and (id == equipped or _commit(gems, _owned, id, _grants))

func grant(run_id: String, milestone: String) -> int:
	if run_id.is_empty() or not MILESTONES.has(milestone):
		return 0
	var key := "%s/%s" % [run_id, milestone]
	if _grants.has(key):
		return 0
	var grants := _grants.duplicate()
	grants[key] = true
	var amount: int = MILESTONES[milestone]
	return amount if _commit(gems + amount, _owned, equipped, grants) else 0

func _commit(balance: int, owned: Dictionary, selection: String, grants: Dictionary) -> bool:
	if not _readable:
		return false
	var temporary := profile_path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		push_warning("Could not open the Wardrobe profile for writing.")
		return false
	file.store_string(JSON.stringify({"gems": balance, "owned": owned, "equipped": selection, "grants": grants}))
	file.flush()
	var error := file.get_error()
	file.close()
	if error != OK or DirAccess.rename_absolute(temporary, profile_path) != OK:
		push_warning("Could not save the Wardrobe profile.")
		return false
	gems = balance
	_owned = owned
	equipped = selection
	_grants = grants
	changed.emit()
	return true
