@tool
class_name ArchGizmoUtil
extends RefCounted

const TIP_FRAC := 0.88
const MID_FRAC := 0.52

static var _arrow_cache: ArrayMesh = null
static var _tex_orange: Texture2D = null
static var _tex_yellow: Texture2D = null
static var _tex_cyan: Texture2D = null
static var _tex_invis: Texture2D = null


static func get_arrow_mesh() -> ArrayMesh:
	if _arrow_cache != null:
		return _arrow_cache
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 10
	var shaft_r := 0.017
	var shaft_len := 0.78
	var cone_r := 0.056
	var cone_tip := 1.0
	for i in sides:
		var a0 := TAU * float(i) / float(sides)
		var a1 := TAU * float(i + 1) / float(sides)
		var c0 := cos(a0)
		var s0 := sin(a0)
		var c1 := cos(a1)
		var s1 := sin(a1)
		var p00 := Vector3(c0 * shaft_r, s0 * shaft_r, 0.0)
		var p01 := Vector3(c1 * shaft_r, s1 * shaft_r, 0.0)
		var p10 := Vector3(c0 * shaft_r, s0 * shaft_r, shaft_len)
		var p11 := Vector3(c1 * shaft_r, s1 * shaft_r, shaft_len)
		st.add_vertex(p00); st.add_vertex(p10); st.add_vertex(p11)
		st.add_vertex(p00); st.add_vertex(p11); st.add_vertex(p01)
		var b0 := Vector3(c0 * cone_r, s0 * cone_r, shaft_len)
		var b1 := Vector3(c1 * cone_r, s1 * cone_r, shaft_len)
		var tip := Vector3(0.0, 0.0, cone_tip)
		var base_c := Vector3(0.0, 0.0, shaft_len)
		st.add_vertex(b0); st.add_vertex(tip); st.add_vertex(b1)
		st.add_vertex(base_c); st.add_vertex(b0); st.add_vertex(b1)
	_arrow_cache = st.commit()
	return _arrow_cache


static func arrow_xform(origin: Vector3, dir: Vector3, length: float) -> Transform3D:
	var z_axis := dir.normalized()
	var up := Vector3.UP if absf(z_axis.y) < 0.99 else Vector3.RIGHT
	var x_axis := up.cross(z_axis).normalized()
	var y_axis := z_axis.cross(x_axis).normalized()
	return Transform3D(Basis(x_axis, y_axis, z_axis * length), origin)


static func make_square_tex(fill: Color, border: Color, sz: int = 12) -> Texture2D:
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(border)
	for y in range(2, sz - 2):
		for x in range(2, sz - 2):
			img.set_pixel(x, y, fill)
	return ImageTexture.create_from_image(img)


static func get_orange_handle_tex() -> Texture2D:
	if _tex_orange == null:
		_tex_orange = make_square_tex(Color(1.0, 0.52, 0.14, 1.0), Color(0.12, 0.06, 0.02, 0.95), 12)
	return _tex_orange


static func get_yellow_handle_tex() -> Texture2D:
	if _tex_yellow == null:
		_tex_yellow = make_square_tex(Color(1.0, 0.90, 0.18, 1.0), Color(0.15, 0.12, 0.02, 0.95), 12)
	return _tex_yellow


static func get_cyan_handle_tex() -> Texture2D:
	if _tex_cyan == null:
		_tex_cyan = make_square_tex(Color(0.20, 0.90, 1.0, 1.0), Color(0.04, 0.16, 0.22, 0.95), 11)
	return _tex_cyan


static func get_invisible_handle_tex() -> Texture2D:
	if _tex_invis == null:
		var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
		img.fill(Color(0.0, 0.0, 0.0, 0.0))
		_tex_invis = ImageTexture.create_from_image(img)
	return _tex_invis


static func register_materials(plugin: EditorNode3DGizmoPlugin) -> void:
	plugin.create_material("orange_line", Color(1.0, 0.52, 0.14, 0.95), false, true)
	plugin.create_material("cyan_line", Color(0.22, 0.88, 1.0, 0.95), false, true)
	plugin.create_material("yellow_line", Color(1.0, 0.90, 0.18, 1.0), false, true)
	plugin.create_material("disabled_line", Color(0.55, 0.58, 0.62, 0.55), false, true)
	plugin.create_material("pivot_yellow", Color(1.0, 0.88, 0.16, 1.0), false, true)
	plugin.create_material("pivot_x", Color(0.95, 0.28, 0.26, 1.0), false, true)
	plugin.create_material("pivot_y", Color(0.32, 0.86, 0.36, 1.0), false, true)
	plugin.create_material("pivot_z", Color(0.26, 0.58, 0.98, 1.0), false, true)
	plugin.create_handle_material("handles", false, get_orange_handle_tex())
	plugin.create_handle_material("handles_active", false, get_yellow_handle_tex())
	plugin.create_handle_material("handles_cyan", false, get_cyan_handle_tex())
	plugin.create_handle_material("handles_invisible", false, get_invisible_handle_tex())


static func add_arrow(gizmo: EditorNode3DGizmo, plugin: EditorNode3DGizmoPlugin,
		origin: Vector3, dir: Vector3, length: float, mat_name: String,
		tip_id: int, mid_id: int, inv_pts: PackedVector3Array, inv_ids: PackedInt32Array) -> void:
	gizmo.add_mesh(get_arrow_mesh(), plugin.get_material(mat_name, gizmo), arrow_xform(origin, dir, length))
	var d := dir.normalized()
	inv_pts.append(origin + d * (length * TIP_FRAC))
	inv_ids.append(tip_id)
	inv_pts.append(origin + d * (length * MID_FRAC))
	inv_ids.append(mid_id)
