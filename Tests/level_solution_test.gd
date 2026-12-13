extends Node

const GAME = preload("res://MainScene/level_game.tscn")
const EDITOR = preload("res://MainScene/level_editor.tscn")
const PARSER = preload("res://Levels/level_parser.gd")
const SOLUTION = preload("res://Levels/level_solution.gd")
const SAVE_PATHS = preload("res://Levels/level_save_paths.gd")

const BUILD_69_PATH := "res://Levels/Electromagnetism/01 - First Contact.level"
const BUILD_70_PATH := "res://Levels/1 - Electromagnetism/01 - First Contact.level"
# Source as shipped in build-69, not read from the current level.
const BUILD_69_FIRST_CONTACT := """title: 01 - First Contact;
order: 1
9 x 6;

throughput_medal: {period=4};
cost_medal: {0};
star_medal: {hit_stars: true};
star: {x=2, y=2};
star: {x=4, y=3};

emitter: {x=1, y=2, E, [electron], period=4, fixed=pr}
emitter: {x=7, y=2, W, [positron], period=4, fixed=pr}
wall: {x=5, y=2}
detector: {x=4, y=4, [photon], fixed=p}
"""

const FIXTURE := """5 x 5;
throughput_medal: {any@d1: period=4; any@d2: period=4};
cost_medal: {30};
star_medal: {[electron OR positron]@d2: period=2};
detector: {x=4,y=0,[electron],id=d1,fixed=p};
detector: {x=4,y=1,[electron OR positron],id=d2,fixed=p};
emitter: {x=0,y=0,E,[electron],period=1.5,fixed=p};
magnet: {x=1,y=1,polarity=-};
wall: {x=2,y=3};
inventory: {filter=1,edge_wall=1};
no_build: {x=4,y=4};
"""

