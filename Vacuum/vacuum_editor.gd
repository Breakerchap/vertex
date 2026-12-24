extends "res://Vacuum/vacuum_workspace.gd"

signal square_editor_requested

const FORMAT = preload("res://Vacuum/vacuum_level.gd")
const STATE = preload("res://Vacuum/vacuum_board_state.gd")
const CATALOG = preload("res://Vacuum/vacuum_catalog.gd")
const PARTICLES = preload("res://Particles/particle_catalog.gd")
const GAME = preload("res://Vacuum/vacuum_game.tscn")
const PALETTE = preload("res://Vacuum/vacuum_particle_palette.gd")

enum Tool { PARTICLE, DETECTOR, WALL, ERASE, INSPECT }
const TOOL_NAMES := ["Particle", "Detector", "Wall", "Erase", "Inspect"]
const TOOL_HINTS := ["Choose a particle, then paint a hex.", "Select a hex to edit its detector.",
  "Click an empty hex to add a wall.", "Click a hex to remove its pieces.", "Click a hex to inspect its pieces."]

var source := FORMAT.EMPTY_SOURCE
var saved_source := FORMAT.EMPTY_SOURCE
var path := ""
var level: Dictionary
var selected_cell := BOARD.NO_CELL
var tool := Tool.PARTICLE
var inventory_mode := false
var paint_particle := "electron"
var detector_cell := BOARD.NO_CELL
var detector_brush: Array = []
var header: BoxContainer
var heading_row: HBoxContainer
var header_actions: HFlowContainer
var board_column: VBoxContainer
var tools_toggle: Button
var tools_collapsed := false
var short_layout := false
var build_tab: Button
var inventory_tab: Button
var tools: HFlowContainer
var tool_buttons: Array[Button] = []
var palette: PALETTE
var inspector_title: Label
var inspector_actions: HFlowContainer
var summary: Label
var count_scroll: ScrollContainer
var counts_list: VBoxContainer
var copy_detector: Button
var _shown_counts: Dictionary = {}
var _counts_mode := ""
var title_input: LineEdit
var hint_input: LineEdit
var width_input: SpinBox
var height_input: SpinBox
var shape_input: OptionButton
var two_star_input: SpinBox
var three_star_input: SpinBox
var settings_dialog: AcceptDialog
var settings_error: Label
var cell_details: Label
var status: Label
var document_name: Label
var undo_button: Button
var redo_button: Button
var play_button: Button
var file_dialog: FileDialog
var source_dialog: AcceptDialog
var code: CodeEdit
var source_error: Label
var confirm: ConfirmationDialog
var pending: Callable
var playtest
var undo_stack: Array[String] = []
var redo_stack: Array[String] = []
var source_import_path := ""
var source_import_original := ""

func _ready() -> void:
  build_workspace(false)
  _build_header()
  board_view.editing = true
  board_view.cell_clicked.connect(_cell_clicked)
  _build_editor_board()
  _build_tools()
  _build_file_dialogs()
  _build_settings()
  _set_source(FORMAT.EMPTY_SOURCE)
  _layout_workspace()

func _build_header() -> void:
  header = BoxContainer.new()
  header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  toolbar.add_child(header)
  heading_row = HBoxContainer.new()
  heading_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  header.add_child(heading_row)
  UI.button(heading_row, "Square editor", func() -> void: square_editor_requested.emit())
  var document := VBoxContainer.new()
  document.add_theme_constant_override("separation", 0)
  document.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  heading_row.add_child(document)
  var title := UI.label("Vacuum editor")
  UI.heading(title, 21)
  document.add_child(title)
  document_name = UI.label("")
  document_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
  UI.muted(document_name)
  document.add_child(document_name)
  header_actions = HFlowContainer.new()
  header.add_child(header_actions)
  var file_menu := MenuButton.new()
  file_menu.text = "File"
  file_menu.flat = false
  header_actions.add_child(file_menu)
  var popup := file_menu.get_popup()
  popup.add_item("New puzzle", 0)
  popup.add_item("Open puzzle…", 1)
  popup.add_item("Save as…", 2)
  popup.add_separator()
  popup.add_item("Edit source…", 3)
  popup.id_pressed.connect(_file_menu_action)
  UI.button(header_actions, "Save", _save).tooltip_text = UI.shortcut_label("S")
  UI.button(header_actions, "Board settings", _open_settings)
  undo_button = UI.button(header_actions, "Undo", _undo)
  redo_button = UI.button(header_actions, "Redo", _redo)
  play_button = UI.button(header_actions, "Playtest", _playtest)
  play_button.theme_type_variation = "PrimaryButton"

