extends RefCounted
## Continuous, fixed-step pinball dynamics. All distances are table units.

const WIDTH := 620.0
const HEIGHT := 900.0
const RADIUS := 12.0
const STEP := 1.0 / 480.0
const GRAVITY := Vector2(0, 760)
const MAX_SPEED := 1850.0
const SHOOTER := Vector2(573, 823)
const LEFT_PIVOT := Vector2(205, 782)
const RIGHT_PIVOT := Vector2(410, 782)
const FLIPPER_LENGTH := 82.0
const FLIPPER_RADIUS := 10.0
const LEFT_REST := 0.36
const LEFT_UP := -0.53
const RIGHT_REST := PI - LEFT_REST
const RIGHT_UP := PI - LEFT_UP

# Consecutive points form solid rail segments. The centre drain and the
# two narrow outlanes have no bottom wall.
const RAILS := [
  [Vector2(28, 720), Vector2(28, 165), Vector2(42, 105), Vector2(90, 50),
    Vector2(158, 25), Vector2(400, 25), Vector2(480, 39), Vector2(545, 78),
    Vector2(592, 148), Vector2(592, 870)],
  [Vector2(545, 225), Vector2(545, 870)],
  [Vector2(70, 652), Vector2(82, 715), Vector2(205, 782)],
  [Vector2(500, 652), Vector2(488, 715), Vector2(410, 782)],
  [Vector2(28, 720), Vector2(35, 850)],
  [Vector2(82, 715), Vector2(82, 836)],
  [Vector2(488, 715), Vector2(488, 836)],
  [Vector2(545, 720), Vector2(538, 850)],
  [Vector2(55, 370), Vector2(81, 405), Vector2(81, 460)],
  [Vector2(517, 368), Vector2(500, 410), Vector2(500, 458)],
  [Vector2(103, 515), Vector2(90, 459), Vector2(96, 420)],
  [Vector2(159, 500), Vector2(150, 458)],
  [Vector2(429, 500), Vector2(439, 458)],
  [Vector2(484, 515), Vector2(496, 460)],
]
const SLINGS := [
  [Vector2(92, 584), Vector2(153, 690), Vector2(92, 690), Vector2(92, 584)],
  [Vector2(482, 584), Vector2(421, 690), Vector2(482, 690), Vector2(482, 584)],
]
const BUMPERS := [Vector2(165, 216), Vector2(302, 147), Vector2(422, 246)]
const BUMPER_RADIUS := 34.0
const TARGETS := [Vector2(70, 285), Vector2(301, 377), Vector2(508, 300)]
const TARGET_RADIUS := 17.0
const RAMPS := [
  [Vector2(130, 518), Vector2(117, 435), Vector2(128, 342), Vector2(190, 293),
    Vector2(270, 312), Vector2(351, 385), Vector2(425, 471), Vector2(465, 552), Vector2(458, 620)],
  [Vector2(457, 518), Vector2(473, 431), Vector2(462, 339), Vector2(407, 285),
    Vector2(333, 307), Vector2(252, 382), Vector2(180, 468), Vector2(132, 554), Vector2(139, 620)],
]
const RAMP_ENTRY_RADIUS := 25.0

var config := {"balls": 3, "clear": 1500, "throughput": 4000, "cost": 8000, "star": 10000}
var balls: Array[Dictionary] = []
var score := 0
var remaining := 3
var lost := 0
var staged := true
var finished := false
var left_angle := LEFT_REST
var right_angle := RIGHT_REST
var elapsed := 0.0
var accumulator := 0.0
var lit_targets := [false, false, false]
var flashes := {}
var last_event := ""
var event_until := 0.0
var multiball_count := 0
var last_ramp := -1
var last_ramp_time := -100.0
var pending_multiball := false
var earned: Array[String] = []

func reset(settings: Dictionary) -> void:
  config = settings.duplicate(true)
  balls.clear()
  score = 0
  remaining = int(config.balls)
  lost = 0
  staged = true
  finished = false
  left_angle = LEFT_REST
  right_angle = RIGHT_REST
  elapsed = 0.0
  accumulator = 0.0
  lit_targets = [false, false, false]
  flashes.clear()
  last_event = "Hold and release the launcher"
  event_until = INF
  multiball_count = 0
  last_ramp = -1
  last_ramp_time = -100.0
  pending_multiball = false
  earned.clear()

func launch(charge: float) -> void:
  if not staged or finished: return
  staged = false
  balls.append(_ball(SHOOTER, Vector2(0, -lerpf(1120.0, 1640.0, clampf(charge, 0.0, 1.0)))))
  _message("Ball launched")

func _ball(at: Vector2, velocity: Vector2) -> Dictionary:
  return {"pos": at, "vel": velocity, "ramp": -1, "distance": 0.0, "ramp_speed": 0.0}