func _ready() -> void:
  _check_build_69_save_compatibility()
  _check_c2_compatible_import()
  Global.selected_level = "user://solution-test.level"
  var game = GAME.instantiate()
  game.level_override = PARSER.parse(FIXTURE)
  assert(not game.level_override.has("error"), str(game.level_override))
  add_child(game)
  var dialog = game.solutions
  var directory := ProjectSettings.globalize_path("res://.godot/solution-test-%s" % OS.get_process_id())
  dialog.store.directory = directory
  dialog.open()
  await get_tree().process_frame
  assert(dialog.size.y <= 400, "The empty-state message should not stretch the dialog before it has its final width.")
  assert(dialog.load_button.disabled and dialog.export_button.disabled and dialog.delete_button.disabled)
  assert(game._place_inventory_building("filter", Vector2i(2, 2)))
  assert(game._place_inventory_building("edge_wall", Vector2i(2, 2), "N"))
  game.selected_building = game._building_at(Vector2i(2, 2))
  game._rotate_selected()
  game.selected_building = game._building_at(Vector2i(1, 1))
  game._move_selected_to(Vector2i(1, 2))
  game._rotate_selected()
  assert(game.remove_button.disabled)
  game._remove_selected()
  assert(game._building_at(Vector2i(1, 2)).polarity == 1, "Players can move and rotate a starting piece but cannot remove it.")
  game.selected_building = game._building_at(Vector2i(0, 0))
  game._rotate_selected()
  game.selected_building = game._building_at(Vector2i(2, 3))
  game._remove_selected()

  dialog.name_input.text = "  Magnet route  "
  dialog._save_current()
  assert(dialog.list.get_item_text(0) == "Magnet route")
  var named: Dictionary = dialog.saves[0]
  var active_setup: Array = dialog.store.capture(game._snapshot_build(), "").buildings
  game.reset_level()
  dialog._save_current()
  assert(dialog.saves.size() == 2 and dialog.saves[0].name.is_empty())
  var reopened := SOLUTION.new(Global.selected_level, PARSER.parse(FIXTURE))
  reopened.directory = directory
  assert(reopened.saved_solutions().size() == 2, "Saves should be available after reopening the level.")
  assert(SOLUTION.new("user://different.level", game.level).directory != SOLUTION.new(Global.selected_level, game.level).directory)

  game.begin_run()
  dialog._load_saved(1)
  assert(not game.simulating and game.cost == 20 and game.inventory == {"filter": 0, "edge_wall": 0})
  assert(game._building_at(Vector2i(1, 2)).polarity == 1)
  assert(game._building_at(Vector2i(2, 2)).filter_colour == 1)
  assert(game._building_at(Vector2i(2, 2), "edge_wall", "N") != null)
  assert(game._building_at(Vector2i(2, 3)) != null)
  assert(game._building_at(Vector2i(0, 0)).period == 1.5)
  assert(dialog.store.capture(game._snapshot_build(), named.name).buildings == active_setup)
  game.undo_build()
  assert(game._building_at(Vector2i(1, 1)).polarity == -1 and game.cost == 0)

  var export_path := directory.path_join("Magnet route.solution")
  dialog.open()
  dialog.list.select(1)
  dialog.file_dialog.use_native_dialog = false
  dialog._choose_file(FileDialog.FILE_MODE_SAVE_FILE)
  assert(dialog.file_dialog.current_file == "Magnet route.solution")
  dialog.file_dialog.hide()
  dialog.file_dialog.file_selected.emit(export_path.get_basename())
  assert(FileAccess.file_exists(export_path))
  await get_tree().process_frame
  var shipped := SOLUTION.read(export_path)
  assert(not shipped.has("_local_filename") and not shipped.has("_local_directory"))
  assert(shipped.name == "Magnet route" and SOLUTION.new("user://renamed.level", game.level).restore(shipped).cost == 20)
  var expanded := SOLUTION.new(Global.selected_level, PARSER.parse(FIXTURE.replace("5 x 5", "6 x 5")))
  assert(expanded.restore(shipped).cost == 20)
  var reduced_inventory := SOLUTION.new(Global.selected_level, PARSER.parse(FIXTURE.replace("filter=1,edge_wall=1", "edge_wall=1")))
  assert(reduced_inventory.restore(shipped).has("error"))
  var reordered := SOLUTION.new(Global.selected_level, PARSER.parse(FIXTURE.replace("magnet: {x=1,y=1,polarity=-};\nwall: {x=2,y=3};", "wall: {x=2,y=3};\nmagnet: {x=1,y=1,polarity=-};")))
  assert(reordered.restore(shipped).cost == 20)
  dialog._choose_file(FileDialog.FILE_MODE_OPEN_FILE)
  dialog.file_dialog.hide()
  dialog.file_dialog.file_selected.emit(export_path)
  assert(game.cost == 20 and dialog.name_input.text == "Magnet route")

  var invalid := shipped.duplicate(true)
  invalid.buildings[0].x = 3
  assert(not dialog._load_solution(invalid) and game.cost == 20 and game._building_at(Vector2i(4, 0)) != null)
  invalid = shipped.duplicate(true)
  invalid.buildings.back().setting = 0
  assert(reopened.restore(invalid).has("error"))
  invalid = shipped.duplicate(true)
  invalid.buildings.back().x = 4
  invalid.buildings.back().y = 4
  assert(reopened.restore(invalid).has("error"))
  invalid = shipped.duplicate(true)
  invalid.buildings = invalid.buildings.filter(func(piece: Dictionary) -> bool: return piece.get("source", -1) != 3)
  assert(reopened.restore(invalid).has("error"), "A solution cannot omit a movable starting piece.")

  dialog.open()
  var count_before: int = dialog.saves.size()
  dialog.list.select(0)
  var selected_filename: String = dialog.saves[0]["_local_filename"]
  dialog._confirm_delete()
  dialog.delete_dialog.hide()
  dialog._delete_saved()
  assert(dialog.saves.size() == count_before - 1 and not FileAccess.file_exists(directory.path_join(selected_filename)))
  assert(reopened.delete_saved("../outside.solution") == ERR_INVALID_PARAMETER)
  dialog.hide()

  game.forecast_verified = true
  game.forecast_grid_ticks = 3.0
  game.forecast_counts = {"any@d1": 2, "any@d2": 3}
  game._refresh_output()
  if game.compact_layout: game._toggle_sidebar()
  await get_tree().process_frame
  assert(game.output_rows[0].name_label.text == "Detector D1")
  assert(game.output_rows[0].caption.text.begins_with("1.5 / ≤4") and game.output_rows[0].caption.text.ends_with(" ticks"))
  assert(game.output_rows[1].name_label.text == "Detector D2")
  for row in game.output_rows:
    assert(row.name_label.get_line_count() == 1 and row.caption.get_line_count() == 1)
    assert(is_equal_approx(row.name_label.global_position.y, row.caption.global_position.y))
    assert(row.caption.get_global_rect().end.x <= game.goal_content.get_global_rect().end.x)
    assert(row.caption.tooltip_text.contains("ticks per particle"))
  for filename in DirAccess.get_files_at(directory):
    DirAccess.remove_absolute(directory.path_join(filename))
  DirAccess.remove_absolute(directory)
  game.free()
  await _check_particle_inventory()
  print("Level solution checks passed")
  get_tree().quit()

