extends Particle

const FIELD_RADIUS := 1.5 * SimulationGrid.CELL
const FIELD_COLOUR := Color("d1a740")

class FieldVisual extends Node2D:
  var radius := 0.0
  var line_width := 1.0

  func _draw() -> void:
    draw_circle(Vector2.ZERO, radius, Color(0.82, 0.65, 0.25, 0.09), true, -1.0, true)
    draw_arc(Vector2.ZERO, radius, 0.0, TAU, 64, Color(0.82, 0.65, 0.25, 0.4), line_width, true)

var field_visual: FieldVisual

func update_motion_offset() -> void:
  super.update_motion_offset()
  if not is_visible_in_tree(): return
  if not is_instance_valid(field_visual):
    field_visual = FieldVisual.new()
    field_visual.z_index = -1
    add_child(field_visual)
  var inverse_scale := 1.0 / absf(global_scale.x)
  var radius := FIELD_RADIUS * inverse_scale
  if field_visual.radius != radius:
    field_visual.radius = radius
    field_visual.line_width = 1.5 * inverse_scale
    field_visual.queue_redraw()
  field_visual.position = sprite.position
