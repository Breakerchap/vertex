extends RefCounted

const CATALOG = preload("res://Buildings/building_catalog.gd")
const PARSER = preload("res://Levels/level_parser.gd")
const LEVEL_SAVE_PATHS = preload("res://Levels/level_save_paths.gd")
const ROOT := "user://solutions"
const FORMAT := "vertex-solution"
const VERSION := 1
const EXTENSION := ".solution"

var level: Dictionary
var fingerprint: String
var legacy_neutrino_fingerprint: String
var directory: String
var legacy_directory: String

func _init(level_path: String, data: Dictionary, storage_root: String = ROOT) -> void:
  level = data
  directory = storage_root.path_join(level_path.sha256_text())
  var legacy_path := LEVEL_SAVE_PATHS.legacy_path(level_path)
  if not legacy_path.is_empty():
    legacy_directory = storage_root.path_join(legacy_path.sha256_text())
  var definition := level.duplicate()
  definition.erase("title")
  definition.erase("legacy_rates")
  fingerprint = JSON.stringify(definition, "", true, true).sha256_text()
  legacy_neutrino_fingerprint = JSON.stringify(_legacy_neutrino_definition(definition), "", true, true).sha256_text()

# Starting pieces reference the original declarations so their level settings and locks survive a round trip.
func capture(snapshot: Dictionary, solution_name: String) -> Dictionary:
  var pieces: Array[Dictionary] = []
  for item in snapshot.entries:
    var entry: Dictionary = item.entry
    var piece := {"x": entry.x, "y": entry.y, "setting": _setting(entry)}
    if item.inventory_piece:
      piece.kind = entry.kind
      if entry.has("inventory_key"): piece.inventory = entry.inventory_key
      var inventory_key: String = entry.get("inventory_key", entry.kind)
      if level.get("inventory_variants", {}).has(inventory_key):
        piece.inventory_definition = _inventory_definition(inventory_key)
    else:
      piece.source = item.level_index
      piece.source_origin = _source_origin(level.buildings[item.level_index])
    if entry.get("configurable", false):
      piece.particles = PARSER.particle_settings_text(entry)
      if entry.kind == "emitter": piece.delay = float(entry.get("delay", 0.0))
    pieces.append(piece)
  return {"format": FORMAT, "version": VERSION, "level": fingerprint, "name": solution_name.strip_edges(), "buildings": pieces}

func save(data: Dictionary) -> Error:
  var error := DirAccess.make_dir_recursive_absolute(directory)
  if error != OK: return error
  var filename := "%016d-%s%s" % [int(Time.get_unix_time_from_system() * 1000000), Crypto.new().generate_random_bytes(8).hex_encode(), EXTENSION]
  var path := directory.path_join(filename)
  var temporary := path + ".tmp"
  error = write(temporary, data)
  if error == OK: error = DirAccess.rename_absolute(temporary, path)
  if error != OK and FileAccess.file_exists(temporary): DirAccess.remove_absolute(temporary)
  return error

func saved_solutions() -> Array[Dictionary]:
  return _saved_solutions(false)

# Local filenames and source directories are UI metadata, never exported.
func saved_entries() -> Array[Dictionary]:
  return _saved_solutions(true)

func delete_saved(filename: String, source_directory: String = "") -> Error:
  if filename.is_empty() or filename != filename.get_file() or not filename.ends_with(EXTENSION):
    return ERR_INVALID_PARAMETER
  if source_directory.is_empty(): source_directory = directory
  if source_directory != directory and source_directory != legacy_directory:
    return ERR_INVALID_PARAMETER
  return DirAccess.remove_absolute(source_directory.path_join(filename))

func _saved_solutions(include_filename: bool) -> Array[Dictionary]:
  var saves: Array[Dictionary] = []
  var files: Array[Dictionary] = []
  # Keep both sets of files in place. New saves still go to the current directory.
  for source_directory in [directory, legacy_directory]:
    if source_directory.is_empty() or not DirAccess.dir_exists_absolute(source_directory): continue
    for filename in DirAccess.get_files_at(source_directory):
      if filename.ends_with(EXTENSION):
        files.append({"filename": filename, "directory": source_directory})
  # Filenames start with a timestamp. Prefer the current directory on a tie,
  # but preserve both entries even when their filenames are identical.
  files.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
    if a.filename != b.filename: return a.filename > b.filename
    return a.directory == directory and b.directory != directory)
  for item in files:
    var source_directory: String = item.directory
    var filename: String = item.filename
    var data := read(source_directory.path_join(filename))
    if data.has("error"): continue
    if source_directory != directory and restore(data).has("error"): continue
    if include_filename:
      data["_local_filename"] = filename
      data["_local_directory"] = source_directory
    saves.append(data)
  return saves

