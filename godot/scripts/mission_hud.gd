extends CanvasLayer
const Manager=preload("res://scripts/mission_manager.gd")
const Colors={"Rico":"ff9944","Valentina":"ff76ac","Frankie":"ffda62","Maya":"5fffe2"}
var m:=Manager.new()
var fx:=preload("res://scripts/mission_visuals.gd").new()
var game
var panel:=ColorRect.new()
var status:=Label.new()
var bar:=ProgressBar.new()
var hint:=Button.new()
var menu_button:=Button.new()
var camera:=Camera3D.new()
var shot:=0.0
var original_tune:=1
var light:DirectionalLight3D
var original_energy:=1.0
var env:Environment
var original_sky:Color
var daylight:ShaderMaterial
var selected:=0
var level:=0
var swap:=false

func setup(owner_game,city):
	game=owner_game
	layer=3
	game.add_child(fx)
	game.add_child(camera)
	for node in city.get_children():
		if node is DirectionalLight3D: light=node
		if node is WorldEnvironment:
			var sky=node.environment.sky.sky_material
			if sky is ProceduralSkyMaterial: env=node.environment
			if sky is ShaderMaterial: daylight=sky
	if light: original_energy=light.light_energy
	if env: original_sky=env.sky.sky_material.sky_top_color
	original_tune=game.car.tune
	var cells:={}
	for cell in game.scan.cells:
		if game.scan.routable(cell): cells[cell]=true
	m.setup(cells)
	if game.scan.living_room:
		m.map.scan=true
		m.map.points=game.jobs.TRACK.duplicate()
	if m.progress.data.stars.has("5"): fx.sunset(game.car)
	add_child(bar)
	bar.show_percentage=false
	bar.mouse_filter=Control.MOUSE_FILTER_IGNORE
	bar.hide()
	var fill:=StyleBoxFlat.new()
	fill.bg_color=Color("eac585")
	bar.add_theme_stylebox_override("fill",fill)
	add_child(status)
	status.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	status.add_theme_font_size_override("font_size",19)
	status.add_theme_constant_override("outline_size",1)
	var card:=StyleBoxFlat.new()
	card.bg_color=Color("142831ec")
	card.set_corner_radius_all(10)
	status.add_theme_stylebox_override("normal",card)
	status.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	status.hide()
	status.add_theme_color_override("font_outline_color",Color("151020"))
	status.mouse_filter=Control.MOUSE_FILTER_IGNORE
	for b in [menu_button,hint]:
		add_child(b)
		b.size=Vector2(133,44)
		b.add_theme_font_size_override("font_size",17)
	menu_button.text="MISSIONEN"
	menu_button.position=Vector2(154,70)
	preload("res://scripts/rally_controls.gd").decorate(menu_button)
	menu_button.pressed.connect(menu)
	hint.text="Suchhilfe"
	hint.position=Vector2(205,135)
	preload("res://scripts/rally_controls.gd").decorate(hint)
	hint.hide()
	hint.pressed.connect(func(): m.hint=true)
	add_child(panel)
	panel.color=Color("10242ced")
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.hide()
	resize()
	get_viewport().size_changed.connect(resize)

func resize():
	var width:=get_viewport().get_visible_rect().size.x
	var card_width:=minf(width-480,540)
	var start:=330+(width-480-card_width)/2
	status.position=Vector2(start,70)
	status.size=Vector2(card_width,56)
	bar.position=Vector2(start+12,124)
	bar.size=Vector2(card_width-24,4)
	for child in panel.get_children():
		child.position.x=(width-800)/2

func position2() -> Vector2:
	return Vector2(game.car.position.x,game.car.position.z)

func page(title:String,color:=Color("e4c795")) -> Control:
	game.release_input()
	game.hud.hide()
	for widget in [menu_button,hint,status,bar]: widget.hide()
	process_mode=Node.PROCESS_MODE_ALWAYS
	get_tree().paused=true
	game.camera.current=true
	for child in panel.get_children():
		panel.remove_child(child)
		child.queue_free()
	panel.color=Color("10242ced")
	panel.show()
	var root:=Control.new()
	root.position=Vector2((get_viewport().get_visible_rect().size.x-800)/2,0)
	root.size=Vector2(800,445)
	panel.add_child(root)
	line(root,title,20,28,color)
	return root

