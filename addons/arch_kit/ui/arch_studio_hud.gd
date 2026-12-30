@tool
class_name ArchStudioHUD
extends Control

signal mode_selected(mode: int)
signal quick_spawn_requested(kind: String)
signal snap_cycled()
signal radial_requested()

enum ToolMode {
	SELECT = 0,
	DRAW_ROOM = 1,
	DRAW_WALL = 2,
	WALL_PUNCH = 3,
	DRAW_PATH = 4,
}

enum ViewMode {
	FULL = 0,
	MINIMAL = 1,
	HIDDEN = 2,
}

enum DockEdge {
	BOTTOM = 0,
	TOP = 1,
	LEFT = 2,
	RIGHT = 3,
	FLOAT = 4,
}

const BG_PANEL := Color(0.13, 0.145, 0.17, 0.95)
const BG_SUB := Color(0.11, 0.125, 0.15, 0.88)
const BORDER_SUBTLE := Color(0.24, 0.27, 0.32, 0.92)
const ACCENT := Color(0.28, 0.55, 0.78, 1.0)
const TXT_MAIN := Color(0.88, 0.90, 0.93)
const TXT_MUTED := Color(0.62, 0.66, 0.72)

const EDGE_MARGIN := 12.0
const SNAP_ZONE := 64.0

var _mode_buttons: Dictionary = {}
var _all_tool_buttons: Array[Button] = []
var _dividers: Array[ColorRect] = []

var _dock_panel: PanelContainer
var _main_box: BoxContainer
var _tools_box: BoxContainer
var _grip: Label
var _orient_btn: Button
var _mode_toggle_btn: Button
var _hide_btn: Button
var _reopen_btn: Button
var _extra_box: BoxContainer
var _pro_dialog: ConfirmationDialog
var _last_open_view: int = ViewMode.FULL

var _add_btn: Button
var _more_btn: Button
var _add_popup: PopupMenu
var _more_popup: PopupMenu

var _telemetry_panel: PanelContainer
var _telemetry_label: Label
var _hint_label: Label
var _snap_btn: Button
var _tex_btn: Button

var _current_mode: int = ToolMode.SELECT
var _view_mode: int = ViewMode.FULL
var _dock_edge: int = DockEdge.BOTTOM
var _is_vertical: bool = false
var _float_pos: Vector2 = Vector2(20, 48)
var _dragging: bool = false
var _drag_offset: Vector2 = Vector2.ZERO
var _last_click_ms: int = 0
var _has_telemetry_text: bool = false
var _is_floor_plan: bool = false


func _init() -> void:
	name = "ArchKitHUD"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()


func _ready() -> void:
	resized.connect(_relayout_deferred)
	_relayout_deferred()


func _make_panel_style(bg: Color, border: Color, radius: int = 6) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(radius)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.26)
	sb.shadow_size = 5
	sb.shadow_offset = Vector2(0, 2)
	sb.content_margin_left = 5
	sb.content_margin_right = 5
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


func _make_btn_style(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


func _style_button(btn: Button, active: bool = false) -> void:
	var normal_bg := Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.28) if active else Color(0.17, 0.19, 0.22, 0.0)
	var normal_bd := ACCENT if active else Color(0.0, 0.0, 0.0, 0.0)
	var hover_bg := Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.36) if active else Color(0.22, 0.25, 0.30, 0.88)
	var hover_bd := ACCENT if active else BORDER_SUBTLE
	btn.add_theme_stylebox_override("normal", _make_btn_style(normal_bg, normal_bd))
	btn.add_theme_stylebox_override("hover", _make_btn_style(hover_bg, hover_bd))
	btn.add_theme_stylebox_override("pressed", _make_btn_style(Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.42), ACCENT))
	btn.add_theme_stylebox_override("disabled", _make_btn_style(Color(0.0, 0.0, 0.0, 0.0), Color(0.0, 0.0, 0.0, 0.0)))
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_color_override("font_color", Color.WHITE if active else TXT_MAIN)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
	btn.add_theme_color_override("font_disabled_color", Color(0.45, 0.48, 0.53, 0.6))
	btn.add_theme_font_size_override("font_size", 11)


