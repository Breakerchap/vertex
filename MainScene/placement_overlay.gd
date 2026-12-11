extends Node2D

const CATALOG = preload("res://Buildings/building_catalog.gd")
const RAILS = preload("res://Buildings/GridDevices/rail_network.gd")

const EVENT_COLOURS := {
  "reflection": Color("8fc7ff"),
  "field": Color("ceaeff"),
  "detection": Color("75dcb0"),
  "annihilation": Color("ffe08a"),
  "fusion": Color("ffc681"),
  "absorption": Color("ee8585"),
  "exit": Color("ee8585"),
}

var events: Array[Dictionary] = []

func _ready() -> void:
  set_process(false)

func add_event(kind: String, at: Vector2) -> void:
  events.append({"kind": kind, "position": to_local(at), "life": 2.0})
  if events.size() > 80: events.pop_front()
  set_process(true)

func clear_events() -> void:
  events.clear()
  set_process(false)
  queue_redraw()

func _process(delta: float) -> void:
  for i in range(events.size() - 1, -1, -1):
    events[i]["life"] = float(events[i].life) - delta
    if events[i].life <= 0.0: events.remove_at(i)
  if events.is_empty(): set_process(false)
  queue_redraw()

## Always align outlines and placement previews with grid cells, not sprite rotation.
func _draw() -> void:
  var game = get_parent()
  if game.level.is_empty() or game.level.has("error"): return
  _draw_rails(game.buildings)
  if not game.simulating:
    for building in game.buildings:
      if not is_instance_valid(building): continue
      var fixed_position: bool = building.get_meta("fixed_position")
      var can_rotate: bool = building.get_meta("kind") in CATALOG.ROTATABLE_KINDS and not building.get_meta("fixed_rotation")
      var colour := Color("66d8b2")
      if fixed_position:
        colour = Color("f4c55d") if can_rotate else Color("f17f81")
      var kind: String = building.get_meta("kind")
      var facing := str(CATALOG.DIRECTIONS[building.orientation]) if kind == "edge_wall" else "E"
      var rectangle := _outline(kind, building.position, facing)
      draw_rect(rectangle, colour, false, 3.0)
      var key := CATALOG.occupancy_key(kind, building.get_meta("cell"), str(building.get_meta("entry").facing))
      if building == game.selected_building or (game.editor_preview and key in game.editor_selected_keys):
        draw_rect(rectangle.grow(2.0), Color.WHITE, false, 2.0)

    var hover: Vector2i = game.area_pointer_cell()
    if game.area_selection_enabled or game.multi_area_selecting:
      var selection: Rect2i = game._area_selection(hover)
      if selection.has_area():
        var rect: Rect2 = game._area_rect(selection)
        draw_rect(rect, Color("8fc7ff", 0.25))
        draw_rect(rect.grow(-1.5), Color("8fc7ff"), false, 3.0)
    elif not game.board_uses_touch and not game.mouse_panning and game.is_board_pointer(game.get_viewport().get_mouse_position()) and game.is_cell_on_board(hover):
      var palette = game.external_palette if game.editor_preview else game.palette
      var kind: String = game.selected_kind
      if is_instance_valid(palette):
        if game.editor_preview:
          kind = palette.selected
        if not palette.drag_kind.is_empty():
          kind = palette.drag_kind
      if not game.editor_preview: kind = game._inventory_kind(kind)
      var dragging_building: bool = game.drag_cell.x >= 0 and is_instance_valid(game.selected_building)
      if kind.is_empty() and is_instance_valid(game.selected_building) and not game.selected_building.get_meta("fixed_position"):
        dragging_building = true
      var can_place: bool = not kind.is_empty() or dragging_building
      if can_place:
        var facing := "E"
        if kind.is_empty():
          kind = game.selected_building.get_meta("kind")
          if kind == "edge_wall":
            facing = CATALOG.DIRECTIONS[game.selected_building.orientation]
        elif kind == "edge_wall":
          facing = game._edge_facing(hover, game.get_global_mouse_position())
        var valid: bool = game._can_place_building(hover, kind, facing)
        if dragging_building:
          valid = valid and (game.editor_preview or not game.selected_building.get_meta("fixed_position"))
        var rect := _outline(kind, game._cell_position(hover), facing)
        var colour := Color("69d8ad", 0.22) if valid else Color("ec7377", 0.24)
        draw_rect(rect, colour, true)
        draw_rect(rect, Color("69d8ad") if valid else Color("ec7377"), false, 3.0)

  for event in events:
    var shade: Color = EVENT_COLOURS.get(event.kind, Color.WHITE)
    shade.a = clampf(float(event.life) / 2.0, 0.0, 1.0)
    var at: Vector2 = event.position
    draw_arc(at, 11.0 + (2.0 - float(event.life)) * 7.0, 0, TAU, 24, shade, 2.5)
    draw_circle(at, 3.0, shade)


## Show connected rail ends and travel arrows above the riders, without
## covering their artwork. The small corner badge also acts as the rail hit area.
func _draw_rails(buildings: Array[Node]) -> void:
  var rails: Array[Node] = []
  var cells := {}
  var cell_size := SimulationGrid.CELL
  for building in buildings:
    if not is_instance_valid(building) or building.get_meta("kind", "") != "rail": continue
    rails.append(building)
    cells[Vector2i((building.global_position / cell_size).round())] = building
  var destinations := RAILS.destinations(rails)
  var tint := Color("8cb9d6")
  for cell in cells:
    var rail: Node2D = cells[cell]
    var at := to_local(rail.global_position)
    var badge := Rect2(at - Vector2.ONE * cell_size * 0.46, Vector2.ONE * cell_size * 0.19)
    draw_rect(badge, Color("243747"))
    draw_rect(badge, tint, false, 2.0)
    draw_line(badge.position + Vector2(4, 4), badge.end - Vector2(4, 4), tint, 2.0, true)
    draw_line(badge.position + Vector2(4, 11), badge.position + Vector2(11, 4), tint, 2.0, true)
    for offset in RAILS.OFFSETS:
      if not cells.has(cell + offset): continue
      var direction := Vector2(offset)
      draw_line(at + direction * cell_size * 0.36, at + direction * cell_size * 0.5, tint, 4.0, true)
    if destinations.has(cell):
      var direction := Vector2(destinations[cell] - cell)
      var tip := at + direction * cell_size * 0.47
      var side := direction.orthogonal() * 6.0
      var tail := tip - direction * 10.0
      draw_colored_polygon(PackedVector2Array([tip, tail + side, tail - side]), Color("c5ebff"))

func _outline(kind: String, at: Vector2, facing: String) -> Rect2:
  var cell := SimulationGrid.CELL
  var size := Vector2.ONE * cell * (0.86 if kind == "rail" else 0.94)
  if kind == "edge_wall":
    var normal: Vector2 = SimulationGrid.VECTORS[CATALOG.DIRECTIONS.find(facing)]
    at += normal * cell * 0.5
    size = normal.abs() * cell * 0.1 + normal.orthogonal().abs() * cell * 0.98
  return Rect2(at - size * 0.5, size)
