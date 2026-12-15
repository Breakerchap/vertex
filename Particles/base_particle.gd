class_name Particle
extends Node2D

enum ColourCharge { NONE, RED, GREEN, BLUE, ANTIRED, ANTIGREEN, ANTIBLUE }
enum Flavour { UP, DOWN, ELECTRON, PHOTON, PION_PLUS, PION_MINUS, PION_ZERO, PROTON, NEUTRON, DELTA_MINUS, DELTA_PLUS, MUON, NEUTRINO, GLUON = 14, Z_BOSON = 15, W_PLUS = 16, W_MINUS = 17, TAU = 18, TOP = 19, BOTTOM = 20, HIGGS = 21 }

const COLOUR_TINTS := {
  ColourCharge.RED: Color(1.0, 0.35, 0.35),
  ColourCharge.GREEN: Color(0.35, 1.0, 0.45),
  ColourCharge.BLUE: Color(0.4, 0.55, 1.0),
}

@export var flavour: Flavour
@export var charge: int
@export var colour: ColourCharge
@export var isAnti := false
## Grid cells travelled per grid tick.
@export var speed: float = 1.0
@export var textures: Array[Texture2D]
## Bounces and perpendicular reaction products can travel between grid headings.
var free_flight := false
var flight_cell := Vector2.ZERO
@export var direction := Vector2.RIGHT:
  set(value):
    # Preserve an already normalized vector exactly when restoring a
    # speculative trajectory or copying a forecast.
    direction = (value if value.is_normalized() else value.normalized()) if free_flight else SimulationGrid.heading(value)
## Scale multiplier applied to the particle artwork and hitbox.
@export var size := 1.0
## Mass used when resolving collisions.
@export var mass: float = 1.0
## Remaining lifetime in grid ticks; negative means stable.
@export var decay_remaining: float = -1.0
## Original quarks, stored as (flavour, colour).
var constituents: Array[Vector2i] = []
var separating_from: Array[Particle] = []

# The node stays at a cell centre. The sprite and hitbox travel together.
var progress := 0.0
# During a magnetic turn, progress runs from the entry edge to the exit edge.
var magnetic_exit := Vector2.ZERO
var glass_wait := 0.0
var held_by: Node2D
# A product released by a holder must clear its cell before it can be caught again.
var released_holder: Node2D
var trapped_by: Particle
var emission_source: Node2D
var source_building: Node2D
# Outgoing normal of the last reflection; never exempt an incoming path.
var source_normal := Vector2.ZERO
var passed_gates: Array[Node] = []
var placeholder_label := ""
static var _blank_textures := {}

@onready var sprite: Sprite2D = $Sprite2D
@onready var area: Area2D = $Area2D

func _ready() -> void:
  speed = limited_speed(speed)
  scale *= size
  if isAnti:
    match colour:
      ColourCharge.RED: colour = ColourCharge.ANTIRED
      ColourCharge.GREEN: colour = ColourCharge.ANTIGREEN
      ColourCharge.BLUE: colour = ColourCharge.ANTIBLUE
  if not textures.is_empty():
    sprite.texture = textures[1] if isAnti and textures.size() > 1 else textures[0]
  var shape := CircleShape2D.new()
  if sprite.texture != null:
    var diameter := sprite.texture.get_size() * sprite.scale.abs()
    shape.radius = minf(diameter.x, diameter.y) * 0.5
    if texture_is_blank(sprite.texture):
      placeholder_label = {
        Flavour.PHOTON: "γ", Flavour.UP: "u", Flavour.DOWN: "d", Flavour.PION_PLUS: "π⁺",
        Flavour.PION_MINUS: "π⁻", Flavour.PION_ZERO: "π⁰", Flavour.PROTON: "p",
        Flavour.NEUTRON: "n", Flavour.DELTA_MINUS: "Δ⁻", Flavour.DELTA_PLUS: "Δ⁺",
      }.get(flavour, "")
  $Area2D/CollisionShape2D.shape = shape
  if free_flight:
    flight_cell = SimulationGrid.center(global_position)
  else:
    global_position = SimulationGrid.center(global_position)
  update_motion_offset()

static func texture_is_blank(texture: Texture2D) -> bool:
  var path := texture.resource_path
  if path.is_empty(): return texture.get_image().is_invisible()
  if not _blank_textures.has(path):
    _blank_textures[path] = texture.get_image().is_invisible()
  return _blank_textures[path]

