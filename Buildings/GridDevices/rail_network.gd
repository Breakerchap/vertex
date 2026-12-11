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

## Follow each closed, orthogonally connected loop one cell per grid tick.
static func advance(rails: Array[Node], buildings: Array[Node]) -> void:
  var next_cells := destinations(rails)
  # Look up every destination before moving any riders.
  var moves := {}
  for building in buildings:
    var cell := _cell(building)
    if next_cells.has(cell):
      moves[building] = next_cells[cell]
  for building in moves:
    building.global_position = Vector2(moves[building]) * SimulationGrid.CELL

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