func _check_build_69_save_compatibility() -> void:
  assert(SAVE_PATHS.BUILD_69_PATHS.size() == 44)
  assert(SAVE_PATHS.legacy_path(BUILD_70_PATH) == BUILD_69_PATH)
  assert(SAVE_PATHS.legacy_path("res://Levels/3 - Mass and Matter/02 -.level") == "res://Levels/Mass and Matter/4 -.level")
  assert(SAVE_PATHS.legacy_path("res://Levels/3 - Mass and Matter/09 - Gated Community.level") == "res://Levels/Mass and Matter/Gated Community.level")
  assert(SAVE_PATHS.legacy_path("res://Levels/3 - Mass and Matter/01 -.level").is_empty())
  for path in SAVE_PATHS.BUILD_69_PATHS:
    assert(FileAccess.file_exists(path), "Missing renamed bundled level: " + path)

  var root := "user://build-69-save-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
  assert(DirAccess.make_dir_recursive_absolute(root) == OK)
  var progress_path := root.path_join("level_progress.cfg")
  var custom_path := "user://levels/1 - Electromagnetism/01 - First Contact.level"
  var progress := ConfigFile.new()
  var old_progress := {"completed": true, "medals": ["rate", "cost"]}
  progress.set_value("levels", BUILD_69_PATH, old_progress)
  progress.set_value("levels", custom_path, {"completed": false, "medals": []})
  assert(progress.save(progress_path) == OK)
  var before := FileAccess.get_file_as_string(progress_path)
  var recovered := Global.level_progress(BUILD_70_PATH, progress_path)
  assert(recovered.completed and recovered.medals == ["throughput", "cost"])
  assert(not Global.level_progress(custom_path, progress_path).completed)
  assert(Global.level_progress(custom_path, progress_path).medals.is_empty())
  assert(FileAccess.get_file_as_string(progress_path) == before, "Reading old progress must not rewrite it.")

  progress.set_value("levels", BUILD_70_PATH, {"completed": false, "medals": ["star", "cost"]})
  assert(progress.save(progress_path) == OK)
  before = FileAccess.get_file_as_string(progress_path)
  recovered = Global.level_progress(BUILD_70_PATH, progress_path)
  assert(recovered.completed and recovered.medals.size() == 3)
  assert("throughput" in recovered.medals and "cost" in recovered.medals and "star" in recovered.medals)
  Global.record_level_progress(BUILD_70_PATH, ["star"], progress_path)
  assert(FileAccess.get_file_as_string(progress_path) == before, "Already-earned medals must not rewrite progress.")

  # Earning a new medal writes the union only to the current key, without
  # mutating the old dictionary (including its historical rate medal spelling).
  progress.set_value("levels", BUILD_70_PATH, {"completed": false, "medals": []})
  assert(progress.save(progress_path) == OK)
  Global.record_level_progress(BUILD_70_PATH, ["star"], progress_path)
  assert(progress.load(progress_path) == OK)
  assert(progress.get_value("levels", BUILD_69_PATH) == old_progress)
  assert(progress.get_value("levels", custom_path) == {"completed": false, "medals": []})
  assert(progress.get_value("levels", BUILD_70_PATH).completed)
  assert(progress.get_value("levels", BUILD_70_PATH).medals == ["throughput", "cost", "star"])
  var stars_only := ConfigFile.new()
  stars_only.set_value("stars", BUILD_69_PATH, 1)
  assert(Global._stored_progress(stars_only, BUILD_70_PATH).completed)
  var older_root := ConfigFile.new()
  older_root.set_value("levels", "res://Levels/01 - First Contact.level", old_progress)
  assert(Global._stored_progress(older_root, BUILD_70_PATH).medals == ["throughput", "cost"])

  var old_level := PARSER.parse(BUILD_69_FIRST_CONTACT)
  var new_level := PARSER.parse(FileAccess.get_file_as_string(BUILD_70_PATH))
  assert(not old_level.has("error") and not new_level.has("error"))
  var old_store := SOLUTION.new(BUILD_69_PATH, old_level, root)
  var new_store := SOLUTION.new(BUILD_70_PATH, new_level, root)
  var custom_store := SOLUTION.new(custom_path, new_level, root)
  assert(old_store.fingerprint == new_store.fingerprint)
  assert(old_store.directory != new_store.directory and new_store.legacy_directory == old_store.directory)
  assert(custom_store.legacy_directory.is_empty() and custom_store.saved_solutions().is_empty())
  var entries: Array[Dictionary] = []
  for i in range(old_level.buildings.size()):
    var entry: Dictionary = old_level.buildings[i].duplicate(true)
    if entry.kind == "wall": entry.y = 3
    entries.append({"entry": entry, "inventory_piece": false, "level_index": i})
  var old_solution := old_store.capture({"entries": entries}, "Build 69 route")
  var new_solution := new_store.capture({"entries": entries}, "Build 70 route")
  assert(not old_store.restore(old_solution).has("error"))
  assert(DirAccess.make_dir_recursive_absolute(old_store.directory) == OK)
  assert(DirAccess.make_dir_recursive_absolute(new_store.directory) == OK)
  var filename := "0000000000000001-shared.solution"
  var old_file := old_store.directory.path_join(filename)
  var new_file := new_store.directory.path_join(filename)
  assert(SOLUTION.write(old_file, old_solution) == OK)
  var original_bytes := FileAccess.get_file_as_string(old_file)
  var stale := old_solution.duplicate(true)
  stale.name = "Changed level"
  stale.level = SOLUTION.new(BUILD_69_PATH, PARSER.parse(BUILD_69_FIRST_CONTACT.replace("9 x 6", "10 x 6")), root).fingerprint
  var stale_file := old_store.directory.path_join("stale.solution")
  assert(SOLUTION.write(stale_file, stale) == OK)
  var stale_bytes := FileAccess.get_file_as_string(stale_file)
  var missing := old_solution.duplicate(true)
  missing.erase("level")
  var missing_file := old_store.directory.path_join("missing.solution")
  assert(SOLUTION.write(missing_file, missing) == OK)

  var saved := new_store.saved_entries()
  assert(saved.size() == 2 and saved[0].name == "Changed level" and saved[1].name == "Build 69 route")
  assert(saved[0]["_local_directory"] == old_store.directory)
  assert(not new_store.restore(saved[0]).has("error"))
  assert(not FileAccess.file_exists(new_file), "Reading old solutions must not copy or overwrite files.")
  assert(SOLUTION.write(new_file, new_solution) == OK)
  var current_bytes := FileAccess.get_file_as_string(new_file)
  saved = new_store.saved_entries()
  assert(saved.size() == 3 and saved[0].name == "Changed level" and saved[1].name == "Build 70 route" and saved[2].name == "Build 69 route")
  assert(saved[1]["_local_filename"] == saved[2]["_local_filename"])
  assert(not new_store.saved_solutions()[2].has("_local_directory"))
  assert(custom_store.saved_solutions().is_empty())
  assert(FileAccess.get_file_as_string(old_file) == original_bytes)
  assert(FileAccess.get_file_as_string(new_file) == current_bytes)
  assert(FileAccess.get_file_as_string(stale_file) == stale_bytes and FileAccess.file_exists(missing_file))

  # New saves use the build-70 path, and an explicit delete targets the chosen
  # source directory, never the other file with an identical name.
  assert(new_store.save(new_solution) == OK)
  assert(DirAccess.get_files_at(new_store.directory).size() == 2)
  assert(DirAccess.get_files_at(old_store.directory).size() == 3)
  assert(new_store.delete_saved(filename, custom_store.directory) == ERR_INVALID_PARAMETER)
  assert(new_store.delete_saved(filename, saved[2]["_local_directory"]) == OK)
  assert(not FileAccess.file_exists(old_file) and FileAccess.get_file_as_string(new_file) == current_bytes)
  assert(FileAccess.get_file_as_string(stale_file) == stale_bytes)
  for directory in [old_store.directory, new_store.directory]:
    for local_file in DirAccess.get_files_at(directory):
      DirAccess.remove_absolute(directory.path_join(local_file))
    DirAccess.remove_absolute(directory)
  DirAccess.remove_absolute(progress_path)
  DirAccess.remove_absolute(root)
  print("Build 69 to 70 save compatibility checks passed")

