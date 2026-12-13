class_name LevelParser
extends RefCounted

const CATALOG = preload("res://Buildings/building_catalog.gd")
const PARTICLES = preload("res://Particles/particle_catalog.gd")
const PARTICLE_TOKEN := "[a-zA-Z_][a-zA-Z_0-9]*|[(),]"
const MEDAL_BLOCKS := ["throughput_medal", "cost_medal", "star_medal"]
# Historical levels used four grid ticks per step (one second at 60 Hz).
# Keep this conversion fixed even if simulation timing changes later.
const LEGACY_RATE_DIVISOR := 4.0
const DEFAULT_PERIOD := 4.0

static func mask_comments(source: String) -> String:
  var lines := PackedStringArray()
  for line in source.split("\n"):
    var comment := line.find("#")
    lines.append(line if comment < 0 else line.left(comment) + " ".repeat(line.length() - comment))
  return "\n".join(lines)

static func find_metadata(text: String, chapter := false) -> Array[RegExMatch]:
  var metadata := RegEx.new()
  metadata.compile("(?im)^\\h*(title|hint|rotation|order|physics)\\h*:\\h*([^;\\r\\n]+)(;|\\r?$)")
  var matches := metadata.search_all(text)
  if chapter: return matches
  return matches.filter(func(item: RegExMatch) -> bool:
    return item.get_string(1).to_lower() == "order" or item.get_string(3) == ";"
  )

# Gravity is source-only, including when written after another declaration.
static func _find_gravity(text: String) -> Array[RegExMatch]:
  var declaration := RegEx.new()
  declaration.compile("(?im)(?:^|(?<=;))\\h*gravity\\h*:\\h*([^;\\r\\n]*)(;|\\r?$)")
  return declaration.search_all(text)

static func _without_metadata(text: String) -> String:
  for item in find_metadata(text):
    text = text.left(item.get_start()) + " ".repeat(item.get_end() - item.get_start()) + text.substr(item.get_end())
  for item in _find_gravity(text):
    text = text.left(item.get_start()) + " ".repeat(item.get_end() - item.get_start()) + text.substr(item.get_end())
  return text

static func find_dimensions(text: String) -> RegExMatch:
  var dimensions := RegEx.new()
  dimensions.compile("(?i)(\\d+)\\s*x\\s*(\\d+)")
  return dimensions.search(_without_metadata(text))

static func find_blocks(text: String) -> Array[RegExMatch]:
  var blocks := RegEx.new()
  var names: Array = CATALOG.SCENES.keys()
  names.append_array(MEDAL_BLOCKS + ["rate_medal", "clear", "star", "goal", "inventory", "inventory_piece", "no_build", "magnetic_field", "mirror", "pinball", "flipper", "bouncer", "ramp", "multiball"])
  blocks.compile("(?is)\\b(" + "|".join(names) + ")\\s*:\\s*\\{([^}]*)\\}[ \\t]*;?")
  var masked := _without_metadata(text)
  var matches := blocks.search_all(masked)
  var shorthand := RegEx.new()
  shorthand.compile("(?im)(?:^|(?<=;))\\h*(flipper|bouncer)\\h*:\\h*(\\d+\\h*,\\h*\\d+[^;\\r\\n]*);")
  matches.append_array(shorthand.search_all(masked))
  matches.sort_custom(func(a: RegExMatch, b: RegExMatch) -> bool: return a.get_start() < b.get_start())
  return matches

