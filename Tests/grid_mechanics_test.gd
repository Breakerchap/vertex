extends SceneTree

const CATALOG = preload("res://Buildings/building_catalog.gd")
const PARTICLES = preload("res://Particles/particle_catalog.gd")
const BOSON = preload("res://Particles/Boson/boson.gd")
const FORECAST = preload("res://MainScene/simulation_forecast.gd")
const RAIL = preload("res://Buildings/GridDevices/rail.tscn")
const RAIL_NETWORK = preload("res://Buildings/GridDevices/rail_network.gd")
const CELL := SimulationGrid.CELL
var failures := 0
var sim: ParticleSimulation

func _initialize() -> void:
  _run.call_deferred()

func _check(condition: bool, message: String) -> void:
  if not condition:
    failures += 1
    push_error(message)

func _new_board() -> void:
  if is_instance_valid(sim): sim.free()
  sim = ParticleSimulation.new()
  sim.running = false
  root.add_child(sim)

func _device(kind: String, cell: Vector2, properties := {}) -> Node2D:
  var scene: PackedScene = RAIL if kind == "rail" else CATALOG.SCENES[kind]
  var device := scene.instantiate() as Node2D
  device.position = cell * CELL
  device.set_meta("kind", kind)
  for property in properties: device.set(property, properties[property])
  sim.add_child(device)
  return device

func _particle(name: String, cell: Vector2, direction := Vector2.RIGHT, pace := -1.0) -> Particle:
  var type: Array = PARTICLES.TYPES[name]
  var result := PARTICLES.instantiate(type[0], type[1], type[2])
  result.position = cell * CELL
  result.direction = direction
  if pace >= 0.0: result.speed = pace
  sim.add_child(result)
  return result

func _at(particle: Particle, cell: Vector2) -> bool:
  return particle.motion_position().is_equal_approx(cell * CELL)

func _momentum(particles: Array[Particle]) -> Vector2:
  var total := Vector2.ZERO
  for particle in particles:
    if particle.is_neutrino(): continue
    var weight := particle.mass if particle.mass > 0.0 else 1.0
    total += weight * particle.speed * particle.direction.normalized()
  return total

func _movement_and_hitboxes() -> void:
  _new_board()
  var slow := _particle("electron", Vector2.ZERO, Vector2(1, 0.9), 0.5)
  var fast := _particle("photon", Vector2(0, 3))
  var anti := _particle("positron", Vector2(0, 5))
  sim.step_simulation()
  _check(slow.direction == Vector2.ONE and slow.global_position == Vector2.ZERO, "The logical position should stay on a tile centre in transit.")
  _check(_at(slow, Vector2.ONE.normalized() * 0.5) and _at(fast, Vector2(1.5, 3)) and _at(anti, Vector2(1, 5)), "Fractional, light and normal speed should use cells per tick.")
  sim.step_simulation(2.0 * sqrt(2.0) - 1.0)
  _check(_at(slow, Vector2.ONE), "A diagonal should reach the next tile centre after travelling its full length.")
  for name in PARTICLES.TYPES:
    var particle := _particle(name, Vector2(20, 20))
    var art_width := particle.sprite.texture.get_width() * particle.sprite.global_scale.x
    _check(is_equal_approx(particle.world_collision_radius() * 2.0, art_width), name + " collision diameter must match its sprite.")
    if particle.is_neutrino():
      _check(is_equal_approx(particle.scale.x, 0.16), name + " should be 60% larger.")
    particle.queue_free()

func _gravity() -> void:
  _new_board()
  sim.gravity = Vector2(1, -1).normalized() * 0.5
  var electron := _particle("electron", Vector2.ZERO)
  var photon := _particle("photon", Vector2(0, 4))
  var neutrino := _particle("alpha_neutrino", Vector2(0, 8))
  var proton := _particle("proton", Vector2(0, 12))
  var resting := _particle("muon", Vector2(0, 16), Vector2.ZERO, 0.0)
  var gluon := _particle("gluon", Vector2(0, 20))
  var particles := [electron, photon, neutrino, proton, resting, gluon]
  var starts: Array[Vector2] = []
  var velocities: Array[Vector2] = []
  for particle in particles:
    starts.append(particle.motion_position())
    velocities.append(particle.direction.normalized() * particle.speed)
  sim.step_simulation(0.5)
  var forecast := FORECAST.new(sim, [])
  sim.step_simulation(1.5)
  forecast.shadow.step_simulation(1.5)
  for i in range(particles.size()):
    var expected := starts[i] + (velocities[i] + sim.gravity) * CELL * 2.0
    _check(particles[i].motion_position().distance_to(expected) < CELL * 0.0001,
      "Gravity must add a constant, mass-independent displacement across fractional ticks.")
    _check(forecast.shadow._particles()[i].motion_position().distance_to(expected) < CELL * 0.0001,
      "The forecast must use the same gravity and continue from fractional positions.")
    _check((particles[i].direction.normalized() * particles[i].speed).is_equal_approx(velocities[i]),
      "Drift must not accumulate or change intrinsic momentum.")
  forecast.dispose()
  _new_board()
  sim.gravity = Vector2.LEFT
  var cancelled := _particle("electron", Vector2.ZERO)
  sim.step_simulation(2)
  _check(_at(cancelled, Vector2.ZERO), "Opposite gravity should cancel motion exactly.")
  _new_board()
  sim.gravity = Vector2.UP
  _device("wall", Vector2.UP)
  var falling := _particle("electron", Vector2.ZERO, Vector2.ZERO, 0.0)
  sim.step_simulation()
  _check(falling.is_queued_for_deletion(), "Gravity must sweep particles into solid blockers, not teleport through them.")
  _new_board()
  var holder := _device("holder", Vector2.ZERO)
  var held := _particle("electron", Vector2.LEFT)
  sim.step_simulation()
  sim.gravity = Vector2.UP
  sim.step_simulation()
  _check(held.held_by == holder and _at(held, Vector2.ZERO), "A holder must retain its captured particle under gravity.")

func _devices() -> void:
  _new_board()
  var gate = _device("gate", Vector2.ZERO)
  var blocked := _particle("electron", Vector2.LEFT)
  sim.step_simulation()
  _check(gate.gate_open and blocked.is_queued_for_deletion(), "A closed gate should stop the hit and open.")
  var passed := _particle("electron", Vector2.LEFT)
  sim.step_simulation(2)
  _check(not gate.gate_open and _at(passed, Vector2.RIGHT), "An open gate closes while passing the hit exactly once.")
  _new_board()
  var rotated_gate = _device("gate", Vector2.ZERO, {"orientation": 2, "starts_open": true})
  var side_hit := _particle("electron", Vector2.LEFT)
  sim.step_simulation()
  _check(side_hit.is_queued_for_deletion() and rotated_gate.gate_open, "Side hits should be blocked without toggling a gate.")
  var through := _particle("electron", Vector2.UP, Vector2.DOWN)
  sim.step_simulation(2)
  _check(_at(through, Vector2.DOWN) and not rotated_gate.gate_open, "The gate should toggle only along its rotated axis.")

  for name in ["photon", "electron", "positron", "muon", "anti_muon", "alpha_neutrino", "beta_neutrino", "delta_neutrino",
      "up_r", "down_b", "w_plus", "w_minus", "z_boson"]:
    _new_board()
    _device("glass", Vector2.ZERO)
    var particle := _particle(name, Vector2.LEFT)
    sim.step_simulation(1.0 / particle.speed + 1.0)
    _check(not particle.is_queued_for_deletion() and _at(particle, Vector2.ZERO), name + " should pass the glass and wait at its centre.")
    sim.step_simulation(1.0 / particle.speed)
    _check(_at(particle, Vector2.RIGHT), name + " should carry on at full speed after passing glass.")
  _new_board()
  _device("glass", Vector2.ZERO)
  var proton := _particle("proton", Vector2.LEFT)
  sim.step_simulation()
  _check(proton.is_queued_for_deletion(), "Glass should still stop hadrons.")

  _new_board()
  _device("filter", Vector2.ZERO, {"filter_colour": 2})
  var good := _particle("down_b", Vector2.LEFT)
  var bad := _particle("up_g", Vector2.RIGHT, Vector2.LEFT)
  sim.step_simulation(2)
  _check(_at(good, Vector2.RIGHT) and not bad.is_queued_for_deletion() and bad.direction == Vector2.RIGHT,
    "A filter should pass the matching quark and bounce the other one.")
  var blue := _particle("photon", Vector2.LEFT)
  sim.step_simulation()
  _check(_at(blue, Vector2.RIGHT * 0.5), "Uncoloured photons should pass through a filter.")

  for name in ["electron", "neutron"]:
    _new_board()
    _device("filter", Vector2.ZERO)
    var rejected := _particle(name, Vector2.LEFT)
    sim.step_simulation()
    _check(rejected.is_queued_for_deletion(), "A filter should absorb a " + name + ".")

  _new_board()
  _device("edge_wall", Vector2.ZERO)
  var stopped := _particle("photon", Vector2.ZERO)
  var clear := _particle("photon", Vector2.LEFT, Vector2.LEFT)
  sim.step_simulation(0.5)
  _check(stopped.is_queued_for_deletion() and _at(clear, Vector2.LEFT * 1.75), "An inter-tile wall should block one edge and leave the cell usable.")

  _new_board()
  var holder = _device("holder", Vector2.ZERO)
  var held := _particle("up_r", Vector2.LEFT)
  sim.step_simulation(2)
  _check(held.held_by == holder and _at(held, Vector2.ZERO), "The holder should retain its particle.")
  _particle("down_b", Vector2.RIGHT, Vector2.LEFT)
  sim.step_simulation()
  var product := sim._particles()[0]
  _check(product.flavour == Particle.Flavour.PION_ZERO and product.held_by == null and holder.held_particle == null and product.direction == Vector2.LEFT, "The holder should release the product along the incoming quark’s heading.")

  _new_board()
  var pusher = _device("pusher", Vector2.ZERO)
  var first := _particle("electron", Vector2.LEFT)
  sim.step_simulation(2)
  _check(_at(first, Vector2(1, -1)) and first.direction == Vector2.RIGHT and not pusher.push_up, "The first push should go up without changing momentum.")
  var second := _particle("electron", Vector2.LEFT)
  sim.step_simulation(2)
  _check(_at(second, Vector2(1, 1)) and second.direction == Vector2.RIGHT and pusher.push_up, "The second push should go down without changing momentum.")
  _new_board()
  _device("pusher", Vector2.ZERO, {"orientation": 2})
  var shifted := _particle("electron", Vector2.DOWN, Vector2.UP)
  sim.step_simulation(2)
  _check(_at(shifted, Vector2(1, -1)) and shifted.direction == Vector2.UP, "Turning a pusher should rotate the offset without turning the particle.")

func _pusher_contacts() -> void:
  for pushed_first in [false, true]:
    _new_board()
    _device("pusher", Vector2.ZERO)
    if pushed_first: _particle("up_r", Vector2.LEFT)
    _particle("down_b", Vector2.UP, Vector2.ZERO)
    if not pushed_first: _particle("up_r", Vector2.LEFT)
    sim.step_simulation()
    var particles := sim._particles()
    _check(particles.size() == 1 and particles[0].flavour == Particle.Flavour.PION_ZERO
      and particles[0].direction == Vector2.RIGHT,
      "A push at the end of a tick should react with the resting quark while retaining the incoming momentum.")

  _new_board()
  var pusher := _device("pusher", Vector2.ZERO)
  var photon := _particle("photon", Vector2.LEFT)
  var forecast := FORECAST.new(sim, [pusher])
  sim.step_simulation()
  forecast.shadow.step_simulation()
  _check(photon.is_queued_for_deletion() and not pusher.push_up,
    "A photon should activate the pusher and be absorbed.")
  _check(forecast.shadow._particles().is_empty() and not forecast.shadow._active_descendants("grid_buildings")[0].push_up,
    "The forecast should also absorb the photon and activate the pusher.")
  forecast.dispose()
  var following := _particle("electron", Vector2.LEFT)
  sim.step_simulation()
  _check(_at(following, Vector2.DOWN) and pusher.push_up,
    "A photon should advance the direction of the next push.")

  _new_board()
  _device("pusher", Vector2.ZERO)
  _device("pusher", Vector2.UP * 2.0)
  var up := _particle("up_r", Vector2.LEFT)
  var down := _particle("down_b", Vector2(-1, -2))
  sim.step_simulation()
  _check(sim._particles().size() == 2 and _at(up, Vector2.UP) and _at(down, Vector2.UP * 3.0),
    "Particles pushed in parallel should stay separated.")

  for orientation in [2, 4]:
    _new_board()
    var first := _device("pusher", Vector2.ZERO)
    var second := _device("pusher", Vector2.UP, {"orientation": orientation})
    var electron := _particle("electron", Vector2.LEFT, Vector2.RIGHT, 1.0)
    sim.step_simulation()
    var expected := Vector2(1, -1) if orientation == 2 else Vector2.ZERO
    _check(_at(electron, expected) and electron.direction == Vector2.RIGHT and not first.push_up and not second.push_up,
      "A second pusher should act immediately, with each pusher firing once per chain.")

  # Equal-mass parallel streams must exchange a transverse impulse when
  # the pusher sweeps one particle into the other, regardless of pair order.
  for pushed_name in ["muon", "up_r"]:
    var target_name := "up_r" if pushed_name == "muon" else "muon"
    for pushed_first in [false, true]:
      for orientation in [0, 4]:
        _new_board()
        var collision_pusher := _device("pusher", Vector2.ZERO, {"orientation": orientation})
        var shift := Vector2.UP if orientation == 0 else Vector2.DOWN
        var pushed: Particle
        var target: Particle
        if pushed_first:
          pushed = _particle(pushed_name, Vector2.LEFT)
          target = _particle(target_name, Vector2.LEFT + shift)
        else:
          target = _particle(target_name, Vector2.LEFT + shift)
          pushed = _particle(pushed_name, Vector2.LEFT)
        sim.step_simulation()
        _check(sim._particles().size() == 2 and not collision_pusher.push_up
          and pushed.direction.dot(shift) < -0.1 and target.direction.dot(shift) > 0.1
          and pushed.speed > 0.0 and target.speed > 0.0,
          "A pusher collision between parallel muon/quark streams must deflect both particles.")

