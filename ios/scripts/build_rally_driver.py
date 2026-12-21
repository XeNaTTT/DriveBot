"""Bake the articulated original boardwalk driver. Same dependencies as build_sculta_assets."""
from pathlib import Path
import math
import shutil
import subprocess
import sys
from pxr import Usd, UsdGeom, UsdValidation
from sculta_models import Scene
from build_sculta_assets import ASSETS, bake

# Sculta uses centimetres, +Z up and -Y forward. USD uses metres, +Y up, +Z forward.
JOINTS = {"Suit": (0, 0, 0)}
INK, DENIM, JADE, MINT = "181629", "173e50", "206475", "52e9ca"
CREAM, RED, CORAL, GOLD = "fff4db", "b52d49", "ff5356", "ffc453"
SKIN, LIP, HAIR, CURL = "bd724d", "982942", "25162a", "492336"


def driver():
    scene = Scene()

    def oval(color, pos, radii, group="Suit", rot=(0, 0, 0), n=12):
        shape = f"sphere(1,segs={n},rings={n//2}) | scale{radii} | rot{rot} | move{pos}"
        scene.add(shape, color, group)

    def form(group, color, levels, n=16):
        # Elliptical sections in (height, x, y, lateral radius, depth radius).
        rings = []
        for z, x, y, w, d in levels:
            outline = [(round(x+w*math.cos(i*math.tau/n), 4),
                        round(y+d*math.sin(i*math.tau/n), 4)) for i in range(n)]
            rings.append((z, outline))
        scene.add(f"loft({rings})", color, group)

    def band(color, z, width, depth, h, group="Suit", x=0, y=0, tilt=0):
        scene.add(f"box{(width,depth,h)} | rot(0,{tilt},0) | move{(x,y,z)}",color,group)

    # High waist, belt, ribbed tee and split bomber with a sunset on the back.
    form("Suit", DENIM, [(85,0,1,14,9),(92,0,1,18,12),(99,0,0,17,11),(108,0,0,14,9)])
    form("Suit", INK, [(103,0,0,16,10.5),(108,0,0,15,10)])
    band(GOLD,105,6,1,3,x=0,y=-10)
    band(INK,105,4,1,1.5,x=0,y=-10.3)
    form("Suit", CREAM, [(106,0,0,13,9),(114,0,0,13,9),(125,0,-1,16,12),
                          (134,0,-1,17,11),(141,0,0,15,9),(145,0,0,7,6)])
    form("Suit", CORAL, [(111,0,3,14,7),(121,0,4,17,8),(137,0,3,20,9),(143,0,2,16,7)])
    form("Suit", SKIN, [(141,0,-1,8,7),(147,0,0,5,5),(156,0,0,5,5)])
    oval(GOLD,(0,12,129),(8,1,8))
    for z, w in [(124,15),(127,17),(130,18)]:
        band(RED,z,w,1,1,y=12.8)
    band(MINT,120,21,1,1.6,y=11.6)
    band(GOLD,135,2,1,3,y=-12.5)
    # Head, brows, nose, lips and high ponytail.
    form("Suit", SKIN, [(149,0,-5,3,3),(152,0,-3,6,7),(158,0,-1,8.5,9.5),
                         (165,0,0,9,10),(172,0,0,7,8),(175,0,0,3,4)],20)
    oval(SKIN,(0,-10,157),(1.6,1.8,2.1))
    oval(LIP,(0,-10.1,154),(2.6,0.65,0.85))
    oval(HAIR,(0,2.4,166),(10.3,10.4,11.1),n=18)
    oval(HAIR,(-3,-4.5,171),(7,6,4.7),rot=(0,-24,0))
    oval(CURL,(4,-4.2,171),(6,5.6,4),rot=(0,25,0))
    oval(GOLD,(0,11,173),(4.5,4,4))
    for i in range(7):
        x = round(4*math.cos(i*math.tau/7),2)
        y = round(4*math.sin(i*math.tau/7),2)
        for k in range(3):
            oval(CURL if (i+k)%4 == 0 else HAIR,
                 (x + k*2,16+y+k*2,172-k*10-i%3),
                 (3.8-k*0.45,4.2-k*0.4,8-k*0.35),rot=(13,-10,0),n=10)
    band(GOLD,161,5,1,0.8,y=-11)
    for sign, suffix in [(-1,"L"),(1,"R")]:
        def side(x):
            return sign*x

        oval(SKIN,(side(8.6),0,158),(1.7,1.5,3))
        scene.add(f"torus(2.5,0.45,segs=16,rings=6) | rot(90,0,0) | move({side(9)},-1,154)",GOLD,"Suit")
        oval(HAIR,(side(8),-5,165),(1.7,2.5,6),rot=(0,side(-12),0))
        oval(HAIR,(side(4.5),-9.5,164),(3.3,0.55,0.7),rot=(0,side(-8),0))
        oval(GOLD,(side(4.7),-10,161),(4.5,1.2,3.2),rot=(0,side(-10),side(13)))
        oval(INK,(side(4.7),-10.5,161),(4.1,1,2.8),rot=(0,side(-10),side(13)))
        oval("9e5e86",(side(4.5),-11.4,162),(2.1,0.26,0.42),rot=(0,-18,0))
        form("Suit", CORAL, [(110,side(10),-3,5,6),(117,side(10),-4,6,7),
                             (130,side(13),-4,6,9),(140,side(13),-2,7,9),(144,side(9),0,5,6)])
        band(CREAM,124,1,1,23,x=side(7),y=-11.6,tilt=side(10))
        band(GOLD,140,0.6,1,12,x=side(3),y=-10.8,tilt=side(29))
        oval(RED,(side(10),-4,112),(5.5,7.5,3))
        # Articulated cargo trousers, knee seams and high top sneakers.
        x = side(9)
        thigh, boot = "Thigh"+suffix, "Boot"+suffix
        JOINTS[thigh] = (x/100,.89,0)
        JOINTS[boot] = (x/100,.49,.02)
        form(thigh,JADE,[(45,x,-2,6,6),(52,x,-2,6.6,7),(70,x,0,8.8,9),
                         (84,x,1,9.6,10.7),(94,x,1,8,10)])
        scene.box(DENIM,(side(17),0,70),(3,13,14),1,group=thigh)
        scene.box(INK,(side(17.5),0,75),(3,14,4),1,group=thigh)
        band(MINT,75,1,4,1.5,thigh,side(19),0)
        form(boot,JADE,[(11,x,0,5,6),(23,x,1,6,7),(37,x,1,7,8),(49,x,-2,6.2,6.6),
                        (53,x,-2,5.5,6)])
        for z in [14,18,47]:
            oval(DENIM,(x,0 if z<20 else -2,z),(6.1 if z<20 else 6.6,6.6,2),boot)
        oval(CORAL,(x,0,11),(6,7,6),boot)
        scene.box(INK,(x,-5,2),(13,25,4),5,group=boot)
        scene.box(CREAM,(x,-5,4),(13.5,25.5,3),5,group=boot)
        oval(CREAM,(x,-6,6),(6.3,12,4),boot)
        oval(CORAL,(x,-5,8),(5.8,7.5,4.2),boot)
        for k in range(3):
            band(CREAM,10+k,7,1.1,0.9,boot,x,-10+k*1.7)
        # Rolled sleeves, forearms, cuffs and independent fingers.
        x = side(23)
        arm, glove = "Sleeve"+suffix, "Glove"+suffix
        JOINTS[arm] = (x/100,1.34,0)
        JOINTS[glove] = (side(25)/100,1.04,0)
        form(arm,CORAL,[(104,side(25),0,5.4,6),(117,side(24),0,7.3,7),
                        (133,side(21),0,7,8),(139,side(20),0,6,7),(143,side(18),0,3,3)])
        for z, color in [(121,CREAM),(124,MINT),(108,RED)]:
            oval(color,(side(24),0,z),(7.5,7.8,2.1),arm)
        x = side(25)
        form(glove,SKIN,[(78,x,-10,3,3),(87,x,-7,3.6,4),
                         (97,x,-2,5,5),(107,x,0,4.6,5)])
        oval(INK,(x,-8,83),(4.1,4.5,3),glove)
        oval(GOLD,(x,-9,80),(4,4.4,1.4),glove)
        oval(SKIN,(x,-11,75),(3.4,4.5,5.2),glove)
        oval(SKIN,(side(22),-14,75),(1.6,1.8,3),glove)
        for k in range(4):
            oval(SKIN,(x,-14+k*1.9,72),(2.8,1.1,2.8),glove,n=8)
    return scene


