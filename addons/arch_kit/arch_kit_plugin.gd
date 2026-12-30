@tool
extends EditorPlugin

const FloorPlanGizmo = preload("res://addons/arch_kit/floor_plan_gizmo.gd")
const DoorGizmo = preload("res://addons/arch_kit/door_gizmo.gd")
const StairsGizmo = preload("res://addons/arch_kit/stairs_gizmo.gd")
const PolygonGizmo = preload("res://addons/arch_kit/polygon_gizmo.gd")

const SNAP_STEPS := [0.0, 0.1, 0.25, 0.5, 1.0]

var _gizmos: Array[EditorNode3DGizmoPlugin] = []
var _hud_layer: Control = null
var _hud: ArchStudioHUD = null
var _radial: ArchRadialMenu = null
var _tools: ArchViewportTools = null

var _selected_node: Node = null
var _snap_idx: int = 2 # 0.25m default
var _telemetry_accum: float = 0.0


func _process(delta: float) -> void:
	if not is_instance_valid(_selected_node):
		return
	if not (_is_arch_mesh_node(_selected_node) or _selected_node is ArchDoor):
		return
	_telemetry_accum += delta
	if _telemetry_accum >= 0.15:
		_telemetry_accum = 0.0
		_refresh_telemetry()


func _enter_tree() -> void:
	var ur := get_undo_redo()
	_gizmos = [
		FloorPlanGizmo.new(ur),
		DoorGizmo.new(ur),
		StairsGizmo.new(ur),
		PolygonGizmo.new(ur),
	]
	for g in _gizmos:
		add_node_3d_gizmo_plugin(g)

	_radial = ArchRadialMenu.new()
	_tools = ArchViewportTools.new()
	_tools.snap_grid = SNAP_STEPS[_snap_idx]

	_mount_studio_hud()
	get_editor_interface().get_selection().selection_changed.connect(_on_selection_changed)
	_refresh_telemetry()


func _exit_tree() -> void:
	var sel := get_editor_interface().get_selection()
	if sel and sel.selection_changed.is_connected(_on_selection_changed):
		sel.selection_changed.disconnect(_on_selection_changed)

	for g in _gizmos:
		remove_node_3d_gizmo_plugin(g)
	_gizmos.clear()

	if is_instance_valid(_hud_layer):
		_hud_layer.queue_free()
		_hud_layer = null
		_hud = null


func _mount_studio_hud() -> void:
	var vp := get_editor_interface().get_editor_viewport_3d(0)
	if not vp:
		return
	var vp_container := vp.get_parent()
	var host: Node = vp_container.get_parent() if (vp_container != null and vp_container.get_parent() is Control) else vp_container
	if not host:
		return

	_hud_layer = Control.new()
	_hud_layer.name = "LevelCraftHUDLayer"
	_hud_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_layer.z_index = 100

	_hud = ArchStudioHUD.new()
	_hud.mode_selected.connect(_set_tool_mode)
	_hud.quick_spawn_requested.connect(_on_quick_spawn)
	_hud.snap_cycled.connect(_on_cycle_snap)
	_hud.radial_requested.connect(_on_open_radial_center)
	_hud.update_snap_label(SNAP_STEPS[_snap_idx])

	_hud_layer.add_child(_hud)
	host.add_child(_hud_layer)
	host.move_child(_hud_layer, host.get_child_count() - 1)


func _handles(object: Object) -> bool:
	return object is Node


func _edit(object: Object) -> void:
	_selected_node = object as Node if object is Node else null
	_refresh_telemetry()
	update_overlays()


func _on_selection_changed() -> void:
	var nodes := get_editor_interface().get_selection().get_selected_nodes()
	_selected_node = nodes[0] if not nodes.is_empty() else null
	_refresh_telemetry()
	update_overlays()


func _is_arch_mesh_node(obj: Object) -> bool:
	if not is_instance_valid(obj):
		return false
	if (obj is ArchFloorPlan or obj is ArchTrim or obj is ArchStairs
			or obj is ArchPolygon or obj is ArchPillar):
		return true
	if obj is MeshInstance3D:
		var m := (obj as MeshInstance3D).mesh
		if m is ArchRoomMesh or m is ArchStairsMesh or m is ArchPillarMesh:
			return true
	return false


