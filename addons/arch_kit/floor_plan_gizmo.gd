@tool
extends EditorNode3DGizmoPlugin

const HANDLE_OUTER_BASE := 0
const HANDLE_HEIGHT_PIN := 9000
const HANDLE_PIVOT_A := 9500
const HANDLE_PIVOT_B := 9501
const HANDLE_PIVOT_Y := 9502
const HANDLE_PIVOT_A_MID := 9503
const HANDLE_PIVOT_B_MID := 9504
const HANDLE_PIVOT_Y_MID := 9505
const HANDLE_MIDPOINT_BASE := 10000
const HANDLE_INTERIOR_BASE := 20000
const HANDLE_INTERIOR_STRIDE := 1000

const PIVOT_ARROW_LEN := 0.95
const PIVOT_TIP_FRAC := 0.88
const PIVOT_MID_FRAC := 0.52

var _undo_redo: EditorUndoRedoManager
var _arrow_mesh: ArrayMesh
var _is_dragging: bool = false
var _drag_start_outer: PackedVector2Array
var _drag_start_interior: Array
var _drag_start_point_heights: PackedFloat32Array
var _drag_start_height: float = 3.0
var _midpoint_insert_mode: bool = false

var _selected_node_id: int = 0
var _selected_handle: int = -1
var _pivot_origin: Vector3 = Vector3.ZERO
var _pivot_axis_a: Vector3 = Vector3.RIGHT
var _pivot_axis_b: Vector3 = Vector3.BACK
var _pivot_has_y: bool = true


func _init(ur: EditorUndoRedoManager = null) -> void:
	_undo_redo = ur
	_arrow_mesh = _build_arrow_mesh()
	create_material("outer_line", Color(1.0, 0.52, 0.14, 0.95), false, true)
	create_material("interior_line", Color(0.22, 0.88, 1.0, 0.95), false, true)
	create_material("height_line", Color(0.35, 0.85, 0.42, 0.85), false, true)
	create_material("active_edge", Color(1.0, 0.90, 0.18, 1.0), false, true)
	create_material("pivot_yellow", Color(1.0, 0.88, 0.16, 1.0), false, true)
	create_material("pivot_x", Color(0.95, 0.28, 0.26, 1.0), false, true)
	create_material("pivot_y", Color(0.32, 0.86, 0.36, 1.0), false, true)
	create_material("pivot_z", Color(0.26, 0.58, 0.98, 1.0), false, true)
	create_handle_material("handles", false, _make_square_handle_tex(Color(1.0, 0.52, 0.14, 1.0), Color(0.12, 0.06, 0.02, 0.95)))
	create_handle_material("handles_active", false, _make_square_handle_tex(Color(1.0, 0.90, 0.18, 1.0), Color(0.15, 0.12, 0.02, 0.95)))
	create_handle_material("handles_invisible", false, _make_invisible_handle_tex())


func _make_invisible_handle_tex() -> Texture2D:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	return ImageTexture.create_from_image(img)


func _make_square_handle_tex(fill: Color, border: Color, sz: int = 12) -> Texture2D:
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(border)
	for y in range(2, sz - 2):
		for x in range(2, sz - 2):
			img.set_pixel(x, y, fill)
	return ImageTexture.create_from_image(img)


func _build_arrow_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 10
	var shaft_r := 0.017
	var shaft_len := 0.78
	var cone_r := 0.056
	var cone_tip := 1.0
	for i in sides:
		var a0 := TAU * float(i) / float(sides)
		var a1 := TAU * float(i + 1) / float(sides)
		var c0 := cos(a0)
		var s0 := sin(a0)
		var c1 := cos(a1)
		var s1 := sin(a1)
		# Shaft quad along +Z
		var p00 := Vector3(c0 * shaft_r, s0 * shaft_r, 0.0)
		var p01 := Vector3(c1 * shaft_r, s1 * shaft_r, 0.0)
		var p10 := Vector3(c0 * shaft_r, s0 * shaft_r, shaft_len)
		var p11 := Vector3(c1 * shaft_r, s1 * shaft_r, shaft_len)
		st.add_vertex(p00); st.add_vertex(p10); st.add_vertex(p11)
		st.add_vertex(p00); st.add_vertex(p11); st.add_vertex(p01)
		# Cone side + base
		var b0 := Vector3(c0 * cone_r, s0 * cone_r, shaft_len)
		var b1 := Vector3(c1 * cone_r, s1 * cone_r, shaft_len)
		var tip := Vector3(0.0, 0.0, cone_tip)
		var base_c := Vector3(0.0, 0.0, shaft_len)
		st.add_vertex(b0); st.add_vertex(tip); st.add_vertex(b1)
		st.add_vertex(base_c); st.add_vertex(b0); st.add_vertex(b1)
	return st.commit()


