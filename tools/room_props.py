"""Run blender -b -t 4 --python tools/room_props.py from repository root."""
import bpy as b, math, os
from math import sin, cos, pi
from pathlib import Path
root=Path(__file__).resolve().parents[1]
def reset():
    b.ops.wm.read_factory_settings(use_empty=True)
    global mats
    mats=[]
    for name,color,metal,rough in [
        ('Graphite','18212c',.66,.35),('Enamel','126272',.45,.23),
        ('Nickel','a0acb1',.84,.26),('Porcelain','ffe4bb',.16,.27),
        ('Aqua','3dffdb',.08,.24),('Coral','ff5548',.22,.25),
        ('Walnut','8b4b2e',.05,.43),('Brass','ecae56',.72,.24)]:
        m=b.data.materials.new(name);m.use_nodes=True
        rgb=tuple((v/255)**2.2 for v in bytes.fromhex(color))+(1,)
        p=m.node_tree.nodes.get('Principled BSDF').inputs
        p['Base Color'].default_value=rgb
        p['Metallic'].default_value=metal;p['Roughness'].default_value=rough
        if name=='Aqua':
            p['Emission Color'].default_value=rgb;p['Emission Strength'].default_value=2
        m.diffuse_color=rgb;mats.append(m)
def finish(k,r):
    o=b.context.object;o.data.materials.append(mats[k])
    if r:
        mod=o.modifiers.new('Fillet','BEVEL');mod.width=r;mod.segments=steps;mod.harden_normals=True
    return o
def box(x,y,z,a,d,h,k,r=.008,angle=0):
    b.ops.mesh.primitive_cube_add(size=1,location=(x,y,z))
    o=b.context.object;o.dimensions=(a,d,h)
    b.ops.object.transform_apply(location=False,rotation=False,scale=True)
    o.rotation_euler.y=angle
    return finish(k,min(r,a*.42,d*.42,h*.42))
def cyl(x,y,z,r,h,k,axis='z'):
    b.ops.mesh.primitive_cylinder_add(vertices=steps*8,radius=r,depth=h,location=(x,y,z),rotation=(pi/2 if axis=='y' else 0,pi/2 if axis=='x' else 0,0))
    return finish(k,min(r*.14,h*.15))
def tube(points,r,k):
    c=b.data.curves.new('Tube','CURVE');c.dimensions='3D';c.bevel_depth=r;c.bevel_resolution=steps;c.use_fill_caps=True
    s=c.splines.new('POLY');s.points.add(len(points)-1)
    for p,v in zip(s.points,points):p.co=(*v,1)
    c.materials.append(mats[k]);b.context.collection.objects.link(b.data.objects.new('Trim',c))
def portal():
    for radius,y,w,k in [(1,0,.087,0),(1,-.068,.04,1),(.968,-.101,.016,4),(.93,.034,.014,4),(1.073,.04,.019,7)]:
        tube([(radius*cos(pi*i/(steps*40)),y,radius*sin(pi*i/(steps*40))) for i in range(steps*40+1)],w,k)
    for i in range(19):
        t=(i+.5)*pi/19
        for radius,y,w,d,h,k in [(1.025,0,.128,.21,.147,1 if i%3 else 3),(1.039,-.108,.06,.018,.112,0),(1.04,-.12,.025,.01,.078,4 if i!=9 else 5)]:
            box(radius*cos(t),y,radius*sin(t),w,d,h,k,.009,-t)
        for side in (-1,1):
            cyl(1.075*cos(t+side*.046),-.11,1.075*sin(t+side*.046),.008,.016,7,'y')
    for s in (-1,1):
        for z,w,d,h,k in [(.05,.34,.47,.1,0),(.116,.29,.395,.035,7),(.2,.26,.34,.14,1),(.28,.28,.36,.025,4)]:
            box(s,0,z,w,d,h,k)
        for j in range(4):box(s+(j-1.5)*.043,-.174,.2,.021,.012,.09,0)
def phone():
    for z,w,d,h,k in [(.05,1,.85,.1,0),(.13,.74,.57,.07,2),(.52,.61,.43,.74,1),(.91,1,.83,.08,2),(2.04,1.08,.88,.18,1),(2.155,1.02,.84,.05,7)]:
        box(0,0,z,w,d,h,k,.026)
    box(0,.35,1.44,.95,.09,1.02,0)
    box(0,-.45,2.04,.89,.02,.133,3)
    for s in (-1,1):
        box(.465*s,0,1.45,.07,.8,1.05,1,.023)
        box(.465*s,-.402,1.45,.04,.021,.94,7)
        box(.47*s,-.44,2.04,.026,.016,.105,4)
        for i in range(4): box(.502*s,.12,1.1+i*.054,.008,.28,.024,0)
    box(0,.175,1.445,.75,.29,.97,2,.046)
    box(.09,.016,1.49,.39,.04,.69,0,.025)
    box(.09,-.01,1.71,.31,.026,.118,4)
    for i in range(3):
        for j in range(4):box(.09+.103*(i-1),-.027,1.55-j*.096,.083,.05,.077,3 if j!=3 else 7)
    for i in range(5):box(0,-.219,.37+i*.06,.42,.015,.025,0)
    box(-.23,-.074,1.48,.094,.1,.49,5,.045)
    for z in [1.245,1.715]:
        cyl(-.23,-.058,z,.093,.19,5,'y');cyl(-.23,-.162,z,.073,.02,0,'y')
        for i in range(8):cyl(-.23+.044*cos(i*pi/4),-.174,z+.044*sin(i*pi/4),.007,.008,2,'y')
    tube([(-.23+.19*i/100+.014*sin(i*1.1),-.08+.014*cos(i*1.1),1.18-.19*sin(pi*i/100)) for i in range(101)],.009,0)
