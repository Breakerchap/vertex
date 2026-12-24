extends Control

const UI = preload("res://MainScene/workspace_theme.gd")
const CATALOG = preload("res://Vacuum/vacuum_catalog.gd")
const FORMAT = preload("res://Vacuum/vacuum_level.gd")
const LEVELS = preload("res://Levels/level_catalog.gd")

var chapters: Array[Dictionary] = []
var group: OptionButton
var rows: VBoxContainer
var list: ScrollContainer

func _ready() -> void:
  theme = UI.theme()
  var background := ColorRect.new()
  background.color = UI.BACKGROUND
  background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
  add_child(background)
  var frame := UI.margin(24)
  frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
  add_child(frame)
  var panel := PanelContainer.new()
  panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
  frame.add_child(panel)
  var fit := func() -> void: panel.custom_minimum_size.x = minf(580.0, frame.size.x)
  frame.resized.connect(fit)
  fit.call()
  var margin := UI.margin(16)
  panel.add_child(margin)
  var column := VBoxContainer.new()
  margin.add_child(column)
  var header := HBoxContainer.new()
  column.add_child(header)
  UI.button(header, "Vertex", func() -> void: get_tree().change_scene_to_file("res://MainScene/level_select.tscn"))
  var title := UI.label("Vacuum")
  UI.heading(title, 28)
  header.add_child(title)
  chapters = LEVELS.chapters()
  group = OptionButton.new()
  group.fit_to_longest_item = false
  group.tooltip_text = "Choose a chapter, custom puzzles, or Endless."
  column.add_child(group)
  for chapter in chapters: group.add_item(chapter.title)
  group.add_item("Custom puzzles")
  group.add_item("Endless")
  group.item_selected.connect(_refresh)
  list = UI.vertical_scroll()
  list.size_flags_vertical = Control.SIZE_EXPAND_FILL
  column.add_child(list)
  rows = VBoxContainer.new()
  rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  list.add_child(rows)
  var actions := HFlowContainer.new()
  column.add_child(actions)
  UI.button(actions, "Vacuum editor", _open_editor)
  if OS.has_feature("pc"): UI.button(actions, "Custom puzzles folder", _custom_folder)
  var directory: String = Global.selected_vacuum_level.get_base_dir()
  for i in range(chapters.size()):
    if chapters[i].path == directory: group.select(i)
  if directory == CATALOG.CUSTOM: group.select(chapters.size())
  if directory == CATALOG.VERIFIED: group.select(chapters.size() + 1)
  _refresh(group.selected)
  get_window().focus_entered.connect(func() -> void: _refresh(group.selected))

func _refresh(index: int) -> void:
  for child in rows.get_children():
    rows.remove_child(child)
    child.queue_free()
  list.scroll_vertical = 0
  if index < chapters.size():
    var chapter: Dictionary = chapters[index]
    var entries := CATALOG.entries(chapter.path, int(chapter.get("order", index + 1)))
    for entry in entries: _add_entry(entry)
    if entries.is_empty(): _note("No Vacuum puzzles in this chapter yet.")
  elif index == chapters.size():
    var entries := CATALOG.entries(CATALOG.CUSTOM)
    for entry in entries: _add_entry(entry)
    if entries.is_empty(): _note("Create a puzzle in the Vacuum editor to play it here.")
  else:
    var slots := CATALOG.verified_entries()
    var found := false
    for i in range(slots.size()):
      var entry: Dictionary = slots[i]
      if entry.is_empty(): break
      found = true
      var best := _add_entry(entry, "%d. " % (i + 1))
      if not str(entry.error).is_empty(): break
      if best < 0: break
    if not found: _note("Endless opens when the first verified puzzle is added.")

func _add_entry(entry: Dictionary, prefix := "") -> int:
  var row := HBoxContainer.new()
  rows.add_child(row)
  var path: String = entry.get("path", "")
  var button := UI.button(row, prefix + str(entry.get("title", "Unavailable puzzle")), _play.bind(path))
  button.alignment = HORIZONTAL_ALIGNMENT_LEFT
  button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
  button.custom_minimum_size.y = 43
  button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  if not entry.error.is_empty():
    button.disabled = true
    button.tooltip_text = entry.error
    button.text += " (invalid)"
    return -1
  var best := CATALOG.best(CATALOG.score_key(path, FileAccess.get_file_as_string(path)))
  if best >= 0:
    var level := FORMAT.parse(FileAccess.get_file_as_string(path))
    row.add_child(UI.label("%d/3 stars · %d turn%s" % [CATALOG.stars(level, best), best, "" if best == 1 else "s"]))
  return best

func _note(message: String) -> void:
  var label := UI.label(message)
  UI.muted(label)
  label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  rows.add_child(label)

func _play(path: String) -> void:
  Global.selected_vacuum_level = path
  get_tree().change_scene_to_file("res://Vacuum/vacuum_game.tscn")

func _open_editor() -> void:
  Global.open_vacuum_editor = true
  get_tree().change_scene_to_file("res://MainScene/level_editor.tscn")

func _custom_folder() -> void:
  var error := DirAccess.make_dir_recursive_absolute(CATALOG.CUSTOM)
  if error == OK: error = OS.shell_open(ProjectSettings.globalize_path(CATALOG.CUSTOM))
  if error != OK: _note("Could not open custom puzzles. %s" % error_string(error))
