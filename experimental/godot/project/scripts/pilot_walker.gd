class_name PilotWalker
extends CharacterBody3D

## Miniature articulated on-foot pilot allowing exit, walking through the AR garage/district,
## and re-entry near the caravan door on AR floor planes.

const WALK_SPEED := 0.048
const TURN_SPEED := 2.8
const GRAVITY := 9.81

var move_input: Vector2 = Vector2.ZERO
var throttle_input: float = 0.0
var turn_input: float = 0.0
var active: bool = false

var _arm_l: Node3D = null
var _arm_r: Node3D = null
var _leg_l: Node3D = null
var _leg_r: Node3D = null
var _walk_phase: float = 0.0
var _visual_built: bool = false

func _ready() -> void:
	_build_articulated_pilot()

func _add_part(parent: Node3D, mesh: Mesh, pos: Vector3, mat: Material, cast_shadow: int = GeometryInstance3D.SHADOW_CASTING_SETTING_ON) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.cast_shadow = cast_shadow
	parent.add_child(mi)
	return mi

func _build_articulated_pilot() -> void:
	if _visual_built:
		return
	_visual_built = true

	var fallback := get_node_or_null("Mesh") as MeshInstance3D
	if fallback != null:
		fallback.visible = false

	var rig := Node3D.new()
	rig.name = "PilotVisualRig"
	add_child(rig)

	var jacket := PBRMaterialLibrary.make_quilted_padding(Color(0.84, 0.36, 0.24))
	var pants := PBRMaterialLibrary.make_braided_cable(Color(0.14, 0.16, 0.20))
	var helmet := PBRMaterialLibrary.make_car_paint(Color(0.92, 0.90, 0.86), 0.22, 0.28, 0.18)
	var visor := PBRMaterialLibrary.make_tinted_glass(Color(0.08, 0.22, 0.32, 0.84))
	var cyan_core := PBRMaterialLibrary.make_emissive(Color(0.16, 0.92, 1.0), 3.4)

	# Torso (quilted padded flight jacket).
	var torso_mesh := BoxMesh.new()
	torso_mesh.size = Vector3(0.0068, 0.0076, 0.0044)
	_add_part(rig, torso_mesh, Vector3(0.0, 0.0020, 0.0), jacket)

	# Helmet + reflective visor facing +Z forward.
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.0032
	head_mesh.height = 0.0064
	_add_part(rig, head_mesh, Vector3(0.0, 0.0086, 0.0), helmet)
	var visor_mesh := BoxMesh.new()
	visor_mesh.size = Vector3(0.0046, 0.0022, 0.0024)
	_add_part(rig, visor_mesh, Vector3(0.0, 0.0086, 0.0022), visor, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	# Glowing cyan backpack core.
	var pack_mesh := BoxMesh.new()
	pack_mesh.size = Vector3(0.0048, 0.0056, 0.0024)
	_add_part(rig, pack_mesh, Vector3(0.0, 0.0026, -0.0030), pants)
	var core_mesh := BoxMesh.new()
	core_mesh.size = Vector3(0.0028, 0.0032, 0.0010)
	_add_part(rig, core_mesh, Vector3(0.0, 0.0028, -0.0043), cyan_core, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)

	# Articulated arms & legs.
	var limb_mesh := BoxMesh.new()
	limb_mesh.size = Vector3(0.0022, 0.0064, 0.0022)
	var leg_mesh := BoxMesh.new()
	leg_mesh.size = Vector3(0.0025, 0.0068, 0.0025)

	_arm_l = Node3D.new()
	_arm_l.position = Vector3(-0.0046, 0.0050, 0.0)
	_add_part(_arm_l, limb_mesh, Vector3(0.0, -0.0028, 0.0), jacket)
	rig.add_child(_arm_l)

	_arm_r = Node3D.new()
	_arm_r.position = Vector3(0.0046, 0.0050, 0.0)
	_add_part(_arm_r, limb_mesh, Vector3(0.0, -0.0028, 0.0), jacket)
	rig.add_child(_arm_r)

	_leg_l = Node3D.new()
	_leg_l.position = Vector3(-0.0018, -0.0018, 0.0)
	_add_part(_leg_l, leg_mesh, Vector3(0.0, -0.0034, 0.0), pants)
	rig.add_child(_leg_l)

	_leg_r = Node3D.new()
	_leg_r.position = Vector3(0.0018, -0.0018, 0.0)
	_add_part(_leg_r, leg_mesh, Vector3(0.0, -0.0034, 0.0), pants)
	rig.add_child(_leg_r)

	# Ground-hugging crisp contact shadow decal.
	rig.add_child(PBRMaterialLibrary.create_contact_shadow_quad(Vector2(0.018, 0.018), 0.78, 0.90, -0.0080))

func activate_at(world_pos: Vector3) -> void:
	global_position = world_pos + Vector3(0.0, 0.012, 0.0)
	velocity = Vector3.ZERO
	_walk_phase = 0.0
	active = true
	visible = true

func deactivate() -> void:
	active = false
	visible = false
	velocity = Vector3.ZERO
	move_input = Vector2.ZERO
	throttle_input = 0.0
	turn_input = 0.0

func _physics_process(delta: float) -> void:
	if not active:
		return

	if absf(turn_input) > 0.04:
		rotate_y(turn_input * TURN_SPEED * delta)

	var dir := Vector3.ZERO
	if absf(throttle_input) > 0.01:
		dir = global_transform.basis.z * throttle_input
	elif move_input.length() > 0.01:
		dir = Vector3(move_input.x, 0.0, move_input.y)
		if dir.length() > 1.0:
			dir = dir.normalized()
		look_at(global_position + dir, Vector3.UP)

	velocity.x = dir.x * WALK_SPEED
	velocity.z = dir.z * WALK_SPEED
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		velocity.y = 0.0
	move_and_slide()

	var speed := Vector2(velocity.x, velocity.z).length()
	if speed > 0.004:
		_walk_phase += delta * (10.5 * clampf(speed / WALK_SPEED, 0.4, 1.4))
		var swing := sin(_walk_phase) * 0.55
		if _arm_l != null: _arm_l.rotation.x = swing
		if _arm_r != null: _arm_r.rotation.x = -swing
		if _leg_l != null: _leg_l.rotation.x = -swing
		if _leg_r != null: _leg_r.rotation.x = swing
	else:
		if _arm_l != null: _arm_l.rotation.x = move_toward(_arm_l.rotation.x, 0.0, delta * 6.0)
		if _arm_r != null: _arm_r.rotation.x = move_toward(_arm_r.rotation.x, 0.0, delta * 6.0)
		if _leg_l != null: _leg_l.rotation.x = move_toward(_leg_l.rotation.x, 0.0, delta * 6.0)
		if _leg_r != null: _leg_r.rotation.x = move_toward(_leg_r.rotation.x, 0.0, delta * 6.0)
