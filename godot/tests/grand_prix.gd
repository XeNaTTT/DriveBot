extends SceneTree
const Session = preload("res://scripts/gp/race_session.gd")
const Circuit = preload("res://scripts/gp/circuit.gd")

func _init() -> void:
	var folder := OS.get_environment("GP_FIXTURES")
	if folder.is_empty():
		push_error("Run tools/grand_prix/stress.sh to generate Swift fixtures")
		quit(1)
		return
	var slowest := 0.0
	for i in 400:
		var course := Circuit.new()
		var race := Session.new()
		var data = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join(str(i)+".json")))
		if not data is Dictionary or not course.load_track(data) or not race.setup(course):
			print(course.line.size(), " points, length ",course.length, " cars ",race.cars.size())
			push_error("Invalid grid or track "+str(i))
			quit(1)
			return
		for tick in 7500:
			race.step(1.0/30,true)
			if race.cars[race.order.back()].finish>0: break
		for r in race.cars:
			if r.finish<=0 or not is_finite(r.best):
				push_error("DNF on "+str(i)+" driver "+str(r.id))
				quit(1)
				return
			slowest = maxf(slowest,r.finish)
		if i%50==0: print("Race ",i," slowest ",slowest)
	print("2400 finishes on 400 circuits, slowest ",slowest)
	quit()
