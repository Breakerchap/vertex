extends Control

signal exit_playtest_requested

const TABLE = preload("res://MainScene/pinball_physics.gd")
const PARSER = preload("res://Levels/level_parser.gd")
const UI = preload("res://MainScene/workspace_theme.gd")
const MEDALS = preload("res://MainScene/medal_display.gd")
const Z_BOSON = preload("res://Z_boson.png")
const TILE = preload("res://tile.png")

var level_override: Dictionary = {}
var editor_playtest := false
var level: Dictionary
var table := TABLE.new()
var board_origin := Vector2.ZERO
var board_scale := 1.0
var header: HBoxContainer
var info: VBoxContainer
var controls: HBoxContainer
var score_label: Label
var balls_label: Label
var status_label: Label
var instructions: Label
var medal_icons := {}
var medal_labels := {}
var left_button: Button
var right_button: Button
var launch_button: Button
var mouse_left := false
var mouse_right := false
var mouse_launch := false
var touch_actions := {}
var charging := false
var charge := 0.0
var saved_medals: Array[String] = []
var saved_clear := false

func _ready() -> void:
  level = level_override.duplicate(true) if not level_override.is_empty() else PARSER.parse(FileAccess.get_file_as_string(Global.selected_level))
  if level.has("error") or not level.has("pinball"):
    push_error("Invalid pinball level")
    _back()
    return
  theme = UI.theme()
  mouse_filter = Control.MOUSE_FILTER_IGNORE
  _make_ui()
  _restart()
  resized.connect(_layout)
  _layout()

func _make_ui() -> void:
  header = HBoxContainer.new()
  add_child(header)
  var back := UI.button(header, "Back", _back)
  back.focus_mode = Control.FOCUS_NONE
  var heading := UI.label(str(level.title) if not str(level.title).is_empty() else "Z Pinball")
  UI.heading(heading, 21)
  heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
  header.add_child(heading)
  var restart := UI.button(header, "Restart", _restart)
  restart.focus_mode = Control.FOCUS_NONE

  info = VBoxContainer.new()
  info.add_theme_constant_override("separation", 4)
  add_child(info)
  var stats := HBoxContainer.new()
  info.add_child(stats)
  score_label = UI.label("")
  UI.heading(score_label, 20)
  score_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  stats.add_child(score_label)
  balls_label = UI.label("")
  UI.muted(balls_label, 14)
  stats.add_child(balls_label)

  var medals := HBoxContainer.new()
  info.add_child(medals)
  for kind in ["throughput", "cost", "star"]:
    var icon := MEDALS.icon(kind, 23, false)
    medals.add_child(icon)
    medal_icons[kind] = icon
    var label := UI.label(str(level.pinball[kind]))
    UI.muted(label, 13)
    label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    medals.add_child(label)
    medal_labels[kind] = label
    icon.tooltip_text = "%s points%s" % [level.pinball[kind], " without draining any ball" if kind == "star" else ""]

  status_label = UI.label("")
  status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  UI.muted(status_label, 14)
  info.add_child(status_label)
  instructions = UI.label("A / D or arrow keys: flippers\nHold Space: charge launcher\nRelease Space: launch\n\nLight all three targets for multiball. Shoot either ramp for bonus points; alternate ramps for combos.\n\nClear: %d points. Star: %d points before losing any ball." % [level.pinball.clear, level.pinball.star])
  instructions.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  UI.muted(instructions, 14)
  info.add_child(instructions)

  controls = HBoxContainer.new()
  add_child(controls)
  left_button = _hold_button("Left · A")
  launch_button = _hold_button("Hold to launch")
  launch_button.theme_type_variation = "PrimaryButton"
  right_button = _hold_button("Right · D")
  left_button.button_down.connect(func() -> void: mouse_left = true)
  left_button.button_up.connect(func() -> void: mouse_left = false)
  right_button.button_down.connect(func() -> void: mouse_right = true)
  right_button.button_up.connect(func() -> void: mouse_right = false)
  launch_button.button_down.connect(func() -> void: mouse_launch = true)
  launch_button.button_up.connect(func() -> void: mouse_launch = false)

