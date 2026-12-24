extends RefCounted

const CATALOG = preload("res://Particles/particle_catalog.gd")
const SHARED = preload("res://Particles/particle_reactions.gd")
const F = Particle.Flavour
const C = Particle.ColourCharge
const COLOURS := [C.RED, C.GREEN, C.BLUE]
const LEPTONS := SHARED.LEPTON_FLAVOURS
const NEUTRINOS := ["alpha_neutrino", "beta_neutrino", "delta_neutrino"]
const PIONS := ["pion_minus", "pion_zero", "pion_plus"]
const BARYONS := ["delta_minus", "neutron", "proton", "delta_plus"]

static func particle(kind: String, born: int, parts: Array = []) -> Dictionary:
  if parts.is_empty() and kind in PIONS:
    var ups := PIONS.find(kind)
    parts = [Vector2i(F.UP if ups > 0 else F.DOWN, C.RED),
      Vector2i(F.UP if ups > 1 else F.DOWN, C.GREEN)]
  return {"kind": kind, "born": born, "parts": parts}

static func decay(entry: Dictionary, turn: int) -> Array[Dictionary]:
  var type: Array = CATALOG.TYPES[entry.kind]
  var products: Array[Dictionary] = []
  for result in SHARED.decay(type[0], type[1], type[2]):
    products.append(particle(CATALOG.name_for(result.x, bool(result.y), result.z), turn))
  return products

static func collide(a: Dictionary, b: Dictionary, turn: int) -> Array[Dictionary]:
  if a.kind in NEUTRINOS: return _neutrino(a, b, turn)
  if b.kind in NEUTRINOS: return _neutrino(b, a, turn)
  var first: Array = CATALOG.TYPES[a.kind]
  var second: Array = CATALOG.TYPES[b.kind]
  if first[0] in LEPTONS and second[0] in LEPTONS:
    return _leptons(first, second, turn)
  if a.kind == "photon": return _photon(b, turn)
  if b.kind == "photon": return _photon(a, turn)
  if not first[3].is_empty() or not second[3].is_empty():
    return _bind(a, b, turn)
  return []

static func _leptons(a: Array, b: Array, turn: int) -> Array[Dictionary]:
  var products: Array[Dictionary] = []
  for result in SHARED.lepton_products(LEPTONS.find(a[0]) + 1, LEPTONS.find(b[0]) + 1, a[1], b[1]):
    products.append(particle(CATALOG.name_for(result.x, bool(result.y), result.z), turn))
  return products

static func _photon(target: Dictionary, turn: int) -> Array[Dictionary]:
  var type: Array = CATALOG.TYPES[target.kind]
  if not type[3].is_empty():
    var colour: int = COLOURS[(COLOURS.find(type[2]) + 1) % COLOURS.size()]
    return [particle(CATALOG.name_for(type[0], false, colour), target.born)]
  if target.kind in PIONS:
    var products: Array[Dictionary] = []
    for part in target.parts: products.append(particle(CATALOG.name_for(part.x, false, part.y), turn))
    return products
  return []

static func _neutrino(neutrino: Dictionary, target: Dictionary, turn: int) -> Array[Dictionary]:
  var kind: String = neutrino.kind
  if target.kind in NEUTRINOS:
    if kind == target.kind: return []
    return [particle("photon", turn), particle("photon", turn)]
  var type: Array = CATALOG.TYPES[target.kind]
  var flavour: Particle.Flavour = type[0]
  var anti: bool = type[1]
  var colour: Particle.ColourCharge = type[2]
  var generation := LEPTONS.find(flavour)
  var parts: Array = target.parts
  if target.kind in PIONS and kind != "alpha_neutrino":
    var products: Array[Dictionary] = []
    for part in parts:
      var up: bool = part.x == F.UP
      var name := CATALOG.name_for(F.TOP if up else F.BOTTOM, false, part.y) if kind == "beta_neutrino" else CATALOG.name_for(F.MUON, up)
      products.append(particle(name, turn))
    return products
  match kind:
    "alpha_neutrino":
      if generation >= 0: anti = not anti
      elif SHARED.ALPHA_CONVERSIONS.has(flavour): flavour = SHARED.ALPHA_CONVERSIONS[flavour]
      else: return []
      if target.kind in PIONS:
        var quark := F.UP if flavour == F.PION_PLUS else F.DOWN
        parts = parts.map(func(part: Vector2i) -> Vector2i: return Vector2i(quark, part.y))
    "beta_neutrino":
      if generation >= 0: flavour = LEPTONS[(generation + 1) % LEPTONS.size()]
      elif SHARED.BETA_CONVERSIONS.has(flavour): flavour = SHARED.BETA_CONVERSIONS[flavour]
      else: return []
    "delta_neutrino":
      if SHARED.DELTA_CONVERSIONS.has(flavour): flavour = SHARED.DELTA_CONVERSIONS[flavour]
      elif flavour == F.ELECTRON: flavour = F.NEUTRINO
      elif generation >= 1:
        flavour = (F.TOP if anti else F.BOTTOM) if flavour == F.TAU else (F.UP if anti else F.DOWN)
        anti = false
        colour = C.RED
      elif not type[3].is_empty():
        anti = flavour in [F.UP, F.TOP]
        flavour = F.TAU if flavour in [F.TOP, F.BOTTOM] else F.MUON
        colour = C.NONE
      else: return []
  var name := CATALOG.name_for(flavour, anti, colour)
  var preserve_age := unstable(target.kind) and unstable(name)
  return [particle(name, target.born if preserve_age else turn, parts)]

static func _bind(a: Dictionary, b: Dictionary, turn: int) -> Array[Dictionary]:
  var parts: Array[Vector2i] = []
  var emitted: Array[Dictionary] = []
  for entry in [a, b]:
    if entry.kind in PIONS:
      parts.append_array(entry.parts)
      continue
    var type: Array = CATALOG.TYPES[entry.kind]
    if type[3].is_empty(): return []
    var flavour: Particle.Flavour = type[0]
    if flavour in [F.TOP, F.BOTTOM]:
      emitted.append(particle("positron" if flavour == F.TOP else "electron", turn))
      flavour = F.UP if flavour == F.TOP else F.DOWN
    parts.append(Vector2i(flavour, type[2]))
  var used := {}
  var ups := 0
  for part in parts:
    if used.has(part.y): return []
    used[part.y] = true
    if part.x == F.UP: ups += 1
  var products: Array[Dictionary] = [particle(PIONS[ups] if parts.size() == 2 else BARYONS[ups], turn, parts)]
  products.append_array(emitted)
  return products

static func unstable(kind: String) -> bool:
  return properties(kind).unstable

static var _properties := {}

static func properties(kind: String) -> Dictionary:
  if not _properties.has(kind):
    var scene: PackedScene = CATALOG.SCENES[kind]
    var instance := scene.instantiate() as Particle
    _properties[kind] = {"speed": instance.limited_speed(instance.speed), "unstable": instance.decay_remaining >= 0.0}
    instance.free()
  return _properties[kind]
