extends Node

const FORMAT = preload("res://Vacuum/vacuum_level.gd")
const STATE = preload("res://Vacuum/vacuum_board_state.gd")
const CATALOG = preload("res://Vacuum/vacuum_catalog.gd")
const RULES = preload("res://Vacuum/vacuum_reactions.gd")
const EDITOR = preload("res://MainScene/level_editor.tscn")
const GAME = preload("res://Vacuum/vacuum_game.tscn")

var failures := 0

func _ready() -> void:
  _format()
  _movement()
  _reactions()
  _fields_and_decay()
  _scores()
  await _product_selection()
  await _editor()
  if failures == 0: print("Vacuum checks passed")
  get_tree().quit(1 if failures else 0)

func _format() -> void:
  var hex := FORMAT.parse("9 x 7; shape: hexagon;")
  var counts: Array[int] = []
  for x in range(9):
    var count := 0
    for y in range(7):
      if FORMAT.is_valid_cell(hex, Vector2i(x, y)): count += 1
    counts.append(count)
  _expect(counts == [3, 4, 5, 6, 7, 6, 5, 4, 3], "9x7 hexagon has filled, staggered diagonal edges")
  var source := "title: Draft; # puzzle name\r\norder: 1\r\n4 x 4;\r\n" + \
    "particle: {x=1, y=1, [neutrino]} # starting tile\n" + \
    "detector: {x=1, y=1, [up_r, up, any]};\n" + \
    "inventory: {[electron]};\ninventory: {[electron, photon]};\n"
  var level := FORMAT.parse(source)
  _expect(not level.has("error"), "Vertex-style syntax, comments, CRLF and aliases parse")
  if level.has("error"): return
  _expect(level.particles[Vector2i(1, 1)] == "alpha_neutrino" and level.inventory.electron == 2, "normalised particle IDs and repeated inventory")
  var modified := level.duplicate(true)
  modified.particles[Vector2i(1, 1)] = "up_b"
  modified.inventory.erase("photon")
  var revised := FORMAT.apply_changes(source, level, modified)
  var parsed := FORMAT.parse(revised)
  _expect(not parsed.has("error") and parsed.particles == modified.particles and parsed.inventory == modified.inventory, "visual source edits round-trip")
  _expect("# starting tile" in revised and "# puzzle name" in revised, "visual source edits preserve neighbouring comments")
  _expect(FORMAT.parse(source + "bogus: {x=0, y=0}").has("error"), "unknown declarations are rejected")
  _expect(FORMAT.parse(source + "wall: {x=1, y=1}").has("error"), "walls cannot overlap pieces")
  _expect(FORMAT.parse("2 x 2;\nparticle: {x=4294967296, y=0, [electron]};").has("error"), "out-of-range coordinates cannot wrap")
  _expect(not CATALOG.chapter_error(level, 1).is_empty() and CATALOG.chapter_error(level, 5).is_empty(), "chapter particle availability is cumulative")
  _expect(CATALOG.verified_entries().size() == 100, "Endless has 100 reserved verified slots")

func _movement() -> void:
  var state := _board("5 x 5;\nparticle: {x=0, y=0, [photon]};\nparticle: {x=1, y=0, [electron]};")
  var fast := _id(state, 0, 0)
  _expect(not state.move(fast, _cell(2, 1)) and not state.move(fast, _cell(0, 1)) and state.turn == 0,
    "fast particles cannot jump a particle or move only one hex")
  _expect(state.move(fast, _cell(0, 2)) and state.turn == 1, "a clear two-hex move costs one turn")
  state.undo()
  _expect(state.turn == 0 and _id(state, 0, 0) == fast, "undo restores the initial position and turn")
  state = _board("5 x 5;\nparticle: {x=0, y=0, [beta_neutrino]};\nwall: {x=0, y=1};")
  _expect(not state.move(_id(state, 0, 0), _cell(0, 2)), "neutrinos cannot cross walls")
  state = _board("4 x 4;\nparticle: {x=1, y=1, [proton]};\ndetector: {x=1, y=2, [proton]};")
  _expect(state.move(_id(state, 1, 1), _cell(1, 2)) and state.turn == 2 and state.cleared(), "slow delivery takes two turns")
  state.undo()
  _expect(state.turn == 0 and not state.cleared() and state.detectors[Vector2i(1, 2)] == ["proton"], "undo restores both turns and the detector")

