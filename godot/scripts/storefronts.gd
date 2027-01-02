extends RefCounted

const GOODS := ["NOS","Motorrad","Sirene","Flügel","Rakete"]
const PRICE := [50,250,150,150,300]
const COLORS := ["983f32","24585a","345174","397267","884334"]

static func dress(city, body: StaticBody3D, item: int, size: Vector3) -> void:
	var front := body.basis.z
	var door := body.position + front*size.z*0.5
	door.y = 0
	body.set_meta("entrance",door)
	var face := door+Vector3.UP*(size.y+0.38)
	var width := size.x*0.96
	city.oriented_box(face,Vector3(width,1.16,0.23),Color(COLORS[item]),body.basis)
	for side in [-1,1]:
		city.oriented_box(face+Vector3.UP*0.51*side,Vector3(width,0.055,0.25),Color("eac896"),body.basis)
	var sign := Label3D.new()
	sign.text = "%s   ·   $%d" % [GOODS[item].to_upper(),PRICE[item]]
	sign.font_size = 60
	sign.pixel_size = minf(0.011,width/615.0)
	sign.modulate = Color("fff0d3")
	sign.outline_size = 3
	sign.transform = Transform3D(body.basis,face+front*0.13)
	city.add_child(sign)
	# Mark the door at pavement level, on the playable side of the scan border.
	var step := door+front*1.7+Vector3.UP*0.10
	city.oriented_box(step,Vector3(2.4,0.03,1.35),Color("265355"),body.basis)
	for side in [-1,1]:
		var stripe: Vector3 = step+body.basis.x*0.26*side+Vector3.UP*0.02
		city.oriented_box(stripe,Vector3(0.73,0.02,0.12),Color("ffdfa3"),body.basis.rotated(Vector3.UP,-side*0.59))
