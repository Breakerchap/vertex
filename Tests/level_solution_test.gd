extends Node

const GAME = preload("res://MainScene/level_game.tscn")
const PARSER = preload("res://Levels/level_parser.gd")
const SOLUTION = preload("res://Levels/level_solution.gd")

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
  assert(dialog.load_button.disabled and dialog.export_button.disabled)
  assert(game._place_inventory_building("filter", Vector2i(2, 2)))
  assert(game._place_inventory_building("edge_wall", Vector2i(2, 2), "N"))
  game.selected_building = game._building_at(Vector2i(2, 2))
  game._rotate_selected()
  game.selected_building = game._building_at(Vector2i(1, 1))
  game._move_selected_to(Vector2i(1, 2))
  game._rotate_selected()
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
  assert(game._building_at(Vector2i(2, 3)) == null)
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
  assert(shipped.name == "Magnet route" and SOLUTION.new("user://renamed.level", game.level).restore(shipped).cost == 20)
  assert(SOLUTION.new(Global.selected_level, PARSER.parse(FIXTURE.replace("5 x 5", "6 x 5"))).restore(shipped).has("error"))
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
  print("Level solution checks passed")
  get_tree().quit()
