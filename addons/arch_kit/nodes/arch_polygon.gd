@tool
class_name ArchPolygon
extends MeshInstance3D

@export var outer_points: PackedVector2Array = PackedVector2Array([
	Vector2(-3.0, -3.0), Vector2(3.0, -3.0), Vector2(3.0, 3.0), Vector2(-3.0, 3.0)
]):
	set(v):
		outer_points = v
		request_rebuild()

## Optional interior hole outlines (e.g. stairwells, courtyards, skylights).
@export var holes: Array[PackedVector2Array] = []:
	set(v):
		holes = v
		request_rebuild()

@export_range(0.02, 10.0, 0.02) var thickness: float = 0.25:
	set(v):
		thickness = maxf(0.02, v)
		request_rebuild()

@export_range(0.0, 3.0, 0.05) var corner_bevel_radius: float = 0.0:
	set(v):
		corner_bevel_radius = maxf(0.0, v)
		request_rebuild()

@export_range(1, 12, 1) var corner_bevel_segments: int = 3:
	set(v):
		corner_bevel_segments = clampi(v, 1, 12)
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
			_static_body.name = "_ArchPolygonBody"
			add_child(_static_body, false, INTERNAL_MODE_FRONT)
			_collision_shape = CollisionShape3D.new()
			_collision_shape.name = "_ArchPolygonShape"
			_static_body.add_child(_collision_shape)
	elif is_instance_valid(_static_body):
		_static_body.queue_free()
		_static_body = null
		_collision_shape = null


func rebuild() -> void:
	_rebuild_queued = false
	if not is_inside_tree():
		return
	_ensure_collision_nodes()

	var builder := ArchMeshBuilder.new(uv_scale)
	var slot := builder.ensure_surface(0, material)

	var outer := ArchMeshBuilder.clean_polygon(outer_points, 0.01)
	if corner_bevel_radius > 0.001 and outer.size() >= 3:
		outer = ArchMeshBuilder.bevel_polygon_2d(outer, corner_bevel_radius, corner_bevel_segments)

	if outer.size() >= 3:
		var tri := ArchMeshBuilder.triangulate_polygon_with_holes(outer, holes)
		var tv: PackedVector2Array = tri["vertices"]
		var ti: PackedInt32Array = tri["indices"]
		for i in range(0, ti.size(), 3):
			var p0 := tv[ti[i]]
			var p1 := tv[ti[i + 1]]
			var p2 := tv[ti[i + 2]]
			builder.add_triangle_box_uv(slot,
					Vector3(p0.x, 0.0, p0.y), Vector3(p1.x, 0.0, p1.y), Vector3(p2.x, 0.0, p2.y), Vector3.UP)
			builder.add_triangle_box_uv(slot,
					Vector3(p0.x, -thickness, p0.y), Vector3(p2.x, -thickness, p2.y), Vector3(p1.x, -thickness, p1.y), Vector3.DOWN)

		# Outer side walls
		var ccw := ArchMeshBuilder.polygon_signed_area(outer) > 0.0
		for i in outer.size():
			var a := outer[i]
			var b := outer[(i + 1) % outer.size()]
			var d := (b - a).normalized()
			var out_n := Vector2(d.y, -d.x) if ccw else Vector2(-d.y, d.x)
			builder.add_quad_box_uv(slot,
					Vector3(a.x, -thickness, a.y), Vector3(b.x, -thickness, b.y),
					Vector3(b.x, 0.0, b.y), Vector3(a.x, 0.0, a.y),
					Vector3(out_n.x, 0.0, out_n.y))

		# Inner hole rim walls
		for raw_h in holes:
			var h := ArchMeshBuilder.clean_polygon(raw_h, 0.01)
			if h.size() < 3:
				continue
			var h_ccw := ArchMeshBuilder.polygon_signed_area(h) > 0.0
			for i in h.size():
				var a := h[i]
				var b := h[(i + 1) % h.size()]
				var d := (b - a).normalized()
				var in_n := Vector2(-d.y, d.x) if h_ccw else Vector2(d.y, -d.x)
				builder.add_quad_box_uv(slot,
						Vector3(a.x, -thickness, a.y), Vector3(b.x, -thickness, b.y),
						Vector3(b.x, 0.0, b.y), Vector3(a.x, 0.0, a.y),
						Vector3(in_n.x, 0.0, in_n.y))

	mesh = builder.build_mesh()
	if generate_collision and is_instance_valid(_collision_shape):
		_collision_shape.shape = builder.build_collision_shape() if not builder.is_empty() else null
	update_gizmos()
