extends Control

const UI = preload("res://MainScene/workspace_theme.gd")
const BOARD = preload("res://Vacuum/vacuum_board.gd")

var content: VBoxContainer
var toolbar: HFlowContainer
var body: BoxContainer
var board_view
var sidebar: VBoxContainer
var sidebar_panel: PanelContainer
var _scroll_sidebar := true

func build_workspace(scroll_sidebar := true) -> void:
  _scroll_sidebar = scroll_sidebar
  set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
  theme = UI.theme()
  var background := ColorRect.new()
  background.color = UI.BACKGROUND
  background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
  add_child(background)
  var frame := UI.margin(12)
  frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
  add_child(frame)
  content = VBoxContainer.new()
  frame.add_child(content)
  toolbar = HFlowContainer.new()
  content.add_child(toolbar)
  body = BoxContainer.new()
  body.size_flags_vertical = Control.SIZE_EXPAND_FILL
  content.add_child(body)
  board_view = BOARD.new()
  board_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  board_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
  body.add_child(board_view)
  sidebar_panel = PanelContainer.new()
  body.add_child(sidebar_panel)
  var padding := UI.margin(9)
  sidebar_panel.add_child(padding)
  sidebar = VBoxContainer.new()
  sidebar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  if scroll_sidebar:
    var scroll := UI.vertical_scroll()
    padding.add_child(scroll)
    scroll.add_child(sidebar)
  else:
    padding.add_child(sidebar)
  resized.connect(_layout_workspace)
  _layout_workspace()

func _layout_workspace() -> void:
  var compact := size.x < 740.0
  body.vertical = compact
  if _scroll_sidebar:
    sidebar_panel.custom_minimum_size = Vector2(0, 195) if compact else Vector2(268, 0)
  else:
    sidebar_panel.custom_minimum_size = Vector2(0, clampf(size.y * 0.44, 218.0, 370.0)) if compact else Vector2(366, 0)

func add_wrapped(parent: Node, value: String = "", muted := false) -> Label:
  var label := UI.label(value)
  label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
  if muted: UI.muted(label)
  parent.add_child(label)
  return label

func clear_children(parent: Node) -> void:
  for child in parent.get_children():
    parent.remove_child(child)
    child.queue_free()
