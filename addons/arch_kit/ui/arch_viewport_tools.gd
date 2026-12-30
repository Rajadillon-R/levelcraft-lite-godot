@tool
class_name ArchViewportTools
extends RefCounted

## Interactive 3D CAD / Plasticity-style viewport tools:
## - Free-Draw Rooms (with angle lock & auto-close)
## - Free-Draw Interior Walls (with magnetic T-junction wall snapping)
## - Live Wall-Face Punch Cutter (click & drag directly on any wall face!)
## - Free-Draw Paths / Sidewalks
## - Live 3D Dimension Callouts, Bevel (B+Wheel), Corner Dissolve (X)

var mode: int = ArchStudioHUD.ToolMode.SELECT
var snap_grid: float = 0.25

# Active drawing state
var draft_pts: PackedVector3Array = PackedVector3Array()
var hover_world: Vector3 = Vector3.ZERO
var hover_valid: bool = false
var hover_snapped_edge: bool = false
var hover_will_close: bool = false
var last_camera: Camera3D = null
var last_mouse: Vector2 = Vector2.ZERO
var _rmb_down_pos: Vector2 = Vector2(-9999.0, -9999.0)

# Live Doorway Placement state (Lite: floor-snapped Box Doorway + Interactable Door)
var door_hover: Dictionary = {}
var door_dragging: bool = false
var door_start_u: float = 0.0
var door_curr_u: float = 0.0
var door_curr_y: float = 2.2

# Live Bevel feedback toast
var bevel_toast: String = ""
var bevel_toast_until: int = 0


func reset_draft() -> void:
	draft_pts.clear()
	door_dragging = false
	door_hover.clear()
	hover_snapped_edge = false
	hover_will_close = false


func _snap_xz(p: Vector3) -> Vector3:
	if snap_grid <= 0.001:
		return p
	return Vector3(snappedf(p.x, snap_grid), p.y, snappedf(p.z, snap_grid))


func _raycast_plane(camera: Camera3D, screen_pos: Vector2, y_level: float) -> Variant:
	var from := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	var plane := Plane(Vector3.UP, y_level)
	return plane.intersects_ray(from, dir)


func _find_target_floor_plan(selected: Node, root: Node) -> ArchFloorPlan:
	if selected is ArchFloorPlan:
		return selected as ArchFloorPlan
	if selected != null and selected.get_parent() is ArchFloorPlan:
		return selected.get_parent() as ArchFloorPlan
	if root != null:
		return _find_first_floor_plan(root)
	return null


func _find_first_floor_plan(node: Node) -> ArchFloorPlan:
	if node is ArchFloorPlan:
		return node as ArchFloorPlan
	for c in node.get_children():
		var found := _find_first_floor_plan(c)
		if found != null:
			return found
	return null


func _collect_all_floor_plans(node: Node, out: Array[ArchFloorPlan]) -> void:
	if node is ArchFloorPlan:
		out.append(node as ArchFloorPlan)
	for c in node.get_children():
		_collect_all_floor_plans(c, out)


func _snap_to_floor_plan_edges(fp: ArchFloorPlan, world_pt: Vector3) -> Dictionary:
	var local := fp.to_local(world_pt)
	var p2 := Vector2(local.x, local.z)
	var best_pt := p2
	var best_dist := 0.45
	var snapped := false

	var segs: Array = []
	var outer := fp.outer_points
	if outer.size() >= 3:
		for i in outer.size():
			segs.append([outer[i], outer[(i + 1) % outer.size()]])
	for w in fp.interior_walls:
		for i in range(0, w.size() - 1):
			segs.append([w[i], w[i + 1]])

	for s in segs:
		var a: Vector2 = s[0]
		var b: Vector2 = s[1]
		var ab := b - a
		var lsq := ab.length_squared()
		if lsq < 1e-6:
			continue
		var t := clampf((p2 - a).dot(ab) / lsq, 0.0, 1.0)
		var proj := a + ab * t
		var d := p2.distance_to(proj)
		if d < best_dist:
			best_dist = d
			best_pt = proj
			snapped = true

	if snapped:
		return {"pos": fp.to_global(Vector3(best_pt.x, 0.0, best_pt.y)), "snapped": true}
	return {"pos": world_pt, "snapped": false}


