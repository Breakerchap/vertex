extends "res://Particles/particle_simulation.gd"

const PARSER = preload("res://Levels/level_parser.gd")
const UI = preload("res://MainScene/workspace_theme.gd")
const ENTRY = preload("res://Buildings/Emitter/particle_emission.gd")
const BOARD_FLOOR = preload("res://MainScene/board_floor.gd")
const FORECAST = preload("res://MainScene/simulation_forecast.gd")
const PREVIEW = preload("res://Buildings/particle_preview.gd")
const OVERLAY = preload("res://MainScene/placement_overlay.gd")
const PALETTE = preload("res://MainScene/building_palette.gd")
const PARTICLE_PICKER = preload("res://MainScene/particle_picker.gd")
const OUTPUT_METER = preload("res://MainScene/output_meter.gd")
const MEDALS = preload("res://MainScene/medal_display.gd")
const STAR_MARKER = preload("res://filled_star.png")
const CATALOG = preload("res://Buildings/building_catalog.gd")
const BUILDING = preload("res://Buildings/building.gd")
const SOLUTION_DIALOG = preload("res://MainScene/solution_dialog.gd")
const CELL := BUILDING.GRID_SIZE
const STAR_RADIUS := CELL * 0.16
const SIDEBAR_WIDTH := 288.0
const POINTER_SLOP := 8.0
const ZOOM_STEP := 1.2
const SPEED_RAMP_START := 12.0
const SPEED_RAMP_END := 24.0
const FORECAST_REFRESH_STEPS := 16.0

signal editor_cell_clicked(cell: Vector2i, button: int, target: Node, facing: String, touch: bool)
signal editor_cell_dragged(from_cell: Vector2i, to_cell: Vector2i)
signal editor_area_selected(area: Rect2i)
signal editor_multi_area_selected(area: Rect2i, toggle: bool)
signal exit_playtest_requested
signal physics_playtest_requested
var drag_cell := Vector2i(-1, -1)
var drag_start := Vector2.ZERO
var area_selection_enabled := false
var multi_area_selecting := false
var multi_area_toggle := false
var editor_selected_keys: Array[Vector3i] = []
var area_origin := Vector2i(-1, -1)
var camera_pan := Vector2.ZERO
var camera_scale := 1.0
var fitted_zoom := 1.0
var pan_button := MOUSE_BUTTON_NONE
var pan_start := Vector2.ZERO
var mouse_panning := false
var touches: Dictionary[int, Vector2] = {}
var touch_start := Vector2.ZERO
var touch_gesture := false
var board_uses_touch := false

var editor_preview := false
var editor_playtest := false
var level_override: Dictionary = {}
var visual_level_path := ""
var board_floor: BOARD_FLOOR
var external_palette: PanelContainer
var editor_tool_panel: Control
var diagnostic_overlay
var _rail_preview_arrows := {}
var _last_rail_arrows := {}
var undo_history: Array[Dictionary] = []
var redo_history: Array[Dictionary] = []
var editor_bottom_inset := 190.0
var editor_sidebar_width := 256.0
var hud_panel: PanelContainer
var level_heading: VBoxContainer
var game_sidebar: VBoxContainer
var goal_panel: PanelContainer
var goal_scroll: ScrollContainer
var goal_content: VBoxContainer
var sidebar_toggle: Button
var compact_layout := false
var sidebar_open := false
var hud_actions: HFlowContainer
var hud_options: HBoxContainer
var hud_menu: Button
var results_text: RichTextLabel
var results_medals: HBoxContainer
var results_button: Button
var level: Dictionary = {}
var buildings: Array[Node] = []
var inventory: Dictionary = {}
var selected_kind: String = ""
var selected_building: Node = null
var cost: int = 0
var simulating: bool = false
var total_counts: Dictionary = {}
var clear_progress: Label
var finite_progress: Label
var completion_ticks := -1.0
var elapsed: float = 0.0
var automatic_speed := true
var next_forecast_at := 0.0
var forecast: FORECAST
var forecast_counts: Dictionary = {}
var forecast_grid_ticks := 0.0
var forecast_verified := false
var earned_medals: Array[String] = []
var medal_icons := {}
var star_hits := {}
var star_labels: Array[Label] = []
var star_hits_changed := false
var completed: bool = false
var output_rows: Array[Dictionary] = []
var cost_rows: Array[Dictionary] = []
var rotate_button: Button
var rotate_left_button: Button
var remove_button: Button
var configure_button: Button
var particle_dialog: AcceptDialog
var particle_config: VBoxContainer
var particle_config_picker: PARTICLE_PICKER
var particle_config_error: Label
var particle_config_delay_row: HBoxContainer
var particle_config_delay: LineEdit
var configuring_building: Node
var restart_button: Button
var palette: PanelContainer
var results: AcceptDialog
var solutions: SOLUTION_DIALOG
var stop_button: Button

func _ready() -> void:
  running = false
  set_process(false)
  RenderingServer.set_default_clear_color(UI.BACKGROUND)
  $SimulationControls/Panel.theme = UI.theme()
  _add_camera_controls()
  board_floor = BOARD_FLOOR.new()
  board_floor.name = "BoardFloor"
  board_floor.show_behind_parent = true
  add_child(board_floor)
  if editor_preview:
    _add_diagnostic_overlay()
    get_viewport().size_changed.connect(_fit_camera)
    return
  if Global.selected_level.is_empty() and level_override.is_empty():
    get_tree().call_deferred("change_scene_to_file", "res://MainScene/level_select.tscn")
    return
  level = level_override.duplicate(true) if not level_override.is_empty() else PARSER.parse(FileAccess.get_file_as_string(Global.selected_level))
  if level.has("error"):
    push_error("Cannot load level: " + str(level.error))
    get_tree().call_deferred("change_scene_to_file", "res://MainScene/level_select.tscn")
    return
  if level.has("pinball"):
    get_tree().call_deferred("change_scene_to_file", "res://MainScene/pinball_game.tscn")
    return
  particle_detected.connect(_on_particle_detected)
  simulation_stepped.connect(_on_simulation_stepped)
  _create_hud()
  _add_diagnostic_overlay()
  _load_initial_board()
  get_viewport().size_changed.connect(_fit_camera)
  _fit_camera()

func _add_diagnostic_overlay() -> void:
  var overlay := Node2D.new()
  overlay.set_script(OVERLAY)
  overlay.z_index = 100
  add_child(overlay)
  diagnostic_overlay = overlay
  particle_event.connect(_on_particle_event)

func _exit_tree() -> void:
  _cancel_forecast()

func _draw() -> void:
  _refresh_placement_overlay()
  if level.is_empty() or level.has("error"):
    return
  _refresh_rail_sprites()
  if editor_preview and level.has("pinball"): _draw_physics_preview()
  for area in level.get("no_build_areas", []):
    var rect := _area_rect(area)
    draw_rect(rect, Color("e39662", 0.24))
    draw_rect(rect.grow(-1.0), Color("e39662", 0.85), false, 2.0)
  for cell in level.stars:
    var at := _cell_position(cell)
    var tint := Color.WHITE if not star_hits.has(cell) else Color(1, 1, 1, 0.3)
    draw_texture_rect(STAR_MARKER, Rect2(at - Vector2.ONE * STAR_RADIUS, Vector2.ONE * STAR_RADIUS * 2.0), false, tint)

# Physics pieces are visible in the normal source editor preview.
func _draw_physics_preview() -> void:
  var reflector_texture: Texture2D = preload("res://Buildings/Reflector/reflector.png")
  var pusher_texture: Texture2D = preload("res://Buildings/GridDevices/pusher_up.png")
  var rail_textures := [preload("res://rail_single.png"), preload("res://rail_end.png"), preload("res://rail_bend.png"), preload("res://rail_straight.png")]
  for entry in level.physics_pieces:
    var at := _cell_position(Vector2i(entry.x, entry.y))
    if entry.physics_kind == "flipper":
      var heading: Vector2 = SimulationGrid.VECTORS[CATALOG.DIRECTIONS.find(entry.facing)]
      var angle := heading.angle() + (0.27 if entry.control == "left" else -0.27)
      draw_set_transform(at, angle)
      var dimensions := Vector2(float(entry.length) * CELL, reflector_texture.get_height() * 0.4)
      draw_texture_rect(reflector_texture, Rect2(Vector2(0, -dimensions.y * 0.5 - 14.6), dimensions), false)
      draw_set_transform(Vector2.ZERO)
    else:
      draw_texture_rect(pusher_texture, Rect2(at - Vector2.ONE * CELL * 0.5, Vector2.ONE * CELL), false)
  for ramp in level.physics_ramps:
    var cells: Array[Vector2i] = []
    for i in range(ramp.path.size()):
      var here: Vector2i = ramp.path[i]
      if i == 0: cells.append(here)
      else:
        var previous: Vector2i = ramp.path[i - 1]
        var delta := here - previous
        var direction := Vector2i(signi(delta.x), signi(delta.y))
        for step in range(1, absi(delta.x) + absi(delta.y) + 1):
          cells.append(previous + direction * step)
    for i in range(cells.size()):
      var mask := 0
      for neighbor in [i - 1, i + 1]:
        if neighbor < 0 or neighbor >= cells.size(): continue
        var offset: Vector2i = cells[neighbor] - cells[i]
        mask |= int({Vector2i.RIGHT: 1, Vector2i.UP: 2, Vector2i.LEFT: 4, Vector2i.DOWN: 8}.get(offset, 0))
      for part in RAILS.sprite_parts(mask):
        draw_set_transform(_cell_position(cells[i]), part.y * PI / 2.0)
        draw_texture_rect(rail_textures[part.x], Rect2(-Vector2.ONE * CELL * 0.5, Vector2.ONE * CELL), false, Color(0.86, 0.96, 1.0, 0.82))
    draw_set_transform(Vector2.ZERO)

