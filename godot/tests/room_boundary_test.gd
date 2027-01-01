extends SceneTree
const Boundary = preload("res://scripts/room_boundary.gd")

class SceneProbe:
	var walls := []
	func collider(center: Vector3, size: Vector3) -> void:
		walls.append(AABB(center-size*0.5,size))
	func box(_center: Vector3, _size: Vector3, _color: Color) -> void:
		pass

func _init() -> void:
	var tiles := {}
	for x in range(-2,3):
		for y in range(-2,3):
			if x!=0 or y!=0: tiles[Vector2i(x,y)]=true
	var edges := {}
	for run in Boundary.runs(tiles):
		for offset in run[3]:
			var p: Vector2i = run[0]+run[2]*offset
			var k := Vector4i(p.x,p.y,run[1].x,run[1].y)
			if edges.has(k) or tiles.has(p+run[1]): quit(1); return
			edges[k]=true
	if edges.size()!=24 or Boundary.runs(tiles).size()!=8:
		quit(1)
		return
	var scene := SceneProbe.new()
	Boundary.build(scene,tiles,12.0)
	if scene.walls.size()!=8: quit(1); return
	for edge: Vector4i in edges:
		var point := Vector3(edge.x*12+edge.z*6,1,edge.y*12+edge.w*6)
		var covered := false
		for wall: AABB in scene.walls:
			if wall.has_point(point): covered=true
		if not covered: quit(1); return
	for cell: Vector2i in tiles:
		for wall: AABB in scene.walls:
			if wall.has_point(Vector3(cell.x*12,1,cell.y*12)): quit(1); return
	tiles.erase(Vector2i(1,0))
	tiles.erase(Vector2i(2,0))
	var length := 0
	for run in Boundary.runs(tiles): length+=run[3]
	if length != 26: quit(1); return
	print("PASS: outer walls, internal hole, shared edges, connected recess")
	quit(0)
