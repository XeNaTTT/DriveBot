extends RefCounted

# Furniture dimensions are in metres. The 5.75-unit camper is a 19 cm model.
const Models = preload("res://scripts/ar_models.gd")
const SCALE := 30.0
const SIDE := 5.0
const SPAWN := Vector3(1.05 * SCALE, 1.4, -1.55 * SCALE)
const WALNUT := Color("75402b")
const OAK := Color("bc7543")
const LINEN := Color("fff1d2")
const BRASS := Color("d79944")
const TEAL := Color("236164")
const VELVET := Color("358084")
const INK := Color("252133")
const RUST := Color("bd5034")
var room: Node3D

static func contains(p: Vector3) -> bool:
	return absf(p.x) <= SIDE * SCALE / 2 and absf(p.z) <= SIDE * SCALE / 2 and p.y > -2

func build(city: Node3D) -> void:
	room = city
	_shell()
	_window()
	_seating()
	_table_and_rug()
	_media_wall()
	_lamp()
	_plant()
	var decor = preload("res://scripts/room_details.gd")
	decor.new(room,SCALE,Vector3(-1.73,0,-2.49)*SCALE).kitchen()
	decor.new(room,SCALE,Vector3.ZERO).ceiling()
	decor.new(room,SCALE,Vector3(-0.25,0,2.4)*SCALE,Basis(Vector3.UP,PI)).garland()
	# Miniature blocks along the walls leave the centre and the table open.
	for i in 5:
		Models.building(room,"Shop"+str(i),Vector3(-39+i*13,0,-49),10)
		Models.building(room,"House_"+Models.HOUSES[i],Vector3(62,0,-33+i*16),11,-PI/2)
	for i in 3:
		Models.building(room,"House_"+Models.HOUSES[i+5],Vector3(-63,0,-54+i*15),11,PI/2)
	room.finish_batches()

func _box(p: Vector3, size: Vector3, color: Color, solid := false, glow := false) -> void:
	if color in [WALNUT,OAK] and not glow:
		room.material_box(p*SCALE,size*SCALE,room.finishes.finish("oak",color.lightened(0.13),24),Basis.IDENTITY,solid)
	else:
		room.box(p * SCALE, size * SCALE, color, solid, 0.0, glow)

func _round(p: Vector3, height: float, base: float, top: float, color: Color, glow := false) -> void:
	var mesh := CylinderMesh.new()
	mesh.radial_segments = 24
	mesh.rings = 1
	mesh.height = height * SCALE
	mesh.bottom_radius = base * SCALE
	mesh.top_radius = top * SCALE
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.position = p * SCALE
	part.material_override = room.paint(color, glow)
	room.add_child(part)

func _shell() -> void:
	# One continuous collider keeps the wheels from catching on parquet joints.
	_box(Vector3(0,-0.05,0), Vector3(SIDE,0.1,SIDE), WALNUT, true)
	room.paint(WALNUT).roughness = 0.88
	var wood := [Color("c58555"), Color("d59964"), Color("bd7d4d"), Color("cd8b56")]

	for row in 40:
		var x := -2.5
		var board := 0
		while x < 2.5:
			var length := minf(2.5-x, 0.25*(1+row%4) if board == 0 else 1.0)
			var pos := Vector3(x+length/2,0,-2.5+(row+0.5)*0.125)
			var tone: Color = wood[(row*7+board*3+floori(row*0.25))%4]
			room.material_box(pos*SCALE,Vector3(length-0.003,0.002,0.122)*SCALE,
				room.finishes.finish("oak",tone.darkened(0.26),27.0))
			x += length
			board += 1
	for signum in [-1,1]:
		var z: float = signum * 2.55
		room.material_box(Vector3(0,1.35,z)*SCALE,Vector3(5,2.7,0.1)*SCALE,
			room.finishes.finish("lagoon" if z>0 else "rose",Color.WHITE,36),Basis.IDENTITY,true)
		_box(Vector3(0,0.06,signum*2.49), Vector3(5,0.12,0.02), LINEN)
		_box(Vector3(signum*2.49,0.06,0), Vector3(0.02,0.12,5), LINEN)
		_box(Vector3(0,2.63,signum*2.47), Vector3(5,0.14,0.06), LINEN)
		_box(Vector3(signum*2.47,2.63,0), Vector3(0.06,0.14,5), LINEN)
	room.material_box(Vector3(-2.55,1.35,0)*SCALE,Vector3(0.1,2.7,5)*SCALE,
		room.finishes.finish("rose",Color.WHITE,36),Basis.IDENTITY,true)
	_box(Vector3(0,2.75,0), Vector3(5,0.1,5), LINEN)
	# Paneled door with a brass handle.
	_box(Vector3(-2.48,1.06,-1.46), Vector3(0.05,2.12,1.04), LINEN)
	_box(Vector3(-2.45,1.02,-1.46), Vector3(0.03,2.04,0.91), WALNUT)
	for y in [0.48,1.53]:
		_box(Vector3(-2.43,y,-1.46), Vector3(0.02,0.78,0.67), OAK)
	_box(Vector3(-2.39,1,-1.18), Vector3(0.08,0.04,0.16), BRASS)