func get_playback_speed() -> float:
  if editor_preview or not automatic_speed or not simulating:
    return super.get_playback_speed()
  return lerpf(1.0, 2.0, smoothstep(SPEED_RAMP_START, SPEED_RAMP_END, elapsed))

func set_playback_speed(speed: float) -> void:
  automatic_speed = false
  super.set_playback_speed(speed)

func _fit_camera() -> void:
  if level.is_empty() or level.has("error"): return
  var available := _board_view()
  var board_size := Vector2(level.width, level.height) * CELL
  fitted_zoom = minf(1.0, minf(maxf(1.0, available.size.x - 36.0) / board_size.x,
    maxf(1.0, available.size.y - 24.0) / board_size.y))
  _update_board_camera(available)

func _board_view() -> Rect2:
  var view := get_viewport_rect().size
  var toolbar: Control = $SimulationControls/Panel
  var top_inset := toolbar.get_rect().end.y
  if not editor_preview and level_heading.visible:
    top_inset = maxf(top_inset, level_heading.get_rect().end.y)
  var bottom_inset := editor_bottom_inset if editor_preview else view.y - hud_panel.get_rect().position.y
  var right_inset := editor_sidebar_width if editor_preview else (0.0 if compact_layout else SIDEBAR_WIDTH + 16.0)
  return Rect2(0, top_inset, maxf(1.0, view.x - right_inset), maxf(1.0, view.y - top_inset - bottom_inset))

func _update_board_camera(available: Rect2) -> void:
  var camera: Camera2D = $Camera2D
  camera_scale = clampf(camera_scale, 0.5, 4.0 / fitted_zoom)
  var zoom_amount := fitted_zoom * camera_scale
  # Keep a strip of the board reachable at either end of a pan.
  var border := (available.size * 0.5 - Vector2(48, 48)).max(Vector2.ZERO)
  var pan_limit := Vector2(level.width, level.height) * CELL * 0.5 + border / zoom_amount
  camera_pan = camera_pan.clamp(-pan_limit, pan_limit)
  camera.position = Vector2(level.width - 1, level.height - 1) * CELL * 0.5 + camera_pan
  camera.zoom = Vector2.ONE * zoom_amount
  camera.offset = (get_viewport_rect().size * 0.5 - available.get_center()) / zoom_amount
  camera.force_update_scroll()
  _refresh_placement_overlay()

func fit_board() -> void:
  camera_pan = Vector2.ZERO
  camera_scale = 1.0
  _fit_camera()

func _zoom_board(factor: float, anchor: Vector2, destination: Vector2) -> void:
  var available := _board_view()
  var old_zoom := fitted_zoom * camera_scale
  camera_scale = clampf(camera_scale * factor, 0.5, 4.0 / fitted_zoom)
  var center := available.get_center()
  camera_pan += (anchor - center) / old_zoom - (destination - center) / (fitted_zoom * camera_scale)
  _update_board_camera(available)

func _pan_board(delta: Vector2) -> void:
  camera_pan -= delta / (fitted_zoom * camera_scale)
  _update_board_camera(_board_view())

func _zoom_from_button(factor: float) -> void:
  if level.is_empty(): return
  var center := _board_view().get_center()
  _zoom_board(factor, center, center)

func _add_camera_controls() -> void:
  var toolbar: PanelContainer = $SimulationControls/Panel
  var controls: HFlowContainer = $SimulationControls/Panel/Margin/Controls
  var margin: MarginContainer = $SimulationControls/Panel/Margin
  margin.add_theme_constant_override("margin_top", 4)
  margin.add_theme_constant_override("margin_bottom", 4)
  controls.add_theme_constant_override("h_separation", 4)
  var group := HBoxContainer.new()
  controls.add_child(group)
  var zoom_out := UI.button(group, "−", _zoom_from_button.bind(1.0 / ZOOM_STEP))
  zoom_out.tooltip_text = "Zoom out"
  zoom_out.custom_minimum_size.x = 34
  var zoom_in := UI.button(group, "+", _zoom_from_button.bind(ZOOM_STEP))
  zoom_in.tooltip_text = "Zoom in"
  zoom_in.custom_minimum_size.x = 34
  var fit := UI.button(controls, "Fit board", fit_board)
  fit.tooltip_text = "Fit the whole board. Pan with a middle or right drag, or drag with one finger. Zoom with the wheel or a pinch."
  var more := Button.new()
  more.name = "More"
  more.text = "More"
  more.toggle_mode = true
  more.tooltip_text = "Show playback speed and zoom controls"
  controls.add_child(more)
  controls.move_child(fit, 3)
  controls.move_child(more, 4)
  var extras := [controls.get_node("Slower"), controls.get_node("Speed"), controls.get_node("Faster"),
    controls.get_node("ResetSpeed"), group]
  var layout := func() -> void:
    var view := get_viewport_rect().size
    var compact := UI.compact_board(view)
    if not compact: more.set_pressed_no_signal(false)
    more.visible = compact
    for control in extras:
      control.visible = not compact or more.button_pressed
    var width := UI.flow_width(controls) + 18.0
    toolbar.size = Vector2(minf(width, view.x - 32.0), toolbar.get_combined_minimum_size().y)
  more.toggled.connect(func(_open: bool) -> void: layout.call())
  get_viewport().size_changed.connect(layout)
  toolbar.minimum_size_changed.connect(layout)
  layout.call()

func _create_hud() -> void:
  var layer := CanvasLayer.new()
  layer.layer = 2
  add_child(layer)
  var panel := PanelContainer.new()
  hud_panel = panel
  panel.theme = UI.theme()
  panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
  panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
  panel.offset_left = 16
  panel.offset_right = -SIDEBAR_WIDTH - 32.0
  panel.offset_top = -16
  panel.offset_bottom = -16
  layer.add_child(panel)
  var margin := UI.margin(10)
  panel.add_child(margin)
  var column := VBoxContainer.new()
  column.add_theme_constant_override("separation", 4)
  margin.add_child(column)
  _add_sidebar(layer)
  _add_level_heading(layer)
  if level.has("clear_count") or level.has("throughput_time"):
    finite_progress = UI.label("")
    finite_progress.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    column.add_child(finite_progress)
    _refresh_finite_progress()
  var actions := HFlowContainer.new()
  hud_actions = actions
  column.add_child(actions)
  sidebar_toggle = UI.button(actions, "Medals & inventory", _toggle_sidebar)
  sidebar_toggle.toggle_mode = true
  sidebar_toggle.hide()
  hud_menu = UI.button(actions, "Menu", _toggle_hud_menu)
  hud_menu.toggle_mode = true
  hud_menu.hide()
  if not editor_playtest and not Global.selected_level.is_empty():
    solutions = SOLUTION_DIALOG.new()
    UI.setup_dialog(solutions, layer, "Solutions")
    solutions.configure(Global.selected_level, level, _snapshot_build)
    solutions.about_to_popup.connect(cancel_board_gesture)
    solutions.load_requested.connect(_load_solution)
    UI.button(actions, "Solutions", solutions.open)
  rotate_left_button = UI.button(actions, "↶  Q", _rotate_selected.bind(-1))
  rotate_left_button.tooltip_text = "Rotate counterclockwise"
  rotate_button = UI.button(actions, "↷  E", _rotate_selected)
  rotate_button.tooltip_text = "Rotate clockwise"
  remove_button = UI.button(actions, "Remove  " + UI.delete_key_label(), _remove_selected)
  configure_button = UI.button(actions, "Configure…", _open_particle_config)
  particle_dialog = AcceptDialog.new()
  particle_dialog.ok_button_text = "Cancel"
  UI.setup_dialog(particle_dialog, layer, "Configure particles")
  particle_dialog.about_to_popup.connect(cancel_board_gesture)
  var config_column := VBoxContainer.new()
  particle_dialog.add_child(config_column)
  var config_scroll := UI.vertical_scroll()
  config_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
  config_column.add_child(config_scroll)
  particle_config = VBoxContainer.new()
  particle_config.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  config_scroll.add_child(particle_config)
  particle_config_delay_row = HBoxContainer.new()
  particle_config.add_child(particle_config_delay_row)
  particle_config_delay_row.add_child(UI.label("Initial delay (ticks)"))
  particle_config_delay = LineEdit.new()
  particle_config_delay.placeholder_text = "0"
  particle_config_delay.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  particle_config_delay.tooltip_text = "Wait before the first shot only; zero fires immediately."
  particle_config_delay_row.add_child(particle_config_delay)
  particle_config_delay_row.hide()
  particle_config_error = UI.label("")
  particle_config_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  particle_config_error.add_theme_color_override("font_color", UI.ERROR)
  config_column.add_child(particle_config_error)
  UI.button(config_column, "Apply", _apply_particle_config).theme_type_variation = "PrimaryButton"
  stop_button = $SimulationControls.enable_build(stop_to_build)
  hud_options = HBoxContainer.new()
  actions.add_child(hud_options)
  restart_button = UI.button(hud_options, "Restart", restart_run)
  UI.button(hud_options, "Reset  X", reset_level)
  UI.button(hud_options, "Back to editor" if editor_playtest else "Levels", _return_to_select)
  results_button = UI.button(actions, "Level cleared", _show_results)
  results_button.theme_type_variation = "PrimaryButton"
  results_button.tooltip_text = "View results and continue to the next level"
  results_button.hide()
  results = AcceptDialog.new()
  UI.setup_dialog(results, layer, "Level complete")
  results.about_to_popup.connect(cancel_board_gesture)
  results.ok_button_text = "Back to build"
  results.confirmed.connect(stop_to_build)
  results.custom_action.connect(_result_action)
  results.add_button("Keep running", true, "continue")
  var next_level_button := results.add_button("Next level", true, "next")
  next_level_button.visible = not editor_playtest and not Global.next_level_path(Global.selected_level).is_empty()
  var summary := VBoxContainer.new()
  results.add_child(summary)
  results_medals = MEDALS.strip([], 38)
  summary.add_child(results_medals)
  results_text = RichTextLabel.new()
  results_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
  summary.add_child(results_text)
  get_viewport().size_changed.connect(_layout_hud)
  panel.minimum_size_changed.connect(_fit_game_dock)
  panel.resized.connect(_update_hud_inset)
  results_button.visibility_changed.connect(_fit_game_dock)
  _layout_hud()