static func parse(source: String) -> Dictionary:
  var text := mask_comments(source)
  var size_match := find_dimensions(text)
  if size_match == null:
    return {"error": "Missing grid size (for example 15 x 7)."}
  var data := {"width": int(size_match.get_string(1)), "height": int(size_match.get_string(2)), "medals": {}, "stars": [], "buildings": [], "inventory": {}, "no_build_areas": [], "title": "", "rotation_steps": 8, "legacy_rates": false}
  if data.width <= 0 or data.height <= 0:
    return {"error": "Grid dimensions must be positive."}
  for item in find_metadata(text):
    var key := item.get_string(1).to_lower()
    var value := item.get_string(2).strip_edges().trim_prefix('"').trim_suffix('"')
    if key == "rotation":
      if value not in ["4", "8"]: return {"error": "Rotation must be 4 or 8 directions."}
      data.rotation_steps = int(value)
    elif key == "title":
      data.title = value
    elif key == "physics":
      if data.has("physics"): return {"error": "Duplicate physics declaration."}
      if value.to_lower() not in ["true", "false"]: return {"error": "Physics must be true or false."}
      data.physics = value.to_lower() == "true"
  var gravity_declarations := _find_gravity(text)
  data.gravity = Vector2.ZERO
  if gravity_declarations.size() > 1: return {"error": "Duplicate gravity declaration."}
  if not gravity_declarations.is_empty():
    var declaration := gravity_declarations[0]
    var parts := declaration.get_string(1).split(",")
    if declaration.get_string(2) != ";" or parts.size() != 2:
      return {"error": "Gravity must use gravity: NE, 0.5;"}
    var heading := SimulationGrid.DIRECTIONS.find(parts[0].strip_edges().to_upper())
    var amount := parts[1].strip_edges()
    if heading < 0 or not amount.is_valid_float():
      return {"error": "Gravity requires a compass direction and a nonnegative number of tiles per tick."}
    var strength := amount.to_float()
    if not is_finite(strength) or strength < 0.0:
      return {"error": "Gravity strength must be finite and nonnegative."}
    data.gravity = SimulationGrid.VECTORS[heading].normalized() * strength
  var blocks := find_blocks(text)
  if data.get("physics", false):
    if gravity_declarations.is_empty(): data.gravity = Vector2.DOWN
    return _parse_physics(data, blocks)
  for block in blocks:
    if block.get_string(1).to_lower() in ["pinball", "flipper", "bouncer", "ramp", "multiball"]:
      return {"error": "Add physics: true; to use continuous pinball pieces."}
  var legacy_suffix := RegEx.new()
  legacy_suffix.compile("(?i)/s\\b")
  for block in blocks:
    if block.get_string(1).to_lower() in ["goal", "rate_medal", "throughput_medal", "star_medal"] and legacy_suffix.search(block.get_string(2)) != null:
      data.legacy_rates = true
  var old_goals: Array[Dictionary] = []
  for block in blocks:
    var kind := building_kind(block.get_string(1))
    var body := block.get_string(2)
    match kind:
      "goal":
        var result := _parse_goal(body)
        if result.has("error"):
          return result
        old_goals.append(result)
      "clear":
        if data.has("clear_ids") or data.has("clear_count"): return {"error": "Duplicate clear declaration."}
        var clear_rule := _parse_clear(body)
        if clear_rule.has("error"): return clear_rule
        data.merge(clear_rule)
      "rate_medal", "throughput_medal", "cost_medal":
        var medal := "cost" if kind == "cost_medal" else "throughput"
        if data.medals.has(medal): return {"error": "Duplicate " + medal + " medal declaration."}
        var assignment := body.strip_edges().split("=", true, 1)
        if medal == "throughput" and assignment.size() == 2 and assignment[0].strip_edges().to_lower() == "time":
          var time_limit := _parse_period(assignment[1])
          if time_limit <= 0.0: return {"error": "The timed Throughput medal needs a positive time in grid ticks."}
          data.throughput_time = time_limit
          data.medals.throughput = DEFAULT_PERIOD
          continue
        if medal == "throughput" and ":" in body:
          var rule := _parse_star_medal(body, kind == "throughput_medal")
          if rule.has("error"): return rule
          if rule.periods.is_empty() or rule.has("cost") or rule.has("time") or rule.hit_stars or not rule.no_buildings.is_empty():
            return {"error": "The Throughput medal accepts only output conditions."}
          data.throughput_rule = rule
          data.medals.throughput = float(rule.periods.get("any", DEFAULT_PERIOD))
          continue
        var amount := _parse_output_period(body, kind == "throughput_medal") if medal == "throughput" else _parse_cost_limit(body)
        if medal == "throughput" and amount <= 0.0: return {"error": "The Throughput medal needs a positive period in ticks."}
        if medal == "cost" and amount < 0.0: return {"error": "The Cost medal needs a nonnegative cost limit."}
        data.medals[medal] = amount
      "star_medal":
        var result := _parse_star_medal(body)
        if result.has("error"): return result
        if not data.medals.has("star"): data.medals.star = []
        data.medals.star.append(result)
      "star":
        var result := _parse_no_build(body, data.width, data.height)
        if result.has("error") or result.area.size != Vector2i.ONE:
          return {"error": "A star needs a single x and y coordinate inside the grid."}
        if result.area.position in data.stars: return {"error": "A cell can only contain one star."}
        data.stars.append(result.area.position)
      "inventory":
        var result := _parse_inventory(body, data.inventory)
        if result.has("error"):
          return result
      "inventory_piece":
        var piece := parse_inventory_piece(body)
        if piece.has("error"): return piece
        if not data.has("inventory_variants"): data.inventory_variants = {}
        var key := "%s:%d" % [piece.entry.kind, data.inventory_variants.size() + 1]
        data.inventory_variants[key] = piece.entry
        data.inventory[key] = piece.count
      "no_build":
        var result := _parse_no_build(body, data.width, data.height)
        if result.has("error"):
          return result
        data.no_build_areas.append(result.area)
      _:
        var result := parse_building(kind, body, data.width, data.height, data.legacy_rates)
        if result.has("error"):
          return result
        data.buildings.append_array(result.entries)
  if data.medals.is_empty() and not old_goals.is_empty():
    data.medals = _medals_from_goals(old_goals)
  elif data.medals.size() != MEDAL_BLOCKS.size() or not old_goals.is_empty():
    return {"error": "Define a throughput_medal, cost_medal and star_medal together."}
  var occupied := {}
  var detector_ids := {}
  for building in data.buildings:
    var cell := Vector2i(building.x, building.y)
    var key := CATALOG.occupancy_key(building.kind, cell, building.facing)
    if occupied.has(key):
      return {"error": "Overlapping buildings at (%d, %d)." % [cell.x, cell.y]}
    occupied[key] = true
    if building.has("id"):
      if building.kind != "detector": return {"error": "Only detectors may have an id."}
      var id := str(building.id)
      if not _valid_detector_id(id): return {"error": "Invalid detector id: " + id}
      if detector_ids.has(id): return {"error": "Duplicate detector id: " + id}
      detector_ids[id] = true
  for id in data.get("clear_ids", []):
    if not detector_ids.has(id): return {"error": "Unknown detector in clear objective: " + id}
  if data.has("clear_count"):
    var target: String = data.clear_count.key
    if "@" in target and not detector_ids.has(target.get_slice("@", 1)):
      return {"error": "Unknown detector in count objective: " + target.get_slice("@", 1)}
  var rules: Array = data.medals.star.duplicate()
  if data.has("throughput_rule"): rules.append(data.throughput_rule)
  for rule in rules:
    for key in rule.periods:
      if "@" in key and not detector_ids.has(key.get_slice("@", 1)):
        return {"error": "Unknown detector in output objective: " + key.get_slice("@", 1)}
  return data