func _window() -> void:
	_box(Vector3(2.55,0.36,0), Vector3(0.1,0.72,5), LINEN, true)
	_box(Vector3(2.55,2.5,0), Vector3(0.1,0.4,5), LINEN)
	for side in [-1,1]:
		_box(Vector3(2.55,1.51,side*1.86), Vector3(0.1,1.58,1.28), LINEN)
		for i in 7:
			_box(Vector3(2.36+0.04*(i%2),1.32,side*(1.02+i*0.08)), Vector3(0.08,2.52,0.09), TEAL if i%2 else VELVET)
	_box(Vector3(2.38,2.54,0), Vector3(0.05,0.05,3.28), BRASS)
	_box(Vector3(2.43,0.72,0), Vector3(0.22,0.06,2.65), LINEN)
	# Let the sun cast the mullions' shadows across the floor.
	var pane := MeshInstance3D.new()
	var glass := BoxMesh.new()
	glass.size = Vector3(0.02,1.58,2.44)*SCALE
	pane.mesh = glass
	pane.position = Vector3(2.52,1.51,0)*SCALE
	var sunset := ShaderMaterial.new()
	sunset.shader = preload("res://shaders/window.gdshader")
	pane.material_override = sunset
	pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	room.add_child(pane)
	_box(Vector3(2.48,1.64,0), Vector3(0.06,0.06,2.44), LINEN)
	for i in range(-1,2):
		_box(Vector3(2.48,1.51,i*0.62), Vector3(0.06,1.58,0.055), LINEN)

# Round the edges of upholstered surfaces without increasing the collision cost.
func _cushion(p: Vector3, size: Vector3, color: Color, solid := false) -> void:
	var box := BoxMesh.new()
	box.size = size*SCALE
	box.subdivide_width = 22
	box.subdivide_height = 22
	box.subdivide_depth = 22
	var arrays := box.get_mesh_arrays()
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var extent := box.size*0.5
	var radius := minf(1.65,extent[extent.min_axis_index()]*0.75)
	var inner := extent-Vector3.ONE*radius
	for i in points.size():
		var v := points[i]
		var core := v.clamp(-inner,inner)
		var n := (v-core).normalized()
		points[i] = core+n*radius
		normals[i] = n
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	var model := MeshInstance3D.new()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	mesh.regen_normal_maps()
	model.mesh = mesh
	var cloth: Material = room.finishes.finish("linen",color.lightened(0.11),6.0)
	model.material_override = cloth
	model.position = p*SCALE
	room.add_child(model)
	if solid: room.collider(model.position,box.size)