func _layout_hud() -> void:
  var view := get_viewport_rect().size
  var compact := UI.compact_board(view)
  if compact_layout != compact:
    compact_layout = compact
    sidebar_open = false
    hud_menu.set_pressed_no_signal(false)
  sidebar_toggle.visible = compact
  sidebar_toggle.set_pressed_no_signal(sidebar_open)
  hud_menu.visible = compact
  hud_options.visible = not compact or hud_menu.button_pressed
  game_sidebar.visible = not compact or sidebar_open
  _layout_level_heading()
  _update_hud_actions()
  _fit_game_dock()

func _fit_game_dock() -> void:
  var width := get_viewport_rect().size.x
  var dock_width := minf(width - 32.0, UI.flow_width(hud_actions) + 22.0)
  hud_panel.offset_right = 16.0 + dock_width - width if compact_layout else -SIDEBAR_WIDTH - 32.0
  hud_panel.offset_top = -16.0 - hud_panel.get_combined_minimum_size().y
  _update_hud_inset()

func _update_hud_inset() -> void:
  _layout_sidebar()
  _fit_camera()

func _toggle_sidebar() -> void:
  sidebar_open = not sidebar_open
  if sidebar_open: hud_menu.set_pressed_no_signal(false)
  _layout_hud()

func _toggle_hud_menu() -> void:
  if hud_menu.button_pressed: sidebar_open = false
  _layout_hud()

func _add_level_heading(layer: CanvasLayer) -> void:
  var header := VBoxContainer.new()
  level_heading = header
  header.theme = UI.theme()
  header.set_anchors_preset(Control.PRESET_TOP_WIDE)
  header.offset_left = 16
  header.offset_right = -SIDEBAR_WIDTH - 32.0
  header.offset_top = 72
  header.mouse_filter = Control.MOUSE_FILTER_IGNORE
  layer.add_child(header)
  var title := str(level.get("title", ""))
  if title.is_empty(): title = "Playtest" if editor_playtest else Global.selected_level.get_file().get_basename()
  var heading := UI.label(title)
  UI.heading(heading, 25)
  heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
  header.add_child(heading)
  $SimulationControls/Panel.resized.connect(_layout_level_heading)
  header.resized.connect(_fit_camera)

func _layout_level_heading() -> void:
  var toolbar: Control = $SimulationControls/Panel
  var toolbar_rect := toolbar.get_rect()
  var view := get_viewport_rect().size
  level_heading.offset_right = -16.0 if compact_layout else -SIDEBAR_WIDTH - 32.0
  level_heading.offset_left = toolbar_rect.end.x + 12.0 if compact_layout else 16.0
  level_heading.visible = not compact_layout or view.x - level_heading.offset_left >= 156.0
  level_heading.offset_top = toolbar_rect.position.y if compact_layout else toolbar_rect.end.y + 8.0
  _fit_camera()

func _add_sidebar(layer: CanvasLayer) -> void:
  var sidebar := VBoxContainer.new()
  game_sidebar = sidebar
  sidebar.name = "Sidebar"
  sidebar.theme = UI.theme()
  sidebar.mouse_filter = Control.MOUSE_FILTER_IGNORE
  layer.add_child(sidebar)
  var panel := PanelContainer.new()
  panel.name = "GoalPanel"
  sidebar.add_child(panel)
  var margin := UI.margin()
  panel.add_child(margin)
  var scroll := UI.vertical_scroll()
  margin.add_child(scroll)
  var rows := VBoxContainer.new()
  rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  scroll.add_child(rows)
  _add_medals(rows)
  palette = PALETTE.new()
  palette.variants = level.get("inventory_variants", {})
  sidebar.add_child(palette)
  palette.kind_selected.connect(_select_inventory)
  palette.kind_dropped.connect(_drop_inventory)
  goal_panel = panel
  goal_scroll = scroll
  goal_content = rows
  rows.minimum_size_changed.connect(_layout_sidebar)
  $SimulationControls/Panel.resized.connect(_layout_sidebar)

func _layout_sidebar() -> void:
  var view := get_viewport_rect().size
  var toolbar_end: Vector2 = $SimulationControls/Panel.get_rect().end
  var top := 16.0 if toolbar_end.x + 8.0 <= view.x - SIDEBAR_WIDTH - 16.0 else toolbar_end.y + 8.0
  var bottom := view.y - 16.0
  if compact_layout:
    bottom = hud_panel.get_rect().position.y - 8.0
    top = maxf(toolbar_end.y + 8.0, bottom - minf(310.0, view.y * 0.55))
  var available := bottom - top
  var frame_height := goal_panel.get_combined_minimum_size().y - goal_scroll.get_combined_minimum_size().y
  goal_scroll.custom_minimum_size.y = minf(goal_content.get_combined_minimum_size().y, maxf(44.0, available * 0.46 - frame_height))
  palette.height_limit = available - frame_height - goal_scroll.custom_minimum_size.y - game_sidebar.get_theme_constant("separation")
  game_sidebar.offset_left = 16.0 if compact_layout else view.x - SIDEBAR_WIDTH - 16.0
  game_sidebar.offset_right = minf(436.0, view.x - 16.0) if compact_layout else view.x - 16.0
  game_sidebar.offset_top = top
  game_sidebar.offset_bottom = bottom

func _add_medals(rows: VBoxContainer) -> void:
  if level.has("clear_ids"):
    clear_progress = UI.label("")
    clear_progress.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    rows.add_child(clear_progress)
    _refresh_clear_progress()
  var overview := HBoxContainer.new()
  rows.add_child(overview)
  _add_medal_icon(overview, "throughput")
  var spacer := Control.new()
  spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  overview.add_child(spacer)
  _add_medal_icon(overview, "cost")
  _add_cost_requirement(overview, level.medals.cost)
  if level.has("throughput_time"):
    rows.add_child(UI.label("Clear within %s ticks" % OUTPUT_METER.format_period(level.throughput_time)))
  elif level.has("throughput_rule"):
    _add_output_meters(rows, level.throughput_rule)
  else:
    _add_output_meter(rows, "any", "any", level.medals.throughput)
  var star_row := HBoxContainer.new()
  rows.add_child(star_row)
  _add_medal_icon(star_row, "star")
  var conditions := VBoxContainer.new()
  conditions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  star_row.add_child(conditions)
  for index in range(level.medals.star.size()):
    if index > 0: conditions.add_child(UI.label("or"))
    var rule: Dictionary = level.medals.star[index]
    _add_output_meters(conditions, rule)
    if rule.has("time"):
      conditions.add_child(UI.label("Clear within %s ticks" % OUTPUT_METER.format_period(rule.time)))
    if rule.has("cost"):
      _add_cost_requirement(conditions, rule.cost)
    if not rule.no_buildings.is_empty():
      var names := PackedStringArray()
      for kind in rule.no_buildings: names.append(kind.capitalize())
      var omitted := UI.label("No %s" % ", ".join(names))
      omitted.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
      conditions.add_child(omitted)
    if rule.hit_stars:
      var progress := UI.label("")
      conditions.add_child(progress)
      star_labels.append(progress)

func _refresh_clear_progress() -> void:
  if not is_instance_valid(clear_progress): return
  var parts := PackedStringArray()
  var targets: Dictionary = level.get("clear_targets", {})
  for id in level.get("clear_ids", []):
    var title: String = id.to_upper()
    if targets.has(id):
      var particle: String = targets[id].target.get_slice("@", 0)
      title += " · " + (PARTICLES.label(particle) if PARTICLES.is_selector(particle) else particle)
    parts.append(title + (" ✓" if _clear_detector_met(id) else " ○"))
  clear_progress.text = "Clear: " + (" AND " if level.get("clear_mode", "and") == "and" else " OR ").join(parts)

func _clear_detector_met(id: String) -> bool:
  var target: Dictionary = level.get("clear_targets", {}).get(id, {})
  return _goal_count(total_counts, target.get("key", "any@" + id), target.get("combination", PackedStringArray())) > 0

func _finite_count() -> int:
  var target: Dictionary = level.clear_count
  return _goal_count(total_counts, target.key, target.get("combination", PackedStringArray()))