func _raycast_walls(camera: Camera3D, screen_pos: Vector2, root: Node) -> Dictionary:
	if root == null:
		return {}
	var fps: Array[ArchFloorPlan] = []
	_collect_all_floor_plans(root, fps)
	var ray_o := camera.project_ray_origin(screen_pos)
	var ray_d := camera.project_ray_normal(screen_pos)

	var best_t := INF
	var best_hit := {}

	for fp in fps:
		var inv := fp.global_transform.affine_inverse()
		var lo := inv * ray_o
		var ld := (inv.basis * ray_d).normalized()
		var H := fp.get_effective_wall_height()

		var segs: Array = []
		var outer := fp.outer_points
		if outer.size() >= 3:
			for i in outer.size():
				segs.append([outer[i], outer[(i + 1) % outer.size()]])
		for w in fp.interior_walls:
			for i in range(0, w.size() - 1):
				segs.append([w[i], w[i + 1]])

		for s in segs:
			var a: Vector2 = s[0]
			var b: Vector2 = s[1]
			var seg_vec := b - a
			var seg_len := seg_vec.length()
			if seg_len < 0.4:
				continue
			var dir2 := seg_vec / seg_len
			var n2 := Vector2(-dir2.y, dir2.x)
			var n3 := Vector3(n2.x, 0.0, n2.y)

			var denom := ld.dot(n3)
			if absf(denom) < 1e-5:
				continue
			var a3 := Vector3(a.x, 0.0, a.y)
			var t := (a3 - lo).dot(n3) / denom
			if t <= 0.05 or t >= best_t:
				continue
			var hit_local := lo + ld * t
			if hit_local.y < -0.1 or hit_local.y > H + 0.1:
				continue
			var rel := Vector2(hit_local.x, hit_local.z) - a
			var u := rel.dot(dir2)
			if u < 0.0 or u > seg_len:
				continue

			best_t = t
			best_hit = {
				"fp": fp,
				"a": a,
				"b": b,
				"dir": dir2,
				"normal": n2,
				"seg_len": seg_len,
				"wall_h": H,
				"u": clampf(u, 0.1, seg_len - 0.1),
				"y": clampf(hit_local.y, 1.5, H - 0.05),
			}
	return best_hit


func _project_mouse_onto_door_wall(camera: Camera3D, screen_pos: Vector2) -> void:
	if door_hover.is_empty() or not is_instance_valid(door_hover.get("fp")):
		door_hover.clear()
		door_dragging = false
		return
	var fp: ArchFloorPlan = door_hover["fp"]
	var inv := fp.global_transform.affine_inverse()
	var lo := inv * camera.project_ray_origin(screen_pos)
	var ld := (inv.basis * camera.project_ray_normal(screen_pos)).normalized()
	var a: Vector2 = door_hover["a"]
	var dir2: Vector2 = door_hover["dir"]
	var n2: Vector2 = door_hover["normal"]
	var seg_len: float = door_hover["seg_len"]
	var H: float = door_hover["wall_h"]
	var n3 := Vector3(n2.x, 0.0, n2.y)
	var denom := ld.dot(n3)
	if absf(denom) < 1e-5:
		return
	var t := (Vector3(a.x, 0.0, a.y) - lo).dot(n3) / denom
	if t <= 0.0:
		return
	var hit := lo + ld * t
	var u := (Vector2(hit.x, hit.z) - a).dot(dir2)
	var y := hit.y
	if snap_grid > 0.001:
		u = snappedf(u, snap_grid * 0.5)
		y = snappedf(y, snap_grid * 0.5)
	door_curr_u = clampf(u, 0.08, seg_len - 0.08)
	door_curr_y = clampf(y, 1.6, H - 0.05)