# The same source coordinates, building declarations and medal names are
# used by continuous-physics levels. Only the meaning of points changes.
static func _parse_physics(data: Dictionary, blocks: Array[RegExMatch]) -> Dictionary:
  var settings := _parse_pinball("")
  var pinball_found := false
  for block in blocks:
    if block.get_string(1).to_lower() != "pinball": continue
    if pinball_found: return {"error": "Duplicate pinball declaration."}
    pinball_found = true
    settings = _parse_pinball(block.get_string(2))
    if settings.has("error"): return settings
  var pieces: Array[Dictionary] = []
  var ramps: Array[Dictionary] = []
  var occupied := {}
  var ids := {}
  var seen := {}
  var launchers := 0
  var targets := 0
  var controls := {}
  var bonus := {"targets": 3, "ramps": 2, "balls": 2, "points": 800}
  for block in blocks:
    var kind := building_kind(block.get_string(1))
    var body := block.get_string(2)
    if kind == "pinball": continue
    if kind == "multiball":
      if seen.has(kind): return {"error": "Duplicate multiball declaration."}
      seen[kind] = true
      for part in body.split(",", false):
        var pair := part.strip_edges().split("=", true, 1)
        if pair.size() != 2: return {"error": "Use key=integer in multiball."}
        var key := pair[0].strip_edges().to_lower()
        var value := pair[1].strip_edges()
        if not bonus.has(key) or not value.is_valid_int() or value.to_int() < 0 or value.to_int() > 100000:
          return {"error": "Invalid multiball option: " + part}
        bonus[key] = value.to_int()
      if bonus.balls < 1 or bonus.balls > 3 or bonus.targets + bonus.ramps < 1:
        return {"error": "Multiball needs 1–3 bonus balls and at least one qualification."}
      continue
    if kind in ["clear", "throughput_medal", "cost_medal", "star_medal"]:
      if seen.has(kind): return {"error": "Duplicate score objective: " + kind}
      seen[kind] = true
      var clauses := body.strip_edges().split(";", false)
      var points := -1
      for clause in clauses:
        var pair := clause.strip_edges().split("=", true, 1)
        if pair.size() != 2: return {"error": "Score objectives use points=integer."}
        var key := pair[0].strip_edges().to_lower()
        var value := pair[1].strip_edges()
        if key == "points" and points < 0 and value.is_valid_int(): points = value.to_int()
        elif kind == "star_medal" and key == "no_losses" and value.to_lower() == "true": pass
        else: return {"error": "Unknown score objective condition: " + clause}
      if points <= 0 or points > 100000000: return {"error": "Score objective needs positive points."}
      settings[kind.trim_suffix("_medal")] = points
      continue
    if kind == "ramp":
      var ramp := _parse_physics_ramp(body, data.width, data.height)
      if ramp.has("error"): return ramp
      if ids.has(ramp.id): return {"error": "Duplicate physics target/ramp id: " + ramp.id}
      ids[ramp.id] = true
      ramps.append(ramp)
      continue
    if kind not in ["wall", "edge_wall", "reflector", "emitter", "detector", "pusher", "flipper", "bouncer", "gate", "glass", "holder", "filter", "magnet", "rail"]:
      return {"error": "Unsupported continuous-physics declaration: " + kind}
    # Reuse the regular coordinate/range, facing and fixed-building parser.
    var base_kind := "reflector" if kind == "flipper" else ("pusher" if kind == "bouncer" else kind)
    if kind in ["flipper", "bouncer"]:
      var coordinates := RegEx.new()
      coordinates.compile("^\\s*(\\d+)\\s*,\\s*(\\d+)(?=\\s*(?:,|$))")
      var compact := coordinates.search(body)
      if compact != null:
        body = "x=" + compact.get_string(1) + ", y=" + compact.get_string(2) + body.substr(compact.get_end())
    var result := parse_building(base_kind, body, data.width, data.height)
    if result.has("error"): return result
    for entry in result.entries:
      entry.physics_kind = kind
      var cell := Vector2i(entry.x, entry.y)
      var occupancy := CATALOG.occupancy_key(base_kind, cell, entry.facing)
      if occupied.has(occupancy): return {"error": "Overlapping physics pieces at (%d, %d)." % [cell.x, cell.y]}
      occupied[occupancy] = true
      if kind == "emitter":
        launchers += 1
        if entry.particles.is_empty(): entry.particles.append("z_boson")
        if entry.particles.size() != 1 or entry.particles[0] == "gluon":
          return {"error": "A pinball emitter needs one non-gluon particle type."}
      if kind == "flipper":
        var control := str(entry.get("control", "left"))
        if control not in ["left", "right"]: return {"error": "Flipper control must be left or right."}
        var length := str(entry.get("length", "1.55"))
        var stroke := str(entry.get("stroke", "55"))
        if not length.is_valid_float() or not is_finite(length.to_float()) or length.to_float() < 0.5 or length.to_float() > 3.0:
          return {"error": "Flipper length must be between 0.5 and 3 tiles."}
        if not stroke.is_valid_float() or not is_finite(stroke.to_float()) or stroke.to_float() < 15.0 or stroke.to_float() > 90.0:
          return {"error": "Flipper stroke must be 15–90 degrees."}
        entry.control = control
        entry.length = length.to_float()
        entry.stroke = stroke.to_float()
        controls[control] = true
      if kind in ["bouncer", "pusher", "detector"]:
        var amount := str(entry.get("points", "100" if kind != "detector" else "400"))
        if not amount.is_valid_int() or amount.to_int() < 0 or amount.to_int() > 100000:
          return {"error": "Physics points must be a nonnegative integer."}
        entry.points = amount.to_int()
        if kind != "detector":
          var kick := str(entry.get("kick", "3.5"))
          if not kick.is_valid_float() or not is_finite(kick.to_float()) or kick.to_float() < 0.0 or kick.to_float() > 12.0:
            return {"error": "Bouncer kick must be 0–12 tiles per second."}
          entry.kick = kick.to_float()
        else:
          if not entry.has("id"): entry.id = "target%d" % (targets + 1)
          if not _valid_detector_id(entry.id) or ids.has(entry.id): return {"error": "Invalid or duplicate physics detector id."}
          ids[entry.id] = true
          targets += 1
          if entry.particles.is_empty(): entry.accepted = ["z_boson"]
      if kind in ["flipper", "bouncer"]:
        pieces.append(entry)
      else:
        data.buildings.append(entry)
  if launchers != 1: return {"error": "A physics level requires exactly one emitter."}
  if not controls.has("left") or not controls.has("right"): return {"error": "Add at least one left and right flipper."}
  if settings.clear > settings.throughput or settings.throughput > settings.cost or settings.cost > settings.star:
    return {"error": "Physics medal points must be in ascending order."}
  # Small experimental tables need not declare a multiball challenge.
  if seen.has("multiball") and (bonus.targets > targets or bonus.ramps > ramps.size()):
    return {"error": "Multiball requires more targets or ramps than the table contains."}
  if not seen.has("multiball"):
    bonus.targets = mini(targets, 3)
    bonus.ramps = mini(ramps.size(), 2)
    if bonus.targets + bonus.ramps == 0: bonus.balls = 0
  data.pinball = settings
  data.physics_pieces = pieces
  data.physics_ramps = ramps
  data.multiball = bonus
  # Keep ordinary editor and level-selection structures valid. The physics
  # scene uses the point objectives above instead of output/cost estimates.
  data.medals = {"throughput": DEFAULT_PERIOD, "cost": 0.0,
    "star": [{"periods": {"any": DEFAULT_PERIOD}, "targets": {}, "no_buildings": [], "hit_stars": false}]}
  return data