func _elapsed_grid_ticks() -> float:
  # simulation_stepped emits legacy four-grid-tick steps, not grid ticks.
  return elapsed * SimulationGrid.GRID_TICKS_PER_STEP

func _refresh_finite_progress() -> void:
  if not is_instance_valid(finite_progress): return
  var parts := PackedStringArray()
  if level.has("clear_count"):
    var target: Dictionary = level.clear_count
    parts.append("%s %d / %d" % ["Sunk" if target.key == "any" else str(target.target), mini(_finite_count(), target.count), target.count])
  if level.has("throughput_time"):
    var limit: float = level.throughput_time
    if completion_ticks >= 0.0:
      parts.append("Cleared in %s ticks" % String.num(completion_ticks, 2))
      if completion_ticks > limit + EPSILON: parts.append("Time medal missed")
    else:
      var remaining := maxf(0.0, limit - _elapsed_grid_ticks())
      parts.append("%d ticks left" % ceili(maxf(0.0, remaining - EPSILON)) if remaining > EPSILON else "Time up - keep playing")
  finite_progress.text = " · ".join(parts)

func _clear_requirement_met() -> bool:
  if level.has("clear_count"): return _finite_count() >= int(level.clear_count.count)
  if not level.has("clear_ids"): return not total_counts.is_empty()
  var all_required: bool = level.get("clear_mode", "and") == "and"
  for id in level.clear_ids:
    var detected := _clear_detector_met(id)
    if all_required and not detected: return false
    if not all_required and detected: return true
  return all_required

func _add_medal_icon(parent: Container, kind: String) -> void:
  var badge := MEDALS.icon(kind, 24, false)
  badge.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
  parent.add_child(badge)
  medal_icons[kind] = badge

func _add_cost_requirement(parent: Container, limit: float) -> void:
  var label := UI.label("")
  label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
  parent.add_child(label)
  cost_rows.append({"label": label, "limit": limit})

func _add_output_meters(parent: Container, rule: Dictionary) -> void:
  var combinations: Dictionary = rule.get("combinations", {})
  for key in rule.periods:
    _add_output_meter(parent, key, rule.targets.get(key, key), rule.periods[key], combinations.get(key, PackedStringArray()))

func _add_output_meter(parent: Container, key: String, target: String, period: float, combination := PackedStringArray()) -> void:
  var column := VBoxContainer.new()
  column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  column.add_theme_constant_override("separation", 2)
  parent.add_child(column)
  var row := HBoxContainer.new()
  column.add_child(row)
  var particle := target.get_slice("@", 0)
  var detector := target.get_slice("@", 1).to_upper()
  var output := "Total output" if particle == "any" else (PARTICLES.label(particle) if PARTICLES.is_selector(particle) else particle)
  var detail := output
  var title := output
  if not detector.is_empty():
    detail = "%s · Detector %s" % [output, detector]
    title = "Detector " + detector if particle == "any" else "%s · %s" % [detector, output]
  var name_label := UI.label(title)
  name_label.mouse_filter = Control.MOUSE_FILTER_PASS
  name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
  name_label.add_theme_font_size_override("font_size", 13)
  row.add_child(name_label)
  var caption := UI.label("")
  caption.mouse_filter = Control.MOUSE_FILTER_PASS
  caption.add_theme_font_size_override("font_size", 13)
  row.add_child(caption)
  var meter := OUTPUT_METER.new()
  meter.mouse_filter = Control.MOUSE_FILTER_PASS
  meter.output_name = detail
  meter.target_period = period
  column.add_child(meter)
  output_rows.append({"key": key, "combination": combination, "meter": meter, "name_label": name_label,
    "caption": caption, "requirement": "≤%s ticks" % OUTPUT_METER.format_period(period)})

func _load_initial_board() -> void:
  board_floor.configure(level, visual_level_path if editor_preview or editor_playtest else Global.selected_level)
  running = false
  cancel_pending_steps()
  simulating = false
  completed = false
  reset_step_clock()
  _clear_particles()
  _clear_buildings()
  inventory = level.inventory.duplicate(true)
  cost = 0
  undo_history.clear()
  redo_history.clear()
  selected_building = null
  selected_kind = ""
  area_origin = Vector2i(-1, -1)
  for index in range(level.buildings.size()):
    _place_building(level.buildings[index], false, index)
  gravity = level.get("gravity", Vector2.ZERO)
  level_bounds_enabled = true
  level_bounds = Rect2(-CELL * 0.5, -CELL * 0.5, level.width * CELL, level.height * CELL)
  _clear_stats()
  _refresh_ui()
  queue_redraw()

func _clear_buildings() -> void:
  for building in buildings:
    if is_instance_valid(building):
      remove_child(building)
      building.queue_free()
  buildings.clear()

func _place_building(entry: Dictionary, from_inventory: bool, level_index := -1) -> void:
  if not CATALOG.SCENES.has(entry.kind): return
  var scene: PackedScene = CATALOG.SCENES[entry.kind]
  var building := scene.instantiate()
  var cell := Vector2i(int(entry.x), int(entry.y))
  building.position = _cell_position(cell)
  building.set_meta("entry", entry.duplicate(true))
  building.set_meta("cell", cell)
  building.set_meta("kind", entry.kind)
  var fixed := str(entry.get("fixed", ""))
  building.set_meta("fixed_position", "p" in fixed)
  building.set_meta("fixed_rotation", CATALOG.rotation_lock_flag(entry.kind) in fixed)
  building.set_meta("from_inventory", from_inventory)
  building.set_meta("level_index", level_index)
  if entry.kind in CATALOG.FACING_KINDS or entry.kind == "edge_wall":
    var direction := CATALOG.DIRECTIONS.find(entry.get("facing", CATALOG.default_facing(entry.kind)))
    building.orientation = (direction + 2) % 8 if entry.kind in ["reflector", "pusher"] else direction
  if entry.kind == "magnet":
    building.polarity = -1 if str(entry.get("polarity", "positive")) in CATALOG.NEGATIVE_POLARITIES else 1
  match entry.kind:
    "gate": building.starts_open = entry.get("open", "false") == "true"
    "filter": building.filter_colour = CATALOG.FILTER_COLOURS.find(entry.get("colour", "red"))
    "rail": building.counterclockwise = entry.get("counterclockwise", "false") == "true"
    "stray_particle":
      building.facing = entry.get("facing", CATALOG.default_facing(entry.kind))
  if entry.kind not in ["rail", "edge_wall"]: building.z_index = 1
  if entry.kind == "emitter":
    building.start_on_ready = false
    building.period = float(entry.get("period", PARSER.DEFAULT_PERIOD))
    building.initial_delay = float(entry.get("delay", 0.0))
    building.repeat_sequence = true
  if entry.kind == "detector":
    var detector_id := str(entry.get("id", ""))
    if not detector_id.is_empty():
      building.set_meta("detector_id", detector_id)
      var tag := Label.new()
      tag.text = detector_id.to_upper()
      tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
      tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
      tag.add_theme_font_size_override("font_size", int(CELL * 0.22))
      tag.add_theme_color_override("font_outline_color", Color.BLACK)
      tag.add_theme_constant_override("outline_size", 6)
      tag.position = Vector2(-CELL * 0.5, -CELL * 0.5)
      tag.size.x = CELL
      tag.z_index = 4
      building.add_child(tag)
  if entry.kind in ["emitter", "detector"]:
    var preview := PREVIEW.new()
    preview.name = "ParticlePreview"
    preview.z_index = 2
    preview.emitter_preview = entry.kind == "emitter"
    building.add_child(preview)
  if entry.kind in CATALOG.PARTICLE_KINDS: _set_building_particles(building, entry)
  add_child(building)
  buildings.append(building)

func _set_building_particles(building: Node, entry: Dictionary) -> void:
  var names: Array[String] = []
  match entry.kind:
    "stray_particle":
      building.particle_name = entry.get("particles", ["electron"])[0]
      return
    "emitter":
      names.assign(entry.get("particles", []))
      var sequence: Array[ENTRY] = []
      for name in names: sequence.append(PARTICLES.emission(name))
      building.sequence = sequence
    "detector":
      names.assign(entry.get("particles", ["photon"]))
      var accepted: Array[String] = []
      accepted.assign(entry.get("accepted", names))
      building.accepted = accepted
  var preview: PREVIEW = building.get_node("ParticlePreview")
  preview.show_particles(names)

func _cell_position(cell: Vector2i) -> Vector2:
  return Vector2(cell.x, level.height - 1 - cell.y) * CELL

func _mouse_cell() -> Vector2i:
  return _world_to_cell(get_global_mouse_position())

func screen_to_cell(screen_position: Vector2) -> Vector2i:
  return _world_to_cell(_screen_to_world(screen_position))

func _screen_to_world(screen_position: Vector2) -> Vector2:
  return get_canvas_transform().affine_inverse() * screen_position

func is_board_pointer(screen_position: Vector2) -> bool:
  if level.is_empty() or not get_viewport_rect().has_point(screen_position): return false
  # Camera fitting reserves entire strips for the HUD, but input only needs
  # to reserve the actual interactive panels. A zoomed board can extend
  # into the empty space beside the toolbar and behind the level title.
  var controls: Array[Control] = [$SimulationControls/Panel]
  if editor_preview:
    if not _board_view().has_point(screen_position) and screen_position.y >= _board_view().end.y: return false
    controls.append(editor_tool_panel)
  else:
    controls.append(hud_panel)
    controls.append(game_sidebar)
  for control in controls:
    if is_instance_valid(control) and control.is_visible_in_tree() and control.get_global_rect().has_point(screen_position):
      return false
  return true

