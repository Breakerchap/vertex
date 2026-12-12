extends Node

const TABLE = preload("res://MainScene/pinball_physics.gd")
const PARSER = preload("res://Levels/level_parser.gd")
const GAME = preload("res://MainScene/pinball_game.tscn")
const EDITOR = preload("res://MainScene/level_editor.tscn")
const FIXTURE := "res://Levels/Uncompleted/Z Pinball.level"
const C := SimulationGrid.CELL

func _ready() -> void:
  var source := FileAccess.get_file_as_string(FIXTURE)
  var level := PARSER.parse(source)
  assert(not level.has("error"), str(level))
  assert(level.physics and level.pinball.balls == 3 and level.pinball.star == 30000)
  assert(level.buildings.size() > 50 and level.physics_pieces.size() == 5 and level.physics_ramps.size() == 2)
  assert(PARSER.migrate_rates(source) == source)
  assert(PARSER.parse(source.replace("balls=3", "balls=0")).has("error"))
  assert(PARSER.parse(source.replace("points=30000", "points=1")).has("error"))
  var moved := PARSER.parse(source.replace("bouncer: {x=3, y=12, points=100, kick=4.5};", "bouncer: 4,12, points=100, kick=4.5;"))
  assert(not moved.has("error") and moved.physics_pieces[2].x == 4, "Source must actually control layout.")
  var plain := PARSER.parse("5 x 5; goal: {electron: 1, 1, 1};")
  assert(not plain.has("error") and not plain.has("pinball"))

  var world := Node2D.new()
  add_child(world)
  var table := TABLE.new()
  table.configure(level, world)
  assert(table.remaining == 3 and table.staged and table.balls.is_empty())
  assert(table.launcher is ParticleEmitter and table.staged_ball is Particle)
  assert(table.staged_ball.level_particle_name() == "z_boson")
  assert(table.ramps[0].nodes.size() > 3 and table.ramps[0].nodes[0].kind == "rail")
  table.launch(0.7)
  assert(not table.staged and table.balls.size() == 1)
  var entered_playfield := false
  for i in range(300):
    table.advance(1.0 / 60.0, false, false)
    if not table.balls.is_empty() and Vector2(table.balls[0].pos).x < 9.0 * C:
      entered_playfield = true
      break
  assert(entered_playfield, "The source-authored launch channel must deliver the particle into the board.")

  table.reset()
  table.staged = false
  var flipper: Dictionary = table.flippers[0]
  var pivot: Vector2 = flipper.node.position
  var ball := table._ball(pivot + Vector2(1.1, -0.35) * C, Vector2.DOWN * C * 2.0)
  table.balls.append(ball)
  table.advance(0.08, true, false)
  assert(float(flipper.angle) < float(flipper.rest) and Vector2(ball.vel).y < 0.0, "A moving reflector flipper must transfer upward momentum.")
  table.advance(0.1, false, true)
  assert(float(table.flippers[1].angle) > float(table.flippers[1].rest), "Right flipper must move independently.")

  table.reset()
  table.staged = false
  var bumper: Dictionary
  for device in table.devices:
    if device.entry.physics_kind == "bouncer":
      bumper = device
      break
  ball = table._ball(Vector2(bumper.node.position) - Vector2.DOWN * (C * 0.38 + table.ball_radius - 1.0), Vector2.DOWN * C * 3.0)
  table.balls.append(ball)
  table.advance(0.01, false, false)
  assert(table.score == 100 and Vector2(ball.vel).y < 0.0, "Pusher bumpers must score and rebound.")
  ball.pos = Vector2(bumper.node.position) - Vector2.DOWN * (C * 0.38 + table.ball_radius - 1.0)
  ball.vel = Vector2.DOWN * C * 3.0
  table.advance(0.01, false, false)
  assert(table.score == 100, "The same bumper cannot award points on every micro-impact.")

  table.reset()
  table.staged = false
  var ramp: Dictionary = table.ramps[0]
  var heading := (Vector2(ramp.path[1]) - Vector2(ramp.path[0])).normalized()
  ball = table._ball(ramp.path[0], heading * C * 12.0)
  table.balls.append(ball)
  table._try_ramp(ball)
  assert(ball.ramp == 0)
  for i in range(360):
    table.advance(1.0 / 60.0, false, false)
    if ball.ramp == -1: break
  assert(ball.ramp == -1 and table.lit_ramps.has(ramp.entry.id) and table.score >= 900)

  table.lit_targets = {"alpha": true, "beta": true, "gamma": true}
  table._maybe_multiball()
  assert(table.multiball_count == 0, "All detectors alone must not qualify for multiball.")
  table.lit_ramps["right"] = true
  table._maybe_multiball()
  assert(table.multiball_count == 1 and table.balls.size() == 3)
  table.balls[1].pos = Vector2(5 * C, 20 * C)
  table.balls[1].vel = Vector2.DOWN * 100
  table.advance(0.01, false, false)
  assert(table.lost == 1 and table.remaining == 3)
  table._award(30000, "Test")
  assert("star" not in table.earned and "throughput" in table.earned and "cost" in table.earned)

  table.reset()
  table._award(30000, "Test")
  assert("star" in table.earned)
  for i in range(3):
    table.launch(1.0)
    table.balls[0].pos = Vector2(5 * C, 20 * C)
    table.balls[0].vel = Vector2.DOWN * 100
    table.advance(0.01, false, false)
    assert(table.remaining == 2 - i)
  assert(table.finished and table.lost == 3 and "star" in table.earned)
  world.queue_free()
  await get_tree().process_frame

  var game = GAME.instantiate()
  game.level_override = level
  game.editor_playtest = true
  get_tree().root.add_child.call_deferred(game)
  await get_tree().process_frame
  assert(game.table.remaining == 3 and game.left_button != null and game.board_texture != null)
  game.queue_free()
  await get_tree().process_frame

  var editor = EDITOR.instantiate()
  get_tree().root.add_child.call_deferred(editor)
  await get_tree().process_frame
  editor._set_source(source)
  editor._start_playtest()
  assert(is_instance_valid(editor.test_game) and editor.test_game.table.remaining == 3)
  editor._end_playtest()
  assert(editor.test_game == null)
  editor.queue_free()
  await get_tree().process_frame
  print("Pinball checks passed")
  get_tree().quit()
