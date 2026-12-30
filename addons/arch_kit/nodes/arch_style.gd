@tool
class_name ArchStyle
extends Resource

@export_range(0.2, 20.0, 0.05) var wall_height: float = 3.0:
	set(v):
		wall_height = maxf(0.2, v)
		emit_changed()

@export_range(0.05, 2.0, 0.01) var wall_thickness: float = 0.25:
	set(v):
		wall_thickness = maxf(0.05, v)
		emit_changed()

@export_range(0.05, 2.0, 0.01) var interior_wall_thickness: float = 0.18:
	set(v):
		interior_wall_thickness = maxf(0.05, v)
		emit_changed()

@export_range(0.02, 2.0, 0.01) var floor_thickness: float = 0.2:
	set(v):
		floor_thickness = maxf(0.02, v)
		emit_changed()

@export_range(0.05, 10.0, 0.05) var uv_scale: float = 1.0:
	set(v):
		uv_scale = maxf(0.01, v)
		emit_changed()

@export_group("Materials")
@export var wall_material: Material:
	set(v):
		wall_material = v
		emit_changed()

@export var floor_material: Material:
	set(v):
		floor_material = v
		emit_changed()

@export var ceiling_material: Material:
	set(v):
		ceiling_material = v
		emit_changed()

@export var jamb_material: Material:
	set(v):
		jamb_material = v
		emit_changed()

@export var trim_material: Material:
	set(v):
		trim_material = v
		emit_changed()