func _rails_and_forecast() -> void:
  _new_board()
  var loop := [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]
  var rails: Array[Node] = []
  for cell in loop: rails.append(_device("rail", cell))
  var masks := RAIL_NETWORK.connection_masks(rails)
  _check(masks[rails[0]] == 3 and masks[rails[1]] == 6 and masks[rails[2]] == 12 and masks[rails[3]] == 9, "A closed loop should use the correct corner connections.")
  var rider := _device("holder", Vector2.ZERO)
  var second := _device("gate", Vector2.RIGHT, {"starts_open": true})
  var held := _particle("electron", Vector2.LEFT)
  sim.step_simulation(0.5)
  var buildings := rails.duplicate()
  buildings.append_array([rider, second])
  var forecast := FORECAST.new(sim, buildings)
  forecast.shadow.step_simulation(0.5)
  var shadow_particle: Particle = forecast.shadow._particles()[0]
  sim.step_simulation(0.5)
  _check(held.held_by == rider and _at(held, Vector2.RIGHT) and _at(shadow_particle, Vector2.RIGHT), "Held particles and forecast copies should ride with their holder.")
  _check(second.position.is_equal_approx(Vector2.ONE * CELL), "Rail riders should advance simultaneously clockwise.")
  rails[0].counterclockwise = true
  sim.step_simulation()
  _check(rider.position == Vector2.ZERO and second.position.is_equal_approx(Vector2.RIGHT * CELL), "One reversed rail should reverse the loop.")
  _check(RAIL_NETWORK.connection_masks(rails) == masks, "Reversing travel must not change the rail shape.")
  forecast.dispose()
  _new_board()
  rails.clear()
  for x in range(2):
    for y in range(3):
      rails.append(_device("rail", Vector2(x, y)))
  masks = RAIL_NETWORK.connection_masks(rails)
  _check(masks[rails[1]] == 10 and masks[rails[4]] == 10, "A narrow circuit should use straight sprites rather than showing false cross-links.")
  rider = _device("pusher", Vector2(1, 1))
  sim.step_simulation()
  _check(rider.position.is_equal_approx(Vector2(1, 2) * CELL), "A narrow rectangular loop should follow its perimeter.")
  _new_board()
  rails.clear()
  for cell in [Vector2.ZERO, Vector2.RIGHT, Vector2.RIGHT * 2.0]:
    rails.append(_device("rail", cell))
  masks = RAIL_NETWORK.connection_masks(rails)
  _check(masks[rails[0]] == 1 and masks[rails[1]] == 5 and masks[rails[2]] == 4, "An open rail line should use both ends and a straight sprite.")
  var expected := {0: Vector2i(0, 0), 1: Vector2i(1, 2), 2: Vector2i(1, 3), 4: Vector2i(1, 0), 8: Vector2i(1, 1), 3: Vector2i(2, 2), 6: Vector2i(2, 3), 12: Vector2i(2, 0), 9: Vector2i(2, 1), 5: Vector2i(3, 0), 10: Vector2i(3, 1)}
  for mask in expected:
    _check(RAIL_NETWORK.sprite_parts(mask) == [expected[mask]], "Rail sprite and rotation must match mask %d." % mask)
  rider = _device("holder", Vector2.RIGHT)
  sim.step_simulation(0.5)
  _check(rider.position.is_equal_approx(Vector2.RIGHT * CELL), "The logical rider must remain centred during the tick.")
  _check(Vector2(sim._rail_visual_offsets.get(rider, Vector2.ZERO)).is_equal_approx(Vector2.RIGHT * CELL * 0.5), "The rail rider should render halfway to its destination after half a tick.")
  sim.step_simulation(0.5)
  _check(rider.position.is_equal_approx(Vector2.RIGHT * 2.0 * CELL), "An open rail should carry a rider towards the end.")
  buildings = rails.duplicate()
  buildings.append(rider)
  forecast = FORECAST.new(sim, buildings)
  sim.step_simulation()
  forecast.shadow.step_simulation()
  _check(rider.position.is_equal_approx(Vector2.RIGHT * CELL) and forecast.shadow._active_descendants("grid_buildings").back().position.is_equal_approx(rider.position), "The rail and forecast must reverse at the far end.")
  sim.step_simulation()
  _check(rider.position.is_equal_approx(Vector2.ZERO), "The reversed rail should reach the near end.")
  sim.step_simulation()
  _check(rider.position.is_equal_approx(Vector2.RIGHT * CELL), "The rider must reverse again without waiting at the end.")
  _check(sim._rail_arrows[Vector2i.ZERO] == Vector2i.RIGHT, "Arrows should reflect the current direction.")
  forecast.dispose()
  _new_board()
  rails.clear()
  for cell in [Vector2.ZERO, Vector2.RIGHT, Vector2(1, 1), Vector2(1, 2)]:
    rails.append(_device("rail", cell))
  rider = _device("wall", Vector2.ZERO)
  var rear := _device("wall", Vector2.RIGHT)
  sim.step_simulation(2)
  _check(rider.position.is_equal_approx(Vector2(1, 1) * CELL) and rear.position.is_equal_approx(Vector2(1, 2) * CELL), "Open bent tracks should move all riders together.")
  sim.step_simulation()
  _check(rider.position.is_equal_approx(Vector2.RIGHT * CELL) and rear.position.is_equal_approx(Vector2(1, 1) * CELL), "All riders should reverse together, retaining their spacing.")
  _new_board()
  for cell in loop:
    _device("rail", cell, {"track": str(cell)})
  var independent_rail := _device("rail", Vector2(4, 0), {"counterclockwise": true})
  rider = _device("wall", Vector2.ZERO)
  var stationary := _device("wall", Vector2(4, 0))
  sim.step_simulation(0.5)
  _check(rider.position == Vector2.ZERO, "Rails must wait for a whole grid tick.")
  sim.step_simulation(0.5)
  _check(rider.position.is_equal_approx(Vector2.RIGHT * CELL) and stationary.position.is_equal_approx(independent_rail.position), "Adjacent rails should connect automatically, and separate incomplete tracks should not change a loop.")

func _forecast_cycles() -> void:
  _new_board()
  var emitter := _device("emitter", Vector2.ZERO, {"start_on_ready": false, "period": 2.0}) as ParticleEmitter
  var detector := _device("detector", Vector2.RIGHT * 2.0, {"accepted": ["electron"] as Array[String]})
  emitter.start_emitting()
  var forecast := FORECAST.new(sim, [emitter, detector])
  for i in range(10000):
    if forecast.advance(): break
  _check(forecast.verified_cycle and forecast.measured_grid_ticks > 0.0
    and is_equal_approx(forecast.measured_grid_ticks / maxf(1.0, forecast.measured_counts.get("electron", 0)), 2.0),
    "A repeating emitter/detector board should verify its exact two-tick output.")
  forecast.dispose()

  _new_board()
  var gate := _device("gate", Vector2.ZERO)
  forecast = FORECAST.new(sim, [gate])
  var state := forecast._cycle_state()
  forecast._measure_cycle()
  forecast.elapsed_ticks = 60
  forecast.shadow._active_descendants("grid_buildings")[0].gate_open = true
  _check(forecast._cycle_state() != state and not forecast._measure_cycle(),
    "Identical detector output does not prove a cycle when the gate state differs.")
  forecast.elapsed_ticks = 120
  forecast.shadow._active_descendants("grid_buildings")[0].gate_open = false
  _check(forecast._measure_cycle() and forecast.verified_cycle,
    "A repeat of the complete state should verify a cycle.")
  forecast.dispose()

func _reactions() -> void:
  var pion_names := ["pion_minus", "pion_zero", "pion_plus"]
  var baryon_names := ["delta_minus", "neutron", "proton", "delta_plus"]
  for ups in range(3):
    _new_board()
    _particle(("up" if ups >= 1 else "down") + "_r", Vector2.LEFT)
    _particle(("up" if ups >= 2 else "down") + "_g", Vector2.RIGHT, Vector2.LEFT)
    sim.step_simulation()
    var products := sim._particles()
    _check(products.size() == 1 and products[0].level_particle_name() == pion_names[ups] and products[0].charge == ups - 1, "Two colours should form the requested pion with the requested charge.")
    var same_colour := _particle("up_r", Vector2.UP, Vector2.DOWN)
    sim.step_simulation()
    _check(same_colour.is_queued_for_deletion() and not products[0].is_queued_for_deletion(), "A pion should destroy a lighter quark of an already-used colour.")
    _particle("down_b", Vector2.DOWN, Vector2.UP)
    sim.step_simulation()
    products = sim._particles()
    _check(products.size() == 1 and products[0].level_particle_name() == baryon_names[ups], "A third colour should complete the baryon.")
  for ups in range(4):
    _new_board()
    _particle(("up" if ups >= 1 else "down") + "_r", Vector2.LEFT)
    _particle(("up" if ups >= 2 else "down") + "_g", Vector2.RIGHT, Vector2.LEFT)
    _particle(("up" if ups >= 3 else "down") + "_b", Vector2.UP, Vector2.DOWN)
    sim.step_simulation()
    var products := sim._particles()
    _check(products.size() == 1 and products[0].level_particle_name() == baryon_names[ups], "Simultaneous three-colour collisions should directly form " + baryon_names[ups])

func _chronological_contacts() -> void:
  # Two particles hit an initially open gate within the same substep.
  # The one physically closer must pass, even though it was created last.
  for reverse in [false, true]:
    _new_board()
    var gate := _device("gate", Vector2.ZERO, {"starts_open": true})
    if reverse: _particle("gluon", Vector2(20, 20), Vector2.ZERO, 0.0)
    var near: Particle
    var far: Particle
    if reverse:
      near = _particle("electron", Vector2(-0.65, 0))
      far = _particle("electron", Vector2(-0.68, 0))
    else:
      far = _particle("electron", Vector2(-0.68, 0))
      near = _particle("electron", Vector2(-0.65, 0))
    for item in [[near, -0.65], [far, -0.68]]:
      var particle: Particle = item[0]
      particle.free_flight = true
      particle.global_position = Vector2(item[1] * CELL, 0)
      particle.flight_cell = Vector2.LEFT * CELL
    sim.step_simulation(0.3)
    _check(not near.is_queued_for_deletion() and far.is_queued_for_deletion() and gate.gate_open,
      "Gate contacts must use arrival time rather than particle creation order.")

  _new_board()
  var gate := _device("gate", Vector2.ZERO, {"starts_open": false})
  var electron := _particle("electron", Vector2.LEFT)
  electron.free_flight = true
  electron.global_position = Vector2(-0.75, 0) * CELL
  electron.flight_cell = Vector2.LEFT * CELL
  var proton := _particle("proton", Vector2.LEFT, Vector2.ZERO, 0.0)
  proton.free_flight = true
  proton.global_position = Vector2(-0.6, 0) * CELL
  proton.flight_cell = Vector2.LEFT * CELL
  sim.step_simulation(0.15)
  _check(electron.is_queued_for_deletion() and not gate.gate_open,
    "A particle destroyed before reaching a gate must not toggle it speculatively.")

  # A neutrino converts a stationary electron, which immediately reacts
  # with an approaching electron before this very same substep finishes.
  _new_board()
  var target := _particle("electron", Vector2.ZERO, Vector2.ZERO, 0.0)
  var neutrino := _particle("alpha_neutrino", Vector2.LEFT)
  var incoming := _particle("electron", Vector2.RIGHT, Vector2.LEFT)
  neutrino.free_flight = true
  neutrino.flight_cell = Vector2.ZERO
  neutrino.global_position = Vector2.LEFT * (target.world_collision_radius() + neutrino.world_collision_radius() + CELL * 0.01)
  incoming.free_flight = true
  incoming.flight_cell = Vector2.ZERO
  incoming.global_position = Vector2.RIGHT * (target.world_collision_radius() + incoming.world_collision_radius() + CELL * 0.025)
  sim.step_simulation(SimulationGrid.TICK)
  var products := sim._particles()
  _check(products.size() == 2 and products.all(func(p: Particle) -> bool: return p.flavour == Particle.Flavour.PHOTON),
    "Reaction products must participate in subsequent contacts within the same substep.")
  if products.size() == 2:
    _check(products[0].motion_position().distance_to(products[1].motion_position()) > 0.0,
      "Products must travel for the remaining part of the substep.")

func _spatial_broad_phase() -> void:
  _new_board()
  var particles: Array[Particle] = []
  var paths := {}
  var rng := RandomNumberGenerator.new()
  rng.seed = 1947
  for i in range(120):
    var particle := _particle("electron" if i % 2 == 0 else "positron", Vector2(i * 4, 0))
    particles.append(particle)
    var start := Vector2(rng.randf_range(-15.0, 15.0), rng.randf_range(-15.0, 15.0)) * CELL
    var finish := start + Vector2(rng.randf_range(-2.0, 2.0), rng.randf_range(-2.0, 2.0)) * CELL
    paths[particle] = [{"from": start, "to": finish, "motion": finish - start, "start": 0.0, "end": 1.0, "velocity": (finish - start) / CELL}]
  var candidates := sim._candidate_pairs(particles, paths)
  var pairs := {}
  for pair in candidates: pairs[pair] = true
  _check(pairs.size() == candidates.size(), "Spatial hashing must deduplicate pairs.")
  var contacts := 0
  var eligible := 0
  for i in range(particles.size()):
    for j in range(i + 1, particles.size()):
      if sim._passes_through(particles[i], particles[j]): continue
      eligible += 1
      if not sim._first_contact(particles[i], particles[j], paths[particles[i]], paths[particles[j]]).is_empty():
        contacts += 1
        _check(pairs.has(Vector2i(i, j)), "Spatial hashing must retain every brute-force collision.")
  _check(contacts > 0 and candidates.size() < particles.size() * (particles.size() - 1) / 8,
    "Sparse swept paths should require far fewer candidate checks than all pairs.")
  print("Spatial hash: %d candidate pairs vs %d eligible brute-force pairs; %d actual contacts" % [candidates.size(), eligible, contacts])

func _ordinary_fusion_speed() -> void:
  _new_board()
  var a := _particle("up_r", Vector2.ZERO)
  var b := _particle("down_g", Vector2.ZERO)
  var participants: Array[Particle] = [a, b]
  sim._bind_quarks(participants, Vector2.ZERO, Vector2.RIGHT * 0.2)
  var pion := sim._particles()[0]
  _check(pion.direction == Vector2.RIGHT and is_equal_approx(pion.speed, 1.0),
    "Nonzero fusion momentum should determine direction, not reduce the product's standard speed.")

  # Photon colour cycling must preserve each quark's velocity and lifetime.
  for family in ["up", "down", "top", "bottom"]:
    for i in range(3):
      _new_board()
      var colours := ["_r", "_g", "_b"]
      var quark := _particle(family + colours[i], Vector2.ZERO, Vector2.UP, 0.8)
      var photon := _particle("photon", Vector2.ZERO)
      var lifetime := quark.decay_remaining
      var contact := {"a": photon, "b": quark, "at": Vector2.ZERO, "at_a": Vector2.ZERO, "at_b": Vector2.ZERO,
        "time": 0.0, "velocity_a": Vector2.RIGHT * 1.5, "velocity_b": Vector2.UP * 0.8}
      sim._resolve_particle_contacts([], {}, {}, [contact], true)
      var products := sim._particles()
      _check(products.size() == 1 and products[0].level_particle_name() == family + colours[(i + 1) % 3]
        and products[0].direction == Vector2.UP and is_equal_approx(products[0].speed, 0.8)
        and products[0].decay_remaining == lifetime, "Photon must cycle only the quark colour.")

