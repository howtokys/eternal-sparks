extends Control

const VISITED_RADIUS := 4
const LOCAL_TILE_SIZE := 4.0
const UNVISITED_BRIGHTNESS := 0.24
const PANEL_COLOR := Color("#18151e")
const FRAME_COLOR := Color("#9b7f5d")
const FLOOR_COLOR := Color("#c6b798")
const WALL_COLOR := Color("#60556b")
const PLAYER_COLOR := Color("#8bf3e2")
const CHEST_COLOR := Color("#ffc65f")
const ENEMY_COLOR := Color("#ff776a")
const BOSS_COLOR := Color("#eca1ff")
const TRADER_FLOOR_COLOR := Color("#77a2ac")
const LABEL_COLOR := Color("#e2cba5")
const MARKER_OUTLINE := Color("#211923")

var level: Node
var grid: TileMapLayer
var player: Node2D
var tiles: Dictionary[Vector2i, bool] = {}
var trader_tiles: Dictionary[Vector2i, bool] = {}
var revealed: Dictionary[Vector2i, bool] = {}
var bounds: Rect2i
var map_image: Image
var map_texture: ImageTexture
var layout_dirty := true
var layer_bounds: Dictionary[TileMapLayer, Rect2i] = {}
var last_reveal_cell: Variant = null
var overview_open := false

func _ready() -> void:
	hide()
	get_tree().node_added.connect(_on_layer_added_or_removed)
	get_tree().node_removed.connect(_on_layer_added_or_removed)
	resized.connect(queue_redraw)

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree() or not event.is_action_pressed(&"map_overview"):
		return
	overview_open = not overview_open
	queue_redraw()
	get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_PAUSED:
		overview_open = false
		queue_redraw()

func _process(_delta: float) -> void:
	var current_level := get_tree().current_scene
	if not is_instance_valid(level) or level != current_level:
		level = current_level
		player = null
		overview_open = false
		revealed.clear()
		layout_dirty = true
	if level == null:
		hide()
		return
	if layout_dirty or _layer_bounds_changed():
		_read_level_tiles()
	if tiles.is_empty():
		return

	if not is_instance_valid(player):
		player = get_tree().get_first_node_in_group("player") as Node2D
	if is_instance_valid(player):
		var player_cell := _cell_at(player.global_position)
		if player_cell != last_reveal_cell:
			_reveal_around(player_cell)
			last_reveal_cell = player_cell
	queue_redraw()

func _on_layer_added_or_removed(node: Node) -> void:
	if node is TileMapLayer:
		_mark_layout_dirty()

func _mark_layout_dirty() -> void:
	layout_dirty = true

func _layer_bounds_changed() -> bool:
	for layer in layer_bounds:
		if not is_instance_valid(layer) or layer.get_used_rect() != layer_bounds[layer]:
			return true
	return false

func _read_level_tiles() -> void:
	layout_dirty = false
	last_reveal_cell = null
	var previous_grid := grid
	grid = null
	tiles.clear()
	trader_tiles.clear()
	layer_bounds.clear()
	bounds = Rect2i()
	for node in level.find_children("*", "TileMapLayer", true, false):
		var layer := node as TileMapLayer
		if not layer.changed.is_connected(_mark_layout_dirty):
			layer.changed.connect(_mark_layout_dirty)
		layer_bounds[layer] = layer.get_used_rect()
		if not layer.enabled or layer.tile_set == null:
			continue
		var cells := layer.get_used_cells()
		if cells.is_empty():
			continue
		if grid == null:
			grid = layer
		var is_trader_floor := layer.is_in_group(&"minimap_trader_floor")
		for cell in cells:
			# Layers can be nested or offset. Convert each tile to the minimap grid.
			var map_cell := _cell_at(layer.to_global(layer.map_to_local(cell)))
			tiles[map_cell] = tiles.get(map_cell, false) or _is_wall(layer, cell)
			if is_trader_floor:
				trader_tiles[map_cell] = true
			bounds = bounds.merge(Rect2i(map_cell, Vector2i.ONE)) if bounds.has_area() else Rect2i(map_cell, Vector2i.ONE)

	visible = not tiles.is_empty()
	if tiles.is_empty():
		return
	if previous_grid != grid:
		revealed.clear()
	map_image = Image.create_empty(bounds.size.x, bounds.size.y, false, Image.FORMAT_RGBA8)
	for cell in revealed.keys():
		if not tiles.has(cell):
			revealed.erase(cell)
	for cell in tiles:
		_paint_cell(cell)
	map_texture = ImageTexture.create_from_image(map_image)

