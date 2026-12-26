extends Control

signal cell_clicked(cell: Vector2i, secondary: bool)

const STATE = preload("res://Vacuum/vacuum_board_state.gd")
const RULES = preload("res://Vacuum/vacuum_reactions.gd")
const PARTICLES = preload("res://Particles/particle_catalog.gd")
const UI = preload("res://MainScene/workspace_theme.gd")
const TILE := preload("res://hex_tile.png")
const DETECTOR := preload("res://hex_detector.png")
const NO_CELL := Vector2i(-1000, -1000)
const ASPECT := 346.0 / 400.0

var board
var targets := {}
var selected := NO_CELL
var selected_id := 0
var hovered := NO_CELL
var editing := false
var preview_particle := ""
var _tile_width := 1.0
var _origin := Vector2.ZERO
var _textures := {}

func _ready() -> void:
  texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
  mouse_exited.connect(func() -> void:
    hovered = NO_CELL
    tooltip_text = ""
    queue_redraw()
  )
  resized.connect(queue_redraw)

func _draw() -> void:
  draw_rect(Rect2(Vector2.ZERO, size), UI.BACKGROUND)
  if board == null: return
  _fit()
  var tile_size := Vector2(_tile_width, _tile_width * ASPECT)
  for x in range(board.width):
    for y in range(board.height):
      var offset_cell := Vector2i(x, y)
      if not board.is_valid_offset(offset_cell): continue
      var cell := STATE.axial(offset_cell)
      var centre := _centre(cell)
      var rect := Rect2(centre - tile_size * 0.5, tile_size)
      var blocked: bool = board.walls.has(offset_cell)
      var detector: bool = board.detectors.has(offset_cell)
      var tint := Color.WHITE if detector else Color("b0bccd")
      if blocked: tint = Color("516074")
      elif detector and board.detectors[offset_cell].is_empty(): tint = UI.ACCENT
      draw_texture_rect(DETECTOR if detector else TILE, rect, false, tint)
      if blocked:
        var cross := _tile_width * 0.12
        draw_line(centre + Vector2(-cross, -cross), centre + Vector2(cross, cross), UI.MUTED, 1.5, true)
        draw_line(centre + Vector2(cross, -cross), centre + Vector2(-cross, cross), UI.MUTED, 1.5, true)
      if targets.has(cell):
        draw_colored_polygon(_hex(centre, 0.92), Color(UI.ACCENT, 0.27))
        var radius := maxf(_tile_width * 0.042, 2.0)
        draw_circle(centre + Vector2(0, tile_size.y * 0.24), radius, UI.ACCENT, true, -1.0, true)
        if targets[cell] == 2: draw_circle(centre + Vector2(radius * 3, tile_size.y * 0.24), radius, UI.ACCENT, true, -1.0, true)
      if cell == selected or (cell == hovered and (editing or not blocked)):
        var outline := _hex(centre, 0.92)
        outline.append(outline[0])
        draw_polyline(outline, UI.ACCENT if cell == selected else UI.MUTED, 1.8, true)
      var ids: Array = board.occupants(cell)
      if not ids.is_empty():
        var id: int = selected_id if selected_id in ids else ids[0]
        var entry: Dictionary = board.particles[id]
        _draw_particle(entry.kind, centre, _tile_width * (0.42 if detector else 0.55))
        if ids.size() > 1: _badge(str(ids.size()), centre + tile_size * Vector2(0.25, -0.24), UI.ACCENT)
        if not editing and RULES.unstable(entry.kind):
          _badge(str(maxi(0, STATE.LIFETIME - board.turn + int(entry.born))), centre + tile_size * Vector2(-0.25, -0.24), UI.GOLD)
      var show_preview := editing and cell == hovered and not preview_particle.is_empty()
      if show_preview and ids.is_empty():
        _draw_particle(preview_particle, centre, _tile_width * (0.42 if detector else 0.55), Color(1, 1, 1, 0.55))
      if detector:
        _draw_detector(board.detectors[offset_cell], centre, not ids.is_empty() or show_preview)

func _draw_detector(required: Array, centre: Vector2, occupied: bool) -> void:
  for mark in detector_marks(required, centre, occupied):
    var extent: float = mark.extent
    var at: Vector2 = mark.at
    if PARTICLES.TYPES.has(mark.kind):
      _draw_particle(mark.kind, at, extent)
    else:
      var caption: String = mark.kind
      if caption == "any": caption = "?"
      elif caption in PARTICLES.QUARK_FAMILIES: caption = caption.left(1).to_upper()
      draw_circle(at, extent * 0.50, UI.SURFACE, true, -1.0, true)
      _draw_centred_text(caption, at, maxi(8, roundi(extent * 0.65)), UI.ACCENT)
    if mark.count > 1:
      var detail := str(mark.count)
      var badge_at := at + Vector2(extent * 0.40, extent * 0.38)
      var font_size := maxi(7, roundi(extent * 0.48))
      draw_circle(badge_at, font_size * (0.58 if detail.length() == 1 else 0.8), UI.BACKGROUND, true, -1.0, true)
      _draw_centred_text(detail, badge_at, font_size, UI.TEXT)

