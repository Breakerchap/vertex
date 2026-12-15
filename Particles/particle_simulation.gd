class_name ParticleSimulation
extends Node2D

signal particle_detected(particle_name: String, detector_id: String)
signal simulation_stepped(steps: float)
signal particle_event(kind: String, at: Vector2)

const PARTICLES = preload("res://Particles/particle_catalog.gd")
const BOSON = preload("res://Particles/Boson/boson.gd")
const W_BOSON = preload("res://Particles/Boson/w_boson.gd")
const HIGGS_BOSON = preload("res://Particles/Boson/higgs_boson.gd")
const LEPTON_FLAVOURS := [Particle.Flavour.ELECTRON, Particle.Flavour.MUON, Particle.Flavour.TAU]
const RAILS = preload("res://Buildings/GridDevices/rail_network.gd")
const EPSILON := 0.000001
# Distinct rays avoid overlapping products at the standard mass-based speeds.
const MIN_PHOTON_ANGLE := PI / 9.0
const MIN_DECAY_ANGLE := PI / 4.0
const SEPARATION_TOLERANCE := SimulationGrid.CELL * 0.0001
# Round Z reflections to a subpixel grid so repeated bounces don't amplify float error.
const REFLECTION_QUANTUM := 1.0 / 2048.0
const W_FIELD_ACCELERATION := 2.0
const MAX_STALLED_MOTION_EVENTS := 32
const MAX_MOTION_EVENTS_PER_TICK := 256
const MAX_ORDERED_EVENTS_PER_TICK := 256
const MAGNETIC_EDGE_TOLERANCE := SimulationGrid.CELL * 0.0001
const QUARK_COLOURS := [Particle.ColourCharge.RED, Particle.ColourCharge.GREEN, Particle.ColourCharge.BLUE]
const ALPHA_CONVERSIONS := {
  Particle.Flavour.UP: Particle.Flavour.DOWN,
  Particle.Flavour.DOWN: Particle.Flavour.UP,
  Particle.Flavour.TOP: Particle.Flavour.BOTTOM,
  Particle.Flavour.BOTTOM: Particle.Flavour.TOP,
  Particle.Flavour.PROTON: Particle.Flavour.NEUTRON,
  Particle.Flavour.NEUTRON: Particle.Flavour.PROTON,
  Particle.Flavour.DELTA_PLUS: Particle.Flavour.DELTA_MINUS,
  Particle.Flavour.DELTA_MINUS: Particle.Flavour.DELTA_PLUS,
  Particle.Flavour.W_PLUS: Particle.Flavour.W_MINUS,
  Particle.Flavour.W_MINUS: Particle.Flavour.W_PLUS,
  Particle.Flavour.Z_BOSON: Particle.Flavour.HIGGS,
  Particle.Flavour.HIGGS: Particle.Flavour.Z_BOSON,
  Particle.Flavour.PION_PLUS: Particle.Flavour.PION_MINUS,
  Particle.Flavour.PION_MINUS: Particle.Flavour.PION_PLUS,
}
const BETA_CONVERSIONS := {
  Particle.Flavour.UP: Particle.Flavour.TOP,
  Particle.Flavour.TOP: Particle.Flavour.UP,
  Particle.Flavour.DOWN: Particle.Flavour.BOTTOM,
  Particle.Flavour.BOTTOM: Particle.Flavour.DOWN,
  Particle.Flavour.PROTON: Particle.Flavour.DELTA_PLUS,
  Particle.Flavour.DELTA_PLUS: Particle.Flavour.PROTON,
  Particle.Flavour.NEUTRON: Particle.Flavour.DELTA_MINUS,
  Particle.Flavour.DELTA_MINUS: Particle.Flavour.NEUTRON,
  Particle.Flavour.W_PLUS: Particle.Flavour.Z_BOSON,
  Particle.Flavour.Z_BOSON: Particle.Flavour.W_PLUS,
  Particle.Flavour.HIGGS: Particle.Flavour.W_MINUS,
  Particle.Flavour.W_MINUS: Particle.Flavour.HIGGS,
}
const DELTA_CONVERSIONS := {
  Particle.Flavour.PROTON: Particle.Flavour.HIGGS,
  Particle.Flavour.HIGGS: Particle.Flavour.PROTON,
  Particle.Flavour.NEUTRON: Particle.Flavour.Z_BOSON,
  Particle.Flavour.Z_BOSON: Particle.Flavour.NEUTRON,
  Particle.Flavour.DELTA_PLUS: Particle.Flavour.W_PLUS,
  Particle.Flavour.W_PLUS: Particle.Flavour.DELTA_PLUS,
  Particle.Flavour.DELTA_MINUS: Particle.Flavour.W_MINUS,
  Particle.Flavour.W_MINUS: Particle.Flavour.DELTA_MINUS,
}


var _pending_time := 0.0
@export var running := true:
  set(value):
    running = value
    set_physics_process(running or _pending_time > EPSILON)
@export_range(0.25, 4.0, 0.25) var simulation_speed := 1.0

var _accumulated_time := 0.0
var _step_phase := 0.0
var _ticks_into_step := 0
# Rail travel is planned at the beginning of each grid tick. The logical
# board stays on exact cell centres; only the canvas transforms interpolate.
var _rail_directions := {}
var _rail_moves := {}
var _rail_arrows := {}
var _rail_plan_ready := false
var _rail_visual_offsets := {}
var level_bounds_enabled := false
var level_bounds: Rect2
# A uniform drift, in tiles per grid tick, independent of particle momentum.
var gravity := Vector2.ZERO
var track_particle_paths := false
# All field queries use one deterministic snapshot per internal simulation update.
var _higgs_centres: Array[Vector2] = []
# Speculative motion is rolled back before committing the earliest event.
var _probing_motion := false
var _probe_devices := {}
var _probe_events: Array[Dictionary] = []
var _probe_device_time := INF
var _probe_leg_start := 0.0
var _probe_leg_duration := 0.0

func _physics_process(delta: float) -> void:
  var tick_duration := 1.0 / float(Engine.physics_ticks_per_second)
  if not running:
    if _pending_time > EPSILON:
      var amount := minf(SimulationGrid.TICK, _pending_time)
      _pending_time = maxf(0.0, _pending_time - amount)
      step_simulation(amount)
    set_physics_process(running or _pending_time > EPSILON)
    return
  _pending_time = 0.0
  _accumulated_time += delta * maxf(get_playback_speed(), 0.0)
  while running and _accumulated_time + EPSILON >= tick_duration:
    _accumulated_time = maxf(0.0, _accumulated_time - tick_duration)
    step_simulation(SimulationGrid.TICK)

func get_playback_speed() -> float:
  return simulation_speed

func set_playback_speed(speed: float) -> void:
  simulation_speed = speed

func request_steps(count: int) -> void:
  running = false
  _accumulated_time = 0.0
  for _index in range(maxi(count, 0)):
    _pending_time += 1.0 - _step_phase if _pending_time <= EPSILON else 1.0
  set_physics_process(_pending_time > EPSILON)

func cancel_pending_steps() -> void:
  _pending_time = 0.0
  _accumulated_time = 0.0
  set_physics_process(running)

func reset_step_clock() -> void:
  _clear_rail_visuals()
  _rail_directions.clear()
  _rail_moves.clear()
  _rail_arrows = {}
  _rail_plan_ready = false
  _step_phase = 0.0
  _ticks_into_step = 0
  _accumulated_time = 0.0

## Update only the rendering transform, never the physics transform or the
## tile lookup. Children (sprites, previews and labels) follow automatically.
func _set_rail_visual_offset(node: Node2D, offset: Vector2) -> void:
  if not is_instance_valid(node) or not node.is_inside_tree(): return
  node.force_update_transform()
  var visual := node.transform
  var parent := node.get_parent() as Node2D
  if parent != null:
    visual.origin += parent.to_local(node.global_position + offset) - node.position
  else:
    visual.origin += offset
  RenderingServer.canvas_item_set_transform(node.get_canvas_item(), visual)

func _clear_rail_visuals() -> void:
  for node in _rail_visual_offsets:
    if is_instance_valid(node): _set_rail_visual_offset(node, Vector2.ZERO)
  _rail_visual_offsets.clear()

func _sync_rail_visuals() -> void:
  if not is_visible_in_tree(): return
  var offsets := {}
  if _step_phase > EPSILON:
    for building in _rail_moves:
      if not is_instance_valid(building): continue
      var target := Vector2(_rail_moves[building]) * SimulationGrid.CELL
      offsets[building] = (target - building.global_position) * _step_phase
    if not offsets.is_empty():
      for particle in _particles():
        if is_instance_valid(particle.held_by) and offsets.has(particle.held_by):
          offsets[particle] = offsets[particle.held_by]
  for node in _rail_visual_offsets:
    if is_instance_valid(node) and not offsets.has(node): _set_rail_visual_offset(node, Vector2.ZERO)
  for node in offsets:
    _set_rail_visual_offset(node, offsets[node])
  _rail_visual_offsets = offsets

## Advance time in simulation steps, resolving contacts at least once per tick.
func step_simulation(steps: float = 1.0) -> void:
  assert(steps >= 0.0, "Simulation time cannot be negative")
  while steps > EPSILON:
    var time := minf(steps, minf(SimulationGrid.TICK, 1.0 - _step_phase))
    _simulate_tick(time)
    steps -= time

func _simulate_tick(time: float) -> void:
  var buildings := _active_descendants("grid_buildings")
  var obstacles := _active_descendants("particle_blockers")
  var tiles := {}
  var rails: Array[Node] = []
  var riders: Array[Node] = []
  for building in buildings:
    match building.get_meta("grid_layer", "building"):
      "rail": rails.append(building)
      "edge_wall": pass
      _:
        riders.append(building)
        tiles[building.global_position] = building

  if not rails.is_empty() and not _rail_plan_ready:
    var plan := RAILS.plan(rails, riders, _rail_directions)
    _rail_moves = plan.moves
    _rail_arrows = plan.arrows
    _rail_plan_ready = true

  for emitter in _active_descendants("particle_emitters"):
    emitter.step_emission(time)
  var particles := _particles()
  _refresh_higgs_centres()
  _apply_w_fields(particles, time)
  # Gluon trail geometry updates on the existing substep cadence, but
  # completed pulls join the chronological contact queue. Ordinary
  # collisions must not revert to the old solver on a gluon board.
  var previously_trapped := {}
  for particle in particles:
    if is_instance_valid(particle.trapped_by): previously_trapped[particle] = true
  var pulls := _advance_gluons(particles, time, obstacles, tiles)
  var paused := {}
  for particle in previously_trapped:
    if not is_instance_valid(particle.trapped_by): paused[particle] = true
  _advance_ordered(time, obstacles, tiles, pulls, paused)
  for particle in _particles():
    if particle.flavour == Particle.Flavour.GLUON or is_instance_valid(particle.trapped_by): continue
    if level_bounds_enabled and not level_bounds.has_point(particle.motion_position()):
      particle_event.emit("exit", particle.motion_position())
      particle.queue_free()

  _step_phase += time
  if _step_phase >= 1.0 - EPSILON:
    _step_phase = 0.0
    _ticks_into_step = (_ticks_into_step + 1) % SimulationGrid.GRID_TICKS_PER_STEP
    if not rails.is_empty():
      RAILS.apply_moves(_rail_moves)
      for particle in _particles():
        if is_instance_valid(particle.held_by):
          particle.global_position = particle.held_by.global_position
          if particle.free_flight: particle.flight_cell = particle.global_position
          if particle.flavour == Particle.Flavour.GLUON:
            (particle as BOSON).record_path([])
      _rail_moves.clear()
      _rail_plan_ready = false
  if not rails.is_empty() or not _rail_visual_offsets.is_empty():
    _sync_rail_visuals()
  simulation_stepped.emit(time / SimulationGrid.GRID_TICKS_PER_STEP)

func _advance_legacy_motion(particles: Array[Particle], time: float, obstacles: Array[Node], tiles: Dictionary, pulled_contacts: Array[Dictionary]) -> void:
  var paths := {}
  var terminal_hits := {}
  for particle in particles:
    for i in range(particle.separating_from.size() - 1, -1, -1):
      var partner := particle.separating_from[i]
      if not is_instance_valid(partner) or not _circles_overlap(particle, partner):
        particle.separating_from.remove_at(i)
  for particle in particles:
    if not particle.is_queued_for_deletion() and particle.flavour != Particle.Flavour.GLUON and not is_instance_valid(particle.trapped_by):
      paths[particle] = _advance_particle(particle, time, obstacles, tiles, terminal_hits)
  var rebounds := _resolve_particle_contacts(particles, paths, terminal_hits, pulled_contacts)
  if track_particle_paths:
    for particle in paths:
      _report_particle_path(particle, paths[particle], rebounds.get(particle, time))
  while true:
    var completed_pulls := _finish_motion(rebounds, terminal_hits, time, obstacles, tiles)
    if completed_pulls.is_empty(): break
    terminal_hits.clear()
    rebounds = _resolve_particle_contacts([], {}, terminal_hits, completed_pulls)