func _is_wall(layer: TileMapLayer, cell: Vector2i) -> bool:
	if not layer.collision_enabled:
		return false
	var data := layer.get_cell_tile_data(cell)
	if data == null:
		return false
	for physics_layer in range(layer.tile_set.get_physics_layers_count()):
		if data.get_collision_polygons_count(physics_layer) > 0:
			return true
	return false

func _cell_at(world_position: Vector2) -> Vector2i:
	return grid.local_to_map(grid.to_local(world_position))

func _reveal_around(center: Vector2i) -> void:
	var changed := false
	for y in range(-VISITED_RADIUS, VISITED_RADIUS + 1):
		for x in range(-VISITED_RADIUS, VISITED_RADIUS + 1):
			if x * x + y * y > VISITED_RADIUS * VISITED_RADIUS:
				continue
			var cell := center + Vector2i(x, y)
			if tiles.has(cell) and not revealed.has(cell):
				revealed[cell] = true
				_paint_cell(cell)
				changed = true
	if changed:
		map_texture.update(map_image)

func _paint_cell(cell: Vector2i) -> void:
	var color := WALL_COLOR if tiles[cell] else FLOOR_COLOR
	if not tiles[cell] and trader_tiles.has(cell):
		color = TRADER_FLOOR_COLOR
	if not revealed.has(cell):
		color = color.darkened(UNVISITED_BRIGHTNESS)
	map_image.set_pixelv(cell - bounds.position, color)

func _map_position(world_position: Vector2) -> Vector2:
	var local := grid.to_local(world_position)
	var cell := grid.local_to_map(local)
	var offset := (local - grid.map_to_local(cell)) / Vector2(grid.tile_set.tile_size)
	return Vector2(cell - bounds.position) + Vector2(0.5, 0.5) + offset

func _draw() -> void:
	if not is_instance_valid(grid) or tiles.is_empty():
		return
	if overview_open:
		_draw_overview()
		return

	var panel := Rect2(Vector2.ZERO, size)
	var inner := panel.grow(-4.0)
	inner.size.y -= 11.0
	_draw_panel(panel)
	_draw_label("Tab  Map", panel, panel.end.y - 4.0, 8)
	if is_instance_valid(player):
		var center := inner.get_center().round()
		var origin := (center - _map_position(player.global_position) * LOCAL_TILE_SIZE).round()
		_draw_map(inner, origin, LOCAL_TILE_SIZE, true)
		_draw_dot(center, 2.5, PLAYER_COLOR)

func _draw_overview() -> void:
	var viewport_size := get_parent_area_size()
	var available := (viewport_size - Vector2(48, 96)).max(Vector2(64, 64))
	var panel_size := available.min(Vector2(520, 288))
	var corner := ((viewport_size - panel_size) * 0.5 + Vector2(0, 24)).round() - position
	var panel := Rect2(corner, panel_size)
	var inner := Rect2(panel.position + Vector2(12, 32), panel.size - Vector2(24, 54))
	var scale_to_fit := minf(inner.size.x / bounds.size.x, inner.size.y / bounds.size.y)
	var origin := inner.get_center() - Vector2(bounds.size) * scale_to_fit * 0.5
	_draw_panel(panel)
	_draw_label("Floor Map", panel, panel.position.y + 29, 14)
	_draw_label("Tab  Close", panel, panel.end.y - 8, 9)
	_draw_map(inner, origin, scale_to_fit, false)
	if is_instance_valid(player):
		var marker := origin + _map_position(player.global_position) * scale_to_fit
		_draw_dot(marker.clamp(inner.position + Vector2(4, 4), inner.end - Vector2(4, 4)), 2.5, PLAYER_COLOR)