func _file_menu_action(id: int) -> void:
  match id:
    0: _confirm_discard(_new_document)
    1: _confirm_discard(_show_file.bind(false))
    2: _show_file(true)
    3: _open_source()

func _build_editor_board() -> void:
  board_column = VBoxContainer.new()
  board_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  board_column.size_flags_vertical = Control.SIZE_EXPAND_FILL
  body.add_child(board_column)
  body.move_child(board_column, 0)
  board_view.reparent(board_column)
  var footer := PanelContainer.new()
  board_column.add_child(footer)
  var padding := UI.margin(6)
  footer.add_child(padding)
  var lines := VBoxContainer.new()
  lines.add_theme_constant_override("separation", 2)
  padding.add_child(lines)
  var cell_row := HBoxContainer.new()
  lines.add_child(cell_row)
  cell_details = UI.label("")
  cell_details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  cell_details.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
  cell_row.add_child(cell_details)
  tools_toggle = UI.button(cell_row, "Hide tools", _toggle_tools)
  status = add_wrapped(lines, "", true)

func _build_tools() -> void:
  var tabs := HBoxContainer.new()
  sidebar.add_child(tabs)
  build_tab = UI.button(tabs, "Build", func() -> void: _select_tool(tool))
  inventory_tab = UI.button(tabs, "Inventory", _select_inventory)
  for tab in [build_tab, inventory_tab]:
    tab.custom_minimum_size.y = 36
    tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  tools = HFlowContainer.new()
  tools.add_theme_constant_override("h_separation", 4)
  sidebar.add_child(tools)
  for i in range(TOOL_NAMES.size()):
    var button := UI.button(tools, TOOL_NAMES[i], _select_tool.bind(i))
    button.custom_minimum_size.y = 32
    button.tooltip_text = "%s (%d)" % [TOOL_HINTS[i], i + 1]
    tool_buttons.append(button)
  var context := HBoxContainer.new()
  sidebar.add_child(context)
  inspector_title = UI.label("")
  inspector_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
  inspector_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  context.add_child(inspector_title)
  UI.heading(inspector_title, 16)
  copy_detector = UI.button(context, "Copy recipe", _copy_detector)
  copy_detector.tooltip_text = "Use this recipe to paint copies on empty hexes."
  summary = add_wrapped(sidebar, "", true)
  inspector_actions = HFlowContainer.new()
  sidebar.add_child(inspector_actions)
  count_scroll = UI.vertical_scroll()
  sidebar.add_child(count_scroll)
  counts_list = VBoxContainer.new()
  counts_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  counts_list.add_theme_constant_override("separation", 3)
  count_scroll.add_child(counts_list)
  palette = PALETTE.new()
  palette.texture_for = board_view.particle_texture
  palette.picked.connect(_particle_picked)
  sidebar.add_child(palette)

func _layout_workspace() -> void:
  super._layout_workspace()
  if not is_instance_valid(tools_toggle): return
  var compact := body.vertical
  header.vertical = compact
  var actions_alignment := FlowContainer.ALIGNMENT_BEGIN if compact else FlowContainer.ALIGNMENT_END
  header_actions.alignment = actions_alignment
  var play_parent: Control = heading_row if compact else header_actions
  if play_button.get_parent() != play_parent: play_button.reparent(play_parent)
  header_actions.custom_minimum_size.x = 0 if compact else UI.flow_width(header_actions)
  _layout_dock()

func _toggle_tools() -> void:
  tools_collapsed = not tools_collapsed
  _layout_dock()

func _layout_dock() -> void:
  var compact := body.vertical
  var short := compact and size.y < 625.0
  if short != short_layout:
    short_layout = short
    tools_collapsed = short
  var tools_visible := not compact or not tools_collapsed
  var tools_take_board := short and tools_visible
  tools_toggle.visible = compact
  tools_toggle.text = "Show tools" if tools_collapsed else ("Show board" if short else "Hide tools")
  sidebar_panel.visible = tools_visible
  board_view.visible = not tools_take_board
  board_column.size_flags_vertical = Control.SIZE_FILL if tools_take_board else Control.SIZE_EXPAND_FILL
  sidebar_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL if tools_take_board else Control.SIZE_FILL
  sidebar.add_theme_constant_override("separation", 4 if compact else 7)
  count_scroll.custom_minimum_size.y = minf(70.0 if compact else 102.0, _shown_counts.size() * 34.0)

