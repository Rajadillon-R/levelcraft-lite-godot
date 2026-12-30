@tool
class_name ArchStairs
extends MeshInstance3D

## LevelCraft Lite Stairs: non-destructive Straight Stairs with auto step count & smooth ramp collision.
## (3D Spline Winding Stairs & Floating Open Spiral Stairs are in LevelCraft Pro -> tamilbrothers.dev)

@export_range(0.4, 10.0, 0.05) var width: float = 1.6:
	set(v):
		width = maxf(0.4, v)
		request_rebuild()

@export_range(0.2, 20.0, 0.05) var total_height: float = 3.0:
	set(v):
		total_height = maxf(0.2, v)
		request_rebuild()

@export_range(0.5, 30.0, 0.05) var total_length: float = 4.0:
	set(v):
		total_length = maxf(0.5, v)
		request_rebuild()

@export var auto_step_count: bool = true:
	set(v):
		auto_step_count = v
		request_rebuild()

@export_range(0.08, 0.45, 0.01) var target_step_height: float = 0.18:
	set(v):
		target_step_height = maxf(0.08, v)
		request_rebuild()

@export_range(2, 120, 1) var step_count: int = 16:
	set(v):
		step_count = clampi(v, 2, 120)
		request_rebuild()

@export var solid_underside: bool = false:
	set(v):
		solid_underside = v
		request_rebuild()

@export_range(0.05, 1.5, 0.02) var underside_thickness: float = 0.30:
	set(v):
		underside_thickness = maxf(0.05, v)
		request_rebuild()

@export_group("Collision & Appearance")
@export var generate_collision: bool = true:
	set(v):
		generate_collision = v
		request_rebuild()

@export var smooth_ramp_collision: bool = true:
	set(v):
		smooth_ramp_collision = v
		request_rebuild()

@export_range(0.05, 10.0, 0.05) var uv_scale: float = 1.0:
	set(v):
		uv_scale = maxf(0.01, v)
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


func get_effective_steps_for_height(h: float) -> int:
	if auto_step_count:
		return clampi(roundi(absf(h) / maxf(0.08, target_step_height)), 2, 120)
	return step_count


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
			_static_body.name = "_ArchStairsBody"
			add_child(_static_body, false, INTERNAL_MODE_FRONT)
			_collision_shape = CollisionShape3D.new()
			_collision_shape.name = "_ArchStairsShape"
			_static_body.add_child(_collision_shape)
	elif is_instance_valid(_static_body):
		_static_body.queue_free()
		_static_body = null
		_collision_shape = null


