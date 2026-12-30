@tool
class_name ArchDoorRig
extends Node3D

## Universal Interactable Door Rig used by both LevelCraft Lite (ArchDoor) and Pro (ArchCutter).
## Supports:
## - Hinged SWING (Left/Right, Inward/Outward) or smooth SLIDE motion
## - Zero-code Press-Key (E / custom InputMap action), Mouse Click, Auto-Proximity, or 1-line interact() API
## - Live collision on the moving door leaf (AnimatableBody3D), optional 3D prompt label, locked rattle feedback,
##   and live Editor preview slider.

enum DoorMotion {
	SWING = 0,
	SLIDE = 1,
}

enum HingeSide {
	LEFT = 0,
	RIGHT = 1,
}

enum InteractionMode {
	PRESS_KEY_OR_CLICK = 0,
	AUTO_PROXIMITY = 1,
	MANUAL_SCRIPT_ONLY = 2,
}

var _pivot: Node3D = null
var _body: ArchDoorBody = null
var _col: CollisionShape3D = null
var _leaf_mesh: MeshInstance3D = null
var _trim_mesh: MeshInstance3D = null
var _handle_front: MeshInstance3D = null
var _handle_back: MeshInstance3D = null
var _trigger_area: Area3D = null
var _trigger_col: CollisionShape3D = null
var _prompt_label: Label3D = null

var _default_door_mat: StandardMaterial3D = null
var _default_trim_mat: StandardMaterial3D = null
var _default_handle_mat: StandardMaterial3D = null

# Cached config synced from owner (ArchDoor / ArchCutter)
var door_owner: Node = null:
	set(v):
		door_owner = v
		if is_instance_valid(_body):
			_body.door_owner = v
var opening_size: Vector3 = Vector3(1.1, 2.2, 0.8)
var active: bool = true
var motion: int = DoorMotion.SWING
var hinge_side: int = HingeSide.LEFT
var swing_inward: bool = true
var open_angle_deg: float = 95.0
var open_speed: float = 5.0
var door_thickness: float = 0.055
var start_open: bool = false
var locked: bool = false
var interaction_mode: int = InteractionMode.PRESS_KEY_OR_CLICK
var interact_key: Key = KEY_E
var interact_action: String = ""
var click_to_toggle: bool = true
var auto_close_delay: float = 1.4
var trigger_depth: float = 2.6
var player_group: String = ""
var show_interact_prompt: bool = true
var editor_preview_open: float = 0.0
var custom_door_material: Material = null
var custom_handle_material: Material = null

# Runtime state
var is_open: bool = false
var _progress: float = 0.0
var _pivot_rest_x: float = 0.0
var _slide_travel: float = 1.0
var _bodies_inside: Array[Node3D] = []
var _auto_close_timer: float = -1.0
var _rattle_timer: float = 0.0
var _locked_flash_timer: float = 0.0


func _init() -> void:
	_ensure_nodes()


func _ready() -> void:
	_ensure_nodes()
	_rebuild_geometry()
	if not Engine.is_editor_hint():
		is_open = start_open
		_progress = 1.0 if is_open else 0.0
	else:
		_progress = clampf(editor_preview_open, 0.0, 1.0)
	_apply_pose()
	_update_prompt()