func _reactions() -> void:
  var state := _board("1 x 1;\nparticle: {x=0, y=0, [electron]};\ninventory: {[positron]};")
  _expect(not state.place("positron", _cell(0, 0)) and state.turn == 0 and state.inventory.has("positron"),
    "inventory placement requires room for all products")
  state = _board("3 x 3;\nparticle: {x=1, y=1, [electron]};\ninventory: {[positron]};")
  _expect(state.place("positron", _cell(1, 1)) and _kind(state, 1, 1) == "photon" and state.next_product() == "photon",
    "an inventory reaction has only one original board hex")
  _expect(state.place_product(_cell(1, 2)) and _kind(state, 1, 2) == "photon" and state.turn == 1,
    "the player places the inventory reaction's second product")
  state = _board("5 x 5;\nparticle: {x=0, y=0, [alpha_neutrino]};\nparticle: {x=0, y=2, [beta_neutrino]};")
  _expect(state.move(_id(state, 0, 0), _cell(0, 2)) and not state.product_pending() and
    _kind(state, 0, 0) == "photon" and _kind(state, 0, 2) == "photon" and _kind(state, 0, 1).is_empty(),
    "two products occupy the original reactant hexes even on a two-hex move")
  state = _board("5 x 5;\nparticle: {x=2, y=1, [top_r]};\nparticle: {x=2, y=2, [bottom_g]};\n" +
    "particle: {x=3, y=2, [photon]};\nwall: {x=2, y=3};")
  _expect(state.move(_id(state, 2, 1), _cell(2, 2)) and _kind(state, 2, 2) == "pion_zero" and
    _kind(state, 2, 1) == "positron" and state.next_product() == "electron",
    "a three-product collision fills the reactant hexes and queues the excess product")
  _expect(not state.place_product(_cell(2, 3)) and not state.place_product(_cell(3, 2)) and
    not state.place_product(_cell(0, 0)) and not state.wait_turn(),
    "product placement rejects walls, occupied hexes, distant hexes and other actions")
  _expect(state.place_product(_cell(1, 2)) and _kind(state, 1, 2) == "electron" and state.turn == 1,
    "the excess product uses the chosen hex as part of the same action")
  state.undo()
  _expect(state.turn == 0 and not state.product_pending() and _kind(state, 2, 1) == "top_r" and _kind(state, 2, 2) == "bottom_g",
    "undo restores both reactants after product placement")
  state = _board("4 x 4;\ndetector: {x=0, y=0, [up_r, up, any]};\ninventory: {[up_r, up_g, photon]};")
  _expect(state.place("up_r", _cell(0, 0)) and state.detectors[Vector2i.ZERO] == ["up", "any"], "exact delivery takes priority")
  _expect(state.place("up_g", _cell(0, 0)) and state.place("photon", _cell(0, 0)) and state.cleared() and state.turn == 3,
    "multiple deliveries consume inventory and clear the board")
  state = _board("5 x 5;\nparticle: {x=0, y=0, [photon]};\nparticle: {x=0, y=2, [up_r]};")
  _expect(state.move(_id(state, 0, 0), _cell(0, 2)) and _kind(state, 0, 2) == "up_g", "photons cycle quark colour")
  var fusion := RULES.collide(RULES.particle("up_b", 0), RULES.particle("pion_zero", 0), 1)
  _expect(fusion.size() == 1 and fusion[0].kind == "proton", "three different constituent colours can form a baryon")