func _seating() -> void:
	# Three-seat sofa against the far wall, matching armchair on the left.
	_cushion(Vector3(-0.25,0.18,1.98), Vector3(2.25,0.36,0.93), TEAL, true)
	_cushion(Vector3(-0.25,0.57,2.34), Vector3(2.25,0.54,0.21), TEAL)
	for i in range(-1,2):
		var x := -0.25+i*0.63
		_cushion(Vector3(x,0.405,1.87), Vector3(0.616,0.13,0.74), VELVET)
		_cushion(Vector3(x,0.67,2.19), Vector3(0.616,0.43,0.18), VELVET)
	for side in [-1,1]:
		_cushion(Vector3(-0.25+side*1.04,0.47,1.98), Vector3(0.17,0.33,0.91), TEAL)
		_cushion(Vector3(-0.25+side*0.73,0.65,2.02), Vector3(0.35,0.36,0.15), BRASS if side>0 else RUST)
		_cushion(Vector3(-1.99,0.46,0.36+side*0.42), Vector3(0.86,0.32,0.14), RUST)
	_cushion(Vector3(-1.99,0.17,0.36), Vector3(0.88,0.34,0.98), RUST, true)
	_cushion(Vector3(-2.33,0.59,0.36), Vector3(0.2,0.56,0.98), RUST)
	_cushion(Vector3(-1.9,0.395,0.36), Vector3(0.69,0.13,0.69), Color("e4824d"))
	# Framed sunset over the sofa.
	_box(Vector3(-0.25,1.62,2.46), Vector3(1.68,0.94,0.06), WALNUT)
	_box(Vector3(-0.25,1.62,2.42), Vector3(1.61,0.87,0.025), LINEN)
	_box(Vector3(-0.25,1.62,2.4), Vector3(1.47,0.73,0.02), Color("ed8965"))
	_box(Vector3(-0.55,1.65,2.38), Vector3(0.27,0.27,0.02), Color("ffe28a"))
	for i in 4:
		_box(Vector3(-0.25,1.3+i*0.078,2.36), Vector3(1.47,0.079,0.02), [INK,TEAL,VELVET,BRASS][i])

func _table_and_rug() -> void:
	var center := Vector3(-0.25,0,0.44)
	for i in 5:
		room.material_box((center+Vector3.UP*(0.002+i*0.001))*SCALE,Vector3(2.62-i*0.095,0.001,1.84-i*0.095)*SCALE,
			room.finishes.finish("linen",[RUST,LINEN,TEAL,BRASS,RUST][i],10))
	for side in [-1,1]:
		for i in range(-11,12):
			_box(center+Vector3(i*0.106,0.006,side*0.8), Vector3(0.045,0.002,0.045), LINEN)
		for end in [-1,1]:
			_box(center+Vector3(side*0.53,0.2,end*0.275), Vector3(0.062,0.4,0.062), WALNUT, true)
	# Clearance under the coffee table is intentional.
	_box(center+Vector3.UP*0.42, Vector3(1.23,0.055,0.7), OAK, true)
	_box(center+Vector3.UP*0.385, Vector3(1.18,0.025,0.66), WALNUT)
	for i in 2:
		var cover := TEAL if i==0 else RUST
		var p := center+Vector3(0.28+0.02*i,0.47+i*0.044,0.03)
		for edge in [-1,1]:
			_box(p+Vector3.UP*edge*0.02,Vector3(0.25,0.004,0.29),cover)
		_box(p,Vector3(0.24,0.036,0.28),Color("e1d3b6"))
		_box(p+Vector3.LEFT*0.123,Vector3(0.006,0.04,0.29),cover)
		_box(p+Vector3.UP*0.022,Vector3(0.19,0.001,0.23),BRASS)
		_box(p+Vector3.UP*0.023,Vector3(0.18,0.001,0.22),cover)
		for line in 3:
			_box(p+Vector3(0,0.024,-0.05+line*0.016),Vector3(0.13-line*0.021,0.001,0.006),LINEN)
	_round(center+Vector3(-0.26,0.51,0), 0.13, 0.09, 0.15, BRASS)