func _world_to_cell(world_position: Vector2) -> Vector2i:
  var point := world_position / CELL
  return Vector2i(roundi(point.x), int(level.get("height", 0)) - 1 - roundi(point.y))

func is_cell_on_board(cell: Vector2i) -> bool:
  return cell.x >= 0 and cell.y >= 0 and cell.x < level.get("width", 0) and cell.y < level.get("height", 0)

func _area_rect(area: Rect2i) -> Rect2:
  var top_left := _cell_position(Vector2i(area.position.x, area.end.y - 1)) - Vector2.ONE * CELL * 0.5
  return Rect2(top_left, Vector2(area.size) * CELL)

func _area_selection(cell: Vector2i) -> Rect2i:
  if area_origin.x < 0: return Rect2i()
  var last := cell.clamp(Vector2i.ZERO, Vector2i(level.width - 1, level.height - 1))
  var first := area_origin.min(last)
  return Rect2i(first, area_origin.max(last) - first + Vector2i.ONE)

func _is_build_blocked(cell: Vector2i) -> bool:
  for area in level.get("no_build_areas", []):
    if area.has_point(cell): return true
  return false

func _edge_neighbor(cell: Vector2i, facing: String) -> Vector2i:
  var offset: Vector2 = SimulationGrid.VECTORS[CATALOG.DIRECTIONS.find(facing)]
  return cell + Vector2i(offset.x, -offset.y)

func _can_place_building(cell: Vector2i, kind: String, facing: String) -> bool:
  if not is_cell_on_board(cell): return false
  if not editor_preview:
    if _is_build_blocked(cell): return false
    # An edge can be placed from either adjoining cell.
    if kind == "edge_wall" and _is_build_blocked(_edge_neighbor(cell, facing)): return false
  return _building_at(cell, kind, facing) == null

func _building_at(cell: Vector2i, kind := "", facing := "E") -> Node:
  var key := CATALOG.occupancy_key(kind, cell, facing)
  for building in buildings:
    if not is_instance_valid(building): continue
    if _building_key(building, building.get_meta("cell")) == key:
      return building
  return null

func _building_key(building: Node, cell: Vector2i) -> Vector3i:
  var kind: String = building.get_meta("kind")
  var facing := str(CATALOG.DIRECTIONS[building.orientation]) if kind == "edge_wall" else "E"
  return CATALOG.occupancy_key(kind, cell, facing)

func _edge_facing(cell: Vector2i, world: Vector2) -> String:
  var offset := to_local(world) - _cell_position(cell)
  if absf(offset.x) >= absf(offset.y):
    return "E" if offset.x >= 0.0 else "W"
  return "S" if offset.y >= 0.0 else "N"

func _board_target(cell: Vector2i, world: Vector2) -> Node:
  var offset := to_local(world) - _cell_position(cell)
  var rail := _building_at(cell, "rail")
  var tool: String = external_palette.selected if editor_preview and is_instance_valid(external_palette) else _inventory_kind(selected_kind)
  # The rail tool selects the track even when a building covers it.
  if rail != null and tool == "rail": return rail
  if maxf(absf(offset.x), absf(offset.y)) >= CELL * 0.34:
    var edge := _building_at(cell, "edge_wall", _edge_facing(cell, world))
    if edge != null: return edge
    if rail != null:
      var direction := Vector2i(signi(int(offset.x)) if absf(offset.x) >= absf(offset.y) else 0,
        signi(int(offset.y)) if absf(offset.y) > absf(offset.x) else 0)
      var heading := RAILS.OFFSETS.find(direction)
      if heading >= 0 and (rail.rail_connections & (1 << heading)) != 0 and minf(absf(offset.x), absf(offset.y)) <= CELL * 0.24:
        return rail
  # Keep access to fully covered, isolated rails without an extra badge.
  if rail != null and offset.x < -CELL * 0.24 and offset.y < -CELL * 0.24: return rail
  var building := _building_at(cell)
  return building if building != null else rail

func _input(event: InputEvent) -> void:
  if not is_visible_in_tree(): return
  if not simulating and (event is InputEventMouse or event is InputEventScreenDrag or event is InputEventScreenTouch):
    _refresh_placement_overlay()
  if event is InputEventScreenDrag and touches.has(event.index):
    _drag_touch(event)
  elif event is InputEventScreenTouch and not event.pressed and touches.has(event.index):
    _release_touch(event)
  elif event is InputEventMouse and event.device != InputEvent.DEVICE_ID_EMULATION:
    if event is InputEventMouseMotion:
      board_uses_touch = false
      if pan_button == MOUSE_BUTTON_NONE: return
      var delta: Vector2 = event.relative
      if not mouse_panning:
        delta = event.position - pan_start
        if delta.length() <= POINTER_SLOP: return
        mouse_panning = true
      _pan_board(delta)
    elif event is InputEventMouseButton and not event.pressed:
      if pan_button != MOUSE_BUTTON_NONE and event.button_index == pan_button:
        var clicked := not mouse_panning and pan_button == MOUSE_BUTTON_RIGHT
        pan_button = MOUSE_BUTTON_NONE
        mouse_panning = false
        if clicked and is_board_pointer(event.position):
          _press_board(event.position, MOUSE_BUTTON_RIGHT)
      elif event.button_index == MOUSE_BUTTON_LEFT and area_origin.x >= 0 and touches.is_empty():
        _finish_area_selection(event.position)
      elif event.button_index == MOUSE_BUTTON_LEFT and drag_cell.x >= 0:
        var from := drag_cell
        drag_cell = Vector2i(-1, -1)
        if not simulating and not area_selection_enabled and is_board_pointer(event.position) and event.position.distance_to(drag_start) > POINTER_SLOP:
          var cell := screen_to_cell(event.position)
          if editor_preview: editor_cell_dragged.emit(from, cell)
          elif is_cell_on_board(cell): _move_selected_to(cell)
          else: _remove_selected()
      else: return
    else: return
  else: return
  get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
  if what == NOTIFICATION_APPLICATION_FOCUS_OUT or (what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree()):
    cancel_board_gesture()

func cancel_board_gesture() -> void:
  area_origin = Vector2i(-1, -1)
  multi_area_selecting = false
  drag_cell = Vector2i(-1, -1)
  pan_button = MOUSE_BUTTON_NONE
  mouse_panning = false
  touches.clear()
  _refresh_placement_overlay()

func _refresh_rail_sprites() -> void:
  var rails: Array[Node] = []
  var riders: Array[Node] = []
  for building in buildings:
    if not is_instance_valid(building): continue
    var kind: String = building.get_meta("kind", "")
    if kind == "rail": rails.append(building)
    elif kind not in ["edge_wall", "stray_particle"]: riders.append(building)
  var masks := RAILS.connection_masks(rails)
  for rail in masks:
    rail.rail_connections = masks[rail]
  if not simulating:
    _rail_preview_arrows = RAILS.plan(rails, riders, {}).arrows

func _refresh_placement_overlay() -> void:
  if is_instance_valid(diagnostic_overlay): diagnostic_overlay.queue_redraw()

func _unhandled_input(event: InputEvent) -> void:
  if not is_visible_in_tree(): return
  if event is InputEventKey:
    if event.pressed and not event.echo: _handle_game_shortcut(event)
  else:
    _handle_board_input(event)

func _handle_game_shortcut(event: InputEventKey) -> void:
  if not editor_preview and UI.is_primary_shortcut(event):
    if event.keycode == KEY_Z:
      if event.shift_pressed: redo_build()
      else: undo_build()
    elif event.keycode == KEY_Y and not event.shift_pressed: redo_build()
    else: return
  elif event.get_modifiers_mask() != 0: return
  elif event.keycode == KEY_SPACE: $SimulationControls._toggle_running()
  elif event.keycode == KEY_PERIOD: $SimulationControls._step_once()
  elif event.keycode == KEY_HOME: fit_board()
  elif not editor_preview:
    match event.keycode:
      KEY_B: stop_to_build()
      KEY_X: reset_level()
      KEY_Q: _rotate_selected(-1)
      KEY_E, KEY_R: _rotate_selected(1)
      KEY_DELETE, KEY_BACKSPACE: _remove_selected()
      KEY_ESCAPE:
        if simulating:
          stop_to_build()
        else:
          selected_building = null
          selected_kind = ""
          _refresh_ui()
          queue_redraw()
      _: return
  else: return
  get_viewport().set_input_as_handled()

func _handle_board_input(event: InputEvent) -> void:
  if event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION and event.pressed and is_board_pointer(event.position):
    board_uses_touch = false
    if pan_button != MOUSE_BUTTON_NONE or not touches.is_empty(): return
    match event.button_index:
      MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
        var direction := 1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
        _zoom_board(pow(ZOOM_STEP, direction * (event.factor if event.factor > 0.0 else 1.0)), event.position, event.position)
      MOUSE_BUTTON_MIDDLE, MOUSE_BUTTON_RIGHT:
        pan_button = event.button_index
        pan_start = event.position
        drag_cell = Vector2i(-1, -1)
        area_origin = Vector2i(-1, -1)
      MOUSE_BUTTON_LEFT:
        if area_selection_enabled and not simulating:
          _start_area_selection(event.position)
        elif editor_preview and (event.shift_pressed or event.ctrl_pressed) and not simulating:
          multi_area_selecting = true
          multi_area_toggle = event.ctrl_pressed
          _start_area_selection(event.position)
        else:
          _press_board(event.position, MOUSE_BUTTON_LEFT, true)
      _: return
  elif event is InputEventScreenTouch and event.pressed and is_board_pointer(event.position):
    if pan_button != MOUSE_BUTTON_NONE: return
    board_uses_touch = true
    if touches.is_empty():
      touch_start = event.position
      touch_gesture = false
      if area_selection_enabled and not simulating: _start_area_selection(event.position)
    else:
      area_origin = Vector2i(-1, -1)
      touch_gesture = true
    touches[event.index] = event.position
  elif event is InputEventMagnifyGesture and touches.is_empty() and is_board_pointer(event.position):
    if event.factor <= 0.0: return
    _zoom_board(event.factor, event.position, event.position)
  else: return
  get_viewport().set_input_as_handled()

