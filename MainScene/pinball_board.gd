extends Node2D

const BOARD_FLOOR = preload("res://MainScene/board_floor.gd")
var board_floor: BOARD_FLOOR

func configure_floor(level: Dictionary, path: String) -> void:
  if not is_instance_valid(board_floor):
    board_floor = BOARD_FLOOR.new()
    board_floor.name = "BoardFloor"
    board_floor.show_behind_parent = true
    add_child(board_floor)
  board_floor.configure(level, path)