func _mass_and_split() -> void:
  _new_board()
  var a := _particle("up_r", Vector2.LEFT)
  var b := _particle("down_r", Vector2.RIGHT, Vector2.LEFT)
  sim.step_simulation(2.0)
  _check(sim._particles().size() == 2 and _at(a, Vector2.RIGHT) and _at(b, Vector2.LEFT), "Same-colour quarks should pass through one another.")

  _new_board()
  a = _particle("photon", Vector2.LEFT)
  b = _particle("photon", Vector2.RIGHT, Vector2.LEFT)
  sim.step_simulation()
  _check(sim._particles().size() == 2 and _at(a, Vector2.RIGHT * 0.5) and _at(b, Vector2.LEFT * 0.5), "Photons should pass through one another.")
  _new_board()
  a = _particle("muon", Vector2.LEFT)
  b = _particle("muon", Vector2.RIGHT, Vector2.LEFT)
  sim.step_simulation(2.0)
  _check(sim._particles().size() == 2 and a.direction == Vector2.LEFT and b.direction == Vector2.RIGHT, "Equal masses with no written interaction should bounce.")
  _new_board()
  a = _particle("beta_neutrino", Vector2.LEFT)
  b = _particle("beta_neutrino", Vector2.RIGHT, Vector2.LEFT)
  sim.step_simulation()
  _check(sim._particles().size() == 2 and _at(a, Vector2.RIGHT * 0.5) and _at(b, Vector2.LEFT * 0.5), "Identical beta neutrinos should pass straight through.")
  _new_board()
  a = _particle("proton", Vector2.RIGHT, Vector2.LEFT)
  b = _particle("electron", Vector2.LEFT)
  sim.step_simulation(2.0)
  _check(b.is_queued_for_deletion() and a.direction == Vector2.LEFT and is_equal_approx(a.speed, 0.5) and _at(a, Vector2.ZERO), "The heavier survivor must retain its direction, speed and uninterrupted motion.")
  for name in ["electron", "positron"]:
    _new_board()
    a = _particle(name, Vector2.LEFT)
    b = _particle(name, Vector2.RIGHT, Vector2.LEFT)
    sim.step_simulation(2.0)
    _check(_at(a, Vector2.RIGHT) and _at(b, Vector2.LEFT), "Like leptons should pass straight through each other.")

  _new_board()
  _particle("down_g", Vector2.LEFT)
  _particle("up_b", Vector2.RIGHT, Vector2.LEFT)
  sim.step_simulation()
  var photon := _particle("photon", Vector2.UP, Vector2.DOWN)
  sim.step_simulation(2)
  var names: Array[String] = []
  for particle in sim._particles(): names.append(particle.level_particle_name())
  names.sort()
  _check(photon.is_queued_for_deletion() and names == ["down_g", "up_b"], "A photon should be consumed while restoring the original quark flavours and colours.")
  _check(_momentum(sim._particles()).is_equal_approx(Vector2.DOWN * 1.5), "The split quarks should carry the photon's momentum into the stationary pion.")

  _new_board()
  var holder = _device("holder", Vector2.ZERO)
  var pion := _particle("pion_zero", Vector2.LEFT)
  sim.step_simulation()
  _check(pion.held_by == holder, "The holder should catch a pion.")
  _particle("up_b", Vector2.RIGHT, Vector2.LEFT)
  sim.step_simulation()
  var proton := sim._particles()[0]
  _check(proton.level_particle_name() == "proton" and proton.held_by == null and proton.direction == Vector2.LEFT and is_equal_approx(proton.speed, 0.5), "A proton made in a holder should leave in the incoming direction at its mass-based speed.")

func _elastic_bounce() -> void:
  _new_board()
  var a := _particle("muon", Vector2.LEFT)
  var b := _particle("muon", Vector2.ZERO, Vector2.ZERO, 0.0)
  var radius := (a.world_collision_radius() + b.world_collision_radius()) / CELL
  var offset := radius * 0.5
  a.free_flight = true
  a.flight_cell = a.global_position
  a.global_position.y = offset * CELL
  var impact := Vector2(-sqrt(radius * radius - offset * offset), offset)
  var normal := impact.normalized()
  var velocity_b := normal * Vector2.RIGHT.dot(normal)
  var velocity_a := Vector2.RIGHT - velocity_b
  var remaining := -impact.x
  sim.step_simulation()
  _check((a.direction * a.speed - velocity_a).length() < 0.001 and (b.direction * b.speed - velocity_b).length() < 0.001, "A glancing bounce should exchange the normal velocities while retaining the tangential velocities.")
  _check(a.motion_position().distance_to((impact + velocity_a * remaining) * CELL) < 0.01 and b.motion_position().distance_to(velocity_b * remaining * CELL) < 0.01, "Bouncing particles should continue from their contact positions during the rest of the tick.")

func _muons_and_mass_speeds() -> void:
  var expected := {"photon": [0.0, 1.5], "alpha_neutrino": [0.0, 1.5], "beta_neutrino": [0.0, 1.5], "delta_neutrino": [0.0, 1.5], "electron": [1.0, 1.0],
    "positron": [1.0, 1.0], "muon": [2.0, 1.0], "anti_muon": [2.0, 1.0],
    "up_r": [2.0, 1.0], "pion_zero": [3.0, 1.0], "proton": [4.0, 0.5],
    "gluon": [0.0, 1.5], "z_boson": [5.0, 0.5], "w_plus": [5.0, 0.5], "w_minus": [5.0, 0.5],
    "tau": [3.0, 1.0], "anti_tau": [3.0, 1.0], "top_r": [3.0, 1.0], "top_g": [3.0, 1.0], "top_b": [3.0, 1.0],
    "bottom_r": [3.0, 1.0], "bottom_g": [3.0, 1.0], "bottom_b": [3.0, 1.0], "higgs": [5.0, 0.5]}
  _new_board()
  for name in expected:
    var particle := _particle(name, Vector2(20, 20))
    _check(particle.mass == expected[name][0] and particle.speed == expected[name][1], name + " should use its mass-based speed.")
    particle.queue_free()
  var reactions := [
    ["muon", "anti_muon", ["photon", "photon", "photon", "photon"]],
    ["muon", "positron", ["electron", "photon", "photon"]],
    ["anti_muon", "electron", ["photon", "photon", "positron"]],
    ["muon", "electron", ["electron", "electron", "alpha_neutrino", "alpha_neutrino"]],
    ["anti_muon", "positron", ["alpha_neutrino", "alpha_neutrino", "positron", "positron"]],
    ["tau", "positron", ["muon", "photon", "photon"]],
    ["anti_tau", "electron", ["anti_muon", "photon", "photon"]],
    ["tau", "anti_muon", ["electron", "photon", "photon", "photon", "photon"]],
    ["tau", "anti_tau", ["photon", "photon", "photon", "photon", "photon", "photon"]],
    ["tau", "electron", ["electron", "muon", "alpha_neutrino", "alpha_neutrino"]],
    ["tau", "muon", ["muon", "muon", "alpha_neutrino", "alpha_neutrino"]],
    ["anti_tau", "anti_muon", ["anti_muon", "anti_muon", "alpha_neutrino", "alpha_neutrino"]],
  ]
  for reaction in reactions:
    _new_board()
    _particle(reaction[0], Vector2.LEFT)
    _particle(reaction[1], Vector2.RIGHT, Vector2.LEFT)
    sim.step_simulation()
    var names: Array[String] = []
    for particle in sim._particles():
      names.append(particle.level_particle_name())
      _check(is_equal_approx(particle.speed, particle.standard_speed()), "Ordinary muon reaction products should move at their standard mass-based speeds.")
    names.sort()
    var expected_names: Array = reaction[2].duplicate()
    expected_names.sort()
    _check(names == expected_names, "Incorrect products for %s + %s: %s" % [reaction[0], reaction[1], names])
    sim.step_simulation(0.1)
    _check(sim._particles().size() == reaction[2].size(), "Reaction products should separate without immediately colliding.")

func _neutrino_reactions() -> void:
  var conversions := {
    "alpha_neutrino": {"electron": ["positron"], "positron": ["electron"], "up_g": ["down_g"], "down_b": ["up_b"],
      "muon": ["anti_muon"], "anti_muon": ["muon"], "tau": ["anti_tau"], "anti_tau": ["tau"],
      "top_g": ["bottom_g"], "bottom_b": ["top_b"], "proton": ["neutron"], "neutron": ["proton"],
      "delta_plus": ["delta_minus"], "delta_minus": ["delta_plus"],
      "pion_plus": ["pion_minus"], "pion_minus": ["pion_plus"]},
    "beta_neutrino": {"electron": ["muon"], "positron": ["anti_muon"], "muon": ["tau"], "anti_muon": ["anti_tau"],
      "tau": ["electron"], "anti_tau": ["positron"], "top_r": ["up_r"], "bottom_b": ["down_b"],
      "up_r": ["top_r"], "up_g": ["top_g"], "down_b": ["bottom_b"],
      "pion_plus": ["top_b", "top_g"], "pion_zero": ["bottom_b", "top_g"], "pion_minus": ["bottom_b", "bottom_g"],
      "proton": ["delta_plus"], "neutron": ["delta_minus"], "delta_plus": ["proton"], "delta_minus": ["neutron"]},
    "delta_neutrino": {"electron": ["alpha_neutrino"], "positron": ["beta_neutrino"],
      "muon": ["down_r"], "anti_muon": ["up_r"], "tau": ["bottom_r"], "anti_tau": ["top_r"],
      "up_g": ["anti_muon"], "down_b": ["muon"], "top_g": ["anti_tau"], "bottom_b": ["tau"],
      "pion_plus": ["anti_muon", "anti_muon"], "pion_zero": ["anti_muon", "muon"], "pion_minus": ["muon", "muon"],
      "proton": ["higgs"], "neutron": ["z_boson"], "delta_plus": ["w_plus"], "delta_minus": ["w_minus"]},
  }
  for name in conversions:
    for target in conversions[name]:
      _new_board()
      var other := _particle(target, Vector2.RIGHT, Vector2.LEFT)
      _particle(name, Vector2.LEFT)
      if other.is_pion():
        other.constituents = [Vector2i(other.constituents[0].x, Particle.ColourCharge.GREEN), Vector2i(other.constituents[1].x, Particle.ColourCharge.BLUE)]
      sim.step_simulation()
      var names: Array[String] = []
      for result in sim._particles():
        names.append(result.level_particle_name())
        if result.is_pion():
          var flipped := Particle.Flavour.DOWN if target == "pion_plus" else Particle.Flavour.UP
          _check(result.constituents == [Vector2i(flipped, Particle.ColourCharge.GREEN), Vector2i(flipped, Particle.ColourCharge.BLUE)], "Pion flips should preserve both original colours.")
      names.sort()
      _check(names == conversions[name][target], "Incorrect products for %s + %s: %s" % [name, target, names])
    _new_board()
    var neutrino := _particle(name, Vector2.LEFT)
    var photon := _particle("photon", Vector2.RIGHT, Vector2.LEFT)
    sim.step_simulation()
    _check(sim._particles().size() == 2 and _at(neutrino, Vector2.RIGHT * 0.5) and _at(photon, Vector2.LEFT * 0.5), "%s and photons should pass through one another." % name)
    var bounce_targets := ["pion_zero"] if name == "alpha_neutrino" else []
    for target in bounce_targets:
      _new_board()
      neutrino = _particle(name, Vector2.LEFT)
      var pion := _particle(target, Vector2.RIGHT, Vector2.LEFT)
      sim.step_simulation()
      _check(sim._particles().size() == 2 and neutrino.direction == Vector2.LEFT and pion.direction == Vector2.LEFT
        and is_equal_approx(neutrino.speed, 1.5) and is_equal_approx(pion.speed, 1.0) and _at(pion, Vector2.ZERO),
        "%s should reflect from %s without changing the pion." % [name, target])

func _neutrino_momentum() -> void:
  # Use direct contacts so the test isolates reaction momentum from W fields
  # and from the collision time or hitbox geometry.
  var conversions := [
    ["alpha_neutrino", "electron", "positron", 0.8],
    ["beta_neutrino", "electron", "muon", 0.8],
    ["beta_neutrino", "muon", "tau", 0.8],
    ["beta_neutrino", "tau", "electron", 0.8],
    ["alpha_neutrino", "top_r", "bottom_r", 0.8],
    ["alpha_neutrino", "up_r", "down_r", 0.8],
    ["beta_neutrino", "up_r", "top_r", 0.8],
    ["alpha_neutrino", "proton", "neutron", 0.4],
    ["alpha_neutrino", "delta_plus", "delta_minus", 0.4],
    ["alpha_neutrino", "delta_minus", "delta_plus", 0.4],
    ["beta_neutrino", "proton", "delta_plus", 0.4],
    ["beta_neutrino", "neutron", "delta_minus", 0.4],
    ["alpha_neutrino", "w_plus", "w_minus", 0.4],
    ["beta_neutrino", "w_minus", "higgs", 0.4],
    ["beta_neutrino", "w_plus", "z_boson", 0.4],
    ["alpha_neutrino", "z_boson", "higgs", 0.4],
    ["alpha_neutrino", "higgs", "z_boson", 0.4],
    ["beta_neutrino", "higgs", "w_minus", 0.4],
    ["delta_neutrino", "higgs", "proton", 0.4],
    ["delta_neutrino", "w_minus", "delta_minus", 0.4],
    ["delta_neutrino", "w_plus", "delta_plus", 0.4],
    ["delta_neutrino", "z_boson", "neutron", 0.4],
    ["beta_neutrino", "z_boson", "w_plus", 0.4],
  ]
  for spec in conversions:
    for reverse in [false, true]:
      for incoming in [Vector2.UP * 1.5, Vector2.LEFT * 1.5, Vector2.RIGHT * 1.5]:
        _new_board()
        var neutrino := _particle(spec[0], Vector2.ZERO)
        var target := _particle(spec[1], Vector2.ZERO)
        var target_speed := minf(0.8, target.limited_speed(INF))
        if target.mass >= 4.0: target_speed = 0.4
        var target_velocity := Vector2.RIGHT * target_speed
        var a := target if reverse else neutrino
        var b := neutrino if reverse else target
        var contact := {"at": Vector2.ZERO, "at_a": Vector2.ZERO, "at_b": Vector2.ZERO, "time": 0.0,
          "velocity_a": target_velocity if reverse else incoming, "velocity_b": incoming if reverse else target_velocity}
        _check(sim._combined_momentum(a, b, contact).is_equal_approx(target_velocity * target.mass),
          "Only the non-neutrino should contribute incoming momentum, regardless of contact order.")
        _check(sim._neutrino_reaction(a, b, contact, {}, {}), "Expected a neutrino conversion.")
        var products := sim._particles()
        _check(products.size() == 1 and products[0].level_particle_name() == spec[2]
          and products[0].direction.is_equal_approx(Vector2.RIGHT) and is_equal_approx(products[0].speed, spec[3]),
          "%s + %s should retain the target velocity subject to the product speed cap." % [spec[0], spec[1]])

  _new_board()
  var neutrino := _particle("alpha_neutrino", Vector2.LEFT)
  var electron := _particle("electron", Vector2.ZERO, Vector2.ZERO, 0.0)
  sim.step_simulation()
  var products := sim._particles()
  _check(products.size() == 1 and products[0].level_particle_name() == "positron"
    and products[0].speed == 0.0 and products[0].direction.is_zero_approx(),
    "A neutrino cannot impart motion to a stationary target.")