func line(root:Control,value:String,y:int,font:=20,color:=Color.WHITE):
	var label:=Label.new()
	root.add_child(label)
	label.position=Vector2(12,y)
	label.size=Vector2(776,32)
	label.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	label.text=value
	label.add_theme_font_size_override("font_size",font)
	label.modulate=color

func action(root:Control,value:String,x:int,y:int,width:int,callback:Callable) -> Button:
	var b:=Button.new()
	root.add_child(b)
	b.position=Vector2(x,y)
	b.size=Vector2(width,46)
	b.text=value
	b.add_theme_font_size_override("font_size",17)
	b.pressed.connect(callback)
	return b

func close():
	panel.hide()
	game.hud.show()
	menu_button.show()
	game.camera.current=true
	get_tree().paused=false
	process_mode=Node.PROCESS_MODE_INHERIT
	game.snap_camera()

func menu():
	var root:=page("SUNSET   /   %d von 6   ·   %d PTS" % [m.progress.data.stars.size(),m.points()])
	if m.active:
		line(root,m.jobs[m.id].name,93,26)
		line(root,m.steps[m.index].label,150)
		action(root,"Weiterfahren",80,245,200,close)
		action(root,"Neustart",300,245,200,retry)
		action(root,"Abbrechen",520,245,200,abort)
		if game.has_scan and m.id<6:
			action(root,"Speichern und Karte wechseln",210,316,380,switch_active)
		return
	var saved:Dictionary=m.progress.data.resume
	for i in 9:
		var job:Dictionary=m.jobs[i]
		var prefix:=str(i+1)+"   " if i<6 else "◇   "
		if saved.get("id")==i: prefix="▶   "
		var b:=action(root,prefix+job.name+"  "+"★".repeat(int(m.progress.data.stars.get(str(i),0))),0 if i<6 else 424,72+(i%6)*52,404 if i<6 else 376,select.bind(i))
		b.disabled=not m.unlocked(i)
		b.modulate=Color(Colors[job.giver])
	if game.has_scan:
		action(root,"Zur Küstenstadt" if m.map.scan else "Zur Scan-Karte",424,268,376,switch_active)
	action(root,"Freies Fahren",424,332,376,close)
	line(root,"▶  Gespeicherter Abschnitt" if not saved.is_empty() else "Wähle eine Mission oder Herausforderung",390,17)

func select(i:int):
	selected=i
	level=0
	swap=false
	brief()

func brief():
	var job:Dictionary=m.jobs[selected]
	var color:=Color(Colors[job.giver])
	var root:=page(job.giver+"   /   "+job.name,color)
	var portrait:=preload("res://scripts/mission_portrait.gd").new(job.giver,color)
	root.add_child(portrait)
	portrait.position=Vector2(47,46)
	var text:String=job.brief
	if m.map.scan and (selected==4 or (not m.map.open_track and selected in [2,5,7])): text="Auf dieser Strecke zählt Präzision. Fahre die markierten Tore der Reihe nach an."
	line(root,text,98)
	if selected<6:
		var bonus:Array=job.bonus.duplicate()
		if m.map.scan and not m.map.open_track and selected==2: bonus[0]="Ohne Reset"
		line(root,"★  "+bonus[0]+"     ★  "+bonus[1],185,18,Color.GOLD)
		line(root,"Erster Sieg   +%d PTS" % job.reward,226)
	else:
		action(root,["Leicht","Normal","Schwer"][level],280,213,240,cycle_level)
	if selected==3:
		var first:=("B" if swap else "A") if m.map.scan else ("Südwest" if swap else "Nordost")
		action(root,"Erstes Ziel wechseln · "+first,240,266,320,change_route)
	action(root,"Zurück",45,357,190,menu)
	action(root,"Start",565,357,190,launch.bind(false))
	if m.progress.data.resume.get("id")==selected: action(root,"Fortsetzen",285,357,230,launch.bind(true))
	shot=0
	panel.color=Color("10242cb5")
	camera.current=true

func cycle_level():
	level=(level+1)%3
	brief()

func change_route():
	swap=not swap
	brief()