func _hold_button(caption: String) -> Button:
  var button := Button.new()
  button.text = caption
  button.focus_mode = Control.FOCUS_NONE
  button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  button.custom_minimum_size.y = 46.0
  controls.add_child(button)
  return button

func _layout() -> void:
  if not is_instance_valid(header): return
  var wide := size.x >= 800.0
  var available_width := maxf(1.0, size.x - 24.0)
  header.position = Vector2(12, 8)
  header.size = Vector2(available_width, 38)
  controls.position = Vector2(12, size.y - 58)
  controls.size = Vector2(available_width, 48)
  instructions.visible = wide
  var area: Rect2
  if wide:
    var info_width := 280.0
    info.position = Vector2(size.x - info_width - 16.0, 60)
    info.size = Vector2(info_width, 1)
    area = Rect2(12, 54, size.x - info_width - 38, maxf(1.0, size.y - 122))
  else:
    info.position = Vector2(12, 53)
    info.size = Vector2(available_width, 1)
    area = Rect2(12, 140, available_width, maxf(1.0, size.y - 207))
  board_scale = minf(area.size.x / TABLE.WIDTH, area.size.y / TABLE.HEIGHT)
  board_origin = area.position + (area.size - Vector2(TABLE.WIDTH, TABLE.HEIGHT) * board_scale) * 0.5
  queue_redraw()

func _restart() -> void:
  table.reset(level.pinball)
  charging = false
  charge = 0.0
  mouse_left = false
  mouse_right = false
  mouse_launch = false
  touch_actions.clear()
  saved_medals.clear()
  saved_clear = false
  _refresh_hud()
  queue_redraw()

func _back() -> void:
  if editor_playtest:
    set_physics_process(false)
    exit_playtest_requested.emit()
  else:
    get_tree().call_deferred("change_scene_to_file", "res://MainScene/level_select.tscn")

# Handle touch indices directly rather than relying on mouse emulation:
# both flippers can be held simultaneously on a phone.
func _input(event: InputEvent) -> void:
  if not is_visible_in_tree() or not is_instance_valid(left_button): return
  if event is InputEventScreenTouch:
    if event.pressed:
      var action := ""
      if left_button.get_global_rect().has_point(event.position): action = "left"
      elif right_button.get_global_rect().has_point(event.position): action = "right"
      elif launch_button.get_global_rect().has_point(event.position): action = "launch"
      if not action.is_empty():
        touch_actions[event.index] = action
        get_viewport().set_input_as_handled()
    elif touch_actions.has(event.index):
      touch_actions.erase(event.index)
      get_viewport().set_input_as_handled()
  elif event is InputEventKey and event.pressed and not event.echo:
    if event.keycode == KEY_ESCAPE:
      _back()
      get_viewport().set_input_as_handled()
    elif event.keycode == KEY_R:
      _restart()
      get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
  if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
    mouse_left = false
    mouse_right = false
    mouse_launch = false
    touch_actions.clear()
    charging = false
    charge = 0.0

func _physics_process(delta: float) -> void:
  if not is_instance_valid(score_label): return
  var actions: Array = touch_actions.values()
  var left := mouse_left or "left" in actions or Input.is_physical_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT)
  var right := mouse_right or "right" in actions or Input.is_physical_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)
  var launch := mouse_launch or "launch" in actions or Input.is_physical_key_pressed(KEY_SPACE)
  if table.staged and not table.finished:
    if launch:
      charging = true
      charge = minf(1.0, charge + delta / 0.9)
    elif charging:
      table.launch(charge)
      charging = false
      charge = 0.0
  else:
    charging = false
    charge = 0.0
  table.advance(delta, left, right)
  _refresh_hud()
  queue_redraw()

