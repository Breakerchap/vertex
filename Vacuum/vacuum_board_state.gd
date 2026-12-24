extends RefCounted

const REACTIONS = preload("res://Vacuum/vacuum_reactions.gd")
const CATALOG = preload("res://Particles/particle_catalog.gd")
const FORMAT = preload("res://Vacuum/vacuum_level.gd")
const DIRECTIONS: Array[Vector2i] = [
  Vector2i(0, 1), Vector2i(1, 0), Vector2i(1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(-1, 1)]
const LIFETIME := 5
const UNDO_LIMIT := 128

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
  events.assign(["Turn undone."])

func cleared() -> bool:
  if not particles.is_empty() or not inventory.is_empty(): return false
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
  if not particles.has(id) or cleared(): return choices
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
  return inventory.has(kind) and _can_enter(REACTIONS.particle(kind, turn + 1), cell)

func place(kind: String, cell: Vector2i) -> bool:
  if not can_place(kind, cell): return false
  _remember()
  inventory[kind] -= 1
  if inventory[kind] == 0: inventory.erase(kind)
  var direction := DIRECTIONS[0]
  _enter(REACTIONS.particle(kind, turn + 1), cell, direction, turn + 1)
  _finish_turn()
  return true

func move(id: int, target: Vector2i) -> bool:
  var choices := moves(id)
  if not choices.has(target): return false
  _remember()
  var start: Vector2i = particles[id].cell
  if choices[target] == 2:
    _finish_turn()
    if cleared(): return true
    if not particles.has(id) or particles[id].cell != start or not _can_move(particles[id], target, target - start):
      events.append("The move was interrupted.")
      _finish_turn()
      return true
  var direction := target - start
  if direction not in DIRECTIONS: direction /= 2
  var entry: Dictionary = particles[id]
  if entry.kind == "z_boson": _push(target, direction)
  _remove(id)
  _enter(entry, target, direction, turn + 1)
  _finish_turn()
  return true

func wait_turn() -> bool:
  if cleared(): return false
  _remember()
  _finish_turn()
  return true

func _can_move(entry: Dictionary, cell: Vector2i, direction: Vector2i) -> bool:
  if entry.kind != "z_boson": return _can_enter(entry, cell)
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

func _can_enter(entry: Dictionary, cell: Vector2i) -> bool:
  if not passable(cell): return false
  if occupants(cell).is_empty() or _detector_match(entry.kind, cell) >= 0: return true
  return _reacting_with(entry, cell, turn + 1) != 0

func _enter(entry: Dictionary, cell: Vector2i, direction: Vector2i, birth_turn: int) -> void:
  if _capture(entry.kind, cell): return
  var partner := _reacting_with(entry, cell, birth_turn)
  if partner == 0:
    _spawn(entry, cell)
    return
  var products := REACTIONS.collide(entry, _remove(partner), birth_turn)
  events.append("Reaction produced %s." % _product_names(products))
  _scatter(products, cell, direction)

func _reacting_with(entry: Dictionary, cell: Vector2i, birth_turn: int) -> int:
  for id in occupants(cell):
    if not REACTIONS.collide(entry, particles[id], birth_turn).is_empty(): return id
  return 0

func _scatter(products: Array[Dictionary], centre: Vector2i, direction: Vector2i) -> void:
  var landing := [centre]
  var first := DIRECTIONS.find(direction)
  for i in range(DIRECTIONS.size()):
    var cell := centre + DIRECTIONS[(first + i) % DIRECTIONS.size()]
    if passable(cell): landing.append(cell)
  for product in products:
    var target := centre
    for cell in landing:
      if occupants(cell).is_empty() or _detector_match(product.kind, cell) >= 0:
        target = cell
        break
    _spawn(product, target)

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
  _apply_w_fields()
  for id in _ordered_ids():
    var entry: Dictionary = particles[id]
    if turn - int(entry.born) < LIFETIME or not REACTIONS.unstable(entry.kind): continue
    var products := REACTIONS.decay(entry, turn)
    if products.is_empty(): continue
    _remove(id)
    events.append("%s decayed into %s." % [CATALOG.label(entry.kind), _product_names(products)])
    _scatter(products, entry.cell, DIRECTIONS[0])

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
  for proposal in proposals:
    var id: int = proposal.id
    if moved.has(id) or not particles.has(id) or particles[id].cell != proposal.from: continue
    if not particles.has(proposal.source) or particles[proposal.source].cell != proposal.centre: continue
    var direction: Vector2i = -proposal.direction if proposal.attract else proposal.direction
    var target: Vector2i = proposal.from + direction
    if not proposal.attract and not _can_enter(particles[id], target): continue
    _enter(_remove(id), target, direction, turn)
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
