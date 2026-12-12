extends RefCounted
## The continuous solver uses the same world/grid coordinates and actual
## Vertex collision shapes. It is opt-in; normal puzzle motion is untouched.

const C := SimulationGrid.CELL
const STEP := 1.0 / 480.0
const MAX_SPEED := C * 28.0
const GRAVITY_SCALE := C * 10.0
const CATALOG = preload("res://Buildings/building_catalog.gd")
const PARTICLES = preload("res://Particles/particle_catalog.gd")
const RAILS = preload("res://Buildings/GridDevices/rail_network.gd")
const MIRROR = preload("res://Buildings/Reflector/reflector.png")
const STAR = preload("res://filled_star.png")

var level: Dictionary
var config: Dictionary
var world: Node2D
var bounds: Rect2
var gravity := Vector2.DOWN * GRAVITY_SCALE
var devices: Array[Dictionary] = []
var flippers: Array[Dictionary] = []
var ramps: Array[Dictionary] = []
var launcher: Node2D
var launch_heading := Vector2.UP
var particle_name := "z_boson"
var ball_radius := C * 0.30
var balls: Array[Dictionary] = []
var staged_ball: Particle
var score := 0
var remaining := 3
var lost := 0
var staged := true
var finished := false
var elapsed := 0.0
var accumulator := 0.0
var lit_targets := {}
var lit_ramps := {}
var cooldowns := {}
var last_event := ""
var event_until := 0.0
var multiball_count := 0
var bonus_used := false
var last_ramp := ""
var last_ramp_time := -100.0
var earned: Array[String] = []

func cell_position(cell: Vector2i) -> Vector2:
  return Vector2(cell.x, int(level.height) - 1 - cell.y) * C

func configure(data: Dictionary, board: Node2D) -> void:
  level = data
  config = data.pinball
  world = board
  bounds = Rect2(-Vector2.ONE * C * 0.5, Vector2(data.width, data.height) * C)
  gravity = Vector2(data.gravity) * GRAVITY_SCALE
  for entry in data.buildings:
    _add_device(entry)
  for entry in data.physics_pieces:
    if entry.physics_kind == "flipper": _add_flipper(entry)
    else: _add_device(entry)
  var rail_nodes: Array[Node] = []
  for device in devices:
    if device.entry.kind == "rail": rail_nodes.append(device.node)
  var masks := RAILS.connection_masks(rail_nodes)
  for node in masks: node.rail_connections = masks[node]
  for entry in data.physics_ramps:
    _add_ramp(entry)
  reset()

func _add_device(entry: Dictionary) -> void:
  var scene: PackedScene = CATALOG.SCENES[entry.kind]
  var node := scene.instantiate() as Node2D
  node.position = cell_position(Vector2i(entry.x, entry.y))
  node.set_meta("kind", entry.kind)
  node.set_meta("cell", Vector2i(entry.x, entry.y))
  node.z_index = 1
  var facing := CATALOG.DIRECTIONS.find(entry.facing)
  if entry.kind in CATALOG.FACING_KINDS or entry.kind == "edge_wall":
    node.orientation = (facing + 2) % 8 if entry.kind in ["reflector", "pusher"] else facing
  if entry.kind == "emitter":
    node.start_on_ready = false
    node.particleFlavour = PARTICLES.TYPES[PARTICLES.emission_name(entry.particles[0])][0]
    launcher = node
    launch_heading = SimulationGrid.VECTORS[facing].normalized()
    particle_name = PARTICLES.emission_name(entry.particles[0])
  elif entry.kind == "detector":
    var accepted: Array[String] = []
    accepted.assign(entry.get("accepted", entry.particles))
    node.accepted = accepted
  elif entry.kind == "gate":
    node.starts_open = entry.get("open", "true") == "true"
  elif entry.kind == "filter":
    node.filter_colour = CATALOG.FILTER_COLOURS.find(entry.get("colour", "red"))
  elif entry.kind == "magnet":
    node.polarity = -1 if str(entry.get("polarity", "positive")) in CATALOG.NEGATIVE_POLARITIES else 1
  world.add_child(node)
  var device := {"entry": entry, "node": node, "key": "device%d" % devices.size()}
  devices.append(device)
  if entry.kind == "detector":
    _label(node.position + Vector2(0, C * 0.39), str(entry.id).to_upper(), Color("a5b8cf"), 6)

