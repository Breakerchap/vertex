extends Node2D

const TILE = preload("res://tile.png")
const C := SimulationGrid.CELL
var width := 1
var height := 1

func _draw() -> void:
  for x in range(width):
    for y in range(height):
      draw_texture_rect(TILE, Rect2(Vector2(x, y) * C - Vector2.ONE * C * 0.5, Vector2.ONE * C), false)