# Mutable devices are journalled on first access during a speculative path.
# No speculative detection or gameplay signal is emitted.
func _probe_device(device: Node, time: float) -> void:
  if not _probing_motion: return
  _probe_device_time = minf(_probe_device_time, time)
  if _probe_devices.has(device): return
  match device.get_meta("device", ""):
    "gate": _probe_devices[device] = ["gate_open", device.gate_open]
    "pusher": _probe_devices[device] = ["push_up", device.push_up]
    "holder": _probe_devices[device] = ["held_particle", device.held_particle]

func _motion_event(kind: String, at: Vector2, time: float) -> void:
  if _probing_motion:
    _probe_events.append({"kind": kind, "at": at, "time": time})
  else:
    particle_event.emit(kind, at)

func _restore_motion_state(particle: Particle, state: Dictionary) -> void:
  particle.free_flight = state.free_flight
  particle.global_position = state.position
  particle.direction = state.direction
  particle.speed = state.speed
  particle.progress = state.progress
  particle.flight_cell = state.flight_cell
  particle.magnetic_exit = state.magnetic_exit
  particle.glass_wait = state.glass_wait
  particle.held_by = state.holder
  particle.released_holder = state.released_holder
  particle.source_building = state.source_building
  particle.emission_source = state.emission_source
  particle.source_normal = state.source_normal
  particle.passed_gates.assign(state.passed_gates)
  particle.update_motion_offset()

func _predict_motion(particles: Array[Particle], time: float, obstacles: Array[Node], tiles: Dictionary) -> Dictionary:
  var paths := {}
  var final_states := {}
  var terminal_hits := {}
  var events: Array[Dictionary] = []
  var device_time := INF
  for particle in particles:
    var before := _motion_state(particle)
    _probe_devices.clear()
    _probe_events.clear()
    _probe_device_time = INF
    _probe_leg_start = 0.0
    _probe_leg_duration = 0.0
    _probing_motion = true
    paths[particle] = _advance_particle(particle, time, obstacles, tiles, terminal_hits)
    _probing_motion = false
    final_states[particle] = _motion_state(particle)
    events.append_array(_probe_events)
    device_time = minf(device_time, _probe_device_time)
    for device in _probe_devices:
      var previous: Array = _probe_devices[device]
      device.set(previous[0], previous[1])
      device.queue_redraw()
    _restore_motion_state(particle, before)
  _probe_devices.clear()
  _probe_events.clear()
  var contacts: Array[Dictionary] = []
  _collect_contacts(particles, paths, contacts)
  contacts.sort_custom(_contact_precedes)
  return {"paths": paths, "states": final_states, "hits": terminal_hits,
    "events": events, "device_time": device_time, "contacts": contacts}

func _relative_pulls(scheduled: Array[Dictionary], elapsed: float) -> Array[Dictionary]:
  var contacts: Array[Dictionary] = []
  for pull in scheduled:
    var contact := pull.duplicate()
    contact.time = maxf(0.0, float(pull.time) - elapsed)
    contacts.append(contact)
  return contacts

func _advance_ordered(time: float, obstacles: Array[Node], tiles: Dictionary, scheduled: Array[Dictionary], paused: Dictionary) -> void:
  var remaining := time
  var iterations := 0
  while remaining > EPSILON:
    var elapsed := time - remaining
    var particles: Array[Particle] = []
    var aging: Array[Particle] = []
    var first_decay := INF
    for particle in _particles():
      if particle.decay_remaining >= 0.0 and not _in_higgs_field(particle.motion_position()):
        aging.append(particle)
        first_decay = minf(first_decay, particle.decay_remaining)
      if particle.flavour != Particle.Flavour.GLUON and not is_instance_valid(particle.trapped_by) and not paused.has(particle):
        particles.append(particle)
    if particles.is_empty() and scheduled.is_empty() and aging.is_empty(): return
    var pulls := _relative_pulls(scheduled, elapsed)
    iterations += 1
    if iterations > MAX_ORDERED_EVENTS_PER_TICK:
      # Retain a bounded fallback for degenerate, zero-time contact chains.
      push_warning("Ordered contact budget exhausted; using legacy substep for the remainder.")
      _age_particles(aging, remaining)
      _advance_legacy_motion(particles, remaining, obstacles, tiles, pulls)
      _expire_particles()
      return
    for particle in particles:
      for i in range(particle.separating_from.size() - 1, -1, -1):
        var partner := particle.separating_from[i]
        if not is_instance_valid(partner) or partner.is_queued_for_deletion() or not _circles_overlap(particle, partner):
          particle.separating_from.remove_at(i)

    var prediction := _predict_motion(particles, remaining, obstacles, tiles)
    var paths: Dictionary = prediction.paths
    var terminal_hits: Dictionary = prediction.hits
    var contacts: Array[Dictionary] = prediction.contacts
    contacts.append_array(pulls)
    contacts.sort_custom(_contact_precedes)
    var device_time: float = prediction.device_time
    var first_contact := INF if contacts.is_empty() else float(contacts[0].time)
    var first_terminal := INF
    for hit in terminal_hits.values():
      first_terminal = minf(first_terminal, float(hit.time))
    var boundary := minf(remaining, minf(first_decay, minf(device_time, minf(first_contact, first_terminal))))
    var touches_device := device_time <= boundary + EPSILON
    var duration := boundary
    # A sweep ending exactly at a boundary can miss it by a floating-point
    # ulp. Allow only a simulation-epsilon tie window for mutable devices.
    if touches_device:
      duration = minf(remaining, maxf(boundary + EPSILON * 2.0, EPSILON * 2.0))

    if not touches_device and boundary >= remaining - EPSILON:
      # Common path: there are no earlier shared-state changes. Commit
      # the cached final motion without integrating all particles twice.
      for particle in particles:
        _restore_motion_state(particle, prediction.states[particle])
      var events: Array[Dictionary] = prediction.events
      events.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.time < b.time)
      for event in events: particle_event.emit(event.kind, event.at)
      duration = remaining
    elif duration > EPSILON:
      # Replay only as far as the first event, in stable particle order.
      # Predictions made against a different gate/holder state are discarded.
      var committed_paths := {}
      var committed_hits := {}
      for particle in particles:
        committed_paths[particle] = _advance_particle(particle, duration, obstacles, tiles, committed_hits)
      if touches_device:
        contacts = []
        _collect_contacts(particles, committed_paths, contacts)
        contacts.append_array(pulls)
        contacts.sort_custom(_contact_precedes)
        paths = committed_paths
        terminal_hits = committed_hits
      else:
        # Retain exact contact coordinates from the full sweep: a shortened
        # sweep may miss a contact by one ulp at its final endpoint.
        var predicted_hits := terminal_hits
        terminal_hits = committed_hits
        for particle in predicted_hits:
          if float(predicted_hits[particle].time) <= boundary + EPSILON and not terminal_hits.has(particle):
            terminal_hits[particle] = predicted_hits[particle]
    else:
      # A contact at time zero must be resolved without advancing the clock.
      duration = 0.0

    var due: Array[Dictionary] = []
    for contact in contacts:
      if float(contact.time) <= duration + EPSILON:
        due.append(contact)
      else:
        break
    _age_particles(aging, duration)
    var redirected := _resolve_particle_contacts(particles, paths, terminal_hits, due, true)
    # The pull's contact coordinates were calculated by the trail phase;
    # release its captives only at that event's actual time.
    for i in range(scheduled.size() - 1, -1, -1):
      if float(scheduled[i].time) <= elapsed + duration + EPSILON: scheduled.remove_at(i)
    if track_particle_paths:
      for particle in paths:
        _report_particle_path(particle, paths[particle], minf(duration, redirected.get(particle, duration)))
    var impacted := terminal_hits.keys()
    impacted.sort_custom(func(a: Particle, b: Particle) -> bool: return terminal_hits[a].time < terminal_hits[b].time)
    var handled_terminal := false
    for particle in impacted:
      if float(terminal_hits[particle].time) > duration + EPSILON: continue
      if not particle.is_queued_for_deletion() and not redirected.has(particle):
        var hit: Dictionary = terminal_hits[particle]
        if hit.target is BOSON:
          var trail := hit.target as BOSON
          if trail.is_queued_for_deletion() or trail.caught.size() >= 2:
            # A simultaneous capture may have filled the trail. Resume
            # from the contact point and let the next event pass it.
            _redirect_particle(particle, hit.at, particle.direction)
          else:
            var captives: Array[Particle] = trail.caught.duplicate()
            captives.append(particle)
            # Preserve the existing coupled pull trajectory, but enqueue
            # any resulting contact instead of resolving it prematurely.
            var pull := _settle_impact(particle, hit, remaining, obstacles, tiles)
            if not pull.is_empty():
              pull.time += elapsed
              scheduled.append(pull)
            elif trail.is_queued_for_deletion():
              for captive in captives:
                if not captive.is_queued_for_deletion() and not is_instance_valid(captive.trapped_by):
                  paused[captive] = true
        else:
          _settle_impact(particle, hit, duration, obstacles, tiles)
        handled_terminal = true
    # A capture at the end of the interval can generate an immediate
    # pull contact; don't defer that event to a future substep.
    var immediate: Array[Dictionary] = []
    for i in range(scheduled.size() - 1, -1, -1):
      if float(scheduled[i].time) <= elapsed + duration + EPSILON:
        var contact := scheduled[i].duplicate()
        contact.time = duration
        immediate.append(contact)
        scheduled.remove_at(i)
    if not immediate.is_empty(): _resolve_particle_contacts([], {}, {}, immediate, true)
    if _expire_particles(): handled_terminal = true
    remaining = maxf(0.0, remaining - duration)
    if duration <= EPSILON and redirected.is_empty() and not handled_terminal:
      # A zero-length sweep with no state change must not loop forever.
      var advance := minf(remaining, EPSILON * 2.0)
      var hits := {}
      for particle in particles:
        if not particle.is_queued_for_deletion() and not is_instance_valid(particle.trapped_by):
          _advance_particle(particle, advance, obstacles, tiles, hits)
      for particle in hits:
        if not particle.is_queued_for_deletion(): _settle_impact(particle, hits[particle], advance, obstacles, tiles)
      remaining = maxf(0.0, remaining - advance)

func _refresh_higgs_centres() -> void:
  _higgs_centres.clear()
  for particle in _particles():
    if particle.flavour == Particle.Flavour.HIGGS:
      _higgs_centres.append(particle.motion_position())

func _in_higgs_field(at: Vector2) -> bool:
  for centre in _higgs_centres:
    if at.distance_squared_to(centre) <= HIGGS_BOSON.FIELD_RADIUS * HIGGS_BOSON.FIELD_RADIUS:
      return true
  return false

func _higgs_contact_suppressed(a: Particle, b: Particle, at_a: Vector2, at_b: Vector2) -> bool:
  # The only exception is a neutrino directly touching a Higgs.
  if (a.flavour == Particle.Flavour.HIGGS and b.is_neutrino()) or (b.flavour == Particle.Flavour.HIGGS and a.is_neutrino()):
    return false
  return _in_higgs_field(at_a) or _in_higgs_field(at_b) or _in_higgs_field((at_a + at_b) * 0.5)

func _age_particles(particles: Array[Particle], duration: float) -> void:
  for particle in particles:
    if not particle.is_queued_for_deletion():
      particle.decay_remaining = maxf(0.0, particle.decay_remaining - duration)

# Called only after committing motion, never from speculative path prediction.
func _expire_particles() -> bool:
  var expired := false
  for particle in _particles():
    if particle.decay_remaining < 0.0 or particle.decay_remaining > EPSILON: continue
    if _in_higgs_field(particle.motion_position()): continue
    var products: Array[Particle] = []
    match particle.flavour:
      Particle.Flavour.TAU:
        products = [PARTICLES.instantiate(Particle.Flavour.MUON, particle.isAnti),
          PARTICLES.instantiate(Particle.Flavour.NEUTRINO, particle.isAnti),
          PARTICLES.instantiate(Particle.Flavour.NEUTRINO, particle.isAnti)]
      Particle.Flavour.TOP:
        products = [PARTICLES.instantiate(Particle.Flavour.UP, false, particle.colour),
          PARTICLES.instantiate(Particle.Flavour.ELECTRON, true)]
      Particle.Flavour.BOTTOM:
        products = [PARTICLES.instantiate(Particle.Flavour.DOWN, false, particle.colour),
          PARTICLES.instantiate(Particle.Flavour.ELECTRON)]
      _:
        particle.decay_remaining = -1.0
        continue
    var at := particle.motion_position()
    var axis := particle.travel_vector().normalized()
    var moving := not is_instance_valid(particle.held_by) and not is_instance_valid(particle.trapped_by) and particle.glass_wait <= EPSILON
    var momentum := axis * particle.speed * _momentum_mass(particle) if moving else Vector2.ZERO
    var holder := particle.held_by
    if is_instance_valid(particle.trapped_by):
      var trail := particle.trapped_by as BOSON
      trail.release_captives()
      trail.prune_captives()
    _consume(particle)
    _launch_decay(products, at, momentum, axis)
    if is_instance_valid(holder):
      for product in products: product.released_holder = holder
    particle_event.emit("fusion", at)
    expired = true
  return expired

