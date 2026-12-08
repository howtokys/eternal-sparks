extends Control

signal weapon_chosen(weapon: WeaponData)

const CARD := preload("res://scenes/ui/buff_choice_card.tscn")
const OPTIONS: Array[WeaponData] = [
	preload("res://scripts/weapons/data/pistol.tres"),
	preload("res://scripts/weapons/data/spear.tres"),
	preload("res://scripts/weapons/data/ember_staff.tres"),
]
const STYLES := ["Ranged", "Melee", "Magic"]
const DESCRIPTIONS := [
	"Fast, precise shots. Costs 1 mana per shot.",
	"Keep enemies at the tip of your thrust. Costs no mana.",
	"Fire bolts that burn enemies over time. Costs 3 mana per cast.",
]

var selected := false

func _ready() -> void:
	%Title.text = "Choose a starting weapon"
	var cards: HBoxContainer = %Cards
	for index in OPTIONS.size():
		var weapon := OPTIONS[index]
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
		card.get_node("Content/Effect").text = DESCRIPTIONS[index]
		card.accessibility_name = weapon.display_name
		card.accessibility_description = DESCRIPTIONS[index]
		card.mouse_entered.connect($Hover.play.bind(0.0))
		card.pressed.connect(select_weapon.bind(weapon))
	for index in OPTIONS.size():
		var card := cards.get_child(index) as Button
		card.focus_neighbor_left = card.get_path_to(cards.get_child(posmod(index - 1, OPTIONS.size())))
		card.focus_neighbor_right = card.get_path_to(cards.get_child((index + 1) % OPTIONS.size()))
	get_tree().paused = true
	cards.get_child(0).grab_focus.call_deferred()

func select_weapon(weapon: WeaponData) -> void:
	if selected or not OPTIONS.has(weapon):
		return
	selected = true
	weapon_chosen.emit(weapon)
	$Click.play()
	await $Click.finished
	queue_free()
