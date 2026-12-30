@tool
extends EditorNode3DGizmoPlugin

const ARROW_LEN := 0.90

var _undo_redo: EditorUndoRedoManager


func _init(ur: EditorUndoRedoManager = null) -> void:
	_undo_redo = ur
	ArchGizmoUtil.register_materials(self)


func _get_gizmo_name() -> String:
	return "ArchStairs"


func _has_gizmo(node: Node3D) -> bool:
	return node is ArchStairs


func _redraw(gizmo: EditorNode3DGizmo) -> void:
	gizmo.clear()
	var node := gizmo.get_node_3d() as ArchStairs
	if not node:
		return

	var w := node.width
	var h := node.total_height
	var l := node.total_length
	var center_lines := PackedVector3Array([
		Vector3(0.0, 0.06, 0.0),
		Vector3(0.0, h + 0.06, -l),
		Vector3(-w * 0.5, 0.02, 0.0),
		Vector3(w * 0.5, 0.02, 0.0),
	])
	gizmo.add_lines(center_lines, get_material("orange_line", gizmo), false)

	var sq_pts := PackedVector3Array([
		Vector3(0.0, h, -l),
		Vector3(0.0, 0.0, -l),
		Vector3(w * 0.5, 0.0, 0.0),
	])
	gizmo.add_handles(sq_pts, get_material("handles", gizmo), PackedInt32Array([0, 1, 2]))

	var inv_pts := PackedVector3Array()
	var inv_ids := PackedInt32Array()
	ArchGizmoUtil.add_arrow(gizmo, self, Vector3(0.0, h, -l), Vector3.UP, ARROW_LEN, "pivot_y", 10, 20, inv_pts, inv_ids)
	ArchGizmoUtil.add_arrow(gizmo, self, Vector3(0.0, 0.0, -l), Vector3.FORWARD, ARROW_LEN, "pivot_yellow", 11, 21, inv_pts, inv_ids)
	ArchGizmoUtil.add_arrow(gizmo, self, Vector3(w * 0.5, 0.0, 0.0), Vector3.RIGHT, ARROW_LEN, "pivot_yellow", 12, 22, inv_pts, inv_ids)
	gizmo.add_handles(inv_pts, get_material("handles_invisible", gizmo), inv_ids)


func _dim_idx(handle_id: int) -> int:
	return handle_id % 10


func _grab_offset(handle_id: int) -> float:
	if handle_id >= 20:
		return ARROW_LEN * ArchGizmoUtil.MID_FRAC
	if handle_id >= 10:
		return ARROW_LEN * ArchGizmoUtil.TIP_FRAC
	return 0.0


func _get_handle_name(_gizmo: EditorNode3DGizmo, handle_id: int, _secondary: bool) -> String:
	match _dim_idx(handle_id):
		0: return "Stair Height"
		1: return "Stair Length"
		2: return "Stair Width"
	return "Dimension"


func _get_handle_value(gizmo: EditorNode3DGizmo, handle_id: int, _secondary: bool) -> Variant:
	var node := gizmo.get_node_3d() as ArchStairs
	match _dim_idx(handle_id):
		0: return node.total_height
		1: return node.total_length
		2: return node.width
	return 0.0


func _set_handle(gizmo: EditorNode3DGizmo, handle_id: int, _secondary: bool, camera: Camera3D, screen_pos: Vector2) -> void:
	var node := gizmo.get_node_3d() as ArchStairs
	var dim := _dim_idx(handle_id)
	var inv := node.global_transform.affine_inverse()
	var ray_o := inv * camera.project_ray_origin(screen_pos)
	var ray_d := (inv.basis * camera.project_ray_normal(screen_pos)).normalized()
	var axis := Vector3.UP if dim == 0 else (Vector3.FORWARD if dim == 1 else Vector3.RIGHT)
	var origin := Vector3(0.0, 0.0, -node.total_length) if dim == 0 else Vector3.ZERO
	var seg := Geometry3D.get_closest_points_between_segments(origin - axis * 100.0, origin + axis * 100.0, ray_o, ray_o + ray_d * 200.0)
	var val := (seg[0] - origin).dot(axis) - _grab_offset(handle_id)
	if dim == 2:
		val *= 2.0
	val = snappedf(val, 0.05) if Input.is_key_pressed(KEY_CTRL) else val
	match dim:
		0: node.total_height = clampf(val, 0.2, 20.0)
		1: node.total_length = clampf(val, 0.5, 30.0)
		2: node.width = clampf(val, 0.4, 10.0)
	node.rebuild()


func _commit_handle(gizmo: EditorNode3DGizmo, handle_id: int, _secondary: bool, restore: Variant, cancel: bool) -> void:
	var node := gizmo.get_node_3d() as ArchStairs
	var prop := "total_height"
	var cur := node.total_height
	match _dim_idx(handle_id):
		1:
			prop = "total_length"
			cur = node.total_length
		2:
			prop = "width"
			cur = node.width
	if cancel:
		node.set(prop, float(restore))
		node.rebuild()
		return
	if _undo_redo != null:
		_undo_redo.create_action("Resize ArchStairs", UndoRedo.MERGE_DISABLE, node)
		_undo_redo.add_do_property(node, prop, cur)
		_undo_redo.add_do_method(node, "rebuild")
		_undo_redo.add_undo_property(node, prop, float(restore))
		_undo_redo.add_undo_method(node, "rebuild")
		_undo_redo.commit_action()
