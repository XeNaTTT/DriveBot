extends RefCounted
const Circuit = preload("res://scripts/gp/circuit.gd")
const NAMES = ["Du","Luz","Rio","Mika","Nico","Sol"]
const MASS = [1.0,1.08,0.96,1.13,1.3,0.88]
const LINE = [0.0,-0.48,0.25,0.56,-0.19,0.08]
class Racer:
	var id: int
	var s: float
	var lane: float
	var speed := 0.0
	var lateral := 0.0
	var boost := 0.0
	var charge := 0.0
	var drift := 0.0
	var longest := 0.0
	var air := 0.0
	var damage := 0.0
	var finish := 0.0
	var lap_time := 0.0
	var best := INF
	var steer := 0.0
	var gas := 0.0
	var brake := false
	var slide := false
	var reaction := 0.0
	var corner := 0.0
	var impact := 0.0
	var safe := 0.0
	var passes := 0
	var roll := 0.0
	var stuck := 0.0
	var fork := 0.0
	var last_safe_lane := 0.0

var items := preload("res://scripts/gp/items.gd").new()
var road: Circuit
var cars: Array[Racer] = []
var elapsed := 0.0
var laps := 3
var order := [0,1,2,3,4,5]
var distance := 0.0

func setup(track: Circuit) -> bool:
	road = track
	laps = clampi(roundi(1890/road.length),2,6)
	distance = road.length*laps
	for i in 6:
		var r := Racer.new()
		r.id = i
		r.s = -4.0-10.0*floori(i/2.0)-2.0*(i%2)
		r.safe = r.s
		r.last_safe_lane = r.lane
		r.lane = -3.4 if i%2==0 else 3.4
		for other in cars:
			if road.point(r.s,r.lane).distance_to(road.point(other.s,other.lane))<6.4: return false
		cars.append(r)
	return true

func ai(r: Racer, dt: float) -> void:
	r.reaction -= dt
	if r.reaction>0: return
	r.reaction = 0.09+0.018*r.id
	var bend := road.curvature(r.s+9)
	var limit := sqrt((8.5+0.42*r.id)/maxf(0.001,absf(bend)))
	var goal: float = LINE[r.id]*road.width*0.38-clampf(bend*75,-2.0,2.0)
	var near := 25.0
	for other in cars:
		if other==r or other.finish>0: continue
		var gap := wrapf(other.s-r.s,-road.length/2,road.length/2)
		if gap>0 and gap<near:
			near = gap
			if gap>15: goal = other.lane
			elif absf(other.lane-r.lane)<4.4:
				goal = other.lane+(-5.3 if other.lane>0 else 5.3)
				if gap<7: limit = minf(limit,other.speed+0.4)
	var progress := fposmod(r.s,road.length)/road.length
	if progress>0.63 and progress<0.79:
		goal = road.width*(-0.28 if r.boost>0 or r.id in [1,4] else 0.26)
	goal = clampf(goal,-road.width*0.36,road.width*0.36)
	r.steer = clampf((goal-r.lane)*0.46-r.lateral*0.13,-1,1)
	r.gas = 1.0 if r.speed<limit else 0.0
	r.brake = r.speed>limit+1.6
	r.slide = absf(bend)>0.015 and r.speed>11