static func write(path: String, data: Dictionary) -> Error:
  var file := FileAccess.open(path, FileAccess.WRITE)
  if file == null: return FileAccess.get_open_error()
  file.store_string(JSON.stringify(data, "  ") + "\n")
  file.flush()
  var error := file.get_error()
  file.close()
  return error

static func read(path: String) -> Dictionary:
  var file := FileAccess.open(path, FileAccess.READ)
  if file == null: return {"error": "Could not open solution (%s)." % error_string(FileAccess.get_open_error())}
  var data: Variant = JSON.parse_string(file.get_as_text())
  if not data is Dictionary or not data.get("format") is String or data.format != FORMAT:
    return {"error": "This file is not a Vertex solution."}
  if not _index_in_range(data.get("version"), VERSION + 1) or int(data.version) != VERSION:
    return {"error": "This solution format version is unsupported."}
  if not data.get("name") is String or not data.get("buildings") is Array:
    return {"error": "The solution file is incomplete."}
  return data

# A fingerprint mismatch triggers compatibility checks, not an automatic
# rejection. Every piece must still satisfy the current level's rules.
func restore(data: Dictionary) -> Dictionary:
  if not data.get("level") is String or data.level.is_empty():
    return {"error": "This solution is missing its level fingerprint."}
  if not data.get("buildings") is Array:
    return {"error": "The solution file is incomplete."}
  var changed_version: bool = data.level != fingerprint and data.level != legacy_neutrino_fingerprint
  var inventory: Dictionary = level.inventory.duplicate()
  var entries: Array[Dictionary] = []
  var occupied := {}
  var sources := {}
  var cost := 0
  for piece in data.buildings:
    if not piece is Dictionary or not _index_in_range(piece.get("x"), level.width) or not _index_in_range(piece.get("y"), level.height):
      return {"error": "A solution piece is outside the board or has invalid coordinates."}
    var cell := Vector2i(int(piece.x), int(piece.y))
    var setting: Variant = piece.get("setting")
    if not setting is String:
      return {"error": "The solution contains an invalid piece setting."}
    var source := -1
    var entry: Dictionary
    if piece.has("source"):
      if not _index_in_range(piece.source, 2147483647):
        return {"error": "The solution contains an invalid starting piece."}
      source = int(piece.source)
      if changed_version and piece.has("source_origin"):
        # A declaration can be reordered. Only remap when its original
        # position and kind identify a unique current starting piece.
        var matches: Array[int] = []
        for i in range(level.buildings.size()):
          if _matches_source_origin(piece.source_origin, level.buildings[i]):
            matches.append(i)
        if matches.size() != 1:
          return {"error": "A starting piece no longer matches its original declaration."}
        source = matches[0]
      if not _index_in_range(source, level.buildings.size()) or sources.has(source):
        return {"error": "The solution contains an invalid starting piece."}
      entry = level.buildings[source].duplicate(true)
      if changed_version and not piece.has("source_origin") and cell != Vector2i(int(entry.x), int(entry.y)):
        # Legacy v1 exports contain only a source index and final coordinates.
        # A displaced piece cannot safely identify its original declaration.
        return {"error": "An older solution references a moved or changed starting piece whose origin cannot be verified."}
      sources[source] = true
    else:
      var kind: Variant = piece.get("kind")
      var key: Variant = piece.get("inventory", kind)
      if not kind is String or not CATALOG.COSTS.has(kind) or not key is String or int(inventory.get(key, 0)) <= 0:
        return {"error": "The solution uses a piece that is unavailable in this level."}
      entry = level.get("inventory_variants", {}).get(key, {}).duplicate(true)
      if entry.get("kind", key) != kind:
        return {"error": "The solution uses a piece that is unavailable in this level."}
      if changed_version and (not entry.is_empty() or piece.has("inventory_definition")):
        if entry.is_empty() or piece.get("inventory_definition", "") not in [_inventory_definition(key), _legacy_inventory_definition(key)]:
          return {"error": "An inventory preset no longer matches its original definition."}
      if entry.is_empty(): entry = {"kind": kind, "facing": CATALOG.default_facing(kind)}
      if key != kind: entry.inventory_key = key
      inventory[key] -= 1
      cost += CATALOG.COSTS[kind]
    if piece.has("particles"):
      if not entry.get("configurable", false) or not piece.particles is String:
        return {"error": "The solution changes a locked particle setting."}
      var settings := PARSER.parse_particle_settings(entry.kind, piece.particles)
      if settings.has("error"): return settings
      entry.merge(settings, true)
    if piece.has("delay"):
      if entry.kind != "emitter" or not entry.get("configurable", false):
        return {"error": "The solution changes a locked emitter delay."}
      var delay: Variant = piece.delay
      if not (delay is int or delay is float) or not is_finite(float(delay)) or float(delay) < 0.0:
        return {"error": "The solution contains an invalid emitter delay."}
      if float(delay) == 0.0: entry.erase("delay")
      else: entry.delay = float(delay)
    var fixed: String = entry.get("fixed", "")
    var moved := source < 0 or cell != Vector2i(int(entry.x), int(entry.y))
    var changed: bool = setting != _setting(entry)
    if (moved and "p" in fixed) or (changed and CATALOG.rotation_lock_flag(entry.kind) in fixed):
      return {"error": "The solution changes a locked piece."}
    if not _apply_setting(entry, setting):
      return {"error": "The solution contains an invalid piece setting."}
    if moved and _is_build_blocked(cell):
      return {"error": "The solution puts a piece inside a no-build area."}
    if entry.kind == "edge_wall" and (moved or changed):
      var offset: Vector2 = SimulationGrid.VECTORS[CATALOG.DIRECTIONS.find(entry.facing)]
      if _is_build_blocked(cell + Vector2i(offset.x, -offset.y)):
        return {"error": "The solution puts an edge wall against a no-build area."}
    var key := CATALOG.occupancy_key(entry.kind, cell, entry.facing)
    if occupied.has(key): return {"error": "The solution contains overlapping pieces."}
    occupied[key] = true
    entry.x = cell.x
    entry.y = cell.y
    entries.append({"entry": entry, "inventory_piece": source < 0, "level_index": source})
  if sources.size() != level.buildings.size():
    return {"error": "The solution is missing a starting piece."}
  return {"entries": entries, "inventory": inventory, "cost": cost}

