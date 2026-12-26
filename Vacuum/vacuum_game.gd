extends "res://Vacuum/vacuum_workspace.gd"

signal exit_playtest_requested

const FORMAT = preload("res://Vacuum/vacuum_level.gd")
const STATE = preload("res://Vacuum/vacuum_board_state.gd")
const CATALOG = preload("res://Vacuum/vacuum_catalog.gd")
const PARTICLES = preload("res://Particles/particle_catalog.gd")
const RULES = preload("res://Vacuum/vacuum_reactions.gd")

var level_override: Dictionary = {}
var level: Dictionary
var level_path := ""
var score_key := ""
var state
var best_turns := -1
var selected_id := 0
var selected_inventory := ""
var inspected := BOARD.NO_CELL
var selection_text: Label
var turn_label: Label
var score_label: Label
var result_label: Label
var product_prompt: Label
var status: Label
var inventory_list: HFlowContainer
var detector_list: VBoxContainer
var stack_list: HFlowContainer
var undo_button: Button
var wait_button: Button
var inventory_buttons := {}
var empty_inventory: Label
var _completion_recorded := false

func _ready() -> void:
  build_workspace()
  UI.button(toolbar, "Back to editor" if not level_override.is_empty() else "Puzzles", _leave)
  var title := UI.label("Vacuum")
  UI.heading(title, 22)
  toolbar.add_child(title)
  var path: String = Global.selected_vacuum_level
  if level_override.is_empty():
    level_path = path
    var source := FileAccess.get_file_as_string(path)
    score_key = CATALOG.score_key(path, source)
    level = FORMAT.parse(source)
  else:
    level = level_override
  var error := FORMAT.playable(level)
  if not error.is_empty():
    add_wrapped(sidebar, error)
    return
  title.text = level.title if not level.title.is_empty() else ("Vacuum playtest" if path.is_empty() or not level_override.is_empty() else path.get_file().get_basename())
  title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
  title.custom_minimum_size.x = 160
  undo_button = UI.button(toolbar, "Undo", _undo)
  wait_button = UI.button(toolbar, "Wait", _wait_turn)
  wait_button.tooltip_text = "Advance one turn without moving."
  UI.button(toolbar, "Restart", _restart)
  product_prompt = add_wrapped(content)
  product_prompt.add_theme_color_override("font_color", UI.ACCENT)
  content.move_child(product_prompt, body.get_index())
  turn_label = add_wrapped(sidebar)
  UI.heading(turn_label, 22)
  score_label = add_wrapped(sidebar, "", true)
  var targets := PackedStringArray()
  if int(level.get("two_star", -1)) >= 0: targets.append("2 stars: %d turns or fewer" % level.two_star)
  if int(level.get("three_star", -1)) >= 0: targets.append("3 stars: %d turns or fewer" % level.three_star)
  if not targets.is_empty(): add_wrapped(sidebar, "\n".join(targets), true)
  result_label = add_wrapped(sidebar)
  result_label.add_theme_color_override("font_color", UI.ACCENT)
  if not level.hint.is_empty(): add_wrapped(sidebar, level.hint, true)
  selection_text = add_wrapped(sidebar)
  stack_list = HFlowContainer.new()
  sidebar.add_child(stack_list)
  status = add_wrapped(sidebar, "", true)
  var inventory_title := add_wrapped(sidebar, "Inventory")
  UI.heading(inventory_title, 16)
  inventory_list = HFlowContainer.new()
  sidebar.add_child(inventory_list)
  empty_inventory = add_wrapped(sidebar, "Empty", true)
  var detector_title := add_wrapped(sidebar, "Detectors")
  UI.heading(detector_title, 16)
  detector_list = VBoxContainer.new()
  sidebar.add_child(detector_list)
  board_view.cell_clicked.connect(_cell_clicked)
  best_turns = CATALOG.best(score_key)
  _restart()

