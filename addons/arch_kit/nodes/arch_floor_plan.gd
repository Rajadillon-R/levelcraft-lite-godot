@tool
class_name ArchFloorPlan
extends MeshInstance3D

const SNAP_TOL := 0.02

@export var style: ArchStyle:
	set(v):
		if style == v:
			return
		if style != null and style.changed.is_connected(request_rebuild):
			style.changed.disconnect(request_rebuild)
		style = v
		if style != null:
			style.changed.connect(request_rebuild)
		request_rebuild()

@export_group("Floor Plan")
@export var outer_points: PackedVector2Array = PackedVector2Array([
	Vector2(-3.0, -2.5),
	Vector2(3.0, -2.5),
	Vector2(3.0, 2.5),
	Vector2(-3.0, 2.5),
]):
	set(v):
		outer_points = v
		request_rebuild()

@export var interior_walls: Array[PackedVector2Array] = []:
	set(v):
		interior_walls = v
		request_rebuild()

## Optional per-outer-point wall height overrides (leave empty to use wall_height everywhere).
@export var point_heights: PackedFloat32Array = PackedFloat32Array():
	set(v):
		point_heights = v
		request_rebuild()

@export_group("Corner Bevel")
@export_range(0.0, 3.0, 0.05) var corner_bevel_radius: float = 0.0:
	set(v):
		corner_bevel_radius = maxf(0.0, v)
		request_rebuild()

@export_range(1, 12, 1) var corner_bevel_segments: int = 3:
	set(v):
		corner_bevel_segments = clampi(v, 1, 12)
		request_rebuild()

@export_group("Dimensions")
@export_range(0.2, 20.0, 0.05) var wall_height: float = 3.0:
	set(v):
		wall_height = maxf(0.2, v)
		request_rebuild()

@export_range(0.05, 2.0, 0.01) var wall_thickness: float = 0.25:
	set(v):
		wall_thickness = maxf(0.05, v)
		request_rebuild()

@export_range(0.05, 2.0, 0.01) var interior_wall_thickness: float = 0.18:
	set(v):
		interior_wall_thickness = maxf(0.05, v)
		request_rebuild()

@export var generate_floor: bool = true:
	set(v):
		generate_floor = v
		request_rebuild()

@export_range(0.02, 2.0, 0.01) var floor_thickness: float = 0.2:
	set(v):
		floor_thickness = maxf(0.02, v)
		request_rebuild()

@export var generate_ceiling: bool = false:
	set(v):
		generate_ceiling = v
		request_rebuild()

@export var generate_collision: bool = true:
	set(v):
		generate_collision = v
		request_rebuild()

@export_range(0.05, 10.0, 0.05) var uv_scale: float = 1.0:
	set(v):
		uv_scale = maxf(0.01, v)
		request_rebuild()

@export_group("Materials")
@export var wall_material: Material:
	set(v):
		wall_material = v
		request_rebuild()

@export var floor_material: Material:
	set(v):
		floor_material = v
		request_rebuild()

@export var ceiling_material: Material:
	set(v):
		ceiling_material = v
		request_rebuild()

@export var jamb_material: Material:
	set(v):
		jamb_material = v
		request_rebuild()

var _static_body: StaticBody3D = null
var _collision_shape: CollisionShape3D = null
var _rebuild_queued := false


func _ready() -> void:
	rebuild()


func _notification(what: int) -> void:
	if what == NOTIFICATION_CHILD_ORDER_CHANGED:
		request_rebuild()


func get_effective_wall_height() -> float:
	return style.wall_height if style != null else wall_height


func get_effective_wall_thickness() -> float:
	return style.wall_thickness if style != null else wall_thickness


func get_effective_interior_wall_thickness() -> float:
	return style.interior_wall_thickness if style != null else interior_wall_thickness


func get_effective_floor_thickness() -> float:
	return style.floor_thickness if style != null else floor_thickness


func get_effective_uv_scale() -> float:
	return style.uv_scale if style != null else uv_scale


func get_point_height(index: int) -> float:
	if index >= 0 and index < point_heights.size() and point_heights[index] > 0.0:
		return point_heights[index]
	return get_effective_wall_height()