func _start_area_selection(at: Vector2) -> void:
  var origin := screen_to_cell(at)
  if is_cell_on_board(origin): area_origin = origin

func _finish_area_selection(at: Vector2) -> void:
  var area := _area_selection(screen_to_cell(at))
  area_origin = Vector2i(-1, -1)
  if multi_area_selecting:
    multi_area_selecting = false
    if not simulating: editor_multi_area_selected.emit(area, multi_area_toggle)
  elif area_selection_enabled and not simulating: editor_area_selected.emit(area)

func area_pointer_cell() -> Vector2i:
  return _mouse_cell() if touches.is_empty() else screen_to_cell(touches.values()[0])

func _drag_touch(event: InputEventScreenDrag) -> void:
  var previous: Vector2 = touches[event.index]
  if touches.size() >= 2:
    var indices := touches.keys()
    if event.index == indices[0] or event.index == indices[1]:
      var other: Vector2 = touches[indices[1] if event.index == indices[0] else indices[0]]
      var factor := maxf(1.0, event.position.distance_to(other)) / maxf(1.0, previous.distance_to(other))
      _zoom_board(factor, (previous + other) * 0.5, (event.position + other) * 0.5)
  elif area_origin.x < 0:
    if touch_gesture:
      _pan_board(event.position - previous)
    elif event.position.distance_to(touch_start) > POINTER_SLOP:
      touch_gesture = true
      _pan_board(event.position - touch_start)
  touches[event.index] = event.position

func _release_touch(event: InputEventScreenTouch) -> void:
  touches.erase(event.index)
  if not touches.is_empty(): return
  if event.canceled:
    area_origin = Vector2i(-1, -1)
  elif not touch_gesture:
    if area_origin.x >= 0:
      _finish_area_selection(event.position)
    elif not area_selection_enabled and event.position.distance_to(touch_start) <= POINTER_SLOP and is_board_pointer(event.position):
      _press_board(event.position, MOUSE_BUTTON_LEFT, false, true)

func _press_board(at: Vector2, button: int, allow_drag := false, touch := false) -> void:
  if simulating or area_selection_enabled: return
  var world := _screen_to_world(at)
  var cell := _world_to_cell(world)
  if not is_cell_on_board(cell): return
  var target := _board_target(cell, world)
  var facing := _edge_facing(cell, world)
  if allow_drag:
    var tool: String = external_palette.selected if editor_preview and is_instance_valid(external_palette) else selected_kind
    drag_cell = target.get_meta("cell") if target != null and tool.is_empty() else Vector2i(-1, -1)
    drag_start = at
  if editor_preview:
    editor_cell_clicked.emit(cell, button, target, facing, touch)
  else:
    _click_cell(cell, button, target, facing, touch)

func _move_selected_to(cell: Vector2i) -> void:
  if not is_instance_valid(selected_building) or selected_building.get_meta("fixed_position"): return
  if selected_building.get_meta("cell") == cell: return
  var kind: String = selected_building.get_meta("kind")
  var facing: String = CATALOG.DIRECTIONS[selected_building.orientation] if kind == "edge_wall" else "E"
  if not _can_place_building(cell, kind, facing): return
  _record_undo()
  selected_building.position = _cell_position(cell)
  selected_building.set_meta("cell", cell)
  _refresh_ui()
  queue_redraw()

func _click_cell(cell: Vector2i, button_index: int, target: Node = null, facing := "E", touch := false) -> void:
  if simulating or not is_cell_on_board(cell): return
  if target == null: target = _building_at(cell)
  if target == null: target = _building_at(cell, "rail")
  var placing_kind := _inventory_kind(selected_kind)
  var overlap_placement: bool = target != null and not placing_kind.is_empty() and ((target.get_meta("kind") == "rail") != (placing_kind == "rail"))
  if button_index == MOUSE_BUTTON_RIGHT or (touch and target != null and not overlap_placement):
    selected_building = target
    selected_kind = ""
    if touch: _rotate_selected(-1)
  elif button_index == MOUSE_BUTTON_LEFT:
    var placement_facing := facing if selected_kind == "edge_wall" else ""
    if not selected_kind.is_empty() and _place_inventory_building(selected_kind, cell, placement_facing):
      if level.get("inventory_variants", {}).get(selected_kind, {}).get("configurable", false):
        selected_building = _building_at(cell)
        selected_kind = ""
      elif inventory[selected_kind] == 0: selected_kind = ""
    elif target != null:
      selected_building = target
      selected_kind = ""
    elif is_instance_valid(selected_building):
      if not selected_building.get_meta("fixed_position"):
        _move_selected_to(cell)
      else:
        selected_building = null
    else:
      selected_building = null
  _refresh_ui()
  queue_redraw()

func _rotate_selected(turn: int = 1) -> void:
  if simulating or not is_instance_valid(selected_building) or selected_building.get_meta("fixed_rotation"):
    return
  var kind: String = selected_building.get_meta("kind")
  if kind not in CATALOG.ROTATABLE_KINDS: return
  if kind == "rail":
    var track := RAILS.connected_rails(buildings, selected_building)
    var reverse := not track.any(func(rail: Node) -> bool: return rail.counterclockwise)
    # A fixed reverse marker cannot be cleared by editing neighbouring rails.
    if not reverse and track.any(func(rail: Node) -> bool: return rail.counterclockwise and rail.get_meta("fixed_rotation", false)):
      return
    _record_undo()
    for rail in track:
      if not rail.get_meta("fixed_rotation", false): rail.counterclockwise = reverse
    _refresh_ui()
    queue_redraw()
    return
  if kind == "edge_wall":
    var orientation := CATALOG.next_orientation(selected_building.orientation, turn, 4)
    var cell: Vector2i = selected_building.get_meta("cell")
    var facing: String = CATALOG.DIRECTIONS[orientation]
    if not editor_preview and _is_build_blocked(_edge_neighbor(cell, facing)): return
    var occupied := _building_at(cell, kind, facing)
    if occupied != null and occupied != selected_building: return
  _record_undo()
  match kind:
    "magnet": selected_building.polarity *= -1
    "filter": selected_building.filter_colour = posmod(selected_building.filter_colour + turn, CATALOG.FILTER_COLOURS.size())
    "stray_particle":
      var entry: Dictionary = selected_building.get_meta("entry")
      selected_building.facing = CATALOG.next_stray_heading(selected_building.facing, turn, int(entry.get("rotation", level.rotation_steps)))
    _:
      var entry: Dictionary = selected_building.get_meta("entry")
      var steps := 4 if kind == "edge_wall" else int(entry.get("rotation", level.get("rotation_steps", 8)))
      selected_building.orientation = CATALOG.next_orientation(selected_building.orientation, turn, steps)
  _refresh_ui()
  queue_redraw()

func _can_remove_selected() -> bool:
  return not simulating and is_instance_valid(selected_building) and selected_building.get_meta("from_inventory")

func _remove_selected() -> void:
  if not _can_remove_selected(): return
  _record_undo()
  var building := selected_building
  var kind: String = building.get_meta("kind")
  var key: String = building.get_meta("entry").get("inventory_key", kind)
  inventory[key] = int(inventory.get(key, 0)) + 1
  cost -= CATALOG.COSTS[kind]
  buildings.erase(building)
  remove_child(building)
  building.queue_free()
  selected_building = null
  _refresh_ui()
  queue_redraw()

func _select_inventory(kind: String) -> void:
  if simulating: return
  selected_building = null
  selected_kind = kind
  if compact_layout and not kind.is_empty() and sidebar_open: _toggle_sidebar()
  _refresh_ui()
  queue_redraw()

func _can_configure_particles(building: Node) -> bool:
  return not simulating and is_instance_valid(building) and building.get_meta("entry").get("configurable", false)

func _open_particle_config() -> void:
  if not _can_configure_particles(selected_building): return
  configuring_building = selected_building
  var entry: Dictionary = configuring_building.get_meta("entry")
  if is_instance_valid(particle_config_picker):
    particle_config.remove_child(particle_config_picker)
    particle_config_picker.queue_free()
  particle_config_picker = PARTICLE_PICKER.new()
  particle_config_picker.setup_for_piece(entry.kind, PARSER.particle_settings_text(entry))
  particle_config.add_child(particle_config_picker)
  particle_config.move_child(particle_config_picker, 0)
  particle_config_delay_row.visible = entry.kind == "emitter"
  if entry.kind == "emitter":
    particle_config_delay.text = PARSER.format_period(configuring_building.initial_delay)
  particle_config_error.text = ""
  particle_dialog.title = "Configure " + CATALOG.piece_name(entry.kind).to_lower()
  particle_dialog.popup_centered_clamped(Vector2i(420, 250), 0.88)

