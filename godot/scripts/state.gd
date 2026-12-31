extends RefCounted

static func read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	return data if data is Dictionary else {}

static func number(v, lo := -10000.0, hi := 10000.0) -> bool:
	return (v is float or v is int) and is_finite(v) and v >= lo and v <= hi

static func integer(v, limit: int) -> bool:
	return number(v, 0, limit) and floor(v) == v

static func vector(v, count := 3) -> bool:
	if not v is Array or v.size() != count:
		return false
	for x in v:
		if not number(x): return false
	return true

static func point(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])

static func identifier(s) -> bool:
	return s is String and s.length() > 0 and s.length() <= 64

static func vehicle(d: Dictionary) -> bool:
	if d.size() != 11 or d.get("version") != 1 or not identifier(d.get("id")): return false
	for key in ["position","linearVelocity","angularVelocity"]:
		if not vector(d.get(key)): return false
	var q = d.get("rotation")
	if not vector(q,4) or q.min() < -1 or q.max() > 1 or abs(Quaternion(q[0],q[1],q[2],q[3]).length_squared()-1.0) > 0.001: return false
	var t = d.get("miniTurbo")
	var tune = d.get("tuning")
	if not (t is Dictionary and t.size()==2 and tune is Dictionary and tune.size()==1): return false
	if not integer(t.get("tier"),3) or not integer(t.get("ticks"),108): return false
	if (t.tier == 0) != (t.ticks == 0): return false
	return integer(tune.get("engine"),3) and number(d.get("nos"),0,1) and number(d.get("damage"),0,1) and integer(d.get("driftCharge"),150)

static func world(d: Dictionary) -> bool:
	if d.size()!=3 or d.get("version")!=1 or not identifier(d.get("id")): return false
	if not d.get("chunks") is Array or d.chunks.is_empty() or d.chunks.size()>64: return false
	var total := 0
	for c in d.chunks:
		if not c is Dictionary or c.size()!=4 or not identifier(c.get("id")): return false
		for k in ["surfaces","obstacles","portals"]:
			if not c.get(k) is Array or c[k].size()>64: return false
			total += c[k].size()
			if total>64: return false
			for b in c[k]:
				if not b is Dictionary: return false
				if k=="portals":
					if b.size()!=2 or not vector(b.get("position")) or not identifier(b.get("destination")): return false
				else:
					if not vector(b.get("center")) or not vector(b.get("size")) or b.size.min()<=0: return false
					if k=="surfaces" and (b.size()!=3 or not identifier(b.get("material"))): return false
					if k=="obstacles" and b.size()!=2: return false
	return true

static func arrival_speed(data: Variant) -> float:
	if not data is Dictionary or data.get("chapter")!=1 or data.get("energy")!=100: return 0
	var speed = data.get("speed")
	return float(speed) if number(speed,2,26) else 0.0
