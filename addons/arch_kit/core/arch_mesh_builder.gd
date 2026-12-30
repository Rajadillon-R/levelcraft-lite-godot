@tool
class_name ArchMeshBuilder
extends RefCounted

class SurfaceData:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var vert_map := {}
	var material: Material = null

var uv_scale: float = 1.0
var _surfaces: Array[SurfaceData] = []


func _init(p_uv_scale: float = 1.0) -> void:
	uv_scale = p_uv_scale if p_uv_scale > 0.0001 else 1.0


func ensure_surface(slot: int, mat: Material = null) -> int:
	slot = maxi(0, slot)
	while _surfaces.size() <= slot:
		_surfaces.append(SurfaceData.new())
	if mat != null:
		_surfaces[slot].material = mat
	return slot


static func project_box_uv(pos: Vector3, normal: Vector3, scale: float) -> Vector2:
	var ax := absf(normal.x)
	var ay := absf(normal.y)
	var az := absf(normal.z)
	if ay >= ax and ay >= az:
		return Vector2(pos.x, pos.z) * scale
	elif ax >= ay and ax >= az:
		return Vector2(pos.z, -pos.y) * scale
	return Vector2(pos.x, -pos.y) * scale


func _add_or_find_vertex(surf: SurfaceData, pos: Vector3, norm: Vector3, uv: Vector2) -> int:
	var key := "%d,%d,%d|%d,%d,%d|%d,%d" % [
		roundi(pos.x * 10000.0), roundi(pos.y * 10000.0), roundi(pos.z * 10000.0),
		roundi(norm.x * 1000.0), roundi(norm.y * 1000.0), roundi(norm.z * 1000.0),
		roundi(uv.x * 10000.0), roundi(uv.y * 10000.0)
	]
	if surf.vert_map.has(key):
		return surf.vert_map[key]
	var idx := surf.vertices.size()
	surf.vertices.append(pos)
	surf.normals.append(norm)
	surf.uvs.append(uv)
	surf.vert_map[key] = idx
	return idx


func add_triangle(slot: int, a: Vector3, b: Vector3, c: Vector3, desired_normal: Vector3,
		uv_a: Vector2, uv_b: Vector2, uv_c: Vector2) -> void:
	var geom_n := (c - a).cross(b - a) # Godot CW front-face normal
	if geom_n.length_squared() < 1e-10:
		return
	ensure_surface(slot)
	var surf := _surfaces[slot]
	var desired := desired_normal.normalized() if desired_normal.length_squared() > 1e-10 else geom_n.normalized()

	var ia := _add_or_find_vertex(surf, a, desired, uv_a)
	var ib := _add_or_find_vertex(surf, b, desired, uv_b)
	var ic := _add_or_find_vertex(surf, c, desired, uv_c)

	if geom_n.dot(desired) < 0.0:
		surf.indices.append(ia)
		surf.indices.append(ic)
		surf.indices.append(ib)
	else:
		surf.indices.append(ia)
		surf.indices.append(ib)
		surf.indices.append(ic)


func add_triangle_box_uv(slot: int, a: Vector3, b: Vector3, c: Vector3, desired_normal: Vector3) -> void:
	var n := desired_normal.normalized() if desired_normal.length_squared() > 1e-10 else (c - a).cross(b - a).normalized()
	add_triangle(slot, a, b, c, n,
			project_box_uv(a, n, uv_scale),
			project_box_uv(b, n, uv_scale),
			project_box_uv(c, n, uv_scale))


func add_quad_box_uv(slot: int, a: Vector3, b: Vector3, c: Vector3, d: Vector3, desired_normal: Vector3) -> void:
	add_triangle_box_uv(slot, a, b, c, desired_normal)
	add_triangle_box_uv(slot, a, c, d, desired_normal)


func add_quad(slot: int, a: Vector3, b: Vector3, c: Vector3, d: Vector3, desired_normal: Vector3,
		uv_a: Vector2, uv_b: Vector2, uv_c: Vector2, uv_d: Vector2) -> void:
	add_triangle(slot, a, b, c, desired_normal, uv_a, uv_b, uv_c)
	add_triangle(slot, a, c, d, desired_normal, uv_a, uv_c, uv_d)