func _refresh_hud() -> void:
  score_label.text = "%06d" % table.score
  balls_label.text = "Balls %d · Lost %d" % [table.remaining, table.lost]
  var message: String = table.last_event if table.elapsed < table.event_until else ""
  if table.finished:
    message = "Game over · %s" % ("Cleared!" if table.score >= int(level.pinball.clear) else "Try again")
  elif table.staged and not charging:
    message = "Hold and release launcher"
  elif table.balls.size() > 1 and message.is_empty():
    message = "MULTIBALL · %d active" % table.balls.size()
  elif message.is_empty():
    message = "Targets %d / 3 · Clear %d" % [table._target_count(), level.pinball.clear]
  status_label.text = message
  launch_button.disabled = not table.staged or table.finished
  launch_button.text = "%d%% · Release" % roundi(charge * 100.0) if charging else ("Hold to launch" if table.staged else "In play")
  for kind in medal_icons:
    var icon: TextureRect = medal_icons[kind]
    icon.modulate.a = 1.0 if kind in table.earned else 0.32
    medal_labels[kind].add_theme_color_override("font_color", UI.ACCENT if kind in table.earned else (UI.ERROR if kind == "star" and table.lost > 0 else UI.MUTED))
  if not editor_playtest and table.score >= int(level.pinball.clear) and (not saved_clear or saved_medals != table.earned):
    Global.record_level_progress(Global.selected_level, table.earned)
    saved_medals.assign(table.earned)
    saved_clear = true

func _draw() -> void:
  draw_rect(Rect2(Vector2.ZERO, size), UI.BACKGROUND)
  if not is_instance_valid(score_label): return
  draw_set_transform(board_origin, 0.0, Vector2.ONE * board_scale)
  draw_rect(Rect2(0, 0, TABLE.WIDTH, TABLE.HEIGHT), Color("1d2c40"))
  # Vertex's existing tile art, muted behind the mechanisms.
  for x in range(8):
    for y in range(12):
      var tile_size := Vector2(TABLE.WIDTH / 8.0, TABLE.HEIGHT / 12.0)
      draw_texture_rect(TILE, Rect2(Vector2(x, y) * tile_size, tile_size), false, Color(0.38, 0.47, 0.58, 0.32))
  draw_rect(Rect2(0, 0, TABLE.WIDTH, TABLE.HEIGHT), UI.LINE, false, 2.0)
  draw_rect(Rect2(545, 225, 47, 645), Color("23384b"))
  _table_text(Vector2(310, 102), "Z  /  P I N B A L L", 20, UI.MUTED)
  _table_text(Vector2(310, 875), "DRAIN", 17, UI.ERROR)
  for rail in TABLE.RAILS:
    _rail(rail, UI.LINE.lightened(0.28), 8.0)
  for i in range(TABLE.SLINGS.size()):
    var sling: Array = TABLE.SLINGS[i]
    draw_colored_polygon(PackedVector2Array(sling.slice(0, 3)), Color("274a4b") if not table.flashing("sling%d" % i) else Color("79e1c0"))
    _rail(sling, UI.ACCENT, 9.0)
  for i in range(TABLE.BUMPERS.size()):
    var at: Vector2 = TABLE.BUMPERS[i]
    var tint := UI.ACCENT if table.flashing("bumper%d" % i) else Color("517b95")
    draw_circle(at, TABLE.BUMPER_RADIUS + 5.0, Color("111b29"))
    draw_circle(at, TABLE.BUMPER_RADIUS, tint)
    draw_circle(at, TABLE.BUMPER_RADIUS - 7.0, Color("203447"))
    draw_arc(at, TABLE.BUMPER_RADIUS - 10.0, 0, TAU, 48, tint, 2.0, true)
    _table_text(at + Vector2(0, 5), "150", 17, UI.TEXT)
  for i in range(TABLE.TARGETS.size()):
    var at: Vector2 = TABLE.TARGETS[i]
    var tint := UI.GOLD if table.lit_targets[i] else Color("63798e")
    draw_circle(at, TABLE.TARGET_RADIUS + 3.0, tint)
    draw_circle(at, TABLE.TARGET_RADIUS - 3.0, UI.SURFACE)
    _table_text(at + Vector2(0, 5), str(i + 1), 17, tint)
  # Draw ground-level balls below the elevated, translucent ramps.
  for ball in table.balls:
    if int(ball.ramp) < 0: _draw_ball(ball.pos)
  for i in range(TABLE.RAMPS.size()):
    var ramp: Array = TABLE.RAMPS[i]
    var tint := UI.ACCENT if i == 0 else Color("80b5f3")
    var track := PackedVector2Array(ramp)
    draw_polyline(track, Color(0.04, 0.08, 0.13, 0.68), 38.0, true)
    draw_polyline(track, Color(tint, 0.32), 29.0, true)
    draw_polyline(track, Color(tint, 0.72), 2.5, true)
    var entry: Vector2 = ramp[0]
    draw_arc(entry, TABLE.RAMP_ENTRY_RADIUS, 0, TAU, 36, tint, 3.0, true)
    _table_text(entry + Vector2(0, 40), "RAMP %d" % (i + 1), 14, tint)
    var outlet: Vector2 = ramp.back()
    draw_circle(outlet, 9.0, tint)
  for ball in table.balls:
    if int(ball.ramp) >= 0: _draw_ball(ball.pos)
  _flipper(TABLE.LEFT_PIVOT, table.flipper_end(true))
  _flipper(TABLE.RIGHT_PIVOT, table.flipper_end(false))
  if table.staged and not table.finished:
    _draw_ball(TABLE.SHOOTER)
    var rod := Rect2(TABLE.SHOOTER + Vector2(-7, 18), Vector2(14, 36))
    draw_rect(rod, UI.LINE)
    draw_rect(Rect2(rod.position.x, rod.end.y - 36.0 * charge, rod.size.x, 36.0 * charge), UI.GOLD)
  for i in range(table.lit_targets.size()):
    draw_circle(Vector2(277 + i * 33, 553), 9.0, UI.GOLD if table.lit_targets[i] else UI.LINE)
  _table_text(Vector2(310, 580), "MULTIBALL", 17, UI.GOLD if table.balls.size() > 1 else UI.MUTED)
  if table.finished:
    draw_rect(Rect2(80, 354, 460, 144), Color(0.06, 0.09, 0.13, 0.94))
    _table_text(Vector2(310, 412), "GAME OVER", 36, UI.TEXT)
    _table_text(Vector2(310, 456), "%d POINTS" % table.score, 24, UI.ACCENT)
  draw_set_transform(Vector2.ZERO)