func launch(resuming:bool):
	m.start(selected,position2(),level,swap,resuming)
	if selected==2 and m.index>0: game.car.tune=3
	if daylight and selected==3: daylight.set_shader_parameter("evening",1.0)
	if light and selected==3: light.light_energy=0.35
	if env and selected==3: env.sky.sky_material.sky_top_color=Color("111335")
	fx.show_target(m.steps[m.index])
	close()

func retry():
	launch(false)
	if selected==5:
		m.clean=false
		m.checkpoint()

func cleanup():
	game.car.tune=original_tune
	if daylight: daylight.set_shader_parameter("evening",0.0)
	if light: light.light_energy=original_energy
	if env: env.sky.sky_material.sky_top_color=original_sky
	fx.marker.hide()
	status.hide()
	status.text=""
	bar.hide()
	hint.hide()

func switch_active():
	m.checkpoint()
	m.active=false
	cleanup()
	get_tree().paused=false
	game.switch_world()

func abort():
	if m.id<6:
		m.progress.data.resume={}
		m.progress.save()
	m.active=false
	cleanup()
	close()

func outcome():
	cleanup()
	if m.progress.data.stars.has("5"): fx.sunset(game.car)
	var root:=page(m.jobs[m.id].name)
	line(root,m.result,119,24,Color.GOLD)
	action(root,"Missionen",65,327,210,menu)
	action(root,"Wiederholen",295,327,210,retry)
	action(root,"Freies Fahren",525,327,210,close)
	shot=0
	panel.color=Color("10242cb5")
	camera.current=true

func drive(dt:float):
	if not m.active: return
	var old:=m.index
	var car:VehicleBody3D=game.car
	m.tick(dt,position2(),car.linear_velocity.length(),game.car.tier,game.car.boosting,car.position.y)
	if old!=m.index: fx.burst(car.position)
	if not m.active:
		outcome()
	elif old!=m.index:
		fx.show_target(m.steps[m.index])
		var job:Dictionary=m.jobs[m.id]
		if job.get("radio",{}).has(str(m.index)):
			var root:=page(job.giver+"   /   FUNK",Color(Colors[job.giver]))
			line(root,job.radio[str(m.index)],125,24)
			line(root,m.steps[m.index].label,225,20,Color.GOLD)
			action(root,"Weiterfahren",270,326,260,close)
	if m.active and m.id==2 and m.index>0: game.car.tune=3

func _process(dt:float):
	visible=not game.driver.walking and not game.jobs.menu.visible and game.jobs.job<0
	game.jobs.job_button.visible=game.scan.active() and not m.active
	if not visible: return
	if panel.visible and camera.current:
		shot=minf(shot+dt,3)
		var focus:Vector3=game.car.position
		camera.position=focus+Vector3(6,3,5).rotated(Vector3.UP,shot*0.35)
		camera.look_at(focus)
	if not m.active or panel.visible: return
	status.show()
	bar.show()
	bar.value=100.0*m.index/m.steps.size()
	var step:Dictionary=m.steps[m.index]
	var searching:bool=step.kind in ["case","search"] and not m.hint
	hint.visible=searching
	fx.marker.visible=not searching or m.distance<6
	var delta:=m.navigation-position2()
	var f:Vector3=game.car.basis.z
	var angle:=Vector2(f.x,f.z).angle_to(delta)
	var arrow:String=["↑","↗","→","↘","↓","↙","←","↖"][posmod(roundi(angle*4/PI),8)]
	var guide:="%s  %d m" % [arrow,ceil(m.distance)]
	if searching: guide="Signal · %d m" % ceil(m.distance)
	elif m.navigation!=step.pos: guide="%s  %d m bis zur Kurve" % [arrow,ceil(delta.length())]
	if step.kind in ["drift","speed","boost","nos"]:
		guide="Freie Fahrt"
		fx.marker.hide()
	if m.id==7: guide+="   ·   %d PTS ×%d" % [m.score,m.combo]
	status.modulate=(Color.GOLD if m.distance<15 else Color.CYAN) if searching else Color.WHITE
	var clock:=m.limit-m.elapsed if m.jobs[m.id].get("timed",false) else m.elapsed
	status.text="%d/%d   %s   ·   %d s\n%s" % [m.index+1,m.steps.size(),step.label,ceil(clock),guide]
