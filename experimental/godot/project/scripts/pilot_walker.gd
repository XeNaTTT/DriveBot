class_name PilotWalker
extends CharacterBody3D

## Miniature on-foot pilot allowing exit & re-entry near the caravan door on AR floor planes.
const WALK_SPEED := 0.032
const GRAVITY := 9.81

var move_input: Vector2 = Vector2.ZERO
var active: bool = false

func activate_at(world_pos: Vector3) -> void:
	global_position = world_pos + Vector3(0.0, 0.012, 0.0)
	velocity = Vector3.ZERO
	active = true
	visible = true

func deactivate() -> void:
	active = false
	visible = false
	velocity = Vector3.ZERO
	move_input = Vector2.ZERO

func _physics_process(delta: float) -> void:
	if not active:
		return
	var dir := Vector3(move_input.x, 0.0, move_input.y)
	if dir.length() > 1.0:
		dir = dir.normalized()
	velocity.x = dir.x * WALK_SPEED
	velocity.z = dir.z * WALK_SPEED
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		velocity.y = 0.0
	move_and_slide()
	if dir.length() > 0.05:
		look_at(global_position + dir, Vector3.UP)
