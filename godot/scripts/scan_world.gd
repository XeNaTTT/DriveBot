extends RefCounted

const LivingRoom = preload("res://scripts/living_room.gd")
var living_room := false

const WIDTH := 12.0
var cells := {}
var points := 0
var previous := Vector3.ZERO
var armed := false
var returning := false

func read_bridge() -> void:
	if not OS.has_feature("web"): return
	var raw = JavaScriptBridge.get_interface("window").rallyMap
	if raw is String:
		var data = JSON.parse_string(raw)
		if data is Dictionary: load_map(data)

func active() -> bool:
	return living_room or not cells.is_empty()

func spawn() -> Vector3:
	return LivingRoom.SPAWN if living_room else Vector3(0,1.4,-3)

func load_map(data:Dictionary) -> void:
	cells.clear()
	living_room = data.get("preset", "") == "living-room"
	points = int(data.get("points",0))
	for pair in data.get("cells",[]):
		if cells.size()>=8192: break
		cells[Vector2i(int(pair[0]),int(pair[1]))] = true
	if not cells.has(Vector2i.ZERO): cells.clear()

func build(city) -> void:
	if living_room:
		LivingRoom.new().build(city)
		return
	var decorated := {}
	var low := Vector2i.ZERO
	var high := Vector2i.ZERO
	for key:Vector2i in cells:
		low = low.min(key)
		high = high.max(key)
		var center := Vector3(key.x,0,key.y)*WIDTH
		city.box(center-Vector3.UP*0.1,Vector3(WIDTH,0.2,WIDTH),Color("363449"))
		for step:Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
			var edge := key+step
			if cells.has(edge): continue
			var out := Vector3(step.x,0,step.y)
			city.box(center+out*5.94,Vector3(12,0.22,0.13) if step.y else Vector3(0.13,0.22,12),Color("50ffdb"),false,0,true)
			if edge.length_squared()<3 or decorated.size()>95 or decorated.has(edge): continue
			decorated[edge]=true
			if decorated.size()<=9:
				var options := [city.GAS,city.CUSTOMS,city.HOTEL]
				city.landmark(options[decorated.size()%3],center+out*13,atan2(out.x,out.z),78)
				continue
			var h := float(5+abs(edge.x*7+edge.y*11)%16)
			var pos := center+out*WIDTH
			city.box(pos+Vector3.UP*h/2,Vector3(9,h,9),Color("603969"))
			for level in range(2,int(h)-1,3):
				city.box(pos+Vector3.UP*level,Vector3(9.05,1.3,9.05),Color("39395f"))
				city.box(pos+Vector3.UP*(level-0.8),Vector3(9.4,0.22,9.4),Color("df9677"))
			city.box(pos+Vector3.UP*(h-1),Vector3(9.1,0.35,9.1),Color("ff519a"),false,0,true)
			if decorated.size()<=16: city.palm(center+out*6.6,5)
	var mid := Vector2(low+high)*WIDTH*0.5
	city.collider(Vector3(mid.x,-0.25,mid.y),Vector3(high.x-low.x+1,0,high.y-low.y+1)*WIDTH+Vector3.UP*0.5)
	for i in 56:
		var t := PI*(i+0.5)/56
		# Arch in the XY plane, visible from both directions.
		city.box(Vector3(cos(t)*4.6,sin(t)*4.6,0),Vector3(0.32,0.32,0.32),Color("53ffeb"),false,0,true)
	city.finish_batches()

func supported(p:Vector3) -> bool:
	if living_room: return LivingRoom.contains(p)
	return cells.has(Vector2i(roundi(p.x/WIDTH),roundi(p.z/WIDTH)))

func crossed(p:Vector3) -> bool:
	if living_room: return false
	var old := previous
	previous=p
	if absf(p.z)>6: armed=true
	if returning or not armed or old.distance_to(p)>2 or absf(p.x)>3.5 or p.y>3: return false
	if (old.z<0 and p.z>=0) or (old.z>0 and p.z<=0):
		returning=true
		return true
	return false

func send(event:String) -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.get_interface("window").webkit.messageHandlers.rally.postMessage(event)
