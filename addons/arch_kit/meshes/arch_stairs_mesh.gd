@tool
class_name ArchStairsMesh
extends PrimitiveMesh

## Appears directly inside MeshInstance3D -> Mesh -> New ArchStairsMesh!
@export_range(0.4, 10.0, 0.05) var width: float = 1.4:
	set(v):
		width = maxf(0.4, v)
		request_update()

@export_range(0.2, 20.0, 0.05) var total_height: float = 3.0:
	set(v):
		total_height = maxf(0.2, v)
		request_update()

@export_range(0.5, 30.0, 0.05) var total_length: float = 4.0:
	set(v):
		total_length = maxf(0.5, v)
		request_update()

@export_range(2, 60, 1) var step_count: int = 14:
	set(v):
		step_count = clampi(v, 2, 60)
		request_update()

@export var solid_underside: bool = true:
	set(v):
		solid_underside = v
		request_update()

@export_range(0.05, 10.0, 0.05) var uv_scale: float = 1.0:
	set(v):
		uv_scale = maxf(0.01, v)
		request_update()


func _create_mesh_array() -> Array:
	var builder := ArchMeshBuilder.new(uv_scale)
	var dummy_col := ArchMeshBuilder.new(uv_scale)
	ArchStairs._build_straight_flight(builder, dummy_col, 0,
			Vector3(-width * 0.5, 0.0, 0.0), Vector3.RIGHT, Vector3.FORWARD,
			width, total_length, 0.0, total_height, step_count, solid_underside, 0.30, false)
	return builder.build_single_surface_arrays()