func _fields_and_decay() -> void:
  var state := _board("5 x 5;\nparticle: {x=0, y=0, [z_boson]};\nparticle: {x=0, y=1, [electron]};\nparticle: {x=0, y=2, [photon]};")
  _expect(state.move(_id(state, 0, 0), _cell(0, 1)) and state.turn == 2, "Z takes two turns to push")
  _expect(_kind(state, 0, 2) == "electron" and _kind(state, 0, 3) == "photon", "Z pushes the full line")
  state = _board("5 x 5;\nparticle: {x=2, y=1, [w_minus]};\nparticle: {x=2, y=2, [electron]};")
  state.wait_turn()
  _expect(_kind(state, 2, 3) == "electron", "W− repels one hex per turn")
  state = _board("5 x 5;\nparticle: {x=2, y=1, [w_minus]};\nparticle: {x=2, y=2, [top_r]};\n" +
    "particle: {x=2, y=3, [bottom_g]};\nparticle: {x=3, y=1, [photon]};")
  state.wait_turn()
  _expect(_kind(state, 2, 3) == "pion_zero" and _kind(state, 2, 2) == "positron" and
    state.next_product() == "electron" and _kind(state, 3, 1) == "photon",
    "W− drift uses both reactant hexes and pauses for an excess product")
  _expect(state.place_product(_cell(2, 4)) and _kind(state, 2, 4) == "electron" and
    _kind(state, 4, 2) == "photon" and state.turn == 1,
    "placing the drift reaction product resumes the rest of the field phase")
  state = _board("5 x 5;\nparticle: {x=2, y=1, [w_plus]};\nparticle: {x=2, y=2, [electron]};")
  state.wait_turn()
  _expect(state.occupants(_cell(2, 1)).size() == 2, "W+ pulls a neighbour onto its hex")
  state = _board("5 x 5;\nparticle: {x=2, y=2, [higgs]};\nparticle: {x=2, y=1, [photon]};")
  _expect(state.move(_id(state, 2, 1), _cell(2, 0)) and state.turn == 2, "Higgs overrides a fast particle's pace")
  state = _board("5 x 5;\ninventory: {[tau]};")
  state.place("tau", _cell(2, 2))
  for i in range(4): state.wait_turn()
  _expect(_kind(state, 2, 2) == "tau", "inventory particle ages after placement")
  state.wait_turn()
  _expect(state.turn == 6 and _kind(state, 2, 2) == "muon" and state.product_pending(),
    "tau decays after five elapsed turns and keeps its first product on the original hex")
  _expect(state.place_product(_cell(1, 2)) and not state.place_product(_cell(1, 2)) and
    state.place_product(_cell(2, 3)) and not state.product_pending() and state.turn == 6 and state.particles.size() == 3,
    "the player places both extra decay products on distinct hexes during the same turn")
  state.undo()
  state.wait_turn()
  state.undo()
  _expect(_kind(state, 2, 2) == "tau" and not state.product_pending() and state.turn == 5,
    "undo cancels even an unfinished decay and restores the starting turn")
  state = _board("5 x 5;\nparticle: {x=2, y=2, [top_r]};\nparticle: {x=0, y=0, [proton]};")
  for i in range(4): state.wait_turn()
  _expect(state.move(_id(state, 0, 0), _cell(0, 1)) and state.turn == 5 and _kind(state, 0, 0) == "proton" and
    _kind(state, 2, 2) == "up_r" and state.next_product() == "positron",
    "two-product decay pauses a slow move after its first turn")
  _expect(state.place_product(_cell(2, 3)) and _kind(state, 2, 3) == "positron" and
    state.turn == 6 and _kind(state, 0, 1) == "proton",
    "placing the second product resumes the slow move")
  state = _board("1 x 3;\nparticle: {x=0, y=0, [top_r]};\nparticle: {x=0, y=1, [electron]};")
  for i in range(5): state.wait_turn()
  _expect(_kind(state, 0, 0) == "top_r" and not state.product_pending(), "decay waits when all neighbouring hexes are occupied")
  _expect(state.move(_id(state, 0, 1), _cell(0, 2)) and _kind(state, 0, 0) == "up_r" and
    state.place_product(_cell(0, 1)) and _kind(state, 0, 1) == "positron",
    "an overdue decay runs once a neighbouring hex opens")

