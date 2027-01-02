extends RefCounted

# One 8 cm atlas cell spans 12 game units. Keep the car at its AR toy scale.
const SCALE := 150.0
const State = preload("res://scripts/state.gd")
const WOOD := [Color("c58555"),Color("c17f51"),Color("cb8e61"),Color("bf7e50")]
var surfaces: Array[Dictionary] = []
var blocked := {}
var center: Vector3
var axes: Basis
var story := false
var floor_photo := ""
var photo := ""
var surface_kind := ""

func read(data: Array) -> void:
	for s in data.slice(0,128):
		if not s is Dictionary or not s.get("kind") in ["wall","window","seat","table","cabinet"]: continue
		if not State.number(s.get("x"),-15,15) or not State.number(s.get("z"),-15,15): continue
		if not State.number(s.get("yaw"),-3.15,3.15) or not State.number(s.get("height"),0.12,6): continue
		if not State.number(s.get("width"),0.14,16) or not State.number(s.get("depth"),0.02,12): continue
		surfaces.append(s)

func floor_tile(city, p: Vector3, cell: Vector2i) -> void:
	var grain := posmod(cell.x*19+floori((cell.y+posmod(cell.x,4))/6.0),4)
	var material: Material = city.finishes.finish("oak",WOOD[grain] if floor_photo.is_empty() else Color.WHITE,48.0,floor_photo)
	city.material_box(p-Vector3.UP*0.1,Vector3(11.93,0.2,11.98),material)

func part(city, local: Vector3, size: Vector3, tint: Color, solid := false) -> void:
	var pos := center+axes*local
	# Keep the arrival lane clear even if a partial AR plane spans a doorway.
	if solid and pos.y-size.y/2<6:
		var half := Vector2(size.x,size.z)*0.5+Vector2.ONE*3.1
		var radius := Vector2(half.x*absf(axes.x.x)+half.y*absf(axes.z.x),half.x*absf(axes.x.z)+half.y*absf(axes.z.z))
		var low := (Vector2(pos.x,pos.z)-radius)/12
		var high := (Vector2(pos.x,pos.z)+radius)/12
		var covered: Array[Vector2i] = []
		for x in range(ceili(low.x),floori(high.x)+1):
			for z in range(ceili(low.y),floori(high.y)+1):
				var q := axes.transposed()*(Vector3(x*12,0,z*12)-pos)
				if absf(q.x)>half.x or absf(q.z)>half.y: continue
				if x==0 and z>=-1 and z<=(5 if story else 0): return
				covered.append(Vector2i(x,z))
		for cell in covered: blocked[cell] = true
	var legs_only := size.x==6 and size.z==6
	var main := not legs_only and (surface_kind=="seat" or solid or surface_kind=="cabinet" and size.z==1.5)
	if surface_kind in ["window","wall"] and (not main or photo.is_empty()):
		if main and surface_kind=="wall":
			var paper := "rose" if center.x<0 else "lagoon"
			city.material_box(pos,size,city.finishes.finish(paper,Color.WHITE,1.2*SCALE),axes,true)
		else:
			city.oriented_box(pos,size,tint,axes,solid)
		return
	var finish := "linen" if surface_kind=="seat" and main else "oak"
	var capture := photo if main else ""
	var mat: Material = city.finishes.finish(finish,tint if capture.is_empty() else Color.WHITE,
		28.0 if finish=="linen" and capture.is_empty() else 48.0,capture)
	city.material_box(pos,size,mat,axes,solid)

func measured(surface: Dictionary, base: Color) -> Color:
	var encoded = surface.get("tint")
	if not State.number(encoded,0,16777215): return base
	var rgb := int(encoded)
	return base.lerp(Color8((rgb>>16)&255,(rgb>>8)&255,rgb&255),0.65)

func build(city, arrival: bool) -> void:
	story = arrival
	var boards := 0
	for s in surfaces:
		surface_kind = s.kind
		photo = s.get("photo","") if s.get("photo") is String else ""
		center = Vector3(s.x,0,s.z)*SCALE
		axes = Basis(Vector3.UP,s.yaw)
		var w := float(s.width)*SCALE
		var d := float(s.depth)*SCALE
		var h := float(s.height)*SCALE
		match s.kind:
			"window","wall":
				var tint := Color("78bdc4") if s.kind=="window" else Color("ffddae")
				part(city,Vector3.UP*h/2,Vector3(w,h,d),measured(s,tint),true)
				part(city,Vector3.UP*4,Vector3(w,8,d+1.4),Color("935037"))
				if s.kind=="window":
					part(city,Vector3.UP*h/2,Vector3(3,h,d+1),Color("fff1d2"))
					part(city,Vector3.UP*h*0.6,Vector3(w,3,d+1),Color("fff1d2"))
			"table":
				part(city,Vector3.UP*(h-3),Vector3(w,6,d),measured(s,Color("af5936")),true)
				part(city,Vector3.UP*(h-6),Vector3(w*0.94,1,d*0.94),Color("ffb64d"))
				legs(city,w,d,h-6)
			"seat":
				legs(city,w,d,h*0.28)
				part(city,Vector3.UP*h*0.59,Vector3(w,h*0.62,d),measured(s,Color("147679")),true)
				var cushions := clampi(roundi(w/80),1,5)
				for i in cushions:
					part(city,Vector3(w*((i+0.5)/cushions-0.5),h*0.95,0),Vector3(w/cushions-0.6,h*0.1,d),Color("36aaaa"))
				part(city,Vector3(0,h*1.35,-d*0.43),Vector3(w,h*0.9,d*0.14),Color("258e91"),true)
			"cabinet":
				if boards<2 and w>0.6*SCALE and h>0.66*SCALE:
					var detail := preload("res://scripts/room_details.gd").new(city,SCALE,center,axes)
					detail.notes(Vector3(0,h*0.75,d/2+2)/SCALE)
					boards += 1
				part(city,Vector3.UP*h/2,Vector3(w,h,d),measured(s,Color("80422f")),true)
				for i in 3:
					part(city,Vector3(0,h*(i+0.5)/3,d/2),Vector3(w-1,h/3-1,1.5),Color("cf8153"))
					part(city,Vector3(0,h*(i+0.5)/3,d/2+1),Vector3(8,1,1),Color("ffda66"))

func legs(city, w: float, d: float, h: float) -> void:
	for x in [-1,1]:
		for z in [-1,1]:
			part(city,Vector3(x*w*0.38,h/2,z*d*0.38),Vector3(6,h,6),Color("6d3e31"),true)