func _style_popup(pm: PopupMenu) -> void:
	var panel := _make_panel_style(BG_PANEL, BORDER_SUBTLE, 6)
	panel.content_margin_left = 4
	panel.content_margin_right = 4
	panel.content_margin_top = 4
	panel.content_margin_bottom = 4
	pm.add_theme_stylebox_override("panel", panel)
	var hover := _make_btn_style(Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.32), ACCENT)
	pm.add_theme_stylebox_override("hover", hover)
	pm.add_theme_color_override("font_color", TXT_MAIN)
	pm.add_theme_color_override("font_hover_color", Color.WHITE)
	pm.add_theme_color_override("font_disabled_color", Color(0.45, 0.48, 0.53, 0.6))
	pm.add_theme_font_size_override("font_size", 12)


func _build_ui() -> void:
	# 1. Clean Compact Poly-Count & Draw-Hint Pill (auto-hides when nothing to show!)
	_telemetry_panel = PanelContainer.new()
	_telemetry_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_telemetry_panel.add_theme_stylebox_override("panel", _make_panel_style(BG_SUB, BORDER_SUBTLE, 5))
	add_child(_telemetry_panel)

	var tele_row := HBoxContainer.new()
	tele_row.add_theme_constant_override("separation", 10)
	_telemetry_panel.add_child(tele_row)

	_telemetry_label = Label.new()
	_telemetry_label.text = ""
	_telemetry_label.visible = false
	_telemetry_label.add_theme_color_override("font_color", TXT_MAIN)
	_telemetry_label.add_theme_font_size_override("font_size", 11)
	tele_row.add_child(_telemetry_label)

	_hint_label = Label.new()
	_hint_label.text = ""
	_hint_label.visible = false
	_hint_label.add_theme_color_override("font_color", TXT_MUTED)
	_hint_label.add_theme_font_size_override("font_size", 11)
	tele_row.add_child(_hint_label)

	# 3. Ultra-Compact Draggable & Dockable Toolbar (Dynamic Horizontal / Vertical)
	_dock_panel = PanelContainer.new()
	_dock_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_dock_panel.add_theme_stylebox_override("panel", _make_panel_style(BG_PANEL, BORDER_SUBTLE, 7))
	_dock_panel.gui_input.connect(_on_dock_gui_input)
	add_child(_dock_panel)

	_main_box = BoxContainer.new()
	_main_box.vertical = false
	_main_box.add_theme_constant_override("separation", 2)
	_dock_panel.add_child(_main_box)

	# Drag Grip
	_grip = Label.new()
	_grip.text = "⋮⋮"
	_grip.tooltip_text = "Drag anywhere (snaps to edges) · Double-click for Minimal"
	_grip.mouse_filter = Control.MOUSE_FILTER_STOP
	_grip.mouse_default_cursor_shape = Control.CURSOR_MOVE
	_grip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_grip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_grip.custom_minimum_size = Vector2(16, 20)
	_grip.add_theme_color_override("font_color", TXT_MUTED)
	_grip.add_theme_font_size_override("font_size", 12)
	_grip.gui_input.connect(_on_dock_gui_input)
	_main_box.add_child(_grip)

	# Tools container (hidden cleanly in HIDDEN state)
	_tools_box = BoxContainer.new()
	_tools_box.vertical = false
	_tools_box.add_theme_constant_override("separation", 2)
	_main_box.add_child(_tools_box)

	# 5 Core Modes + Add (Free Lite tools + Pro locked previews -> tamilbrothers.dev)
	var lock_ic := ArchIcons.get_icon("lock")

	_add_mode_btn(_tools_box, ToolMode.SELECT, "Select", "select", "Select & Edit [1]")
	_add_mode_btn(_tools_box, ToolMode.DRAW_ROOM, "Room", "draw_room", "Draw Closed Room [2]")
	_add_mode_btn(_tools_box, ToolMode.DRAW_WALL, "Wall", "draw_wall", "Draw Interior Mitered Wall [3]")
	_add_mode_btn(_tools_box, ToolMode.WALL_PUNCH, "Door", "punch_cut", "Place Interactable Doorway on Wall [4]")
	_add_locked_btn(_tools_box, "Path", "Curved Sidewalk & Path Tool (LevelCraft Pro)")
	_add_btn = _add_action_btn(_tools_box, "Add ▾", "story", "Add Object (Stairs, Trim, Pillar, Polygon & Pro Generators...)", _open_add_menu)

	# Full-Only Utilities (hidden in Minimal mode so Minimal is genuinely ultra-compact!)
	_extra_box = BoxContainer.new()
	_extra_box.vertical = false
	_extra_box.add_theme_constant_override("separation", 2)
	_tools_box.add_child(_extra_box)

	_add_divider(_extra_box)
	_snap_btn = _add_action_btn(_extra_box, "0.25m", "snap", "Grid Snap (Free / 0.1 / 0.25 / 0.5 / 1.0m)", func(): snap_cycled.emit())
	_tex_btn = _add_locked_btn(_extra_box, "Mat", "Live Image & GPU Material Studio (LevelCraft Pro)")
	_more_btn = _add_action_btn(_extra_box, "Tools ▾", "theme", "Alt+Q Pie Menu & Pro Tools", _open_more_menu)

	# Orientation toggle (Horizontal <-> Vertical)
	_orient_btn = Button.new()
	_orient_btn.text = "⇅"
	_orient_btn.tooltip_text = "Flip Horizontal / Vertical"
	_orient_btn.focus_mode = Control.FOCUS_NONE
	_orient_btn.pressed.connect(_toggle_orientation)
	_main_box.add_child(_orient_btn)
	_style_button(_orient_btn, false)

	# Explicit 3-State Controls: Full <-> Min  |  × Hide  |  ArchKit (when hidden)
	_mode_toggle_btn = Button.new()
	_mode_toggle_btn.text = "Min"
	_mode_toggle_btn.tooltip_text = "Switch Between Full Toolbar and Minimal Icon-Only Strip"
	_mode_toggle_btn.focus_mode = Control.FOCUS_NONE
	_mode_toggle_btn.pressed.connect(_toggle_full_minimal)
	_main_box.add_child(_mode_toggle_btn)
	_style_button(_mode_toggle_btn, false)

	_hide_btn = Button.new()
	_hide_btn.text = "×"
	_hide_btn.tooltip_text = "Hide Toolbar to Compact Corner Pill"
	_hide_btn.focus_mode = Control.FOCUS_NONE
	_hide_btn.pressed.connect(func(): set_view_mode(ViewMode.HIDDEN))
	_main_box.add_child(_hide_btn)
	_style_button(_hide_btn, false)

	_reopen_btn = Button.new()
	_reopen_btn.text = LevelCraftConfig.display_name()
	_reopen_btn.icon = ArchIcons.get_icon("select")
	_reopen_btn.tooltip_text = "Open " + LevelCraftConfig.display_name() + " Toolbar"
	_reopen_btn.focus_mode = Control.FOCUS_NONE
	_reopen_btn.visible = false
	_reopen_btn.pressed.connect(func(): set_view_mode(_last_open_view))
	_main_box.add_child(_reopen_btn)
	_style_button(_reopen_btn, true)

	# Clean native upgrade dialog (only triggered when LevelCraftConfig.IS_LITE == true)
	_pro_dialog = ConfirmationDialog.new()
	_pro_dialog.title = "LevelCraft Pro — Tamil Brothers"
	_pro_dialog.ok_button_text = "Get LevelCraft Pro"
	_pro_dialog.cancel_button_text = "Later"
	_pro_dialog.confirmed.connect(func(): OS.shell_open(LevelCraftConfig.PRO_URL))
	add_child(_pro_dialog)

	# Build clean native Popups (Free Lite items + Pro upgrade pointers — zero Pro scripts bundled!)
	_add_popup = PopupMenu.new()
	_style_popup(_add_popup)
	_add_popup.add_icon_item(ArchIcons.get_icon("stairs"), "Stairs (Straight)", 1)
	_add_popup.add_icon_item(ArchIcons.get_icon("trim"), "Trim / Baseboard", 4)
	_add_popup.add_icon_item(ArchIcons.get_icon("pillar"), "Pillar / Column", 6)
	_add_popup.add_icon_item(ArchIcons.get_icon("draw_room"), "Polygon Slab (Holes)", 7)
	_add_popup.add_separator()
	_add_popup.add_icon_item(lock_ic, "Smart Windows, Arches & Glass  [Pro]", 9)
	_add_popup.add_icon_item(lock_ic, "+ Upper Floor (Auto Stairwell)  [Pro]", 0)
	_add_popup.add_icon_item(lock_ic, "Stairs (3D Spline / Spiral)  [Pro]", 2)
	_add_popup.add_icon_item(lock_ic, "Roof (Auto-Fit 5-Mode)  [Pro]", 3)
	_add_popup.add_icon_item(lock_ic, "3D Curved Pipe  [Pro]", 5)
	_add_popup.add_icon_item(lock_ic, "Mesh Array (Along Path)  [Pro]", 8)
	_add_popup.id_pressed.connect(_on_add_menu_id)
	add_child(_add_popup)

	_more_popup = PopupMenu.new()
	_style_popup(_more_popup)
	_more_popup.add_item("Quick Pie Menu (Alt+Q)", 22)
	_more_popup.add_separator()
	_more_popup.add_icon_item(lock_ic, "1-Click Bake Static Mesh  [Pro]", 21)
	_more_popup.add_icon_item(lock_ic, "1-Click Low Poly / Smooth LOD  [Pro]", 10)
	_more_popup.add_icon_item(lock_ic, "4 Architectural Material Styles  [Pro]", 20)
	_more_popup.add_separator()
	_more_popup.add_icon_item(lock_ic, "Upgrade to LevelCraft Pro -> tamilbrothers.dev", 99)
	_more_popup.id_pressed.connect(_on_more_menu_id)
	add_child(_more_popup)

	set_active_mode(ToolMode.SELECT)
	set_view_mode(ViewMode.FULL)


