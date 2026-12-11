extends Node2D

const PARTICLES = preload("res://Particles/particle_catalog.gd")
var particle_names: Array[String] = []
var emitter_preview: bool = false

func _process(_delta: float) -> void:
  # Counteract the parent rotation while keeping the preview attached to it.
  if not is_zero_approx(global_rotation):
    global_rotation = 0.0

func _icon_layout() -> Array[Rect2]:
  var bounds: Array[Rect2] = []
  var count := particle_names.size()
  if count == 0: return bounds
  var max_size := 65.0 if emitter_preview else 48.0
  var max_width := 96.0 if emitter_preview else 84.0
  var max_height := 86.0 if emitter_preview else 72.0
  var columns := count
  var rows := 1
  var icon_size := minf(max_size, max_width / count)
  var wrapped_columns := ceili(float(count) / 2.0)
  var wrapped_size := minf(minf(max_size, max_width / wrapped_columns), max_height / 2.0)
  if count > 1 and wrapped_size > icon_size:
    columns = wrapped_columns
    rows = 2
    icon_size = wrapped_size
  # Keep the detector ID readable at the top of a two-line preview.
  var offset := 9.0 if rows == 2 and not emitter_preview and is_instance_valid(get_parent()) and get_parent().has_meta("detector_id") else 0.0
  for i in range(count):
    var row := floori(float(i) / columns)
    var row_count := mini(columns, count - row * columns)
    var x := (float(i % columns) - float(row_count) * 0.5) * icon_size
    var y := (float(row) - float(rows) * 0.5) * icon_size + offset
    bounds.append(Rect2(x, y, icon_size, icon_size))
  return bounds

func _draw() -> void:
  var layout := _icon_layout()
  for i in range(particle_names.size()):
    var name := particle_names[i]
    var bounds := layout[i]
    var icon_size := bounds.size.x
    var texture := PARTICLES.texture_for(name)
    if Particle.texture_is_blank(texture):
      var tint: Color = Particle.COLOUR_TINTS.get(PARTICLES.TYPES[PARTICLES.emission_name(name)][2], Color("b9dbef"))
      draw_circle(bounds.get_center(), icon_size * 0.3, tint)
    else:
      draw_texture_rect(texture, bounds, false, Color(1, 1, 1, 0.7))

func show_particles(names: Array[String]) -> void:
  particle_names = names.duplicate()
  queue_redraw()
