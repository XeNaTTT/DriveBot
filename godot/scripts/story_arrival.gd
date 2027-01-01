extends RefCounted

# A short boulevard aligned with the exit arch. Keep the scanned streets beyond it.
static func boulevard(city, cells: Dictionary) -> void:
	for z in range(-1,6):
		cells[Vector2i(0,z)] = true
	for side in [-1,1]:
		for i in 5:
			var z := 7.0+i*12
			city.palm(Vector3(5.5*side,0,z),6.5+i%2)
			city.box(Vector3(side*5.25,0.07,z),Vector3(0.11,0.09,11.6),Color("b65643") if side==1 else Color("ebdaba"),false,0,true)
			if not cells.has(Vector2i(side,i+1)):
				for h in 4:
					city.box(Vector3(side*7.7,2.4+h*1.5,z+5),Vector3(0.12,0.12,6),Color("e5c99d"),false,0,true)
	var sign := Label3D.new()
	sign.text = "THE OTHER SIDE"
	sign.position = Vector3(0,7,43)
	sign.rotation.y = PI
	sign.font_size = 100
	sign.pixel_size = 0.016
	sign.modulate = Color("f3e2be")
	sign.outline_size = 16
	city.add_child(sign)

static func welcome(game) -> void:
	var title := Label.new()
	game.hud.add_child(title)
	title.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	title.position.y = 95
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.add_theme_font_size_override("font_size",27)
	title.add_theme_constant_override("outline_size",8)
	title.add_theme_color_override("font_outline_color",Color("261035"))
	title.text = "WELCOME TO\nTHE OTHER SIDE"
	title.modulate = Color("ffd149")
	game.fx("best")
	var tween: Tween = game.create_tween()
	tween.tween_interval(2.4)
	tween.tween_callback(func():
		title.modulate = Color("a3ceca")
		title.text = "NOVA\nWillkommen auf der anderen Seite.")
	tween.tween_interval(3.0)
	tween.tween_callback(func():
		title.modulate = Color("ff87da")
		title.text = "KAPITEL 1 ABGESCHLOSSEN\nDIGITALE WELT FREIGESCHALTET")
	tween.tween_interval(3.2)
	tween.tween_property(title,"modulate:a",0,0.45)
	tween.tween_callback(title.queue_free)