func _arrow_xform(origin: Vector3, dir: Vector3, length: float) -> Transform3D:
	var z_axis := dir.normalized()
	var up := Vector3.UP if absf(z_axis.y) < 0.99 else Vector3.RIGHT
	var x_axis := up.cross(z_axis).normalized()
	var y_axis := z_axis.cross(x_axis).normalized()
	return Transform3D(Basis(x_axis, y_axis, z_axis * length), origin)


func _is_pivot_handle(handle_id: int) -> bool:
	return handle_id >= HANDLE_PIVOT_A and handle_id <= HANDLE_PIVOT_Y_MID


func _is_pivot_y_handle(handle_id: int) -> bool:
	return handle_id == HANDLE_PIVOT_Y or handle_id == HANDLE_PIVOT_Y_MID


func _get_gizmo_name() -> String:
	return "ArchFloorPlan"


func _has_gizmo(node: Node3D) -> bool:
	return node is ArchFloorPlan


func _redraw(gizmo: EditorNode3DGizmo) -> void:
	gizmo.clear()
	var fp := gizmo.get_node_3d() as ArchFloorPlan
	if not fp:
		return

	var outer := fp.outer_points
	var interior := fp.interior_walls
	var wall_h := fp.get_effective_wall_height()
	var y_line := wall_h + 0.04

	var handles := PackedVector3Array()
	var handle_ids := PackedInt32Array()

	var is_active_node := (fp.get_instance_id() == _selected_node_id)
	var active_edge := -1
	if is_active_node and _selected_handle >= HANDLE_MIDPOINT_BASE and _selected_handle < HANDLE_INTERIOR_BASE:
		active_edge = _selected_handle - HANDLE_MIDPOINT_BASE

	var center := Vector2.ZERO
	if outer.size() >= 2:
		var lines := PackedVector3Array()
		var ccw := ArchMeshBuilder.polygon_signed_area(outer) > 0.0
		var edge_ticks := PackedVector3Array()
		var active_edge_lines := PackedVector3Array()

		for i in outer.size():
			var a := outer[i]
			var b := outer[(i + 1) % outer.size()]
			var ha := fp.get_point_height(i)
			var hb := fp.get_point_height((i + 1) % outer.size())
			var ya := ha + 0.04
			var yb := hb + 0.04
			var ym := (ya + yb) * 0.5
			center += a
			lines.append(Vector3(a.x, ya, a.y))
			lines.append(Vector3(b.x, yb, b.y))

			handles.append(Vector3(a.x, ya, a.y))
			handle_ids.append(HANDLE_OUTER_BASE + i)

			var mid := (a + b) * 0.5
			handles.append(Vector3(mid.x, ym, mid.y))
			handle_ids.append(HANDLE_MIDPOINT_BASE + i)

			var seg_d := (b - a).normalized()
			var out_n := Vector2(seg_d.y, -seg_d.x) if ccw else Vector2(-seg_d.y, seg_d.x)
			var mid3 := Vector3(mid.x, ym, mid.y)
			var n3 := Vector3(out_n.x, 0.0, out_n.y)

			if i == active_edge:
				active_edge_lines.append(Vector3(a.x, ya + 0.015, a.y))
				active_edge_lines.append(Vector3(b.x, yb + 0.015, b.y))
			else:
				edge_ticks.append(mid3)
				edge_ticks.append(mid3 + n3 * 0.25)

		center /= float(outer.size())
		gizmo.add_lines(lines, get_material("outer_line", gizmo), false)
		if not active_edge_lines.is_empty():
			gizmo.add_lines(active_edge_lines, get_material("active_edge", gizmo), false)
		if not edge_ticks.is_empty():
			gizmo.add_lines(edge_ticks, get_material("pivot_z", gizmo), false)

		var pin_base := Vector3(center.x, 0.0, center.y)
		var pin_top := Vector3(center.x, wall_h + 0.45, center.y)
		gizmo.add_lines(PackedVector3Array([pin_base, pin_top]), get_material("height_line", gizmo), false)
		handles.append(pin_top)
		handle_ids.append(HANDLE_HEIGHT_PIN)

	var int_lines := PackedVector3Array()
	for w in interior.size():
		var poly: PackedVector2Array = interior[w]
		for i in poly.size():
			var p := poly[i]
			handles.append(Vector3(p.x, y_line, p.y))
			handle_ids.append(HANDLE_INTERIOR_BASE + w * HANDLE_INTERIOR_STRIDE + i)
			if i + 1 < poly.size():
				var q := poly[i + 1]
				int_lines.append(Vector3(p.x, y_line, p.y))
				int_lines.append(Vector3(q.x, y_line, q.y))

	if int_lines.size() >= 2:
		gizmo.add_lines(int_lines, get_material("interior_line", gizmo), false)

	# Draw 3D Axis Arrow Pivot on whichever corner, edge, or interior point was clicked
	var tip_handles := PackedVector3Array()
	var tip_ids := PackedInt32Array()
	var active_handles := PackedVector3Array()
	var active_ids := PackedInt32Array()

	if is_active_node and _compute_pivot_frame(fp):
		var is_edge_sel := (_selected_handle >= HANDLE_MIDPOINT_BASE and _selected_handle < HANDLE_INTERIOR_BASE)
		var mat_a := get_material("pivot_yellow" if is_edge_sel else "pivot_x", gizmo)
		var mat_b := get_material("pivot_yellow" if is_edge_sel else "pivot_z", gizmo)
		gizmo.add_mesh(_arrow_mesh, mat_a, _arrow_xform(_pivot_origin, _pivot_axis_a, PIVOT_ARROW_LEN))
		gizmo.add_mesh(_arrow_mesh, mat_b, _arrow_xform(_pivot_origin, _pivot_axis_b, PIVOT_ARROW_LEN))
		# Invisible drag targets directly along the arrow shaft + cone head (no white boxes!)
		tip_handles.append(_pivot_origin + _pivot_axis_a * (PIVOT_ARROW_LEN * PIVOT_TIP_FRAC))
		tip_ids.append(HANDLE_PIVOT_A)
		tip_handles.append(_pivot_origin + _pivot_axis_a * (PIVOT_ARROW_LEN * PIVOT_MID_FRAC))
		tip_ids.append(HANDLE_PIVOT_A_MID)
		tip_handles.append(_pivot_origin + _pivot_axis_b * (PIVOT_ARROW_LEN * PIVOT_TIP_FRAC))
		tip_ids.append(HANDLE_PIVOT_B)
		tip_handles.append(_pivot_origin + _pivot_axis_b * (PIVOT_ARROW_LEN * PIVOT_MID_FRAC))
		tip_ids.append(HANDLE_PIVOT_B_MID)
		if _pivot_has_y:
			var mat_y := get_material("pivot_y", gizmo)
			gizmo.add_mesh(_arrow_mesh, mat_y, _arrow_xform(_pivot_origin, Vector3.UP, PIVOT_ARROW_LEN))
			tip_handles.append(_pivot_origin + Vector3.UP * (PIVOT_ARROW_LEN * PIVOT_TIP_FRAC))
			tip_ids.append(HANDLE_PIVOT_Y)
			tip_handles.append(_pivot_origin + Vector3.UP * (PIVOT_ARROW_LEN * PIVOT_MID_FRAC))
			tip_ids.append(HANDLE_PIVOT_Y_MID)
		active_handles.append(_pivot_origin)
		active_ids.append(_selected_handle)

	if handles.size() > 0:
		gizmo.add_handles(handles, get_material("handles", gizmo), handle_ids)
	if active_handles.size() > 0:
		gizmo.add_handles(active_handles, get_material("handles_active", gizmo), active_ids)
	if tip_handles.size() > 0:
		gizmo.add_handles(tip_handles, get_material("handles_invisible", gizmo), tip_ids)


