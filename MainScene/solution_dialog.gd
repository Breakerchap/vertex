extends AcceptDialog

signal load_requested(snapshot: Dictionary)

const SOLUTIONS = preload("res://Levels/level_solution.gd")
const UI = preload("res://MainScene/workspace_theme.gd")

var store: SOLUTIONS
var capture_build: Callable
var name_input: LineEdit
var list: ItemList
var status: Label
var load_button: Button
var export_button: Button
var delete_button: Button
var delete_dialog: ConfirmationDialog
var pending_delete := ""
var pending_delete_directory := ""
var file_dialog: FileDialog
var saves: Array[Dictionary] = []
var export_data: Dictionary

func configure(level_path: String, level: Dictionary, capture: Callable) -> void:
  store = SOLUTIONS.new(level_path, level)
  capture_build = capture
  ok_button_text = "Close"
  var content := VBoxContainer.new()
  add_child(content)
  var save_row := HBoxContainer.new()
  content.add_child(save_row)
  name_input = LineEdit.new()
  name_input.placeholder_text = "Solution name (optional)"
  name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  name_input.text_submitted.connect(func(_value: String) -> void: _save_current())
  save_row.add_child(name_input)
  UI.button(save_row, "Save current", _save_current).theme_type_variation = "PrimaryButton"
  list = ItemList.new()
  list.custom_minimum_size.y = 120
  list.size_flags_vertical = Control.SIZE_EXPAND_FILL
  list.item_selected.connect(func(_index: int) -> void: _update_buttons())
  list.item_activated.connect(_load_saved)
  content.add_child(list)
  var actions := HBoxContainer.new()
  content.add_child(actions)
  load_button = UI.button(actions, "Load", _load_saved)
  export_button = UI.button(actions, "Export…", _choose_file.bind(FileDialog.FILE_MODE_SAVE_FILE))
  UI.button(actions, "Import…", _choose_file.bind(FileDialog.FILE_MODE_OPEN_FILE))
  delete_button = UI.button(actions, "Delete", _confirm_delete)
  delete_dialog = ConfirmationDialog.new()
  delete_dialog.title = "Delete solution?"
  delete_dialog.ok_button_text = "Delete"
  add_child(delete_dialog)
  delete_dialog.confirmed.connect(_delete_saved)
  status = UI.label("")
  status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  status.max_lines_visible = 3
  UI.muted(status)
  content.add_child(status)
  file_dialog = FileDialog.new()
  file_dialog.mode_overrides_title = false
  file_dialog.access = FileDialog.ACCESS_FILESYSTEM
  file_dialog.use_native_dialog = true
  file_dialog.display_mode = FileDialog.DISPLAY_LIST
  file_dialog.deleting_enabled = false
  file_dialog.add_filter("*" + SOLUTIONS.EXTENSION, "Vertex solutions", "application/octet-stream,application/json")
  UI.setup_dialog(file_dialog, get_parent(), "Solution file")
  file_dialog.file_selected.connect(_file_selected)
  file_dialog.canceled.connect(func() -> void: _show.call_deferred())

func open() -> void:
  _refresh_list()
  status.text = "No saved solutions for this level." if saves.is_empty() else ""
  _show()

func _show() -> void:
  popup_centered_clamped(Vector2i(420, 340), 0.9)

func _refresh_list() -> void:
  saves = store.saved_entries()
  list.clear()
  for index in range(saves.size()):
    var solution_name: String = saves[index].name
    list.add_item(solution_name if not solution_name.is_empty() else "Solution %d" % (saves.size() - index))
  if not saves.is_empty(): list.select(0)
  _update_buttons()

func _update_buttons() -> void:
  var has_selection := list.is_anything_selected()
  load_button.disabled = not has_selection
  export_button.disabled = not has_selection
  delete_button.disabled = not has_selection

func _confirm_delete() -> void:
  if not list.is_anything_selected(): return
  var index := list.get_selected_items()[0]
  pending_delete = saves[index]["_local_filename"]
  pending_delete_directory = saves[index]["_local_directory"]
  delete_dialog.dialog_text = "Permanently delete %s?" % list.get_item_text(index)
  delete_dialog.popup_centered()

func _delete_saved() -> void:
  if pending_delete.is_empty(): return
  var error := store.delete_saved(pending_delete, pending_delete_directory)
  pending_delete = ""
  pending_delete_directory = ""
  _refresh_list()
  status.text = "Solution deleted." if error == OK else "Could not delete solution (%s)." % error_string(error)

func _save_current() -> void:
  var data := store.capture(capture_build.call(), name_input.text)
  var error := store.save(data)
  if error != OK:
    status.text = "Could not save solution (%s)." % error_string(error)
    return
  name_input.clear()
  _refresh_list()
  status.text = "Solution saved."

func _load_saved(index := -1) -> void:
  if not list.is_anything_selected(): return
  _load_solution(saves[list.get_selected_items()[0] if index < 0 else index])

func _load_solution(data: Dictionary) -> bool:
  var snapshot := store.restore(data)
  if snapshot.has("error"):
    status.text = snapshot.error
    return false
  hide()
  load_requested.emit(snapshot)
  return true

func _choose_file(mode: FileDialog.FileMode) -> void:
  var exporting := mode == FileDialog.FILE_MODE_SAVE_FILE
  if exporting and not list.is_anything_selected(): return
  file_dialog.file_mode = mode
  if exporting:
    var index := list.get_selected_items()[0]
    export_data = saves[index].duplicate(true)
    export_data.erase("_local_filename")
    export_data.erase("_local_directory")
    file_dialog.current_file = list.get_item_text(index).left(80).validate_filename() + SOLUTIONS.EXTENSION
  else:
    file_dialog.current_file = ""
  file_dialog.title = "Export solution" if exporting else "Import solution"
  hide()
  file_dialog.popup_centered_clamped(Vector2i(720, 520), 0.9)

func _file_selected(path: String) -> void:
  var device_file := path.begins_with("content://")
  if file_dialog.file_mode == FileDialog.FILE_MODE_SAVE_FILE:
    if not device_file and not path.to_lower().ends_with(SOLUTIONS.EXTENSION):
      path += SOLUTIONS.EXTENSION
      if FileAccess.file_exists(path):
        status.text = "A file with that name already exists. Select it explicitly to replace it."
        _show.call_deferred()
        return
    var error := SOLUTIONS.write(path, export_data)
    status.text = "Solution exported." if error == OK else "Could not export solution (%s)." % error_string(error)
  else:
    var data := SOLUTIONS.read(path)
    if data.has("error"):
      status.text = data.error
    elif _load_solution(data):
      name_input.text = data.name
      return
  _show.call_deferred()
