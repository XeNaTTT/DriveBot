"""Generate folded palm fronds as one reusable mesh in game metres."""
from math import cos, pi, sin
from pathlib import Path
import struct
from zipfile import ZipFile, ZipInfo

points, indices = [], []
for leaf in range(8):
    angle = leaf * pi / 4
    start = len(points)
    for segment in range(6):
        t = segment / 5
        distance = 0.016*t
        width = 0.0024*sin(pi*t) + 0.00008
        y = 0.004*sin(pi*t)-0.003*t
        for offset in [-width, 0, width]:
            points.append((distance*sin(angle)+offset*cos(angle),
                           y + (0.0008*sin(pi*t) if offset == 0 else 0),
                           distance*cos(angle)-offset*sin(angle)))
        if segment:
            for side in range(2):
                k = start + (segment-1)*3 + side
                indices.extend([k,k+3,k+4,k+1])

coords = ", ".join("(%0.6f,%0.6f,%0.6f)" % xyz for xyz in points)
stage = f'''#usda 1.0
(
    defaultPrim = "PalmCrown"
    metersPerUnit = 1
    upAxis = "Y"
)
def Mesh "PalmCrown" (
    prepend apiSchemas = ["MaterialBindingAPI"]
)
{{
    point3f[] points = [{coords}]
    int[] faceVertexCounts = [{", ".join(["4"]*(len(indices)//4))}]
    int[] faceVertexIndices = [{", ".join(map(str,indices))}]
    uniform token subdivisionScheme = "none"
    uniform bool doubleSided = true
    rel material:binding = </PalmCrown/Leaf>
    def Material "Leaf"
    {{
        token outputs:surface.connect = </PalmCrown/Leaf/Surface.outputs:surface>
        def Shader "Surface"
        {{
            uniform token info:id = "UsdPreviewSurface"
            color3f inputs:diffuseColor = (0.05,0.36,0.13)
            float inputs:roughness = 0.8
            token outputs:surface
        }}
    }}
}}
'''
entry = ZipInfo("PalmCrown.usda")
padding = (-30-len(entry.filename)-4) % 64
entry.extra = struct.pack("<HH",0x1986,padding) + bytes(padding)
asset = Path(__file__).resolve().parents[1] / "Runner/RallyAssets/PalmCrown.usdz"
with ZipFile(asset,"w") as archive:
    archive.writestr(entry,stage.encode("ascii"))