func _compute_pivot_frame(fp: ArchFloorPlan) -> bool:
	var outer := fp.outer_points
	if _selected_handle < 0 or _selected_handle == HANDLE_HEIGHT_PIN or _is_pivot_handle(_selected_handle):
		return false
	if _selected_handle >= HANDLE_INTERIOR_BASE:
		var rel := _selected_handle - HANDLE_INTERIOR_BASE
		var w := rel / HANDLE_INTERIOR_STRIDE
		var idx := rel % HANDLE_INTERIOR_STRIDE
		if w >= fp.interior_walls.size() or idx >= fp.interior_walls[w].size():
			return false
		var p := fp.interior_walls[w][idx]
		_pivot_origin = Vector3(p.x, fp.get_effective_wall_height() + 0.04, p.y)
		_pivot_axis_a = Vector3.RIGHT
		_pivot_axis_b = Vector3.BACK
		_pivot_has_y = false
		return true
	if _selected_handle >= HANDLE_MIDPOINT_BASE:
		var edge := _selected_handle - HANDLE_MIDPOINT_BASE
		if outer.size() < 2 or edge >= outer.size():
			return false
		var a := outer[edge]
		var b := outer[(edge + 1) % outer.size()]
		var ym := (fp.get_point_height(edge) + fp.get_point_height((edge + 1) % outer.size())) * 0.5 + 0.04
		var mid := (a + b) * 0.5
		var ccw := ArchMeshBuilder.polygon_signed_area(outer) > 0.0
		var seg_d := (b - a).normalized()
		var out_n := Vector2(seg_d.y, -seg_d.x) if ccw else Vector2(-seg_d.y, seg_d.x)
		_pivot_origin = Vector3(mid.x, ym, mid.y)
		_pivot_axis_a = Vector3(seg_d.x, 0.0, seg_d.y)
		_pivot_axis_b = Vector3(out_n.x, 0.0, out_n.y)
		_pivot_has_y = true
		return true
	if _selected_handle < outer.size():
		var p := outer[_selected_handle]
		_pivot_origin = Vector3(p.x, fp.get_point_height(_selected_handle) + 0.04, p.y)
		_pivot_axis_a = Vector3.RIGHT
		_pivot_axis_b = Vector3.BACK
		_pivot_has_y = true
		return true
	return false


