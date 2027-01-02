extends Control
var race
var held := {}
var pointers := {}
var clock := -3.0
var result_time := 0.0
var result := "":
	set(value):
		result = value
		result_time = 0.0
var toast := ""
var toast_time := 0.0

func announce(text: String) -> void:
	toast = text
	toast_time = 1.15

func _process(dt: float) -> void:
	toast_time = maxf(0,toast_time-dt)
	if not result.is_empty() and result_time<1.6:
		result_time += dt
		queue_redraw()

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
		["DRIFT",w-312,h-96],["ITEM",w-104,h-176],["DEF",w-198,h-176]]:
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
		results(w,h,mint)
		return
	if toast_time>0: label_at(Vector2(w/2-100,106),toast,21,mint)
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
		if clock<0 and action!="GAS": continue
		var color := mint if action!="BREMSE" else Color("ff708f")
		var mid := rect.get_center()
		var radius := 38 if action in ["GAS","◀","▶"] else 34
		draw_circle(mid,radius,Color("117d83de") if held.has(action) else Color("111329bc"),true,-1,true)
		draw_arc(mid,radius,0,TAU,48,color,2.5,true)
		if action in ["◀","▶"]:
			var sign_x := 1 if action=="▶" else -1
			draw_polyline(PackedVector2Array([mid+Vector2(-8*sign_x,-14),mid+Vector2(8*sign_x,0),mid+Vector2(-8*sign_x,14)]),color,6,true)
		else:
			var width := ThemeDB.fallback_font.get_string_size(action,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x
			label_at(mid+Vector2(-width/2,5),action,14)
	for i in 2:
		var id: int = bag.main if i==0 else bag.defense
		var text := ("ITEM   ·   LEER" if i==0 else "DEF   ·   LEER") if id<0 else "%s  %s" % [race.items.ITEMS[id][1],race.items.ITEMS[id][0]]
		if i==0 and bag.rolling>0: text = "FUNK  "+str(race.items.ITEMS[int(clock*20)%11][1])
		if i==0 and bag.charges>1: text += " ×"+str(bag.charges)
		label_at(Vector2(w-188,32+i*26),text,18,mint)
	label_at(Vector2(28,h-114),"DRIFT  "+str(floori(r.charge))+"   %d km/h" % int(r.speed*3.6))
	for i in 3:
		draw_rect(Rect2(28+i*48,h-106,43,5),Color("18203e"))
		draw_rect(Rect2(28+i*48,h-106,43*clampf(r.charge-i,0,1),5),[mint,Color.GOLD,Color("ff5175")][i])
	var effect := ""
	for spec in [["NITRO",bag.nitro],["JAMMER",bag.jammer],["KEVLAR",bag.kevlar],["RAM",bag.ram],["ÖL",bag.oil],["REIFEN",bag.flat],["COOLDOWN",bag.cooldown]]:
		if spec[1]>0:
			effect = "%s  %.1f s" % spec
			break
	if bag.towing: effect = "NACHZIEHEN"
	label_at(Vector2(w-188,90),effect,16)
	if clock<0.7:
		label_at(Vector2(w/2-54,86),"ROT" if clock< -1 else ("GELB" if clock<0 else "GRÜN"),28)
	elif bag.nitro>0 and bag.nitro<1.2: label_at(Vector2(w/2-85,128),"ÜBERNEHMEN!",23)
	elif r.finish>0: label_at(Vector2(w/2-56,128),"ZIEL!",38,mint)
	elif r.boost>0: label_at(Vector2(w/2-45,h-96),"BOOST",20,mint)


func results(w: float,h: float,mint: Color) -> void:
	var lines := result.split("\n")
	var podium := result.begins_with("GRAND PRIX") and lines.size()>=8
	var left := w/2-260 if not podium else w*0.43
	draw_rect(Rect2(0,0,w,h),Color("100e22b8"))
	draw_rect(Rect2(left-18,12,530,h-24),Color("101328ed"))
	var y := 52.0
	for i in lines.size():
		var reveal := smoothstep(i*0.065,i*0.065+0.28,result_time)
		if reveal>0:
			var text := lines[i]
			var fs := 18 if text.length()<46 else 15
			label_at(Vector2(left+36*(1-reveal),y),text,fs,mint if i==0 else Color.WHITE)
		y += 29
	if podium:
		var middle := left/2
		var colors := [Color("ffcf54"),Color("c4e6f4"),Color("ee9354")]
		for i in 3:
			var x: float = middle+[0.0,-105.0,105.0][i]
			var height := (123.0-31*i)*smoothstep(0.1,1.1,result_time)
			var top := h*0.77-height
			draw_rect(Rect2(x-49,top,98,height),colors[i])
			label_at(Vector2(x-8,top+34),str(i+1),26)
			var name_text := lines[i+2].split(" ",false)[1]
			label_at(Vector2(x-24,top-12),name_text,18,colors[i])
		var gold: Color = colors[0]
		var center := Vector2(middle,90)
		for side in [-1,1]:
			draw_arc(center+Vector2(23*side,0),17,0,TAU,32,gold,5,true)
		draw_colored_polygon(PackedVector2Array([center+Vector2(-30,-25),center+Vector2(30,-25),
			center+Vector2(17,15),center+Vector2(0,26),center+Vector2(-17,15)]),gold)
		draw_line(center+Vector2(0,20),center+Vector2(0,40),gold,8)
		draw_rect(Rect2(center+Vector2(-21,39),Vector2(42,8)),gold)
	draw_rect(Rect2(left,h-79,465,52),Color("087d77"))
	label_at(Vector2(left+90,h-46),"ZURÜCK IN DIE AR-WELT",20)