func _apply_w_fields(particles: Array[Particle], time: float) -> void:
  var radius := W_BOSON.FIELD_RADIUS
  var centers: Dictionary[Particle, Vector2] = {}
  # Index fields by the cells their radius overlaps. Lists retain the original
  # particle order, so floating point sums and forecast results stay deterministic.
  var field_buckets := {}
  for particle in particles:
    if not particle.is_w_boson(): continue
    var center := particle.motion_position()
    if _in_higgs_field(center): continue
    centers[particle] = center
    var low := Vector2i(((center - Vector2.ONE * radius) / radius).floor())
    var high := Vector2i(((center + Vector2.ONE * radius) / radius).floor())
    for x in range(low.x, high.x + 1):
      for y in range(low.y, high.y + 1):
        var key := Vector2i(x, y)
        if not field_buckets.has(key): field_buckets[key] = []
        field_buckets[key].append(particle)
  if centers.is_empty(): return

  for particle in particles:
    # W fields affect particles, but never the gluon tip or trail.
    if particle.flavour == Particle.Flavour.GLUON or is_instance_valid(particle.held_by) or is_instance_valid(particle.trapped_by) or particle.glass_wait > EPSILON:
      continue
    var at := particle.motion_position()
    if _in_higgs_field(at): continue
    var nearby: Array = field_buckets.get(Vector2i((at / radius).floor()), [])
    if nearby.is_empty(): continue
    var acceleration := Vector2.ZERO
    for field in nearby:
      if field == particle: continue
      var offset := centers[field] - at
      var distance_squared := offset.length_squared()
      if distance_squared <= EPSILON or distance_squared >= radius * radius: continue
      var distance := sqrt(distance_squared)
      var strength := W_FIELD_ACCELERATION if field.flavour == Particle.Flavour.W_PLUS else -W_FIELD_ACCELERATION
      acceleration += offset * (strength * (1.0 - distance / radius) / distance)
    if acceleration.is_zero_approx(): continue
    var velocity := particle.travel_vector().normalized() * particle.speed + acceleration * time
    var was_free := particle.free_flight
    var in_magnet := not particle.magnetic_exit.is_zero_approx()
    var flight_cell := particle.flight_cell if was_free else particle.global_position
    # A massless particle can bend, but cannot be slowed or accelerated.
    if particle.mass == 0.0 and velocity.is_zero_approx():
      velocity = particle.travel_vector().normalized()
      if velocity.is_zero_approx(): velocity = acceleration.normalized()
    particle.speed = particle.limited_speed(velocity.length())
    _redirect_particle(particle, at, velocity)
    # A force changes momentum, not which side of a shared magnetic edge
    # the particle occupies. Preserve its current magnet when converting
    # a grid turn into free flight, just as for an existing free flight.
    if (was_free or in_magnet) and particle.free_flight: particle.flight_cell = flight_cell

func _advance_gluons(particles: Array[Particle], time: float, obstacles: Array[Node], tiles: Dictionary) -> Array[Dictionary]:
  var gluons: Array[BOSON] = []
  var pulls: Array[Dictionary] = []
  for particle in particles:
    if particle.flavour != Particle.Flavour.GLUON: continue
    var gluon := particle as BOSON
    gluon.prune_captives()
    # A field releases existing captives as well as preventing new captures.
    for captive in gluon.caught:
      if _in_higgs_field(captive.motion_position()):
        gluon.release_captives()
        gluon.prune_captives()
        break
    var pull := _pull_captives(gluon, time, obstacles)
    if not pull.is_empty(): pulls.append(pull)
    if not gluon.is_queued_for_deletion(): gluons.append(gluon)
  if gluons.is_empty(): return pulls

  var hits := {}
  for gluon in gluons:
    if gluon.caught.size() == 2: continue
    var path: Array[Dictionary]
    if gluon.tip_stopped:
      var at := gluon.motion_position()
      path = [{"from": at, "to": at, "start": 0.0, "end": time}]
    else:
      path = _advance_particle(gluon, time, obstacles, tiles, hits)

    if track_particle_paths: _report_particle_path(gluon, path, time)
    if hits.has(gluon):
      var hit: Dictionary = hits[gluon]
      if hit.has("edge") or _stops_gluon_tip(hit.target, gluon):
        _redirect_particle(gluon, hit.at, gluon.direction)
        gluon.tip_stopped = true
      else:
        gluon.release_captives()
        _absorb_at_building(gluon, hit)
        continue
    gluon.record_path(path)
  # Only other particle types collide with the updated trails.
  obstacles.append_array(gluons)
  return pulls

func _stops_gluon_tip(target: Node, gluon: BOSON) -> bool:
  return (target is ParticleEmitter or target.get_meta("device", "") in ["wall", "edge_wall"]
    or (target.has_method("accepts") and not target.accepts(gluon)))

func _pull_captives(gluon: BOSON, time: float, obstacles: Array[Node]) -> Dictionary:
  if gluon.caught.size() != 2: return {}
  var captives: Array[Particle] = gluon.caught.duplicate()
  var starts: Array[Vector2] = []
  for particle in captives: starts.append(particle.global_position)
  for captive in captives:
    if _in_higgs_field(captive.motion_position()):
      gluon.release_captives()
      gluon.prune_captives()
      return {}
  var contact := gluon.pull_pair(time)
  for captive in captives:
    if _in_higgs_field(captive.motion_position()):
      gluon.release_captives()
      gluon.prune_captives()
      return {}
  var blocked := false
  for i in range(starts.size()):
    var particle := captives[i]
    var destination := particle.global_position
    var motion := destination - starts[i]
    var earliest := INF
    # Pulls and the initial alignment must obey the same solid geometry as
    # normal motion, even when a bent trail crosses an obstructed corner.
    if not particle.is_neutrino():
      for obstacle in obstacles:
        if obstacle.is_queued_for_deletion() or not _hard_blocker(obstacle): continue
        var hit: Dictionary = obstacle.sweep(starts[i], motion, particle.world_collision_radius())
        if not hit.is_empty(): earliest = minf(earliest, float(hit.fraction))
    if earliest != INF:
      destination = starts[i] + motion * earliest
      particle.global_position = destination
      particle.flight_cell = SimulationGrid.center(destination)
      _consume(particle)
      particle_event.emit("absorption", destination)
      blocked = true
    if track_particle_paths:
      var path: Array[Dictionary] = [{"from": starts[i], "to": destination, "start": 0.0, "end": time}]
      _report_particle_path(particle, path, time)
  if blocked:
    # A broken pull releases any surviving captive instead of leaving it
    # attached to an invalid trail or resolving a contact through the wall.
    gluon.release_captives()
    gluon.queue_free()
    return {}
  return contact

func _report_particle_path(_particle: Particle, _path: Array[Dictionary], _until: float) -> void:
  pass

func _finish_motion(rebounds: Dictionary, terminal_hits: Dictionary, time: float, obstacles: Array[Node], tiles: Dictionary) -> Array[Dictionary]:
  for particle in rebounds:
    if particle.is_queued_for_deletion(): continue
    var from := float(rebounds[particle])
    var path := _advance_particle(particle, time - from, obstacles, tiles, terminal_hits)
    if track_particle_paths: _report_particle_path(particle, path, time - from)
    if terminal_hits.has(particle): terminal_hits[particle].time += from
  var completed_pulls: Array[Dictionary] = []
  var impacted := terminal_hits.keys()
  impacted.sort_custom(func(a: Particle, b: Particle) -> bool: return terminal_hits[a].time < terminal_hits[b].time)
  for particle in impacted:
    if not particle.is_queued_for_deletion():
      var contact := _settle_impact(particle, terminal_hits[particle], time, obstacles, tiles)
      if not contact.is_empty(): completed_pulls.append(contact)
  return completed_pulls

func _motion_state(particle: Particle) -> Dictionary:
  return {"position": particle.global_position, "direction": particle.direction,
    "speed": particle.speed, "progress": particle.progress, "travel": particle.travel_vector(),
    "free_flight": particle.free_flight, "flight_cell": particle.flight_cell,
    "magnetic_exit": particle.magnetic_exit, "glass_wait": particle.glass_wait,
    "held": is_instance_valid(particle.held_by), "holder": particle.held_by,
    "released_holder": particle.released_holder, "source_building": particle.source_building,
    "emission_source": particle.emission_source, "source_normal": particle.source_normal,
    "passed_gates": particle.passed_gates.duplicate()}

func _motion_leg(particle: Particle, leg: Dictionary) -> Dictionary:
  leg.state = _motion_state(particle)
  return leg

