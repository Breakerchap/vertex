extends RefCounted

const REACTIONS = preload("res://Vacuum/vacuum_reactions.gd")
const CATALOG = preload("res://Particles/particle_catalog.gd")
const FORMAT = preload("res://Vacuum/vacuum_level.gd")
const DIRECTIONS: Array[Vector2i] = [
  Vector2i(0, 1), Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(-1, 1)]
const LIFETIME := 5
const UNDO_LIMIT := 128
const NO_ORIGIN := Vector2i(-1, -1)

var width: int
var height: int
var shape := "rectangle"
var walls: Dictionary
var inventory: Dictionary
var detectors: Dictionary
var particles := {}
var cells := {}
var turn := 0
var events: Array[String] = []
var _next_id := 1
var _history: Array[Dictionary] = []
var _turn_steps: Array[Callable] = []
var _pending_products: Array[Dictionary] = []
var _product_targets: Dictionary = {}

func _init(level: Dictionary, editor_preview := false) -> void:
  width = level.width
  height = level.height
  shape = level.get("shape", "rectangle")
  walls = level.walls.duplicate()
  inventory = level.inventory.duplicate()
  detectors = level.detectors.duplicate(true)
  var positions: Array = level.particles.keys()
  positions.sort()
  for cell in positions:
    _spawn(REACTIONS.particle(level.particles[cell], 0), axial(cell), not editor_preview)
  events.clear()

static func axial(cell: Vector2i) -> Vector2i:
  return Vector2i(cell.x, cell.y - floori(cell.x * 0.5))

static func offset(cell: Vector2i) -> Vector2i:
  return Vector2i(cell.x, cell.y + floori(cell.x * 0.5))

func passable(cell: Vector2i) -> bool:
  var position := offset(cell)
  return FORMAT.is_valid_cell({"width": width, "height": height, "shape": shape}, position) and not walls.has(position)

func is_valid_offset(cell: Vector2i) -> bool:
  return FORMAT.is_valid_cell({"width": width, "height": height, "shape": shape}, cell)

func occupants(cell: Vector2i) -> Array:
  return cells.get(cell, [])

func can_undo() -> bool:
  return not _history.is_empty()

func undo() -> void:
  if not can_undo(): return
  var snapshot: Dictionary = _history.pop_back()
  turn = snapshot.turn
  inventory = snapshot.inventory
  detectors = snapshot.detectors
  particles = snapshot.particles
  cells = snapshot.cells
  _next_id = snapshot.next_id
  _turn_steps.clear()
  _pending_products.clear()
  _product_targets.clear()
  events.assign(["Turn undone."])

func cleared() -> bool:
  if product_pending() or not particles.is_empty() or not inventory.is_empty(): return false
  for required in detectors.values():
    if not required.is_empty(): return false
  return true

func move_profile(id: int) -> Vector2i:
  # (distance, turns). A Higgs field overrides the intrinsic pace.
  var entry: Dictionary = particles[id]
  for direction in DIRECTIONS:
    for neighbour in occupants(entry.cell + direction):
      if particles[neighbour].kind == "higgs": return Vector2i(1, 2)
  var speed: float = REACTIONS.properties(entry.kind).speed
  return Vector2i(2 if speed > 1.0 else 1, 2 if speed < 1.0 else 1)

func moves(id: int) -> Dictionary:
  var choices := {}
  if product_pending() or not particles.has(id) or cleared(): return choices
  var entry: Dictionary = particles[id]
  var profile := move_profile(id)
  for direction in DIRECTIONS:
    var target: Vector2i = entry.cell + direction * profile.x
    if profile.x == 2:
      var middle: Vector2i = entry.cell + direction
      if not passable(middle) or not occupants(middle).is_empty(): continue
    if _can_move(entry, target, direction): choices[target] = profile.y
  return choices

func can_place(kind: String, cell: Vector2i) -> bool:
  return not product_pending() and inventory.has(kind) and _can_enter(REACTIONS.particle(kind, turn + 1), cell)

func place(kind: String, cell: Vector2i) -> bool:
  if not can_place(kind, cell): return false
  _remember()
  inventory[kind] -= 1
  if inventory[kind] == 0: inventory.erase(kind)
  _enter(REACTIONS.particle(kind, turn + 1), cell, turn + 1)
  _turn_steps.append(_finish_turn)
  _resume_turn()
  return true