func _refresh_telemetry() -> void:
	if not is_instance_valid(_hud):
		return
	if not is_instance_valid(_selected_node):
		_selected_node = null
	var is_arch_mesh := _is_arch_mesh_node(_selected_node)
	var is_fp := is_instance_valid(_selected_node) and _selected_node is ArchFloorPlan
	var text := ""
	if is_arch_mesh:
		var mi := _selected_node as MeshInstance3D
		var verts := 0
		var tris := 0
		if mi.mesh != null:
			for s in mi.mesh.get_surface_count():
				var arr := mi.mesh.surface_get_arrays(s)
				if arr.is_empty():
					continue
				var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
				var idx_var: Variant = arr[Mesh.ARRAY_INDEX]
				verts += v.size()
				if idx_var is PackedInt32Array and (idx_var as PackedInt32Array).size() > 0:
					tris += (idx_var as PackedInt32Array).size() / 3
				else:
					tris += v.size() / 3
		text = "%s  |  %d Polys (Tris)  ·  %d Verts" % [mi.name, tris, verts]
	elif is_instance_valid(_selected_node) and _selected_node is ArchDoor:
		var d := _selected_node as ArchDoor
		var m_lbl := "Swing" if d.door_motion == ArchDoorRig.DoorMotion.SWING else "Slide"
		text = "%s  |  Door %.2fm x %.2fm  ·  %s (E / Click / Auto)" % [d.name, d.size.x, d.size.y, m_lbl]
	_hud.update_telemetry(text, is_fp)


func _set_tool_mode(mode: int) -> void:
	_tools.mode = mode
	_tools.reset_draft()
	if is_instance_valid(_hud):
		_hud.set_active_mode(mode)
	update_overlays()


func _on_cycle_snap() -> void:
	_snap_idx = (_snap_idx + 1) % SNAP_STEPS.size()
	_tools.snap_grid = SNAP_STEPS[_snap_idx]
	if is_instance_valid(_hud):
		_hud.update_snap_label(_tools.snap_grid)


func _on_open_radial_center() -> void:
	var vp := get_editor_interface().get_editor_viewport_3d(0)
	if vp:
		_radial.open_at(Vector2(vp.size) * 0.5, Vector2(vp.size))
		update_overlays()


func _forward_3d_gui_input(camera: Camera3D, event: InputEvent) -> int:
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo:
			if k.keycode == KEY_Q and k.alt_pressed:
				if _radial.is_open:
					_radial.close()
				else:
					var vp := get_editor_interface().get_editor_viewport_3d(0)
					var vp_sz := Vector2(vp.size) if vp else Vector2.ZERO
					_radial.open_at(_tools.last_mouse, vp_sz)
				update_overlays()
				return EditorPlugin.AFTER_GUI_INPUT_STOP

			if not k.ctrl_pressed and not k.alt_pressed and not k.shift_pressed and not k.meta_pressed and not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
				match k.keycode:
					KEY_1: _set_tool_mode(ArchStudioHUD.ToolMode.SELECT); return EditorPlugin.AFTER_GUI_INPUT_STOP
					KEY_2: _set_tool_mode(ArchStudioHUD.ToolMode.DRAW_ROOM); return EditorPlugin.AFTER_GUI_INPUT_STOP
					KEY_3: _set_tool_mode(ArchStudioHUD.ToolMode.DRAW_WALL); return EditorPlugin.AFTER_GUI_INPUT_STOP
					KEY_4: _set_tool_mode(ArchStudioHUD.ToolMode.WALL_PUNCH); return EditorPlugin.AFTER_GUI_INPUT_STOP
					KEY_5:
						if is_instance_valid(_hud): _hud.show_pro_prompt("Curved Sidewalk & Path Tool")
						return EditorPlugin.AFTER_GUI_INPUT_STOP
					KEY_T:
						if is_instance_valid(_hud): _hud.show_pro_prompt("Live Image & GPU Material Studio")
						return EditorPlugin.AFTER_GUI_INPUT_STOP

	if _radial.is_open:
		if event is InputEventMouseMotion:
			_radial.update_mouse((event as InputEventMouseMotion).position)
			update_overlays()
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				var action_id := _radial.get_hovered_id()
				_radial.close()
				if not action_id.is_empty():
					_execute_radial_action(action_id)
				update_overlays()
				return EditorPlugin.AFTER_GUI_INPUT_STOP
			if mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
				_radial.close()
				update_overlays()
				return EditorPlugin.AFTER_GUI_INPUT_STOP
		if event is InputEventKey and (event as InputEventKey).pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
			_radial.close()
			update_overlays()
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		return EditorPlugin.AFTER_GUI_INPUT_STOP

	if not is_instance_valid(_selected_node):
		_selected_node = null
	var root := get_editor_interface().get_edited_scene_root()
	var res := _tools.handle_input(camera, event, _selected_node, root, get_undo_redo(), get_editor_interface())
	if res == -2:
		_set_tool_mode(ArchStudioHUD.ToolMode.SELECT)
		return EditorPlugin.AFTER_GUI_INPUT_STOP
	if res == EditorPlugin.AFTER_GUI_INPUT_STOP:
		update_overlays()
		_refresh_telemetry()
	elif _tools.mode != ArchStudioHUD.ToolMode.SELECT or Time.get_ticks_msec() < _tools.bevel_toast_until:
		update_overlays()
	return res


