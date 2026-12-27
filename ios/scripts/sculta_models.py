"""Room Rallye's miniature city. Generate Sculta-Pipe sources in Z-up, front -Y."""
from math import cos, sin, pi


class Scene:
    def __init__(self):
        self.parts = []

    def add(self, shape, color, group="Body"):
        rgb = tuple(round(v / 255, 5) for v in bytes.fromhex(color))
        name = f"{group}_{len(self.parts)}"
        self.parts.append(f'{name} = {shape} | mat("m{color}",color={rgb})')

    def box(self, color, xyz, size, bevel=0, angle=0, group="Body"):
        shape = f"box{size}"
        if bevel:
            shape += f" | bevel(vertical,{bevel},segs=8)"
        if angle:
            shape += f" | rot({angle},0,0)"
        self.add(f"{shape} | move{xyz}", color, group)

    def disc(self, color, xyz, r, depth, axis="y", group="Body", segs=36):
        self.add(f"cyl({r},{depth},segs={segs},axis={axis},at={xyz})", color, group)

    def source(self):
        return "\n".join(self.parts) + "\n"


IVORY, GLASS, AQUA, BRASS = "fff0cf", "164259", "55dcca", "ffbc53"
INK, BLACK, CHROME, LAMP, RED = "233247", "131c2a", "c4dfdf", "fff6ce", "f93958"
MODELS = ("convertible", "pickup", "sedan")
DISTRICTS = {"Ocean": (2, 3, 4), "Downtown": (5, 6, 7), "Palm": (1, 2),
             "Motor": (2, 3, 4), "Market": (2, 3, 4), "Cinema": (2, 3, 4)}


def deck(z, width, front, back, corner):
    w, c = width / 2, corner
    outline = [(-w+c,front), (w-c,front), (w,front+c), (w,back-c),
               (w-c,back), (-w+c,back), (-w,back-c), (-w,front+c)]
    return z, outline


def wheels(scene):
    for axle, y in (("Front", -33), ("Rear", 33)):
        for side, sign in (("Right", 1), ("Left", -1)):
            group = axle + side
            for x, r, depth, color in [(22.1, 9, 6, BLACK), (25.1, 6.5, .45, CHROME),
                                       (25.38, 5.2, .4, INK), (25.66, 2, .4, BRASS)]:
                scene.disc(color, (sign*x,y,-13), r, depth, "x", group, 20)
            for i in range(5):
                theta = 2*pi*i/5
                point = (sign*25.6, y+3.45*sin(theta), -13+3.45*cos(theta))
                scene.box(CHROME, point, (.34,1.35,4.35), angle=-i*72, group=group)


