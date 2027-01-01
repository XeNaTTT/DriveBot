extends Control
# The stick owns one touch, leaving the other fingers free for pedals or sprint.
const INK := Color("152932")
const MINT := Color("97d3bf")
const LEMON := Color("f3cd81")
const PINK := Color("e48369")
var finger := -1
var stick := Vector2.ZERO
var walking := false:
	set(value):
		walking = value
		release()
		visible = walking or age>0.3
		size = Vector2(138,138) if walking else Vector2(120,88)
		queue_redraw()
var sequence := -1
var age := 1.0
var filtered := 0.0
var target := 0.0
var center := NAN
var web

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(120,88)
	if OS.has_feature("web"): web = JavaScriptBridge.get_interface("window")

static func decorate(b: Button) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("152932e5")
	style.border_color = Color("dce6e3")
	match b.text:
		"GAS":
			style.bg_color = MINT
			style.border_color = INK
		"NOS":
			style.bg_color = Color("8c4235")
			style.border_color = INK
		"DRIFT": style.border_color = LEMON
		"BREMSE": style.border_color = PINK
		"Ausrüstung": style.border_color = PINK
	style.set_corner_radius_all(16)
	style.set_border_width_all(2)
	style.shadow_size = 1
	style.shadow_color = INK
	style.shadow_offset = Vector2(2,4)
	var down := style.duplicate() as StyleBoxFlat
	down.bg_color = LEMON
	down.shadow_offset = Vector2.ZERO
	for state in ["normal","hover","focus"]: b.add_theme_stylebox_override(state,style)
	b.add_theme_stylebox_override("pressed",down)
	for state in ["font_color","font_hover_color","font_focus_color"]:
		b.add_theme_color_override(state,INK if b.text=="GAS" else Color.WHITE)
	b.add_theme_color_override("font_pressed_color",INK)
	var lettering := FontVariation.new()
	lettering.base_font = ThemeDB.fallback_font
	lettering.variation_transform = Transform2D(Vector2.RIGHT,Vector2(-0.15,1),Vector2.ZERO)
	lettering.variation_embolden = 0.6
	b.add_theme_font_override("font",lettering)
	b.add_theme_font_size_override("font_size",17)

func _draw() -> void:
	var style := StyleBoxFlat.new()
	style.set_corner_radius_all(int(size.y/2))
	style.bg_color = Color("152932d6")
	style.border_color = MINT
	style.set_border_width_all(2)
	draw_style_box(style,Rect2(Vector2.ZERO,size))
	var point := size/2+stick*(size/2-Vector2.ONE*24)
	draw_circle(point,21,Color.WHITE)
	draw_circle(point,18,LEMON)

func release() -> void:
	finger = -1
	stick = Vector2.ZERO
	queue_redraw()

func pointer(id: int, pos: Vector2, down: bool, up: bool) -> bool:
	if not visible: return false
	if not up and (down or walking) and finger<0 and get_global_rect().has_point(pos):
		finger = id
	if finger<0 or finger!=id: return false
	if up:
		release()
	else:
		stick = ((pos-global_position-size/2)/(size/2-Vector2.ONE*24)).limit_length()
		if not walking: stick.y = 0
		queue_redraw()
	return true

func calibrate() -> void:
	center = NAN
	age = 1
	filtered = 0
	target = 0
	if web and web.webkit and web.webkit.messageHandlers and web.webkit.messageHandlers.rally: web.webkit.messageHandlers.rally.postMessage("calibrate")

func sample(id, value) -> void:
	if not (id is float or id is int) or not (value is float or value is int): return
	if not is_finite(value) or id==sequence: return
	sequence = int(id)
	target = clampf(value,-1,1)
	age = 0

func steering(dt: float, gain: float, inverted: bool) -> float:
	age += dt
	if web:
		sample(web.rallyMotionFrame,web.rallyTilt)
	elif OS.has_feature("mobile"):
		var gravity := Input.get_gravity()
		if gravity.length()>1:
			var raw := gravity.x/9.81
			if is_nan(center): center = raw
			var offset := raw-center
			sample(sequence+1,signf(offset)*maxf(0,absf(offset)-0.05234)/0.52124)
	visible = walking or age>0.3 or finger>=0
	if walking or finger>=0: return -stick.x
	if age>0.3:
		filtered = 0
		return 0
	filtered = lerpf(filtered,target,1.0-pow(0.72,dt*60))
	return clampf(filtered*gain*(-1 if inverted else 1),-1,1)