static func _parse_physics_ramp(body: String, width: int, height: int) -> Dictionary:
  var pattern := RegEx.new()
  pattern.compile("\\[([^]]*)\\]")
  var found := pattern.search(body)
  if found == null: return {"error": "Ramp needs path=[(x,y),(x,y),...]."}
  var pairs := RegEx.new()
  pairs.compile("\\(\\s*(\\d+)\\s*,\\s*(\\d+)\\s*\\)")
  var path: Array[Vector2i] = []
  var raw := found.get_string(1)
  if not pairs.sub(raw, "", true).replace(",", "").strip_edges().is_empty(): return {"error": "Invalid ramp coordinates."}
  for pair in pairs.search_all(raw):
    var point := Vector2i(int(pair.get_string(1)), int(pair.get_string(2)))
    if point.x < 0 or point.x >= width or point.y < 0 or point.y >= height: return {"error": "Ramp point outside the grid."}
    if not path.is_empty():
      var offset : Vector2i = point - path.back()
      if offset == Vector2i.ZERO or (offset.x != 0 and offset.y != 0): return {"error": "Ramp paths must use nonzero cardinal segments."}
    path.append(point)
  if path.size() < 3: return {"error": "A ramp needs at least three waypoints."}
  var result := {"id": "", "points": 900, "path": path, "entry_speed": 7.0}
  var options := body.left(found.get_start()) + body.substr(found.get_end())
  for part in options.split(",", false):
    var token := part.strip_edges()
    if token.is_empty() or token == "path=": continue
    var pair := token.split("=", true, 1)
    if pair.size() != 2: return {"error": "Invalid ramp option: " + token}
    var key := pair[0].strip_edges().to_lower()
    var value := pair[1].strip_edges().to_lower()
    match key:
      "id": result.id = value
      "points":
        if not value.is_valid_int() or value.to_int() < 0 or value.to_int() > 100000: return {"error": "Invalid ramp points."}
        result.points = value.to_int()
      "entry_speed":
        if not value.is_valid_float() or not is_finite(value.to_float()) or value.to_float() <= 0 or value.to_float() > 30: return {"error": "Invalid ramp entry speed."}
        result.entry_speed = value.to_float()
      _: return {"error": "Unknown ramp option: " + key}
  if not _valid_detector_id(result.id): return {"error": "Ramp needs a unique id."}
  return result

static func _parse_pinball(body: String) -> Dictionary:
  var settings := {"balls": 3, "clear": 4000, "throughput": 12000, "cost": 25000, "star": 30000}
  var seen := {}
  for part in body.split(",", false):
    var pair := part.strip_edges().split("=", true, 1)
    if pair.size() != 2: return {"error": "Use key=integer in the pinball block."}
    var key := pair[0].strip_edges().to_lower()
    var value := pair[1].strip_edges()
    if not settings.has(key) or seen.has(key) or not value.is_valid_int() or value.to_int() <= 0:
      return {"error": "Invalid or duplicate pinball setting: " + part}
    if value.to_int() > 100000000: return {"error": "Pinball score threshold is too large."}
    settings[key] = value.to_int()
    seen[key] = true
  if settings.balls > 9: return {"error": "Pinball supports one to nine starting balls."}
  if settings.clear > settings.throughput or settings.throughput > settings.cost or settings.cost > settings.star:
    return {"error": "Pinball score thresholds must be in ascending order (clear, throughput, cost, star)."}
  return settings

static func _parse_cost_limit(text: String) -> float:
  var value := text.strip_edges()
  if not value.is_valid_float() or not is_finite(float(value)): return -1.0
  return float(value)

static func _valid_detector_id(id: String) -> bool:
  var pattern := RegEx.new()
  pattern.compile("^[a-z][a-z0-9_]*$")
  return id not in ["and", "or", "any"] and pattern.search(id) != null

static func _parse_clear(body: String) -> Dictionary:
  # File-only finite objective. Count actual accepted detections, not live particles.
  if ":" in body:
    var parts := body.split(":", true, 1)
    var assignment := parts[1].strip_edges().split("=", true, 1)
    if assignment.size() != 2 or assignment[0].strip_edges().to_lower() != "count":
      return {"error": "Use clear: {any: count=8} for a finite detection objective."}
    var amount := assignment[1].strip_edges()
    if not amount.is_valid_int() or int(amount) <= 0:
      return {"error": "The clear count must be a positive integer."}
    var target := _parse_output_target(parts[0].strip_edges())
    if target.has("error"): return target
    target.count = int(amount)
    return {"clear_count": target}
  var separators := RegEx.new()
  separators.compile("(?i)\\[[^\\]]*\\]|\\b(?:and|or)\\b")
  var clauses := PackedStringArray()
  var start := 0
  var mode := ""
  for token in separators.search_all(body):
    var word := token.get_string().to_lower()
    if word.begins_with("["): continue
    if not mode.is_empty() and word != mode:
      return {"error": "Use either AND or OR between all clear detectors."}
    mode = word
    clauses.append(body.substr(start, token.get_start() - start).strip_edges())
    start = token.get_end()
  clauses.append(body.substr(start).strip_edges())
  var ids: Array[String] = []
  var targets := {}
  for clause in clauses:
    var id := clause.get_slice("@", 1 if "@" in clause else 0).strip_edges().to_lower()
    if not _valid_detector_id(id): return {"error": "Invalid clear detector: " + clause}
    if id in ids: return {"error": "Use one expression per clear detector, e.g. [electron AND photon]@" + id}
    ids.append(id)
    if "@" in clause:
      var output := _parse_output_target(clause)
      if output.has("error"): return output
      if output.key != "any@" + id: targets[id] = output
  var rule := {"clear_ids": ids, "clear_mode": "and" if mode.is_empty() else mode}
  if not targets.is_empty(): rule.clear_targets = targets
  return rule

static func _parse_output_target(target: String, require_each := true) -> Dictionary:
  if "@" in target:
    var parts := target.split("@")
    if parts.size() != 2 or not _valid_detector_id(parts[1].strip_edges().to_lower()):
      return {"error": "Use particle@detector_id for detector output."}
    var id := parts[1].strip_edges().to_lower()
    var base := _parse_output_target(parts[0].strip_edges(), require_each)
    if base.has("error"): return base
    base.key += "@" + id
    base.target += "@" + id
    return base
  if target.to_lower() == "any": return {"key": "any", "target": "any"}
  if target.begins_with("[") and target.ends_with("]"):
    var expression := _particle_tokens(target.substr(1, target.length() - 2))
    if expression.has("error"): return expression
    var tokens: Array[String] = expression.tokens
    if require_each and "and" in tokens:
      var combination := _output_combination(tokens)
      return {"key": "[" + " ".join(tokens) + "]", "target": PARTICLES.current_expression(target), "combination": combination}
    var accepted := _matching_particles(tokens)
    if accepted.is_empty(): return {"error": "Output expression matches no particle: " + target}
    return {"key": "[" + ",".join(accepted) + "]", "target": PARTICLES.current_expression(target)}
  var name := PARTICLES.current_name(target.to_lower())
  if not _valid_particle(name): return {"error": "Unknown output target: " + target}
  return {"key": name, "target": name}