func _get_handle_name(_gizmo: EditorNode3DGizmo, handle_id: int, _secondary: bool) -> String:
	if handle_id == HANDLE_HEIGHT_PIN:
		return "Push/Pull Wall Height"
	if handle_id == HANDLE_PIVOT_A or handle_id == HANDLE_PIVOT_A_MID:
		return "Slide Along Edge" if (_selected_handle >= HANDLE_MIDPOINT_BASE and _selected_handle < HANDLE_INTERIOR_BASE) else "Move Along X"
	if handle_id == HANDLE_PIVOT_B or handle_id == HANDLE_PIVOT_B_MID:
		return "Push/Pull Wall Outward" if (_selected_handle >= HANDLE_MIDPOINT_BASE and _selected_handle < HANDLE_INTERIOR_BASE) else "Move Along Z"
	if _is_pivot_y_handle(handle_id):
		return "Adjust Wall Height" if (_selected_handle >= HANDLE_MIDPOINT_BASE and _selected_handle < HANDLE_INTERIOR_BASE) else "Adjust Corner Height"
	if handle_id >= HANDLE_INTERIOR_BASE:
		var rel := handle_id - HANDLE_INTERIOR_BASE
		return "Interior Wall %d Point %d" % [rel / HANDLE_INTERIOR_STRIDE, rel % HANDLE_INTERIOR_STRIDE]
	if handle_id >= HANDLE_MIDPOINT_BASE:
		return "Offset Edge %d (Hold Ctrl to Split)" % (handle_id - HANDLE_MIDPOINT_BASE)
	return "Corner %d (Press X to Delete)" % handle_id


func _get_handle_value(gizmo: EditorNode3DGizmo, handle_id: int, _secondary: bool) -> Variant:
	var fp := gizmo.get_node_3d() as ArchFloorPlan
	# Immediately activate 3D Axis Pivot on the clicked corner/edge/interior point
	if not _is_pivot_handle(handle_id) and handle_id != HANDLE_HEIGHT_PIN:
		if _selected_node_id != fp.get_instance_id() or _selected_handle != handle_id:
			_selected_node_id = fp.get_instance_id()
			_selected_handle = handle_id
			fp.call_deferred("update_gizmos")
	# Return an immutable snapshot; Godot passes this exact `restore` dict into _commit_handle!
	return {
		"outer": fp.outer_points.duplicate(),
		"interior": fp.interior_walls.duplicate(true),
		"point_heights": fp.point_heights.duplicate(),
		"height": fp.get_effective_wall_height(),
	}