func _check_particle_inventory() -> void:
  assert(PARSER.parse_inventory_piece("emitter, 0, [photon]").has("error"))
  assert(PARSER.parse_inventory_piece("detector, 1, [unknown_particle]").has("error"))
  assert(PARSER.parse_inventory_piece("stray_particle, 1, [photon, electron]").has("error"))
  var editor = EDITOR.instantiate()
  add_child(editor)
  var preset := "inventory_piece: {emitter, 2, [photon, muon], # Authored sequence\n  period=3/2, delay=3/2};"
  editor._set_source(editor.NEW_LEVEL + "inventory: {wall=1};\n" + preset + "\n" +
    "inventory_piece: {detector, 1, [photon OR up], configurable=true};\n" +
    "inventory_piece: {stray_particle, 1, [proton]};\n" +
    "detector: {x=8,y=8,[photon],fixed=p};\n")
  assert(not editor.parsed.has("error"), str(editor.parsed))
  editor._board_click(Vector2i(8, 8), MOUSE_BUTTON_LEFT)
  editor.visual_fields.configurable.button_pressed = true
  await get_tree().process_frame
  assert(editor.parsed.buildings[0].configurable)
  editor._open_settings()
  editor.inventory_fields.wall.value = 2
  editor._add_inventory_piece("emitter")
  var emitter_fields: Dictionary = editor.inventory_pieces.get_child(3).get_meta("piece")
  emitter_fields.configurable.button_pressed = true
  emitter_fields.delay.text = "2"
  _choose_particle(emitter_fields.particles, "electron")
  editor._add_inventory_piece("stray_particle")
  var stray_fields: Dictionary = editor.inventory_pieces.get_child(4).get_meta("piece")
  stray_fields.configurable.button_pressed = true
  _choose_particle(stray_fields.particles, "positron")
  editor._apply_settings()
  assert(editor.settings_error.text.is_empty(), editor.settings_error.text)
  assert(editor.source.text.contains(preset) and editor.parsed.inventory.wall == 2)
  assert(editor.parsed.inventory_variants.size() == 5)
  editor._start_playtest()
  var game = editor.test_game
  await get_tree().process_frame
  await get_tree().process_frame

  game.palette.buttons["emitter:1"].pressed.emit()
  var preset_cell := Vector2i(1, 1)
  game._click_cell(preset_cell, MOUSE_BUTTON_LEFT)
  game._click_cell(preset_cell, MOUSE_BUTTON_RIGHT)
  var preset_emitter: Node = game.selected_building
  assert(preset_emitter.period == 1.5 and preset_emitter.initial_delay == 1.5 and preset_emitter.sequence.size() == 2)
  assert(preset_emitter.get_node("ParticlePreview").particle_names == ["photon", "muon"])
  assert(not game.configure_button.visible)
  assert(game.inventory["emitter:1"] == 1 and game.inventory["emitter:4"] == 1)

  var emitter_cell := Vector2i(2, 2)
  game.palette.buttons["emitter:4"].pressed.emit()
  game._click_cell(emitter_cell, MOUSE_BUTTON_LEFT)
  assert(game.configure_button.visible and game.selected_building == game._building_at(emitter_cell))
  game.configure_button.pressed.emit()
  _choose_particle(game.particle_config_picker, "photon")
  game.particle_config_delay.text = "-1"
  game._apply_particle_config()
  assert(not game.particle_config_error.text.is_empty())
  game.particle_config_delay.text = "7/2"
  game._apply_particle_config()
  assert(game.selected_building.get_node("ParticlePreview").particle_names == ["electron", "photon"])
  assert(game.selected_building.initial_delay == 3.5)
  game.undo_build()
  assert(game._building_at(emitter_cell).sequence.size() == 1 and game._building_at(emitter_cell).initial_delay == 2.0)
  game.redo_build()
  assert(game._building_at(emitter_cell).sequence.size() == 2 and game._building_at(emitter_cell).initial_delay == 3.5)

  var detector_cell := Vector2i(3, 3)
  var drop_at: Vector2 = game.get_global_transform_with_canvas() * game._cell_position(detector_cell)
  game.palette.kind_dropped.emit("detector:2", drop_at)
  assert(game.selected_building == game._building_at(detector_cell))
  assert(game.selected_building.accepted.has("up_g"))
  game._open_particle_config()
  game.particle_config_picker.clear_button.pressed.emit()
  game._apply_particle_config()
  assert(game.particle_dialog.visible and not game.particle_config_error.text.is_empty())
  _choose_particle(game.particle_config_picker, "muon")
  game._apply_particle_config()
  assert(game.selected_building.accepted == ["muon"])

  game._click_cell(Vector2i(8, 8), MOUSE_BUTTON_RIGHT)
  assert(game.configure_button.visible and game.remove_button.disabled)
  game._open_particle_config()
  _choose_particle(game.particle_config_picker, "electron")
  game._apply_particle_config()
  assert(game.selected_building.accepted.size() == 2 and "electron" in game.selected_building.accepted and "photon" in game.selected_building.accepted)

  assert(game._place_inventory_building("stray_particle:3", Vector2i(4, 4)))
  assert(game._building_at(Vector2i(4, 4)).particle_name == "proton")
  var stray_cell := Vector2i(5, 5)
  game._select_inventory("stray_particle:5")
  game._click_cell(stray_cell, MOUSE_BUTTON_LEFT)
  game._open_particle_config()
  _choose_particle(game.particle_config_picker, "muon")
  game._apply_particle_config()
  assert(game.selected_building.particle_name == "muon")
  assert(game.selected_building.get_node("ParticlePreview").level_particle_name() == "muon")

  var store := SOLUTION.new("user://particle-inventory.level", game.level)
  var solution: Dictionary = JSON.parse_string(JSON.stringify(store.capture(game._snapshot_build(), "Particle presets")))
  var restored := store.restore(solution)
  assert(not restored.has("error"), str(restored))
  var tampered := solution.duplicate(true)
  tampered.buildings[1].particles = "electron"
  assert(store.restore(tampered).has("error"), "A preset piece's particles must stay locked.")
  tampered = solution.duplicate(true)
  tampered.buildings[1].delay = 5
  assert(store.restore(tampered).has("error"), "A preset piece's delay must stay locked.")
  game.reset_level()
  game._load_solution(restored)
  assert(game._building_at(preset_cell).get_node("ParticlePreview").particle_names == ["photon", "muon"])
  assert(game._building_at(emitter_cell).get_node("ParticlePreview").particle_names == ["electron", "photon"])
  assert(game._building_at(preset_cell).initial_delay == 1.5 and game._building_at(emitter_cell).initial_delay == 3.5)
  assert(game._building_at(stray_cell).particle_name == "muon")
  assert(game._building_at(detector_cell).accepted == ["muon"])
  game.begin_run()
  assert(game._particles().any(func(particle: Particle) -> bool: return particle.level_particle_name() == "muon"))
  game.stop_to_build()
  game._click_cell(stray_cell, MOUSE_BUTTON_RIGHT)
  game._remove_selected()
  assert(game.inventory["stray_particle:5"] == 1 and game.inventory["stray_particle:3"] == 0)
  get_window().size = Vector2i(390, 844)
  await get_tree().process_frame
  await get_tree().process_frame
  assert(game.compact_layout)
  game.sidebar_toggle.pressed.emit()
  game.palette.buttons["stray_particle:5"].pressed.emit()
  game._click_cell(stray_cell, MOUSE_BUTTON_LEFT, null, "E", true)
  assert(not game.sidebar_open and game.configure_button.is_visible_in_tree())
  assert(game._building_at(stray_cell).particle_name == "positron")
  editor.free()