static func _parse_star_medal(body: String, bare_periods := false) -> Dictionary:
  var rule := {"periods": {}, "targets": {}, "no_buildings": [], "hit_stars": false}
  var seen := {}
  for clause in body.strip_edges().split(";", false):
    if clause.strip_edges().is_empty(): continue
    var parts := clause.split(":", true, 1)
    if parts.size() != 2: return {"error": "Invalid Star medal condition: " + clause}
    var target := parts[0].strip_edges()
    var value := parts[1].strip_edges()
    var key := target.to_lower()
    if key not in ["cost", "no_buildings", "hit_stars", "any", "time"]:
      var output := _parse_output_target(target)
      if output.has("error"): return output
      key = output.key
      rule.targets[key] = output.target
      if output.has("combination"):
        if not rule.has("combinations"): rule.combinations = {}
        rule.combinations[key] = output.combination
    if seen.has(key): return {"error": "Duplicate Star medal condition: " + target}
    seen[key] = true
    match key:
      "cost":
        var cost_limit := _parse_cost_limit(value)
        if cost_limit < 0.0: return {"error": "The Star medal cost limit must be nonnegative."}
        rule.cost = cost_limit
      "time":
        var time_limit := _parse_period(value)
        if time_limit <= 0.0: return {"error": "The timed Star medal needs a positive time in grid ticks."}
        rule.time = time_limit
      "no_buildings":
        for name in value.split(","):
          var kind := building_kind(name.strip_edges())
          if not CATALOG.SCENES.has(kind): return {"error": "Unknown excluded building: " + name.strip_edges()}
          if kind not in rule.no_buildings: rule.no_buildings.append(kind)
      "hit_stars":
        if value.to_lower() != "true": return {"error": "Use hit_stars: true to require every placed star."}
        rule.hit_stars = true
      _:
        var period := _parse_output_period(value, bare_periods)
        if period <= 0.0: return {"error": "Output periods must be finite and positive: " + value}
        rule.periods[key] = period
  if seen.is_empty(): return {"error": "The Star medal needs at least one condition."}
  return rule

static func _medals_from_goals(goals: Array[Dictionary]) -> Dictionary:
  var rate := INF
  var cost_limit := INF
  var alternatives: Array[Dictionary] = []
  for old in goals:
    var lowest := 0.0
    for key in old.goal:
      if key != "cost" and is_finite(old.goal[key][0]): lowest += float(old.goal[key][0])
    if lowest > 0.0: rate = minf(rate, lowest)
    for tier in [2, 1, 0]:
      var periods := {}
      var possible := true
      for key in old.goal:
        if key == "cost": continue
        var amount: float = old.goal[key][tier]
        if is_inf(amount): possible = false
        elif amount > 0.0: periods[key] = 1.0 / amount
      if not possible: continue
      var rule := {"periods": periods, "targets": old.targets, "no_buildings": [], "hit_stars": false}
      if old.goal.has("cost") and is_finite(old.goal.cost[tier]):
        rule.cost = floorf(old.goal.cost[tier])
        cost_limit = minf(cost_limit, rule.cost)
      if periods.is_empty() and not rule.has("cost"): rule.periods["any"] = DEFAULT_PERIOD
      alternatives.append(rule)
      break
  if alternatives.is_empty():
    alternatives.append({"periods": {"any": DEFAULT_PERIOD}, "targets": {}, "no_buildings": [], "hit_stars": false})
  return {"throughput": 1.0 / rate if is_finite(rate) else DEFAULT_PERIOD, "cost": cost_limit if is_finite(cost_limit) else 0.0, "star": alternatives}

static func building_kind(name: String) -> String:
  var kind := name.to_lower()
  match kind:
    "magnetic_field": return "magnet"
    "mirror": return "reflector"
  return kind

static func _parse_goal(body: String) -> Dictionary:
  var goal := {}
  var targets := {}
  for clause in body.split(";", false):
    var parts := clause.split(":", true, 1)
    if parts.size() != 2:
      return {"error": "Invalid goal: " + clause}
    var values := []
    for value in parts[1].split(",", false):
      var token := value.strip_edges().to_lower()
      if token == "inf":
        values.append(INF)
      elif parts[0].strip_edges().to_lower() == "cost" and _parse_cost_limit(token) >= 0.0:
        values.append(float(token))
      elif parts[0].strip_edges().to_lower() != "cost" and _is_period_assignment(token):
        var period := _parse_output_period(token)
        if period <= 0.0: return {"error": "Invalid goal period: " + token}
        values.append(1.0 / period)
      elif parts[0].strip_edges().to_lower() != "cost" and _parse_rate(token) >= 0.0:
        values.append(_parse_rate(token))
      else:
        return {"error": "Invalid goal value: " + token}
    if values.size() != 3:
      return {"error": "Each goal needs three values (one per star)."}
    var target := parts[0].strip_edges()
    if target.to_lower() == "cost":
      goal["cost"] = values
      continue
    var output := _parse_output_target(target, false)
    if output.has("error"): return output
    goal[output.key] = values
    targets[output.key] = output.target
  if goal.is_empty():
    return {"error": "Empty goal."}
  return {"goal": goal, "targets": targets}

static func _parse_inventory(body: String, inventory: Dictionary) -> Dictionary:
  for item in body.split(",", false):
    var pair := item.split("=", true, 1)
    if pair.size() != 2 or not pair[1].strip_edges().is_valid_int() or int(pair[1]) < 0:
      return {"error": "Invalid inventory entry: " + item}
    var name := building_kind(pair[0].strip_edges())
    if not CATALOG.SCENES.has(name):
      return {"error": "Unknown inventory item: " + name}
    inventory[name] = int(pair[1])
  return {}

static func parse_inventory_piece(body: String) -> Dictionary:
  var parts := body.split(",", true, 2)
  var kind := parts[0].strip_edges().to_lower()
  if kind not in CATALOG.PARTICLE_KINDS:
    return {"error": "An inventory preset must be an emitter, detector or free particle."}
  if parts.size() < 2 or not parts[1].strip_edges().is_valid_int() or int(parts[1]) <= 0:
    return {"error": "An inventory preset needs a positive quantity."}
  var options := parts[2] if parts.size() == 3 else ""
  var entry := _parse_building_options(kind, options, false, true)
  if entry.has("error"): return entry
  return {"entry": entry, "count": int(parts[1])}

