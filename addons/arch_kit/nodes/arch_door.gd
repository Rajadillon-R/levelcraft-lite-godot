@tool
class_name ArchDoor
extends Node3D

## LevelCraft Lite Doorway + Universal Interactable Door.
## Cuts a clean floor-level rectangular doorway in its parent ArchFloorPlan and spawns a ready-to-use
## swinging or sliding interactive door with physics collision, handle, key/click/proximity triggers, and 1-line API.

signal door_opened()
signal door_closed()
signal door_toggled(is_open: bool)
signal door_locked_attempted()

@export var size: Vector3 = Vector3(1.1, 2.2, 0.8):
	set(v):
		var clamped := Vector3(maxf(0.4, v.x), maxf(1.2, v.y), maxf(0.2, v.z))
		if size.is_equal_approx(clamped):
			return
		size = clamped
		update_gizmos()
		_sync_door()
		_notify_parent()

@export var enabled: bool = true:
	set(v):
		if enabled == v:
			return
		enabled = v
		update_gizmos()
		_sync_door()
		_notify_parent()

@export_group("Interactable Door")
@export var add_door_leaf: bool = true:
	set(v):
		add_door_leaf = v
		_sync_door()

@export var door_motion: ArchDoorRig.DoorMotion = ArchDoorRig.DoorMotion.SWING:
	set(v):
		door_motion = v
		_sync_door()

@export var hinge_side: ArchDoorRig.HingeSide = ArchDoorRig.HingeSide.LEFT:
	set(v):
		hinge_side = v
		_sync_door()

@export var swing_inward: bool = true:
	set(v):
		swing_inward = v
		_sync_door()

@export_range(15.0, 170.0, 1.0) var open_angle: float = 95.0:
	set(v):
		open_angle = clampf(v, 15.0, 170.0)
		_sync_door()

@export_range(1.0, 15.0, 0.5) var open_speed: float = 5.0:
	set(v):
		open_speed = maxf(0.5, v)
		_sync_door()

@export_range(0.02, 0.2, 0.005) var door_thickness: float = 0.055:
	set(v):
		door_thickness = clampf(v, 0.02, 0.2)
		_sync_door()

@export var start_open: bool = false:
	set(v):
		start_open = v
		_sync_door()

@export var locked: bool = false:
	set(v):
		locked = v
		_sync_door()

@export var interaction_mode: ArchDoorRig.InteractionMode = ArchDoorRig.InteractionMode.PRESS_KEY_OR_CLICK:
	set(v):
		interaction_mode = v
		_sync_door()

@export var interact_key: Key = KEY_E:
	set(v):
		interact_key = v
		_sync_door()

## Optional InputMap action name (e.g. "interact"). Overrides interact_key if set and valid.
@export var interact_action: String = "":
	set(v):
		interact_action = v
		_sync_door()

@export var click_to_toggle: bool = true:
	set(v):
		click_to_toggle = v
		_sync_door()

@export_range(0.0, 10.0, 0.1) var auto_close_delay: float = 1.4:
	set(v):
		auto_close_delay = maxf(0.0, v)
		_sync_door()

@export_range(0.8, 6.0, 0.1) var trigger_depth: float = 2.6:
	set(v):
		trigger_depth = maxf(0.8, v)
		_sync_door()

## Optional group filter for proximity/key interaction (leave empty to detect any CharacterBody3D / RigidBody3D).
@export var player_group: String = "":
	set(v):
		player_group = v
		_sync_door()

@export var show_interact_prompt: bool = true:
	set(v):
		show_interact_prompt = v
		_sync_door()

## Drag in the editor to preview door clearance against walls and furniture.
@export_range(0.0, 1.0, 0.01) var editor_preview_open: float = 0.0:
	set(v):
		editor_preview_open = clampf(v, 0.0, 1.0)
		_sync_door()

@export var door_material: Material = null:
	set(v):
		door_material = v
		_sync_door()

@export var handle_material: Material = null:
	set(v):
		handle_material = v
		_sync_door()

var _door_rig: ArchDoorRig = null


func _init() -> void:
	set_notify_transform(true)


func _ready() -> void:
	_ensure_door_rig()
	_sync_door()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED or what == NOTIFICATION_ENTER_TREE or what == NOTIFICATION_EXIT_TREE:
		_notify_parent()


func _notify_parent() -> void:
	var p := get_parent()
	if p != null and p.has_method("request_rebuild"):
		p.request_rebuild()


func _ensure_door_rig() -> void:
	if is_instance_valid(_door_rig):
		return
	_door_rig = ArchDoorRig.new()
	_door_rig.name = "_ArchDoorRig"
	_door_rig.door_owner = self
	add_child(_door_rig, false, Node.INTERNAL_MODE_FRONT)


func _sync_door() -> void:
	if not is_instance_valid(_door_rig) and not is_inside_tree():
		return
	_ensure_door_rig()
	_door_rig.sync_config({
		"owner": self,
		"size": size,
		"active": enabled and add_door_leaf,
		"motion": door_motion,
		"hinge_side": hinge_side,
		"swing_inward": swing_inward,
		"open_angle": open_angle,
		"open_speed": open_speed,
		"thickness": door_thickness,
		"start_open": start_open,
		"locked": locked,
		"interaction_mode": interaction_mode,
		"interact_key": interact_key,
		"interact_action": interact_action,
		"click_to_toggle": click_to_toggle,
		"auto_close_delay": auto_close_delay,
		"trigger_depth": trigger_depth,
		"player_group": player_group,
		"show_interact_prompt": show_interact_prompt,
		"editor_preview_open": editor_preview_open,
		"door_material": door_material,
		"handle_material": handle_material,
	})


# --- Universal Door API (works with RayCast3D, triggers, buttons, and scripts) ---

func interact() -> void:
	_ensure_door_rig()
	_door_rig.interact()


func toggle() -> void:
	_ensure_door_rig()
	_door_rig.toggle()


func open() -> void:
	_ensure_door_rig()
	_door_rig.open()


func close() -> void:
	_ensure_door_rig()
	_door_rig.close()


func set_locked(is_locked: bool) -> void:
	locked = is_locked


func is_door_open() -> bool:
	return is_instance_valid(_door_rig) and _door_rig.is_open
