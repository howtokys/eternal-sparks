extends Control

signal weapon_chosen(weapon: WeaponData)

const CARD := preload("res://scenes/ui/buff_choice_card.tscn")
const WEAPON_LOOT := preload("res://scripts/weapons/weapon_loot.gd")
const KINDS := [
	WeaponData.WeaponKind.RANGED,
	WeaponData.WeaponKind.MELEE,
	WeaponData.WeaponKind.STAFF,
]
const STYLES := ["Ranged", "Melee", "Magic"]
const DESCRIPTIONS := {
	"pistol": "Fast, precise shots.",
	"auto_rifle": "Fire bursts of bullets.",
	"shotgun": "Fire a spread of pellets at close range.",
	"spear": "Keep enemies at the tip of your thrust.",
	"battle_axe": "Swing a heavy axe at nearby enemies.",
	"long_katana": "Slash enemies with a quick blade.",
	"ember_staff": "Fire bolts that burn enemies over time.",
	"frost_staff": "Fire frost bolts that slow enemies.",
}

var options: Array[WeaponData] = []
var selected := false

func _ready() -> void:
	# Use the saved run seed so Continue shows the same unpicked starters.
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([GlobalData.forest_seed, "starter_weapons"])
	var pool: Array = WEAPON_LOOT.POOLS[WEAPON_LOOT.Tier.BROWN] + WEAPON_LOOT.POOLS[WEAPON_LOOT.Tier.BLUE]
	for kind in KINDS:
		var candidates := pool.filter(func(weapon: WeaponData) -> bool: return weapon.kind == kind)
		options.append(candidates[rng.randi_range(0, candidates.size() - 1)])

	%Title.text = "Choose a starting weapon"
	var cards: HBoxContainer = %Cards
	for index in options.size():
		var weapon := options[index]
		var description := _describe_weapon(weapon)
		var card := CARD.instantiate() as Button
		cards.add_child(card)
		var icon := card.get_node("Content/Icon") as TextureRect
		var cropped := AtlasTexture.new()
		cropped.atlas = weapon.texture
		cropped.region = Rect2(weapon.texture.get_image().get_used_rect())
		icon.texture = cropped
		icon.custom_minimum_size.x = 80.0
		icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		card.get_node("Content/Name").text = weapon.display_name
		card.get_node("Content/Level").text = STYLES[index]
		card.get_node("Content/Effect").text = description
		card.accessibility_name = weapon.display_name
		card.accessibility_description = description
		card.mouse_entered.connect($Hover.play.bind(0.0))
		card.pressed.connect(select_weapon.bind(weapon))
	for index in options.size():
		var card := cards.get_child(index) as Button
		card.focus_neighbor_left = card.get_path_to(cards.get_child(posmod(index - 1, options.size())))
		card.focus_neighbor_right = card.get_path_to(cards.get_child((index + 1) % options.size()))
	get_tree().paused = true
	cards.get_child(0).grab_focus.call_deferred()

func _describe_weapon(weapon: WeaponData) -> String:
	var description: String = DESCRIPTIONS.get(weapon.id, "")
	var tuning: Dictionary = Weapon.CAMPAIGN_TUNING.get(weapon.id, {})
	var mana_cost: float = tuning.get("mana_cost", weapon.mana_cost)
	if mana_cost == 0:
		return description + " Costs no mana."
	var action := "cast" if weapon.kind == WeaponData.WeaponKind.STAFF else "shot"
	return description + " Costs %s mana per %s." % [str(mana_cost), action]

func select_weapon(weapon: WeaponData) -> void:
	if selected or not options.has(weapon):
		return
	selected = true
	weapon_chosen.emit(weapon)
	$Click.play()
	await $Click.finished
	queue_free()