func move(id: int, target: Vector2i) -> bool:
  var choices := moves(id)
  if not choices.has(target): return false
  _remember()
  if choices[target] == 2: _turn_steps.append(_finish_turn)
  _turn_steps.append(_complete_move.bind(id, particles[id].cell, target))
  _resume_turn()
  return true

func _complete_move(id: int, start: Vector2i, target: Vector2i) -> void:
  if cleared(): return
  var direction := target - start
  if direction not in DIRECTIONS: direction /= 2
  _turn_steps.push_front(_finish_turn)
  if not particles.has(id) or particles[id].cell != start or not _can_move(particles[id], target, direction):
    events.append("The move was interrupted.")
    return
  var entry: Dictionary = particles[id]
  if entry.kind == "z_boson": _push(target, direction)
  _remove(id)
  _enter(entry, target, turn + 1, start)

func wait_turn() -> bool:
  if product_pending() or cleared(): return false
  _remember()
  _turn_steps.append(_finish_turn)
  _resume_turn()
  return true

func product_pending() -> bool:
  return not _pending_products.is_empty()

func next_product() -> String:
  return _pending_products[0].kind if product_pending() else ""

func product_targets() -> Dictionary:
  return _product_targets.duplicate()

func place_product(cell: Vector2i) -> bool:
  if not product_pending() or not _product_targets.has(cell): return false
  _product_targets.erase(cell)
  _spawn(_pending_products.pop_front(), cell)
  if not product_pending():
    _product_targets.clear()
    _resume_turn()
  return true

func _resume_turn() -> void:
  while not product_pending() and not _turn_steps.is_empty():
    var step: Callable = _turn_steps.pop_front()
    step.call()

func _can_move(entry: Dictionary, cell: Vector2i, direction: Vector2i) -> bool:
  if entry.kind != "z_boson": return _can_enter(entry, cell, entry.cell)
  if not passable(cell): return false
  while not occupants(cell).is_empty():
    cell += direction
    if not passable(cell): return false
  return true

func _push(cell: Vector2i, direction: Vector2i) -> void:
  var end := cell
  while not occupants(end).is_empty(): end += direction
  if end != cell: events.append("Z boson pushed particles.")
  while end != cell:
    var from := end - direction
    for id in occupants(from).duplicate():
      var entry: Dictionary = _remove(id)
      _spawn(entry, end)
    end = from

func _can_enter(entry: Dictionary, cell: Vector2i, origin := NO_ORIGIN, allow_stack := false) -> bool:
  if not passable(cell): return false
  if occupants(cell).is_empty() or _detector_match(entry.kind, cell) >= 0: return true
  var reaction := _reaction_at(entry, cell, turn + 1)
  if reaction.is_empty(): return allow_stack
  var fixed := _reaction_tiles(cell, origin)
  var excess: int = reaction.products.size() - fixed.size()
  return excess <= 0 or excess <= _open_neighbours(fixed).size()

func _enter(entry: Dictionary, cell: Vector2i, birth_turn: int, origin := NO_ORIGIN) -> void:
  if _capture(entry.kind, cell): return
  var reaction := _reaction_at(entry, cell, birth_turn)
  if reaction.is_empty():
    _spawn(entry, cell)
    return
  _remove(reaction.partner)
  var products: Array[Dictionary] = reaction.products
  events.append("Reaction produced %s." % _product_names(products))
  _place_products(products, _reaction_tiles(cell, origin))

func _reaction_at(entry: Dictionary, cell: Vector2i, birth_turn: int) -> Dictionary:
  for id in occupants(cell):
    var products := REACTIONS.collide(entry, particles[id], birth_turn)
    if not products.is_empty(): return {"partner": id, "products": products}
  return {}

func _reaction_tiles(cell: Vector2i, origin: Vector2i) -> Array[Vector2i]:
  var tiles: Array[Vector2i] = [cell]
  if origin != NO_ORIGIN: tiles.append(origin)
  return tiles

func _open_neighbours(fixed: Array[Vector2i]) -> Dictionary:
  var targets := {}
  for direction in DIRECTIONS:
    var cell := fixed[0] + direction
    if cell not in fixed and passable(cell) and occupants(cell).is_empty():
      targets[cell] = 1
  return targets

func _place_products(products: Array[Dictionary], fixed: Array[Vector2i]) -> void:
  var fixed_count := mini(fixed.size(), products.size())
  for index in range(fixed_count):
    _spawn(products[index], fixed[index])
  if products.size() > fixed_count:
    _pending_products = products.slice(fixed_count)
    _product_targets = _open_neighbours(fixed)

