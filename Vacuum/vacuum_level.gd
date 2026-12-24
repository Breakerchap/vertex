extends RefCounted

const PARTICLES = preload("res://Particles/particle_catalog.gd")
const MAX_SIZE := 24
const MAX_INVENTORY := 100
const EMPTY_SOURCE := "9 x 7;\n"

static func parse(source: String) -> Dictionary:
  var text := LevelParser.mask_comments(source)
  var statement := RegEx.create_from_string(
    "(?im)\\G\\s*(?:(\\d+)\\s*x\\s*(\\d+)\\s*;|([a-z_]+)\\s*:\\h*(?:\\{([^}]*)\\}\\h*;?|([^;{\\r\\n]*)(?:;|(?=\\r?$))))")
  var level := {"width": 0, "height": 0, "shape": "rectangle", "title": "", "hint": "", "order": 0, "two_star": -1, "three_star": -1,
    "particles": {}, "detectors": {}, "walls": {}, "inventory": {}, "locations": {}}
  var declarations: Array[Dictionary] = []
  var seen := {}
  var offset := 0
  while not text.substr(offset).strip_edges().is_empty():
    var found := statement.search(text, offset)
    if found == null:
      return _error(text, offset, "Expected a board size or a Vacuum declaration.")
    offset = found.get_end()
    if not found.get_string(1).is_empty():
      if level.width != 0: return _error(text, found.get_start(1), "Duplicate board size.")
      level.width = found.get_string(1).to_int()
      level.height = found.get_string(2).to_int()
      if not _valid_size(level.width, level.height):
        return _error(text, found.get_start(1), "Width and height must be between 1 and %d." % MAX_SIZE)
      level.locations["size"] = [Vector2i(found.get_start(1), offset)]
      continue
    var key := found.get_string(3).to_lower()
    var start := found.get_start(3)
    if key in ["title", "hint", "shape", "order", "two_star", "three_star"] and found.get_start(4) == -1:
      var value := found.get_string(5).strip_edges().trim_prefix('"').trim_suffix('"')
      if seen.has(key): return _error(text, start, "Duplicate %s." % key)
      if key == "shape" and value.to_lower() not in ["rectangle", "hexagon"]:
        return _error(text, start, "Shape must be rectangle or hexagon.")
      if key == "order" and (not value.is_valid_int() or value.to_int() < 1):
        return _error(text, start, "Order must be a positive integer.")
      if key in ["two_star", "three_star"] and (not value.is_valid_int() or value.to_int() < 0):
        return _error(text, start, "Star targets must be non-negative whole turns.")
      level[key] = value.to_lower() if key == "shape" else (value.to_int() if key in ["order", "two_star", "three_star"] else value)
      seen[key] = true
      level.locations[key] = [Vector2i(start, start + text.substr(start, offset - start).strip_edges(false, true).length())]
    elif key in ["particle", "detector", "wall", "inventory"] and found.get_start(4) != -1:
      var block_end := found.get_end(4) + 1
      declarations.append({"kind": key, "body": found.get_string(4), "start": start,
        "end": offset if text[offset - 1] == ";" else block_end})
    else:
      return _error(text, start, "Invalid %s declaration." % key)
  if level.width == 0: return {"error": "Add a size such as 9 x 7;"}
  if level.three_star >= 0 and (level.two_star < 0 or level.three_star > level.two_star):
    return {"error": "The three-star target must be no greater than the two-star target."}
  var position := "x\\s*=\\s*(-?\\d+)\\s*,\\s*y\\s*=\\s*(-?\\d+)"
  var cell_pattern := RegEx.create_from_string("(?i)^\\s*" + position + "(?:\\s*,\\s*\\[([^\\]]*)\\])?\\s*$")
  var inventory_pattern := RegEx.create_from_string("^\\s*\\[([^\\]]*)\\]\\s*$")
  for declaration in declarations:
    var kind: String = declaration.kind
    var start: int = declaration.start
    if kind == "inventory":
      var found := inventory_pattern.search(declaration.body)
      if found == null: return _error(text, start, "Use inventory: {[particle, particle]}.")
      var names := _parse_particles(found.get_string(1), false)
      if names.is_empty(): return _error(text, start, "Inventory needs a list of known particles.")
      for name in names:
        level.inventory[name] = level.inventory.get(name, 0) + 1
      if not level.locations.has("inventory"): level.locations.inventory = []
      level.locations.inventory.append(Vector2i(start, declaration.end))
      continue
    var found := cell_pattern.search(declaration.body)
    if found == null: return _error(text, start, "Use x=0, y=0 followed by a particle list for particles and detectors.")
    var x := found.get_string(1).to_int()
    var y := found.get_string(2).to_int()
    if x < 0 or y < 0 or x >= level.width or y >= level.height:
      return _error(text, start, "Cell (%d, %d) is outside the board." % [x, y])
    var cell := Vector2i(x, y)
    var entries: Dictionary = level[kind + "s"]
    if entries.has(cell): return _error(text, start, "Duplicate %s at %s." % [kind, str(cell)])
    level.locations[_cell_key(kind, cell)] = [Vector2i(start, declaration.end)]
    if kind == "wall":
      if found.get_start(3) != -1: return _error(text, start, "A wall only needs x and y.")
      entries[cell] = true
      continue
    var names := _parse_particles(found.get_string(3), kind == "detector")
    if names.is_empty() or (kind == "particle" and names.size() != 1):
      return _error(text, start, "Specify %s." % ("one known particle" if kind == "particle" else "the required particles"))
    entries[cell] = names[0] if kind == "particle" else names
  for cell in level.walls:
    if level.particles.has(cell) or level.detectors.has(cell):
      return {"error": "Wall %s overlaps a starting particle or detector." % str(cell)}
  for collection in [level.particles, level.detectors, level.walls]:
    for cell in collection:
      if not is_valid_cell(level, cell):
        return _error(text, 0, "Cell %s is outside the %s board." % [str(cell), level.shape])
  var inventory_size := 0
  for count in level.inventory.values(): inventory_size += int(count)
  if inventory_size > MAX_INVENTORY: return {"error": "Inventory is limited to %d particles." % MAX_INVENTORY}
  return level