func _product_selection() -> void:
  var game := GAME.instantiate()
  game.level_override = FORMAT.parse("3 x 3;\nparticle: {x=1, y=1, [electron]};\ninventory: {[positron]};\n" +
    "detector: {x=1, y=1, [photon]};\ndetector: {x=1, y=2, [photon]};")
  add_child(game)
  game.inventory_buttons.positron.pressed.emit()
  game.board_view.cell_clicked.emit(_cell(1, 1), false)
  _expect(game.product_prompt.visible and game.wait_button.disabled and game.board_view.targets.has(_cell(1, 2)) and
    not game.state.cleared(), "the board highlights product tiles and prompts for placement before recording completion")
  game.board_view.cell_clicked.emit(_cell(1, 2), true)
  _expect(game.state.product_pending(), "secondary clicks do not place products")
  game.board_view.cell_clicked.emit(_cell(1, 2), false)
  _expect(not game.product_prompt.visible and game.state.cleared() and game.state.turn == 1,
    "a primary click places a product into the chosen detector and clears the board")
  game.queue_free()
  await get_tree().process_frame

func _scores() -> void:
  var stars_level := FORMAT.parse("3 x 3; two_star: 8; three_star: 5;")
  _expect(not stars_level.has("error"), "star targets parse")
  _expect(CATALOG.stars(stars_level, -1) == 0 and CATALOG.stars(stars_level, 9) == 1 and CATALOG.stars(stars_level, 8) == 2 and CATALOG.stars(stars_level, 5) == 3, "stars use inclusive turn thresholds")
  _expect(CATALOG.stars(FORMAT.parse("3 x 3; two_star: 5; three_star: 5;"), 5) == 3, "equal targets award both stars")
  _expect(FORMAT.parse("3 x 3; two_star: 5; three_star: 6;").has("error"), "inverted star targets are rejected")
  var edited := stars_level.duplicate(true)
  edited.two_star = 10
  _expect(FORMAT.parse(FORMAT.apply_changes("3 x 3; two_star: 8; three_star: 5;", stars_level, edited)).two_star == 10, "star targets survive editor source changes")
  var file := "res://.godot/vacuum_score_%d.cfg" % Time.get_ticks_usec()
  var key := CATALOG.score_key("user://vacuum_levels/custom.vlevel", "initial source")
  var revised := CATALOG.score_key("user://vacuum_levels/custom.vlevel", "new source")
  _expect(CATALOG.record(key, 6, file) == OK and CATALOG.record(key, 8, file) == OK and CATALOG.best(key, file) == 6,
    "scores retain the fewest turns")
  _expect(CATALOG.record(key, 4, file) == OK and CATALOG.best(key, file) == 4 and CATALOG.best(revised, file) == -1,
    "better scores replace the best and revised content has a fresh score")
  if FileAccess.file_exists(file): DirAccess.remove_absolute(file)

