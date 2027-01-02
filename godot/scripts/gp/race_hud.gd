extends Control
var race
var held := {}
var pointers := {}
var clock := -3.0
var result := ""
var dots := PackedVector2Array()
var controls := {}
var scale_map := 1.0
signal back

func setup(session) -> void:
	race = session
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for p in race.road.line: scale_map = maxf(scale_map,maxf(absf(p.x),absf(p.z)))
	scale_map = 55.0/scale_map
	for p in race.road.line: dots.append(Vector2(p.x,p.z)*scale_map)
	dots.append(dots[0])
	layout()
	resized.connect(layout)

func layout() -> void:
	controls = {}
	var w := size.x
	var h := size.y
	for spec in [["◀",24,h-96],["▶",124,h-96],["GAS",w-112,h-96],["BREMSE",w-212,h-96],
		["DRIFT",w-312,h-96],["ITEM",w-112,h-186],["DEF",w-212,h-186]]:
		controls[spec[0]] = Rect2(spec[1],spec[2],90,78)

func _input(e: InputEvent) -> void:
	if not (e is InputEventScreenTouch or e is InputEventMouseButton): return
	var id: int = e.index if e is InputEventScreenTouch else -1
	if e.pressed:
		if result!="":
			if e.position.y>size.y-100: back.emit()
			return
		for action in controls:
			if controls[action].has_point(e.position):
				pointers[id] = action
				held[action] = true
				if clock>=0 and action in ["ITEM","DEF"]:
					race.items.use(race,race.cars[0],action=="DEF",true)
				break
	elif pointers.has(id):
		var action: String = pointers[id]
		pointers.erase(id)
		held.erase(action)
		if action=="ITEM" and race.items.slots[0].towing:
			race.items.use(race,race.cars[0])

func label_at(p: Vector2,text: String,font_size := 19,color := Color.WHITE) -> void:
	var font := ThemeDB.fallback_font
	draw_string_outline(font,p,text,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size,5,Color("14142c"))
	draw_string(font,p,text,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size,color)

func _draw() -> void:
	if race==null: return
	var w := size.x
	var h := size.y
	var r = race.cars[0]
	var bag = race.items.slots[0]
	var mint := Color("44ffdc")
	if result!="":
		draw_rect(Rect2(w/2-270,12,540,h-24),Color("101328f5"))
		var y := 52
		for line in result.split("\n"):
			label_at(Vector2(w/2-228,y),line,19,mint if y==52 else Color.WHITE)
			y += 29
		label_at(Vector2(w/2-116,h-48),"ZURÜCK IN DIE AR-WELT",20,mint)
		return
	label_at(Vector2(90,45),"%d / 6" % (race.order.find(0)+1),34,mint)
	label_at(Vector2(w/2-118,36),"RUNDE %d/%d    %02d:%05.2f" % [clampi(1+floori(r.s/race.road.length),1,race.laps),race.laps,int(race.elapsed/60),fmod(race.elapsed,60)],22)
	var center := Vector2(93,143)
	draw_circle(center,67,Color("101329aa"))
	draw_set_transform(center)
	draw_polyline(dots,Color.WHITE,3,true)
	for car in race.cars:
		var p: Vector3 = race.road.point(car.s,car.lane)
		draw_circle(Vector2(p.x,p.z)*scale_map,5 if car.id==0 else 3,mint if car.id==0 else Color("ff5481"))
	draw_set_transform(Vector2.ZERO)
	for action in controls:
		var rect: Rect2 = controls[action]
		draw_rect(rect,Color("117d83de") if held.has(action) else Color("111329bc"))
		draw_rect(rect,mint,false,2)
		label_at(rect.position+Vector2(10,46),action,17)
	for i in 2:
		var id: int = bag.main if i==0 else bag.defense
		var text := "—" if id<0 else "%s  %s" % [race.items.ITEMS[id][1],race.items.ITEMS[id][0]]
		if i==0 and bag.rolling>0: text = "FUNK  "+str(race.items.ITEMS[int(clock*20)%11][1])
		if i==0 and bag.charges>1: text += " ×"+str(bag.charges)
		label_at(Vector2(w-188,32+i*26),text,18,mint)
	label_at(Vector2(28,h-114),"DRIFT  "+str(floori(r.charge))+"   %d km/h" % int(r.speed*3.6))
	if clock<0.7:
		label_at(Vector2(w/2-65,128),"ROT" if clock< -1 else ("GELB" if clock<0 else "GRÜN"),40)
	elif bag.nitro>0 and bag.nitro<1.2: label_at(Vector2(w/2-85,128),"ÜBERNEHMEN!",23)
	elif r.finish>0: label_at(Vector2(w/2-56,128),"ZIEL!",38,mint)
	elif r.boost>0: label_at(Vector2(w/2-45,h-96),"BOOST",20,mint)
