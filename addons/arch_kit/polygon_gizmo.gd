@tool
extends EditorNode3DGizmoPlugin

const HANDLE_PIVOT_X := 9500
const HANDLE_PIVOT_Z := 9501
const HANDLE_PIVOT_X_MID := 9502
const HANDLE_PIVOT_Z_MID := 9503
const ARROW_LEN := 0.85

var _undo_redo: EditorUndoRedoManager
var _is_dragging: bool = false
var _drag_start_outer: PackedVector2Array
var _selected_node_id: int = 0
var _selected_pt: int = -1
var _pivot_origin: Vector3 = Vector3.ZERO


func _init(ur: EditorUndoRedoManager = null) -> void:
	_undo_redo = ur
	ArchGizmoUtil.register_materials(self)


func _is_pivot_handle(id: int) -> bool:
	return id >= HANDLE_PIVOT_X and id <= HANDLE_PIVOT_Z_MID


func _get_gizmo_name() -> String:
	return "ArchPolygon"


func _has_gizmo(node: Node3D) -> bool:
	return node is ArchPolygon


func _redraw(gizmo: EditorNode3DGizmo) -> void:
	gizmo.clear()
	var poly := gizmo.get_node_3d() as ArchPolygon
	if not poly or poly.outer_points.size() < 2:
		return
	var lines := PackedVector3Array()
	var handles := PackedVector3Array()
	var ids := PackedInt32Array()
	for i in poly.outer_points.size():
		var a := poly.outer_points[i]
		var b := poly.outer_points[(i + 1) % poly.outer_points.size()]
		lines.append(Vector3(a.x, 0.04, a.y))
		lines.append(Vector3(b.x, 0.04, b.y))
		handles.append(Vector3(a.x, 0.04, a.y))
		ids.append(i)
	gizmo.add_lines(lines, get_material("orange_line", gizmo), false)
	gizmo.add_handles(handles, get_material("handles", gizmo), ids)

	if poly.get_instance_id() == _selected_node_id and _selected_pt >= 0 and _selected_pt < poly.outer_points.size():
		var p := poly.outer_points[_selected_pt]
		_pivot_origin = Vector3(p.x, 0.04, p.y)
		var inv_pts := PackedVector3Array()
		var inv_ids := PackedInt32Array()
		ArchGizmoUtil.add_arrow(gizmo, self, _pivot_origin, Vector3.RIGHT, ARROW_LEN, "pivot_x", HANDLE_PIVOT_X, HANDLE_PIVOT_X_MID, inv_pts, inv_ids)
		ArchGizmoUtil.add_arrow(gizmo, self, _pivot_origin, Vector3.BACK, ARROW_LEN, "pivot_z", HANDLE_PIVOT_Z, HANDLE_PIVOT_Z_MID, inv_pts, inv_ids)
		gizmo.add_handles(PackedVector3Array([_pivot_origin]), get_material("handles_active", gizmo), PackedInt32Array([_selected_pt]))
		gizmo.add_handles(inv_pts, get_material("handles_invisible", gizmo), inv_ids)


func _get_handle_name(_gizmo: EditorNode3DGizmo, handle_id: int, _secondary: bool) -> String:
	if handle_id == HANDLE_PIVOT_X or handle_id == HANDLE_PIVOT_X_MID:
		return "Move Corner Along X"
	if handle_id == HANDLE_PIVOT_Z or handle_id == HANDLE_PIVOT_Z_MID:
		return "Move Corner Along Z"
	return "Polygon Corner %d" % handle_id


func _get_handle_value(gizmo: EditorNode3DGizmo, handle_id: int, _secondary: bool) -> Variant:
	var poly := gizmo.get_node_3d() as ArchPolygon
	if not _is_pivot_handle(handle_id):
		if _selected_node_id != poly.get_instance_id() or _selected_pt != handle_id:
			_selected_node_id = poly.get_instance_id()
			_selected_pt = handle_id
			poly.call_deferred("update_gizmos")
	return poly.outer_points.duplicate()


