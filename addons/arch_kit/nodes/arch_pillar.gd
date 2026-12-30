@tool
class_name ArchPillar
extends MeshInstance3D

enum PillarPreset {
	CLASSIC_COLUMN = 0,
	MODERN_ROUND = 1,
	OCTAGONAL = 2,
	TAPERED = 3,
	PEDESTAL = 4,
	CUSTOM = 5,
}

@export var preset: PillarPreset = PillarPreset.CLASSIC_COLUMN:
	set(v):
		preset = v
		request_rebuild()

@export_range(0.3, 25.0, 0.05) var height: float = 3.0:
	set(v):
		height = maxf(0.3, v)
		request_rebuild()

@export_range(0.08, 5.0, 0.02) var radius: float = 0.25:
	set(v):
		radius = maxf(0.08, v)
		request_rebuild()

@export_range(4, 48, 1) var radial_segments: int = 16:
	set(v):
		radial_segments = clampi(v, 4, 48)
		request_rebuild()

## Normalized (radius_multiplier, height_fraction [0..1]) pairs for CUSTOM preset.
@export var custom_profile: PackedVector2Array = PackedVector2Array([
	Vector2(1.3, 0.0), Vector2(1.3, 0.1), Vector2(1.0, 0.15),
	Vector2(0.95, 0.85), Vector2(1.3, 0.9), Vector2(1.3, 1.0)
]):
	set(v):
		custom_profile = v
		request_rebuild()

@export var generate_collision: bool = true:
	set(v):
		generate_collision = v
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
			_static_body.name = "_ArchPillarBody"
			add_child(_static_body, false, INTERNAL_MODE_FRONT)
			_collision_shape = CollisionShape3D.new()
			_collision_shape.name = "_ArchPillarShape"
			_static_body.add_child(_collision_shape)
	elif is_instance_valid(_static_body):
		_static_body.queue_free()
		_static_body = null
		_collision_shape = null


func _get_profile() -> PackedVector2Array:
	var r := radius
	var H := height
	var base_h := minf(0.28, H * 0.12)
	var cap_h := minf(0.24, H * 0.10)
	match preset:
		PillarPreset.CLASSIC_COLUMN:
			return PackedVector2Array([
				Vector2(r * 1.4, 0.0),
				Vector2(r * 1.4, base_h * 0.55),
				Vector2(r * 1.2, base_h * 0.75),
				Vector2(r * 1.0, base_h),
				Vector2(r * 0.92, H - cap_h),
				Vector2(r * 1.15, H - cap_h * 0.6),
				Vector2(r * 1.4, H - cap_h * 0.35),
				Vector2(r * 1.4, H),
			])
		PillarPreset.MODERN_ROUND, PillarPreset.OCTAGONAL:
			return PackedVector2Array([Vector2(r, 0.0), Vector2(r, H)])
		PillarPreset.TAPERED:
			return PackedVector2Array([Vector2(r * 1.15, 0.0), Vector2(r * 0.78, H)])
		PillarPreset.PEDESTAL:
			return PackedVector2Array([
				Vector2(r * 1.5, 0.0), Vector2(r * 1.5, H * 0.2),
				Vector2(r * 1.0, H * 0.25), Vector2(r * 1.0, H * 0.8),
				Vector2(r * 1.45, H * 0.85), Vector2(r * 1.45, H)
			])
		PillarPreset.CUSTOM:
			var out := PackedVector2Array()
			for p in custom_profile:
				out.append(Vector2(maxf(0.01, p.x * r), clampf(p.y, 0.0, 1.0) * H))
			return out if out.size() >= 2 else PackedVector2Array([Vector2(r, 0.0), Vector2(r, H)])
	return PackedVector2Array([Vector2(r, 0.0), Vector2(r, H)])


func rebuild() -> void:
	_rebuild_queued = false
	if not is_inside_tree():
		return
	_ensure_collision_nodes()

	var builder := ArchMeshBuilder.new(uv_scale)
	var slot := builder.ensure_surface(0, material)
	var prof := _get_profile()
	var segs := 8 if preset == PillarPreset.OCTAGONAL else radial_segments

	for k in range(0, prof.size() - 1):
		var r0 := prof[k].x
		var y0 := prof[k].y
		var r1 := prof[k + 1].x
		var y1 := prof[k + 1].y
		var dy := y1 - y0
		var dr := r1 - r0
		for i in segs:
			var a0 := float(i) / float(segs) * TAU
			var a1 := float(i + 1) / float(segs) * TAU
			var ca0 := cos(a0); var sa0 := sin(a0)
			var ca1 := cos(a1); var sa1 := sin(a1)
			var p00 := Vector3(ca0 * r0, y0, sa0 * r0)
			var p10 := Vector3(ca1 * r0, y0, sa1 * r0)
			var p11 := Vector3(ca1 * r1, y1, sa1 * r1)
			var p01 := Vector3(ca0 * r1, y1, sa0 * r1)
			var am := (a0 + a1) * 0.5
			var n := Vector3(cos(am) * dy, -dr, sin(am) * dy).normalized()
			if n.length_squared() < 1e-6:
				n = Vector3(cos(am), 0.0, sin(am))
			builder.add_quad_box_uv(slot, p00, p10, p11, p01, n)

	# Top & bottom caps
	var r_bot := prof[0].x
	var y_bot := prof[0].y
	var r_top := prof[prof.size() - 1].x
	var y_top := prof[prof.size() - 1].y
	for i in segs:
		var a0 := float(i) / float(segs) * TAU
		var a1 := float(i + 1) / float(segs) * TAU
		builder.add_triangle_box_uv(slot,
				Vector3(0.0, y_top, 0.0),
				Vector3(cos(a0) * r_top, y_top, sin(a0) * r_top),
				Vector3(cos(a1) * r_top, y_top, sin(a1) * r_top), Vector3.UP)
		builder.add_triangle_box_uv(slot,
				Vector3(0.0, y_bot, 0.0),
				Vector3(cos(a1) * r_bot, y_bot, sin(a1) * r_bot),
				Vector3(cos(a0) * r_bot, y_bot, sin(a0) * r_bot), Vector3.DOWN)

	mesh = builder.build_mesh()
	if generate_collision and is_instance_valid(_collision_shape):
		_collision_shape.shape = builder.build_collision_shape() if not builder.is_empty() else null
	update_gizmos()
