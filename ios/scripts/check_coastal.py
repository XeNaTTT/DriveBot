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
    print(count,"USDZ packages validated")
    assert count>=73

if __name__=="__main__":
    validate(sys.argv[1] if len(sys.argv)>1 else None)