func _apply_particle_config() -> void:
  if not _can_configure_particles(configuring_building) or configuring_building not in buildings:
    particle_dialog.hide()
    return
  var entry: Dictionary = configuring_building.get_meta("entry").duplicate(true)
  var value: String = particle_config_picker.source_text()
  var settings := PARSER.parse_particle_settings(entry.kind, value)
  if settings.has("error"):
    particle_config_error.text = settings.error
    return
  var delay := float(entry.get("delay", 0.0))
  if entry.kind == "emitter":
    delay = PARSER.parse_delay(particle_config_delay.text)
    if delay < 0.0:
      particle_config_error.text = "Initial delay must be a finite non-negative number of ticks."
      return
  if value != PARSER.particle_settings_text(entry) or delay != float(entry.get("delay", 0.0)):
    _record_undo()
    entry.merge(settings, true)
    if entry.kind == "emitter":
      if delay == 0.0: entry.erase("delay")
      else: entry.delay = delay
      configuring_building.initial_delay = delay
    configuring_building.set_meta("entry", entry)
    _set_building_particles(configuring_building, entry)
  particle_dialog.hide()

func _refresh_ui() -> void:
  if not is_instance_valid(palette): return
  _refresh_output()
  for row in cost_rows:
    row.label.text = "$%d / $%s" % [cost, str(row.limit).trim_suffix(".0")]
    row.label.add_theme_color_override("font_color", UI.ACCENT if cost <= row.limit else UI.ERROR)
  results_button.visible = completed
  _update_hud_actions()
  _fit_game_dock()
  palette.counts = inventory
  palette.selected = selected_kind
  palette.locked = simulating
  palette.refresh()

func _update_hud_actions() -> void:
  var has_selection := is_instance_valid(selected_building)
  var kind: String = selected_building.get_meta("kind") if has_selection else ""
  var action := {"magnet": "Flip polarity", "filter": "Change colour", "rail": "Reverse rail"}.get(kind, "") as String
  if kind == "rail":
    var track := RAILS.connected_rails(buildings, selected_building)
    var reverse := track.any(func(rail: Node) -> bool: return rail.counterclockwise)
    action = "CCW → CW" if reverse else "CW → CCW"
  var can_rotate: bool = has_selection and kind in CATALOG.ROTATABLE_KINDS and not selected_building.get_meta("fixed_rotation")
  rotate_left_button.disabled = simulating or not can_rotate
  rotate_left_button.visible = (action.is_empty() or kind == "filter") and (not compact_layout or not rotate_left_button.disabled)
  rotate_left_button.text = "↶" if compact_layout else "↶  Q"
  rotate_button.text = ("↷" if action.is_empty() else action) + ("" if compact_layout else "  E")
  rotate_button.tooltip_text = action if not action.is_empty() else "Rotate clockwise"
  rotate_button.disabled = simulating or not can_rotate
  rotate_button.visible = not compact_layout or not rotate_button.disabled
  remove_button.disabled = not _can_remove_selected()
  remove_button.visible = not compact_layout or not remove_button.disabled
  remove_button.text = "Remove" if compact_layout else "Remove  " + UI.delete_key_label()
  configure_button.visible = _can_configure_particles(selected_building)
  stop_button.disabled = not simulating
  stop_button.visible = not compact_layout or simulating
  stop_button.text = "Build" if compact_layout else "Build  B"
  restart_button.disabled = not simulating

func _refresh_output() -> void:
  for row in output_rows:
    var period := _output_period(row.key, row.combination)
    row.meter.set_period(period, forecast != null, forecast_grid_ticks, forecast_verified)
    var value: String = row.requirement
    if forecast_grid_ticks > 0.0:
      var actual := OUTPUT_METER.format_period(period) if is_finite(period) else "—"
      value = "%s%s / %s" % ["" if forecast_verified or not is_finite(period) else "≈", actual, row.requirement]
    row.caption.text = value
    var tooltip: String = row.meter.describe_output()
    row.name_label.tooltip_text = tooltip
    row.caption.tooltip_text = tooltip

func _output_period(key: String, combination := PackedStringArray()) -> float:
  var count := _goal_count(forecast_counts, key, combination)
  return forecast_grid_ticks / count if forecast_grid_ticks > 0.0 and count > 0 else INF

func _drop_inventory(key: String, screen_position: Vector2) -> void:
  if not is_board_pointer(screen_position): return
  var cell := screen_to_cell(screen_position)
  if not is_cell_on_board(cell): return
  var kind := _inventory_kind(key)
  var facing := _edge_facing(cell, _screen_to_world(screen_position)) if kind == "edge_wall" else CATALOG.default_facing(kind)
  if not _place_inventory_building(key, cell, facing): return
  selected_building = _building_at(cell, kind, facing)
  if _can_configure_particles(selected_building): selected_kind = ""
  if compact_layout and sidebar_open: _toggle_sidebar()
  _refresh_ui()
  queue_redraw()

func _inventory_kind(key: String) -> String:
  return level.get("inventory_variants", {}).get(key, {}).get("kind", key)

func _place_inventory_building(key: String, cell: Vector2i, facing := "") -> bool:
  var kind := _inventory_kind(key)
  if facing.is_empty(): facing = CATALOG.default_facing(kind)
  if simulating or int(inventory.get(key, 0)) <= 0 or not _can_place_building(cell, kind, facing): return false
  var entry: Dictionary = level.get("inventory_variants", {}).get(key, {}).duplicate(true)
  entry.merge({"kind": kind, "x": cell.x, "y": cell.y, "facing": facing}, true)
  if key != kind: entry.inventory_key = key
  _record_undo()
  _place_building(entry, true)
  inventory[key] -= 1
  cost += CATALOG.COSTS[kind]
  return true

func begin_run() -> void:
  if simulating: return
  if editor_preview and level.has("pinball"):
    physics_playtest_requested.emit()
    return
  # Read the authored drift at the start of every preview, playtest and
  # normal run, including runs started after editing or restoring a board.
  gravity = level.get("gravity", Vector2.ZERO)
  simulating = true
  completed = false
  selected_building = null
  selected_kind = ""
  _clear_particles()
  _clear_stats()
  reset_step_clock()
  _rail_arrows = _rail_preview_arrows
  _last_rail_arrows = {}
  for building in buildings:
    match building.get_meta("kind"):
      "emitter":
        if building.sequence.is_empty(): building.start_emitting()
        else: building.start_sequence()
      "stray_particle": building.spawn_in(self)
  _refresh_ui()
  queue_redraw()

func stop_to_build() -> void:
  running = false
  cancel_pending_steps()
  simulating = false
  reset_step_clock()
  for building in buildings:
    building.position = _cell_position(building.get_meta("cell"))
    if building.get_meta("kind") == "emitter": building.stop_sequence()
    if building.get_meta("kind") == "stray_particle": building.show()
    if building.has_method("reset_device"): building.reset_device()
  _clear_particles()
  _clear_stats()
  completed = false
  _refresh_ui()
  queue_redraw()

func restart_run() -> void:
  if not simulating: return
  stop_to_build()
  begin_run()
  running = true

func reset_level() -> void:
  results.hide()
  _load_initial_board()

func _return_to_select() -> void:
  if editor_playtest:
    exit_playtest_requested.emit()
  else:
    get_tree().change_scene_to_file("res://MainScene/level_select.tscn")

func _result_action(action: StringName) -> void:
  if action == &"continue":
    results.hide()
    running = true
    return
  if action != &"next" or editor_playtest: return
  var path := Global.next_level_path(Global.selected_level)
  if path.is_empty(): return
  Global.selected_level = path
  get_tree().change_scene_to_file("res://MainScene/level_game.tscn")

func _clear_particles() -> void:
  for particle in _particles():
    remove_child(particle)
    particle.queue_free()

func _clear_stats() -> void:
  _cancel_forecast()
  track_particle_paths = not level.stars.is_empty()
  next_forecast_at = 0.0
  forecast_counts.clear()
  forecast_grid_ticks = 0.0
  forecast_verified = false
  total_counts.clear()
  elapsed = 0.0
  completion_ticks = -1.0
  _refresh_clear_progress()
  _refresh_finite_progress()
  earned_medals.clear()
  star_hits.clear()
  star_hits_changed = false
  _refresh_medals()
  _refresh_star_labels()
  queue_redraw()
  if is_instance_valid(diagnostic_overlay): diagnostic_overlay.clear_events()

func _on_particle_detected(name: String, detector_id := "") -> void:
  PARTICLES.record_detection(total_counts, name, detector_id)
  _refresh_clear_progress()
  _refresh_finite_progress()

func _on_simulation_stepped(delta: float) -> void:
  if not simulating: return
  if _last_rail_arrows != _rail_arrows:
    _last_rail_arrows = _rail_arrows
    _refresh_placement_overlay()
  elapsed += delta
  var first_detection := not completed and _clear_requirement_met()
  if first_detection or star_hits_changed:
    star_hits_changed = false
    if first_detection or completed: _update_clear(first_detection)
  _refresh_finite_progress()
  if completed and _needs_output_forecast() and forecast == null and elapsed >= next_forecast_at:
    forecast = FORECAST.new(self, buildings)
    set_process(true)
    _refresh_output()

func _needs_output_forecast() -> bool:
  if not level.has("throughput_time"): return true
  for rule in level.medals.star:
    if not rule.periods.is_empty(): return true
  return false

