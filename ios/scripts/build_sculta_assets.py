"""Bake strict Sculta scenes into compact RealityKit assets and editable exports.

Build dependencies: sculta-3d 0.4.7 on PATH, Python with usd-core and Pillow.
Run: python ios/scripts/build_sculta_assets.py OUTPUT_DIRECTORY
"""
from collections import defaultdict
from pathlib import Path
import argparse
import json
import math
import shutil
import struct
import subprocess
import tempfile

from PIL import Image
from pxr import Gf, Sdf, Usd, UsdGeom, UsdShade, UsdUtils, UsdValidation

from sculta_models import DISTRICTS, MODELS, building, car

ASSETS = Path(__file__).resolve().parents[1] / "Runner" / "RallyAssets"
PIVOTS = {"FrontRight": (.23,-.13,.33), "FrontLeft": (-.23,-.13,.33),
          "RearRight": (.23,-.13,-.33), "RearLeft": (-.23,-.13,-.33)}


def read_scene(path):
    """Expand Sculta's shared glTF meshes, including nonuniform instance scales."""
    data = path.read_bytes()
    length = struct.unpack_from("<I", data, 12)[0]
    doc = json.loads(data[20:20+length])
    binary = memoryview(data)[28+length:]

    def values(index):
        a = doc["accessors"][index]
        view = doc["bufferViews"][a["bufferView"]]
        fmt = {5123:"H", 5125:"I", 5126:"3f"}[a["componentType"]]
        offset = view.get("byteOffset",0) + a.get("byteOffset",0)
        step = view.get("byteStride", struct.calcsize("<"+fmt))
        return [struct.unpack_from("<"+fmt,binary,offset+i*step) for i in range(a["count"])]

    for node in doc["nodes"]:
        stats = node["extras"]["sculta"]
        if not stats["watertight"] or stats["non_manifold_edges"]:
            raise ValueError(f"Bad solid in {path}: {node['name']}")
        if "matrix" in node or "children" in node:
            raise ValueError("Expected flat TRS nodes from Sculta")
        scale = Gf.Vec3d(*node.get("scale",(1,1,1)))
        move = Gf.Vec3d(*node.get("translation",(0,0,0)))
        x,y,z,w = node.get("rotation",(0,0,0,1))
        rotation = Gf.Quatd(w,x,y,z).GetNormalized()
        for part in doc["meshes"][node["mesh"]]["primitives"]:
            attributes = part["attributes"]
            points = [rotation.Transform(Gf.CompMult(Gf.Vec3d(*p),scale))+move
                      for p in values(attributes["POSITION"])]
            normals = [rotation.Transform(Gf.CompDiv(Gf.Vec3d(*n),scale)).GetNormalized()
                       for n in values(attributes["NORMAL"])]
            indices = [i for i, in values(part["indices"])]
            color = doc["materials"][part["material"]]["name"][1:]
            yield node["name"].split("_")[0], points, normals, indices, color