func _restart() -> void:
  state = STATE.new(level)
  board_view.board = state
  inspected = BOARD.NO_CELL
  selected_id = 0
  selected_inventory = ""
  _completion_recorded = false
  _refresh()

func _leave() -> void:
  if level_override.is_empty(): get_tree().change_scene_to_file("res://Vacuum/vacuum_select.tscn")
  else: exit_playtest_requested.emit()

func _undo() -> void:
  state.undo()
  _completion_recorded = false
  _refresh()

func _wait_turn() -> void:
  state.wait_turn()
  _refresh()

func _unhandled_key_input(event: InputEvent) -> void:
  if state == null or not (event is InputEventKey and event.pressed and not event.echo): return
  if event.keycode == KEY_Z and UI.is_primary_shortcut(event): _undo()
  elif event.keycode == KEY_ESCAPE:
    selected_id = 0
    selected_inventory = ""
    inspected = BOARD.NO_CELL
    _refresh()
  else: return
  get_viewport().set_input_as_handled()

func _cell_clicked(cell: Vector2i, secondary: bool) -> void:
  if state.product_pending():
    if not secondary and state.place_product(cell):
      inspected = cell
      _refresh()
    return
  inspected = cell
  if not secondary and not selected_inventory.is_empty():
    if state.place(selected_inventory, cell):
      if not state.inventory.has(selected_inventory): selected_inventory = ""
    else:
      state.events.assign(["Choose an open, matching detector, or reacting hex."])
  elif not secondary and selected_id != 0 and state.move(selected_id, cell):
    if state.particles.has(selected_id): inspected = state.particles[selected_id].cell
  else:
    selected_inventory = ""
    var ids: Array = state.occupants(cell)
    selected_id = ids[(ids.find(selected_id) + 1) % ids.size()] if not ids.is_empty() else 0
    state.events.clear()
  _refresh()

func _select_inventory(kind: String) -> void:
  selected_inventory = "" if kind == selected_inventory else kind
  selected_id = 0
  inspected = BOARD.NO_CELL
  _refresh()

func _select_stack(id: int) -> void:
  selected_id = id
  selected_inventory = ""
  _refresh()

func _select_detector(cell: Vector2i) -> void:
  inspected = cell
  selected_id = 0
  selected_inventory = ""
  _refresh()

func _refresh() -> void:
  var placing_product: bool = state.product_pending()
  if placing_product:
    selected_id = 0
    selected_inventory = ""
  if not state.particles.has(selected_id): selected_id = 0
  if selected_id != 0: inspected = state.particles[selected_id].cell
  var complete: bool = state.cleared()
  if complete and not _completion_recorded:
    _completion_recorded = true
    var error := CATALOG.record(score_key, state.turn)
    if error != OK: state.events.append("Could not save score. %s" % error_string(error))
    elif not level_path.is_empty() and (best_turns < 0 or state.turn < best_turns): best_turns = state.turn
  turn_label.text = "%d turn%s" % [state.turn, "" if state.turn == 1 else "s"]
  score_label.text = "Best %d turns · %d/3 stars" % [best_turns, CATALOG.stars(level, best_turns)] if best_turns >= 0 else "Best —"
  score_label.visible = not level_path.is_empty()
  result_label.text = "Board cleared · %d/3 stars" % CATALOG.stars(level, state.turn) if complete else ""
  result_label.visible = complete
  undo_button.disabled = not state.can_undo()
  wait_button.disabled = complete or placing_product
  product_prompt.visible = placing_product
  if placing_product:
    product_prompt.text = "Choose a highlighted hex for %s." % PARTICLES.label(state.next_product())
  board_view.selected = inspected
  board_view.selected_id = selected_id
  board_view.targets = state.product_targets() if placing_product else state.moves(selected_id)
  if not selected_inventory.is_empty():
    for x in range(state.width):
      for y in range(state.height):
        if not state.is_valid_offset(Vector2i(x, y)): continue
        var cell := STATE.axial(Vector2i(x, y))
        if state.can_place(selected_inventory, cell): board_view.targets[cell] = 1
  board_view.queue_redraw()
  _refresh_details()

