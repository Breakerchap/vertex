extends RefCounted

const OFFSETS := [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]

## Adjacent rail tiles automatically form a network; no track IDs are needed.
static func destinations(rails: Array[Node]) -> Dictionary:
  var track := {}
  for rail in rails:
    track[_cell(rail)] = rail
  var next_cells := {}
  _map_track(track, next_cells)
  return next_cells

## Render the actual perimeter for a closed circuit, not every adjacent tile.
## For unfinished networks, show the available orthogonal connections instead.
static func connection_masks(rails: Array[Node]) -> Dictionary:
  var track := {}
  for rail in rails:
    track[_cell(rail)] = rail
  var linked := {}
  var routes := destinations(rails)
  for origin in routes:
    var destination: Vector2i = routes[origin]
    var heading := OFFSETS.find(destination - origin)
    linked[origin] = int(linked.get(origin, 0)) | (1 << heading)
    linked[destination] = int(linked.get(destination, 0)) | (1 << posmod(heading + 2, 4))
  var masks := {}
  for cell in track:
    var mask := int(linked.get(cell, 0))
    if not linked.has(cell):
      for heading in range(OFFSETS.size()):
        if track.has(cell + OFFSETS[heading]): mask |= 1 << heading
    masks[track[cell]] = mask
  return masks

## Each part is (sprite index, clockwise quarter turns).
## Original artwork: end opens W; bend opens W+N; straight opens E+W.
static func sprite_parts(mask: int) -> Array[Vector2i]:
  match mask:
    0: return [Vector2i(0, 0)]
    1: return [Vector2i(1, 2)]
    2: return [Vector2i(1, 3)]
    4: return [Vector2i(1, 0)]
    8: return [Vector2i(1, 1)]
    3: return [Vector2i(2, 2)]
    6: return [Vector2i(2, 3)]
    12: return [Vector2i(2, 0)]
    9: return [Vector2i(2, 1)]
    5: return [Vector2i(3, 0)]
    10: return [Vector2i(3, 1)]
  # Junctions have no dedicated artwork and cannot carry riders. Compose
  # the supplied straight/end sprites to show all available connections.
  var parts: Array[Vector2i] = []
  if (mask & 5) == 5:
    parts.append(Vector2i(3, 0))
    mask &= ~5
  if (mask & 10) == 10:
    parts.append(Vector2i(3, 1))
    mask &= ~10
  for heading in range(4):
    if mask & (1 << heading):
      parts.append(Vector2i(1, posmod(heading + 2, 4)))
  return parts

## Include the selected rail and all its orthogonally connected neighbours.
static func connected_rails(buildings: Array[Node], selected: Node) -> Array[Node]:
  var track := {}
  for building in buildings:
    if is_instance_valid(building) and (building.get_meta("kind", "") == "rail" or building.get_meta("grid_layer", "") == "rail"):
      track[_cell(building)] = building
  var first := _cell(selected)
  var pending: Array[Vector2i] = [first]
  var visited := {first: true}
  var connected: Array[Node] = []
  while not pending.is_empty():
    var cell: Vector2i = pending.pop_back()
    if not track.has(cell): continue
    connected.append(track[cell])
    for offset in OFFSETS:
      var neighbour: Vector2i = cell + offset
      if track.has(neighbour) and not visited.has(neighbour):
        visited[neighbour] = true
        pending.append(neighbour)
  return connected

## A simple open track is an unbranched path with two ends. Choose its
## canonical start in screen order so placement order cannot change direction.
static func _open_paths(track: Dictionary, loops: Dictionary) -> Array:
  var ends: Array[Vector2i] = []
  for cell in track:
    if not loops.has(cell) and _neighbours(track, cell).size() == 1:
      ends.append(cell)
  ends.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y < b.y or (a.y == b.y and a.x < b.x))
  var visited := {}
  var paths := []
  for start in ends:
    if visited.has(start): continue
    var path: Array[Vector2i] = [start]
    var seen := {start: true}
    while true:
      var current: Vector2i = path.back()
      var next := _neighbours(track, current)
      if path.size() > 1: next.erase(path[path.size() - 2])
      if next.is_empty():
        if path.size() > 1:
          paths.append(path)
          for cell in path: visited[cell] = true
        break
      if next.size() != 1 or seen.has(next[0]) or loops.has(next[0]): break
      seen[next[0]] = true
      path.append(next[0])
  return paths