static func _build_straight_flight(builder: ArchMeshBuilder, col_builder: ArchMeshBuilder, slot: int,
		start: Vector3, right: Vector3, fwd: Vector3, w: float, length: float,
		y_start: float, height: float, steps: int, solid: bool, thick: float, smooth_col: bool) -> void:
	if steps < 1 or length <= 1e-4:
		return
	var r_vec := right * w
	var tread := length / float(steps)
	var riser := height / float(steps)

	if solid:
		for i in steps:
			var d0 := tread * float(i)
			var d1 := tread * float(i + 1)
			var y_prev := 0.0 if i == 0 else (y_start + riser * float(i))
			var y_top := y_start + riser * float(i + 1)
			var f0 := start + fwd * d0
			var f1 := start + fwd * d1
			builder.add_quad_box_uv(slot,
					f0 + Vector3.UP * y_prev, f0 + r_vec + Vector3.UP * y_prev,
					f0 + r_vec + Vector3.UP * y_top, f0 + Vector3.UP * y_top, -fwd)
			builder.add_quad_box_uv(slot,
					f0 + Vector3.UP * y_top, f0 + r_vec + Vector3.UP * y_top,
					f1 + r_vec + Vector3.UP * y_top, f1 + Vector3.UP * y_top, Vector3.UP)
			builder.add_quad_box_uv(slot, f1, f0, f0 + Vector3.UP * y_top, f1 + Vector3.UP * y_top, -right)
			builder.add_quad_box_uv(slot, f0 + r_vec, f1 + r_vec, f1 + r_vec + Vector3.UP * y_top, f0 + r_vec + Vector3.UP * y_top, right)
		var back_o := start + fwd * length
		var y_end := y_start + height
		builder.add_quad_box_uv(slot, back_o + r_vec, back_o, back_o + Vector3.UP * y_end, back_o + r_vec + Vector3.UP * y_end, fwd)
		builder.add_quad_box_uv(slot, start, back_o, back_o + r_vec, start + r_vec, Vector3.DOWN)
	else:
		var slope_drop := maxf(0.06, thick)
		for i in steps:
			var d0 := tread * float(i)
			var d1 := tread * float(i + 1)
			var y_prev := y_start + riser * float(i)
			var y_top := y_start + riser * float(i + 1)
			var yb0 := y_start if i == 0 else maxf(y_start, y_prev - slope_drop)
			var yb1 := maxf(y_start, y_top - slope_drop)
			var f0 := start + fwd * d0
			var f1 := start + fwd * d1
			builder.add_quad_box_uv(slot,
					f0 + Vector3.UP * y_prev, f0 + r_vec + Vector3.UP * y_prev,
					f0 + r_vec + Vector3.UP * y_top, f0 + Vector3.UP * y_top, -fwd)
			builder.add_quad_box_uv(slot,
					f0 + Vector3.UP * y_top, f0 + r_vec + Vector3.UP * y_top,
					f1 + r_vec + Vector3.UP * y_top, f1 + Vector3.UP * y_top, Vector3.UP)
			var under_n := (f1 + Vector3.UP * yb1 - (f0 + Vector3.UP * yb0)).cross(-r_vec).normalized()
			if under_n.y > 0.0:
				under_n = -under_n
			builder.add_quad_box_uv(slot,
					f0 + Vector3.UP * yb0, f1 + Vector3.UP * yb1,
					f1 + r_vec + Vector3.UP * yb1, f0 + r_vec + Vector3.UP * yb0, under_n)
			builder.add_quad_box_uv(slot,
					f1 + Vector3.UP * yb1, f0 + Vector3.UP * yb0,
					f0 + Vector3.UP * y_top, f1 + Vector3.UP * y_top, -right)
			builder.add_quad_box_uv(slot,
					f0 + r_vec + Vector3.UP * yb0, f1 + r_vec + Vector3.UP * yb1,
					f1 + r_vec + Vector3.UP * y_top, f0 + r_vec + Vector3.UP * y_top, right)
		var back_o := start + fwd * length
		var y_end := y_start + height
		var yb_end := maxf(y_start, y_end - slope_drop)
		builder.add_quad_box_uv(slot,
				back_o + r_vec + Vector3.UP * yb_end, back_o + Vector3.UP * yb_end,
				back_o + Vector3.UP * y_end, back_o + r_vec + Vector3.UP * y_end, fwd)

	if smooth_col:
		var p0 := start + Vector3.UP * y_start
		var p1 := p0 + r_vec
		var p2 := start + fwd * length + r_vec + Vector3.UP * (y_start + height)
		var p3 := start + fwd * length + Vector3.UP * (y_start + height)
		var ramp_n := (p2 - p0).cross(p1 - p0).normalized()
		if ramp_n.y < 0.0:
			ramp_n = -ramp_n
		col_builder.add_quad_box_uv(0, p0, p1, p2, p3, ramp_n)


func rebuild() -> void:
	_rebuild_queued = false
	if not is_inside_tree():
		return
	_ensure_collision_nodes()

	var builder := ArchMeshBuilder.new(uv_scale)
	var col_builder := ArchMeshBuilder.new(uv_scale)
	var slot := builder.ensure_surface(0, material)
	var eff_steps := get_effective_steps_for_height(total_height)

	_build_straight_flight(builder, col_builder, slot,
			Vector3(-width * 0.5, 0.0, 0.0), Vector3.RIGHT, Vector3.FORWARD,
			width, total_length, 0.0, total_height, eff_steps, solid_underside, underside_thickness, smooth_ramp_collision)

	mesh = builder.build_mesh()
	if generate_collision and is_instance_valid(_collision_shape):
		var col_src := col_builder if (smooth_ramp_collision and not col_builder.is_empty()) else builder
		_collision_shape.shape = col_src.build_collision_shape() if not col_src.is_empty() else null
	update_gizmos()