func advance(delta: float, left_pressed: bool, right_pressed: bool) -> void:
  if finished: return
  accumulator += clampf(delta, 0.0, 0.1)
  while accumulator >= STEP:
    accumulator -= STEP
    _step(left_pressed, right_pressed)
    if finished: break

func flipper_end(left: bool) -> Vector2:
  var pivot := LEFT_PIVOT if left else RIGHT_PIVOT
  var angle := left_angle if left else right_angle
  return pivot + Vector2.from_angle(angle) * FLIPPER_LENGTH

func flashing(key: String) -> bool:
  return float(flashes.get(key, -1.0)) > elapsed

func _message(value: String) -> void:
  last_event = value
  event_until = elapsed + 2.0

func _award(points: int, message: String) -> void:
  score += points
  _message("%s  +%d" % [message, points])
  # Medals are banked when the condition is first achieved, like normal
  # Vertex medals. A subsequent drain cannot revoke an already-earned Star.
  if score >= int(config.throughput) and "throughput" not in earned: earned.append("throughput")
  if score >= int(config.cost) and "cost" not in earned: earned.append("cost")
  if score >= int(config.star) and lost == 0 and "star" not in earned: earned.append("star")

func _step(left_pressed: bool, right_pressed: bool) -> void:
  elapsed += STEP
  var previous_left := left_angle
  var previous_right := right_angle
  left_angle = move_toward(left_angle, LEFT_UP if left_pressed else LEFT_REST, (19.0 if left_pressed else 11.0) * STEP)
  right_angle = move_toward(right_angle, RIGHT_UP if right_pressed else RIGHT_REST, (19.0 if right_pressed else 11.0) * STEP)
  var left_omega := (left_angle - previous_left) / STEP
  var right_omega := (right_angle - previous_right) / STEP
  if staged: return
  for ball in balls.duplicate():
    if int(ball.ramp) >= 0:
      _advance_ramp(ball)
      continue
    var velocity: Vector2 = ball.vel
    velocity += GRAVITY * STEP
    velocity *= exp(-0.075 * STEP)
    ball.vel = velocity.limit_length(MAX_SPEED)
    ball.pos += Vector2(ball.vel) * STEP
    for rail in RAILS:
      for i in range(rail.size() - 1):
        _segment(ball, rail[i], rail[i + 1], 4.0, 0.79)
    for index in range(SLINGS.size()):
      var sling: Array = SLINGS[index]
      for i in range(sling.size() - 1):
        if _segment(ball, sling[i], sling[i + 1], 5.0, 0.86, 420.0):
          var key := "sling%d" % index
          if not flashing(key):
            flashes[key] = elapsed + 0.14
            _award(75, "Slingshot")
    for i in range(BUMPERS.size()):
      if _circle(ball, BUMPERS[i], BUMPER_RADIUS, 0.93, 610.0):
        var key := "bumper%d" % i
        if not flashing(key):
          flashes[key] = elapsed + 0.13
          _award(150, "Boson bumper")
    for i in range(TARGETS.size()):
      if _circle(ball, TARGETS[i], TARGET_RADIUS, 0.82, 390.0):
        var key := "target%d" % i
        if not flashing(key):
          flashes[key] = elapsed + 0.15
          if not lit_targets[i]:
            lit_targets[i] = true
            _award(350, "Target %d / 3" % _target_count())
            if _target_count() == 3 and balls.size() == 1:
              pending_multiball = true
          else:
            _award(100, "Target")
    _segment(ball, LEFT_PIVOT, flipper_end(true), FLIPPER_RADIUS, 0.72, 0.0, left_omega, LEFT_PIVOT)
    _segment(ball, RIGHT_PIVOT, flipper_end(false), FLIPPER_RADIUS, 0.72, 0.0, right_omega, RIGHT_PIVOT)
    _try_ramp(ball)
    # A weak shot which rolls back into the shooter can be tried again
    # without spending a ball; normal table drains always count.
    var position: Vector2 = ball.pos
    if balls.size() == 1 and int(ball.ramp) < 0 and position.x > 550.0 and position.y > SHOOTER.y and Vector2(ball.vel).y > 0.0:
      balls.erase(ball)
      staged = true
      _message("Shoot again")
    elif position.y > HEIGHT + RADIUS * 2.0:
      balls.erase(ball)
      lost += 1
      _message("Ball drained")
  for i in range(balls.size()):
    if int(balls[i].ramp) >= 0: continue
    for j in range(i + 1, balls.size()):
      if int(balls[j].ramp) < 0: _ball_contact(balls[i], balls[j])
  if pending_multiball and not balls.is_empty():
    pending_multiball = false
    lit_targets = [false, false, false]
    balls.append(_ball(Vector2(225, 86), Vector2(-240, 260)))
    balls.append(_ball(Vector2(370, 88), Vector2(240, 260)))
    multiball_count += 1
    _award(1000, "MULTIBALL!")
  if balls.is_empty() and not staged:
    pending_multiball = false
    remaining -= 1
    if remaining <= 0:
      finished = true
      _message("Game over")
    else:
      staged = true
      _message("Next ball ready")
  elif balls.size() == 1 and _target_count() == 3:
    pending_multiball = true