func _conversion_building_state() -> void:
  for name in ["alpha_neutrino", "beta_neutrino"]:
    _new_board()
    var glass := _device("glass", Vector2.ZERO)
    _particle("electron", Vector2.LEFT)
    sim.step_simulation(1.25)
    _particle(name, Vector2.UP, Vector2.DOWN)
    var forecast := FORECAST.new(sim, [glass])
    sim.step_simulation(1.75)
    forecast.shadow.step_simulation(1.75)
    var products := sim._particles()
    _check(products.size() == 1 and products[0].level_particle_name() == ("positron" if name == "alpha_neutrino" else "muon")
      and is_equal_approx(products[0].speed, 1.0) and _at(products[0], Vector2.RIGHT),
      "A transformation in glass must finish the original delay and resume at the original speed.")
    _check(forecast.shadow._particles().size() == 1 and _at(forecast.shadow._particles()[0], Vector2.RIGHT),
      "Forecast and live glass transformations should agree.")
    forecast.dispose()

  _new_board()
  _device("magnet", Vector2.ZERO)
  var electron := _particle("electron", Vector2.LEFT)
  sim.step_simulation(0.6)
  var at := electron.motion_position()
  var heading := electron.direction
  var exit := electron.magnetic_exit
  var state := sim._motion_state(electron)
  var neutrino := _particle("alpha_neutrino", Vector2.DOWN)
  var contact := {"at": at, "at_a": at, "at_b": at, "time": 0.0,
    "velocity_a": Vector2.UP * 1.5, "velocity_b": electron.travel_vector().normalized(),
    "leg_b": {"from": at, "start": 0.0, "state": state}}
  _check(sim._neutrino_reaction(neutrino, electron, contact, {}, {}), "Expected a conversion inside a magnetic turn.")
  var product := sim._particles()[0]
  _check(product.motion_position().is_equal_approx(at) and product.direction == heading and product.magnetic_exit == exit
    and is_equal_approx(product.speed, 1.0), "A conversion must preserve a magnetic turn already in progress without teleporting.")
  sim.step_simulation(1.0)
  _check(product.direction == exit and product.magnetic_exit.is_zero_approx(), "The converted particle should complete the turn once.")

func _pair_products() -> void:
  for name in ["alpha_neutrino", "beta_neutrino", "delta_neutrino"]:
    _new_board()
    var first := _particle(name, Vector2.LEFT)
    var second := _particle(name, Vector2.RIGHT, Vector2.LEFT)
    sim.step_simulation()
    _check(sim._particles().size() == 2 and _at(first, Vector2.RIGHT * 0.5) and _at(second, Vector2.LEFT * 0.5),
      "Same-type neutrinos must pass through without transmutation.")
  for reaction in [["electron", "positron", "photon"], ["alpha_neutrino", "beta_neutrino", "photon"],
      ["alpha_neutrino", "delta_neutrino", "photon"], ["beta_neutrino", "delta_neutrino", "photon"]]:
    for head_on in [false, true]:
      _new_board()
      var first := _particle(reaction[0], Vector2.LEFT)
      var second := _particle(reaction[1], Vector2.RIGHT if head_on else Vector2.UP, Vector2.LEFT if head_on else Vector2.DOWN)
      var incoming := _momentum([first, second])
      var relative := first.direction.normalized() * first.speed - second.direction.normalized() * second.speed
      sim.step_simulation()
      var products := sim._particles()
      _check(products.size() == 2 and products.all(func(p: Particle) -> bool: return p.level_particle_name() == reaction[2] and p.speed > 0.0), "The reaction should make two moving %s particles." % reaction[2])
      if products.size() == 2:
        var forward := relative.normalized() if incoming.is_zero_approx() else incoming.normalized()
        _check(products[0].direction.normalized().is_equal_approx(-products[1].direction.normalized())
          and absf(products[0].direction.normalized().dot(forward)) < 0.001
          and products.all(func(p: Particle) -> bool: return is_equal_approx(p.speed, 1.5)),
          "Pair products must travel in opposite perpendicular directions at 1.5 tiles per tick.")
      if products.size() == 2 and head_on:
        _check(products[0].direction == -products[1].direction and is_zero_approx(products[0].direction.x), "Head-on reactions should fire perpendicular to the collision axis.")

  _new_board()
  var a := _particle("alpha_neutrino", Vector2.ZERO)
  var b := _particle("delta_neutrino", Vector2.ZERO, Vector2.ONE)
  var diagonal := Vector2.ONE.normalized()
  var contact := {"at": Vector2.ZERO, "velocity_a": Vector2.RIGHT * 0.75, "velocity_b": diagonal * 0.25}
  _check(sim._combined_momentum(a, b, contact).is_zero_approx(), "Two neutrinos have zero combined reaction momentum.")
  sim._pair_reaction(a, b, contact, Particle.Flavour.PHOTON)
  var products := sim._particles()
  var relative := Vector2.RIGHT * 0.75 - diagonal * 0.25
  _check(products.size() == 2 and absf(products[0].direction.normalized().dot(relative.normalized())) < 0.001
    and products[0].direction.normalized().is_equal_approx(-products[1].direction.normalized()),
    "Off-grid neutrino pair products should be perpendicular to the relative collision axis when momentum is zero.")
  var heading := products[0].direction
  var holder_cell := Vector2.UP
  var holder = _device("holder", holder_cell)
  var forecast := FORECAST.new(sim, [holder])
  sim.step_simulation(0.2)
  forecast.shadow.step_simulation(0.2)
  _check(_at(products[0], heading * 0.3) and _at(products[1], products[1].direction * 0.3), "Off-grid products should retain their angle and speed.")
  _check(_at(forecast.shadow._particles()[0], heading * 0.3), "Forecasts should preserve off-grid trajectories.")
  sim.step_simulation(0.3)
  _check(products[0].held_by == holder and _at(products[0], holder_cell), "Holders should catch a particle crossing on an off-grid trajectory.")
  forecast.dispose()

  _new_board()
  a = _particle("electron", Vector2.ZERO)
  b = _particle("positron", Vector2.ZERO)
  contact.velocity_a = Vector2.RIGHT * 6.0
  contact.velocity_b = Vector2.LEFT
  sim._pair_reaction(a, b, contact, Particle.Flavour.PHOTON)
  products = sim._particles()
  _check(products.size() == 2 and is_zero_approx(products[0].direction.x) and products[0].direction == -products[1].direction
    and products.all(func(p: Particle) -> bool: return is_equal_approx(p.speed, 1.5)),
    "Even a high-momentum collision should produce opposite perpendicular photons at light speed.")

func _reflectors_and_neutrino_holders() -> void:
  for name in ["alpha_neutrino", "beta_neutrino", "delta_neutrino"]:
    _new_board()
    var particle := _particle(name, Vector2.LEFT * 2.0)
    var gate = _device("gate", Vector2.LEFT)
    _device("reflector", Vector2.ZERO)
    var pusher = _device("pusher", Vector2.RIGHT)
    var holder = _device("holder", Vector2.RIGHT * 2.0)
    sim.step_simulation(3.0)
    _check(particle.held_by == holder and _at(particle, Vector2.RIGHT * 2.0) and not gate.gate_open and pusher.push_up, "%s should bypass other buildings and stop in the holder." % name)
    _particle("photon", Vector2.RIGHT * 3.0, Vector2.LEFT)
    sim.step_simulation(0.6)
    _check(holder.held_particle == particle, "Passing photons should leave the holder occupied.")
    _particle("electron", Vector2.RIGHT * 3.0, Vector2.LEFT)
    sim.step_simulation()
    var products := sim._particles().filter(func(p: Particle) -> bool: return p.flavour != Particle.Flavour.PHOTON)
    var result := "muon" if name == "beta_neutrino" else ("alpha_neutrino" if name == "delta_neutrino" else "positron")
    _check(holder.held_particle == null and products.size() == 1 and products[0].level_particle_name() == result and products[0].direction == Vector2.LEFT, "A reaction should release the holder and its product.")
  for name in ["photon", "pion_zero", "neutron", "electron", "pion_plus", "proton"]:
    for side in [Vector2.UP, Vector2.DOWN, Vector2.RIGHT]:
      _new_board()
      _device("reflector", Vector2.ZERO)
      var particle := _particle(name, side * 2.0, -side)
      sim.step_simulation(4.5)
      if particle.charge == 0 and side == Vector2.UP:
        _check(not particle.is_queued_for_deletion() and particle.direction == side, "Reflectors should bounce neutral %s from %s." % [name, side])
      else:
        _check(particle.is_queued_for_deletion(), "Reflectors should destroy %s approaching from %s." % [name, side])
  # The shiny side reflects all non-neutrino neutral particles, even large
  # and slow ones. Neutrinos remain exempt from reflector interactions.
  for orientation in range(8):
    var front: Vector2 = SimulationGrid.VECTORS[(orientation + 6) % 8]
    for name in ["neutron", "pion_zero", "photon", "z_boson", "gluon"]:
      _new_board()
      _device("reflector", Vector2.ZERO, {"orientation": orientation})
      var neutral := _particle(name, front * 2.0, -front)
      sim.step_simulation(7.0)
      _check(not neutral.is_queued_for_deletion() and neutral.direction.normalized().is_equal_approx(front.normalized()),
        "%s should reflect from the shiny side at rotation %s." % [name, orientation])
  # A centred beam entering a diagonal mirror must exit on a centred lane.
  for name in ["neutron", "pion_zero", "photon", "z_boson", "gluon"]:
    _new_board()
    _device("reflector", Vector2.ZERO, {"orientation": 1})
    var neutral := _particle(name, Vector2.UP * 2.0, Vector2.DOWN)
    sim.step_simulation(3.0 / neutral.speed)
    _check(not neutral.is_queued_for_deletion() and neutral.direction.is_equal_approx(Vector2.RIGHT)
      and neutral.motion_position().distance_to(Vector2.RIGHT * CELL) < 0.01,
      "%s should turn 90 degrees through the mirror centre, staying on the lane." % name)
  for name in ["alpha_neutrino", "beta_neutrino", "delta_neutrino"]:
    _new_board()
    _device("reflector", Vector2.ZERO, {"orientation": 1})
    var neutrino := _particle(name, Vector2.UP * 2.0, Vector2.DOWN)
    sim.step_simulation(3.0 / neutrino.speed)
    _check(not neutrino.is_queued_for_deletion() and neutrino.direction == Vector2.DOWN
      and neutrino.motion_position().distance_to(Vector2.DOWN * CELL) < 0.01,
      "%s should pass through the shiny side too." % name)
  # Issue #2: the adjacent diagonal lane must miss a south-facing mirror.
  _new_board()
  _device("reflector", Vector2.ZERO, {"orientation": 4})
  var grazing_pion := _particle("pion_zero", Vector2(2, 3), Vector2(-1, -1))
  sim.step_simulation(5.0)
  _check(not grazing_pion.is_queued_for_deletion() and grazing_pion.direction == Vector2(-1, -1),
    "A neutral pion on an adjacent diagonal lane must miss the reflector.")
  # A rounded corner must not absorb a neutral ray aimed inside the strip.
  _new_board()
  var reflector := _device("reflector", Vector2.ZERO) as ParticleReflector
  var neutron := _particle("neutron", Vector2.UP * 2.0)
  var start := Vector2(60.0, -40.0)
  var motion := Vector2(-12.0, 40.0)
  _check(reflector.sweep_for(neutron, start, motion * 0.5).is_empty(), "A neutron aimed at the shiny strip should reach it without being absorbed early.")
  var hit := reflector.sweep_for(neutron, start + motion * 0.5, motion * 0.5)
  _check(hit.get("reflective", false) and is_equal_approx(hit.get("fraction", -1.0), 1.0), "The shiny strip should reflect the neutron at the centre line.")
  for name in ["pion_zero", "electron"]:
    _new_board()
    _device("pusher", Vector2.ZERO)
    _device("reflector", Vector2.UP, {"orientation": 4})
    var particle := _particle(name, Vector2.LEFT)
    sim.step_simulation()
    if name == "pion_zero":
      _check(sim._particles().size() == 1 and particle.direction == Vector2.DOWN,
        "A neutral particle pushed into a reflector should reflect on impact.")
    else:
      _check(particle.is_queued_for_deletion(), "A charged particle pushed into a reflector must be absorbed.")

func _glancing_reflector_hits() -> void:
  # A ray whose centre misses the strip can still hit its shiny front.
  # Test the actual sweep and the full simulation at every orientation.
  for orientation in range(8):
    var angle := orientation * PI / 4.0
    var front := Vector2.UP.rotated(angle)
    var start := Vector2(-60.0, -70.0).rotated(angle)
    var motion := Vector2(130.0, 70.0).rotated(angle)
    for name in ["pion_zero", "neutron", "photon"]:
      _new_board()
      var mirror := _device("reflector", Vector2.ZERO, {"orientation": orientation}) as ParticleReflector
      var particle := _particle(name, Vector2.UP * 2.0)
      sim._redirect_particle(particle, start, motion)
      var hit := mirror.sweep_for(particle, start, motion)
      _check(hit.get("reflective", false) and hit.get("normal", Vector2.ZERO).is_equal_approx(front),
        "%s should reflect a glancing shiny-face hit at orientation %s." % [name, orientation])
      var radius := particle.world_collision_radius()
      var corner_start := Vector2(ParticleReflector.HALF_WIDTH + radius * 0.5,
        -ParticleReflector.HALF_HEIGHT - radius - 20.0).rotated(angle)
      var corner_motion := Vector2(0.0, radius + 40.0).rotated(angle)
      var corner_hit := mirror.sweep_for(particle, corner_start, corner_motion)
      _check(corner_hit.get("reflective", false) and corner_hit.get("normal", Vector2.ZERO).is_equal_approx(front),
        "%s should also reflect from the rounded shiny-side edge." % name)
      var side := Vector2.RIGHT.rotated(angle)
      var side_hit := mirror.sweep_for(particle, side * (ParticleReflector.HALF_WIDTH + radius + 20.0), -side * (radius + 40.0))
      var rear_hit := mirror.sweep_for(particle, -front * (ParticleReflector.HALF_HEIGHT + radius + 20.0), front * (radius + 40.0))
      _check(not side_hit.is_empty() and not side_hit.get("reflective", false)
        and not rear_hit.is_empty() and not rear_hit.get("reflective", false),
        "%s must still be absorbed at the non-shiny side and rear." % name)
      var pace := particle.speed
      sim.step_simulation(motion.length() / (CELL * pace))
      var expected := motion.normalized().bounce(front)
      _check(not particle.is_queued_for_deletion() and particle.direction.distance_to(expected) < 0.001
        and is_equal_approx(particle.speed, pace),
        "%s should survive and leave at the reflected angle at orientation %s." % [name, orientation])