func _advance_particle(particle: Particle, time: float, obstacles: Array[Node], tiles: Dictionary, terminal_hits: Dictionary) -> Array[Dictionary]:
  var path: Array[Dictionary] = []
  if not particle.free_flight:
    particle.global_position = SimulationGrid.center(particle.global_position)
  var used := 0.0
  var previous_used := -1.0
  var stalled_events := 0
  # At a shared edge/corner, a magnetic turn can cross another cell boundary
  # without travelling. Do not let the same magnet turn the particle twice
  # at that point (opposing magnets could otherwise loop forever).
  var magnetic_entries := {}
  var magnetic_anchor := particle.motion_position()
  var motion_events := 0
  while time - used > EPSILON:
    var from := particle.motion_position()
    if is_instance_valid(particle.released_holder):
      if from.distance_to(particle.released_holder.global_position) > SimulationGrid.CELL * 0.75:
        particle.released_holder = null
    motion_events += 1
    if motion_events > MAX_MOTION_EVENTS_PER_TICK:
      path.append(_motion_leg(particle, {"from": from, "to": from, "start": used, "end": time}))
      break
    if from.distance_squared_to(magnetic_anchor) > MAGNETIC_EDGE_TOLERANCE * MAGNETIC_EDGE_TOLERANCE:
      magnetic_entries.clear()
      magnetic_anchor = from
    if used - previous_used <= EPSILON:
      stalled_events += 1
      if stalled_events >= MAX_STALLED_MOTION_EVENTS:
        # Last-resort guard for degenerate geometry; finish the tick at rest
        # without discarding the particle or changing its momentum.
        path.append(_motion_leg(particle, {"from": from, "to": from, "start": used, "end": time}))
        break
    else:
      stalled_events = 0
    previous_used = used
    var held := is_instance_valid(particle.held_by)
    if held or particle.glass_wait > EPSILON or particle.speed <= EPSILON or particle.direction.is_zero_approx():
      _probe_leg_start = used
      _probe_leg_duration = 0.0
      var trap := _world_impact(particle, from, Vector2.ZERO, obstacles)
      if not trap.is_empty():
        trap.time = used
        terminal_hits[particle] = trap
        path.append(_motion_leg(particle, {"from": from, "to": from, "start": used, "end": used}))
        return path
    if particle.glass_wait > EPSILON:
      var wait := minf(time - used, particle.glass_wait)
      path.append(_motion_leg(particle, {"from": from, "to": from, "start": used, "end": used + wait}))
      particle.glass_wait -= wait
      used += wait
      continue
    # Drift moves the actual swept hitbox off its original grid lane. Preserve
    # the intrinsic heading and speed; gravity is added once to each motion leg.
    var drifting := not gravity.is_zero_approx()
    if drifting and not held and not particle.free_flight:
      var heading := particle.travel_vector().normalized()
      particle.free_flight = true
      particle.global_position = from
      particle.flight_cell = SimulationGrid.center(from)
      particle.progress = 0.0
      particle.magnetic_exit = Vector2.ZERO
      particle.direction = heading
    var in_higgs := _in_higgs_field(from)
    var pace := 0.0 if held else (0.5 if in_higgs and particle.speed > EPSILON else particle.speed)
    if held or (not drifting and (pace <= EPSILON or particle.direction.is_zero_approx())):
      path.append(_motion_leg(particle, {"from": from, "to": from, "start": used, "end": time}))
      break

    var in_field := not particle.magnetic_exit.is_zero_approx()
    var destination := SimulationGrid.center(particle.global_position + particle.direction * SimulationGrid.CELL)
    var segment_end := 1.0
    if not particle.free_flight and not in_field and particle.charge != 0 and particle.progress <= 0.5 + EPSILON:
      var field = tiles.get(destination)
      if field != null and field.is_in_group("magnetic_fields"):
        if particle.progress >= 0.5 - EPSILON:
          particle.global_position = destination
          particle.magnetic_exit = field.exit_heading(particle.direction, particle.charge)
          particle.progress = 0.0
          _motion_event("field", from, used)
          continue
        segment_end = 0.5

    var travel := particle.travel_vector()
    var progress_per_tick := 0.0 if travel.is_zero_approx() else pace * SimulationGrid.CELL / travel.length()
    var velocity := travel.normalized() * pace
    var drift_velocity := velocity + gravity
    if in_higgs and not drift_velocity.is_zero_approx():
      drift_velocity = drift_velocity.normalized() * 0.5
    if drifting and drift_velocity.is_zero_approx():
      path.append(_motion_leg(particle, {"from": from, "to": from, "start": used, "end": time, "velocity": velocity}))
      break
    var duration := time - used
    var flight_edges := Vector2.INF
    var flight_boundary := INF
    var flight_direction := drift_velocity if drifting else particle.direction
    if particle.free_flight:
      var world_velocity := drift_velocity * SimulationGrid.CELL if drifting else particle.direction * (pace * SimulationGrid.CELL)
      flight_edges = _flight_edges(particle, world_velocity)
      flight_boundary = minf(flight_edges.x, flight_edges.y)
      duration = minf(time - used, flight_boundary)
    else:
      duration = minf(time - used, (segment_end - particle.progress) / progress_per_tick)
    var motion := drift_velocity * (SimulationGrid.CELL * duration) if drifting else travel * (progress_per_tick * duration)
    _probe_leg_start = used
    _probe_leg_duration = duration
    var hit := _world_impact(particle, from, motion, obstacles)
    if not hit.is_empty():
      var hit_time: float = duration * hit.fraction
      var travelled := motion * float(hit.fraction)
      var point := from + travelled
      if hit.reflective and particle.flavour == Particle.Flavour.Z_BOSON:
        hit_time = clampf(snappedf(used + hit_time, REFLECTION_QUANTUM) - used,
          minf(hit_time, EPSILON), time - used)
      path.append(_motion_leg(particle, {"from": from, "to": point, "motion": travelled,
        "start": used, "end": used + hit_time, "velocity": velocity}))
      if not hit.reflective:
        hit.time = used + hit_time
        terminal_hits[particle] = hit
        return path
      _reflect_particle(particle, point, hit, particle.direction)
      used += hit_time
      # A reflector can hold a particle against its face when the constant
      # drift overwhelms the outward heading. Avoid a zero-time bounce loop.
      if drifting and (particle.direction.normalized() * particle.speed + gravity).dot(hit.normal) < -EPSILON:
        var resting_at := particle.motion_position()
        path.append(_motion_leg(particle, {"from": resting_at, "to": resting_at, "start": used, "end": time}))
        break
      continue

    path.append(_motion_leg(particle, {"from": from, "to": from + motion, "motion": motion,
      "start": used, "end": used + duration, "velocity": velocity}))
    used += duration
    if particle.free_flight:
      particle.global_position = from + motion
      if duration >= flight_boundary:
        var crossed := Vector2(float(duration >= flight_edges.x), float(duration >= flight_edges.y))
        var crossed_edge := particle.flight_cell + flight_direction.sign() * (SimulationGrid.CELL * 0.5)
        # Pin crossed coordinates to the actual edge instead of retaining
        # rounding error from integrating the travel vector.
        if crossed.x != 0.0: particle.global_position.x = crossed_edge.x
        if crossed.y != 0.0: particle.global_position.y = crossed_edge.y
        particle.flight_cell = SimulationGrid.center(particle.flight_cell + crossed * flight_direction.sign() * SimulationGrid.CELL)
        particle.source_building = null
        # The emitter exemption ends when the particle clears its hitbox,
        # or immediately if its direction turns back into the emitter.
        # Leaving a cell can happen while an off-grid particle still overlaps its gate.
        for i in range(particle.passed_gates.size() - 1, -1, -1):
          var gate := particle.passed_gates[i] as Node2D
          if not is_instance_valid(gate) or particle.global_position.distance_to(gate.global_position) > SimulationGrid.CELL + particle.world_collision_radius():
            particle.passed_gates.remove_at(i)
        var allow_magnetic_turn := not magnetic_entries.has(particle.flight_cell)
        var entered = tiles.get(particle.flight_cell)
        if entered != null and entered.is_in_group("magnetic_fields") and particle.charge != 0:
          magnetic_entries[particle.flight_cell] = true
        var terminal_hit := _enter_tile(particle, tiles, obstacles, path, used, allow_magnetic_turn)
        if not terminal_hit.is_empty():
          terminal_hit.time = used
          terminal_hits[particle] = terminal_hit
          return path
      continue
    particle.progress += progress_per_tick * duration
    if in_field and particle.progress >= 1.0 - EPSILON:
      particle.direction = particle.magnetic_exit
      particle.magnetic_exit = Vector2.ZERO
      # The exit is already half a tile along the outbound grid line.
      particle.progress = 0.5
      particle.source_building = null
      particle.emission_source = null
      particle.passed_gates.clear()
    elif particle.progress >= 1.0 - EPSILON:
      particle.global_position = destination
      particle.progress = 0.0
      particle.source_building = null
      particle.emission_source = null
      particle.passed_gates.clear()
      var terminal_hit := _enter_tile(particle, tiles, obstacles, path, used)
      if not terminal_hit.is_empty():
        terminal_hit.time = used
        terminal_hits[particle] = terminal_hit
        return path
  particle.update_motion_offset()
  return path

func _flight_edges(particle: Particle, velocity: Vector2) -> Vector2:
  var edge := particle.flight_cell + velocity.sign() * (SimulationGrid.CELL * 0.5)
  var distance := edge - particle.global_position
  # Treat numerical noise at a boundary as zero travel. This lets the
  # magnetic-entry guard resolve a shared-edge/corner cycle in one tick.
  if absf(distance.x) <= MAGNETIC_EDGE_TOLERANCE: distance.x = 0.0
  if absf(distance.y) <= MAGNETIC_EDGE_TOLERANCE: distance.y = 0.0
  var across_x := INF if absf(velocity.x) <= EPSILON else maxf(0.0, distance.x / velocity.x)
  var across_y := INF if absf(velocity.y) <= EPSILON else maxf(0.0, distance.y / velocity.y)
  return Vector2(across_x, across_y)

func _is_grid_heading(travel: Vector2) -> bool:
  return travel.normalized().is_equal_approx(SimulationGrid.heading(travel).normalized())

func _hard_blocker(obstacle: Node) -> bool:
  return obstacle is ParticleEmitter or obstacle.get_meta("device", "") in ["wall", "edge_wall"]

func _world_impact(particle: Particle, from: Vector2, motion: Vector2, obstacles: Array[Node]) -> Dictionary:
  var hits_buildings := not particle.is_neutrino() and not motion.is_zero_approx()
  var z_boson := particle.flavour == Particle.Flavour.Z_BOSON
  var edge := _gluon_edge_impact(from, motion) if particle.flavour == Particle.Flavour.GLUON else {}
  while true:
    var hit := {}
    var target: Node
    for obstacle in obstacles:
      if obstacle == particle or obstacle.is_queued_for_deletion(): continue
      if obstacle == particle.emission_source:
        # Only the initial outward journey may overlap its source emitter.
        # Once clear, or once redirected back inward, it is a normal blocker.
        var offset: Vector2 = from - obstacle.global_position
        if offset.dot(motion) >= -EPSILON and not obstacle.sweep(from, Vector2.ZERO, particle.world_collision_radius()).is_empty():
          continue
        particle.emission_source = null
      var candidate: Dictionary
      if _hard_blocker(obstacle) and not particle.is_neutrino() and particle.flavour != Particle.Flavour.GLUON:
        # A product or reflected particle already inside a solid body must
        # be destroyed, even if it is stationary or normally reflects.
        if not obstacle.sweep(from, Vector2.ZERO, 0.0).is_empty():
          candidate = {"fraction": 0.0, "reflective": false, "allow_z_reflection": false}
      if not candidate.is_empty():
        pass
      elif obstacle == particle.source_building and motion.dot(particle.source_normal) > EPSILON:
        continue
      elif obstacle is BOSON:
        if particle.flavour == Particle.Flavour.HIGGS: continue
        candidate = obstacle.sweep_trail(particle, from, motion)
        if not candidate.is_empty() and _in_higgs_field(from + motion * float(candidate.fraction)):
          continue
      elif not hits_buildings:
        # Neutrinos ignore buildings except detectors which accept them.
        if not particle.is_neutrino() or motion.is_zero_approx() or not obstacle.has_method("accepts") or not obstacle.accepts(particle):
          continue
        candidate = obstacle.sweep(from, motion, particle.world_collision_radius())
      elif obstacle.has_method("sweep_for"):
        candidate = obstacle.sweep_for(particle, from, motion)
      else:
        candidate = obstacle.sweep(from, motion, particle.world_collision_radius())
      if candidate.is_empty(): continue
      if z_boson and candidate.get("allow_z_reflection", true):
        candidate.reflective = not obstacle.has_method("accepts") or not obstacle.accepts(particle)
      if candidate.reflective and motion.dot(candidate.normal) >= 0.0: continue
      if hit.is_empty() or candidate.fraction < hit.fraction:
        hit = candidate
        target = obstacle
    if hit.is_empty() or (not edge.is_empty() and edge.fraction < hit.fraction): return edge
    var at := from + motion * float(hit.fraction)
    if target.get_meta("device", "") == "gate":
      _probe_device(target, _probe_leg_start + _probe_leg_duration * float(hit.fraction))
      if target.hit_gate(particle, from, motion): continue
    hit.target = target
    hit.at = at
    if hit.reflective:
      _motion_event("reflection", at, _probe_leg_start + _probe_leg_duration * float(hit.fraction))
    return hit
  return {}

func _gluon_edge_impact(from: Vector2, motion: Vector2) -> Dictionary:
  if not level_bounds_enabled or motion.is_zero_approx() or level_bounds.has_point(from + motion):
    return {}
  var edge := level_bounds.grow(-0.001)
  var corner := Vector2(edge.end.x if motion.x > 0.0 else edge.position.x,
    edge.end.y if motion.y > 0.0 else edge.position.y)
  var distance := corner - from
  var x := INF if is_zero_approx(motion.x) else distance.x / motion.x
  var y := INF if is_zero_approx(motion.y) else distance.y / motion.y
  var fraction := clampf(minf(x, y), 0.0, 1.0)
  return {"fraction": fraction, "at": from + motion * fraction, "edge": true, "reflective": false}

func _settle_impact(particle: Particle, hit: Dictionary, time: float, obstacles: Array[Node], tiles: Dictionary) -> Dictionary:
  var elapsed := 0.0
  while not hit.is_empty():
    if hit.get("activate_pusher", false):
      hit.target.next_push()
    if not hit.target is BOSON:
      _absorb_at_building(particle, hit)
      return {}
    var gluon := hit.target as BOSON
    elapsed += float(hit.time)
    if not gluon.is_queued_for_deletion() and gluon.caught.size() < 2:
      _redirect_particle(particle, hit.at, particle.direction)
      _release_holder(gluon)
      gluon.trap(particle)
      var contact := _pull_captives(gluon, maxf(0.0, time - elapsed), obstacles)
      if not contact.is_empty(): contact.time += elapsed
      return contact
    if not particle.motion_position().is_equal_approx(hit.at):
      _redirect_particle(particle, hit.at, particle.direction)
    var next_hit := {}
    var path := _advance_particle(particle, time - elapsed, obstacles, tiles, next_hit)
    if track_particle_paths: _report_particle_path(particle, path, time - elapsed)
    hit = next_hit.get(particle, {})
  return {}

func _reflect_particle(particle: Particle, at: Vector2, hit: Dictionary, incoming: Vector2) -> void:
  var heading := incoming.bounce(hit.normal)
  # Drift can carry a particle into a face even when its own heading is
  # outward. Do not reverse that outward momentum again.
  if not gravity.is_zero_approx() and incoming.dot(hit.normal) >= 0.0: heading = incoming
  # A centred grid beam should leave a reflector on an exact grid heading,
  # not become off-grid due to floating-point error in the intersection.
  if hit.target is ParticleReflector:
    var centre: Vector2 = hit.target.global_position
    if at.distance_squared_to(centre) <= 0.001 * 0.001 and _is_grid_heading(incoming):
      at = centre
      heading = SimulationGrid.heading(heading)
  if particle.flavour == Particle.Flavour.Z_BOSON:
    _redirect_reflection(particle, at, heading)
  else:
    _redirect_particle(particle, at, heading)
  # A reflection exempts only its outgoing path, not a later return.
  particle.source_building = hit.target
  particle.source_normal = hit.normal
  if is_instance_valid(particle.emission_source):
    var offset: Vector2 = at - particle.emission_source.global_position
    if offset.dot(heading) < -EPSILON:
      particle.emission_source = null
  particle.passed_gates.clear()

