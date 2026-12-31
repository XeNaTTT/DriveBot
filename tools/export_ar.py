"""Original meshes and texture atlases from RallyAssets (pip install usd-core numpy).
Run from the repo root. Commit output so iOS CI needs no Python SDKs.
"""
from pathlib import Path
import hashlib
import struct
import zipfile

import numpy as np
from pxr import Usd, UsdGeom

source = Path("ios/Runner/RallyAssets")
out = Path("godot/data/ar")
out.mkdir(parents=True, exist_ok=True)
for path in sorted(source.glob("*.usdz")):
    if not path.stem.startswith(("Car_", "House_", "Shop", "SunsetDriver", "StreetDriver", "Item4")):
        continue
    stage = Usd.Stage.Open(str(path))
    meshes = [UsdGeom.Mesh(p) for p in stage.Traverse() if p.IsA(UsdGeom.Mesh)]
    with zipfile.ZipFile(path) as archive:
        images = [archive.read(f"0/{name}.png") for name in ("palette", "normal", "metallic", "roughness") if f"0/{name}.png" in archive.namelist()]
    key = hashlib.sha256(b"".join(images)).hexdigest()[:16]
    with (out / (key + ".rrtex")).open("wb") as file:
        for image in images:
            file.write(struct.pack("<I", len(image)))
            file.write(image)
    with (out / (path.stem + ".rrmesh")).open("wb") as file:
        file.write(key.encode("ascii"))
        file.write(struct.pack("<I", len(meshes)))
        for mesh in meshes:
            xf = UsdGeom.Xformable(mesh).ComputeLocalToWorldTransform(Usd.TimeCode.Default())
            rotation = np.array(xf)[:3, :3]
            assert np.allclose(rotation, np.eye(3)), path
            points = np.array(mesh.GetPointsAttr().Get()) + np.array(xf)[3, :3]
            normals = np.array(mesh.GetNormalsAttr().Get())
            uv = np.array(UsdGeom.PrimvarsAPI(mesh).GetPrimvar("st").ComputeFlattened())
            assert len(points) == len(normals) == len(uv)
            # Several van end caps collapse onto a single column of the paint
            # atlas. Project those faces inside the same tile to avoid stretching
            # a single metallic speck into a full-height stripe.
            if path.stem.startswith("Car_"):
                caps = (np.abs(normals[:, 2]) > 0.999) & (np.abs(points[:, 2]) > 0.46)
                seam = np.isclose(uv[:, 0], 0.26953125) | np.isclose(uv[:, 0], 0.48046875)
                mask = caps & seam & (uv[:, 1] > 0.75)
                uv[mask, 0] = 0.375 + points[mask, 0] * 0.38
                uv[mask, 1] = np.clip(0.81 + points[mask, 1] * 0.42, 0.78, 0.97)
            uv[:, 1] = 1 - uv[:, 1]
            assert set(mesh.GetFaceVertexCountsAttr().Get()) == {3}
            faces = np.array(mesh.GetFaceVertexIndicesAttr().Get()).reshape((-1, 3))
            if mesh.GetOrientationAttr().Get() == "rightHanded":
                faces = faces[:, ::-1]  # Godot front faces are clockwise.
            file.write(struct.pack("<II", len(points), faces.size))
            for array in (points, normals, uv):
                file.write(array.astype("<f4").tobytes())
            file.write(faces.astype("<i4").tobytes())