func is_empty() -> bool:
	for surf in _surfaces:
		if not surf.indices.is_empty():
			return false
	return true


func build_single_surface_arrays() -> Array:
	var all_verts := PackedVector3Array()
	var all_norms := PackedVector3Array()
	var all_uvs := PackedVector2Array()
	var all_idx := PackedInt32Array()
	var vert_offset := 0
	for surf in _surfaces:
		if surf.indices.is_empty():
			continue
		all_verts.append_array(surf.vertices)
		all_norms.append_array(surf.normals)
		all_uvs.append_array(surf.uvs)
		for idx in surf.indices:
			all_idx.append(idx + vert_offset)
		vert_offset += surf.vertices.size()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = all_verts
	arrays[Mesh.ARRAY_NORMAL] = all_norms
	arrays[Mesh.ARRAY_TEX_UV] = all_uvs
	arrays[Mesh.ARRAY_INDEX] = all_idx
	return arrays


func build_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var surface_idx := 0
	for surf in _surfaces:
		if surf.indices.is_empty():
			continue
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = surf.vertices
		arrays[Mesh.ARRAY_NORMAL] = surf.normals
		arrays[Mesh.ARRAY_TEX_UV] = surf.uvs
		arrays[Mesh.ARRAY_INDEX] = surf.indices
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		if surf.material != null:
			mesh.surface_set_material(surface_idx, surf.material)
		surface_idx += 1
	return mesh


func build_collision_shape() -> ConcavePolygonShape3D:
	var total := 0
	for surf in _surfaces:
		total += surf.indices.size()
	var faces := PackedVector3Array()
	faces.resize(total)
	var offset := 0
	for surf in _surfaces:
		for idx in surf.indices:
			faces[offset] = surf.vertices[idx]
			offset += 1
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	return shape


# --- 2D Geometry Utilities ---

static func polygon_signed_area(poly: PackedVector2Array) -> float:
	var n := poly.size()
	if n < 3:
		return 0.0
	var area := 0.0
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		area += a.x * b.y - b.x * a.y
	return area * 0.5


static func clean_polygon(poly: PackedVector2Array, eps: float = 0.0001) -> PackedVector2Array:
	var out := PackedVector2Array()
	var eps_sq := eps * eps
	for pt in poly:
		if out.is_empty() or out[out.size() - 1].distance_squared_to(pt) > eps_sq:
			out.append(pt)
	while out.size() > 1 and out[0].distance_squared_to(out[out.size() - 1]) <= eps_sq:
		out.remove_at(out.size() - 1)
	# Remove strictly collinear intermediate vertices to keep polycount minimal.
	if out.size() >= 4:
		var simplified := PackedVector2Array()
		var n := out.size()
		for i in n:
			var prev := out[(i + n - 1) % n]
			var curr := out[i]
			var nxt := out[(i + 1) % n]
			var d1 := (curr - prev).normalized()
			var d2 := (nxt - curr).normalized()
			if absf(d1.x * d2.y - d1.y * d2.x) > 1e-4 or d1.dot(d2) < 0.0:
				simplified.append(curr)
		if simplified.size() >= 3:
			out = simplified
	return out


static func _cross_2d(a: Vector2, b: Vector2, c: Vector2) -> float:
	return (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)


static func _point_in_triangle_strict(p: Vector2, a: Vector2, b: Vector2, c: Vector2) -> bool:
	if p.distance_squared_to(a) < 1e-10 or p.distance_squared_to(b) < 1e-10 or p.distance_squared_to(c) < 1e-10:
		return false
	var eps := -1e-6
	return _cross_2d(a, b, p) >= eps and _cross_2d(b, c, p) >= eps and _cross_2d(c, a, p) >= eps