func _absorb_at_building(particle: Particle, hit: Dictionary) -> void:
  if hit.target.has_method("accepts") and hit.target.accepts(particle):
    particle_event.emit("detection", hit.at)
    particle_detected.emit(particle.level_particle_name(), str(hit.target.get_meta("detector_id", "")))
  else:
    particle_event.emit("absorption", hit.at)
  particle.queue_free()

func _enter_tile(particle: Particle, tiles: Dictionary, obstacles: Array[Node], path: Array[Dictionary], time: float, allow_magnetic_turn := true) -> Dictionary:
  var at := particle.flight_cell if particle.free_flight else particle.global_position
  var tile = tiles.get(at)
  if tile == null: return {}
  var device: String = tile.get_meta("device", "")
  if particle.is_neutrino() and device not in ["glass", "holder"]: return {}
  if device == "pusher":
    if particle.flavour == Particle.Flavour.PHOTON:
      return {"target": tile, "at": particle.motion_position(), "activate_pusher": true}
    var pushed_from := {}
    while device == "pusher" and not pushed_from.has(tile):
      _probe_device(tile, time)
      var shift: Vector2 = tile.next_push()
      var from := particle.global_position
      _probe_leg_start = time
      _probe_leg_duration = 0.0
      var hit := _world_impact(particle, from, shift, obstacles)
      var motion := shift * float(hit.get("fraction", 1.0))
      # Sweep the push at the entry time while keeping the incoming momentum.
      path.append(_motion_leg(particle, {"from": from, "to": from + motion, "motion": motion, "start": time, "end": time,
        "velocity": particle.direction.normalized() * particle.speed, "push": pushed_from.size(), "pusher": tile}))
      if not hit.is_empty():
        path.back().push_end = true
        if not hit.reflective: return hit
        _reflect_particle(particle, hit.at, hit, shift)
        return {}
      pushed_from[tile] = true
      particle.global_position += shift
      at = SimulationGrid.center(at + shift)
      if particle.free_flight: particle.flight_cell = at
      tile = tiles.get(at)
      device = "" if tile == null else tile.get_meta("device", "")
    path.back().push_end = true
    if tile == null: return {}
    allow_magnetic_turn = true
  if allow_magnetic_turn and tile.is_in_group("magnetic_fields") and particle.charge != 0:
    # A redirected particle can still be travelling along an exact grid lane.
    # Turning it immediately at the entry edge would leave it half a cell
    # off the outbound lane. Resume the normal edge-to-edge magnetic turn
    # when the actual entry point and heading match that grid path.
    var heading := SimulationGrid.heading(particle.direction)
    var entry := at - heading * (SimulationGrid.CELL * 0.5)
    if gravity.is_zero_approx() and particle.free_flight and _is_grid_heading(particle.direction) and particle.global_position.distance_to(entry) <= MAGNETIC_EDGE_TOLERANCE:
      particle.free_flight = false
      particle.global_position = at
      particle.direction = heading
      particle.progress = 0.0
      particle.magnetic_exit = tile.exit_heading(heading, particle.charge)
      _motion_event("field", entry, time)
    else:
      # Genuine off-grid trajectories retain their exact position and angle.
      particle.direction = tile.exit_heading(particle.direction, particle.charge, particle.free_flight)
      _motion_event("field", particle.global_position, time)
  match device:
    "glass":
      if particle.passes_glass() and particle.speed > EPSILON:
        particle.glass_wait = 1.0
    "holder":
      if tile == particle.released_holder: return {}
      if not is_instance_valid(tile.held_particle) or tile.held_particle.is_queued_for_deletion():
        _probe_device(tile, time)
        tile.held_particle = particle
        particle.held_by = tile
        particle.global_position = tile.global_position
  return {}

# Broad phase: hash every swept segment's radius-expanded AABB into grid
# cells. Including all legs (pushes, bounces, waits) avoids missing contacts
# even if a particle crosses a bucket boundary between samples.
func _candidate_pairs(particles: Array[Particle], paths: Dictionary) -> Array[Vector2i]:
  var buckets := {}
  for i in range(particles.size()):
    var particle := particles[i]
    if not paths.has(particle): continue
    var radius := particle.world_collision_radius()
    var cells := {}
    for leg in paths[particle]:
      var bounds := Rect2(leg.from, Vector2.ZERO).expand(leg.to).grow(radius + EPSILON)
      var low := Vector2i((bounds.position / SimulationGrid.CELL).floor())
      var high := Vector2i((bounds.end / SimulationGrid.CELL).floor())
      for x in range(low.x, high.x + 1):
        for y in range(low.y, high.y + 1):
          cells[Vector2i(x, y)] = true
    for cell in cells:
      if not buckets.has(cell): buckets[cell] = []
      buckets[cell].append(i)
  var seen := {}
  for bucket in buckets.values():
    var ordinary: Array[int] = []
    var neutrinos: Array[int] = []
    var w_bosons: Array[int] = []
    for i in bucket:
      if particles[i].is_w_boson():
        w_bosons.append(i)
      else:
        ordinary.append(i)
        if particles[i].is_neutrino(): neutrinos.append(i)
    # Preserve the earlier optimization for dense W fields: W/W and
    # W/non-neutrino pairs cannot produce a solid particle contact.
    for index in range(ordinary.size()):
      var i := ordinary[index]
      for next in range(index + 1, ordinary.size()):
        var j := ordinary[next]
        if _passes_through(particles[i], particles[j]): continue
        seen[Vector2i(i, j)] = true
    for i in w_bosons:
      for j in neutrinos:
        seen[Vector2i(mini(i, j), maxi(i, j))] = true
  var pairs: Array[Vector2i] = []
  pairs.assign(seen.keys())
  # The narrow phase must see the same stable pair order as the old loop,
  # regardless of which bucket produced a candidate first.
  pairs.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x < b.x or (a.x == b.x and a.y < b.y))
  return pairs

func _collect_contacts(particles: Array[Particle], paths: Dictionary, contacts: Array[Dictionary]) -> void:
  for pair in _candidate_pairs(particles, paths):
    var a := particles[pair.x]
    var b := particles[pair.y]
    if b in a.separating_from or _passes_through(a, b): continue
    var contact := _first_contact(a, b, paths[a], paths[b])
    if not contact.is_empty():
      contact.a = a
      contact.b = b
      contact.pair_order = pair
      contacts.append(contact)

func _resolve_particle_contacts(particles: Array[Particle], paths: Dictionary, terminal_hits: Dictionary,
    contacts: Array[Dictionary], precomputed := false) -> Dictionary:
  if not precomputed: _collect_contacts(particles, paths, contacts)
  contacts.sort_custom(_contact_precedes)
  var redirected := {}
  var push_contacts: Array[Dictionary] = []
  for contact in contacts:
    var a: Particle = contact.a
    var b: Particle = contact.b
    if a.is_queued_for_deletion() or b.is_queued_for_deletion() or redirected.has(a) or redirected.has(b):
      continue
    if contact.has("push_fraction"):
      push_contacts.append(contact)
    var pulled := contact.has("gluon")
    if pulled:
      contact.gluon.release_captives()
      contact.gluon.queue_free()
      redirected[a] = contact.time
      redirected[b] = contact.time
      particle_event.emit("annihilation", contact.at)
      if _passes_through(a, b): continue
    if _higgs_contact_suppressed(a, b, contact.at_a, contact.at_b): continue
    if (a.flavour == Particle.Flavour.Z_BOSON or b.flavour == Particle.Flavour.Z_BOSON) and not (a.is_neutrino() or b.is_neutrino()):
      _bounce(a, b, contact)
      var reflection_time: float = contact.get("reflection_time", contact.time)
      redirected[a] = reflection_time
      redirected[b] = reflection_time
      terminal_hits.erase(a)
      terminal_hits.erase(b)
      continue
    if _neutrino_reaction(a, b, contact, redirected, terminal_hits) or _muon_reaction(a, b, contact):
      if a.is_queued_for_deletion(): redirected[a] = contact.time
      if b.is_queued_for_deletion(): redirected[b] = contact.time
      continue
    if a.flavour == Particle.Flavour.ELECTRON and b.flavour == Particle.Flavour.ELECTRON:
      _pair_reaction(a, b, contact, Particle.Flavour.PHOTON)
      redirected[a] = contact.time
      redirected[b] = contact.time
      continue
    var photon := a if a.flavour == Particle.Flavour.PHOTON else b
    var other := b if photon == a else a
    if photon.flavour == Particle.Flavour.PHOTON and other.is_quark():
      var leg: Dictionary = contact.get("leg_a" if other == a else "leg_b", {})
      var at: Vector2 = contact.at_a if other == a else contact.at_b
      var velocity: Vector2 = contact.velocity_a if other == a else contact.velocity_b
      var colour: Particle.ColourCharge = QUARK_COLOURS[(QUARK_COLOURS.find(other.colour) + 1) % QUARK_COLOURS.size()]
      var product := PARTICLES.instantiate(other.flavour, false, colour)
      product.decay_remaining = other.decay_remaining
      _replace_particle(photon, other, product, at, velocity, leg, contact.get("leg_b" if other == a else "leg_a", {}), contact.time)
      redirected[product] = contact.time
      redirected[a] = contact.time
      redirected[b] = contact.time
      continue
    if photon.flavour == Particle.Flavour.PHOTON and other.is_pion():
      var axis := _reaction_axis(contact) * (1.0 if photon == a else -1.0)
      _split_pion(other, photon, contact.at, _combined_momentum(a, b, contact), axis)
      redirected[a] = contact.time
      redirected[b] = contact.time
      continue
    # A three-colour baryon contact takes priority over a two-quark
    # exchange, regardless of which of its pairs was processed first.
    if _can_bind(a, b) or _distinct_quarks(a, b):
      var participants: Array[Particle] = [a, b]
      var momentum := _combined_momentum(a, b, contact)
      if not pulled and _distinct_quarks(a, b) and paths.has(a) and paths.has(b):
        for c in particles:
          if c == a or c == b or not paths.has(c) or c.is_queued_for_deletion() or redirected.has(c): continue
          if not _distinct_quarks(a, c) or not _distinct_quarks(b, c): continue
          var leg := _touching_leg(c, paths[c], a, paths[a], b, paths[b], contact.time)
          if not leg.is_empty() and not _in_higgs_field(_position_on_leg(leg, contact.time)):
            participants.append(c)
            momentum += _momentum_mass(c) * _leg_velocity(leg)
            break
      # Heavy quarks can complete a baryon, but never create a pion by
      # themselves. Without a third colour, keep the existing pair rules.
      if participants.size() == 3 or _can_bind(a, b):
        _bind_quarks(participants, contact.at, momentum, _reaction_axis(contact))
        for participant in participants: redirected[participant] = contact.time
        continue
    if _quark_exchange(a, b, contact, redirected):
      redirected[a] = contact.time
      redirected[b] = contact.time
      continue
    if a.mass == b.mass:
      _bounce(a, b, contact)
      redirected[a] = contact.time
      redirected[b] = contact.time
      terminal_hits.erase(a)
      terminal_hits.erase(b)
      continue

    var lighter := a if a.mass < b.mass else b
    # The surviving particle keeps its complete precomputed motion and
    # building state, including any later building impact in this tick.
    _consume(lighter)
    redirected[lighter] = contact.time
    particle_event.emit("absorption", contact.at)
  for contact in push_contacts:
    if redirected.get(contact.a, -1.0) == contact.time:
      _truncate_push(paths[contact.a], contact.get("push_a", {}), contact.at_a)
    if redirected.get(contact.b, -1.0) == contact.time:
      _truncate_push(paths[contact.b], contact.get("push_b", {}), contact.at_b)
  return redirected

func _passes_through(a: Particle, b: Particle) -> bool:
  if a.flavour == Particle.Flavour.HIGGS: return not b.is_neutrino()
  if b.flavour == Particle.Flavour.HIGGS: return not a.is_neutrino()
  if a.is_neutrino() and b.is_neutrino(): return a.level_particle_name() == b.level_particle_name()
  if a.is_w_boson(): return not b.is_neutrino()
  if b.is_w_boson(): return not a.is_neutrino()
  if a.is_quark() and b.is_quark(): return a.colour == b.colour
  if a.flavour == Particle.Flavour.PHOTON:
    return b.flavour == Particle.Flavour.PHOTON or b.is_neutrino()
  if b.flavour == Particle.Flavour.PHOTON:
    return a.is_neutrino()
  return a.flavour == Particle.Flavour.ELECTRON and b.flavour == Particle.Flavour.ELECTRON and a.isAnti == b.isAnti