func _set_handle(gizmo: EditorNode3DGizmo, handle_id: int, _secondary: bool, camera: Camera3D, screen_pos: Vector2) -> void:
	var fp := gizmo.get_node_3d() as ArchFloorPlan
	if not _is_dragging:
		_is_dragging = true
		_drag_start_outer = fp.outer_points.duplicate()
		_drag_start_interior = fp.interior_walls.duplicate(true)
		_drag_start_point_heights = fp.point_heights.duplicate()
		_drag_start_height = fp.get_effective_wall_height()
		_midpoint_insert_mode = Input.is_key_pressed(KEY_CTRL)
		if not _is_pivot_handle(handle_id) and handle_id != HANDLE_HEIGHT_PIN:
			_selected_node_id = fp.get_instance_id()
			_selected_handle = handle_id
		_compute_pivot_frame(fp)

	var ray_from := fp.to_local(camera.project_ray_origin(screen_pos))
	var ray_dir := (fp.to_local(camera.project_ray_origin(screen_pos) + camera.project_ray_normal(screen_pos)) - ray_from).normalized()

	if _is_pivot_handle(handle_id):
		_drag_pivot_axis(fp, handle_id, ray_from, ray_dir)
		return

	if handle_id == HANDLE_HEIGHT_PIN:
		var center := Vector2.ZERO
		for p in _drag_start_outer:
			center += p
		if not _drag_start_outer.is_empty():
			center /= float(_drag_start_outer.size())
		var axis_o := Vector3(center.x, 0.0, center.y)
		var closest := Geometry3D.get_closest_points_between_segments(axis_o, axis_o + Vector3.UP * 30.0, ray_from, ray_from + ray_dir * 500.0)
		var new_h := maxf(0.4, closest[0].y - 0.45)
		if Input.is_key_pressed(KEY_SHIFT):
			new_h = snappedf(new_h, 0.25)
		if fp.style != null:
			fp.style.wall_height = new_h
		else:
			fp.wall_height = new_h
		return

	var wall_h := fp.get_effective_wall_height()
	var plane := Plane(Vector3.UP, wall_h)
	var hit: Variant = plane.intersects_ray(ray_from, ray_dir)
	if hit == null:
		return

	var pt := Vector2((hit as Vector3).x, (hit as Vector3).z)
	if Input.is_key_pressed(KEY_SHIFT):
		pt = pt.snapped(Vector2(0.25, 0.25))

	if handle_id >= HANDLE_INTERIOR_BASE:
		var rel := handle_id - HANDLE_INTERIOR_BASE
		var w := rel / HANDLE_INTERIOR_STRIDE
		var idx := rel % HANDLE_INTERIOR_STRIDE
		var walls: Array[PackedVector2Array] = _drag_start_interior.duplicate(true)
		if w < walls.size():
			var poly: PackedVector2Array = walls[w]
			if idx < poly.size():
				poly[idx] = pt
				walls[w] = poly
				fp.interior_walls = walls
	elif handle_id >= HANDLE_MIDPOINT_BASE:
		var edge := handle_id - HANDLE_MIDPOINT_BASE
		var n := _drag_start_outer.size()
		if n < 2:
			return
		var i0 := edge % n
		var i1 := (edge + 1) % n
		var updated := _drag_start_outer.duplicate()
		if _midpoint_insert_mode:
			updated.insert(i0 + 1, pt)
		else:
			var a := _drag_start_outer[i0]
			var b := _drag_start_outer[i1]
			var edge_dir := (b - a).normalized()
			var edge_norm := Vector2(-edge_dir.y, edge_dir.x)
			var mid := (a + b) * 0.5
			var push_dist := (pt - mid).dot(edge_norm)
			if Input.is_key_pressed(KEY_SHIFT):
				push_dist = snappedf(push_dist, 0.25)
			updated[i0] = a + edge_norm * push_dist
			updated[i1] = b + edge_norm * push_dist
		fp.outer_points = updated
	else:
		var outer := _drag_start_outer.duplicate()
		if handle_id < outer.size():
			outer[handle_id] = pt
			fp.outer_points = outer


