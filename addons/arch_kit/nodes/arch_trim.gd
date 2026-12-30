@tool
class_name ArchTrim
extends MeshInstance3D

enum ProfilePreset {
	BASEBOARD = 0,
	CROWN = 1,
	BEVEL = 2,
	QUARTER_ROUND = 3,
	CUSTOM = 4,
}

@export var follow_parent_floor_plan: bool = false:
	set(v):
		follow_parent_floor_plan = v
		request_rebuild()

@export_range(-5.0, 20.0, 0.05) var follow_height_offset: float = 0.0:
	set(v):
		follow_height_offset = v
		request_rebuild()

@export_group("Path")
@export var points: PackedVector3Array = PackedVector3Array([Vector3(-2.0, 0.0, 0.0), Vector3(2.0, 0.0, 0.0)]):
	set(v):
		points = v
		request_rebuild()

@export var closed: bool = false:
	set(v):
		closed = v
		request_rebuild()

@export_group("Profile")
@export var profile_preset: ProfilePreset = ProfilePreset.BASEBOARD:
	set(v):
		profile_preset = v
		request_rebuild()

@export var custom_profile: PackedVector2Array = PackedVector2Array():
	set(v):
		custom_profile = v
		request_rebuild()

@export_range(0.01, 2.0, 0.005) var profile_width: float = 0.08:
	set(v):
		profile_width = maxf(0.01, v)
		request_rebuild()

@export_range(0.01, 2.0, 0.005) var profile_height: float = 0.14:
	set(v):
		profile_height = maxf(0.01, v)
		request_rebuild()

@export var flip_profile: bool = false:
	set(v):
		flip_profile = v
		request_rebuild()

@export_range(0.05, 10.0, 0.05) var uv_scale: float = 1.0:
	set(v):
		uv_scale = maxf(0.01, v)
		request_rebuild()

@export var generate_collision: bool = false:
	set(v):
		generate_collision = v
		request_rebuild()

@export var material: Material:
	set(v):
		material = v
		request_rebuild()

var _static_body: StaticBody3D = null
var _collision_shape: CollisionShape3D = null
var _rebuild_queued := false


func _ready() -> void:
	rebuild()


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
			_static_body.name = "_ArchTrimBody"
			add_child(_static_body, false, INTERNAL_MODE_FRONT)
			_collision_shape = CollisionShape3D.new()
			_collision_shape.name = "_ArchTrimShape"
			_static_body.add_child(_collision_shape)
	elif is_instance_valid(_static_body):
		_static_body.queue_free()
		_static_body = null
		_collision_shape = null


func _build_profile() -> PackedVector2Array:
	var w := profile_width
	var h := profile_height
	var prof := PackedVector2Array()
	match profile_preset:
		ProfilePreset.BASEBOARD:
			prof = PackedVector2Array([
				Vector2(0, 0), Vector2(w, 0), Vector2(w, h * 0.65),
				Vector2(w * 0.55, h * 0.85), Vector2(w * 0.35, h), Vector2(0, h)
			])
		ProfilePreset.CROWN:
			prof = PackedVector2Array([
				Vector2(0, -h), Vector2(w * 0.3, -h), Vector2(w * 0.5, -h * 0.65),
				Vector2(w * 0.85, -h * 0.35), Vector2(w, 0), Vector2(0, 0)
			])
		ProfilePreset.BEVEL:
			prof = PackedVector2Array([
				Vector2(0, 0), Vector2(w, 0), Vector2(w, h * 0.7), Vector2(w * 0.7, h), Vector2(0, h)
			])
		ProfilePreset.QUARTER_ROUND:
			prof.append(Vector2.ZERO)
			for i in range(0, 9):
				var a := float(i) / 8.0 * (PI * 0.5)
				prof.append(Vector2(cos(a) * w, sin(a) * h))
		ProfilePreset.CUSTOM:
			for p in custom_profile:
				prof.append(Vector2(p.x * w, p.y * h))
			if prof.size() < 3:
				prof = PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, h), Vector2(0, h)])

	if flip_profile:
		for i in prof.size():
			prof[i] = Vector2(-prof[i].x, prof[i].y)
		prof.reverse()
	return prof


