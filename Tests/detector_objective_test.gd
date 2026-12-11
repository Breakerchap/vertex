extends Node

const GAME = preload("res://MainScene/level_game.tscn")
const EDITOR = preload("res://MainScene/level_editor.tscn")
const PARSER = preload("res://Levels/level_parser.gd")
const PREVIEW = preload("res://Buildings/particle_preview.gd")
const FINITE_SOURCE := """5 x 5;
clear: {any: count=2};
throughput_medal: {time=8};
cost_medal: {30};
star_medal: {time: 4};
detector: {x=4,y=0,[neutron OR proton],id=a,fixed=p};
detector: {x=4,y=1,[neutron OR proton],id=b,fixed=p};
"""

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
  _check_finite_objective()
  _check_preview_layout()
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

func _check_finite_objective() -> void:
  var parsed := PARSER.parse(FINITE_SOURCE)
  assert(not parsed.has("error"), str(parsed))
  assert(parsed.clear_count.count == 2 and parsed.throughput_time == 8.0)
  assert(parsed.medals.star[0].time == 4.0)
  assert(PARSER.migrate_rates(FINITE_SOURCE) == FINITE_SOURCE)
  for invalid in ["0", "-1", "1.5", "inf"]:
    assert(PARSER.parse(FINITE_SOURCE.replace("count=2", "count=" + invalid)).has("error"))
  for invalid in ["0", "-1", "inf", "nan"]:
    assert(PARSER.parse(FINITE_SOURCE.replace("time=8", "time=" + invalid)).has("error"))
    assert(PARSER.parse(FINITE_SOURCE.replace("time: 4", "time: " + invalid)).has("error"))
  assert(PARSER.parse(FINITE_SOURCE.replace("any: count=2", "any@missing: count=2")).has("error"))
  assert(PARSER.parse(FINITE_SOURCE.replace("clear: {any: count=2};", "clear: {any: count=2}; clear: {a};")).has("error"))
  var game = GAME.instantiate()
  game.editor_playtest = true
  game.level_override = parsed
  add_child(game)
  game.begin_run()
  assert(game.finite_progress.text.contains("0 / 2") and game.finite_progress.text.contains("8 ticks left"))
  game._on_particle_detected("neutron", "a")
  game._on_simulation_stepped(1.0)
  assert(not game.completed and game.finite_progress.text.contains("4 ticks left"))
  game._on_particle_detected("proton", "b")
  game._on_simulation_stepped(1.0)
  assert(game.completed and is_equal_approx(game.completion_ticks, 8.0))
  assert("throughput" in game.earned_medals and "star" not in game.earned_medals)
  assert(game.forecast == null, "A timed-only level must not forecast sustained output.")
  game._on_simulation_stepped(1.0)
  assert(is_equal_approx(game.completion_ticks, 8.0), "Completion time must stay frozen.")
  game.stop_to_build()
  game.begin_run()
  assert(game.completion_ticks < 0.0 and game.finite_progress.text.contains("8 ticks left"))
  game._on_simulation_stepped(3.0)
  assert(game.finite_progress.text.contains("Time up") and not game.completed)
  game._on_particle_detected("neutron", "a")
  game._on_particle_detected("neutron", "b")
  game._on_simulation_stepped(0.25)
  assert(game.completed and "cost" in game.earned_medals and "throughput" not in game.earned_medals and "star" not in game.earned_medals)
  game.stop_to_build()
  game.begin_run()
  game._on_particle_detected("neutron", "a")
  game._on_particle_detected("proton", "b")
  game._on_simulation_stepped(1.0)
  assert("throughput" in game.earned_medals and "star" in game.earned_medals)
  game.free()

func _check_preview_layout() -> void:
  var preview := PREVIEW.new()
  preview.show_particles(["neutron", "proton"])
  var two := preview._icon_layout()
  assert(two[0].position.y == two[1].position.y)
  preview.show_particles(["neutron", "proton", "delta_minus", "delta_plus", "z_boson"])
  var five := preview._icon_layout()
  assert(five.size() == 5 and five[0].size.x > 84.0 / 5.0)
  assert(five[0].position.y == five[2].position.y and five[3].position.y > five[2].position.y)
  assert(is_equal_approx(five[3].position.x + five[4].end.x, 0.0), "The shorter row should be centred.")
  preview.emitter_preview = true
  assert(preview._icon_layout()[0].size.x > 96.0 / 5.0)
  preview.free()

func _check_editor() -> void:
  var editor = EDITOR.instantiate()
  add_child(editor)
  editor._set_source(FINITE_SOURCE)
  editor._open_settings()
  assert(not editor.clear_settings.visible and not editor.throughput_settings.visible and not editor.star_settings.visible)
  editor.title_input.text = "Finite test"
  editor._apply_settings()
  assert(editor.settings_error.text.is_empty(), editor.settings_error.text)
  assert(editor.parsed.clear_count.count == 2 and editor.parsed.throughput_time == 8.0 and editor.parsed.medals.star[0].time == 4.0)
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
