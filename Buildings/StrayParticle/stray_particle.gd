extends Node2D

const PARTICLES = preload("res://Particles/particle_catalog.gd")
const AT_REST := "REST"
const ARROW_COLOUR := Color("263d56")

@export var particle_name := "electron":
  set(value):
    if particle_name == value: return
    particle_name = value
    if is_node_ready(): _update_preview()
@export var facing := "E":
  set(value):
    facing = value
    queue_redraw()

var preview: Particle

func _ready() -> void:
  _update_preview()

func _update_preview() -> void:
  if is_instance_valid(preview):
    remove_child(preview)
    preview.queue_free()
  preview = _make_particle()
  preview.name = "ParticlePreview"
  preview.show_behind_parent = true
  # Only the particle added directly to the simulation can move or collide.
  add_child(preview, false, Node.INTERNAL_MODE_BACK)
  preview.z_index = 0

func _draw() -> void:
  if facing == AT_REST: return
  var direction := _launch_direction().normalized()
  var side := direction.orthogonal()
  var tip := direction * 45.0
  var base := tip - direction * 10.0
  draw_line(direction * 25.0, base, ARROW_COLOUR, 4.0, true)
  draw_colored_polygon(PackedVector2Array([tip, base + side * 6.0, base - side * 6.0]), ARROW_COLOUR)

func spawn_in(simulation: ParticleSimulation) -> void:
  var particle := _make_particle()
  particle.position = simulation.to_local(global_position)
  simulation.add_child(particle)
  hide()

func _make_particle() -> Particle:
  var emission := PARTICLES.emission(particle_name)
  var particle := PARTICLES.instantiate(emission.flavour, emission.is_anti, emission.colour)
  particle.direction = _launch_direction()
  if facing == AT_REST: particle.speed = 0.0
  return particle

func _launch_direction() -> Vector2:
  if facing == AT_REST: return Vector2.ZERO
  return SimulationGrid.VECTORS[SimulationGrid.DIRECTIONS.find(facing)]