func handle_input(camera: Camera3D, event: InputEvent, selected: Node, root: Node, ur: EditorUndoRedoManager, editor_if: EditorInterface) -> int:
	last_camera = camera

	if event is InputEventMouseMotion:
		last_mouse = (event as InputEventMouseMotion).position

	# Global quick shortcuts inside 3D viewport when not typing
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var k := event as InputEventKey
		if k.keycode == KEY_ESCAPE and mode != ArchStudioHUD.ToolMode.SELECT:
			reset_draft()
			return -2 # Signal plugin to return to SELECT mode

		# Live Corner Dissolve (X) in SELECT mode
		if mode == ArchStudioHUD.ToolMode.SELECT and k.keycode == KEY_X and selected is ArchFloorPlan:
			if _try_delete_hovered_corner(camera, last_mouse, selected as ArchFloorPlan, ur):
				return EditorPlugin.AFTER_GUI_INPUT_STOP

		# Finish current draft with Enter
		if (mode == ArchStudioHUD.ToolMode.DRAW_ROOM or mode == ArchStudioHUD.ToolMode.DRAW_WALL or mode == ArchStudioHUD.ToolMode.DRAW_PATH) and (k.keycode == KEY_ENTER or k.keycode == KEY_KP_ENTER):
			_commit_draft(selected, root, ur, editor_if)
			return EditorPlugin.AFTER_GUI_INPUT_STOP

	# Live Bevel (Hold B + Mouse Wheel) in SELECT mode
	if mode == ArchStudioHUD.ToolMode.SELECT and Input.is_key_pressed(KEY_B) and event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			if is_instance_valid(selected) and (selected is ArchFloorPlan or selected is ArchPolygon):
				var delta := 0.1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -0.1
				var old_r: float = selected.get("corner_bevel_radius")
				var new_r := clampf(snappedf(old_r + delta, 0.05), 0.0, 3.0)
				if not is_equal_approx(old_r, new_r):
					ur.create_action("Bevel Corners", UndoRedo.MERGE_ENDS, selected)
					ur.add_do_property(selected, "corner_bevel_radius", new_r)
					ur.add_do_method(selected, "rebuild")
					ur.add_undo_property(selected, "corner_bevel_radius", old_r)
					ur.add_undo_method(selected, "rebuild")
					ur.commit_action()
					bevel_toast = "Bevel: %.2fm" % new_r
					bevel_toast_until = Time.get_ticks_msec() + 1400
				return EditorPlugin.AFTER_GUI_INPUT_STOP

	if mode == ArchStudioHUD.ToolMode.SELECT:
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	# --- INTERACTABLE DOOR PLACEMENT MODE (Floor-Snapped Box Doorway Only) ---
	if mode == ArchStudioHUD.ToolMode.WALL_PUNCH:
		if event is InputEventMouseMotion:
			if door_dragging:
				_project_mouse_onto_door_wall(camera, last_mouse)
				return EditorPlugin.AFTER_GUI_INPUT_STOP
			else:
				door_hover = _raycast_walls(camera, last_mouse, root)
				return EditorPlugin.AFTER_GUI_INPUT_PASS
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					door_hover = _raycast_walls(camera, mb.position, root)
					if not door_hover.is_empty():
						door_dragging = true
						door_start_u = door_hover["u"]
						door_curr_u = door_start_u
						door_curr_y = minf(2.2, door_hover["wall_h"] - 0.05)
						return EditorPlugin.AFTER_GUI_INPUT_STOP
				elif door_dragging:
					door_dragging = false
					_commit_door_placement(root, ur, editor_if)
					return EditorPlugin.AFTER_GUI_INPUT_STOP
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	# --- FREE-DRAW MODES (ROOM / INTERIOR WALL / PATH) ---
	var target_fp := _find_target_floor_plan(selected, root) if mode == ArchStudioHUD.ToolMode.DRAW_WALL else null
	var y_plane := target_fp.global_position.y if target_fp != null else 0.0

	if event is InputEventMouseMotion:
		var hit: Variant = _raycast_plane(camera, last_mouse, y_plane)
		hover_valid = hit != null
		hover_snapped_edge = false
		hover_will_close = false
		if hover_valid:
			var p := _snap_xz(hit as Vector3)
			if mode == ArchStudioHUD.ToolMode.DRAW_WALL and target_fp != null:
				var edge_res := _snap_to_floor_plan_edges(target_fp, hit as Vector3)
				if edge_res["snapped"]:
					p = edge_res["pos"]
					hover_snapped_edge = true
			if mode == ArchStudioHUD.ToolMode.DRAW_ROOM and draft_pts.size() >= 3 and p.distance_to(draft_pts[0]) <= 0.5:
				p = draft_pts[0]
				hover_will_close = true
			hover_world = p
		return EditorPlugin.AFTER_GUI_INPUT_PASS

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			if not hover_valid:
				return EditorPlugin.AFTER_GUI_INPUT_PASS
			if mode == ArchStudioHUD.ToolMode.DRAW_ROOM and hover_will_close and draft_pts.size() >= 3:
				_commit_draft(selected, root, ur, editor_if)
				return EditorPlugin.AFTER_GUI_INPUT_STOP
			if draft_pts.is_empty() or draft_pts[draft_pts.size() - 1].distance_to(hover_world) > 0.05:
				draft_pts.append(hover_world)
			return EditorPlugin.AFTER_GUI_INPUT_STOP
		if mb.button_index == MOUSE_BUTTON_RIGHT and not draft_pts.is_empty():
			if mb.pressed:
				_rmb_down_pos = mb.position
				# Pass through so Right-Click + Drag orbits the 3D camera freely!
				return EditorPlugin.AFTER_GUI_INPUT_PASS
			else:
				if _rmb_down_pos.distance_to(mb.position) < 6.0:
					_commit_draft(selected, root, ur, editor_if)
					_rmb_down_pos = Vector2(-9999.0, -9999.0)
					return EditorPlugin.AFTER_GUI_INPUT_STOP
				_rmb_down_pos = Vector2(-9999.0, -9999.0)
				return EditorPlugin.AFTER_GUI_INPUT_PASS

	return EditorPlugin.AFTER_GUI_INPUT_PASS