func _ensure_nodes() -> void:
	if is_instance_valid(_pivot):
		return

	_default_door_mat = StandardMaterial3D.new()
	_default_door_mat.albedo_color = Color(0.38, 0.27, 0.19)
	_default_door_mat.roughness = 0.62
	_default_door_mat.metallic = 0.04

	_default_trim_mat = StandardMaterial3D.new()
	_default_trim_mat.albedo_color = Color(0.31, 0.22, 0.15)
	_default_trim_mat.roughness = 0.58

	_default_handle_mat = StandardMaterial3D.new()
	_default_handle_mat.albedo_color = Color(0.82, 0.75, 0.56)
	_default_handle_mat.metallic = 0.85
	_default_handle_mat.roughness = 0.26

	_pivot = Node3D.new()
	_pivot.name = "DoorPivot"
	add_child(_pivot)

	_body = ArchDoorBody.new()
	_body.name = "DoorBody"
	_body.door_owner = door_owner
	_pivot.add_child(_body)

	_col = CollisionShape3D.new()
	_col.name = "DoorCollision"
	_col.shape = BoxShape3D.new()
	_body.add_child(_col)

	_leaf_mesh = MeshInstance3D.new()
	_leaf_mesh.name = "DoorLeaf"
	_leaf_mesh.mesh = BoxMesh.new()
	_body.add_child(_leaf_mesh)

	_trim_mesh = MeshInstance3D.new()
	_trim_mesh.name = "DoorInset"
	_trim_mesh.mesh = BoxMesh.new()
	_body.add_child(_trim_mesh)

	_handle_front = MeshInstance3D.new()
	_handle_front.name = "HandleFront"
	_handle_front.mesh = BoxMesh.new()
	_body.add_child(_handle_front)

	_handle_back = MeshInstance3D.new()
	_handle_back.name = "HandleBack"
	_handle_back.mesh = BoxMesh.new()
	_body.add_child(_handle_back)

	_trigger_area = Area3D.new()
	_trigger_area.name = "DoorTrigger"
	_trigger_area.monitoring = true
	_trigger_area.monitorable = false
	_trigger_area.collision_layer = 0
	_trigger_area.collision_mask = 0xFFFFFFFF
	add_child(_trigger_area)

	_trigger_col = CollisionShape3D.new()
	_trigger_col.name = "TriggerShape"
	_trigger_col.shape = BoxShape3D.new()
	_trigger_area.add_child(_trigger_col)

	_trigger_area.body_entered.connect(_on_trigger_body_entered)
	_trigger_area.body_exited.connect(_on_trigger_body_exited)

	_prompt_label = Label3D.new()
	_prompt_label.name = "InteractPrompt"
	_prompt_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_prompt_label.no_depth_test = true
	_prompt_label.font_size = 38
	_prompt_label.pixel_size = 0.0045
	_prompt_label.outline_size = 10
	_prompt_label.modulate = Color(0.96, 0.97, 1.0, 0.96)
	_prompt_label.outline_modulate = Color(0.05, 0.07, 0.1, 0.92)
	_prompt_label.visible = false
	add_child(_prompt_label)


func sync_config(cfg: Dictionary) -> void:
	door_owner = cfg.get("owner", door_owner)
	opening_size = cfg.get("size", opening_size)
	active = bool(cfg.get("active", true))
	motion = int(cfg.get("motion", DoorMotion.SWING))
	hinge_side = int(cfg.get("hinge_side", HingeSide.LEFT))
	swing_inward = bool(cfg.get("swing_inward", true))
	open_angle_deg = float(cfg.get("open_angle", 95.0))
	open_speed = maxf(0.5, float(cfg.get("open_speed", 5.0)))
	door_thickness = clampf(float(cfg.get("thickness", 0.055)), 0.02, 0.25)
	start_open = bool(cfg.get("start_open", false))
	locked = bool(cfg.get("locked", false))
	interaction_mode = int(cfg.get("interaction_mode", InteractionMode.PRESS_KEY_OR_CLICK))
	interact_key = int(cfg.get("interact_key", KEY_E)) as Key
	interact_action = str(cfg.get("interact_action", ""))
	click_to_toggle = bool(cfg.get("click_to_toggle", true))
	auto_close_delay = maxf(0.0, float(cfg.get("auto_close_delay", 1.4)))
	trigger_depth = maxf(0.6, float(cfg.get("trigger_depth", 2.6)))
	player_group = str(cfg.get("player_group", ""))
	show_interact_prompt = bool(cfg.get("show_interact_prompt", true))
	editor_preview_open = clampf(float(cfg.get("editor_preview_open", 0.0)), 0.0, 1.0)
	custom_door_material = cfg.get("door_material", null) as Material
	custom_handle_material = cfg.get("handle_material", null) as Material

	_ensure_nodes()
	_body.door_owner = door_owner
	_body.click_enabled = click_to_toggle
	visible = active
	_col.disabled = not active
	_trigger_col.disabled = not active
	_rebuild_geometry()
	if Engine.is_editor_hint():
		_progress = editor_preview_open
	_apply_pose()
	_update_prompt()