func _build_settings() -> void:
  settings_dialog = AcceptDialog.new()
  settings_dialog.ok_button_text = "Apply settings"
  settings_dialog.set_hide_on_ok(false)
  UI.setup_dialog(settings_dialog, self, "Board settings")
  var fields := VBoxContainer.new()
  settings_dialog.add_child(fields)
  add_wrapped(fields, "Puzzle title")
  title_input = LineEdit.new()
  fields.add_child(title_input)
  add_wrapped(fields, "Hint")
  hint_input = LineEdit.new()
  fields.add_child(hint_input)
  var dimensions := HBoxContainer.new()
  fields.add_child(dimensions)
  dimensions.add_child(UI.label("Shape"))
  shape_input = OptionButton.new()
  shape_input.add_item("Rectangle", 0)
  shape_input.add_item("Hexagon", 1)
  shape_input.tooltip_text = "Choose whether all cells form a rectangle or an irregular hexagon."
  dimensions.add_child(shape_input)
  width_input = _dimension(dimensions, "Width")
  height_input = _dimension(dimensions, "Height")
  add_wrapped(fields, "Star targets (maximum turns; -1 disables)")
  var targets := HBoxContainer.new()
  fields.add_child(targets)
  two_star_input = _star_target(targets, "2 stars")
  three_star_input = _star_target(targets, "3 stars")
  settings_error = add_wrapped(fields)
  settings_error.add_theme_color_override("font_color", UI.ERROR)
  settings_dialog.confirmed.connect(_apply_board)

func _open_settings() -> void:
  title_input.text = level.title
  hint_input.text = level.hint
  width_input.value = level.width
  height_input.value = level.height
  shape_input.select(1 if level.get("shape", "rectangle") == "hexagon" else 0)
  two_star_input.value = level.get("two_star", -1)
  three_star_input.value = level.get("three_star", -1)
  settings_error.text = ""
  settings_dialog.popup_centered_clamped(Vector2i(470, 340), 0.9)

func _star_target(parent: Node, label: String) -> SpinBox:
  parent.add_child(UI.label(label))
  var field := SpinBox.new()
  field.min_value = -1
  field.max_value = 1000000
  field.custom_minimum_size.x = 90
  parent.add_child(field)
  return field

func _dimension(parent: Node, label: String) -> SpinBox:
  parent.add_child(UI.label(label))
  var field := SpinBox.new()
  field.min_value = 1
  field.max_value = FORMAT.MAX_SIZE
  field.tooltip_text = label
  field.custom_minimum_size.x = 62
  parent.add_child(field)
  return field

func _build_file_dialogs() -> void:
  file_dialog = FileDialog.new()
  file_dialog.access = FileDialog.ACCESS_FILESYSTEM if OS.has_feature("pc") else FileDialog.ACCESS_USERDATA
  file_dialog.use_native_dialog = OS.has_feature("pc")
  file_dialog.mode_overrides_title = false
  file_dialog.filters = PackedStringArray(["*.vlevel ; Vacuum puzzles"])
  file_dialog.file_selected.connect(_file_selected)
  UI.setup_dialog(file_dialog, self, "Vacuum puzzles")
  source_dialog = AcceptDialog.new()
  source_dialog.ok_button_text = "Apply source"
  source_dialog.set_hide_on_ok(false)
  UI.setup_dialog(source_dialog, self, "Vacuum source")
  var source_box := VBoxContainer.new()
  source_dialog.add_child(source_box)
  code = CodeEdit.new()
  code.custom_minimum_size.y = 280
  code.size_flags_vertical = Control.SIZE_EXPAND_FILL
  code.gutters_draw_line_numbers = true
  code.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
  source_box.add_child(code)
  source_error = add_wrapped(source_box)
  source_error.add_theme_color_override("font_color", UI.ERROR)
  source_dialog.confirmed.connect(_apply_source)
  confirm = ConfirmationDialog.new()
  UI.setup_dialog(confirm, self, "Discard Vacuum changes?")
  confirm.dialog_text = "This Vacuum puzzle has unsaved changes."
  confirm.ok_button_text = "Discard changes"
  confirm.confirmed.connect(func() -> void: pending.call())

