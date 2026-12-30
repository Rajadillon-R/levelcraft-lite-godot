@tool
class_name ArchRoomMesh
extends PrimitiveMesh

@export var size: Vector3 = Vector3(6.0, 3.0, 5.0):
	set(v):
		size = Vector3(maxf(0.5, v.x), maxf(0.3, v.y), maxf(0.5, v.z))
		request_update()

@export_range(0.05, 1.5, 0.01) var wall_thickness: float = 0.25:
	set(v):
		wall_thickness = maxf(0.05, v)
		request_update()

@export var include_floor: bool = true:
	set(v):
		include_floor = v
		request_update()

@export var include_ceiling: bool = false:
	set(v):
		include_ceiling = v
		request_update()

@export_range(0.05, 10.0, 0.05) var uv_scale: float = 0.5:
	set(v):
		uv_scale = maxf(0.01, v)
		request_update()


func _create_mesh_array() -> Array:
	var b := ArchMeshBuilder.new(uv_scale)
	var hw := size.x * 0.5
	var hd := size.z * 0.5
	var H := size.y
	var t := minf(wall_thickness, minf(hw, hd) - 0.05)
	var iw := maxf(0.05, hw - t)
	var id := maxf(0.05, hd - t)

	# 4 outer faces
	b.add_quad_box_uv(0, Vector3(-hw, 0, -hd), Vector3(hw, 0, -hd), Vector3(hw, H, -hd), Vector3(-hw, H, -hd), Vector3.FORWARD)
	b.add_quad_box_uv(0, Vector3(hw, 0, hd), Vector3(-hw, 0, hd), Vector3(-hw, H, hd), Vector3(hw, H, hd), Vector3.BACK)
	b.add_quad_box_uv(0, Vector3(-hw, 0, hd), Vector3(-hw, 0, -hd), Vector3(-hw, H, -hd), Vector3(-hw, H, hd), Vector3.LEFT)
	b.add_quad_box_uv(0, Vector3(hw, 0, -hd), Vector3(hw, 0, hd), Vector3(hw, H, hd), Vector3(hw, H, -hd), Vector3.RIGHT)
	# 4 inner faces
	b.add_quad_box_uv(0, Vector3(iw, 0, -id), Vector3(-iw, 0, -id), Vector3(-iw, H, -id), Vector3(iw, H, -id), Vector3.BACK)
	b.add_quad_box_uv(0, Vector3(-iw, 0, id), Vector3(iw, 0, id), Vector3(iw, H, id), Vector3(-iw, H, id), Vector3.FORWARD)
	b.add_quad_box_uv(0, Vector3(-iw, 0, -id), Vector3(-iw, 0, id), Vector3(-iw, H, id), Vector3(-iw, H, -id), Vector3.RIGHT)
	b.add_quad_box_uv(0, Vector3(iw, 0, id), Vector3(iw, 0, -id), Vector3(iw, H, -id), Vector3(iw, H, id), Vector3.LEFT)
	# 4 top wall caps
	b.add_quad_box_uv(0, Vector3(-hw, H, -hd), Vector3(hw, H, -hd), Vector3(iw, H, -id), Vector3(-iw, H, -id), Vector3.UP)
	b.add_quad_box_uv(0, Vector3(hw, H, hd), Vector3(-hw, H, hd), Vector3(-iw, H, id), Vector3(iw, H, id), Vector3.UP)
	b.add_quad_box_uv(0, Vector3(-hw, H, hd), Vector3(-hw, H, -hd), Vector3(-iw, H, -id), Vector3(-iw, H, id), Vector3.UP)
	b.add_quad_box_uv(0, Vector3(hw, H, -hd), Vector3(hw, H, hd), Vector3(iw, H, id), Vector3(iw, H, -id), Vector3.UP)

	if include_floor:
		b.add_quad_box_uv(0, Vector3(-iw, 0, -id), Vector3(iw, 0, -id), Vector3(iw, 0, id), Vector3(-iw, 0, id), Vector3.UP)
		b.add_quad_box_uv(0, Vector3(-hw, 0, -hd), Vector3(-hw, 0, hd), Vector3(hw, 0, hd), Vector3(hw, 0, -hd), Vector3.DOWN)
	else:
		# Cap wall bottoms when there is no floor slab
		b.add_quad_box_uv(0, Vector3(-hw, 0, -hd), Vector3(-iw, 0, -id), Vector3(iw, 0, -id), Vector3(hw, 0, -hd), Vector3.DOWN)
		b.add_quad_box_uv(0, Vector3(hw, 0, hd), Vector3(iw, 0, id), Vector3(-iw, 0, id), Vector3(-hw, 0, hd), Vector3.DOWN)
		b.add_quad_box_uv(0, Vector3(-hw, 0, hd), Vector3(-iw, 0, id), Vector3(-iw, 0, -id), Vector3(-hw, 0, -hd), Vector3.DOWN)
		b.add_quad_box_uv(0, Vector3(hw, 0, -hd), Vector3(iw, 0, -id), Vector3(iw, 0, id), Vector3(hw, 0, hd), Vector3.DOWN)

	if include_ceiling:
		b.add_quad_box_uv(0, Vector3(-iw, H, -id), Vector3(-iw, H, id), Vector3(iw, H, id), Vector3(iw, H, -id), Vector3.DOWN)
		b.add_quad_box_uv(0, Vector3(-hw, H, -hd), Vector3(hw, H, -hd), Vector3(hw, H, hd), Vector3(-hw, H, hd), Vector3.UP)

	return b.build_single_surface_arrays()