func add_interior_wall(pts: PackedVector2Array) -> void:
	interior_walls.append(pts)
	request_rebuild()


func remove_interior_wall(index: int) -> void:
	if index >= 0 and index < interior_walls.size():
		interior_walls.remove_at(index)
		request_rebuild()


func request_rebuild() -> void:
	if not is_inside_tree():
		return
	if not _rebuild_queued:
		_rebuild_queued = true
		call_deferred("rebuild")


func _ensure_collision_nodes() -> void:
	if generate_collision:
		if not is_instance_valid(_static_body):
			_static_body = StaticBody3D.new()
			_static_body.name = "_ArchFloorPlanBody"
			add_child(_static_body, false, INTERNAL_MODE_FRONT)
			_collision_shape = CollisionShape3D.new()
			_collision_shape.name = "_ArchFloorPlanShape"
			_static_body.add_child(_collision_shape)
	elif is_instance_valid(_static_body):
		_static_body.queue_free()
		_static_body = null
		_collision_shape = null


static func _cross2(a: Vector2, b: Vector2) -> float:
	return a.x * b.y - a.y * b.x


static func _intersect_lines(p1: Vector2, d1: Vector2, p2: Vector2, d2: Vector2) -> Variant:
	var denom := _cross2(d1, d2)
	if absf(denom) < 1e-5:
		return null
	var t := _cross2(p2 - p1, d2) / denom
	return p1 + d1 * t


