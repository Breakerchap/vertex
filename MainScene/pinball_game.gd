extends Control

signal exit_playtest_requested

const TABLE = preload("res://MainScene/pinball_physics.gd")
const PARSER = preload("res://Levels/level_parser.gd")
const UI = preload("res://MainScene/workspace_theme.gd")
const MEDALS = preload("res://MainScene/medal_display.gd")
const BOARD = preload("res://MainScene/pinball_board.gd")

var level_override: Dictionary = {}
var visual_level_path := ""
var editor_playtest := false
var level: Dictionary
var table := TABLE.new()
var board_origin := Vector2.ZERO
var board_scale := 1.0
var board_texture: TextureRect
var board_viewport: SubViewport
var board_world: Node2D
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
  _make_board()
  _make_ui()
  _refresh_hud()
  resized.connect(_layout)
  _layout()

func _make_board() -> void:
  # A separate canvas keeps the grid coordinates identical to the normal
  # level scene while allowing the board to fit portrait and desktop HUDs.
  board_viewport = SubViewport.new()
  board_viewport.world_2d = World2D.new()
  board_viewport.size = Vector2i(ceili(float(level.width) * SimulationGrid.CELL), ceili(float(level.height) * SimulationGrid.CELL))
  board_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
  add_child(board_viewport)
  board_world = BOARD.new()
  board_world.configure_floor(level, visual_level_path if editor_playtest else Global.selected_level)
  board_viewport.add_child(board_world)
  var camera := Camera2D.new()
  camera.position = Vector2(level.width - 1, level.height - 1) * SimulationGrid.CELL * 0.5
  board_world.add_child(camera)
  camera.make_current()
  board_texture = TextureRect.new()
  board_texture.texture = board_viewport.get_texture()
  board_texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
  board_texture.stretch_mode = TextureRect.STRETCH_SCALE
  board_texture.mouse_filter = Control.MOUSE_FILTER_IGNORE
  add_child(board_texture)
  table.configure(level, board_world)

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
  instructions = UI.label("A / D or arrow keys: flippers\nHold and release Space: emit particle\n\nHit %d different detectors and complete %d different ramps on the same ball to qualify for multiball. Once per starting ball.\n\nClear: %d points. Star: %d points before losing any particle." % [level.multiball.targets, level.multiball.ramps, level.pinball.clear, level.pinball.star])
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
  var dimensions := Vector2(level.width, level.height) * SimulationGrid.CELL
  board_scale = minf(area.size.x / dimensions.x, area.size.y / dimensions.y)
  board_origin = area.position + (area.size - dimensions * board_scale) * 0.5
  board_texture.position = board_origin
  board_texture.size = dimensions * board_scale
  queue_redraw()

func _restart() -> void:
  table.reset()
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
    message = "Hold and release emitter"
  elif table.balls.size() > 1 and message.is_empty():
    message = "MULTIBALL · %d active" % table.balls.size()
  elif message.is_empty():
    message = "Targets %d/%d · Ramps %d/%d%s" % [table.lit_targets.size(), level.multiball.targets, table.lit_ramps.size(), level.multiball.ramps, " · Multiball used" if table.bonus_used else ""]
  status_label.text = message
  launch_button.disabled = not table.staged or table.finished
  launch_button.text = "%d%% · Release" % roundi(charge * 100.0) if charging else ("Hold to emit" if table.staged else "In play")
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