func _forward_3d_draw_over_viewport(viewport_control: Control) -> void:
	var valid_sel: Node = _selected_node if is_instance_valid(_selected_node) else null
	if _tools != null:
		_tools.draw_overlay(viewport_control, valid_sel)
	if _radial != null and _radial.is_open:
		_radial.draw(viewport_control)


func _execute_radial_action(action_id: String) -> void:
	match action_id:
		"draw_room": _set_tool_mode(ArchStudioHUD.ToolMode.DRAW_ROOM)
		"draw_wall": _set_tool_mode(ArchStudioHUD.ToolMode.DRAW_WALL)
		"wall_punch": _set_tool_mode(ArchStudioHUD.ToolMode.WALL_PUNCH)
		"draw_path":
			if is_instance_valid(_hud): _hud.show_pro_prompt("Curved Sidewalk & Path Tool")
		"roof":
			if is_instance_valid(_hud): _hud.show_pro_prompt("Auto-Fitting 5-Mode Roofs")
		"stairs", "pillar", "trim": _on_quick_spawn(action_id)


func _on_quick_spawn(kind: String) -> void:
	var root := get_editor_interface().get_edited_scene_root()
	if not root:
		return
	var parent: Node = root
	var node: Node3D = null
	var node_name := "ArchNode"

	match kind:
		"trim":
			var t := ArchTrim.new()
			if is_instance_valid(_selected_node) and _selected_node is ArchFloorPlan:
				parent = _selected_node
				t.follow_parent_floor_plan = true
				t.profile_preset = ArchTrim.ProfilePreset.BASEBOARD
			node = t
			node_name = "ArchTrim"
		"stairs":
			node = ArchStairs.new()
			node_name = "ArchStairs"
		"pillar":
			node = ArchPillar.new()
			node_name = "ArchPillar"
		"polygon":
			node = ArchPolygon.new()
			node_name = "ArchPolygon"

	if not node:
		return
	node.name = node_name

	var ur := get_undo_redo()
	ur.create_action("Spawn " + node_name, UndoRedo.MERGE_DISABLE, parent)
	ur.add_do_method(parent, "add_child", node, true)
	ur.add_do_property(node, "owner", root)
	ur.add_do_reference(node)
	ur.add_undo_method(parent, "remove_child", node)
	ur.commit_action()

	get_editor_interface().get_selection().clear()
	get_editor_interface().get_selection().add_node(node)
	_set_tool_mode(ArchStudioHUD.ToolMode.SELECT)
	_refresh_telemetry()
