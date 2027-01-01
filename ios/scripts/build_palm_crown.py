"""Generate folded palm fronds as one reusable mesh in game metres."""
from math import cos, pi, sin
from pathlib import Path
import struct
from zipfile import ZipFile, ZipInfo

points, indices = [], []
# Two staggered tiers of folded blades. Cut the outside edge into leaflets
# without spawning a separate entity or material for each one.
for leaf in range(13):
    angle = leaf * 2.39996
    raised = leaf >= 8
    length = (0.012 if raised else 0.018) * (1 + 0.09*sin(leaf*4.2))
    start = len(points)
    for segment in range(15):
        t = segment / 14
        distance = length*t
        width = 0.0026*sin(pi*t)**0.7 + 0.00006
        y = (0.005 if raised else 0.003)*sin(pi*t) + (0.006 if raised else -0.006)*t*t
        for sign in (-1,0,1):
            edge = 0.61 if segment%2 else 1.0
            offset = sign*width*edge + sin(t*pi)*0.0008*cos(leaf)
            reach = distance + (width*0.32 if sign else 0)
            points.append((reach*sin(angle)+offset*cos(angle),
                           y + (0.32*width if not sign else 0),
                           reach*cos(angle)-offset*sin(angle)))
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
            color3f inputs:diffuseColor = (0.092,0.205,0.046)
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