static func bevel_polygon_2d(poly: PackedVector2Array, radius: float, segments: int) -> PackedVector2Array:
	var n := poly.size()
	if n < 3 or radius <= 0.001 or segments < 1:
		return poly
	var out := PackedVector2Array()
	for i in n:
		var prev := poly[(i - 1 + n) % n]
		var curr := poly[i]
		var nxt := poly[(i + 1) % n]
		var v1 := prev - curr
		var v2 := nxt - curr
		var l1 := v1.length()
		var l2 := v2.length()
		if l1 < 1e-4 or l2 < 1e-4:
			out.append(curr)
			continue
		var d1 := v1 / l1
		var d2 := v2 / l2
		var r := minf(radius, minf(l1, l2) * 0.45)
		var p_start := curr + d1 * r
		var p_end := curr + d2 * r
		if segments == 1:
			out.append(p_start)
			out.append(p_end)
		else:
			for s in range(0, segments + 1):
				var t := float(s) / float(segments)
				var u := 1.0 - t
				# Quadratic Bezier corner rounding
				out.append(p_start * (u * u) + curr * (2.0 * u * t) + p_end * (t * t))
	return clean_polygon(out, 0.001)


static func bevel_path_3d(pts: PackedVector3Array, is_closed: bool, radius: float, segments: int) -> PackedVector3Array:
	var n := pts.size()
	if n < 3 or radius <= 0.001 or segments < 1:
		return pts
	var out := PackedVector3Array()
	for i in n:
		if not is_closed and (i == 0 or i == n - 1):
			out.append(pts[i])
			continue
		var prev := pts[(i - 1 + n) % n]
		var curr := pts[i]
		var nxt := pts[(i + 1) % n]
		var v1 := prev - curr
		var v2 := nxt - curr
		var l1 := v1.length()
		var l2 := v2.length()
		if l1 < 1e-4 or l2 < 1e-4:
			out.append(curr)
			continue
		var d1 := v1 / l1
		var d2 := v2 / l2
		# Skip nearly straight corners
		if d1.dot(d2) < -0.999:
			out.append(curr)
			continue
		var r := minf(radius, minf(l1, l2) * 0.48)
		var p_start := curr + d1 * r
		var p_end := curr + d2 * r
		for s in range(0, segments + 1):
			var t := float(s) / float(segments)
			var u := 1.0 - t
			var p := p_start * (u * u) + curr * (2.0 * u * t) + p_end * (t * t)
			if out.is_empty() or out[out.size() - 1].distance_squared_to(p) > 1e-6:
				out.append(p)
	return out


const _CLIP_SCALE: float = 1000.0