func close_dialogs() -> void:
  for dialog in [file_dialog, source_dialog, settings_dialog, confirm]: dialog.hide()

func has_unsaved_changes() -> bool:
  return source != saved_source or (source_dialog.visible and code.text != source)

func _unhandled_key_input(event: InputEvent) -> void:
  if not visible or is_instance_valid(playtest) or not (event is InputEventKey and event.pressed and not event.echo): return
  if UI.is_primary_shortcut(event):
    match event.keycode:
      KEY_Z:
        if event.shift_pressed: _redo()
        else: _undo()
      KEY_Y: _redo()
      KEY_S:
        if event.shift_pressed: _show_file(true)
        else: _save()
      KEY_O: _confirm_discard(_show_file.bind(false))
      KEY_N: _confirm_discard(_new_document)
      _: return
  elif event.keycode in [KEY_DELETE, KEY_BACKSPACE] and selected_cell != BOARD.NO_CELL:
    _erase(selected_cell)
  elif event.keycode >= KEY_1 and event.keycode <= KEY_5:
    _select_tool(event.keycode - KEY_1)
  else: return
  get_viewport().set_input_as_handled()

func _select_tool(next: Tool) -> void:
  inventory_mode = false
  if next == Tool.DETECTOR and tool != Tool.DETECTOR:
    detector_cell = selected_cell if level.detectors.has(selected_cell) else BOARD.NO_CELL
  tool = next
  if short_layout and tool in [Tool.WALL, Tool.ERASE]: _show_board()
  _update_selection()

func _show_board() -> void:
  tools_collapsed = true
  _layout_dock()

func _show_tools() -> void:
  tools_collapsed = false
  _layout_dock()

func _select_inventory() -> void:
  inventory_mode = true
  _update_selection()

func _particle_picked(kind: String) -> void:
  if inventory_mode:
    _change_inventory(kind, 1)
  elif tool == Tool.DETECTOR:
    _change_requirement(kind, 1)
  elif tool == Tool.PARTICLE:
    paint_particle = kind
    if short_layout: _show_board()
    _update_selection()

func _change_inventory(kind: String, delta: int) -> void:
  if delta > 0 and _inventory_total() >= FORMAT.MAX_INVENTORY:
    _feedback("Inventory is full (%d particles)." % FORMAT.MAX_INVENTORY, true)
    return
  var updated := level.duplicate(true)
  var count := int(updated.inventory.get(kind, 0)) + delta
  if count > 0: updated.inventory[kind] = count
  else: updated.inventory.erase(kind)
  _edit(updated)

func _inventory_total() -> int:
  var total := 0
  for count in level.inventory.values(): total += int(count)
  return total

func _current_requirements() -> Array:
  return detector_brush if detector_cell == BOARD.NO_CELL else level.detectors.get(detector_cell, [])

func _change_requirement(kind: String, delta: int) -> void:
  var required := _current_requirements().duplicate()
  if delta > 0:
    required.append(kind)
  else:
    var index := required.rfind(kind)
    if index >= 0: required.remove_at(index)
  if detector_cell == BOARD.NO_CELL:
    detector_brush = required
    _update_selection()
  else:
    _set_detector(detector_cell, required)

func _set_detector(cell: Vector2i, required: Array) -> void:
  var updated := level.duplicate(true)
  if required.is_empty():
    updated.detectors.erase(cell)
  else:
    updated.walls.erase(cell)
    updated.detectors[cell] = required
  _edit(updated)

func _copy_detector() -> void:
  detector_brush = _current_requirements().duplicate()
  detector_cell = BOARD.NO_CELL
  selected_cell = BOARD.NO_CELL
  if short_layout: _show_board()
  _update_selection()

func _apply_board() -> void:
  var updated := level.duplicate(true)
  updated.title = title_input.text.strip_edges()
  updated.hint = hint_input.text.strip_edges()
  for field in ["title", "hint"]:
    if _has_delimiter(updated[field]):
      settings_error.text = "Remove #, {, or ; from the " + field + "."
      return
  updated.width = int(width_input.value)
  updated.height = int(height_input.value)
  updated.shape = "hexagon" if shape_input.selected == 1 else "rectangle"
  updated.two_star = int(two_star_input.value)
  updated.three_star = int(three_star_input.value)
  if updated.three_star >= 0 and (updated.two_star < 0 or updated.three_star > updated.two_star):
    settings_error.text = "The 3-star target must be no greater than the 2-star target."
    return
  var bounds := Rect2i(0, 0, updated.width, updated.height)
  for cell in updated.particles.keys() + updated.detectors.keys() + updated.walls.keys():
    if not bounds.has_point(cell) or not FORMAT.is_valid_cell(updated, cell):
      settings_error.text = "Remove the pieces outside the new dimensions first."
      return
  if _edit(updated): settings_dialog.hide()