func _muon_reaction_directions() -> void:
  _new_board()
  var a := _particle("muon", Vector2.LEFT)
  var b := _particle("positron", Vector2.RIGHT, Vector2.LEFT)
  var contact := {"at": Vector2.ZERO, "at_a": Vector2.LEFT, "at_b": Vector2.RIGHT,
    "velocity_a": Vector2.RIGHT, "velocity_b": Vector2.LEFT}
  sim._muon_reaction(a, b, contact)
  var first: Array[Vector2] = []
  for product in sim._particles(): first.append(product.direction)
  _new_board()
  a = _particle("muon", Vector2.LEFT)
  b = _particle("positron", Vector2.RIGHT, Vector2.LEFT)
  contact.velocity_a = Vector2.RIGHT + Vector2.DOWN
  contact.velocity_b = Vector2.LEFT + Vector2.DOWN
  sim._muon_reaction(a, b, contact)
  var second: Array[Vector2] = []
  for product in sim._particles(): second.append(product.direction)
  _check(first != second, "Product headings should change when incoming momentum changes even with the same relative velocity.")

  _new_board()
  a = _particle("muon", Vector2.ZERO)
  b = _particle("anti_muon", Vector2.ZERO)
  contact.velocity_a = Vector2.LEFT * 0.5
  contact.velocity_b = Vector2.LEFT * 2.5
  sim._muon_reaction(a, b, contact)
  var photons := sim._particles()
  _check(photons.size() == 4 and photons.all(func(p: Particle) -> bool: return is_equal_approx(p.speed, 1.5) and not p.direction.is_zero_approx()),
    "The photon burst must emit four moving photons at fixed light speed.")

func _z_boson_bounces() -> void:
  for kind in ["wall", "edge_wall", "gate", "filter", "detector", "emitter"]:
    _new_board()
    var device := _device(kind, Vector2.ZERO)
    if kind == "emitter": device.stop_sequence()
    if kind == "detector": device.accepted.assign(["photon"])
    var z := _particle("z_boson", Vector2.LEFT * 2.0)
    sim.step_simulation(4.5)
    _check(sim._particles() == [z] and z.direction == Vector2.LEFT, "A Z boson should bounce off a blocking " + kind + ".")
  for side in [Vector2.UP, Vector2.DOWN, Vector2.RIGHT, Vector2.LEFT]:
    _new_board()
    _device("reflector", Vector2.ZERO, {"orientation": 2})
    var z := _particle("z_boson", side * 2.0, -side)
    sim.step_simulation(4.5)
    var reflected: bool = not z.is_queued_for_deletion() and z.direction == side
    _check(reflected, "A Z boson should reflect from every blocking side of a rotated mirror.")
  _new_board()
  _device("reflector", Vector2.ZERO, {"orientation": 1})
  var angled_z := _particle("z_boson", Vector2.DOWN * 2.0, Vector2.UP)
  sim.step_simulation(6.0)
  _check(not angled_z.is_queued_for_deletion() and angled_z.direction == Vector2.LEFT
    and angled_z.motion_position().distance_to(Vector2.LEFT * CELL) < 0.05,
    "A diagonal mirror should send a Z boson back along a centred lane from its rear face.")
  for kind in ["wall", "edge_wall"]:
    _new_board()
    var emitter := _device("emitter", Vector2.ZERO, {"start_on_ready": false}) as ParticleEmitter
    var cell := Vector2.RIGHT if kind == "wall" else Vector2.ZERO
    _device(kind, cell)
    var reflections := [0]
    sim.particle_event.connect(func(event: String, _at: Vector2) -> void:
      if event == "reflection": reflections[0] += 1)
    var z := emitter.emit_particle(Particle.Flavour.Z_BOSON, false, Vector2.RIGHT)
    sim.step_simulation(4.0)
    _check(reflections[0] == 1 and z.is_queued_for_deletion(),
      "A Z boson reflected into its source emitter by an adjacent " + kind + " must be absorbed rather than tunnel through.")
  _new_board()
  var detector := _device("detector", Vector2.ZERO)
  detector.accepted.assign(["z_boson"])
  detector.set_meta("detector_id", "z_target")
  var detected: Array[String] = []
  sim.particle_detected.connect(func(name: String, id: String) -> void: detected.append(name + "@" + id))
  var accepted_z := _particle("z_boson", Vector2.LEFT * 2.0)
  var forecast := FORECAST.new(sim, [detector])
  sim.step_simulation(4.5)
  forecast.shadow.step_simulation(4.5)
  _check(accepted_z.is_queued_for_deletion() and detected == ["z_boson@z_target"],
    "An accepting detector should absorb and count a Z boson exactly once.")
  _check(forecast.counts.get("z_boson@z_target", 0) == 1,
    "An accepting detector should count Z bosons in the forecast as well.")
  forecast.dispose()
  _new_board()
  var gate := _device("gate", Vector2.ZERO, {"starts_open": true})
  var z := _particle("z_boson", Vector2.LEFT * 2.0)
  sim.step_simulation(6.0)
  _check(_at(z, Vector2.RIGHT) and not gate.gate_open, "A Z boson should pass through an open gate.")

  for name in ["electron", "proton", "photon", "z_boson"]:
    _new_board()
    z = _particle("z_boson", Vector2.RIGHT, Vector2.LEFT)
    var incoming := _particle(name, Vector2.LEFT)
    var incoming_speed := incoming.speed
    sim.step_simulation(2.0)
    _check(sim._particles().size() == 2 and z.direction == Vector2.RIGHT and incoming.direction == Vector2.LEFT
      and is_equal_approx(z.speed, 0.5) and is_equal_approx(incoming.speed, incoming_speed),
      "A Z boson and %s should both reflect and keep their speeds." % name)

  # Neutrinos convert Z bosons rather than triggering the normal reflection.
  for spec in [["alpha_neutrino", "higgs"], ["beta_neutrino", "w_plus"], ["delta_neutrino", "neutron"]]:
    _new_board()
    z = _particle("z_boson", Vector2.ZERO, Vector2.ZERO, 0.0)
    var neutrino := _particle(spec[0], Vector2.LEFT)
    sim.step_simulation(1.0)
    var products := sim._particles()
    _check(z.is_queued_for_deletion() and neutrino.is_queued_for_deletion() and products.size() == 1
      and products[0].level_particle_name() == spec[1], "Neutrino conversions must take priority over Z reflection.")
  # A faster particle hitting a Z boson from behind must reflect without
  # reversing the Z. Repeat on the same Z to cover successive contacts.
  for heading in [Vector2.RIGHT, Vector2.LEFT]:
    for name in ["photon", "electron"]:
      _new_board()
      z = _particle("z_boson", Vector2.ZERO, heading)
      var z_speed := z.speed
      var reflections := [0]
      sim.particle_event.connect(func(event: String, _at: Vector2) -> void:
        if event == "reflection": reflections[0] += 1)
      for hit_index in range(2):
        var before := z.motion_position()
        var incoming := _particle(name, before / CELL - heading * 2.0, heading)
        var incoming_speed := incoming.speed
        sim.step_simulation(5.0)
        _check(reflections[0] == hit_index + 1 and z.direction == heading and incoming.direction == -heading
          and is_equal_approx(z.speed, z_speed) and is_equal_approx(incoming.speed, incoming_speed)
          and (z.motion_position() - before).dot(heading) > 2.0 * CELL,
          "Rear hit %d by %s should reflect only the incoming particle." % [hit_index + 1, name])
        incoming.queue_free()

  _new_board()
  var holder := _device("holder", Vector2.ZERO)
  z = _particle("z_boson", Vector2.LEFT)
  sim.step_simulation(2.0)
  _check(z.held_by == holder and _at(z, Vector2.ZERO), "A holder should catch a Z boson.")
  var incoming := _particle("electron", Vector2.RIGHT, Vector2.LEFT)
  sim.step_simulation(2.0)
  _check(z.held_by == null and holder.held_particle == null and z.direction == Vector2.LEFT and incoming.direction == Vector2.RIGHT,
    "A held Z boson should reflect an incoming particle and leave the holder.")

func _adjacent_magnet_boundary() -> void:
  for name in ["w_plus", "w_minus"]:
    _new_board()
    # Opposite turns at the shared corner used to bounce a diagonal
    # free-flight particle between two magnets at zero elapsed time.
    var polarity := 1 if name == "w_plus" else -1
    var right := _device("magnet", Vector2.ONE, {"polarity": polarity})
    _device("magnet", Vector2.DOWN, {"polarity": -polarity})
    _check(right.exit_heading(Vector2.RIGHT, polarity, true) == Vector2.DOWN,
      "An axial magnetic turn should have exactly zero transverse component.")
    var boson := _particle(name, Vector2.ZERO)
    boson.free_flight = true
    boson.global_position = Vector2.ONE * CELL * 0.5
    boson.flight_cell = Vector2.ZERO
    boson.direction = Vector2.ONE
    var start := boson.motion_position()
    sim.step_simulation(0.5)
    _check(not boson.is_queued_for_deletion() and boson.motion_position().distance_to(start) > CELL * 0.1,
      name + " should escape a zero-time magnetic turn cycle and advance normally.")
    _check(is_equal_approx(boson.speed, 0.5), "Magnets should not alter W boson speed.")

func _w_boson_between_magnets() -> void:
  # Exercise both W signs, both polarities, and a pair of W bosons
  # whose fields repeatedly bend each other's magnetic paths.
  for name in ["w_plus", "w_minus"]:
    for polarity in [-1, 1]:
      for spacing in [1, 2]:
        _new_board()
        var magnets: Array[Node] = []
        magnets.append(_device("magnet", Vector2(-spacing, 0), {"polarity": polarity}))
        magnets.append(_device("magnet", Vector2(spacing, 0), {"polarity": -polarity}))
        var first := _particle(name, Vector2.ZERO, Vector2.RIGHT)
        var second := _particle(name, Vector2(0, -0.25), Vector2.LEFT)
        second.free_flight = true
        second.global_position = Vector2(0, -0.25) * CELL
        second.flight_cell = Vector2.ZERO
        var forecast := FORECAST.new(sim, magnets)
        for tick in range(120):
          sim.step_simulation(SimulationGrid.TICK)
          forecast.shadow.step_simulation(SimulationGrid.TICK)
        _check(is_instance_valid(first) and is_instance_valid(second) and sim._particles().size() == 2,
          "Opposite magnets and interacting W fields should not destroy or freeze bosons.")
        if forecast.shadow._particles().size() == 2:
          _check(first.motion_position().is_equal_approx(forecast.shadow._particles()[0].motion_position()) and
            second.motion_position().is_equal_approx(forecast.shadow._particles()[1].motion_position()),
            "Magnetic boundary handling should be deterministic in the live and forecast simulations.")
        else:
          _check(false, "The forecast should preserve both W bosons.")
        forecast.dispose()

func _w_boson_fields() -> void:
  for name in ["w_plus", "w_minus"]:
    var sign := -1.0 if name == "w_plus" else 1.0
    _new_board()
    var boson := _particle(name, Vector2.ZERO, Vector2.ZERO, 0.0)
    var photon := _particle("photon", Vector2(-1, 1))
    var outside := _particle("proton", Vector2(0, 2))
    var idle := _particle("electron", Vector2.UP, Vector2.ZERO, 0.0)
    var forecast := FORECAST.new(sim, [])
    sim.step_simulation(0.5)
    forecast.shadow.step_simulation(0.5)
    _check(sign * (photon.motion_position().y - CELL) > 0.0 and is_equal_approx(photon.speed, 1.5), name + " should bend a neutral particle's path without changing light speed.")
    _check(is_equal_approx(outside.motion_position().y, 2.0 * CELL), name + " should have no effect beyond 1.5 tiles.")
    _check(sign * (idle.motion_position().y + CELL) < 0.0, name + " should also move a particle that started at rest.")
    _check(_at(boson, Vector2.ZERO), name + " should never accelerate itself.")
    _check(forecast.shadow._particles()[1].motion_position().is_equal_approx(photon.motion_position()),
      "The forecast should apply the same W fields as the live board.")
    forecast.dispose()

    for other_name in ["electron", "z_boson", "w_plus"]:
      _new_board()
      boson = _particle(name, Vector2.ZERO, Vector2.ZERO, 0.0)
      var incoming := _particle(other_name, Vector2.LEFT)
      _check(sim._passes_through(boson, incoming), "%s and %s should have no solid-particle contact." % [name, other_name])
      sim.step_simulation(2.0)
      _check(sim._particles().size() == 2 and incoming.speed <= incoming.limited_speed(INF) + 0.000001,
        "%s and %s should survive W field interaction within the speed limit." % [name, other_name])
    _new_board()
    var gluon := _particle("gluon", Vector2.ZERO, Vector2.ZERO, 0.0) as BOSON
    boson = _particle(name, Vector2.LEFT)
    sim.step_simulation(3.0)
    _check(sim._particles().size() == 2 and boson.trapped_by == gluon and _at(gluon, Vector2.ZERO),
      name + " should be caught by a gluon without moving the gluon via its field.")

    for neutrino_name in ["alpha_neutrino", "beta_neutrino", "delta_neutrino"]:
      _new_board()
      _particle(name, Vector2.ZERO)
      var neutrino := _particle(neutrino_name, Vector2.RIGHT, Vector2.LEFT)
      sim.step_simulation()
      var products := sim._particles()
      var flipped := "w_minus" if name == "w_plus" else "w_plus"
      var expected := flipped if neutrino_name == "alpha_neutrino" else (("z_boson" if name == "w_plus" else "higgs") if neutrino_name == "beta_neutrino" else ("delta_plus" if name == "w_plus" else "delta_minus"))
      _check(products.size() == 1 and products[0].level_particle_name() == expected,
        "%s should convert %s to %s." % [neutrino_name, name, expected])
      if products.size() == 1:
        _check(products[0].direction == Vector2.RIGHT and products[0].speed <= 0.5,
          "A converted W should respect the mass-five speed cap.")

