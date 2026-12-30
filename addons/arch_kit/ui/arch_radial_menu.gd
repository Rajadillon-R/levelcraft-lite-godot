@tool
class_name ArchRadialMenu
extends RefCounted

## Clean native Blender-style Pie Menu (Alt+Q) drawn directly over the 3D viewport.
var is_open: bool = false
var center: Vector2 = Vector2.ZERO
var mouse_pos: Vector2 = Vector2.ZERO
var hovered_index: int = -1

const INNER_RADIUS := 34.0
const OUTER_RADIUS := 116.0
const ACCENT := Color(0.28, 0.55, 0.78, 1.0)

const ITEMS := [
	{"id": "draw_wall", "label": "Wall"},
	{"id": "wall_punch", "label": "Door"},
	{"id": "stairs", "label": "Stairs"},
	{"id": "roof", "label": "Roof [Pro]"},
	{"id": "draw_room", "label": "Room"},
	{"id": "draw_path", "label": "Path [Pro]"},
	{"id": "pillar", "label": "Pillar"},
	{"id": "trim", "label": "Trim"},
]


func open_at(pos: Vector2, vp_size: Vector2 = Vector2.ZERO) -> void:
	is_open = true
	var p := pos
	if vp_size.x > 10.0 and vp_size.y > 10.0:
		var pad := OUTER_RADIUS + 16.0
		if p.length_squared() < 4.0:
			p = vp_size * 0.5
		p.x = clampf(p.x, pad, maxf(pad, vp_size.x - pad))
		p.y = clampf(p.y, pad, maxf(pad, vp_size.y - pad))
	center = p
	mouse_pos = p
	hovered_index = -1


func close() -> void:
	is_open = false
	hovered_index = -1


func update_mouse(pos: Vector2) -> void:
	mouse_pos = pos
	var delta := mouse_pos - center
	if delta.length() < INNER_RADIUS * 0.75:
		hovered_index = -1
		return
	var ang := atan2(delta.y, delta.x)
	if ang < 0.0:
		ang += TAU
	var sector := TAU / float(ITEMS.size())
	var shifted := fposmod(ang + sector * 0.5, TAU)
	hovered_index = clampi(int(floor(shifted / sector)), 0, ITEMS.size() - 1)


func get_hovered_id() -> String:
	if hovered_index >= 0 and hovered_index < ITEMS.size():
		return ITEMS[hovered_index]["id"]
	return ""


func draw(canvas: Control) -> void:
	if not is_open:
		return
	var font := ThemeDB.fallback_font
	var count := ITEMS.size()
	var sector := TAU / float(count)

	# Matte charcoal backing ring
	canvas.draw_circle(center, OUTER_RADIUS + 3.0, Color(0.11, 0.125, 0.15, 0.92))
	canvas.draw_arc(center, OUTER_RADIUS + 3.0, 0.0, TAU, 64, Color(0.26, 0.29, 0.35, 0.9), 1.0, true)

	for i in count:
		var item: Dictionary = ITEMS[i]
		var a_mid := float(i) * sector
		var a0 := a_mid - sector * 0.48
		var a1 := a_mid + sector * 0.48
		var is_hov := (i == hovered_index)

		var pts := PackedVector2Array()
		var steps := 10
		var r_out := OUTER_RADIUS + (4.0 if is_hov else 0.0)
		for s in range(0, steps + 1):
			var a := lerpf(a0, a1, float(s) / float(steps))
			pts.append(center + Vector2(cos(a), sin(a)) * r_out)
		for s in range(steps, -1, -1):
			var a := lerpf(a0, a1, float(s) / float(steps))
			pts.append(center + Vector2(cos(a), sin(a)) * (INNER_RADIUS + 2.0))

		var fill := Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.45) if is_hov else Color(0.16, 0.18, 0.21, 0.85)
		canvas.draw_colored_polygon(pts, fill)
		if is_hov:
			canvas.draw_arc(center, r_out, a0, a1, 16, ACCENT, 2.0, true)

		var label_pos := center + Vector2(cos(a_mid), sin(a_mid)) * ((INNER_RADIUS + OUTER_RADIUS) * 0.52)
		var text: String = item["label"]
		var ts := font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, 12)
		var txt_col := Color.WHITE if is_hov else Color(0.84, 0.87, 0.91)
		canvas.draw_string(font, label_pos - Vector2(ts.x * 0.5, -ts.y * 0.3), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, txt_col)

	# Center cap
	canvas.draw_circle(center, INNER_RADIUS, Color(0.13, 0.145, 0.17, 0.96))
	canvas.draw_arc(center, INNER_RADIUS, 0.0, TAU, 40, Color(0.28, 0.32, 0.38, 0.95), 1.0, true)
	var hub_text: String = str(ITEMS[hovered_index]["label"]) if hovered_index >= 0 else "LevelCraft"
	var hts := font.get_string_size(hub_text, HORIZONTAL_ALIGNMENT_CENTER, -1, 11)
	canvas.draw_string(font, center - Vector2(hts.x * 0.5, -hts.y * 0.3), hub_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.85, 0.88, 0.92))