func _cell_clicked(cell: Vector2i, secondary: bool) -> void:
  selected_cell = STATE.offset(cell)
  if secondary:
    _select_tool(Tool.INSPECT)
    if short_layout: _show_tools()
    return
  if inventory_mode or tool == Tool.INSPECT:
    _update_selection()
    if short_layout and tool == Tool.INSPECT and not inventory_mode: _show_tools()
    return
  var updated := level.duplicate(true)
  match tool:
    Tool.PARTICLE:
      updated.walls.erase(selected_cell)
      updated.particles[selected_cell] = paint_particle
    Tool.DETECTOR:
      if not level.detectors.has(selected_cell) and detector_cell == BOARD.NO_CELL and not detector_brush.is_empty():
        _set_detector(selected_cell, detector_brush.duplicate())
      else:
        detector_cell = selected_cell
        _update_selection()
        if short_layout: _show_tools()
      return
    Tool.WALL:
      if level.detectors.has(selected_cell) or level.particles.has(selected_cell):
        _feedback("Erase the particle or detector before placing a wall.", true)
        _update_selection()
        return
      updated.walls[selected_cell] = true
    Tool.ERASE:
      _erase(selected_cell)
      return
  _edit(updated)

func _erase(cell: Vector2i) -> void:
  var updated := level.duplicate(true)
  updated.particles.erase(cell)
  updated.detectors.erase(cell)
  updated.walls.erase(cell)
  _edit(updated)

func _edit(updated: Dictionary) -> bool:
  return _commit(FORMAT.apply_changes(source, level, updated))

func _commit(text: String) -> bool:
  var parsed := FORMAT.parse(text)
  if parsed.has("error"):
    _feedback(parsed.error, true)
    return false
  if text != source:
    undo_stack.append(source)
    redo_stack.clear()
  _set_source(text)
  return true

func _set_source(text: String) -> void:
  level = FORMAT.parse(text)
  source = text
  board_view.board = STATE.new(level, true)
  undo_button.disabled = undo_stack.is_empty()
  redo_button.disabled = redo_stack.is_empty()
  document_name.text = ("Untitled.vlevel" if path.is_empty() else path.get_file()) + (" *" if source != saved_source else "")
  document_name.tooltip_text = path
  var message := FORMAT.playable(level)
  play_button.disabled = not message.is_empty()
  play_button.tooltip_text = message
  _feedback(message)
  if not FORMAT.is_valid_cell(level, selected_cell): selected_cell = BOARD.NO_CELL
  if not FORMAT.is_valid_cell(level, detector_cell): detector_cell = BOARD.NO_CELL
  _update_selection()

func _update_selection() -> void:
  board_view.selected = STATE.axial(selected_cell) if selected_cell != BOARD.NO_CELL else BOARD.NO_CELL
  board_view.preview_particle = paint_particle if not inventory_mode and tool == Tool.PARTICLE else ""
  if selected_cell == BOARD.NO_CELL:
    cell_details.text = "%d × %d %s hexes" % [level.width, level.height, level.get("shape", "rectangle")]
  else:
    var description: String = board_view.describe(board_view.selected)
    cell_details.text = "Hex (%d, %d)   %s" % [selected_cell.x, selected_cell.y, description if not description.is_empty() else "Empty"]
  cell_details.tooltip_text = cell_details.text
  board_view.tooltip_text = board_view.describe(board_view.hovered)
  board_view.queue_redraw()
  _refresh_tools()

