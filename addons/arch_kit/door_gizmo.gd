@tool
extends EditorNode3DGizmoPlugin

const ARROW_LEN := 0.65

var _undo_redo: EditorUndoRedoManager


func _init(ur: EditorUndoRedoManager = null) -> void:
	_undo_redo = ur
	ArchGizmoUtil.register_materials(self)


func _get_gizmo_name() -> String:
	return "ArchDoor"


func _has_gizmo(node: Node3D) -> bool:
	return node is ArchDoor


func _redraw(gizmo: EditorNode3DGizmo) -> void:
	gizmo.clear()
	var node := gizmo.get_node_3d()
	if not node:
		return

	var sz: Vector3 = node.get("size")
	var hx := sz.x * 0.5
	var hy := sz.y * 0.5
	var hz := sz.z * 0.5
	var enabled: bool = node.get("enabled")
	var mat := get_material("orange_line" if enabled else "disabled_line", gizmo)

	var c := [
		Vector3(-hx, -hy, -hz), Vector3(hx, -hy, -hz),
		Vector3(hx, hy, -hz), Vector3(-hx, hy, -hz),
		Vector3(-hx, -hy, hz), Vector3(hx, -hy, hz),
		Vector3(hx, hy, hz), Vector3(-hx, hy, hz),
	]
	var edges := [
		0, 1, 1, 2, 2, 3, 3, 0,
		4, 5, 5, 6, 6, 7, 7, 4,
		0, 4, 1, 5, 2, 6, 3, 7,
	]
	var lines := PackedVector3Array()
	for idx in edges:
		lines.append(c[idx])
	gizmo.add_lines(lines, mat, false)

	# Door swing arc preview on floor so hinge side & direction are immediately visible
	var hinge_side: int = int(node.get("hinge_side"))
	var swing_inward: bool = bool(node.get("swing_inward"))
	var open_ang: float = deg_to_rad(float(node.get("open_angle")))
	var dir_s := 1.0 if hinge_side == 0 else -1.0
	var sw_s := dir_s * (1.0 if swing_inward else -1.0)
	var piv := Vector3(-dir_s * hx, -hy + 0.02, 0.0)
	var arc_lines := PackedVector3Array()
	var segs := 12
	for s in segs:
		var a0 := sw_s * open_ang * (float(s) / float(segs))
		var a1 := sw_s * open_ang * (float(s + 1) / float(segs))
		var p0 := piv + Vector3(dir_s * sz.x * cos(a0), 0.0, -dir_s * sz.x * sin(a0))
		var p1 := piv + Vector3(dir_s * sz.x * cos(a1), 0.0, -dir_s * sz.x * sin(a1))
		arc_lines.append(p0)
		arc_lines.append(p1)
	gizmo.add_lines(arc_lines, get_material("yellow_line", gizmo), false)

	var tri_mesh := TriangleMesh.new()
	var faces := PackedVector3Array([
		c[0], c[1], c[2], c[0], c[2], c[3],
		c[4], c[6], c[5], c[4], c[7], c[6],
		c[0], c[3], c[7], c[0], c[7], c[4],
		c[1], c[5], c[6], c[1], c[6], c[2],
		c[3], c[2], c[6], c[3], c[6], c[7],
		c[0], c[4], c[5], c[0], c[5], c[1],
	])
	tri_mesh.create_from_faces(faces)
	gizmo.add_collision_triangles(tri_mesh)

	var sq_pts := PackedVector3Array([
		Vector3(hx, 0.0, 0.0),
		Vector3(0.0, hy, 0.0),
		Vector3(0.0, 0.0, hz),
	])
	gizmo.add_handles(sq_pts, get_material("handles", gizmo), PackedInt32Array([0, 1, 2]))

	var inv_pts := PackedVector3Array()
	var inv_ids := PackedInt32Array()
	ArchGizmoUtil.add_arrow(gizmo, self, Vector3(hx, 0.0, 0.0), Vector3.RIGHT, ARROW_LEN, "pivot_x", 10, 20, inv_pts, inv_ids)
	ArchGizmoUtil.add_arrow(gizmo, self, Vector3(0.0, hy, 0.0), Vector3.UP, ARROW_LEN, "pivot_y", 11, 21, inv_pts, inv_ids)
	ArchGizmoUtil.add_arrow(gizmo, self, Vector3(0.0, 0.0, hz), Vector3.BACK, ARROW_LEN, "pivot_z", 12, 22, inv_pts, inv_ids)
	gizmo.add_handles(inv_pts, get_material("handles_invisible", gizmo), inv_ids)


func _axis_idx(handle_id: int) -> int:
	return handle_id % 10


func _grab_offset(handle_id: int) -> float:
	if handle_id >= 20:
		return ARROW_LEN * ArchGizmoUtil.MID_FRAC
	if handle_id >= 10:
		return ARROW_LEN * ArchGizmoUtil.TIP_FRAC
	return 0.0


func _get_handle_name(_gizmo: EditorNode3DGizmo, handle_id: int, _secondary: bool) -> String:
	match _axis_idx(handle_id):
		0: return "Door Width"
		1: return "Door Height"
		2: return "Door Depth"
	return "Door Size"


func _get_handle_value(gizmo: EditorNode3DGizmo, _handle_id: int, _secondary: bool) -> Variant:
	return gizmo.get_node_3d().get("size")


func _set_handle(gizmo: EditorNode3DGizmo, handle_id: int, _secondary: bool, camera: Camera3D, screen_pos: Vector2) -> void:
	var node := gizmo.get_node_3d()
	var ray_from := node.to_local(camera.project_ray_origin(screen_pos))
	var ray_dir := (node.to_local(camera.project_ray_origin(screen_pos) + camera.project_ray_normal(screen_pos)) - ray_from).normalized()

	var ax := _axis_idx(handle_id)
	var axis := Vector3.RIGHT if ax == 0 else (Vector3.UP if ax == 1 else Vector3.BACK)
	var closest := Geometry3D.get_closest_points_between_segments(Vector3.ZERO, axis * 50.0, ray_from, ray_from + ray_dir * 500.0)
	var dist := maxf(0.4, (closest[0].dot(axis) - _grab_offset(handle_id)) * 2.0)
	if Input.is_key_pressed(KEY_SHIFT):
		dist = snappedf(dist, 0.1)

	var sz: Vector3 = node.get("size")
	if ax == 0:
		sz.x = dist
	elif ax == 1:
		var old_h := sz.y
		sz.y = maxf(1.2, dist)
		# Keep bottom of door planted on the floor when resizing height!
		node.position.y += (sz.y - old_h) * 0.5
	elif ax == 2:
		sz.z = maxf(0.2, dist)
	node.set("size", sz)


func _commit_handle(gizmo: EditorNode3DGizmo, _handle_id: int, _secondary: bool, restore: Variant, cancel: bool) -> void:
	var node := gizmo.get_node_3d()
	var old_sz: Vector3 = restore if restore is Vector3 else node.get("size")
	if cancel:
		node.set("size", old_sz)
		return
	if _undo_redo:
		var new_size: Vector3 = node.get("size")
		if new_size == old_sz:
			return
		_undo_redo.create_action("Resize ArchDoor", UndoRedo.MERGE_DISABLE, node)
		_undo_redo.add_do_property(node, "size", new_size)
		_undo_redo.add_undo_property(node, "size", old_sz)
		_undo_redo.commit_action()
