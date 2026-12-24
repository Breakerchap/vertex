extends RefCounted

const LEVELS = preload("res://Levels/level_catalog.gd")
const FORMAT = preload("res://Vacuum/vacuum_level.gd")
const CUSTOM := "user://vacuum_levels"
const VERIFIED := "res://Levels/Vacuum/Endless"
const PROGRESS := "user://vacuum_progress.cfg"
const CHAPTER_SIZE := 5
const VERIFIED_SIZE := 100

# Introductions follow the campaign. Each entry also inherits earlier particles.
const INTRODUCED := [
  ["electron", "positron", "photon"],
  ["up_r", "up_g", "up_b", "down_r", "down_g", "down_b", "pion_plus", "pion_zero", "pion_minus",
    "proton", "neutron", "delta_plus", "delta_minus"],
  ["muon", "anti_muon", "gluon", "higgs"],
  ["w_plus", "w_minus", "z_boson"],
  ["alpha_neutrino", "beta_neutrino"],
  ["tau", "anti_tau", "top_r", "top_g", "top_b", "bottom_r", "bottom_g", "bottom_b"],
  ["delta_neutrino"],
]

static func entries(directory: String, chapter_order := 0) -> Array[Dictionary]:
  var entries := LEVELS.levels(directory, "vlevel")
  if chapter_order > 0 and entries.size() > CHAPTER_SIZE:
    entries.resize(CHAPTER_SIZE)
  for entry in entries:
    var level := FORMAT.parse(FileAccess.get_file_as_string(entry.path))
    entry.error = FORMAT.playable(level)
    if entry.error.is_empty() and chapter_order > 0:
      entry.error = chapter_error(level, chapter_order)
  return entries

static func verified_entries() -> Array[Dictionary]:
  var slots: Array[Dictionary] = []
  for i in range(VERIFIED_SIZE): slots.append({})
  for entry in entries(VERIFIED):
    var number := int(entry.get("order", 0))
    if number < 1 or number > VERIFIED_SIZE: continue
    if not slots[number - 1].is_empty():
      slots[number - 1] = {"error": "Duplicate verified puzzle number %d." % number}
    else:
      slots[number - 1] = entry
  return slots

static func chapter_error(level: Dictionary, order: int) -> String:
  var unlocked := ["any", "up", "down"] if order >= 2 else ["any"]
  if order >= 6: unlocked.append_array(["top", "bottom"])
  for i in range(mini(order, INTRODUCED.size())): unlocked.append_array(INTRODUCED[i])
  var authored: Array = level.particles.values() + level.inventory.keys()
  for detector in level.detectors.values(): authored.append_array(detector)
  for kind in authored:
    if kind not in unlocked: return "%s is unavailable in this chapter." % kind
  return ""

static func best(key: String, progress_file := PROGRESS) -> int:
  if key.is_empty(): return -1
  var progress := ConfigFile.new()
  if progress.load(progress_file) != OK: return -1
  return int(progress.get_value("turns", key, -1))

static func stars(level: Dictionary, turns: int) -> int:
  if turns < 0: return 0
  var count := 1
  var two := int(level.get("two_star", -1))
  var three := int(level.get("three_star", -1))
  if two >= 0 and turns <= two: count += 1
  if three >= 0 and turns <= three: count += 1
  return count

static func record(key: String, turns: int, progress_file := PROGRESS) -> Error:
  if key.is_empty(): return OK
  var progress := ConfigFile.new()
  var error := progress.load(progress_file)
  if error != OK and error != ERR_FILE_NOT_FOUND: return error
  var previous := int(progress.get_value("turns", key, -1))
  if previous >= 0 and previous <= turns: return OK
  progress.set_value("turns", key, turns)
  var temporary := "%s.%d.tmp" % [progress_file, Time.get_ticks_usec()]
  error = progress.save(temporary)
  if error == OK: error = DirAccess.rename_absolute(temporary, progress_file)
  if error != OK and FileAccess.file_exists(temporary): DirAccess.remove_absolute(temporary)
  return error

static func score_key(path: String, source: String) -> String:
  # Revising the puzzle starts a fresh record.
  return (path + "\n" + source).sha256_text()