func _refresh_tools() -> void:
  build_tab.theme_type_variation = "" if inventory_mode else "PrimaryButton"
  inventory_tab.theme_type_variation = "PrimaryButton" if inventory_mode else ""
  var total := _inventory_total()
  inventory_tab.text = "Inventory · %d" % total if total > 0 else "Inventory"
  tools.visible = not inventory_mode
  for i in range(tool_buttons.size()):
    tool_buttons[i].theme_type_variation = "PrimaryButton" if i == tool else ""
  var detector_mode := not inventory_mode and tool == Tool.DETECTOR
  var particle_mode := not inventory_mode and tool == Tool.PARTICLE
  palette.visible = particle_mode or detector_mode or inventory_mode
  palette.configure(detector_mode, paint_particle if particle_mode else "")
  copy_detector.visible = detector_mode and detector_cell != BOARD.NO_CELL and level.detectors.has(detector_cell)
  inspector_actions.visible = not inventory_mode and tool == Tool.INSPECT
  if inspector_actions.visible: _refresh_inspector()
  var counts := {}
  var counts_mode := ""
  if inventory_mode:
    inspector_title.text = "Starting inventory"
    summary.text = "Choose a particle to add one."
    counts = level.inventory
    counts_mode = "inventory"
  elif detector_mode:
    var recipe := _current_requirements()
    for kind in recipe: counts[kind] = int(counts.get(kind, 0)) + 1
    counts_mode = "detector"
    if detector_cell == BOARD.NO_CELL:
      inspector_title.text = "Detector brush"
      summary.text = "Choose requirements, then paint a hex." if recipe.is_empty() else "Paint an empty hex or select a detector to edit it."
    else:
      inspector_title.text = "Detector at (%d, %d)" % [detector_cell.x, detector_cell.y]
      summary.text = "Choose the particles this detector requires."
  else:
    inspector_title.text = "Paint %s" % PARTICLES.label(paint_particle) if particle_mode else TOOL_NAMES[tool]
    summary.text = TOOL_HINTS[tool]
  _refresh_counts(counts, counts_mode)

func _refresh_counts(counts: Dictionary, mode: String) -> void:
  count_scroll.visible = not counts.is_empty()
  if _shown_counts == counts and _counts_mode == mode: return
  _shown_counts = counts.duplicate()
  _counts_mode = mode
  clear_children(counts_list)
  _layout_dock()
  for kind in counts:
    var row := HBoxContainer.new()
    counts_list.add_child(row)
    if PARTICLES.TYPES.has(kind):
      var icon := TextureRect.new()
      icon.texture = board_view.particle_texture(kind)
      icon.custom_minimum_size = Vector2(20, 20)
      icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
      icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
      row.add_child(icon)
    var label := UI.label(PALETTE.display_name(kind))
    label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    row.add_child(label)
    var amount := UI.label(str(counts[kind]))
    amount.custom_minimum_size.x = 20
    amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    row.add_child(amount)
    var change := _change_inventory if mode == "inventory" else _change_requirement
    for delta in [-1, 1]:
      var button := UI.button(row, "−" if delta < 0 else "+", change.bind(kind, delta))
      button.action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE
      button.custom_minimum_size = Vector2(30, 31)
      button.tooltip_text = ("Remove one %s" if delta < 0 else "Add one %s") % PALETTE.display_name(kind)

func _refresh_inspector() -> void:
  clear_children(inspector_actions)
  if selected_cell == BOARD.NO_CELL: return
  var particle: String = level.particles.get(selected_cell, "")
  if not particle.is_empty():
    UI.button(inspector_actions, "Pick %s" % PARTICLES.label(particle), _pick_from_hex.bind(particle))
    UI.button(inspector_actions, "Remove particle", _remove_piece.bind("particles"))
  if level.detectors.has(selected_cell):
    UI.button(inspector_actions, "Edit detector", _select_tool.bind(Tool.DETECTOR))
    UI.button(inspector_actions, "Remove detector", _remove_piece.bind("detectors"))
  if level.walls.has(selected_cell):
    UI.button(inspector_actions, "Remove wall", _remove_piece.bind("walls"))

func _pick_from_hex(kind: String) -> void:
  paint_particle = kind
  _select_tool(Tool.PARTICLE)
  if short_layout: _show_board()

func _remove_piece(layer: String) -> void:
  var updated := level.duplicate(true)
  updated[layer].erase(selected_cell)
  _edit(updated)

func _feedback(message: String, error := false) -> void:
  status.text = message
  status.visible = not message.is_empty()
  status.add_theme_color_override("font_color", UI.ERROR if error else UI.MUTED)

func _undo() -> void:
  if undo_stack.is_empty(): return
  redo_stack.append(source)
  _set_source(undo_stack.pop_back())

func _redo() -> void:
  if redo_stack.is_empty(): return
  undo_stack.append(source)
  _set_source(redo_stack.pop_back())

