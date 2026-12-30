@tool
class_name ArchDoorBody
extends AnimatableBody3D

## Universal collider relay for LevelCraft interactable doors.
## Any FPS RayCast3D or click script can call `collider.interact()`, `toggle()`, `open()`, or `close()`.

var door_owner: Node = null
var click_enabled: bool = true


func _init() -> void:
	sync_to_physics = false
	input_ray_pickable = true
	if not is_in_group("interactable"):
		add_to_group("interactable")
	if not is_in_group("arch_door"):
		add_to_group("arch_door")


func _ready() -> void:
	sync_to_physics = false
	input_ray_pickable = true


func _input_event(_camera: Node, event: InputEvent, _event_position: Vector3, _normal: Vector3, _shape_idx: int) -> void:
	if Engine.is_editor_hint() or not click_enabled:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			interact()


func get_door() -> Node:
	return door_owner


func interact() -> void:
	if is_instance_valid(door_owner) and door_owner.has_method("interact"):
		door_owner.call("interact")


func toggle() -> void:
	if is_instance_valid(door_owner) and door_owner.has_method("toggle"):
		door_owner.call("toggle")


func open() -> void:
	if is_instance_valid(door_owner) and door_owner.has_method("open"):
		door_owner.call("open")


func close() -> void:
	if is_instance_valid(door_owner) and door_owner.has_method("close"):
		door_owner.call("close")


func is_door_open() -> bool:
	if is_instance_valid(door_owner) and door_owner.has_method("is_door_open"):
		return bool(door_owner.call("is_door_open"))
	return false