func _choose_particle(control, name: String) -> void:
  var picker: OptionButton = control.picker
  for index in range(1, picker.item_count):
    if picker.get_item_metadata(index) == name:
      picker.item_selected.emit(index)
      return
  assert(false, "Missing particle option " + name)

func _check_c2_compatible_import() -> void:
  var path := "res://Levels/2 - Chromadynamics/C2 - The Whole Spectrum.level"
  var data := PARSER.parse(FileAccess.get_file_as_string(path))
  assert(not data.has("error"), str(data))
  var store := SOLUTION.new(path, data)
  var pieces: Array[Dictionary] = []
  var xs := [1, 3, 5, 7, 9, 11, 13, 15, 17, 1, 5, 8, 10, 13, 17]
  for i in range(xs.size()):
    pieces.append({"source": i, "x": xs[i], "y": 0 if i < 9 else 4, "setting": "" if i < 9 else "N"})
  for row in [
    ["pusher", "E", 8, 8], ["pusher", "W", 10, 8], ["reflector", "S", 9, 9],
    ["pusher", "W", 5, 8], ["pusher", "W", 4, 8], ["filter", "blue", 3, 9],
    ["magnet", "-", 0, 3], ["pusher", "E", 13, 8], ["pusher", "E", 14, 8],
    ["filter", "blue", 15, 9], ["filter", "green", 18, 8], ["pusher", "E", 17, 7],
    ["magnet", "-", 18, 3], ["magnet", "+", 14, 2], ["magnet", "+", 13, 3],
    ["magnet", "+", 7, 3], ["pusher", "W", 7, 10], ["magnet", "-", 6, 11],
    ["pusher", "W", 1, 7], ["magnet", "+", 2, 0], ["pusher", "E", 11, 10],
    ["magnet", "-", 16, 10], ["pusher", "S", 16, 11], ["magnet", "-", 12, 11],
    ["pusher", "E", 16, 0], ["pusher", "N", 4, 11], ["magnet", "-", 1, 12],
    ["magnet", "+", 5, 9], ["magnet", "-", 8, 9], ["pusher", "SE", 1, 11],
    ["magnet", "-", 0, 10], ["magnet", "+", 3, 13], ["magnet", "-", 3, 10],
    ["reflector", "N", 0, 9]]:
    pieces.append({"kind": row[0], "setting": row[1], "x": row[2], "y": row[3]})
  var solution := {"format": "vertex-solution", "version": 1, "level": "152b2b3ff65d9e3c54082a5a3e243fb051f8c136a6127cd2e70af086a3645776", "name": "COOKING TRUST", "buildings": pieces}
  var restored := store.restore(solution)
  assert(not restored.has("error"), str(restored))
  assert(restored.entries.size() == pieces.size())
  var invalid := solution.duplicate(true)
  invalid.buildings.back().kind = "rail"
  invalid.buildings.back().setting = "cw"
  assert(store.restore(invalid).has("error"))
  invalid = solution.duplicate(true)
  invalid.buildings.back().x = 19
  assert(store.restore(invalid).has("error"))
  invalid = solution.duplicate(true)
  invalid.buildings.back().x = 1
  invalid.buildings.back().y = 0
  assert(store.restore(invalid).has("error"))