func _label(at: Vector2, value: String, colour: Color, layer: int) -> void:
  var label := Label.new()
  label.text = value
  label.add_theme_font_size_override("font_size", 19)
  label.add_theme_color_override("font_color", colour)
  label.add_theme_color_override("font_outline_color", Color("101722"))
  label.add_theme_constant_override("outline_size", 5)
  label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
  label.position = at - Vector2(C, 10)
  label.size = Vector2(C * 2.0, 26)
  label.z_index = layer
  label.mouse_filter = Control.MOUSE_FILTER_IGNORE
  world.add_child(label)

func _add_flipper(entry: Dictionary) -> void:
  var pivot := Node2D.new()
  pivot.position = cell_position(Vector2i(entry.x, entry.y))
  pivot.z_index = 3
  var length := float(entry.length) * C
  var sprite := Sprite2D.new()
  sprite.texture = MIRROR
  sprite.scale = Vector2(length / float(MIRROR.get_width()), 0.4)
  sprite.offset = Vector2(0, -36.5)
  sprite.position = Vector2(length * 0.5, 0)
  pivot.add_child(sprite)
  world.add_child(pivot)
  var heading: Vector2 = SimulationGrid.VECTORS[CATALOG.DIRECTIONS.find(entry.facing)]
  # Facing points from hinge toward the tip. E/W get a small downwards rest angle.
  var side := -1.0 if entry.control == "left" else 1.0
  var rest := heading.angle() - side * 0.27
  var active := rest + side * deg_to_rad(float(entry.stroke))
  pivot.rotation = rest
  flippers.append({"node": pivot, "entry": entry, "length": length, "rest": rest, "active": active, "angle": rest, "omega": 0.0})

func _add_ramp(entry: Dictionary) -> void:
  var waypoints: Array[Vector2] = []
  var cells: Array[Vector2i] = []
  for i in range(entry.path.size()):
    var here: Vector2i = entry.path[i]
    waypoints.append(cell_position(here))
    if i == 0:
      cells.append(here)
    else:
      var previous: Vector2i = entry.path[i - 1]
      var delta := here - previous
      var direction := Vector2i(signi(delta.x), signi(delta.y))
      for step in range(1, absi(delta.x) + absi(delta.y) + 1):
        cells.append(previous + direction * step)
  var nodes: Array[Node] = []
  for cell in cells:
    var node: Node2D = CATALOG.SCENES["rail"].instantiate()
    node.position = cell_position(cell)
    node.z_index = 4
    node.modulate = Color(0.86, 0.96, 1.0, 0.82)
    node.set_meta("kind", "rail")
    node.set_meta("cell", cell)
    world.add_child(node)
    nodes.append(node)
  # Connections follow the authored sequence, not unrelated adjacent rails.
  for i in range(nodes.size()):
    var mask := 0
    if i > 0: mask |= _rail_bit(cells[i - 1] - cells[i])
    if i + 1 < cells.size(): mask |= _rail_bit(cells[i + 1] - cells[i])
    nodes[i].rail_connections = mask
  var marker := Sprite2D.new()
  marker.texture = STAR
  marker.scale = Vector2.ONE * (C * 0.26 / maxf(STAR.get_width(), STAR.get_height()))
  marker.position = waypoints[0]
  marker.z_index = 5
  world.add_child(marker)
  _label(waypoints[0] + Vector2(0, C * 0.38), str(entry.id).to_upper(), Color("a5b8cf"), 6)
  var distance := 0.0
  for i in range(waypoints.size() - 1): distance += waypoints[i].distance_to(waypoints[i + 1])
  ramps.append({"entry": entry, "path": waypoints, "length": distance, "nodes": nodes, "marker": marker})