def car(model):
    scene = Scene()
    box, disc = scene.box, scene.disc
    truck, open_top = model == "pickup", model == "convertible"
    paint = {"convertible":"ffae26", "pickup":"19bda5", "sedan":"6094eb"}[model]
    accent = {"convertible":"fff0d6", "pickup":"f9dcad", "sedan":"132840"}[model]
    height = 9 if truck else 6
    hull = [deck(-12,43,-46.8,46.8,3), deck(-4,46,-49,49,4),
            deck(height-3,46,-48.5,48.5,4), deck(height,42,-46,46,5)]
    arches = "cyl(10.3,56,segs=56,axis=x,at=[(0,-33,-13),(0,33,-13)])"
    scene.add(f"loft({hull}) | cut({arches})",paint)
    box(INK,(0,0,-9),(38,45,2),1)
    box(CHROME,(0,-48,-4.8),(42,4,2.4),1.5)
    box(CHROME,(0,48,-4.8),(42,4,2.4),1.5)
    box(INK,(0,-48.8,0),(23,1.3,5.8),.5)
    for z in (-1.6,0,1.6):
        box(CHROME,(0,-49.55,z),(20,.3,.4))
    box(BRASS,(0,-49.78,0),(3,.26,2.2))
    box(INK,(0,48.7,0),(16,1.1,5))
    box(IVORY,(0,49.34,0),(9,.3,3.3))
    for sign in (-1,1):
        for x in (14.2,18.3):
            if open_top:
                disc(INK,(sign*x,-48,1),2.18,1.65)
                disc(LAMP,(sign*x,-49,1),1.72,.45)
        if not open_top:
            box(LAMP,(sign*16,-48.6,1),(8,1.4,3.8 if truck else 2.4),.45)
        box(RED,(sign*16,48.35,1),(9,1.55,3.5),.55)
        box(BRASS,(sign*20,-47.6,-2.1),(2.2,1.2,1))
        box(accent,(sign*23,0,2.9),(0.5,83,1.1))
        box(INK,(sign*21.6,0,-11.5),(1.6,44,2))
        box(CHROME,(sign*22.4,0,-10.65),(.55,43,.65))
        for y in (-33,33):
            outer = [(y+11.4*cos(i*pi/12),-13+11.4*sin(i*pi/12)) for i in range(13)]
            inner = [(y+9.85*cos(i*pi/12),-13+9.85*sin(i*pi/12)) for i in range(12,-1,-1)]
            # Extrude along local Z, then map the two profile axes to Y and Z.
            scene.add(f"extrude2d({outer+inner},-1.6,1.6) | rot(90,0,90) | move({sign*22},0,0)",
                      INK if truck else paint)
        box(CHROME,(sign*23.35,5,4.4),(.45,4,.9))
        box(INK,(sign*21,-12,9),(5,1.5,1.4))
        box(paint,(sign*24,-12,10),(4,3.4,3),1.1)
        box(CHROME,(sign*24,-10.25,10),(3.1,.3,1.9))
    # Open side windows keep the detachable driver visible from the street.
    front, back = (-18, 10) if truck else (-20, 24)
    roof = 26 if truck else 21
    tilt = 19 if truck else 31
    rise = roof-height
    glass_height = rise/cos(tilt*pi/180)
    offset = rise*sin(tilt*pi/180)/cos(tilt*pi/180)
    mid = front+offset/2
    box(GLASS,(0,mid,height+rise/2),(37,1,glass_height),angle=-tilt)
    for side in (-1,1):
        box(accent,(side*18.6,mid,height+rise/2),(1.7,1.6,glass_height+.8),angle=-tilt)
        box("b96443",(side*9,6.8,11),(13,4,10),1.7)
        box("ffd494",(side*9,7,17),(8,3.5,4),1.4)
    box(INK,(0,-11,height+1),(36,6,2),1)
    box(accent,(0,front+offset,roof),(39,2,1.5),.6)
    if open_top:
        box("8b483a",(0,15,7),(36,10,3),1)
        box(INK,(0,22,8),(38,7,4),1.8)
        for side in (-1,1):
            box(IVORY,(side*4,-32.8,6.15),(4.5,25,.4))
            box(IVORY,(side*4,35,6.15),(4.5,20,.4))
        box(paint,(0,44,7.3),(40,3.1,1.9),1)
    else:
        rear = back if truck else back-8
        roof_profile = [deck(roof-.6,40,front+offset-1.5,rear+2,1.5),
                        deck(roof+1.6,37,front+offset,rear+1,2)]
        scene.add(f"loft({roof_profile})",accent if truck else paint)
        box(GLASS,(0,(back+rear)/2,height+rise/2),(37,1.4, rise if truck else 17),
            angle=0 if truck else 28)
        for side in (-1,1):
            box(paint,(side*18.5,(back+rear)/2,height+rise/2),(2.8,3,rise if truck else 17),
                angle=0 if truck else 28)
            if not truck:
                box(INK,(side*18.6,2,13),(2,2,15))
                box(CHROME,(side*23.35,19,4.4),(.45,4,.9))
        if truck:
            box(paint,(0,-31,10),(25,23,2.4),2)
            box(INK,(0,-40,11.3),(16,3,.6),.7)
            box(INK,(0,28,9.3),(38,34,.9))
            for x in range(-15,16,5):
                box("425168",(x,28,9.95),(1,32,.55))
            for side in (-1,1):
                box(paint,(side*20.2,29,11.8),(3.8,36,7),.9)
                box(INK,(side*20.2,29,15.4),(4,36,.7))
                box(CHROME,(side*15,14,16),(2,2,14))
            box(CHROME,(0,14,22),(32,2,2))
            box(paint,(0,46,11.6),(42,3,7),1)
            box(INK,(0,47.6,12.7),(7,.5,1.5))
        else:
            box(INK,(0,1,22.72),(28,19,.5),2)
            box(paint,(0,42,7.5),(40,4,2),1.6)
    wheels(scene)
    return scene


