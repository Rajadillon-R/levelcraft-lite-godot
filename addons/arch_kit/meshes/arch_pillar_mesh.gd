@tool
class_name ArchPillarMesh
extends PrimitiveMesh

@export var preset: ArchPillar.PillarPreset = ArchPillar.PillarPreset.CLASSIC_COLUMN:
	set(v):
		preset = v
		request_update()

@export_range(0.3, 25.0, 0.05) var height: float = 3.0:
	set(v):
		height = maxf(0.3, v)
		request_update()

@export_range(0.08, 5.0, 0.02) var radius: float = 0.25:
	set(v):
		radius = maxf(0.08, v)
		request_update()

@export_range(4, 48, 1) var radial_segments: int = 16:
	set(v):
		radial_segments = clampi(v, 4, 48)
		request_update()


func _create_mesh_array() -> Array:
	var b := ArchMeshBuilder.new(1.0)
	var r := radius
	var H := height
	var base_h := minf(0.28, H * 0.12)
	var cap_h := minf(0.24, H * 0.10)
	var prof := PackedVector2Array([Vector2(r, 0), Vector2(r, H)])
	if preset == ArchPillar.PillarPreset.CLASSIC_COLUMN:
		prof = PackedVector2Array([
			Vector2(r * 1.4, 0), Vector2(r * 1.4, base_h * 0.55), Vector2(r * 1.2, base_h * 0.75),
			Vector2(r, base_h), Vector2(r * 0.92, H - cap_h),
			Vector2(r * 1.15, H - cap_h * 0.6), Vector2(r * 1.4, H - cap_h * 0.35), Vector2(r * 1.4, H)
		])
	elif preset == ArchPillar.PillarPreset.TAPERED:
		prof = PackedVector2Array([Vector2(r * 1.15, 0), Vector2(r * 0.78, H)])
	elif preset == ArchPillar.PillarPreset.PEDESTAL:
		prof = PackedVector2Array([
			Vector2(r * 1.5, 0), Vector2(r * 1.5, H * 0.2), Vector2(r, H * 0.25),
			Vector2(r, H * 0.8), Vector2(r * 1.45, H * 0.85), Vector2(r * 1.45, H)
		])
	var segs := 8 if preset == ArchPillar.PillarPreset.OCTAGONAL else radial_segments
	for k in range(0, prof.size() - 1):
		var r0 := prof[k].x; var y0 := prof[k].y
		var r1 := prof[k + 1].x; var y1 := prof[k + 1].y
		for i in segs:
			var a0 := float(i) / float(segs) * TAU
			var a1 := float(i + 1) / float(segs) * TAU
			var am := (a0 + a1) * 0.5
			var n := Vector3(cos(am) * (y1 - y0), -(r1 - r0), sin(am) * (y1 - y0)).normalized()
			if n.length_squared() < 1e-6:
				n = Vector3(cos(am), 0.0, sin(am))
			b.add_quad_box_uv(0,
					Vector3(cos(a0) * r0, y0, sin(a0) * r0), Vector3(cos(a1) * r0, y0, sin(a1) * r0),
					Vector3(cos(a1) * r1, y1, sin(a1) * r1), Vector3(cos(a0) * r1, y1, sin(a0) * r1), n)
	# Top & bottom caps
	var r_bot := prof[0].x; var y_bot := prof[0].y
	var r_top := prof[prof.size() - 1].x; var y_top := prof[prof.size() - 1].y
	for i in segs:
		var a0 := float(i) / float(segs) * TAU
		var a1 := float(i + 1) / float(segs) * TAU
		b.add_triangle_box_uv(0, Vector3(0, y_top, 0), Vector3(cos(a0) * r_top, y_top, sin(a0) * r_top), Vector3(cos(a1) * r_top, y_top, sin(a1) * r_top), Vector3.UP)
		b.add_triangle_box_uv(0, Vector3(0, y_bot, 0), Vector3(cos(a1) * r_bot, y_bot, sin(a1) * r_bot), Vector3(cos(a0) * r_bot, y_bot, sin(a0) * r_bot), Vector3.DOWN)
	return b.build_single_surface_arrays()