func _rail_bit(offset: Vector2i) -> int:
  match offset:
    Vector2i.RIGHT: return 1
    Vector2i.DOWN: return 8
    Vector2i.LEFT: return 4
    Vector2i.UP: return 2
  return 0

func reset() -> void:
  _clear_balls()
  score = 0
  remaining = int(config.balls)
  lost = 0
  staged = true
  finished = false
  elapsed = 0.0
  accumulator = 0.0
  lit_targets.clear()
  lit_ramps.clear()
  cooldowns.clear()
  multiball_count = 0
  bonus_used = false
  last_ramp = ""
  last_ramp_time = -100.0
  earned.clear()
  for flipper in flippers:
    flipper.angle = flipper.rest
    flipper.omega = 0.0
    flipper.node.rotation = flipper.rest
  for device in devices:
    device.node.modulate = Color.WHITE
    if device.node.has_method("reset_device"): device.node.reset_device()
  for ramp in ramps: ramp.marker.modulate = Color.WHITE
  _stage()
  _message("Hold and release the emitter")

func _clear_balls() -> void:
  for ball in balls:
    if is_instance_valid(ball.node):
      ball.node.hide()
      ball.node.queue_free()
  balls.clear()
  if is_instance_valid(staged_ball):
    staged_ball.hide()
    staged_ball.queue_free()
  staged_ball = null

func _new_particle(at: Vector2) -> Particle:
  var type: Array = PARTICLES.TYPES[particle_name]
  var particle := PARTICLES.instantiate(type[0], type[1], type[2])
  particle.free_flight = true
  particle.position = at
  particle.direction = launch_heading
  world.add_child(particle)
  return particle

func _stage() -> void:
  staged = true
  staged_ball = _new_particle(launcher.position)
  ball_radius = staged_ball.world_collision_radius()
  var muzzle_distance := C * 0.5 / maxf(absf(launch_heading.x), absf(launch_heading.y))
  staged_ball.global_position = launcher.global_position + launch_heading * (muzzle_distance + ball_radius + 1.0)
  staged_ball.update_motion_offset()

func launch(charge: float) -> void:
  if not staged or finished: return
  staged = false
  var node := staged_ball
  staged_ball = null
  balls.append(_ball(node.global_position, launch_heading * C * lerpf(22.0, 27.0, clampf(charge, 0.0, 1.0)), node))
  _message("Z boson emitted")

func _ball(at: Vector2, velocity: Vector2, existing: Particle = null) -> Dictionary:
  var particle := existing if is_instance_valid(existing) else _new_particle(at)
  return {"node": particle, "pos": at, "vel": velocity, "radius": particle.world_collision_radius(),
    "ramp": -1, "distance": 0.0, "ramp_speed": 0.0, "ramp_lock": -1.0, "age": 0.0,
    "last_bumper": "", "drained": false}

func advance(delta: float, left_pressed: bool, right_pressed: bool) -> void:
  if finished: return
  accumulator += clampf(delta, 0.0, 0.1)
  while accumulator >= STEP:
    accumulator -= STEP
    _step(left_pressed, right_pressed)
    if finished: break
  _sync_visuals()

func _message(value: String) -> void:
  last_event = value
  event_until = elapsed + 2.0

func _award(points: int, message: String) -> void:
  if points <= 0: return
  score += points
  _message("%s  +%d" % [message, points])
  if score >= int(config.throughput) and "throughput" not in earned: earned.append("throughput")
  if score >= int(config.cost) and "cost" not in earned: earned.append("cost")
  if score >= int(config.star) and lost == 0 and "star" not in earned: earned.append("star")