def building(style, floors):
    scene = Scene()
    box, disc = scene.box, scene.disc
    h = floors*16
    walls, trim = {
        "Ocean": ("ff9285","00a99b"), "Downtown": ("226080","75eedb"),
        "Palm": ("ffe4ae","b34e42"), "Motor": ("51858c","ffae36"),
        "Market": ("ffa35a","df4860"), "Cinema": ("833c79","ff648b")
    }[style]
    box(walls,(0,0,h/2),(51,23,h-.25),2.5 if style=="Ocean" else .85)
    box(IVORY,(0,0,.7),(53.6,25.8,1.4),.7)
    box(INK,(0,-11.65,7),(10,.65,12))
    for sign in (-1,1):
        box(GLASS,(sign*2.15,-12.1,6.6),(3.8,.4,10.5))
        box(BRASS,(sign*.7,-12.5,6),(.27,.5,2.4))
        box(IVORY,(sign*5.2,-12.15,7),(1.2,1.3,12.7))
        box(GLASS,(sign*15.3,-11.7,7.3),(16,.9,10.5))
        box(IVORY,(sign*15.3,-12.25,7.3),(.65,.55,10.5))
        box(IVORY,(sign*15.3,-12.3,2.3),(16.8,1.2,.9))
    # Windows wrap around the block so the rear remains legible from the camera.
    for i in range(floors):
        z = i*16
        box(IVORY,(0,0,z+15.35),(53.8,25.8,1.3),1.2)
        for side in (-1,1):
            box(GLASS,(side*25.55,0,z+8),(.55,17,8.5))
            box(IVORY,(side*25.85,0,z+8),(.55,1.25,8.8))
            box(trim,(side*25.8,0,z+12.6),(1,18,.75))
        for x in (-16,0,16):
            box(GLASS,(x,11.6,z+8),(12,.6,8.6))
            box(IVORY,(x,12,z+8),(.65,.65,9))
            box(trim,(x,12.1,z+3.45),(13,1.6,.7))
        if i == 0:
            continue
        if style == "Downtown":
            box(GLASS,(0,-11.65,z+7.5),(48,.8,13.8))
            for x in range(-20,21,8):
                box("447e96",(x,-12.12,z+10.5),(7,.28,5.5))
            box(trim,(0,-12.4,z+3),(48,.55,.65))
        elif style == "Ocean":
            for side in (-1,1):
                box(GLASS,(side*14,-11.55,z+8),(19,.8,8.5),.3)
                for x in (10,18):
                    box(IVORY,(side*x,-12,z+8),(.6,.65,8.5))
                box(IVORY,(side*14,-12.9,z+3.5),(20,4.7,1),1.5)
                box(trim,(side*14,-14.5,z+5),(19,1,2.25),.35)
        elif style == "Market":
            for x in (-17,-6,6,17):
                for r, color, depth in [(4.5, IVORY, 12.35), (3.5, GLASS, 12.61)]:
                    arc = [(r*cos(j*pi/12),10+r*sin(j*pi/12)) for j in range(13)]
                    shape = [(-r,2.4),(r,2.4)] + arc
                    scene.add(f"extrude2d({shape},0,1) | rot(90,0,0) | move({x},{1-depth},{z})",color)
                box(IVORY,(x,-12.65,z+8),(.5,.4,10.5))
        else:
            for x in (-16,0,16):
                box(GLASS,(x,-11.7,z+8),(12,.85,9.5))
                box(IVORY,(x,-12.3,z+8),(.7,.5,9.5))
                box(IVORY,(x,-12.3,z+3),(13,1.8,.8))
                if style == "Palm":
                    for side in (-1,1):
                        box("278d87",(x+side*6.8,-12.35,z+8),(1.8,.9,10))
                if style == "Motor":
                    for row in (9,11,13):
                        box(trim,(x,-12.65,z+row),(13,2,.52))
    # Each silhouette reads from overhead as well as from the street.
    if style == "Ocean":
        for i in range(3):
            box(IVORY,(0,0,h+1.25+i*2.45),(38-i*9,19-i*2.2,2.5),1)
        box(trim,(0,-12.5,(h+23)/2),(6,2,h-3),.8)
        for x in (-2,0,2):
            box(IVORY,(x,-13.6,h/2+11),(.65,.55,h-4))
        disc(IVORY,(0,-14,h-3),4,.95)
        disc(GLASS,(0,-14.65,h-3),3,.65)
        for side in (-1,1):
            box(trim,(side*14,-14,13.7),(21,7,1.3),1.8)
            box(IVORY,(side*14,-17.35,13.7),(18,.45,.6))
    elif style == "Downtown":
        for x in (-24,-12,0,12,24):
            box(IVORY,(x,-12.5,h/2+2),(1.3,1.9,h+4))
        box(GLASS,(0,0,h+3),(35,18,6),1.7)
        box(trim,(0,0,h+6.3),(36,19,.9),1)
        box("c4e7e2",(4,0,h+8.1),(20,13,3))
        disc(CHROME,(10,0,h+14),.48,10,"z",segs=8)
        disc(RED,(10,0,h+19),.8,1,"z",segs=8)
        box(trim,(0,-14,13.6),(32,7,1.2),1)
    elif style == "Palm":
        for side in (-1,1):
            box(trim,(0,side*7.2,h+3.4),(57,16,1.6),angle=-side*23)
            for x in range(-27,28,3):
                box("e88153",(x,side*7.2,h+4.25),(.62,15.8,.44),angle=-side*23)
        disc("eb8158",(0,0,h+6.65),1.1,57,"x",segs=10)
        box("2a9d8e",(0,-14.5,12.9),(46,6.8,1.05),angle=9)
        for x in (-21,-7,7,21):
            box(IVORY,(x,-16.3,6.4),(1.3,1.3,12.8))
        for x in (-14,14):
            box("be7046",(x,-15,2),(10,3,3),.65)
            for dx in (-3,0,3):
                scene.add(f"icosphere(1.95,subdiv=0) | move({x+dx},-15,4)", "499852")
    elif style == "Motor":
        for x in (-21,-7,7,21):
            box(INK,(x,-12.5,h/2),(1.5,2,h))
        box(trim,(0,-14,14),(53,8,2),1.2)
        box(INK,(0,-17.9,14),(48,.4,.7))
        for x in (-14,0,14):
            box(IVORY,(x,0,h+3),(11,19,1.4),angle=15)
            box(GLASS,(x,0,h+3.85),(9,16,.5),angle=15)
            for y in (-6,0,6):
                box(INK,(x,y,h+4.18+y*.268),(9,.5,.5))
            box(INK,(x,7,h+2.25),(9,1,4.5))
    elif style == "Market":
        for i in range(15):
            shade = trim if i%2 == 0 else IVORY
            x = (i-7)*3.35
            box(shade,(x,-14.8,13),(3.35,7,.9),angle=16)
            box(shade,(x,-18.05,11.2),(3.35,.72,1.9))
        box(IVORY,(0,0,h+1),(50,22,2),1.5)
        for x in (-17,17):
            box(trim,(x,0,h+2.75),(12,14,1.6))
            for y in (-5,5):
                box(IVORY,(x,y,h+4),(9,2,1.2))
        box(AQUA,(0,0,h+2.1),(17,13,.4),2)
    else:
        for x in (-23,23):
            box(INK,(x,-12,h/2+2),(4,2.2,h+4),.8)
            box(trim,(x,-13.25,h/2+2),(1,.6,h+4))
        box(trim,(0,-14,14),(45,8,4),1.4)
        box(IVORY,(0,-17.95,14),(42,.45,2.4))
        for x in range(-19,20,2):
            disc(BRASS,(x,-18.3,14),.45,.4,segs=8)
        for x in (-3,0,3):
            box(trim if x else BRASS,(x,-13.3,h-4),(2,2.6,22 if x else 28),.75)
        disc(BRASS,(0,-15,h-5),6.6,1.6)
        disc(INK,(0,-16,h-5),5.5,1.2)
        scene.add(f"extrude2d([(-1.6,-3),(3,0),(-1.6,3)],0,.6) | rot(90,0,0) | move(0,-16.65,{h-5})",IVORY)
        box(INK,(0,1,h+1.6),(38,15,3.2),1.2)
        for x in (-10,10):
            disc(CHROME,(x,1,h+3.9),4,1.5,"z")
            disc(INK,(x,1,h+4.75),3,.5,"z")
    # Architectural service deck with raised condenser rings, vents and perimeter rails.
    for sign in (-1,1):
        disc(CHROME,(sign*21,6,h+1.3),3.3,2.4,"z")
        disc(INK,(sign*21,6,h+2.55),2.85,.22,"z")
        for blade in range(-2,3):
            box(IVORY,(sign*21+blade,6,h+2.76),(.22,4,.2))
        for x in (-24,-12,0,12,24):
            disc(CHROME,(x,sign*10,h+1.4),.22,2.8,"z",segs=12)
        disc(trim,(0,sign*10,h+2.8),.28,49,"x",segs=16)
    return scene


