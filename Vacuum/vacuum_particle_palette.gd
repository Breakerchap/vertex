extends VBoxContainer

signal picked(kind: String)

const PARTICLES = preload("res://Particles/particle_catalog.gd")
const UI = preload("res://MainScene/workspace_theme.gd")
const GROUPS := {
  "Common": ["electron", "positron", "photon"],
  "Leptons": ["muon", "anti_muon", "tau", "anti_tau", "alpha_neutrino", "beta_neutrino", "delta_neutrino"],
  "Quarks": ["up_r", "up_g", "up_b", "down_r", "down_g", "down_b", "top_r", "top_g", "top_b", "bottom_r", "bottom_g", "bottom_b"],
  "Hadrons": ["proton", "neutron", "pion_plus", "pion_zero", "pion_minus", "delta_plus", "delta_minus"],
  "Other bosons": ["gluon", "z_boson", "w_plus", "w_minus", "higgs"],
}
const MATCHES := ["any", "up", "down", "top", "bottom"]

var texture_for: Callable
var search: LineEdit
var scroll: ScrollContainer
var groups: VBoxContainer
var buttons := {}
var _allow_matches := false
var _active := ""

func _ready() -> void:
  size_flags_vertical = Control.SIZE_EXPAND_FILL
  search = LineEdit.new()
  search.placeholder_text = "Search particles"
  search.clear_button_enabled = true
  search.text_changed.connect(func(_text: String) -> void: _rebuild())
  search.text_submitted.connect(_submit_search)
  add_child(search)
  scroll = UI.vertical_scroll()
  scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
  scroll.custom_minimum_size.y = 64
  add_child(scroll)
  groups = VBoxContainer.new()
  groups.size_flags_horizontal = Control.SIZE_EXPAND_FILL
  groups.add_theme_constant_override("separation", 9)
  scroll.add_child(groups)
  resized.connect(_fit_columns)
  _rebuild()

func configure(allow_matches: bool, active: String) -> void:
  var changed := active != _active
  _active = active
  if _allow_matches != allow_matches:
    _allow_matches = allow_matches
    _rebuild()
  elif changed:
    _show_active()

static func display_name(kind: String) -> String:
  return "Any particle" if kind == "any" else PARTICLES.label(kind)

func _rebuild() -> void:
  for child in groups.get_children():
    groups.remove_child(child)
    child.queue_free()
  buttons.clear()
  var query := _search_key(search.text.strip_edges())
  for heading in GROUPS:
    _add_group(heading, GROUPS[heading], query)
    if heading == "Common" and _allow_matches: _add_group("Detector matches", MATCHES, query)
  if buttons.is_empty():
    var empty := UI.label("No matching particles")
    UI.muted(empty)
    groups.add_child(empty)
  scroll.set_deferred("scroll_vertical", 0)
  _show_active()
  _fit_columns()

func _add_group(heading: String, names: Array, query: String) -> void:
  var visible_names := names.filter(func(kind: String) -> bool:
    var keywords := _search_key(kind + " " + display_name(kind))
    for word in query.split(" ", false):
      if word not in keywords: return false
    return true)
  if visible_names.is_empty(): return
  var label := UI.label(heading)
  UI.muted(label)
  groups.add_child(label)
  var grid := GridContainer.new()
  grid.columns = 2
  grid.add_theme_constant_override("h_separation", 5)
  grid.add_theme_constant_override("v_separation", 5)
  groups.add_child(grid)
  for kind in visible_names:
    var button := UI.button(grid, display_name(kind), _pick.bind(kind))
    button.alignment = HORIZONTAL_ALIGNMENT_LEFT
    button.custom_minimum_size.y = 35
    button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
    button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
    button.tooltip_text = display_name(kind)
    button.action_mode = BaseButton.ACTION_MODE_BUTTON_RELEASE
    if PARTICLES.TYPES.has(kind):
      button.icon = texture_for.call(kind)
      button.add_theme_constant_override("icon_max_width", 21)
    buttons[kind] = button

func _show_active() -> void:
  for kind in buttons:
    buttons[kind].theme_type_variation = "PrimaryButton" if kind == _active else ""

func _fit_columns() -> void:
  var columns := clampi(floori(size.x / 136.0), 2, 4)
  for group in groups.get_children():
    if group is GridContainer: group.columns = columns

func _pick(kind: String) -> void:
  picked.emit(kind)

func _submit_search(_text: String) -> void:
  if buttons.size() == 1: _pick(buttons.keys()[0])

func _search_key(value: String) -> String:
  return value.to_lower().replace("_", " ").replace("⁺", "+").replace("⁻", "-")