func _sweep_polyline(builder: ArchMeshBuilder, slot: int, raw_path: PackedVector3Array, is_closed: bool, prof: PackedVector2Array) -> void:
	var path := PackedVector3Array()
	for pt in raw_path:
		if path.is_empty() or path[path.size() - 1].distance_squared_to(pt) > 1e-6:
			path.append(pt)
	var n := path.size()
	var pn := prof.size()
	if n < 2 or pn < 3:
		return

	var right_dirs := PackedVector3Array()
	var up_dirs := PackedVector3Array()
	var miter_scales := PackedFloat32Array()
	var cum_len := PackedFloat32Array()
	right_dirs.resize(n)
	up_dirs.resize(n)
	miter_scales.resize(n)
	cum_len.resize(n)
	cum_len[0] = 0.0
	for i in range(1, n):
		cum_len[i] = cum_len[i - 1] + path[i].distance_to(path[i - 1])

	var horiz_dir := func(a: Vector3, b: Vector3) -> Vector3:
		var d := Vector3(b.x - a.x, 0.0, b.z - a.z)
		return d.normalized() if d.length_squared() > 1e-8 else Vector3.RIGHT

	for i in n:
		var has_prev := i > 0 or is_closed
		var has_next := i + 1 < n or is_closed
		var prev_d: Vector3 = horiz_dir.call(path[(i - 1 + n) % n], path[i]) if has_prev else Vector3.ZERO
		var next_d: Vector3 = horiz_dir.call(path[i], path[(i + 1) % n]) if has_next else Vector3.ZERO
		up_dirs[i] = Vector3.UP
		miter_scales[i] = 1.0
		if has_prev and has_next:
			var r0: Vector3 = prev_d.cross(Vector3.UP).normalized()
			var r1: Vector3 = next_d.cross(Vector3.UP).normalized()
			var miter: Vector3 = r0 + r1
			if miter.length_squared() < 1e-6:
				right_dirs[i] = r0
			else:
				miter = miter.normalized()
				right_dirs[i] = miter
				miter_scales[i] = minf(2.5, 1.0 / maxf(0.35, miter.dot(r0)))
		elif has_next:
			right_dirs[i] = next_d.cross(Vector3.UP).normalized()
		else:
			right_dirs[i] = prev_d.cross(Vector3.UP).normalized()

	var eval_pt := func(idx: int, pi: int) -> Vector3:
		var pr := prof[pi]
		return path[idx] + right_dirs[idx] * (pr.x * miter_scales[idx]) + up_dirs[idx] * pr.y

	var prof_u := PackedFloat32Array()
	prof_u.resize(pn + 1)
	prof_u[0] = 0.0
	for k in pn:
		prof_u[k + 1] = prof_u[k] + prof[k].distance_to(prof[(k + 1) % pn])

	var seg_count := n if is_closed else (n - 1)
	var total_len := (cum_len[n - 1] + path[n - 1].distance_to(path[0])) if is_closed else cum_len[n - 1]

	for s in seg_count:
		var i0 := s
		var i1 := (s + 1) % n
		var v0 := cum_len[i0] * uv_scale
		var v1 := (total_len if i1 == 0 else cum_len[i1]) * uv_scale
		var sr_sum := right_dirs[i0] + right_dirs[i1]
		var seg_right := sr_sum.normalized() if sr_sum.length_squared() > 1e-6 else right_dirs[i0]
		var su_sum := up_dirs[i0] + up_dirs[i1]
		var seg_up := su_sum.normalized() if su_sum.length_squared() > 1e-6 else up_dirs[i0]

		for k in pn:
			var kn := (k + 1) % pn
			var pe := prof[kn] - prof[k]
			var out_n := (seg_right * pe.y + seg_up * (-pe.x)).normalized()
			var u0 := prof_u[k] * uv_scale
			var u1 := prof_u[k + 1] * uv_scale
			builder.add_quad(slot,
					eval_pt.call(i0, k), eval_pt.call(i1, k), eval_pt.call(i1, kn), eval_pt.call(i0, kn),
					out_n, Vector2(v0, u0), Vector2(v1, u0), Vector2(v1, u1), Vector2(v0, u1))

	if not is_closed and pn >= 3:
		var start_n := -(path[1] - path[0]).normalized()
		var end_n := (path[n - 1] - path[n - 2]).normalized()
		for k in range(1, pn - 1):
			builder.add_triangle_box_uv(slot, eval_pt.call(0, 0), eval_pt.call(0, k + 1), eval_pt.call(0, k), start_n)
			builder.add_triangle_box_uv(slot, eval_pt.call(n - 1, 0), eval_pt.call(n - 1, k), eval_pt.call(n - 1, k + 1), end_n)


func rebuild() -> void:
	_rebuild_queued = false
	if not is_inside_tree():
		return
	_ensure_collision_nodes()

	var builder := ArchMeshBuilder.new(uv_scale)
	var mat := material
	var parent_fp := get_parent() as ArchFloorPlan
	if mat == null and parent_fp != null and parent_fp.style != null:
		mat = parent_fp.style.trim_material
	var slot := builder.ensure_surface(0, mat)
	var prof := _build_profile()

	if follow_parent_floor_plan and parent_fp != null:
		var clean := ArchMeshBuilder.clean_polygon(parent_fp.outer_points, 0.01)
		if clean.size() >= 3:
			if ArchMeshBuilder.polygon_signed_area(clean) < 0.0:
				clean.reverse()
			var inset := parent_fp.get_effective_wall_thickness() * 0.5
			var loop_pts := PackedVector3Array()
			var n := clean.size()
			for i in n:
				var prev := clean[(i + n - 1) % n]
				var curr := clean[i]
				var nxt := clean[(i + 1) % n]
				var d0 := (curr - prev).normalized()
				var d1 := (nxt - curr).normalized()
				var in0 := Vector2(-d0.y, d0.x)
				var in1 := Vector2(-d1.y, d1.x)
				var bis := in0 + in1
				var pt := curr
				if bis.length_squared() > 1e-6:
					bis = bis.normalized()
					pt = curr + bis * (inset / maxf(0.4, bis.dot(in0)))
				loop_pts.append(Vector3(pt.x, follow_height_offset, pt.y))
			_sweep_polyline(builder, slot, loop_pts, true, prof)
	else:
		_sweep_polyline(builder, slot, points, closed, prof)

	mesh = builder.build_mesh()
	if generate_collision and is_instance_valid(_collision_shape):
		_collision_shape.shape = builder.build_collision_shape() if not builder.is_empty() else null
	update_gizmos()