# Optional v1 metadata for new saves; older files remain readable.
# Original coordinates identify the declaration even after a player moves it.
static func _source_origin(entry: Dictionary) -> Dictionary:
  var origin := {"kind": entry.kind, "x": entry.x, "y": entry.y}
  if entry.kind == "edge_wall": origin.facing = entry.facing
  return origin

static func _matches_source_origin(origin: Variant, entry: Dictionary) -> bool:
  if not origin is Dictionary: return false
  return origin.get("kind") == entry.kind and origin.get("x") == entry.x and origin.get("y") == entry.y and (entry.kind != "edge_wall" or origin.get("facing") == entry.facing)

func _inventory_definition(key: String) -> String:
  return JSON.stringify(level.get("inventory_variants", {}).get(key, {}), "", true, true).sha256_text()

# Recreate the pre-rename particle tokens before sorting JSON dictionary keys.
static func _legacy_neutrino_definition(value: Variant) -> Variant:
  if value is Dictionary:
    var result := {}
    for key in value:
      result[_legacy_neutrino_definition(key)] = _legacy_neutrino_definition(value[key])
    return result
  if value is Array or value is PackedStringArray:
    var result: Array = []
    for item in value: result.append(_legacy_neutrino_definition(item))
    return result
  if value is String:
    var tokens := RegEx.new()
    tokens.compile("\\balpha_neutrino\\b")
    var result := tokens.sub(value, "neutrino", true)
    tokens.compile("\\bbeta_neutrino\\b")
    return tokens.sub(result, "anti_neutrino", true)
  return value

func _legacy_inventory_definition(key: String) -> String:
  return JSON.stringify(_legacy_neutrino_definition(level.get("inventory_variants", {}).get(key, {})), "", true, true).sha256_text()

static func _index_in_range(value: Variant, limit: int) -> bool:
  return (value is int or value is float) and value >= 0 and value < limit and value == floor(value)

static func _setting(entry: Dictionary) -> String:
  match entry.kind:
    "magnet": return "-" if entry.get("polarity", "+") in CATALOG.NEGATIVE_POLARITIES else "+"
    "filter": return entry.get("colour", "red")
    "rail": return "ccw" if entry.get("counterclockwise", "false") == "true" else "cw"
    "edge_wall", "stray_particle", "emitter", "reflector", "gate", "pusher": return entry.facing
  return ""

func _apply_setting(entry: Dictionary, setting: String) -> bool:
  match entry.kind:
    "magnet":
      if setting not in ["+", "-"]: return false
      entry.polarity = setting
    "filter":
      if setting not in CATALOG.FILTER_COLOURS: return false
      entry.colour = setting
    "rail":
      if setting not in ["cw", "ccw"]: return false
      entry.counterclockwise = "true" if setting == "ccw" else "false"
    "edge_wall", "stray_particle", "emitter", "reflector", "gate", "pusher":
      var allowed: Array = CATALOG.DIRECTIONS
      if entry.kind == "edge_wall" or int(entry.get("rotation", level.rotation_steps)) == 4:
        allowed = CATALOG.CARDINALS
      if setting not in allowed and setting != entry.facing and not (entry.kind == "stray_particle" and setting == CATALOG.STRAY.AT_REST):
        return false
      entry.facing = setting
    _:
      return setting.is_empty()
  return true

func _is_build_blocked(cell: Vector2i) -> bool:
  for area in level.no_build_areas:
    if area.has_point(cell): return true
  return false