func travel_vector() -> Vector2:
  if magnetic_exit.is_zero_approx():
    return direction * SimulationGrid.CELL
  return (direction + magnetic_exit) * (SimulationGrid.CELL * 0.5)

func motion_position() -> Vector2:
  var origin := global_position
  if not magnetic_exit.is_zero_approx():
    origin -= direction * (SimulationGrid.CELL * 0.5)
  return origin + travel_vector() * progress

func update_motion_offset() -> void:
  sprite.position = to_local(motion_position())
  area.position = sprite.position
  if not placeholder_label.is_empty(): queue_redraw()

func _draw() -> void:
  if placeholder_label.is_empty(): return
  var at := sprite.position
  var tint: Color = COLOUR_TINTS.get(colour, Color("b9dbef"))
  var radius := world_collision_radius() / absf(global_scale.x)
  draw_circle(at, radius, Color(tint, 0.28))
  draw_arc(at, radius, 0.0, TAU, 32, tint, 2.0, true)
  var font := ThemeDB.fallback_font
  var width := font.get_string_size(placeholder_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 34).x
  draw_string(font, at + Vector2(-width * 0.5, 11.0), placeholder_label, HORIZONTAL_ALIGNMENT_LEFT, -1, 34, tint)

func world_collision_radius() -> float:
  var shape := $Area2D/CollisionShape2D.shape as CircleShape2D
  return shape.radius * absf(global_scale.x)

func is_quark() -> bool:
  return flavour in [Flavour.UP, Flavour.DOWN, Flavour.TOP, Flavour.BOTTOM]

func is_light_quark() -> bool:
  return flavour == Flavour.UP or flavour == Flavour.DOWN

func lepton_generation() -> int:
  match flavour:
    Flavour.ELECTRON: return 1
    Flavour.MUON: return 2
    Flavour.TAU: return 3
  return 0

func is_pion() -> bool:
  return flavour in [Flavour.PION_PLUS, Flavour.PION_MINUS, Flavour.PION_ZERO]

func is_w_boson() -> bool:
  return flavour == Flavour.W_PLUS or flavour == Flavour.W_MINUS

## Limit velocities generated by collisions, reactions and W fields.
## Zero is reserved for an explicitly stationary particle; nonzero
## massless motion has a fixed speed. Gluon pulls use a separate speed.
func standard_speed() -> float:
  return 1.5 if mass == 0.0 else (0.5 if mass >= 4.0 else 1.0)

func limited_speed(requested: float) -> float:
  if requested <= 0.0: return 0.0
  if mass == 0.0: return standard_speed()
  return minf(requested, standard_speed())

func passes_glass() -> bool:
  return not is_pion() and flavour not in [Flavour.PROTON, Flavour.NEUTRON, Flavour.DELTA_MINUS, Flavour.DELTA_PLUS]

## Name used by level goals and detectors.
func level_particle_name() -> String:
  match flavour:
    Flavour.ELECTRON: return "positron" if isAnti else "electron"
    Flavour.MUON: return "anti_muon" if isAnti else "muon"
    Flavour.TAU: return "anti_tau" if isAnti else "tau"
    Flavour.NEUTRINO: return "beta_neutrino" if isAnti else "alpha_neutrino"
    Flavour.PHOTON: return "photon"
    Flavour.UP, Flavour.DOWN, Flavour.TOP, Flavour.BOTTOM:
      var name: String = {Flavour.UP: "up", Flavour.DOWN: "down", Flavour.TOP: "top", Flavour.BOTTOM: "bottom"}[flavour]
      match colour:
        ColourCharge.RED: name += "_r"
        ColourCharge.GREEN: name += "_g"
        ColourCharge.BLUE: name += "_b"
      return name
    Flavour.PION_PLUS: return "pion_plus"
    Flavour.PION_MINUS: return "pion_minus"
    Flavour.PION_ZERO: return "pion_zero"
    Flavour.PROTON: return "proton"
    Flavour.NEUTRON: return "neutron"
    Flavour.DELTA_MINUS: return "delta_minus"
    Flavour.DELTA_PLUS: return "delta_plus"
    Flavour.GLUON: return "gluon"
    Flavour.Z_BOSON: return "z_boson"
    Flavour.W_PLUS: return "w_plus"
    Flavour.W_MINUS: return "w_minus"
    Flavour.HIGGS: return "higgs"
  return "unknown"