static func _segment_intersection_tu(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> Variant:
	var r := b - a
	var s := d - c
	var denom := _cross2(r, s)
	if absf(denom) < 1e-6:
		return null
	var ca := c - a
	var t := _cross2(ca, s) / denom
	var u := _cross2(ca, r) / denom
	if t >= -1e-4 and t <= 1.0001 and u >= -1e-4 and u <= 1.0001:
		return Vector2(clampf(t, 0.0, 1.0), clampf(u, 0.0, 1.0))
	return null


static func _project_on_segment(p: Vector2, a: Vector2, b: Vector2) -> Variant:
	var ab := b - a
	var len_sq := ab.length_squared()
	if len_sq < 1e-8:
		return null
	var t := (p - a).dot(ab) / len_sq
	if t < 0.0 or t > 1.0:
		return null
	var dist := p.distance_to(a + ab * t)
	return Vector2(t, dist)


func rebuild() -> void:
	_rebuild_queued = false
	if not is_inside_tree():
		return
	_ensure_collision_nodes()

	var H := get_effective_wall_height()
	var ext_thick := get_effective_wall_thickness()
	var int_thick := get_effective_interior_wall_thickness()
	var f_thick := get_effective_floor_thickness()
	var uvs := get_effective_uv_scale()

	var mat_wall: Material = wall_material if wall_material != null else (style.wall_material if style != null else null)
	var mat_floor: Material = floor_material if floor_material != null else (style.floor_material if style != null else null)
	var mat_ceil: Material = ceiling_material if ceiling_material != null else (style.ceiling_material if style != null else null)
	var mat_jamb: Material = jamb_material if jamb_material != null else (style.jamb_material if style != null else mat_wall)

	var builder := ArchMeshBuilder.new(uvs)
	var SLOT_WALL := builder.ensure_surface(0, mat_wall)
	var SLOT_FLOOR := builder.ensure_surface(1, mat_floor)
	var SLOT_CEIL := builder.ensure_surface(2, mat_ceil)
	var SLOT_JAMB := builder.ensure_surface(3, mat_jamb)

	var outer := ArchMeshBuilder.clean_polygon(outer_points, 0.01)
	if corner_bevel_radius > 0.001 and outer.size() >= 3:
		outer = ArchMeshBuilder.bevel_polygon_2d(outer, corner_bevel_radius, corner_bevel_segments)

	# 1. Floor & ceiling slabs (offset flush to exterior wall outer faces)
	if outer.size() >= 3 and (generate_floor or generate_ceiling):
		var slab_outer := outer
		var offset_polys := Geometry2D.offset_polygon(outer, ext_thick * 0.5, Geometry2D.JOIN_MITER)
		if not offset_polys.is_empty() and offset_polys[0].size() >= 3:
			slab_outer = offset_polys[0]
		var tri := ArchMeshBuilder.triangulate_polygon_with_holes(slab_outer, [])
		var tv: PackedVector2Array = tri["vertices"]
		var ti: PackedInt32Array = tri["indices"]
		if generate_floor:
			for i in range(0, ti.size(), 3):
				var p0 := tv[ti[i]]
				var p1 := tv[ti[i + 1]]
				var p2 := tv[ti[i + 2]]
				builder.add_triangle_box_uv(SLOT_FLOOR,
						Vector3(p0.x, 0.0, p0.y), Vector3(p1.x, 0.0, p1.y), Vector3(p2.x, 0.0, p2.y), Vector3.UP)
				builder.add_triangle_box_uv(SLOT_FLOOR,
						Vector3(p0.x, -f_thick, p0.y), Vector3(p2.x, -f_thick, p2.y), Vector3(p1.x, -f_thick, p1.y), Vector3.DOWN)
			var ccw := ArchMeshBuilder.polygon_signed_area(slab_outer) > 0.0
			for i in slab_outer.size():
				var a := slab_outer[i]
				var b := slab_outer[(i + 1) % slab_outer.size()]
				var d := (b - a).normalized()
				var out_n := Vector2(d.y, -d.x) if ccw else Vector2(-d.y, d.x)
				builder.add_quad_box_uv(SLOT_FLOOR,
						Vector3(a.x, -f_thick, a.y), Vector3(b.x, -f_thick, b.y),
						Vector3(b.x, 0.0, b.y), Vector3(a.x, 0.0, a.y),
						Vector3(out_n.x, 0.0, out_n.y))
		if generate_ceiling:
			var c_tri := ArchMeshBuilder.triangulate_polygon_with_holes(slab_outer, [])
			var ctv: PackedVector2Array = c_tri["vertices"]
			var cti: PackedInt32Array = c_tri["indices"]
			var c_top := H + f_thick
			for i in range(0, cti.size(), 3):
				var p0 := ctv[cti[i]]
				var p1 := ctv[cti[i + 1]]
				var p2 := ctv[cti[i + 2]]
				builder.add_triangle_box_uv(SLOT_CEIL,
						Vector3(p0.x, H, p0.y), Vector3(p2.x, H, p2.y), Vector3(p1.x, H, p1.y), Vector3.DOWN)
				builder.add_triangle_box_uv(SLOT_CEIL,
						Vector3(p0.x, c_top, p0.y), Vector3(p1.x, c_top, p1.y), Vector3(p2.x, c_top, p2.y), Vector3.UP)

	# 2. Gather raw wall segments & split at all L / T / 4-way X intersections
	var raw_segs: Array = []
	if outer.size() >= 3:
		for i in outer.size():
			raw_segs.append({"a": outer[i], "b": outer[(i + 1) % outer.size()], "thick": ext_thick})
	for poly in interior_walls:
		for i in range(0, poly.size() - 1):
			if poly[i].distance_squared_to(poly[i + 1]) > 1e-4:
				raw_segs.append({"a": poly[i], "b": poly[i + 1], "thick": int_thick})

	var split_ts: Array = []
	for i in raw_segs.size():
		split_ts.append([0.0, 1.0])

	for i in raw_segs.size():
		var sa: Vector2 = raw_segs[i]["a"]
		var sb: Vector2 = raw_segs[i]["b"]
		for j in range(i + 1, raw_segs.size()):
			var sc: Vector2 = raw_segs[j]["a"]
			var sd: Vector2 = raw_segs[j]["b"]
			var tu: Variant = _segment_intersection_tu(sa, sb, sc, sd)
			if tu != null:
				split_ts[i].append((tu as Vector2).x)
				split_ts[j].append((tu as Vector2).y)
			for pt in [sc, sd]:
				var proj: Variant = _project_on_segment(pt, sa, sb)
				if proj != null and (proj as Vector2).y <= SNAP_TOL:
					split_ts[i].append((proj as Vector2).x)
			for pt in [sa, sb]:
				var proj: Variant = _project_on_segment(pt, sc, sd)
				if proj != null and (proj as Vector2).y <= SNAP_TOL:
					split_ts[j].append((proj as Vector2).x)

	var nodes := PackedVector2Array()
	var edges: Array = []

	for i in raw_segs.size():
		var ts: Array = split_ts[i]
		ts.sort()
		var uniq: Array[float] = []
		for t in ts:
			if uniq.is_empty() or absf(t - uniq[uniq.size() - 1]) > 1e-4:
				uniq.append(t)
		var sa: Vector2 = raw_segs[i]["a"]
		var sb: Vector2 = raw_segs[i]["b"]
		var thick: float = raw_segs[i]["thick"]
		for k in range(0, uniq.size() - 1):
			var pa := sa.lerp(sb, uniq[k])
			var pb := sa.lerp(sb, uniq[k + 1])
			if pa.distance_to(pb) <= SNAP_TOL:
				continue
			var u := _find_or_add_node(nodes, pa)
			var v := _find_or_add_node(nodes, pb)
			if u == v:
				continue
			var dup := false
			for e in edges:
				if (e["u"] == u and e["v"] == v) or (e["u"] == v and e["v"] == u):
					e["thick"] = maxf(e["thick"], thick)
					dup = true
					break
			if not dup:
				edges.append({
					"u": u, "v": v, "thick": thick,
					"u_left": Vector2.ZERO, "u_right": Vector2.ZERO,
					"v_left": Vector2.ZERO, "v_right": Vector2.ZERO
				})

	# 3. Compute exact mitered corners at every node (degree 1, 2, 3, 4+)
	var adj: Array = []
	for _i in nodes.size():
		adj.append([])
	for ei in edges.size():
		var e: Dictionary = edges[ei]
		var d_uv := (nodes[e["v"]] - nodes[e["u"]]).normalized()
		adj[e["u"]].append({"ei": ei, "start": true, "ang": atan2(d_uv.y, d_uv.x), "dir": d_uv, "ht": e["thick"] * 0.5})
		var d_vu := -d_uv
		adj[e["v"]].append({"ei": ei, "start": false, "ang": atan2(d_vu.y, d_vu.x), "dir": d_vu, "ht": e["thick"] * 0.5})

	for ni in nodes.size():
		var list: Array = adj[ni]
		if list.is_empty():
			continue
		list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["ang"] < b["ang"])
		var V := nodes[ni]
		var deg := list.size()

		if deg == 1:
			var he: Dictionary = list[0]
			var d: Vector2 = he["dir"]
			var ht: float = he["ht"]
			var pt_l := V + Vector2(-d.y, d.x) * ht
			var pt_r := V + Vector2(d.y, -d.x) * ht
			var e: Dictionary = edges[he["ei"]]
			if he["start"]:
				e["u_left"] = pt_l
				e["u_right"] = pt_r
			else:
				e["v_right"] = pt_l
				e["v_left"] = pt_r
			builder.add_quad_box_uv(SLOT_WALL,
					Vector3(pt_l.x, 0.0, pt_l.y), Vector3(pt_r.x, 0.0, pt_r.y),
					Vector3(pt_r.x, H, pt_r.y), Vector3(pt_l.x, H, pt_l.y),
					Vector3(-d.x, 0.0, -d.y))
			continue

		var hub_ring := PackedVector2Array()
		for k in deg:
			var hc: Dictionary = list[k]
			var hn: Dictionary = list[(k + 1) % deg]
			var dc: Vector2 = hc["dir"]
			var dn: Vector2 = hn["dir"]
			var p1: Vector2 = V + Vector2(-dc.y, dc.x) * float(hc["ht"])
			var p2: Vector2 = V + Vector2(dn.y, -dn.x) * float(hn["ht"])
			var miter_limit := maxf(hc["ht"], hn["ht"]) * 2.5
			var hit: Variant = _intersect_lines(p1, dc, p2, dn)
			var miter: Vector2
			if hit != null:
				miter = hit as Vector2
				var off := miter - V
				var l := off.length()
				if l > miter_limit:
					miter = V + off * (miter_limit / l)
			else:
				miter = (p1 + p2) * 0.5
			hub_ring.append(miter)

			var ec: Dictionary = edges[hc["ei"]]
			if hc["start"]:
				ec["u_left"] = miter
			else:
				ec["v_right"] = miter
			var en: Dictionary = edges[hn["ei"]]
			if hn["start"]:
				en["u_right"] = miter
			else:
				en["v_left"] = miter

		if deg >= 3:
			for k in deg:
				var m0 := hub_ring[k]
				var m1 := hub_ring[(k + 1) % deg]
				builder.add_triangle_box_uv(SLOT_WALL,
						Vector3(V.x, H, V.y), Vector3(m0.x, H, m0.y), Vector3(m1.x, H, m1.y), Vector3.UP)
				if not generate_floor:
					builder.add_triangle_box_uv(SLOT_WALL,
							Vector3(V.x, 0.0, V.y), Vector3(m1.x, 0.0, m1.y), Vector3(m0.x, 0.0, m0.y), Vector3.DOWN)

	# 4. Collect enabled child ArchDoor nodes (Lite: floor-level Box doorways only)
	var door_nodes: Array[ArchDoor] = []
	for child in get_children():
		if child is ArchDoor and (child as ArchDoor).enabled:
			door_nodes.append(child as ArchDoor)

	# 5. Emit wall segments (with clean floor-level Box doorway openings & inner jambs)
	for e in edges:
		var U := nodes[e["u"]]
		var V := nodes[e["v"]]
		var seg_vec := V - U
		var seg_len := seg_vec.length()
		if seg_len < 1e-4:
			continue
		var dir := seg_vec / seg_len
		var n_left := Vector2(-dir.y, dir.x)
		var n_right := Vector2(dir.y, -dir.x)
		var ul: Vector2 = e["u_left"]
		var ur: Vector2 = e["u_right"]
		var vl: Vector2 = e["v_left"]
		var vr: Vector2 = e["v_right"]
		var thick: float = e["thick"]

		var hu := _get_height_at_point(U, H)
		var hv := _get_height_at_point(V, H)
		var min_wall_h := minf(hu, hv)

		var doors: Array = []
		for dn in door_nodes:
			var ct := dn.transform
			var c_pos := ct.origin
			var c_size := dn.size
			var rel := Vector2(c_pos.x, c_pos.z) - U
			var along := rel.dot(dir)
			var perp := absf(rel.dot(n_left))

			var ax_x := Vector2(ct.basis.x.x, ct.basis.x.z)
			var ax_z := Vector2(ct.basis.z.x, ct.basis.z.z)
			var scale_y := maxf(0.05, ct.basis.y.length())
			var half_w := 0.5 * (absf(ax_x.dot(dir)) * c_size.x + absf(ax_z.dot(dir)) * c_size.z)
			var half_d := 0.5 * (absf(ax_x.dot(n_left)) * c_size.x + absf(ax_z.dot(n_left)) * c_size.z)

			if perp > thick * 0.5 + half_d:
				continue
			var margin := minf(0.04, seg_len * 0.1)
			var u0 := along - half_w
			var u1 := along + half_w
			if u1 <= margin or u0 >= seg_len - margin:
				continue
			u0 = maxf(u0, margin)
			u1 = minf(u1, seg_len - margin)
			if u1 - u0 < 0.25:
				continue

			var door_h := clampf(c_size.y * scale_y, 0.5, min_wall_h - 0.04)
			var t0 := u0 / seg_len
			var t1 := u1 / seg_len
			doors.append({"t0": t0, "t1": t1, "y1": door_h})

		# Top face of wall segment (uses sloped hu / hv)
		builder.add_quad_box_uv(SLOT_WALL,
				Vector3(ul.x, hu, ul.y), Vector3(vl.x, hv, vl.y),
				Vector3(vr.x, hv, vr.y), Vector3(ur.x, hu, ur.y), Vector3.UP)

		if doors.is_empty():
			builder.add_quad_box_uv(SLOT_WALL,
					Vector3(ul.x, 0.0, ul.y), Vector3(vl.x, 0.0, vl.y),
					Vector3(vl.x, hv, vl.y), Vector3(ul.x, hu, ul.y), Vector3(n_left.x, 0.0, n_left.y))
			builder.add_quad_box_uv(SLOT_WALL,
					Vector3(vr.x, 0.0, vr.y), Vector3(ur.x, 0.0, ur.y),
					Vector3(ur.x, hu, ur.y), Vector3(vr.x, hv, vr.y), Vector3(n_right.x, 0.0, n_right.y))
			if not generate_floor:
				builder.add_quad_box_uv(SLOT_WALL,
						Vector3(ul.x, 0.0, ul.y), Vector3(ur.x, 0.0, ur.y),
						Vector3(vr.x, 0.0, vr.y), Vector3(vl.x, 0.0, vl.y), Vector3.DOWN)
			continue

		doors.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["t0"] < b["t0"])
		var wall_outer := PackedVector2Array([Vector2(0.0, 0.0)])
		var last_t1 := 0.0
		var active_doors: Array = []
		for d in doors:
			if d["t0"] <= last_t1 + 0.005:
				continue
			active_doors.append(d)
			wall_outer.append(Vector2(d["t0"], 0.0))
			wall_outer.append(Vector2(d["t0"], d["y1"]))
			wall_outer.append(Vector2(d["t1"], d["y1"]))
			wall_outer.append(Vector2(d["t1"], 0.0))
			last_t1 = d["t1"]
		wall_outer.append(Vector2(1.0, 0.0))
		wall_outer.append(Vector2(1.0, hv))
		wall_outer.append(Vector2(0.0, hu))

		var eval_left := func(ty: Vector2) -> Vector3:
			var p := ul.lerp(vl, ty.x)
			return Vector3(p.x, ty.y, p.y)
		var eval_right := func(ty: Vector2) -> Vector3:
			var p := ur.lerp(vr, ty.x)
			return Vector3(p.x, ty.y, p.y)

		var tri := ArchMeshBuilder.triangulate_polygon_with_holes(wall_outer, [])
		var tv: PackedVector2Array = tri["vertices"]
		var ti: PackedInt32Array = tri["indices"]
		var nl3 := Vector3(n_left.x, 0.0, n_left.y)
		var nr3 := Vector3(n_right.x, 0.0, n_right.y)
		for k in range(0, ti.size(), 3):
			var a := tv[ti[k]]
			var b := tv[ti[k + 1]]
			var c := tv[ti[k + 2]]
			builder.add_triangle_box_uv(SLOT_WALL, eval_left.call(a), eval_left.call(b), eval_left.call(c), nl3)
			builder.add_triangle_box_uv(SLOT_WALL, eval_right.call(a), eval_right.call(c), eval_right.call(b), nr3)

		# Door inner jambs (left jamb, header, right jamb)
		for d in active_doors:
			var chain := PackedVector2Array([
				Vector2(d["t0"], 0.0),
				Vector2(d["t0"], d["y1"]),
				Vector2(d["t1"], d["y1"]),
				Vector2(d["t1"], 0.0),
			])
			for k in range(0, chain.size() - 1):
				var p0 := chain[k]
				var p1 := chain[k + 1]
				var ed := p1 - p0
				var in_n := Vector3(dir.x * ed.y, -ed.x, dir.y * ed.y).normalized()
				builder.add_quad_box_uv(SLOT_JAMB,
						eval_left.call(p0), eval_right.call(p0), eval_right.call(p1), eval_left.call(p1), in_n)

	# 6. Apply mesh & collision directly on this MeshInstance3D
	mesh = builder.build_mesh()
	if generate_collision and is_instance_valid(_collision_shape):
		_collision_shape.shape = builder.build_collision_shape() if not builder.is_empty() else null

	update_gizmos()
	for child in get_children():
		if child is ArchTrim and (child as ArchTrim).follow_parent_floor_plan:
			(child as ArchTrim).request_rebuild()


func _get_height_at_point(pt: Vector2, default_h: float) -> float:
	if point_heights.is_empty():
		return default_h
	var limit := mini(outer_points.size(), point_heights.size())
	for i in limit:
		if outer_points[i].distance_to(pt) <= 0.08 and point_heights[i] > 0.1:
			return point_heights[i]
	return default_h


static func _find_or_add_node(nodes: PackedVector2Array, pt: Vector2) -> int:
	for i in nodes.size():
		if nodes[i].distance_to(pt) <= SNAP_TOL:
			return i
	nodes.append(pt)
	return nodes.size() - 1
