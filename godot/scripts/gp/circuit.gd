extends RefCounted

var line := PackedVector3Array()
var arc := PackedFloat64Array([0.0])
var length := 0.0
var width := 0.0
var round_index := 0
var track_id := ""

func load_track(data: Dictionary) -> bool:
	if not line.is_empty() or data.get("version")!=1 or not data.get("line") is Array: return false
	if data.line.size()!=128 or not data.get("track") is String or data.track.length()!=36: return false
	if typeof(data.get("round")) not in [TYPE_FLOAT,TYPE_INT] or float(data.round) not in [0.0,1.0,2.0,3.0]: return false
	if typeof(data.get("width")) not in [TYPE_FLOAT,TYPE_INT]: return false
	width = data.width
	if not (width>=18 and width<=28): return false
	round_index = int(data.round)
	track_id = data.track
	for row in data.line:
		if not row is Array or row.size()!=3: return false
		for v in row:
			if typeof(v) not in [TYPE_FLOAT,TYPE_INT] or not absf(v)<1000: return false
		line.append(Vector3(row[0],row[1],row[2]))
	for i in line.size():
		var delta := line[(i+1)%128]-line[i]
		var d := delta.length()
		if d<1 or d>18 or absf(delta.y)>d*0.22: return false
		if delta.normalized().dot((line[i]-line[i-1]).normalized())<0.94: return false
		length += d
		arc.append(length)
	return length>=300 and length<=1600 and typeof(data.get("length")) in [TYPE_INT,TYPE_FLOAT] and absf(length-data.length)<0.01

func sample(s: float) -> Vector3:
	var t := fposmod(s,length)
	var i := clampi(arc.bsearch(t,false)-1,0,127)
	return line[i].lerp(line[(i+1)%128],(t-arc[i])/(arc[i+1]-arc[i]))

func direction(s: float) -> Vector3:
	return (sample(s+3)-sample(s-3)).normalized()

func point(s: float, lane: float) -> Vector3:
	return sample(s)+direction(s).cross(Vector3.UP).normalized()*lane

func curvature(s: float) -> float:
	return direction(s-7).signed_angle_to(direction(s+7),Vector3.UP)/14.0
