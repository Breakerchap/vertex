extends RefCounted

const PARTICLES = preload("res://Particles/particle_catalog.gd")
const BOSON = preload("res://Particles/Boson/boson.gd")
const FRAME_BUDGET_USEC := 3000
const TICKS_PER_SIMULATION_STEP := SimulationGrid.TICKS_PER_STEP * SimulationGrid.GRID_TICKS_PER_STEP
const MIN_FORECAST_TICKS := 96 * TICKS_PER_SIMULATION_STEP
const MAX_FORECAST_TICKS := 7200 * TICKS_PER_SIMULATION_STEP
const MAX_CYCLE_STATES := 4096
const MAX_STATE_BYTES := 16 * 1024 * 1024

var shadow: ParticleSimulation
var measured_counts: Dictionary = {}
var measured_grid_ticks := 0.0
var emitters: Array[ParticleEmitter] = []
var has_rails := false
var verified_cycle := false
var cycle_states := {}
var cycle_order: Array[String] = []
var cycle_bytes := 0
var counts: Dictionary = {}
var midpoint_counts: Dictionary = {}
var elapsed_ticks := 0
var forecast_ticks := MIN_FORECAST_TICKS

## Copy the board and in-flight state so the prediction never advances the live run.
func _init(source: ParticleSimulation, buildings: Array[Node]) -> void:
  shadow = ParticleSimulation.new()
  shadow.running = false
  shadow.level_bounds_enabled = source.level_bounds_enabled
  shadow.level_bounds = source.level_bounds
  shadow.gravity = source.gravity
  shadow._step_phase = source._step_phase
  shadow._ticks_into_step = source._ticks_into_step
  shadow._rail_directions = source._rail_directions.duplicate()
  shadow.hide()
  source.get_tree().root.add_child(shadow)
  shadow.set_physics_process(false)
  var building_copies := {}
  var longest_wait := 0.0
  for original in buildings:
    var copy = original.duplicate()
    var kind: String = original.get_meta("kind")
    if kind == "emitter":
      copy.start_on_ready = false
    shadow.add_child(copy)
    copy.global_position = original.global_position
    building_copies[original] = copy
    match kind:
      "emitter":
        emitters.append(copy)
        copy._continuous = original._continuous
        copy._pending = original._pending.duplicate()
        copy._sequence_template = original._sequence_template.duplicate()
        copy._time_until_next = original._time_until_next
        copy._gluon_cooldown = original._gluon_cooldown
        if copy._continuous or not copy._pending.is_empty():
          longest_wait = maxf(longest_wait, copy._time_until_next)
        if copy._continuous or (copy.repeat_sequence and not copy._pending.is_empty()):
          var entries: int = 1 if copy._continuous else copy._sequence_template.size()
          var period: float = entries * SimulationGrid.TICKS_PER_STEP * copy.period
          forecast_ticks = ceili(clampf(period * 4.0, forecast_ticks, MAX_FORECAST_TICKS))
        elif not copy._pending.is_empty():
          forecast_ticks = ceili(clampf(copy._pending.size() * SimulationGrid.TICKS_PER_STEP * copy.period * 2.0,
            forecast_ticks, MAX_FORECAST_TICKS))
      "gate": copy.gate_open = original.gate_open
      "pusher": copy.push_up = original.push_up
      "rail": has_rails = true
  # Include warm-up before the measurement window even for delayed emitters.
  # The live timer is already copied and participates in exact cycle detection.
  forecast_ticks = ceili(minf(MAX_FORECAST_TICKS, float(forecast_ticks) + 2.0 * longest_wait * SimulationGrid.TICKS_PER_STEP))
  var particle_copies := {}
  for original in source._particles():
    var copy := PARTICLES.instantiate(original.flavour, original.isAnti, original.colour)
    copy.free_flight = original.free_flight
    copy.direction = original.direction
    copy.speed = original.speed
    copy.mass = original.mass
    copy.size = original.size
    copy.charge = original.charge
    copy.position = shadow.to_local(original.global_position)
    copy.progress = original.progress
    copy.magnetic_exit = original.magnetic_exit
    copy.glass_wait = original.glass_wait
    copy.decay_remaining = original.decay_remaining
    copy.constituents = original.constituents.duplicate()
    copy.source_building = building_copies.get(original.source_building)
    copy.source_normal = original.source_normal
    copy.emission_source = building_copies.get(original.emission_source)
    copy.held_by = building_copies.get(original.held_by)
    copy.released_holder = building_copies.get(original.released_holder)
    if is_instance_valid(copy.held_by):
      copy.held_by.set("held_particle", copy)
    for gate in original.passed_gates:
      if building_copies.has(gate):
        copy.passed_gates.append(building_copies[gate])
    shadow.add_child(copy)
    copy.flight_cell = original.flight_cell
    particle_copies[original] = copy
  for original in building_copies:
    if original is ParticleEmitter and is_instance_valid(original.last_gluon):
      building_copies[original].last_gluon = particle_copies.get(original.last_gluon)
  for original in particle_copies:
    # A reflection source can be a gluon trail, not just a building.
    if is_instance_valid(original.source_building) and particle_copies.has(original.source_building):
      particle_copies[original].source_building = particle_copies[original.source_building]
    if original.flavour == Particle.Flavour.GLUON:
      var gluon := original as BOSON
      var trail := particle_copies[original] as BOSON
      trail.trail_points = gluon.trail_points.duplicate()
      trail.tip_stopped = gluon.tip_stopped
      for captive in gluon.caught:
        if particle_copies.has(captive): trail.trap(particle_copies[captive])
      trail.pull_axis = gluon.pull_axis
    for partner in original.separating_from:
      if particle_copies.has(partner):
        particle_copies[original].separating_from.append(particle_copies[partner])
  shadow.particle_detected.connect(_on_detected)