def build(out):
    out.mkdir(parents=True, exist_ok=True)
    src = out / "SunsetDriver.sculta"
    model = driver()
    src.write_text('units("cm")\n'+model.source(), encoding="ascii")
    glb = src.with_suffix(".glb")
    result = subprocess.run([shutil.which("sculta"),"eval","--strict","--scene","--out",str(glb),
                             "--render",str(src.with_suffix(".png")),"--size","600","--view","iso",
                             str(src)],capture_output=True)
    if result.returncode or result.stdout.count(b"WT=ok NM=0") != len(model.parts):
        raise RuntimeError(result.stderr.decode() + result.stdout.decode()[-400:])
    package = src.with_suffix(".usdz")
    triangles = bake(glb, package, False, joints=JOINTS)
    stage = Usd.Stage.Open(str(package))
    validator = UsdValidation.ValidationContext(UsdValidation.ValidationRegistry().GetOrLoadAllValidators())
    errors = validator.Validate(stage)
    if errors:
        raise ValueError([error.GetMessage() for error in errors])
    meshes = [UsdGeom.Mesh(p) for p in stage.Traverse() if p.IsA(UsdGeom.Mesh)]
    assert {m.GetPrim().GetName() for m in meshes} == set(JOINTS)
    for mesh in meshes:
        name = mesh.GetPrim().GetName()
        pivot = mesh.GetLocalTransformation().ExtractTranslation()
        assert math.dist(pivot, JOINTS[name]) < 1e-6
        points = mesh.GetPointsAttr().Get()
        faces = mesh.GetFaceVertexIndicesAttr().Get()
        assert all(math.isfinite(v) for p in points for v in p)
        assert len(faces)%3 == 0 and min(faces)>=0 and max(faces)<len(points)
    bounds = UsdGeom.BBoxCache(Usd.TimeCode.Default(),["default"]).ComputeWorldBound(stage.GetDefaultPrim())
    size = bounds.ComputeAlignedRange().GetSize()
    print(len(model.parts), "solids", triangles, "triangles", size, package.stat().st_size, "bytes")
    assert 1.79 < size[1] < 1.82 and triangles < 24000 and package.stat().st_size <= 1_000_000
    shutil.copyfile(package, ASSETS/package.name)


if __name__ == "__main__":
    build(Path(sys.argv[1]).resolve())