func _gluon_buildings() -> void:
  for kind in ["wall", "edge_wall", "detector", "emitter"]:
    _new_board()
    var device := _device(kind, Vector2.ZERO)
    if kind == "emitter": device.stop_sequence()
    var gluon := _particle("gluon", Vector2.LEFT * 2.0) as BOSON
    sim.step_simulation(2.0)
    var tip := gluon.motion_position()
    _check(gluon.tip_stopped and not gluon.is_queued_for_deletion() and gluon.trail_points[-1].is_equal_approx(tip),
      "A gluon should stop and keep its trail when it hits a " + kind + ".")
    var incoming := _particle("electron", Vector2(-1, -1), Vector2.DOWN)
    sim.step_simulation()
    _check(gluon.motion_position().is_equal_approx(tip) and incoming.trapped_by == gluon,
      "The trail should stay in place and catch particles after hitting a " + kind + ".")

  for kind in ["filter", "gate"]:
    _new_board()
    _device(kind, Vector2.ZERO)
    var gluon := _particle("gluon", Vector2.LEFT * 2.0)
    sim.step_simulation(2.0)
    _check(gluon.is_queued_for_deletion(), "A gluon should be absorbed by a " + kind + ".")

  _new_board()
  _device("glass", Vector2.ZERO)
  var gluon := _particle("gluon", Vector2.LEFT) as BOSON
  sim.step_simulation(1.0 / 1.5 + 1.0)
  _check(gluon.mass == 0.0 and gluon.speed == 1.5 and _at(gluon, Vector2.ZERO), "A gluon should travel at light speed and wait one tick in glass.")
  sim.step_simulation(1.0 / 1.5)
  _check(_at(gluon, Vector2.RIGHT), "A gluon should resume speed after glass.")

  _new_board()
  _device("pusher", Vector2.ZERO)
  gluon = _particle("gluon", Vector2.LEFT) as BOSON
  sim.step_simulation(2.0 / 1.5)
  _check(_at(gluon, Vector2(1, -1)) and gluon.trail_points.size() == 4, "A pusher should shift the tip and leave both bends in the trail.")
  var probe := _particle("alpha_neutrino", Vector2(10, 10))
  _check(not gluon.sweep_trail(probe, Vector2(0.0, -0.5) * CELL, Vector2.ZERO).is_empty()
    and gluon.sweep_trail(probe, Vector2(-0.55, -0.7) * CELL, Vector2.ZERO).is_empty(), "Only the actual bent gluon trail should trap particles.")

  _new_board()
  _device("reflector", Vector2.ZERO)
  gluon = _particle("gluon", Vector2.UP * 2.0, Vector2.DOWN) as BOSON
  sim.step_simulation(2.0)
  _check(_at(gluon, Vector2.UP) and gluon.direction == Vector2.UP and gluon.trail_points.size() == 3, "A reflector should bounce the neutral tip and retain its path up to the reflection.")

  _new_board()
  var holder := _device("holder", Vector2.ZERO)
  gluon = _particle("gluon", Vector2.LEFT) as BOSON
  sim.step_simulation(2.0)
  _check(holder.held_particle == gluon and _at(gluon, Vector2.ZERO), "A Holder should stop a gluon tip.")

  _new_board()
  var wall := _device("wall", Vector2.RIGHT * 5.0)
  gluon = _particle("gluon", Vector2.ZERO) as BOSON
  sim.step_simulation()
  var captive := _particle("electron", Vector2(1, -1), Vector2.DOWN)
  sim.step_simulation(0.8)
  _check(captive.trapped_by == gluon, "The trail should catch a particle before it hits a wall.")
  sim.step_simulation(1.6)
  _check(gluon.tip_stopped and captive.trapped_by == gluon, "A gluon should keep its captive when it hits a wall.")
  var forecast := FORECAST.new(sim, [wall])
  var shadow_gluon := forecast.shadow._particles()[0] as BOSON
  _check(shadow_gluon.tip_stopped and shadow_gluon.caught.size() == 1
    and shadow_gluon.trail_points == gluon.trail_points, "The forecast should copy a stopped trail and its captive.")
  forecast.dispose()

  _new_board()
  _device("detector", Vector2.RIGHT * 5.0, {"accepted": ["gluon"] as Array[String]})
  var detected: Array[String] = []
  sim.particle_detected.connect(func(particle: String, _id: String) -> void: detected.append(particle))
  gluon = _particle("gluon", Vector2.ZERO) as BOSON
  sim.step_simulation()
  captive = _particle("electron", Vector2(1, -1), Vector2.DOWN)
  sim.step_simulation(2.5)
  _check(detected == ["gluon"] and gluon.is_queued_for_deletion() and captive.trapped_by == null,
    "A gluon detector should count the gluon, remove its trail and release its captive.")

func _gluon_pass_through() -> void:
  _new_board()
  var a := _particle("gluon", Vector2.LEFT * 2.0) as BOSON
  var b := _particle("gluon", Vector2.RIGHT * 2.0, Vector2.LEFT) as BOSON
  var forecast := FORECAST.new(sim, [])
  sim.step_simulation(4.0 / 1.5)
  forecast.shadow.step_simulation(4.0 / 1.5)
  _check(_at(a, Vector2.RIGHT * 2.0) and _at(b, Vector2.LEFT * 2.0) and a.caught.is_empty() and b.caught.is_empty(),
    "Head-on gluon tips should pass through and keep travelling.")
  var forecast_particles := forecast.shadow._particles()
  _check(_at(forecast_particles[0], Vector2.RIGHT * 2.0) and _at(forecast_particles[1], Vector2.LEFT * 2.0),
    "Gluon tips should pass through each other in the forecast.")
  forecast.dispose()

  _new_board()
  a = _particle("gluon", Vector2.ZERO) as BOSON
  sim.step_simulation(4.0 / 1.5)
  b = _particle("gluon", Vector2(2, -2), Vector2.DOWN) as BOSON
  sim.step_simulation(4.0 / 1.5)
  _check(_at(b, Vector2(2, 2)) and _at(a, Vector2.RIGHT * 8.0),
    "A gluon should pass through another gluon's trail.")

  _new_board()
  a = _particle("gluon", Vector2.ZERO) as BOSON
  a.trap(_particle("electron", Vector2.LEFT * 4.0))
  a.trap(_particle("positron", Vector2.RIGHT * 4.0))
  b = _particle("gluon", Vector2.UP, Vector2.DOWN) as BOSON
  sim.step_simulation(2.0 / 1.5)
  _check(a.caught.size() == 2 and _at(b, Vector2.DOWN),
    "A gluon should also pass through a contracting trail.")

func _gluon_emitter_waits_for_tail() -> void:
  _new_board()
  var emitter := _device("emitter", Vector2.ZERO, {"period": 0.2, "start_on_ready": false}) as ParticleEmitter
  var entry := ParticleEmission.new()
  entry.flavour = Particle.Flavour.GLUON
  emitter.play_sequence([entry, entry])
  sim.step_simulation(4.0 / 1.5)
  var gluon := emitter.last_gluon
  _check(sim._particles() == [gluon] and _at(gluon, Vector2.RIGHT * 4.0) and emitter._pending.size() == 1,
    "A gluon emitter should keep its next emission queued while its earlier trail covers the launch area.")
  var forecast := FORECAST.new(sim, [emitter])
  forecast.shadow.step_simulation()
  _check(forecast.shadow._particles().size() == 1, "The forecast should also wait for the copied gluon's trail.")
  forecast.dispose()

  var near := _particle("electron", Vector2.LEFT * 2.0)
  var far := _particle("positron", Vector2.RIGHT * 3.0)
  gluon.trap(near)
  gluon.trap(far)
  sim.step_simulation(SimulationGrid.TICK)
  _check(emitter.last_gluon == gluon, "A contracting trail across the emitter should keep blocking emission.")
  near.global_position.y += CELL * 3.0
  far.global_position.y += CELL * 3.0
  sim.step_simulation(SimulationGrid.TICK * 2.0)
  _check(emitter.last_gluon == gluon and emitter._pending.size() == 1,
    "Clearing the emitter should start a full firing interval.")
  forecast = FORECAST.new(sim, [emitter])
  var shadow_emitter := forecast.emitters[0]
  var shadow_gluon := shadow_emitter.last_gluon
  forecast.shadow.step_simulation(SimulationGrid.TICK)
  sim.step_simulation(SimulationGrid.TICK)
  _check(emitter.last_gluon == gluon and shadow_emitter.last_gluon == shadow_gluon,
    "The live and forecast emitters should both wait until the remaining cooldown has elapsed.")
  forecast.shadow.step_simulation(SimulationGrid.TICK)
  sim.step_simulation(SimulationGrid.TICK)
  _check(emitter.last_gluon != gluon and not gluon.is_queued_for_deletion() and emitter._pending.is_empty(),
    "The emitter should fire one interval after clearance, even while its previous gluon exists.")
  _check(shadow_emitter.last_gluon != shadow_gluon and shadow_emitter._pending.is_empty(),
    "The forecast should fire on the same tick as the live emitter.")
  forecast.dispose()

func _gluon_trap() -> void:
  _new_board()
  sim.level_bounds_enabled = true
  sim.level_bounds = Rect2(-Vector2.ONE * CELL * 2.0, Vector2(10.0, 4.0) * CELL)
  var gluon := _particle("gluon", Vector2.ZERO) as BOSON
  sim.step_simulation(4.0)
  _check(_at(gluon, Vector2.RIGHT * 6.0) and gluon.caught.is_empty(), "A gluon should leave its trail at 1.5 tiles per tick.")
  var electron := _particle("electron", Vector2(2, -1), Vector2.DOWN)
  sim.step_simulation(2.0)
  _check(gluon.caught == [electron] and electron.trapped_by == gluon and gluon.tip_stopped, "The old trail should catch a particle and persist at the board edge.")
  var held_position := electron.motion_position()
  sim.step_simulation(0.2)
  _check(electron.motion_position() == held_position, "One captive should stay where it touched the trail.")
  var positron := _particle("positron", Vector2(5, 1), Vector2.UP)
  sim.step_simulation(0.67)
  _check(gluon.caught == [electron, positron], "The second particle should join the trap.")
  _check(gluon.pull_axis == Vector2.RIGHT and is_equal_approx(electron.motion_position().y, positron.motion_position().y),
    "Opposite-side captures on a horizontal trail should align head-on.")
  var tip_position := gluon.motion_position()
  var prior_electron := electron.motion_position()
  var prior_positron := positron.motion_position()
  var forecast := FORECAST.new(sim, [])
  sim.step_simulation(0.2)
  forecast.shadow.step_simulation(0.2)
  var shadow_trail := forecast.shadow._particles()[0] as BOSON
  _check(is_equal_approx(electron.motion_position().distance_to(prior_electron), 0.4 * CELL)
    and is_equal_approx(positron.motion_position().distance_to(prior_positron), 0.4 * CELL)
    and gluon.motion_position() == tip_position, "The gluon should stop and pull both particles at two tiles per tick.")
  _check(shadow_trail.caught.size() == 2 and shadow_trail.caught[0].motion_position().is_equal_approx(electron.motion_position()), "The forecast should copy a contracting gluon trail.")
  sim.step_simulation(1.0)
  forecast.shadow.step_simulation(1.0)
  for simulation in [sim, forecast.shadow]:
    var products: Array[Particle] = simulation._particles()
    _check(products.size() == 2 and products.all(func(p: Particle) -> bool: return p.flavour == Particle.Flavour.PHOTON), "A captured electron and positron should react normally and annihilate the gluon.")
    _check(products.all(func(p: Particle) -> bool: return is_zero_approx(p.direction.x)), "A horizontal gluon collision should produce vertical photons.")
  forecast.dispose()

func _gluon_blocked_pull() -> void:
  _new_board()
  _device("edge_wall", Vector2.ZERO)
  var gluon := _particle("gluon", Vector2.ZERO) as BOSON
  gluon.trail_points = PackedVector2Array([Vector2.LEFT * CELL, Vector2.RIGHT * CELL * 2.0])
  var a := _particle("electron", Vector2.ZERO)
  var b := _particle("positron", Vector2.RIGHT * 2.0, Vector2.LEFT)
  gluon.trap(a)
  gluon.trap(b)
  sim.step_simulation(0.3)
  _check(gluon.is_queued_for_deletion() and a.is_queued_for_deletion() and not b.is_queued_for_deletion()
    and b.trapped_by == null, "A blocked gluon pull must destroy the obstructed captive and release the other.")

func _gluon_alignment() -> void:
  _new_board()
  var gluon := _particle("gluon", Vector2.ZERO) as BOSON
  gluon.trail_points = PackedVector2Array([Vector2.ZERO, Vector2(2, 0) * CELL, Vector2(2, 3) * CELL])
  var a := _particle("electron", Vector2(0, -1), Vector2.DOWN)
  var b := _particle("positron", Vector2(2, 3), Vector2.UP)
  var midpoint := (a.global_position + b.global_position) * 0.5
  gluon.trap(a)
  gluon.trap(b)
  gluon.pull_pair(0.0)
  _check(gluon.pull_axis.is_equal_approx(Vector2.ONE.normalized()) and a.direction.is_equal_approx(-b.direction),
    "A bent trail should choose a consistent grid axis for a head-on collision.")
  _check(((a.global_position + b.global_position) * 0.5).is_equal_approx(midpoint),
    "Aligning the captives should preserve their midpoint.")
  var contact := gluon.pull_pair(2.0)
  _check(not contact.is_empty() and contact.velocity_a.is_equal_approx(-contact.velocity_b)
    and is_equal_approx(a.global_position.distance_to(b.global_position), a.world_collision_radius() + b.world_collision_radius()),
    "Aligned particles should meet at their hitboxes with exactly opposite velocities.")

func _gluon_trail_bounces_and_releases() -> void:
  _new_board()
  var gluon := _particle("gluon", Vector2.ZERO) as BOSON
  sim.step_simulation(3.0)
  var z := _particle("z_boson", Vector2(2, -1), Vector2.DOWN)
  sim.step_simulation(2.0)
  _check(z.direction == Vector2.UP and gluon.caught.is_empty(), "A Z boson should reflect from the gluon trail.")
  var first := _particle("photon", Vector2(1, -1), Vector2.DOWN)
  var second := _particle("photon", Vector2(4, 1), Vector2.UP)
  sim.step_simulation(2.0)
  _check(gluon.is_queued_for_deletion() and first.trapped_by == null and second.trapped_by == null and sim._particles().size() == 3,
    "The gluon should release both particles after contact even when their normal interaction is pass-through.")

func _emitter_footprint() -> void:
  _new_board()
  var emitter := _device("emitter", Vector2.ZERO, {"start_on_ready": false}) as ParticleEmitter
  var half := CELL * 0.5
  for orientation in range(8):
    emitter.orientation = orientation
    for axis in [Vector2.RIGHT, Vector2.DOWN]:
      var hit := emitter.sweep(axis * CELL, -axis * CELL, 0.0)
      _check(not hit.is_empty() and is_equal_approx(hit.fraction, 0.5),
        "An emitter should fill exactly one square at orientation %d." % orientation)
      _check(emitter.sweep(axis * (half + 0.1), Vector2.ZERO, 0.0).is_empty(),
        "An emitter should not extend beyond its square at orientation %d." % orientation)
    _check(not emitter.sweep(Vector2.ONE * (half - 0.1), Vector2.ZERO, 0.0).is_empty(),
      "An emitter should cover its square's corners at orientation %d." % orientation)

func _solid_overlap_regression() -> void:
  for kind in ["emitter", "wall", "edge_wall"]:
    for name in ["electron", "z_boson"]:
      _new_board()
      var blocker := _device(kind, Vector2.ZERO)
      if blocker is ParticleEmitter: blocker.stop_sequence()
      # Simulate a reaction product inside a blocker, even at zero velocity.
      var at := Vector2.RIGHT * CELL * 0.5 if kind == "edge_wall" else Vector2.ZERO
      var spec: Array = PARTICLES.TYPES[name]
      var product := PARTICLES.instantiate(spec[0], spec[1], spec[2])
      sim._launch_product(product, at, Vector2.ZERO)
      sim.step_simulation(0.1)
      _check(product.is_queued_for_deletion(), name + " must not survive inside a " + kind + ".")

  _new_board()
  var emitter := _device("emitter", Vector2.ZERO, {"start_on_ready": false}) as ParticleEmitter
  var emitted := emitter.emit_particle(Particle.Flavour.ELECTRON, false, Vector2.RIGHT)
  sim.step_simulation()
  _check(not emitted.is_queued_for_deletion() and _at(emitted, Vector2.RIGHT),
    "The initial outward emission must remain exempt from its own emitter.")