static func _parse_no_build(body: String, width: int, height: int) -> Dictionary:
  var axes := {}
  for item in body.split(",", false):
    var pair := item.split("=", true, 1)
    var axis := pair[0].strip_edges().to_lower()
    if pair.size() != 2 or axis not in ["x", "y"] or axes.has(axis):
      return {"error": "A no-build area needs one x and one y coordinate or range."}
    var endpoints := _range_endpoints(pair[1].strip_edges())
    if endpoints.is_empty():
      return {"error": "Invalid %s coordinate or range for a no-build area." % axis}
    endpoints.sort()
    axes[axis] = endpoints
  if axes.size() != 2:
    return {"error": "A no-build area needs one x and one y coordinate or range."}
  if axes.x[0] < 0 or axes.x[1] >= width or axes.y[0] < 0 or axes.y[1] >= height:
    return {"error": "A no-build area extends outside the grid."}
  var first := Vector2i(axes.x[0], axes.y[0])
  var last := Vector2i(axes.x[1], axes.y[1])
  return {"area": Rect2i(first, last - first + Vector2i.ONE)}

## Explicit /tick is canonical. Bare values, /step and historical /s
## retain their original meaning so old files remain playable without edits.
static func _parse_rate(value: String, _legacy_bare := false) -> float:
  var token := value.strip_edges().to_lower()
  var per_tick := token.ends_with("/tick")
  token = token.trim_suffix("/tick").trim_suffix("/step").trim_suffix("/s")
  var parts := token.split("/")
  if parts.is_empty() or parts.size() > 2 or not parts[0].is_valid_float(): return -1.0
  var rate := float(parts[0])
  if parts.size() == 2:
    if not parts[1].is_valid_float() or float(parts[1]) <= 0.0: return -1.0
    rate /= float(parts[1])
  if not is_finite(rate): return -1.0
  return rate if per_tick else rate / LEGACY_RATE_DIVISOR

## Explicit period= values are unambiguous even in legacy Star/goal blocks.
## Bare numbers in the new Throughput medal are also periods.
static func _is_period_assignment(value: String) -> bool:
  var pair := value.strip_edges().to_lower().split("=", true, 1)
  return pair.size() == 2 and pair[0].strip_edges() == "period"

static func _parse_output_period(value: String, bare_period := false) -> float:
  var token := value.strip_edges().to_lower()
  if _is_period_assignment(token): return _parse_period(token.get_slice("=", 1))
  if bare_period and not (token.ends_with("/tick") or token.ends_with("/step") or token.ends_with("/s")):
    return _parse_period(token)
  var rate := _parse_rate(token)
  if rate <= 0.0 or not is_finite(1.0 / rate): return -1.0
  return 1.0 / rate

## Fields in the visual editor always represent ticks per particle.
static func editor_period_text(value: String) -> String:
  var token := value.strip_edges()
  if token.is_empty() or _is_period_assignment(token): return token
  var lower := token.to_lower()
  if lower.ends_with("/tick") or lower.ends_with("/step") or lower.ends_with("/s"):
    if _parse_output_period(token) > 0.0: return "period=" + _period_from_rate(token)
    return token
  return "period=" + token

## An emission period is a positive number of grid ticks per particle.
## Fractions are useful for rates which do not have a terminating decimal.
static func _parse_period(value: String) -> float:
  var parts := value.strip_edges().split("/")
  if parts.is_empty() or parts.size() > 2 or not parts[0].strip_edges().is_valid_float(): return -1.0
  var period := float(parts[0])
  if parts.size() == 2:
    if not parts[1].strip_edges().is_valid_float() or float(parts[1]) <= 0.0: return -1.0
    period /= float(parts[1])
  if not is_finite(period) or period <= 0.0 or not is_finite(1.0 / period): return -1.0
  return period

## An initial delay may be zero, unlike a repeating emission period.
static func parse_delay(value: String) -> float:
  var parts := value.strip_edges().split("/")
  if parts.is_empty() or parts.size() > 2 or not parts[0].strip_edges().is_valid_float(): return -1.0
  var delay := float(parts[0])
  if not is_finite(delay) or delay < 0.0: return -1.0
  if parts.size() == 2:
    if not parts[1].strip_edges().is_valid_float(): return -1.0
    var denominator := float(parts[1])
    if not is_finite(denominator) or denominator <= 0.0: return -1.0
    delay /= denominator
  return delay if is_finite(delay) and delay >= 0.0 else -1.0

static func format_period(period: float) -> String:
  var decimal := String.num(period, 16)
  if float(decimal) == period: return decimal
  return String.num_scientific(period)

# Prefer a readable decimal, but keep an exact fractional interval when
# the reciprocal would otherwise be rounded appreciably.
static func _period_from_rate(token: String) -> String:
  var rate := _parse_rate(token)
  var period := 1.0 / rate
  var decimal := String.num(period, 16)
  if float(decimal) == period: return decimal
  var lower := token.to_lower()
  var per_tick := lower.ends_with("/tick")
  var parts := lower.trim_suffix("/tick").trim_suffix("/step").trim_suffix("/s").split("/")
  var numerator := float(parts[1]) if parts.size() == 2 else 1.0
  if not per_tick: numerator *= LEGACY_RATE_DIVISOR
  var fraction := format_period(numerator) + "/" + parts[0]
  if _parse_period(fraction) > 0.0 and absf(_parse_period(fraction) / period - 1.0) <= 0.000000000001:
    return fraction
  return format_period(period)

static func _output_period_edit(edits: Array[Dictionary], value: String, offset: int, bare_period := false) -> void:
  var token := value.strip_edges()
  if token.is_empty() or _is_period_assignment(token): return
  var period := _parse_output_period(token, bare_period)
  if period <= 0.0: return
  var lower := token.to_lower()
  var legacy := not bare_period or lower.ends_with("/tick") or lower.ends_with("/step") or lower.ends_with("/s")
  var replacement := "period=" + (_period_from_rate(token) if legacy else token)
  var first := value.find(token)
  edits.append({"start": offset + first, "end": offset + first + token.length(), "text": replacement})

# Reciprocals and legacy goal sums may introduce machine-precision rounding.
# All nonnumeric data must remain identical.
static func _equivalent_migration(before: Variant, after: Variant) -> bool:
  if typeof(before) != typeof(after): return false
  if before == after: return true
  if before is float:
    return is_finite(before) and is_finite(after) and before != 0.0 and absf(after / before - 1.0) <= 0.000000000001
  if before is Dictionary:
    if before.size() != after.size(): return false
    for key in before:
      if not after.has(key) or not _equivalent_migration(before[key], after[key]): return false
    return true
  if before is Array:
    if before.size() != after.size(): return false
    for index in range(before.size()):
      if not _equivalent_migration(before[index], after[index]): return false
    return true
  return false