# Heavy quarks exchange up/down-type flavour within their own generation.
# Same-colour pairs keep their existing collision rules.
func _quark_exchange(a: Particle, b: Particle, contact: Dictionary, redirected: Dictionary) -> bool:
  if not a.is_quark() or not b.is_quark() or a.colour == b.colour: return false
  if a.is_light_quark() and b.is_light_quark(): return false
  var a_up_type := a.flavour in [Particle.Flavour.UP, Particle.Flavour.TOP]
  var b_up_type := b.flavour in [Particle.Flavour.UP, Particle.Flavour.TOP]
  if a_up_type == b_up_type: return false
  var first := _exchange_quark_product(a, contact.at_a, contact.velocity_a, contact.get("leg_a", {}), contact.time)
  var second := _exchange_quark_product(b, contact.at_b, contact.velocity_b, contact.get("leg_b", {}), contact.time)
  # The products travel through each other rather than exchanging repeatedly
  # while their hitboxes still overlap.
  _keep_separating(first, second)
  redirected[first] = contact.time
  redirected[second] = contact.time
  particle_event.emit("fusion", contact.at)
  return true

func _exchange_quark_product(original: Particle, at: Vector2, velocity: Vector2, leg: Dictionary, time: float) -> Particle:
  var flavour := original.flavour
  match flavour:
    Particle.Flavour.UP: flavour = Particle.Flavour.DOWN
    Particle.Flavour.DOWN: flavour = Particle.Flavour.UP
    Particle.Flavour.TOP: flavour = Particle.Flavour.BOTTOM
    Particle.Flavour.BOTTOM: flavour = Particle.Flavour.TOP
  var product := PARTICLES.instantiate(flavour, false, original.colour)
  product.decay_remaining = original.decay_remaining
  var released := _contact_holder(original, leg)
  _consume(original)
  _launch_conversion(product, at, velocity, leg, time)
  if is_instance_valid(released): product.released_holder = released
  return product

func _distinct_quarks(a: Particle, b: Particle) -> bool:
  return a.is_quark() and b.is_quark() \
    and a.colour in QUARK_COLOURS and b.colour in QUARK_COLOURS and a.colour != b.colour

func _can_bind(a: Particle, b: Particle) -> bool:
  if b.is_quark() and a.is_pion(): return _can_bind(b, a)
  if not a.is_quark() or a.colour not in QUARK_COLOURS: return false
  if b.is_pion():
    # An existing pion already represents two light quarks. A heavy quark
    # may supply the missing colour and decay as part of baryon formation.
    if b.constituents.size() != 2: return false
    var first := b.constituents[0].y
    var second := b.constituents[1].y
    return first in QUARK_COLOURS and second in QUARK_COLOURS \
      and first != second and a.colour != first and a.colour != second
  return a.is_light_quark() and b.is_light_quark() and _distinct_quarks(a, b)

func _circles_overlap(a: Particle, b: Particle) -> bool:
  # Only used to release the temporary separation exemption. A rounded
  # contact point can land just outside the mathematical hitbox; do not
  # immediately re-enable collisions between newly exchanged quarks.
  var radius := a.world_collision_radius() + b.world_collision_radius() + SEPARATION_TOLERANCE
  return a.motion_position().distance_squared_to(b.motion_position()) <= radius * radius

func _leg_velocity(leg: Dictionary) -> Vector2:
  return leg.get("velocity", Vector2.ZERO)

func _momentum_mass(particle: Particle) -> float:
  # Effective mass for elastic bounces and product-velocity calculations.
  # Keep massless divisors nonzero; incoming reaction momentum is separate.
  return particle.mass if particle.mass > 0.0 else 1.0

func _incoming_momentum(particle: Particle, velocity: Vector2) -> Vector2:
  # All three neutrino variants are massless catalysts in Vertex's reaction rules.
  # They supply no momentum, but still travel, reflect and respond to fields.
  if particle.is_neutrino(): return Vector2.ZERO
  return _momentum_mass(particle) * velocity

func _combined_momentum(a: Particle, b: Particle, contact: Dictionary) -> Vector2:
  return _incoming_momentum(a, contact.velocity_a) + _incoming_momentum(b, contact.velocity_b)

func _reaction_axis(contact: Dictionary) -> Vector2:
  var relative: Vector2 = contact.velocity_a - contact.velocity_b
  if not relative.is_zero_approx(): return relative.normalized()
  var separation: Vector2 = contact.get("separation", Vector2.ZERO)
  if separation.is_zero_approx():
    separation = contact.get("at_a", Vector2.ZERO) - contact.get("at_b", Vector2.ZERO)
  return separation.normalized()

func _contact_precedes(a: Dictionary, b: Dictionary) -> bool:
  if a.time != b.time: return a.time < b.time
  if a.get("push", -1) != b.get("push", -1): return a.get("push", -1) < b.get("push", -1)
  if a.get("push_fraction", -1.0) != b.get("push_fraction", -1.0): return a.get("push_fraction", -1.0) < b.get("push_fraction", -1.0)
  var first: Vector2i = a.get("pair_order", Vector2i(-1, -1))
  var second: Vector2i = b.get("pair_order", Vector2i(-1, -1))
  return first.x < second.x or (first.x == second.x and first.y < second.y)

func _first_contact(a: Particle, b: Particle, a_path: Array, b_path: Array) -> Dictionary:
  var radius := a.world_collision_radius() + b.world_collision_radius()
  for leg_a in a_path:
    for leg_b in b_path:
      var start := maxf(leg_a.start, leg_b.start)
      var end := minf(leg_a.end, leg_b.end)
      if end < start: continue
      var push_a: bool = leg_a.has("push")
      var push_b: bool = leg_b.has("push")
      # Sweep simultaneous pushes in order. A shorter chain stays at its
      # final point while the other particle completes its remaining pushes.
      var settled_a := false
      var settled_b := false
      if push_a and push_b and leg_a.push != leg_b.push:
        settled_a = leg_a.push < leg_b.push and leg_a.get("push_end", false)
        settled_b = leg_b.push < leg_a.push and leg_b.get("push_end", false)
        if not settled_a and not settled_b: continue
      if push_a != push_b and _push_at_time(b_path if push_a else a_path, start): continue
      var a_start: Vector2 = leg_a.from
      var b_start: Vector2 = leg_b.from
      var offset_a: Vector2 = leg_a.motion if settled_a else _leg_offset(leg_a, start)
      var offset_b: Vector2 = leg_b.motion if settled_b else _leg_offset(leg_b, start)
      var relative := (a_start - b_start) + (offset_a - offset_b)
      var motion_a := Vector2.ZERO
      var motion_b := Vector2.ZERO
      if not settled_a: motion_a = leg_a.motion if push_a else _leg_offset(leg_a, end) - offset_a
      if not settled_b: motion_b = leg_b.motion if push_b else _leg_offset(leg_b, end) - offset_b
      var motion := motion_a - motion_b
      var squared := motion.length_squared()
      var projection := relative.dot(motion)
      if squared <= EPSILON or projection > EPSILON: continue
      var c := relative.length_squared() - radius * radius
      var fraction := 0.0
      if c > EPSILON:
        var discriminant := projection * projection - squared * c
        if discriminant < 0.0: continue
        fraction = (-projection - sqrt(discriminant)) / squared
        if fraction < 0.0 or fraction > 1.0: continue
      var time := lerpf(start, end, fraction)
      var at_a := a_start + (offset_a + motion_a * fraction)
      var at_b := b_start + (offset_b + motion_b * fraction)
      if _higgs_contact_suppressed(a, b, at_a, at_b): continue
      var contact := {"time": time, "at": (at_a + at_b) * 0.5, "at_a": at_a, "at_b": at_b,
        "velocity_a": _leg_velocity(leg_a), "velocity_b": _leg_velocity(leg_b),
        "separation": relative + motion * fraction, "leg_a": leg_a, "leg_b": leg_b}
      if (a.flavour == Particle.Flavour.Z_BOSON or b.flavour == Particle.Flavour.Z_BOSON) and not (a.is_neutrino() or b.is_neutrino()):
        contact.reflection_time = clampf(snappedf(time, REFLECTION_QUANTUM), start, end)
      if push_a and not settled_a: contact.push_a = leg_a
      if push_b and not settled_b: contact.push_b = leg_b
      if push_a or push_b:
        contact.push = leg_a.push if push_a and not settled_a else leg_b.push
        contact.push_fraction = fraction
      return contact
  return {}

func _push_at_time(path: Array, time: float) -> bool:
  return path.any(func(leg: Dictionary) -> bool: return leg.start == time and leg.has("push"))

func _leg_offset(leg: Dictionary, time: float) -> Vector2:
  var duration: float = leg.end - leg.start
  if duration <= 0.0: return Vector2.ZERO
  return leg.get("motion", Vector2.ZERO) * ((time - float(leg.start)) / duration)

func _truncate_push(path: Array, push: Dictionary, at: Vector2) -> void:
  if push.is_empty(): return
  var index := path.find(push)
  for i in range(index + 1, path.size()):
    var leg: Dictionary = path[i]
    if leg.has("pusher"):
      leg.pusher.push_up = not leg.pusher.push_up
      leg.pusher.queue_redraw()
  push.to = at
  push.motion = at - push.from
  path.resize(index + 1)

func _position_on_leg(leg: Dictionary, time: float) -> Vector2:
  if leg.end <= leg.start: return leg.to
  return leg.from.lerp(leg.to, clampf(inverse_lerp(leg.start, leg.end, time), 0.0, 1.0))

func _touching_leg(c: Particle, c_path: Array, a: Particle, a_path: Array, b: Particle, b_path: Array, time: float) -> Dictionary:
  for leg in c_path:
    if time < leg.start - EPSILON or time > leg.end + EPSILON: continue
    var at := _position_on_leg(leg, time)
    if _overlaps_at(at, c.world_collision_radius(), a, a_path, time) or _overlaps_at(at, c.world_collision_radius(), b, b_path, time):
      return leg
  return {}

func _overlaps_at(at: Vector2, radius: float, particle: Particle, path: Array, time: float) -> bool:
  for leg in path:
    if time < leg.start - EPSILON or time > leg.end + EPSILON: continue
    if at.distance_to(_position_on_leg(leg, time)) <= radius + particle.world_collision_radius() + EPSILON:
      return true
  return false

func _release_holder(particle: Particle) -> void:
  if is_instance_valid(particle.held_by):
    if particle.held_by.get("held_particle") == particle:
      _probe_device(particle.held_by, _probe_leg_start)
      particle.held_by.set("held_particle", null)
    particle.held_by = null

func _redirect_particle(particle: Particle, at: Vector2, velocity: Vector2) -> void:
  _release_holder(particle)
  var cell := SimulationGrid.center(at)
  particle.free_flight = not at.is_equal_approx(cell) or not _is_grid_heading(velocity)
  particle.global_position = at if particle.free_flight else cell
  if particle.free_flight: particle.flight_cell = cell
  particle.direction = velocity
  particle.progress = 0.0
  particle.magnetic_exit = Vector2.ZERO
  particle.glass_wait = 0.0
  particle.update_motion_offset()

func _keep_separating(a: Particle, b: Particle) -> void:
  a.separating_from.append(b)
  b.separating_from.append(a)

func _redirect_reflection(particle: Particle, at: Vector2, heading: Vector2) -> void:
  var point := at.snapped(Vector2.ONE * (SimulationGrid.CELL * REFLECTION_QUANTUM))
  var direction := heading.normalized().snapped(Vector2.ONE * REFLECTION_QUANTUM)
  _redirect_particle(particle, point, direction)

func _bounce(a: Particle, b: Particle, contact: Dictionary) -> void:
  var velocity_a: Vector2 = contact.velocity_a
  var velocity_b: Vector2 = contact.velocity_b
  var relative := velocity_a - velocity_b
  var separation: Vector2 = contact.get("separation", contact.at_a - contact.at_b)
  var normal := (-relative if separation.is_zero_approx() else separation).normalized()
  if a.flavour == Particle.Flavour.Z_BOSON or b.flavour == Particle.Flavour.Z_BOSON:
    _reflect_from_z_contact(a, contact.at_a, velocity_a, normal)
    _reflect_from_z_contact(b, contact.at_b, velocity_b, -normal)
  else:
    var mass_a := _momentum_mass(a)
    var mass_b := _momentum_mass(b)
    var normal_speed := relative.dot(normal)
    if contact.has("push_fraction"):
      # Push legs sweep a displacement in zero simulation time. Their
      # stored velocity is the incoming momentum, not the sweep velocity.
      # A sideways push must still transfer an impulse to the target, even
      # when both particles have identical (or tangential) travel velocities.
      var push_a: Dictionary = contact.get("push_a", {})
      var push_b: Dictionary = contact.get("push_b", {})
      var shift_a: Vector2 = push_a.get("motion", Vector2.ZERO)
      var shift_b: Vector2 = push_b.get("motion", Vector2.ZERO)
      var push_speed := maxf(_leg_velocity(push_a).length(), _leg_velocity(push_b).length())
      var sweep_normal := ((shift_a - shift_b) / SimulationGrid.CELL).dot(normal) * push_speed
      # Use the stronger approaching normal component, not their sum:
      # this avoids double-counting a push along the incoming direction.
      normal_speed = minf(normal_speed, sweep_normal)
    var exchange := (2.0 * normal_speed / (mass_a + mass_b)) * normal
    velocity_a -= exchange * mass_b
    velocity_b += exchange * mass_a
    # Retain elastic directions and permitted slower speeds, but cap
    # the magnitude. Massless particles always leave a bounce at light speed.
    if a.mass == 0.0 and velocity_a.is_zero_approx(): velocity_a = normal
    if b.mass == 0.0 and velocity_b.is_zero_approx(): velocity_b = -normal
    a.speed = a.limited_speed(velocity_a.length())
    b.speed = b.limited_speed(velocity_b.length())
    _redirect_particle(a, contact.at_a, velocity_a)
    _redirect_particle(b, contact.at_b, velocity_b)
  _keep_separating(a, b)
  particle_event.emit("reflection", contact.at)

