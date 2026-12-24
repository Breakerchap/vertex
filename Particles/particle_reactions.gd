extends RefCounted

const LEPTON_FLAVOURS := [Particle.Flavour.ELECTRON, Particle.Flavour.MUON, Particle.Flavour.TAU]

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

static func decay(flavour: Particle.Flavour, anti: bool, colour: Particle.ColourCharge) -> Array[Vector3i]:
  var charge := int(anti)
  match flavour:
    Particle.Flavour.TAU:
      return [Vector3i(Particle.Flavour.MUON, charge, 0), Vector3i(Particle.Flavour.NEUTRINO, charge, 0),
        Vector3i(Particle.Flavour.NEUTRINO, charge, 0)]
    Particle.Flavour.TOP:
      return [Vector3i(Particle.Flavour.UP, 0, colour), Vector3i(Particle.Flavour.ELECTRON, 1, 0)]
    Particle.Flavour.BOTTOM:
      return [Vector3i(Particle.Flavour.DOWN, 0, colour), Vector3i(Particle.Flavour.ELECTRON, 0, 0)]
  return []

static func lepton_products(first: int, second: int, first_anti: bool, second_anti: bool) -> Array[Vector3i]:
  var low := mini(first, second)
  if low < 1: return []
  var high := maxi(first, second)
  var charge := int(first_anti if first >= second else second_anti)
  var products: Array[Vector3i] = []
  if first_anti != second_anti:
    if high > low: products.append(Vector3i(LEPTON_FLAVOURS[high - low - 1], charge, 0))
    for i in range(2 * low): products.append(Vector3i(Particle.Flavour.PHOTON, 0, 0))
  elif high != low:
    products = [Vector3i(LEPTON_FLAVOURS[high - 2], charge, 0), Vector3i(Particle.Flavour.NEUTRINO, 0, 0),
      Vector3i(LEPTON_FLAVOURS[low - 1], charge, 0), Vector3i(Particle.Flavour.NEUTRINO, 0, 0)]
  return products