func _update_clear(first_detection: bool) -> void:
  if first_detection and completion_ticks < 0.0:
    completion_ticks = _elapsed_grid_ticks()
  completed = true
  var previous_count := earned_medals.size()
  if first_detection and cost <= level.medals.cost: earned_medals.append("cost")
  var throughput: Dictionary = level.get("throughput_rule", {"periods": {"any": level.medals.throughput}})
  if "throughput" not in earned_medals:
    if level.has("throughput_time"):
      if completion_ticks >= 0.0 and completion_ticks <= float(level.throughput_time) + EPSILON:
        earned_medals.append("throughput")
    elif forecast_verified and _meets_output(throughput.periods, forecast_counts, forecast_grid_ticks, throughput.get("combinations", {})):
      earned_medals.append("throughput")
  if "star" not in earned_medals:
    for rule in level.medals.star:
      if (rule.periods.is_empty() or forecast_verified) and _meets_build_conditions(rule) and _meets_output(rule.periods, forecast_counts, forecast_grid_ticks, rule.get("combinations", {})):
        earned_medals.append("star")
        break
  if first_detection or previous_count != earned_medals.size(): _save_run_progress()
  _refresh_finite_progress()

func _meets_build_conditions(rule: Dictionary) -> bool:
  if rule.has("time") and (completion_ticks < 0.0 or completion_ticks > float(rule.time) + EPSILON): return false
  if cost > rule.get("cost", INF): return false
  if rule.hit_stars and (level.stars.is_empty() or star_hits.size() < level.stars.size()): return false
  if not rule.no_buildings.is_empty():
    for building in buildings:
      if building.get_meta("from_inventory") and building.get_meta("kind") in rule.no_buildings:
        return false
  return true

func _process(_delta: float) -> void:
  if forecast == null or not forecast.advance(): return
  forecast_counts = forecast.measured_counts
  forecast_grid_ticks = forecast.measured_grid_ticks
  forecast_verified = forecast.verified_cycle
  _cancel_forecast()
  next_forecast_at = elapsed + FORECAST_REFRESH_STEPS
  _refresh_output()
  _update_clear(false)
  if results.visible: _update_results()

func _cancel_forecast() -> void:
  if forecast != null:
    forecast.dispose()
  forecast = null
  set_process(false)

func _save_run_progress() -> void:
  if not editor_playtest: Global.record_level_progress(Global.selected_level, earned_medals)
  results_button.show()
  _refresh_medals()
  if results.visible: _update_results()

func _refresh_medals() -> void:
  for kind in medal_icons:
    MEDALS.set_earned(medal_icons[kind], kind, kind in earned_medals)

func _refresh_star_labels() -> void:
  for label in star_labels:
    label.text = "Stars hit %d / %d" % [star_hits.size(), level.stars.size()]

func _show_results() -> void:
  running = false
  cancel_pending_steps()
  _update_results()
  results_text.scroll_to_line(0)
  var height := clampi(190 + total_counts.size() * 25, 235, 520)
  results.popup_centered_clamped(Vector2i(480, height), 0.88)

func _update_results() -> void:
  var index := 0
  for kind in MEDALS.ICONS:
    MEDALS.set_earned(results_medals.get_child(index), kind, kind in earned_medals)
    index += 1
  var stats := ""
  for kind in total_counts:
    if kind == "any" or kind in PARTICLES.QUARK_FAMILIES: continue
    stats += "\n%s · %d detected" % [PARTICLES.label(kind), int(total_counts[kind])]
    var period := _output_period(kind)
    if is_finite(period): stats += " · %s ticks/particle" % OUTPUT_METER.format_period(period)
    elif forecast_grid_ticks > 0.0: stats += " · No sustained output"
  var verification := "Measuring throughput…"
  if not _needs_output_forecast():
    verification = "Cleared in %s ticks" % String.num(completion_ticks, 2)
  elif forecast_grid_ticks > 0.0:
    verification = "Verified repeating simulation" if forecast_verified else "Estimated throughput (unverified; output medals require a verified cycle)"
  if level.has("throughput_time") and _needs_output_forecast():
    verification = "Cleared in %s ticks\n%s" % [String.num(completion_ticks, 2), verification]
  results_text.text = "%d of 3 medals earned\nBuild cost $%d\n%s\n%s" % [earned_medals.size(), cost, verification, stats]

func _report_particle_path(particle: Particle, path: Array[Dictionary], until: float) -> void:
  if star_hits.size() == level.stars.size(): return
  var radius := STAR_RADIUS + particle.world_collision_radius()
  for leg in path:
    if leg.start > until: break
    _check_star_segment(to_local(leg.from), to_local(_position_on_leg(leg, until)), radius)

func _check_star_segment(from: Vector2, to: Vector2, radius: float) -> void:
  var previous := star_hits.size()
  for cell in level.stars:
    if star_hits.has(cell): continue
    var at := _cell_position(cell)
    var nearest := Geometry2D.get_closest_point_to_segment(at, from, to) if from != to else from
    if at.distance_squared_to(nearest) <= radius * radius: star_hits[cell] = true
  if previous != star_hits.size():
    star_hits_changed = true
    track_particle_paths = star_hits.size() < level.stars.size()
    _refresh_star_labels()
    queue_redraw()

func _goal_count(counts: Dictionary, key: String, combination := PackedStringArray()) -> int:
  var particle := key.get_slice("@", 0)
  var suffix := "@" + key.get_slice("@", 1) if "@" in key else ""
  if not combination.is_empty():
    var stack: Array[int] = []
    for token in combination:
      if token in ["and", "or"]:
        var right: int = stack.pop_back()
        var left: int = stack.pop_back()
        # AND is limited by its slowest requirement. OR between requirements takes the best branch.
        stack.append(mini(left, right) if token == "and" else maxi(left, right))
      else:
        stack.append(_count_output_pool(counts, token.split(",", false), suffix))
    return stack[0]
  if not (particle.begins_with("[") and particle.ends_with("]")):
    return int(counts.get(key, 0))
  return _count_output_pool(counts, particle.substr(1, particle.length() - 2).split(",", false), suffix)

func _count_output_pool(counts: Dictionary, names: PackedStringArray, suffix: String) -> int:
  var total := 0
  var seen := {}
  for name in names:
    # Colour-specific counts are also included in their broad flavour count.
    if seen.has(name) or PARTICLES.family(name) in names: continue
    seen[name] = true
    total += int(counts.get(name + suffix, 0))
  return total

func _meets_output(periods: Dictionary, counts: Dictionary, ticks: float, combinations := {}) -> bool:
  for key in periods:
    var count := _goal_count(counts, key, combinations.get(key, PackedStringArray()))
    if ticks <= 0.0 or count <= 0: return false
    var actual := ticks / count
    if actual > periods[key] and absf(periods[key] / actual - 1.0) > 0.000001: return false
  return true

func _on_particle_event(kind: String, at: Vector2) -> void:
  if is_instance_valid(diagnostic_overlay):
    diagnostic_overlay.add_event(kind, at)

# Store the actual configured state rather than the original level declaration.
func _snapshot_build() -> Dictionary:
  var entries: Array[Dictionary] = []
  for building in buildings:
    if not is_instance_valid(building): continue
    var entry: Dictionary = building.get_meta("entry").duplicate(true)
    var cell: Vector2i = building.get_meta("cell")
    entry.x = cell.x
    entry.y = cell.y
    var kind: String = building.get_meta("kind")
    match kind:
      "emitter":
        entry.facing = CATALOG.DIRECTIONS[building.orientation]
        entry.period = building.period
        if building.initial_delay == 0.0: entry.erase("delay")
        else: entry.delay = building.initial_delay
      "reflector", "pusher":
        entry.facing = CATALOG.DIRECTIONS[posmod(building.orientation - 2, CATALOG.DIRECTIONS.size())]
      "magnet":
        entry.polarity = "+" if building.polarity > 0 else "-"
      "edge_wall", "gate": entry.facing = CATALOG.DIRECTIONS[building.orientation]
      "filter": entry.colour = CATALOG.FILTER_COLOURS[building.filter_colour]
      "rail": entry.counterclockwise = "true" if building.counterclockwise else "false"
      "stray_particle": entry.facing = building.facing
    entries.append({"entry": entry, "inventory_piece": building.get_meta("from_inventory"), "level_index": building.get_meta("level_index")})
  return {"entries": entries, "inventory": inventory.duplicate(true), "cost": cost}

func _record_undo() -> void:
  if simulating: return
  undo_history.append(_snapshot_build())
  if undo_history.size() > 100: undo_history.pop_front()
  redo_history.clear()

func _restore_build(snapshot: Dictionary) -> void:
  _clear_buildings()
  inventory = snapshot.inventory.duplicate(true)
  cost = snapshot.cost
  selected_kind = ""
  selected_building = null
  for item in snapshot.entries:
    _place_building(item.entry, item.inventory_piece, item.level_index)
  _refresh_ui()
  queue_redraw()

func _load_solution(snapshot: Dictionary) -> void:
  if simulating: stop_to_build()
  _record_undo()
  _restore_build(snapshot)

func undo_build() -> void:
  if simulating or undo_history.is_empty(): return
  redo_history.append(_snapshot_build())
  _restore_build(undo_history.pop_back())

func redo_build() -> void:
  if simulating or redo_history.is_empty(): return
  undo_history.append(_snapshot_build())
  _restore_build(redo_history.pop_back())
