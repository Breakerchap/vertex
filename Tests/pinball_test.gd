extends Node

const TABLE = preload("res://MainScene/pinball_physics.gd")
const PARSER = preload("res://Levels/level_parser.gd")
const GAME = preload("res://MainScene/pinball_game.tscn")
const EDITOR = preload("res://MainScene/level_editor.tscn")
const FIXTURE := "res://Levels/Uncompleted/Z Pinball.level"

func _ready() -> void:
  var source := FileAccess.get_file_as_string(FIXTURE)
  var level := PARSER.parse(source)
  assert(not level.has("error"), str(level))
  assert(level.pinball.balls == 3 and level.pinball.star == 10000)
  assert(PARSER.migrate_rates(source) == source)
  assert(PARSER.parse("8 x 12; pinball: {balls=0};").has("error"))
  assert(PARSER.parse("8 x 12; pinball: {star=1};").has("error"))
  var table := TABLE.new()
  table.reset(level.pinball)
  assert(table.remaining == 3 and table.staged and table.balls.is_empty())
  table.launch(0.7)
  assert(not table.staged and table.balls.size() == 1)
  var entered_playfield := false
  for i in range(180):
    table.advance(1.0 / 60.0, false, false)
    if not table.balls.is_empty() and Vector2(table.balls[0].pos).x < 525.0:
      entered_playfield = true
      break
  assert(entered_playfield, "The launcher must deliver the ball to the playable table.")

  table.reset(level.pinball)
  table.staged = false
  var ball := table._ball(TABLE.LEFT_PIVOT + Vector2(62, -24), Vector2(0, 150))
  table.balls.append(ball)
  table.advance(0.08, true, false)
  assert(table.left_angle < TABLE.LEFT_REST and Vector2(ball.vel).y < 0.0, "A moving flipper must transfer upward momentum.")
  table.advance(0.1, false, true)
  assert(table.right_angle > TABLE.RIGHT_REST, "Right flipper must move independently.")

  table.reset(level.pinball)
  table.staged = false
  ball = table._ball(TABLE.BUMPERS[0] + Vector2(0, -45), Vector2(0, 250))
  table.balls.append(ball)
  table.advance(0.01, false, false)
  assert(table.score >= 150 and Vector2(ball.vel).y < 0.0, "Bumpers must score and rebound the ball.")

  table.reset(level.pinball)
  table.staged = false
  ball = table._ball(TABLE.RAMPS[0][0], Vector2(0, -750))
  table.balls.append(ball)
  table._try_ramp(ball)
  assert(ball.ramp == 0, "A fast upward shot should enter the raised ramp.")
  for i in range(120):
    table.advance(1.0 / 60.0, false, false)
    if ball.ramp == -1: break
  assert(ball.ramp == -1 and table.score >= 700, "A completed ramp must score and return the ball.")

  table.reset(level.pinball)
  table.staged = false
  ball = table._ball(Vector2.ZERO, Vector2.ZERO)
  table.balls.append(ball)
  for center in TABLE.TARGETS:
    ball.pos = Vector2(center) - Vector2(0, TABLE.RADIUS + TABLE.TARGET_RADIUS - 1.0)
    ball.vel = Vector2(0, 300)
    table.advance(0.01, false, false)
  assert(table.multiball_count == 1 and table.balls.size() == 3, "Three distinct targets must trigger multiball.")
  table.balls[1].pos = Vector2(310, TABLE.HEIGHT + 40)
  table.balls[1].vel = Vector2.DOWN * 100
  table.advance(0.01, false, false)
  assert(table.lost == 1 and table.remaining == 3, "A multiball drain must count as a loss without spending the current life.")
  table._award(10000, "Test")
  assert("star" not in table.earned and "throughput" in table.earned and "cost" in table.earned)

  table.reset(level.pinball)
  table._award(10000, "Test")
  assert("star" in table.earned, "Reaching the Star threshold without a drain must earn it.")
  for i in range(3):
    table.launch(1.0)
    table.balls[0].pos = Vector2(310, TABLE.HEIGHT + 40)
    table.balls[0].vel = Vector2.DOWN * 100
    table.advance(0.01, false, false)
    assert(table.remaining == 2 - i)
  assert(table.finished and table.lost == 3 and "star" in table.earned)

  var game = GAME.instantiate()
  game.level_override = level
  game.editor_playtest = true
  get_tree().root.add_child.call_deferred(game)
  await get_tree().process_frame
  assert(game.table.remaining == 3 and game.left_button != null and game.right_button != null)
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