func _rail(points: Array, colour: Color, width: float) -> void:
  for i in range(points.size() - 1):
    draw_line(points[i], points[i + 1], colour, width, true)
    draw_circle(points[i], width * 0.5, colour)
  draw_circle(points.back(), width * 0.5, colour)

func _flipper(pivot: Vector2, tip: Vector2) -> void:
  draw_line(pivot, tip, Color("0c1824"), TABLE.FLIPPER_RADIUS * 2.0 + 5.0, true)
  draw_circle(pivot, TABLE.FLIPPER_RADIUS + 2.5, Color("0c1824"))
  draw_circle(tip, TABLE.FLIPPER_RADIUS + 2.5, Color("0c1824"))
  draw_line(pivot, tip, UI.ACCENT, TABLE.FLIPPER_RADIUS * 2.0, true)
  draw_circle(pivot, TABLE.FLIPPER_RADIUS, UI.ACCENT)
  draw_circle(tip, TABLE.FLIPPER_RADIUS, UI.ACCENT)
  draw_circle(pivot, 5.0, UI.SURFACE)

func _draw_ball(at: Vector2) -> void:
  var diameter := TABLE.RADIUS * 2.0
  draw_circle(at, TABLE.RADIUS + 3.0, Color(0.5, 0.78, 1.0, 0.25))
  draw_circle(at, TABLE.RADIUS, Color("d6e9fa"))
  draw_texture_rect(Z_BOSON, Rect2(at - Vector2.ONE * TABLE.RADIUS, Vector2.ONE * diameter), false)

func _table_text(at: Vector2, value: String, font_size: int, colour: Color) -> void:
  var font := ThemeDB.fallback_font
  var width := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
  draw_string(font, at - Vector2(width * 0.5, 0), value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, colour)