def palette(stage, directory, colors, vehicle):
    # A single sampler for all painted surfaces. Sample well inside each swatch.
    image = Image.new("RGB",(128,128))
    coords = {}
    if len(colors) > 64:
        raise ValueError("Palette overflow")
    for i, color in enumerate(sorted(colors)):
        x, y = (i%8)*16, (i//8)*16
        image.paste("#"+color,(x,y,x+16,y+16))
        coords[color] = ((x+8)/128, 1-(y+8)/128)
    image.save(directory/"palette.png")
    types = Sdf.ValueTypeNames
    mat = UsdShade.Material.Define(stage,"/Model/Paint")
    reader = UsdShade.Shader.Define(stage,"/Model/Paint/UV")
    reader.CreateIdAttr("UsdPrimvarReader_float2")
    reader.CreateInput("varname",types.String).Set("st")
    tex = UsdShade.Shader.Define(stage,"/Model/Paint/Palette")
    tex.CreateIdAttr("UsdUVTexture")
    tex.CreateInput("file",types.Asset).Set(Sdf.AssetPath("palette.png"))
    tex.CreateInput("sourceColorSpace",types.Token).Set("sRGB")
    tex.CreateInput("st",types.Float2).ConnectToSource(reader.CreateOutput("result",types.Float2))
    shader = UsdShade.Shader.Define(stage,"/Model/Paint/Surface")
    shader.CreateIdAttr("UsdPreviewSurface")
    shader.CreateInput("diffuseColor",types.Color3f).ConnectToSource(tex.CreateOutput("rgb",types.Float3))
    shader.CreateInput("roughness",types.Float).Set(.34 if vehicle else .61)
    shader.CreateInput("metallic",types.Float).Set(.18 if vehicle else 0)
    mat.CreateSurfaceOutput().ConnectToSource(shader.CreateOutput("surface",types.Token))
    return mat, coords


def bake(glb, destination, vehicle, geometry=None, *, joints=None):
    with tempfile.TemporaryDirectory() as tmp:
        directory = Path(tmp)
        stage = Usd.Stage.CreateNew(str(directory/"model.usdc"))
        stage.SetDefaultPrim(UsdGeom.Xform.Define(stage,"/Model").GetPrim())
        UsdGeom.SetStageUpAxis(stage,UsdGeom.Tokens.y)
        UsdGeom.SetStageMetersPerUnit(stage,1)
        parts = defaultdict(list)
        colors = set()
        for group, points, normals, indices, color in (geometry or read_scene(glb)):
            parts[group].append((points,normals,indices,color))
            colors.add(color)
        mat, coords = palette(stage,directory,colors,vehicle)
        triangles = 0
        for group, chunks in parts.items():
            mesh = UsdGeom.Mesh.Define(stage,"/Model/"+group)
            pivot = Gf.Vec3d(*(joints or PIVOTS).get(group,(0,0,0)))
            if joints and group in joints:
                mesh.AddTranslateOp().Set(pivot)
            if group in PIVOTS:
                mesh.AddTranslateOp().Set(pivot)
                mesh.AddRotateZOp().Set(90)
            vertices, normals, indices, uvs = [], [], [], []
            for xyz, directions, faces, color in chunks:
                indices.extend(len(vertices)+index for index in faces)
                for point, normal in zip(xyz,directions,strict=True):
                    x,y,z = point - pivot
                    if group in PIVOTS:
                        # Jolt rotates each wheel about local Y. The authored axle is X.
                        x,y = y,-x
                        normal = (normal[1],-normal[0],normal[2])
                    vertices.append((x,y,z))
                    normals.append(tuple(normal))
                    uvs.append(coords[color])
            mesh.CreatePointsAttr(vertices)
            mesh.CreateFaceVertexCountsAttr([3]*(len(indices)//3))
            mesh.CreateFaceVertexIndicesAttr(indices)
            mesh.CreateSubdivisionSchemeAttr("none")
            mesh.CreateNormalsAttr(normals)
            mesh.SetNormalsInterpolation("vertex")
            UsdGeom.PrimvarsAPI(mesh).CreatePrimvar("st",Sdf.ValueTypeNames.TexCoord2fArray,"vertex").Set(uvs)
            UsdShade.MaterialBindingAPI.Apply(mesh.GetPrim()).Bind(mat)
            triangles += len(indices)//3
        stage.GetRootLayer().Save()
        if not UsdUtils.CreateNewUsdzPackage(str(directory/"model.usdc"),str(destination)):
            raise ValueError(destination)
        return triangles


def verify(path, vehicle, validator):
    stage = Usd.Stage.Open(str(path))
    errors = validator.Validate(stage)
    if errors:
        raise ValueError([error.GetMessage() for error in errors])
    meshes = [UsdGeom.Mesh(p) for p in stage.Traverse() if p.IsA(UsdGeom.Mesh)]
    expected = {"Body",*PIVOTS} if vehicle else {"Body"}
    assert {str(m.GetPrim().GetName()) for m in meshes} == expected
    original = defaultdict(list)
    for group, points, *_ in read_scene(path.with_suffix(".glb")):
        original[group].extend(points)
    for mesh in meshes:
        points = mesh.GetPointsAttr().Get()
        # Verify the full transform, including the conversion to local wheel axes.
        transform = mesh.ComputeLocalToWorldTransform(Usd.TimeCode.Default())
        pairs = zip(points, original[mesh.GetPrim().GetName()], strict=True)
        assert all(math.dist(transform.Transform(Gf.Vec3d(p)), q) < 1e-6 for p, q in pairs)
        faces = mesh.GetFaceVertexIndicesAttr().Get()
        assert len(faces)%3 == 0 and min(faces)>=0 and max(faces)<len(points)
        assert all(math.isfinite(v) for p in points for v in p)
        assert len(points)==len(mesh.GetNormalsAttr().Get())
        assert len(points)==len(UsdGeom.PrimvarsAPI(mesh).GetPrimvar("st").Get())
        material, _ = UsdShade.MaterialBindingAPI(mesh).ComputeBoundMaterial()
        assert material.ComputeSurfaceSource()[0].GetIdAttr().Get()=="UsdPreviewSurface"
        if mesh.GetPrim().GetName() in PIVOTS:
            matrix = mesh.GetLocalTransformation()
            assert Gf.IsClose(matrix.ExtractTranslation(),Gf.Vec3d(*PIVOTS[mesh.GetPrim().GetName()]),1e-6)
    bounds = UsdGeom.BBoxCache(Usd.TimeCode.Default(),["default"]).ComputeWorldBound(stage.GetDefaultPrim())
    size = bounds.ComputeAlignedRange().GetSize()
    if vehicle:
        assert .99 <= size[2] <= 1.01 and .48 < size[0] < .53, size
    else:
        assert .052 < size[0] < .059 and .024 < size[2] < .035, size
        assert abs(bounds.ComputeAlignedRange().GetMin()[1]) < 1e-6
    assert stage.GetAttributeAtPath("/Model/Paint/Palette.inputs:file").Get().resolvedPath


def build(output):
    output.mkdir(exist_ok=True,parents=True)
    executable = shutil.which("sculta")
    if not executable:
        raise SystemExit("Install sculta-3d@0.4.7 on PATH")
    validator = UsdValidation.ValidationContext(UsdValidation.ValidationRegistry().GetOrLoadAllValidators())
    scenes = {"Street_"+name:car(name) for name in MODELS}
    for district, heights in DISTRICTS.items():
        for floors in heights:
            scenes[f"House_{district}_{floors}"] = building(district,floors)
    for name, scene in scenes.items():
        source = output/(name+".sculta")
        vehicle = name.startswith("Street_")
        unit = "cm" if vehicle else "mm"
        source.write_text(f'units("{unit}")\n' + scene.source(),encoding="ascii")
        glb = source.with_suffix(".glb")
        result = subprocess.run([executable,"eval","--strict","--scene","--out",str(glb),
                                 "--render",str(source.with_suffix(".png")),"--size","800",
                                 "--view","iso",str(source)],capture_output=True,check=True)
        if result.stdout.count(b"WT=ok NM=0") != len(scene.parts):
            raise ValueError(f"Strict validation failed for {name}")
        package = source.with_suffix(".usdz")
        triangles = bake(glb,package,vehicle)
        verify(package,vehicle,validator)
        print(name,len(scene.parts),"solids",triangles,"triangles",package.stat().st_size,"bytes")
    for name in scenes:
        shutil.copyfile(output/(name+".usdz"),ASSETS/(name+".usdz"))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output",type=Path)
    build(parser.parse_args().output.resolve())
