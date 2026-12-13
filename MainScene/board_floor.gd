extends Node2D
## A purely visual board layer. The original tile supplies the grid and bevel;
## the shader adds stable, sparse details and a chapter-specific colour wash.

const TILE = preload("res://tile.png")
const FLOOR_SHADER = preload("res://MainScene/board_floor.gdshader")
const CELL := SimulationGrid.CELL

var board_size := Vector2i.ZERO
var floor_seed := 0
var chapter_tint := Vector3.ONE

static func _local_path(path: String) -> String:
  var normal := path.replace("\\", "/")
  if not normal.is_empty() and not normal.contains("://"):
    normal = ProjectSettings.localize_path(normal)
  return normal

static func chapter_number(path: String) -> int:
  var normal := _local_path(path)
  if not normal.begins_with("res://Levels/"): return 0
  var parts := normal.trim_prefix("res://Levels/").split("/")
  if parts.size() != 2: return 0
  var prefix := parts[0].get_slice(" - ", 0)
  if not prefix.is_valid_int(): return 0
  var number := int(prefix)
  return number if number >= 1 and number <= 8 else 0

static func tint_for_path(path: String) -> Vector3:
  # Multipliers preserve the existing tile's light/dark bevel and contrast.
  # Keep Electromagnetism and unbundled levels in the original blue.
  match chapter_number(path):
    2: return Vector3(1.19, 0.89, 0.79) # Chromadynamics: neutral graphite.
    3: return Vector3(1.20, 0.89, 0.96) # Mass and Matter: lilac.
    4: return Vector3(1.07, 0.99, 0.83) # Weak Interaction: sage.
    5: return Vector3(0.88, 0.99, 0.94) # Ghost Particles: cyan.
    6: return Vector3(1.28, 0.87, 0.76) # Heavy particles: muted rose.
    7: return Vector3(1.30, 0.98, 0.77) # Grand Unified Theory: sand.
    8: return Vector3(1.02, 0.89, 0.85) # Non-Standard Model: slate.
    _: return Vector3.ONE

static func seed_for_level(data: Dictionary, path: String) -> int:
  var normal := _local_path(path)
  # File identity (not file contents) means editing buildings, resizing the
  # board, resetting and playtesting cannot reshuffle existing floor tiles.
  # Custom files do not depend on the device-specific absolute directory.
  var key := normal.get_file()
  if chapter_number(normal) != 0:
    key = normal.trim_prefix("res://Levels/")
  if key.is_empty():
    key = str(data.get("title", ""))
    if key.is_empty(): key = "Untitled"
  # FNV-1a, explicitly bounded to a positive signed shader uniform.
  var value: int = 2166136261
  for byte in key.to_utf8_buffer():
    value = ((value ^ int(byte)) * 16777619) & 0xffffffff
  return value & 0x7fffffff

func configure(data: Dictionary, path: String) -> void:
  var dimensions := Vector2i(int(data.get("width", 0)), int(data.get("height", 0)))
  var seed := seed_for_level(data, path)
  var tint := tint_for_path(path)
  if material is ShaderMaterial and dimensions == board_size and seed == floor_seed and tint == chapter_tint:
    return
  board_size = dimensions
  floor_seed = seed
  chapter_tint = tint
  # Never share this material between simultaneous editor/playtest boards.
  if not material is ShaderMaterial:
    var floor_material := ShaderMaterial.new()
    floor_material.shader = FLOOR_SHADER
    material = floor_material
  var floor_material := material as ShaderMaterial
  floor_material.set_shader_parameter("board_size", Vector2(board_size))
  floor_material.set_shader_parameter("floor_seed", floor_seed)
  floor_material.set_shader_parameter("chapter_tint", chapter_tint)
  queue_redraw()

func _draw() -> void:
  if board_size.x <= 0 or board_size.y <= 0: return
  # One quad rather than a node or draw call per tile. The shader repeats the
  # existing artwork in grid-local UVs, so zooming and panning do not move it.
  draw_texture_rect(TILE, Rect2(-Vector2.ONE * CELL * 0.5, Vector2(board_size) * CELL), false)