func detector_marks(required: Array, centre: Vector2, occupied: bool) -> Array[Dictionary]:
  var counts := {}
  for kind in required: counts[kind] = int(counts.get(kind, 0)) + 1
  var kinds := counts.keys()
  var limit := 3 if _tile_width >= 42.0 else 2
  var markers: Array = kinds.slice(0, limit)
  if kinds.is_empty(): markers = ["✓"]
  elif kinds.size() > limit: markers[-1] = "+%d" % (kinds.size() - limit + 1)
  var extent := _tile_width * (0.45 if markers.size() == 1 else 0.20)
  if occupied: extent = _tile_width * (0.18 if markers.size() <= 2 else 0.16)
  var row := centre + Vector2(0.0, _tile_width * 0.25 if occupied else 0.0)
  var marks: Array[Dictionary] = []
  for i in range(markers.size()):
    marks.append({"kind": markers[i], "count": counts.get(markers[i], 1), "extent": extent,
      "at": row + Vector2((i - (markers.size() - 1) * 0.5) * extent * 1.28, 0.0)})
  return marks

func _draw_particle(kind: String, at: Vector2, extent: float, tint := Color.WHITE) -> void:
  var texture := particle_texture(kind)
  if texture == null: return
  var sprite_size := texture.get_size() * (extent / float(maxi(texture.get_width(), texture.get_height())))
  draw_texture_rect(texture, Rect2(at - sprite_size * 0.5, sprite_size), false, tint)

func particle_texture(kind: String) -> Texture2D:
  if not _textures.has(kind):
    var texture := PARTICLES.texture_for(kind)
    if texture != null:
      var pixels := texture.get_image()
      if pixels != null and not pixels.is_empty():
        var art := pixels.get_used_rect()
        if art.has_area() and art != Rect2i(Vector2i.ZERO, pixels.get_size()):
          var cropped := AtlasTexture.new()
          cropped.atlas = texture
          cropped.region = Rect2(art)
          cropped.filter_clip = true
          texture = cropped
    _textures[kind] = texture
  return _textures[kind]

func _draw_centred_text(value: String, at: Vector2, font_size: int, colour: Color) -> void:
  var font := ThemeDB.fallback_font
  var width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
  var baseline := (font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5
  draw_string(font, at + Vector2(-width * 0.5, baseline), value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, colour)

func _badge(value: String, at: Vector2, colour: Color) -> void:
  if _tile_width < 19.0: return
  var font := ThemeDB.fallback_font
  var font_size := clampi(roundi(_tile_width * 0.20), 9, 16)
  var width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
  draw_rect(Rect2(at - Vector2(width * 0.5 + 3.0, font_size * 0.55), Vector2(width + 6.0, font_size + 1.0)), UI.BACKGROUND)
  draw_string(font, at + Vector2(-width * 0.5, font_size * 0.33), value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, colour)

func _fit() -> void:
  var columns: float = 0.75 * (board.width - 1) + 1.0
  var rows: float = (board.height + (0.5 if board.width > 1 else 0.0)) * ASPECT
  _tile_width = maxf(1.0, minf(104.0, minf((size.x - 16.0) / columns, (size.y - 16.0) / rows)))
  var inset := (size - _tile_width * Vector2(columns, rows)) * 0.5
  _origin = Vector2(inset.x, size.y - inset.y) + Vector2(0.5, -0.5 * ASPECT) * _tile_width

func _centre(cell: Vector2i) -> Vector2:
  return _origin + _tile_width * Vector2(0.75 * cell.x, -ASPECT * (cell.y + 0.5 * cell.x))

func _hex(centre: Vector2, scale: float) -> PackedVector2Array:
  var width := _tile_width * scale
  var half_height := width * ASPECT * 0.5
  return PackedVector2Array([centre + Vector2(-width * 0.5, 0), centre + Vector2(-width * 0.25, -half_height),
    centre + Vector2(width * 0.25, -half_height), centre + Vector2(width * 0.5, 0),
    centre + Vector2(width * 0.25, half_height), centre + Vector2(-width * 0.25, half_height)])

func _cell_at(position: Vector2) -> Vector2i:
  if board == null: return NO_CELL
  _fit()
  var column := roundi((position.x - _origin.x) / (0.75 * _tile_width))
  for x in range(maxi(0, column - 1), mini(board.width, column + 2)):
    var row := roundi((_origin.y - position.y) / (ASPECT * _tile_width) - (x % 2) * 0.5)
    if row < 0 or row >= board.height: continue
    if not board.is_valid_offset(Vector2i(x, row)): continue
    var cell := STATE.axial(Vector2i(x, row))
    if Geometry2D.is_point_in_polygon(position, _hex(_centre(cell), 1.0)): return cell
  return NO_CELL

func _gui_input(event: InputEvent) -> void:
  if event is InputEventMouseMotion:
    var cell := _cell_at(event.position)
    if cell != hovered:
      hovered = cell
      tooltip_text = describe(cell)
      queue_redraw()
  elif event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
    var cell := _cell_at(event.position)
    if cell != NO_CELL: cell_clicked.emit(cell, event.button_index == MOUSE_BUTTON_RIGHT)
    accept_event()

func describe(cell: Vector2i) -> String:
  if board == null or cell == NO_CELL: return ""
  var coord := STATE.offset(cell)
  var lines := PackedStringArray()
  for id in board.occupants(cell):
    lines.append(PARTICLES.label(board.particles[id].kind))
  if board.detectors.has(coord):
    var remaining: Array = board.detectors[coord]
    var requirements := PackedStringArray()
    for kind in remaining: requirements.append("Any particle" if kind == "any" else PARTICLES.label(kind))
    lines.append("Detector complete" if requirements.is_empty() else "Detector needs %s" % ", ".join(requirements))
  if board.walls.has(coord): lines.append("Wall")
  return "  ·  ".join(lines)
