"""Generate modular Sculta parts. Uses the same CLI and Python packages as build_sculta_assets."""
from pathlib import Path
import shutil
import subprocess
import sys
from pxr import Gf, Usd, UsdGeom, UsdValidation
from build_sculta_assets import ASSETS, bake, read_scene
from sculta_models import Scene, building, car, deck, DISTRICTS, MODELS, INK, CHROME, GLASS, IVORY, RED, LAMP


def camper(profile):
    s = Scene()
    paint, stripe = {"compact":("13aaa6","ffd265"), "sport":("f6ead7","ed6451"),
                     "offroad":("637459","efb664")}[profile]
    height = {"compact":26,"sport":30,"offroad":34}[profile]
    levels = [deck(-9,42,-46,47,3),deck(-3,45,-48,48,3),deck(6,43,-47,47,4)]
    s.add(f"loft({levels}) | cut(cyl(10,55,segs=56,axis=x,at=[(0,-33,-13),(0,33,-13)]))", paint)
    s.box(paint,(0,17,height/2),(45,60,height),2)
    s.box(IVORY,(0,17,height),(46,61,2),2)
    s.box(paint,(0,-22,13),(41,21,19),2)
    s.box(GLASS,(0,-32.6,15),(36,1,11))
    s.box(INK,(0,-47,1),(24,2,7))
    for z in (-1,1,3):
        s.box(CHROME,(0,-48.2,z),(22,.6,.7))
    for side in (-1,1):
        s.box(LAMP,(side*16,-47,2),(7,2,4))
        s.box(GLASS,(side*20.55,-22,15),(1,16,11))
        s.box(INK,(side*22,-29,15),(5,3,5),.7)
        s.box(stripe,(side*22.6,17,7),(.6,55,4))
        for y in (3,30):
            s.box(IVORY,(side*22.6,y,17),(1,21,11),.4)
            s.box(GLASS,(side*23.2,y,17),(.5,19,9))
            s.box(CHROME,(side*23.6,y,17),(.4,1,9))
        s.box(RED,(side*17,47.6,4),(5,2,8))
    s.box(GLASS,(0,47.2,17),(29,1,10))
    s.box(CHROME,(0,48.5,-4),(42,3,3),1)
    if profile == "sport":
        s.box(paint,(0,-24,27),(44,26,10),3)
        s.box(GLASS,(0,-37,27),(29,1,5))
    if profile == "offroad":
        for y in (0,15,30):
            s.box(INK,(0,y,36),(40,3,2))
        s.box(stripe,(0,16,40),(24,21,6),2)
        for x in range(-15,16,10):
            s.box(LAMP,(x,-12,36),(6,3,3))
    else:
        s.box(INK,(0,18,height+2),(26,30,1),1)
        for y in range(6,32,5):
            s.box("547b99",(0,y,height+2.6),(24,4,.4))
    return s


def launcher():
    s = Scene()
    s.disc(INK,(0,0,0),11,95,"y")
    for y in (-45,27,42):
        s.disc("ff8133",(0,y,0),13,7,"y")
    s.disc("202829",(0,-49,0),10,2,"y")
    s.box(INK,(0,2,-14),(9,12,16),2)
    s.box("ff8133",(0,0,13),(6,23,5))
    s.disc("50f1de",(0,0,17),4,22,"y")
    return s


