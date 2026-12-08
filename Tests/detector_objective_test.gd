extends Node

const GAME = preload("res://MainScene/level_game.tscn")
const EDITOR = preload("res://MainScene/level_editor.tscn")
const PARSER = preload("res://Levels/level_parser.gd")

const SOURCE := """5 x 5;
clear: {[electron AND photon]@a OR positron@b};
throughput_medal: {[(electron OR positron) AND photon]@a: period=4};
cost_medal: {30};
star_medal: {[electron AND photon]@a: period=2};
detector: {x=4,y=0,[electron OR positron OR photon],id=a,fixed=p};
detector: {x=4,y=1,[photon OR positron],id=b,fixed=p};
"""

func _ready() -> void:
  get_window().size = Vector2i(1280, 720)
  await get_tree().process_frame
  _check_game()
  await _check_editor()
  print("Detector objective checks passed")
  get_tree().quit()

func _check_game() -> void:
  var level := PARSER.parse(SOURCE)
  assert(not level.has("error"), str(level))
  assert(level.clear_ids == ["a", "b"] and level.clear_mode == "or")
  assert(PARSER.parse(SOURCE.replace("@b};", "@missing};")).has("error"))
  assert(PARSER.parse(SOURCE.replace("OR positron@b", "AND positron@a")).has("error"))
  var game = GAME.instantiate()
  game.editor_playtest = true
  game.level_override = level
  add_child(game)
  assert(game.buildings[0].accepted.size() == 3)
  game._on_particle_detected("electron", "a")
  game._on_particle_detected("photon", "b")
  assert(not game._clear_requirement_met(), "Both counts must come from detector A.")
  game._on_particle_detected("positron", "b")
  assert(game._clear_requirement_met(), "Detector B can satisfy the alternate condition.")
  game._clear_stats()
  game._on_particle_detected("electron", "a")
  game._on_particle_detected("photon", "a")
  assert(game._clear_requirement_met() and game.clear_progress.text.contains("[electron AND photon] ✓"))

  game.forecast_grid_ticks = 8.0
  game.forecast_counts = {"electron@a": 1, "positron@a": 1, "photon@a": 1, "photon@b": 10}
  game._refresh_output()
  game._update_clear(true)
  assert(game.output_rows[0].meter.period == 8.0)
  assert("throughput" not in game.earned_medals and "star" not in game.earned_medals)
  game.forecast_counts["photon@a"] = 2
  game._refresh_output()
  game._update_clear(false)
  assert(game.output_rows[0].meter.period == 4.0 and "throughput" not in game.earned_medals, "An unverified estimate cannot award an output medal.")
  game.forecast_verified = true
  game._refresh_output()
  game._update_clear(false)
  assert(game.output_rows[0].meter.period == 4.0 and "throughput" in game.earned_medals)
  assert("star" not in game.earned_medals)
  game.forecast_counts["electron@a"] = 4
  game.forecast_counts["photon@a"] = 4
  game._update_clear(false)
  assert("star" in game.earned_medals)
  game.free()

func _check_editor() -> void:
  var editor = EDITOR.instantiate()
  add_child(editor)
  editor._set_source(SOURCE.replace("[electron AND photon]@a OR", "a OR"))
  editor._board_click(Vector2i(4, 0), MOUSE_BUTTON_LEFT)
  var accepted: Control = editor.visual_fields.particles
  assert(accepted.is_visible_in_tree(), "Clicking a detector must show its accepted particles in the inspector.")
  assert(not editor.palette.visible and editor.game.editor_tool_panel == editor.inspector_panel)
  assert(accepted.buttons.is_empty() and not accepted.picker.disabled)
  _choose_particle(accepted.picker, "gluon")
  assert(accepted.source_text().ends_with(" OR gluon"))
  editor._open_properties()
  for field in editor.property_fields:
    if not field is LineEdit: assert(field.buttons.is_empty())
  editor.inspector_dialog.hide()

  editor._open_settings()
  var first: Dictionary = editor.clear_detectors.get_child(0).get_meta("condition")
  assert(first.choice.button_pressed and first.selection.selected == 0 and not first.expression.visible)
  first.selection.select(1)
  first.selection.item_selected.emit(1)
  assert(first.expression.visible)
  _choose_particle(first.expression.picker, "electron")
  first.expression.buttons["AND"].pressed.emit()
  _choose_particle(first.expression.picker, "positron")
  editor._apply_settings()
  assert(editor.settings_error.text.is_empty(), editor.settings_error.text)
  assert(editor.parsed.clear_targets.a.target == "[electron AND positron]@a")
  assert(editor.parsed.clear_targets.b.target == "positron@b")
  editor._open_settings()
  first = editor.clear_detectors.get_child(0).get_meta("condition")
  assert(first.choice.button_pressed and first.selection.selected == 1)
  assert(first.expression.source_text() == "electron AND positron")
  editor.settings_dialog.hide()
  editor._select_at(Vector2i(4, 1))
  editor._delete_selected()
  assert(editor.parsed.clear_ids == ["a"] and editor.parsed.clear_targets.a.target == "[electron AND positron]@a")

  get_window().size = Vector2i(390, 844)
  await get_tree().process_frame
  await get_tree().process_frame
  editor._board_click(Vector2i(4, 0), MOUSE_BUTTON_LEFT)
  assert(editor.inspect_button.is_visible_in_tree() and not editor.inspector_panel.visible)
  editor.inspect_button.pressed.emit()
  assert(editor.visual_fields.particles.is_visible_in_tree() and not editor.palette.visible)
  editor.tools_button.pressed.emit()
  assert(editor.palette.visible and not editor.inspector_panel.visible)
  editor.free()

func _choose_particle(picker: OptionButton, particle: String) -> void:
  for index in range(1, picker.item_count):
    if picker.get_item_metadata(index) == particle:
      picker.item_selected.emit(index)
      return
  assert(false, "Missing particle option " + particle)
