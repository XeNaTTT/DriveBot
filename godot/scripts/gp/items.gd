extends RefCounted

const ITEMS = [
	["Funkruf","POL",3.0,"siren"],["Nitro","N₂O",4.6,"boost"],
	["Schub","»",1.5,"boost"],["Heli","H",4.0,"siren"],
	["Nagelband","▲",2.0,"crunch"],["Ölspur","◒",1.8,"trick"],
	["Ampel-Hack","⇄",2.8,"tap"],["Rammbügel","⇧",3.0,"crunch"],
	["Jammer","∿",3.0,"tap"],["Kevlar","◇",8.0,"pickup"],["Maut","$",0.0,"bank"]
]
class Slots:
	var main := -1
	var defense := -1
	var recent := -1
	var charges := 0
	var rolling := 0.0
	var cooldown := 0.0
	var shield := 0.0
	var jammer := 0.0
	var kevlar := 0.0
	var ram := 0.0
	var nitro := 0.0
	var flat := 0.0
	var oil := 0.0
	var toll := 0
	var towing := false
	var pickups := 0

var slots: Array[Slots] = []
var zones := [0.0,0.0,0.0,0.0,0.0]
var traps: Array[Dictionary] = []
var rng := RandomNumberGenerator.new()
signal sound(id: String)

func _init() -> void:
	rng.seed = 7341
	for i in 6: slots.append(Slots.new())

func weights(rank: int,gap: float,remaining: float) -> Vector3:
	if rank==0: return Vector3(0.65,0.25,0.10)
	var t := smoothstep(15,100,gap*(1.0+0.45*(1-remaining)))
	return Vector3(0.25,0.50,0.25).lerp(Vector3(0.10,0.20,0.70),t)

func roll(race,r) -> void:
	var bag := slots[r.id]
	var rank: int = race.order.find(r.id)
	var lead = race.cars[race.order[0]]
	var w := weights(rank,lead.s-r.s,clampf(1-r.s/race.distance,0,1))
	var chance := rng.randf()
	var pool := [8,9,10] if chance<w.x else ([4,5,6,7] if chance<w.x+w.y else ([2] if rank==0 else [0,1,2,3]))
	if bag.defense>=0: pool = [2,4,5,6,7]
	if bag.main>=0: pool = [8,9,10]
	if bag.toll==3: pool.erase(10)
	if bag.nitro>0: pool.erase(1)
	if bag.ram>0: pool.erase(7)
	if bag.jammer>0: pool.erase(8)
	if bag.kevlar>0: pool.erase(9)
	if pool.size()>1: pool.erase(bag.recent)
	if pool.is_empty(): return
	var id: int = pool[rng.randi_range(0,pool.size()-1)]
	if id>=8: bag.defense = id
	else:
		bag.main = id
		bag.charges = 3 if id==2 and rank>2 else 1

func drop(race,r,id: int,s: float,x: float,width: float,life: float) -> void:
	traps.append({"id":id,"owner":r.id,"s":s,"x":x,"width":width,"life":life,"hit":[]})

func use(race,r,defensive := false,hold := false) -> void:
	var bag := slots[r.id]
	var id := bag.defense if defensive else bag.main
	if id<0 or bag.cooldown>0 or r.finish>0: return
	if hold and id in [4,5]:
		bag.towing = true
		return
	if not defensive: bag.towing = false
	var duration: float = ITEMS[id][2]
	var road = race.road
	match id:
		0:
			var first = race.cars[race.order[0]]
			drop(race,r,id,first.s+32,0,road.width*0.65,6)
		1: bag.nitro = duration
		2: r.boost = maxf(r.boost,duration)
		3:
			for i in 3:
				var target = race.cars[race.order[i]]
				drop(race,r,id,target.s+26,target.lane,4.0,duration)
		4,5: drop(race,r,id,r.s-5,r.lane,4.0,9)
		6:
			r.boost = maxf(r.boost,0.8)
			drop(race,r,id,r.s-4,0,5,duration)
		7: bag.ram = duration
		8: bag.jammer = duration
		9: bag.kevlar = duration
		10: bag.toll = mini(3,bag.toll+1)
	bag.cooldown = duration if id==2 else 0.45
	bag.recent = id
	if defensive: bag.defense = -1
	else:
		bag.charges -= 1
		if bag.charges<=0: bag.main = -1
	if r.id==0: sound.emit(ITEMS[id][3])

func hit(r,id: int) -> void:
	var bag := slots[r.id]
	if bag.shield>0 or r.air>0: return
	if bag.jammer>0:
		bag.jammer = 0
		bag.shield = 1.0
		return
	var duration: float = ITEMS[id][2]
	if id in [0,4]:
		if bag.kevlar>0:
			duration *= 0.5
			bag.kevlar = 0
		bag.flat = duration
		r.speed *= 0.45
	elif id==5: bag.oil = duration
	else:
		r.speed *= 0.68
		duration = 0.8
	bag.shield = duration+1.1

func update(race,dt: float,autopilot: bool) -> void:
	for i in zones.size(): zones[i] = maxf(0,zones[i]-dt)
	for trap in traps:
		trap.life -= dt
		if trap.id==6: trap.x = sin(trap.life*3)*race.road.width*0.28
	traps = traps.filter(func(t): return t.life>0)
	for r in race.cars:
		if r.finish>0: continue
		var bag := slots[r.id]
		for key in ["cooldown","shield","jammer","kevlar","ram","nitro","flat","oil"]:
			bag.set(key,maxf(0,bag.get(key)-dt))
		if bag.rolling>0:
			bag.rolling = maxf(0,bag.rolling-dt)
			if bag.rolling==0: roll(race,r)
		var length: float = race.road.length
		var at := fposmod(r.s,length)/length
		var zone := floori(at*5)
		if absf(at*5-zone-0.5)*length<12 and zones[zone]==0 and bag.rolling==0 and (bag.main<0 or bag.defense<0):
			zones[zone] = rng.randf_range(3,5)
			bag.rolling = 0.8
			bag.pickups += 1
			if r.id==0: sound.emit("pickup")
		var bot: bool = autopilot or r.id!=0
		var danger := false
		for trap in traps:
			if trap.owner==r.id or r.id in trap.hit: continue
			var gap := wrapf(trap.s-r.s,-length/2,length/2)
			if gap>0 and gap<21 and absf(r.lane-trap.x)<trap.width/2+1:
				danger = true
				if bot or bag.nitro>0: r.steer = 1 if r.lane>trap.x else -1
			if absf(gap)<1.5 and absf(r.lane-trap.x)<trap.width/2:
				trap.hit.append(r.id)
				hit(r,trap.id)
		if bot:
			if bag.defense==10 or danger: use(race,r,true)
			if bag.main>=0 and (bag.main!=2 or r.boost==0): use(race,r)
		if bag.nitro>0:
			r.boost = 0.1
			r.gas = 1
			r.brake = false