func _rebuild_geometry() -> void:
	if not is_instance_valid(_pivot):
		return

	var gap := 0.015
	var leaf_w := maxf(0.18, opening_size.x - gap * 2.0)
	var leaf_h := maxf(0.4, opening_size.y - gap * 1.5)
	var thick := door_thickness
	var dir_sign := 1.0 if hinge_side == HingeSide.LEFT else -1.0

	_pivot_rest_x = -dir_sign * (opening_size.x * 0.5 - gap)
	_slide_travel = leaf_w * 0.92
	var leaf_center_x := dir_sign * (leaf_w * 0.5)
	var leaf_center_y := -gap * 0.25

	# Leaf mesh & collider
	var lbox := _leaf_mesh.mesh as BoxMesh
	lbox.size = Vector3(leaf_w, leaf_h, thick)
	_leaf_mesh.position = Vector3(leaf_center_x, leaf_center_y, 0.0)
	_leaf_mesh.material_override = custom_door_material if custom_door_material != null else _default_door_mat

	# Subtle architectural inset panel for visual depth
	var tbox := _trim_mesh.mesh as BoxMesh
	tbox.size = Vector3(maxf(0.08, leaf_w - 0.18), maxf(0.18, leaf_h - 0.26), thick + 0.012)
	_trim_mesh.position = Vector3(leaf_center_x, leaf_center_y + 0.03, 0.0)
	_trim_mesh.material_override = custom_door_material if custom_door_material != null else _default_trim_mat
	_trim_mesh.visible = leaf_w > 0.35 and leaf_h > 0.8

	var cbox := _col.shape as BoxShape3D
	cbox.size = Vector3(leaf_w, leaf_h, thick)
	_col.position = Vector3(leaf_center_x, leaf_center_y, 0.0)

	# Front & back lever handles on latch edge (opposite hinge)
	var handle_x := dir_sign * maxf(0.08, leaf_w - 0.11)
	var handle_y := clampf(-opening_size.y * 0.5 + 0.98, -leaf_h * 0.35, leaf_h * 0.35)
	var h_mat := custom_handle_material if custom_handle_material != null else _default_handle_mat

	var hbox_f := _handle_front.mesh as BoxMesh
	hbox_f.size = Vector3(0.13, 0.028, 0.055)
	_handle_front.position = Vector3(handle_x - dir_sign * 0.035, handle_y, thick * 0.5 + 0.03)
	_handle_front.material_override = h_mat

	var hbox_b := _handle_back.mesh as BoxMesh
	hbox_b.size = Vector3(0.13, 0.028, 0.055)
	_handle_back.position = Vector3(handle_x - dir_sign * 0.035, handle_y, -(thick * 0.5 + 0.03))
	_handle_back.material_override = h_mat

	# Auto-sized interaction trigger zone around both sides of doorway
	var tshape := _trigger_col.shape as BoxShape3D
	tshape.size = Vector3(opening_size.x + 0.9, opening_size.y + 0.25, trigger_depth)
	_trigger_col.position = Vector3.ZERO

	# Floating 3D runtime prompt near handle height
	_prompt_label.position = Vector3(0.0, clampf(0.22, -opening_size.y * 0.2, opening_size.y * 0.35), 0.0)


func _apply_pose() -> void:
	if not is_instance_valid(_pivot):
		return
	var dir_sign := 1.0 if hinge_side == HingeSide.LEFT else -1.0
	var rattle := 0.0
	if _rattle_timer > 0.0:
		rattle = sin(_rattle_timer * 52.0) * deg_to_rad(1.8) * (_rattle_timer / 0.28)

	if motion == DoorMotion.SWING:
		_pivot.position = Vector3(_pivot_rest_x, 0.0, 0.0)
		var swing_sign := dir_sign * (1.0 if swing_inward else -1.0)
		_pivot.rotation = Vector3(0.0, swing_sign * deg_to_rad(open_angle_deg) * _progress + rattle, 0.0)
	else:
		_pivot.rotation = Vector3.ZERO
		var slide_offset := -dir_sign * _slide_travel * _progress
		var slide_rattle := sin(_rattle_timer * 52.0) * 0.014 * (_rattle_timer / 0.28) if _rattle_timer > 0.0 else 0.0
		_pivot.position = Vector3(_pivot_rest_x + slide_offset + slide_rattle, 0.0, 0.0)