static func _scale_poly(p: PackedVector2Array, k: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(p.size())
	for i in p.size():
		out[i] = p[i] * k
	return out


static func _poly_bounds(p: PackedVector2Array) -> Rect2:
	var mn := p[0]
	var mx := p[0]
	for v in p:
		mn.x = minf(mn.x, v.x)
		mn.y = minf(mn.y, v.y)
		mx.x = maxf(mx.x, v.x)
		mx.y = maxf(mx.y, v.y)
	return Rect2(mn, mx - mn)


static func _split_and_clip_hole(pieces: Array[PackedVector2Array], hole: PackedVector2Array, depth: int = 0) -> Array[PackedVector2Array]:
	var hb := _poly_bounds(hole)
	var out: Array[PackedVector2Array] = []
	for p in pieces:
		if p.size() < 3:
			continue
		var pb := _poly_bounds(p)
		if not pb.intersects(hb.grow(1.0)):
			out.append(p)
			continue
		var clipped := Geometry2D.clip_polygons(p, hole)
		var outer_res: Array[PackedVector2Array] = []
		var cw_holes: Array[PackedVector2Array] = []
		for c in clipped:
			if c.size() < 3:
				continue
			if Geometry2D.is_polygon_clockwise(c):
				cw_holes.append(c)
			elif absf(polygon_signed_area(c)) > 1e-2:
				outer_res.append(c)
		if cw_holes.is_empty():
			out.append_array(outer_res)
		elif depth < 10:
			var target_b := _poly_bounds(cw_holes[0])
			var pad := maxf(100.0, maxf(pb.size.x, pb.size.y) * 0.25)
			var box_a: PackedVector2Array
			var box_b: PackedVector2Array
			if depth % 2 == 0:
				var cx := target_b.position.x + target_b.size.x * 0.5
				box_a = PackedVector2Array([
					Vector2(pb.position.x - pad, pb.position.y - pad),
					Vector2(cx, pb.position.y - pad),
					Vector2(cx, pb.end.y + pad),
					Vector2(pb.position.x - pad, pb.end.y + pad),
				])
				box_b = PackedVector2Array([
					Vector2(cx, pb.position.y - pad),
					Vector2(pb.end.x + pad, pb.position.y - pad),
					Vector2(pb.end.x + pad, pb.end.y + pad),
					Vector2(cx, pb.end.y + pad),
				])
			else:
				var cy := target_b.position.y + target_b.size.y * 0.5
				box_a = PackedVector2Array([
					Vector2(pb.position.x - pad, pb.position.y - pad),
					Vector2(pb.end.x + pad, pb.position.y - pad),
					Vector2(pb.end.x + pad, cy),
					Vector2(pb.position.x - pad, cy),
				])
				box_b = PackedVector2Array([
					Vector2(pb.position.x - pad, cy),
					Vector2(pb.end.x + pad, cy),
					Vector2(pb.end.x + pad, pb.end.y + pad),
					Vector2(pb.position.x - pad, pb.end.y + pad),
				])
			var halves: Array[PackedVector2Array] = []
			for hpoly in Geometry2D.intersect_polygons(p, box_a):
				if hpoly.size() >= 3 and not Geometry2D.is_polygon_clockwise(hpoly) and absf(polygon_signed_area(hpoly)) > 1e-2:
					halves.append(hpoly)
			for hpoly in Geometry2D.intersect_polygons(p, box_b):
				if hpoly.size() >= 3 and not Geometry2D.is_polygon_clockwise(hpoly) and absf(polygon_signed_area(hpoly)) > 1e-2:
					halves.append(hpoly)
			out.append_array(_split_and_clip_hole(halves, hole, depth + 1))
		else:
			out.append_array(outer_res)
	return out


static func triangulate_polygon_with_holes(outer: PackedVector2Array, holes: Array) -> Dictionary:
	var poly := clean_polygon(outer)
	if poly.size() < 3:
		return {"vertices": PackedVector2Array(), "indices": PackedInt32Array()}
	if polygon_signed_area(poly) < 0.0:
		poly.reverse()

	if holes.is_empty():
		var direct := Geometry2D.triangulate_polygon(poly)
		return {"vertices": poly, "indices": direct}

	# Use Godot's native C++ Clipper2 boolean slicing so aligned windows, stacked openings,
	# curved arches, circles, and stairwell cutouts NEVER fail triangulation or drop holes.
	var pieces: Array[PackedVector2Array] = [_scale_poly(poly, _CLIP_SCALE)]
	for raw_h in holes:
		var h := clean_polygon(raw_h)
		if h.size() < 3:
			continue
		if polygon_signed_area(h) < 0.0:
			h.reverse()
		pieces = _split_and_clip_hole(pieces, _scale_poly(h, _CLIP_SCALE), 0)

	var all_verts := PackedVector2Array()
	var all_idx := PackedInt32Array()
	var inv_s := 1.0 / _CLIP_SCALE
	for piece in pieces:
		var unscaled := clean_polygon(_scale_poly(piece, inv_s), 1e-5)
		if unscaled.size() < 3:
			continue
		if polygon_signed_area(unscaled) < 0.0:
			unscaled.reverse()
		var tri := Geometry2D.triangulate_polygon(unscaled)
		if tri.is_empty():
			continue
		var base := all_verts.size()
		all_verts.append_array(unscaled)
		for k in range(0, tri.size(), 3):
			var i0 := tri[k]
			var i1 := tri[k + 1]
			var i2 := tri[k + 2]
			var a := unscaled[i0]
			var b := unscaled[i1]
			var c := unscaled[i2]
			if (b - a).cross(c - a) < 0.0:
				var tmp := i1
				i1 = i2
				i2 = tmp
			all_idx.append(base + i0)
			all_idx.append(base + i1)
			all_idx.append(base + i2)

	return {"vertices": all_verts, "indices": all_idx}