static func is_valid_cell(level: Dictionary, cell: Vector2i) -> bool:
  if cell.x < 0 or cell.y < 0 or cell.x >= level.width or cell.y >= level.height: return false
  if level.get("shape", "rectangle") != "hexagon": return true
  # Measure heights in half-cell units to account for staggered columns.
  var centre_x : float = float(level.width - 1) * 0.5
  var centre_y := float(level.height - 1) + (0.5 if level.width % 2 == 0 else float((int(level.width) / 2) % 2))
  var vertical := float(cell.y * 2 + cell.x % 2)
  var reach := maxf(1.0, float(level.height - 1) - absf(float(cell.x) - centre_x))
  return absf(vertical - centre_y) <= reach + 0.0001

static func playable(level: Dictionary) -> String:
  if level.has("error"): return level.error
  if level.particles.is_empty() and level.inventory.is_empty(): return "Add a starting particle or some inventory."
  if level.detectors.is_empty(): return "Add a detector to give particles a way off the board."
  return ""

static func apply_changes(source: String, before: Dictionary, after: Dictionary) -> String:
  var old := _declarations(before)
  var updated := _declarations(after)
  var edits: Array[Dictionary] = []
  var additions := PackedStringArray()
  for key in before.locations:
    var replacement: String = updated.get(key, "")
    if old.get(key, "") == replacement: continue
    for span in before.locations[key]:
      edits.append({"span": span, "text": replacement})
      replacement = ""
  for key in updated:
    if not before.locations.has(key): additions.append(updated[key])
  edits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.span.x > b.span.x)
  for edit in edits:
    source = source.left(edit.span.x) + edit.text + source.substr(edit.span.y)
  if not additions.is_empty(): source += ("\n" if not source.ends_with("\n") else "") + "\n".join(additions) + "\n"
  return source

static func _declarations(level: Dictionary) -> Dictionary:
  var lines := {}
  for field in ["title", "hint"]:
    if not str(level[field]).is_empty(): lines[field] = "%s: %s;" % [field, level[field]]
  if level.order > 0: lines.order = "order: %d;" % level.order
  for field in ["two_star", "three_star"]:
    if int(level.get(field, -1)) >= 0: lines[field] = "%s: %d;" % [field, level[field]]
  lines["size"] = "%d x %d;" % [level.width, level.height]
  if level.get("shape", "rectangle") != "rectangle": lines.shape = "shape: %s;" % level.shape
  for kind in ["wall", "particle", "detector"]:
    var entries: Dictionary = level[kind + "s"]
    var cells := entries.keys()
    cells.sort()
    for cell in cells:
      var body := "x=%d, y=%d" % [cell.x, cell.y]
      if kind == "particle": body += ", [%s]" % entries[cell]
      if kind == "detector": body += ", [%s]" % ", ".join(entries[cell])
      lines[_cell_key(kind, cell)] = "%s: {%s};" % [kind, body]
  if not level.inventory.is_empty():
    var names := PackedStringArray()
    for name in PARTICLES.TYPES:
      for i in range(int(level.inventory.get(name, 0))): names.append(name)
    lines.inventory = "inventory: {[%s]};" % ", ".join(names)
  return lines

static func _cell_key(kind: String, cell: Vector2i) -> String:
  return "%s:%d,%d" % [kind, cell.x, cell.y]

static func _parse_particles(text: String, selectors: bool) -> Array[String]:
  var names: Array[String] = []
  for token in text.split(","):
    var name := PARTICLES.current_name(token.strip_edges().to_lower())
    if not PARTICLES.TYPES.has(name) and not (selectors and (name in PARTICLES.QUARK_FAMILIES or name == "any")):
      return []
    names.append(name)
  return names

static func _valid_size(width: int, height: int) -> bool:
  return width > 0 and width <= MAX_SIZE and height > 0 and height <= MAX_SIZE

static func _error(text: String, offset: int, message: String) -> Dictionary:
  while offset < text.length() and text[offset] in [" ", "\t", "\r", "\n"]: offset += 1
  return {"error": "Line %d. %s" % [text.left(offset).count("\n") + 1, message]}