func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint() or not active:
		return
	if interaction_mode != InteractionMode.PRESS_KEY_OR_CLICK:
		return
	if _bodies_inside.is_empty():
		return

	var triggered := false
	if not interact_action.is_empty() and InputMap.has_action(interact_action):
		if event.is_action_pressed(interact_action):
			triggered = true
	elif event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo and k.keycode == interact_key:
			triggered = true

	if triggered:
		interact()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not active:
		return
	if Engine.is_editor_hint():
		return

	# Clean up freed bodies from proximity list
	for i in range(_bodies_inside.size() - 1, -1, -1):
		if not is_instance_valid(_bodies_inside[i]):
			_bodies_inside.remove_at(i)

	if _auto_close_timer >= 0.0:
		_auto_close_timer -= delta
		if _auto_close_timer <= 0.0:
			_auto_close_timer = -1.0
			if _bodies_inside.is_empty() and is_open:
				close()

	var needs_pose := false
	if _rattle_timer > 0.0:
		_rattle_timer = maxf(0.0, _rattle_timer - delta)
		needs_pose = true

	if _locked_flash_timer > 0.0:
		_locked_flash_timer = maxf(0.0, _locked_flash_timer - delta)
		if _locked_flash_timer <= 0.0:
			_update_prompt()

	var target := 1.0 if is_open else 0.0
	if absf(_progress - target) > 0.0005:
		_progress = lerpf(_progress, target, 1.0 - exp(-open_speed * delta))
		if absf(_progress - target) <= 0.001:
			_progress = target
		needs_pose = true

	if needs_pose:
		_apply_pose()


func _is_valid_actor(body: Node3D) -> bool:
	if body == null or body == _body:
		return false
	if not player_group.is_empty():
		return body.is_in_group(player_group)
	return body is CharacterBody3D or body is RigidBody3D


func _on_trigger_body_entered(body: Node3D) -> void:
	if Engine.is_editor_hint() or not active:
		return
	if not _is_valid_actor(body):
		return
	if not _bodies_inside.has(body):
		_bodies_inside.append(body)
	_auto_close_timer = -1.0

	if interaction_mode == InteractionMode.AUTO_PROXIMITY:
		if locked:
			_trigger_locked_feedback()
		elif not is_open:
			open()
	_update_prompt()


func _on_trigger_body_exited(body: Node3D) -> void:
	if Engine.is_editor_hint():
		return
	_bodies_inside.erase(body)
	if _bodies_inside.is_empty() and interaction_mode == InteractionMode.AUTO_PROXIMITY and is_open and auto_close_delay >= 0.0:
		_auto_close_timer = auto_close_delay
	_update_prompt()


func _update_prompt() -> void:
	if not is_instance_valid(_prompt_label):
		return
	if Engine.is_editor_hint() or not active or not show_interact_prompt:
		_prompt_label.visible = false
		return
	if _locked_flash_timer > 0.0:
		_prompt_label.text = "Locked"
		_prompt_label.modulate = Color(1.0, 0.48, 0.42, 0.98)
		_prompt_label.visible = true
		return
	if interaction_mode != InteractionMode.PRESS_KEY_OR_CLICK or _bodies_inside.is_empty():
		_prompt_label.visible = false
		return
	var key_txt := interact_action if not interact_action.is_empty() else OS.get_keycode_string(interact_key)
	_prompt_label.text = "[%s] %s" % [key_txt, "Locked" if locked else ("Close" if is_open else "Open")]
	_prompt_label.modulate = Color(1.0, 0.65, 0.42, 0.96) if locked else Color(0.95, 0.97, 1.0, 0.96)
	_prompt_label.visible = true


func _trigger_locked_feedback() -> void:
	_rattle_timer = 0.28
	_locked_flash_timer = 0.9
	_update_prompt()
	if is_instance_valid(door_owner) and door_owner.has_signal("door_locked_attempted"):
		door_owner.emit_signal("door_locked_attempted")


# --- Public Universal API ---

func interact() -> void:
	toggle()


func toggle() -> void:
	if not active:
		return
	if locked:
		_trigger_locked_feedback()
		return
	if is_open:
		close()
	else:
		open()


func open() -> void:
	if not active:
		return
	if locked:
		_trigger_locked_feedback()
		return
	if is_open:
		return
	is_open = true
	_auto_close_timer = -1.0
	_update_prompt()
	if is_instance_valid(door_owner):
		if door_owner.has_signal("door_opened"):
			door_owner.emit_signal("door_opened")
		if door_owner.has_signal("door_toggled"):
			door_owner.emit_signal("door_toggled", true)


func close() -> void:
	if not active:
		return
	if not is_open:
		return
	is_open = false
	_auto_close_timer = -1.0
	_update_prompt()
	if is_instance_valid(door_owner):
		if door_owner.has_signal("door_closed"):
			door_owner.emit_signal("door_closed")
		if door_owner.has_signal("door_toggled"):
			door_owner.emit_signal("door_toggled", false)
