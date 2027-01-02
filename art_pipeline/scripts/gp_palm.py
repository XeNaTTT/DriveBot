"""Run blender -b --python art_pipeline/scripts/gp_palm.py from the repo root."""
from math import cos, sin, tau
from pathlib import Path
import bpy
from mathutils import Vector

bpy.ops.wm.read_factory_settings(use_empty=True)
vertices, faces, slots = [], [], []

def ring(points):
    base = len(vertices)
    vertices.extend(points)
    return list(range(base, len(vertices)))

def face(points, material):
    faces.append(points)
    slots.append(material)

for i in range(22):
    t = i / 21
    center = Vector((1.45*t*t, 0, t*9))
    radius = (.42-.22*t)*(1.12 if i%2 else 1)
    row = ring([center+Vector((cos(j*tau/10)*radius,sin(j*tau/10)*radius,0)) for j in range(10)])
    if i:
        for j in range(10):
            face([last[j-1],last[j],row[j],row[j-1]],i%2)
    last = row

for i in range(17):
    angle = i*2.399
    out = Vector((cos(angle),sin(angle),0))
    side = Vector((-sin(angle),cos(angle),0))
    length = 4.7-i*.085
    for j in range(11):
        t = j/10
        spine = center+out*t*length+Vector((0,0,(3+i*.16)*t-(5-i*.14)*t*t))
        spread = sin(t*3.14159)*.72+.012
        row = ring([spine+side*spread-Vector((0,0,spread*.56)),spine,spine-side*spread-Vector((0,0,spread*.56))])
        if j:
            for k in range(2):
                face([last[k],row[k],row[k+1],last[k+1]],2+(i+k)%3)
        last = row
mesh = bpy.data.meshes.new("Sunset palm")
mesh.from_pydata(vertices,[],faces)
tree = bpy.data.objects.new(mesh.name,mesh)
bpy.context.collection.objects.link(tree)
for name,rgb in [('Bark',(.29,.12,.05)),('Ring',(.42,.21,.08)),('Jade',(.025,.31,.16)),('Lime',(.13,.51,.19)),('Shade',(.018,.19,.15))]:
    material = bpy.data.materials.new(name)
    material.diffuse_color = (*rgb,1)
    material.use_backface_culling = False
    mesh.materials.append(material)
for poly, index in zip(mesh.polygons,slots):
    poly.material_index = index
bpy.ops.export_scene.gltf(filepath=str(Path.cwd()/'godot/data/props/GrandPrixPalm.glb'),export_format='GLB')
