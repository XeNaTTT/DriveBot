"""Rig the shipped nine-part driver; preserve the game's UVs and vertex normals."""
import bpy as b, struct, math
from pathlib import Path
from math import radians
from mathutils import Vector
root=Path(__file__).resolve().parents[1]
b.ops.wm.read_factory_settings(use_empty=True)
scene=b.context.scene
scene.render.fps=30
scene.frame_start=1
scene.frame_end=31
arm=b.data.armatures.new('Driver')
rig=b.data.objects.new('Driver',arm)
scene.collection.objects.link(rig)
b.context.view_layer.objects.active=rig
rig.select_set(True)
b.ops.object.mode_set(mode='EDIT')
def bone(name,x,z,end,parent=None):
    v=arm.edit_bones.new(name);v.head=(x,0,z);v.tail=(x,0,end)
    if parent:v.parent=arm.edit_bones[parent]
bone('Hips',0,.89,1.05)
bone('Spine',0,.89,1.4,'Hips')
for s,i in [('L',-1),('R',1)]:
    bone('Thigh'+s,.09*i,.89,.49,'Hips')
    bone('Shin'+s,.09*i,.49,.09,'Thigh'+s)
    bone('Ankle'+s,.09*i,.09,.015,'Shin'+s)
    bone('Arm'+s,.234*i,1.34,1.055,'Spine')
    bone('Elbow'+s,.25*i,1.055,.74,'Arm'+s)
b.ops.object.mode_set(mode='OBJECT')
def rotate(name,x,y,z,f):
    p=rig.pose.bones[name];p.rotation_mode='XYZ'
    p.rotation_euler=tuple(map(radians,(-x,y,z)))
    p.keyframe_insert('rotation_euler',frame=f)
for name in ['Idle','Walk','Run']:
    rig.animation_data_create()
    action=b.data.actions.new(name)
    rig.animation_data.action=action
    running=name=='Run'
    # Contact, load, passing, push, opposite contact and recovery.
    thigh=[31,22,6,-14,-24,-14,8,29] if not running else [50,27,3,-22,-32,-12,28,58]
    knee=[-8,-21,-14,-9,-24,-56,-64,-36] if not running else [-16,-40,-27,-24,-53,-98,-113,-66]
    for j in range(9):
        f=1+j*3.75
        wave=math.sin(j*math.pi/4);c=math.cos(j*math.pi/4)
        idle=name=='Idle'
        drop=[-.084,-.057,-.004,-.05][j%4] if not running else [-.153,-.065,-.019,.025][j%4]
        hips=rig.pose.bones['Hips']
        hips.location=(.004*wave if idle else .024*wave,.006*c if idle else drop,0)
        hips.keyframe_insert('location',frame=f)
        rotate('Hips',0,1.6*c if idle else 5*c,0 if idle else -2*wave,f)
        rotate('Spine',-2+wave if idle else (-14 if running else -5),-2*c if idle else -11*c,1.7*wave,f)
        for s,off in [('L',0),('R',4)]:
            k=(j+off)%8
            sign=1 if off==0 else -1
            a=thigh[k] if not idle else 1
            h=knee[k] if not idle else -2
            rotate('Thigh'+s,a,0,0,f);rotate('Shin'+s,h,0,0,f)
            rotate('Ankle'+s,(-a-h if k<=2 else min(34,-a-h)*.56) if not idle else 1,0,0,f)
            rotate('Arm'+s,(-7+wave*2) if idle else -sign*c*(39 if running else 24)-15,0,sign*4,f)
            rotate('Elbow'+s,12 if idle else (69 if running else 23)-sign*9*c,0,0,f)
    track=rig.animation_data.nla_tracks.new();track.name=name
    track.strips.new(name,1,action)
    rig.animation_data.action=None
for track in rig.animation_data.nla_tracks:track.mute=True
def vec(p):return (p[0],-p[2],p[1])
with open(root/'godot/data/ar/SunsetDriver.rrmesh','rb') as file:
    file.read(16)
    for i in range(struct.unpack('<I',file.read(4))[0]):
        n,m=struct.unpack('<II',file.read(8))
        def read(fmt,n):return list(struct.iter_unpack(fmt,file.read(n*struct.calcsize(fmt))))
        points=list(map(vec,read('<fff',n)));normals=list(map(vec,read('<fff',n)))
        uv=read('<ff',n);tri=read('<III',m//3)
        mesh=b.data.meshes.new('DriverPart')
        mesh.from_pydata(points,[],[t[::-1] for t in tri]);mesh.update()
        layer=mesh.uv_layers.new()
        for loop in mesh.loops:
            u,v=uv[loop.vertex_index];layer.data[loop.index].uv=(u,1-v)
        mesh.normals_split_custom_set_from_vertices(normals)
        obj=b.data.objects.new('Segment'+str(i),mesh);scene.collection.objects.link(obj)
        obj.parent=rig;obj.modifiers.new('Skin','ARMATURE').object=rig
        part=['ShinL','ShinR','ElbowL','ElbowR','ArmL','ArmR','Spine','ThighL','ThighR'][i]
        group=obj.vertex_groups.new(name=part)
        if i<2:foot=obj.vertex_groups.new(name='Ankle'+part[-1])
        if i==6:pelvis=obj.vertex_groups.new(name='Hips')
        for idx,(_,_,z) in enumerate(points):
            weight=1
            if i<2:
                weight=max(0,min(1,(z-.075)/.09));foot.add([idx],1-weight,'REPLACE')
            if i==6:
                weight=max(0,min(1,(z-.94)/.23));pelvis.add([idx],1-weight,'REPLACE')
            group.add([idx],weight,'REPLACE')
for track in rig.animation_data.nla_tracks:track.mute=False
scene.frame_set(1)
b.ops.wm.save_as_mainfile(filepath=str(root/'art_pipeline/room_props/Driver.blend'),compress=True)
b.ops.export_scene.gltf(filepath=str(root/'godot/data/props/Driver.glb'),export_animation_mode='NLA_TRACKS',export_yup=True,export_force_sampling=True)