func _media_wall() -> void:
	_box(Vector3(0,0.235,-2.22), Vector3(1.86,0.47,0.49), WALNUT, true)
	for x in [-0.6,0,0.6]:
		_box(Vector3(x,0.25,-1.96), Vector3(0.58,0.36,0.04), OAK)
		_box(Vector3(x,0.36,-1.93), Vector3(0.14,0.025,0.025), BRASS)
	_box(Vector3(0,0.54,-2.22), Vector3(0.33,0.14,0.12), INK)
	_box(Vector3(0,1,-2.22), Vector3(1.46,0.84,0.06), INK)
	_box(Vector3(0,1,-2.18), Vector3(1.4,0.78,0.025), Color("233c56"))
	# Bookcase with alternating spines.
	_box(Vector3(1.84,1,-2.45), Vector3(0.94,2,0.08), WALNUT)
	room.collider(Vector3(1.84,1,-2.27)*SCALE, Vector3(0.94,2,0.4)*SCALE)
	for side in [-1,1]:
		_box(Vector3(1.84+side*0.45,1,-2.27), Vector3(0.04,2,0.4), WALNUT)
	for row in 6:
		_box(Vector3(1.84,0.025+row*0.39,-2.27), Vector3(0.86,0.05,0.398), OAK)
		if row == 5: break
		for i in 12:
			var h := 0.21+0.03*((i+row*2)%5)
			var p := Vector3(1.46+i*0.067,0.05+row*0.39+h/2,-2.24+0.013*sin(i*7+row))
			var w := 0.049+0.005*((i+row)%4)
			var volume := (i*5+row*3+i/4)%6
			_box(p,Vector3(w-0.009,h-0.008,0.23),Color("e2d5b6"))
			for side in [-1,1]:
				_box(p+Vector3.RIGHT*side*(w-0.004)/2,Vector3(0.004,h,0.25),INK)
			room.material_box((p+Vector3.BACK*0.126)*SCALE,Vector3(w,h,1.0/SCALE)*SCALE,
				room.finishes.finish("volume"+str(volume),Color.WHITE,1.0))

func _lamp() -> void:
	var base := Vector3(1.68,0,2.03)
	_round(base+Vector3.UP*0.03, 0.06, 0.23, 0.21, WALNUT)
	_round(base+Vector3.UP*0.79, 1.52, 0.026, 0.026, BRASS)
	_round(base+Vector3.UP*1.52, 0.4, 0.33, 0.19, Color("cc823c"), true)
	room.collider((base+Vector3.UP*0.15)*SCALE, Vector3(0.35,0.3,0.35)*SCALE)
	var light := OmniLight3D.new()
	light.position = (base+Vector3.UP*1.29)*SCALE
	light.light_color = Color("ffc175")
	light.light_energy = 0.9
	light.omni_range = 2.4*SCALE
	room.add_child(light)

func _plant() -> void:
	var base := Vector3(-1.97,0,1.98)
	_round(base+Vector3.UP*0.2, 0.4, 0.17, 0.23, RUST)
	_round(base+Vector3.UP*0.4, 0.07, 0.25, 0.25, OAK)
	_round(base+Vector3.UP*0.44, 0.02, 0.22, 0.22, WALNUT)
	room.collider((base+Vector3.UP*0.2)*SCALE, Vector3(0.38,0.4,0.38)*SCALE)
	var leaf := SphereMesh.new()
	leaf.radial_segments = 8
	leaf.rings = 4
	for i in 16:
		var axis := Vector3.RIGHT.rotated(Vector3.UP, i*2.4)
		var direction := Vector3.UP*(0.34+0.04*i)+axis*(0.45-0.017*i)
		var part := MeshInstance3D.new()
		part.mesh = leaf
		part.material_override = room.paint(Color("477b42") if i%2 else Color("235948"))
		part.position = (base+Vector3.UP*0.42+direction/2)*SCALE
		part.basis = Basis(Quaternion(Vector3.UP,direction.normalized())).scaled_local(Vector3(0.13,direction.length()/2,0.06)*SCALE)
		room.add_child(part)