def rifle():
    # Stylized collectible lying on its side, long axis X.
    box(-.355,0,.049,.294,.133,.071,6,.022)
    box(-.501,0,.05,.025,.148,.078,0)
    box(-.215,.015,.05,.17,.074,.068,6,.02)
    box(-.04,.032,.05,.292,.11,.095,0,.018)
    box(-.059,.024,.1,.19,.056,.013,2)
    box(-.16,-.084,.05,.065,.17,.067,6,.015).rotation_euler.z=-.34
    box(.043,-.084,.05,.086,.173,.06,0,.012).rotation_euler.z=.12
    for i in range(3):box(.013+i*.023,-.09,.081,.009,.12,.005,2).rotation_euler.z=.12
    box(.199,.038,.05,.218,.088,.08,6,.014)
    for i in range(8):box(.12+i*.022,.038,.09,.009,.061,.006,0)
    cyl(.396,.056,.05,.021,.204,0,'x')
    for x in [.31,.478,.5]:cyl(x,.056,.05,.029,.022,2,'x')
    for x in [-.12,.024]:box(x,.099,.05,.032,.047,.048,2)
    cyl(-.048,.136,.05,.028,.245,0,'x')
    for x in [-.168,.064]:cyl(x,.136,.05,.04,.043,0,'x')
    cyl(.038,.136,.05,.036,.009,7,'x')
    tube([(-.147,-.02,.05),(-.13,-.072,.05),(-.065,-.072,.05),(-.05,-.012,.05)],.009,0)
    for x in [-.105,-.039,.023]:cyl(x,.035,.109,.008,.006,7)
for name,build in [('Portal',portal),('Booth',phone),('Rifle',rifle)]:
    for steps in [6,2]:
        reset();build()
        b.ops.object.select_all(action='SELECT');b.context.view_layer.objects.active=b.context.selected_objects[0]
        b.ops.object.convert(target='MESH');b.ops.object.join()
        ob=b.context.object;ob.name=name
        b.ops.object.transform_apply(location=True,rotation=True,scale=True)
        print(name,steps,sum(len(p.vertices)-2 for p in ob.data.polygons))
        if steps==6:
            b.ops.wm.save_as_mainfile(filepath=str(root/'art_pipeline/room_props'/(name+'.blend')),compress=True)
            continue
        b.ops.export_scene.gltf(filepath=str(root/'godot/data/props'/f'{name}.glb'),export_yup=True)
        # The distro Blender build has no USD exporter. Write one aligned
        # ASCII USD layer with a baked Y-up mesh per material.
        from zipfile import ZipFile, ZipInfo
        mesh=ob.data
        mesh.calc_loop_triangles()
        def xyz(v):return '(%g,%g,%g)'%(v.x,v.z,-v.y)
        lines=['#usda 1.0','(\n defaultPrim = "Prop"\n upAxis = "Y"\n metersPerUnit = 1\n)','def Xform "Prop" {']
        for k,m in enumerate(mats):
            faces=[p for p in mesh.loop_triangles if mesh.materials[p.material_index]==m]
            if not faces:continue
            rgb='(%g,%g,%g)'%tuple(m.diffuse_color[:3])
            shader=m.node_tree.nodes.get('Principled BSDF').inputs
            lines+=[f'def Material "M{k}" {{',f'token outputs:surface.connect = </Prop/M{k}/P.outputs:surface>','def Shader "P" {','uniform token info:id = "UsdPreviewSurface"',f'color3f inputs:diffuseColor = {rgb}',f'float inputs:metallic = {shader["Metallic"].default_value}',f'float inputs:roughness = {shader["Roughness"].default_value}']
            if k==4:lines.append('color3f inputs:emissiveColor = '+rgb)
            lines+=['token outputs:surface','}','}',f'def Mesh "Part{k}" (\n prepend apiSchemas = ["MaterialBindingAPI"]\n) {{',f'rel material:binding = </Prop/M{k}>','uniform token subdivisionScheme = "none"']
            ids={}
            indices=[ids.setdefault(v,len(ids)) for f in faces for v in f.vertices]
            lines+=['point3f[] points = ['+','.join(xyz(mesh.vertices[v].co) for v in ids)+']','int[] faceVertexCounts = '+str([3]*len(faces)),'int[] faceVertexIndices = '+str(indices),'}']
        path=root/'ios/Runner/RallyAssets'/f'{name}.usdz'
        with ZipFile(path,'w') as package:
            info=ZipInfo('prop.usda')
            info.extra=b'\xff\xff\x15\x00'+bytes(21)
            package.writestr(info,'\n'.join(lines+['}'])+'\n')