func _on_detected(particle_name: String, detector_id := "") -> void:
  PARTICLES.record_detection(counts, particle_name, detector_id)

# Stable indices, not Godot object IDs. Node identity may change when an
# emitter creates the next particle in an otherwise identical cycle.
func _state_ref(node: Variant, indices: Dictionary) -> int:
  return int(indices.get(node, -1)) if is_instance_valid(node) else -1

# A proof uses the exact serialized numerical state, not rounded positions
# or merely a repeated sequence of detector outputs. Static board settings
# are unchanged within this forecast; rail positions and all mutable
# device and particle fields are included.
func _cycle_state() -> PackedByteArray:
  var buildings := shadow._active_descendants("grid_buildings")
  var particles := shadow._particles()
  var building_indices := {}
  var particle_indices := {}
  for i in range(buildings.size()): building_indices[buildings[i]] = i
  for i in range(particles.size()): particle_indices[particles[i]] = i
  var state: Array = [shadow._step_phase, shadow._ticks_into_step, shadow._rail_directions]
  var devices: Array = []
  for building in buildings:
    var kind: String = building.get_meta("kind", building.get_meta("device", ""))
    var device: Array = [kind, building.global_position, building.global_rotation]
    if building is ParticleEmitter:
      var pending: Array = []
      for entry in building._pending:
        pending.append(null if entry == null else [entry.flavour, entry.is_anti, entry.colour, entry.direction])
      device.append_array([building._continuous, building._time_until_next,
        building._gluon_cooldown, _state_ref(building.last_gluon, particle_indices), pending])
    else:
      match kind:
        "gate": device.append(building.gate_open)
        "pusher": device.append(building.push_up)
        "holder": device.append(_state_ref(building.held_particle, particle_indices))
    devices.append(device)
  state.append(devices)
  var bodies: Array = []
  for particle in particles:
    var separating: Array[int] = []
    var gates: Array[int] = []
    for partner in particle.separating_from:
      var index := _state_ref(partner, particle_indices)
      if index >= 0: separating.append(index)
    for gate in particle.passed_gates:
      gates.append(_state_ref(gate, building_indices))
    var body: Array = [particle.flavour, particle.isAnti, particle.colour, particle.charge,
      particle.mass, particle.size, particle.world_collision_radius(), particle.global_position,
      particle.direction, particle.speed, particle.progress, particle.free_flight,
      particle.flight_cell, particle.magnetic_exit, particle.glass_wait, particle.decay_remaining,
      particle.source_normal, particle.constituents, separating, gates,
      _state_ref(particle.source_building, building_indices),
      _state_ref(particle.source_building, particle_indices),
      _state_ref(particle.emission_source, building_indices),
      _state_ref(particle.held_by, building_indices),
      _state_ref(particle.released_holder, building_indices),
      _state_ref(particle.trapped_by, particle_indices)]
    if particle.flavour == Particle.Flavour.GLUON:
      var gluon := particle as BOSON
      var caught: Array[int] = []
      for captive in gluon.caught: caught.append(_state_ref(captive, particle_indices))
      body.append_array([gluon.trail_points, gluon.tip_stopped, gluon.pull_axis, caught])
    bodies.append(body)
  state.append(bodies)
  return var_to_bytes(state)