func _try_delete_hovered_corner(camera: Camera3D, screen_pos: Vector2, fp: ArchFloorPlan, ur: EditorUndoRedoManager) -> bool:
	if fp.outer_points.size() <= 3:
		return false
	var best_idx := -1
	var best_px := 22.0
	for i in fp.outer_points.size():
		var w := fp.to_global(Vector3(fp.outer_points[i].x, fp.get_point_height(i), fp.outer_points[i].y))
		if camera.is_position_behind(w):
			continue
		var sp := camera.unproject_position(w)
		var d := sp.distance_to(screen_pos)
		if d < best_px:
			best_px = d
			best_idx = i
	if best_idx < 0:
		return false
	var old_pts := fp.outer_points.duplicate()
	var new_pts := old_pts.duplicate()
	new_pts.remove_at(best_idx)
	var old_ph := fp.point_heights.duplicate()
	var new_ph := old_ph.duplicate()
	if best_idx < new_ph.size():
		new_ph.remove_at(best_idx)
	ur.create_action("Delete Floor Plan Corner", UndoRedo.MERGE_DISABLE, fp)
	ur.add_do_property(fp, "outer_points", new_pts)
	if old_ph != new_ph:
		ur.add_do_property(fp, "point_heights", new_ph)
	ur.add_do_method(fp, "rebuild")
	ur.add_undo_property(fp, "outer_points", old_pts)
	if old_ph != new_ph:
		ur.add_undo_property(fp, "point_heights", old_ph)
	ur.add_undo_method(fp, "rebuild")
	ur.commit_action()
	bevel_toast = "Deleted corner #%d" % best_idx
	bevel_toast_until = Time.get_ticks_msec() + 1400
	return true