func _drag_pivot_axis(fp: ArchFloorPlan, pivot_handle: int, ray_from: Vector3, ray_dir: Vector3) -> void:
	var axis := Vector3.UP
	if pivot_handle == HANDLE_PIVOT_A or pivot_handle == HANDLE_PIVOT_A_MID:
		axis = _pivot_axis_a
	elif pivot_handle == HANDLE_PIVOT_B or pivot_handle == HANDLE_PIVOT_B_MID:
		axis = _pivot_axis_b

	var is_mid := (pivot_handle == HANDLE_PIVOT_A_MID or pivot_handle == HANDLE_PIVOT_B_MID or pivot_handle == HANDLE_PIVOT_Y_MID)
	var grab_offset := PIVOT_ARROW_LEN * (PIVOT_MID_FRAC if is_mid else PIVOT_TIP_FRAC)

	var seg_a := _pivot_origin - axis * 100.0
	var seg_b := _pivot_origin + axis * 100.0
	var closest := Geometry3D.get_closest_points_between_segments(seg_a, seg_b, ray_from, ray_from + ray_dir * 500.0)
	var delta := (closest[0] - _pivot_origin).dot(axis) - grab_offset
	if Input.is_key_pressed(KEY_SHIFT):
		delta = snappedf(delta, 0.25)

	if _is_pivot_y_handle(pivot_handle):
		if _selected_handle >= HANDLE_MIDPOINT_BASE and _selected_handle < HANDLE_INTERIOR_BASE:
			var new_h := maxf(0.4, _drag_start_height + delta)
			if fp.style != null:
				fp.style.wall_height = new_h
			else:
				fp.wall_height = new_h
		elif _selected_handle >= 0 and _selected_handle < _drag_start_outer.size():
			var ph := _drag_start_point_heights.duplicate()
			if ph.size() < _drag_start_outer.size():
				ph.resize(_drag_start_outer.size())
				for k in ph.size():
					if ph[k] <= 0.0:
						ph[k] = _drag_start_height
			var base_h := ph[_selected_handle] if ph[_selected_handle] > 0.0 else _drag_start_height
			ph[_selected_handle] = maxf(0.4, base_h + delta)
			fp.point_heights = ph
		return

	var offset2 := Vector2(axis.x, axis.z) * delta
	if _selected_handle >= HANDLE_INTERIOR_BASE:
		var rel := _selected_handle - HANDLE_INTERIOR_BASE
		var w := rel / HANDLE_INTERIOR_STRIDE
		var idx := rel % HANDLE_INTERIOR_STRIDE
		var walls: Array[PackedVector2Array] = _drag_start_interior.duplicate(true)
		if w < walls.size() and idx < walls[w].size():
			var poly: PackedVector2Array = walls[w]
			poly[idx] = poly[idx] + offset2
			walls[w] = poly
			fp.interior_walls = walls
	elif _selected_handle >= HANDLE_MIDPOINT_BASE:
		var edge := _selected_handle - HANDLE_MIDPOINT_BASE
		var n := _drag_start_outer.size()
		if n >= 2:
			var i0 := edge % n
			var i1 := (edge + 1) % n
			var updated := _drag_start_outer.duplicate()
			updated[i0] = updated[i0] + offset2
			updated[i1] = updated[i1] + offset2
			fp.outer_points = updated
	elif _selected_handle >= 0 and _selected_handle < _drag_start_outer.size():
		var updated := _drag_start_outer.duplicate()
		updated[_selected_handle] = updated[_selected_handle] + offset2
		fp.outer_points = updated


