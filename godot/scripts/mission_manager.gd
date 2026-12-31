extends RefCounted
const Placement = preload("res://scripts/mission_placement.gd")
const Progress = preload("res://scripts/mission_progress.gd")
var jobs:Array=preload("res://scripts/state.gd").read("res://data/missions.json").jobs
var progress := Progress.new()
var map:Placement
var id := -1
var index := 0
var difficulty := 0
var steps := []
var elapsed := 0.0
var limit := 0.0
var active := false
var clean := true
var precise := true
var tier := 0
var hold := 0.0
var inside := false
var hint := false
var score := 0
var combo := 0
var last_score := -100.0
var result := ""
var reverse := false
var seed_value := 0
var previous := Vector2.ZERO
var navigation := Vector2.ZERO
var cell := Vector2i.MAX
var distance := 0.0
var drift_seen := false

func setup(cells:Dictionary) -> void:
	map=Placement.new(cells)
	progress.load_data()

func unlocked(n:int) -> bool:
	var required:int=jobs[n].get("unlock",n)
	return required==0 or progress.data.stars.has(str(required-1))

func points() -> int:
	var total:=0
	for n in 6:
		if progress.data.stars.has(str(n)): total+=int(jobs[n].reward)
	return total

func start(n:int,pos:Vector2,level:=0,swap:=false,resume_run:=false) -> void:
	if n<0 or n>=jobs.size() or not unlocked(n): return
	id=n
	difficulty=clampi(level,0,2)
	var saved:Dictionary=progress.data.resume
	var restore:bool=resume_run and saved.get("id")==n and n<6
	reverse=saved.get("reverse",false) if restore else swap
	seed_value=int(saved.get("seed",1)) if restore else randi()
	steps=map.layout(jobs[id],seed_value,reverse)
	index=clampi(int(saved.get("index",0)),0,steps.size()-1) if restore else 0
	var length_m:=0.0
	var cursor:=pos
	for step in steps:
		for p in map.route(cursor,step.pos):
			length_m+=cursor.distance_to(p)
			cursor=p
	limit=(25+steps.size()*7+length_m/4.5)*([1.3,1.0,0.8][difficulty] if id>=6 else 1.0)
	if id==7 and (not map.scan or map.open_track): limit=[105,80,60][difficulty]
	elapsed=limit*clampf(float(saved.get("fraction",0)),0,1) if restore else 0.0
	clean=saved.get("clean",true) if restore else true
	precise=saved.get("precise",true) if restore else true
	tier=int(saved.get("tier",0)) if restore else 0
	hint=saved.get("hint",false) if restore else false
	score=0
	combo=0
	last_score=-100
	active=true
	result=""
	begin_step(pos)

func begin_step(pos:Vector2) -> void:
	previous=pos
	cell=Vector2i.MAX
	hold=0
	inside=false
	drift_seen=false
	update_navigation(pos)
	if id<6: checkpoint()

func checkpoint() -> void:
	if not active or id>=6: return
	progress.data.resume={"id":id,"index":index,"fraction":elapsed/limit,"seed":seed_value,"reverse":reverse,"clean":clean,"precise":precise,"hint":hint,"tier":tier}
	progress.save()

func reset(pos:Vector2) -> void:
	clean=false
	hold=0
	previous=pos
	cell=Vector2i.MAX

func update_navigation(pos:Vector2) -> void:
	var target:Vector2=steps[index].pos
	distance=pos.distance_to(target)
	var now:=Vector2i((pos/12).round())
	if now!=cell:
		cell=now
		navigation=map.route(pos,target)[0]

func tick(dt:float,pos:Vector2,speed:float,turbo:int,nos:bool,height:float) -> void:
	if not active: return
	elapsed+=dt
	if jobs[id].get("timed",false) and elapsed>=limit:
		finish(false)
		return
	update_navigation(pos)
	var step:Dictionary=steps[index]
	var kind:String=step.kind
	var radius:=1.65 if kind in ["precision","park","cone"] else 2.5
	var near:=distance<=radius
	# Measure the swept vehicle center so fast crossings still count.
	var done:=near or (previous!=pos and Geometry2D.get_closest_point_to_segment(step.pos,previous,pos).distance_to(step.pos)<=radius)
	if kind=="cone" and absf(pos.y-step.pos.y)<2 and absf(absf(pos.x-step.pos.x)-3)<1.5: precise=false
	if id==4 and inside and distance>5: precise=false
	if distance<(radius if kind=="park" else 5.0): inside=true
	tier=maxi(tier,turbo)
	match kind:
		"park":
			if not near and inside and distance>2.5: precise=false
			hold=hold+dt if near and speed<0.7 else 0.0
			done=hold>=1
		"speed": done=speed>=12.5
		"drift":
			done=turbo>0 and not drift_seen
		"boost": done=turbo>0 and speed>1
		"nos": done=nos and speed>1
		"ramp": done=done and height>1.3
	drift_seen=turbo>0
	previous=pos
	if not done: return
	if id==7:
		combo=combo+1 if elapsed-last_score<=12 else 1
		score+=maxi(1,turbo)*combo*100
		last_score=elapsed
	index+=1
	if index==steps.size(): finish(true)
	else:
		begin_step(pos)
		drift_seen=turbo>0

func bonuses() -> Array:
	match id:
		0: return [clean,precise]
		1: return [elapsed<=limit*0.7,not hint]
		2: return [clean if map.scan and not map.open_track else tier>=2,precise]
		3: return [elapsed<=limit*0.8,clean]
		4: return [precise,elapsed<=limit*0.85]
		_: return [clean,elapsed<=limit*0.7]

func finish(won:bool) -> void:
	if not active: return
	active=false
	var data:Dictionary=progress.data
	if id<6: data.resume={}
	if not won:
		result="Zeit abgelaufen"
	elif id<6:
		var stars:=1+bonuses().count(true)
		var reward:int=0 if data.stars.has(str(id)) else jobs[id].reward
		data.stars[str(id)]=maxi(stars,int(data.stars.get(str(id),0)))
		result="%s   ·   +%d PTS\n%s" % ["★".repeat(stars),reward,jobs[id].end]
	else:
		var key:="%d-%d-%d" % [id,difficulty,int(map.scan)+int(map.open_track)]
		var value:=float(score) if id==7 else elapsed
		var best:=float(data.records.get(key,value))
		data.records[key]=maxf(value,best) if id==7 else minf(value,best)
		result=jobs[id].end+("\n%d Punkte · Rekord %d" if id==7 else "\n%.1f s · Bestzeit %.1f s") % [value,data.records[key]]
	progress.save()