func _step(left_pressed: bool, right_pressed: bool) -> void:
  elapsed += STEP
  for flipper in flippers:
    var pressed := left_pressed if flipper.entry.control == "left" else right_pressed
    var previous: float = flipper.angle
    flipper.angle = move_toward(previous, float(flipper.active if pressed else flipper.rest), (16.0 if pressed else 10.0) * STEP)
    flipper.omega = (float(flipper.angle) - previous) / STEP
  if staged: return
  for ball in balls.duplicate():
    ball.age += STEP
    if int(ball.ramp) >= 0:
      _advance_ramp(ball)
      continue
    var velocity: Vector2 = ball.vel
    velocity += gravity * STEP
    velocity *= exp(-0.20 * STEP)
    ball.vel = velocity.limit_length(MAX_SPEED)
    _move_solid(ball)
    for device in devices:
      var entry: Dictionary = device.entry
      var node: Node2D = device.node
      if entry.kind in ["pusher", "holder", "magnet"] and Vector2(ball.pos).distance_squared_to(node.position) < pow(C * 0.38 + float(ball.radius) + 1.0, 2):
        var repeat_hit: bool = ball.last_bumper == device.key
        var kick := 0.0 if repeat_hit else float(entry.get("kick", 0.0)) * C
        if _circle(ball, node.position, C * 0.38, 0.67, kick):
          # The same bumper cannot sustain an infinite powered/scoring loop.
          # A nearly vertical, slow return rolls off its rounded shoulder.
          if repeat_hit and absf(Vector2(ball.vel).x) < C * 0.45:
            var deflection: Vector2 = ball.vel
            deflection.x += C * (0.65 if node.position.x < bounds.get_center().x else -0.65)
            ball.vel = deflection
          if entry.kind == "pusher" and not repeat_hit:
            ball.last_bumper = device.key
            if elapsed >= float(cooldowns.get(device.key, -1.0)):
              cooldowns[device.key] = elapsed + 1.0
              node.next_push()
              _award(int(entry.points), "Pusher")
    for flipper in flippers:
      var pivot: Vector2 = flipper.node.position
      var tip := pivot + Vector2.from_angle(float(flipper.angle)) * float(flipper.length)
      _segment(ball, pivot, tip, C * 0.12, 0.55, float(flipper.omega))
    _try_ramp(ball)
    var position: Vector2 = ball.pos
    if ball.drained or (int(ball.ramp) < 0 and not bounds.grow(C).has_point(position)):
      balls.erase(ball)
      ball.node.hide()
      ball.node.queue_free()
      lost += 1
      _message("Ball drained")
  for i in range(balls.size()):
    if int(balls[i].ramp) >= 0: continue
    for j in range(i + 1, balls.size()):
      if int(balls[j].ramp) < 0: _ball_contact(balls[i], balls[j])
  _maybe_multiball()
  if balls.is_empty() and not staged:
    remaining -= 1
    lit_targets.clear()
    lit_ramps.clear()
    bonus_used = false
    last_ramp = ""
    last_ramp_time = -100.0
    cooldowns.clear()
    if remaining <= 0:
      finished = true
      _message("Game over")
    else:
      _stage()
      _message("Next Z boson ready")

