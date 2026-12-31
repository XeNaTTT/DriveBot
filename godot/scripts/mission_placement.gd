extends RefCounted

const COAST := {
	"gas":Vector2(9,0), "shop":Vector2(-9,0), "bay":Vector2(-8,-9),
	"ne":Vector2(9,30), "nw":Vector2(-9,30), "se":Vector2(9,-30), "sw":Vector2(-9,-30),
	"north":Vector2(0,46), "south":Vector2(0,-46), "west":Vector2(-5,0),
	"left":Vector2(-4,28), "right":Vector2(4,20), "approach":Vector2(0,3), "ramp":Vector2(0,14)
}
const DIRS := [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]
var connected := {}
var points := []
var scan := false
var open_track := false

func _init(cells:Dictionary):
	scan = cells.has(Vector2i.ZERO)
	if not scan: return
	var queue := [Vector2i.ZERO]
	connected[Vector2i.ZERO] = true
	var i := 0
	while i < queue.size():
		var p:Vector2i = queue[i]
		i += 1
		if p != Vector2i.ZERO: points.append(Vector2(p)*12)
		for dir in DIRS:
			var n:Vector2i = p+dir
			if cells.has(n) and not connected.has(n):
				connected[n] = true
				queue.append(n)
	# A clear central corridor gives the van room to accelerate and drift.
	open_track=true
	for x in range(-2,3):
		for z in range(-4,5):
			if not connected.has(Vector2i(x,z)): open_track=false
	if points.size()<3:
		points.append_array([Vector2(0,4),Vector2(0,-4)])

# Return a shortest chain of cell centers, including the final precise target.
func route(a:Vector2,b:Vector2) -> Array:
	if not scan: return [b]
	var start := Vector2i((a/12).round())
	var finish := Vector2i((b/12).round())
	var path := [b]
	if start==finish: return path
	var queue := [finish]
	var next := {}
	next[finish] = finish
	var i := 0
	while i<queue.size() and not next.has(start):
		var cur:Vector2i = queue[i]
		i+=1
		for d in DIRS:
			var n:Vector2i = cur+d
			if connected.has(n) and not next.has(n):
				next[n]=cur
				queue.append(n)
	while next.has(start) and next[start]!=finish:
		start=next[start]
		path.append(Vector2(start)*12)
	path.reverse()
	return path

func layout(job:Dictionary,seed_value:int,reverse:bool) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var pool := points.duplicate() if scan else [COAST.ne,COAST.nw,COAST.se,COAST.sw,COAST.gas,COAST.shop,COAST.north,COAST.south]
	var result := []
	var places := {}
	var last := Vector2(0,-3)
	for step in job.steps:
		var kind:String=step[0]
		var label:String=step[1]
		var key:String=step[2]
		if reverse and key in ["ne","sw"]: key="sw" if key=="ne" else "ne"
		var pos:Vector2=COAST[key]
		if scan or job.has("unlock"):
			if scan and job.get("choose_route",false) and places.is_empty():
				places["ne"]=pool[0]
				places["sw"]=pool[-1]
			if not places.has(key) or places[key]==last:
				var index:=rng.randi_range(0,pool.size()-1)
				if pool[index]==last: index=(index+1)%pool.size()
				places[key]=pool[index]
			pos=places[key]
		if scan:
			label=label.replace("Tankstelle","Abholstation").replace("Hotel","Treffpunkt")
			label=label.replace("Rally Customs","der Servicezone").replace("Werkstatt","Servicezone")
			if kind=="ramp" or (not open_track and kind in ["speed","drift","boost","nos"]):
				kind="precision"
				label="Präzisionstor durchfahren"
		result.append({"kind":kind,"label":label,"pos":pos})
		last=pos
	return result