func _target_count() -> int:
  var total := 0
  for lit in lit_targets:
    if lit: total += 1
  return total

# Circle vs capsule: resolve penetration then impulse against the moving
# surface. A flipper transfers angular velocity at the actual contact
# point, so hitting near its tip gives a substantially stronger shot.
func _segment(ball: Dictionary, a: Vector2, b: Vector2, thickness: float, restitution: float,
    kick := 0.0, omega := 0.0, pivot := Vector2.ZERO) -> bool:
  var pos: Vector2 = ball.pos
  var closest := Geometry2D.get_closest_point_to_segment(pos, a, b)
  var offset := closest - pivot
  var surface := Vector2(-offset.y, offset.x) * omega
  return _resolve(ball, closest, RADIUS + thickness, restitution, kick, surface, (b - a).orthogonal().normalized())

func _circle(ball: Dictionary, center: Vector2, radius: float, restitution: float, kick: float) -> bool:
  return _resolve(ball, center, RADIUS + radius, restitution, kick, Vector2.ZERO, Vector2.UP)

func _resolve(ball: Dictionary, center: Vector2, radius: float, restitution: float, kick: float, surface: Vector2, fallback: Vector2) -> bool:
  var offset: Vector2 = Vector2(ball.pos) - center
  var distance_sq := offset.length_squared()
  if distance_sq >= radius * radius: return false
  var distance := sqrt(distance_sq)
  var normal := offset / distance if distance > 0.00001 else fallback
  ball.pos = center + normal * (radius + 0.035)
  var velocity: Vector2 = ball.vel
  var relative := velocity - surface
  var approach := relative.dot(normal)
  if approach >= 0.0: return false
  velocity -= normal * ((1.0 + restitution) * approach)
  var tangent := normal.orthogonal()
  velocity -= tangent * relative.dot(tangent) * 0.075
  if kick > 0.0:
    velocity += normal * maxf(0.0, kick - velocity.dot(normal))
  ball.vel = velocity.limit_length(MAX_SPEED)
  return true

func _ball_contact(a: Dictionary, b: Dictionary) -> void:
  var offset: Vector2 = Vector2(a.pos) - Vector2(b.pos)
  var distance := offset.length()
  if distance >= RADIUS * 2.0: return
  var normal := offset / distance if distance > 0.0001 else Vector2.RIGHT
  var correction := normal * (RADIUS * 2.0 - distance + 0.035) * 0.5
  a.pos += correction
  b.pos -= correction
  var approaching := (Vector2(a.vel) - Vector2(b.vel)).dot(normal)
  if approaching < 0.0:
    var impulse := normal * approaching * 0.94
    a.vel -= impulse
    b.vel += impulse

func _try_ramp(ball: Dictionary) -> void:
  var velocity: Vector2 = ball.vel
  if velocity.y > -260.0 or velocity.length() < 490.0: return
  for index in range(RAMPS.size()):
    var entrance: Vector2 = RAMPS[index][0]
    if Vector2(ball.pos).distance_squared_to(entrance) > RAMP_ENTRY_RADIUS * RAMP_ENTRY_RADIUS: continue
    ball.ramp = index
    ball.pos = entrance
    ball.distance = 0.0
    ball.ramp_speed = clampf(velocity.length() * 0.82, 470.0, 1100.0)
    _message("Ramp climb")
    return

# Ramps are a separate elevated collision layer, so the crossing tracks
# pass over the playfield, bumpers and each other. Speed drops on the
# climb and returns on the descending half, then ordinary dynamics resume.
func _advance_ramp(ball: Dictionary) -> void:
  var index: int = ball.ramp
  var points: Array = RAMPS[index]
  var length := 0.0
  for i in range(points.size() - 1):
    length += Vector2(points[i]).distance_to(points[i + 1])
  var fraction := float(ball.distance) / length
  var speed: float = ball.ramp_speed
  ball.distance += speed * (0.72 + 0.28 * absf(2.0 * fraction - 1.0)) * STEP
  var distance: float = ball.distance
  for i in range(points.size() - 1):
    var a: Vector2 = points[i]
    var b: Vector2 = points[i + 1]
    var segment_length := a.distance_to(b)
    if distance < segment_length:
      ball.pos = a.lerp(b, distance / segment_length)
      return
    distance -= segment_length
  ball.pos = points.back()
  ball.vel = Vector2(-100 if index == 0 else 100, 440.0)
  ball.ramp = -1
  var combo := index != last_ramp and last_ramp >= 0 and elapsed - last_ramp_time < 8.0
  last_ramp = index
  last_ramp_time = elapsed
  flashes["ramp%d" % index] = elapsed + 0.6
  _award(1000 if combo else 700, "Ramp combo" if combo else "Ramp completed")
