class_name ARInventoryCombat
extends Node3D

## Manages Room Rallye inventory (free sword + blaster + purchasable gear),
## plasma/rocket projectiles, explosions, and collectible glowing $50 cash bills.

signal cash_collected(amount: int)
signal explosion_at(world_pos: Vector3, radius: float)
signal weapon_fired(weapon_id: String)

var collected: Array[String] = ["sword", "blaster"]
var held_weapon: String = "blaster"

var _projectiles: Array[Dictionary] = []
var _bills: Array[Node3D] = []
var _spin: float = 0.0

func has_item(item_id: String) -> bool:
	return collected.has(item_id)

func add_item(item_id: String) -> void:
	if not collected.has(item_id):
		collected.append(item_id)
	if item_id in ["sword", "blaster", "rocket"]:
		held_weapon = item_id

func get_weapons() -> Array[String]:
	var out: Array[String] = []
	for w in ["sword", "blaster", "rocket"]:
		if collected.has(w):
			out.append(w)
	return out

func select_weapon(weapon_id: String) -> void:
	if collected.has(weapon_id):
		held_weapon = weapon_id

func fire_active_weapon(origin: Vector3, forward: Vector3) -> void:
	var dir := forward.normalized()
	emit_signal("weapon_fired", held_weapon)
	if held_weapon == "sword":
		# Quick close-range cyan plasma slash burst.
		_spawn_slash_fx(origin + dir * 0.018)
		emit_signal("explosion_at", origin + dir * 0.025, 0.055)
		return

	var is_rocket := (held_weapon == "rocket")
	var bolt := MeshInstance3D.new()
	var bm := SphereMesh.new()
	bm.radius = 0.0052 if is_rocket else 0.0026
	bm.height = bm.radius * 2.0
	bolt.mesh = bm
	bolt.material_override = PBRMaterialLibrary.make_emissive(
		Color(1.0, 0.48, 0.14) if is_rocket else Color(0.16, 0.94, 1.0),
		4.8
	)
	bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(bolt)
	bolt.global_position = origin + dir * 0.018 + Vector3(0.0, 0.004, 0.0)
	_projectiles.append({
		"node": bolt,
		"vel": dir * (0.38 if is_rocket else 0.62),
		"rocket": is_rocket,
		"life": 1.4,
	})

func _spawn_slash_fx(world_pos: Vector3) -> void:
	var slash := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.036, 0.003, 0.004)
	slash.mesh = bm
	slash.material_override = PBRMaterialLibrary.make_emissive(Color(0.18, 0.96, 1.0), 5.0)
	slash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(slash)
	slash.global_position = world_pos + Vector3(0.0, 0.006, 0.0)
	_projectiles.append({
		"node": slash,
		"vel": Vector3.ZERO,
		"rocket": false,
		"life": 0.14,
	})

func spawn_cash_bills(positions: Array) -> void:
	var mat := PBRMaterialLibrary.make_emissive(Color(0.18, 0.94, 0.42), 2.8)
	for p in positions:
		if not (p is Vector3):
			continue
		var bill := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.016, 0.002, 0.009)
		bill.mesh = bm
		bill.material_override = mat
		bill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(bill)
		bill.global_position = p
		_bills.append(bill)

func clear_all() -> void:
	for pr in _projectiles:
		(pr["node"] as Node3D).queue_free()
	_projectiles.clear()
	for b in _bills:
		b.queue_free()
	_bills.clear()

func update_combat(delta: float, collector_pos: Vector3) -> void:
	_spin += delta
	var i := _projectiles.size() - 1
	while i >= 0:
		var pr: Dictionary = _projectiles[i]
		var node: Node3D = pr["node"]
		node.global_position += (pr["vel"] as Vector3) * delta
		pr["life"] = float(pr["life"]) - delta
		var explode := false
		if float(pr["life"]) <= 0.0:
			explode = bool(pr["rocket"])
		if explode:
			emit_signal("explosion_at", node.global_position, 0.13)
		if float(pr["life"]) <= 0.0:
			node.queue_free()
			_projectiles.remove_at(i)
		i -= 1

	var bi := _bills.size() - 1
	while bi >= 0:
		var bill: Node3D = _bills[bi]
		bill.rotate_y(delta * 2.8)
		bill.position.y = 0.012 + sin(_spin * 4.0 + float(bi)) * 0.004
		if Vector2(bill.global_position.x - collector_pos.x, bill.global_position.z - collector_pos.z).length() < 0.048:
			bill.queue_free()
			_bills.remove_at(bi)
			SaveIsolation.add_cash(50)
			emit_signal("cash_collected", 50)
		bi -= 1
