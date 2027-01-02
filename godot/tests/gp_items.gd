extends SceneTree
const Session = preload("res://scripts/gp/race_session.gd")
const Circuit = preload("res://scripts/gp/circuit.gd")
var failures := 0
func check(ok: bool) -> void:
	if not ok:
		failures += 1
		push_error("Item check failed")

func _init() -> void:
	var road := Circuit.new()
	road.length = 640
	road.width = 22
	road.line.resize(128)
	for i in 128:
		road.line[i] = Vector3(sin(i*TAU/128)*102,0,cos(i*TAU/128)*102)
		road.arc.append((i+1)*5)
	for id in 11:
		var race := Session.new()
		check(race.setup(road))
		var items := race.items
		var bag := items.slots[0]
		var car := race.cars[0]
		if id>=8: bag.defense = id
		else:
			bag.main = id
			bag.charges = 1
		items.use(race,car,id>=8)
		check(bag.cooldown>0 and bag.main==-1 and bag.defense==-1)
		match id:
			0,3,4,5,6: check(items.traps.size()==(3 if id==3 else 1))
			1: check(bag.nitro>4)
			2: check(car.boost==1.5)
			7: check(bag.ram==3)
			8:
				items.hit(car,0)
				check(bag.jammer==0 and bag.flat==0)
			9:
				items.hit(car,0)
				items.hit(car,5)
				check(bag.flat==1.5 and bag.oil==0)
			10: check(bag.toll==1)
		items.update(race,10,false)
		check(items.traps.is_empty() and bag.cooldown==0)
		check(items.weights(0,0,1).is_equal_approx(Vector3(0.65,0.25,0.1)))
		check(items.weights(5,150,0.1).is_equal_approx(Vector3(0.1,0.2,0.7)))
	print("Item failures ",failures)
	quit(failures)