func _popup_near_button(pm: PopupMenu, btn: Button) -> void:
	if not is_instance_valid(pm) or not is_instance_valid(btn):
		return
	var r := Rect2(btn.get_screen_position(), btn.size)
	pm.reset_size()
	var psz: Vector2 = Vector2(pm.get_contents_minimum_size()) + Vector2(16.0, 16.0)
	var pos := Vector2i(int(r.position.x), int(r.position.y - psz.y - 4.0))
	if pos.y < 32:
		pos.y = int(r.end.y + 4.0)
	pm.popup(Rect2i(pos, Vector2i(int(maxf(195.0, psz.x)), int(psz.y))))


func show_pro_prompt(feature_name: String) -> void:
	_show_pro_prompt(feature_name)


func _show_pro_prompt(feature_name: String) -> void:
	if not is_instance_valid(_pro_dialog):
		return
	_pro_dialog.dialog_text = "%s is part of LevelCraft Pro.\n\nUnlock wall cutouts & smart auto-framed glass windows, 1-click static mesh baking, 3D winding/spiral stairs, multi-story stairwells, auto-fitting roofs, 3D pipes, live image texture studio, and Low-Poly LOD at:\n%s" % [feature_name, LevelCraftConfig.PRO_URL]
	_pro_dialog.popup_centered(Vector2i(420, 175))