func _set_handle(gizmo: EditorNode3DGizmo, handle_id: int, _secondary: bool, camera: Camera3D, screen_pos: Vector2) -> void:
	var poly := gizmo.get_node_3d() as ArchPolygon
	if not _is_dragging:
		_is_dragging = true
		_drag_start_outer = poly.outer_points.duplicate()
		if not _is_pivot_handle(handle_id):
			_selected_node_id = poly.get_instance_id()
			_selected_pt = handle_id
		if _selected_pt >= 0 and _selected_pt < _drag_start_outer.size():
			var p := _drag_start_outer[_selected_pt]
			_pivot_origin = Vector3(p.x, 0.04, p.y)

	var ray_from := poly.to_local(camera.project_ray_origin(screen_pos))
	var ray_dir := (poly.to_local(camera.project_ray_origin(screen_pos) + camera.project_ray_normal(screen_pos)) - ray_from).normalized()

	if _is_pivot_handle(handle_id):
		if _selected_pt < 0 or _selected_pt >= _drag_start_outer.size():
			return
		var axis := Vector3.RIGHT if (handle_id == HANDLE_PIVOT_X or handle_id == HANDLE_PIVOT_X_MID) else Vector3.BACK
		var is_mid := (handle_id == HANDLE_PIVOT_X_MID or handle_id == HANDLE_PIVOT_Z_MID)
		var grab_off := ARROW_LEN * (ArchGizmoUtil.MID_FRAC if is_mid else ArchGizmoUtil.TIP_FRAC)
		var closest := Geometry3D.get_closest_points_between_segments(
				_pivot_origin - axis * 100.0, _pivot_origin + axis * 100.0,
				ray_from, ray_from + ray_dir * 500.0)
		var delta := (closest[0] - _pivot_origin).dot(axis) - grab_off
		if Input.is_key_pressed(KEY_SHIFT):
			delta = snappedf(delta, 0.25)
		var pts := _drag_start_outer.duplicate()
		pts[_selected_pt] = pts[_selected_pt] + Vector2(axis.x, axis.z) * delta
		poly.outer_points = pts
		return

	var plane := Plane(Vector3.UP, 0.0)
	var hit: Variant = plane.intersects_ray(ray_from, ray_dir)
	if hit == null:
		return
	var pt := Vector2((hit as Vector3).x, (hit as Vector3).z)
	if Input.is_key_pressed(KEY_CTRL):
		pt = pt.snapped(Vector2(0.5, 0.5))
	elif Input.is_key_pressed(KEY_SHIFT):
		pt = pt.snapped(Vector2(0.25, 0.25))
	var pts := _drag_start_outer.duplicate()
	if handle_id < pts.size():
		pts[handle_id] = pt
		poly.outer_points = pts


func _commit_handle(gizmo: EditorNode3DGizmo, _handle_id: int, _secondary: bool, restore: Variant, cancel: bool) -> void:
	var poly := gizmo.get_node_3d() as ArchPolygon
	var old_pts: PackedVector2Array = restore if restore is PackedVector2Array else _drag_start_outer
	_is_dragging = false
	if cancel:
		poly.outer_points = old_pts.duplicate()
		poly.rebuild()
		return
	var new_pts := poly.outer_points.duplicate()
	if new_pts == old_pts:
		poly.update_gizmos()
		return
	if _undo_redo:
		_undo_redo.create_action("Move Polygon Corner", UndoRedo.MERGE_DISABLE, poly)
		_undo_redo.add_do_property(poly, "outer_points", new_pts)
		_undo_redo.add_do_method(poly, "rebuild")
		_undo_redo.add_undo_property(poly, "outer_points", old_pts.duplicate())
		_undo_redo.add_undo_method(poly, "rebuild")
		_undo_redo.commit_action()
