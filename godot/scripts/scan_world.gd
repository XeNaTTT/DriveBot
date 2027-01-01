extends RefCounted
const State = preload("res://scripts/state.gd")

const LivingRoom = preload("res://scripts/living_room.gd")
const Models = preload("res://scripts/ar_models.gd")
var profile := "sport"
var entry_yaw := 0.0
var arrival := {}
var arrival_speed := 0.0
var living_room := false
const Apartment = preload("res://scripts/apartment.gd")
var apartment: Apartment

const WIDTH := 12.0
var cells := {}
var gear := []
var catalog := []
var levels := {}
var cash := 1500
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
	if living_room: return LivingRoom.SPAWN
	return Vector3(4.5*sin(entry_yaw),1.4,portal_z()+4.5*cos(entry_yaw))

func portal_z() -> float:
	# Leave room for the front wheels when the scanned patch ends here.
	return 0.0 if routable(Vector2i.DOWN) else -4.5

func load_map(data:Dictionary) -> void:
	cells.clear()
	apartment = null
	if data.get("surfaces") is Array:
		apartment = Apartment.new()
		apartment.read(data.surfaces)
	arrival_speed = State.arrival_speed(data.get("story",{}))
	arrival = data.story if arrival_speed>0 else {}
	var heading = arrival.get("yaw",data.get("entryYaw",0))
	entry_yaw = float(heading) if State.number(heading,-0.25,0.25) else 0.0
	if data.get("vehicle","") in Models.PROFILES or data.get("vehicle","")=="motorcycle": profile = data.vehicle
	living_room = data.get("preset", "") == "living-room"
	gear = data.get("gear",[])
	catalog = data.get("catalog",[])
	levels = data.get("levels",{})
	cash = int(data.get("cash",1500))
	points = int(data.get("points",0))
	for pair in data.get("cells",[]):
		if cells.size()>=8192: break
		cells[Vector2i(int(pair[0]),int(pair[1]))] = true
	if not cells.has(Vector2i.ZERO): cells.clear()

func build(city) -> void:
	if living_room:
		LivingRoom.new().build(city)
		return
	if arrival_speed>0: preload("res://scripts/story_arrival.gd").boulevard(city,cells)
	if apartment:
		apartment.build(city,arrival_speed>0)
	preload("res://scripts/room_boundary.gd").build(city,cells,WIDTH)
	var decorated := {}
	var low := Vector2i.ZERO
	var high := Vector2i.ZERO
	for key:Vector2i in cells:
		low = low.min(key)
		high = high.max(key)
		var center := Vector3(key.x,0,key.y)*WIDTH
		if apartment:
			apartment.floor_tile(city,center,key)
		else:
			city.box(center-Vector3.UP*0.1,Vector3(WIDTH,0.2,WIDTH),Color("363449"))
		for step:Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
			var edge := key+step
			if cells.has(edge): continue
			var out := Vector3(step.x,0,step.y)
			if apartment and (decorated.size()>=5 or apartment.blocked.has(edge) or apartment.blocked.has(key)): continue
			city.box(center+out*5.94,Vector3(12,0.22,0.13) if step.y else Vector3(0.13,0.22,12),Color("ead0ac"),false,0,true)
			if edge.length_squared()<3 or decorated.size()>95 or decorated.has(edge): continue
			decorated[edge]=true
			var index := decorated.size()-1
			var id: String = "Shop"+str(index) if index<5 else "House_"+Models.HOUSES[(index-5)%Models.HOUSES.size()]
			Models.building(city,id,center+out*WIDTH,9.0,atan2(-out.x,-out.z))
			# Outside the navigable tile. Keep a gap beside the doorway.
			if not apartment and index%3==0 and index<36:
				city.palm(center+out*6.66+Vector3(out.z,0,-out.x)*4.15,6.3+index%4)
	var mid := Vector2(low+high)*WIDTH*0.5
	if apartment:
		city.box(Vector3(mid.x,-0.28,mid.y),Vector3(high.x-low.x+5,0,high.y-low.y+5)*WIDTH+Vector3.UP*0.3,Color("925539"))
	city.collider(Vector3(mid.x,-0.25,mid.y),Vector3(high.x-low.x+1,0,high.y-low.y+1)*WIDTH+Vector3.UP*0.5)
	var arch := preload("res://data/props/Portal.glb").instantiate() as Node3D
	arch.position.z = portal_z()
	arch.scale = Vector3.ONE*4.6
	city.add_child(arch)
	city.finish_batches()

func routable(cell:Vector2i) -> bool:
	return cells.has(cell) and (not apartment or not apartment.blocked.has(cell))

func supported(p:Vector3) -> bool:
	if not p.is_finite() or p.y < -2.0: return false
	if living_room: return LivingRoom.contains(p)
	return cells.has(Vector2i(roundi(p.x/WIDTH),roundi(p.z/WIDTH)))

func crossed(p:Vector3) -> bool:
	if living_room: return false
	var old := previous
	previous=p
	var gate := portal_z()
	if absf(p.z-gate)>6: armed=true
	if returning or not armed or old.distance_to(p)>2 or absf(p.x)>3.5 or p.y>3: return false
	if (old.z<gate and p.z>=gate) or (old.z>gate and p.z<=gate):
		returning=true
		return true
	return false

func send(event:String) -> void:
	if OS.has_feature("web"):
		JavaScriptBridge.get_interface("window").webkit.messageHandlers.rally.postMessage(event)
