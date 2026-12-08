extends PanelContainer

@onready var back_button: Button = %WardrobeBack
@onready var balance: Label = %GemBalance
@onready var feedback: Label = %WardrobeFeedback
var skin_buttons: Dictionary[String, Button] = {}

func _ready() -> void:
	for id: String in PlayerProfile.SKINS:
		var skin: Dictionary = PlayerProfile.SKINS[id]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		%SkinRows.add_child(row)

		var preview := TextureRect.new()
		preview.custom_minimum_size = Vector2(34, 42)
		preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		preview.texture = skin.frames.get_frame_texture(&"idle", 0)
		row.add_child(preview)

		var title := Label.new()
		title.text = skin.name
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(title)

		var button := Button.new()
		button.custom_minimum_size.x = 104
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		button.pressed.connect(_select_skin.bind(id))
		row.add_child(button)
		skin_buttons[id] = button
	PlayerProfile.changed.connect(_refresh)
	_refresh()

func open() -> void:
	feedback.text = "Skins change your appearance."
	_refresh()
	show()
	skin_buttons[PlayerProfile.equipped].grab_focus()

func focus_controls() -> Array[Control]:
	var controls: Array[Control] = []
	controls.assign(skin_buttons.values())
	controls.append(back_button)
	return controls

func _refresh() -> void:
	balance.text = "Gems  %d" % PlayerProfile.gems
	for id in skin_buttons:
		var skin: Dictionary = PlayerProfile.SKINS[id]
		var button := skin_buttons[id]
		if PlayerProfile.equipped == id:
			button.text = "Equipped"
		elif PlayerProfile.owns(id):
			button.text = "Equip"
		else:
			button.text = "Buy · %d gems" % skin.price
		button.accessibility_name = "%s, %s" % [skin.name, button.text]

func _select_skin(id: String) -> void:
	Audio.play_ui(Audio.UI_CONFIRM, -5.0)
	var skin: Dictionary = PlayerProfile.SKINS[id]
	if PlayerProfile.equipped == id:
		feedback.text = "%s is equipped." % skin.name
	elif PlayerProfile.owns(id):
		feedback.text = "%s equipped." % skin.name if PlayerProfile.equip(id) else "Could not save the skin."
	elif PlayerProfile.gems < skin.price:
		var shortfall: int = skin.price - PlayerProfile.gems
		feedback.text = "Need 1 more gem." if shortfall == 1 else "Need %d more gems." % shortfall
	else:
		feedback.text = "%s unlocked." % skin.name if PlayerProfile.buy(id) else "Could not save the purchase."