func _reflect_from_z_contact(particle: Particle, at: Vector2, velocity: Vector2, normal: Vector2) -> void:
  # Reflect only a particle travelling into the contact surface. A faster
  # particle can catch a slower one from behind; the leading particle is
  # already moving away along its outward normal and must not reverse.
  # A stationary captive still departs along the normal.
  var stationary := velocity.is_zero_approx()
  var approaching := velocity.dot(normal) < 0.0
  var heading := normal if stationary else (velocity.bounce(normal) if approaching else velocity)
  if particle.speed <= EPSILON: particle.speed = particle.limited_speed(INF)
  _redirect_reflection(particle, at, heading)
  # Only an actual reflection can send it back toward its last blocker.
  if stationary or approaching: particle.source_building = null

func _bind_quarks(participants: Array[Particle], at: Vector2, momentum: Vector2, axis := Vector2.RIGHT) -> void:
  var constituents: Array[Vector2i] = []
  var decay_charges: Dictionary = {}
  var released: Node2D
  for particle in participants:
    if particle.is_pion():
      constituents.append_array(particle.constituents)
    else:
      var flavour := particle.flavour
      # A heavy quark becomes its light counterpart as it binds, ejecting
      # one charged lepton. The baryon stores only stable light constituents.
      match flavour:
        Particle.Flavour.TOP:
          flavour = Particle.Flavour.UP
          decay_charges[particle.colour] = true
        Particle.Flavour.BOTTOM:
          flavour = Particle.Flavour.DOWN
          decay_charges[particle.colour] = false
      constituents.append(Vector2i(flavour, particle.colour))
    if is_instance_valid(particle.held_by):
      at = particle.global_position
      released = particle.held_by
    _release_holder(particle)
    particle.queue_free()
  var ups := 0
  for quark in constituents:
    if quark.x == Particle.Flavour.UP: ups += 1
  var pions := [Particle.Flavour.PION_MINUS, Particle.Flavour.PION_ZERO, Particle.Flavour.PION_PLUS]
  var baryons := [Particle.Flavour.DELTA_MINUS, Particle.Flavour.NEUTRON, Particle.Flavour.PROTON, Particle.Flavour.DELTA_PLUS]
  var result := PARTICLES.instantiate(pions[ups] if constituents.size() == 2 else baryons[ups])
  result.constituents = constituents
  # Momentum determines direction, not ordinary travel speed. A perfectly
  # balanced fusion is an explicit exception and can remain at rest.
  var centre := _safe_reaction_centre(at)
  _launch_product(result, centre, momentum.normalized() * result.standard_speed())
  if not decay_charges.is_empty():
    # Give the emitted leptons distinct rays perpendicular to the baryon
    # (the third travels backwards). Use the collision axis if balanced.
    var forward := momentum.normalized() if not momentum.is_zero_approx() else axis.normalized()
    if forward.is_zero_approx(): forward = Vector2.RIGHT
    var directions: Array[Vector2] = [forward.orthogonal(), -forward.orthogonal(), -forward]
    var products: Array[Particle] = [result]
    # Colour order fixes the ray assignment independently of contact order.
    for colour in QUARK_COLOURS:
      if not decay_charges.has(colour): continue
      var lepton := PARTICLES.instantiate(Particle.Flavour.ELECTRON, decay_charges[colour])
      _launch_product(lepton, centre, directions[products.size() - 1] * lepton.standard_speed())
      for previous in products: _keep_separating(lepton, previous)
      products.append(lepton)
    if is_instance_valid(released):
      for product in products: product.released_holder = released
  particle_event.emit("fusion", result.global_position)

func _split_pion(pion: Particle, photon: Particle, at: Vector2, momentum: Vector2, axis: Vector2) -> void:
  at = _reaction_site(pion, photon, at)
  _consume(pion)
  _consume(photon)
  var quarks: Array[Particle] = []
  for constituent in pion.constituents:
    quarks.append(PARTICLES.instantiate(constituent.x, false, constituent.y))
  _launch_pair(quarks[0], quarks[1], at, momentum, axis)
  particle_event.emit("fusion", at)

func _contact_holder(particle: Particle, leg: Dictionary) -> Node2D:
  var state: Dictionary = leg.get("state", {})
  return state.get("holder", particle.held_by)

# Single-particle conversions preserve the target's trajectory, temporary
# building state and (where applicable) remaining decay lifetime.
func _replace_particle(catalyst: Particle, target: Particle, product: Particle, at: Vector2,
    velocity: Vector2, leg: Dictionary, catalyst_leg: Dictionary, time: float) -> void:
  var released := _contact_holder(target, leg)
  if not is_instance_valid(released):
    released = _contact_holder(catalyst, catalyst_leg)
  var field_changed := target.flavour == Particle.Flavour.HIGGS or product.flavour == Particle.Flavour.HIGGS
  _consume(catalyst)
  _consume(target)
  _launch_conversion(product, at, velocity, leg, time)
  if is_instance_valid(released): product.released_holder = released
  if field_changed: _refresh_higgs_centres()
  particle_event.emit("fusion", at)

func _neutrino_reaction(a: Particle, b: Particle, contact: Dictionary, redirected: Dictionary, terminal_hits: Dictionary) -> bool:
  var neutrino := a if a.is_neutrino() else b
  if not neutrino.is_neutrino(): return false
  var other := b if neutrino == a else a
  var kind := neutrino.level_particle_name()
  if other.is_neutrino():
    if kind == other.level_particle_name(): return false
    _pair_reaction(a, b, contact, Particle.Flavour.PHOTON)
    return true
  if other.flavour == Particle.Flavour.PHOTON: return false

  var target_position: Vector2 = contact.at_a if other == a else contact.at_b
  var target_velocity: Vector2 = contact.velocity_a if other == a else contact.velocity_b
  var target_leg: Dictionary = contact.get("leg_a" if other == a else "leg_b", {})
  if other.flavour == Particle.Flavour.PION_ZERO and kind == "alpha_neutrino":
    # Only alpha reflects off a neutral pion; the pion's motion is unchanged.
    var at: Vector2 = contact.at_a if neutrino == a else contact.at_b
    var velocity: Vector2 = contact.velocity_a if neutrino == a else contact.velocity_b
    var separation: Vector2 = contact.get("separation", contact.at_a - contact.at_b)
    var normal := separation.normalized() * (1.0 if neutrino == a else -1.0)
    if normal.is_zero_approx(): normal = -velocity.normalized()
    if normal.is_zero_approx(): normal = Vector2.RIGHT
    var heading := normal if velocity.is_zero_approx() else velocity.bounce(normal)
    neutrino.speed = neutrino.limited_speed(1.5)
    _redirect_particle(neutrino, at, heading)
    _keep_separating(neutrino, other)
    redirected[neutrino] = contact.time
    terminal_hits.erase(neutrino)
    particle_event.emit("reflection", contact.at)
    return true

  # Beta promotes each constituent to a heavy quark; delta changes each
  # constituent into its corresponding charged muon. Both split the pion.
  if other.is_pion() and kind != "alpha_neutrino":
    var released := _contact_holder(other, target_leg)
    if not is_instance_valid(released):
      released = _contact_holder(neutrino, contact.get("leg_a" if neutrino == a else "leg_b", {}))
    var products: Array[Particle] = []
    for constituent in other.constituents:
      var up := constituent.x == Particle.Flavour.UP
      if kind == "beta_neutrino":
        products.append(PARTICLES.instantiate(Particle.Flavour.TOP if up else Particle.Flavour.BOTTOM, false, constituent.y))
      else:
        products.append(PARTICLES.instantiate(Particle.Flavour.MUON, up))
    if products.size() != 2: return false
    var at := _reaction_site(a, b, contact.at)
    var momentum := _combined_momentum(a, b, contact)
    var axis := _reaction_axis(contact)
    _consume(a)
    _consume(b)
    _launch_pair(products[0], products[1], at, momentum, axis)
    for product in products:
      if is_instance_valid(released): product.released_holder = released
      redirected[product] = contact.time
    particle_event.emit("fusion", at)
    return true

  var flavour := other.flavour
  var anti := other.isAnti
  var colour := other.colour
  var constituents: Array[Vector2i] = []
  match kind:
    "alpha_neutrino":
      if other.lepton_generation() > 0:
        anti = not anti
      elif ALPHA_CONVERSIONS.has(flavour):
        flavour = ALPHA_CONVERSIONS[flavour]
        if other.is_pion():
          var quark_flavour := Particle.Flavour.UP if flavour == Particle.Flavour.PION_PLUS else Particle.Flavour.DOWN
          for original in other.constituents:
            constituents.append(Vector2i(quark_flavour, original.y))
      else:
        return false
    "beta_neutrino":
      if other.lepton_generation() > 0:
        flavour = LEPTON_FLAVOURS[other.lepton_generation() % LEPTON_FLAVOURS.size()]
      elif BETA_CONVERSIONS.has(flavour):
        flavour = BETA_CONVERSIONS[flavour]
      else:
        return false
    "delta_neutrino":
      if DELTA_CONVERSIONS.has(flavour):
        flavour = DELTA_CONVERSIONS[flavour]
      else:
        match flavour:
          Particle.Flavour.ELECTRON:
            # Electron -> alpha; positron -> beta. Not reversible by delta:
            # unlike neutrinos annihilate into photons.
            flavour = Particle.Flavour.NEUTRINO
          Particle.Flavour.MUON, Particle.Flavour.TAU:
            var heavy := flavour == Particle.Flavour.TAU
            flavour = (Particle.Flavour.TOP if anti else Particle.Flavour.BOTTOM) if heavy else (Particle.Flavour.UP if anti else Particle.Flavour.DOWN)
            colour = Particle.ColourCharge.RED
            anti = false
          Particle.Flavour.UP, Particle.Flavour.DOWN, Particle.Flavour.TOP, Particle.Flavour.BOTTOM:
            anti = flavour in [Particle.Flavour.UP, Particle.Flavour.TOP]
            flavour = Particle.Flavour.TAU if flavour in [Particle.Flavour.TOP, Particle.Flavour.BOTTOM] else Particle.Flavour.MUON
            colour = Particle.ColourCharge.NONE
          _:
            return false
    _:
      return false

  var result := PARTICLES.instantiate(flavour, anti, colour)
  result.constituents = constituents
  if result.decay_remaining >= 0.0 and other.decay_remaining >= 0.0:
    result.decay_remaining = other.decay_remaining
  _replace_particle(neutrino, other, result, target_position, target_velocity, target_leg, contact.get("leg_a" if neutrino == a else "leg_b", {}), contact.time)
  redirected[result] = contact.time
  return true

# Restore the target's exact motion state from its collision leg. A zero
# path velocity during a glass wait is not a zero underlying particle speed.
# Finish a magnetic turn already begun; the next magnet uses the new charge.
func _launch_conversion(product: Particle, at: Vector2, velocity: Vector2, leg: Dictionary, time: float) -> void:
  var state: Dictionary = leg.get("state", {})
  if state.is_empty() or leg.has("push"):
    _launch_product(product, at, velocity)
    return
  var heading: Vector2 = state.direction
  var pace: float = state.speed
  _launch_product(product, at, heading.normalized() * pace)
  product.free_flight = state.free_flight
  product.direction = heading
  product.speed = product.limited_speed(pace)
  product.magnetic_exit = state.magnetic_exit
  product.glass_wait = maxf(0.0, float(state.glass_wait) - maxf(0.0, time - float(leg.start)))
  product.released_holder = state.released_holder
  product.source_building = state.source_building
  product.source_normal = state.source_normal
  product.emission_source = state.emission_source
  product.passed_gates.assign(state.passed_gates)
  if product.free_flight:
    product.global_position = at
    product.flight_cell = state.flight_cell
    product.progress = 0.0
  else:
    product.global_position = state.position
    var travel: Vector2 = state.travel
    var displacement: Vector2 = at - Vector2(leg.from)
    product.progress = float(state.progress)
    if not travel.is_zero_approx():
      product.progress += displacement.dot(travel) / travel.length_squared()
    # Holders release their target on reaction rather than retaining a new
    # particle or turning its temporary zero velocity into a permanent stop.
    if state.held:
      product.progress = 0.0
      product.global_position = at
  product.update_motion_offset()