def breakable(style, floors):
    scene = building(style,floors)
    # Split the solid core into eight cells and the top cornice into four.
    # Both intact and broken exports use the same cuts and outer triangles.
    roof = next(i for i,line in enumerate(scene.parts)
                if "box(53.8, 25.8, 1.3)" in line and f", {floors*16-0.65})" in line)
    for index, count, base in [(roof,4,8),(0,8,0)]:
        shape, material = scene.parts.pop(index).split(" = ")[1].split(" | mat")
        for i in range(count):
            x = (i%4-1.5)*14
            y = (i//4-.5)*16 if count==8 else 0
            slab = f"box(14,{16 if count==8 else 32},150,at=({x},{y},60))"
            scene.parts.append(f"Shard{base+i:02d}_core = {shape} | intersect({slab}) | mat{material}")
    return scene


def fragments(parts, floors):
    for group, points, normals, faces, color in parts:
        if group == "Body":
            x,y,z = sum(points,Gf.Vec3d(0))/len(points)
            column = max(0,min(3,int((x+.028)/.014)))
            row = 2 if y > floors*.016-.002 else int(z<0)
            group = f"Shard{4*row+column:02d}"
        yield group,points,normals,faces,color


def crushed(parts, severity):
    # Compress the nose asymmetrically and crease the right flank. Recompute
    # normals from the deformed triangles without moving wheel or driver pivots.
    for group,points,normals,faces,color in parts:
        if severity:
            warped = []
            for x,y,z in points:
                nose = max(0,z-.16)
                dent = max(0,1-abs(z-.04)/.48)*max(0,x-.09)
                warped.append(Gf.Vec3d(x-severity*(dent*.55+nose*.1),
                    y*(1-severity*.23)+nose*severity*(.24 if x>0 else -.1),
                    z-nose*severity*(.64+.32*x)))
            points = warped
            normals = [Gf.Vec3d(0) for _ in points]
            for i in range(0,len(faces),3):
                a,b,c = faces[i:i+3]
                n = Gf.Cross(points[b]-points[a],points[c]-points[a]).GetNormalized()
                for j in (a,b,c):
                    normals[j] += n
            normals = [n.GetNormalized() for n in normals]
        yield group,points,normals,faces,color


def generate(folder, shops_only=False):
    folder.mkdir(parents=True,exist_ok=True)
    validator = UsdValidation.ValidationContext(UsdValidation.ValidationRegistry().GetOrLoadAllValidators())
    packages = []

    def export(name, scene, unit="cm"):
        source = folder/(name+".sculta")
        source.write_text(f'units("{unit}")\n'+scene.source(),encoding="ascii")
        glb = source.with_suffix(".glb")
        result = subprocess.run([shutil.which("sculta"),"eval","--strict","--scene","--out",str(glb),str(source)],
                                capture_output=True)
        if result.returncode or result.stdout.count(b"WT=ok NM=0") != len(scene.parts):
            raise ValueError(name,result.stderr[:500],result.stdout[:300])
        return list(read_scene(glb))

    def save(name, parts, count=1):
        dest = folder/(name+".usdz")
        bake(None,dest,name.startswith("Car_"),parts)
        stage = Usd.Stage.Open(str(dest))
        assert not validator.Validate(stage),name
        assert sum(p.IsA(UsdGeom.Mesh) for p in stage.Traverse())==count
        packages.append(dest)

    from sculta_models import storefront
    for i in range(6):
        name = "Shop"+str(i) if i < 5 else "DistantFacade"
        save(name,export(name,storefront(i,i == 5),"mm"))
    if shops_only:
        for package in packages:
            shutil.copyfile(package,ASSETS/package.name)
        return
    save("Item4",export("Item4",launcher()))
    for profile in ("compact","sport","offroad",*MODELS):
        prefix = "Car_"+profile+"_"
        scene = car(profile) if profile in MODELS else camper(profile)
        # Separate lamp lenses and bezels, sill pipes, exhaust tips and grille.
        for sign in (-1,1):
            for x in (14.5,18):
                scene.disc(CHROME,(sign*x,-48.7,1.7),1.62,1.45)
                scene.disc(LAMP,(sign*x,-49.55,1.7),1.29,.43)
            scene.disc(CHROME,(sign*21.2,0,-6.8),.94,43,"y")
            scene.disc(CHROME,(sign*13,47,-7.2),1.4,5)
            scene.disc(INK,(sign*13,49.58,-7.2),1.08,.22)
            for x in range(3,12,2):
                scene.box(INK,(sign*x,-48.6,1),(.38,.47,4),.13)
        scene.parts = [line for line in scene.parts if line.startswith("Body_") and
                       "move(0, -48, -4.8)" not in line]
        parts = export(prefix+"intact",scene)
        for state, severity in (("intact",0),("dented",.38),("wreck",1)):
            save(prefix+state,crushed(parts,severity))
        bumper = Scene()
        bumper.box(CHROME,(0,-48,-5),(42,4,3),1.6)
        save(prefix+"bumper",export(prefix+"bumper",bumper))
        hood = Scene()
        height = 11.6 if profile=="pickup" else 6.5
        hood.box("364a58" if profile=="offroad" else IVORY,(0,-39,height),(34,13,1.3),1.2)
        for x in (-9,9):
            hood.box(INK,(x,-38,height+.8),(5,4,.5))
        save(prefix+"hood",export(prefix+"hood",hood))
    for style, levels in DISTRICTS.items():
        for floors in levels:
            name = f"House_{style}_{floors}"
            parts = export(name+"_fractured",breakable(style,floors),"mm")
            save(name, (("Body",*p[1:]) for p in parts))
            save(name+"_fractured",fragments(parts,floors),12)
            shutil.copyfile(folder/(name+".usdz"),folder/(name+"_intact.usdz"))
    for package in packages:
        shutil.copyfile(package,ASSETS/package.name)
    print(len(packages),"validated packages")


if __name__ == "__main__":
    generate(Path(sys.argv[1]).resolve(), "--shops-only" in sys.argv)