# Sweep against actual Vertex solid buildings. Reflectors use their
# existing particle-specific surface geometry, and all impacts are damped.
func _move_solid(ball: Dictionary) -> void:
  var remaining_time := STEP
  for attempt in range(5):
    if remaining_time <= 0.000001: break
    var from: Vector2 = ball.pos
    var motion := Vector2(ball.vel) * remaining_time
    var best: Dictionary = {}
    var hit_device: Dictionary = {}
    for device in devices:
      var entry: Dictionary = device.entry
      var kind: String = entry.kind
      var node: Node2D = device.node
      if kind in ["pusher", "holder", "magnet", "rail"]: continue
      if from.distance_squared_to(node.position) > pow(C * 1.5 + float(ball.radius) + motion.length(), 2): continue
      if kind == "gate":
        var axis: Vector2 = SimulationGrid.VECTORS[CATALOG.DIRECTIONS.find(entry.facing)]
        if motion.dot(axis) > 0.0: continue
      if kind == "glass" and ball.node.passes_glass(): continue
      if kind == "filter" and ball.node.flavour == Particle.Flavour.PHOTON: continue
      var hit: Dictionary
      if kind == "reflector": hit = node.sweep_for(ball.node, from, motion)
      else: hit = node.sweep(from, motion, float(ball.radius))
      if hit.is_empty() or motion.dot(Vector2(hit.normal)) >= -0.000001: continue
      if best.is_empty() or float(hit.fraction) < float(best.fraction):
        best = hit
        hit_device = device
    if best.is_empty():
      ball.pos = from + motion
      break
    if hit_device.entry.kind == "emitter" and motion.dot(launch_heading) < 0.0:
      ball.drained = true
      return
    var fraction := clampf(float(best.fraction), 0.0, 1.0)
    var normal: Vector2 = best.normal
    ball.pos = from + motion * fraction + normal * 0.09
    var velocity: Vector2 = ball.vel
    var restitution := 0.69 if hit_device.entry.kind == "reflector" else 0.58
    var approach := velocity.dot(normal)
    var rebound := (velocity - normal * (1.0 + restitution) * approach).limit_length(MAX_SPEED)
    # A slow ball balancing exactly on a flat device edge should roll off
    # its bevel rather than hang there indefinitely under gravity.
    if normal.y < -0.9 and absf(rebound.x) < C * 0.35 and absf(rebound.y) < C * 0.5:
      rebound.x = C * (0.4 if from.x < bounds.get_center().x else -0.4)
    ball.vel = rebound
    if hit_device.entry.kind == "detector":
      var detector: Node2D = hit_device.node
      var id: String = hit_device.entry.id
      if detector.accepts(ball.node) and not lit_targets.has(id):
        lit_targets[id] = true
        ball.last_bumper = ""
        _award(int(hit_device.entry.points), "Detector " + id.to_upper())
    remaining_time *= 1.0 - fraction
    if fraction < 0.000001: remaining_time = maxf(0.0, remaining_time - STEP * 0.02)

func _segment(ball: Dictionary, a: Vector2, b: Vector2, thickness: float, restitution: float, omega: float) -> bool:
  var closest := Geometry2D.get_closest_point_to_segment(ball.pos, a, b)
  var offset := closest - a
  var surface := Vector2(-offset.y, offset.x) * omega
  return _resolve(ball, closest, float(ball.radius) + thickness, restitution, 0.0, surface, (b - a).orthogonal().normalized())

func _circle(ball: Dictionary, center: Vector2, radius: float, restitution: float, kick: float) -> bool:
  return _resolve(ball, center, radius + float(ball.radius), restitution, kick, Vector2.ZERO, Vector2.UP)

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
  velocity -= tangent * relative.dot(tangent) * 0.11
  if kick > 0.0:
    velocity += normal * maxf(0.0, kick - velocity.dot(normal))
  ball.vel = velocity.limit_length(MAX_SPEED)
  return true

func _ball_contact(a: Dictionary, b: Dictionary) -> void:
  var offset: Vector2 = Vector2(a.pos) - Vector2(b.pos)
  var distance := offset.length()
  var diameter := float(a.radius) + float(b.radius)
  if distance >= diameter: return
  var normal := offset / distance if distance > 0.0001 else Vector2.RIGHT
  var correction := normal * (diameter - distance + 0.035) * 0.5
  a.pos += correction
  b.pos -= correction
  var approaching := (Vector2(a.vel) - Vector2(b.vel)).dot(normal)
  if approaching < 0.0:
    var impulse := normal * approaching * 0.87
    a.vel -= impulse
    b.vel += impulse