# Charged leptons behave like stacks of one, two or three electron-equivalents.
# Keep the ordinary electron pair on the existing perpendicular-ray path.
func _muon_reaction(a: Particle, b: Particle, contact: Dictionary) -> bool:
  var ga := a.lepton_generation()
  var gb := b.lepton_generation()
  if ga == 0 or gb == 0 or maxi(ga, gb) == 1: return false
  var heavy := a if ga >= gb else b
  var light := b if heavy == a else a
  var high := maxi(ga, gb)
  var low := mini(ga, gb)
  var products: Array[Particle] = []
  if heavy.isAnti != light.isAnti:
    var survivor := high - low
    if survivor > 0:
      products.append(PARTICLES.instantiate(LEPTON_FLAVOURS[survivor - 1], heavy.isAnti))
    for i in range(2 * low):
      products.append(PARTICLES.instantiate(Particle.Flavour.PHOTON))
  elif high != low:
    products.append(PARTICLES.instantiate(LEPTON_FLAVOURS[high - 2], heavy.isAnti))
    products.append(PARTICLES.instantiate(Particle.Flavour.NEUTRINO))
    products.append(PARTICLES.instantiate(LEPTON_FLAVOURS[low - 1], light.isAnti))
    products.append(PARTICLES.instantiate(Particle.Flavour.NEUTRINO))
  else:
    return false
  var at := _reaction_site(a, b, contact.at)
  var momentum := _combined_momentum(a, b, contact)
  var axis := _reaction_axis(contact) * (1.0 if heavy == a else -1.0)
  var heavy_velocity: Vector2 = contact.velocity_a if heavy == a else contact.velocity_b
  var light_velocity: Vector2 = contact.velocity_b if heavy == a else contact.velocity_a
  var released := _contact_holder(heavy, contact.get("leg_a" if heavy == a else "leg_b", {}))
  if not is_instance_valid(released):
    released = _contact_holder(light, contact.get("leg_a" if light == a else "leg_b", {}))
  _consume(a)
  _consume(b)
  if heavy.isAnti != light.isAnti:
    _launch_annihilation(products, at, momentum, axis)
  else:
    _launch_lepton_scatter(products, at, momentum, axis, heavy_velocity, light_velocity)
  if is_instance_valid(released):
    for product in products: product.released_holder = released
  particle_event.emit("annihilation", at)
  return true

func _pair_reaction(a: Particle, b: Particle, contact: Dictionary, flavour: Particle.Flavour, anti := false) -> void:
  var at := _reaction_site(a, b, contact.at)
  var momentum := _combined_momentum(a, b, contact)
  var axis := _reaction_axis(contact)
  _consume(a)
  _consume(b)
  # These three annihilation reactions emit opposite rays perpendicular
  # to the combined incoming momentum (relative axis for zero momentum).
  var forward := axis if momentum.is_zero_approx() else momentum.normalized()
  if forward.is_zero_approx(): forward = Vector2.RIGHT
  var sideways := forward.orthogonal()
  var first := PARTICLES.instantiate(flavour, anti)
  var second := PARTICLES.instantiate(flavour, anti)
  var centre := _safe_reaction_centre(at)
  _launch_product(first, centre, sideways * first.speed)
  _launch_product(second, centre, -sideways * second.speed)
  _keep_separating(first, second)
  particle_event.emit("annihilation", at)

func _launch_pair(first: Particle, second: Particle, at: Vector2, momentum: Vector2, axis: Vector2) -> void:
  var shared := momentum * 0.5
  var preferred := maxf(1.0, (first.speed * _momentum_mass(first) + second.speed * _momentum_mass(second)) * 0.5)
  var forward := axis if momentum.is_zero_approx() else momentum.normalized()
  if forward.is_zero_approx(): forward = Vector2.RIGHT
  # Keep the usual product speed where possible. The sideways components cancel.
  # Keep a small spread when the forward momentum alone reaches that speed.
  var minimum_spread := preferred * 0.1
  var spread_squared := maxf(minimum_spread * minimum_spread, preferred * preferred - shared.length_squared())
  var sideways := forward.orthogonal() * sqrt(spread_squared)
  var centre := _safe_reaction_centre(at)
  _launch_product(first, centre, (shared + sideways) / _momentum_mass(first))
  _launch_product(second, centre, (shared - sideways) / _momentum_mass(second))
  _keep_separating(first, second)

# Use the resultant momentum as the reaction frame, with the relative
# collision axis as a deterministic fallback for balanced contacts.
func _reaction_forward(momentum: Vector2, axis: Vector2) -> Vector2:
  if not momentum.is_zero_approx(): return momentum.normalized()
  if not axis.is_zero_approx(): return axis.normalized()
  return Vector2.RIGHT

func _standard_momentum(product: Particle) -> float:
  return _momentum_mass(product) * product.standard_speed()

func _launch_rays(products: Array[Particle], at: Vector2, headings: Array[Vector2]) -> void:
  var centre := _safe_reaction_centre(at)
  for i in range(products.size()):
    var product := products[i]
    _launch_product(product, centre, headings[i].normalized() * product.standard_speed())
    for previous in range(i): _keep_separating(product, products[previous])

# Tau decay has a fixed axial muon and two transverse neutrino rays.
# For heavy-quark decay use a two-body momentum triangle rather than
# arbitrarily sending the lighter product backwards at every speed.
func _launch_decay(products: Array[Particle], at: Vector2, momentum: Vector2, axis: Vector2) -> void:
  var forward := _reaction_forward(momentum, axis)
  var headings: Array[Vector2] = []
  if products.size() == 3:
    headings.assign([forward, forward.orthogonal(), -forward.orthogonal()])
  else:
    var first := _standard_momentum(products[0])
    var second := _standard_momentum(products[1])
    var minimum := absf(first - second)
    var maximum := sqrt(first * first + second * second + 2.0 * first * second * cos(MIN_DECAY_ANGLE))
    # The momentum triangle is exact where the standard speeds allow it.
    # Never force collinear products just to match an impossible magnitude.
    var target := clampf(momentum.length(), minimum, maximum)
    if target <= EPSILON:
      headings.assign([forward.orthogonal(), -forward.orthogonal()])
    else:
      var first_angle := acos(clampf((target * target + first * first - second * second) / (2.0 * target * first), -1.0, 1.0))
      var second_angle := acos(clampf((target * target + second * second - first * first) / (2.0 * target * second), -1.0, 1.0))
      headings.assign([forward.rotated(first_angle), forward.rotated(-second_angle)])
  _launch_rays(products, at, headings)

# A fan is built from mirrored photon pairs. Compressing the angles changes
# their longitudinal momentum monotonically without adding sideways recoil.
func _photon_fan_momentum(pair_count: int, compression: float) -> float:
  var total := 0.0
  for i in range(pair_count):
    var rest_angle := PI * (float(i) + 0.5) / float(pair_count)
    var compressed_angle := float(i + 1) * MIN_PHOTON_ANGLE
    total += 3.0 * cos(lerpf(rest_angle, compressed_angle, compression))
  return total

func _photon_fan(forward: Vector2, pair_count: int, residual: float) -> Array[Vector2]:
  var result: Array[Vector2] = []
  var target := minf(absf(residual), _photon_fan_momentum(pair_count, 1.0))
  var low := 0.0
  var high := 1.0
  # Solve for the achievable longitudinal momentum while retaining angular
  # separation and fixed light speed. No velocity is normalised after adding
  # an independent drift, which was the source of the old uneven fan.
  if target > EPSILON:
    for iteration in range(24):
      var middle := (low + high) * 0.5
      if _photon_fan_momentum(pair_count, middle) < target:
        low = middle
      else:
        high = middle
  var compression := (low + high) * 0.5 if target > EPSILON else 0.0
  for i in range(pair_count):
    var rest_angle := PI * (float(i) + 0.5) / float(pair_count)
    var angle := lerpf(rest_angle, float(i + 1) * MIN_PHOTON_ANGLE, compression)
    if residual < 0.0: angle = PI - angle
    result.append(forward.rotated(angle))
    result.append(forward.rotated(-angle))
  return result

func _launch_annihilation(products: Array[Particle], at: Vector2, momentum: Vector2, axis: Vector2) -> void:
  var forward := _reaction_forward(momentum, axis)
  var headings: Array[Vector2] = []
  var photon_count := products.size()
  var residual := momentum.length()
  if products[0].flavour != Particle.Flavour.PHOTON:
    # The surviving generation always follows the resultant momentum. The
    # photon fan carries as much of the remaining momentum as possible.
    headings.append(forward)
    photon_count -= 1
    residual -= _standard_momentum(products[0])
  if photon_count == products.size() and momentum.is_zero_approx():
    # Preserve the familiar cardinal cross for balanced muon annihilation
    # and the six evenly spaced rays for balanced tau annihilation.
    for i in range(photon_count):
      headings.append(forward.rotated(TAU * float(i) / float(photon_count)))
  else:
    headings.append_array(_photon_fan(forward, photon_count >> 1, residual))
  _launch_rays(products, at, headings)

# Same-charge collisions leave two charged leptons and a transverse neutrino
# pair. Select separate axial/diagonal rays for the leptons, favouring the
# closest momentum match and their original lanes. Exclude the neutrino axis
# so four distinct rays always leave the contact.
func _launch_lepton_scatter(products: Array[Particle], at: Vector2, momentum: Vector2, axis: Vector2,
    heavy_velocity: Vector2, light_velocity: Vector2) -> void:
  var forward := _reaction_forward(momentum, axis)
  var transverse := forward.orthogonal()
  var candidates: Array[Vector2] = [forward, -forward, forward.rotated(PI / 4.0),
    forward.rotated(-PI / 4.0), forward.rotated(3.0 * PI / 4.0), forward.rotated(-3.0 * PI / 4.0)]
  # The existing product order is lowered heavy, neutrino, light, neutrino.
  var heavy_weight := _standard_momentum(products[0])
  var light_weight := _standard_momentum(products[2])
  var heavy_heading := forward
  var light_heading := -forward
  var best := INF
  for i in range(candidates.size()):
    for j in range(candidates.size()):
      if i == j: continue
      var error := candidates[i] * heavy_weight + candidates[j] * light_weight - momentum
      var longitudinal := error.dot(forward)
      var lateral := error.dot(transverse)
      var lane_cost := 2.0 - candidates[i].dot(heavy_velocity.normalized()) - candidates[j].dot(light_velocity.normalized())
      var score := longitudinal * longitudinal + 2.0 * lateral * lateral + 0.1 * lane_cost
      if score < best - EPSILON:
        best = score
        heavy_heading = candidates[i]
        light_heading = candidates[j]
  var headings: Array[Vector2] = [heavy_heading, transverse, light_heading, -transverse]
  _launch_rays(products, at, headings)

# Keep intentional grid-aligned reaction output where safe, but do not
# snap across the solid geometry of an emitter or wall.
func _safe_reaction_centre(at: Vector2) -> Vector2:
  var centre := SimulationGrid.center(at)
  if at.is_equal_approx(centre): return centre
  for obstacle in _active_descendants("particle_blockers"):
    if _hard_blocker(obstacle) and not obstacle.sweep(at, centre - at, 0.0).is_empty():
      return at
  return centre

func _reaction_site(a: Particle, b: Particle, at: Vector2) -> Vector2:
  if is_instance_valid(a.held_by): return a.global_position
  if is_instance_valid(b.held_by): return b.global_position
  return at

func _consume(particle: Particle) -> void:
  _release_holder(particle)
  particle.queue_free()

func _launch_product(product: Particle, at: Vector2, velocity: Vector2) -> void:
  product.free_flight = not at.is_equal_approx(SimulationGrid.center(at)) or not _is_grid_heading(velocity)
  product.direction = velocity
  product.speed = product.limited_speed(velocity.length())
  product.position = to_local(at)
  add_child(product)

func _active_descendants(group: StringName) -> Array[Node]:
  var result: Array[Node] = []
  for node in get_tree().get_nodes_in_group(group):
    if is_ancestor_of(node) and not node.is_queued_for_deletion():
      result.append(node)
  return result

func _particles() -> Array[Particle]:
  var result: Array[Particle] = []
  for child in get_children():
    if child is Particle and not child.is_queued_for_deletion():
      result.append(child)
  return result