func _measure_cycle() -> bool:
  var state := _cycle_state()
  if state.size() > MAX_STATE_BYTES: return false
  var hasher := HashingContext.new()
  hasher.start(HashingContext.HASH_SHA256)
  hasher.update(state)
  var key := hasher.finish().hex_encode()
  if cycle_states.has(key):
    var earlier: Dictionary = cycle_states[key]
    if earlier.state == state and elapsed_ticks > int(earlier.tick):
      measured_grid_ticks = float(elapsed_ticks - int(earlier.tick)) / SimulationGrid.TICKS_PER_STEP
      measured_counts.clear()
      for name in counts:
        measured_counts[name] = counts[name] - earlier.counts.get(name, 0)
      verified_cycle = true
      return true
    return false
  while not cycle_order.is_empty() and (cycle_order.size() >= MAX_CYCLE_STATES or cycle_bytes + state.size() > MAX_STATE_BYTES):
    var removed: String = cycle_order.pop_front()
    cycle_bytes -= cycle_states[removed].state.size()
    cycle_states.erase(removed)
  cycle_states[key] = {"tick": elapsed_ticks, "state": state, "counts": counts.duplicate()}
  cycle_order.append(key)
  cycle_bytes += state.size()
  return false

## Measure an exact state cycle, or a clearly unverified time average.
func advance() -> bool:
  if verified_cycle: return true
  if elapsed_ticks == 0 and cycle_states.is_empty(): _measure_cycle()
  var deadline := Time.get_ticks_usec() + FRAME_BUDGET_USEC
  var midpoint := forecast_ticks >> 1
  while elapsed_ticks < forecast_ticks:
    elapsed_ticks += 1
    shadow.step_simulation(SimulationGrid.TICK)
    for child in shadow.get_children():
      if child is Particle and child.is_queued_for_deletion(): child.free()
    if elapsed_ticks == midpoint: midpoint_counts = counts.duplicate()
    # Sample on the same four-grid-tick phase, including rail motion.
    # The full state (including the clock) must match exactly.
    if elapsed_ticks % TICKS_PER_SIMULATION_STEP == 0:
      if _measure_cycle(): return true
    if Time.get_ticks_usec() >= deadline and elapsed_ticks < forecast_ticks: return false
  measured_grid_ticks = float(forecast_ticks - midpoint) / SimulationGrid.TICKS_PER_STEP
  for name in counts:
    measured_counts[name] = counts[name] - midpoint_counts.get(name, 0)
  return true

func dispose() -> void:
  shadow.queue_free()
  shadow = null