func _commit_door_placement(root: Node, ur: EditorUndoRedoManager, editor_if: EditorInterface) -> void:
	if door_hover.is_empty() or root == null or not is_instance_valid(door_hover.get("fp")):
		door_hover.clear()
		return
	var fp: ArchFloorPlan = door_hover["fp"]
	var wall_h: float = door_hover["wall_h"]
	var u0 := minf(door_start_u, door_curr_u)
	var u1 := maxf(door_start_u, door_curr_u)
	var door_h := clampf(door_curr_y, 1.8, wall_h - 0.05)

	# Single click stamps a clean standard 1.1m x 2.2m interactable doorway
	if u1 - u0 < 0.35:
		var def_w := 1.1
		door_h = minf(2.2, wall_h - 0.05)
		u0 = clampf(door_start_u - def_w * 0.5, 0.06, door_hover["seg_len"] - 0.06)
		u1 = clampf(door_start_u + def_w * 0.5, 0.06, door_hover["seg_len"] - 0.06)

	var door_w := maxf(0.55, u1 - u0)
	var u_mid := (u0 + u1) * 0.5
	var a: Vector2 = door_hover["a"]
	var dir2: Vector2 = door_hover["dir"]
	var n2: Vector2 = door_hover["normal"]
	var pos2 := a + dir2 * u_mid

	var door := ArchDoor.new()
	door.name = "ArchDoor"
	door.size = Vector3(door_w, door_h, maxf(0.8, fp.get_effective_wall_thickness() * 2.5))
	var x_ax := Vector3(dir2.x, 0.0, dir2.y).normalized()
	var z_ax := Vector3(n2.x, 0.0, n2.y).normalized()
	door.transform = Transform3D(Basis(x_ax, Vector3.UP, z_ax), Vector3(pos2.x, door_h * 0.5, pos2.y))

	ur.create_action("Place Interactable Door", UndoRedo.MERGE_DISABLE, fp)
	ur.add_do_method(fp, "add_child", door, true)
	ur.add_do_property(door, "owner", root)
	ur.add_do_reference(door)
	ur.add_undo_method(fp, "remove_child", door)
	ur.commit_action()

	editor_if.get_selection().clear()
	editor_if.get_selection().add_node(door)


func _commit_draft(selected: Node, root: Node, ur: EditorUndoRedoManager, editor_if: EditorInterface) -> void:
	if root == null:
		reset_draft()
		return

	if mode == ArchStudioHUD.ToolMode.DRAW_ROOM and draft_pts.size() >= 3:
		var center := Vector3.ZERO
		for p in draft_pts:
			center += p
		center /= float(draft_pts.size())
		var local_pts := PackedVector2Array()
		for p in draft_pts:
			local_pts.append(Vector2(p.x - center.x, p.z - center.z))
		var fp := ArchFloorPlan.new()
		fp.name = "ArchRoom"
		fp.position = Vector3(center.x, draft_pts[0].y, center.z)
		fp.outer_points = local_pts

		ur.create_action("Free-Draw Room", UndoRedo.MERGE_DISABLE, root)
		ur.add_do_method(root, "add_child", fp, true)
		ur.add_do_property(fp, "owner", root)
		ur.add_do_reference(fp)
		ur.add_undo_method(root, "remove_child", fp)
		ur.commit_action()

		editor_if.get_selection().clear()
		editor_if.get_selection().add_node(fp)

	elif mode == ArchStudioHUD.ToolMode.DRAW_WALL and draft_pts.size() >= 2:
		var fp := _find_target_floor_plan(selected, root)
		if fp != null:
			var poly := PackedVector2Array()
			for p in draft_pts:
				var lp := fp.to_local(p)
				poly.append(Vector2(lp.x, lp.z))
			var old_walls: Array[PackedVector2Array] = fp.interior_walls.duplicate(true)
			var new_walls: Array[PackedVector2Array] = old_walls.duplicate(true)
			new_walls.append(poly)
			ur.create_action("Draw Interior Wall", UndoRedo.MERGE_DISABLE, fp)
			ur.add_do_property(fp, "interior_walls", new_walls)
			ur.add_do_method(fp, "rebuild")
			ur.add_undo_property(fp, "interior_walls", old_walls)
			ur.add_undo_method(fp, "rebuild")
			ur.commit_action()

	reset_draft()