static func _neighbours(track: Dictionary, cell: Vector2i) -> Array[Vector2i]:
  var neighbours: Array[Vector2i] = []
  for offset in OFFSETS:
    if track.has(cell + offset): neighbours.append(cell + offset)
  return neighbours

## Plan a simultaneous one-tile move. All riders on an open track shuttle
## together: reverse at an occupied end, preserve spacing, and never overlap.
## The mutable directions dictionary belongs to this simulation, not the rails.
static func plan(rails: Array[Node], buildings: Array[Node], directions: Dictionary) -> Dictionary:
  var track := {}
  var occupied := {}
  for rail in rails: track[_cell(rail)] = rail
  for building in buildings: occupied[_cell(building)] = building
  var next_cells := destinations(rails)
  for raw_path in _open_paths(track, next_cells):
    var path: Array[Vector2i] = raw_path
    var first: Vector2i = path[0]
    var last: Vector2i = path.back()
    var reversed := path.any(func(cell: Vector2i) -> bool: return track[cell].counterclockwise)
    var direction := int(directions.get(first, -1 if reversed else 1))
    # Neither direction is possible when riders span both ends.
    if occupied.has(first) and occupied.has(last): continue
    if (direction == 1 and occupied.has(last)) or (direction == -1 and occupied.has(first)):
      direction *= -1
    directions[first] = direction
    for index in range(path.size()):
      var destination := index + direction
      if destination >= 0 and destination < path.size():
        next_cells[path[index]] = path[destination]
  var moves := {}
  var arrows := {}
  for origin in next_cells:
    var target: Vector2i = next_cells[origin]
    arrows[origin] = target - origin
    if occupied.has(origin): moves[occupied[origin]] = target
  return {"moves": moves, "arrows": arrows}

static func apply_moves(moves: Dictionary) -> void:
  for building in moves:
    if is_instance_valid(building):
      building.global_position = Vector2(moves[building]) * SimulationGrid.CELL

static func advance(rails: Array[Node], buildings: Array[Node], directions := {}) -> void:
  apply_moves(plan(rails, buildings, directions).moves)

static func _map_track(track: Dictionary, next_cells: Dictionary) -> void:
  var visited := {}
  for initial in track:
    if visited.has(initial): continue
    var component: Array[Vector2i] = [initial]
    var top_left: Vector2i = initial
    visited[initial] = true
    var index := 0
    while index < component.size():
      var cell := component[index]
      index += 1
      if cell.y < top_left.y or (cell.y == top_left.y and cell.x < top_left.x):
        top_left = cell
      for offset in OFFSETS:
        var neighbour: Vector2i = cell + offset
        if track.has(neighbour) and not visited.has(neighbour):
          visited[neighbour] = true
          component.append(neighbour)
    if component.size() < 4 or not track.has(top_left + Vector2i.RIGHT):
      continue
    var loop := _outer_loop(track, top_left)
    if loop.size() != component.size(): continue
    var counterclockwise := loop.any(func(cell: Vector2i) -> bool: return track[cell].counterclockwise)
    var turn := -1 if counterclockwise else 1
    for i in range(loop.size()):
      next_cells[loop[i]] = loop[posmod(i + turn, loop.size())]

## Follow the exterior clockwise so short rectangles can contain adjacent rail
## cells across the loop, without treating those connections as extra turns.
static func _outer_loop(track: Dictionary, start: Vector2i) -> Array[Vector2i]:
  var loop: Array[Vector2i] = [start]
  var seen := {start: true}
  var cell := start + Vector2i.RIGHT
  var heading := 0
  while cell != start:
    if seen.has(cell): return []
    seen[cell] = true
    loop.append(cell)
    for turn in [-1, 0, 1, 2]:
      var next_heading := posmod(heading + turn, OFFSETS.size())
      var next_cell: Vector2i = cell + OFFSETS[next_heading]
      if track.has(next_cell):
        cell = next_cell
        heading = next_heading
        break
  return loop

static func _cell(building: Node2D) -> Vector2i:
  return Vector2i((building.global_position / SimulationGrid.CELL).round())