func _open_add_menu() -> void:
	_popup_near_button(_add_popup, _add_btn)


func _open_more_menu() -> void:
	_popup_near_button(_more_popup, _more_btn)


func _on_add_menu_id(id: int) -> void:
	match id:
		1: quick_spawn_requested.emit("stairs")
		4: quick_spawn_requested.emit("trim")
		6: quick_spawn_requested.emit("pillar")
		7: quick_spawn_requested.emit("polygon")
		0: _show_pro_prompt("+ Upper Floor (Auto Stairwell)")
		2: _show_pro_prompt("3D Spline Winding & Floating Spiral Stairs")
		3: _show_pro_prompt("Auto-Fitting 5-Mode Roofs")
		5: _show_pro_prompt("3D Curved Pipes")
		8: _show_pro_prompt("Path Mesh Arrays")
		9: _show_pro_prompt("Smart Windows, Arches, Circles & Clearcoat Glass")


func _on_more_menu_id(id: int) -> void:
	match id:
		99: OS.shell_open(LevelCraftConfig.PRO_URL)
		10: _show_pro_prompt("1-Click Low-Poly / Balanced / Smooth LOD")
		20: _show_pro_prompt("4 Built-In Architectural Style Presets")
		21: _show_pro_prompt("1-Click Bake to Static Mesh (+ Collision)")
		22: radial_requested.emit()