func _commit_handle(gizmo: EditorNode3DGizmo, handle_id: int, _secondary: bool, restore: Variant, cancel: bool) -> void:
	var fp := gizmo.get_node_3d() as ArchFloorPlan
	var orig_outer: PackedVector2Array = restore["outer"] if (restore is Dictionary and restore.has("outer")) else _drag_start_outer
	var orig_interior: Array = restore["interior"] if (restore is Dictionary and restore.has("interior")) else _drag_start_interior
	var orig_ph: PackedFloat32Array = restore["point_heights"] if (restore is Dictionary and restore.has("point_heights")) else _drag_start_point_heights
	var orig_height: float = restore["height"] if (restore is Dictionary and restore.has("height")) else _drag_start_height
	_is_dragging = false

	if cancel:
		fp.outer_points = orig_outer.duplicate()
		fp.point_heights = orig_ph.duplicate()
		var typed_int: Array[PackedVector2Array] = []
		for w in orig_interior:
			typed_int.append((w as PackedVector2Array).duplicate())
		fp.interior_walls = typed_int
		if fp.style != null:
			fp.style.wall_height = orig_height
		else:
			fp.wall_height = orig_height
		fp.rebuild()
		return

	if not _undo_redo:
		return

	# Check if nothing actually changed (e.g., user just clicked a handle to show its 3D pivot)
	var changed_height := not is_equal_approx(fp.get_effective_wall_height(), orig_height)
	var changed_ph := (fp.point_heights != orig_ph)
	var changed_outer := (fp.outer_points != orig_outer)
	var changed_int := (fp.interior_walls.size() != orig_interior.size())
	if not changed_int:
		for k in fp.interior_walls.size():
			if fp.interior_walls[k] != orig_interior[k]:
				changed_int = true
				break
	if not changed_height and not changed_ph and not changed_outer and not changed_int:
		fp.update_gizmos()
		return

	if handle_id == HANDLE_HEIGHT_PIN or (_is_pivot_y_handle(handle_id) and changed_height):
		var target_obj: Object = fp.style if fp.style != null else fp
		var new_h := fp.get_effective_wall_height()
		_undo_redo.create_action("Push/Pull Wall Height", UndoRedo.MERGE_DISABLE, fp)
		_undo_redo.add_do_property(target_obj, "wall_height", new_h)
		_undo_redo.add_do_method(fp, "rebuild")
		_undo_redo.add_undo_property(target_obj, "wall_height", orig_height)
		_undo_redo.add_undo_method(fp, "rebuild")
		_undo_redo.commit_action()
	elif _is_pivot_y_handle(handle_id) and changed_ph:
		var new_ph := fp.point_heights.duplicate()
		_undo_redo.create_action("Adjust Corner Height", UndoRedo.MERGE_DISABLE, fp)
		_undo_redo.add_do_property(fp, "point_heights", new_ph)
		_undo_redo.add_do_method(fp, "rebuild")
		_undo_redo.add_undo_property(fp, "point_heights", orig_ph.duplicate())
		_undo_redo.add_undo_method(fp, "rebuild")
		_undo_redo.commit_action()
	elif handle_id >= HANDLE_INTERIOR_BASE or (_is_pivot_handle(handle_id) and changed_int):
		var new_walls: Array[PackedVector2Array] = fp.interior_walls.duplicate(true)
		var old_walls: Array[PackedVector2Array] = []
		for w in orig_interior:
			old_walls.append((w as PackedVector2Array).duplicate())
		_undo_redo.create_action("Move Interior Wall Point", UndoRedo.MERGE_DISABLE, fp)
		_undo_redo.add_do_property(fp, "interior_walls", new_walls)
		_undo_redo.add_do_method(fp, "rebuild")
		_undo_redo.add_undo_property(fp, "interior_walls", old_walls)
		_undo_redo.add_undo_method(fp, "rebuild")
		_undo_redo.commit_action()
	else:
		var new_outer := fp.outer_points.duplicate()
		var old_outer := orig_outer.duplicate()
		var label := "Move Corner"
		if handle_id >= HANDLE_MIDPOINT_BASE or (_is_pivot_handle(handle_id) and _selected_handle >= HANDLE_MIDPOINT_BASE):
			label = "Split Wall Edge" if _midpoint_insert_mode else "Offset Wall Edge"
		_undo_redo.create_action(label, UndoRedo.MERGE_DISABLE, fp)
		_undo_redo.add_do_property(fp, "outer_points", new_outer)
		_undo_redo.add_do_method(fp, "rebuild")
		_undo_redo.add_undo_property(fp, "outer_points", old_outer)
		_undo_redo.add_undo_method(fp, "rebuild")
		_undo_redo.commit_action()