## Upgrade old emitter and medal rates to periods, preserving comments,
## costs, detector IDs, goal tiers, and all other level data.
static func migrate_rates(source: String) -> String:
  var before := parse(source)
  if before.has("error") or before.get("physics", false): return source
  var edits: Array[Dictionary] = []
  var assignment := RegEx.new()
  assignment.compile("(?i)\\brate\\s*=\\s*([^,}\\s]+)")
  var period_assignment := RegEx.new()
  period_assignment.compile("(?i)\\bperiod\\s*=")
  for block in find_blocks(mask_comments(source)):
    var kind := building_kind(block.get_string(1))
    var body := block.get_string(2)
    var start := block.get_start(2)
    if kind == "emitter":
      var found := assignment.search(body)
      if found != null:
        edits.append({"start": start + found.get_start(), "end": start + found.get_end(),
          "text": "period=" + _period_from_rate(found.get_string(1))})
      elif period_assignment.search(body) == null:
        edits.append({"start": block.get_end(2), "end": block.get_end(2), "text": ", period=4"})
    elif kind in ["goal", "rate_medal", "throughput_medal", "star_medal"]:
      if kind == "rate_medal":
        edits.append({"start": block.get_start(1), "end": block.get_end(1), "text": "throughput_medal"})
      if kind in ["rate_medal", "throughput_medal"] and not ":" in body:
        if not body.strip_edges().to_lower().begins_with("time") or not "=" in body:
          _output_period_edit(edits, body, start, kind == "throughput_medal")
        continue
      var offset := start
      for clause in body.split(";"):
        var colon := clause.find(":")
        if colon >= 0 and clause.left(colon).strip_edges().to_lower() not in ["cost", "no_buildings", "hit_stars", "time"]:
          var value := clause.substr(colon + 1)
          if kind == "goal":
            var value_offset := offset + colon + 1
            for tier in value.split(","):
              _output_period_edit(edits, tier, value_offset)
              value_offset += tier.length() + 1
          else:
            _output_period_edit(edits, value, offset + colon + 1, kind == "throughput_medal")
        offset += clause.length() + 1
  edits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.start > b.start)
  var updated := source
  for edit in edits:
    updated = updated.left(edit.start) + edit.text + updated.substr(edit.end)
  var after := parse(updated)
  if after.has("error"): return source
  before.erase("legacy_rates")
  after.erase("legacy_rates")
  if not _equivalent_migration(before, after): return source
  return updated

static func parse_building(kind: String, body: String, width: int, height: int, legacy_rates := false) -> Dictionary:
  var entry := _parse_building_options(kind, body, legacy_rates)
  if entry.has("error"): return entry
  if not entry.has("x") or not entry.has("y"):
    return {"error": kind + " needs x and y coordinates."}
  var xs := _range_values(str(entry.x))
  var ys := _range_values(str(entry.y))
  if xs.is_empty() or ys.is_empty():
    return {"error": "Invalid coordinate or range for " + kind}
  var entries: Array[Dictionary] = []
  for x in xs:
    for y in ys:
      if x < 0 or y < 0 or x >= width or y >= height:
        return {"error": "%s coordinate (%d, %d) is outside the grid." % [kind, x, y]}
      var placed: Dictionary = entry.duplicate(true)
      placed.x = x
      placed.y = y
      entries.append(placed)
  return {"entries": entries}

static func _parse_building_options(kind: String, body: String, legacy_rates: bool, inventory_piece := false) -> Dictionary:
  var entry := {"kind": kind, "facing": CATALOG.default_facing(kind), "fixed": "", "particles": []}
  var list_regex := RegEx.new()
  list_regex.compile("\\[([^]]*)\\]")
  var list_match := list_regex.search(body)
  if list_match:
    var particles := parse_particle_settings(kind, list_match.get_string(1))
    if particles.has("error"): return particles
    entry.merge(particles, true)
    body = body.substr(0, list_match.get_start()) + body.substr(list_match.get_end())
  for part in body.split(",", false):
    var token := part.strip_edges()
    if token.is_empty():
      continue
    var pair := token.split("=", true, 1)
    var key := pair[0].strip_edges().to_lower()
    if inventory_piece and not (pair.size() == 2 and (key == "configurable" or (kind == "emitter" and key in ["period", "delay"]))):
      return {"error": "Invalid inventory preset option: " + token}
    if pair.size() == 2:
      if key in ["kind", "particles", "accepted", "particle_expression"]:
        return {"error": "Use a bracketed particle list to set particles."}
      var value := pair[1].strip_edges().to_lower()
      entry[key] = value.to_upper() if key == "facing" else value
    elif kind == "magnet" and token in ["+", "-", "+1", "-1"]:
      entry.polarity = token
    elif kind == "rail" and key in ["cw", "ccw"]:
      entry.counterclockwise = "true" if key == "ccw" else "false"
    else:
      entry.facing = token.to_upper()
  if kind == "magnet" and str(entry.get("polarity", "positive")) not in CATALOG.VALID_POLARITIES:
    return {"error": "Invalid magnetic polarity: " + str(entry.polarity)}
  if entry.has("configurable"):
    if kind not in CATALOG.PARTICLE_KINDS or entry.configurable not in ["true", "false"]:
      return {"error": "Use configurable=true or false on an emitter, detector or free particle."}
    if entry.configurable == "true": entry.configurable = true
    else: entry.erase("configurable")
  if entry.facing not in CATALOG.DIRECTIONS and not (kind == "stray_particle" and entry.facing == CATALOG.STRAY.AT_REST):
    return {"error": "Invalid direction: " + entry.facing}
  if entry.has("rotation"):
    if entry.rotation not in ["4", "8"]:
      return {"error": "Building rotation must be 4 or 8 directions."}
    entry.rotation = int(entry.rotation)
  if kind == "edge_wall" and entry.facing not in CATALOG.CARDINALS:
    return {"error": "An edge wall must face E, S, W or N."}
  if kind == "filter" and entry.get("colour", "red") not in CATALOG.FILTER_COLOURS:
    return {"error": "A filter colour must be red, green or blue."}
  if kind == "gate" and entry.get("open", "false") not in ["true", "false"]:
    return {"error": "Gate open must be true or false."}
  if kind == "rail" and entry.get("counterclockwise", "false") not in ["true", "false"]:
    return {"error": "Rail counterclockwise must be true or false."}
  if entry.has("delay"):
    if kind != "emitter": return {"error": "Only emitters support an initial delay."}
    var delay := parse_delay(str(entry.delay))
    if delay < 0.0: return {"error": "Emitter delay must be a finite non-negative number of ticks."}
    # Keep old definitions/fingerprints identical when the delay is zero.
    if delay == 0.0: entry.erase("delay")
    else: entry.delay = delay
  if kind == "emitter":
    if entry.has("rate") and entry.has("period"):
      return {"error": "Use either period or legacy rate for an emitter, not both."}
    if entry.has("rate"):
      var rate := _parse_rate(str(entry.rate), legacy_rates)
      if rate <= 0.0 or not is_finite(1.0 / rate):
        return {"error": "Emitter rate must be finite and positive."}
      entry.period = 1.0 / rate
      entry.erase("rate")
    else:
      entry.period = _parse_period(str(entry.get("period", DEFAULT_PERIOD)))
    if entry.period <= 0.0:
      return {"error": "Emitter period must be a finite positive number of ticks."}
  elif entry.has("rate"):
    entry.rate = _parse_rate(str(entry.rate))
    if entry.rate <= 0.0: return {"error": "Rate must be positive."}
  if kind == "stray_particle" and entry.particles.is_empty(): entry.particles.append("electron")
  if kind == "detector" and (inventory_piece or entry.get("configurable", false)) and not entry.has("particle_expression"):
    entry.merge(parse_particle_settings(kind, "photon"), true)
  return entry