func _on_dock_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				var now := Time.get_ticks_msec()
				if now - _last_click_ms < 320:
					_last_click_ms = 0
					if _view_mode == ViewMode.HIDDEN:
						set_view_mode(ViewMode.FULL)
					else:
						set_view_mode(ViewMode.MINIMAL if _view_mode == ViewMode.FULL else ViewMode.FULL)
					accept_event()
					return
				_last_click_ms = now
				_dragging = true
				_drag_offset = get_local_mouse_position() - _dock_panel.position
				accept_event()
			else:
				if _dragging:
					_dragging = false
					_snap_to_nearest_edge()
					accept_event()
	elif event is InputEventMouseMotion and _dragging:
		var mpos := get_local_mouse_position()
		_dock_edge = DockEdge.FLOAT
		_float_pos = mpos - _drag_offset
		var vp_sz := size
		if vp_sz.x > 100.0 and vp_sz.y > 100.0:
			if mpos.x < SNAP_ZONE or mpos.x > vp_sz.x - SNAP_ZONE:
				if not _is_vertical:
					_apply_orientation(true)
			elif mpos.y < SNAP_ZONE or mpos.y > vp_sz.y - SNAP_ZONE:
				if _is_vertical:
					_apply_orientation(false)
		_relayout_now()
		accept_event()


func _snap_to_nearest_edge() -> void:
	var vp_sz := size
	if vp_sz.x < 100.0 or vp_sz.y < 100.0:
		return
	var mpos := get_local_mouse_position()
	if mpos.x < SNAP_ZONE:
		_dock_edge = DockEdge.LEFT
		_apply_orientation(true)
	elif mpos.x > vp_sz.x - SNAP_ZONE:
		_dock_edge = DockEdge.RIGHT
		_apply_orientation(true)
	elif mpos.y < SNAP_ZONE:
		_dock_edge = DockEdge.TOP
		_apply_orientation(false)
	elif mpos.y > vp_sz.y - SNAP_ZONE:
		_dock_edge = DockEdge.BOTTOM
		_apply_orientation(false)
	else:
		_dock_edge = DockEdge.FLOAT
		_float_pos = _dock_panel.position
	_relayout_deferred()


func _toggle_orientation() -> void:
	_apply_orientation(not _is_vertical)
	if _dock_edge == DockEdge.BOTTOM or _dock_edge == DockEdge.TOP:
		if _is_vertical:
			_dock_edge = DockEdge.LEFT
	elif _dock_edge == DockEdge.LEFT or _dock_edge == DockEdge.RIGHT:
		if not _is_vertical:
			_dock_edge = DockEdge.BOTTOM
	_relayout_deferred()


func _apply_orientation(vertical: bool) -> void:
	_is_vertical = vertical
	if is_instance_valid(_main_box):
		_main_box.vertical = vertical
	if is_instance_valid(_tools_box):
		_tools_box.vertical = vertical
	if is_instance_valid(_extra_box):
		_extra_box.vertical = vertical
	if is_instance_valid(_grip):
		_grip.text = "⋯" if vertical else "⋮⋮"
	if is_instance_valid(_orient_btn):
		_orient_btn.text = "⇄" if vertical else "⇅"
	for d in _dividers:
		if is_instance_valid(d):
			d.custom_minimum_size = Vector2(20, 1) if vertical else Vector2(1, 18)
			d.size_flags_horizontal = Control.SIZE_SHRINK_CENTER if vertical else Control.SIZE_FILL
			d.size_flags_vertical = Control.SIZE_FILL if vertical else Control.SIZE_SHRINK_CENTER
	_refresh_button_labels()


func _toggle_full_minimal() -> void:
	set_view_mode(ViewMode.MINIMAL if _view_mode == ViewMode.FULL else ViewMode.FULL)


