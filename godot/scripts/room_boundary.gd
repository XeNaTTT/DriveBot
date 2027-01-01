extends RefCounted

# Merge collinear perimeter edges, including internal holes. Keep shared
# borders completely open. One static collision shape per continuous run.
const DIRECTIONS := [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]

static func runs(cells: Dictionary) -> Array:
	var result := []
	for direction: Vector2i in DIRECTIONS:
		var tangent := Vector2i(-direction.y,direction.x)
		for tile: Vector2i in cells:
			if cells.has(tile+direction): continue
			var prev := tile-tangent
			if cells.has(prev) and not cells.has(prev+direction): continue
			var count := 1
			var cursor := tile+tangent
			while cells.has(cursor) and not cells.has(cursor+direction):
				count += 1
				cursor += tangent
			result.append([tile,direction,tangent,count])
	return result

static func build(city, cells: Dictionary, width: float) -> void:
	var furniture := 0
	for run in runs(cells):
		var start: Vector2i = run[0]
		var side: Vector2i = run[1]
		var along: Vector2i = run[2]
		var count: int = run[3]
		var normal := Vector3(side.x,0,side.y)
		var axis := Vector3(along.x,0,along.y)
		var center := (Vector3(start.x,0,start.y)+axis*(count-1)*0.5+normal*0.5)*width
		var span := axis.abs()*(count*width+0.12)
		var thickness := normal.abs()
		# The invisible upper section catches jumps without hiding the camera.
		city.collider(center+normal*0.4+Vector3.UP*15, span+thickness*0.9+Vector3.UP*32)
		city.box(center+normal*0.4+Vector3.UP*3.5,span+thickness*0.9+Vector3.UP*7,Color("eed9bb"))
		city.box(center+Vector3.UP*0.56,span+thickness*0.3+Vector3.UP*1.12,Color("79472e"))
		if furniture >= 32 or count<2 or posmod(start.x*11+start.y*7+side.y,3)!=0: continue
		# A low cabinet sits flush against the outside of the wall.
		furniture+=1
		var base := center+normal*2.7
		city.box(base+Vector3.UP*5,axis.abs()*14+thickness*5+Vector3.UP*10,Color("995739"))
		city.box(base+Vector3.UP*10,axis.abs()*14.4+thickness*5.3+Vector3.UP*0.5,Color("e9ab70"))
		for i in [8,9]:
			city.box(center+Vector3.UP*i,axis.abs()*3+thickness*0.6+Vector3.UP*0.22,Color("553625"))
