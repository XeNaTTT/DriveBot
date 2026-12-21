"""Bake the articulated sunset racing suit. Same dependencies as build_sculta_assets."""
from pathlib import Path
import math
import shutil
import subprocess
import sys
from pxr import Usd, UsdGeom, UsdValidation
from sculta_models import Scene, deck
from build_sculta_assets import ASSETS, bake

# Sculta uses centimetres, +Z up and -Y forward. USD uses metres, +Y up, +Z forward.
JOINTS = {"Suit": (0, 0, 0)}
INK, NIGHT, TEAL, MINT, SHELL, PINK = "152133", "283654", "008789", "37f2d3", "fff0cf", "ff3875"


def driver():
    scene = Scene()

    def panel(group, color, x, levels):
        rings = [deck(z, w, front, back, cut) for z, w, front, back, cut in levels]
        scene.add(f"loft({rings}) | move({x},0,0)", color, group)

    def stripe(color, z, width, depth, h, group="Suit", x=0, y=0):
        scene.box(color, (x, y, z), (width, depth, h), min(depth, width)*0.18, group=group)

    panel("Suit", TEAL, 0, [(87,32,-10,11,5),(104,30,-10,10,5),
                             (126,42,-14,12,7),(136,43,-11,11,6),(142,26,-8,8,4)])
    stripe(INK, 93, 34, 24, 9)
    stripe(SHELL, 94, 9, 2, 5, y=-12)
    stripe(INK, 118, 4, 2, 39, y=-12)
    stripe(SHELL, 127, 34, 3, 5, y=-13)
    stripe(PINK, 123, 32, 3, 2, y=-13)
    stripe(INK, 119, 26, 4, 30, y=11)
    stripe(SHELL, 121, 17, 1, 21, y=13)
    stripe(PINK, 127, 12, 1, 3, y=14)
    scene.add("box(3,1,13) | rot(0,22,0) | move(0,14,119)", PINK, "Suit")
    stripe(INK, 143, 23, 21, 8)
    stripe(MINT, 144, 24, 22, 2)
    # Faceted helmet, wraparound visor, rubber gasket, glints and chin intake.
    panel("Suit", SHELL, 0, [(145,22,-12,11,5),(151,31,-18,14,8),
                              (168,33,-16,16,8),(176,25,-12,13,7),(180,14,-7,7,4)])
    panel("Suit", INK, 0, [(153,31,-19,4,7),(165,35,-18,5,8),(168,32,-17,4,7)])
    panel("Suit", "145070", 0, [(155,29,-19.5,0,7),(165,33,-18.7,1,7)])
    stripe(MINT, 163, 18, 1, 1.5, y=-19)
    stripe(INK, 150, 12, 2, 3, y=-18)
    stripe(PINK, 160, 20, 2, 6, y=15)
    stripe(PINK, 180, 6, 13, 1)
    for sign, suffix in [(-1, "L"), (1, "R")]:
        scene.disc(INK, (sign*16,0,160), 5, 4, axis="x", group="Suit", segs=10)
        scene.disc(PINK, (sign*18,0,160), 3, 1, axis="x", group="Suit", segs=10)
        x = sign*10
        thigh, boot = "Thigh"+suffix, "Boot"+suffix
        JOINTS[thigh] = (x/100, .89, 0)
        JOINTS[boot] = (x/100, .49, .02)
        panel(thigh, NIGHT, x, [(46,14,-9,6,4),(73,17,-10,10,4),(92,18,-8,10,5)])
        stripe(TEAL, 68, 2, 6, 28, thigh, x+sign*8)
        panel(boot, INK, x, [(7,13,-5,9,3),(36,15,-8,8,4),(51,14,-10,5,4)])
        stripe(NIGHT, 46, 13, 6, 13, boot, x, -8)
        stripe(MINT, 39, 14, 17, 3, boot, x, -1)
        stripe(TEAL, 14, 15, 16, 11, boot, x, 1)
        stripe(SHELL, 6, 16, 28, 8, boot, x, -5)
        stripe(PINK, 1.5, 16, 29, 3, boot, x, -5)
        arm, glove = "Sleeve"+suffix, "Glove"+suffix
        x = sign*25
        JOINTS[arm] = (x/100, 1.32, 0)
        JOINTS[glove] = (x/100, 1.03, 0)
        panel(arm, TEAL, x, [(100,11,-6,7,3),(127,15,-9,9,4),(135,13,-7,7,4),(139,7,-4,4,2)])
        stripe(SHELL, 126, 16, 19, 5, arm, x)
        stripe(PINK, 121, 16, 19, 4, arm, x)
        panel(glove, NIGHT, x, [(77,10,-16,-4,3),(92,13,-11,4,3),(106,12,-6,6,3)])
        stripe(MINT, 82, 13, 14, 4, glove, x, -8)
        stripe(INK, 74, 12, 14, 12, glove, x, -12)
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
    assert 1.79 < size[1] < 1.82 and triangles < 5000
    shutil.copyfile(package, ASSETS/package.name)


if __name__ == "__main__":
    build(Path(sys.argv[1]).resolve())