func _emitter_initial_delay() -> void:
  # The delay happens once, independent of the repeating period, including
  # fractional grid ticks. A shot at the boundary is processed at the start
  # of the next internal simulation update, just like ordinary emissions.
  for delay in [0.0, 0.5, 3.0]:
    for sequence_mode in [false, true]:
      _new_board()
      var emitter := _device("emitter", Vector2.ZERO, {"period": 1.5, "initial_delay": delay, "start_on_ready": false, "repeat_sequence": true}) as ParticleEmitter
      if sequence_mode:
        var entry := PARTICLES.emission("electron")
        emitter.play_sequence([entry, entry])
      else:
        emitter.start_emitting()
      if delay > 0.0:
        sim.step_simulation(delay * 0.5)
        _check(sim._particles().is_empty(), "No emission before the initial delay.")
      var forecast := FORECAST.new(sim, [emitter])
      _check(is_equal_approx(forecast.emitters[0]._time_until_next, emitter._time_until_next), "Forecast must copy the remaining delay.")
      if delay > 0.0:
        sim.step_simulation(delay * 0.5)
        forecast.shadow.step_simulation(delay * 0.5)
        _check(sim._particles().is_empty() and forecast.shadow._particles().is_empty(), "No shot during the waiting interval.")
      sim.step_simulation(SimulationGrid.TICK)
      forecast.shadow.step_simulation(SimulationGrid.TICK)
      _check(sim._particles().size() == 1 and forecast.shadow._particles().size() == 1, "First shot must occur once the configured delay elapses.")
      sim.step_simulation(1.5)
      forecast.shadow.step_simulation(1.5)
      _check(sim._particles().size() == 2 and forecast.shadow._particles().size() == 2, "The second shot must wait only the normal period.")
      sim.step_simulation(1.5)
      _check(sim._particles().size() == 3, "Repeated sequences must not repeat the initial delay.")
      forecast.dispose()
      emitter.stop_sequence()
      if sequence_mode: emitter.play_sequence(emitter._sequence_template)
      else: emitter.start_emitting()
      _check(is_equal_approx(emitter._time_until_next, delay), "Restart must reapply the full initial delay.")

func _emitter_periods() -> void:
  for period in [0.5, 1.0, 2.0, 3.0]:
    _new_board()
    var emitter := _device("emitter", Vector2.ZERO, {"period": period, "start_on_ready": false}) as ParticleEmitter
    emitter.start_emitting()
    # The first particle emits immediately, with subsequent emissions spaced
    # by the configured period in grid ticks.
    sim.step_simulation(6.0)
    _check(sim._particles().size() == roundi(6.0 / period), "Unexpected number of emissions at period %s." % period)

func _neutrino_detectors() -> void:
  for name in ["alpha_neutrino", "beta_neutrino", "delta_neutrino"]:
    _new_board()
    var rejecting := _device("detector", Vector2.LEFT, {"accepted": ["photon"] as Array[String]})
    var accepting := _device("detector", Vector2.RIGHT, {"accepted": [name] as Array[String]})
    var detected: Array[String] = []
    sim.particle_detected.connect(func(particle: String, _id: String) -> void: detected.append(particle))
    var particle := _particle(name, Vector2.LEFT * 2.0)
    var forecast := FORECAST.new(sim, [rejecting, accepting])
    sim.step_simulation(3.0)
    forecast.shadow.step_simulation(3.0)
    _check(particle.is_queued_for_deletion() and detected == [name] and forecast.counts.get(name, 0) == 1,
      "%s should bypass rejecting detectors and be consumed by an accepting detector in live and forecast runs." % name)
    forecast.dispose()

func _check_heavy_fusion_products(board: ParticleSimulation, ups: int, tops: int, bottoms: int, context: String,
    expected_colours: Array[int] = [1, 2, 3]) -> void:
  var baryon_names := ["delta_minus", "neutron", "proton", "delta_plus"]
  var pion_names := ["pion_minus", "pion_zero", "pion_plus"]
  var expected_name: String = pion_names[ups] if expected_colours.size() == 2 else baryon_names[ups]
  var expected_speed := 1.0 if expected_colours.size() == 2 else 0.5
  var expected: Array[String] = [expected_name]
  for i in range(tops): expected.append("positron")
  for i in range(bottoms): expected.append("electron")
  expected.sort()
  var names: Array[String] = []
  var leptons: Array[Particle] = []
  for product in board._particles():
    names.append(product.level_particle_name())
    if product.flavour == Particle.Flavour.ELECTRON:
      leptons.append(product)
      _check(is_equal_approx(product.speed, 1.0), context + ": emitted leptons must travel at their standard speed.")
    else:
      _check(product.level_particle_name() == expected_name and product.constituents.size() == expected_colours.size(),
        context + ": the hadron must have the expected number of light constituents.")
      var colours: Array[int] = []
      var up_count := 0
      for quark in product.constituents:
        _check(quark.x in [Particle.Flavour.UP, Particle.Flavour.DOWN], context + ": no heavy constituent may remain.")
        if quark.x == Particle.Flavour.UP: up_count += 1
        colours.append(quark.y)
      colours.sort()
      _check(colours == expected_colours and up_count == ups and product.decay_remaining < 0.0,
        context + ": the hadron must be stable with its original colours and correct flavour count.")
      _check(is_equal_approx(product.speed, expected_speed) or is_zero_approx(product.speed), context + ": the hadron must retain the normal fusion speed.")
  names.sort()
  _check(names == expected, context + ": wrong fusion products: " + str(names))
  for i in range(leptons.size()):
    for j in range(i + 1, leptons.size()):
      _check(not leptons[i].direction.normalized().is_equal_approx(leptons[j].direction.normalized()),
        context + ": emitted leptons must separate along distinct rays.")

func _heavy_baryon_fusion() -> void:
  # Exercise every ordered heavy/light flavour combination across RGB.
  # Starting in contact isolates simultaneous-fusion priority from timing.
  var flavours := ["up", "down", "top", "bottom"]
  for red in flavours:
    for green in flavours:
      for blue in flavours:
        var trio := [red, green, blue]
        var tops := trio.count("top")
        var bottoms := trio.count("bottom")
        if tops + bottoms == 0: continue
        _new_board()
        _particle(red + "_r", Vector2.ZERO, Vector2.RIGHT)
        _particle(green + "_g", Vector2.ZERO, Vector2.LEFT)
        _particle(blue + "_b", Vector2.ZERO, Vector2.UP)
        sim.step_simulation(0.1)
        _check_heavy_fusion_products(sim, trio.count("up") + tops, tops, bottoms, str(trio))

  # Arrange a real timed triple contact around a stationary green quark:
  # both outer particles arrive at its hitbox at the same instant.
  for reverse in [false, true]:
    _new_board()
    var middle := _particle("up_g", Vector2.ZERO, Vector2.ZERO, 0.0)
    var top: Particle
    var down: Particle
    if reverse:
      down = _particle("down_b", Vector2.ZERO, Vector2.LEFT)
      top = _particle("top_r", Vector2.ZERO, Vector2.RIGHT)
    else:
      top = _particle("top_r", Vector2.ZERO, Vector2.RIGHT)
      down = _particle("down_b", Vector2.ZERO, Vector2.LEFT)
    for outer in [top, down]:
      outer.free_flight = true
      outer.global_position = -outer.direction.normalized() * (outer.world_collision_radius() + middle.world_collision_radius() + CELL * 0.4)
      outer.flight_cell = SimulationGrid.center(outer.global_position)
      outer.update_motion_offset()
    var forecast := FORECAST.new(sim, [])
    sim.step_simulation(0.5)
    forecast.shadow.step_simulation(0.5)
    _check_heavy_fusion_products(sim, 2, 1, 0, "Timed three-colour fusion")
    _check_heavy_fusion_products(forecast.shadow, 2, 1, 0, "Forecast timed three-colour fusion")
    forecast.dispose()

  # An existing pion may supply any two colours, so only the missing
  # colour can complete the baryon. Test all pion charges and heavy types.
  var pion_names := ["pion_minus", "pion_zero", "pion_plus"]
  for ups in range(3):
    for heavy in ["top", "bottom"]:
      _new_board()
      _particle(pion_names[ups], Vector2.LEFT)
      _particle(heavy + "_b", Vector2.RIGHT, Vector2.LEFT)
      sim.step_simulation()
      _check_heavy_fusion_products(sim, ups + int(heavy == "top"), int(heavy == "top"), int(heavy == "bottom"),
        pion_names[ups] + " + " + heavy)

  _new_board()
  _particle("top_r", Vector2.ZERO, Vector2.RIGHT)
  _particle("up_g", Vector2.ZERO, Vector2.LEFT)
  _particle("down_r", Vector2.ZERO, Vector2.UP)
  sim.step_simulation(0.1)
  _check(sim._particles().all(func(p: Particle) -> bool: return p.mass < 4.0),
    "A duplicate colour must not form a baryon; valid two-colour pion fusion is still allowed.")

  _new_board()
  _particle("higgs", Vector2.ZERO, Vector2.ZERO, 0.0)
  _particle("top_r", Vector2.ZERO, Vector2.RIGHT)
  _particle("up_g", Vector2.ZERO, Vector2.LEFT)
  _particle("down_b", Vector2.ZERO, Vector2.UP)
  sim.step_simulation(0.1)
  _check(sim._particles().size() == 4 and sim._particles().all(func(p: Particle) -> bool: return p.flavour != Particle.Flavour.ELECTRON),
    "Higgs fields must suppress heavy-quark baryon fusion.")

func _heavy_quark_pion_fusion() -> void:
  # Every ordered pair involving at least one heavy quark, across every
  # colour combination. Forecasts must agree with the chronological solver.
  var flavours := ["up", "down", "top", "bottom"]
  var colours := ["_r", "_g", "_b"]
  for left in flavours:
    for right in flavours:
      if left in ["up", "down"] and right in ["up", "down"]: continue
      var pair := [left, right]
      var tops := pair.count("top")
      var bottoms := pair.count("bottom")
      var ups := pair.count("up") + tops
      for i in range(colours.size()):
        for j in range(colours.size()):
          _new_board()
          var left_name: String = left + colours[i]
          var right_name: String = right + colours[j]
          var a := _particle(left_name, Vector2.LEFT)
          var b := _particle(right_name, Vector2.RIGHT, Vector2.LEFT)
          # Fusion must trigger before the normal decay timer expires.
          if a.decay_remaining >= 0.0: a.decay_remaining = 3.5
          if b.decay_remaining >= 0.0: b.decay_remaining = 4.5
          var remaining_a := a.decay_remaining
          var remaining_b := b.decay_remaining
          var forecast := FORECAST.new(sim, [])
          sim.step_simulation(1.0)
          forecast.shadow.step_simulation(1.0)
          for board in [sim, forecast.shadow]:
            if i == j:
              var products: Array[Particle] = board._particles()
              _check(products.size() == 2, "Same-colour heavy quarks must pass through without fusing.")
              if products.size() != 2: continue
              var first: Particle = products[0]
              var second: Particle = products[1]
              _check(first.level_particle_name() == left_name and second.level_particle_name() == right_name
                and first.direction == Vector2.RIGHT and second.direction == Vector2.LEFT
                and _at(first, Vector2.ZERO) and _at(second, Vector2.ZERO),
                "Same-colour quarks must preserve flavour and cross without changing direction.")
              _check(is_equal_approx(first.speed, 1.0) and is_equal_approx(second.speed, 1.0)
                and is_equal_approx(first.decay_remaining, maxf(-1.0, remaining_a - 1.0))
                and is_equal_approx(second.decay_remaining, maxf(-1.0, remaining_b - 1.0)),
                "Passing quarks must preserve speed and their independent countdowns.")
            else:
              var pair_colours: Array[int] = [i + 1, j + 1]
              pair_colours.sort()
              _check_heavy_fusion_products(board, ups, tops, bottoms, left_name + " + " + right_name, pair_colours)
          if i != j:
            _check(a.is_queued_for_deletion() and b.is_queued_for_deletion(), "Both reactants must be consumed in a single fusion.")
          forecast.dispose()

  # Non-quark contacts that do not support fusion still follow the mass rules.
  for pair in [["top_g", "muon"], ["bottom_r", "anti_muon"]]:
    _new_board()
    var heavy := _particle(pair[0], Vector2.LEFT)
    var light := _particle(pair[1], Vector2.RIGHT, Vector2.LEFT)
    sim.step_simulation(2.0)
    _check(light.is_queued_for_deletion() and not heavy.is_queued_for_deletion() and _at(heavy, Vector2.RIGHT)
      and heavy.direction == Vector2.RIGHT and is_equal_approx(heavy.speed, 1.0),
      "Heavy quarks must use standard unequal-mass absorption for non-fusing contacts.")

  for pair in [["top_g", "pion_zero"], ["bottom_b", "tau"]]:
    _new_board()
    var a := _particle(pair[0], Vector2.LEFT)
    var b := _particle(pair[1], Vector2.RIGHT, Vector2.LEFT)
    sim.step_simulation(2.0)
    _check(not a.is_queued_for_deletion() and not b.is_queued_for_deletion() and sim._particles().size() == 2
      and a.direction == Vector2.LEFT and b.direction == Vector2.RIGHT,
      "Non-fusing mass-three particles must use the normal equal-mass bounce.")

  _new_board()
  _particle("higgs", Vector2.ZERO, Vector2.ZERO, 0.0)
  var top := _particle("top_r", Vector2.LEFT)
  var down := _particle("down_g", Vector2.RIGHT, Vector2.LEFT)
  sim.step_simulation(2.0)
  _check(not top.is_queued_for_deletion() and not down.is_queued_for_deletion() and _at(top, Vector2.ZERO) and _at(down, Vector2.ZERO)
    and is_equal_approx(top.decay_remaining, 5.0), "Higgs fields must suppress quark fusion and pause decay.")

func _check_neutrino_rays(products: Array[Particle], forward: Vector2, context: String) -> void:
  var rays: Array[Particle] = []
  for product in products:
    if product.is_neutrino(): rays.append(product)
  _check(rays.size() == 2, context + ": expected two neutrino rays.")
  if rays.size() != 2: return
  var first := rays[0].direction.normalized()
  var second := rays[1].direction.normalized()
  _check(first.is_equal_approx(-second) and absf(first.dot(forward.normalized())) < 0.00001
    and absf(second.dot(forward.normalized())) < 0.00001
    and is_equal_approx(rays[0].speed, 1.5) and is_equal_approx(rays[1].speed, 1.5),
    context + ": neutrinos must travel at light speed in opposite, exactly perpendicular directions.")

