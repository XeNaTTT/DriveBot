"""Run from repository root with usd-core and Pillow. Optional geometry comparison to a Git revision."""
import sys, subprocess, tempfile
from pathlib import Path
from pxr import Usd, UsdGeom, UsdShade, UsdValidation
from bake_coastal import ROOT, MAPS

def signature(stage):
    return [(str(m.GetPath()), m.GetLocalTransformation(), m.GetPointsAttr().Get(),
             m.GetFaceVertexIndicesAttr().Get(),m.GetNormalsAttr().Get())
            for m in (UsdGeom.Mesh(p) for p in stage.Traverse() if p.IsA(UsdGeom.Mesh))]

def validate(reference=None):
    checks = UsdValidation.ValidationContext(UsdValidation.ValidationRegistry().GetOrLoadAllValidators())
    count = 0
    for pattern in ("Car_*","Street_*","Shop*","House_*","CoastalBay"):
        for path in sorted(ROOT.glob(pattern+".usdz")):
            stage = Usd.Stage.Open(str(path))
            errors = checks.Validate(stage)
            assert not errors, (path,[e.GetMessage() for e in errors][:4])
            shader = UsdShade.Shader.Get(stage,"/Model/Paint/Surface")
            channels = ["diffuseColor", *MAPS[1:]]
            if path.stem=="CoastalBay": channels.append("emissiveColor")
            for name in channels:
                plug = shader.GetInput(name)
                source = plug.GetConnectedSource()[0]
                assert source.GetInput("file").Get().resolvedPath, (path,name)
            for p in stage.Traverse():
                if p.IsA(UsdGeom.Mesh):
                    uv = UsdGeom.PrimvarsAPI(p).GetPrimvar("st").Get()
                    assert len(uv)==len(UsdGeom.Mesh(p).GetPointsAttr().Get())
                    assert all(0<=n<=1 for pair in uv for n in pair)
            if reference and path.stem!="CoastalBay":
                with tempfile.TemporaryDirectory() as tmp:
                    old = Path(tmp)/path.name
                    old.write_bytes(subprocess.check_output(["git","show",reference+":ios/Runner/RallyAssets/"+path.name]))
                    assert signature(stage)==signature(Usd.Stage.Open(str(old))),path
            count+=1
    assert count>=73
    # The crown uses one two-sided mesh with a solid colour, without an atlas.
    crown = Usd.Stage.Open(str(ROOT / "PalmCrown.usdz"))
    errors = checks.Validate(crown)
    assert not errors, [e.GetMessage() for e in errors][:4]
    mesh = UsdGeom.Mesh(crown.GetDefaultPrim())
    assert mesh and mesh.GetDoubleSidedAttr().Get()
    points = mesh.GetPointsAttr().Get()
    indices = mesh.GetFaceVertexIndicesAttr().Get()
    counts = mesh.GetFaceVertexCountsAttr().Get()
    assert len(points) and len(indices) and sum(counts) == len(indices)
    assert min(indices) >= 0 and max(indices) < len(points)
    assert all(abs(n) < 0.025 for p in points for n in p), "Check crown scale in metres"
    print(count + 1,"USDZ packages validated")

if __name__=="__main__":
    validate(sys.argv[1] if len(sys.argv)>1 else None)