func _detector_match(kind: String, cell: Vector2i) -> int:
  var required: Array = detectors.get(offset(cell), [])
  var found := required.find(kind)
  if found >= 0: return found
  var family := CATALOG.family(kind)
  if not family.is_empty():
    found = required.find(family)
    if found >= 0: return found
  return required.find("any")

func _capture(kind: String, cell: Vector2i) -> bool:
  var match_index := _detector_match(kind, cell)
  if match_index < 0: return false
  detectors[offset(cell)].remove_at(match_index)
  events.append("Detected %s." % CATALOG.label(kind))
  return true

func _spawn(entry: Dictionary, cell: Vector2i, capture := true) -> void:
  if capture and _capture(entry.kind, cell): return
  var id: int = entry.get("id", 0)
  if id == 0:
    id = _next_id
    _next_id += 1
  entry.id = id
  entry.cell = cell
  particles[id] = entry
  if not cells.has(cell): cells[cell] = []
  cells[cell].append(id)

func _remove(id: int) -> Dictionary:
  var entry: Dictionary = particles[id]
  var cell: Vector2i = entry.cell
  cells[cell].erase(id)
  if cells[cell].is_empty(): cells.erase(cell)
  particles.erase(id)
  return entry

func _remember() -> void:
  events.clear()
  _history.append({"turn": turn, "inventory": inventory.duplicate(), "detectors": detectors.duplicate(true),
    "particles": particles.duplicate(true), "cells": cells.duplicate(true), "next_id": _next_id})
  if _history.size() > UNDO_LIMIT: _history.pop_front()

func _finish_turn() -> void:
  turn += 1
  _turn_steps.push_front(_queue_decays)
  _apply_w_fields()

func _queue_decays() -> void:
  var ids := _ordered_ids()
  ids.reverse()
  for id in ids:
    var entry: Dictionary = particles[id]
    if turn - int(entry.born) >= LIFETIME and REACTIONS.unstable(entry.kind):
      _turn_steps.push_front(_decay.bind(id))

func _decay(id: int) -> void:
  var entry: Dictionary = particles[id]
  var products := REACTIONS.decay(entry, turn)
  if products.is_empty(): return
  var fixed: Array[Vector2i] = [entry.cell]
  if products.size() > 1 + _open_neighbours(fixed).size():
    events.append("%s needs open neighbouring hexes to decay." % CATALOG.label(entry.kind))
    return
  _remove(id)
  events.append("%s decayed into %s." % [CATALOG.label(entry.kind), _product_names(products)])
  _place_products(products, fixed)

func _apply_w_fields() -> void:
  # Read the fields and their neighbours at the start of this phase. A
  # particle can drift only once, and a moved source cannot start a field.
  var proposals: Array[Dictionary] = []
  for source in _ordered_ids():
    var field: Dictionary = particles[source]
    if field.kind not in ["w_plus", "w_minus"]: continue
    for direction in DIRECTIONS:
      var from: Vector2i = field.cell + direction
      for id in occupants(from):
        proposals.append({"source": source, "centre": field.cell, "id": id, "from": from,
          "direction": direction, "attract": field.kind == "w_plus"})
  var moved := {}
  proposals.reverse()
  for proposal in proposals:
    _turn_steps.push_front(_apply_drift.bind(proposal, moved))

func _apply_drift(proposal: Dictionary, moved: Dictionary) -> void:
  var id: int = proposal.id
  if moved.has(id) or not particles.has(id) or particles[id].cell != proposal.from: return
  if not particles.has(proposal.source) or particles[proposal.source].cell != proposal.centre: return
  var direction: Vector2i = -proposal.direction if proposal.attract else proposal.direction
  var target: Vector2i = proposal.from + direction
  if not _can_enter(particles[id], target, proposal.from, proposal.attract): return
  _enter(_remove(id), target, turn, proposal.from)
  moved[id] = true

func _ordered_ids() -> Array:
  var positions := cells.keys()
  positions.sort()
  var ids := []
  for cell in positions: ids.append_array(cells[cell])
  return ids

func _product_names(products: Array[Dictionary]) -> String:
  var names := PackedStringArray()
  for result in products: names.append(CATALOG.label(result.kind))
  return ", ".join(names)
