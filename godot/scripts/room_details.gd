extends RefCounted

# Furnishings use metres in both the miniature room and AR-scale apartments.
var city
var scale: float
var base: Vector3
var axes: Basis
const IVORY := Color("e4d7b8")
const ROSE := Color("b67770")
const IRON := Color("363232")
const STEEL := Color("a6a39a")
const TEAL := Color("36615f")

func _init(world, units: float, origin: Vector3, frame := Basis.IDENTITY):
	city = world
	scale = units
	base = origin
	axes = frame

func point(local: Vector3) -> Vector3:
	return base+axes*local*scale

func block(at: Vector3, size: Vector3, tint: Color, tilt := 0.0, glow := false):
	city.oriented_box(point(at),size*scale,tint,axes*Basis(Vector3.BACK,tilt),false,glow)

func light(at: Vector3, energy: float, radius: float):
	var bulb := OmniLight3D.new()
	bulb.position = point(at)
	bulb.light_color = Color("ffe1b3")
	bulb.light_energy = energy
	bulb.omni_range = radius*scale
	city.add_child(bulb)

func notes(origin: Vector3):
	for i in 6:
		var p := origin+Vector3((i%3-1)*0.154,0.09-(i/3)*0.2,0.009)
		var rot := sin(i*4.5)*0.12
		block(p,Vector3(0.13,0.16,0.005),[IVORY,Color("d89587"),Color("e2be69")][i%3],rot)
		if i%2==0:
			block(p+Vector3(0,0.01,0.004),Vector3(0.115,0.111,0.004),TEAL,rot)
			block(p+Vector3(0,0.034,0.008),Vector3(0.105,0.052,0.003),Color("c5856a"),rot)
		else:
			for j in 4:
				block(p+Vector3(0,0.032-j*0.022,0.004),Vector3(0.09-j*0.009,0.005,0.003),IRON,rot)
		block(p+Vector3(0,0.066,0.011),Vector3(0.023,0.023,0.015),Color("933733"),rot)

func kitchen():
	# One solid footprint keeps the tiny props out of the physics solver.
	city.collider(point(Vector3(0,0.43,0.30)),Vector3(1.44,0.86,0.60)*scale,axes)
	block(Vector3(-0.3,0.43,0.28),Vector3(0.85,0.86,0.55),Color("764f4c"))
	for top in [false,true]:
		var y := 1.94 if top else 0.45
		if top: block(Vector3(-0.3,y,0.18),Vector3(0.85,0.62,0.36),Color("744f48"))
		for i in 2:
			var x := -0.51+0.421*i
			var z := 0.38 if top else 0.57
			block(Vector3(x,y,z),Vector3(0.412,0.60 if top else 0.78,0.035),ROSE)
			block(Vector3(x,y,z+0.021),Vector3(0.366,0.546 if top else 0.726,0.011),Color("c08880"))
			block(Vector3(-0.34+i*0.08,1.71 if top else 0.73,z+0.05),Vector3.ONE*0.036,STEEL)
	block(Vector3(-0.30,0.887,0.31),Vector3(0.89,0.06,0.62),IVORY)
	block(Vector3(-0.48,0.92,0.36),Vector3(0.41,0.018,0.33),STEEL)
	block(Vector3(-0.48,0.93,0.36),Vector3(0.36,0.008,0.28),Color("505858"))
	block(Vector3(-0.48,1.02,0.144),Vector3(0.027,0.21,0.027),STEEL)
	block(Vector3(-0.48,1.12,0.22),Vector3(0.027,0.026,0.18),STEEL)
	# Enamel microwave, black glass and brass dials.
	block(Vector3(-0.13,1.454,0.21),Vector3(0.51,0.31,0.40),Color("c39b54"))
	block(Vector3(-0.18,1.45,0.417),Vector3(0.34,0.22,0.02),IRON)
	for i in 3: block(Vector3(0.063,1.39+i*0.061,0.422),Vector3.ONE*0.04,IVORY)
	block(Vector3(0.433,0.88,0.29),Vector3(0.57,1.76,0.58),IRON)
	for y in [0.61,1.49]:
		block(Vector3(0.433,y,0.60),Vector3(0.569,1.18 if y<1 else 0.54,0.075),IVORY)
		block(Vector3(0.204,1.016 if y<1 else 1.36,0.67),Vector3(0.026,0.221,0.048),STEEL)
	notes(Vector3(0.465,1.49,0.639))
	for i in 2:
		var x := 0.316+i*0.238
		var h := 0.12+i*0.052
		drum(Vector3(x,1.76+h/2,0.34),0.108,h,STEEL if i==0 else IRON)
		drum(Vector3(x,1.768+h,0.34),0.116,0.022,IRON if i==0 else STEEL)
		drum(Vector3(x,1.793+h,0.34),0.026,0.047,IRON)
		block(Vector3(x,1.77+h*0.8,0.34),Vector3(0.29,0.023,0.041),IRON)
	drum(Vector3(0.045,1.008,0.32),0.054,0.18,TEAL)
	drum(Vector3(0.045,1.109,0.32),0.043,0.023,STEEL)
	block(Vector3(-0.094,0.984,0.43),Vector3(0.131,0.136,0.156),ROSE)
	block(Vector3(-0.094,1.058,0.43),Vector3(0.104,0.014,0.118),IRON)
	block(Vector3(-0.41,1.63,0.32),Vector3(0.43,0.012,0.03),Color("ffe7ba"),0,true)
	light(Vector3(-0.37,1.28,0.66),0.56,1.52)

func garland():
	for i in 19:
		var p := Vector3((i-9)*0.145,2.38-0.18*sin(i*PI/9.0),0)
		block(p,Vector3(0.16,0.012,0.01),IRON,-0.41*cos(i*PI/9.0))
		block(p+Vector3.DOWN*0.038,Vector3(0.038,0.055,0.036),Color("ffdda3"),0,true)
		if i in [4,14]: light(p+Vector3.BACK*0.12,0.4,0.95)

func ceiling():
	var key := OmniLight3D.new()
	key.position = point(Vector3(0,2.44,-0.36))
	key.light_color = Color("ffe6ce")
	key.light_energy = 1.1
	key.omni_range = 5.2*scale
	key.omni_attenuation = 0.57
	key.shadow_enabled = true
	key.shadow_bias = 0.055
	key.shadow_normal_bias = 0.55
	city.add_child(key)
	drum(Vector3(0,2.66,-0.36),0.24,0.07,IRON)
	drum(Vector3(0,2.605,-0.36),0.22,0.05,Color("fff0d6"),true)

func drum(at: Vector3,r: float,h: float,tint: Color,glow := false):
	var cylinder := CylinderMesh.new()
	cylinder.radial_segments = 24
	cylinder.rings = 1
	cylinder.height = h*scale
	cylinder.top_radius = r*scale
	cylinder.bottom_radius = r*scale
	var obj := MeshInstance3D.new()
	obj.mesh = cylinder
	obj.position = point(at)
	obj.material_override = city.paint(tint,glow)
	city.add_child(obj)
