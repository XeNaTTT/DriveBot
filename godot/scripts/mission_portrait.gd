extends Control
# Small vector portraits for the radio briefing.
var giver:String
var accent:Color

func _init(person:String,tint:Color):
	giver=person
	accent=tint
	mouse_filter=Control.MOUSE_FILTER_IGNORE

func _draw():
	var ink:=Color("221a35")
	var skin:Color={"Rico":"bc704b","Valentina":"f4b77a","Frankie":"915237","Maya":"d88b60"}[giver]
	draw_circle(Vector2.ZERO,39,accent)
	draw_circle(Vector2.ZERO,35,ink)
	if giver=="Maya":
		draw_circle(Vector2(19,-22),12,ink)
	if giver=="Valentina":
		draw_circle(Vector2(0,-4),29,Color("9d315d"))
	draw_circle(Vector2(0,1),22,skin)
	draw_arc(Vector2(0,53),30,PI*1.22,PI*1.78,24,accent,10,true)
	for x in [-9,9]:
		draw_circle(Vector2(x,2),3,ink)
		if giver=="Frankie": draw_arc(Vector2(x,2),8,0,TAU,24,accent,2,true)
	draw_arc(Vector2(0,5),9,0.6,PI-0.6,16,ink,2,true)
	if giver=="Rico":
		draw_arc(Vector2(0,-10),16,PI,TAU,24,accent,12,true)
		draw_line(Vector2(-22,-9),Vector2(29,-9),accent,5)
	elif giver=="Frankie":
		draw_line(Vector2(-14,11),Vector2(14,11),ink,5)
	else:
		draw_line(Vector2(-20,-6),Vector2(12,-21),ink,10,true)
		draw_circle(Vector2(20,10),4,accent)
