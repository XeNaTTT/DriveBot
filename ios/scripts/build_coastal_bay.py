"""Original orbital service bay, in showroom units. Bake as one static mesh."""
from math import sin, cos, pi
from pxr import Gf
import build_sculta_assets
from bake_coastal import ROOT, bake

V = Gf.Vec3d
parts = []
ink,steel,deck,copper,light,amber,leather,cable,sky = (
    "182039","547B99","596477","C96D37","64FAFF","FFB748","653535","262738","FBC891")

def block(x,y,z,w,h,d,color,angle=0,tilt=0):
    def orient(a,b,c):
        a,b = a*cos(tilt)-b*sin(tilt), a*sin(tilt)+b*cos(tilt)
        return V(a*cos(angle)+c*sin(angle),b,c*cos(angle)-a*sin(angle))
    axes = [orient(1,0,0),orient(0,1,0),orient(0,0,1)]
    ext = [axes[i]*(v/2) for i,v in enumerate((w,h,d))]
    xyz,normals,faces = [],[],[]
    for i in range(3):
        for sign in (-1,1):
            center = V(x,y,z)+ext[i]*sign
            u,v = ext[(i+1)%3]*sign,ext[(i+2)%3]
            n = len(xyz)
            xyz.extend([center-u-v,center+u-v,center+u+v,center-u+v])
            normals.extend([axes[i]*sign]*4)
            faces.extend([n,n+1,n+2,n,n+2,n+3])
    parts.append(("Bay",xyz,normals,faces,color))

def arc(radius,height,width,depth,color):
    for i in range(56):
        t = i*pi/28
        block(radius*sin(t),height,radius*cos(t),radius*.114,depth,width,color,t)

# The camera looks along -Z in bay space. Keep the centre clear for rotating cars.
block(0,-.045,0,4,.065,3.8,ink)
for i in range(-4,5):
    for j in range(-3,4):
        x,z = i*.42,j*.46
        block(x,-.009,z,.416,.017,.455,deck)
        for s in (-1,1):
            block(x+s*.179,.001,z+.203,.013,.003,.013,steel)
for side in (-1,1):
    x = side*.805
    block(x,.002,0,.142,.004,2.1,ink)
    for i in range(-34,35):
        block(x,.005,i*.03,.131,.005,.012,steel)
    block(x+side*.086,.004,0,.011,.005,2.1,amber)
    # Padded operator seat with headrest and a cantilevered console.
    x = side*.82
    block(x,.04,-.58,.045,.08,.045,steel)
    block(x,.012,-.58,.20,.012,.17,ink)
    block(x,.102,-.58,.19,.053,.17,leather)
    block(x,.208,-.666,.19,.218,.048,leather)
    block(x,.337,-.666,.115,.049,.043,ink)
    for k in (-1,1):
        block(x+k*.095,.161,-.58,.018,.017,.154,ink)
        block(x+k*.095,.139,-.62,.016,.06,.02,steel)
    block(side*1.10,.19,-.71,.23,.38,.27,steel)
    block(side*1.10,.47,-.71,.314,.20,.04,ink,-side*.27)
    block(side*1.095,.47,-.687,.28,.164,.009,light,-side*.27)
    for k in range(28):
        z = -.72+.045*k
        a = k*.21
        block(side*(1.015+.111*sin(a)),.022,z,.027,.027,.053,cable,side*.48*cos(a))
    for k in range(3):
        x = side*(.61+.56*k)
        block(x,.58,-1.23,.064,1.16,.11,steel)
        block(x,.58,-1.17,.012,1.12,.01,light)
        for n in range(8):
            block(x+.019,.057+.14*n,-1.17,.009,.009,.012,ink)
block(0,.60,-1.41,4,1.45,.02,sky)
for y in (.044,1.12):
    block(0,y,-1.24,4,.09,.18,ink)
    block(0,y+.016,-1.14,4,.013,.02,copper)
arc(.64,.008,.03,.008,steel)
arc(.616,.01,.009,.006,light)
arc(.68,.898,.09,.049,ink)
arc(.68,.87,.045,.012,light)

path = ROOT/"CoastalBay.usdz"
build_sculta_assets.bake(None,path,False,parts)
bake(path)