func _confirm_discard(action: Callable) -> void:
  pending = action
  if source != saved_source: confirm.popup_centered()
  else: pending.call()

func _new_document() -> void:
  _load_document("", FORMAT.EMPTY_SOURCE)

func _load_document(filename: String, text: String, original: Variant = null) -> void:
  path = filename
  saved_source = text if original == null else original
  undo_stack.clear()
  redo_stack.clear()
  selected_cell = BOARD.NO_CELL
  detector_cell = BOARD.NO_CELL
  detector_brush.clear()
  _set_source(text)

func _show_file(saving: bool) -> void:
  var error := DirAccess.make_dir_recursive_absolute(CATALOG.CUSTOM)
  if error != OK:
    _feedback("Could not open the custom puzzle folder. %s" % error_string(error), true)
    return
  file_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE if saving else FileDialog.FILE_MODE_OPEN_FILE
  file_dialog.title = "Save Vacuum puzzle" if saving else "Open Vacuum puzzle"
  var directory := path.get_base_dir() if not path.is_empty() and not path.begins_with("res://") else CATALOG.CUSTOM
  file_dialog.current_dir = ProjectSettings.globalize_path(directory) if file_dialog.access == FileDialog.ACCESS_FILESYSTEM else directory
  var suggestion: String = level.title.validate_filename() if not level.title.is_empty() else "Untitled"
  file_dialog.current_file = (suggestion + ".vlevel" if path.is_empty() else path.get_file()) if saving else ""
  file_dialog.popup_centered_clamped(Vector2i(780, 550), 0.88)

func _file_selected(filename: String) -> void:
  if file_dialog.file_mode == FileDialog.FILE_MODE_SAVE_FILE:
    _write_file(filename if filename.get_extension().to_lower() == "vlevel" else filename + ".vlevel")
    return
  if filename.get_extension().to_lower() != "vlevel":
    _feedback("Choose a .vlevel file.", true)
    return
  var file := FileAccess.open(filename, FileAccess.READ)
  if file == null:
    _feedback("Could not open the puzzle. %s" % error_string(FileAccess.get_open_error()), true)
    return
  var text := file.get_as_text()
  var parsed := FORMAT.parse(text)
  if parsed.has("error"):
    _feedback(parsed.error, true)
    _open_for_repair.call_deferred(filename, text, parsed.error)
    return
  _load_document(filename, text)

func _open_for_repair(filename: String, text: String, error: String) -> void:
  _open_source()
  source_import_path = filename
  source_import_original = text
  code.text = text
  source_error.text = error

func _save() -> void:
  if path.is_empty() or path.begins_with("res://"):
    _show_file(true)
  else:
    _write_file(path)

func _write_file(filename: String) -> void:
  var temporary := "%s.%d.tmp" % [filename, Time.get_ticks_usec()]
  var file := FileAccess.open(temporary, FileAccess.WRITE)
  if file == null:
    _feedback("Could not save the puzzle. %s" % error_string(FileAccess.get_open_error()), true)
    return
  file.store_string(source)
  file.flush()
  var error := file.get_error()
  file.close()
  if error == OK: error = DirAccess.rename_absolute(temporary, filename)
  if error != OK:
    DirAccess.remove_absolute(temporary)
    _feedback("Could not save the puzzle. %s" % error_string(error), true)
    return
  path = filename
  saved_source = source
  _set_source(source)
  _feedback("Saved " + filename.get_file())

func _open_source() -> void:
  source_import_path = ""
  source_import_original = ""
  code.text = source
  source_error.text = ""
  source_dialog.popup_centered_clamped(Vector2i(720, 500), 0.9)
  code.grab_focus()

func _apply_source() -> void:
  var parsed := FORMAT.parse(code.text)
  if parsed.has("error"):
    source_error.text = parsed.error
    return
  if source_import_path.is_empty(): _commit(code.text)
  else: _load_document(source_import_path, code.text, source_import_original)
  source_dialog.hide()

func _playtest() -> void:
  if is_instance_valid(playtest) or not FORMAT.playable(level).is_empty(): return
  content.get_parent().hide()
  playtest = GAME.instantiate()
  playtest.level_override = level.duplicate(true)
  playtest.exit_playtest_requested.connect(_end_playtest)
  add_child(playtest)

func _end_playtest() -> void:
  playtest.queue_free()
  playtest = null
  content.get_parent().show()

func _has_delimiter(value: String) -> bool:
  return "#" in value or "{" in value or ";" in value