func _refresh_details() -> void:
  clear_children(stack_list)
  clear_children(detector_list)
  if selected_id != 0:
    var entry: Dictionary = state.particles[selected_id]
    var profile: Vector2i = state.move_profile(selected_id)
    selection_text.text = "%s\n%d hex%s · %d turn%s" % [PARTICLES.label(entry.kind),
      profile.x, "es" if profile.x != 1 else "", profile.y, "s" if profile.y != 1 else ""]
    if RULES.unstable(entry.kind):
      var remaining := STATE.LIFETIME - int(state.turn) + int(entry.born)
      selection_text.text += "\nDecays in %d" % remaining if remaining > 0 else "\nWaiting for room to decay"
    var ids: Array = state.occupants(entry.cell)
    if ids.size() > 1:
      for id in ids:
        var kind: String = state.particles[id].kind
        _particle_button(stack_list, kind, _select_stack.bind(id)).theme_type_variation = "PrimaryButton" if id == selected_id else ""
  elif not selected_inventory.is_empty():
    selection_text.text = "Place %s for 1 turn." % PARTICLES.label(selected_inventory)
  elif state.product_pending():
    selection_text.text = ""
  else:
    selection_text.text = board_view.describe(inspected)
    if selection_text.text.is_empty(): selection_text.text = "Select a particle to show its moves."
  _refresh_inventory()
  var positions: Array = state.detectors.keys()
  positions.sort()
  for position in positions:
    var cell := STATE.axial(position)
    var detector: Array = state.detectors[position]
    var button := UI.button(detector_list, "(%d, %d)   %s" % [position.x, position.y, _requirements(detector)], _select_detector.bind(cell))
    button.disabled = state.product_pending()
    button.alignment = HORIZONTAL_ALIGNMENT_LEFT
    button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    button.tooltip_text = _requirements(detector)
  if positions.is_empty(): add_wrapped(detector_list, "None", true)
  status.text = "\n".join(state.events)
  status.visible = not status.text.is_empty()

func _refresh_inventory() -> void:
  for kind in inventory_buttons.keys():
    if state.inventory.has(kind): continue
    var retired: Button = inventory_buttons[kind]
    inventory_list.remove_child(retired)
    retired.queue_free()
    inventory_buttons.erase(kind)
  var row := 0
  for kind in PARTICLES.TYPES:
    if not state.inventory.has(kind): continue
    if not inventory_buttons.has(kind):
      inventory_buttons[kind] = _particle_button(inventory_list, kind, _select_inventory.bind(kind))
    var button: Button = inventory_buttons[kind]
    button.disabled = state.product_pending()
    inventory_list.move_child(button, row)
    button.text = "%s ×%d" % [PARTICLES.label(kind), state.inventory[kind]]
    button.theme_type_variation = "PrimaryButton" if kind == selected_inventory else ""
    button.tooltip_text = "Cancel placement" if kind == selected_inventory else "Place %s" % PARTICLES.label(kind)
    row += 1
  inventory_list.visible = row > 0
  empty_inventory.visible = row == 0

func _particle_button(parent: Control, kind: String, action: Callable) -> Button:
  var button := UI.button(parent, PARTICLES.label(kind), action)
  button.icon = board_view.particle_texture(kind)
  button.add_theme_constant_override("icon_max_width", 22)
  button.custom_minimum_size.y = 34
  button.action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE
  return button

func _requirements(detector: Array) -> String:
  if detector.is_empty(): return "Complete"
  var counts := {}
  for kind in detector: counts[kind] = int(counts.get(kind, 0)) + 1
  var names := PackedStringArray()
  for kind in counts:
    var label := "Any particle" if kind == "any" else PARTICLES.label(kind)
    names.append("%s ×%d" % [label, counts[kind]] if counts[kind] > 1 else label)
  return ", ".join(names)