func _editor() -> void:
  var host := EDITOR.instantiate()
  add_child(host)
  host._set_source("6 x 6;\n")
  host._show_vacuum_editor()
  var editor = host.vacuum_editor
  _expect(editor.visible and not host.game.visible, "switching to Vacuum hides the square preview")
  editor.palette.search.text = "photon"
  editor.palette.search.text_changed.emit("photon")
  _expect(editor.palette.buttons.keys() == ["photon"], "the particle palette filters by name")
  editor.palette.search.text = ""
  editor.palette.search.text_changed.emit("")
  editor.palette.buttons["electron"].pressed.emit()
  editor._cell_clicked(_cell(1, 1), false)
  _expect(editor.level.particles.get(Vector2i(1, 1)) == "electron", "picking a particle sets the paint brush")
  editor.tool_buttons[editor.Tool.DETECTOR].pressed.emit()
  editor._cell_clicked(_cell(1, 2), false)
  editor.palette.buttons["electron"].pressed.emit()
  editor.palette.buttons["any"].pressed.emit()
  _expect(editor.level.detectors.get(Vector2i(1, 2), []) == ["electron", "any"], "the palette adds exact and wildcard detector requirements")
  editor._change_requirement("any", -1)
  editor.copy_detector.pressed.emit()
  editor._cell_clicked(_cell(2, 2), false)
  _expect(editor.level.detectors.get(Vector2i(2, 2), []) == ["electron"], "the detector brush can paint a recipe copy")
  editor._undo()
  editor.inventory_tab.pressed.emit()
  editor.palette.buttons["photon"].pressed.emit()
  _expect(editor.level.inventory.get("photon") == 1 and not editor.palette.buttons.has("any"), "the inventory uses the same exact-particle picker")
  editor._change_inventory("photon", -1)
  editor._cell_clicked(_cell(1, 2), true)
  _expect(editor.tool == editor.Tool.INSPECT and editor.inspector_actions.get_child_count() == 2,
    "right-click exposes detector actions without changing the board")
  var centre := Vector2(70.0, 55.0)
  var detector_view = editor.board_view
  detector_view._tile_width = 76.0
  var marks: Array = detector_view.detector_marks(["electron", "electron"], centre, false)
  _expect(marks.size() == 1 and marks[0].at == centre and marks[0].count == 2, "a repeated detector sprite is centred with its quantity")
  marks = detector_view.detector_marks(["electron", "photon"], centre, false)
  _expect((marks[0].at + marks[1].at) * 0.5 == centre, "a mixed detector's particle sprites are centred together")
  editor.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
  editor.size = Vector2(1000, 700)
  editor._layout_workspace()
  editor.size = Vector2(480, 500)
  editor._layout_workspace()
  _expect(editor.board_view.visible and not editor.sidebar_panel.visible, "short windows give the full workspace to the board")
  editor.tools_toggle.pressed.emit()
  _expect(not editor.board_view.visible and editor.sidebar_panel.visible, "the palette takes the full workspace on demand")
  editor.tool_buttons[editor.Tool.PARTICLE].pressed.emit()
  editor.palette.buttons["electron"].pressed.emit()
  _expect(editor.board_view.visible and not editor.sidebar_panel.visible, "picking a brush returns to the board on short windows")
  editor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
  editor._layout_workspace()
  editor.square_editor_requested.emit()
  _expect(not editor.visible and host.game.visible and host.source.text == "6 x 6;\n", "square draft survives mode changes")
  host._show_vacuum_editor()
  _expect(editor.level.particles.size() == 1 and editor.level.detectors.size() == 1, "Vacuum draft survives mode changes")
  editor._playtest()
  await get_tree().process_frame
  var game = editor.playtest
  var view = game.board_view
  view._fit()
  for cell in [_cell(1, 1), _cell(1, 2)]:
    var click := InputEventMouseButton.new()
    click.position = view._centre(cell)
    click.button_index = MOUSE_BUTTON_LEFT
    click.pressed = true
    view._gui_input(click)
  _expect(game.state.cleared() and game.state.turn == 1, "playtest clears through normal board selection")
  game.exit_playtest_requested.emit()
  _expect(editor.level.particles.size() == 1 and editor.level.detectors.size() == 1, "playtest does not change the authored draft")
  var file := "res://.godot/vacuum_editor_%d.vlevel" % Time.get_ticks_usec()
  editor._write_file(file)
  var saved: String = editor.source
  _expect(FileAccess.get_file_as_string(file) == saved, "editor saves a playable .vlevel")
  editor._new_document()
  editor.file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
  editor._file_selected(file)
  _expect(editor.source == saved and not editor.has_unsaved_changes(), "editor reopens the saved puzzle")
  var broken_file := file.get_basename() + "_malformed.vlevel"
  var broken := FileAccess.open(broken_file, FileAccess.WRITE)
  if broken != null:
    broken.store_string("invalid Vacuum source")
    broken.close()
    editor._file_selected(broken_file)
    await get_tree().process_frame
    editor.code.text = saved
    editor._apply_source()
    _expect(editor.path == broken_file and editor.has_unsaved_changes(), "repairing a malformed file keeps its own destination")
    DirAccess.remove_absolute(broken_file)
  else:
    _expect(false, "editor test can create a malformed puzzle")
  if FileAccess.file_exists(file): DirAccess.remove_absolute(file)
  host.queue_free()
  await get_tree().process_frame

func _board(source: String) -> STATE:
  return STATE.new(FORMAT.parse(source))

func _cell(x: int, y: int) -> Vector2i:
  return STATE.axial(Vector2i(x, y))

func _id(state, x: int, y: int) -> int:
  var ids: Array = state.occupants(_cell(x, y))
  return ids[0] if not ids.is_empty() else 0

func _kind(state, x: int, y: int) -> String:
  return state.particles.get(_id(state, x, y), {}).get("kind", "")

func _expect(condition: bool, message: String) -> void:
  if condition: return
  failures += 1
  push_error("Vacuum: " + message)