def storefront(i, distant=False):
    s = Scene()
    paint = ["17a79c","f57874","336999","e9d8b6","38314f","e9aa81"][i]
    neon = [BRASS,"ffd7a1",AQUA,"fe644a","ff7142",AQUA][i]
    edge = [24.477,27.5,24.923,24.477,24.923,25][i]
    s.box(paint,(0,2,11.25),(62,44,22.5),3)
    s.box(GLASS,(0,-20,10),(56,1,18))
    s.box(IVORY,(0,0,23),(63.84,48.46,2),3)
    s.box(neon,(0,1-edge,20),(60,2,1))
    s.box(INK,(0,-21,9),(12,2,18))
    if distant:
        for x in (-18,18):
            s.box(IVORY,(x,-20.8,10),(1.2,.7,18))
        for side in (-1,1):
            s.box(GLASS,(side*31,2,12),(.5,35,10))
        return s
    for side in (-1,1):
        for z in (4,8,12,16):
            s.disc(CHROME,(side*31.15,2,z),.38,34,"y",segs=20)
        for x in (11,23):
            s.disc(INK,(side*x,-21.5,18),1.25,2)
            s.disc(neon,(side*x,-22.6,18),.93,.36)

    for side in (-1,1):
        s.box(AQUA,(side*2.7,-22.1,8),(5,.4,15))
        s.box(BRASS,(side*.8,-22.5,8),(.4,.5,4))
        for x in (6,17,28):
            s.box(IVORY,(side*x,-21,10),(1,1,19))
        for x in (12,23):
            s.box("3b8797",(side*x,-20.6,12),(8,.2,11))
        for z in (5,13):
            s.box(GLASS,(side*31,2,z),(1,32,5))
        s.box(neon,(side*31,2,20),(1,36,1))
    s.box(INK,(0,-19,25),(48,7,5),1)
    if i == 0:  # pit lane
        for x in range(-4,5):
            for row in range(2):
                s.box(IVORY if (x+row)%2 else INK,(x*5,-21,3+row*2),(5,1,2))
        for x in (-26,26):
            s.disc(INK,(x,-19,26),5,5)
            s.disc(BRASS,(x,-22,26),3,1)
    elif i == 1:  # striped canopy and sunset
        for x in range(-6,7):
            s.box(IVORY if x%2 else paint,(x*4,-23,18),(4,8,2),angle=12)
        s.disc(BRASS,(0,-10,27),8,3)
        for z in (28,30,32):
            s.box(paint,(0,-12,z),(14,1,.6))
    elif i == 2:
        for x in (-27,27):
            for z in range(8,33,4):
                s.box(neon,(x,-19,z),(5,10,1),1)
        s.box(GLASS,(0,1,27),(44,24,6),2)
        s.box(AQUA,(0,1,30),(46,26,1),2)
    elif i == 3:
        s.box(IVORY,(0,4,29),(19,15,10),2)
        s.box(GLASS,(0,4,34),(23,19,6),3)
        s.box(neon,(0,4,38),(25,21,2),3)
        for x in (-25,25):
            for z in range(3,19,4):
                s.box(neon,(x,-22,z),(4,2,2))
    else:
        for x in (-26,26):
            s.disc(neon,(x,-17,27),4,16,"z")
            s.disc(INK,(x,-17,28),4.3,2,"z")
            s.add(f"cone(4,0.5,7) | move({x},-17,38.5)",IVORY)
        for z in (3,6,9):
            s.box(neon,(0,23,z),(52,1,1))
    return s
