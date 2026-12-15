extends SceneTree

const PARTICLES = preload("res://Particles/particle_catalog.gd")
const FORECAST = preload("res://MainScene/simulation_forecast.gd")
const EMITTER = preload("res://Buildings/Emitter/emitter.tscn")
var failures := 0

func _initialize() -> void:
  _run.call_deferred()

func _check(condition: bool, message: String) -> void:
  if not condition:
    failures += 1
    push_error(message)

func _run() -> void:
  _check(PARTICLES.texture_for("alpha_neutrino").resource_path == "res://alpha_neutrino.png", "Alpha neutrino must use the new artwork.")
  _check(PARTICLES.texture_for("beta_neutrino").resource_path == "res://beta_neutrino.png", "Beta neutrino must use the new artwork.")
  _check(PARTICLES.emission_name("neutrino") == "alpha_neutrino" and PARTICLES.emission_name("anti_neutrino") == "beta_neutrino", "Legacy names must resolve to the new catalogue entries.")
  _check(PARTICLES.texture_for("delta_neutrino").resource_path == "res://delta_neutrino.png", "Delta neutrino must use its actual artwork.")
  var paths := {}
  for name in PARTICLES.TYPES:
    var type: Array = PARTICLES.TYPES[name]
    var particle := PARTICLES.instantiate(type[0], type[1], type[2])
    _check(not paths.has(particle.scene_file_path), name + " should have its own scene.")
    paths[particle.scene_file_path] = true
    root.add_child(particle)
    _check(particle.level_particle_name() == name, name + " should retain its identity after initialization.")
    _check(particle.sprite.texture == PARTICLES.texture_for(name), name + " preview should use its scene's artwork.")
    particle.free()

  for flavour in [Particle.Flavour.UP, Particle.Flavour.DOWN, Particle.Flavour.TOP, Particle.Flavour.BOTTOM]:
    var quark := PARTICLES.instantiate(flavour, true, Particle.ColourCharge.GREEN)
    _check(not quark.isAnti and quark.colour == Particle.ColourCharge.GREEN, "Quark spawns must never create antiquarks.")
    quark.free()

  # Substitute a scene with custom values to exercise both emitters and reactions.
  var original: PackedScene = PARTICLES.SCENES.electron
  var configured := original.instantiate() as Particle
  configured.mass = 7.0
  configured.speed = 2.25
  configured.size = 0.42
  configured.charge = -3
  _check(original.pack(configured) == OK, "Could not pack custom particle scene.")
  configured.free()
  var sim := ParticleSimulation.new()
  sim.running = false
  root.add_child(sim)
  var emitter := EMITTER.instantiate() as ParticleEmitter
  emitter.start_on_ready = false
  sim.add_child(emitter)
  var emitted := emitter.emit_particle(Particle.Flavour.ELECTRON, false, Vector2.RIGHT)
  var product := PARTICLES.instantiate(Particle.Flavour.ELECTRON)
  sim._launch_product(product, Vector2(1000, 0), Vector2.RIGHT * product.speed)
  for particle in [emitted, product]:
    _check(particle.mass == 7.0 and particle.speed == 0.5 and particle.size == 0.42 and particle.charge == -3, "Spawned particles should retain scene settings while respecting the mass-based speed cap.")
  emitted.mass = 8.0
  emitted.speed = 0.25
  emitted.size = 0.6
  emitted.charge = -4
  var forecast := FORECAST.new(sim, [])
  var copy := forecast.shadow._particles()[0]
  _check(copy.mass == emitted.mass and copy.speed == emitted.speed and copy.size == emitted.size and copy.charge == emitted.charge, "Forecasts should preserve instance properties.")
  forecast.dispose()
  sim.free()
  if failures == 0:
    print("Particle scene checks passed")
  quit(1 if failures else 0)