func step(dt: float, autopilot := false) -> void:
	elapsed += dt
	for r in cars:
		if r.finish>0: continue
		if autopilot or r.id!=0 or items.slots[r.id].nitro>0: ai(r,dt)
	items.update(self,dt,autopilot)
	for r in cars:
		if r.finish>0: continue
		var bag := items.slots[r.id]
		if bag.oil>0:
			r.lateral += sin(bag.oil*6)*dt*32
			if r.boost>0 or r.lateral*r.steer<0: bag.oil = maxf(0,bag.oil-2*dt)
		if r.roll>0:
			r.roll = maxf(0,r.roll-dt)
			if r.roll==0: recover(r)
			continue
		if r.speed<0.4 and r.gas>0: r.stuck += dt
		else: r.stuck = 0
		if r.stuck>3: recover(r)
		var draft := false
		for other in cars:
			if other==r or other.finish>0: continue
			var gap := fposmod(other.s-r.s,road.length)
			if gap>5 and gap<18 and absf(other.lane-r.lane)<2.2: draft = true
		r.boost = maxf(0,r.boost-dt)
		r.impact = maxf(0,r.impact-dt)
		if r.slide and r.speed>8 and r.air<=0:
			r.drift += dt
			r.longest = maxf(r.longest,r.drift)
			r.charge = minf(3.0,r.charge+dt*(0.6+absf(r.steer)))
		else:
			if r.charge>=1: r.boost = maxf(r.boost,floorf(r.charge)*0.52)
			r.charge = 0
			r.drift = 0
		var cap: float = 15.6+0.26*r.id+(2 if draft else 0)+(7 if r.boost>0 else 0)
		var u := fposmod(r.s,road.length)/road.length
		var dirt := absf(r.lane)>road.width*0.39 or (u>=0.68 and u<=0.78 and r.lane<0)
		if dirt and r.boost<=0: cap *= 0.68
		if u>=0.68 and u<=0.78 and r.lane<0 and r.boost>0: cap *= 1.18
		var curve := road.curvature(r.s)
		var turn_limit := sqrt((8.4+0.38*r.id)/maxf(0.001,absf(curve)))
		if r.boost==0: cap = minf(cap,turn_limit+(2.0 if r.slide else 0.0))
		cap *= 1.0+0.015*bag.toll
		if bag.flat>0: cap *= 0.45
		var force: float = (9.5*r.gas-1.6)/MASS[r.id]+(10 if r.boost>0 else 0)
		if r.brake: force -= 4 if r.slide else 15
		r.speed = maxf(0,r.speed+dt*force) if r.speed<cap or force<0 else r.speed
		if r.speed>cap: r.speed = move_toward(r.speed,cap,dt*19)
		r.lateral = move_toward(r.lateral,r.steer*minf(8,r.speed*0.65),dt*(10 if r.slide else 23))
		var outward := curve*r.speed*r.speed*0.29
		r.lane += (r.lateral+outward)*dt
		if u>=0.68 and u<=0.78:
			if r.fork==0: r.fork = -1 if r.lane<0 else 1
			if r.lane*r.fork<2.35:
				r.lane = r.fork*2.35
				r.lateral = 0
		else: r.fork = 0
		var bound := road.width*0.5-2
		if absf(r.lane)>bound:
			r.lane = clampf(r.lane,-bound,bound)
			r.lateral *= -0.5
			if r.impact<=0:
				if r.speed>21 and r.air>0: r.roll = 0.95
				r.speed *= 0.74
				r.damage = minf(1,r.damage+0.1)
				r.impact = 0.6
		var old := r.s
		# Offset lanes travel different arc lengths. Tight inside lines save distance.
		r.s += r.speed*dt/clampf(1+curve*r.lane,0.82,1.18)
		if r.air>0:
			r.air = maxf(0,r.air-dt)
			if r.air==0: r.boost = maxf(r.boost,0.45)
		elif absf(r.lane)<4 and r.speed>10 and crossed(old,r.s,0.55): r.air = 0.85
		if crossed(old,r.s,0.23): r.boost = maxf(r.boost,0.85)
		if r.air==0 and r.impact==0 and absf(r.lane)<bound-1 and r.fork==0:
			r.safe = r.s
			r.last_safe_lane = r.lane
		if floori(old/road.length)<floori(r.s/road.length):
			if old>=0: r.best = minf(r.best,elapsed-r.lap_time)
			r.lap_time = elapsed
		if r.s>=distance:
			r.finish = elapsed-(r.s-distance)/maxf(0.01,r.speed)
	for a in cars:
		for b in cars:
			if a.id<b.id: collide(a,b)
	var previous := order.duplicate()
	order.sort_custom(ahead)
	for r in cars:
		r.passes += maxi(0,previous.find(r.id)-order.find(r.id))

func recover(r: Racer) -> void:
	r.s = minf(r.s,r.safe)
	r.lane = r.last_safe_lane
	r.speed = 0
	r.lateral = 0
	r.stuck = 0
	r.air = 0
	r.fork = 0
	r.impact = 0.75
	items.slots[r.id].shield = 1.0

func crossed(a: float,b: float,fraction: float) -> bool:
	return floori(a/road.length-fraction)<floori(b/road.length-fraction)

func ahead(i: int,j: int) -> bool:
	var a := cars[i]
	var b := cars[j]
	if a.finish>0: return b.finish==0 or a.finish<b.finish
	return b.finish==0 and a.s>b.s

func collide(a: Racer,b: Racer) -> void:
	if a.roll>0 or b.roll>0 or a.finish>0 or b.finish>0 or absf(a.air-b.air)>0.2: return
	var ds := wrapf(b.s-a.s,-road.length/2,road.length/2)
	var dx := b.lane-a.lane
	if absf(ds)>=5.6 or absf(dx)>=3.6: return
	var sign_x := 1.0 if dx>=0 else -1.0
	var push := (3.6-absf(dx))*sign_x
	var bound := road.width*0.5-2
	var attacker := a if ds>0 else b
	var victim := b if ds>0 else a
	var guard_bag := items.slots[victim.id]
	if items.slots[attacker.id].ram>0 and guard_bag.shield<=0:
		if guard_bag.kevlar>0: guard_bag.kevlar = 0
		else: victim.lateral += 8*sign_x*(1 if victim==b else -1)
		guard_bag.shield = 1.2
	if guard_bag.towing:
		items.hit(attacker,guard_bag.main)
		guard_bag.main = -1
		guard_bag.towing = false
	var share: float = MASS[b.id]/(MASS[a.id]+MASS[b.id])
	a.lane = clampf(a.lane-push*share,-bound,bound)
	b.lane = clampf(b.lane+push*(1-share),-bound,bound)
	if ds>0: a.speed = minf(a.speed,b.speed+0.1)
	else: b.speed = minf(b.speed,a.speed+0.1)
	a.lateral -= sign_x*0.6
	b.lateral += sign_x*0.6