func _decay_neutrino_directions() -> void:
  for name in ["tau", "anti_tau"]:
    for heading in [Vector2.RIGHT, Vector2.UP, Vector2.ONE.normalized(), Vector2(3, -2).normalized(), Vector2.ZERO]:
      _new_board()
      var parent := _particle(name, Vector2.ZERO)
      parent.free_flight = true
      parent.direction = heading
      if heading.is_zero_approx(): parent.speed = 0.0
      parent.decay_remaining = 0.0
      _check(sim._expire_particles(), "The tau should decay immediately at zero remaining lifetime.")
      var products := sim._particles()
      var forward: Vector2 = Vector2.RIGHT if heading.is_zero_approx() else heading
      _check_neutrino_rays(products, forward, name)
      var muon_count := 0
      var rays: Array[Particle] = []
      for product in products:
        if product.is_neutrino():
          _check(product.isAnti == (name == "anti_tau"), "Both decay neutrinos must match the tau's antiparticle status.")
          rays.append(product)
        elif product.flavour == Particle.Flavour.MUON:
          muon_count += 1
          _check(product.isAnti == (name == "anti_tau") and product.direction.normalized().is_equal_approx(forward)
            and is_equal_approx(product.speed, 1.0), "The muon must retain the tau's heading and antiparticle status.")
      _check(muon_count == 1 and products.size() == 3, "Tau decay should produce one muon and two neutrinos.")
      var starts: Array[Vector2] = []
      var directions: Array[Vector2] = []
      for ray in rays:
        starts.append(ray.motion_position())
        directions.append(ray.direction.normalized())
      sim.step_simulation(0.2)
      for i in range(rays.size()):
        _check(not rays[i].is_queued_for_deletion() and rays[i].motion_position().distance_to(starts[i] + directions[i] * CELL * 0.3) < 0.01,
          "The emitted neutrinos should maintain their perpendicular trajectories after launch.")

  # Same-charge lepton collisions use the same group launcher. Check non-grid
  # incoming momentum as well as the zero-momentum fallback collision axis.
  for pair in [["muon", "electron"], ["anti_tau", "anti_muon"]]:
    for zero_momentum in [false, true]:
      _new_board()
      var a := _particle(pair[0], Vector2.ZERO)
      var b := _particle(pair[1], Vector2.ZERO)
      var velocity_a := Vector2(0.6, 0.4)
      var velocity_b := -velocity_a * a.mass / b.mass if zero_momentum else Vector2(-0.3, 0.7)
      var contact := {"at": Vector2.ZERO, "velocity_a": velocity_a, "velocity_b": velocity_b}
      var momentum := sim._combined_momentum(a, b, contact)
      var forward := (velocity_a - velocity_b).normalized() if momentum.is_zero_approx() else momentum.normalized()
      _check(sim._muon_reaction(a, b, contact), "Expected a same-charge lepton reaction.")
      _check_neutrino_rays(sim._particles(), forward, pair[0] + " + " + pair[1])

# Regression coverage for the new reaction-specific exit momentum rules.
func _check_distinct_rays(products: Array[Particle], min_angle: float, context: String) -> void:
  for i in range(products.size()):
    var first := products[i].direction.normalized()
    _check(not first.is_zero_approx() and is_equal_approx(products[i].speed, products[i].standard_speed()),
      context + ": each product must launch at its normal speed.")
    for j in range(i + 1, products.size()):
      var second := products[j].direction.normalized()
      _check(first.dot(second) <= cos(min_angle) + 0.0001, context + ": two products were launched too close together.")

func _reaction_exit_momentum() -> void:
  # Every higher-generation opposite-charge reaction, including both
  # charge conjugates, balanced, diagonal, glancing and co-moving contacts.
  var pairs := [["tau", "anti_tau"], ["tau", "anti_muon"], ["anti_tau", "muon"],
    ["tau", "positron"], ["anti_tau", "electron"], ["muon", "anti_muon"],
    ["muon", "positron"], ["anti_muon", "electron"]]
  var motions := [[Vector2.RIGHT, Vector2.LEFT], [Vector2(0.8, 0.6), Vector2.LEFT * 0.4],
    [Vector2.ONE.normalized(), Vector2.DOWN], [Vector2.LEFT, Vector2.LEFT],
    [Vector2.RIGHT * 0.25, Vector2.LEFT * 0.75]]
  for pair in pairs:
    for motion in motions:
      for reverse in [false, true]:
        _new_board()
        var a := _particle(pair[0], Vector2.ZERO)
        var b := _particle(pair[1], Vector2.ZERO)
        var va: Vector2 = motion[0]
        var vb: Vector2 = motion[1]
        var incoming := va * a.mass + vb * b.mass
        var forward := incoming.normalized()
        var contact := {"at": Vector2.ZERO, "velocity_a": vb if reverse else va, "velocity_b": va if reverse else vb}
        _check(sim._muon_reaction(b if reverse else a, a if reverse else b, contact), "Expected charged lepton annihilation.")
        var products := sim._particles()
        var context := str(pair) + " " + str(motion)
        _check_distinct_rays(products, PI / 9.0, context)
        var survivor_weight := 0.0
        var photon_count := 0
        for product in products:
          if product.flavour == Particle.Flavour.PHOTON:
            photon_count += 1
          else:
            survivor_weight = product.mass * product.standard_speed()
            if not forward.is_zero_approx():
              _check(product.direction.normalized().is_equal_approx(forward), context + ": survivor must follow the resultant.")
        if not forward.is_zero_approx():
          var outgoing := _momentum(products)
          _check(absf(outgoing.dot(forward.orthogonal())) < 0.001, context + ": photon pairs must cancel lateral momentum.")
          var residual := incoming.length() - survivor_weight
          var maximum := sim._photon_fan_momentum(photon_count >> 1, 1.0)
          var expected := survivor_weight + clampf(residual, -maximum, maximum)
          _check(absf(outgoing.dot(forward) - expected) < 0.001, context + ": longitudinal momentum must match within the speed and separation limits.")
        elif survivor_weight == 0.0:
          _check(_momentum(products).length() < 0.001, context + ": balanced annihilation must have zero outgoing momentum.")
        sim.step_simulation(0.2)
        _check(sim._particles().size() == products.size(), context + ": products should not immediately react with their siblings.")

  for pair in [["tau", "muon"], ["tau", "electron"], ["anti_tau", "anti_muon"], ["anti_tau", "positron"],
      ["muon", "electron"], ["anti_muon", "positron"]]:
    for motion in motions:
      _new_board()
      var a := _particle(pair[0], Vector2.ZERO)
      var b := _particle(pair[1], Vector2.ZERO)
      var va: Vector2 = motion[0]
      var vb: Vector2 = motion[1]
      var incoming := va * a.mass + vb * b.mass
      var forward := (va - vb).normalized() if incoming.is_zero_approx() else incoming.normalized()
      if forward.is_zero_approx(): forward = Vector2.RIGHT
      var contact := {"at": Vector2.ZERO, "velocity_a": va, "velocity_b": vb}
      _check(sim._muon_reaction(a, b, contact), "Expected same-charge lepton scattering.")
      var products := sim._particles()
      _check(products.size() == 4, "Same-charge scattering should emit four products.")
      _check_distinct_rays(products, PI / 4.0, str(pair))
      _check_neutrino_rays(products, forward, str(pair))
      var forecast := FORECAST.new(sim, [])
      sim.step_simulation(0.3)
      forecast.shadow.step_simulation(0.3)
      var live := sim._particles()
      var predicted := forecast.shadow._particles()
      _check(live.size() == 4 and predicted.size() == 4, "Scattered products should separate in both solvers.")
      if live.size() == predicted.size():
        for i in range(live.size()):
          _check(live[i].motion_position().distance_to(predicted[i].motion_position()) < 0.01,
            "The forecast must preserve exact reaction exit trajectories.")
      forecast.dispose()

  for name in ["top_r", "bottom_b"]:
    for pace in [0.0, 0.5, 1.0]:
      _new_board()
      var parent := _particle(name, Vector2.ZERO, Vector2.RIGHT, pace)
      parent.decay_remaining = 0.0
      sim._expire_particles()
      var products := sim._particles()
      _check(products.size() == 2, "Heavy quark decay must make two products.")
      _check_distinct_rays(products, PI / 4.0, name)
      var outgoing := _momentum(products)
      var maximum := sqrt(5.0 + 4.0 * cos(PI / 4.0))
      _check(outgoing.is_equal_approx(Vector2.RIGHT * clampf(pace * 3.0, 1.0, maximum)),
        "Heavy quark decay should use the momentum triangle at standard speeds.")

func _third_generation_and_higgs() -> void:
  var decays := [["tau", ["muon", "alpha_neutrino", "alpha_neutrino"]],
    ["anti_tau", ["anti_muon", "beta_neutrino", "beta_neutrino"]]]
  for colour in ["r", "g", "b"]:
    decays.append(["top_" + colour, ["positron", "up_" + colour]])
    decays.append(["bottom_" + colour, ["down_" + colour, "electron"]])
  for spec in decays:
    _new_board()
    var unstable := _particle(spec[0], Vector2.ZERO)
    unstable.progress = 0.25
    sim.step_simulation(4.9)
    _check(not unstable.is_queued_for_deletion() and absf(unstable.decay_remaining - 0.1) < 0.00001, "Unstable particles must survive until five ticks.")
    var forecast := FORECAST.new(sim, [])
    sim.step_simulation(0.1)
    forecast.shadow.step_simulation(0.1)
    var names: Array[String] = []
    var predicted: Array[String] = []
    for product in sim._particles():
      names.append(product.level_particle_name())
      _check(_at(product, Vector2(5.25, 0)), spec[0] + " should decay at its exact position.")
    for product in forecast.shadow._particles():
      predicted.append(product.level_particle_name())
      _check(_at(product, Vector2(5.25, 0)), spec[0] + " forecast should preserve the decay position.")
    names.sort()
    predicted.sort()
    var expected_names: Array = spec[1].duplicate()
    expected_names.sort()
    _check(names == expected_names and predicted == names, "Decay must produce the specified products at five ticks, including in forecasts: " + spec[0])
    for product in sim._particles():
      _check(is_equal_approx(product.speed, product.standard_speed()) and not product.direction.is_zero_approx(),
        "Decay products must launch at their standard speeds.")
    if spec[0] in ["tau", "anti_tau"]:
      _check_neutrino_rays(sim._particles(), Vector2.RIGHT, spec[0] + " decay")
      _check_neutrino_rays(forecast.shadow._particles(), Vector2.RIGHT, spec[0] + " forecast decay")
    forecast.dispose()

  _new_board()
  var heavy := _particle("top_g", Vector2.ZERO, Vector2.ZERO, 0.0)
  sim.step_simulation(2)
  _particle("alpha_neutrino", Vector2.LEFT)
  sim.step_simulation(1)
  var converted := sim._particles()
  _check(converted.size() == 1 and converted[0].level_particle_name() == "bottom_g" and absf(converted[0].decay_remaining - 2.0) < 0.00001,
    "Top-to-bottom conversions must preserve remaining lifetime.")

  _new_board()
  var higgs := _particle("higgs", Vector2.ZERO, Vector2.ZERO, 0.0)
  var photon := _particle("photon", Vector2(-1, 0))
  var electron := _particle("electron", Vector2(0, -1), Vector2.DOWN)
  var positron := _particle("positron", Vector2(0, 1), Vector2.UP)
  sim.step_simulation(2)
  _check(_at(photon, Vector2.ZERO) and _at(electron, Vector2.ZERO) and _at(positron, Vector2.ZERO),
    "All moving particles in a Higgs field must travel half a tile per tick and cross without reacting.")
  _check(not higgs.is_queued_for_deletion() and sim._particles().size() == 4,
    "Higgs fields suppress even matter-antimatter annihilation.")
  sim.step_simulation(1)
  _check(_at(photon, Vector2(0.5, 0)), "A particle must retain its reduced speed in the field.")
  higgs.queue_free()
  electron.queue_free()
  positron.queue_free()
  sim.step_simulation(1)
  _check(_at(photon, Vector2(2, 0)), "A photon must regain its original speed after the Higgs is removed.")
  _new_board()
  higgs = _particle("higgs", Vector2.ZERO, Vector2.ZERO, 0.0)
  var tau := _particle("tau", Vector2.ZERO, Vector2.ZERO, 0.0)
  sim.step_simulation(6)
  _check(not tau.is_queued_for_deletion() and is_equal_approx(tau.decay_remaining, 5.0), "Higgs fields pause decay indefinitely.")
  higgs.queue_free()
  sim.step_simulation(4.9)
  _check(not tau.is_queued_for_deletion(), "Leaving a Higgs field must resume the saved countdown.")
  sim.step_simulation(0.1)
  _check(tau.is_queued_for_deletion(), "Paused decay must occur after five unprotected ticks.")

  # Direct neutrino-Higgs contact is allowed despite the surrounding field.
  for spec in [["alpha_neutrino", "z_boson"], ["beta_neutrino", "w_minus"], ["delta_neutrino", "proton"]]:
    _new_board()
    higgs = _particle("higgs", Vector2.ZERO, Vector2.ZERO, 0.0)
    var neutrino := _particle(spec[0], Vector2.LEFT)
    sim.step_simulation(2.0)
    var products := sim._particles()
    _check(higgs.is_queued_for_deletion() and neutrino.is_queued_for_deletion()
      and products.size() == 1 and products[0].level_particle_name() == spec[1],
      "Direct Higgs-neutrino contact must convert the Higgs.")
    _check(sim._higgs_centres.is_empty(), "A converted Higgs must immediately lose its field.")
  _new_board()
  _particle("higgs", Vector2.ZERO, Vector2.ZERO, 0.0)
  var w := _particle("w_plus", Vector2.ZERO, Vector2.ZERO, 0.0)
  electron = _particle("electron", Vector2.LEFT, Vector2.ZERO, 0.0)
  sim.step_simulation(1)
  _check(_at(electron, Vector2.LEFT) and _at(w, Vector2.ZERO), "W fields must not exert forces inside a Higgs field.")

func _run() -> void:
  _new_board()
  sim.running = true
  sim.step_simulation(1.5)
  sim.running = false
  sim.cancel_pending_steps()
  for frame in range(37):
    sim._physics_process(1.0 / 60.0)
  _check(not sim.running and sim._ticks_into_step == 1 and is_equal_approx(sim._step_phase, 0.5),
    "Pausing should stop immediately without advancing the simulation clock.")
  sim.request_steps(1)
  for frame in range(SimulationGrid.TICKS_PER_STEP):
    sim._physics_process(1.0 / 60.0)
  _check(sim._ticks_into_step == 2 and is_zero_approx(sim._step_phase) and not sim.running,
    "The step control should advance to the next grid tick boundary.")
  _movement_and_hitboxes()
  _gravity()
  _emitter_footprint()
  _solid_overlap_regression()
  _emitter_periods()
  _emitter_initial_delay()
  _devices()
  _pusher_contacts()
  _rails_and_forecast()
  _forecast_cycles()
  _reactions()
  _ordinary_fusion_speed()
  _spatial_broad_phase()
  _chronological_contacts()
  _mass_and_split()
  _elastic_bounce()
  _muons_and_mass_speeds()
  _heavy_quark_pion_fusion()
  _heavy_baryon_fusion()
  _decay_neutrino_directions()
  _reaction_exit_momentum()
  _third_generation_and_higgs()
  _neutrino_reactions()
  _neutrino_momentum()
  _conversion_building_state()
  _neutrino_detectors()
  _pair_products()
  _reflectors_and_neutrino_holders()
  _glancing_reflector_hits()
  _muon_reaction_directions()
  _z_boson_bounces()
  _w_boson_fields()
  _adjacent_magnet_boundary()
  _w_boson_between_magnets()
  _gluon_buildings()
  _gluon_pass_through()
  _gluon_emitter_waits_for_tail()
  _gluon_trap()
  _gluon_blocked_pull()
  _gluon_alignment()
  _gluon_trail_bounces_and_releases()
  if is_instance_valid(sim): sim.free()
  if failures == 0: print("Grid mechanics checks passed")
  quit(int(failures > 0))