func set_view_mode(vm: int) -> void:
	_view_mode = clampi(vm, 0, 2)
	var is_hidden := (_view_mode == ViewMode.HIDDEN)
	var is_full := (_view_mode == ViewMode.FULL)
	if not is_hidden:
		_last_open_view = _view_mode

	if is_instance_valid(_tools_box):
		_tools_box.visible = not is_hidden
	if is_instance_valid(_extra_box):
		_extra_box.visible = is_full
	if is_instance_valid(_orient_btn):
		_orient_btn.visible = not is_hidden
	if is_instance_valid(_mode_toggle_btn):
		_mode_toggle_btn.visible = not is_hidden
		_mode_toggle_btn.text = "Min" if is_full else "Full"
		_mode_toggle_btn.tooltip_text = "Shrink to Minimal 6-Icon Strip" if is_full else "Expand to Full Toolbar"
	if is_instance_valid(_hide_btn):
		_hide_btn.visible = not is_hidden
	if is_instance_valid(_reopen_btn):
		_reopen_btn.visible = is_hidden

	_refresh_telemetry_visibility()
	_refresh_button_labels()
	_relayout_deferred()


func _refresh_telemetry_visibility() -> void:
	var is_hidden := (_view_mode == ViewMode.HIDDEN)
	var has_hint := (_current_mode != ToolMode.SELECT) and (_view_mode == ViewMode.FULL)
	if is_instance_valid(_hint_label):
		_hint_label.visible = has_hint
	if is_instance_valid(_telemetry_panel):
		_telemetry_panel.visible = (not is_hidden) and (_has_telemetry_text or has_hint)


func _refresh_button_labels() -> void:
	# Show labels in FULL mode (both Horizontal AND Vertical), and strict Icon-Only in MINIMAL mode!
	var show_text := (_view_mode == ViewMode.FULL)
	for btn in _all_tool_buttons:
		if not is_instance_valid(btn):
			continue
		btn.text = str(btn.get_meta("full_label", "")) if show_text else ""


func _relayout_deferred() -> void:
	call_deferred("_relayout_now")


func _relayout_now() -> void:
	if not is_instance_valid(_dock_panel):
		return
	var vp_sz := size
	if vp_sz.x < 40.0 or vp_sz.y < 40.0:
		return

	_dock_panel.reset_size()
	var d_sz := _dock_panel.get_combined_minimum_size()
	_dock_panel.size = d_sz

	var pos := Vector2.ZERO
	match _dock_edge:
		DockEdge.BOTTOM:
			pos = Vector2((vp_sz.x - d_sz.x) * 0.5, vp_sz.y - d_sz.y - EDGE_MARGIN)
		DockEdge.TOP:
			pos = Vector2((vp_sz.x - d_sz.x) * 0.5, EDGE_MARGIN + 32.0)
		DockEdge.LEFT:
			pos = Vector2(EDGE_MARGIN, maxf(40.0, (vp_sz.y - d_sz.y) * 0.5))
		DockEdge.RIGHT:
			pos = Vector2(vp_sz.x - d_sz.x - EDGE_MARGIN, maxf(40.0, (vp_sz.y - d_sz.y) * 0.5))
		DockEdge.FLOAT:
			pos = _float_pos

	pos.x = clampf(pos.x, 8.0, maxf(8.0, vp_sz.x - d_sz.x - 8.0))
	pos.y = clampf(pos.y, 32.0, maxf(32.0, vp_sz.y - d_sz.y - 8.0))
	_dock_panel.position = pos

	if is_instance_valid(_telemetry_panel) and _telemetry_panel.visible:
		_telemetry_panel.reset_size()
		var t_sz := _telemetry_panel.get_combined_minimum_size()
		_telemetry_panel.size = t_sz
		var t_pos := Vector2.ZERO
		if _is_vertical:
			t_pos = Vector2(pos.x + d_sz.x + 8.0, vp_sz.y - t_sz.y - EDGE_MARGIN) if pos.x < vp_sz.x * 0.5 else Vector2(pos.x - t_sz.x - 8.0, vp_sz.y - t_sz.y - EDGE_MARGIN)
		else:
			t_pos = Vector2(pos.x + (d_sz.x - t_sz.x) * 0.5, pos.y - t_sz.y - 6.0) if pos.y > vp_sz.y * 0.5 else Vector2(pos.x + (d_sz.x - t_sz.x) * 0.5, pos.y + d_sz.y + 6.0)
		t_pos.x = clampf(t_pos.x, 8.0, maxf(8.0, vp_sz.x - t_sz.x - 8.0))
		t_pos.y = clampf(t_pos.y, 32.0, maxf(32.0, vp_sz.y - t_sz.y - 8.0))
		_telemetry_panel.position = t_pos