# --- Futuristic 2D HUD Overlays Projected over 3D Viewport ---

func _draw_pill_label(canvas: Control, pos: Vector2, text: String, accent: Color) -> void:
	var font := ThemeDB.fallback_font
	var sz := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11)
	var rect := Rect2(pos - Vector2(sz.x * 0.5 + 6.0, sz.y * 0.5 + 4.0), Vector2(sz.x + 12.0, sz.y + 6.0))
	canvas.draw_rect(rect, Color(0.12, 0.135, 0.16, 0.88), true)
	canvas.draw_rect(rect, Color(accent.r, accent.g, accent.b, 0.55), false, 1.0)
	canvas.draw_string(font, Vector2(rect.position.x + 6.0, rect.position.y + sz.y + 1.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.90, 0.92, 0.95))


func draw_overlay(canvas: Control, selected: Node) -> void:
	if last_camera == null:
		return

	# 1. Live dimension readouts on selected ArchFloorPlan
	if selected is ArchFloorPlan and mode == ArchStudioHUD.ToolMode.SELECT:
		var fp := selected as ArchFloorPlan
		var H := fp.get_effective_wall_height()
		var pts := fp.outer_points
		for i in pts.size():
			var a := pts[i]
			var b := pts[(i + 1) % pts.size()]
			var length := a.distance_to(b)
			if length < 0.2:
				continue
			var mid3 := fp.to_global(Vector3((a.x + b.x) * 0.5, H + 0.15, (a.y + b.y) * 0.5))
			if not last_camera.is_position_behind(mid3):
				_draw_pill_label(canvas, last_camera.unproject_position(mid3), "%.2fm" % length, Color(0.18, 0.89, 1.0))

	# 2. Free-Draw holographic 3D preview (Room / Wall / Path)
	if mode == ArchStudioHUD.ToolMode.DRAW_ROOM or mode == ArchStudioHUD.ToolMode.DRAW_WALL or mode == ArchStudioHUD.ToolMode.DRAW_PATH:
		var accent := Color(0.18, 0.89, 1.0) if mode == ArchStudioHUD.ToolMode.DRAW_ROOM else (
				Color(1.0, 0.72, 0.25) if mode == ArchStudioHUD.ToolMode.DRAW_WALL else Color(0.30, 0.98, 0.60))
		var wall_h := 3.0 if mode != ArchStudioHUD.ToolMode.DRAW_PATH else 0.2

		var preview := draft_pts.duplicate()
		if hover_valid:
			preview.append(hover_world)

		for i in range(0, preview.size() - 1):
			var p0 := preview[i]
			var p1 := preview[i + 1]
			var q0 := p0 + Vector3.UP * wall_h
			var q1 := p1 + Vector3.UP * wall_h
			if last_camera.is_position_behind(p0) or last_camera.is_position_behind(p1):
				continue
			var s0 := last_camera.unproject_position(p0)
			var s1 := last_camera.unproject_position(p1)
			var t0 := last_camera.unproject_position(q0)
			var t1 := last_camera.unproject_position(q1)
			canvas.draw_colored_polygon(PackedVector2Array([s0, s1, t1, t0]), Color(accent.r, accent.g, accent.b, 0.16))
			canvas.draw_line(s0, s1, accent, 2.5, true)
			canvas.draw_line(t0, t1, Color(accent.r, accent.g, accent.b, 0.7), 1.5, true)
			canvas.draw_line(s0, t0, Color(accent.r, accent.g, accent.b, 0.5), 1.2, true)
			canvas.draw_line(s1, t1, Color(accent.r, accent.g, accent.b, 0.5), 1.2, true)
			var dist := p0.distance_to(p1)
			if dist > 0.1:
				_draw_pill_label(canvas, (s0 + s1) * 0.5, "%.2fm" % dist, accent)

		# Glowing cursor reticle
		if hover_valid and not last_camera.is_position_behind(hover_world):
			var sp := last_camera.unproject_position(hover_world)
			canvas.draw_arc(sp, 9.0, 0.0, TAU, 24, accent, 2.0, true)
			canvas.draw_circle(sp, 3.0, Color.WHITE)
			if hover_will_close:
				_draw_pill_label(canvas, sp + Vector2(0, -22), "Close room", Color(0.28, 0.55, 0.78))
			elif hover_snapped_edge:
				_draw_pill_label(canvas, sp + Vector2(0, -22), "Snap to wall", Color(0.82, 0.65, 0.35))

	# 3. Live Interactable Doorway placement reticle (always snapped to floor y = 0)
	if mode == ArchStudioHUD.ToolMode.WALL_PUNCH and not door_hover.is_empty():
		if not is_instance_valid(door_hover.get("fp")):
			door_hover.clear()
			return
		var fp: ArchFloorPlan = door_hover["fp"]
		var a: Vector2 = door_hover["a"]
		var dir2: Vector2 = door_hover["dir"]
		var wall_h: float = door_hover["wall_h"]
		var accent := Color(0.32, 0.85, 0.58)

		var u0: float
		var u1: float
		var y1: float
		if door_dragging:
			u0 = minf(door_start_u, door_curr_u)
			u1 = maxf(door_start_u, door_curr_u)
			y1 = clampf(door_curr_y, 1.8, wall_h - 0.05)
			if u1 - u0 < 0.35:
				u0 = clampf(door_start_u - 0.55, 0.06, door_hover["seg_len"] - 0.06)
				u1 = clampf(door_start_u + 0.55, 0.06, door_hover["seg_len"] - 0.06)
		else:
			u0 = clampf(door_hover["u"] - 0.55, 0.06, door_hover["seg_len"] - 0.06)
			u1 = clampf(door_hover["u"] + 0.55, 0.06, door_hover["seg_len"] - 0.06)
			y1 = minf(2.2, wall_h - 0.05)

		var p00 := fp.to_global(Vector3((a + dir2 * u0).x, 0.0, (a + dir2 * u0).y))
		var p10 := fp.to_global(Vector3((a + dir2 * u1).x, 0.0, (a + dir2 * u1).y))
		var p11 := fp.to_global(Vector3((a + dir2 * u1).x, y1, (a + dir2 * u1).y))
		var p01 := fp.to_global(Vector3((a + dir2 * u0).x, y1, (a + dir2 * u0).y))

		if not last_camera.is_position_behind(p00) and not last_camera.is_position_behind(p11):
			var s00 := last_camera.unproject_position(p00)
			var s10 := last_camera.unproject_position(p10)
			var s11 := last_camera.unproject_position(p11)
			var s01 := last_camera.unproject_position(p01)
			canvas.draw_colored_polygon(PackedVector2Array([s00, s10, s11, s01]), Color(0.24, 0.78, 0.52, 0.24))
			canvas.draw_polyline(PackedVector2Array([s00, s10, s11, s01, s00]), accent, 2.5, true)
			var tag := "Interactable Door  %.2fm x %.2fm" % [u1 - u0, y1]
			_draw_pill_label(canvas, (s00 + s11) * 0.5, tag, accent)

	# 4. Temporary futuristic toast notification (Bevel / Delete Corner)
	if Time.get_ticks_msec() < bevel_toast_until and not bevel_toast.is_empty():
		var top_center := Vector2(canvas.size.x * 0.5, 42.0)
		_draw_pill_label(canvas, top_center, bevel_toast, Color(0.18, 0.89, 1.0))