func _draw_panel(panel: Rect2) -> void:
	draw_rect(panel, FRAME_COLOR)
	draw_rect(panel.grow(-1.0), PANEL_COLOR)

func _draw_label(label: String, panel: Rect2, baseline: float, font_size: int) -> void:
	draw_string(get_theme_default_font(), Vector2(panel.position.x, baseline), label,
		HORIZONTAL_ALIGNMENT_CENTER, panel.size.x, font_size, LABEL_COLOR)

func _draw_map(inner: Rect2, origin: Vector2, tile_size: float, show_enemies: bool) -> void:
	var full_map := Rect2(origin, Vector2(bounds.size) * tile_size)
	var visible_map := full_map.intersection(inner)
	if visible_map.has_area():
		var source := Rect2((visible_map.position - origin) / tile_size, visible_map.size / tile_size)
		draw_texture_rect_region(map_texture, visible_map, source)
	var marker_bounds := inner.grow(-4.0)
	for node in get_tree().get_nodes_in_group("chest"):
		var chest := node as Node2D
		if chest != null and level.is_ancestor_of(chest) and revealed.has(_cell_at(chest.global_position)):
			var marker := (origin + _map_position(chest.global_position) * tile_size).round()
			if marker_bounds.has_point(marker):
				_draw_dot(marker, 2.0, CHEST_COLOR)
	if show_enemies:
		_draw_enemies(marker_bounds, origin, tile_size)
	_draw_traders(marker_bounds, origin, tile_size)

func _draw_traders(marker_bounds: Rect2, origin: Vector2, tile_size: float) -> void:
	for node in get_tree().get_nodes_in_group(&"minimap_trader"):
		var trader := node as Node2D
		if trader == null or not level.is_ancestor_of(trader):
			continue
		var marker := (origin + _map_position(trader.global_position) * tile_size).round()
		if marker_bounds.has_point(marker):
			# A striped awning and counter, shared by both map views.
			draw_rect(Rect2(marker - Vector2(4, 4), Vector2(9, 8)), MARKER_OUTLINE)
			draw_rect(Rect2(marker + Vector2(-3, -3), Vector2(7, 3)), CHEST_COLOR)
			for stripe in [-2, 1]:
				draw_rect(Rect2(marker + Vector2(stripe, -3), Vector2(1, 3)), Color("#c48a4b"))
			draw_rect(Rect2(marker + Vector2(-2, 1), Vector2(5, 2)), LABEL_COLOR)

func _draw_enemies(marker_bounds: Rect2, origin: Vector2, tile_size: float) -> void:
	for node in get_tree().get_nodes_in_group("enemy"):
		var enemy := node as DungeonEnemy
		if not _shows_enemy(enemy):
			continue
		var marker := (origin + _map_position(enemy.global_position) * tile_size).round()
		if not marker_bounds.has_point(marker):
			continue
		if enemy is DungeonBoss:
			_draw_diamond(marker, 4.0, MARKER_OUTLINE)
			_draw_diamond(marker, 3.0, BOSS_COLOR)
		else:
			_draw_dot(marker, 1.5, ENEMY_COLOR)

func _shows_enemy(enemy: DungeonEnemy) -> bool:
	return enemy != null and level.is_ancestor_of(enemy) and enemy.encounter_active \
		and not enemy.defeated and enemy.is_visible_in_tree()

func _draw_diamond(center: Vector2, radius: float, color: Color) -> void:
	draw_colored_polygon(PackedVector2Array([
		center + Vector2.UP * radius, center + Vector2.RIGHT * radius,
		center + Vector2.DOWN * radius, center + Vector2.LEFT * radius,
	]), color)

func _draw_dot(center: Vector2, radius: float, color: Color) -> void:
	draw_circle(center.round(), radius + 1.0, MARKER_OUTLINE)
	draw_circle(center.round(), radius, color)