func _try_ramp(ball: Dictionary) -> void:
  if elapsed < float(ball.ramp_lock): return
  var velocity: Vector2 = ball.vel
  for index in range(ramps.size()):
    var ramp: Dictionary = ramps[index]
    var entrance: Vector2 = ramp.path[0]
    var direction := (Vector2(ramp.path[1]) - entrance).normalized()
    if velocity.dot(direction) < float(ramp.entry.entry_speed) * C: continue
    if Vector2(ball.pos).distance_squared_to(entrance) > pow(C * 0.30, 2): continue
    ball.ramp = index
    ball.pos = entrance
    ball.distance = 0.0
    ball.ramp_speed = clampf(velocity.length() * 0.75, C * 5.0, C * 16.0)
    _message("Ramp " + str(ramp.entry.id).to_upper())
    return

func _advance_ramp(ball: Dictionary) -> void:
  var ramp: Dictionary = ramps[int(ball.ramp)]
  var points: Array = ramp.path
  var fraction := float(ball.distance) / float(ramp.length)
  ball.distance += float(ball.ramp_speed) * (0.67 + 0.33 * absf(2.0 * fraction - 1.0)) * STEP
  var distance: float = ball.distance
  for i in range(points.size() - 1):
    var a: Vector2 = points[i]
    var b: Vector2 = points[i + 1]
    var segment_length := a.distance_to(b)
    if distance < segment_length:
      ball.pos = a.lerp(b, distance / segment_length)
      return
    distance -= segment_length
  var exit_direction := (Vector2(points.back()) - Vector2(points[points.size() - 2])).normalized()
  ball.pos = Vector2(points.back()) + exit_direction * 0.15 * C
  ball.vel = exit_direction * C * 5.5
  ball.ramp = -1
  ball.ramp_lock = elapsed + 1.5
  ball.last_bumper = ""
  var id: String = ramp.entry.id
  var first := not lit_ramps.has(id)
  lit_ramps[id] = true
  var combo := id != last_ramp and not last_ramp.is_empty() and elapsed - last_ramp_time < 9.0
  last_ramp = id
  last_ramp_time = elapsed
  var points_value := int(ramp.entry.points)
  var award := points_value + (floori(points_value * 0.5) if combo else 0) if first else floori(points_value / 3.0)
  _award(award, "Ramp combo" if combo and first else "Ramp completed")

func _maybe_multiball() -> void:
  var bonus: Dictionary = level.multiball
  if bonus_used or int(bonus.balls) == 0 or balls.size() != 1 or lit_targets.size() < int(bonus.targets) or lit_ramps.size() < int(bonus.ramps): return
  bonus_used = true
  multiball_count += 1
  # Extra balls use the real emitter and its muzzle, with staggered
  # velocities. They are not free score refills after the next drain.
  var muzzle_distance := C * 0.5 / maxf(absf(launch_heading.x), absf(launch_heading.y))
  var muzzle := launcher.position + launch_heading * (muzzle_distance + ball_radius + 1.0)
  for i in range(int(bonus.balls)):
    var at := muzzle + launch_heading * (ball_radius * 2.0 + 3.0) * i
    balls.append(_ball(at, launch_heading * C * (22.5 + 2.0 * i)))
  _award(int(bonus.points), "MULTIBALL!")

func _sync_visuals() -> void:
  for flipper in flippers: flipper.node.rotation = flipper.angle
  for ball in balls:
    var node: Particle = ball.node
    node.global_position = ball.pos
    node.direction = Vector2(ball.vel).normalized()
    node.z_index = 5 if int(ball.ramp) >= 0 else 3
    node.update_motion_offset()
  for device in devices:
    var node: Node2D = device.node
    if device.entry.kind == "detector":
      node.modulate = Color("b7f8dc") if lit_targets.has(device.entry.id) else Color.WHITE
    elif device.entry.kind == "pusher":
      node.modulate = Color("c5f8df") if float(cooldowns.get(device.key, -1.0)) > elapsed + 0.80 else Color.WHITE
  for ramp in ramps:
    ramp.marker.modulate = Color("79e1c0") if lit_ramps.has(ramp.entry.id) else Color.WHITE