func _add_divider(parent: Control) -> void:
	var d := ColorRect.new()
	d.color = BORDER_SUBTLE
	d.custom_minimum_size = Vector2(1, 18)
	d.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	parent.add_child(d)
	_dividers.append(d)


func _add_mode_btn(parent: Control, mode: int, label: String, icon_key: String, tip: String) -> void:
	var btn := Button.new()
	btn.text = label
	btn.set_meta("full_label", label)
	btn.tooltip_text = tip
	btn.icon = ArchIcons.get_icon(icon_key)
	btn.focus_mode = Control.FOCUS_NONE
	btn.pressed.connect(func(): mode_selected.emit(mode))
	parent.add_child(btn)
	_mode_buttons[mode] = btn
	_all_tool_buttons.append(btn)
	_style_button(btn, false)


func _add_action_btn(parent: Control, label: String, icon_key: String, tip: String, cb: Callable) -> Button:
	var btn := Button.new()
	btn.text = label
	btn.set_meta("full_label", label)
	btn.tooltip_text = tip
	btn.icon = ArchIcons.get_icon(icon_key)
	btn.focus_mode = Control.FOCUS_NONE
	btn.pressed.connect(cb)
	parent.add_child(btn)
	_all_tool_buttons.append(btn)
	_style_button(btn, false)
	return btn


func _add_locked_btn(parent: Control, label: String, feature_title: String) -> Button:
	var btn := Button.new()
	btn.text = label
	btn.set_meta("full_label", label)
	btn.tooltip_text = feature_title + " — Click to unlock at " + LevelCraftConfig.PRO_URL
	btn.icon = ArchIcons.get_icon("lock")
	btn.focus_mode = Control.FOCUS_NONE
	btn.pressed.connect(func(): _show_pro_prompt(feature_title))
	parent.add_child(btn)
	_all_tool_buttons.append(btn)
	_style_button(btn, false)
	btn.add_theme_color_override("font_color", Color(0.76, 0.70, 0.58))
	return btn


func set_active_mode(mode: int) -> void:
	_current_mode = mode
	for m in _mode_buttons:
		_style_button(_mode_buttons[m], m == mode)

	match mode:
		ToolMode.SELECT:
			_hint_label.text = ""
		ToolMode.DRAW_ROOM:
			_hint_label.text = "Click corners · Click start / Enter to close · Esc cancel"
		ToolMode.DRAW_WALL:
			_hint_label.text = "Click points (snaps to walls) · Right-click tap / Enter to finish · Esc"
		ToolMode.WALL_PUNCH:
			_hint_label.text = "Click or drag on any wall to place an Interactable Door (Swing / Slide) · Esc"
		ToolMode.DRAW_PATH:
			_hint_label.text = "Click points · Right-click tap / Enter to finish · Esc"
	_refresh_telemetry_visibility()
	_relayout_deferred()


func update_snap_label(snap_size: float) -> void:
	if is_instance_valid(_snap_btn):
		var lbl := "Free" if snap_size <= 0.001 else (str(snappedf(snap_size, 0.01)) + "m")
		_snap_btn.set_meta("full_label", lbl)
		_refresh_button_labels()
		_relayout_deferred()


func update_telemetry(text: String, is_floor_plan: bool) -> void:
	_has_telemetry_text = not text.is_empty()
	_is_floor_plan = is_floor_plan
	if is_instance_valid(_telemetry_label):
		_telemetry_label.visible = _has_telemetry_text
		_telemetry_label.text = text
	_refresh_telemetry_visibility()
	_relayout_deferred()