static func parse_particle_settings(kind: String, text: String) -> Dictionary:
  if kind == "detector":
    var expression := particle_expression(text)
    if expression.has("error"): return expression
    return {"particles": expression.particles, "accepted": expression.accepted,
      "particle_expression": PARTICLES.current_expression(text.strip_edges())}
  var names: Array = []
  for value in text.strip_edges().split(",", false):
    var name := PARTICLES.emission_name(value.strip_edges().to_lower())
    if not _valid_particle(name): return {"error": "Unknown particle: " + name}
    names.append(name)
  if kind == "stray_particle":
    if names.size() > 1: return {"error": "A free particle needs a single particle type."}
    if names.is_empty(): names.append("electron")
  return {"particles": names}

static func particle_settings_text(entry: Dictionary) -> String:
  return entry.get("particle_expression", ", ".join(entry.get("particles", [])))

static func _range_endpoints(value: String) -> Array[int]:
  var parts := value.split("..")
  if parts.size() > 2 or not parts[0].strip_edges().is_valid_int() or (parts.size() == 2 and not parts[1].strip_edges().is_valid_int()):
    return []
  var first := int(parts[0])
  return [first, int(parts[1]) if parts.size() == 2 else first]

static func _range_values(value: String) -> Array[int]:
  var result: Array[int] = []
  var endpoints := _range_endpoints(value)
  if endpoints.is_empty(): return result
  var first := endpoints[0]
  var last := endpoints[1]
  var direction := 1 if last >= first else -1
  for number in range(first, last + direction, direction):
    result.append(number)
  return result

static func _valid_particle(name: String) -> bool:
  return PARTICLES.is_selector(name)

# AND binds more tightly than OR. Commas are another spelling of OR.
static func _particle_tokens(source: String) -> Dictionary:
  var lexer := RegEx.new()
  lexer.compile("\\s*(" + PARTICLE_TOKEN + ")")
  var output: Array[String] = []
  var operators: Array[String] = []
  var particles: Array[String] = []
  var pos := 0
  var expect_value := true
  while pos < source.length():
    if source.substr(pos).strip_edges().is_empty(): break
    var match_token := lexer.search(source, pos)
    if match_token == null or match_token.get_start() != pos:
      return {"error": "Invalid particle expression: " + source}
    pos = match_token.get_end()
    var token := PARTICLES.current_name(match_token.get_string(1).to_lower())
    if token == "(":
      if not expect_value: return {"error": "Add AND or OR before the opening bracket."}
      operators.append(token)
    elif token == ")":
      if expect_value: return {"error": "Add a particle before the closing bracket."}
      while not operators.is_empty() and operators.back() != "(":
        output.append(operators.pop_back())
      if operators.is_empty(): return {"error": "Unmatched closing bracket in particle expression."}
      operators.pop_back()
      expect_value = false
    elif token in ["and", "or", ","]:
      if expect_value: return {"error": "Add a particle before AND or OR."}
      if token == ",": token = "or"
      while not operators.is_empty() and operators.back() != "(" and (token == "or" or operators.back() == "and"):
        output.append(operators.pop_back())
      operators.append(token)
      expect_value = true
    else:
      if not expect_value or not _valid_particle(token):
        return {"error": "Invalid particle or missing operator: " + token}
      output.append(token)
      if token not in particles: particles.append(token)
      expect_value = false
  if expect_value: return {"error": "The expression needs a particle."}
  while not operators.is_empty():
    var operator: String = operators.pop_back()
    if operator == "(": return {"error": "Close the open bracket in the particle expression."}
    output.append(operator)
  return {"particles": particles, "tokens": output}

# Keep reading older detector declarations that used AND as a per-particle filter.
static func particle_expression(source: String) -> Dictionary:
  var expression := _particle_tokens(source)
  if expression.has("error"): return expression
  expression.accepted = _matching_particles(expression.tokens)
  return expression

static func _matching_particles(tokens: Array[String]) -> Array[String]:
  var accepted: Array[String] = []
  for name in PARTICLES.TYPES:
    var stack: Array[bool] = []
    for token in tokens:
      if token in ["and", "or"]:
        var right: bool = stack.pop_back()
        var left: bool = stack.pop_back()
        stack.append(left and right if token == "and" else left or right)
      else:
        stack.append(name == token or PARTICLES.family(name) == token)
    if stack[0]: accepted.append(name)
  return accepted

# Collapse OR-only subexpressions into pools before evaluating AND requirements.
static func _output_combination(tokens: Array[String]) -> PackedStringArray:
  var stack: Array[PackedStringArray] = []
  for token in tokens:
    if token not in ["and", "or"]:
      stack.append(PackedStringArray([token]))
      continue
    var right: PackedStringArray = stack.pop_back()
    var left: PackedStringArray = stack.pop_back()
    if token == "or" and left.size() == 1 and right.size() == 1:
      stack.append(PackedStringArray([left[0] + "," + right[0]]))
    else:
      stack.append(left + right + PackedStringArray([token]))
  return stack[0]
